import Charts
import OrvyaKit
import SwiftUI

// Business Intelligence (web: modules/dashboards): Visão geral, Gestão estratégica e Estatísticas pessoais, mais a
// Análise de atividades, com indicadores e gráficos (Swift Charts). Os números seguem a visibilidade do membro.

struct ReportsDashboardsScreen: View {
    @State private var tab: ReportsDashTab

    init(initial: ReportsDashTab) {
        _tab = State(initialValue: initial)
    }

    var body: some View {
        VStack(spacing: 0) {
            OTabs(selection: $tab, tabs: ReportsDashTab.allCases.map { ($0, $0.title) })
                .background(Color.oBackground)
                .accessibilityIdentifier("dashboards.abas")
            switch tab {
            case .overview: ReportsOverviewTab()
            case .strategic: ReportsStrategicTab()
            case .personal: ReportsPersonalTab()
            }
        }
        .oScreenBackground(.oCanvas)
        .navigationTitle("Business Intelligence")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(value: ReportsRoute.activitiesAnalysis) {
                    IconView(.chartArea, size: 20).foregroundStyle(Color.oText).frame(width: 32, height: 32)
                }
                .accessibilityLabel("Análise de atividades")
                .accessibilityIdentifier("dashboards.atividades")
            }
        }
    }
}

// MARK: - Estilo e peças comuns

enum ReportsDashStyle {
    static let types = DashboardActivityType.allCases

    static func tone(_ t: DashboardActivityType) -> OTone {
        switch t {
        case .deadline: .danger
        case .hearing: .warning
        case .event: .primary
        case .task: .success
        }
    }

    static func color(_ t: DashboardActivityType) -> Color { tone(t).color }

    static func icon(_ t: DashboardActivityType) -> OIcon {
        switch t {
        case .deadline: .clock
        case .hearing: .gavel
        case .event: .calendar
        case .task: .checkSquare
        }
    }

    static let series: [Color] = [.oPrimary, .oSuccess, .oWarning, .oCaptain, .oDanger, .oTextMuted]

    static func updated(_ d: Date?, _ tz: TimeZone) -> String? {
        d.map { "Atualizado em \(BR.dateTime($0, timeZone: tz))" }
    }

    static func variation(_ v: Double) -> String {
        "\(v > 0 ? "+" : "")\(CalcsFmt.number(v, digits: v.rounded() == v ? 0 : 1))%"
    }
}

/// Área rolável de uma aba do painel, com puxar para atualizar.
private struct ReportsDashScroll<Content: View>: View {
    let refresh: () async -> Void
    @ViewBuilder var content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: OSpace.lg) { content() }
                .padding(OSpace.page)
                .oReadableWidth()
        }
        .refreshable { await refresh() }
    }
}

/// Cartão de gráfico do painel: título, descrição e o conteúdo (ou o texto de vazio).
private struct ReportsDashCard<Content: View>: View {
    let title: String
    var description: String?
    var empty = false
    var emptyText = "Nada no período"
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: OSpace.md) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.oHeadline).foregroundStyle(Color.oText).accessibilityAddTraits(.isHeader)
                if let description { Text(description).font(.oFootnote).foregroundStyle(Color.oTextMuted) }
            }
            if empty {
                HStack(spacing: OSpace.sm) {
                    IconView(.chartBar, size: 16).foregroundStyle(Color.oTextSubtle)
                    Text(emptyText).font(.oSubheadline).foregroundStyle(Color.oTextMuted)
                }
                .frame(maxWidth: .infinity, minHeight: 72)
            } else {
                content()
            }
        }
        .oCard()
    }
}

/// Totais por tipo (prazos, audiências, eventos, tarefas) em indicadores.
private struct ReportsTypeKPIs: View {
    let totals: DashboardTotals
    private let columns = [GridItem(.adaptive(minimum: 140), spacing: OSpace.sm)]

