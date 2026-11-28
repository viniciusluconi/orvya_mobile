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

/// Raiz da aba Início: saudação, compromissos, processos, assinaturas e as atividades de hoje, com o emblema do
/// Orvya no cabeçalho. Financeiro, calendário, lembretes, minhas atividades, números e processos recentes ficam
/// fora do Início no iPhone (decisão do dono do produto em 28/11/2026); os mesmos dados estão nos módulos.
struct WorkspaceView: View {
    init() {}

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var center = ActivityActionCenter()
    @State private var events = ActivityEvents.shared
    @State private var summary: LoadState<WorkspaceSummary> = .idle
    @State private var today: [Activity] = []
    @State private var todayCursor: String?
    @State private var todayState: LoadState<Bool> = .idle
    @State private var anyActivity = true
    @State private var showDone = false
    @State private var showCanceled = false
    @State private var envelopes: WorkspaceEnvelopeCounts?
    @State private var completed: WorkspaceEnvelopeTotals?
    @Environment(AppRouter.self) private var router

    private var tz: TimeZone { session.activityTimeZone }
    private var todayDate: LocalDate { LocalDate(Date(), timeZone: tz) }

    var body: some View {
        List {
            greetingSection
            commitmentsSection
            mattersSection
            if session.me?.feature("odsign") == true { odsignSection }
            activitiesSection
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Início")
        .refreshable { await refresh() }
        .toolbar {
            ToolbarItemGroup(placement: .topBarLeading) {
                Image("Symbol")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 28, height: 28)
                    .accessibilityLabel("Orvya")
                    .accessibilityIdentifier("workspace.emblema")
                NavigationLink(value: AppRoute.module("search")) {
                    Label("Pesquisar", systemImage: "magnifyingglass")
                }
                .accessibilityIdentifier("workspace.pesquisa")
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                NavigationLink(value: AppRoute.module("alerts")) {
                    AlertsBellIcon(unread: AlertsBadge.shared.unread)
                }
                .accessibilityLabel(AlertsBadge.shared.unread > 0 ? "Avisos, \(AlertsBadge.shared.unread) não lidos" : "Avisos")
                .accessibilityIdentifier("workspace.avisos")
                AddActivityMenu(center: center)
            }
        }
        .activitiesDestinations()
        .activityActions(center)
        .task { await refresh() }
        .onChange(of: events.revision) { Task { await refreshActivities() } }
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
                        Button("Ver a agenda da semana") { router.push(ActivitiesRoute.agenda(AgendaPreset(range: todayDate...todayDate.adding(days: 6), title: "Próximos 7 dias"))) }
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
        // Em paralelo, cada card com o próprio estado.
        let tasks = [Task { await loadSummary() }, Task { await loadToday() }, Task { await loadWidgets() }, Task { await loadAny() }]
        for t in tasks { await t.value }
    }

    private func refreshActivities() async {
        let tasks = [Task { await loadSummary() }, Task { await loadToday() }]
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
    }
}

/// Sino dos avisos no cabeçalho do Início, com o contador de não lidos (até 99+).
struct AlertsBellIcon: View {
    let unread: Int

    var body: some View {
        Image(systemName: "bell")
            .overlay(alignment: .topTrailing) {
                if unread > 0 {
                    Text(unread > 99 ? "99+" : "\(unread)")
                        .font(.caption2.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 4)
                        .frame(minWidth: 16, minHeight: 16)
                        .background(Color.statusDanger, in: Capsule())
                        .offset(x: 9, y: -7)
                        .accessibilityHidden(true)
                }
            }
    }
}
