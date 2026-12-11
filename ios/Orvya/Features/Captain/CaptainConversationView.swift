import OrvyaKit
import SwiftUI
import UIKit

/// Tela do chat do Captain, aberta por todas as entradas (o Captain da barra inferior, o botão do topo das abas, o Menu e
/// o "Perguntar ao Captain" dos detalhes): sempre uma conversa nova, em branco ou já com o item citado. Uma barra só no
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
            CaptainSkillsSheet(skills: skills) { pickedSkill = $0 }
        }
        .sheet(item: $activityRequest) { request in
            ActivityFormView(request: request)
        }
        .confirmationDialog("Gerar a resposta de novo?", isPresented: $confirmRegenerate, titleVisibility: .visible) {
            Button("Gerar de novo") { model?.regenerate() }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("A resposta atual sai da conversa e a nova conta como outra resposta do Captain na franquia do mês.")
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

    private func conversation(_ model: CaptainChatModel) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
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
                                              openProposal: open(_:),
                                              copy: { text in
                                                  UIPasteboard.general.string = text
                                                  toasts.success("Copiado.")
                                              })
                                .id(m.id)
                        }
                    }
                    Color.clear.frame(height: 1).id("captain.fim")
                }
                .padding(.horizontal, OrvyaLayout.margin)
                .padding(.vertical, 12)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.orvyaCanvas)
            .captainLinks(router)
            .onChange(of: model.messages.last?.content) { _, _ in
                proxy.scrollTo("captain.fim", anchor: .bottom)
            }
            .onChange(of: model.messages.count) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("captain.fim", anchor: .bottom) }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                composer(model)
            }
        }
        .accessibilityIdentifier("captain.conversa.tela")
    }

    /// Primeiro nome de quem usa, para o convite da conversa vazia.
    private var firstName: String? {
        session.me?.user.name.split(separator: " ").first.map(String.init)
    }

    /// Até quatro habilidades sugeridas na conversa vazia: a semana, o resumo do processo, a triagem das publicações e a
    /// minuta (as que existirem para a pessoa); na falta de alguma, as primeiras da lista.
    private var suggestions: [CaptainSkill] {
        let preferred = ["agenda", "resumo", "publicacoes", "minuta"].compactMap { id in skills.first { $0.id == id } }
        let rest = skills.filter { s in !preferred.contains(where: { $0.id == s.id }) }
        return Array((preferred + rest).prefix(4))
    }

    /// Conversa vazia, como a do web: o emblema animado do Captain, o convite com o primeiro nome e as habilidades
    /// sugeridas em cartões (o nome e o que cada uma faz), no lugar da fileira de atalhos acima do teclado.
    private func intro(_ model: CaptainChatModel) -> some View {
        VStack(spacing: 18) {
            CaptainEmblem(size: 56)
            VStack(spacing: 6) {
                Text("Comece a usar o Captain\(firstName.map { ", \($0)" } ?? "")")
                    .font(.orvya(.title3, weight: .semibold))
                    .foregroundStyle(Color.orvyaInk)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Text(model.skill?.description ?? "Pergunte sobre processos, prazos e publicações, ou peça uma minuta.")
                    .font(.orvya(.subheadline))
                    .foregroundStyle(Color.graphite)
                    .multilineTextAlignment(.center)
            }
            if model.skill == nil, !suggestions.isEmpty {
                VStack(spacing: 8) {
                    ForEach(suggestions) { s in
                        CaptainSkillCard(skill: s) { choose(s, model) }
                            .accessibilityIdentifier("captain.sugestao")
                    }
                }
                if skills.count > suggestions.count {
                    Button("Ver todas as habilidades") { showSkills = true }
                        .font(.orvya(.subheadline, weight: .semibold))
                        .foregroundStyle(Color.brandPrimary)
                        .accessibilityIdentifier("captain.habilidades.todas")
                }
            }
            Text("O Captain pode errar: confira antes de usar. Cada resposta conta na franquia do mês.")
                .font(.orvya(.caption))
                .foregroundStyle(Color.graphite)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 20)
    }

    /// Escolha de uma habilidade (cartão, folha ou "/" digitado): a pílula entra no campo; se ela pede um item e nenhum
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

    private func composer(_ model: CaptainChatModel) -> some View {
        @Bindable var model = model
        let canChat = config?.status.canChat ?? CaptainStore.shared.status?.canChat ?? true
        return VStack(alignment: .leading, spacing: 8) {
            if let notice = model.notice {
                HStack(alignment: .top) {
                    BannerView(text: notice, tone: .warning, systemImage: "exclamationmark.triangle")
                    Button { model.notice = nil } label: { Image(systemName: "xmark").font(.orvya(.footnote)) }
                        .accessibilityLabel("Fechar aviso")
                        .foregroundStyle(Color.graphite)
                }
            }
            if !canChat {
                BannerView(text: config?.status.reason ?? "O Captain está indisponível no momento.", tone: .warning, systemImage: "exclamationmark.triangle")
            }
            // A habilidade escolhida e os itens citados, removíveis, logo acima do campo.
            if model.skill != nil || !model.mentions.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        if let skill = model.skill {
                            CaptainChip(text: "/\(skill.label)", systemImage: "wand.and.stars", tone: .ai) { model.skill = nil }
                        }
                        ForEach(model.mentions) { m in
                            CaptainChip(text: "@\(m.label)", systemImage: nil, tone: .info) { model.removeMention(m) }
                        }
                    }
                    .padding(.vertical, 1)
                }
                .scrollIndicators(.hidden)
            }
            HStack(alignment: .bottom, spacing: 8) {
                // "+": citar um item (@) e usar uma habilidade (/); os anexos entram depois neste mesmo menu.
                Menu {
                    Button { showMentions = true } label: { Label("Citar um item", systemImage: "at") }
                        .disabled(model.mentions.count >= CaptainChatModel.maxMentions)
                        .accessibilityIdentifier("captain.citar")
                    Button { showSkills = true } label: { Label("Usar uma habilidade", systemImage: "wand.and.stars") }
                        .disabled(skills.isEmpty)
                        .accessibilityIdentifier("captain.habilidades")
                } label: {
                    Image(systemName: "plus")
                        .font(.orvya(.body, weight: .semibold))
                        .foregroundStyle(Color.orvyaIcon)
                        .frame(width: 36, height: 36)
                        .background(Color.orvyaSoft, in: Circle())
                }
                .disabled(!canChat || model.streaming)
                .accessibilityLabel("Citar um item ou usar uma habilidade")
                .accessibilityIdentifier("captain.mais")
                TextField(model.skill?.placeholder ?? "Pergunte ao Captain", text: $model.text, axis: .vertical)
                    .lineLimit(1...6)
                    .font(.orvya(.body))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .frame(minHeight: 36)
                    .background(Color.orvyaSoft, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .focused($composerFocused)
                    .disabled(!canChat)
                    .accessibilityIdentifier("captain.campo")
                    .onChange(of: model.text) { old, new in
                        if new.count == old.count + 1, new.hasSuffix("@"), model.mentions.count < CaptainChatModel.maxMentions {
                            // "@" digitado no fim abre a busca de itens.
                            model.text.removeLast()
                            showMentions = true
                        } else if old.isEmpty, new == "/", !skills.isEmpty {
                            // "/" no começo abre as habilidades, como no web.
                            model.text = ""
                            showSkills = true
                        }
                    }
                if model.streaming {
                    Button { model.stop() } label: {
                        Image(systemName: "stop.fill")
                            .font(.orvya(.footnote))
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .background(Color.orvyaInk, in: Circle())
                    }
                    .accessibilityLabel("Parar a resposta")
                    .accessibilityIdentifier("captain.parar")
                } else {
                    Button {
                        model.send()
                    } label: {
                        Image(systemName: "arrow.up")
                            .font(.orvya(.body, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .background(model.canSend && canChat ? Color.buttonPrimary : Color.graphite.opacity(0.4), in: Circle())
                    }
                    .disabled(!model.canSend || !canChat)
                    .accessibilityLabel("Enviar")
                    .accessibilityIdentifier("captain.enviar")
                }
            }
        }
        .padding(.horizontal, OrvyaLayout.margin)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background(Color.orvyaCanvas)
        .overlay(alignment: .top) { OrvyaDivider() }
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

/// Pílula removível (habilidade escolhida, item citado).
struct CaptainChip: View {
    let text: String
    let systemImage: String?
    let tone: StatusTone
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage { Image(systemName: systemImage).font(.orvya(.caption)) }
            Text(text).font(.orvya(.footnote, weight: .medium)).lineLimit(1)
            Button(action: remove) {
                Image(systemName: "xmark").font(.orvya(.caption2, weight: .bold))
            }
            .accessibilityLabel("Remover \(text)")
        }
        .foregroundStyle(tone.color)
        .padding(.horizontal, 10)
        .frame(minHeight: 30)
        .background(tone.color.opacity(0.12), in: Capsule())
    }
}

