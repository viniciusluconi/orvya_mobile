import OrvyaKit
import SwiftUI
import UIKit

/// Tela do chat do Assistente, aberta pelas entradas (a marca do Assistente na cápsula de baixo, a única entrada geral, e a
/// marca no topo dos detalhes): sempre uma conversa nova, em branco ou já com o item citado. Uma barra só no topo, com os
/// botões padrão do app: o voltar à esquerda, o logotipo do Assistente (ou o título da conversa) no meio e, à direita,
/// "Conversas" (as guardadas, numa folha) e "Nova conversa". Escolher uma conversa na folha a abre aqui mesmo.
struct CaptainChatScreen: View {
    @State private var current: CaptainChatTarget
    @State private var activeChatId: String?
    @State private var showHistory = false

    init(draft: CaptainDraft?) {
        _current = State(initialValue: CaptainChatTarget(chat: nil, draft: draft))
    }

    var body: some View {
        CaptainConversationView(chat: current.chat, draft: current.draft,
                                onHistory: { showHistory = true },
                                onNew: { open(nil) }) { chat in
            activeChatId = chat.id
        }
        .id(current.id)
        .sheet(isPresented: $showHistory) {
            CaptainHomeView(currentChatId: activeChatId,
                            onPick: { chat in
                                showHistory = false
                                if chat.id != activeChatId { open(chat) }
                            },
                            onNew: {
                                showHistory = false
                                open(nil)
                            })
        }
    }

    private func open(_ chat: CaptainChat?) {
        activeChatId = chat?.id
        current = CaptainChatTarget(chat: chat, draft: nil)
    }
}

