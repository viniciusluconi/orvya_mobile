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

/// Raiz da aba Início, no padrão do Astrea: saudação com o emblema do Orvya, cartões de compromissos, processos e
/// assinaturas (cinza névoa, número grande) e as atividades de hoje em lista branca com divisórias finas. Financeiro,
/// calendário, lembretes, minhas atividades, números e processos recentes ficam fora do Início no iPhone (decisão do
/// dono do produto em 28/11/2026); os mesmos dados estão nos módulos.
struct WorkspaceView: View {
    init() {}

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(AppRouter.self) private var router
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

    private var tz: TimeZone { session.activityTimeZone }
    private var todayDate: LocalDate { LocalDate(Date(), timeZone: tz) }

    var body: some View {
        List {
            greetingRow
            commitmentsSection
            mattersSection
            if session.me?.feature("odsign") == true { odsignSection }
            activitiesSection
        }
        .listStyle(.plain)
        .orvyaCanvas()
        .navigationTitle("Início")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await refresh() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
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

    private var greetingRow: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image("Symbol")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 34, height: 34)
                    .accessibilityLabel("Orvya")
                    .accessibilityIdentifier("workspace.emblema")
                Text("\(greeting), \(firstName)")
                    .font(.orvya(.title2, weight: .bold))
                    .foregroundStyle(Color.orvyaInk)
                    .accessibilityAddTraits(.isHeader)
            }
            SessionBanners()
        }
        .padding(.top, 8)
        .workspaceRow()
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
        WorkspaceSectionTitle(title: "Compromissos")
        if case let .failed(error) = summary {
            InlineRetryRow(error: error) { await loadSummary() }
                .workspaceRow()
        }
        HStack(spacing: 8) {
            metric("Hoje", s?.commitments.today, icon: "calendar", help: "Compromissos marcados para hoje",
                   AgendaPreset(range: todayDate...todayDate, title: "Hoje"))
            metric("Atrasados", s?.commitments.overdue, icon: "exclamationmark.circle", alert: true, help: "Prazos e atividades que já venceram",
                   AgendaPreset(overdue: true, title: "Atrasados"))
            metric("Próximos 7 dias", s?.commitments.next7Days, icon: "calendar.badge.clock", help: "Agenda da próxima semana",
                   AgendaPreset(range: todayDate.adding(days: 1)...todayDate.adding(days: 7), title: "Próximos 7 dias"))
        }
        .workspaceRow()
    }

    @ViewBuilder private var mattersSection: some View {
        let s = summary.value
        WorkspaceSectionTitle(title: "Processos")
        HStack(spacing: 8) {
            WorkspaceMetricCard(label: "Andamentos hoje", value: s?.matters.newMovementsToday, icon: "arrow.down.circle") {
                router.present(.module("matters"))
            }
            WorkspaceMetricCard(label: "Parados há 30 dias", value: s?.matters.withoutMovements30dActive, icon: "pause.circle") {
                router.present(.module("matters"))
            }
            WorkspaceMetricCard(label: "Parados há 60 dias", value: s?.matters.withoutMovements60dActive, icon: "pause.circle") {
                router.present(.module("matters"))
            }
        }
        .workspaceRow()
    }

    @ViewBuilder private var odsignSection: some View {
        WorkspaceSectionTitle(title: "Assinaturas eletrônicas")
        HStack(spacing: 8) {
            WorkspaceMetricCard(label: "Em curso", value: envelopes?.progress, icon: "signature") { router.present(.module("odsign")) }
            WorkspaceMetricCard(label: "Concluídos hoje", value: completed?.today, icon: "checkmark.seal") { router.present(.module("odsign")) }
            WorkspaceMetricCard(label: "Concluídos na semana", value: completed?.week, icon: "checkmark.seal") { router.present(.module("odsign")) }
        }
        .workspaceRow()
    }

    @ViewBuilder private var activitiesSection: some View {
        let open = today.filter(\.isOpen)
        let done = today.filter(\.isDone)
        let canceled = today.filter(\.isCanceled)
        WorkspaceSectionTitle(title: "Atividades de hoje")
            .accessibilityIdentifier("workspace.atividades")
        switch todayState {
        case .idle, .loading where today.isEmpty:
            ProgressView()
                .frame(maxWidth: .infinity)
                .workspaceRow()
        case let .failed(error) where today.isEmpty:
            InlineRetryRow(error: error) { await loadToday() }
                .workspaceRow()
        default:
            if today.isEmpty {
                if !anyActivity {
                    Text("Nenhuma atividade cadastrada ainda.")
                        .foregroundStyle(Color.graphite)
                        .workspaceRow()
                    AddActivityMenu(center: center)
                        .workspaceRow()
                    NavigationLink("Lixeira", value: ActivitiesRoute.trash)
                } else {
                    Text("Nenhuma atividade para hoje nem atrasada.")
                        .foregroundStyle(Color.graphite)
                        .workspaceRow()
                    NavigationLink("Agenda da semana", value: ActivitiesRoute.agenda(AgendaPreset(range: todayDate...todayDate.adding(days: 6), title: "Próximos 7 dias")))
                }
            }
            ForEach(open) { a in
                activityRow(a)
            }
            if !done.isEmpty {
                DisclosureGroup("Concluídas (\(done.count))", isExpanded: $showDone) {
                    ForEach(done) { a in activityRow(a) }
                }
            }
            if !canceled.isEmpty {
                DisclosureGroup("Canceladas (\(canceled.count))", isExpanded: $showCanceled) {
                    ForEach(canceled) { a in activityRow(a) }
                }
            }
            if todayCursor != nil {
                Button("Carregar mais") { Task { await loadToday(more: true) } }
            }
        }
    }

    // MARK: Componentes

    private func activityRow(_ a: Activity) -> some View {
        ActivityRow(activity: a, center: center)
            .activityRowActions(a, center: center)
            .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))
            .listRowSeparatorTint(Color.orvyaLine)
    }

    /// Cartão de compromisso: abre a agenda no período, empilhada no Início.
    private func metric(_ label: String, _ value: Int?, icon: String, alert: Bool = false, help: String, _ preset: AgendaPreset) -> some View {
        WorkspaceMetricCard(label: label, value: value, icon: icon, alert: alert) {
            router.push(ActivitiesRoute.agenda(preset))
        }
        .accessibilityHint(help)
        .accessibilityIdentifier("workspace.metrica")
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

/// Título de bloco do Início (como os blocos do Astrea): seminegrito, sem o fundo fixo dos cabeçalhos da lista simples.
private struct WorkspaceSectionTitle: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.orvya(.headline))
            .foregroundStyle(Color.orvyaInk)
            .padding(.top, 14)
            .accessibilityAddTraits(.isHeader)
            .workspaceRow()
    }
}

/// Cartão de número do Início: ícone e número grande em cima, rótulo embaixo, no cinza névoa de cantos de 16 pt.
private struct WorkspaceMetricCard: View {
    let label: String
    let value: Int?
    let icon: String
    var alert = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: icon)
                        .font(.orvya(.subheadline))
                        .foregroundStyle(Color.orvyaIcon)
                        .accessibilityHidden(true)
                    Spacer(minLength: 0)
                }
                Text(value.map { BR.integer($0) } ?? "—")
                    .font(.orvya(.title2, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(alert && (value ?? 0) > 0 ? Color.statusDanger : Color.orvyaInk)
                Text(label)
                    .font(.orvya(.footnote, weight: .medium))
                    .foregroundStyle(Color.graphite)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
            .background(Color.orvyaSoft, in: RoundedRectangle(cornerRadius: OrvyaRadius.card, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: OrvyaRadius.card, style: .continuous))
        }
        .buttonStyle(PressDimStyle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): \(value.map { BR.integer($0) } ?? "sem dado")")
    }
}

private extension View {
    /// Linha do Início sem separador nem fundo, com a margem das telas.
    func workspaceRow() -> some View {
        listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
    }
}
