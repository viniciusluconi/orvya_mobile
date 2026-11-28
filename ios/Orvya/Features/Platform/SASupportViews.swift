import OrvyaKit
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// Super Admin › Atendimento: conversas do WhatsApp da plataforma e do chat do site/app, com resposta em tempo quase real
// (a lista atualiza a cada 10 s e a conversa aberta a cada 4 s, como a SPA).

struct SASupportListView: View {
    @Environment(SessionStore.self) private var session
    @State private var list: SAConversationList?
    @State private var error: Error?
    @State private var search = ""
    @State private var loading = false
    @State private var newConversation = false
    @State private var opened: String?

    private var canReply: Bool { session.me.map { SAAccess(user: $0.user).canSupportReply } ?? false }
    private var service: SuperadminSupportService { SuperadminSupportService(client: session.client) }

    var body: some View {
        Group {
            if let list {
                List {
                    if let channel = list.channel, !channel.ready {
                        Section { BannerView(text: channel.reason ?? "O WhatsApp da plataforma não está pronto.", tone: .warning, systemImage: "exclamationmark.bubble") }
                    }
                    Section {
                        if list.conversations.isEmpty {
                            EmptyStateView(title: search.isEmpty ? "Nenhuma conversa ainda" : "Nenhuma conversa encontrada", systemImage: "bubble.left.and.bubble.right")
                        }
                        ForEach(list.conversations) { c in
                            Button { opened = c.id } label: { SAConversationRow(conversation: c) }
                                .foregroundStyle(.primary)
                                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                                .alignmentGuide(.listRowSeparatorLeading) { _ in 82 }
                                .accessibilityIdentifier("superadmin.conversa.\(c.id)")
                        }
                    } footer: {
                        if list.more { Text("Refine a busca para ver conversas mais antigas.") }
                    }
                }
                .listStyle(.plain)
                .accessibilityIdentifier("platform.lista")
            } else if let error {
                ErrorStateView(error: error) { await load() }
            } else {
                LoadingStateView()
            }
        }
        .navigationTitle("Atendimento")
        .searchable(text: $search, prompt: "Nome, celular, e-mail ou escritório")
        .refreshable { await load() }
        .navigationDestination(item: $opened) { id in SAConversationView(id: id) }
        .toolbar {
            if canReply {
                ToolbarItem(placement: .primaryAction) {
                    Button { newConversation = true } label: { Label("Nova conversa", systemImage: "square.and.pencil") }
                        .disabled(list?.channel?.ready == false)
                        .accessibilityIdentifier("platform.novo")
                }
            }
        }
        .sheet(isPresented: $newConversation) {
            SANewConversationSheet { id in opened = id }
        }
        .task(id: search) {
            if !search.isEmpty { try? await Task.sleep(nanoseconds: 350_000_000) }
            guard !Task.isCancelled else { return }
            await load()
            // Atualização periódica enquanto a tela está aberta.
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                guard !Task.isCancelled else { return }
                await load(silent: true)
            }
        }
    }

    private func load(silent: Bool = false) async {
        do {
            list = try await service.conversations(search: search, limit: 40)
            error = nil
        } catch APIError.cancelled {
        } catch {
            if !silent || list == nil { self.error = error }
        }
    }
}

private struct SAConversationRow: View {
    let conversation: SAConversation

    private var unread: Bool { conversation.unread > 0 }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            AvatarView(name: conversation.title, size: 52)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    Text(conversation.title).font(.body.weight(.semibold)).lineLimit(1)
                    Spacer(minLength: 8)
                    if let at = conversation.lastMessageAt {
                        Text(SAChatTime.listLabel(at))
                            .font(.footnote)
                            .foregroundStyle(unread ? Color("ChatGreen") : Color("ChatMeta"))
                    }
                }
                HStack(alignment: .top, spacing: 6) {
                    VStack(alignment: .leading, spacing: 2) {
                        if let preview = conversation.preview {
                            HStack(spacing: 3) {
                                if conversation.direction == "OUT" {
                                    Image(systemName: "checkmark").font(.caption2.weight(.semibold)).foregroundStyle(Color("ChatMeta"))
                                        .accessibilityHidden(true)
                                }
                                Text(preview).lineLimit(2)
                            }
                            .font(.subheadline)
                            .foregroundStyle(Color("ChatMeta"))
                        }
                        Text(details).font(.caption).foregroundStyle(Color("ChatMeta")).lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    if unread {
                        Text("\(conversation.unread)")
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .frame(minWidth: 22, minHeight: 22)
                            .background(Color("ChatGreen"), in: Capsule())
                            .accessibilityLabel("\(conversation.unread) não lida(s)")
                    }
                }
            }
        }
        .padding(.vertical, 2)
    }

    /// Canal, situação e escritórios em uma linha discreta (no lugar dos selos).
    private var details: String {
        var parts = [conversation.channelLabel]
        if conversation.closed { parts.append("Encerrada") }
        else if conversation.waiting { parts.append("Aguardando a equipe") }
        else if conversation.mode == "AI" && conversation.assistant { parts.append("Assistente") }
        else if let a = conversation.assignee?.name { parts.append("Com \(a)") }
        if !conversation.tenants.isEmpty { parts.append(conversation.tenants.joined(separator: ", ")) }
        else if !conversation.portal.isEmpty { parts.append("Portal: \(conversation.portal.joined(separator: ", "))") }
        return parts.joined(separator: " · ")
    }
}

