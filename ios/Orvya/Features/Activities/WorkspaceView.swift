import OrvyaKit
import SwiftUI

/// Período pedido à agenda a partir dos cards da Área de trabalho.
struct AgendaPreset: Hashable, Identifiable {
    var mode: AgendaMode = .list
    var date: LocalDate?
    var range: ClosedRange<LocalDate>?
    var overdue = false
    var title: String?
    var id: String { "\(mode.rawValue)-\(date?.iso ?? "")-\(range.map { "\($0.lowerBound.iso)-\($0.upperBound.iso)" } ?? "")-\(overdue)" }
}

/// Raiz da aba Início: a Área de trabalho do web (saudação, compromissos, processos, assinaturas, financeiro,
/// mini calendário e as atividades de hoje), mais os widgets ligados em `widgetsConfig`.
struct WorkspaceView: View {
    init() {}

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var center = ActivityActionCenter()
    @State private var events = ActivityEvents.shared
    @State private var summary: LoadState<WorkspaceSummary> = .idle
    @State private var calendar: WorkspaceCalendar?
    @State private var month = LocalDate.today
    @State private var today: [Activity] = []
    @State private var todayCursor: String?
    @State private var todayState: LoadState<Bool> = .idle
    @State private var anyActivity = true
    @State private var showDone = false
    @State private var showCanceled = false
    @State private var envelopes: WorkspaceEnvelopeCounts?
    @State private var completed: WorkspaceEnvelopeTotals?
    @State private var reminders: WorkspaceReminders?
    @State private var stats: WorkspaceStatistics?
    @State private var mine: WorkspaceMyActivities?
    @State private var minePeriod: WorkspacePeriod = .week
    @State private var recentMatters: [WorkspaceMatter] = []
    @Environment(AppRouter.self) private var router

    private var tz: TimeZone { session.activityTimeZone }
    private var todayDate: LocalDate { LocalDate(Date(), timeZone: tz) }
    private var widgets: [String: Bool] { session.me?.preferences?.widgetsConfig ?? [:] }
    private func widget(_ key: String) -> Bool { widgets[key] != false }

