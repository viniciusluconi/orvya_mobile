import OrvyaKit
import SwiftUI

/// Visão geral do processo no iPhone: próximas atividades, dados processuais e partes e envolvidos (o título fica na
/// barra de navegação; andamentos, documentos e financeiro estão nas próprias abas).
struct MatterOverviewTab: View {
    let overview: MatterOverview
    let refreshToken: Int
    let open: (MatterSheet) -> Void
    let select: (MatterTab, String?) -> Void
    let refresh: () async -> Void

    @Environment(SessionStore.self) var session
    @Environment(ToastCenter.self) var toasts
    @State var documents: [String: String] = [:]
    @State var showAllParties = false

    private var m: MatterDetail { overview.matter }
    private var readOnly: Bool { session.matterReadOnly }
    private var canChange: Bool { m.permissions.canEdit && !readOnly }
    private var tz: TimeZone { session.matterTimeZone }

    var body: some View {
        List {
            upcomingSection
            dataSection
            partiesSection
        }
        .listStyle(.insetGrouped)
        .refreshable { await refresh() }
        .task(id: "\(m.id)-\(refreshToken)") { await loadExtras() }
        .accessibilityIdentifier("matters.visaoGeral")
    }

    private func loadExtras() async {
        let linked = MattersLinkedService(client: session.client)
        let ids = Array(Set(m.parties.map(\.contactId)))
        if let docs = try? await linked.contactDocuments(ids: ids) {
            documents = Dictionary(docs.map { ($0.id, $0.label) }, uniquingKeysWith: { a, _ in a })
        }
    }

    // MARK: - Próximas atividades

    private var createTypes: [String] {
        guard !readOnly else { return [] }
        return ["DEADLINE", "HEARING", "TASK", "EVENT"].filter { t in ActivityType(rawValue: t).map { session.member?.canCreateActivity($0) ?? false } ?? false }
    }

