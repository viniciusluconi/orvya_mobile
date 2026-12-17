import OrvyaKit
import SwiftUI
import UIKit

// MARK: - Mensagem da pessoa

/// Mensagem da pessoa: balão cinza à direita, com a habilidade e os itens citados em pílulas acima do texto.
struct AssistantUserBubble: View {
    let message: CaptainMessage
    let skillLabel: String?

    private var attachments: [CaptainPart] { message.parts.filter { $0.type == "attachment" } }

    var body: some View {
        HStack {
            Spacer(minLength: 56)
            VStack(alignment: .trailing, spacing: 6) {
                ForEach(Array(attachments.enumerated()), id: \.offset) { _, part in
                    Label(part.name ?? "Arquivo", icon: .paperclip)
                        .font(.oFootnote)
                        .foregroundStyle(Color.oTextMuted)
                }
                VStack(alignment: .leading, spacing: 8) {
                    if skillLabel != nil || !message.mentions.isEmpty {
                        AssistantFlow(spacing: 6) {
                            if let skillLabel {
                                AssistantTag(text: "/\(skillLabel)", icon: AssistantIcons.skill(message.skill ?? ""), accent: true)
                            }
                            ForEach(message.mentions, id: \.key) { m in
                                AssistantTag(text: m.label, icon: AssistantIcons.mention(m.type))
                            }
                        }
                    }
                    if !message.content.isEmpty {
                        Text(message.content)
                            .font(.oCallout)
                            .foregroundStyle(Color.oText)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Color.oSurface, in: RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous).strokeBorder(Color.oBorderSubtle, lineWidth: 1))
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("assistant.message.user")
    }
}

// MARK: - Resposta do Assistente

/// Pedido de abrir o formulário de uma atividade proposta.
struct AssistantProposalAction {
    let key: String
    let proposal: CaptainProposal
}

/// Resposta do Assistente: sem balão, na largura toda, com a marca, o nome e o horário em cima. Texto em Markdown,
/// consultas (recolhidas), cartões de confirmação e de proposta na ordem em que chegaram; enquanto chega, "Pensando…" e
/// o cartão de progresso com Parar; embaixo, copiar, compartilhar e refazer.
struct AssistantAnswerView: View {
    let model: AssistantChatModel
    let message: CaptainMessage
    let isLast: Bool
    var timeZone: TimeZone = .current
    let openProposal: (AssistantProposalAction) -> Void
    let regenerate: () -> Void

    private var live: Bool { model.liveId == message.id && model.streaming }

    var body: some View {
        let shown = AssistantSegment.segments(of: message)
        VStack(alignment: .leading, spacing: 10) {
            AssistantAnswerHeader(createdAt: message.createdAt, timeZone: timeZone)
            if live && shown.isEmpty && message.proposals.isEmpty {
                AssistantShimmerText(text: "Pensando…", font: .oSubheadline)
                    .accessibilityIdentifier("assistant.thinking")
            }
            ForEach(Array(shown.enumerated()), id: \.offset) { i, segment in
                AssistantSegmentView(model: model, message: message, segment: segment,
                                     live: live, isLastText: i == lastTextIndex(shown))
            }
            AssistantProposalList(model: model, message: message, live: live, open: openProposal)
            if live {
                AssistantProgressCard(label: progressLabel, startedAt: model.liveStartedAt) { model.stop() }
            }
            AssistantAnswerFooter(model: model, message: message, isLast: isLast, live: live, regenerate: regenerate)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("assistant.message.assistant")
    }

    private func lastTextIndex(_ shown: [AssistantSegment]) -> Int? {
        shown.lastIndex { segment in
            if case .text = segment { return true }
            return false
        }
    }

    /// Etapa mostrada no progresso: a consulta em curso, ou escrevendo, ou pensando.
    private var progressLabel: String {
        if let running = message.parts.last(where: { $0.type == "tool" && $0.approval == nil && $0.summary == nil }) {
            return "\(running.label ?? "Consultando o Orvya")…"
        }
        return message.content.isEmpty ? "Entendendo o pedido…" : "Escrevendo…"
    }
}

/// Trechos da resposta: texto, consultas seguidas (um bloco só) e cartões de confirmação.
enum AssistantSegment {
    case text(String)
    case tools([CaptainPart])
    case approval(CaptainApproval)

    static func segments(of message: CaptainMessage) -> [AssistantSegment] {
        var out: [AssistantSegment] = []
        for part in message.parts {
            if part.type == "text" {
                if let t = part.text, !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { out.append(.text(t)) }
            } else if part.type == "tool" {
                if let approval = part.approval {
                    out.append(.approval(approval))
                } else if case var .tools(list)? = out.last {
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
}

private struct AssistantAnswerHeader: View {
    let createdAt: Date?
    let timeZone: TimeZone

    var body: some View {
        HStack(spacing: 6) {
            AssistantMark(size: 16)
            Text("Assistente").font(.oCaptionMedium).foregroundStyle(Color.oText)
            if let createdAt {
                Text(BR.time(createdAt, timeZone: timeZone)).font(.oCaption).monospacedDigit().foregroundStyle(Color.oTextMuted)
            }
        }
        .accessibilityHidden(true)
    }
}

private struct AssistantSegmentView: View {
    let model: AssistantChatModel
    let message: CaptainMessage
    let segment: AssistantSegment
    let live: Bool
    let isLastText: Bool

    var body: some View {
        switch segment {
        case let .text(t):
            // O cursor no fim do texto enquanto ele chega.
            AssistantMarkdownView(text: live && isLastText ? t + " ▍" : t)
        case let .tools(tools):
            // Enquanto a resposta chega, as consultas ficam no cartão de progresso.
            if !live { AssistantToolSteps(tools: tools) }
        case let .approval(approval):
            AssistantApprovalCard(approval: approval, choice: model.choice(for: approval), disabled: live || model.streaming) { approved in
                model.choose(approval, in: message, approved: approved)
            }
        }
    }
}

/// Situação final e ações da resposta.
private struct AssistantAnswerFooter: View {
    let model: AssistantChatModel
    let message: CaptainMessage
    let isLast: Bool
    let live: Bool
    let regenerate: () -> Void
    @State private var copied = false

    private var plain: String { AssistantMarkdown.plain(message.content) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if message.status == "STOPPED", !live {
                Text("Resposta interrompida.").font(.oCaption).foregroundStyle(Color.oTextMuted)
            } else if message.status == "FAILED" {
                VStack(alignment: .leading, spacing: 8) {
                    OBanner(AssistantText.clean(message.error) ?? "O Assistente não conseguiu responder agora.", tone: .danger)
                    if isLast, model.canRegenerate {
                        OButton("Tentar de novo", icon: .syncAlt, variant: .outline, size: .small, action: regenerate)
                            .accessibilityIdentifier("assistant.retry")
                    }
                }
            }
            if !live, message.status != "FAILED", !message.content.isEmpty {
                actions
            }
        }
    }

    private var actions: some View {
        HStack(spacing: 0) {
            Button {
                UIPasteboard.general.string = plain
                copied = true
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    copied = false
                }
            } label: {
                actionIcon(copied ? .copyCheck : .copy)
            }
            .accessibilityLabel(copied ? "Resposta copiada" : "Copiar resposta")
            .accessibilityIdentifier("assistant.copy")
            ShareLink(item: plain) {
                actionIcon(.shareAlt)
            }
            .accessibilityLabel("Compartilhar resposta")
            .accessibilityIdentifier("assistant.share")
            if isLast, model.canRegenerate {
                Button(action: regenerate) { actionIcon(.syncAlt) }
                    .accessibilityLabel("Refazer a resposta")
                    .accessibilityIdentifier("assistant.regenerate")
            }
        }
        .buttonStyle(.plain)
        .padding(.leading, -10)
    }

    private func actionIcon(_ icon: OIcon) -> some View {
        IconView(icon, size: 16)
            .foregroundStyle(Color.oTextMuted)
            .frame(width: 36, height: 34)
            .contentShape(Rectangle())
    }
}

// MARK: - Consultas e progresso

/// Consultas ao Orvya de uma resposta (ChainOfThought do web): recolhidas num cabeçalho; abertas, cada consulta com o
/// que encontrou, ligadas por uma linha fina.
private struct AssistantToolSteps: View {
    let tools: [CaptainPart]
    @State private var open = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { open.toggle() }
            } label: {
                HStack(spacing: 6) {
                    IconView(.checkCircle, size: 12)
                    Text(tools.count == 1 ? (tools[0].label ?? "Consulta ao Orvya") : "\(tools.count) consultas ao Orvya")
                        .font(.oFootnote)
                    IconView(.angleDown, size: 12)
                        .rotationEffect(.degrees(open ? 180 : 0))
                }
                .foregroundStyle(Color.oTextMuted)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(open ? "Recolhe as consultas" : "Mostra as consultas")
            .accessibilityIdentifier("assistant.steps")
            if open {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(tools.enumerated()), id: \.offset) { i, t in
                        AssistantToolStepRow(part: t, isLast: i == tools.count - 1)
                    }
                }
                .padding(.leading, 4)
                .transition(.opacity)
            }
        }
    }
}

private struct AssistantToolStepRow: View {
    let part: CaptainPart
    let isLast: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(spacing: 3) {
                Circle().fill(Color.oTextMuted.opacity(0.6)).frame(width: 6, height: 6).padding(.top, 6)
                if !isLast {
                    Rectangle().fill(Color.oBorderSubtle).frame(width: 1).frame(maxHeight: .infinity)
                }
            }
            .frame(width: 6)
            VStack(alignment: .leading, spacing: 1) {
                Text(part.label ?? "Consulta ao Orvya").font(.oFootnoteMedium).foregroundStyle(Color.oText)
                Text(part.summary ?? "sem resposta").font(.oCaption).foregroundStyle(Color.oTextMuted)
            }
            .padding(.bottom, isLast ? 0 : 10)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

/// Progresso da resposta em curso: a marca trabalhando, a etapa atual com o brilho, o tempo total e Parar.
private struct AssistantProgressCard: View {
    let label: String
    let startedAt: Date
    let stop: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small).tint(Color.oCaptain)
            AssistantShimmerText(text: label, font: .oFootnote)
                .lineLimit(1)
            Spacer(minLength: 8)
            TimelineView(.periodic(from: startedAt, by: 1)) { context in
                Text(AssistantText.elapsed(context.date.timeIntervalSince(startedAt)))
                    .font(.oCaption)
                    .monospacedDigit()
                    .foregroundStyle(Color.oTextMuted)
            }
            .accessibilityLabel("Tempo da resposta")
            Button(action: stop) {
                IconView(.stopCircle, size: 16)
                    .foregroundStyle(Color.oTextMuted)
                    .frame(width: 34, height: 34)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Parar")
            .accessibilityIdentifier("assistant.progress.stop")
        }
        .padding(.leading, 12)
        .padding(.trailing, 4)
        .padding(.vertical, 4)
        .background(Color.oSurface, in: RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous).strokeBorder(Color.oBorderSubtle, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("assistant.progress")
    }
}

// MARK: - Cartão de confirmação

/// Cartão de confirmação de uma alteração pedida pelo Assistente: o que muda (antes → depois), o aviso e
/// Recusar/Confirmar; decidido, a situação.
private struct AssistantApprovalCard: View {
    let approval: CaptainApproval
    let choice: Bool?
    let disabled: Bool
    let decide: (Bool) -> Void
    @Environment(AppRouter.self) private var router

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(approval.title)
                    .font(.oSubheadlineMedium)
                    .foregroundStyle(approval.danger ? Color.oDanger : Color.oText)
                Spacer(minLength: 8)
                OBadge(approval.stateLabel, tone: tone)
            }
            if let item = approval.item, !item.isEmpty {
                Text(item).font(.oCallout).foregroundStyle(Color.oText)
            }
            ForEach(Array(approval.changes.enumerated()), id: \.offset) { _, row in
                AssistantChangeRow(row: row)
            }
            if let warning = AssistantText.clean(approval.warning) {
                Text(warning).font(.oCaption).foregroundStyle(Color.oWarning)
            }
            if approval.state == "failed", let error = AssistantText.clean(approval.error) {
                Text(error).font(.oCaption).foregroundStyle(Color.oDanger)
            }
            if approval.state == "done", let href = approval.resultHref {
                OTextLink("Abrir", icon: .externalLink) { router.open(link: href) }
                    .font(.oFootnoteMedium)
            }
            if approval.isPending {
                pendingActions
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.oSurface, in: RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous)
            .strokeBorder(approval.danger ? Color.oDanger.opacity(0.5) : Color.oBorderSubtle, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("assistant.approval")
    }

