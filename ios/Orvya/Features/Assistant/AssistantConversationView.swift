import OrvyaKit
import SwiftUI

/// Pedido de abrir o formulário de uma atividade proposta (com a versão das atividades para saber se foi criada).
struct AssistantActivityRequest: Identifiable {
    let id = UUID()
    let key: String
    let type: ActivityType
    let context: ActivityFormContext
    let version: Int
}

/// A conversa (Conversation do web), usada pela raiz do Assistente e pela tela de uma conversa: o conteúdo da conversa
/// nova (`empty`) ou as mensagens, a caixa de mensagem embaixo e as folhas (citar, habilidades, criar atividade).
struct AssistantConversationView<Empty: View>: View {
    @Bindable var model: AssistantChatModel
    @ViewBuilder var empty: () -> Empty

    @Environment(SessionStore.self) private var session
    @Environment(AppRouter.self) private var router
    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var composerFocused: Bool
    @State private var confirmRegenerate = false
    @State private var activityRequest: AssistantActivityRequest?
    @State private var lastRequest: AssistantActivityRequest?

    init(model: AssistantChatModel, @ViewBuilder empty: @escaping () -> Empty) {
        self.model = model
        self.empty = empty
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .oScreenBackground()
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !model.notFound {
                    AssistantComposer(model: model, focused: $composerFocused)
                }
            }
            .assistantLinks(router)
            .task { await model.start() }
            .onChange(of: model.focusToken) { _, _ in composerFocused = true }
            .onChange(of: scenePhase) { _, phase in
                // De volta ao app: relê a conversa (uma resposta cortada em segundo plano fica guardada no servidor).
                if phase == .active, !model.streaming, model.chatId != nil { Task { await model.load() } }
            }
            .sheet(isPresented: $model.showMentions) {
                AssistantMentionPicker(types: model.mentionTypes, preferredType: model.skill?.mention) { mention in
                    model.addMention(mention)
                }
            }
            .sheet(isPresented: $model.showSkills, onDismiss: { model.applyPendingSkill() }) {
                AssistantSkillsSheet(skills: model.skills, deep: model.deep, toggleDeep: { model.deep.toggle() }) { skill in
                    model.pendingSkill = skill
                }
            }
            .sheet(item: $activityRequest, onDismiss: activityDismissed) { request in
                ActivityFormScreen(activityId: nil, type: request.type, context: request.context)
            }
            .confirmationDialog("Refazer a resposta?", isPresented: $confirmRegenerate, titleVisibility: .visible) {
                Button("Refazer") { model.regenerate() }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("A resposta atual sai da conversa e a nova usa créditos do Assistente do mês.")
            }
    }

    @ViewBuilder private var content: some View {
        if model.isFresh {
            empty()
        } else if model.notFound {
            OEmptyState(icon: .commentAlt, title: "Conversa não encontrada",
                        message: "Ela pode ter sido excluída. As conversas com o Assistente são só de quem as começou.",
                        actionTitle: "Começar uma conversa") { model.reset() }
        } else if model.loading && model.messages.isEmpty {
            OLoadingView(message: "Abrindo a conversa…")
        } else if let error = model.loadError, model.messages.isEmpty {
            OErrorState(error: error) { await model.load() }
        } else {
            AssistantMessagesList(model: model, timeZone: session.me?.timeZone ?? .current,
                                  openProposal: openProposal, regenerate: { confirmRegenerate = true })
        }
    }

    // MARK: - Propostas

    private func openProposal(_ action: AssistantProposalAction) {
        let p = action.proposal
        guard let type = ActivityType(rawValue: p.type) else { return }
        var date = p.date?.localDate
        if let day = date, let time = p.time, type == .hearing || type == .event {
            let parts = time.split(separator: ":").compactMap { Int($0) }
            if let hour = parts.first {
                date = Calendar.current.date(bySettingHour: hour, minute: parts.count > 1 ? parts[1] : 0, second: 0, of: day) ?? day
            }
        }
        let context = ActivityFormContext(matterId: p.matterId, matterTitle: p.matterTitle, contactId: p.contactId,
                                          contactName: p.contactName, date: date)
        let request = AssistantActivityRequest(key: action.key, type: type, context: context,
                                               version: ChangeFeed.shared.version(for: .activities))
        lastRequest = request
        activityRequest = request
    }

    /// O formulário fechou: se uma atividade foi salva (a lista de atividades mudou), o cartão mostra "Criado".
    private func activityDismissed() {
        guard let request = lastRequest else { return }
        lastRequest = nil
        if ChangeFeed.shared.version(for: .activities) != request.version {
            model.createdProposals.insert(request.key)
        }
    }
}