/// Horários no padrão do WhatsApp: hora de hoje, "Ontem", dia da semana nesta semana, depois a data.
enum SAChatTime {
    static func listLabel(_ date: Date, now: Date = Date()) -> String {
        let tz = TimeZone.saoPaulo
        let today = LocalDate(now, timeZone: tz)
        let day = LocalDate(date, timeZone: tz)
        if day == today { return BR.time(date, timeZone: tz) }
        if day == today.adding(days: -1) { return "Ontem" }
        if day > today.adding(days: -7) {
            let f = DateFormatter()
            f.locale = BR.locale
            f.timeZone = tz
            f.dateFormat = "EEEE"
            return f.string(from: date).capitalizedFirst
        }
        return BR.date(date, timeZone: tz)
    }
}

/// Conversa aberta: linha do tempo, resposta (texto, arquivo, modelo, respostas rápidas) e as ações da equipe.
struct SAConversationView: View {
    let id: String

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss

    @State private var detail: SAConversationDetail?
    @State private var items: [SAThreadItem] = []
    @State private var hasMore = false
    @State private var since: String?
    @State private var error: Error?
    @State private var text = ""
    @State private var files: [PickedFile] = []
    @State private var sending = false
    @State private var lastTyping = Date.distantPast
    @State private var quickReplies: [SAQuickReply] = []
    @State private var showTemplates = false
    @State private var editingContact = false
    @State private var confirmClose = false
    @State private var confirmDeleteContact = false
    @State private var loadingOlder = false
    @State private var previewer = FilePreviewer()

    private var access: SAAccess { session.me.map { SAAccess(user: $0.user) } ?? SAAccess(role: .none, areas: [], isPrimary: false) }
    private var service: SuperadminSupportService { SuperadminSupportService(client: session.client) }

    var body: some View {
        Group {
            if let detail {
                VStack(spacing: 0) {
                    timeline(detail)
                    if access.canSupportReply { composer(detail) }
                }
            } else if let error {
                ErrorStateView(error: error) { await open() }
            } else {
                LoadingStateView()
            }
        }
        .navigationTitle(detail?.row.title ?? "Conversa")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let d = detail {
                ToolbarItem(placement: .primaryAction) {
                    Menu { actions(d) } label: { Label("Ações", systemImage: "ellipsis") }
                        .accessibilityIdentifier("superadmin.conversa.acoes")
                }
            }
        }
        .sheet(isPresented: $showTemplates) {
            SATemplatesSheet(conversationId: id) { thread in apply(thread, replace: false) }
        }
        .sheet(isPresented: $editingContact) {
            SAContactNameSheet(current: detail?.contact?.saved ?? "") { name in
                await act("Contato salvo.") { try await service.saveContact(conversationId: id, name: name) }
            }
        }
        .confirmationDialog("Encerrar o atendimento?", isPresented: $confirmClose, titleVisibility: .visible) {
            Button("Encerrar", role: .destructive) { Task { _ = await act("Atendimento encerrado.") { try await service.close(conversationId: id) } } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Com a janela de atendimento aberta, a pessoa recebe o pedido de nota de 1 a 5.")
        }
        .confirmationDialog("Excluir o contato a pedido do titular?", isPresented: $confirmDeleteContact, titleVisibility: .visible) {
            Button("Excluir contato e conversas", role: .destructive) { Task { await deleteContact() } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("O contato, as conversas, as mensagens e os arquivos são apagados. Não dá para desfazer.")
        }
        .filePreview(previewer)
        .task {
            await open()
            quickReplies = (try? await service.quickReplies()) ?? []
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                guard !Task.isCancelled else { return }
                await refreshNew()
            }
        }
    }

    // MARK: Linha do tempo

