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

/// Raiz da aba Início, no padrão do Astrea: saudação com o emblema do Orvya, os cartões de compromissos (cinza névoa,
/// número grande) e as atividades da semana em lista branca com divisórias finas. Processos e assinaturas eletrônicas saem
/// do Início (decisão do dono do produto em 29/11/2026), como já tinham saído financeiro, calendário, lembretes, minhas
/// atividades, números e processos recentes (28/11/2026); os mesmos dados estão nos módulos.
struct WorkspaceView: View {
    init() {}

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(AppRouter.self) private var router
    @State private var center = ActivityActionCenter()
    @State private var events = ActivityEvents.shared
    @State private var summary: LoadState<WorkspaceSummary> = .idle
    @State private var week: [Activity] = []
    @State private var weekCursor: String?
    @State private var weekState: LoadState<Bool> = .idle
    @State private var anyActivity = true
    @State private var showDone = false
    @State private var showCanceled = false
    @Environment(\.dynamicTypeSize) private var typeSize

    private var tz: TimeZone { session.activityTimeZone }
    private var todayDate: LocalDate { LocalDate(Date(), timeZone: tz) }

    var body: some View {
        List {
            greetingRow
            commitmentsSection
            activitiesSection
        }
        .listStyle(.plain)
        .orvyaCanvas()
        .navigationTitle("Início")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await refresh() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { Group {
                AddActivityMenu(center: center)
            }.orvyaHeaderTint() }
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
        // Nos tamanhos de acessibilidade, um cartão por linha: lado a lado, o número e o rótulo não cabem.
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        layout {
            metric("Hoje", s?.commitments.today, icon: "calendar", help: "Compromissos marcados para hoje",
                   AgendaPreset(range: todayDate...todayDate, title: "Hoje"))
            metric("Atrasados", s?.commitments.overdue, icon: "exclamationmark.circle", alert: true, help: "Prazos e atividades que já venceram",
                   AgendaPreset(overdue: true, title: "Atrasados"))
            metric("Próximos 7 dias", s?.commitments.next7Days, icon: "calendar.badge.clock", help: "Agenda da próxima semana",
                   AgendaPreset(range: todayDate.adding(days: 1)...todayDate.adding(days: 7), title: "Próximos 7 dias"))
        }
        .workspaceRow()
    }

    @ViewBuilder private var activitiesSection: some View {
        let open = week.filter(\.isOpen)
        let done = week.filter(\.isDone)
        let canceled = week.filter(\.isCanceled)
        WorkspaceSectionTitle(title: "Atividades da semana")
            .accessibilityIdentifier("workspace.atividades")
        switch weekState {
        case .idle, .loading where week.isEmpty:
            ProgressView()
                .frame(maxWidth: .infinity)
                .workspaceRow()
        case let .failed(error) where week.isEmpty:
            InlineRetryRow(error: error) { await loadWeek() }
                .workspaceRow()
        default:
            if week.isEmpty {
                if !anyActivity {
                    Text("Nenhuma atividade cadastrada ainda.")
                        .font(.orvya(.subheadline))
                        .foregroundStyle(Color.graphite)
                        .workspaceRow()
                    AddActivityMenu(center: center)
                        .font(.orvya(.body))
                        .workspaceRow()
                    NavigationLink("Lixeira", value: ActivitiesRoute.trash)
                        .font(.orvya(.body))
                } else {
                    Text("Nenhuma atividade nesta semana nem atrasada.")
                        .font(.orvya(.subheadline))
                        .foregroundStyle(Color.graphite)
                        .workspaceRow()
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
            if weekCursor != nil {
                Button("Carregar mais") { Task { await loadWeek(more: true) } }
            }
        }
    }

    // MARK: Componentes

    private func activityRow(_ a: Activity) -> some View {
        ActivityRow(activity: a, center: center, showsResponsible: false)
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
        let tasks = [Task { await loadSummary() }, Task { await loadWeek() }, Task { await loadAny() }]
        for t in tasks { await t.value }
    }

    /// Depois de criar, alterar ou excluir uma atividade: os cartões, a semana e se o escritório já tem atividades (sem
    /// isso, a primeira atividade criada para outra semana deixava o Início em "Nenhuma atividade cadastrada ainda").
    private func refreshActivities() async {
        let tasks = [Task { await loadSummary() }, Task { await loadWeek() }, Task { await loadAny() }]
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

    /// Atividades da semana (domingo a sábado, como a agenda do web, no fuso da pessoa) e as abertas atrasadas; as
    /// demais semanas ficam na Agenda.
    private func loadWeek(more: Bool = false) async {
        let start = ActivityClock.startOfWeek(todayDate)
        var q = ActivityListQuery()
        q.from = start
        q.to = start.adding(days: 6)
        q.includeOverdue = true
        q.limit = 50
        q.cursor = more ? weekCursor : nil
        if week.isEmpty { weekState = .loading }
        do {
            let page = try await ActivitiesService(client: session.client).list(q)
            if more {
                let known = Set(week.map(\.id))
                week += page.items.filter { !known.contains($0.id) }
            } else {
                week = page.items
            }
            weekCursor = page.nextCursor
            weekState = .loaded(true)
        } catch APIError.cancelled {
        } catch {
            weekState = .failed(error)
            if !week.isEmpty { toasts.error(error) }
        }
    }

    private func loadAny() async {
        var q = ActivityListQuery()
        q.limit = 1
        if let p = try? await ActivitiesService(client: session.client).list(q) { anyActivity = (p.total ?? p.items.count) > 0 }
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