/// Conversa com o Assistente, no desenho do chat do web (o formato do Breeze, 16 e 17/12/2026): a conversa nova com a
/// marca e "Como posso ajudar?" no alto e, junto da caixa, as sugestões e os blocos das habilidades; na conversa, o
/// separador de dia, as perguntas em balão cinza à direita, as respostas na largura toda (Markdown, consultas, cartões
/// de item, de confirmação e de proposta e o progresso com as etapas) e, embaixo, a aba cinza "Escolher processo ou
/// cliente" sobre a caixa branca de cantos de 20 pt, com o "+", a Análise profunda e o enviar redondo e escuro.
struct CaptainConversationView: View {
    let initialChat: CaptainChat?
    let draft: CaptainDraft?
    let onHistory: (() -> Void)?
    let onNew: (() -> Void)?
    let onChatChanged: (CaptainChat) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(AppRouter.self) private var router
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.scenePhase) private var scenePhase

    @State private var model: CaptainChatModel?
    @State private var config: CaptainChatConfig?
    @State private var showMentions = false
    @State private var showSkills = false
    /// Habilidade escolhida na folha, aplicada quando ela termina de fechar (a escolha do @ pode abrir outra folha).
    @State private var pickedSkill: CaptainSkill?
    @State private var confirmRegenerate = false
    @State private var activityRequest: ActivityFormRequest?
    @State private var draftApplied = false
    /// O fim da conversa está à vista: só então a conversa desce sozinha com a resposta (subir para ler não é atrapalhado),
    /// e, fora dele, aparece o botão de voltar ao fim.
    @State private var atBottom = true
    @FocusState private var composerFocused: Bool

    init(chat: CaptainChat?, draft: CaptainDraft?, onHistory: (() -> Void)? = nil, onNew: (() -> Void)? = nil,
         onChatChanged: @escaping (CaptainChat) -> Void) {
        initialChat = chat
        self.draft = draft
        self.onHistory = onHistory
        self.onNew = onNew
        self.onChatChanged = onChatChanged
    }

    /// "Nova conversa" só quando há o que recomeçar: a conversa já tem mensagens ou foi guardada.
    private var canStartNew: Bool {
        guard let model else { return false }
        return model.chat != nil || !model.messages.isEmpty
    }

    private var skills: [CaptainSkill] { config?.skills ?? [] }
    private var tz: TimeZone { session.me?.timeZone ?? .saoPaulo }

    var body: some View {
        Group {
            if let model {
                screen(model)
            } else {
                LoadingStateView()
            }
        }
        .navigationTitle(model?.chat?.title ?? "Assistente")
        .navigationBarTitleDisplayMode(.inline)
        // Uma barra só, com os botões do topo do app: o logotipo do Assistente no meio da conversa nova (o título da
        // conversa nas guardadas) e, à direita, numa cápsula só, as conversas guardadas e a conversa nova.
        .toolbar {
            if model?.chat == nil {
                ToolbarItem(placement: .principal) { CaptainLogo(markSize: 18) }
            }
            if onHistory != nil || (onNew != nil && canStartNew) {
                ToolbarItemGroup(placement: .topBarTrailing) { Group {
                    if let onHistory {
                        Button(action: onHistory) {
                            Label("Conversas", systemImage: "clock.arrow.circlepath")
                        }
                        .accessibilityHint("Abre as conversas guardadas")
                        .accessibilityIdentifier("captain.historico")
                    }
                    if let onNew, canStartNew {
                        Button(action: onNew) {
                            Label("Nova conversa", systemImage: "square.and.pencil")
                        }
                        .accessibilityIdentifier("captain.nova")
                    }
                }.orvyaHeaderTint() }
            }
        }
        .task {
            if model == nil {
                let m = CaptainChatModel(client: session.client, chat: initialChat)
                model = m
                await m.load()
            }
            if config == nil { config = try? await CaptainService(client: session.client).chatConfig() }
            if let model, !draftApplied {
                draftApplied = true
                model.apply(draft: draft, skills: config?.skills ?? [])
            }
        }
        .onDisappear { model?.cancelAll() }
        .onChange(of: scenePhase) { _, phase in
            // De volta ao app: relê a conversa (uma resposta cortada em segundo plano fica guardada no servidor).
            if phase == .active, let model, !model.streaming, model.chat != nil { Task { await model.load() } }
        }
        .onChange(of: model?.chat) { _, chat in
            if let chat { onChatChanged(chat) }
        }
        .sheet(isPresented: $showMentions) {
            if let model {
                CaptainMentionPicker(types: config?.mentionTypes ?? ["matter", "contact", "activity", "document"],
                                     preferredType: model.skill?.mention) { m in
                    model.addMention(m)
                }
            }
        }
        .sheet(isPresented: $showSkills, onDismiss: {
            if let s = pickedSkill, let model {
                pickedSkill = nil
                choose(s, model)
            }
        }) {
            CaptainSkillsSheet(skills: skills, deep: model?.deep ?? false, toggleDeep: { model?.deep.toggle() }) { pickedSkill = $0 }
        }
        .sheet(item: $activityRequest) { request in
            ActivityFormView(request: request)
        }
        .confirmationDialog("Refazer a resposta?", isPresented: $confirmRegenerate, titleVisibility: .visible) {
            Button("Refazer") { model?.regenerate() }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("A resposta atual sai da conversa e a nova usa créditos do Assistente do mês.")
        }
        // Na troca de apps e no seletor de apps, a conversa fica coberta (o conteúdo é sigiloso).
        .overlay {
            if scenePhase != .active {
                ZStack {
                    Color.orvyaCanvas
                    CaptainEmblemMark(size: 44)
                }
                .ignoresSafeArea()
                .accessibilityHidden(true)
            }
        }
    }

    // MARK: - Tela

    /// A conversa nova (a saudação e as sugestões) ou a conversa, com a caixa de mensagem presa embaixo.
    private func screen(_ model: CaptainChatModel) -> some View {
        ScrollViewReader { proxy in
            Group {
                if model.chat == nil, model.messages.isEmpty {
                    emptyState(model)
                } else {
                    conversation(model, proxy: proxy)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                composer(model)
                    // Fora do fim, a seta de voltar ao fim flutua logo acima da caixa (sem mexer no layout).
                    .overlay(alignment: .top) {
                        if !atBottom, !model.messages.isEmpty {
                            Button {
                                withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo("captain.fim", anchor: .bottom) }
                            } label: {
                                // Só a seta, sem fundo, borda nem sombra, em cinza meio transparente (como no web).
                                Image(systemName: "arrow.down")
                                    .font(.orvya(.title3, weight: .medium))
                                    .foregroundStyle(Color.graphite.opacity(0.6))
                                    .frame(width: 44, height: 36)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Ir para o fim da conversa")
                            .accessibilityIdentifier("captain.irAoFim")
                            .offset(y: -40)
                            .transition(.opacity)
                        }
                    }
            }
        }
        .background(Color.orvyaCanvas)
        .captainLinks(router)
        // Contêiner: o identificador da tela não cobre os dos botões e do campo (captain.mais, captain.campo…).
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("captain.conversa.tela")
    }

    /// A conversa (Conversation do AI Elements, no web): o separador de dia antes da primeira fala de cada dia, as
    /// mensagens e o fim que puxa a rolagem.
    private func conversation(_ model: CaptainChatModel, proxy: ScrollViewProxy) -> some View {
        let days = dayMarks(model.messages)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                if model.loading {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
                } else if let error = model.loadError {
                    ErrorStateView(error: error) { await model.load() }
                }
                ForEach(Array(model.messages.enumerated()), id: \.element.id) { i, m in
                    VStack(alignment: .leading, spacing: 24) {
                        if let day = days[i] {
                            CaptainDaySeparator(label: day)
                        }
                        if m.isUser {
                            CaptainUserBubble(message: m, skillLabel: m.skill.map { id in skills.first { $0.id == id }?.label ?? id })
                        } else {
                            CaptainAnswerView(message: m,
                                              live: model.liveId == m.id,
                                              isLast: m.id == model.messages.last?.id,
                                              canRegenerate: model.canRegenerate,
                                              progress: model.liveId == m.id ? model.progress : nil,
                                              choice: { model.choice(for: $0) },
                                              choose: { approval, approved in model.choose(approval, in: m, approved: approved) },
                                              regenerate: { confirmRegenerate = true },
                                              stop: { model.stop() },
                                              openProposal: open(_:onCreated:))
                        }
                    }
                    .id(m.id)
                }
                Color.clear
                    .frame(height: 1)
                    .id("captain.fim")
                    .onAppear { atBottom = true }
                    .onDisappear { atBottom = false }
            }
            .padding(.horizontal, OrvyaLayout.margin)
            .padding(.top, 12)
            .padding(.bottom, 20)
            // No iPad, a conversa numa coluna central; a rolagem continua na largura toda.
            .orvyaReadableColumn()
        }
        .scrollDismissesKeyboard(.interactively)
        // A resposta chegando: desce junto só se a pessoa está no fim.
        .onChange(of: model.messages.last?.content) { _, _ in
            if atBottom { proxy.scrollTo("captain.fim", anchor: .bottom) }
        }
        .onChange(of: model.messages.last?.parts.count) { _, _ in
            if atBottom { proxy.scrollTo("captain.fim", anchor: .bottom) }
        }
        .onChange(of: model.progress?.steps.count) { _, _ in
            if atBottom { proxy.scrollTo("captain.fim", anchor: .bottom) }
        }
        // Mensagem nova (enviada ou recebida): sempre vai ao fim.
        .onChange(of: model.messages.count) { _, _ in
            withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("captain.fim", anchor: .bottom) }
        }
        .onAppear {
            if !model.messages.isEmpty { proxy.scrollTo("captain.fim", anchor: .bottom) }
        }
    }

    /// O separador de cada fala: "Hoje", "Ontem" ou "8 de dezembro" (com o ano, se for de outro ano), só antes da
    /// primeira fala de cada dia. Falas ainda sem data (a pergunta e a resposta que acabaram de sair) não mudam o dia.
    private func dayMarks(_ messages: [CaptainMessage]) -> [String?] {
        var previous: String?
        return messages.map { m in
            guard let label = Self.dayLabel(m.createdAt, timeZone: tz) else { return nil }
            defer { previous = label }
            return label == previous ? nil : label
        }
    }

    static func dayLabel(_ date: Date?, timeZone: TimeZone, now: Date = Date()) -> String? {
        guard let date else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let diff = cal.dateComponents([.day], from: cal.startOfDay(for: date), to: cal.startOfDay(for: now)).day ?? 0
        if diff == 0 { return "Hoje" }
        if diff == 1 { return "Ontem" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "pt_BR")
        f.timeZone = timeZone
        f.dateFormat = cal.component(.year, from: date) == cal.component(.year, from: now) ? "d 'de' MMMM" : "d 'de' MMMM 'de' yyyy"
        return f.string(from: date)
    }

    // MARK: - Conversa nova

    /// Primeiro nome de quem usa, para a saudação da conversa nova.
    private var firstName: String? {
        session.me?.user.displayName.split(separator: " ").first.map(String.init)
    }

    /// Conversa nova, como a do Breeze no web: a marca e "Como posso ajudar?" no alto e, junto da caixa, o cartão
    /// "Sugerido" (as perguntas da página de onde o chat abriu) e os blocos das habilidades.
    private func emptyState(_ model: CaptainChatModel) -> some View {
        let canChat = status?.canChat ?? true
        let shown = model.skill == nil && canChat && !model.loading
        let suggestions = shown ? self.suggestions(model) : []
        let tiles = shown ? self.tiles : []
        return GeometryReader { geo in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 10) {
                        CaptainEmblemMark(size: 30)
                        Text("Como posso ajudar\(firstName.map { ", \($0)" } ?? "")?")
                            .font(.orvya(.title, weight: .light))
                            .foregroundStyle(Color.orvyaInk)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("captain.saudacao")
                        if let skill = model.skill {
                            Text(skill.description)
                                .font(.orvya(.subheadline))
                                .foregroundStyle(Color.graphite)
                        }
                    }
                    .padding(.top, 20)
                    .padding(.horizontal, 4)
                    Spacer(minLength: 20)
                    if !suggestions.isEmpty {
                        CaptainSuggestedCard(items: suggestions) { run($0, model) }
                    }
                    if !tiles.isEmpty {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                            ForEach(tiles) { tile in
                                CaptainSkillTile(label: tile.label, systemImage: tile.systemImage) { choose(tile.skill, model) }
                                    .accessibilityIdentifier("captain.bloco")
                            }
                        }
                        .padding(.top, 10)
                    }
                }
                .padding(.horizontal, OrvyaLayout.margin)
                .padding(.bottom, 12)
                .frame(minHeight: geo.size.height, alignment: .top)
                // No iPad, a conversa numa coluna central; a rolagem continua na largura toda.
                .orvyaReadableColumn()
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollIndicators(.hidden)
        }
    }

    /// Os blocos das habilidades, como os do Breeze no web (Resumir, Redigir, Calcular prazo, Panorama do cliente), só
    /// os das habilidades liberadas para a pessoa.
    private var tiles: [CaptainTile] {
        let all: [(id: String, label: String, image: String)] = [
            ("resumo", "Resumir", "doc.text"),
            ("minuta", "Redigir", "pencil.line"),
            ("prazo", "Calcular prazo", "plus.forwardslash.minus"),
            ("cliente", "Panorama do cliente", "person"),
        ]
        var out: [CaptainTile] = []
        for entry in all {
            if let skill = skills.first(where: { $0.id == entry.id }) {
                out.append(CaptainTile(skill: skill, label: entry.label, systemImage: entry.image))
            }
        }
        return out
    }

    /// Sugestões conforme a página de onde o chat abriu (suggestions.ts do web): no processo ou no contato citados, as
    /// perguntas sobre ele; na aba Processos, Publicações ou Agenda, as da área; nas demais, as habilidades gerais. As que
    /// dependem de uma habilidade só aparecem se ela estiver ligada.
    private func suggestions(_ model: CaptainChatModel) -> [CaptainSuggestion] {
        let has: (String) -> Bool = { id in skills.contains { $0.id == id } }
        if let m = draft?.mention, m.type == "matter" {
            return [
                CaptainSuggestion(id: "matter-summary", label: "Resumir este processo",
                                  action: .ask("Resuma este processo.", mentions: [m], skill: has("resumo") ? "resumo" : nil)),
                CaptainSuggestion(id: "matter-deadlines", label: "Próximos prazos e audiências",
                                  action: .ask("Quais são os próximos prazos e audiências deste processo?", mentions: [m], skill: nil)),
                CaptainSuggestion(id: "matter-news", label: "O que mudou recentemente?",
                                  action: .ask("O que mudou recentemente neste processo? Resuma as últimas movimentações e publicações.", mentions: [m], skill: nil)),
            ]
        }
        if let m = draft?.mention, m.type == "contact" {
            return [
                CaptainSuggestion(id: "contact-overview", label: "Panorama deste cliente",
                                  action: .ask("Faça um panorama deste cliente.", mentions: [m], skill: has("cliente") ? "cliente" : nil)),
                CaptainSuggestion(id: "contact-matters", label: "Processos e prazos do cliente",
                                  action: .ask("Quais processos e prazos deste cliente pedem atenção agora?", mentions: [m], skill: nil)),
                CaptainSuggestion(id: "contact-charges", label: "Cobranças em aberto",
                                  action: .ask("Este cliente tem cobranças em aberto ou atrasadas?", mentions: [m], skill: nil)),
            ]
        }
        switch router.tab {
        case .matters:
            return [
                CaptainSuggestion(id: "matters-stale", label: "Processos parados há mais de 30 dias",
                                  action: .ask("Quais processos estão parados há mais de 30 dias e o que fazer em cada um?", mentions: [], skill: nil)),
                CaptainSuggestion(id: "matters-deadlines", label: "Prazos desta semana",
                                  action: .ask("Quais prazos vencem esta semana e em quais processos?", mentions: [], skill: nil)),
            ] + (has("publicacoes") ? [CaptainSuggestion(id: "matters-publications", label: "Triagem de publicações", action: .skill("publicacoes"))] : [])
        case .publications:
            return (has("publicacoes") ? [CaptainSuggestion(id: "pub-triage", label: "Triagem de publicações", action: .skill("publicacoes"))] : []) + [
                CaptainSuggestion(id: "pub-deadlines", label: "Quais publicações geram prazo?",
                                  action: .ask("Quais publicações recentes geram prazo e quando cada prazo vence?", mentions: [], skill: nil)),
                CaptainSuggestion(id: "pub-today", label: "Resumo das publicações de hoje",
                                  action: .ask("Resuma as publicações de hoje, processo por processo.", mentions: [], skill: nil)),
            ]
        case .agenda:
            return (has("agenda") ? [CaptainSuggestion(id: "cal-week", label: "Minha semana", action: .skill("agenda"))] : []) + [
                CaptainSuggestion(id: "cal-tomorrow", label: "O que tenho amanhã?", action: .ask("O que tenho na agenda amanhã?", mentions: [], skill: nil)),
                CaptainSuggestion(id: "cal-deadlines", label: "Prazos que vencem esta semana",
                                  action: .ask("Quais prazos vencem esta semana? Ordene pelo mais urgente.", mentions: [], skill: nil)),
            ]
        default:
            return ["agenda", "publicacoes", "resumo"].compactMap { id in skills.first { $0.id == id } }
                .map { CaptainSuggestion(id: $0.id, label: $0.label, action: .skill($0.id)) }
        }
    }

    /// Toque numa sugestão: a pergunta pronta é enviada (com o item e a habilidade); a habilidade sozinha entra na caixa.
    private func run(_ suggestion: CaptainSuggestion, _ model: CaptainChatModel) {
        switch suggestion.action {
        case let .ask(text, mentions, skillId):
            model.ask(text, mentions: mentions, skill: skillId.flatMap { id in skills.first { $0.id == id } })
        case let .skill(id):
            if let s = skills.first(where: { $0.id == id }) { choose(s, model) }
        }
    }

    /// Escolha de uma habilidade (bloco, sugestão, folha ou "/" digitado): a pílula entra na caixa; se ela pede um item e
    /// nenhum foi citado, abre a escolha do @; senão, a caixa ganha o foco.
    private func choose(_ s: CaptainSkill, _ model: CaptainChatModel) {
        model.skill = s
        if s.mention != nil, model.mentions.isEmpty {
            showMentions = true
        } else {
            composerFocused = true
        }
    }

    // MARK: - Caixa de mensagem

    /// Status para a caixa: o da configuração do chat (a mais recente) ou o guardado na sessão.
    private var status: CaptainStatus? { config?.status ?? CaptainStore.shared.status }

    /// Aviso dos créditos do mês: acabando (amarelo) ou acabados (vermelho, a caixa fica desabilitada), como no web.
    @ViewBuilder private func creditsNotice(_ status: CaptainStatus?) -> some View {
        if let credits = status?.credits {
            if credits.blocked {
                BannerView(text: status?.reason ?? "Os créditos do Assistente deste mês acabaram. Eles voltam no dia 1º do próximo mês.",
                           tone: .danger, systemImage: "bolt.slash")
                    .accessibilityIdentifier("captain.creditos.acabaram")
            } else if credits.low {
                BannerView(text: "Restam \(CaptainCredits.format(credits.left)) dos \(CaptainCredits.label(credits.total)) do Assistente neste mês. Quando acabarem, ele volta a responder no dia 1º.",
                           tone: .warning, systemImage: "bolt")
                    .accessibilityIdentifier("captain.creditos.acabando")
            }
        }
    }

    /// A caixa no desenho do Breeze (Composer do web, `stacked`): em cima, a aba cinza "Escolher processo ou cliente" (com
    /// os itens citados, cada um com o × para tirar); a caixa branca de cantos de 20 pt, com a habilidade escolhida, o
    /// campo (que cresce até 6 linhas) e, embaixo, o "+" num círculo com borda à esquerda e a Análise profunda e o enviar
    /// redondo e escuro à direita; e o aviso de que a IA pode errar.
    private func composer(_ model: CaptainChatModel) -> some View {
        @Bindable var model = model
        let status = self.status
        let canChat = status?.canChat ?? true
        return VStack(alignment: .leading, spacing: 8) {
            if let notice = model.notice {
                HStack(alignment: .top) {
                    BannerView(text: notice, tone: .warning, systemImage: "exclamationmark.triangle")
                    Button { model.notice = nil } label: { Image(systemName: "xmark").font(.orvya(.footnote)) }
                        .accessibilityLabel("Fechar aviso")
                        .foregroundStyle(Color.graphite)
                }
            }
            if status?.credits?.blocked == true || status?.credits?.low == true {
                creditsNotice(status)
            } else if !canChat {
                BannerView(text: status?.reason ?? "O Assistente não está disponível agora.", tone: .warning, systemImage: "exclamationmark.triangle")
            }
            VStack(spacing: 0) {
                scopeBar(model, canChat: canChat)
                box(model, canChat: canChat)
                    .padding(.top, -6)
            }
            Text("O conteúdo gerado por IA pode ser impreciso. Confira prazos e dados importantes.")
                .font(.orvya(.caption2))
                .foregroundStyle(Color.graphite)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, OrvyaLayout.margin)
        .padding(.top, 6)
        .padding(.bottom, 6)
        // No iPad, a caixa na mesma coluna da conversa.
        .orvyaReadableColumn()
        .background(Color.orvyaCanvas)
    }

    /// A aba cinza acima da caixa: escolhe o processo ou cliente (a busca do @) e, escolhido, mostra os itens citados.
    private func scopeBar(_ model: CaptainChatModel, canChat: Bool) -> some View {
        Group {
            if model.mentions.isEmpty {
                Button { showMentions = true } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "folder")
                            .accessibilityHidden(true)
                        Text("Escolher processo ou cliente")
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!canChat || model.streaming)
                .accessibilityIdentifier("captain.escolher")
            } else {
                CaptainFlow(spacing: 6) {
                    ForEach(model.mentions) { m in
                        HStack(spacing: 6) {
                            Image(systemName: CaptainMentionIcon.name(m.type))
                                .accessibilityHidden(true)
                            Text(m.label)
                                .font(.orvya(.caption, weight: .medium))
                                .foregroundStyle(Color.orvyaInk)
                                .lineLimit(1)
                            Button { model.removeMention(m) } label: {
                                Image(systemName: "xmark")
                                    .font(.orvya(.caption2, weight: .bold))
                                    .frame(width: 22, height: 22)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Tirar \(m.label)")
                        }
                        .accessibilityElement(children: .contain)
                    }
                    if model.mentions.count < CaptainChatModel.maxMentions, canChat, !model.streaming {
                        Button { showMentions = true } label: {
                            Image(systemName: "plus")
                                .font(.orvya(.caption2, weight: .bold))
                                .frame(width: 22, height: 22)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Citar outro item")
                        .accessibilityIdentifier("captain.escolher")
                    }
                }
            }
        }
        .font(.orvya(.caption))
        .foregroundStyle(Color.graphite)
        .padding(.horizontal, 12)
        .padding(.top, 7)
        .padding(.bottom, 13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orvyaSoft, in: UnevenRoundedRectangle(topLeadingRadius: 10, bottomLeadingRadius: 0, bottomTrailingRadius: 0,
                                                                topTrailingRadius: 10, style: .continuous))
        .padding(.horizontal, 8)
    }

    private func box(_ model: CaptainChatModel, canChat: Bool) -> some View {
        @Bindable var model = model
        let placeholder = !canChat
            ? (status?.reason ?? "O Assistente não está disponível agora.")
            : (model.skill?.placeholder.nilIfBlank ?? "Pergunte qualquer coisa ou @mencione")
        return VStack(alignment: .leading, spacing: 0) {
            if let skill = model.skill {
                CaptainChip(text: "/\(skill.label)", systemImage: CaptainSkillIcon.name(skill.id)) { model.skill = nil }
                    .padding(.horizontal, 12)
                    .padding(.top, 10)
            }
            TextField(placeholder, text: $model.text, axis: .vertical)
                .lineLimit(1...6)
                .font(.orvya(.subheadline))
                .foregroundStyle(Color.orvyaInk)
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 4)
                .frame(minHeight: 44, alignment: .topLeading)
                .focused($composerFocused)
                .disabled(!canChat)
                .accessibilityLabel("Mensagem para o Assistente")
                .accessibilityIdentifier("captain.campo")
                .onChange(of: model.text) { old, new in
                    if new.count == old.count + 1, new.hasSuffix("@"), model.mentions.count < CaptainChatModel.maxMentions {
                        // "@" digitado no fim abre a busca de itens.
                        model.text.removeLast()
                        showMentions = true
                    } else if old.isEmpty, new == "/", !skills.isEmpty {
                        // "/" no começo abre as habilidades (e a análise profunda), como no web.
                        model.text = ""
                        showSkills = true
                    }
                }
            HStack(spacing: 8) {
                plusMenu(model, canChat: canChat)
                Spacer(minLength: 8)
                deepToggle(model, canChat: canChat)
                sendButton(model, canChat: canChat)
            }
            .padding(.horizontal, 8)
            .padding(.top, 4)
            .padding(.bottom, 8)
        }
        .background {
            // Tocar na moldura leva ao texto, como numa caixa de mensagem de verdade.
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.orvyaCanvas)
                .shadow(color: .black.opacity(composerFocused ? 0.10 : 0.08), radius: composerFocused ? 10 : 8, y: 2)
                .onTapGesture { composerFocused = true }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.orvyaInk.opacity(composerFocused ? 0.24 : 0.14), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .animation(.easeOut(duration: 0.3), value: composerFocused)
    }

    /// "+" num círculo com borda: usar uma habilidade, citar um item do Orvya e, numa conversa em andamento, começar outra.
    private func plusMenu(_ model: CaptainChatModel, canChat: Bool) -> some View {
        Menu {
            Button { showSkills = true } label: { Label("Usar uma habilidade", systemImage: "sparkles") }
                .disabled(skills.isEmpty || model.skill != nil)
                .accessibilityIdentifier("captain.habilidades")
            Button { showMentions = true } label: { Label("Citar um item do Orvya", systemImage: "folder") }
                .disabled(model.mentions.count >= CaptainChatModel.maxMentions)
                .accessibilityIdentifier("captain.citar")
            if let onNew, canStartNew {
                Divider()
                Button(action: onNew) { Label("Nova conversa", systemImage: "square.and.pencil") }
            }
        } label: {
            Image(systemName: "plus")
                .font(.orvya(.footnote, weight: .semibold))
                .foregroundStyle(Color.graphite)
                .frame(width: 30, height: 30)
                .overlay(Circle().strokeBorder(Color.orvyaInk.opacity(0.18), lineWidth: 1))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .padding(.vertical, -7)
        .disabled(!canChat || model.streaming)
        .accessibilityLabel("Mais opções")
        .accessibilityHint("Usar uma habilidade ou citar um item do Orvya")
        .accessibilityIdentifier("captain.mais")
    }

    /// Análise profunda: liga para a próxima mensagem e desliga depois do envio (o botão ao lado do enviar, no web).
    private func deepToggle(_ model: CaptainChatModel, canChat: Bool) -> some View {
        Button {
            model.deep.toggle()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "square.3.layers.3d")
                    .font(.orvya(.caption))
                Text("Análise profunda")
                    .font(.orvya(.caption, weight: model.deep ? .medium : .regular))
                    .lineLimit(1)
            }
            .foregroundStyle(model.deep ? Color.captainAccent : Color.graphite)
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background {
                if model.deep {
                    Capsule().fill(Color.captainBlock)
                    Capsule().strokeBorder(Color.captainBlockBorder, lineWidth: 1)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!canChat || model.streaming)
        .accessibilityHint("Resposta mais cuidadosa, para casos que pedem análise detalhada. Gasta mais créditos.")
        .accessibilityAddTraits(model.deep ? .isSelected : [])
        .accessibilityIdentifier("captain.analiseProfunda")
    }

    /// Enviar (ou parar a resposta): redondo e escuro, com o ícone na cor do fundo; apagado sem o que enviar.
    @ViewBuilder private func sendButton(_ model: CaptainChatModel, canChat: Bool) -> some View {
        if model.streaming {
            Button { model.stop() } label: {
                Image(systemName: "stop.fill")
                    .font(.orvya(.caption, weight: .bold))
                    .foregroundStyle(Color.orvyaCanvas)
                    .frame(width: 32, height: 32)
                    .background(Color.orvyaInk, in: Circle())
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.vertical, -6)
            .accessibilityLabel("Parar a resposta")
            .accessibilityIdentifier("captain.parar")
        } else {
            let enabled = model.canSend && canChat
            Button {
                model.send()
            } label: {
                Image(systemName: "arrow.up")
                    .font(.orvya(.subheadline, weight: .semibold))
                    .foregroundStyle(enabled ? Color.orvyaCanvas : Color.graphite.opacity(0.7))
                    .frame(width: 32, height: 32)
                    .background(enabled ? Color.orvyaInk : Color.orvyaInk.opacity(0.15), in: Circle())
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.vertical, -6)
            .disabled(!enabled)
            .accessibilityLabel("Enviar")
            .accessibilityIdentifier("captain.enviar")
        }
    }

    // MARK: - Propostas

    /// "Revisar e criar": o formulário da atividade preenchido (nada é criado sozinho); salva, o cartão mostra "Criado".
    private func open(_ p: CaptainProposal, onCreated: @escaping @MainActor () -> Void) {
        guard let type = ActivityType(rawValue: p.type) else { return }
        let tz = session.activityTimeZone
        var c = ActivityFormContext()
        c.date = p.date
        if let date = p.date, type == .hearing || type == .event {
            let parts = (p.time ?? "").split(separator: ":").compactMap { Int($0) }
            c.start = ActivityClock.instant(date, hour: parts.first ?? 9, minute: parts.count > 1 ? parts[1] : 0, tz)
        }
        if let id = p.matterId { c.matter = SuggestOption(id: id, label: p.matterTitle ?? "Processo", kind: "MATTER") }
        if let itemId = p.titleItemId { c.titleItem = ActivityTitleCatalogItem(id: itemId, type: type.rawValue, name: p.title, defaultDescription: nil) }
        c.description = p.description
        c.onSaved = { _ in
            toasts.success("Atividade criada.")
            onCreated()
        }
        activityRequest = ActivityFormRequest(type: type, editId: nil, context: c)
    }
}

