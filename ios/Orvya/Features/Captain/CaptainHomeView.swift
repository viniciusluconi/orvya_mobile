import OrvyaKit
import SwiftUI

/// Uma conversa aberta a partir da lista (existente) ou nova (com o rascunho do item citado).
struct CaptainChatTarget: Hashable, Identifiable {
    let id = UUID()
    let chat: CaptainChat?
    let draft: CaptainDraft?
}

/// Captain: as conversas da pessoa (fixadas primeiro, busca, renomear, fixar e excluir) e a conversa nova. Aberto pelo
/// botão do topo das abas, pelo Menu e pelo "Perguntar ao Captain" dos detalhes (que já abre a conversa nova com o item).
struct CaptainHomeView: View {
    let draft: CaptainDraft?

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts

    @State private var chats: [CaptainChat]?
    @State private var loadError: Error?
    @State private var searchText = ""
    @State private var query = ""
    @State private var target: CaptainChatTarget?
    @State private var openedDraft = false
    @State private var renaming: CaptainChat?
    @State private var newTitle = ""
    @State private var deleting: CaptainChat?
    @State private var account: CaptainAccountView?

    private var service: CaptainService { CaptainService(client: session.client) }
    private var isAdmin: Bool { session.member?.isAdmin == true }
    private var tz: TimeZone { session.me?.timeZone ?? .saoPaulo }

