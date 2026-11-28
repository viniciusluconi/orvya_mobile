import OrvyaKit
import SwiftUI

/// Visão geral do processo: capa, agenda, partes, últimos andamentos, assunto, responsável, vínculos e atendimentos.
struct MatterOverviewTab: View {
    let overview: MatterOverview
    let refreshToken: Int
    let open: (MatterSheet) -> Void
    let select: (MatterTab, String?) -> Void
    let refresh: () async -> Void

    @Environment(SessionStore.self) var session
    @Environment(ToastCenter.self) var toasts
    @State var documents: [String: String] = [:]
    @State var consultations: [MatterConsultationRow] = []
    @State var consultationsTotal: Int? = nil
    @State var suggestions: [MatterHearingSuggestion] = []
    @State var showAllParties = false
    @State var togglingInstance: String? = nil

    private var m: MatterDetail { overview.matter }
    private var readOnly: Bool { session.matterReadOnly }
    private var canChange: Bool { m.permissions.canEdit && !readOnly }
    private var tz: TimeZone { session.matterTimeZone }

    var body: some View {
        List {
            headerSection
            if overview.nextActivities.overdue > 0 { overdueSection }
            upcomingSection
            dataSection
            partiesSection
            movementsSection
            notesSection
            accessSection
            if session.me?.feature("aiAnalysis") == true && m.judicialSecrecy != true { aiSection }
            relatedSection
            consultationsSection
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
        if let page = try? await linked.consultations(matterId: m.id, limit: 20) {
            consultations = page.items
            consultationsTotal = page.total
        }
        suggestions = (try? await MattersService(client: session.client).hearingSuggestions(m.id)) ?? []
    }

    // MARK: - Cabeçalho

    private var headerSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Text(m.title)
                    .font(.title3.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("matters.detalhe.titulo")
                MatterStatusBadges(status: m.status, important: m.isImportant)
                HStack(spacing: 8) {
                    if let cnj = m.cnjFormatted {
                        Text(cnj).monospacedDigit().textSelection(.enabled)
                        MatterCopyButton(text: cnj, label: "Copiar número CNJ", message: "Número CNJ copiado.")
                    }
                    if let url = m.tribunalUrl.flatMap({ URL(string: $0) }) {
                        Link(destination: url) {
                            Image(systemName: "arrow.up.right.square")
                                .frame(minWidth: 28, minHeight: 28)
                        }
                        .accessibilityLabel("Abrir no tribunal")
                    }
                }
                .font(.subheadline)
                HStack(spacing: 10) {
                    if let court = m.court { Text(court.code) }
                    if m.isLawsuit {
                        MatterMonitorIcon(monitored: m.isMonitored, status: m.monitorStatus)
                    }
                    if let action = m.actionType { Text(action).lineLimit(1) }
                    Text("Ficha \(m.recordNumber)")
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
            if let client = m.mainClient {
                NavigationLink(value: AppRoute.contact(id: client.contactId)) {
                    LabeledContent("Cliente", value: client.contactName)
                }
            }
        }
    }

    private var overdueSection: some View {
        Section {
            Button {
                select(.activities, "OVERDUE")
            } label: {
                Label(overview.nextActivities.overdue == 1 ? "1 atividade atrasada neste processo" : "\(overview.nextActivities.overdue) atividades atrasadas neste processo",
                      systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(Color.statusDanger)
            }
            .accessibilityHint("Ver atividades atrasadas")
            .accessibilityIdentifier("matters.visaoGeral.atrasadas")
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

    // MARK: - Andamentos

    private var movementsSection: some View {
        Section {
            if overview.movements.items.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Nenhum andamento registrado")
                    Text(m.isMonitored ? "Os andamentos do tribunal aparecem aqui após a coleta automática." : "Adicione andamentos manuais ou vincule o processo ao tribunal.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            ForEach(overview.movements.items) { mv in
                MatterMovementRow(movement: mv, matter: m, instanceLabel: instanceLabel(mv), suggestions: suggestions.filter { $0.movementId == mv.id },
                                  showActions: true, open: open, onChanged: { await refresh() }, onSuggestionsChanged: { await reloadSuggestions() })
            }
            if overview.movements.total > 0 {
                Button("Ver todos (\(BR.integer(overview.movements.total)))") { select(.events, nil) }
            }
        } header: {
            MatterSectionHeader(title: "Últimos andamentos") {
                if !readOnly {
                    Button { open(.movement(nil)) } label: { Image(systemName: "plus").frame(minWidth: 32, minHeight: 32) }
                        .accessibilityLabel("Adicionar andamento manual")
                        .accessibilityIdentifier("matters.visaoGeral.andamento")
                }
            }
        }
    }

    private func instanceLabel(_ mv: MatterMovement) -> String? {
        guard let iid = mv.instanceId else { return nil }
        return m.instances.first { $0.id == iid }?.label
    }

    private func reloadSuggestions() async {
        suggestions = (try? await MattersService(client: session.client).hearingSuggestions(m.id)) ?? suggestions
    }

    // MARK: - Assunto, responsável e IA

    private var notesSection: some View {
        Section {
            LabeledContent(m.isCase ? "Descrição" : "Assunto") {
                Text(m.subject?.nilIfBlank ?? "Não informado").multilineTextAlignment(.trailing).textSelection(.enabled)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Observações").font(.subheadline).foregroundStyle(.secondary)
                Text(m.notes?.nilIfBlank ?? "Nenhuma observação registrada").textSelection(.enabled)
            }
        } header: {
            MatterSectionHeader(title: m.isCase ? "Descrição e observações" : "Assunto e observações") {
                if canChange {
                    MatterEditButton(label: m.isCase ? "Editar descrição e observações" : "Editar assunto e observações") { open(.edit(.notes)) }
                }
            }
        }
    }

    private var accessSection: some View {
        Section {
            LabeledContent("Responsável") {
                HStack(spacing: 6) {
                    AvatarView(name: m.responsibleTeam?.name ?? m.responsibleName ?? "Responsável", size: 24)
                    Text(m.responsibleTeam?.name ?? m.responsibleName ?? "Não informado")
                }
            }
            LabeledContent("Quem pode visualizar", value: m.visibility == "PUBLIC" ? "Todos do escritório" : m.visibility == "TEAM" ? "Equipe: \(m.team?.name ?? "Não informada")" : "Acesso privado")
        } header: {
            MatterSectionHeader(title: "Responsável e acesso") {
                if canChange { MatterEditButton(label: "Editar responsável e acesso") { open(.edit(.access)) } }
            }
        }
    }

    private var aiSection: some View {
        Section("Análise com IA") {
            NavigationLink(value: AppRoute.module("aiAnalysis")) {
                Label("Resumo e ferramentas de IA", systemImage: "sparkles")
                    .foregroundStyle(Color.aiViolet)
            }
        }
    }

    // MARK: - Processos relacionados

    private var relatedSection: some View {
        let count = (overview.attachments.parent == nil ? 0 : 1) + overview.attachments.children.count + overview.instances.items.count
        return Section {
            if count == 0 { Text("Nenhum processo relacionado").foregroundStyle(.secondary) }
            if let parent = overview.attachments.parent {
                NavigationLink(value: AppRoute.matter(id: parent.id)) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Processo principal").font(.caption).foregroundStyle(.secondary)
                        Text(parent.title)
                    }
                }
            }
            ForEach(overview.attachments.children) { c in
                NavigationLink(value: AppRoute.matter(id: c.id)) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Apenso").font(.caption).foregroundStyle(.secondary)
                            Text(c.title)
                        }
                        Spacer()
                        StatusBadge(text: c.status == "ACTIVE" ? "Ativo" : "Encerrado", tone: c.status == "ACTIVE" ? .success : .neutral)
                    }
                }
            }
            ForEach(overview.instances.items) { i in
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(i.label)
                        Text([i.cnjNumber.map { BR.cnj($0) } ?? "Número não informado", i.court?.code].compactMap { $0 }.joined(separator: " · "))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        StatusBadge(text: i.status == "SUSPENDED" ? "Suspenso pela cota" : i.isMonitored ? "Monitorado" : "Sem monitoramento",
                                    tone: i.isMonitored ? .success : .neutral)
                    }
                    Spacer()
                    if canChange, i.isMonitored || m.isActive, i.cnjNumber != nil {
                        if togglingInstance == i.id {
                            ProgressView()
                        } else {
                            Button(i.isMonitored ? "Desativar" : "Ativar") { Task { await toggleInstance(i) } }
                                .buttonStyle(.bordered)
                                .accessibilityLabel(i.isMonitored ? "Desativar monitoramento" : "Ativar monitoramento")
                        }
                    }
                }
            }
        } header: {
            MatterSectionHeader(title: count > 0 ? "Processos relacionados (\(count))" : "Processos relacionados") {
                if m.isLawsuit && canChange {
                    Menu {
                        Button("Recurso") { open(.instance(kind: "APPEAL")) }
                        Button("Desdobramento") { open(.instance(kind: "INCIDENT")) }
                    } label: {
                        Image(systemName: "plus").frame(minWidth: 32, minHeight: 32)
                    }
                    .accessibilityLabel("Adicionar processo relacionado")
                }
            }
        }
    }

    private func toggleInstance(_ i: MatterInstanceRow) async {
        togglingInstance = i.id
        defer { togglingInstance = nil }
        let svc = MattersService(client: session.client)
        let enabling = !i.isMonitored
        await matterPerform(toasts, success: enabling ? "Monitoramento ativado." : "Monitoramento desativado.") {
            _ = try await svc.setInstanceMonitoring(m.id, instanceId: i.id, enabled: enabling)
        }
        await session.refresh()
        await refresh()
    }

    // MARK: - Atendimentos

    private var consultationsSection: some View {
        Section {
            if consultations.isEmpty { Text("Nenhum atendimento vinculado").foregroundStyle(.secondary) }
            ForEach(consultations) { c in
                NavigationLink(value: AppRoute.consultation(id: c.id)) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(c.subject)
                        Text(c.lastNoteAt.map { "Último registro em \(BR.dateTime($0, timeZone: tz))" } ?? "Sem registros")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            if let total = consultationsTotal, total > consultations.count {
                NavigationLink(value: AppRoute.module("consultations")) { Text("Ver todos os atendimentos (\(total))") }
            }
        } header: {
            MatterSectionHeader(title: "Atendimentos") {
                if !readOnly {
                    Button { open(.consultation) } label: { Image(systemName: "plus").frame(minWidth: 32, minHeight: 32) }
                        .accessibilityLabel("Adicionar atendimento")
                }
            }
        }
    }
}