/// Mensagem da pessoa, à direita, num balão azul-claro: a habilidade, o texto, os anexos e os itens citados.
private struct CaptainUserBubble: View {
    let message: CaptainMessage
    let skillLabel: String?

    var body: some View {
        HStack {
            Spacer(minLength: 56)
            VStack(alignment: .trailing, spacing: 4) {
                if let skillLabel {
                    Text("/\(skillLabel)").font(.orvya(.caption, weight: .medium)).foregroundStyle(Color.aiViolet)
                }
                if !message.content.isEmpty {
                    Text(message.content)
                        .font(.orvya(.body))
                        .foregroundStyle(Color.orvyaInk)
                        .textSelection(.enabled)
                }
                ForEach(message.parts.filter { $0.type == "attachment" }, id: \.self) { p in
                    Label(p.name ?? "Arquivo", systemImage: "paperclip").font(.orvya(.footnote)).foregroundStyle(Color.graphite)
                }
                if !message.mentions.isEmpty {
                    Text(message.mentions.map { "@\($0.label)" }.joined(separator: "  "))
                        .font(.orvya(.caption))
                        .foregroundStyle(Color.brandPrimary)
                        .multilineTextAlignment(.trailing)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(ChatPalette.bubbleOut, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .accessibilityElement(children: .combine)
    }
}

/// Resposta do Captain: a marca, o nome e o horário em cima; as consultas feitas (só a atual enquanto responde, depois
/// recolhidas numa linha); o texto em Markdown, os cartões de confirmação e as propostas; e as ações (copiar,
/// compartilhar e, na última, gerar de novo), com ícone e nome.
private struct CaptainAnswerView: View {
    let message: CaptainMessage
    let live: Bool
    let isLast: Bool
    let canRegenerate: Bool
    let choice: (CaptainApproval) -> Bool?
    let choose: (CaptainApproval, Bool) -> Void
    let regenerate: () -> Void
    let openProposal: (CaptainProposal) -> Void
    let copy: (String) -> Void

    @State private var stepsOpen = false

    /// Consultas às ferramentas (sem os cartões de confirmação).
    private var steps: [CaptainPart] { message.parts.filter { $0.type == "tool" && $0.approval == nil } }
    private var running: CaptainPart? { live ? steps.last(where: { $0.summary == nil }) : nil }
    private var done: [CaptainPart] { steps.filter { $0.summary != nil } }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                CaptainMark(size: 14)
                Text("Captain").font(.orvya(.caption, weight: .medium)).foregroundStyle(Color.orvyaInk)
                if let at = message.createdAt {
                    Text(BR.time(at)).font(.orvya(.caption).monospacedDigit()).foregroundStyle(Color.graphite)
                }
            }
            .accessibilityHidden(true)
            if !done.isEmpty { stepsSummary }
            if let running {
                HStack(spacing: 10) {
                    CaptainEmblem(size: 22, working: true)
                    Text("\(running.label ?? "Consultando o Orvya")…").font(.orvya(.footnote)).foregroundStyle(Color.graphite)
                }
                .accessibilityElement(children: .combine)
            } else if live && message.content.isEmpty {
                HStack(spacing: 10) {
                    CaptainEmblem(size: 22, working: true)
                    Text("Pensando…").font(.orvya(.footnote)).foregroundStyle(Color.graphite)
                }
                .accessibilityElement(children: .combine)
            }
            ForEach(Array(message.parts.enumerated()), id: \.offset) { _, part in
                if part.type == "text" {
                    CaptainMarkdownView(text: part.text ?? "")
                } else if part.type == "tool", let approval = part.approval {
                    CaptainApprovalCard(approval: approval, choice: choice(approval), disabled: live) { approved in
                        choose(approval, approved)
                    }
                }
            }
            if message.parts.isEmpty && !message.content.isEmpty {
                CaptainMarkdownView(text: message.content)
            }
            ForEach(Array(message.proposals.enumerated()), id: \.offset) { _, p in
                CaptainProposalCard(proposal: p, open: { openProposal(p) }, copy: copy)
            }
            if message.status == "STOPPED" {
                Text("Resposta interrompida.").font(.orvya(.caption)).foregroundStyle(Color.graphite)
            } else if message.status == "FAILED", let error = message.error {
                Text(error).font(.orvya(.caption)).foregroundStyle(Color.statusDanger)
            }
            if !live, !message.content.isEmpty {
                // Com ícone e nome; sem espaço (texto grande), só os ícones, com o nome na leitura de tela.
                ViewThatFits(in: .horizontal) {
                    actions.labelStyle(.titleAndIcon)
                    actions.labelStyle(.iconOnly)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    /// As consultas concluídas numa linha ("Consultou o Orvya · 3 etapas"), que abre a lista com o resumo de cada uma.
    private var stepsSummary: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { stepsOpen.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle")
                    Text(done.count == 1 ? "Consultou o Orvya · 1 etapa" : "Consultou o Orvya · \(done.count) etapas")
                    Image(systemName: stepsOpen ? "chevron.up" : "chevron.down").font(.orvya(.caption2, weight: .semibold))
                }
                .font(.orvya(.caption))
                .foregroundStyle(Color.graphite)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(stepsOpen ? "Recolhe as etapas" : "Mostra as etapas")
            .accessibilityIdentifier("captain.etapas")
            if stepsOpen {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(done.enumerated()), id: \.offset) { _, part in
                        Text([part.label, part.summary].compactMap { $0 }.joined(separator: " · "))
                            .font(.orvya(.caption))
                            .foregroundStyle(Color.graphite)
                            .lineLimit(2)
                    }
                }
                .padding(.leading, 20)
            }
        }
    }

    private var actions: some View {
        HStack(spacing: 18) {
            Button { copy(CaptainMarkdown.plain(message.content)) } label: { Label("Copiar", systemImage: OrvyaIcon.copy) }
            ShareLink(item: CaptainMarkdown.plain(message.content)) { Label("Compartilhar", systemImage: "square.and.arrow.up") }
            if isLast, canRegenerate {
                Button(action: regenerate) { Label("Gerar de novo", systemImage: "arrow.clockwise") }
                    .accessibilityIdentifier("captain.gerarDeNovo")
            }
        }
        .buttonStyle(.plain)
        .font(.orvya(.caption, weight: .medium))
        .foregroundStyle(Color.graphite)
        .tint(Color.graphite)
        .fixedSize()
    }
}

/// Proposta de atividade ("Conferir e salvar" abre o formulário preenchido; nada é criado sozinho) ou minuta (copiar e
/// compartilhar).
private struct CaptainProposalCard: View {
    let proposal: CaptainProposal
    let open: () -> Void
    let copy: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text((proposal.isDocument ? "Minuta" : (ActivityType(rawValue: proposal.type)?.label ?? "Atividade")).uppercased())
                .font(.orvya(.caption2, weight: .semibold))
                .tracking(0.5)
                .foregroundStyle(Color.aiViolet)
            Text(proposal.title).font(.orvya(.body, weight: .semibold)).foregroundStyle(Color.orvyaInk)
            if let date = proposal.date {
                Text([BR.date(date), proposal.time].compactMap { $0 }.joined(separator: " às "))
                    .font(.orvya(.subheadline, weight: proposal.type == "DEADLINE" ? .semibold : .regular).monospacedDigit())
                    .foregroundStyle(proposal.type == "DEADLINE" ? Color.statusDanger : Color.orvyaInk)
            }
            if let m = proposal.matterTitle ?? proposal.contactName {
                Text(m).font(.orvya(.subheadline)).foregroundStyle(Color.brandPrimary).lineLimit(2)
            }
            if proposal.isDocument, let content = proposal.content {
                Text(content).font(.orvya(.footnote)).foregroundStyle(Color.orvyaInk).lineLimit(6)
                HStack(spacing: 8) {
                    Button("Copiar") { copy(content) }
                        .buttonStyle(CaptainCompactButtonStyle(kind: .secondary))
                    ShareLink("Compartilhar", item: content)
                        .buttonStyle(CaptainCompactButtonStyle(kind: .secondary))
                }
                .padding(.top, 2)
            } else {
                if let d = proposal.description, !d.isEmpty {
                    Text(d).font(.orvya(.footnote)).foregroundStyle(Color.graphite).lineLimit(4)
                }
                Button("Conferir e salvar", action: open)
                    .buttonStyle(CaptainCompactButtonStyle(kind: .primary))
                    .padding(.top, 2)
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
                            .buttonStyle(CaptainCompactButtonStyle(kind: .secondary))
                            .accessibilityIdentifier("captain.recusar")
                        Button("Confirmar") { decide(true) }
                            .buttonStyle(CaptainCompactButtonStyle(kind: approval.danger ? .danger : .primary))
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

/// Botão compacto em pílula dos cartões do Captain (40 pt): principal no azul do app, secundário no cinza névoa com o texto
/// azul e destrutivo em vermelho, como as pílulas largas do app, no tamanho de um cartão.
struct CaptainCompactButtonStyle: ButtonStyle {
    let kind: OrvyaPillKind
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.orvya(.footnote, weight: .semibold))
            .lineLimit(1)
            .foregroundStyle(foreground)
            .padding(.horizontal, 16)
            .frame(minHeight: 40)
            .background(background.opacity(configuration.isPressed ? 0.7 : 1), in: Capsule())
            .contentShape(Capsule())
    }