    var body: some View {
        LazyVGrid(columns: columns, spacing: OSpace.sm) {
            ForEach(ReportsDashStyle.types) { t in
                OKPICard(title: t.plural, value: BR.integer(totals.value(t)), icon: ReportsDashStyle.icon(t), tone: ReportsDashStyle.tone(t))
            }
        }
    }
}

/// Legenda das cores por tipo de atividade.
private struct ReportsTypeLegend: View {
    var body: some View {
        HStack(spacing: OSpace.md) {
            ForEach(ReportsDashStyle.types) { t in
                HStack(spacing: 4) {
                    ODot(color: ReportsDashStyle.color(t))
                    Text(t.plural).font(.oCaption).foregroundStyle(Color.oTextMuted)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// Barras empilhadas por responsável e tipo de atividade, com a tabela dos números.
private struct ReportsByResponsibleChart: View {
    let rows: [DashboardByResponsible]
    @State private var showNumbers = false

    var body: some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            Chart {
                ForEach(rows) { r in
                    ForEach(ReportsDashStyle.types) { t in
                        BarMark(x: .value("Atividades", r.totals.value(t)), y: .value("Responsável", r.name))
                            .foregroundStyle(by: .value("Tipo", t.plural))
                    }
                }
            }
            .chartForegroundStyleScale(domain: ReportsDashStyle.types.map(\.plural), range: ReportsDashStyle.types.map { ReportsDashStyle.color($0) })
            .chartLegend(.hidden)
            .frame(height: CGFloat(max(96, rows.count * 34 + 24)))
            .accessibilityLabel("Atividades por responsável e tipo")
            ReportsTypeLegend()
            DisclosureGroup(isExpanded: $showNumbers) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(rows) { r in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(r.name).font(.oSubheadlineMedium).foregroundStyle(Color.oText)
                                Spacer()
                                Text(BR.integer(r.totals.total)).font(.oSubheadlineMedium).monospacedDigit().foregroundStyle(Color.oText)
                            }
                            Text(ReportsDashStyle.types.map { "\($0.plural): \(r.totals.value($0))" }.joined(separator: " · "))
                                .font(.oCaption)
                                .foregroundStyle(Color.oTextMuted)
                        }
                        .padding(.vertical, 6)
                    }
                }
            } label: {
                Text("Ver números").font(.oFootnoteMedium).foregroundStyle(Color.oPrimaryText)
            }
            .tint(Color.oPrimaryText)
        }
    }
}

/// Período e responsáveis (gestão estratégica e análise de atividades).
private struct ReportsPeopleFilter: View {
    @Binding var period: DashboardPeriod
    @Binding var people: [String]
    let members: [MemberLookup]

    var body: some View {
        HStack(alignment: .top, spacing: OSpace.md) {
            OSelectField("Período", selection: $period, options: DashboardPeriod.allCases.map { ($0, $0.label) })
                .accessibilityIdentifier("dashboards.periodo")
            CalcsMultiSelectField("Responsáveis", options: members.filter { $0.status == nil || $0.status == "ACTIVE" }.map { RgpsOption($0.userId, $0.name) },
                                  selection: $people)
        }
        .oCard(padding: OSpace.md)
    }
}

/// Estado de carregamento/erro comum às abas.
private struct ReportsDashState<Value, Content: View>: View {
    let value: Value?
    let error: Error?
    let retry: () async -> Void
    @ViewBuilder var content: (Value) -> Content

    var body: some View {
        if let value {
            content(value)
        } else if let error {
            OErrorState(error: error) { await retry() }.frame(minHeight: 320)
        } else {
            OLoadingView().frame(minHeight: 320)
        }
    }
}

// MARK: - Visão geral

private struct ReportsOverviewTab: View {
    @Environment(SessionStore.self) private var session
    @State private var data: DashboardOverview?
    @State private var error: Error?
    @State private var client: PickedEntity?
    @State private var periodDays = 30
    @State private var weekly = true

