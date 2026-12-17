import Charts
import OrvyaKit
import SwiftUI

/// Business Intelligence: Visão geral, Gestão estratégica e Estatísticas pessoais, mais a Análise de atividades.
struct DashboardsView: View {
    enum Tab: String, CaseIterable, Identifiable {
        case overview, strategic, personal
        var id: String { rawValue }
        var label: String {
            switch self {
            case .overview: "Visão geral"
            case .strategic: "Gestão estratégica"
            case .personal: "Estatísticas pessoais"
            }
        }
    }

    @State private var tab: Tab = .overview

    init() {}

    var body: some View {
        VStack(spacing: 0) {
            Picker("Painel", selection: $tab) {
                ForEach(Tab.allCases) { t in Text(t.label).tag(t) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .accessibilityIdentifier("dashboards.abas")
            switch tab {
            case .overview: DashboardOverviewTab()
            case .strategic: DashboardStrategicTab()
            case .personal: DashboardPersonalTab()
            }
        }
        .background(Color.orvyaCanvas)
        .navigationTitle("Business Intelligence")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { Group {
                NavigationLink { DashboardActivitiesView() } label: { Label("Análise de atividades", systemImage: "chart.bar.xaxis") }
                    .accessibilityIdentifier("dashboards.atividades")
            }.orvyaHeaderTint() }
        }
    }
}

// MARK: - Componentes

enum DashboardStyle {
    static func color(_ t: DashboardActivityType) -> Color {
        switch t {
        case .deadline: .statusDanger
        case .hearing: .aiViolet
        case .event: .brandPrimary
        case .task: .statusSuccess
        }
    }

    static let types = DashboardActivityType.allCases
    static let series: [Color] = [.brandPrimary, .statusSuccess, .statusWarning, .aiViolet, .graphite]

    static func updated(_ d: Date?, _ tz: TimeZone) -> String? {
        d.map { "Atualizado em \(BR.dateTime($0, timeZone: tz))" }
    }
}

/// Totais por tipo (prazos, audiências, eventos, tarefas).
struct DashboardTypeKpis: View {
    let totals: DashboardTotals