    @ViewBuilder private var pendingActions: some View {
        if let choice {
            Text(choice ? "Você confirmou. Responda aos outros cartões desta resposta." : "Você recusou. Responda aos outros cartões desta resposta.")
                .font(.oCaption)
                .foregroundStyle(Color.oTextMuted)
        } else {
            HStack(spacing: 8) {
                OButton("Recusar", variant: .secondary, size: .small) { decide(false) }
                    .accessibilityIdentifier("assistant.approval.deny")
                OButton("Confirmar", icon: .check, variant: approval.danger ? .danger : .primary, size: .small) { decide(true) }
                    .accessibilityIdentifier("assistant.approval.confirm")
            }
            .disabled(disabled)
            .padding(.top, 2)
        }
    }

    private var tone: OTone {
        switch approval.state {
        case "done": .success
        case "failed", "denied": .danger
        case "requested": .warning
        default: .neutral
        }
    }
}

private struct AssistantChangeRow: View {
    let row: CaptainChangeRow

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(row.label).font(.oFootnote).foregroundStyle(Color.oTextMuted)
            if let before = row.before, !before.isEmpty {
                Text(before).font(.oFootnote).strikethrough().foregroundStyle(Color.oTextMuted)
                IconView(.arrowRight, size: 12).foregroundStyle(Color.oTextMuted)
            }
            Text(row.after ?? "—").font(.oFootnoteMedium).foregroundStyle(Color.oText)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Propostas

/// Propostas da resposta: atividades para conferir e criar e minutas para revisar.
private struct AssistantProposalList: View {
    let model: AssistantChatModel
    let message: CaptainMessage
    let live: Bool
    let open: (AssistantProposalAction) -> Void