    @ViewBuilder
    private func timeline(_ d: SAConversationDetail) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 4) {
                    header(d)
                        .padding(.bottom, 6)
                    if hasMore {
                        Button { Task { await loadOlder() } } label: {
                            Group { if loadingOlder { ProgressView() } else { Text("Mensagens anteriores") } }
                                .font(.footnote.weight(.medium))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Color("ChatBubbleIn"), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Color("ChatSystemText"))
                    }
                    ForEach(items) { item in
                        SAThreadItemView(item: item) { media in openMedia(media, item) }
                            .id(item.key)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 10)
            }
            .background(Color("ChatBackground"))
            .scrollDismissesKeyboard(.interactively)
            .refreshable { await open() }
            .onChange(of: items.last?.key) { _, key in
                if let key { withAnimation { proxy.scrollTo(key, anchor: .bottom) } }
            }
            .onAppear { if let key = items.last?.key { proxy.scrollTo(key, anchor: .bottom) } }
        }
    }

    @ViewBuilder
    private func header(_ d: SAConversationDetail) -> some View {
        VStack(spacing: 3) {
            Text([d.row.channelLabel, d.contact?.phone ?? d.row.phone ?? d.row.email].compactMap { $0 }.joined(separator: " · "))
                .font(.footnote.weight(.medium))
            Text(statusLine(d)).font(.caption)
            if let u = d.user {
                Text("Usuário: \(u.name)\(u.email.map { " · \($0)" } ?? "")").font(.caption)
                let tenants = (u.tenants ?? []).compactMap { t in t.name.map { t.portal == true ? "\($0) (portal)" : $0 } }
                if !tenants.isEmpty { Text(tenants.joined(separator: ", ")).font(.caption) }
            } else if !d.row.tenants.isEmpty {
                Text("Escritórios com este celular: \(d.row.tenants.joined(separator: ", "))").font(.caption)
            }
            if let reason = d.handoffReason { Text("Motivo da passagem: \(reason)").font(.caption) }
            if let ends = d.windowEndsAt, d.row.windowOpen { Text("Janela de atendimento até \(BR.dateTime(ends, timeZone: .saoPaulo))").font(.caption) }
            if let rating = d.row.rating { Text("Nota: \(rating)\(d.ratingComment.map { " · \($0)" } ?? "")").font(.caption) }
        }
        .multilineTextAlignment(.center)
        .foregroundStyle(Color("ChatSystemText"))
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color("ChatSystem"), in: RoundedRectangle(cornerRadius: 10))
        .frame(maxWidth: 320)
    }

    private func statusLine(_ d: SAConversationDetail) -> String {
        var parts: [String] = [d.row.mode == "HUMAN" ? (d.row.assignee.map { "Com \($0.name ?? "a equipe")" } ?? "Aguardando a equipe") : "Assistente"]
        if d.row.verified { parts.append("Identidade confirmada") }
        if d.row.closed { parts.append("Encerrada") }
        return parts.joined(separator: " · ")
    }

    // MARK: Resposta

    @ViewBuilder
    private func composer(_ d: SAConversationDetail) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let blocked = d.replyBlocked {
                Text(blocked).font(.footnote).foregroundStyle(Color.statusWarning)
                if d.hasTemplates {
                    Button { showTemplates = true } label: { Label("Enviar modelo aprovado", systemImage: "text.badge.checkmark") }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("superadmin.modelo")
                }
            } else {
                SAChatComposer(text: $text, files: $files, sending: sending, acceptsFiles: d.acceptsFiles,
                               hasTemplates: d.hasTemplates, quickReplies: quickReplies,
                               onTemplates: { showTemplates = true }, onTyping: { typing($0) }, onSend: { Task { await send() } })
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(.bar)
    }

    @ViewBuilder
    private func actions(_ d: SAConversationDetail) -> some View {
        if access.canSupportReply {
            if d.row.mode != "HUMAN" || d.row.assignee == nil || d.row.waiting {
                Button { Task { _ = await act("Você assumiu a conversa.") { try await service.take(conversationId: id) } } } label: { Label("Assumir", systemImage: "person.fill.checkmark") }
            }
            if d.row.mode == "HUMAN" && d.row.assistant {
                Button { Task { _ = await act("Conversa devolvida ao assistente.") { try await service.release(conversationId: id) } } } label: { Label("Devolver ao assistente", systemImage: "sparkles") }
            }
            if !d.row.closed {
                Button(role: .destructive) { confirmClose = true } label: { DestructiveLabel("Encerrar atendimento", systemImage: "checkmark.bubble") }
            }
            Button { editingContact = true } label: { Label("Salvar contato", systemImage: "person.crop.circle.badge.plus") }
        }
        if let phone = d.contact?.number, let url = URL(string: "https://wa.me/\(phone.filter(\.isNumber))") {
            Button { openURL(url) } label: { Label("Abrir no WhatsApp", systemImage: "arrow.up.right.square") }
        }
        if access.canWrite, d.contact != nil {
            Button(role: .destructive) { confirmDeleteContact = true } label: { DestructiveLabel("Excluir contato (pedido do titular)", systemImage: "trash") }
        }
    }

    // MARK: Dados

    private func apply(_ thread: SAThread, replace: Bool) {
        detail = thread.conversation
        if replace {
            items = thread.items
            hasMore = thread.hasMore
        } else {
            items = SAThread.merge(items, adding: thread.items, updates: thread.updates)
        }
        if let s = thread.since { since = s }
        error = nil
    }

    private func open() async {
        do {
            apply(try await service.thread(id: id), replace: true)
        } catch APIError.cancelled {
        } catch {
            if detail == nil { self.error = error } else { toasts.error(error) }
        }
    }

    private func refreshNew() async {
        guard detail != nil else { return }
        let last = items.filter { !$0.isEvent }.max { $0.seqNumber < $1.seqNumber }?.seq
        guard let last else { await open(); return }
        if let t = try? await service.thread(id: id, after: last, since: since) { apply(t, replace: false) }
    }

    private func loadOlder() async {
        guard let first = items.filter({ !$0.isEvent }).min(by: { $0.seqNumber < $1.seqNumber })?.seq else { return }
        loadingOlder = true
        defer { loadingOlder = false }
        do {
            let t = try await service.thread(id: id, before: first)
            items = SAThread.merge(t.items, adding: items)
            hasMore = t.hasMore
        } catch {
            toasts.error(error)
        }
    }

    @discardableResult
    private func act(_ success: String, _ op: () async throws -> SAThread) async -> Bool {
        do {
            apply(try await op(), replace: false)
            toasts.success(success)
            return true
        } catch {
            toasts.error(error)
            return false
        }
    }

    private func typing(_ value: String) {
        guard !value.isEmpty, Date().timeIntervalSince(lastTyping) > 20 else { return }
        lastTyping = Date()
        let service = service
        let id = id
        Task { try? await service.typing(conversationId: id) }
    }

    private func send() async {
        let service = service
        let id = id
        let message = text.trimmingCharacters(in: .whitespacesAndNewlines)
        sending = true
        defer { sending = false }
        do {
            let thread: SAThread
            if let f = files.first {
                thread = try await service.sendFile(conversationId: id, fileName: f.name, data: f.data, mimeType: f.mimeType, caption: message)
            } else {
                thread = try await service.send(conversationId: id, text: message)
            }
            apply(thread, replace: false)
            text = ""
            files = []
        } catch {
            toasts.error(error)
        }
    }

    private func openMedia(_ media: SAThreadItem.Media, _ item: SAThreadItem) {
        if media.isLocation, let raw = media.url, let url = URL(string: raw) {
            openURL(url)
            return
        }
        guard let path = media.url else {
            toasts.error(media.error ?? "O arquivo não está disponível.")
            return
        }
        let service = service
        let name = media.name ?? "arquivo"
        Task { await previewer.open({ try await service.file(mediaPath: path, fallbackName: name) }, toasts: toasts) }
    }

    private func deleteContact() async {
        guard let contactId = detail?.contact?.id else { return }
        do {
            try await service.deleteContact(contactId: contactId, reason: "Pedido do titular (app iOS)")
            toasts.success("Contato excluído.")
            dismiss()
        } catch {
            toasts.error(error)
        }
    }
}

