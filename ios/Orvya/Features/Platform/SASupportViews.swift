import OrvyaKit
import SwiftUI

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
                    if let c = list.counts {
                        Section {
                            PlatformStatGrid(tiles: [("Aguardando a equipe", BR.integer(c.waiting), .warning), ("Comigo", BR.integer(c.mine), .info),
                                                     ("Não lidas", BR.integer(c.unread), .danger), ("Pedem atenção", BR.integer(c.attention), .neutral)])
                                .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                        }
                    }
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
                                .accessibilityIdentifier("superadmin.conversa.\(c.id)")
                        }
                    } footer: {
                        if list.more { Text("Refine a busca para ver conversas mais antigas.") }
                    }
                }
                .listStyle(.insetGrouped)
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

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            AvatarView(name: conversation.title, size: 36)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(conversation.title).font(.headline).lineLimit(1)
                    Spacer()
                    if let at = conversation.lastMessageAt { Text(BR.relative(at)).font(.caption).foregroundStyle(.secondary) }
                }
                if let preview = conversation.preview {
                    Text("\(conversation.direction == "OUT" ? "Você: " : "")\(preview)").font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                }
                HStack(spacing: 6) {
                    StatusBadge(text: conversation.channelLabel)
                    if conversation.waiting { StatusBadge(text: "Aguardando", tone: .warning) }
                    else if conversation.mode == "AI" && conversation.assistant { StatusBadge(text: "Assistente", tone: .ai) }
                    if let a = conversation.assignee?.name { Text(a).font(.caption).foregroundStyle(.secondary) }
                    if conversation.closed { StatusBadge(text: "Encerrada") }
                    Spacer()
                    if conversation.unread > 0 {
                        Text("\(conversation.unread)").font(.caption2.weight(.bold)).foregroundStyle(.white)
                            .padding(.horizontal, 6).padding(.vertical, 2).background(Color.statusDanger, in: Capsule())
                            .accessibilityLabel("\(conversation.unread) não lida(s)")
                    }
                }
                if !conversation.tenants.isEmpty || !conversation.portal.isEmpty {
                    Text(conversation.tenants.isEmpty ? "Cliente do portal: \(conversation.portal.joined(separator: ", "))" : conversation.tenants.joined(separator: ", "))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
        .padding(.vertical, 2)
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
                    Menu { actions(d) } label: { Label("Ações", systemImage: "ellipsis.circle") }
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
            List {
                Section { header(d) }
                if hasMore {
                    Button { Task { await loadOlder() } } label: {
                        HStack { Spacer(); if loadingOlder { ProgressView() } else { Text("Mensagens anteriores") }; Spacer() }
                    }
                }
                ForEach(items) { item in
                    SAThreadItemView(item: item) { media in openMedia(media, item) }
                        .listRowSeparator(.hidden)
                        .id(item.key)
                }
            }
            .listStyle(.plain)
            .refreshable { await open() }
            .onChange(of: items.last?.key) { _, key in
                if let key { withAnimation { proxy.scrollTo(key, anchor: .bottom) } }
            }
            .onAppear { if let key = items.last?.key { proxy.scrollTo(key, anchor: .bottom) } }
        }
    }

    @ViewBuilder
    private func header(_ d: SAConversationDetail) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text([d.row.channelLabel, d.contact?.phone ?? d.row.phone ?? d.row.email].compactMap { $0 }.joined(separator: " · ")).font(.subheadline)
            if let u = d.user {
                Text("Usuário: \(u.name)\(u.email.map { " · \($0)" } ?? "")").font(.caption).foregroundStyle(.secondary)
                let tenants = (u.tenants ?? []).compactMap { t in t.name.map { t.portal == true ? "\($0) (portal)" : $0 } }
                if !tenants.isEmpty { Text(tenants.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary) }
            } else if !d.row.tenants.isEmpty {
                Text("Escritórios com este celular: \(d.row.tenants.joined(separator: ", "))").font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 6) {
                StatusBadge(text: d.row.mode == "HUMAN" ? (d.row.assignee.map { "Com \($0.name ?? "a equipe")" } ?? "Aguardando a equipe") : "Assistente", tone: d.row.mode == "HUMAN" ? .info : .ai)
                if d.row.verified { StatusBadge(text: "Identidade confirmada", tone: .success) }
                if d.row.closed { StatusBadge(text: "Encerrada") }
            }
            if let reason = d.handoffReason { Text("Motivo da passagem: \(reason)").font(.caption).foregroundStyle(.secondary) }
            if let ends = d.windowEndsAt, d.row.windowOpen { Text("Janela de atendimento até \(BR.dateTime(ends, timeZone: .saoPaulo))").font(.caption).foregroundStyle(.secondary) }
            if let rating = d.row.rating { Text("Nota: \(rating)\(d.ratingComment.map { " · \($0)" } ?? "")").font(.caption).foregroundStyle(.secondary) }
        }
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
                PickedFilesList(files: $files)
                HStack(alignment: .bottom, spacing: 8) {
                    if d.acceptsFiles {
                        AttachmentPicker(files: $files, maxFiles: 1, label: "Anexar arquivo")
                            .labelStyle(.iconOnly)
                            .font(.title2)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    if d.hasTemplates || !quickReplies.isEmpty {
                        Menu {
                            if d.hasTemplates { Button { showTemplates = true } label: { Label("Modelo aprovado", systemImage: "text.badge.checkmark") } }
                            if !quickReplies.isEmpty {
                                Menu("Respostas rápidas") {
                                    ForEach(quickReplies) { r in Button(r.shortcut) { text = r.text } }
                                }
                            }
                        } label: {
                            Image(systemName: "plus.circle").font(.title2)
                        }
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityLabel("Modelo ou resposta rápida")
                        .accessibilityIdentifier("superadmin.conversa.mais")
                    }
                    TextField(files.isEmpty ? "Mensagem" : "Legenda (opcional)", text: $text, axis: .vertical)
                        .lineLimit(1...5)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("superadmin.conversa.texto")
                        .onChange(of: text) { _, value in typing(value) }
                    Button { Task { await send() } } label: {
                        if sending { ProgressView() } else { Image(systemName: "paperplane.fill").font(.title2) }
                    }
                    .frame(minWidth: 44, minHeight: 44)
                    .disabled(sending || (text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && files.isEmpty))
                    .accessibilityLabel("Enviar")
                    .accessibilityIdentifier("superadmin.conversa.enviar")
                }
            }
        }
        .padding(.horizontal)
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