    var body: some View {
        List {
            greetingSection
            commitmentsSection
            mattersSection
            if session.me?.feature("odsign") == true { odsignSection }
            if session.member?.can(.financialAccess) == true { WorkspaceFinancialSection() }
            calendarSection
            activitiesSection
            if widget("showRemindersWidget") { remindersSection }
            if widget("showActivitiesWidget") { myActivitiesSection }
            if widget("showNumbersWidget") { numbersSection }
            if widget("showLawsuitsWidget"), !recentMatters.isEmpty { recentMattersSection }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Início")
        .refreshable { await refresh() }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NavigationLink(value: ActivitiesRoute.lists) { Label("Listas e lixeira", systemImage: "tray.full") }
                    .accessibilityIdentifier("workspace.listas")
            }
            ToolbarItem(placement: .topBarTrailing) {
                AddActivityMenu(center: center)
            }
        }
        .activitiesDestinations()
        .activityActions(center)
        .task { await refresh() }
        .onChange(of: events.revision) { Task { await refreshActivities() } }
        .task(id: month) { await loadCalendar() }
        .task(id: minePeriod) { if widget("showActivitiesWidget") { mine = try? await WorkspaceService(client: session.client).myActivities(period: minePeriod) } }
        .accessibilityIdentifier("workspace.inicio")
    }

    // MARK: Seções

    private var greetingSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Text("\(greeting), \(firstName)").font(.title2.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                SessionBanners()
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4))
        }
    }

    private var greeting: String {
        let hour = ActivityClock.hourMinute(Date(), tz).hour
        return hour >= 5 && hour < 12 ? "Bom dia" : hour >= 12 && hour < 18 ? "Boa tarde" : "Boa noite"
    }

    private var firstName: String {
        let u = session.me?.user
        return (u?.nickname?.nilIfBlank ?? u?.name ?? "").split(separator: " ").first.map(String.init) ?? ""
    }

    @ViewBuilder private var commitmentsSection: some View {
        let s = summary.value
        Section {
            if case let .failed(error) = summary {
                retryRow(error) { await loadSummary() }
            }
            metric("Hoje", s?.commitments.today, help: "Compromissos marcados para hoje") {
                router.push(ActivitiesRoute.agenda(AgendaPreset(range: todayDate...todayDate, title: "Hoje")))
            }
            metric("Atrasados", s?.commitments.overdue, alert: true, help: "Prazos e atividades que já venceram") {
                router.push(ActivitiesRoute.agenda(AgendaPreset(overdue: true, title: "Atrasados")))
            }
            metric("Próximos 7 dias", s?.commitments.next7Days, help: "Agenda da próxima semana") {
                router.push(ActivitiesRoute.agenda(AgendaPreset(range: todayDate.adding(days: 1)...todayDate.adding(days: 7), title: "Próximos 7 dias")))
            }
        } header: {
            Label("Compromissos", systemImage: "calendar")
        }
    }

    @ViewBuilder private var mattersSection: some View {
        let s = summary.value
        Section {
            matterMetric("Andamentos hoje", s?.matters.newMovementsToday)
            matterMetric("Parados há 30 dias", s?.matters.withoutMovements30dActive)
            matterMetric("Parados há 60 dias", s?.matters.withoutMovements60dActive)
        } header: {
            Label("Processos", systemImage: "briefcase")
        }
    }

    private func matterMetric(_ label: String, _ value: Int?) -> some View {
        NavigationLink(value: AppRoute.module("matters")) {
            LabeledContent(label) { countText(value) }
        }
    }

    @ViewBuilder private var odsignSection: some View {
        Section {
            NavigationLink(value: AppRoute.module("odsign")) { LabeledContent("Em curso") { countText(envelopes?.progress) } }
            NavigationLink(value: AppRoute.module("odsign")) { LabeledContent("Concluídos hoje") { countText(completed?.today) } }
            NavigationLink(value: AppRoute.module("odsign")) { LabeledContent("Concluídos na semana") { countText(completed?.week) } }
        } header: {
            Label("Assinaturas eletrônicas", systemImage: "signature")
        }
    }

    private var calendarSection: some View {
        Section {
            HStack {
                Button { month = ActivityClock.addingMonths(month, -1) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 32) }
                    .accessibilityLabel("Mês anterior")
                Spacer()
                Text(BR.monthYear(month)).font(.headline)
                Spacer()
                Button { month = ActivityClock.addingMonths(month, 1) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 32) }
                    .accessibilityLabel("Próximo mês")
            }
            .buttonStyle(.borderless)
            AgendaMonthGrid(month: month, selected: nil, today: todayDate, count: { calendar?.count(on: $0) ?? 0 }) { day in
                router.push(ActivitiesRoute.agenda(AgendaPreset(mode: .week, date: day)))
            }
            Button("Mostrar agenda completa") { router.push(ActivitiesRoute.agenda(AgendaPreset(mode: .month, date: todayDate))) }
        } header: {
            Text("Calendário")
        }
    }

    @ViewBuilder private var activitiesSection: some View {
        let open = today.filter(\.isOpen)
        let done = today.filter(\.isDone)
        let canceled = today.filter(\.isCanceled)
        Section {
            switch todayState {
            case .idle, .loading where today.isEmpty:
                HStack { Spacer(); ProgressView(); Spacer() }
            case let .failed(error) where today.isEmpty:
                retryRow(error) { await loadToday() }
            default:
                if today.isEmpty {
                    if !anyActivity {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Comece adicionando suas atividades").font(.headline)
                            AddActivityMenu(center: center)
                            Button("Ver lixeira") { router.push(ActivitiesRoute.trash) }.buttonStyle(.borderless)
                        }
                    } else {
                        Text("Nenhuma atividade para hoje nem atrasada.").foregroundStyle(.secondary)
                        Button("Ver a agenda da semana") { router.push(ActivitiesRoute.agenda(AgendaPreset(mode: .week, date: todayDate))) }
                    }
                }
                ForEach(open) { a in
                    ActivityRow(activity: a, center: center).activityRowActions(a, center: center)
                }
                if !done.isEmpty {
                    DisclosureGroup("Concluídas (\(done.count))", isExpanded: $showDone) {
                        ForEach(done) { a in ActivityRow(activity: a, center: center).activityRowActions(a, center: center) }
                    }
                }
                if !canceled.isEmpty {
                    DisclosureGroup("Canceladas (\(canceled.count))", isExpanded: $showCanceled) {
                        ForEach(canceled) { a in ActivityRow(activity: a, center: center).activityRowActions(a, center: center) }
                    }
                }
                if todayCursor != nil {
                    Button("Carregar mais") { Task { await loadToday(more: true) } }
                }
            }
        } header: {
            Text("Atividades de hoje")
        }
        .accessibilityIdentifier("workspace.atividades")
    }

    @ViewBuilder private var remindersSection: some View {
        if let r = reminders, !(r.today.isEmpty && r.tomorrow.isEmpty && r.future.isEmpty) {
            Section {
                reminderGroup("Hoje", r.today)
                reminderGroup("Amanhã", r.tomorrow)
                reminderGroup("Próximos", r.future)
            } header: {
                Label("Lembretes", systemImage: "bell.badge")
            }
        }
    }

    @ViewBuilder private func reminderGroup(_ title: String, _ items: [WorkspaceReminders.Item]) -> some View {
        if !items.isEmpty {
            ForEach(items) { item in
                NavigationLink(value: AppRoute.activity(id: item.id)) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title)
                        Text([title, reminderTime(item), item.matter?.title].compactMap { $0 }.joined(separator: " · "))
                            .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
        }
    }

    private func reminderTime(_ item: WorkspaceReminders.Item) -> String? {
        if item.type == .event || item.type == .hearing, item.allDay != true, let s = item.startAt { return BR.time(s, timeZone: tz) }
        return item.dueDate.map { BR.date($0) }
    }

    @ViewBuilder private var myActivitiesSection: some View {
        if let m = mine {
            Section {
                Picker("Período", selection: $minePeriod) {
                    ForEach(WorkspacePeriod.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                LabeledContent("Concluídas") { countText(m.concluded) }
                LabeledContent("Em aberto") { countText(m.open) }
                LabeledContent("Atrasadas") { countText(m.overdue, alert: true) }
                ForEach(m.byType, id: \.type) { t in
                    LabeledContent(t.type.plural) {
                        Text("\(t.open) em aberto · \(t.concluded) concluídas").font(.footnote).foregroundStyle(.secondary)
                    }
                }
            } header: {
                Label("Minhas atividades", systemImage: "person.crop.circle.badge.checkmark")
            }
        }
    }

    @ViewBuilder private var numbersSection: some View {
        if let s = stats {
            Section {
                LabeledContent("Atendimentos ativos") { countText(s.activeConsultations) }
                LabeledContent("Documentos (30 dias)") { countText(s.documents30d) }
                LabeledContent("Andamentos (30 dias)") { countText(s.movements30d) }
                if let h = s.honorariesToBill { LabeledContent("Honorários a faturar", value: BR.money(h)) }
                if let e = s.expensesToBill { LabeledContent("Despesas a faturar", value: BR.money(e)) }
            } header: {
                Label("Números do escritório", systemImage: "number")
            }
        }
    }

    private var recentMattersSection: some View {
        Section {
            ForEach(recentMatters) { m in
                NavigationLink(value: AppRoute.matter(id: m.id)) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            if m.isImportant == true { Image(systemName: "star.fill").font(.caption).foregroundStyle(Color.statusWarning).accessibilityLabel("Importante") }
                            Text(m.title).lineLimit(2)
                        }
                        if let cnj = m.cnjNumber { Text(BR.cnj(cnj)).font(.footnote).foregroundStyle(.secondary) }
                    }
                }
            }
        } header: {
            Label("Processos recentes", systemImage: "briefcase")
        }
    }

    // MARK: Componentes

    private func metric(_ label: String, _ value: Int?, alert: Bool = false, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            LabeledContent(label) {
                HStack(spacing: 6) {
                    countText(value, alert: alert)
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                }
            }
        }
        .foregroundStyle(.primary)
        .accessibilityHint(help)
        .accessibilityIdentifier("workspace.metrica")
    }

    @ViewBuilder private func countText(_ value: Int?, alert: Bool = false) -> some View {
        if let value {
            Text(BR.integer(value)).monospacedDigit().foregroundStyle(alert && value > 0 ? Color.statusDanger : .primary)
        } else {
            Text("—").foregroundStyle(.secondary)
        }
    }

    private func retryRow(_ error: Error, retry: @escaping () async -> Void) -> some View {
        HStack {
            Label((error as? APIError)?.userMessage ?? APIError.genericMessage, systemImage: "exclamationmark.triangle")
                .font(.footnote).foregroundStyle(Color.statusDanger)
            Spacer()
            Button("Tentar novamente") { Task { await retry() } }.buttonStyle(.borderless).font(.footnote)
        }
    }

    // MARK: Dados

    private func refresh() async {
        month = ActivityClock.startOfMonth(todayDate)
        // Em paralelo, cada card com o próprio estado.
        let tasks = [Task { await loadSummary() }, Task { await loadToday() }, Task { await loadCalendar() },
                     Task { await loadWidgets() }, Task { await loadAny() }]
        for t in tasks { await t.value }
    }

    private func refreshActivities() async {
        let tasks = [Task { await loadSummary() }, Task { await loadToday() }, Task { await loadCalendar() }]
        for t in tasks { await t.value }
    }

    private func loadSummary() async {
        do {
            summary = .loaded(try await WorkspaceService(client: session.client).summary())
        } catch APIError.cancelled {
        } catch {
            if summary.value == nil { summary = .failed(error) }
        }
    }

    private func loadCalendar() async {
        calendar = try? await WorkspaceService(client: session.client).calendar(year: month.year, month: month.month)
    }

    /// Atividades do dia (no fuso da pessoa) e as abertas atrasadas; os outros dias ficam na Agenda.
    private func loadToday(more: Bool = false) async {
        var q = ActivityListQuery()
        q.from = todayDate
        q.to = todayDate
        q.includeOverdue = true
        q.limit = 50
        q.cursor = more ? todayCursor : nil
        if today.isEmpty { todayState = .loading }
        do {
            let page = try await ActivitiesService(client: session.client).list(q)
            if more {
                let known = Set(today.map(\.id))
                today += page.items.filter { !known.contains($0.id) }
            } else {
                today = page.items
            }
            todayCursor = page.nextCursor
            todayState = .loaded(true)
        } catch APIError.cancelled {
        } catch {
            todayState = .failed(error)
            if !today.isEmpty { toasts.error(error) }
        }
    }

    private func loadAny() async {
        var q = ActivityListQuery()
        q.limit = 1
        if let p = try? await ActivitiesService(client: session.client).list(q) { anyActivity = (p.total ?? p.items.count) > 0 }
    }

    private func loadWidgets() async {
        let ws = WorkspaceService(client: session.client)
        if session.me?.feature("odsign") == true {
            envelopes = try? await ws.envelopeCounts()
            completed = try? await ws.completedEnvelopes(today: todayDate, timeZone: tz)
        }
        if widget("showRemindersWidget") { reminders = try? await ws.reminders() }
        if widget("showNumbersWidget") { stats = try? await ws.statistics() }
        if widget("showActivitiesWidget") { mine = try? await ws.myActivities(period: minePeriod) }
        if widget("showLawsuitsWidget") { recentMatters = (try? await ws.matters()) ?? [] }
    }
}