// MARK: - Peças da conversa

/// Um bloco de habilidade da conversa nova.
struct CaptainTile: Identifiable {
    let skill: CaptainSkill
    let label: String
    let systemImage: String
    var id: String { skill.id }
}

/// Uma sugestão da conversa nova: a pergunta pronta (com os itens e a habilidade) ou só a habilidade.
struct CaptainSuggestion: Identifiable {
    enum Action {
        case ask(String, mentions: [CaptainMention], skill: String?)
        case skill(String)
    }

    let id: String
    let label: String
    let action: Action
}

/// O cartão "Sugerido" do Breeze: a lâmpada e o título e, embaixo, cada sugestão com a seta de encaminhar, num cartão
/// branco de cantos de 16 pt com a borda clara e uma sombra leve.
private struct CaptainSuggestedCard: View {
    let items: [CaptainSuggestion]
    let run: (CaptainSuggestion) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "lightbulb")
                    .foregroundStyle(Color.captainAccent)
                    .accessibilityHidden(true)
                Text("Sugerido")
                    .foregroundStyle(Color.orvyaInk)
            }
            .font(.orvya(.subheadline))
            .padding(.horizontal, 10)
            .padding(.top, 6)
            .padding(.bottom, 6)
            .accessibilityAddTraits(.isHeader)
            ForEach(items) { item in
                Button { run(item) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "arrow.turn.down.right")
                            .font(.orvya(.footnote, weight: .medium))
                            .foregroundStyle(Color.captainAccent)
                            .accessibilityHidden(true)
                        Text(item.label)
                            .font(.orvya(.subheadline))
                            .foregroundStyle(Color.orvyaInk)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10)
                    .frame(minHeight: 40)
                    .contentShape(Rectangle())
                }
                .buttonStyle(CaptainSoftPressStyle(radius: 8))
                .accessibilityIdentifier("captain.sugestao")
            }
        }
        .padding(8)
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.orvyaCanvas)
                .shadow(color: .black.opacity(0.08), radius: 4, y: 1)
        }
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.orvyaInk.opacity(0.16), lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Sugerido")
    }
}

