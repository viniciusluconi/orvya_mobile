import OrvyaKit
import SwiftUI

/// Cores do chat do Atendimento: o desenho do WhatsApp com a paleta do Orvya (pedido do dono do produto em 02/12/2026).
/// Fundo da conversa no Azul 50 da marca, balão enviado no Azul 100, recebido na superfície dos cartões, ✓✓ de lida e
/// botões de enviar e gravar no azul da marca.
enum ChatPalette {
    static let wallpaper = Color.orvyaBlue50
    static let bubbleOut = Color.orvyaBlue100
    static let bubbleIn = Color.orvyaCard
    static let meta = Color.graphite
    static let read = Color.brandPrimary
    static let accent = Color.brandPrimary
    static let action = Color.buttonPrimary
    static let system = Color.orvyaCard
}

/// Avatar do contato no Atendimento: iniciais no azul do app ou, sem nome (só o número), a silhueta.
struct ChatAvatar: View {
    let title: String
    var size: CGFloat = 52

    var body: some View {
        Group {
            if let initials = SupportText.initials(title) {
                Text(initials)
                    .font(.orvya(size: size * 0.38, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: size, height: size)
                    .background(Color.buttonPrimary, in: Circle())
            } else {
                Image(systemName: "person.fill")
                    .font(.system(size: size * 0.5))
                    .foregroundStyle(.white)
                    .frame(width: size, height: size)
                    .background(Color.orvyaIcon.opacity(0.45), in: Circle())
            }
        }
        .accessibilityHidden(true)
    }
}

/// Super Admin › Atendimento: a lista de conversas como a do WhatsApp (busca no topo, filtros em pílulas, avatar, nome,
/// última mensagem, hora e contador de não lidas no azul do app) e o botão flutuante de nova conversa. Sem a barra de
/// abas (ela atrapalharia a barra de mensagens). A lista se atualiza a cada 10 s enquanto aparece; push de mensagem nova
/// abre a conversa.
struct SupportInboxView: View {
    enum Filter: String, CaseIterable, Identifiable {
        case all, unread, waiting, mine
        var id: String { rawValue }
        var title: String {
            switch self {
            case .all: "Tudo"
            case .unread: "Não lidas"
            case .waiting: "Aguardando"
            case .mine: "Minhas"
            }
        }
    }

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.scenePhase) private var scenePhase

    @State private var state: LoadState<SupportConversationList> = .idle
    @State private var query = ""
    @State private var filter: Filter = .all
    @State private var limit = 40
    @State private var opened: String?
    @State private var newChat = false

    init() {}

    private var service: SupportInboxService { SupportInboxService(client: session.client) }
    private var userId: String? { session.me?.user.id }

    var body: some View {
        content
            .background(Color.orvyaCanvas)
            .navigationTitle("Atendimento")
            .navigationBarTitleDisplayMode(.inline)
            .orvyaSearch(text: $query, prompt: "Pesquisar nome, celular ou escritório") { Task { await load() } }
            .onChange(of: query) { _, q in if q.isEmpty { Task { await load() } } }
            .hidesTabBar(true)
            .overlay(alignment: .bottomTrailing) { newButton }
            .navigationDestination(item: $opened) { id in SupportConversationView(conversationId: id) }
            .sheet(isPresented: $newChat) {
                SupportNewConversationSheet { thread in opened = thread.conversation.id; Task { await load() } }
            }
            .task(id: scenePhase) {
                guard scenePhase == .active else { return }
                if state.value == nil { state = .loading }
                // Consulta a cada 10 s enquanto a lista aparece (o Super Admin não tem SSE).
                while !Task.isCancelled {
                    await load()
                    try? await Task.sleep(for: .seconds(10))
                }
            }
            .accessibilityIdentifier("support.inbox")
    }