    var body: some View {
        if !message.proposals.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(message.proposals.enumerated()), id: \.offset) { index, proposal in
                    let key = "\(message.id):\(index)"
                    if proposal.isDocument {
                        AssistantDraftCard(model: model, proposal: proposal, key: key)
                    } else {
                        AssistantActivityProposalCard(proposal: proposal, created: model.createdProposals.contains(key), disabled: live) {
                            open(AssistantProposalAction(key: key, proposal: proposal))
                        }
                    }
                }
            }
        }
    }
}

/// Prazo, tarefa, audiência ou evento proposto: abre o formulário de sempre, preenchido, para conferir e criar; criado,
/// o cartão mostra "Criado".
private struct AssistantActivityProposalCard: View {
    let proposal: CaptainProposal
    let created: Bool
    let disabled: Bool
    let open: () -> Void
    @Environment(SessionStore.self) private var session

    private var type: ActivityType? { ActivityType(rawValue: proposal.type) }

    private var allowed: Bool {
        guard let type, session.me?.isReadOnly != true else { return false }
        return session.member?.canCreateActivity(type) != false
    }

    private var detail: String {
        let when = [proposal.date.map { BR.date($0) }, proposal.time?.nilIfBlank].compactMap { $0 }.joined(separator: " às ")
        return [when.nilIfBlank, proposal.matterTitle?.nilIfBlank ?? proposal.contactName?.nilIfBlank].compactMap { $0 }.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                IconView(AssistantIcons.proposal(proposal.type), size: 16).foregroundStyle(Color.oTextMuted).padding(.top, 2)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(type?.label ?? "Atividade") para conferir")
                        .oOverlineText()
                    Text(proposal.title)
                        .font(.oSubheadlineMedium)
                        .foregroundStyle(Color.oText)
                    if !detail.isEmpty {
                        Text(detail)
                            .font(.oCaption)
                            .monospacedDigit()
                            .foregroundStyle(proposal.type == "DEADLINE" ? Color.oDanger : Color.oTextMuted)
                    }
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            if let d = proposal.description?.nilIfBlank {
                Text(d).font(.oFootnote).foregroundStyle(Color.oTextMuted).lineLimit(4)
            }
            actions
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.oSurface, in: RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous).strokeBorder(Color.oBorderSubtle, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("assistant.proposal")
    }