/// Bloco de uma habilidade na conversa nova (os `captain-breeze-tile` do web): o ícone no azul do Assistente e o nome, num
/// bloco branco de cantos de 20 pt com a borda clara.
private struct CaptainSkillTile: View {
    let label: String
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: systemImage)
                    .font(.orvya(.subheadline))
                    .foregroundStyle(Color.captainAccent)
                    .accessibilityHidden(true)
                Text(label)
                    .font(.orvya(.footnote))
                    .foregroundStyle(Color.orvyaInk)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 60, alignment: .topLeading)
            .background(Color.orvyaCanvas, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.orvyaInk.opacity(0.16), lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(CaptainSoftPressStyle(radius: 20))
        .accessibilityLabel(label)
    }
}

/// O toque nas sugestões e nos blocos: o azul bem suave do Assistente por baixo enquanto o dedo está em cima.
struct CaptainSoftPressStyle: ButtonStyle {
    var radius: CGFloat = 8

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                if configuration.isPressed {
                    RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Color.captainBlock)
                }
            }
    }
}

/// Separador de dia entre as falas (`.captain-day` do web): o dia no meio de uma linha fina.
private struct CaptainDaySeparator: View {
    let label: String

    var body: some View {
        HStack(spacing: 12) {
            Rectangle().fill(Color.orvyaLine).frame(height: 1)
            Text(label)
                .font(.orvya(.caption))
                .foregroundStyle(Color.graphite)
                .fixedSize()
            Rectangle().fill(Color.orvyaLine).frame(height: 1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Pílula removível da caixa (a habilidade escolhida), no azul suave do Assistente (`.captain-chip`).
struct CaptainChip: View {
    let text: String
    let systemImage: String?
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage { Image(systemName: systemImage).font(.orvya(.caption)) }
            Text(text).font(.orvya(.footnote, weight: .medium)).lineLimit(1)
            Button(action: remove) {
                Image(systemName: "xmark").font(.orvya(.caption2, weight: .bold))
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Tirar \(text)")
        }
        .foregroundStyle(Color.captainAccent)
        .padding(.leading, 10)
        .padding(.trailing, 4)
        .frame(minHeight: 28)
        .background(Color.captainBlock, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.captainBlockBorder, lineWidth: 1))
    }
}

/// Mensagem da pessoa (Message "user" do AI Elements): balão cinza à direita, com até 80% da largura e o canto de baixo
/// à direita menos arredondado (18, 18, 6, 18, como no web), com a habilidade e os itens citados em pílulas em cima do
/// texto; os anexos ficam acima do balão.
private struct CaptainUserBubble: View {
    let message: CaptainMessage
    let skillLabel: String?

    var body: some View {
        HStack {
            Spacer(minLength: 56)
            VStack(alignment: .trailing, spacing: 6) {
                ForEach(message.parts.filter { $0.type == "attachment" }, id: \.self) { p in
                    Label(p.name ?? "Arquivo", systemImage: "paperclip").font(.orvya(.footnote)).foregroundStyle(Color.graphite)
                }
                VStack(alignment: .leading, spacing: 8) {
                    if skillLabel != nil || !message.mentions.isEmpty {
                        CaptainFlow(spacing: 6) {
                            if let skillLabel {
                                CaptainTag(text: "/\(skillLabel)", systemImage: "sparkles", accent: true)
                            }
                            ForEach(message.mentions) { m in
                                CaptainTag(text: m.label, systemImage: CaptainMentionIcon.name(m.type), accent: false)
                            }
                        }
                    }
                    if !message.content.isEmpty {
                        Text(message.content)
                            .font(CaptainMarkdownView.bodyFont)
                            .foregroundStyle(Color.orvyaInk)
                            .lineSpacing(2)
                            .textSelection(.enabled)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Color.orvyaSoft, in: UnevenRoundedRectangle(topLeadingRadius: 18, bottomLeadingRadius: 18, bottomTrailingRadius: 6,
                                                                        topTrailingRadius: 18, style: .continuous))
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Resposta do Assistente (Message "assistant" do AI Elements): sem balão, na largura toda, com a marca, o nome e o
/// horário em cima. O texto em Markdown, as consultas (ChainOfThought) e os cartões na ordem em que chegaram; enquanto
/// chega, o cursor no fim do texto e o progresso com as etapas e o tempo (as consultas ficam nele e, terminada a
/// resposta, voltam como blocos recolhidos no lugar). Embaixo, as ações só com ícones: copiar e, na última, refazer.
private struct CaptainAnswerView: View {
    let message: CaptainMessage
    let live: Bool
    let isLast: Bool
    let canRegenerate: Bool
    let progress: CaptainProgress?
    let choice: (CaptainApproval) -> Bool?
    let choose: (CaptainApproval, Bool) -> Void
    let regenerate: () -> Void
    let stop: () -> Void
    let openProposal: (CaptainProposal, @escaping @MainActor () -> Void) -> Void

    @State private var copied = false

    private enum Segment {
        case text(String)
        case tools([CaptainPart])
        case approval(String, CaptainApproval)
    }

    /// Texto, consultas e alterações na ordem em que chegaram; consultas seguidas viram um só bloco.
    private var segments: [Segment] {
        var out: [Segment] = []
        for part in message.parts {
            if part.type == "text" {
                if let t = part.text, !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { out.append(.text(t)) }
            } else if part.type == "tool" {
                if let approval = part.approval {
                    out.append(.approval(part.name ?? "", approval))
                } else if case .tools(var list)? = out.last {
                    list.append(part)
                    out[out.count - 1] = .tools(list)
                } else {
                    out.append(.tools([part]))
                }
            }
        }
        if out.isEmpty, !message.content.isEmpty { out.append(.text(message.content)) }
        return out
    }

    /// Resposta que já gravou alguma coisa não é refeita: refazer repetiria a alteração.
    private var regenerable: Bool {
        canRegenerate && !message.parts.contains { $0.approval?.state == "done" }
    }

    var body: some View {
        let shown = segments
        let lastText = shown.lastIndex(where: { segment in
            if case .text = segment { return true }
            return false
        })
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                CaptainMark(size: 14)
                Text("Assistente").font(.orvya(.caption, weight: .medium)).foregroundStyle(Color.orvyaInk)
                if let at = message.createdAt {
                    Text(BR.time(at)).font(.orvya(.caption).monospacedDigit()).foregroundStyle(Color.graphite)
                }
            }
            .accessibilityHidden(true)
            if live, progress == nil, shown.isEmpty {
                CaptainShimmerText(text: "Pensando…", font: .orvya(.subheadline))
            }
            ForEach(Array(shown.enumerated()), id: \.offset) { i, segment in
                switch segment {
                case let .text(t):
                    // O cursor no fim do texto enquanto ele chega.
                    CaptainMarkdownView(text: live && i == lastText ? t + "▍" : t)
                case let .tools(tools):
                    // Enquanto a resposta chega, as consultas ficam como etapas do progresso.
                    if !(live && progress != nil) { CaptainToolSteps(tools: tools, live: live) }
                case let .approval(name, approval):
                    CaptainApprovalCard(name: name, approval: approval, choice: choice(approval), disabled: live) { approved in
                        choose(approval, approved)
                    }
                }
            }
            ForEach(Array(message.proposals.enumerated()), id: \.offset) { _, p in
                if p.isDocument {
                    CaptainDocumentCard(proposal: p)
                } else {
                    CaptainActivityProposalCard(proposal: p, open: openProposal)
                }
            }
            if live, let progress {
                CaptainProgressCard(progress: progress, stop: stop)
            }
            if message.status == "STOPPED" {
                Text("Resposta interrompida.").font(.orvya(.caption)).foregroundStyle(Color.graphite)
            } else if message.status == "FAILED" {
                VStack(alignment: .leading, spacing: 8) {
                    BannerView(text: message.error ?? "O Assistente não conseguiu responder agora.", tone: .danger, systemImage: "exclamationmark.triangle")
                    if isLast, regenerable {
                        Button("Tentar de novo", action: regenerate)
                            .buttonStyle(CaptainCompactButtonStyle(kind: .secondary, tint: .orvyaInk, height: 34))
                            .accessibilityIdentifier("captain.tentarDeNovo")
                    }
                }
            }
            if !live, message.status != "FAILED", !message.content.isEmpty || (isLast && regenerable) {
                actions
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    /// Ações da resposta (MessageActions): só os ícones, pequenos e cinza, sem fundo, com o nome na leitura de tela.
    private var actions: some View {
        HStack(spacing: 0) {
            if !message.content.isEmpty {
                Button {
                    UIPasteboard.general.string = CaptainMarkdown.plain(message.content)
                    copied = true
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 2_000_000_000)
                        copied = false
                    }
                } label: {
                    actionIcon(copied ? "checkmark" : OrvyaIcon.copy)
                }
                .accessibilityLabel(copied ? "Copiado" : "Copiar resposta")
                .accessibilityIdentifier("captain.copiar")
            }
            if isLast, regenerable {
                Button(action: regenerate) { actionIcon("arrow.clockwise") }
                    .accessibilityLabel("Refazer a resposta")
                    .accessibilityIdentifier("captain.gerarDeNovo")
            }
        }
        .buttonStyle(.plain)
        .padding(.leading, -10)
        .padding(.top, -4)
    }

    private func actionIcon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.orvya(.caption, weight: .medium))
            .foregroundStyle(Color.graphite)
            .frame(width: 34, height: 34)
            .contentShape(Rectangle())
    }
}

/// Consultas ao Orvya de uma resposta (ChainOfThought do AI Elements): recolhidas num cabeçalho com o ✓ no azul do
/// Assistente ("Lendo o processo", ou "3 consultas ao Orvya"); abertas, cada consulta com o que encontrou, ligadas por
/// uma linha fina.
private struct CaptainToolSteps: View {
    let tools: [CaptainPart]
    let live: Bool
    @State private var open = false

    private var label: String {
        tools.count == 1 ? (tools[0].label ?? "Consulta ao Orvya") : "\(tools.count) consultas ao Orvya"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { open.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle")
                        .foregroundStyle(Color.captainAccent)
                    Text(label)
                        .foregroundStyle(Color.graphite)
                    Image(systemName: "chevron.down")
                        .font(.orvya(.caption2, weight: .semibold))
                        .foregroundStyle(Color.graphite)
                        .rotationEffect(.degrees(open ? 180 : 0))
                }
                .font(.orvya(.caption))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(open ? "Recolhe as consultas" : "Mostra as consultas")
            .accessibilityIdentifier("captain.etapas")
            if open {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(tools.enumerated()), id: \.offset) { i, t in
                        HStack(alignment: .top, spacing: 10) {
                            VStack(spacing: 3) {
                                Circle().fill(Color.graphite.opacity(0.55)).frame(width: 6, height: 6).padding(.top, 5)
                                if i < tools.count - 1 {
                                    Rectangle().fill(Color.orvyaLine).frame(width: 1).frame(maxHeight: .infinity)
                                }
                            }
                            .frame(width: 6)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(t.label ?? "Consulta ao Orvya").font(.orvya(.caption, weight: .medium)).foregroundStyle(Color.orvyaInk)
                                Text(t.summary ?? (live ? "consultando…" : "sem resposta")).font(.orvya(.caption)).foregroundStyle(Color.graphite)
                            }
                            .padding(.bottom, i < tools.count - 1 ? 10 : 0)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.leading, 4)
                .transition(.opacity)
            }
        }
    }
}

/// Progresso da resposta em curso (CaptainProgress do web): o emblema trabalhando, as etapas com o tempo de cada uma
/// ("Lendo o processo 2 s → Conferindo prazos 3 s → Escrevendo", até três; as anteriores viram "…"), o tempo total e o
/// pause para parar sempre à vista. Passados 15 s, avisa que está demorando e lembra que dá para parar.
private struct CaptainProgressCard: View {
    let progress: CaptainProgress
    let stop: () -> Void

    var body: some View {
        TimelineView(.periodic(from: progress.startedAt, by: 1)) { context in
            let now = context.date
            let elapsed = now.timeIntervalSince(progress.startedAt)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    CaptainEmblem(size: 22, working: true)
                    steps(now: now)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(CaptainProgress.elapsed(elapsed))
                        .font(.orvya(.caption).monospacedDigit())
                        .foregroundStyle(Color.graphite)
                        .accessibilityLabel("Tempo da resposta: \(CaptainProgress.elapsed(elapsed))")
                    Button(action: stop) {
                        Image(systemName: "pause.fill")
                            .font(.orvya(.footnote))
                            .foregroundStyle(Color.graphite)
                            .frame(width: 32, height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Parar")
                    .accessibilityIdentifier("captain.progresso.parar")
                }
                if elapsed >= CaptainProgress.slowAfter {
                    Label {
                        Text("Está levando um pouco mais que o normal. Você pode esperar ou parar e pedir de outro jeito.")
                    } icon: {
                        Image(systemName: "clock")
                    }
                    .font(.orvya(.caption))
                    .foregroundStyle(Color.graphite)
                }
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 4)
        .padding(.vertical, 6)
        .background(Color.orvyaCard, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.captainBlockBorder, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("captain.progresso")
    }

    /// As três últimas etapas numa linha, que quebra quando não cabe; a etapa em curso no texto escuro, com o brilho.
    private func steps(now: Date) -> some View {
        let visible = Array(progress.steps.suffix(3))
        let hidden = progress.steps.count - visible.count
        return CaptainFlow(spacing: 6) {
            if hidden > 0 {
                Text("…").font(.orvya(.caption)).foregroundStyle(Color.graphite)
            }
            ForEach(Array(visible.enumerated()), id: \.offset) { n, step in
                if n > 0 || hidden > 0 {
                    Image(systemName: "arrow.right")
                        .font(.orvya(.caption2))
                        .foregroundStyle(Color.graphite.opacity(0.6))
                        .accessibilityHidden(true)
                }
                HStack(spacing: 5) {
                    if step.endedAt == nil {
                        CaptainShimmerText(text: step.label, font: .orvya(.caption))
                    } else {
                        Text(step.label).font(.orvya(.caption)).foregroundStyle(Color.graphite)
                    }
                    let spent = (step.endedAt ?? now).timeIntervalSince(step.startedAt)
                    if spent >= 1 {
                        Text(CaptainProgress.elapsed(spent))
                            .font(.orvya(.caption2).monospacedDigit())
                            .foregroundStyle(Color.graphite)
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Etapas da resposta")
    }
}

/// Texto com o brilho que passa enquanto o Assistente trabalha (Shimmer do AI Elements); parado com "Reduzir movimento".
struct CaptainShimmerText: View {
    let text: String
    var font: Font = .orvya(.footnote)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let base = Text(text).font(font).foregroundStyle(Color.graphite)
        if reduceMotion {
            base
        } else {
            TimelineView(.animation) { context in
                let phase = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.8) / 1.8
                base.overlay {
                    GeometryReader { geo in
                        LinearGradient(stops: [.init(color: Color.orvyaInk.opacity(0), location: 0),
                                               .init(color: Color.orvyaInk, location: 0.5),
                                               .init(color: Color.orvyaInk.opacity(0), location: 1)],
                                       startPoint: .leading, endPoint: .trailing)
                            .frame(width: geo.size.width * 0.5)
                            .offset(x: (CGFloat(phase) * 1.5 - 0.5) * geo.size.width)
                    }
                    .mask { base }
                }
            }
        }
    }
}

/// Pílula fixa (sem remover) da habilidade e dos itens citados no balão da pessoa: a habilidade no azul suave do
/// Assistente (`.captain-chip`), os itens na borda cinza sobre o branco.
private struct CaptainTag: View {
    let text: String
    let systemImage: String?
    let accent: Bool

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage { Image(systemName: systemImage).font(.orvya(.caption2)) }
            Text(text).font(.orvya(.caption, weight: .medium)).lineLimit(1)
        }
        .foregroundStyle(accent ? Color.captainAccent : Color.orvyaInk)
        .padding(.horizontal, 8)
        .frame(minHeight: 24)
        .background(accent ? Color.captainBlock : Color.orvyaCard, in: Capsule())
        .overlay(Capsule().strokeBorder(accent ? Color.captainBlockBorder : Color.orvyaLine, lineWidth: 1))
    }
}

/// Fileira que quebra linha quando não cabe (as pílulas, os itens da aba de cima da caixa e as etapas do progresso).
struct CaptainFlow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
            if x > 0, x + size.width > maxWidth {
                y += rowHeight + spacing
                x = 0
                rowHeight = 0
            }
            x += size.width + (x > 0 ? spacing : 0)
            widest = max(widest, x)
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: min(widest, maxWidth), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            if x > bounds.minX, x + size.width > bounds.maxX {
                y += rowHeight + spacing
                x = bounds.minX
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

/// Ícone de cada tipo de item citado com @ (os mesmos dos módulos no menu).
enum CaptainMentionIcon {
    static func name(_ type: String) -> String {
        switch type {
        case "matter": "folder"
        case "contact": "person"
        case "activity": "calendar"
        case "document": "doc.on.doc"
        case "publication": "doc.text"
        default: "at"
        }
    }
}

/// Caixa do ícone dos cartões do que o Assistente propõe (atividade e minuta): 32 pt, cantos de 8 pt, a borda azul clara
/// e o ícone no azul do Assistente.
private struct CaptainCardIcon: View {
    let systemImage: String

    var body: some View {
        Image(systemName: systemImage)
            .font(.orvya(.footnote, weight: .medium))
            .foregroundStyle(Color.captainAccent)
            .frame(width: 32, height: 32)
            .background(Color.orvyaCard, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.captainBlockBorder, lineWidth: 1))
            .accessibilityHidden(true)
    }
}

/// Prazo, tarefa, audiência ou evento proposto (ActivityCard do web): o ícone do tipo, "PRAZO PROPOSTO PELO
/// ASSISTENTE", o título e a data com o processo; "Revisar e criar" abre o formulário de sempre, preenchido, para conferir
/// e salvar; salvo, o cartão mostra "Criado".
private struct CaptainActivityProposalCard: View {
    let proposal: CaptainProposal
    let open: (CaptainProposal, @escaping @MainActor () -> Void) -> Void

    @Environment(SessionStore.self) private var session
    @State private var created = false

    private var type: ActivityType? { ActivityType(rawValue: proposal.type) }

    private var proposedLabel: String {
        switch proposal.type {
        case "DEADLINE": "Prazo proposto pelo Assistente"
        case "HEARING": "Audiência proposta pelo Assistente"
        case "EVENT": "Evento proposto pelo Assistente"
        default: "Tarefa proposta pelo Assistente"
        }
    }

    private var allowed: Bool {
        guard let type, session.me?.isReadOnly != true else { return false }
        return session.member?.canCreateActivity(type) != false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                CaptainCardIcon(systemImage: type?.systemImage ?? "checklist")
                VStack(alignment: .leading, spacing: 2) {
                    Text(proposedLabel.uppercased())
                        .font(.orvya(.caption2, weight: .medium))
                        .tracking(0.4)
                        .foregroundStyle(Color.graphite)
                    Text(proposal.title)
                        .font(.orvya(.subheadline, weight: .medium))
                        .foregroundStyle(Color.orvyaInk)
                        .lineLimit(2)
                    let when = [proposal.date.map { BR.date($0) }, proposal.time.map { "às \($0)" }].compactMap { $0 }.joined(separator: " ")
                    let detail = [when.isEmpty ? nil : when, proposal.matterTitle ?? proposal.contactName].compactMap { $0 }.joined(separator: " · ")
                    if !detail.isEmpty {
                        Text(detail)
                            .font(.orvya(.caption).monospacedDigit())
                            .foregroundStyle(Color.graphite)
                            .lineLimit(2)
                    }
                }
            }
            .accessibilityElement(children: .combine)
            if created {
                Label("Criado", systemImage: "checkmark.circle")
                    .font(.orvya(.footnote, weight: .medium))
                    .foregroundStyle(Color.statusSuccess)
            } else {
                Button("Revisar e criar") { open(proposal) { created = true } }
                    .buttonStyle(CaptainCompactButtonStyle(kind: .primary, tint: .captainAction, height: 34))
                    .disabled(!allowed)
                    .accessibilityHint("Abre o formulário preenchido; nada é criado sozinho.")
                    .accessibilityIdentifier("captain.proposta.criar")
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.captainCard, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.orvyaLine, lineWidth: 1))
    }
}

/// Minuta redigida pelo Assistente (Artifact do web): o ícone, "MINUTA PARA REVISAR", o título e o processo ou contato,
/// com o copiar em cima; a prévia em Markdown (as longas recolhidas, com o esmaecer embaixo e "Ver a minuta inteira") e
/// "Salvar nos documentos" (vinculada ao processo ou contato), que, salva, vira "Abrir documento".
private struct CaptainDocumentCard: View {
    let proposal: CaptainProposal

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(AppRouter.self) private var router
    @State private var expanded = false
    @State private var saving = false
    @State private var savedId: String?
    @State private var copied = false

    private var content: String { proposal.content ?? "" }
    private var long: Bool { content.count > 700 || content.components(separatedBy: "\n").count > 14 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 10) {
                CaptainCardIcon(systemImage: "doc.plaintext")
                VStack(alignment: .leading, spacing: 2) {
                    Text("MINUTA PARA REVISAR")
                        .font(.orvya(.caption2, weight: .medium))
                        .tracking(0.4)
                        .foregroundStyle(Color.graphite)
                    Text(proposal.title)
                        .font(.orvya(.subheadline, weight: .medium))
                        .foregroundStyle(Color.orvyaInk)
                        .lineLimit(2)
                    if let link = [proposal.matterTitle, proposal.contactName].compactMap({ $0 }).joined(separator: " · ").nilIfBlank {
                        Text(link).font(.orvya(.caption)).foregroundStyle(Color.graphite).lineLimit(1)
                    }
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 4)
                Button {
                    UIPasteboard.general.string = CaptainMarkdown.plain(content)
                    copied = true
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 2_000_000_000)
                        copied = false
                    }
                } label: {
                    Image(systemName: copied ? "checkmark" : OrvyaIcon.copy)
                        .font(.orvya(.footnote, weight: .medium))
                        .foregroundStyle(Color.graphite)
                        .frame(width: 36, height: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(copied ? "Copiado" : "Copiar texto")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            Rectangle().fill(Color.orvyaLine).frame(height: 1)
            CaptainMarkdownView(text: content)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(maxHeight: !expanded && long ? 240 : nil, alignment: .top)
                .clipped()
                .overlay(alignment: .bottom) {
                    if !expanded && long {
                        LinearGradient(colors: [Color.orvyaCanvas.opacity(0), Color.orvyaCanvas], startPoint: .top, endPoint: .bottom)
                            .frame(height: 64)
                            .allowsHitTesting(false)
                    }
                }
            Rectangle().fill(Color.orvyaLine).frame(height: 1)
            HStack(spacing: 8) {
                if long {
                    Button(expanded ? "Recolher" : "Ver a minuta inteira") {
                        withAnimation(.easeInOut(duration: 0.2)) { expanded.toggle() }
                    }
                    .font(.orvya(.footnote, weight: .medium))
                    .foregroundStyle(Color.captainAccent)
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 8)
                if let savedId {
                    Button {
                        router.push(.document(id: savedId))
                    } label: {
                        Label("Abrir documento", systemImage: "checkmark.circle")
                    }
                    .buttonStyle(CaptainCompactButtonStyle(kind: .secondary, tint: .orvyaInk, height: 34))
                } else {
                    Button {
                        Task { await save() }
                    } label: {
                        if saving { ProgressView() } else { Text("Salvar nos documentos") }
                    }
                    .buttonStyle(CaptainCompactButtonStyle(kind: .primary, tint: .captainAction, height: 34))
                    .disabled(saving || session.me?.isReadOnly == true)
                    .accessibilityIdentifier("captain.minuta.salvar")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orvyaCanvas, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.captainBlockBorder, lineWidth: 1))
    }

    private func save() async {
        saving = true
        defer { saving = false }
        do {
            let doc = try await DocumentsService(client: session.client).createDraft(
                description: String(proposal.title.prefix(190)),
                contentHtml: CaptainMarkdown.html(content),
                links: DocumentLinks(matterId: proposal.matterId, contactId: proposal.contactId),
                origin: "CAPTAIN",
                blankTemplate: proposal.blankTemplate
            )
            savedId = doc.id
            toasts.success("Minuta salva nos documentos.")
        } catch {
            toasts.error(error)
        }
    }
}

/// Valor novo de uma linha do cartão de alteração (ChangeValue do web): sem o "antes → depois", só o valor novo, com o
/// que mudou em relação ao antigo no peso médio e no azul do Assistente (comparação palavra a palavra). Em textos de mais
/// de três linhas, só as linhas alteradas, com "…" no lugar das outras. Sem valor antigo (criar, excluir), o valor como
/// veio, em até três linhas; apagado, "Em branco".
private struct CaptainChangeValue: View {
    let before: String?
    let after: String?

    private static func isEmpty(_ value: String?) -> Bool { value == nil || value?.isEmpty == true || value == "—" }

    var body: some View {
        if before == nil {
            Text(after ?? "—").lineLimit(3)
        } else if Self.isEmpty(after) {
            Text("Em branco").fontWeight(.medium).foregroundStyle(Color.captainAccent)
        } else {
            let lines = CaptainChangeDiff.lines(CaptainChangeDiff.pieces(before: Self.isEmpty(before) ? "" : (before ?? ""), after: after ?? ""))
            let touched = lines.map { line in line.contains { $0.changed } }
            let shown = lines.count > 3 && touched.contains(true) ? touched : lines.map { _ in true }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(lines.enumerated()), id: \.offset) { n, line in
                    if shown[n] {
                        Text(Self.text(line))
                    } else if n == 0 || shown[n - 1] {
                        Text("…").foregroundStyle(Color.graphite).accessibilityHidden(true)
                    }
                }
            }
        }
    }