// MARK: - Mensagens

private struct AssistantMessagesList: View {
    let model: AssistantChatModel
    let timeZone: TimeZone
    let openProposal: (AssistantProposalAction) -> Void
    let regenerate: () -> Void
    @State private var atBottom = true

    private static let bottomId = "assistant.bottom"

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 24) {
                    ForEach(model.messages) { message in
                        row(message).id(message.id)
                    }
                    Color.clear
                        .frame(height: 1)
                        .id(Self.bottomId)
                        .onAppear { atBottom = true }
                        .onDisappear { atBottom = false }
                }
                .padding(.horizontal, OSpace.page)
                .padding(.top, OSpace.lg)
                .padding(.bottom, OSpace.xl)
                .oReadableWidth()
            }
            .scrollDismissesKeyboard(.interactively)
            .onAppear { proxy.scrollTo(Self.bottomId, anchor: .bottom) }
            // A resposta chegando: desce junto só se a pessoa está no fim (subir para ler não é atrapalhado).
            .onChange(of: model.messages.last?.content) { _, _ in
                if atBottom { proxy.scrollTo(Self.bottomId, anchor: .bottom) }
            }
            .onChange(of: model.messages.last?.parts.count) { _, _ in
                if atBottom { proxy.scrollTo(Self.bottomId, anchor: .bottom) }
            }
            // Mensagem nova (enviada ou recebida): vai ao fim.
            .onChange(of: model.messages.count) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(Self.bottomId, anchor: .bottom) }
            }
            .overlay(alignment: .bottom) {
                if !atBottom, !model.messages.isEmpty {
                    Button {
                        withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(Self.bottomId, anchor: .bottom) }
                    } label: {
                        IconView(.arrowDown, size: 16)
                            .foregroundStyle(Color.oText)
                            .frame(width: 36, height: 36)
                            .background(Circle().fill(Color.oSurface))
                            .overlay(Circle().strokeBorder(Color.oBorderSubtle, lineWidth: 1))
                            .shadow(color: .black.opacity(0.08), radius: 6, y: 2)
                    }
                    .buttonStyle(.plain)
                    .padding(.bottom, OSpace.sm)
                    .accessibilityLabel("Ir para o fim da conversa")
                    .transition(.opacity)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("assistant.conversation")
    }

    @ViewBuilder private func row(_ message: CaptainMessage) -> some View {
        if message.isUser {
            AssistantUserBubble(message: message, skillLabel: skillLabel(message.skill))
        } else {
            AssistantAnswerView(model: model, message: message, isLast: message.id == model.messages.last?.id,
                                timeZone: timeZone, openProposal: openProposal, regenerate: regenerate)
        }
    }

    private func skillLabel(_ id: String?) -> String? {
        guard let id else { return nil }
        return model.findSkill(id)?.label ?? id
    }
}

// MARK: - Conversa nova

/// Conversa nova, como a do web: a marca e "Como posso ajudar?" no alto, os créditos do mês, as sugestões ("Sugerido") e
/// os blocos das habilidades principais.
struct AssistantWelcome: View {
    let model: AssistantChatModel
    @Environment(SessionStore.self) private var session

    private var firstName: String? {
        session.me?.user.displayName.split(separator: " ").first.map(String.init)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: OSpace.xl) {
            VStack(spacing: OSpace.md) {
                AssistantHeroMark(size: 60)
                Text("Como posso ajudar\(firstName.map { ", \($0)" } ?? "")?")
                    .font(.oTitle)
                    .foregroundStyle(Color.oText)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Text(model.skill?.description ?? "Pergunte sobre processos, prazos, publicações e clientes, calcule prazos ou peça uma minuta. Cite itens do Orvya com @.")
                    .font(.oSubheadline)
                    .foregroundStyle(Color.oTextMuted)
                    .multilineTextAlignment(.center)
                if let credits = model.status?.credits, credits.total > 0 {
                    AssistantCreditsBadge(credits: credits)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, OSpace.xxl)
            if model.access.canChat {
                AssistantSuggestions(model: model)
                AssistantTiles(model: model)
            }
        }
        .oReadableWidth()
    }
}

/// "Sugerido": perguntas prontas conforme o item citado (processo ou contato) ou as habilidades gerais.
private struct AssistantSuggestions: View {
    let model: AssistantChatModel