// MARK: - Financeiro

/// Card Financeiro da Área de trabalho: visão Financeiro (saldo e totais do mês) ou Cobranças (situação por período),
/// valores ocultos até a pessoa pedir; as escolhas ficam no aparelho, por usuário e escritório.
struct WorkspaceFinancialSection: View {
    enum Mode: String, CaseIterable { case financial = "FINANCIAL", charges = "CHARGES" }
    enum Period: String, CaseIterable { case day = "DAY", week = "WEEK", month = "MONTH" }

    @Environment(SessionStore.self) private var session
    @State private var view: Mode = .financial
    @State private var period: Period = .week
    @State private var showValues = false
    @State private var accounts: [WorkspaceFinancialAccount]?
    @State private var totals: WorkspaceEntriesTotals?
    @State private var groups: [String: (count: Int, value: Decimal, net: Decimal)] = [:]
    @State private var failed: Error?
    @State private var loading = false
    @State private var restored = false

    private var scope: String { "orvya.workspace.financial:\(session.me?.user.id ?? ""):\(session.me?.tenant?.id ?? "")" }

    var body: some View {
        let credentialed = (accounts ?? []).filter { $0.isActive && $0.chargeEnabled == true }
        Section {
            Picker("Visão do card", selection: $view) {
                Text("Financeiro").tag(Mode.financial)
                Text("Cobranças").tag(Mode.charges)
            }
            .pickerStyle(.segmented)
            HStack {
                Toggle(isOn: $showValues) { Label("Mostrar valores", systemImage: showValues ? "eye" : "eye.slash") }
            }
            if view == .charges {
                Picker("Período", selection: $period) {
                    Text("Dia").tag(Period.day)
                    Text("Semana").tag(Period.week)
                    Text("Mês").tag(Period.month)
                }
                .pickerStyle(.segmented)
            }
            if let failed {
                HStack {
                    Text("Não foi possível carregar \(view == .charges ? "as cobranças" : "o financeiro"). \((failed as? APIError)?.userMessage ?? "")")
                        .font(.footnote).foregroundStyle(Color.statusDanger)
                    Spacer()
                    Button("Tentar novamente") { Task { await load() } }.buttonStyle(.borderless).font(.footnote)
                }
            } else if view == .charges, accounts != nil, credentialed.isEmpty {
                BannerView(text: "Credencie uma conta para emitir cobranças. Conecte uma conta financeira ao Asaas ou à Efí Bank\(session.member?.can(.adminAccess) == true ? " em Financeiro › Configurações." : ". Peça a um administrador do escritório.")",
                           tone: .info, systemImage: "info.circle")
            } else if view == .financial {
                let active = (accounts ?? []).filter(\.isActive)
                let balance = active.reduce(Decimal(0)) { $0 + Self.decimal($1.balance) }
                let forecast = active.reduce(Decimal(0)) { $0 + Self.decimal($1.forecastBalance) }
                NavigationLink(value: AppRoute.module("financial")) {
                    kpi("Saldo", value: balance, hint: showValues && forecast != balance ? "\(BR.money(forecast)) previsto" : (active.count == 1 ? "1 conta" : "\(active.count) contas"),
                        tone: balance < 0 ? .danger : .success)
                }
                NavigationLink(value: AppRoute.module("financial")) {
                    kpi("Realizado", value: Self.decimal(totals?.settledBalance), hint: Self.entries(totals?.settledCount ?? 0),
                        tone: Self.decimal(totals?.settledBalance) < 0 ? .danger : .success)
                }
                NavigationLink(value: AppRoute.module("financial")) {
                    kpi("A receber", value: Self.decimal(totals?.inPending), hint: Self.entries(totals?.inPendingCount ?? 0), tone: .warning)
                }
                NavigationLink(value: AppRoute.module("financial")) {
                    kpi("A pagar", value: Self.decimal(totals?.outPending), hint: Self.entries(totals?.outPendingCount ?? 0), tone: .warning)
                }
            } else {
                ForEach(WorkspaceChargeSummary.order, id: \.self) { g in
                    let data = groups[g] ?? (0, 0, 0)
                    NavigationLink(value: AppRoute.module("charges")) {
                        kpi(WorkspaceChargeSummary.label(g), value: data.value,
                            hint: showValues && data.net != data.value ? "\(BR.money(data.net)) líquido" : (data.count == 1 ? "1 cobrança" : "\(data.count) cobranças"),
                            tone: g == "OVERDUE" ? .danger : g == "PENDING" ? .warning : .success)
                    }
                }
            }
        } header: {
            Label(view == .charges ? "Cobranças" : "Financeiro", systemImage: "banknote")
        }
        .task {
            if !restored {
                restored = true
                let d = UserDefaults.standard
                view = Mode(rawValue: d.string(forKey: scope + ":view") ?? "") ?? .financial
                period = Period(rawValue: d.string(forKey: scope + ":period") ?? "") ?? .week
                showValues = d.string(forKey: scope + ":visibility") == "visible"
            }
        }
        .task(id: "\(view.rawValue)-\(period.rawValue)-\(restored)") { if restored { await load() } }
        .onChange(of: view) { UserDefaults.standard.set(view.rawValue, forKey: scope + ":view") }
        .onChange(of: period) { UserDefaults.standard.set(period.rawValue, forKey: scope + ":period") }
        .onChange(of: showValues) { UserDefaults.standard.set(showValues ? "visible" : "hidden", forKey: scope + ":visibility") }
    }