    @ViewBuilder private var content: some View {
        switch state {
        case .idle, .loading:
            LoadingStateView()
        case let .failed(error):
            ErrorStateView(error: error) { await load() }
        case let .loaded(list):
            List {
                Group {
                    filters(list.counts)
                        .listRowInsets(EdgeInsets(top: 4, leading: OrvyaLayout.margin, bottom: 8, trailing: OrvyaLayout.margin))
                        .listRowBackground(Color.orvyaCanvas)
                    if !list.channel.ready {
                        BannerView(text: list.channel.reason?.nilIfBlank ?? "O WhatsApp do Orvya não está pronto para enviar mensagens.", tone: .warning)
                            .listRowInsets(EdgeInsets(top: 0, leading: OrvyaLayout.margin, bottom: 8, trailing: OrvyaLayout.margin))
                            .listRowBackground(Color.orvyaCanvas)
                    }
                    let rows = filtered(list.conversations)
                    if rows.isEmpty {
                        EmptyStateView(title: query.isEmpty ? "Nenhuma conversa" : "Nada encontrado",
                                       message: filter == .all ? nil : "Nenhuma conversa neste filtro.",
                                       systemImage: "bubble.left.and.bubble.right")
                            .listRowBackground(Color.orvyaCanvas)
                    }
                    ForEach(rows) { row in
                        Button { opened = row.id } label: { SupportConversationCell(row: row, userId: userId) }
                            .buttonStyle(RowPressStyle())
                            .listRowInsets(EdgeInsets(top: 0, leading: OrvyaLayout.margin, bottom: 0, trailing: OrvyaLayout.margin))
                            .listRowBackground(Color.orvyaCanvas)
                            .accessibilityIdentifier("support.conversa")
                    }
                    if list.more {
                        Button("Carregar mais conversas") { limit = min(limit + 40, 400); Task { await load() } }
                            .frame(maxWidth: .infinity)
                            .listRowBackground(Color.orvyaCanvas)
                    }
                    Color.clear.frame(height: 72).listRowBackground(Color.orvyaCanvas)
                }
                .listRowSeparator(.hidden)
                .listSectionSeparator(.hidden)
            }
            .listStyle(.plain)
            .orvyaCanvas()
            .refreshable { await load() }
        }
    }

    /// Filtros em pílulas, como os do WhatsApp ("Tudo", "Não lidas"…), com o contador.
    private func filters(_ counts: SupportCounts) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Filter.allCases) { f in
                    let n: Int? = switch f {
                    case .all: nil
                    case .unread: counts.unread
                    case .waiting: counts.waiting
                    case .mine: counts.mine
                    }
                    Button { filter = f } label: {
                        HStack(spacing: 4) {
                            Text(f.title)
                            if let n, n > 0 { Text("\(n)") }
                        }
                        .font(.orvya(.subheadline, weight: .medium))
                        .foregroundStyle(filter == f ? Color.brandPrimary : Color.graphite)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 32)
                        .background(filter == f ? Color.orvyaBlue100 : Color.orvyaSoft, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(filter == f ? .isSelected : [])
                }
            }
        }
    }

    private func filtered(_ rows: [SupportConversationRow]) -> [SupportConversationRow] {
        switch filter {
        case .all: rows
        case .unread: rows.filter { $0.unread > 0 }
        case .waiting: rows.filter(\.waiting)
        case .mine: rows.filter { $0.mode == "HUMAN" && $0.assignee?.id == userId }
        }
    }

    /// Nova conversa: o "+" flutuante do WhatsApp, no azul do app.
    private var newButton: some View {
        Button { newChat = true } label: {
            Image(systemName: "plus.bubble.fill")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 56, height: 56)
                .background(ChatPalette.action, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .shadow(color: .black.opacity(0.18), radius: 8, x: 0, y: 4)
        }
        .padding(.trailing, OrvyaLayout.margin)
        .padding(.bottom, 20)
        .accessibilityLabel("Nova conversa")
        .accessibilityIdentifier("support.nova")
    }

    private func load() async {
        let svc = service
        let q = query
        let l = limit
        state = await accountFetch(state) { try await svc.list(query: q, limit: l) }
    }
}