    @ViewBuilder private var actions: some View {
        if created {
            Label("Criado", icon: .checkCircle)
                .font(.oSubheadlineMedium)
                .foregroundStyle(Color.oSuccess)
        } else if allowed {
            OButton("Revisar e criar", icon: .plus, variant: .primary, size: .small, action: open)
                .disabled(disabled)
                .accessibilityHint("Abre o formulário preenchido; nada é criado sem você salvar.")
                .accessibilityIdentifier("assistant.proposal.open")
        } else {
            Text(session.me?.isReadOnly == true ? "Escritório em modo somente leitura." : "Seu perfil não permite criar este tipo de atividade.")
                .font(.oCaption)
                .foregroundStyle(Color.oTextMuted)
        }
    }
}

/// Minuta redigida pelo Assistente: prévia, copiar, compartilhar e salvar como documento do Orvya (ligado ao processo
/// ou ao contato).
private struct AssistantDraftCard: View {
    let model: AssistantChatModel
    let proposal: CaptainProposal
    let key: String
    @Environment(SessionStore.self) private var session
    @Environment(AppRouter.self) private var router
    @Environment(ToastCenter.self) private var toasts
    @State private var expanded = false
    @State private var saving = false
    @State private var copied = false

    private var content: String { proposal.content ?? "" }
    private var isLong: Bool { content.count > 700 || content.components(separatedBy: "\n").count > 14 }
    private var subtitle: String {
        [proposal.matterTitle?.nilIfBlank, proposal.contactName?.nilIfBlank].compactMap { $0 }.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            ODivider()
            AssistantMarkdownView(text: content, compact: true)
                .padding(12)
                .frame(maxHeight: isLong && !expanded ? 240 : nil, alignment: .top)
                .clipped()
                .overlay(alignment: .bottom) {
                    if isLong, !expanded {
                        LinearGradient(colors: [Color.oSurface.opacity(0), Color.oSurface], startPoint: .top, endPoint: .bottom)
                            .frame(height: 56)
                            .allowsHitTesting(false)
                    }
                }
            ODivider()
            footer
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.oSurface, in: RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous).strokeBorder(Color.oBorderSubtle, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("assistant.draft")
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            IconView(.fileSignature, size: 16).foregroundStyle(Color.oTextMuted).padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                Text("Minuta para revisar").oOverlineText()
                Text(proposal.title).font(.oSubheadlineMedium).foregroundStyle(Color.oText)
                if !subtitle.isEmpty {
                    Text(subtitle).font(.oCaption).foregroundStyle(Color.oTextMuted).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            Button {
                UIPasteboard.general.string = AssistantMarkdown.plain(content)
                copied = true
                toasts.success("Minuta copiada.")
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    copied = false
                }
            } label: {
                IconView(copied ? .copyCheck : .copy, size: 16).foregroundStyle(Color.oTextMuted).frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Copiar texto")
            ShareLink(item: AssistantMarkdown.plain(content)) {
                IconView(.shareAlt, size: 16).foregroundStyle(Color.oTextMuted).frame(width: 36, height: 36)
            }
            .accessibilityLabel("Compartilhar minuta")
        }
        .padding(12)
    }