    private static func text(_ line: [CaptainChangeDiff.Piece]) -> AttributedString {
        guard !line.isEmpty else { return AttributedString(" ") }
        var out = AttributedString()
        for piece in line {
            var a = AttributedString(piece.text)
            if piece.changed {
                a.font = .orvya(.footnote, weight: .medium)
                a.foregroundColor = Color.captainAccent
            }
            out += a
        }
        return out
    }
}

/// O que mudou num valor de texto: palavras e espaços, marcados pela maior subsequência comum com o valor antigo. O
/// espaço entre duas palavras alteradas entra no destaque; sem valor antigo, tudo é novo.
enum CaptainChangeDiff {
    struct Piece: Equatable {
        var text: String
        var changed: Bool
    }

    /// Palavras e espaços, na ordem.
    static func tokens(_ s: String) -> [String] {
        var out: [String] = []
        var current = ""
        var currentIsSpace = false
        for ch in s {
            let space = ch.isWhitespace
            if !current.isEmpty, space != currentIsSpace {
                out.append(current)
                current = ""
            }
            current.append(ch)
            currentIsSpace = space
        }
        if !current.isEmpty { out.append(current) }
        return out
    }

    static func pieces(before: String, after: String) -> [Piece] {
        let old = tokens(before)
        let now = tokens(after)
        if old.isEmpty || old.count * now.count > 200_000 { return [Piece(text: after, changed: true)] }
        var lcs = Array(repeating: Array(repeating: 0, count: now.count + 1), count: old.count + 1)
        for i in stride(from: old.count - 1, through: 0, by: -1) {
            for j in stride(from: now.count - 1, through: 0, by: -1) {
                lcs[i][j] = old[i] == now[j] ? lcs[i + 1][j + 1] + 1 : max(lcs[i + 1][j], lcs[i][j + 1])
            }
        }
        var changed: [Bool] = []
        var i = 0
        var j = 0
        while j < now.count {
            if i < old.count, old[i] == now[j] {
                changed.append(false)
                i += 1
                j += 1
            } else if i < old.count, lcs[i + 1][j] >= lcs[i][j + 1] {
                i += 1
            } else {
                changed.append(true)
                j += 1
            }
        }
        var out: [Piece] = []
        for (k, text) in now.enumerated() {
            let space = text.allSatisfy(\.isWhitespace)
            let mark = space
                ? (!text.contains("\n") && k > 0 && changed[k - 1] && k + 1 < now.count && changed[k + 1])
                : changed[k]
            if let last = out.last, last.changed == mark {
                out[out.count - 1].text += text
            } else {
                out.append(Piece(text: text, changed: mark))
            }
        }
        return out
    }