    var body: some View {
        ReportsDashScroll(refresh: load) {
            OEntityField("Cliente", type: .client, selection: $client, placeholder: "Todos os clientes")
            ReportsDashState(value: data, error: error, retry: load) { d in
                content(d)
            }
        }
        .task(id: "\(client?.id ?? "")-\(periodDays)") { await load() }
        .accessibilityIdentifier("dashboards.visaoGeral")
    }

    @ViewBuilder
    private func content(_ d: DashboardOverview) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: OSpace.sm)], spacing: OSpace.sm) {
            OKPICard(title: "Atividades atrasadas", value: BR.integer(d.overdue.totals.total), icon: .exclamationTriangle, tone: .danger)
            OKPICard(title: "Processos ativos", value: BR.integer(d.movement.active), icon: .folder, tone: .primary)
            OKPICard(title: "Com movimentação", value: BR.integer(d.movement.withMovement), caption: "Últimos \(d.movement.periodDays) dias",
                     icon: .trendUp, tone: .success)
            OKPICard(title: "Sem movimentação", value: BR.integer(d.movement.withoutMovement), caption: "Últimos \(d.movement.periodDays) dias",
                     icon: .pause, tone: .warning)
        }
        ReportsDashCard(title: "Atividades atrasadas do escritório", empty: d.overdue.totals.total == 0, emptyText: "Nenhuma atividade atrasada.") {
            ReportsTypeKPIs(totals: d.overdue.totals)
            ReportsByResponsibleChart(rows: d.overdue.byResponsible)
        }
        ReportsDashCard(title: "Movimentação de processos do escritório", empty: d.movement.active == 0, emptyText: "Nenhum processo ativo") {
            movement(d.movement)
        }
        ReportsDashCard(title: "Processos do escritório", description: "Ativos ao fim de cada mês.") {
            matters(d.matters)
        }
        if let u = ReportsDashStyle.updated(d.updatedAt, session.me?.timeZone ?? .saoPaulo) {
            Text(u).font(.oFootnote).foregroundStyle(Color.oTextMuted)
        }
    }

    @ViewBuilder
    private func movement(_ m: DashboardOverview.Movement) -> some View {
        HStack(alignment: .top, spacing: OSpace.md) {
            OSelectField("Período", selection: $periodDays, options: [(30, "Últimos 30 dias"), (60, "Últimos 60 dias"), (90, "Últimos 90 dias")])
            OSelectField("Agrupamento", selection: $weekly, options: [(true, "Por semana"), (false, "Por mês")])
        }
        let buckets = weekly ? m.weekly : m.monthly
        Chart(buckets) { b in
            BarMark(x: .value("Período", b.label), y: .value("Andamentos", b.count))
                .foregroundStyle(Color.oPrimary)
                .cornerRadius(3)
        }
        .frame(height: 190)
        .accessibilityLabel("Andamentos por \(weekly ? "semana" : "mês")")
    }

    @ViewBuilder
    private func matters(_ m: DashboardOverview.Matters) -> some View {
        Chart(m.months) { month in
            LineMark(x: .value("Mês", month.label), y: .value("Processos", month.count))
                .foregroundStyle(Color.oPrimary)
                .symbol(.circle)
            AreaMark(x: .value("Mês", month.label), y: .value("Processos", month.count))
                .foregroundStyle(Color.oPrimary.opacity(0.12))
        }
        .frame(height: 170)
        .accessibilityLabel("Processos ativos ao fim de cada mês")
        VStack(spacing: 0) {
            ForEach(m.months) { month in
                HStack {
                    Text(month.label).font(.oSubheadline).foregroundStyle(Color.oText)
                    Spacer()
                    Text(BR.integer(month.count)).font(.oSubheadlineMedium).monospacedDigit().foregroundStyle(Color.oText)
                    Text(ReportsDashStyle.variation(month.variation))
                        .font(.oCaption)
                        .monospacedDigit()
                        .foregroundStyle(month.variation > 0 ? Color.oSuccess : month.variation < 0 ? Color.oDanger : Color.oTextMuted)
                        .frame(minWidth: 52, alignment: .trailing)
                        .accessibilityLabel("\(ReportsDashStyle.variation(month.variation)) comparado ao mês anterior")
                }
                .padding(.vertical, 6)
            }
        }
        Text("Hoje: \(m.lawsuits) \(m.lawsuits == 1 ? "processo judicial" : "processos judiciais") e \(m.cases) \(m.cases == 1 ? "extrajudicial" : "extrajudiciais") ativos.")
            .font(.oFootnote)
            .foregroundStyle(Color.oTextMuted)
    }

    private func load() async {
        do {
            data = try await DashboardsService(client: session.client).overview(periodDays: periodDays, clientId: client?.id)
            error = nil
        } catch APIError.cancelled {
        } catch is CancellationError {
        } catch {
            self.error = error
        }
    }
}

