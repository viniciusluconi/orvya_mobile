import OrvyaKit
import SwiftUI

/// Uma conversa com o Assistente, empilhada na seção (do histórico, de um link `/app/captain?chat=` ou do "Perguntar ao
/// Assistente" dos detalhes). Com `draft`, a conversa nova já abre com o item citado e/ou o texto no campo, sem enviar.
/// O ⋮ do topo traz Novo chat, as conversas, as habilidades e, numa conversa guardada, fixar, renomear e excluir.
struct AssistantChatScreen: View {
    let chatId: String?
    let draft: AssistantDraft?
    @Environment(SessionStore.self) private var session
    @State private var model: AssistantChatModel?

    init(chatId: String?, draft: AssistantDraft?) {
        self.chatId = chatId
        self.draft = draft
    }

    var body: some View {
        Group {
            if let model {
                AssistantChatContent(model: model) { id in
                    // Outra conversa escolhida nas conversas: abre aqui mesmo, no lugar desta.
                    self.model = AssistantChatModel(client: session.client, chatId: id, draft: nil)
                }
                .id(ObjectIdentifier(model))
            } else {
                OLoadingView()
            }
        }
        // Conversa nova sem título no topo (a saudação grande faz esse papel); guardada, o título dela.
        .navigationTitle(titleText)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if model == nil { model = AssistantChatModel(client: session.client, chatId: chatId, draft: draft) }
        }
    }

    private var titleText: String {
        guard let model else { return chatId == nil ? "" : "Conversa" }
        return model.isFresh ? "" : model.title
    }
}

private struct AssistantChatContent: View {
    @Bindable var model: AssistantChatModel
    let replace: (String?) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(ToastCenter.self) private var toasts
    @State private var renaming = false
    @State private var renameText = ""
    @State private var confirmDelete = false
    @State private var showHistory = false

    var body: some View {
        Group {
            if model.access == .unavailable {
                AssistantUnavailableView()
            } else {
                AssistantConversationView(model: model) {
                    AssistantWelcomeScroll(model: model)
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { menu }
        }
        .sheet(isPresented: $showHistory) {
            AssistantHistorySheet(open: { chat in replace(chat.id) }, newChat: { model.reset() })
        }
        .alert("Renomear conversa", isPresented: $renaming) {
            TextField("Nome da conversa", text: $renameText)
            Button("Salvar") { Task { await rename() } }
            Button("Cancelar", role: .cancel) {}
        }
        .confirmationDialog("Excluir conversa?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Excluir", role: .destructive) { Task { await remove() } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("A conversa e os arquivos enviados nela saem do Orvya. Não é possível desfazer.")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("assistant.chat")
    }

    private var menu: some View {
        Menu {
            Section {
                if !model.isFresh {
                    Button { model.reset() } label: { Label("Novo chat", icon: .penToSquare) }
                }
                Button { showHistory = true } label: { Label("Conversas", icon: .history) }
                Button { model.showSkills = true } label: { Label("Habilidades", icon: .sparkles) }
                    .disabled(model.skills.isEmpty || !model.access.canChat)
            }
            if model.chatId != nil, model.chat != nil {
                Section {
                    Button { Task { await togglePin() } } label: {
                        Label(model.chat?.pinned == true ? "Desafixar" : "Fixar", icon: .pin)
                    }
                    Button {
                        renameText = model.chat?.title ?? ""
                        renaming = true
                    } label: { Label("Renomear", icon: .edit) }
                    Button(role: .destructive) { confirmDelete = true } label: { Label("Excluir", icon: .trashAlt) }
                }
            }
        } label: {
            IconView(.ellipsisV, size: 20).foregroundStyle(Color.oText).frame(width: 32, height: 32).contentShape(Rectangle())
        }
        .disabled(model.streaming)
        .accessibilityLabel("Opções da conversa")
        .accessibilityIdentifier("assistant.chat.menu")
    }

    private func rename() async {
        do {
            try await model.rename(renameText)
        } catch {
            toasts.error(error)
        }
    }

    private func togglePin() async {
        let wasPinned = model.chat?.pinned == true
        do {
            try await model.togglePin()
            toasts.success(wasPinned ? "Conversa desafixada." : "Conversa fixada.")
        } catch {
            toasts.error(error)
        }
    }

    private func remove() async {
        do {
            try await model.deleteChat()
            toasts.success("Conversa excluída.")
            dismiss()
        } catch {
            toasts.error(error)
        }
    }
}

/// A conversa nova em tela cheia: a saudação e as sugestões descem até logo acima da caixa de mensagem (e rolam quando
/// não cabem), como no app de referência.
private struct AssistantWelcomeScroll: View {
    let model: AssistantChatModel

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                AssistantWelcome(model: model)
                    .padding(.horizontal, OSpace.page)
                    .padding(.top, OSpace.lg)
                    .padding(.bottom, OSpace.lg)
                    .frame(maxWidth: .infinity, minHeight: geo.size.height, alignment: .bottomLeading)
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }
}