    /// Os trechos divididos nas linhas do texto.
    static func lines(_ pieces: [Piece]) -> [[Piece]] {
        var lines: [[Piece]] = [[]]
        for piece in pieces {
            for (n, part) in piece.text.components(separatedBy: "\n").enumerated() {
                if n > 0 { lines.append([]) }
                if !part.isEmpty { lines[lines.count - 1].append(Piece(text: part, changed: piece.changed)) }
            }
        }
        return lines
    }
}

/// Alteração que o Assistente quer fazer (Confirmation do web, o cartão compacto de 10/12/2026): no cinza bem fraco dos
/// cartões, o ícone do que muda e "Título · item" numa linha, cada campo com o valor novo e o que mudou em destaque, o
/// aviso e os botões pequenos "Pode fazer" (ou "Pode excluir", em vermelho) e "Não fazer". Nada é gravado sem o "Pode
/// fazer"; com outras alterações na mesma resposta, a escolha espera as outras (com o "Mudar"); depois, o cartão mostra
/// como terminou, com o link do item.
private struct CaptainApprovalCard: View {
    let name: String
    let approval: CaptainApproval
    let choice: Bool?
    let disabled: Bool
    let decide: (Bool) -> Void

    private var icon: String {
        if name.hasPrefix("excluir_") { return OrvyaIcon.delete }
        if name.hasSuffix("_processo") { return CaptainMentionIcon.name("matter") }
        if name.hasSuffix("_contato") { return name.hasPrefix("criar_") ? "person.badge.plus" : CaptainMentionIcon.name("contact") }
        return "calendar.badge.checkmark"
    }