/// Mensagem no balão do WhatsApp (recebida à esquerda em branco, enviada à direita em verde) com a hora e as
/// confirmações dentro do balão; eventos ficam ao centro, como os avisos do sistema.
private struct SAThreadItemView: View {
    let item: SAThreadItem
    let onMedia: (SAThreadItem.Media) -> Void

    var body: some View {
        if item.isEvent {
            Text(item.text ?? item.action ?? "")
                .font(.caption.weight(.medium))
                .foregroundStyle(Color("ChatSystemText"))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color("ChatBubbleIn"), in: RoundedRectangle(cornerRadius: 8))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
        } else {
            HStack(alignment: .bottom, spacing: 0) {
                if !item.isInbound { Spacer(minLength: 56) }
                bubble
                if item.isInbound { Spacer(minLength: 56) }
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var bubble: some View {
        VStack(alignment: .leading, spacing: 3) {
            if !item.isInbound, let label = item.label {
                Text(label).font(.caption.weight(.semibold)).foregroundStyle(Color("ChatAccent"))
            }
            if let media = item.media {
                Button { onMedia(media) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: media.isLocation ? "mappin.and.ellipse" : media.type == "image" ? "photo" : media.type == "audio" ? "waveform" : media.type == "video" ? "film" : "doc")
                            .font(.title3)
                        Text(media.name ?? item.typeLabel ?? "Arquivo").font(.subheadline).lineLimit(2)
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                if let e = media.error, media.url == nil { Text(e).font(.caption2).foregroundStyle(Color("ChatMeta")) }
            }
            if let unsupported = item.unsupported {
                Text(unsupported.label).font(.subheadline.weight(.semibold))
                Text(unsupported.text).font(.footnote)
            } else if let text = item.text, !text.isEmpty {
                Text(text).font(.body).textSelection(.enabled)
            } else if item.template != nil {
                Text("Modelo: \(item.template ?? "")").font(.subheadline)
            }
            HStack(spacing: 4) {
                if let intent = item.intent?.nilIfBlank { Text(intent) }
                Spacer(minLength: 0)
                Text(BR.time(item.at, timeZone: .saoPaulo))
                if !item.isInbound { SAMessageStatusIcon(status: item.status, label: item.statusLabel) }
            }
            .font(.caption2)
            .foregroundStyle(Color("ChatMeta"))
            if let e = item.error { Text(e).font(.caption2).foregroundStyle(Color.statusDanger) }
        }
        .foregroundStyle(Color.primary)
        .padding(.horizontal, 10)
        .padding(.top, 6)
        .padding(.bottom, 5)
        .background(item.isInbound ? Color("ChatBubbleIn") : Color("ChatBubbleOut"), in: RoundedRectangle(cornerRadius: 14))
        .shadow(color: .black.opacity(0.08), radius: 0.5, y: 1)
    }
}

/// Confirmações do WhatsApp: relógio (na fila), ✓ enviada, ✓✓ entregue, ✓✓ azul lida e alerta quando falha.
struct SAMessageStatusIcon: View {
    let status: String?
    let label: String?

    var body: some View {
        Group {
            switch status?.lowercased() {
            case "queued", "accepted":
                Image(systemName: "clock")
            case "sent":
                Image(systemName: "checkmark")
            case "delivered":
                doubleCheck.foregroundStyle(Color("ChatMeta"))
            case "read":
                doubleCheck.foregroundStyle(Color("ChatRead"))
            case "failed":
                Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Color.statusDanger)
            default:
                EmptyView()
            }
        }
        .font(.caption2.weight(.semibold))
        .accessibilityLabel(label ?? "")
    }

    private var doubleCheck: some View {
        ZStack(alignment: .leading) {
            Image(systemName: "checkmark")
            Image(systemName: "checkmark").offset(x: 4)
        }
        .padding(.trailing, 4)
    }
}

/// Modelos aprovados do WhatsApp com os campos a preencher (retoma a conversa fora da janela).
private struct SATemplatesSheet: View {
    let conversationId: String
    let onSent: (SAThread) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var loader: Loader<[SATemplate]>?
    @State private var chosen: SATemplate?
    @State private var values: [String: String] = [:]
    @State private var sending = false