    private var prompts: [AssistantPrompt] {
        let first = model.mentions.first
        switch first?.type {
        case "matter":
            return [
                AssistantPrompt(id: "matter-summary", label: "Resumir este processo", text: "Resuma este processo.",
                                skill: model.findSkill("resumo")?.id),
                AssistantPrompt(id: "matter-deadlines", label: "Próximos prazos e audiências",
                                text: "Quais são os próximos prazos e audiências deste processo?"),
                AssistantPrompt(id: "matter-news", label: "O que mudou recentemente?",
                                text: "O que mudou recentemente neste processo? Resuma as últimas movimentações e publicações."),
            ]
        case "contact":
            return [
                AssistantPrompt(id: "contact-overview", label: "Panorama deste cliente", text: "Faça um panorama deste cliente.",
                                skill: model.findSkill("cliente")?.id),
                AssistantPrompt(id: "contact-matters", label: "Processos e prazos do cliente",
                                text: "Quais processos e prazos deste cliente pedem atenção agora?"),
                AssistantPrompt(id: "contact-charges", label: "Cobranças em aberto",
                                text: "Este cliente tem cobranças em aberto ou atrasadas?"),
            ]
        default:
            return ["agenda", "publicacoes", "resumo"].compactMap { id in
                model.findSkill(id).map { AssistantPrompt(id: $0.id, label: $0.label, skill: $0.id) }
            }
        }
    }

    var body: some View {
        let items = prompts
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: OSpace.xs) {
                HStack(spacing: 6) {
                    IconView(.lightbulb, size: 14)
                    Text("Sugerido").font(.oFootnoteMedium)
                }
                .foregroundStyle(Color.oTextMuted)
                .padding(.bottom, OSpace.xs)
                ForEach(items) { prompt in
                    Button { model.run(prompt) } label: {
                        HStack(spacing: OSpace.sm) {
                            IconView(prompt.icon, size: 14).foregroundStyle(Color.oCaptain)
                            Text(prompt.label).font(.oCallout).foregroundStyle(Color.oText).multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, OSpace.md)
                        .frame(minHeight: 44)
                        .background(Color.oSurface, in: RoundedRectangle(cornerRadius: ORadius.control, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: ORadius.control, style: .continuous).strokeBorder(Color.oBorderSubtle, lineWidth: 1))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(model.streaming)
                    .accessibilityIdentifier("assistant.suggestion")
                }
            }
        }
    }
}

/// Blocos de ação da conversa nova (Resumir, Redigir, Calcular prazo, Panorama do cliente) e "Ver todas as habilidades".
private struct AssistantTiles: View {
    let model: AssistantChatModel

    private static let tiles: [(id: String, label: String, icon: OIcon)] = [
        ("resumo", "Resumir", .fileAlt),
        ("minuta", "Redigir", .penToSquare),
        ("prazo", "Calcular prazo", .calculator),
        ("cliente", "Panorama do cliente", .user),
    ]

    private var available: [(skill: CaptainSkill, label: String, icon: OIcon)] {
        Self.tiles.compactMap { tile in
            model.findSkill(tile.id).map { (skill: $0, label: tile.label, icon: tile.icon) }
        }
    }

    var body: some View {
        let items = available
        if !model.skills.isEmpty {
            VStack(alignment: .leading, spacing: OSpace.sm) {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: OSpace.sm), GridItem(.flexible(), spacing: OSpace.sm)], spacing: OSpace.sm) {
                    ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                        AssistantTileButton(label: item.label, icon: item.icon) { model.choose(item.skill) }
                    }
                }
                OButton("Ver todas as habilidades", icon: .sparkles, variant: .ghost, size: .small) { model.showSkills = true }
                    .accessibilityIdentifier("assistant.skills.all")
            }
        }
    }
}

private struct AssistantTileButton: View {
    let label: String
    let icon: OIcon
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: OSpace.sm) {
                IconView(icon, size: 18).foregroundStyle(Color.oCaptain)
                Text(label)
                    .font(.oSubheadlineMedium)
                    .foregroundStyle(Color.oText)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
            }
            .padding(OSpace.md)
            .frame(maxWidth: .infinity, minHeight: 78, alignment: .topLeading)
            .background(Color.oCaptainSoft, in: RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous).strokeBorder(Color.oCaptain.opacity(0.18), lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("assistant.tile")
    }
}

// MARK: - Sem acesso

/// O escritório não tem o Assistente: só a explicação (no iOS não há oferta de contratar nem de comprar créditos).
struct AssistantUnavailableView: View {
    var body: some View {
        OEmptyState(icon: .captain, title: AssistantText.unavailableTitle, message: AssistantText.unavailableMessage)
            .oScreenBackground()
            .accessibilityIdentifier("assistant.unavailable")
    }
}