// MARK: - Gestão estratégica

private struct ReportsStrategicTab: View {
    @Environment(SessionStore.self) private var session
    @State private var data: DashboardStrategic?
    @State private var error: Error?
    @State private var period: DashboardPeriod = .month
    @State private var people: [String] = []
    @State private var members: [MemberLookup] = []

    var body: some View {
        ReportsDashScroll(refresh: load) {
            ReportsPeopleFilter(period: $period, people: $people, members: members)
            ReportsDashState(value: data, error: error, retry: load) { d in
                content(d)
            }
        }
        .task { await MembersCache.shared.load(client: session.client) { members = $0 } }
        .task(id: "\(period.rawValue)-\(people.joined(separator: ","))") { await load() }
        .accessibilityIdentifier("dashboards.estrategica")
    }

    @ViewBuilder
    private func content(_ d: DashboardStrategic) -> some View {
        let periodText = "\(d.period.label)."
        ReportsDashCard(title: "Movimentação por responsável", description: periodText,
                        empty: d.movementByResponsible.insufficient || d.movementByResponsible.items.isEmpty,
                        emptyText: d.movementByResponsible.insufficient
                            ? "São necessários ao menos \(d.movementByResponsible.minimum) responsáveis com processos ativos."
                            : "Nenhuma movimentação no período") {
            Chart(d.movementByResponsible.items) { r in
                BarMark(x: .value("Andamentos", r.count), y: .value("Responsável", r.name))
                    .foregroundStyle(Color.oPrimary)
                    .annotation(position: .trailing) { Text(BR.integer(r.count)).font(.oCaption).foregroundStyle(Color.oTextMuted) }
            }
            .frame(height: CGFloat(max(96, d.movementByResponsible.items.count * 30 + 16)))
        }
        ReportsDashCard(title: "Atividades a concluir por responsável", description: periodText,
                        empty: d.toDoByResponsible.totals.total == 0, emptyText: "Nenhuma atividade a concluir no período") {
            ReportsTypeKPIs(totals: d.toDoByResponsible.totals)
            ReportsByResponsibleChart(rows: d.toDoByResponsible.items)
        }
        ReportsDashCard(title: "Distribuição de processos ativos por responsável",
                        description: "\(BR.integer(d.activeMattersByResponsible.total)) processos ativos, independentemente do período.",
                        empty: d.activeMattersByResponsible.total == 0, emptyText: "Nenhum processo ativo") {
            ReportsActiveMattersDonut(items: d.activeMattersByResponsible.items)
        }
        ReportsDashCard(title: "Atividades concluídas por responsável", description: periodText,
                        empty: d.doneByResponsible.totals.total == 0, emptyText: "Nenhuma atividade concluída no período") {
            ReportsTypeKPIs(totals: d.doneByResponsible.totals)
            ReportsByResponsibleChart(rows: d.doneByResponsible.items)
        }
        ReportsDashCard(title: "Processos cadastrados e encerrados", description: "Últimos 6 meses.",
                        empty: d.mattersCreatedClosed.allSatisfy { $0.created == 0 && $0.closed == 0 }) {
            ReportsCreatedClosedChart(items: d.mattersCreatedClosed)
        }
        if let u = ReportsDashStyle.updated(d.updatedAt, session.me?.timeZone ?? .saoPaulo) {
            Text(u).font(.oFootnote).foregroundStyle(Color.oTextMuted)
        }
    }