    var body: some View {
        NavigationStack {
            PlatformLoadView(loader: loader) { templates in
                Form {
                    if templates.isEmpty { Text("Nenhum modelo aprovado.").foregroundStyle(.secondary) }
                    Section("Modelo") {
                        Picker("Modelo", selection: Binding(get: { chosen?.id ?? "" }, set: { id in
                            chosen = templates.first { $0.id == id }
                            values = Dictionary((chosen?.fields ?? []).map { ($0.key, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
                        })) {
                            Text("Escolha").tag("")
                            ForEach(templates) { t in Text("\(t.name) · \(t.categoryLabel ?? t.category ?? "")").tag(t.id) }
                        }
                    }
                    if let t = chosen {
                        if let blocked = t.blocked { Section { BannerView(text: blocked, tone: .warning, systemImage: "exclamationmark.triangle") } }
                        if !t.fields.isEmpty {
                            Section("Campos") {
                                ForEach(t.fields) { f in
                                    VStack(alignment: .leading) {
                                        TextField(f.label ?? f.key, text: Binding(get: { values[f.key] ?? "" }, set: { values[f.key] = $0 }))
                                        if let hint = f.hint, hint != f.label { Text(hint).font(.caption).foregroundStyle(.secondary) }
                                    }
                                }
                            }
                        }
                        Section("Prévia") {
                            if let h = t.previewHeader { Text(h).font(.headline) }
                            Text(preview(t)).font(.subheadline)
                        }
                    }
                }
            }
            .navigationTitle("Modelo aprovado")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enviar") { Task { await send() } }
                        .disabled(chosen == nil || chosen?.blocked != nil || sending)
                }
            }
        }
        .task {
            if loader == nil {
                let service = SuperadminSupportService(client: session.client)
                let id = conversationId
                loader = Loader { try await service.templates(conversationId: id) }
            }
            await loader?.load()
        }
    }

    private func preview(_ t: SATemplate) -> String {
        var body = t.previewBody ?? ""
        for f in t.fields { body = body.replacingOccurrences(of: "{{\(f.key)}}", with: values[f.key]?.nilIfBlank ?? "{{\(f.key)}}") }
        return body
    }

    private func send() async {
        guard let t = chosen else { return }
        sending = true
        defer { sending = false }
        do {
            let thread = try await SuperadminSupportService(client: session.client).sendTemplate(conversationId: conversationId, templateId: t.id, values: values)
            onSent(thread)
            toasts.success("Modelo enviado.")
            dismiss()
        } catch {
            toasts.error(error)
        }
    }
}

private struct SAContactNameSheet: View {
    let current: String
    let onSave: (String?) async -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var running = false