    var body: some View {
        HStack(spacing: 12) {
            ForEach(DashboardStyle.types) { t in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Circle().fill(DashboardStyle.color(t)).frame(width: 8, height: 8).accessibilityHidden(true)
                        Text(t.plural).font(.orvya(.caption)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    Text(BR.integer(totals.value(t))).font(.orvya(.headline).monospacedDigit())
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// Barras empilhadas por responsável e tipo de atividade, com a tabela dos números.
struct DashboardByResponsibleChart: View {
    let rows: [DashboardByResponsible]

    var body: some View {
        Chart {
            ForEach(rows) { r in
                ForEach(DashboardStyle.types) { t in
                    BarMark(x: .value("Atividades", r.totals.value(t)), y: .value("Responsável", r.name))
                        .foregroundStyle(by: .value("Tipo", t.plural))
                }
            }
        }
        .chartForegroundStyleScale(domain: DashboardStyle.types.map(\.plural), range: DashboardStyle.types.map(DashboardStyle.color))
        .chartLegend(.hidden)
        .frame(height: CGFloat(max(96, rows.count * 34 + 24)))
        .accessibilityLabel("Atividades por responsável e tipo")
        DisclosureGroup("Ver números") {
            ForEach(rows) { r in
                VStack(alignment: .leading, spacing: 2) {
                    HStack { Text(r.name); Spacer(); Text(BR.integer(r.totals.total)).monospacedDigit() }
                    Text(DashboardStyle.types.map { "\($0.plural): \(r.totals.value($0))" }.joined(separator: " · ")).font(.orvya(.caption)).foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// Estado padrão de um cartão de gráfico: carregando, vazio ou o conteúdo.
struct DashboardCard<Content: View>: View {
    let title: String
    var description: String?
    var empty = false
    var emptyText = "Nada no período"
    @ViewBuilder let content: () -> Content

    init(title: String, description: String? = nil, empty: Bool = false, emptyText: String = "Nada no período", @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.description = description
        self.empty = empty
        self.emptyText = emptyText
        self.content = content
    }

    var body: some View {
        Section {
            if empty {
                Text(emptyText).foregroundStyle(.secondary)
            } else {
                content()
            }
        } header: {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let description { Text(description).textCase(nil).font(.orvya(.caption)).foregroundStyle(.secondary) }
            }
        }
    }
}

/// Filtros de período e responsáveis (gestão estratégica e análise de atividades).
struct DashboardPeopleFilter: View {
    @Binding var period: DashboardPeriod
    @Binding var people: [String]
    let members: [MemberLookup]

    var body: some View {
        Section {
            Picker("Período", selection: $period) {
                ForEach(DashboardPeriod.allCases) { p in Text(p.label).tag(p) }
            }
            .accessibilityIdentifier("dashboards.periodo")
            CalcMultiSelect(title: "Responsáveis", options: members.filter { $0.status == nil || $0.status == "ACTIVE" }.map { RgpsOption($0.userId, $0.name) }, selection: $people)
        }
    }
}

// MARK: - Visão geral

struct DashboardOverviewTab: View {
    @Environment(SessionStore.self) private var session
    @State private var data: DashboardOverview?
    @State private var error: Error?
    @State private var client: SuggestOption?
    @State private var periodDays = 30
    @State private var weekly = true

    init() {}

    var body: some View {
        List {
            Group {
                Section {
                    EntityPicker(title: "Cliente", type: .client, selection: $client, placeholder: "Todos os clientes")
                } footer: {
                    if let u = DashboardStyle.updated(data?.updatedAt, session.me?.timeZone ?? .saoPaulo) { Text(u) }
                }
                if let error, data == nil {
                    ErrorStateView(error: error) { await load() }
                        .listRowBackground(Color.clear)
                } else if let d = data {
                    DashboardCard(title: "Atividades atrasadas do escritório", empty: d.overdue.totals.total == 0, emptyText: "Nenhuma atividade atrasada.") {
                        DashboardTypeKpis(totals: d.overdue.totals)
                        DashboardByResponsibleChart(rows: d.overdue.byResponsible)
                    }
                    DashboardCard(title: "Movimentação de processos do escritório", empty: d.movement.active == 0, emptyText: "Nenhum processo ativo") {
                        Picker("Período", selection: $periodDays) {
                            Text("Últimos 30 dias").tag(30)
                            Text("Últimos 60 dias").tag(60)
                            Text("Últimos 90 dias").tag(90)
                        }
                        Picker("Agrupamento", selection: $weekly) {
                            Text("Por semana").tag(true)
                            Text("Por mês").tag(false)
                        }
                        .pickerStyle(.segmented)
                        HStack {
                            LabeledContent("Com movimentação", value: BR.integer(d.movement.withMovement))
                            OrvyaDivider(vertical: true)
                            LabeledContent("Sem movimentação", value: BR.integer(d.movement.withoutMovement))
                        }
                        .font(.orvya(.subheadline))
                        let buckets = weekly ? d.movement.weekly : d.movement.monthly
                        Chart(buckets) { b in
                            BarMark(x: .value("Período", b.label), y: .value("Andamentos", b.count))
                                .foregroundStyle(Color.brandPrimary)
                        }
                        .frame(height: 180)
                        .accessibilityLabel("Andamentos por \(weekly ? "semana" : "mês")")
                    }
                    DashboardCard(title: "Processos do escritório", description: "Ativos ao fim de cada mês.") {
                        ForEach(d.matters.months) { m in
                            HStack {
                                Text(m.label)
                                Spacer()
                                Text(BR.integer(m.count)).font(.orvya(.headline).monospacedDigit())
                                Text("\(m.variation > 0 ? "+" : "")\(CalcMoney.number(m.variation, digits: m.variation.rounded() == m.variation ? 0 : 1))%")
                                    .font(.orvya(.caption).monospacedDigit())
                                    .foregroundStyle(m.variation > 0 ? Color.statusSuccess : m.variation < 0 ? Color.statusDanger : .secondary)
                                    .accessibilityLabel("\(CalcMoney.number(m.variation, digits: 1))% comparado ao mês anterior")
                            }
                        }
                        Text("Hoje: \(d.matters.lawsuits) \(d.matters.lawsuits == 1 ? "processo judicial" : "processos judiciais") e \(d.matters.cases) \(d.matters.cases == 1 ? "extrajudicial" : "extrajudiciais") ativos.").font(.orvya(.footnote)).foregroundStyle(.secondary)
                    }
                } else {
                    HStack { Spacer(); ProgressView(); Spacer() }
                        .listRowBackground(Color.clear)
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .task(id: "\(client?.id ?? "")-\(periodDays)") { await load() }
        .refreshable { await load() }
        .accessibilityIdentifier("dashboards.visaoGeral")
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

struct DashboardStrategicTab: View {
    @Environment(SessionStore.self) private var session
    @State private var data: DashboardStrategic?
    @State private var error: Error?
    @State private var period: DashboardPeriod = .month
    @State private var people: [String] = []
    @State private var members: [MemberLookup] = []

    init() {}

    var body: some View {
        List {
            Group {
                DashboardPeopleFilter(period: $period, people: $people, members: members)
                if let error, data == nil {
                    ErrorStateView(error: error) { await load() }
                        .listRowBackground(Color.clear)
                } else if let d = data {
                    let periodText = "\(d.period.label)."
                    DashboardCard(title: "Movimentação por responsável", description: periodText,
                                  empty: d.movementByResponsible.insufficient || d.movementByResponsible.items.isEmpty,
                                  emptyText: d.movementByResponsible.insufficient ? "São necessários ao menos 3 responsáveis com processos ativos." : "Nenhuma movimentação no período") {
                        Chart(d.movementByResponsible.items) { r in
                            BarMark(x: .value("Andamentos", r.count), y: .value("Responsável", r.name))
                                .foregroundStyle(Color.brandPrimary)
                                .annotation(position: .trailing) { Text(BR.integer(r.count)).font(.orvya(.caption2)) }
                        }
                        .frame(height: CGFloat(max(96, d.movementByResponsible.items.count * 30 + 16)))
                    }
                    DashboardCard(title: "Atividades a concluir por responsável", description: periodText, empty: d.toDoByResponsible.totals.total == 0, emptyText: "Nenhuma atividade a concluir no período") {
                        DashboardTypeKpis(totals: d.toDoByResponsible.totals)
                        DashboardByResponsibleChart(rows: d.toDoByResponsible.items)
                    }
                    DashboardCard(title: "Distribuição de processos ativos por responsável",
                                  description: "\(BR.integer(d.activeMattersByResponsible.total)) processos ativos, independentemente do período.",
                                  empty: d.activeMattersByResponsible.total == 0, emptyText: "Nenhum processo ativo") {
                        let items = d.activeMattersByResponsible.items
                        if items.count <= DashboardStyle.series.count {
                            Chart(Array(items.enumerated()), id: \.offset) { i, item in
                                SectorMark(angle: .value("Processos", item.count), innerRadius: .ratio(0.55), angularInset: items.count > 1 ? 1.5 : 0)
                                    .foregroundStyle(DashboardStyle.series[i % DashboardStyle.series.count])
                                    .accessibilityLabel(Text(item.name))
                                    .accessibilityValue(Text("\(item.count) processos (\(CalcMoney.number(item.pct ?? 0, digits: 1))%)"))
                            }
                            .frame(height: 200)
                        }
                        ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                            HStack {
                                if items.count <= DashboardStyle.series.count {
                                    Circle().fill(DashboardStyle.series[i % DashboardStyle.series.count]).frame(width: 10, height: 10).accessibilityHidden(true)
                                }
                                Text(item.name)
                                Spacer()
                                Text("\(BR.integer(item.count)) · \(CalcMoney.number(item.pct ?? 0, digits: 1))%").monospacedDigit().foregroundStyle(.secondary)
                            }
                            .font(.orvya(.subheadline))
                        }
                    }
                    DashboardCard(title: "Atividades concluídas por responsável", description: periodText, empty: d.doneByResponsible.totals.total == 0, emptyText: "Nenhuma atividade concluída no período") {
                        DashboardTypeKpis(totals: d.doneByResponsible.totals)
                        DashboardByResponsibleChart(rows: d.doneByResponsible.items)
                    }
                    DashboardCard(title: "Processos cadastrados e encerrados", description: "Últimos 6 meses.", empty: d.mattersCreatedClosed.allSatisfy { $0.created == 0 && $0.closed == 0 }) {
                        Chart {
                            ForEach(d.mattersCreatedClosed) { m in
                                BarMark(x: .value("Mês", m.label), y: .value("Processos", m.created))
                                    .foregroundStyle(by: .value("Série", "Cadastrados"))
                                    .position(by: .value("Série", "Cadastrados"))
                                BarMark(x: .value("Mês", m.label), y: .value("Processos", m.closed))
                                    .foregroundStyle(by: .value("Série", "Encerrados"))
                                    .position(by: .value("Série", "Encerrados"))
                            }
                        }
                        .chartForegroundStyleScale(domain: ["Cadastrados", "Encerrados"], range: [Color.brandPrimary, Color.statusWarning])
                        .frame(height: 200)
                        DisclosureGroup("Ver números") {
                            ForEach(d.mattersCreatedClosed) { m in
                                LabeledContent(m.label, value: "\(m.created) cadastrados · \(m.closed) encerrados")
                            }
                        }
                    }
                } else {
                    HStack { Spacer(); ProgressView(); Spacer() }
                        .listRowBackground(Color.clear)
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .task { members = (try? await LookupService(client: session.client).members()) ?? [] }
        .task(id: "\(period.rawValue)-\(people.joined(separator: ","))") { await load() }
        .refreshable { await load() }
        .accessibilityIdentifier("dashboards.estrategica")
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

// MARK: - Estatísticas pessoais

struct DashboardPersonalTab: View {
    @Environment(SessionStore.self) private var session
    @State private var data: DashboardPersonal?
    @State private var error: Error?

    init() {}

    var body: some View {
        List {
            Group {
                if let error, data == nil {
                    ErrorStateView(error: error) { await load() }
                        .listRowBackground(Color.clear)
                } else if let d = data {
                    DashboardCard(title: "Atividades concluídas de sua responsabilidade", description: "Últimos 12 meses.", empty: d.totals.total == 0,
                                  emptyText: "Você ainda não concluiu atividades nos últimos 12 meses") {
                        DashboardTypeKpis(totals: d.totals)
                        Chart {
                            ForEach(d.months) { m in
                                ForEach(DashboardStyle.types) { t in
                                    BarMark(x: .value("Mês", m.label), y: .value("Atividades", m.totals.value(t)))
                                        .foregroundStyle(by: .value("Tipo", t.plural))
                                }
                            }
                        }
                        .chartForegroundStyleScale(domain: DashboardStyle.types.map(\.plural), range: DashboardStyle.types.map(DashboardStyle.color))
                        .frame(height: 220)
                        DisclosureGroup("Ver números") {
                            ForEach(d.months) { m in
                                LabeledContent(m.label, value: "\(m.totals.total)")
                            }
                        }
                    }
                    if let u = DashboardStyle.updated(d.updatedAt, session.me?.timeZone ?? .saoPaulo) {
                        Text(u).font(.orvya(.footnote)).foregroundStyle(.secondary).listRowBackground(Color.clear)
                    }
                } else {
                    HStack { Spacer(); ProgressView(); Spacer() }
                        .listRowBackground(Color.clear)
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .task { await load() }
        .refreshable { await load() }
        .accessibilityIdentifier("dashboards.pessoal")
    }

    private func load() async {
        do {
            data = try await DashboardsService(client: session.client).personal()
            error = nil
        } catch APIError.cancelled {
        } catch {
            self.error = error
        }
    }
}

// MARK: - Análise de atividades

struct DashboardActivitiesView: View {
    @Environment(SessionStore.self) private var session
    @State private var data: DashboardActivities?
    @State private var error: Error?
    @State private var period: DashboardPeriod = .week
    @State private var people: [String] = []
    @State private var members: [MemberLookup] = []

    init() {}

    var body: some View {
        List {
            Group {
                DashboardPeopleFilter(period: $period, people: $people, members: members)
                if let error, data == nil {
                    ErrorStateView(error: error) { await load() }
                        .listRowBackground(Color.clear)
                } else if let d = data {
                    DashboardCard(title: "Atividades a concluir", description: "\(d.period.label).", empty: d.toDo.totals.total == 0, emptyText: "Nenhuma atividade a concluir no período") {
                        DashboardTypeKpis(totals: d.toDo.totals)
                        DashboardByResponsibleChart(rows: d.toDo.byResponsible)
                    }
                    DashboardCard(title: "Atividades concluídas", description: "Últimos 3 meses.", empty: d.done.totals.total == 0, emptyText: "Nenhuma atividade concluída nos últimos 3 meses") {
                        DashboardTypeKpis(totals: d.done.totals)
                        DashboardByResponsibleChart(rows: d.done.byResponsible)
                    }
                } else {
                    HStack { Spacer(); ProgressView(); Spacer() }
                        .listRowBackground(Color.clear)
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .navigationTitle("Análise de atividades")
        .navigationBarTitleDisplayMode(.inline)
        .task { members = (try? await LookupService(client: session.client).members()) ?? [] }
        .task(id: "\(period.rawValue)-\(people.joined(separator: ","))") { await load() }
        .refreshable { await load() }
        .accessibilityIdentifier("dashboards.analise")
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