/// Linha da conversa no desenho do WhatsApp: avatar de 52 pt, nome e hora na primeira linha, a última mensagem (com ✓ se
/// foi da equipe) e o contador de não lidas na segunda, e quem atende na terceira. Divisória de 1 pt a partir do texto.
struct SupportConversationCell: View {
    let row: SupportConversationRow
    let userId: String?

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            ChatAvatar(title: row.title)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(row.title)
                        .font(.orvya(.body, weight: .semibold))
                        .foregroundStyle(Color.orvyaInk)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(SupportText.listWhen(row.lastMessageAt))
                        .font(.orvya(.caption))
                        .foregroundStyle(row.unread > 0 ? ChatPalette.accent : ChatPalette.meta)
                        .monospacedDigit()
                }
                HStack(alignment: .center, spacing: 4) {
                    if row.direction == "OUT" {
                        Image(systemName: "checkmark")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(ChatPalette.meta)
                            .accessibilityLabel("Enviada pela equipe")
                    }
                    Text(row.preview?.nilIfBlank ?? (row.closed ? "Atendimento encerrado" : " "))
                        .font(.orvya(.subheadline))
                        .foregroundStyle(ChatPalette.meta)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if row.unread > 0 {
                        Text("\(row.unread)")
                            .font(.orvya(.caption2, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .frame(minWidth: 20, minHeight: 20)
                            .background(ChatPalette.accent, in: Capsule())
                            .accessibilityLabel("\(row.unread) não lidas")
                    }
                }
                HStack(spacing: 6) {
                    Text(row.modeLabel(me: userId))
                        .foregroundStyle(row.waiting ? Color.statusWarning : ChatPalette.meta)
                    if let office = (row.tenants.first ?? row.portal.first)?.nilIfBlank {
                        Text("· \(office)").foregroundStyle(ChatPalette.meta).lineLimit(1)
                    }
                    if !row.windowOpen && row.hasInbound {
                        Image(systemName: "clock.badge.xmark")
                            .foregroundStyle(ChatPalette.meta)
                            .accessibilityLabel("Janela de 24 horas fechada")
                    }
                }
                .font(.orvya(.caption))
                .lineLimit(1)
            }
            .padding(.vertical, 12)
            .overlay(alignment: .bottom) { OrvyaDivider() }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Nova conversa: a agenda (contatos, usuários com celular e cadastros) com busca, ou o número digitado. Conversa que já
/// existe abre direto; nova começa com um modelo aprovado (regra do WhatsApp).
struct SupportNewConversationSheet: View {
    let onOpen: (SupportThread) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var name = ""
    @State private var state: LoadState<SupportAgenda> = .idle
    @State private var busy: String?

    private var service: SupportInboxService { SupportInboxService(client: session.client) }

    var body: some View {
        NavigationStack {
            List {
                Group {
                    Section {
                        FilledTextField(placeholder: "Nome ou celular com DDD", text: $query)
                            .keyboardType(.default)
                            .textInputAutocapitalization(.words)
                            .autocorrectionDisabled()
                            .accessibilityIdentifier("support.nova.busca")
                    } footer: {
                        Text("A primeira mensagem de uma conversa nova é um modelo aprovado pela Meta.")
                    }
                    if let typed = state.value?.typed {
                        Section("Número digitado") {
                            FilledTextField(placeholder: "Nome do contato (opcional)", text: $name)
                            Button { Task { await start(phone: typed.number, key: typed.number) } } label: {
                                Label("Conversar com \(typed.phone)", systemImage: "plus.bubble")
                            }
                            .disabled(busy != nil)
                        }
                    }
                    switch state {
                    case .idle, .loading:
                        HStack { Spacer(); ProgressView(); Spacer() }
                    case let .failed(error):
                        Text((error as? APIError)?.userMessage ?? "Não foi possível carregar a agenda.").foregroundStyle(Color.statusDanger)
                    case let .loaded(agenda):
                        Section("Contatos") {
                            if agenda.contacts.isEmpty { Text("Nenhum contato encontrado.").foregroundStyle(Color.graphite) }
                            ForEach(agenda.contacts) { c in
                                Button { Task { await open(c) } } label: {
                                    HStack(spacing: 12) {
                                        ChatAvatar(title: c.name, size: 40)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(c.name).foregroundStyle(Color.orvyaInk).lineLimit(1)
                                            Text([c.phone, c.detail.nilIfBlank].compactMap { $0 }.joined(separator: " · "))
                                                .font(.orvya(.footnote)).foregroundStyle(Color.graphite).lineLimit(2)
                                        }
                                        Spacer()
                                        if busy == c.id { ProgressView() }
                                    }
                                }
                                .disabled(busy != nil || (c.number == nil && c.conversationId == nil))
                            }
                        }
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .navigationTitle("Nova conversa")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { SheetCloseButton("Fechar") { dismiss() } } }
            .task(id: query) {
                try? await Task.sleep(for: .milliseconds(query.isEmpty ? 0 : 300))
                guard !Task.isCancelled else { return }
                let svc = service
                let q = query
                state = await accountFetch(state) { try await svc.agenda(query: q) }
            }
        }
    }

    private func open(_ c: SupportAgenda.Contact) async {
        if let id = c.conversationId {
            busy = c.id
            defer { busy = nil }
            do {
                let thread = try await service.thread(id: id)
                dismiss()
                onOpen(thread)
            } catch {
                toasts.error(error)
            }
        } else if let number = c.number {
            await start(phone: number, key: c.id)
        }
    }

    private func start(phone: String, key: String, name: String? = nil) async {
        busy = key
        defer { busy = nil }
        do {
            let thread = try await service.start(phone: phone, name: name ?? self.name.nilIfBlank)
            dismiss()
            onOpen(thread)
        } catch {
            toasts.error(error)
        }
    }
}