/// Mensagem (recebida à esquerda, enviada à direita) ou evento (ao centro).
private struct SAThreadItemView: View {
    let item: SAThreadItem
    let onMedia: (SAThreadItem.Media) -> Void

    var body: some View {
        if item.isEvent {
            Text(item.text ?? item.action ?? "")
                .font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)
        } else {
            HStack {
                if !item.isInbound { Spacer(minLength: 40) }
                VStack(alignment: item.isInbound ? .leading : .trailing, spacing: 4) {
                    if !item.isInbound, let label = item.label { Text(label).font(.caption2).foregroundStyle(.secondary) }
                    VStack(alignment: .leading, spacing: 6) {
                        if let media = item.media {
                            Button { onMedia(media) } label: {
                                Label(media.name ?? item.typeLabel ?? "Arquivo", systemImage: media.isLocation ? "mappin.and.ellipse" : media.type == "image" ? "photo" : media.type == "audio" ? "waveform" : media.type == "video" ? "film" : "doc")
                            }
                            .buttonStyle(.borderless)
                            if let e = media.error, media.url == nil { Text(e).font(.caption2).foregroundStyle(.secondary) }
                        }
                        if let unsupported = item.unsupported {
                            Text(unsupported.label).font(.subheadline.weight(.semibold))
                            Text(unsupported.text).font(.caption)
                        } else if let text = item.text, !text.isEmpty {
                            Text(text).textSelection(.enabled)
                        } else if item.template != nil {
                            Text("Modelo: \(item.template ?? "")").font(.subheadline)
                        }
                    }
                    .padding(10)
                    .background(item.isInbound ? Color(.secondarySystemBackground) : Color.buttonPrimary.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
                    Text([BR.time(item.at, timeZone: .saoPaulo), item.statusLabel, item.intent].compactMap { $0?.nilIfBlank }.joined(separator: " · "))
                        .font(.caption2).foregroundStyle(.secondary)
                    if let e = item.error { Text(e).font(.caption2).foregroundStyle(Color.statusDanger) }
                }
                if item.isInbound { Spacer(minLength: 40) }
            }
            .accessibilityElement(children: .combine)
        }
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
