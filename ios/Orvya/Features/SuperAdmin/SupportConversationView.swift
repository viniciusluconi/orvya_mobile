import Observation
import OrvyaKit
import SwiftUI

/// Estado da conversa aberta: a linha do tempo (juntada como no web, pela chave), as ações e a consulta do que é novo a
/// cada 4 s enquanto a tela aparece (o Super Admin não tem SSE).
@MainActor
@Observable
final class SupportChatModel {
    enum Busy: Equatable { case send, media, template, action }

    let conversationId: String
    private(set) var thread: SupportThread?
    private(set) var error: Error?
    private(set) var busy: Busy?
    private(set) var loadingOlder = false
    var quickReplies: [SupportQuickReply] = []
    private var service: SupportInboxService?
    private var typedAt: Date = .distantPast

    init(conversationId: String) {
        self.conversationId = conversationId
    }

    func configure(_ client: APIClient) {
        if service == nil { service = SupportInboxService(client: client) }
    }

    var detail: SupportConversationDetail? { thread?.conversation }

    /// Abre a conversa (marca como lida no servidor) e as respostas rápidas.
    func open() async {
        guard let service else { return }
        do {
            let t = try await service.thread(id: conversationId)
            thread = thread.map { $0.merged(with: t, mode: .full) } ?? t.merged(with: t, mode: .full)
            error = nil
        } catch APIError.cancelled {
        } catch is CancellationError {
        } catch {
            if thread == nil { self.error = error }
        }
        if quickReplies.isEmpty { quickReplies = (try? await service.quickReplies()) ?? [] }
    }

    /// Só o que é novo (`after`) e o que mudou desde a última consulta (`since`).
    func poll() async {
        guard let service, let current = thread, busy == nil, !loadingOlder else { return }
        do {
            let after = current.lastSeq
            let t = try await service.thread(id: conversationId, after: after, since: after != nil ? current.since : nil)
            guard busy == nil, let latest = thread else { return }
            thread = latest.merged(with: t, mode: after != nil ? .after : .full)
        } catch {
            // A próxima consulta tenta de novo.
        }
    }

    func loadOlder() async {
        guard let service, let current = thread, current.hasMore, !loadingOlder, let first = current.firstSeq else { return }
        loadingOlder = true
        defer { loadingOlder = false }
        if let older = try? await service.thread(id: conversationId, before: first), let latest = thread {
            thread = latest.prepending(older)
        }
    }

    private func apply(_ t: SupportThread, mode: SupportThread.MergeMode) {
        thread = thread.map { $0.merged(with: t, mode: mode) } ?? t
    }

    /// Resposta bloqueada no meio do caminho (janela fechada, canal desligado): a conversa volta a mostrar o motivo.
    private func handle(_ error: Error, toasts: ToastCenter, silent: Bool = false) async {
        if !silent { toasts.error(error) }
        if (error as? APIError)?.code == "SUPPORT_REPLY_BLOCKED", let service, let t = try? await service.thread(id: conversationId) {
            apply(t, mode: .full)
        }
    }