    private var requested: Bool { approval.state == "requested" }

    private var ending: String? {
        switch approval.state {
        case "denied": "Você recusou. Nada foi gravado."
        case "skipped": "Ficou sem confirmação. Nada foi gravado."
        case "expired": "A confirmação expirou. Nada foi gravado."
        default: nil
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.orvya(.caption, weight: .medium))
                    .foregroundStyle(approval.danger ? Color.statusDanger : Color.captainAccent)
                    .accessibilityHidden(true)
                (Text(approval.title).foregroundStyle(Color.graphite)
                    + Text(approval.item.map { " · \($0)" } ?? "").fontWeight(.medium).foregroundStyle(Color.orvyaInk))
                    .font(.orvya(.footnote))
                    .lineLimit(1)
            }
            if !approval.changes.isEmpty {
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 10, verticalSpacing: 3) {
                    ForEach(Array(approval.changes.enumerated()), id: \.offset) { _, row in
                        GridRow {
                            Text(row.label)
                                .foregroundStyle(Color.graphite)
                                .fixedSize()
                            CaptainChangeValue(before: row.before, after: row.after)
                                .foregroundStyle(Color.orvyaInk)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .font(.orvya(.footnote))
            }
            if let warning = approval.warning, requested {
                Label {
                    Text(warning)
                } icon: {
                    Image(systemName: "exclamationmark.triangle")
                }
                .font(.orvya(.caption))
                .foregroundStyle(approval.danger ? Color.statusDanger : Color.graphite)
            }
            if requested {
                if let choice {
                    HStack(spacing: 4) {
                        Text(choice ? "Vai ser feita · responda as outras para seguir." : "Não vai ser feita · responda as outras para seguir.")
                            .foregroundStyle(Color.graphite)
                        Button("Mudar") { decide(!choice) }
                            .foregroundStyle(Color.captainAccent)
                            .buttonStyle(.plain)
                            .disabled(disabled)
                    }
                    .font(.orvya(.caption))
                } else {
                    HStack(spacing: 8) {
                        Button(approval.danger ? "Pode excluir" : "Pode fazer") { decide(true) }
                            .buttonStyle(CaptainCompactButtonStyle(kind: approval.danger ? .danger : .primary,
                                                                   tint: approval.danger ? nil : .captainAction, height: 32))
                            .accessibilityIdentifier("captain.confirmar")
                        Button("Não fazer") { decide(false) }
                            .buttonStyle(CaptainCompactButtonStyle(kind: .secondary, tint: .orvyaInk, fill: .orvyaCard, height: 32))
                            .accessibilityIdentifier("captain.recusar")
                    }
                    .disabled(disabled)
                    .padding(.top, 2)
                }
            } else if approval.state == "done" {
                HStack(spacing: 6) {
                    Label("Feito", systemImage: "checkmark.circle")
                        .font(.orvya(.caption, weight: .medium))
                        .foregroundStyle(Color.statusSuccess)
                    if let href = approval.resultHref, let url = URL(string: href) {
                        Link("Abrir", destination: url)
                            .font(.orvya(.caption))
                            .foregroundStyle(Color.captainAccent)
                    }
                }
            } else if approval.state == "failed" {
                Label {
                    Text("Não deu certo\(approval.error.map { ": \($0)" } ?? ".")")
                } icon: {
                    Image(systemName: "exclamationmark.circle")
                }
                .font(.orvya(.caption))
                .foregroundStyle(Color.statusDanger)
            } else if let ending {
                Label(ending, systemImage: "xmark.circle")
                    .font(.orvya(.caption))
                    .foregroundStyle(Color.graphite)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.captainCard, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(requested && approval.danger ? Color.statusDanger.opacity(0.4) : Color.orvyaLine, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(approval.title)\(approval.item.map { ": \($0)" } ?? "")")
    }
}

/// Botão compacto em pílula dos cartões do Assistente (40 pt, ou `height`): principal preenchido (no azul do app ou, com
/// `tint`, no azul do Assistente), secundário com o texto no tom (`tint`) sobre o cinza névoa (ou `fill`, como o branco
/// dentro dos blocos azuis) e destrutivo em vermelho.
struct CaptainCompactButtonStyle: ButtonStyle {
    let kind: OrvyaPillKind
    var tint: Color? = nil
    var fill: Color? = nil
    var height: CGFloat = 40
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.orvya(.footnote, weight: .semibold))
            .lineLimit(1)
            .foregroundStyle(foreground)
            .padding(.horizontal, height < 40 ? 14 : 16)
            .frame(minHeight: height)
            .background(background.opacity(configuration.isPressed ? 0.7 : 1), in: Capsule())
            .overlay {
                if kind == .secondary, fill != nil {
                    Capsule().strokeBorder(Color.captainBlockBorder, lineWidth: 1)
                }
            }
            .contentShape(Capsule())
    }

    private var foreground: Color {
        if kind == .secondary { return isEnabled ? (tint ?? Color.brandPrimary) : Color.graphite }
        return isEnabled ? Color.white : Color.graphite
    }

    private var background: Color {
        switch kind {
        case .secondary: return fill ?? Color.orvyaSoft
        case .primary: return isEnabled ? (tint ?? Color.buttonPrimary) : Color.orvyaSoft
        case .danger: return isEnabled ? Color.statusDanger : Color.orvyaSoft
        }
    }
}

/// Ícone de cada habilidade do Assistente (cartões da conversa vazia e folha de habilidades).
enum CaptainSkillIcon {
    static func name(_ id: String) -> String {
        switch id {
        case "resumo": "doc.text.magnifyingglass"
        case "agenda": "calendar"
        case "publicacoes": "doc.text"
        case "audiencia": "building.columns"
        case "cliente": "person.crop.circle"
        case "explicar": "person.wave.2"
        case "pesquisa": "books.vertical"
        case "minuta": "doc.plaintext"
        case "email": "envelope"
        case "revisar": "checkmark.circle"
        case "prazo": "calendar.badge.clock"
        case "tarefas": "checklist"
        case "financeiro": "dollarsign.circle"
        case "analisar": "square.3.layers.3d"
        default: "wand.and.stars"
        }
    }
}

/// Ícone da habilidade no quadrado azul suave do Assistente.
private struct CaptainSkillGlyph: View {
    let id: String

