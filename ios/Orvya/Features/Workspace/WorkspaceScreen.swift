import OrvyaKit
import SwiftUI

/// Início (`/app/workspace` do web, WorkspacePage + WorkspaceOverview): saudação, resumo dos compromissos, dos processos
/// e das assinaturas, o card Financeiro/Cobranças, o mini calendário do mês, as atividades de hoje e os widgets da área
/// de trabalho (atividades por período, lembretes, processos recentes e estatísticas).
struct WorkspaceScreen: View {
    @Environment(SessionStore.self) private var session
    @State private var model: WorkspaceHomeModel?

    var body: some View {
        Group {
            if let model {
                WorkspaceHomeContent(model: model)
            } else {
                OLoadingView()
            }
        }
        .oScreenBackground(.oCanvas)
        .task {
            if model == nil {
                model = WorkspaceHomeModel(client: session.client, timeZone: session.me?.timeZone ?? .current)
            }
        }
    }
}

// MARK: - Modelo

/// Dados do Início. Os carregadores que dependem de filtros (mês do calendário, período, escopo) são recriados quando o
/// filtro muda, com os valores capturados na hora.
@MainActor
@Observable
final class WorkspaceHomeModel {
    let service: WorkspaceService
    let activitiesService: ActivitiesService
    let timeZone: TimeZone
    let today: LocalDate

    let summary: Loader<WorkspaceSummary>
    let statistics: Loader<WorkspaceStatistics>
    let reminders: Loader<WorkspaceReminders>
    let matters: Loader<[WorkspaceMatter]>
    let envelopeCounts: Loader<WorkspaceEnvelopeCounts>
    let envelopeTotals: Loader<WorkspaceEnvelopeTotals>
    private(set) var calendar: Loader<WorkspaceCalendar>
    private(set) var myActivities: Loader<WorkspaceMyActivities>
    private(set) var todayActivities: Loader<Page<Activity>>

    /// Primeiro dia do mês aberto no mini calendário.
    private(set) var visibleMonth: LocalDate
    private(set) var period: WorkspacePeriod = .week
    private(set) var allPeople = false
    private(set) var todayMineOnly = false
    private(set) var loadedOnce = false

    init(client: APIClient, timeZone: TimeZone) {
        let service = WorkspaceService(client: client)
        let activities = ActivitiesService(client: client)
        let today = LocalDate(Date(), timeZone: timeZone)
        let firstDay = LocalDate(year: today.year, month: today.month, day: 1)
        self.service = service
        self.activitiesService = activities
        self.timeZone = timeZone
        self.today = today
        visibleMonth = firstDay
        summary = Loader { try await service.summary() }
        statistics = Loader { try await service.statistics() }
        reminders = Loader { try await service.reminders() }
        matters = Loader { try await service.matters() }
        envelopeCounts = Loader { try await service.envelopeCounts() }
        envelopeTotals = Loader { try await service.completedEnvelopes(today: today, timeZone: timeZone) }
        calendar = WorkspaceHomeModel.makeCalendar(service: service, month: firstDay)
        myActivities = WorkspaceHomeModel.makeMyActivities(service: service, period: .week, allPeople: false)
        todayActivities = WorkspaceHomeModel.makeToday(service: activities, today: today, mineOnly: false)
    }

    private static func makeCalendar(service: WorkspaceService, month: LocalDate) -> Loader<WorkspaceCalendar> {
        let year = month.year
        let number = month.month
        return Loader { try await service.calendar(year: year, month: number) }
    }

    private static func makeMyActivities(service: WorkspaceService, period: WorkspacePeriod, allPeople: Bool) -> Loader<WorkspaceMyActivities> {
        Loader { try await service.myActivities(period: period, allPeople: allPeople) }
    }

    /// Atividades do dia e as abertas atrasadas, como a lista do Início do web.
    private static func makeToday(service: ActivitiesService, today: LocalDate, mineOnly: Bool) -> Loader<Page<Activity>> {
        var query = ActivityListQuery()
        query.from = today
        query.to = today
        query.includeOverdue = true
        query.mine = mineOnly ? true : nil
        query.limit = 50
        let q = query
        return Loader { try await service.list(q) }
    }