    @discardableResult
    func send(_ text: String, toasts: ToastCenter) async -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let service, !trimmed.isEmpty, busy == nil else { return false }
        busy = .send
        defer { busy = nil }
        do {
            apply(try await service.send(id: conversationId, text: trimmed), mode: .after)
            return true
        } catch {
            await handle(error, toasts: toasts)
            return false
        }
    }

    /// Envia o arquivo; devolve a mensagem de erro (ou nil no sucesso).
    func sendFile(_ file: PickedFile, caption: String?, toasts: ToastCenter) async -> String? {
        guard let service, busy == nil else { return nil }
        busy = .media
        defer { busy = nil }
        do {
            apply(try await service.sendFile(id: conversationId, data: file.data, fileName: file.name, mimeType: file.mimeType, caption: caption), mode: .after)
            return nil
        } catch {
            await handle(error, toasts: toasts, silent: true)
            return (error as? APIError)?.userMessage ?? (error as? LocalizedError)?.errorDescription ?? "Não foi possível enviar o arquivo."
        }
    }

    func sendTemplate(_ template: SupportTemplate, values: [String: String], toasts: ToastCenter) async -> Bool {
        guard let service, busy == nil else { return false }
        busy = .template
        defer { busy = nil }
        do {
            // Cada campo recebe o valor da primeira ocorrência da mesma informação.
            var all: [String: String] = [:]
            for f in template.fields { all[f.key] = values[template.source(of: f).key] ?? "" }
            apply(try await service.sendTemplate(id: conversationId, templateId: template.id, values: all), mode: .after)
            toasts.success("Modelo enviado.")
            return true
        } catch {
            toasts.error(error)
            return false
        }
    }

    enum Action { case take, release, close }

    func perform(_ action: Action, toasts: ToastCenter) async {
        guard let service, busy == nil else { return }
        busy = .action
        defer { busy = nil }
        do {
            switch action {
            case .take:
                apply(try await service.take(id: conversationId), mode: .full)
                toasts.success("Você assumiu a conversa: o atendimento automático para nela.")
            case .release:
                apply(try await service.release(id: conversationId), mode: .full)
                toasts.success("Conversa devolvida para o atendimento automático.")
            case .close:
                apply(try await service.close(id: conversationId), mode: .full)
                toasts.success("Atendimento encerrado.")
            }
        } catch {
            toasts.error(error)
        }
    }

    func saveContact(_ name: String, toasts: ToastCenter) async {
        guard let service, busy == nil else { return }
        busy = .action
        defer { busy = nil }
        do {
            apply(try await service.saveContact(id: conversationId, name: name), mode: .full)
            toasts.success(name.trimmingCharacters(in: .whitespaces).isEmpty ? "O contato voltou para o nome do cadastro." : "Contato salvo.")
        } catch {
            toasts.error(error)
        }
    }

    /// "Digitando…" para a pessoa, no máximo a cada 20 s.
    func typing() {
        guard let service, Date().timeIntervalSince(typedAt) >= 20, detail?.canReplyFreely == true else { return }
        typedAt = Date()
        let id = conversationId
        Task { try? await service.typing(id: id) }
    }

    func file(_ media: SupportItemMedia) async throws -> DownloadedFile {
        guard let service, let url = media.url else { throw APIError.network(message: media.error ?? "Arquivo indisponível.") }
        return try await SupportMediaCache.shared.file(url: url, name: media.name ?? "arquivo") {
            try await service.file(url: url, fallbackName: media.name ?? "arquivo")
        }
    }
}

/// Arquivos das mensagens já baixados nesta sessão (fotos e áudios não baixam de novo ao rolar a conversa).
actor SupportMediaCache {
    static let shared = SupportMediaCache()
    private var files: [String: DownloadedFile] = [:]
    private var order: [String] = []

    func file(url: String, name: String, fetch: @Sendable () async throws -> DownloadedFile) async throws -> DownloadedFile {
        if let f = files[url] { return f }
        let f = try await fetch()
        files[url] = f
        order.append(url)
        // Até 40 arquivos na memória: os mais antigos saem primeiro.
        while order.count > 40 { files[order.removeFirst()] = nil }
        return f
    }

    func clear() {
        files = [:]
        order = []
    }
}

