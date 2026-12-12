import AVFoundation
import OrvyaKit
import Speech
import SwiftUI
import UIKit

/// Tela do chat do Captain, aberta pelas entradas (o emblema roxo da barra inferior, a única entrada geral desde 11/12/2026,
/// e o "Perguntar ao Captain" dos detalhes): sempre uma conversa nova, em branco ou já com o item citado. Uma barra só no
/// topo, com os botões padrão do app (pedido do dono do produto em 11/12/2026, depois do print com duas barras): o voltar
/// à esquerda, o logotipo (ou o título da conversa) no meio e, à direita, "Conversas" (as guardadas, numa folha) e "Nova
/// conversa". Escolher uma conversa na folha a abre aqui mesmo, no lugar da atual.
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

/// Conversa com o Captain: as mensagens (a resposta chegando em tempo real), as etapas de consulta, os cartões de
/// proposta e de confirmação e o campo de mensagem, com o "+" (citar um item com @ e usar uma habilidade).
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
    /// Áudio: a fala vira texto no aparelho e vai como mensagem (o áudio não é enviado nem guardado).
    @State private var dictation = CaptainDictation()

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

    var body: some View {
        Group {
            if let model {
                conversation(model)
            } else {
                LoadingStateView()
            }
        }
        .navigationTitle(model?.chat?.title ?? "Captain")
        .navigationBarTitleDisplayMode(.inline)
        // Uma barra só, com os botões do topo do app: o logotipo do Captain no meio da conversa nova (o título da
        // conversa nas guardadas) e, à direita, as conversas guardadas e a conversa nova, no azul dos botões do cabeçalho.
        .toolbar {
            if model?.chat == nil {
                ToolbarItem(placement: .principal) { CaptainLogo(beta: true) }
            }
            if let onHistory {
                ToolbarItem(placement: .topBarTrailing) { Group {
                    Button(action: onHistory) {
                        Label("Conversas", systemImage: "clock.arrow.circlepath")
                    }
                    .accessibilityHint("Abre as conversas guardadas")
                    .accessibilityIdentifier("captain.historico")
                }.orvyaHeaderTint() }
            }
            if let onNew, canStartNew {
                ToolbarItem(placement: .topBarTrailing) { Group {
                    Button(action: onNew) {
                        Label("Nova conversa", systemImage: "square.and.pencil")
                    }
                    .accessibilityIdentifier("captain.nova")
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
        .onDisappear {
            model?.cancelAll()
            dictation.cancel()
        }
        .onChange(of: scenePhase) { _, phase in
            // Fora do app a gravação para (sem enviar nada).
            if phase != .active, dictation.phase == .recording { dictation.cancel() }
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
        .confirmationDialog("Gerar a resposta de novo?", isPresented: $confirmRegenerate, titleVisibility: .visible) {
            Button("Gerar de novo") { model?.regenerate() }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("A resposta atual sai da conversa e a nova usa créditos do Captain do mês.")
        }
        // Na troca de apps e no seletor de apps, a conversa fica coberta (o conteúdo é sigiloso).
        .overlay {
            if scenePhase != .active {
                ZStack {
                    Color.orvyaCanvas
                    CaptainMark(size: 44)
                }
                .ignoresSafeArea()
                .accessibilityHidden(true)
            }
        }
    }

    // MARK: - Conversa

    /// A conversa (Conversation do AI Elements, no web): as mensagens, o fim que puxa a rolagem e o campo embaixo.
    private func conversation(_ model: CaptainChatModel) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 24) {
                    if model.loading {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
                    } else if let error = model.loadError {
                        ErrorStateView(error: error) { await model.load() }
                    } else if model.messages.isEmpty {
                        intro(model)
                    }
                    ForEach(model.messages) { m in
                        if m.isUser {
                            CaptainUserBubble(message: m, skillLabel: m.skill.map { id in skills.first { $0.id == id }?.label ?? id })
                                .id(m.id)
                        } else {
                            CaptainAnswerView(message: m,
                                              live: model.liveId == m.id,
                                              isLast: m.id == model.messages.last?.id,
                                              canRegenerate: model.canRegenerate,
                                              choice: { model.choice(for: $0) },
                                              choose: { approval, approved in model.choose(approval, in: m, approved: approved) },
                                              regenerate: { confirmRegenerate = true },
                                              stop: { model.stop() },
                                              openProposal: open(_:))
                                .id(m.id)
                        }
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
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.orvyaCanvas)
            .captainLinks(router)
            // A resposta chegando: desce junto só se a pessoa está no fim.
            .onChange(of: model.messages.last?.content) { _, _ in
                if atBottom { proxy.scrollTo("captain.fim", anchor: .bottom) }
            }
            .onChange(of: model.messages.last?.parts.count) { _, _ in
                if atBottom { proxy.scrollTo("captain.fim", anchor: .bottom) }
            }
            // Mensagem nova (enviada ou recebida): sempre vai ao fim.
            .onChange(of: model.messages.count) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("captain.fim", anchor: .bottom) }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                composer(model)
                    // Fora do fim, o botão redondo de voltar ao fim flutua logo acima do campo (sem mexer no layout).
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
                            .offset(y: -46)
                            .transition(.opacity)
                        }
                    }
            }
        }
        // Contêiner: o identificador da tela não cobre os dos botões e do campo (captain.mais, captain.campo…).
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("captain.conversa.tela")
    }

    /// Primeiro nome de quem usa, para o convite da conversa vazia.
    private var firstName: String? {
        session.me?.user.name.split(separator: " ").first.map(String.init)
    }

    /// As habilidades sugeridas acima do campo na conversa vazia: a semana, o resumo do processo, a triagem das
    /// publicações e a minuta (as que existirem para a pessoa) e, depois delas, as demais.
    private var suggestions: [CaptainSkill] {
        let preferred = ["agenda", "resumo", "publicacoes", "minuta"].compactMap { id in skills.first { $0.id == id } }
        let rest = skills.filter { s in !preferred.contains(where: { $0.id == s.id }) }
        return Array((preferred + rest).prefix(4))
    }

    /// Conversa vazia, como a do web (ConversationEmptyState): o emblema animado do Captain, o convite com o primeiro
    /// nome e o que dá para pedir; as sugestões ficam logo acima do campo.
    private func intro(_ model: CaptainChatModel) -> some View {
        VStack(spacing: 14) {
            CaptainEmblem(size: 56)
            VStack(spacing: 6) {
                Text("Comece a usar o Captain\(firstName.map { ", \($0)" } ?? "")")
                    .font(.orvya(.title3, weight: .semibold))
                    .foregroundStyle(Color.orvyaInk)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Text(model.skill?.description ?? "Precisa de um resumo do processo, quer conferir os prazos da semana ou redigir uma minuta?")
                    .font(.orvya(.subheadline))
                    .foregroundStyle(Color.graphite)
                    .multilineTextAlignment(.center)
                Text("O Captain pode errar: confira antes de usar.")
                    .font(.orvya(.caption))
                    .foregroundStyle(Color.graphite)
                    .multilineTextAlignment(.center)
                    .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 48)
        .padding(.horizontal, 12)
    }

    /// Escolha de uma habilidade (sugestão, folha ou "/" digitado): a pílula entra no campo; se ela pede um item e nenhum
    /// foi citado, abre a escolha do @; senão, o campo ganha o foco.
    private func choose(_ s: CaptainSkill, _ model: CaptainChatModel) {
        model.skill = s
        if s.mention != nil, model.mentions.isEmpty {
            showMentions = true
        } else {
            composerFocused = true
        }
    }

    // MARK: - Campo de mensagem

    /// Status para o campo: o da configuração do chat (a mais recente) ou o guardado na sessão.
    private var status: CaptainStatus? { config?.status ?? CaptainStore.shared.status }

    /// Aviso dos créditos do mês: acabando (amarelo) ou acabados (vermelho, o campo fica desabilitado), como no web.
    @ViewBuilder private func creditsNotice(_ status: CaptainStatus?) -> some View {
        if let credits = status?.credits {
            if credits.blocked {
                BannerView(text: status?.reason ?? "Os créditos do Captain deste mês acabaram. Eles voltam no dia 1º do próximo mês.",
                           tone: .danger, systemImage: "bolt.slash")
                    .accessibilityIdentifier("captain.creditos.acabaram")
            } else if credits.low {
                BannerView(text: "Restam \(CaptainCredits.format(credits.left)) dos \(CaptainCredits.label(credits.total)) do Captain neste mês. Quando acabarem, ele volta a responder no dia 1º.",
                           tone: .warning, systemImage: "bolt")
                    .accessibilityIdentifier("captain.creditos.acabando")
            }
        }
    }

    /// O campo (PromptInput do AI Elements, na linha única do web): uma moldura só, com o "+" (citar um item, usar uma
    /// habilidade e a análise profunda), o texto (que cresce até 6 linhas) e enviar/parar numa linha; as pílulas da
    /// habilidade, dos itens citados e da análise profunda ficam acima, na mesma moldura, só quando existem.
    private func composer(_ model: CaptainChatModel) -> some View {
        @Bindable var model = model
        let status = self.status
        let canChat = status?.canChat ?? true
        let hasChips = model.skill != nil || !model.mentions.isEmpty || model.deep
        return VStack(alignment: .leading, spacing: 10) {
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
                BannerView(text: status?.reason ?? "O Captain está indisponível no momento.", tone: .warning, systemImage: "exclamationmark.triangle")
            }
            // Sugestões (Suggestion do AI Elements): só na conversa vazia, antes de escolher uma habilidade.
            if model.messages.isEmpty, !model.loading, model.skill == nil, canChat, !suggestions.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(suggestions) { s in
                            CaptainSuggestionCard(skill: s) { choose(s, model) }
                                .accessibilityIdentifier("captain.sugestao")
                        }
                        if skills.count > suggestions.count {
                            Button { showSkills = true } label: {
                                Label("Ver todas", systemImage: "square.grid.2x2")
                                    .font(.orvya(.subheadline, weight: .semibold))
                                    .foregroundStyle(Color.captainAccent)
                                    .padding(.horizontal, 16)
                                    .frame(maxHeight: .infinity)
                                    .background(Color.captainBlock, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("captain.habilidades.todas")
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, OrvyaLayout.margin)
                }
                .scrollIndicators(.hidden)
                .padding(.horizontal, -OrvyaLayout.margin)
                .accessibilityLabel("Sugestões do Captain")
            }
            VStack(alignment: .leading, spacing: 0) {
                if hasChips {
                    ScrollView(.horizontal) {
                        HStack(spacing: 6) {
                            if model.deep {
                                CaptainChip(text: "Análise profunda", systemImage: "square.3.layers.3d", color: .captainAccent) { model.deep = false }
                                    .accessibilityIdentifier("captain.analiseProfunda.pilula")
                            }
                            if let skill = model.skill {
                                CaptainChip(text: "/\(skill.label)", systemImage: CaptainSkillIcon.name(skill.id), color: .captainAccent) { model.skill = nil }
                            }
                            ForEach(model.mentions) { m in
                                CaptainChip(text: m.label, systemImage: CaptainMentionIcon.name(m.type), color: .orvyaInk) { model.removeMention(m) }
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 1)
                    }
                    .scrollIndicators(.hidden)
                    .padding(.top, 8)
                }
                if dictation.phase != .idle {
                    dictationBar(model)
                } else {
                    HStack(alignment: .bottom, spacing: 4) {
                        // "+": citar um item (@), usar uma habilidade (/) e a análise profunda; os anexos entram depois aqui.
                        Menu {
                            Button { showMentions = true } label: { Label("Citar um item do Orvya", systemImage: "at") }
                                .disabled(model.mentions.count >= CaptainChatModel.maxMentions)
                                .accessibilityIdentifier("captain.citar")
                            Button { showSkills = true } label: { Label("Usar uma habilidade", systemImage: "wand.and.stars") }
                                .disabled(skills.isEmpty || model.skill != nil)
                                .accessibilityIdentifier("captain.habilidades")
                            Button { model.deep.toggle() } label: {
                                Label(model.deep ? "Desligar a análise profunda" : "Análise profunda",
                                      systemImage: model.deep ? "checkmark" : "square.3.layers.3d")
                            }
                            .accessibilityHint("Resposta mais cuidadosa, para casos que pedem análise detalhada. Gasta mais créditos.")
                            .accessibilityIdentifier("captain.analiseProfunda")
                        } label: {
                            Image(systemName: "plus")
                                .font(.orvya(.body, weight: .medium))
                                .foregroundStyle(Color.orvyaIcon)
                                .frame(width: 36, height: 36)
                                .contentShape(Circle())
                        }
                        .disabled(!canChat || model.streaming)
                        .accessibilityLabel("Mais opções")
                        .accessibilityHint("Citar um item do Orvya, usar uma habilidade ou ligar a análise profunda")
                        .accessibilityIdentifier("captain.mais")
                        TextField(model.skill?.placeholder ?? "Pergunte ao Captain", text: $model.text, axis: .vertical)
                            .lineLimit(1...6)
                            .font(.orvya(.body))
                            .padding(.vertical, 8)
                            .frame(minHeight: 36)
                            .focused($composerFocused)
                            .disabled(!canChat)
                            .accessibilityLabel("Mensagem para o Captain")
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
                        if model.streaming {
                            Button { model.stop() } label: {
                                Image(systemName: "stop.fill")
                                    .font(.orvya(.caption, weight: .bold))
                                    .foregroundStyle(Color.orvyaCanvas)
                                    .frame(width: 34, height: 34)
                                    .background(Color.orvyaInk, in: Circle())
                            }
                            .accessibilityLabel("Parar a resposta")
                            .accessibilityIdentifier("captain.parar")
                        } else {
                            // Sem texto: o microfone, para falar em vez de digitar (o texto transcrito é enviado).
                            if model.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, canChat {
                                Button { Task { await record(model) } } label: {
                                    Image(systemName: "mic")
                                        .font(.orvya(.body, weight: .medium))
                                        .foregroundStyle(Color.orvyaIcon)
                                        .frame(width: 36, height: 36)
                                        .contentShape(Circle())
                                }
                                .accessibilityLabel("Enviar áudio")
                                .accessibilityHint("Fale a mensagem; o texto transcrito é enviado ao Captain")
                                .accessibilityIdentifier("captain.audio")
                            }
                            Button {
                                model.send()
                            } label: {
                                Image(systemName: "arrow.up")
                                    .font(.orvya(.body, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 34, height: 34)
                                    .background(model.canSend && canChat ? Color.captainAction : Color.graphite.opacity(0.35), in: Circle())
                            }
                            .disabled(!model.canSend || !canChat)
                            .accessibilityLabel("Enviar")
                            .accessibilityIdentifier("captain.enviar")
                        }
                    }
                    .padding(.leading, 4)
                    .padding(.trailing, 5)
                    .padding(.vertical, 5)
                }
            }
            .background {
                // Tocar na moldura leva ao texto, como numa caixa de mensagem de verdade.
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Color.orvyaCard)
                    .shadow(color: .black.opacity(0.06), radius: 10, y: 2)
                    .onTapGesture { if dictation.phase == .idle { composerFocused = true } }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(composerFocused || dictation.phase != .idle ? Color.captainAccent.opacity(0.6) : Color.orvyaLine, lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
        .padding(.horizontal, OrvyaLayout.margin)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .background(Color.orvyaCanvas)
    }

    // MARK: - Áudio

    /// Gravando o áudio, no lugar da linha do campo: o X descarta, o ponto vermelho pulsa ao lado do tempo e das barrinhas
    /// da voz, e o botão roxo para e envia (o texto transcrito vai como mensagem). Transcrevendo, o botão mostra o
    /// indicador e "Transcrevendo…" fica no lugar do tempo.
    private func dictationBar(_ model: CaptainChatModel) -> some View {
        let transcribing = dictation.phase == .transcribing
        return HStack(spacing: 4) {
            Button { dictation.cancel() } label: {
                Image(systemName: "xmark")
                    .font(.orvya(.body, weight: .medium))
                    .foregroundStyle(Color.orvyaIcon)
                    .frame(width: 36, height: 36)
                    .contentShape(Circle())
            }
            .disabled(transcribing)
            .accessibilityLabel("Descartar o áudio")
            .accessibilityIdentifier("captain.audio.descartar")
            HStack(spacing: 8) {
                if transcribing {
                    Text("Transcrevendo…")
                        .font(.orvya(.body))
                        .foregroundStyle(Color.graphite)
                } else {
                    Circle()
                        .fill(Color.statusDanger)
                        .frame(width: 10, height: 10)
                        .opacity(dictation.pulse ? 1 : 0.3)
                    Text(dictation.elapsedText)
                        .font(.orvya(.body))
                        .monospacedDigit()
                        .foregroundStyle(Color.orvyaInk)
                    ChatLevelMeter(levels: dictation.levels)
                        .frame(height: 24)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
            .padding(.horizontal, 6)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(transcribing ? "Transcrevendo o áudio" : "Gravando áudio, \(dictation.elapsedText)")
            Button { Task { await finishDictation(model) } } label: {
                ZStack {
                    Circle().fill(transcribing ? Color.graphite.opacity(0.35) : Color.captainAction)
                    if transcribing {
                        ProgressView().tint(.white).controlSize(.small)
                    } else {
                        Image(systemName: "arrow.up")
                            .font(.orvya(.body, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                }
                .frame(width: 34, height: 34)
            }
            .disabled(transcribing)
            .accessibilityLabel("Enviar áudio")
            .accessibilityIdentifier("captain.audio.enviar")
        }
        .padding(.leading, 4)
        .padding(.trailing, 5)
        .padding(.vertical, 5)
    }

    private func record(_ model: CaptainChatModel) async {
        composerFocused = false
        model.notice = nil
        if let problem = await dictation.start(onLimit: { Task { await finishDictation(model) } }) {
            model.notice = problem
        }
    }

    private func finishDictation(_ model: CaptainChatModel) async {
        switch await dictation.finish() {
        case .success(let text):
            model.text = text
            model.send()
        case .failure(let problem):
            model.notice = problem.message
        }
    }

    // MARK: - Propostas

    private func open(_ p: CaptainProposal) {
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
        c.onSaved = { _ in toasts.success("Atividade criada.") }
        activityRequest = ActivityFormRequest(type: type, editId: nil, context: c)
    }
}

// MARK: - Peças da conversa

/// Pílula removível do campo (análise profunda, habilidade escolhida, item citado), no roxo suave do Captain.
struct CaptainChip: View {
    let text: String
    let systemImage: String?
    let color: Color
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
        .foregroundStyle(color)
        .padding(.leading, 10)
        .padding(.trailing, 4)
        .frame(minHeight: 30)
        .background(Color.captainBlock, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.captainBlockBorder, lineWidth: 1))
    }
}

/// Mensagem da pessoa (Message "user" do AI Elements): balão cinza à direita, até 80% da largura, com a habilidade e os
/// itens citados em pílulas dentro dele, em cima do texto; os anexos ficam acima do balão.
private struct CaptainUserBubble: View {
    let message: CaptainMessage
    let skillLabel: String?

    var body: some View {
        HStack {
            Spacer(minLength: 64)
            VStack(alignment: .trailing, spacing: 6) {
                ForEach(message.parts.filter { $0.type == "attachment" }, id: \.self) { p in
                    Label(p.name ?? "Arquivo", systemImage: "paperclip").font(.orvya(.footnote)).foregroundStyle(Color.graphite)
                }
                VStack(alignment: .leading, spacing: 8) {
                    if skillLabel != nil || !message.mentions.isEmpty {
                        CaptainFlow(spacing: 6) {
                            if let skillLabel {
                                CaptainTag(text: "/\(skillLabel)", systemImage: "wand.and.stars", tone: .ai)
                            }
                            ForEach(message.mentions) { m in
                                CaptainTag(text: m.label, systemImage: CaptainMentionIcon.name(m.type), tone: .neutral)
                            }
                        }
                    }
                    if !message.content.isEmpty {
                        Text(message.content)
                            .font(.orvya(.body))
                            .foregroundStyle(Color.orvyaInk)
                            .textSelection(.enabled)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Color.orvyaSoft, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Resposta do Captain (Message "assistant" do AI Elements): sem balão, na largura toda, com a marca, o nome e o horário
/// em cima. O texto em Markdown, as consultas (ChainOfThought) e os cartões na ordem em que chegaram; enquanto chega, o
/// cursor no fim do texto e o cartão de progresso com a etapa atual e o tempo (as consultas ficam nele e, terminada a
/// resposta, voltam como blocos recolhidos no lugar). Embaixo, as ações só com ícones: copiar, compartilhar e, na
/// última, gerar de novo.
private struct CaptainAnswerView: View {
    let message: CaptainMessage
    let live: Bool
    let isLast: Bool
    let canRegenerate: Bool
    let choice: (CaptainApproval) -> Bool?
    let choose: (CaptainApproval, Bool) -> Void
    let regenerate: () -> Void
    let stop: () -> Void
    let openProposal: (CaptainProposal) -> Void

    @State private var startedAt = Date()
    @State private var copied = false

    private enum Segment {
        case text(String)
        case tools([CaptainPart])
        case approval(CaptainApproval)
    }

    /// Texto, consultas e alterações na ordem em que chegaram; consultas seguidas viram um só bloco.
    private var segments: [Segment] {
        var out: [Segment] = []
        for part in message.parts {
            if part.type == "text" {
                if let t = part.text, !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { out.append(.text(t)) }
            } else if part.type == "tool" {
                if let approval = part.approval {
                    out.append(.approval(approval))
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

    /// Etapa mostrada no progresso: a consulta em curso, ou escrevendo, ou pensando.
    private var progressLabel: String {
        if let running = message.parts.last(where: { $0.type == "tool" && $0.approval == nil && $0.summary == nil }) {
            return "\(running.label ?? "Consultando o Orvya")…"
        }
        return message.content.isEmpty ? "Pensando…" : "Escrevendo…"
    }

    var body: some View {
        let shown = segments
        let lastText = shown.lastIndex(where: { segment in
            if case .text = segment { return true }
            return false
        })
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                CaptainMark(size: 14)
                Text("Captain").font(.orvya(.caption, weight: .semibold)).foregroundStyle(Color.orvyaInk)
                if let at = message.createdAt {
                    Text(BR.time(at)).font(.orvya(.caption).monospacedDigit()).foregroundStyle(Color.graphite)
                }
            }
            .accessibilityHidden(true)
            ForEach(Array(shown.enumerated()), id: \.offset) { i, segment in
                switch segment {
                case let .text(t):
                    // O cursor no fim do texto enquanto ele chega.
                    CaptainMarkdownView(text: live && i == lastText ? t + "▍" : t)
                case let .tools(tools):
                    // Enquanto a resposta chega, as consultas ficam no cartão de progresso.
                    if !live { CaptainToolSteps(tools: tools) }
                case let .approval(approval):
                    CaptainApprovalCard(approval: approval, choice: choice(approval), disabled: live) { approved in
                        choose(approval, approved)
                    }
                }
            }
            ForEach(Array(message.proposals.enumerated()), id: \.offset) { _, p in
                CaptainProposalCard(proposal: p, open: { openProposal(p) })
            }
            if live {
                CaptainProgressCard(label: progressLabel, startedAt: startedAt, stop: stop)
            }
            if message.status == "STOPPED" {
                Text("Resposta interrompida.").font(.orvya(.caption)).foregroundStyle(Color.graphite)
            } else if message.status == "FAILED" {
                VStack(alignment: .leading, spacing: 8) {
                    BannerView(text: message.error ?? "O Captain não conseguiu responder agora.", tone: .danger, systemImage: "exclamationmark.triangle")
                    if isLast, canRegenerate {
                        Button("Tentar de novo", action: regenerate)
                            .buttonStyle(CaptainCompactButtonStyle(kind: .secondary, tint: .captainAccent))
                            .accessibilityIdentifier("captain.tentarDeNovo")
                    }
                }
            }
            if !live, message.status != "FAILED", !message.content.isEmpty {
                actions
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .onChange(of: live) { _, isLive in
            if isLive { startedAt = Date() }
        }
    }

    /// Ações da resposta (MessageActions): só os ícones, discretos, com o nome na leitura de tela.
    private var actions: some View {
        HStack(spacing: 2) {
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
            ShareLink(item: CaptainMarkdown.plain(message.content)) {
                actionIcon("square.and.arrow.up")
            }
            .accessibilityLabel("Compartilhar resposta")
            .accessibilityIdentifier("captain.compartilhar")
            if isLast, canRegenerate {
                Button(action: regenerate) { actionIcon("arrow.clockwise") }
                    .accessibilityLabel("Gerar a resposta de novo")
                    .accessibilityIdentifier("captain.gerarDeNovo")
            }
        }
        .buttonStyle(.plain)
        .padding(.leading, -9)
    }

    private func actionIcon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.orvya(.footnote, weight: .medium))
            .foregroundStyle(Color.graphite)
            .frame(width: 36, height: 36)
            .contentShape(Rectangle())
    }
}

/// Consultas ao Orvya de uma resposta (ChainOfThought do AI Elements): recolhidas num cabeçalho ("Lendo o processo", ou
/// "3 consultas ao Orvya"); abertas, cada consulta com o que encontrou, ligadas por uma linha fina.
private struct CaptainToolSteps: View {
    let tools: [CaptainPart]
    @State private var open = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { open.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle")
                    Text(tools.count == 1 ? (tools[0].label ?? "Consulta ao Orvya") : "\(tools.count) consultas ao Orvya")
                    Image(systemName: "chevron.down")
                        .font(.orvya(.caption2, weight: .semibold))
                        .rotationEffect(.degrees(open ? 180 : 0))
                }
                .font(.orvya(.footnote))
                .foregroundStyle(Color.graphite)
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
                                Circle().fill(Color.graphite.opacity(0.55)).frame(width: 6, height: 6).padding(.top, 6)
                                if i < tools.count - 1 {
                                    Rectangle().fill(Color.orvyaLine).frame(width: 1).frame(maxHeight: .infinity)
                                }
                            }
                            .frame(width: 6)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(t.label ?? "Consulta ao Orvya").font(.orvya(.footnote, weight: .medium)).foregroundStyle(Color.orvyaInk)
                                Text(t.summary ?? "sem resposta").font(.orvya(.caption)).foregroundStyle(Color.graphite)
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

/// Progresso da resposta em curso: o emblema trabalhando, a etapa atual com o brilho, o tempo total e, como no web, só o
/// ícone de pausa (sem fundo) para parar.
private struct CaptainProgressCard: View {
    let label: String
    let startedAt: Date
    let stop: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            CaptainEmblem(size: 22, working: true)
            CaptainShimmerText(text: label, font: .orvya(.footnote))
                .lineLimit(1)
            Spacer(minLength: 8)
            TimelineView(.periodic(from: startedAt, by: 1)) { context in
                Text(Self.elapsed(context.date.timeIntervalSince(startedAt)))
                    .font(.orvya(.caption).monospacedDigit())
                    .foregroundStyle(Color.graphite)
            }
            .accessibilityLabel("Tempo da resposta")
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
        .padding(.leading, 12)
        .padding(.trailing, 4)
        .padding(.vertical, 6)
        .background(Color.orvyaCard, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.captainBlockBorder, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("captain.progresso")
    }

    static func elapsed(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds))
        return s < 60 ? "\(s) s" : "\(s / 60) min \(s % 60) s"
    }
}

/// Texto com o brilho que passa enquanto o Captain trabalha (Shimmer do AI Elements); parado com "Reduzir movimento".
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

/// Pílula fixa (sem remover) da habilidade e dos itens citados no balão da pessoa.
private struct CaptainTag: View {
    let text: String
    let systemImage: String?
    let tone: StatusTone

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage { Image(systemName: systemImage).font(.orvya(.caption2)) }
            Text(text).font(.orvya(.caption, weight: .medium)).lineLimit(1)
        }
        .foregroundStyle(tone == .neutral ? Color.orvyaInk : tone.color)
        .padding(.horizontal, 8)
        .frame(minHeight: 24)
        .background(Color.orvyaCard, in: Capsule())
        .overlay(Capsule().strokeBorder(tone == .neutral ? Color.orvyaLine : tone.color.opacity(0.4), lineWidth: 1))
    }
}

/// Fileira que quebra linha quando não cabe (as pílulas do balão da pessoa).
private struct CaptainFlow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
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
            let size = view.sizeThatFits(.unspecified)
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

/// Ícone de cada tipo de item citado com @.
enum CaptainMentionIcon {
    static func name(_ type: String) -> String {
        switch type {
        case "matter": "folder"
        case "contact": "person"
        case "activity": "calendar"
        case "document": "doc"
        case "publication": "doc.text"
        default: "at"
        }
    }
}

/// Proposta, como o cartão do web: o ícone do tipo num quadrado de borda roxa clara, o TIPO, o título e a data com o
/// processo; atividade com "Conferir e salvar" (abre o formulário preenchido; nada é criado sozinho), minuta com copiar
/// e compartilhar.
private struct CaptainProposalCard: View {
    let proposal: CaptainProposal
    let open: () -> Void

    @State private var copied = false

    private var kind: String {
        proposal.isDocument ? "Minuta" : (ActivityType(rawValue: proposal.type)?.label ?? "Atividade")
    }

    /// O ícone do tipo, o mesmo das atividades do app; minuta, o documento.
    private var icon: String {
        proposal.isDocument ? "doc.plaintext" : (ActivityType(rawValue: proposal.type)?.systemImage ?? "checklist")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: icon)
                    .font(.orvya(.footnote, weight: .medium))
                    .foregroundStyle(Color.captainAccent)
                    .frame(width: 32, height: 32)
                    .background(Color.orvyaCard, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.captainBlockBorder, lineWidth: 1))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(kind.uppercased())
                        .font(.orvya(.caption2, weight: .medium))
                        .tracking(0.4)
                        .foregroundStyle(Color.graphite)
                    Text(proposal.title)
                        .font(.orvya(.subheadline, weight: .medium))
                        .foregroundStyle(Color.orvyaInk)
                    let when = [proposal.date.map { BR.date($0) }, proposal.time].compactMap { $0 }.joined(separator: " às ")
                    let detail = [when.isEmpty ? nil : when, proposal.matterTitle ?? proposal.contactName].compactMap { $0 }.joined(separator: " · ")
                    if !detail.isEmpty {
                        Text(detail)
                            .font(.orvya(.caption).monospacedDigit())
                            .foregroundStyle(proposal.type == "DEADLINE" ? Color.statusDanger : Color.graphite)
                    }
                }
            }
            .accessibilityElement(children: .combine)
            if proposal.isDocument, let content = proposal.content {
                Text(content).font(.orvya(.footnote)).foregroundStyle(Color.orvyaInk).lineLimit(6)
                HStack(spacing: 8) {
                    Button(copied ? "Copiado" : "Copiar") {
                        UIPasteboard.general.string = content
                        copied = true
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 2_000_000_000)
                            copied = false
                        }
                    }
                    .buttonStyle(CaptainCompactButtonStyle(kind: .secondary, tint: .captainAccent))
                    ShareLink("Compartilhar", item: content)
                        .buttonStyle(CaptainCompactButtonStyle(kind: .secondary, tint: .captainAccent))
                }
            } else {
                if let d = proposal.description, !d.isEmpty {
                    Text(d).font(.orvya(.footnote)).foregroundStyle(Color.graphite).lineLimit(4)
                }
                Button("Conferir e salvar", action: open)
                    .buttonStyle(CaptainCompactButtonStyle(kind: .primary, tint: .captainAction))
                    .accessibilityHint("Abre o formulário preenchido; nada é criado sozinho.")
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orvyaCard, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.orvyaLine, lineWidth: 1))
    }
}

/// Cartão de confirmação: o que muda (antes → depois), o aviso e Recusar/Confirmar; decidido, a situação.
private struct CaptainApprovalCard: View {
    let approval: CaptainApproval
    let choice: Bool?
    let disabled: Bool
    let decide: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(approval.title).font(.orvya(.subheadline, weight: .semibold))
                    .foregroundStyle(approval.danger ? Color.statusDanger : Color.orvyaInk)
                Spacer(minLength: 8)
                StatusBadge(text: approval.stateLabel, tone: tone)
            }
            if let item = approval.item, !item.isEmpty {
                Text(item).font(.orvya(.body)).foregroundStyle(Color.orvyaInk)
            }
            ForEach(Array(approval.changes.enumerated()), id: \.offset) { _, row in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(row.label).font(.orvya(.footnote)).foregroundStyle(Color.graphite)
                    if let before = row.before, !before.isEmpty {
                        Text(before).font(.orvya(.footnote)).strikethrough().foregroundStyle(Color.graphite)
                        Image(systemName: "arrow.right").font(.orvya(.caption2)).foregroundStyle(Color.graphite).accessibilityLabel("para")
                    }
                    Text(row.after ?? "—").font(.orvya(.footnote, weight: .medium)).foregroundStyle(Color.orvyaInk)
                }
                .accessibilityElement(children: .combine)
            }
            if let warning = approval.warning {
                Text(warning).font(.orvya(.caption)).foregroundStyle(Color.statusWarning)
            }
            if let error = approval.error, approval.state == "failed" {
                Text(error).font(.orvya(.caption)).foregroundStyle(Color.statusDanger)
            }
            if let href = approval.resultHref, approval.state == "done", let url = URL(string: href) {
                Link("Abrir", destination: url).font(.orvya(.footnote, weight: .semibold))
            }
            if approval.isPending {
                if let choice {
                    Text(choice ? "Você confirmou. Responda aos outros cartões desta resposta." : "Você recusou. Responda aos outros cartões desta resposta.")
                        .font(.orvya(.caption))
                        .foregroundStyle(Color.graphite)
                } else {
                    HStack(spacing: 8) {
                        Button("Recusar") { decide(false) }
                            .buttonStyle(CaptainCompactButtonStyle(kind: .secondary, tint: .captainAccent))
                            .accessibilityIdentifier("captain.recusar")
                        Button("Confirmar") { decide(true) }
                            .buttonStyle(CaptainCompactButtonStyle(kind: approval.danger ? .danger : .primary, tint: approval.danger ? nil : .captainAction))
                            .accessibilityIdentifier("captain.confirmar")
                    }
                    .disabled(disabled)
                    .padding(.top, 2)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orvyaCard, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(approval.danger ? Color.statusDanger.opacity(0.5) : Color.orvyaLine, lineWidth: 1))
    }

    private var tone: StatusTone {
        switch approval.state {
        case "done": .success
        case "failed", "denied": .danger
        case "requested": .warning
        default: .neutral
        }
    }
}

/// Botão compacto em pílula dos cartões do Captain (40 pt): principal preenchido (no azul do app ou, com `tint`, no roxo
/// do Captain), secundário com o texto no tom (`tint`) sobre o cinza névoa (ou `fill`, como o branco dentro dos blocos
/// roxos) e destrutivo em vermelho.
struct CaptainCompactButtonStyle: ButtonStyle {
    let kind: OrvyaPillKind
    var tint: Color? = nil
    var fill: Color? = nil
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.orvya(.footnote, weight: .semibold))
            .lineLimit(1)
            .foregroundStyle(foreground)
            .padding(.horizontal, 16)
            .frame(minHeight: 40)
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

/// Ícone de cada habilidade do Captain (cartões da conversa vazia e folha de habilidades).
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

/// Ícone da habilidade no quadrado violeta suave da IA.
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

/// Sugestão da conversa vazia (Suggestion do AI Elements), na fileira acima do campo: o ícone, o nome e o que a
/// habilidade faz, num cartão tocável.
struct CaptainSuggestionCard: View {
    let skill: CaptainSkill
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: CaptainSkillIcon.name(skill.id))
                        .font(.orvya(.footnote, weight: .medium))
                        .foregroundStyle(Color.captainAccent)
                    Text(skill.label)
                        .font(.orvya(.subheadline, weight: .semibold))
                        .foregroundStyle(Color.orvyaInk)
                        .lineLimit(1)
                }
                Text(skill.description)
                    .font(.orvya(.footnote))
                    .foregroundStyle(Color.graphite)
                    .lineLimit(2, reservesSpace: true)
                    .multilineTextAlignment(.leading)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(width: 220, alignment: .leading)
            .background(Color.orvyaSoft, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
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

// MARK: - Áudio do Captain

/// Áudio do Captain: grava a fala (AAC, mono) e a transcreve em português pelo reconhecimento de fala do iPhone, no
/// próprio aparelho quando ele tem o modelo de português (senão pelo serviço da Apple, até 1 minuto por áudio). Só o texto
/// vai ao Captain, como se tivesse sido digitado; o arquivo do áudio é apagado logo depois da transcrição.
@MainActor
@Observable
final class CaptainDictation {
    enum Phase { case idle, recording, transcribing }

    /// Problema para mostrar à pessoa (nil: a gravação foi descartada, nada a dizer).
    struct Problem: Error { let message: String? }

    private(set) var phase: Phase = .idle
    private(set) var elapsed: TimeInterval = 0
    private(set) var levels: [Float] = []
    private(set) var pulse = true
    @ObservationIgnored private var recorder: AVAudioRecorder?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var url: URL?
    @ObservationIgnored private var limit: TimeInterval = 60
    @ObservationIgnored private var onLimit: (() -> Void)?
    /// Muda a cada começo e a cada descarte: um começo que ainda esperava as permissões quando a conversa fechou (ou a
    /// pessoa descartou) não liga o microfone depois.
    @ObservationIgnored private var attempt = 0

    var elapsedText: String {
        let s = Int(elapsed)
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    /// Começa a gravar; devolve o problema para a pessoa quando não dá. `onLimit`: chamado uma vez quando o tempo máximo
    /// acaba (3 minutos no aparelho, 1 minuto pelo serviço da Apple), para enviar o que foi dito.
    func start(onLimit: @escaping () -> Void) async -> String? {
        guard phase == .idle else { return nil }
        attempt += 1
        let current = attempt
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "pt-BR")), recognizer.isAvailable else {
            return "O reconhecimento de fala em português não está disponível neste iPhone agora."
        }
        guard await AVAudioApplication.requestRecordPermission() else {
            return "Permita o microfone em Ajustes › Orvya para enviar áudio ao Captain."
        }
        guard current == attempt else { return nil }
        guard await Self.speechAuthorized() else {
            return "Permita o reconhecimento de fala em Ajustes › Orvya para enviar áudio ao Captain."
        }
        // Descartado (ou outro começo) enquanto esperava as permissões: não grava.
        guard current == attempt, phase == .idle else { return nil }
        limit = recognizer.supportsOnDeviceRecognition ? 180 : 60
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
            try session.setActive(true)
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("captain-\(UUID().uuidString).m4a")
            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: 44_100,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
            ]
            let r = try AVAudioRecorder(url: file, settings: settings)
            r.isMeteringEnabled = true
            guard r.record() else { return "Não foi possível começar a gravação." }
            recorder = r
            url = file
            elapsed = 0
            levels = []
            self.onLimit = onLimit
            phase = .recording
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
            return nil
        } catch {
            return "Não foi possível começar a gravação."
        }
    }

    private func tick() {
        guard let recorder, phase == .recording else { return }
        elapsed = recorder.currentTime
        recorder.updateMeters()
        let db = recorder.averagePower(forChannel: 0)
        levels.append(max(0, min(1, (db + 50) / 50)))
        if levels.count > 40 { levels.removeFirst(levels.count - 40) }
        if Int(elapsed * 10) % 5 == 0 { pulse.toggle() }
        if elapsed >= limit, let done = onLimit {
            onLimit = nil
            recorder.pause()
            done()
        }
    }

    /// Para a gravação e transcreve: o texto dito, ou o problema para a pessoa.
    func finish() async -> Result<String, Problem> {
        guard phase == .recording, let recorder, let url else { return .failure(Problem(message: nil)) }
        let duration = recorder.currentTime
        recorder.stop()
        stopRecording()
        guard duration >= 1 else {
            try? FileManager.default.removeItem(at: url)
            self.url = nil
            phase = .idle
            return .failure(Problem(message: "O áudio ficou curto demais. Fale a mensagem e toque em enviar."))
        }
        phase = .transcribing
        let result = await Self.transcribe(url)
        try? FileManager.default.removeItem(at: url)
        // Descartado no meio da transcrição (a tela fechou): nada a enviar.
        guard phase == .transcribing else { return .failure(Problem(message: nil)) }
        self.url = nil
        phase = .idle
        return result
    }

    /// Descarta a gravação, sem enviar.
    func cancel() {
        attempt += 1
        guard phase != .idle else { return }
        recorder?.stop()
        recorder?.deleteRecording()
        stopRecording()
        if let url { try? FileManager.default.removeItem(at: url) }
        url = nil
        phase = .idle
    }

    private func stopRecording() {
        timer?.invalidate()
        timer = nil
        recorder = nil
        onLimit = nil
        levels = []
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Autorização do reconhecimento de fala (pedida na primeira vez). Fora do ator principal: a resposta chega numa fila
    /// qualquer.
    nonisolated private static func speechAuthorized() async -> Bool {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: return true
        case .notDetermined:
            return await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { status in continuation.resume(returning: status == .authorized) }
            }
        default: return false
        }
    }

    /// Transcreve o arquivo em português, com pontuação, no aparelho quando ele tem o modelo.
    nonisolated private static func transcribe(_ url: URL) async -> Result<String, Problem> {
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "pt-BR")) else {
            return .failure(Problem(message: "O reconhecimento de fala em português não está disponível neste iPhone."))
        }
        defer { withExtendedLifetime(recognizer) {} }
        let request = SFSpeechURLRecognitionRequest(url: url)
        request.shouldReportPartialResults = false
        request.taskHint = .dictation
        request.addsPunctuation = true
        if recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }
        let once = CaptainOnce()
        return await withCheckedContinuation { continuation in
            _ = recognizer.recognitionTask(with: request) { result, error in
                if let result, result.isFinal {
                    let text = result.bestTranscription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard once.claim() else { return }
                    continuation.resume(returning: text.isEmpty
                        ? .failure(Problem(message: "Não entendi o áudio. Tente falar mais perto do microfone."))
                        : .success(text))
                } else if error != nil {
                    guard once.claim() else { return }
                    continuation.resume(returning: .failure(Problem(message: "Não entendi o áudio. Tente falar mais perto do microfone.")))
                }
            }
        }
    }
}

/// Garante uma resposta só para a transcrição (o reconhecimento pode chamar de volta mais de uma vez).
private final class CaptainOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false

    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if done { return false }
        done = true
        return true
    }
}