    private func load() async {
        do {
            data = try await DashboardsService(client: session.client).strategic(period: period, responsibleIds: people)
            error = nil
        } catch APIError.cancelled {
        } catch is CancellationError {
        } catch {
            self.error = error
        }
    }
}

private struct ReportsActiveMattersDonut: View {
    let items: [DashboardPersonCount]

    private var showsChart: Bool { items.count <= ReportsDashStyle.series.count }

    var body: some View {
        VStack(alignment: .leading, spacing: OSpace.md) {
            if showsChart {
                Chart(Array(items.enumerated()), id: \.offset) { i, item in
                    SectorMark(angle: .value("Processos", item.count), innerRadius: .ratio(0.58), angularInset: items.count > 1 ? 1.5 : 0)
                        .foregroundStyle(ReportsDashStyle.series[i % ReportsDashStyle.series.count])
                        .accessibilityLabel(Text(item.name))
                        .accessibilityValue(Text("\(item.count) processos (\(CalcsFmt.number(item.pct ?? 0, digits: 1))%)"))
                }
                .frame(height: 200)
            }
            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                    HStack(spacing: OSpace.sm) {
                        if showsChart { ODot(color: ReportsDashStyle.series[i % ReportsDashStyle.series.count], size: 10) }
                        Text(item.name).font(.oSubheadline).foregroundStyle(Color.oText).lineLimit(1)
                        Spacer()
                        Text("\(BR.integer(item.count)) · \(CalcsFmt.number(item.pct ?? 0, digits: 1))%")
                            .font(.oSubheadline).monospacedDigit().foregroundStyle(Color.oTextMuted)
                    }
                    .padding(.vertical, 6)
                }
            }
        }
    }
}

private struct ReportsCreatedClosedChart: View {
    let items: [DashboardCreatedClosed]
    @State private var showNumbers = false

    var body: some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            Chart {
                ForEach(items) { m in
                    BarMark(x: .value("Mês", m.label), y: .value("Processos", m.created))
                        .foregroundStyle(by: .value("Série", "Cadastrados"))
                        .position(by: .value("Série", "Cadastrados"))
                    BarMark(x: .value("Mês", m.label), y: .value("Processos", m.closed))
                        .foregroundStyle(by: .value("Série", "Encerrados"))
                        .position(by: .value("Série", "Encerrados"))
                }
            }
            .chartForegroundStyleScale(domain: ["Cadastrados", "Encerrados"], range: [Color.oPrimary, Color.oWarning])
            .frame(height: 200)
            DisclosureGroup(isExpanded: $showNumbers) {
                VStack(spacing: 0) {
                    ForEach(items) { m in
                        CalcsValueRow(m.label, "\(m.created) cadastrados · \(m.closed) encerrados")
                    }
                }
            } label: {
                Text("Ver números").font(.oFootnoteMedium).foregroundStyle(Color.oPrimaryText)
            }
            .tint(Color.oPrimaryText)
        }
    }
}

// MARK: - Estatísticas pessoais

private struct ReportsPersonalTab: View {
    @Environment(SessionStore.self) private var session
    @State private var data: DashboardPersonal?
    @State private var error: Error?
    @State private var showNumbers = false

    var body: some View {
        ReportsDashScroll(refresh: load) {
            ReportsDashState(value: data, error: error, retry: load) { d in
                content(d)
            }
        }
        .task { await load() }
        .accessibilityIdentifier("dashboards.pessoal")
    }