/// A conversa no padrão do WhatsApp com as cores do app: cabeçalho com o avatar, o nome e a situação (toque abre os
/// dados do contato), fundo azul claro, balões com a hora e os ✓✓ dentro, dias e eventos em pílulas no centro, e a
/// barra de mensagens embaixo (emojis, anexos, câmera, áudio pelo microfone e respostas rápidas com "/"). Sem a barra de
/// abas. Fora da janela de 24 h, a barra vira o "Enviar modelo".
struct SupportConversationView: View {
    let conversationId: String

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.scenePhase) private var scenePhase
    @State private var model: SupportChatModel
    @State private var previewer = FilePreviewer()
    @State private var templateSheet = false
    @State private var repliesSheet = false
    @State private var contactInfo = false
    @State private var editName = false
    @State private var nameDraft = ""
    @State private var confirmClose = false
    @State private var composerText = ""

    init(conversationId: String) {
        self.conversationId = conversationId
        _model = State(initialValue: SupportChatModel(conversationId: conversationId))
    }

    var body: some View {
        Group {
            if let thread = model.thread {
                conversation(thread)
            } else if let error = model.error {
                ErrorStateView(error: error) { await model.open() }
            } else {
                LoadingStateView()
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .hidesTabBar(true)
        .toolbar { toolbarContent }
        .filePreview(previewer)
        .task {
            model.configure(session.client)
            if model.thread == nil { await model.open() }
        }
        .onAppear { SupportChatPresence.openConversationId = conversationId }
        .onDisappear { if SupportChatPresence.openConversationId == conversationId { SupportChatPresence.openConversationId = nil } }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            model.configure(session.client)
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(4))
                await model.poll()
            }
        }
        .sheet(isPresented: $templateSheet) {
            if let detail = model.detail {
                SupportTemplateSheet(conversation: detail) { template, values in
                    await model.sendTemplate(template, values: values, toasts: toasts)
                }
            }
        }
        .sheet(isPresented: $repliesSheet) {
            SupportQuickRepliesSheet(replies: model.quickReplies) { reply in
                composerText = reply.filled(firstName: model.detail?.row.firstName)
            }
        }
        .navigationDestination(isPresented: $contactInfo) {
            if let detail = model.detail { SupportContactInfoView(detail: detail) }
        }
        .alert("Salvar contato", isPresented: $editName) {
            TextField("Nome", text: $nameDraft)
            Button("Salvar") { Task { await model.saveContact(nameDraft, toasts: toasts) } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Vazio, volta ao nome do cadastro ou do WhatsApp.")
        }
        .confirmationDialog("Encerrar o atendimento?", isPresented: $confirmClose, titleVisibility: .visible) {
            Button("Encerrar atendimento", role: .destructive) { Task { await model.perform(.close, toasts: toasts) } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text(model.detail?.row.windowOpen == true
                 ? "A pessoa recebe o pedido de nota de 1 a 5 para este atendimento. Uma nova mensagem dela abre outro atendimento."
                 : "A janela de 24 h está fechada: o pedido de nota não é enviado. Uma nova mensagem da pessoa abre outro atendimento.")
        }
        .accessibilityIdentifier("support.chat")
    }

    // MARK: Cabeçalho

    @ToolbarContentBuilder private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            if let d = model.detail {
                Button { contactInfo = true } label: {
                    HStack(spacing: 10) {
                        ChatAvatar(title: d.row.title, size: 34)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(d.row.title)
                                .font(.orvya(.subheadline, weight: .semibold))
                                .foregroundStyle(Color.orvyaInk)
                                .lineLimit(1)
                            Text(subtitle(d))
                                .font(.orvya(.caption2))
                                .foregroundStyle(Color.graphite)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: 240, alignment: .leading)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Abre os dados do contato")
                .accessibilityIdentifier("support.chat.cabecalho")
            }
        }
        ToolbarItem(placement: .topBarTrailing) { Group {
            if let d = model.detail {
                Menu {
                    if d.row.mode == "AI" || d.row.assignee?.id != session.me?.user.id {
                        Button { Task { await model.perform(.take, toasts: toasts) } } label: { Label("Assumir conversa", systemImage: "person.crop.circle.badge.checkmark") }
                    }
                    if d.row.mode == "HUMAN" {
                        Button { Task { await model.perform(.release, toasts: toasts) } } label: { Label("Devolver ao automático", systemImage: "arrow.uturn.backward.circle") }
                    }
                    if d.capabilities.templates {
                        Button { templateSheet = true } label: { Label("Enviar modelo", systemImage: "text.bubble") }
                    }
                    Button { repliesSheet = true } label: { Label("Respostas rápidas", systemImage: "bolt") }
                    Button { nameDraft = d.contact?.saved ?? ""; editName = true } label: { Label("Salvar contato", systemImage: "person.badge.plus") }
                    Button { contactInfo = true } label: { Label("Dados do contato", systemImage: "info.circle") }
                    if !d.row.closed {
                        Divider()
                        Button(role: .destructive) { confirmClose = true } label: { DestructiveLabel("Encerrar atendimento", systemImage: "checkmark.circle") }
                    }
                } label: {
                    Label("Mais ações", systemImage: "ellipsis")
                }
                .disabled(model.busy != nil)
                .accessibilityIdentifier("support.chat.mais")
            }
        }.orvyaHeaderTint() }
    }

    /// Situação no lugar do "online" do WhatsApp: quem atende e a janela de 24 h.
    private func subtitle(_ d: SupportConversationDetail) -> String {
        var parts = [d.row.modeLabel(me: session.me?.user.id)]
        if let end = d.windowEndsAt, end > Date() {
            parts.append("janela até \(SupportText.time(end))")
        } else if d.row.hasInbound {
            parts.append("janela fechada")
        } else if let phone = d.row.phone {
            parts.append(phone)
        }
        return parts.joined(separator: " · ")
    }

    // MARK: Conversa

    private func conversation(_ thread: SupportThread) -> some View {
        let items = thread.items
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    if thread.hasMore {
                        Button {
                            Task { await model.loadOlder() }
                        } label: {
                            if model.loadingOlder { ProgressView() } else { Text("Mensagens anteriores") }
                        }
                        .font(.orvya(.footnote, weight: .medium))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(ChatPalette.system, in: Capsule())
                        .padding(.vertical, 8)
                    }
                    ForEach(Array(items.enumerated()), id: \.element.key) { index, item in
                        let previous = index > 0 ? items[index - 1] : nil
                        if previous.map({ !SupportText.sameDay($0.at, item.at) }) ?? true {
                            ChatSystemPill(text: SupportText.day(item.at))
                                .padding(.vertical, 6)
                        }
                        SupportItemView(item: item,
                                        firstInGroup: previous == nil || previous?.kind != item.kind || !SupportText.sameDay(previous!.at, item.at),
                                        myName: session.me?.user.name,
                                        open: { media in Task { await previewer.open({ try await model.file(media) }, toasts: toasts) } },
                                        load: { media in try await model.file(media) })
                            .id(item.key)
                    }
                    Color.clear.frame(height: 6).id("fim")
                }
                .padding(.horizontal, 10)
                .padding(.top, 6)
            }
            .defaultScrollAnchor(.bottom)
            .scrollDismissesKeyboard(.interactively)
            .background(ChatPalette.wallpaper)
            .onChange(of: thread.lastSeq) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("fim", anchor: .bottom) }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar(thread.conversation) }
        }
    }

    @ViewBuilder private func bottomBar(_ d: SupportConversationDetail) -> some View {
        if d.canReplyFreely {
            SupportComposer(text: $composerText,
                            capabilities: d.capabilities,
                            replies: model.quickReplies,
                            firstName: d.row.firstName,
                            busy: model.busy,
                            onSend: { text in await model.send(text, toasts: toasts) },
                            onFile: { file, caption in await model.sendFile(file, caption: caption, toasts: toasts) },
                            onTemplate: { templateSheet = true },
                            onReplies: { repliesSheet = true },
                            onTyping: { model.typing() })
        } else {
            VStack(spacing: 10) {
                Text(d.replyBlocked ?? d.channelReason ?? "A resposta livre não está disponível nesta conversa.")
                    .font(.orvya(.footnote))
                    .foregroundStyle(Color.graphite)
                    .multilineTextAlignment(.center)
                if d.capabilities.templates && d.channelReady {
                    Button { templateSheet = true } label: { Label("Enviar modelo", systemImage: "text.bubble") }
                        .buttonStyle(.orvyaPrimary)
                        .disabled(model.busy != nil)
                        .accessibilityIdentifier("support.chat.modelo")
                }
            }
            .padding(.horizontal, OrvyaLayout.margin)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background(Color.orvyaCanvas)
            .overlay(alignment: .top) { OrvyaDivider() }
        }
    }
}

/// Pílula central da conversa (dia, evento), como as do WhatsApp.
struct ChatSystemPill: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.orvya(.caption, weight: .medium))
            .foregroundStyle(Color.graphite)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(ChatPalette.system, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .shadow(color: .black.opacity(0.06), radius: 1, x: 0, y: 1)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
    }
}