    var body: some View {
        Image(systemName: CaptainSkillIcon.name(id))
            .font(.orvya(.subheadline, weight: .medium))
            .foregroundStyle(Color.captainAccent)
            .frame(width: 32, height: 32)
            .background(Color.captainBlock, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// Folha "Habilidades": no topo o modo de resposta (a análise profunda, como o "/analisar" do web) e depois todas as
/// habilidades do / liberadas para a pessoa, por grupo, com o ícone, o nome e o que cada uma faz. Tocar escolhe e fecha.
struct CaptainSkillsSheet: View {
    let skills: [CaptainSkill]
    var deep = false
    var toggleDeep: (() -> Void)?
    let pick: (CaptainSkill) -> Void
    @Environment(\.dismiss) private var dismiss

    /// Os grupos na ordem em que aparecem.
    private var groups: [String] {
        var seen: [String] = []
        for s in skills where !seen.contains(s.group) { seen.append(s.group) }
        return seen
    }

    var body: some View {
        NavigationStack {
            List {
                Group {
                    if let toggleDeep {
                        Section {
                            Button {
                                toggleDeep()
                                dismiss()
                            } label: {
                                HStack(alignment: .top, spacing: 12) {
                                    CaptainSkillGlyph(id: "analisar")
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Análise profunda").font(.orvya(.body)).foregroundStyle(Color.orvyaInk)
                                        Text("Resposta mais cuidadosa, para casos que pedem análise detalhada. Gasta mais créditos.")
                                            .font(.orvya(.footnote)).foregroundStyle(Color.graphite)
                                    }
                                    Spacer(minLength: 8)
                                    if deep {
                                        Image(systemName: "checkmark")
                                            .font(.orvya(.subheadline, weight: .semibold))
                                            .foregroundStyle(Color.captainAccent)
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                            .buttonStyle(RowPressStyle())
                            .accessibilityElement(children: .combine)
                            .accessibilityAddTraits(deep ? [.isButton, .isSelected] : .isButton)
                            .accessibilityIdentifier("captain.analiseProfunda.habilidade")
                        } header: {
                            MenuSectionTitle(title: "Modo de resposta")
                        }
                    }
                    ForEach(groups, id: \.self) { group in
                        Section {
                            ForEach(skills.filter { $0.group == group }) { s in
                                Button {
                                    pick(s)
                                    dismiss()
                                } label: {
                                    HStack(alignment: .top, spacing: 12) {
                                        CaptainSkillGlyph(id: s.id)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(s.label).font(.orvya(.body)).foregroundStyle(Color.orvyaInk)
                                            Text(s.description).font(.orvya(.footnote)).foregroundStyle(Color.graphite)
                                        }
                                    }
                                    .padding(.vertical, 4)
                                }
                                .buttonStyle(RowPressStyle())
                                .accessibilityElement(children: .combine)
                                .accessibilityAddTraits(.isButton)
                                .accessibilityIdentifier("captain.habilidade")
                            }
                        } header: {
                            MenuSectionTitle(title: group)
                        }
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .listStyle(.plain)
            .navigationTitle("Habilidades")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Fechar") { dismiss() } }.orvyaHeaderTint() }
            }
        }
    }
}

/// Busca de itens do escritório para citar com @ (processo, contato, atividade, documento e publicação).
struct CaptainMentionPicker: View {
    let types: [String]
    let preferredType: String?
    let pick: (CaptainMention) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var type: String = ""
    @State private var results: [CaptainMention]?
    @State private var error: Error?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Tipo", selection: $type) {
                        Text("Todos").tag("")
                        ForEach(types, id: \.self) { t in Text(CaptainMention.typeLabel(t)).tag(t) }
                    }
                    .pickerStyle(.menu)
                }
                Section {
                    if let results {
                        if results.isEmpty {
                            Text("Nada encontrado.").foregroundStyle(Color.graphite)
                        }
                        ForEach(results, id: \.key) { m in
                            Button {
                                pick(m)
                                dismiss()
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(m.label).font(.orvya(.body)).foregroundStyle(Color.orvyaInk).lineLimit(2)
                                    Text([CaptainMention.typeLabel(m.type), m.sublabel].compactMap { $0?.nilIfBlank }.joined(separator: " · "))
                                        .font(.orvya(.caption)).foregroundStyle(Color.graphite).lineLimit(2)
                                }
                            }
                            .accessibilityIdentifier("captain.citar.item")
                        }
                    } else if let error {
                        Text(CaptainErrorText.message(error)).foregroundStyle(Color.statusDanger)
                    } else {
                        ProgressView().frame(maxWidth: .infinity)
                    }
                }
            }
            .orvyaCanvas()
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Buscar no Orvya")
            .navigationTitle("Citar um item")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Fechar") { dismiss() } }.orvyaHeaderTint() }
            }
            .task(id: "\(type)|\(query)") {
                try? await Task.sleep(nanoseconds: 300_000_000)
                guard !Task.isCancelled else { return }
                await search()
            }
            .onAppear {
                if let preferredType, types.contains(preferredType), type.isEmpty { type = preferredType }
            }
        }
    }

    private func search() async {
        do {
            results = try await CaptainService(client: session.client).mentions(query: query.nilIfBlank, type: type.nilIfBlank)
            error = nil
        } catch APIError.cancelled {
        } catch {
            self.error = error
            results = nil
        }
    }
}
