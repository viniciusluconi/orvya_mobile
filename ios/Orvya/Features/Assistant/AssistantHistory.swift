import Observation
import OrvyaKit
import SwiftUI

/// Conversas guardadas da pessoa (só ela as vê): busca no título e nas mensagens, fixar, renomear e excluir. Agrupadas
/// como no web: Fixadas, Hoje, Ontem, Últimos 7 dias, Últimos 30 dias e Mais antigas.
@MainActor
@Observable
final class AssistantHistoryModel {
    private(set) var chats: [CaptainChat]?
    private(set) var error: Error?
    private(set) var isLoading = false
    var search = ""
    private(set) var query = ""

    // Diálogos.
    var renaming: CaptainChat?
    var renameText = ""
    var deleting: CaptainChat?

    let service: CaptainService
    @ObservationIgnored private var generation = 0

    init(client: APIClient) {
        service = CaptainService(client: client)
    }

    struct ChatGroup: Identifiable {
        let label: String
        let chats: [CaptainChat]
        var id: String { label }
    }

    func load() async {
        generation += 1
        let gen = generation
        isLoading = true
        defer { if gen == generation { isLoading = false } }
        do {
            let list = try await service.chats(query: query.nilIfBlank)
            guard gen == generation else { return }
            chats = list
            error = nil
        } catch APIError.cancelled {
        } catch is CancellationError {
        } catch {
            guard gen == generation else { return }
            if chats == nil { self.error = error }
        }
    }

    /// Aplica a busca digitada (com uma pequena espera, chamada pela tela).
    func commitSearch() async {
        let trimmed = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed != query else { return }
        query = trimmed
        await load()
    }

    func groups(timeZone: TimeZone, now: Date = Date()) -> [ChatGroup] {
        guard let chats else { return [] }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let today = cal.startOfDay(for: now)
        let day: TimeInterval = 86_400
        var out: [ChatGroup] = []
        var order: [String] = []
        var buckets: [String: [CaptainChat]] = [:]
        for chat in chats {
            let at = chat.lastMessageAt ?? chat.createdAt ?? .distantPast
            let label: String
            if chat.pinned {
                label = "Fixadas"
            } else if at >= today {
                label = "Hoje"
            } else if at >= today.addingTimeInterval(-day) {
                label = "Ontem"
            } else if at >= today.addingTimeInterval(-7 * day) {
                label = "Últimos 7 dias"
            } else if at >= today.addingTimeInterval(-30 * day) {
                label = "Últimos 30 dias"
            } else {
                label = "Mais antigas"
            }
            if buckets[label] == nil { order.append(label) }
            buckets[label, default: []].append(chat)
        }
        for label in order {
            out.append(ChatGroup(label: label, chats: buckets[label] ?? []))
        }
        return out
    }

    func startRename(_ chat: CaptainChat) {
        renameText = chat.title
        renaming = chat
    }

    func rename(_ chat: CaptainChat) async throws {
        let title = String(renameText.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120))
        guard !title.isEmpty, title != chat.title else { return }
        let updated = try await service.updateChat(id: chat.id, title: title)
        if let i = chats?.firstIndex(where: { $0.id == chat.id }) { chats?[i] = updated }
    }

    func togglePin(_ chat: CaptainChat) async throws {
        _ = try await service.updateChat(id: chat.id, pinned: !chat.pinned)
        await load()
    }

    func remove(_ chat: CaptainChat) async throws {
        try await service.removeChat(id: chat.id)
        chats?.removeAll { $0.id == chat.id }
    }
}

/// Linha de uma conversa guardada: título, quando foi e o alfinete das fixadas.
struct AssistantChatRow: View {
    let chat: CaptainChat
    let timeZone: TimeZone

    var body: some View {
        HStack(spacing: OSpace.md) {
            IconView(.commentAlt, size: 16)
                .foregroundStyle(Color.oTextMuted)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 3) {
                Text(chat.title)
                    .font(.oCallout)
                    .foregroundStyle(Color.oText)
                    .lineLimit(2)
                if let at = chat.lastMessageAt ?? chat.createdAt {
                    Text(BR.dateTime(at, timeZone: timeZone))
                        .font(.oCaption)
                        .monospacedDigit()
                        .foregroundStyle(Color.oTextMuted)
                }
            }
            Spacer(minLength: OSpace.sm)
            if chat.pinned {
                IconView(.pin, size: 14)
                    .foregroundStyle(Color.oTextMuted)
                    .accessibilityLabel("Fixada")
            }
            OChevron()
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Linhas das conversas agrupadas, para dentro de uma `List`: tocar abre a conversa (empilhada na seção); arrastar e o
/// toque longo fixam, renomeiam e excluem.
struct AssistantHistoryRows: View {
    let history: AssistantHistoryModel
    let timeZone: TimeZone
    let open: (CaptainChat) -> Void
    @Environment(ToastCenter.self) private var toasts

    var body: some View {
        ForEach(history.groups(timeZone: timeZone)) { group in
            Section {
                ForEach(group.chats) { chat in
                    Button { open(chat) } label: {
                        AssistantChatRow(chat: chat, timeZone: timeZone)
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets(top: 0, leading: OSpace.page, bottom: 0, trailing: OSpace.page))
                    .listRowBackground(Color.oBackground)
                    .listRowSeparatorTint(Color.oBorderSubtle)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button { history.deleting = chat } label: { Label { Text("Excluir") } icon: { Image(OIcon.trashAlt) } }
                            .tint(Color.oDanger)
                        Button { history.startRename(chat) } label: { Label { Text("Renomear") } icon: { Image(OIcon.edit) } }
                            .tint(Color.oTextMuted)
                    }
                    .swipeActions(edge: .leading, allowsFullSwipe: true) {
                        Button { pin(chat) } label: { Label { Text(chat.pinned ? "Desafixar" : "Fixar") } icon: { Image(OIcon.pin) } }
                            .tint(Color.oPrimary)
                    }
                    .contextMenu {
                        Button { pin(chat) } label: { Label(chat.pinned ? "Desafixar" : "Fixar", icon: .pin) }
                        Button { history.startRename(chat) } label: { Label("Renomear", icon: .edit) }
                        Button(role: .destructive) { history.deleting = chat } label: { Label("Excluir", icon: .trashAlt) }
                    }
                    .accessibilityIdentifier("assistant.history.chat")
                }
            } header: {
                Text(group.label)
                    .oOverlineText()
                    .padding(.horizontal, OSpace.page)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .listRowInsets(EdgeInsets())
            }
        }
    }

    private func pin(_ chat: CaptainChat) {
        Task {
            do {
                try await history.togglePin(chat)
                toasts.success(chat.pinned ? "Conversa desafixada." : "Conversa fixada.")
            } catch {
                toasts.error(error)
            }
        }
    }
}

/// Diálogos de renomear e excluir das conversas guardadas.
struct AssistantHistoryDialogs: ViewModifier {
    @Bindable var history: AssistantHistoryModel
    @Environment(ToastCenter.self) private var toasts

