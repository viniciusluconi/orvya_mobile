import OrvyaKit
import SwiftUI
import UIKit

/// Conversa com o Captain: as mensagens (a resposta chegando em tempo real), as etapas de consulta, os cartões de
/// proposta e de confirmação e o campo com as habilidades do / e os itens citados com @.
struct CaptainConversationView: View {
    let initialChat: CaptainChat?
    let draft: CaptainDraft?
    let onChatChanged: (CaptainChat) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(AppRouter.self) private var router
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.scenePhase) private var scenePhase

    @State private var model: CaptainChatModel?
    @State private var config: CaptainChatConfig?
    @State private var showMentions = false
    @State private var confirmRegenerate = false
    @State private var activityRequest: ActivityFormRequest?
    @State private var draftApplied = false
    @FocusState private var composerFocused: Bool

    init(chat: CaptainChat?, draft: CaptainDraft?, onChatChanged: @escaping (CaptainChat) -> Void) {
        initialChat = chat
        self.draft = draft
        self.onChatChanged = onChatChanged
    }

    var body: some View {
        Group {
            if let model {
                conversation(model)
            } else {
                LoadingStateView()
            }
        }
        .navigationTitle(model?.chat?.title ?? "Nova conversa")
        .navigationBarTitleDisplayMode(.inline)
        // Conversa nova: o logotipo do Captain no título, com o selo Beta, como a página do chat do web.
        .toolbar {
            if model?.chat == nil {
                ToolbarItem(placement: .principal) { CaptainLogo(beta: true) }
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
                LazyVStack(alignment: .leading, spacing: 14) {
                    if model.loading {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
                    } else if let error = model.loadError {
                        ErrorStateView(error: error) { await model.load() }
                    } else if model.messages.isEmpty {
                        intro
                    }
                    ForEach(model.messages) { m in
                        if m.isUser {
                            CaptainUserBubble(message: m)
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
                                                  toasts.success("Resposta copiada.")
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

    /// Conversa vazia, como a do web: o emblema animado do Captain, o convite com o primeiro nome e a explicação.
    private var intro: some View {
        VStack(spacing: 12) {
            CaptainEmblem(size: 56)
            VStack(spacing: 4) {
                Text("Comece a usar o Captain\(firstName.map { ", \($0)" } ?? "")")
                    .font(.orvya(.callout, weight: .medium))
                    .foregroundStyle(Color.orvyaInk)
                    .multilineTextAlignment(.center)
                Text("Precisa de um resumo do processo, quer conferir os prazos da semana ou redigir uma minuta?")
                    .font(.orvya(.subheadline))
                    .foregroundStyle(Color.graphite)
                    .multilineTextAlignment(.center)
                Text("Escolha uma habilidade abaixo ou cite itens com @. O Captain pode errar: confira antes de usar.")
                    .font(.orvya(.footnote))
                    .foregroundStyle(Color.graphite)
                    .multilineTextAlignment(.center)
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 32)
        .padding(.horizontal, 12)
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
            if let skill = model.skill {
                HStack(spacing: 6) {
                    CaptainChip(text: "/\(skill.label)", systemImage: "wand.and.stars", tone: .ai) { model.skill = nil }
                    Spacer(minLength: 0)
                }
            } else if model.text.isEmpty, let skills = config?.skills, !skills.isEmpty, canChat {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(skills) { s in
                            Button {
                                model.skill = s
                                if s.mention != nil, model.mentions.isEmpty { showMentions = true } else { composerFocused = true }
                            } label: {
                                Text(s.label)
                                    .font(.orvya(.footnote, weight: .medium))
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 32)
                                    .foregroundStyle(Color.orvyaInk)
                                    .background(Color.orvyaSoft, in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint(s.description)
                        }
                    }
                    .padding(.vertical, 1)
                }
                .scrollIndicators(.hidden)
                .accessibilityLabel("Habilidades do Captain")
            }
            if !model.mentions.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        ForEach(model.mentions) { m in
                            CaptainChip(text: "@\(m.label)", systemImage: nil, tone: .info) { model.removeMention(m) }
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
            HStack(alignment: .bottom, spacing: 8) {
                Button { showMentions = true } label: {
                    Image(systemName: "at")
                        .font(.orvya(.body, weight: .semibold))
                        .frame(width: 36, height: 36)
                        .background(Color.orvyaSoft, in: Circle())
                }
                .foregroundStyle(Color.orvyaIcon)
                .disabled(model.mentions.count >= CaptainChatModel.maxMentions || !canChat)
                .accessibilityLabel("Citar um item do Orvya")
                .accessibilityIdentifier("captain.citar")
                TextField(model.skill?.placeholder ?? "Pergunte ao Captain", text: $model.text, axis: .vertical)
                    .lineLimit(1...6)
                    .font(.orvya(.body))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color.orvyaSoft, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .focused($composerFocused)
                    .disabled(!canChat)
                    .accessibilityIdentifier("captain.campo")
                    .onChange(of: model.text) { old, new in
                        // "@" digitado no fim abre a busca de itens.
                        if new.count == old.count + 1, new.hasSuffix("@"), model.mentions.count < CaptainChatModel.maxMentions {
                            model.text.removeLast()
                            showMentions = true
                        }
                    }
                if model.streaming {
                    Button { model.stop() } label: {
                        Image(systemName: "stop.fill")
                            .font(.orvya(.body))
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

/// Mensagem da pessoa, à direita, com os itens citados e a habilidade.
private struct CaptainUserBubble: View {
    let message: CaptainMessage

    var body: some View {
        HStack {
            Spacer(minLength: 48)
            VStack(alignment: .trailing, spacing: 4) {
                if let skill = message.skill {
                    Text("/\(skill)").font(.orvya(.caption, weight: .medium)).foregroundStyle(Color.aiViolet)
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
                        .font(.orvya(.footnote))
                        .foregroundStyle(Color.brandPrimary)
                        .multilineTextAlignment(.trailing)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(ChatPalette.bubbleOut, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .accessibilityElement(children: .combine)
    }
}

/// Resposta do Captain: etapas de consulta, texto em Markdown, propostas, cartões de confirmação e as ações (copiar,
/// compartilhar, gerar de novo).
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

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // A marca, o nome e o horário em cima da resposta, como no web.
            HStack(spacing: 6) {
                CaptainMark(size: 14)
                Text("Captain").font(.orvya(.caption, weight: .medium)).foregroundStyle(Color.orvyaInk)
                if let at = message.createdAt {
                    Text(BR.time(at)).font(.orvya(.caption).monospacedDigit()).foregroundStyle(Color.graphite)
                }
            }
            .accessibilityHidden(true)
            ForEach(Array(message.parts.enumerated()), id: \.offset) { _, part in
                partView(part)
            }
            if message.parts.isEmpty && !message.content.isEmpty {
                CaptainMarkdownView(text: message.content)
            }
            if live && message.content.isEmpty && !message.parts.contains(where: { $0.type == "tool" && $0.summary == nil }) {
                HStack(spacing: 10) {
                    CaptainEmblem(size: 22, working: true)
                    Text("Pensando…").font(.orvya(.footnote)).foregroundStyle(Color.graphite)
                }
                .accessibilityElement(children: .combine)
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
                HStack(spacing: 16) {
                    Button { copy(CaptainMarkdown.plain(message.content)) } label: { Label("Copiar", systemImage: OrvyaIcon.copy) }
                    ShareLink(item: CaptainMarkdown.plain(message.content)) { Label("Compartilhar", systemImage: "square.and.arrow.up") }
                    if isLast, canRegenerate {
                        Button(action: regenerate) { Label("Gerar de novo", systemImage: "arrow.clockwise") }
                            .accessibilityIdentifier("captain.gerarDeNovo")
                    }
                }
                .labelStyle(.iconOnly)
                .font(.orvya(.footnote))
                .foregroundStyle(Color.graphite)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private func partView(_ part: CaptainPart) -> some View {
        switch part.type {
        case "text":
            CaptainMarkdownView(text: part.text ?? "")
        case "tool":
            if let approval = part.approval {
                CaptainApprovalCard(approval: approval, choice: choice(approval), disabled: live) { approved in
                    choose(approval, approved)
                }
            } else {
                HStack(spacing: 6) {
                    if part.summary == nil && live {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: "checkmark.circle").foregroundStyle(Color.graphite)
                    }
                    Text([part.label, part.summary].compactMap { $0 }.joined(separator: " · "))
                        .font(.orvya(.caption))
                        .foregroundStyle(Color.graphite)
                        .lineLimit(2)
                }
                .accessibilityElement(children: .combine)
            }
        default:
            EmptyView()
        }
    }
}

/// Proposta de atividade (abre o formulário preenchido) ou minuta (copiar ou compartilhar).
private struct CaptainProposalCard: View {
    let proposal: CaptainProposal
    let open: () -> Void
    let copy: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(proposal.isDocument ? "Minuta" : (ActivityType(rawValue: proposal.type)?.label ?? "Atividade"))
                .font(.orvya(.caption, weight: .medium))
                .foregroundStyle(Color.graphite)
            Text(proposal.title).font(.orvya(.body, weight: .semibold)).foregroundStyle(Color.orvyaInk)
            if let date = proposal.date {
                Text([BR.date(date), proposal.time].compactMap { $0 }.joined(separator: " às "))
                    .font(.orvya(.subheadline).monospacedDigit())
                    .foregroundStyle(proposal.type == "DEADLINE" ? Color.statusDanger : Color.orvyaInk)
            }
            if let m = proposal.matterTitle ?? proposal.contactName {
                Text(m).font(.orvya(.subheadline)).foregroundStyle(Color.brandPrimary).lineLimit(2)
            }
            if proposal.isDocument, let content = proposal.content {
                Text(content).font(.orvya(.footnote)).foregroundStyle(Color.orvyaInk).lineLimit(6)
                HStack(spacing: 12) {
                    Button("Copiar texto") { copy(content) }
                    ShareLink("Compartilhar", item: content)
                }
                .font(.orvya(.footnote, weight: .semibold))
            } else {
                if let d = proposal.description, !d.isEmpty {
                    Text(d).font(.orvya(.footnote)).foregroundStyle(Color.graphite).lineLimit(4)
                }
                Button("Abrir no formulário", action: open)
                    .font(.orvya(.footnote, weight: .semibold))
                    .accessibilityHint("Confira e salve a atividade; nada é criado sozinho.")
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orvyaCard, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.orvyaLine, lineWidth: 1))
    }
}

/// Cartão de confirmação: o que muda (antes → depois), o aviso e Confirmar/Recusar; decidido, a situação.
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
                    HStack(spacing: 10) {
                        Button("Recusar") { decide(false) }
                            .buttonStyle(.orvyaSecondary)
                            .accessibilityIdentifier("captain.recusar")
                        if approval.danger {
                            Button("Confirmar") { decide(true) }
                                .buttonStyle(.orvyaDanger)
                                .accessibilityIdentifier("captain.confirmar")
                        } else {
                            Button("Confirmar") { decide(true) }
                                .buttonStyle(.orvyaPrimary)
                                .accessibilityIdentifier("captain.confirmar")
                        }
                    }
                    .disabled(disabled)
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