    var body: some View {
        NavigationStack {
            Form {
                TextField("Nome do contato", text: $name).textContentType(.name)
                Text("Em branco, volta ao nome do perfil do WhatsApp.").font(.footnote).foregroundStyle(.secondary)
            }
            .navigationTitle("Salvar contato")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salvar") {
                        running = true
                        Task {
                            let ok = await onSave(String(name.prefix(120)).nilIfBlank)
                            running = false
                            if ok { dismiss() }
                        }
                    }
                    .disabled(running)
                    .accessibilityIdentifier("platform.salvar")
                }
            }
            .onAppear { if name.isEmpty { name = current } }
        }
        .presentationDetents([.medium])
    }
}

/// Nova conversa: um contato da agenda (contatos, usuários com celular, cadastros) ou um número digitado.
private struct SANewConversationSheet: View {
    let onOpened: (String) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var agenda: SAAgenda?
    @State private var phone = ""
    @State private var name = ""
    @State private var starting = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Celular com DDD", text: $phone).keyboardType(.phonePad).textContentType(.telephoneNumber)
                    TextField("Nome (opcional, salva o contato)", text: $name).textContentType(.name)
                    Button("Abrir conversa") { Task { await start(phone: phone, name: name) } }
                        .disabled(starting || phone.filter(\.isNumber).count < 8)
                        .accessibilityIdentifier("superadmin.abrirConversa")
                } header: {
                    Text("Número")
                } footer: {
                    Text("A primeira mensagem é um modelo aprovado do WhatsApp.")
                }
                Section("Agenda") {
                    ForEach(agenda?.contacts ?? []) { c in
                        Button {
                            if let existing = c.conversationId {
                                dismiss()
                                onOpened(existing)
                            } else if let number = c.number {
                                Task { await start(phone: number, name: c.name) }
                            }
                        } label: {
                            VStack(alignment: .leading) {
                                Text(c.name).foregroundStyle(.primary)
                                Text([c.phone, c.detail].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .disabled(c.conversationId == nil && c.number == nil)
                    }
                }
            }
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Buscar na agenda")
            .navigationTitle("Nova conversa")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } } }
            .task(id: search) {
                try? await Task.sleep(nanoseconds: 300_000_000)
                guard !Task.isCancelled else { return }
                agenda = try? await SuperadminSupportService(client: session.client).contacts(search: search)
            }
        }
    }

    private func start(phone: String, name: String) async {
        starting = true
        defer { starting = false }
        do {
            let thread = try await SuperadminSupportService(client: session.client).start(phone: phone, name: name)
            dismiss()
            onOpened(thread.conversation.row.id)
        } catch {
            toasts.error(error)
        }
    }
}

// MARK: - Barra de digitação (layout do WhatsApp para iOS)

/// "+" com anexos (Fotos e vídeos, Câmera, Documento) e os recursos do atendimento (modelos, respostas rápidas);
/// campo arredondado com o botão de emoji; à direita, a câmera sem texto ou o envio verde com texto ou anexo.
struct SAChatComposer: View {
    @Binding var text: String
    @Binding var files: [PickedFile]
    let sending: Bool
    let acceptsFiles: Bool
    let hasTemplates: Bool
    let quickReplies: [SAQuickReply]
    let onTemplates: () -> Void
    let onTyping: (String) -> Void
    let onSend: () -> Void