    func body(content: Content) -> some View {
        content
            .alert("Renomear conversa", isPresented: isPresent($history.renaming)) {
                TextField("Nome da conversa", text: $history.renameText)
                Button("Salvar") {
                    if let chat = history.renaming { rename(chat) }
                }
                Button("Cancelar", role: .cancel) {}
            }
            .confirmationDialog("Excluir conversa?", isPresented: isPresent($history.deleting), titleVisibility: .visible,
                                presenting: history.deleting) { chat in
                Button("Excluir", role: .destructive) { remove(chat) }
                Button("Cancelar", role: .cancel) {}
            } message: { _ in
                Text("A conversa e os arquivos enviados nela saem do Orvya. Não é possível desfazer.")
            }
    }

    private func rename(_ chat: CaptainChat) {
        Task {
            do {
                try await history.rename(chat)
            } catch {
                toasts.error(error)
            }
        }
    }

    private func remove(_ chat: CaptainChat) {
        Task {
            do {
                try await history.remove(chat)
                toasts.success("Conversa excluída.")
            } catch {
                toasts.error(error)
            }
        }
    }
}

/// Todas as conversas numa folha (aberta pelo menu do topo quando uma conversa está na tela).
struct AssistantHistorySheet: View {
    let open: (CaptainChat) -> Void
    let newChat: () -> Void
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var history: AssistantHistoryModel?

    var body: some View {
        NavigationStack {
            Group {
                if let history {
                    AssistantHistoryList(history: history, timeZone: session.me?.timeZone ?? .current) { chat in
                        dismiss()
                        open(chat)
                    }
                } else {
                    OLoadingView()
                }
            }
            .oScreenBackground()
            .navigationTitle("Conversas")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fechar") { dismiss() }.foregroundStyle(Color.oTextMuted)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                        newChat()
                    } label: {
                        Label("Novo chat", icon: .penToSquare)
                    }
                    .accessibilityIdentifier("assistant.history.new")
                }
            }
        }
        .task {
            if history == nil { history = AssistantHistoryModel(client: session.client) }
        }
    }
}

/// Lista completa das conversas com a busca (folha).
private struct AssistantHistoryList: View {
    @Bindable var history: AssistantHistoryModel
    let timeZone: TimeZone
    let open: (CaptainChat) -> Void

    var body: some View {
        List {
            OSearchField(text: $history.search, placeholder: "Pesquise no seu histórico", identifier: "assistant.history.search") {
                Task { await history.commitSearch() }
            }
            .listRowInsets(EdgeInsets(top: OSpace.sm, leading: OSpace.page, bottom: OSpace.sm, trailing: OSpace.page))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.oBackground)
            AssistantHistoryContent(history: history, timeZone: timeZone, open: open)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .refreshable { await history.load() }
        .task { if history.chats == nil { await history.load() } }
        .task(id: history.search) {
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            await history.commitSearch()
        }
        .modifier(AssistantHistoryDialogs(history: history))
    }
}

/// Estados da lista de conversas (carregando, erro, vazio) e as linhas, para dentro de uma `List`.
struct AssistantHistoryContent: View {
    let history: AssistantHistoryModel
    let timeZone: TimeZone
    let open: (CaptainChat) -> Void

    var body: some View {
        if let chats = history.chats {
            if chats.isEmpty {
                Text(history.query.isEmpty
                     ? "Suas conversas com o Assistente aparecem aqui. Só você as vê."
                     : "Nenhuma conversa com “\(history.query)”.")
                    .font(.oSubheadline)
                    .foregroundStyle(Color.oTextMuted)
                    .padding(.vertical, OSpace.lg)
                    .listRowInsets(EdgeInsets(top: 0, leading: OSpace.page, bottom: 0, trailing: OSpace.page))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.oBackground)
            } else {
                AssistantHistoryRows(history: history, timeZone: timeZone, open: open)
            }
        } else if let error = history.error {
            OErrorState(error: error) { await history.load() }
                .frame(minHeight: 240)
                .listRowSeparator(.hidden)
                .listRowBackground(Color.oBackground)
        } else {
            OSkeletonList(rows: 4)
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .listRowBackground(Color.oBackground)
        }
    }
}