    private var footer: some View {
        HStack(spacing: 8) {
            if isLong {
                OButton(expanded ? "Recolher" : "Ver a minuta inteira", variant: .ghost, size: .small) {
                    withAnimation(.easeInOut(duration: 0.2)) { expanded.toggle() }
                }
            }
            Spacer(minLength: 0)
            if let savedId = model.savedDrafts[key] {
                OButton("Abrir documento", icon: .checkCircle, variant: .outline, size: .small) {
                    router.push(.document(id: savedId))
                }
            } else if session.me?.isReadOnly != true {
                OButton("Salvar nos documentos", variant: .primary, size: .small, isLoading: saving) {
                    Task { await save() }
                }
                .accessibilityIdentifier("assistant.draft.save")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func save() async {
        guard !saving else { return }
        saving = true
        defer { saving = false }
        do {
            let links = DocumentLinks(matterId: proposal.matterId, contactId: proposal.contactId)
            let doc = try await DocumentsService(client: session.client)
                .createDraft(description: String(proposal.title.prefix(190)), contentHtml: AssistantMarkdown.html(content), links: links)
            model.savedDrafts[key] = doc.id
            ChangeFeed.shared.bump(.documents)
            toasts.success("Minuta salva nos documentos.")
        } catch {
            toasts.error(error)
        }
    }
}