    /// Carrega (ou atualiza) tudo em paralelo.
    func loadAll(odsign: Bool) async {
        loadedOnce = true
        let summary = summary
        let statistics = statistics
        let reminders = reminders
        let matters = matters
        let calendar = calendar
        let myActivities = myActivities
        let todayActivities = todayActivities
        let counts = envelopeCounts
        let totals = envelopeTotals
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await summary.load() }
            group.addTask { await statistics.load() }
            group.addTask { await reminders.load() }
            group.addTask { await matters.load() }
            group.addTask { await calendar.load() }
            group.addTask { await myActivities.load() }
            group.addTask { await todayActivities.load() }
            if odsign {
                group.addTask { await counts.load() }
                group.addTask { await totals.load() }
            }
        }
    }

    /// Depois de mudar uma atividade em outra tela.
    func reloadActivities() async {
        await summary.load()
        await todayActivities.load()
        await calendar.load()
        await myActivities.load()
        await reminders.load()
    }

    func reloadMatters() async {
        await summary.load()
        await matters.load()
    }

    func showMonth(offset: Int) async {
        var year = visibleMonth.year
        var month = visibleMonth.month + offset
        while month > 12 { month -= 12; year += 1 }
        while month < 1 { month += 12; year -= 1 }
        visibleMonth = LocalDate(year: year, month: month, day: 1)
        calendar = WorkspaceHomeModel.makeCalendar(service: service, month: visibleMonth)
        await calendar.load()
    }

    func setPeriod(_ value: WorkspacePeriod) async {
        guard value != period else { return }
        period = value
        myActivities = WorkspaceHomeModel.makeMyActivities(service: service, period: value, allPeople: allPeople)
        await myActivities.load()
    }

    func setAllPeople(_ value: Bool) async {
        guard value != allPeople else { return }
        allPeople = value
        myActivities = WorkspaceHomeModel.makeMyActivities(service: service, period: period, allPeople: value)
        await myActivities.load()
    }

    func setTodayMineOnly(_ value: Bool) async {
        guard value != todayMineOnly else { return }
        todayMineOnly = value
        todayActivities = WorkspaceHomeModel.makeToday(service: activitiesService, today: today, mineOnly: value)
        await todayActivities.load()
    }
}

// MARK: - Conteúdo

private struct WorkspaceHomeContent: View {
    let model: WorkspaceHomeModel
    @Environment(SessionStore.self) private var session
    @Environment(AppRouter.self) private var router

    private var odsign: Bool { session.me?.flag("odsign") == true }
    private var financial: Bool { session.member?.can(.financialAccess) == true }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: OSpace.xl) {
                WorkspaceGreeting(timeZone: model.timeZone)
                WorkspaceSummaryGrid(model: model, odsign: odsign)
                if financial {
                    WorkspaceFinanceCard()
                }
                WorkspaceCalendarCard(model: model)
                WorkspaceTodayActivitiesCard(model: model)
                WorkspaceMyActivitiesCard(model: model)
                WorkspaceRemindersCard(model: model)
                WorkspaceMattersCard(model: model)
                WorkspaceStatisticsCard(model: model)
            }
            .padding(.horizontal, OSpace.page)
            .padding(.vertical, OSpace.lg)
            .oReadableWidth(920)
        }
        .refreshable { await model.loadAll(odsign: odsign) }
        .task {
            if !model.loadedOnce { await model.loadAll(odsign: odsign) }
        }
        .onChange(of: ChangeFeed.shared.version(for: .activities)) { _, _ in
            Task { await model.reloadActivities() }
        }
        .onChange(of: ChangeFeed.shared.version(for: .matters)) { _, _ in
            Task { await model.reloadMatters() }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { router.present(.search) } label: { Label("Pesquisar no escritório", icon: .search) }
                    Button { router.select(.agenda) } label: { Label("Mostrar agenda completa", icon: .calendarAlt) }
                    Button { router.select(.activities) } label: { Label("Todas as atividades", icon: .checkSquare) }
                } label: {
                    IconView(.ellipsisV, size: 20).foregroundStyle(Color.oText)
                }
                .accessibilityLabel("Mais opções do Início")
                .accessibilityIdentifier("workspace.more")
            }
        }
        .accessibilityIdentifier("workspace.screen")
    }
}