    private func kpi(_ label: String, value: Decimal, hint: String, tone: StatusTone) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                Text(hint).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(showValues ? BR.money(value) : "R$ ••••••")
                .monospacedDigit()
                .foregroundStyle(showValues ? tone.color : .secondary)
                .accessibilityLabel(showValues ? BR.money(value) : "valor oculto")
        }
    }

    static func decimal(_ s: String?) -> Decimal { Decimal(string: s ?? "0", locale: Locale(identifier: "en_US_POSIX")) ?? 0 }
    static func entries(_ n: Int) -> String { n == 1 ? "1 lançamento" : "\(n) lançamentos" }

    /// Financeiro: sempre o mês corrente; Cobranças: o período escolhido (semana de domingo a sábado).
    private func range(_ p: Period) -> (LocalDate, LocalDate) {
        let today = LocalDate(Date(), timeZone: session.activityTimeZone)
        switch p {
        case .day: return (today, today)
        case .week:
            let start = ActivityClock.startOfWeek(today)
            return (start, start.adding(days: 6))
        case .month: return (ActivityClock.startOfMonth(today), ActivityClock.endOfMonth(today))
        }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        let ws = WorkspaceService(client: session.client)
        do {
            let list = try await ws.financialAccounts()
            accounts = list
            if view == .financial {
                let (from, to) = range(.month)
                totals = try await ws.entriesTotals(from: from, to: to)
            } else {
                let (from, to) = range(period)
                var sum: [String: (count: Int, value: Decimal, net: Decimal)] = [:]
                for account in list where account.isActive && account.chargeEnabled == true {
                    let s = try await ws.chargeSummary(accountId: account.id, from: from, to: to)
                    for (g, data) in s.groups {
                        let prev = sum[g] ?? (0, 0, 0)
                        sum[g] = (prev.count + data.count, prev.value + Self.decimal(data.value), prev.net + Self.decimal(data.netValue ?? data.value))
                    }
                }
                groups = sum
            }
            failed = nil
        } catch APIError.cancelled {
        } catch {
            failed = error
        }
    }
}
