import OrvyaKit
import SwiftUI

/// Uma conversa aberta a partir da lista (existente) ou nova (com o rascunho do item citado).
struct CaptainChatTarget: Hashable, Identifiable {
    let id = UUID()
    let chat: CaptainChat?
    let draft: CaptainDraft?
}

/// "Conversas": as conversas guardadas do Assistente, numa folha sobre o chat (fixadas primeiro, busca, fixar, renomear e
/// excluir). Tocar numa conversa fecha a folha e a abre no chat, no lugar da atual; "Nova conversa" recomeça em branco.
/// No topo, os créditos do Assistente do mês (para todos, como o saldo do web); para os administradores, no fim, onde se
/// configura o Assistente (no computador).
struct CaptainHomeView: View {
    var currentChatId: String?
    let onPick: (CaptainChat) -> Void
    let onNew: () -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss

    @State private var chats: [CaptainChat]?
    @State private var loadError: Error?
    @State private var searchText = ""
    @State private var query = ""
    @State private var renaming: CaptainChat?
    @State private var newTitle = ""
    @State private var deleting: CaptainChat?

    private var service: CaptainService { CaptainService(client: session.client) }
    private var isAdmin: Bool { session.member?.isAdmin == true }
    private var tz: TimeZone { session.me?.timeZone ?? .saoPaulo }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Conversas")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Fechar") { dismiss() } }.orvyaHeaderTint() }
                    ToolbarItem(placement: .topBarTrailing) { Group {
                        Button(action: onNew) {
                            Label("Nova conversa", systemImage: "square.and.pencil")
                        }
                        .accessibilityIdentifier("captain.historico.nova")
                    }.orvyaHeaderTint() }
                }
                .task(id: query) { await load() }
                .task(id: searchText) {
                    try? await Task.sleep(nanoseconds: 350_000_000)
                    guard !Task.isCancelled else { return }
                    let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
                    if trimmed != query { query = trimmed }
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
                if let status = CaptainStore.shared.status {
                    Section {
                        if let credits = status.credits, credits.total > 0 {
                            creditsRow(credits, reason: status.reason)
                                .listRowSeparator(.hidden)
                        } else if !status.canChat, let reason = status.reason {
                            BannerView(text: reason, tone: .warning, systemImage: "exclamationmark.triangle")
                                .listRowSeparator(.hidden)
                        }
                    }
                }
                if items.isEmpty {
                    Section {
                        EmptyStateView(title: query.isEmpty ? "Nenhuma conversa ainda" : "Nenhuma conversa encontrada",
                                       message: query.isEmpty ? "Pergunte sobre prazos, processos e publicações, ou peça uma minuta. Cite itens com @." : nil,
                                       systemImage: "bubble.left.and.text.bubble.right")
                            .listRowSeparator(.hidden)
                        if query.isEmpty {
                            Button("Nova conversa", action: onNew)
                                .buttonStyle(.orvyaPrimary)
                                .frame(maxWidth: 260)
                                .frame(maxWidth: .infinity)
                                .listRowSeparator(.hidden)
                        }
                    }
                } else {
                    Section {
                        ForEach(items) { c in
                            Button { onPick(c) } label: { row(c) }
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
                                Text("Configurar o Assistente no computador")
                                    .font(.orvya(.subheadline, weight: .medium))
                                    .foregroundStyle(Color.orvyaInk)
                                Text("Base de conhecimento, assistentes, ferramentas e preferências ficam no Orvya pelo computador, em Configurações › Assistente.")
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

    /// Créditos do Assistente no mês: "X de Y créditos usados neste mês", a barra (azul; amarela quando acabando; vermelha
    /// quando acabou) e como funcionam (cada pergunta gasta conforme o trabalho; voltam no dia 1º) ou, sem créditos, o
    /// motivo. A 2.6.0 do web não vende créditos extras: o administrador só define um teto, pelo computador.
    private func creditsRow(_ credits: CaptainCredits, reason: String?) -> some View {
        let tint: Color = credits.blocked ? .statusDanger : credits.low ? .statusWarning : .captainAction
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: credits.blocked ? "bolt.slash.fill" : "bolt.fill")
                    .font(.orvya(.footnote))
                    .foregroundStyle(tint)
                    .accessibilityHidden(true)
                Text("\(CaptainCredits.format(credits.used)) de \(CaptainCredits.label(credits.total)) usados neste mês")
                    .font(.orvya(.subheadline, weight: .medium).monospacedDigit())
                    .foregroundStyle(Color.orvyaInk)
            }
            ProgressView(value: min(1, credits.used / max(1, credits.total)))
                .tint(tint)
            Text(credits.blocked
                 ? (reason ?? "Os créditos do Assistente deste mês acabaram. Eles voltam no dia 1º do próximo mês.")
                 : credits.low
                 ? "Restam \(CaptainCredits.label(credits.left)). Quando acabarem, o Assistente volta a responder no dia 1º."
                 : "Cada pergunta gasta créditos conforme o tamanho do trabalho. Eles voltam no dia 1º de cada mês.")
                .font(.orvya(.caption))
                .foregroundStyle(credits.blocked ? Color.statusDanger : Color.graphite)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("captain.creditos")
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
            // A conversa aberta no chat agora.
            if c.id == currentChatId {
                Image(systemName: "checkmark")
                    .font(.orvya(.subheadline, weight: .semibold))
                    .foregroundStyle(Color.captainAccent)
                    .accessibilityLabel("Aberta")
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