// MARK: - Saudação

/// "Boa tarde, Maria" (dia até 12h, tarde até 18h, noite no restante) e a data de hoje.
private struct WorkspaceGreeting: View {
    let timeZone: TimeZone
    @Environment(SessionStore.self) private var session

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(greeting), \(firstName)")
                .font(.oTitle)
                .foregroundStyle(Color.oText)
                .accessibilityAddTraits(.isHeader)
            Text(todayText)
                .font(.oSubheadline)
                .foregroundStyle(Color.oTextMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("workspace.greeting")
    }

    private var firstName: String {
        let name = session.me?.user.displayName ?? ""
        return name.split(separator: " ").first.map(String.init) ?? name
    }

    private var greeting: String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let hour = calendar.component(.hour, from: Date())
        if hour >= 5 && hour < 12 { return "Bom dia" }
        if hour >= 12 && hour < 18 { return "Boa tarde" }
        return "Boa noite"
    }

    private var todayText: String {
        let f = DateFormatter()
        f.locale = BR.locale
        f.timeZone = timeZone
        f.dateFormat = "EEEE, d 'de' MMMM 'de' yyyy"
        return f.string(from: Date()).capitalizedFirst
    }
}

// MARK: - Resumo (Compromissos, Processos, Assinatura digital)

private struct WorkspaceSummaryGrid: View {
    let model: WorkspaceHomeModel
    let odsign: Bool

    var body: some View {
        Group {
            if case let .failed(error) = model.summary.state {
                WorkspaceInlineError(error: error) { await model.summary.load() }
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: OSpace.md, alignment: .top)],
                          alignment: .leading, spacing: OSpace.md) {
                    WorkspaceSummaryBlock(title: "Compromissos", icon: .calendarAlt, isLoading: summaryLoading, metrics: commitments)
                    WorkspaceSummaryBlock(title: "Processos", icon: .folder, isLoading: summaryLoading, metrics: matters)
                    if odsign {
                        WorkspaceSummaryBlock(title: "Assinatura digital", icon: .odsign, isLoading: envelopesLoading, metrics: envelopes)
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("workspace.summary")
    }

    private var summaryLoading: Bool { model.summary.value == nil }
    private var envelopesLoading: Bool { model.envelopeCounts.value == nil && model.envelopeTotals.value == nil }

    private var commitments: [WorkspaceMetricItem] {
        let s = model.summary.value
        return [
            WorkspaceMetricItem(id: "today", label: "Hoje", value: s?.commitments.today, target: .agenda),
            WorkspaceMetricItem(id: "overdue", label: "Atrasados", value: s?.commitments.overdue, alert: true, target: .activities),
            WorkspaceMetricItem(id: "next7", label: "Próximos 7 dias", value: s?.commitments.next7Days, target: .agenda),
        ]
    }

    private var matters: [WorkspaceMetricItem] {
        let s = model.summary.value
        return [
            WorkspaceMetricItem(id: "movements", label: "Andamentos hoje", value: s?.matters.newMovementsToday, target: .matters),
            WorkspaceMetricItem(id: "stale30", label: "Parados há 30 dias", value: s?.matters.withoutMovements30dActive, target: .matters),
            WorkspaceMetricItem(id: "stale60", label: "Parados há 60 dias", value: s?.matters.withoutMovements60dActive, target: .matters),
        ]
    }

    private var envelopes: [WorkspaceMetricItem] {
        [
            WorkspaceMetricItem(id: "progress", label: "Em curso", value: model.envelopeCounts.value?.progress, target: .signatures),
            WorkspaceMetricItem(id: "doneToday", label: "Concluídos hoje", value: model.envelopeTotals.value?.today, target: .signatures),
            WorkspaceMetricItem(id: "doneWeek", label: "Concluídos na semana", value: model.envelopeTotals.value?.week, target: .signatures),
        ]
    }
}

struct WorkspaceMetricItem: Identifiable {
    let id: String
    let label: String
    let value: Int?
    var alert = false
    var target: AppSection?
}

/// Card do resumo do web (SummaryBlock): ícone e título em cinza e as métricas, rótulo à esquerda e número à direita.
private struct WorkspaceSummaryBlock: View {
    let title: String
    let icon: OIcon
    let isLoading: Bool
    let metrics: [WorkspaceMetricItem]