    @Environment(ToastCenter.self) private var toasts
    @State private var showImporter = false
    @State private var showPhotos = false
    @State private var showCamera = false
    @State private var showEmoji = false
    @State private var photoItems: [PhotosPickerItem] = []
    @FocusState private var focused: Bool

    private var canSend: Bool { !sending && (!text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !files.isEmpty) }
    private var cameraAvailable: Bool { acceptsFiles && UIImagePickerController.isSourceTypeAvailable(.camera) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            PickedFilesList(files: $files)
            HStack(alignment: .bottom, spacing: 8) {
                plusMenu
                HStack(alignment: .bottom, spacing: 4) {
                    TextField(files.isEmpty ? "Mensagem" : "Legenda (opcional)", text: $text, axis: .vertical)
                        .lineLimit(1...6)
                        .focused($focused)
                        .padding(.vertical, 8)
                        .accessibilityIdentifier("superadmin.conversa.texto")
                        .onChange(of: text) { _, value in onTyping(value) }
                    Button { showEmoji = true } label: {
                        Image(systemName: "face.smiling")
                            .font(.title3)
                            .foregroundStyle(Color("ChatMeta"))
                            .frame(width: 32, height: 36)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Emojis")
                    .accessibilityIdentifier("superadmin.conversa.emoji")
                }
                .padding(.leading, 14)
                .padding(.trailing, 4)
                .background(Color("ChatBubbleIn"), in: RoundedRectangle(cornerRadius: 20))
                .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Color(.separator), lineWidth: 0.5))
                if canSend || sending || !cameraAvailable {
                    sendButton
                } else {
                    Button { showCamera = true } label: {
                        Image(systemName: "camera")
                            .font(.title3)
                            .foregroundStyle(Color.primary)
                            .frame(width: 40, height: 40)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Câmera")
                    .accessibilityIdentifier("superadmin.conversa.camera")
                }
            }
            .animation(.easeInOut(duration: 0.15), value: canSend)
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.item], allowsMultipleSelection: false) { result in
            switch result {
            case let .success(urls):
                guard let url = urls.first else { return }
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: url) { attach(PickedFile(name: url.lastPathComponent, data: data)) }
            case let .failure(error):
                toasts.error(error)
            }
        }
        .photosPicker(isPresented: $showPhotos, selection: $photoItems, maxSelectionCount: 1, matching: .any(of: [.images, .videos]))
        .onChange(of: photoItems) { _, items in
            guard let item = items.first else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    let type = item.supportedContentTypes.first
                    attach(PickedFile(name: "foto.\(type?.preferredFilenameExtension ?? "jpg")", data: data, mimeType: type?.preferredMIMEType))
                }
                photoItems = []
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraCapture { data in
                if let data { attach(PickedFile(name: "foto.jpg", data: data, mimeType: "image/jpeg")) }
                showCamera = false
            }
            .ignoresSafeArea()
        }
        .sheet(isPresented: $showEmoji) {
            EmojiPickerSheet { emoji in text += emoji }
                .presentationDetents([.height(340), .medium])
                .presentationDragIndicator(.visible)
        }
    }

    private var plusMenu: some View {
        Menu {
            if acceptsFiles {
                Section {
                    Button { showPhotos = true } label: { Label("Fotos e vídeos", systemImage: "photo.on.rectangle") }
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button { showCamera = true } label: { Label("Câmera", systemImage: "camera") }
                    }
                    Button { showImporter = true } label: { Label("Documento", systemImage: "doc") }
                }
            }
            if hasTemplates || !quickReplies.isEmpty {
                Section {
                    if hasTemplates { Button(action: onTemplates) { Label("Modelo aprovado", systemImage: "text.badge.checkmark") } }
                    if !quickReplies.isEmpty {
                        Menu {
                            ForEach(quickReplies) { r in Button(r.shortcut) { text = r.text } }
                        } label: { Label("Respostas rápidas", systemImage: "bolt") }
                    }
                }
            }
        } label: {
            Image(systemName: "plus")
                .font(.title2)
                .foregroundStyle(Color.primary)
                .frame(width: 36, height: 40)
        }
        .disabled(!acceptsFiles && !hasTemplates && quickReplies.isEmpty)
        .accessibilityLabel("Anexar, modelo ou resposta rápida")
        .accessibilityIdentifier("superadmin.conversa.mais")
    }

    private var sendButton: some View {
        Button(action: onSend) {
            Group {
                if sending { ProgressView().tint(.white) } else { Image(systemName: "paperplane.fill").font(.body.weight(.semibold)) }
            }
            .foregroundStyle(.white)
            .frame(width: 40, height: 40)
            .background(Color("ChatAccent"), in: Circle())
        }
        .buttonStyle(.plain)
        .opacity(canSend || sending ? 1 : 0.5)
        .disabled(!canSend)
        .accessibilityLabel("Enviar")
        .accessibilityIdentifier("superadmin.conversa.enviar")
    }

    /// Um arquivo por mensagem (como o canal aceita), até 25 MB.
    private func attach(_ file: PickedFile) {
        guard file.size <= MultipartForm.maxFileBytes else {
            toasts.error("\(file.name) passa de 25 MB.")
            return
        }
        files = [file]
    }
}

