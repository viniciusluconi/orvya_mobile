import OrvyaKit
import SwiftUI

/// Raiz da seção "Assistente" (o Captain do web), no jeito dos apps de chat: a conversa nova em destaque ("Como posso
/// ajudar?", as sugestões e as habilidades, a caixa de mensagem embaixo) e, logo abaixo, o histórico das conversas com a
/// busca (tocar abre a conversa; arrastar ou o toque longo fixam, renomeiam e excluem). Enviada a primeira mensagem, a
/// conversa continua aqui mesmo; o ⋮ do topo traz "Novo chat", as conversas e as habilidades.
struct AssistantScreen: View {
    @Environment(SessionStore.self) private var session
    @State private var model: AssistantChatModel?
    @State private var history: AssistantHistoryModel?

    var body: some View {
        Group {
            if let model, let history {
                AssistantRootView(model: model, history: history)
            } else {
                OLoadingView()
            }
        }
        .task {
            if model == nil { model = AssistantChatModel(client: session.client, chatId: nil, draft: nil) }
            if history == nil { history = AssistantHistoryModel(client: session.client) }
        }
    }
}

private struct AssistantRootView: View {
    let model: AssistantChatModel
    let history: AssistantHistoryModel
    @Environment(SessionStore.self) private var session
    @Environment(AppRouter.self) private var router
    @State private var showHistory = false

    private var timeZone: TimeZone { session.me?.timeZone ?? .current }
    /// A situação ainda não é conhecida (nem pela sessão, nem pela configuração do chat).
    private var waitingStatus: Bool { !model.configTried && Badges.shared.assistantStatus == nil }

    var body: some View {
        Group {
            if waitingStatus {
                OLoadingView()
                    .task { await model.start() }
            } else if model.access == .unavailable {
                AssistantUnavailableView()
            } else {
                AssistantConversationView(model: model) {
                    AssistantHomeList(model: model, history: history, timeZone: timeZone, open: open)
                }
            }
        }
        .toolbar {
            if !waitingStatus, model.access != .unavailable {
                ToolbarItem(placement: .topBarTrailing) { menu }
            }
        }
        .sheet(isPresented: $showHistory) {
            AssistantHistorySheet(open: open, newChat: { model.reset() })
        }
        .onAppear {
            // De volta de uma conversa (renomeada, excluída ou com mensagens novas): relê o histórico.
            if history.chats != nil { Task { await history.load() } }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("assistant.screen")
    }

    private var menu: some View {
        Menu {
            if !model.isFresh {
                Button { model.reset() } label: { Label("Novo chat", icon: .penToSquare) }
            }
            Button { showHistory = true } label: { Label("Conversas", icon: .history) }
            Button { model.showSkills = true } label: { Label("Habilidades", icon: .sparkles) }
                .disabled(model.skills.isEmpty || !model.access.canChat)
        } label: {
            IconView(.ellipsisV, size: 20).foregroundStyle(Color.oText).frame(width: 32, height: 32).contentShape(Rectangle())
        }
        .accessibilityLabel("Opções do Assistente")
        .accessibilityIdentifier("assistant.menu")
    }

    private func open(_ chat: CaptainChat) {
        router.push(.assistantChat(id: chat.id, draft: nil))
    }
}

/// Conversa nova com o histórico embaixo, numa lista só (para as ações de arrastar das conversas).
private struct AssistantHomeList: View {
    let model: AssistantChatModel
    @Bindable var history: AssistantHistoryModel
    let timeZone: TimeZone
    let open: (CaptainChat) -> Void

    var body: some View {
        List {
            AssistantWelcome(model: model)
                .padding(.top, OSpace.xl)
                .padding(.bottom, OSpace.lg)
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            VStack(alignment: .leading, spacing: OSpace.sm) {
                Text("Conversas").font(.oTitle3).foregroundStyle(Color.oText).accessibilityAddTraits(.isHeader)
                OSearchField(text: $history.search, placeholder: "Pesquise no seu histórico", identifier: "assistant.history.search") {
                    Task { await history.commitSearch() }
                }
            }
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            AssistantHistoryContent(history: history, timeZone: timeZone, open: open)
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(OSpace.md)
        .scrollContentBackground(.hidden)
        .background(Color.oCanvas)
        .scrollDismissesKeyboard(.interactively)
        .environment(\.defaultMinListRowHeight, 1)
        .refreshable {
            await history.load()
            await model.loadConfig()
        }
        .task { if history.chats == nil { await history.load() } }
        .task(id: history.search) {
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            await history.commitSearch()
        }
        .modifier(AssistantHistoryDialogs(history: history))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("assistant.home")
    }
}