    var body: some View {
        VStack(alignment: .leading, spacing: OSpace.xs) {
            HStack(spacing: 6) {
                IconView(icon, size: 14).foregroundStyle(Color.oTextMuted)
                Text(title).font(.oSubheadline).foregroundStyle(Color.oTextMuted).lineLimit(1)
            }
            .accessibilityAddTraits(.isHeader)
            .padding(.bottom, OSpace.xs)
            ForEach(metrics) { metric in
                WorkspaceMetricRow(metric: metric, isLoading: isLoading)
            }
        }
        .oCard(padding: OSpace.lg)
    }
}

private struct WorkspaceMetricRow: View {
    let metric: WorkspaceMetricItem
    let isLoading: Bool
    @Environment(AppRouter.self) private var router

    var body: some View {
        Button {
            if let target = metric.target { router.select(target) }
        } label: {
            HStack(spacing: OSpace.md) {
                Text(metric.label)
                    .font(.oCallout)
                    .foregroundStyle(Color.oText)
                    .lineLimit(1)
                Spacer(minLength: OSpace.sm)
                valueView
                if metric.target != nil { OChevron() }
            }
            .frame(minHeight: 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(metric.target == nil || isLoading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(metric.label): \(metric.value.map { BR.integer($0) } ?? "carregando")")
        .accessibilityIdentifier("workspace.metric.\(metric.id)")
    }

    @ViewBuilder private var valueView: some View {
        if isLoading {
            RoundedRectangle(cornerRadius: 4).fill(Color.oSubtle).frame(width: 24, height: 14)
        } else {
            Text(metric.value.map { BR.integer($0) } ?? "—")
                .font(.oCalloutMedium)
                .monospacedDigit()
                .foregroundStyle(valueColor)
        }
    }

    private var valueColor: Color {
        if metric.alert, (metric.value ?? 0) > 0 { return .oDanger }
        return .oText
    }
}

// MARK: - Peças comuns do Início

/// Estado de um carregador dentro de um card: linhas cinzas, erro com "Tentar novamente" ou o conteúdo.
struct WorkspaceLoadable<Value, Content: View>: View {
    let loader: Loader<Value>
    let placeholderRows: Int
    let content: (Value) -> Content

    init(_ loader: Loader<Value>, placeholderRows: Int = 3, @ViewBuilder content: @escaping (Value) -> Content) {
        self.loader = loader
        self.placeholderRows = placeholderRows
        self.content = content
    }

    var body: some View {
        switch loader.state {
        case .idle, .loading:
            WorkspacePlaceholder(rows: placeholderRows)
        case let .failed(error):
            WorkspaceInlineError(error: error) { await loader.load() }
        case let .loaded(value):
            content(value)
        }
    }
}

/// Linhas cinzas no lugar do conteúdo de um card.
struct WorkspacePlaceholder: View {
    var rows = 3

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(0..<max(1, rows), id: \.self) { index in
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color.oSubtle)
                    .frame(height: 12)
                    .frame(maxWidth: index % 2 == 0 ? .infinity : 180, alignment: .leading)
            }
        }
        .padding(.vertical, OSpace.xs)
        .accessibilityElement()
        .accessibilityLabel("Carregando")
    }
}

/// Erro dentro de um card, com "Tentar novamente".
struct WorkspaceInlineError: View {
    let error: Error
    let retry: () async -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            OBanner(message, title: "Não foi possível carregar", tone: .danger)
            OButton("Tentar novamente", icon: .syncAlt, variant: .ghost, size: .small) {
                Task { await retry() }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var message: String {
        (error as? APIError)?.userMessage ?? APIError.genericMessage
    }
}
