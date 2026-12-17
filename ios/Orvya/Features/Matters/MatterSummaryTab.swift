import OrvyaKit
import SwiftUI

/// Aba Visão geral do processo: avisos, Assistente, próximas atividades, dados do processo, partes, responsável e acesso,
/// instâncias e monitoramento, apensos e atendimentos.
struct MatterSummaryTab: View {
    let overview: MatterOverview
    let model: MatterDetailModel
    let open: (MatterDetailSheet) -> Void
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts

    private var m: MatterDetail { overview.matter }
    private var readOnly: Bool { session.me?.isReadOnly ?? false }
    private var canChange: Bool { m.permissions.canEdit && !readOnly }
    private var tz: TimeZone { session.me?.timeZone ?? .current }
    private var canBill: Bool {
        (session.member?.can(.honorariesAccess) ?? false) && (session.me?.feature("billing") ?? false)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: OSpace.lg) {
                banners
                if Badges.shared.assistantVisible && m.judicialSecrecy != true {
                    MatterAssistantCard(matter: m, open: open)
                }
                MatterUpcomingCard(overview: overview, timeZone: tz) {
                    model.activityStatus = nil
                    model.tab = .activities
                }
                MatterDataCard(matter: m, canEdit: canChange, timeZone: tz) { open(.edit) }
                MatterPartiesCard(matter: m, canEdit: canChange) { open(.edit) }
                MatterAccessCard(matter: m, canEdit: canChange) { open(.edit) }
                if m.isLawsuit {
                    MatterInstancesCard(overview: overview, canEdit: canChange, model: model)
                }
                if overview.attachments.parent != nil || !overview.attachments.children.isEmpty {
                    MatterAttachmentsCard(attachments: overview.attachments)
                }
                MatterConsultationsCard(consultations: overview.consultations, timeZone: tz, canAdd: !readOnly) { open(.consultation) }
            }
            .padding(OSpace.page)
            .oReadableWidth()
        }
        .refreshable { await model.refresh() }
        .background(Color.oCanvas)
        .accessibilityIdentifier("matter.summary")
    }

    @ViewBuilder
    private var banners: some View {
        let overdue = overview.nextActivities.overdue
        if overdue > 0 {
            VStack(alignment: .leading, spacing: OSpace.sm) {
                OBanner(overdue == 1 ? "1 atividade atrasada neste processo" : "\(overdue) atividades atrasadas neste processo", tone: .danger)
                OButton("Ver atividades atrasadas", variant: .danger, size: .small) {
                    model.activityStatus = "OVERDUE"
                    model.tab = .activities
                }
            }
        }
        if overview.honoraryBanner && canBill && !readOnly {
            VStack(alignment: .leading, spacing: OSpace.sm) {
                OBanner("Cadastre os honorários deste processo para acompanhar o que faturar.", title: "Honorários", tone: .primary, icon: .handHoldingUsd)
                HStack(spacing: OSpace.sm) {
                    OButton("Adicionar honorário", icon: .plus, size: .small) { open(.honorary(nil)) }
                    OButton("Dispensar", variant: .cancel, size: .small) { Task { await dismissHonoraryBanner() } }
                }
            }
        }
    }

    private func dismissHonoraryBanner() async {
        let service = model.service
        let id = m.id
        if await mattersRun(toasts, success: nil, { try await service.setHonoraryBanner(id, dismissed: true) }) {
            await model.refresh()
        }
    }
}

// MARK: - Assistente

private struct MatterAssistantCard: View {
    let matter: MatterDetail
    let open: (MatterDetailSheet) -> Void
    @Environment(AppRouter.self) private var router

    var body: some View {
        OSectionCard("Assistente", icon: .captain) {
            Text("Peça um resumo do processo ou pergunte sobre andamentos, prazos e partes.")
                .font(.oSubheadline)
                .foregroundStyle(Color.oTextMuted)
            HStack(spacing: OSpace.sm) {
                if Badges.shared.assistantStatus?.canSummarizeMatters ?? false {
                    OButton("Resumir processo", icon: .sparkles, size: .small) { open(.assistantSummary) }
                        .accessibilityIdentifier("matter.assistant.summaryCard")
                }
                OButton("Perguntar", icon: .commentDot, variant: .secondary, size: .small) {
                    router.push(.assistantChat(id: nil, draft: .matter(id: matter.id, title: matter.title)))
                }
            }
        }
    }
}