    var body: some View {
        content
            .navigationTitle("Captain")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // O logotipo do Captain com o selo Beta no título, como a página do chat do web.
                ToolbarItem(placement: .principal) { CaptainLogo(beta: true) }
                ToolbarItem(placement: .topBarTrailing) { Group {
                    Button { target = CaptainChatTarget(chat: nil, draft: nil) } label: {
                        Label("Nova conversa", systemImage: "square.and.pencil")
                    }
                    .accessibilityIdentifier("captain.nova")
                }.orvyaHeaderTint() }
            }
            .navigationDestination(item: $target) { t in
                CaptainConversationView(chat: t.chat, draft: t.draft) { changed in
                    upsert(changed)
                }
            }
            .task(id: query) { await load() }
            .task(id: searchText) {
                try? await Task.sleep(nanoseconds: 350_000_000)
                guard !Task.isCancelled else { return }
                let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed != query { query = trimmed }
            }
            .task {
                if isAdmin { account = try? await service.account() }
            }
            .onAppear {
                // "Perguntar ao Captain": a conversa nova abre já com o item citado (uma vez; ao voltar, fica a lista).
                if let draft, !openedDraft {
                    openedDraft = true
                    target = CaptainChatTarget(chat: nil, draft: draft)
                }
            }
            .alert("Renomear conversa", isPresented: isPresent($renaming)) {
                TextField("Título", text: $newTitle)
                Button("Salvar") { if let c = renaming { Task { await rename(c) } } }
                Button("Cancelar", role: .cancel) {}
            }
            .confirmationDialog("Excluir conversa?", isPresented: isPresent($deleting), titleVisibility: .visible, presenting: deleting) { c in
                Button("Excluir", role: .destructive) { Task { await remove(c) } }
                Button("Cancelar", role: .cancel) {}
            } message: { _ in
                Text("A conversa e os arquivos enviados nela saem do Orvya. Não é possível desfazer.")
            }
    }

    @ViewBuilder private var content: some View {
        if let chats {
            list(chats)
        } else if let loadError {
            ErrorStateView(error: loadError) { await load() }
        } else {
            LoadingStateView(message: "Carregando conversas…")
        }
    }

    private func list(_ items: [CaptainChat]) -> some View {
        List {
            Group {
                Section {
                    if let status = CaptainStore.shared.status, !status.canChat, let reason = status.reason {
                        BannerView(text: reason, tone: .warning, systemImage: "exclamationmark.triangle")
                            .listRowSeparator(.hidden)
                    }
                    if let usage = account?.usage, usage.includedActions > 0 {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(BR.integer(usage.actions)) de \(BR.integer(usage.includedActions)) respostas do mês")
                                .font(.orvya(.subheadline, weight: .medium))
                                .foregroundStyle(Color.orvyaInk)
                            ProgressView(value: min(1, Double(usage.actions) / Double(max(1, usage.includedActions))))
                                .tint(usage.actions >= usage.includedActions ? Color.statusDanger : Color.brandPrimary)
                            Text(usage.actions >= usage.includedActions
                                 ? "A franquia do mês acabou. Respostas extras são contratadas no Orvya, pelo computador."
                                 : "Parte da franquia fica reservada à triagem automática das publicações. Respostas extras são contratadas no Orvya, pelo computador.")
                                .font(.orvya(.caption))
                                .foregroundStyle(Color.graphite)
                        }
                        .accessibilityElement(children: .combine)
                        .listRowSeparator(.hidden)
                    }
                }
                if items.isEmpty {
                    Section {
                        EmptyStateView(title: query.isEmpty ? "Nenhuma conversa ainda" : "Nenhuma conversa encontrada",
                                       message: query.isEmpty ? "Pergunte sobre prazos, processos e publicações, ou peça uma minuta. Cite itens com @." : nil,
                                       systemImage: "bubble.left.and.text.bubble.right")
                            .listRowSeparator(.hidden)
                        if query.isEmpty {
                            Button("Nova conversa") { target = CaptainChatTarget(chat: nil, draft: nil) }
                                .buttonStyle(.orvyaPrimary)
                                .frame(maxWidth: 260)
                                .frame(maxWidth: .infinity)
                                .listRowSeparator(.hidden)
                        }
                    }
                } else {
                    Section {
                        ForEach(items) { c in
                            Button { target = CaptainChatTarget(chat: c, draft: nil) } label: { row(c) }
                                .buttonStyle(RowPressStyle())
                                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                    Button { deleting = c } label: { Label("Excluir", systemImage: OrvyaIcon.delete) }
                                        .tint(Color.statusDanger)
                                    Button { newTitle = c.title; renaming = c } label: { Label("Renomear", systemImage: "pencil") }
                                        .tint(.gray)
                                }
                                .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                    Button { Task { await togglePin(c) } } label: { Label(c.pinned ? "Desafixar" : "Fixar", systemImage: c.pinned ? "pin.slash" : "pin") }
                                        .tint(Color.brandPrimary)
                                }
                                .contextMenu {
                                    Button { Task { await togglePin(c) } } label: { Label(c.pinned ? "Desafixar" : "Fixar", systemImage: c.pinned ? "pin.slash" : "pin") }
                                    Button { newTitle = c.title; renaming = c } label: { Label("Renomear", systemImage: "pencil") }
                                    Button(role: .destructive) { deleting = c } label: { DestructiveLabel("Excluir", systemImage: OrvyaIcon.delete) }
                                }
                                .accessibilityIdentifier("captain.conversa")
                        }
                    }
                }
                if isAdmin {
                    Section {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Configurar o Captain no computador")
                                    .font(.orvya(.subheadline, weight: .medium))
                                    .foregroundStyle(Color.orvyaInk)
                                Text("Base de conhecimento, assistentes, ferramentas e preferências ficam no Orvya pelo computador, em Configurações › Captain.")
                                    .font(.orvya(.caption))
                                    .foregroundStyle(Color.graphite)
                            }
                        } icon: {
                            Image(systemName: "desktopcomputer").foregroundStyle(Color.orvyaIcon)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("captain.configurar")
                    }
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .listStyle(.plain)
        .orvyaSearch(text: $searchText, prompt: "Buscar conversas") { query = searchText.trimmingCharacters(in: .whitespacesAndNewlines) }
        .refreshable { await load() }
        .accessibilityIdentifier("captain.lista")
    }

    private func row(_ c: CaptainChat) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(c.title)
                    .font(.orvya(.body))
                    .foregroundStyle(Color.orvyaInk)
                    .lineLimit(2)
                if let at = c.lastMessageAt ?? c.createdAt {
                    Text(BR.dateTime(at, timeZone: tz))
                        .font(.orvya(.caption).monospacedDigit())
                        .foregroundStyle(Color.graphite)
                }
            }
            Spacer(minLength: 8)
            if c.pinned {
                Image(systemName: "pin.fill")
                    .font(.orvya(.footnote))
                    .foregroundStyle(Color.graphite)
                    .accessibilityLabel("Fixada")
            }
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    // MARK: Dados

    private func load() async {
        do {
            chats = try await service.chats(query: query.isEmpty ? nil : query)
            loadError = nil
        } catch APIError.cancelled {
        } catch {
            if chats == nil { loadError = error } else { toasts.error(error) }
        }
    }

    /// Conversa nova ou com título novo vinda da tela da conversa.
    private func upsert(_ c: CaptainChat) {
        guard var list = chats else { return }
        if let i = list.firstIndex(where: { $0.id == c.id }) { list[i] = c } else { list.insert(c, at: list.firstIndex(where: { !$0.pinned }) ?? list.count) }
        chats = list
    }

    private func rename(_ c: CaptainChat) async {
        let title = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title != c.title else { return }
        do {
            upsert(try await service.updateChat(id: c.id, title: String(title.prefix(120))))
        } catch {
            toasts.error(error)
        }
    }

    private func togglePin(_ c: CaptainChat) async {
        do {
            _ = try await service.updateChat(id: c.id, pinned: !c.pinned)
            await load()
        } catch {
            toasts.error(error)
        }
    }

    private func remove(_ c: CaptainChat) async {
        do {
            try await service.removeChat(id: c.id)
            chats?.removeAll { $0.id == c.id }
            toasts.success("Conversa excluída.")
        } catch {
            toasts.error(error)
        }
    }
}