    private var upcomingSection: some View {
        Section {
            if overview.nextActivities.items.isEmpty {
                Text("Nenhuma atividade em aberto").foregroundStyle(.secondary)
            }
            ForEach(overview.nextActivities.items) { a in
                NavigationLink(value: AppRoute.activity(id: a.id)) {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: MatterActivityIcons.symbol(a.type))
                            .foregroundStyle(.secondary)
                            .frame(width: 22)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(a.title).lineLimit(2)
                            HStack(spacing: 6) {
                                let hint = activityHint(a)
                                Text(activityWhen(a))
                                    .foregroundStyle(hint?.late == true ? Color.statusDanger : Color.secondary)
                                if let hint { StatusBadge(text: hint.label, tone: hint.late ? .danger : hint.soon ? .warning : .neutral) }
                            }
                            .font(.footnote)
                            .monospacedDigit()
                        }
                        Spacer(minLength: 0)
                        if let name = a.responsibleName { AvatarView(name: name, size: 26) }
                    }
                }
                .accessibilityLabel("\(MatterActivityLabels.type(a.type)): \(a.title), \(activityWhen(a))")
            }
            if overview.nextActivities.open > 0 {
                Button("Ver todas (\(overview.nextActivities.open))") { select(.activities, nil) }
            }
        } header: {
            MatterSectionHeader(title: "Próximas atividades") {
                if !createTypes.isEmpty {
                    Menu {
                        ForEach(createTypes, id: \.self) { t in
                            Button(MatterActivityLabels.type(t)) { open(.activity(type: t, movementId: nil, suggestion: nil)) }
                        }
                    } label: {
                        Image(systemName: "plus").frame(minWidth: 32, minHeight: 32)
                    }
                    .accessibilityLabel("Adicionar atividade")
                }
            }
        }
    }

    private func activityWhen(_ a: MatterNextActivity) -> String {
        if let s = a.startAt, a.allDay != true { return BR.dateTime(s, timeZone: tz) }
        if let d = a.dueDate { return BR.date(d) }
        if let s = a.startAt { return BR.date(s, timeZone: tz) }
        return "Sem data"
    }

    private func activityHint(_ a: MatterNextActivity) -> (label: String, late: Bool, soon: Bool)? {
        let day: LocalDate?
        if let d = a.dueDate { day = d } else if let s = a.startAt { day = LocalDate(s, timeZone: a.allDay == true ? .utc : tz) } else { day = nil }
        guard let day else { return nil }
        let today = LocalDate(Date(), timeZone: tz)
        let diff = Int((day.utcDate.timeIntervalSince(today.utcDate) / 86_400).rounded())
        if diff < 0 { return a.dueDate != nil ? ("Vencida", true, false) : nil }
        if diff == 0 { return ("Hoje", false, true) }
        if diff == 1 { return ("Amanhã", false, true) }
        return diff <= 7 ? ("Em \(diff) dias", false, false) : nil
    }

    // MARK: - Dados processuais

    private var dataSection: some View {
        Section {
            if m.isLawsuit {
                InfoRow(label: "Número CNJ", value: m.cnjFormatted ?? "Não informado")
                InfoRow(label: "Classe", value: m.actionType)
                InfoRow(label: "Tribunal", value: m.court?.code)
                InfoRow(label: "Juízo", value: m.courtText.nilIfBlank)
                InfoRow(label: "Instância", value: m.instance.map { MatterLabels.instance($0) })
                InfoRow(label: "Segredo de justiça", value: m.judicialSecrecy == true ? "Sim" : nil)
                if let d = m.distributedAt {
                    let elapsed = m.isActive ? MatterElapsed.since(d, today: LocalDate(Date(), timeZone: tz)) : nil
                    InfoRow(label: "Distribuição", value: BR.date(d) + (elapsed.map { " (\($0))" } ?? ""))
                }
                InfoRow(label: "Tipo", value: MatterLabels.type(m.type))
                InfoRow(label: "Ficha", value: m.recordNumber)
                InfoRow(label: "Valor da causa", value: m.claimValue.map { BR.money($0) })
                if let url = m.tribunalUrl.flatMap({ URL(string: $0) }) {
                    Link(destination: url) { Label("Abrir no tribunal", systemImage: "arrow.up.right.square") }
                }
            } else {
                InfoRow(label: "Tipo", value: MatterLabels.type(m.type))
                InfoRow(label: "Ficha", value: m.recordNumber)
            }
            InfoRow(label: "Criado em", value: m.createdAt.map { BR.date($0, timeZone: tz) })
            InfoRow(label: "Criado por", value: m.createdByName)
            if let origin = m.fromConsultation {
                NavigationLink(value: AppRoute.consultation(id: origin.id)) {
                    LabeledContent("Atendimento de origem", value: origin.subject)
                }
            }
        } header: {
            MatterSectionHeader(title: "Dados processuais") {
                if canChange { MatterEditButton(label: "Editar dados processuais") { open(.edit(.process)) } }
            }
        }
    }

    // MARK: - Partes

    private struct RoleGroup: Identifiable {
        let id: String
        let role: String
        let parties: [MatterParty]
    }

    private func groups(pole: String?) -> [RoleGroup] {
        let rows = m.parties.filter { p in
            let effective = p.pole == "THIRD" ? nil : p.effectivePole
            return effective == pole
        }
        var order: [String] = []
        var byRole: [String: [MatterParty]] = [:]
        for p in rows {
            let role = p.roleName?.nilIfBlank ?? "Sem qualificação"
            if byRole[role] == nil { order.append(role) }
            byRole[role, default: []].append(p)
        }
        return order.map { RoleGroup(id: "\(pole ?? "other")-\($0)", role: $0, parties: byRole[$0] ?? []) }
    }

    private var partiesSection: some View {
        Section {
            if m.parties.isEmpty {
                Text("Nenhuma parte cadastrada").foregroundStyle(.secondary)
            }
            ForEach(["ACTIVE", "PASSIVE", "OTHER"], id: \.self) { key in
                ForEach(groups(pole: key == "OTHER" ? nil : key)) { group in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(group.parties.count > 4 ? "\(group.role) (\(group.parties.count))" : group.role)
                            .font(.subheadline.weight(.semibold))
                        ForEach(showAllParties ? group.parties : Array(group.parties.prefix(4))) { p in
                            NavigationLink(value: AppRoute.contact(id: p.contactId)) {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(p.contactName).foregroundStyle(Color.brandPrimary)
                                        if p.isMainClient {
                                            StatusBadge(text: "Cliente principal", tone: .info)
                                        } else if p.isClient {
                                            StatusBadge(text: "Cliente")
                                        }
                                    }
                                    if let doc = documents[p.contactId], !doc.isEmpty {
                                        Text(doc).font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                                    }
                                }
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
            if groups(pole: "ACTIVE").contains(where: { $0.parties.count > 4 }) || groups(pole: "PASSIVE").contains(where: { $0.parties.count > 4 })
                || groups(pole: nil).contains(where: { $0.parties.count > 4 }) {
                Button(showAllParties ? "Mostrar menos partes" : "Ver todas as partes (\(m.parties.count))") { showAllParties.toggle() }
            }
        } header: {
            MatterSectionHeader(title: "Partes e envolvidos") {
                if canChange { MatterEditButton(label: "Editar partes e envolvidos") { open(.edit(.parties)) } }
            }
        }
    }
}