// MARK: - Próximas atividades

private struct MatterUpcomingCard: View {
    let overview: MatterOverview
    let timeZone: TimeZone
    let showAll: () -> Void

    var body: some View {
        let next = overview.nextActivities
        OSectionCard("Próximas atividades", icon: .checkSquare) {
            if next.open > 0 {
                OTextLink("Ver todas (\(BR.integer(next.open)))", action: showAll).font(.oFootnoteMedium)
            }
        } content: {
            if next.items.isEmpty {
                Text("Nenhuma atividade em aberto").font(.oSubheadline).foregroundStyle(Color.oTextMuted)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(next.items.enumerated()), id: \.element.id) { index, a in
                        if index > 0 { ODivider() }
                        NavigationLink(value: AppRoute.activity(id: a.id)) {
                            row(a)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func row(_ a: MatterNextActivity) -> some View {
        let hint = hintFor(a)
        return HStack(alignment: .top, spacing: OSpace.md) {
            IconTile(icon: MattersActivityStyle.icon(raw: a.type), tone: MattersActivityStyle.tone(raw: a.type), size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(a.title).font(.oCalloutMedium).foregroundStyle(Color.oText).lineLimit(2).multilineTextAlignment(.leading)
                HStack(spacing: 6) {
                    Text(when(a)).font(.oFootnote).foregroundStyle(hint?.late == true ? Color.oDanger : Color.oTextMuted).monospacedDigit()
                    if let hint { OBadge(hint.label, tone: hint.late ? .danger : (hint.soon ? .warning : .neutral)) }
                }
                if let name = a.responsibleName {
                    Text(name).font(.oCaption).foregroundStyle(Color.oTextSubtle).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            OChevron()
        }
        .padding(.vertical, OSpace.sm)
        .contentShape(Rectangle())
    }

    private func when(_ a: MatterNextActivity) -> String {
        if let start = a.startAt, a.allDay != true { return BR.dateTime(start, timeZone: timeZone) }
        if let due = a.dueDate { return BR.date(due) }
        if let start = a.startAt { return BR.date(start, timeZone: timeZone) }
        return "Sem data"
    }

    private func day(_ a: MatterNextActivity) -> LocalDate? {
        if let due = a.dueDate { return due }
        if let start = a.startAt { return LocalDate(start, timeZone: a.allDay == true ? .utc : timeZone) }
        return nil
    }

    private func hintFor(_ a: MatterNextActivity) -> (label: String, late: Bool, soon: Bool)? {
        guard let d = day(a) else { return nil }
        let today = LocalDate(Date(), timeZone: timeZone)
        let diff = Int((d.utcDate.timeIntervalSince(today.utcDate) / 86_400).rounded())
        if diff < 0 { return a.dueDate != nil ? ("Vencida", true, false) : nil }
        if diff == 0 { return ("Hoje", false, true) }
        if diff == 1 { return ("Amanhã", false, true) }
        return diff <= 7 ? ("Em \(diff) dias", false, false) : nil
    }
}

// MARK: - Dados do processo

private struct MatterDataCard: View {
    let matter: MatterDetail
    let canEdit: Bool
    let timeZone: TimeZone
    let edit: () -> Void

    var body: some View {
        OSectionCard(matter.isCase ? "Dados do caso" : "Dados do processo", icon: .folder) {
            if canEdit { editButton }
        } content: {
            VStack(alignment: .leading, spacing: OSpace.md) {
                OInfoRow("Tipo", MatterLabels.type(matter.type))
                if matter.isLawsuit {
                    OInfoRow("Número do processo", matter.cnjFormatted ?? matter.cnjNumber.map { BR.cnj($0) }, copyable: true)
                    OInfoRow("Instância", matter.instanceLabel ?? MatterLabels.instance(matter.instance).nilIfBlank)
                    OInfoRow("Tribunal", courtText)
                    OInfoRow("Juízo", matter.courtText.nilIfBlank)
                    OInfoRow("Classe", matter.actionType)
                    OInfoRow("Distribuído em", distributed)
                }
                OInfoRow("Ficha", matter.recordNumber)
                if let folder = matter.folder {
                    OInfoRow("Pasta", [folder.number, folder.name].compactMap { $0?.nilIfBlank }.joined(separator: " · "))
                }
                if matter.isLawsuit {
                    OInfoRow("Valor da causa", MattersTexts.moneyOrNil(matter.claimValue).map { BR.money($0) } ?? "Não informado")
                    OInfoRow("Valor da condenação", MattersTexts.moneyOrNil(matter.convictionValue).map { BR.money($0) } ?? "Não informado")
                }
                if let subject = matter.subject?.nilIfBlank {
                    longText(matter.isCase ? "Descrição" : "Assunto", subject)
                }
                if let notes = matter.notes?.nilIfBlank {
                    longText("Observações", notes)
                }
                if let consultation = matter.fromConsultation {
                    NavigationLink(value: AppRoute.consultation(id: consultation.id)) {
                        HStack {
                            OInfoRow("Originado do atendimento", consultation.subject, icon: .userSound)
                            OChevron()
                        }
                    }
                    .buttonStyle(.plain)
                }
                OInfoRow("Cadastrado", [matter.createdByName, matter.createdAt.map { BR.dateTime($0, timeZone: timeZone) }]
                    .compactMap { $0 }.joined(separator: " · ").nilIfBlank)
                if let closed = matter.closedAt {
                    OInfoRow("Encerrado em", BR.date(closed, timeZone: timeZone))
                }
            }
        }
    }

    private var editButton: some View {
        Button(action: edit) {
            IconView(.edit, size: 16).foregroundStyle(Color.oPrimaryText).frame(width: 32, height: 32).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Editar dados do processo")
    }

    private var courtText: String? {
        guard let court = matter.court else { return nil }
        return [court.code, court.name].compactMap { $0?.nilIfBlank }.joined(separator: " · ")
    }

    private var distributed: String? {
        guard let d = matter.distributedAt else { return nil }
        if let elapsed = MatterElapsed.since(d) { return "\(BR.date(d)) (\(elapsed))" }
        return BR.date(d)
    }

    private func longText(_ label: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.oFootnote).foregroundStyle(Color.oTextMuted)
            MattersExpandableText(text: text, lineLimit: 4)
        }
    }
}

// MARK: - Partes

private struct MatterPartiesCard: View {
    let matter: MatterDetail
    let canEdit: Bool
    let edit: () -> Void
    @Environment(SessionStore.self) private var session
    @State private var documents: [String: String] = [:]

    var body: some View {
        OSectionCard("Partes e envolvidos", icon: .users) {
            if canEdit {
                Button(action: edit) {
                    IconView(.edit, size: 16).foregroundStyle(Color.oPrimaryText).frame(width: 32, height: 32).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Editar partes")
            }
        } content: {
            if matter.parties.isEmpty {
                Text("Nenhuma parte cadastrada").font(.oSubheadline).foregroundStyle(Color.oTextMuted)
            } else {
                VStack(alignment: .leading, spacing: OSpace.md) {
                    ForEach(Array(MatterLabels.poles.enumerated()), id: \.offset) { _, pole in
                        let rows = matter.parties.filter { ($0.effectivePole ?? "THIRD") == pole.value }
                        if !rows.isEmpty {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(pole.label).oOverlineText().padding(.bottom, 4)
                                ForEach(rows) { party in
                                    partyRow(party)
                                }
                            }
                        }
                    }
                }
            }
        }
        .task(id: matter.version) { await loadDocuments() }
    }

    private func partyRow(_ p: MatterParty) -> some View {
        NavigationLink(value: AppRoute.contact(id: p.contactId)) {
            HStack(spacing: OSpace.md) {
                OAvatar(name: p.contactName, size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.contactName).font(.oCalloutMedium).foregroundStyle(Color.oText).lineLimit(2).multilineTextAlignment(.leading)
                    let sub = [p.roleName, documents[p.contactId]].compactMap { $0?.nilIfBlank }.joined(separator: " · ")
                    if !sub.isEmpty {
                        Text(sub).font(.oFootnote).foregroundStyle(Color.oTextMuted).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                if p.isMainClient {
                    OBadge("Cliente principal", tone: .primary)
                } else if p.isClient {
                    OBadge("Cliente", tone: .primary, style: .outline)
                }
                OChevron()
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func loadDocuments() async {
        let ids = Array(Set(matter.parties.map(\.contactId)))
        guard !ids.isEmpty else { return }
        guard let list = try? await MattersLinkedService(client: session.client).contactDocuments(ids: ids) else { return }
        var map: [String: String] = [:]
        for item in list where !item.label.isEmpty { map[item.id] = item.label }
        documents = map
    }
}

// MARK: - Responsável e acesso

private struct MatterAccessCard: View {
    let matter: MatterDetail
    let canEdit: Bool
    let edit: () -> Void

    var body: some View {
        OSectionCard("Responsável e acesso", icon: .userCheck) {
            if canEdit {
                Button(action: edit) {
                    IconView(.edit, size: 16).foregroundStyle(Color.oPrimaryText).frame(width: 32, height: 32).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Editar responsável e acesso")
            }
        } content: {
            VStack(alignment: .leading, spacing: OSpace.md) {
                HStack(spacing: OSpace.md) {
                    OAvatar(name: responsible, size: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Responsável").font(.oFootnote).foregroundStyle(Color.oTextMuted)
                        Text(responsible).font(.oCallout).foregroundStyle(Color.oText)
                    }
                }
                OInfoRow("Acesso", MatterLabels.visibilities.first { $0.value == matter.visibility }?.label ?? matter.visibility)
                if matter.visibility == "TEAM" {
                    OInfoRow("Equipe", matter.team?.name)
                }
                if matter.judicialSecrecy == true {
                    OBadge("Segredo de justiça", tone: .warning, icon: .lock)
                }
            }
        }
    }

    private var responsible: String {
        if let team = matter.responsibleTeam { return "Equipe \(team.name)" }
        return matter.responsibleName ?? "Sem responsável"
    }
}

// MARK: - Instâncias e monitoramento

private struct MatterInstancesCard: View {
    let overview: MatterOverview
    let canEdit: Bool
    let model: MatterDetailModel
    @Environment(ToastCenter.self) private var toasts
    @State private var busyId: String? = nil

    private var m: MatterDetail { overview.matter }

    var body: some View {
        OSectionCard("Instâncias e monitoramento", icon: .landmark) {
            VStack(alignment: .leading, spacing: OSpace.md) {
                HStack(alignment: .top, spacing: OSpace.md) {
                    MattersMonitorIcon(monitored: m.isMonitored, status: m.monitorStatus, size: 18, showsOff: true)
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Processo principal · \(MatterLabels.instance(overview.instances.root.instance ?? m.instance).nilIfBlank ?? "—")")
                            .font(.oCalloutMedium)
                            .foregroundStyle(Color.oText)
                        Text(MatterLabels.monitorDescription(monitored: m.isMonitored, status: m.monitorStatus))
                            .font(.oFootnote)
                            .foregroundStyle(Color.oTextMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                ForEach(overview.instances.items) { row in
                    ODivider()
                    instanceRow(row)
                }
            }
        }
    }

    private func instanceRow(_ row: MatterInstanceRow) -> some View {
        HStack(alignment: .top, spacing: OSpace.md) {
            MattersMonitorIcon(monitored: row.isMonitored, status: row.status == "FAILED" ? "FAILED" : nil, size: 18, showsOff: true)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.label).font(.oCalloutMedium).foregroundStyle(Color.oText)
                let detail = [row.court?.code, row.cnjNumber.map { BR.cnj($0) }].compactMap { $0 }.joined(separator: " · ")
                if !detail.isEmpty {
                    Text(detail).font(.oFootnote).foregroundStyle(Color.oTextMuted).monospacedDigit()
                }
            }
            Spacer(minLength: 0)
            if canEdit {
                if busyId == row.id {
                    ProgressView()
                } else {
                    Toggle("Monitorar", isOn: Binding(get: { row.isMonitored }, set: { on in Task { await setMonitoring(row, on) } }))
                        .labelsHidden()
                        .tint(Color.oPrimary)
                        .accessibilityLabel("Monitorar \(row.label)")
                }
            }
        }
    }

    private func setMonitoring(_ row: MatterInstanceRow, _ on: Bool) async {
        busyId = row.id
        defer { busyId = nil }
        let service = model.service
        let id = m.id
        do {
            let updated = try await service.setInstanceMonitoring(id, instanceId: row.id, enabled: on)
            if on && !updated.isMonitored {
                toasts.info("O monitoramento ficou desligado porque não há vagas disponíveis.")
            } else {
                toasts.success(on ? "Monitoramento da instância ativado." : "Monitoramento da instância desligado.")
            }
            ChangeFeed.shared.bump(.matters)
        } catch {
            toasts.error(error)
        }
    }
}

// MARK: - Apensos

private struct MatterAttachmentsCard: View {
    let attachments: MatterOverview.Attachments

    var body: some View {
        OSectionCard("Apensos", icon: .paperclip) {
            VStack(alignment: .leading, spacing: 0) {
                if let parent = attachments.parent {
                    Text("Apensado a").oOverlineText().padding(.bottom, 4)
                    row(parent)
                }
                if !attachments.children.isEmpty {
                    Text("Processos apensados").oOverlineText().padding(.top, attachments.parent == nil ? 0 : OSpace.md).padding(.bottom, 4)
                    ForEach(attachments.children) { child in row(child) }
                }
            }
        }
    }

    private func row(_ r: MatterRelatedRef) -> some View {
        NavigationLink(value: AppRoute.matter(id: r.id)) {
            HStack(spacing: OSpace.md) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(r.title).font(.oCalloutMedium).foregroundStyle(Color.oText).lineLimit(2).multilineTextAlignment(.leading)
                    if let cnj = r.cnjNumber {
                        Text(BR.cnj(cnj)).font(.oFootnote).foregroundStyle(Color.oTextMuted).monospacedDigit()
                    }
                }
                Spacer(minLength: 0)
                if r.status == "CLOSED" { OBadge("Encerrado", tone: .neutral) }
                OChevron()
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Atendimentos

private struct MatterConsultationsCard: View {
    let consultations: MatterOverview.Consultations
    let timeZone: TimeZone
    let canAdd: Bool
    let add: () -> Void

    var body: some View {
        OSectionCard("Atendimentos", icon: .userSound) {
            if canAdd {
                Button(action: add) {
                    IconView(.plus, size: 16).foregroundStyle(Color.oPrimaryText).frame(width: 32, height: 32).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Adicionar atendimento")
            }
        } content: {
            if consultations.items.isEmpty {
                Text("Nenhum atendimento vinculado").font(.oSubheadline).foregroundStyle(Color.oTextMuted)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(consultations.items.enumerated()), id: \.element.id) { index, c in
                        if index > 0 { ODivider() }
                        NavigationLink(value: AppRoute.consultation(id: c.id)) {
                            HStack(spacing: OSpace.md) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(c.subject).font(.oCalloutMedium).foregroundStyle(Color.oText).lineLimit(2).multilineTextAlignment(.leading)
                                    if let date = c.lastNoteAt ?? c.createdAt {
                                        Text(BR.date(date, timeZone: timeZone)).font(.oFootnote).foregroundStyle(Color.oTextMuted)
                                    }
                                }
                                Spacer(minLength: 0)
                                if c.status == "CLOSED" { OBadge("Encerrado", tone: .neutral) }
                                OChevron()
                            }
                            .padding(.vertical, OSpace.sm)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    if consultations.total > consultations.items.count {
                        Text("\(BR.integer(consultations.total)) atendimentos no total")
                            .font(.oFootnote)
                            .foregroundStyle(Color.oTextMuted)
                            .padding(.top, OSpace.sm)
                    }
                }
            }
        }
    }
}