    private var foreground: Color {
        if kind == .secondary { return isEnabled ? Color.brandPrimary : Color.graphite }
        return isEnabled ? Color.white : Color.graphite
    }

    private var background: Color {
        switch kind {
        case .secondary: return Color.orvyaSoft
        case .primary: return isEnabled ? Color.buttonPrimary : Color.orvyaSoft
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
            .foregroundStyle(Color.aiViolet)
            .frame(width: 32, height: 32)
            .background(Color.aiViolet.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// Habilidade sugerida na conversa vazia: o ícone, o nome e o que ela faz, num cartão tocável.
struct CaptainSkillCard: View {
    let skill: CaptainSkill
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 12) {
                CaptainSkillGlyph(id: skill.id)
                VStack(alignment: .leading, spacing: 2) {
                    Text(skill.label).font(.orvya(.subheadline, weight: .semibold)).foregroundStyle(Color.orvyaInk)
                    Text(skill.description)
                        .font(.orvya(.footnote))
                        .foregroundStyle(Color.graphite)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.orvyaCard, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.orvyaLine, lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// Folha "Habilidades": todas as habilidades do / liberadas para a pessoa, por grupo, com o ícone, o nome e o que cada uma
/// faz. Tocar escolhe e fecha.
struct CaptainSkillsSheet: View {
    let skills: [CaptainSkill]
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