/// Painel de emojis no estilo do WhatsApp, por categoria; o toque insere no texto.
struct EmojiPickerSheet: View {
    let onPick: (String) -> Void

    @State private var category = 0

    private static let categories: [(title: String, symbol: String, emojis: String)] = [
        ("Frequentes", "clock", "👍🙏😊😂❤️👏🙂😉✅🤝😃😅🎉👌💪😁🥰😍🤔🙌"),
        ("Sorrisos", "face.smiling", "😀😃😄😁😆😅🤣😂🙂🙃😉😊😇🥰😍🤩😘😗😚😙😋😛😜🤪😝🤑🤗🤭🤫🤔🤐🤨😐😑😶😏😒🙄😬😮‍💨🤥😌😔😪🤤😴😷🤒🤕🤢🤮🥵🥶🥴😵🤯🤠🥳😎🤓🧐😕😟🙁😮😯😲😳🥺😦😧😨😰😥😢😭😱😖😣😞😓😩😫🥱😤😡😠🤬"),
        ("Gestos", "hand.raised", "👋🤚🖐✋🖖👌🤌🤏✌️🤞🤟🤘🤙👈👉👆👇☝️👍👎✊👊🤛🤜👏🙌👐🤲🤝🙏✍️💅🤳💪"),
        ("Pessoas", "person", "👶🧒👦👧🧑👨👩🧓👴👵👮🕵️💂👷🤴👸👳👲🧕🤵👰🤰🤱👼🎅🤶🧑‍⚖️👨‍⚖️👩‍⚖️🧑‍💼👨‍💼👩‍💼🧑‍💻👨‍💻👩‍💻"),
        ("Objetos", "briefcase", "⚖️📄📃📑📎🖇📌📍✂️🗂📁📂🗃🗄🗒📅📆🗓📇📈📉📊📋📝✏️🖊🖋💼🏛🔍🔎🔒🔓🔑💡📞☎️📱💻⌨️🖨✉️📧📨📩📤📥📦"),
        ("Símbolos", "heart", "❤️🧡💛💚💙💜🖤🤍🤎💔❣️💕💞💓💗💖💘💝✅☑️✔️❌❎⭕️❗️❓‼️⁉️⚠️🔴🟠🟡🟢🔵🟣⚫️⚪️⭐️🌟✨🔥💯🆗🆕🆓"),
    ]

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 8)

    var body: some View {
        VStack(spacing: 0) {
            Picker("Categoria", selection: $category) {
                ForEach(Self.categories.indices, id: \.self) { i in
                    Image(systemName: Self.categories[i].symbol).tag(i).accessibilityLabel(Self.categories[i].title)
                }
            }
            .pickerStyle(.segmented)
            .padding(12)
            ScrollView {
                LazyVGrid(columns: columns, spacing: 6) {
                    ForEach(Array(Self.categories[category].emojis.map(String.init).enumerated()), id: \.offset) { _, emoji in
                        Button { onPick(emoji) } label: {
                            Text(emoji).font(.system(size: 30)).frame(maxWidth: .infinity, minHeight: 40)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
            }
        }
    }
}

/// Câmera do sistema para fotografar e anexar (o texto de permissão está no Info.plist).
struct CameraCapture: UIViewControllerRepresentable {
    let completion: (Data?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(completion: completion) }

    @MainActor
    final class Coordinator: NSObject, @preconcurrency UIImagePickerControllerDelegate, @preconcurrency UINavigationControllerDelegate {
        let completion: (Data?) -> Void
        init(completion: @escaping (Data?) -> Void) { self.completion = completion }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            let image = info[.originalImage] as? UIImage
            completion(image?.jpegData(compressionQuality: 0.85))
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { completion(nil) }
    }
}