    @ViewBuilder
    private func content(_ d: DashboardPersonal) -> some View {
        ReportsDashCard(title: "Atividades concluídas de sua responsabilidade", description: "Últimos 12 meses.", empty: d.totals.total == 0,
                        emptyText: "Você ainda não concluiu atividades nos últimos 12 meses") {
            ReportsTypeKPIs(totals: d.totals)
            Chart {
                ForEach(d.months) { m in
                    ForEach(ReportsDashStyle.types) { t in
                        BarMark(x: .value("Mês", m.label), y: .value("Atividades", m.totals.value(t)))
                            .foregroundStyle(by: .value("Tipo", t.plural))
                    }
                }
            }
            .chartForegroundStyleScale(domain: ReportsDashStyle.types.map(\.plural), range: ReportsDashStyle.types.map { ReportsDashStyle.color($0) })
            .chartLegend(.hidden)
            .frame(height: 220)
            ReportsTypeLegend()
            DisclosureGroup(isExpanded: $showNumbers) {
                VStack(spacing: 0) {
                    ForEach(d.months) { m in
                        CalcsValueRow(m.label, BR.integer(m.totals.total))
                    }
                }
            } label: {
                Text("Ver números").font(.oFootnoteMedium).foregroundStyle(Color.oPrimaryText)
            }
            .tint(Color.oPrimaryText)
        }
        if let u = ReportsDashStyle.updated(d.updatedAt, session.me?.timeZone ?? .saoPaulo) {
            Text(u).font(.oFootnote).foregroundStyle(Color.oTextMuted)
        }
    }

    private func load() async {
        do {
            data = try await DashboardsService(client: session.client).personal()
            error = nil
        } catch APIError.cancelled {
        } catch is CancellationError {
        } catch {
            self.error = error
        }
    }
}

// MARK: - Análise de atividades

struct ReportsActivitiesAnalysisScreen: View {
    @Environment(SessionStore.self) private var session
    @State private var data: DashboardActivities?
    @State private var error: Error?
    @State private var period: DashboardPeriod = .week
    @State private var people: [String] = []
    @State private var members: [MemberLookup] = []

    var body: some View {
        ReportsDashScroll(refresh: load) {
            ReportsPeopleFilter(period: $period, people: $people, members: members)
            ReportsDashState(value: data, error: error, retry: load) { d in
                content(d)
            }
        }
        .oScreenBackground(.oCanvas)
        .navigationTitle("Análise de atividades")
        .navigationBarTitleDisplayMode(.inline)
        .task { await MembersCache.shared.load(client: session.client) { members = $0 } }
        .task(id: "\(period.rawValue)-\(people.joined(separator: ","))") { await load() }
        .accessibilityIdentifier("dashboards.analise")
    }

    @ViewBuilder
    private func content(_ d: DashboardActivities) -> some View {
        ReportsDashCard(title: "Atividades a concluir", description: "\(d.period.label).", empty: d.toDo.totals.total == 0,
                        emptyText: "Nenhuma atividade a concluir no período") {
            ReportsTypeKPIs(totals: d.toDo.totals)
            ReportsByResponsibleChart(rows: d.toDo.byResponsible)
        }
        ReportsDashCard(title: "Atividades concluídas", description: "Últimos 3 meses.", empty: d.done.totals.total == 0,
                        emptyText: "Nenhuma atividade concluída nos últimos 3 meses") {
            ReportsTypeKPIs(totals: d.done.totals)
            ReportsByResponsibleChart(rows: d.done.byResponsible)
        }
        if let u = ReportsDashStyle.updated(d.updatedAt, session.me?.timeZone ?? .saoPaulo) {
            Text(u).font(.oFootnote).foregroundStyle(Color.oTextMuted)
        }
    }

    private func load() async {
        do {
            data = try await DashboardsService(client: session.client).activities(period: period, responsibleIds: people)
            error = nil
        } catch APIError.cancelled {
        } catch is CancellationError {
        } catch {
            self.error = error
        }
    }
}
