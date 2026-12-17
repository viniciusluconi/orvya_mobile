import Observation
import OrvyaKit
import SwiftUI

/// Agenda (`modules/calendar` do web): visões Lista, Dia, Semana e Mês, período entre as setas, filtros de tipo, status e
/// pessoas, cores por tipo e criação tocando num dia ou num horário. O item do menu abre a lista.
struct AgendaScreen: View {
    @Environment(SessionStore.self) private var session
    @State private var model: ActsAgendaModel?

    var body: some View {
        Group {
            if let model {
                ActsAgendaContent(model: model)
            } else {
                OLoadingView()
            }
        }
        .task {
            if model == nil { model = ActsAgendaModel(client: session.client, tz: session.me?.timeZone ?? .current) }
        }
    }
}

// MARK: - Modelo

enum ActsAgendaMode: String, CaseIterable, Hashable {
    case list, day, week, month

    var title: String {
        switch self {
        case .list: "Lista"
        case .day: "Dia"
        case .week: "Semana"
        case .month: "Mês"
        }
    }
}

/// Filtros aplicados (o padrão do web: todos os tipos, "A concluir", todas as pessoas e as três atribuições).
struct ActsAgendaFilters: Equatable {
    static let allRoles = ["RESPONSIBLE", "PARTICIPANT", "CREATOR"]
    static let statusOptions: [(String, String)] = [("OPEN", "A concluir"), ("DONE", "Concluídas"), ("CANCELED", "Canceladas"), ("ALL", "Todas")]

    var types: Set<ActivityType> = Set(ActivityType.scheduled)
    var status = "OPEN"
    var people: [String] = []
    var roles: Set<String> = Set(ActsAgendaFilters.allRoles)

    static func statusLabel(_ value: String) -> String {
        statusOptions.first { $0.0 == value }?.1 ?? value
    }

    static func roleLabel(_ role: String) -> String {
        switch role {
        case "RESPONSIBLE": "Responsáveis"
        case "PARTICIPANT": "Envolvidos"
        default: "Quem criou"
        }
    }
}

struct ActsAgendaLoadKey: Hashable {
    let query: ActivityListQuery
    let version: Int
}

struct ActsAgendaCreateRequest: Identifiable {
    let id = UUID()
    let date: Date
}

@MainActor
@Observable
final class ActsAgendaModel {
    var mode: ActsAgendaMode = .list
    /// Dia em foco (o selecionado no dia e no mês).
    var anchor: LocalDate
    var filters = ActsAgendaFilters()
    private(set) var items: [Activity] = []
    private(set) var byDay: [LocalDate: [Activity]] = [:]
    private(set) var loading = false
    private(set) var loadedOnce = false
    private(set) var error: Error?
    /// Total quando o servidor cortou a resposta em 3.000 itens.
    private(set) var truncatedTotal: Int?
    private(set) var holidays: [LocalDate: [ActivityHoliday]] = [:]
    @ObservationIgnored private var holidayYears: Set<Int> = []
    @ObservationIgnored private var generation = 0

    let service: ActivitiesService
    let tz: TimeZone

    init(client: APIClient, tz: TimeZone) {
        service = ActivitiesService(client: client)
        self.tz = tz
        anchor = ActsClock.today(tz)
    }

    var today: LocalDate { ActsClock.today(tz) }

    var rangeFrom: LocalDate {
        switch mode {
        case .list: return ActsClock.startOfMonth(anchor)
        case .day, .week: return ActsClock.startOfWeek(anchor)
        case .month: return ActsClock.startOfWeek(ActsClock.startOfMonth(anchor))
        }
    }

    var rangeTo: LocalDate {
        switch mode {
        case .list: return ActsClock.endOfMonth(anchor)
        case .day, .week: return ActsClock.startOfWeek(anchor).adding(days: 6)
        case .month: return ActsClock.startOfWeek(ActsClock.endOfMonth(anchor)).adding(days: 6)
        }
    }

    var weekDays: [LocalDate] {
        let start = ActsClock.startOfWeek(anchor)
        return (0..<7).map { start.adding(days: $0) }
    }

    var query: ActivityListQuery {
        var q = ActivityListQuery()
        q.from = rangeFrom
        q.to = rangeTo
        q.status = filters.status == "ALL" ? nil : filters.status
        if filters.types.count < ActivityType.scheduled.count {
            q.types = ActivityType.scheduled.filter { filters.types.contains($0) }
        }
        if !filters.people.isEmpty {
            q.people = filters.people
            if filters.roles.count < ActsAgendaFilters.allRoles.count {
                q.roles = ActsAgendaFilters.allRoles.filter { filters.roles.contains($0) }
            }
        }
        return q
    }

    var title: String {
        switch mode {
        case .list, .month:
            return BR.monthYear(anchor)
        case .week:
            let from = rangeFrom
            let to = rangeTo
            return String(format: "%02d/%02d – %02d/%02d/%04d", from.day, from.month, to.day, to.month, to.year)
        case .day:
            return ActsText.dayHeader(anchor, tz)
        }
    }

    func dayItems(_ day: LocalDate) -> [Activity] { byDay[day] ?? [] }

    func holidayNames(_ day: LocalDate) -> String? {
        let names = (holidays[day] ?? []).map(\.name)
        return names.isEmpty ? nil : names.joined(separator: ", ")
    }

    func move(_ dir: Int) {
        switch mode {
        case .list, .month:
            let next = ActsClock.addingMonths(anchor, dir)
            let t = today
            anchor = next.year == t.year && next.month == t.month ? t : ActsClock.startOfMonth(next)
        case .week:
            anchor = anchor.adding(days: 7 * dir)
        case .day:
            anchor = anchor.adding(days: dir)
        }
    }

    func goToday() { anchor = today }

    func load() async {
        generation += 1
        let gen = generation
        let q = query
        loading = true
        defer { if gen == generation { loading = false } }
        do {
            let page = try await service.calendar(q)
            guard gen == generation else { return }
            var map: [LocalDate: [Activity]] = [:]
            for a in page.items {
                if let d = a.scheduleDay(timeZone: tz) { map[d, default: []].append(a) }
            }
            items = page.items
            byDay = map
            truncatedTotal = page.truncated == true ? page.total : nil
            error = nil
            loadedOnce = true
        } catch APIError.cancelled {
            return
        } catch is CancellationError {
            return
        } catch {
            guard gen == generation else { return }
            self.error = error
            loadedOnce = true
        }
        await loadHolidays(from: q.from ?? anchor, to: q.to ?? anchor)
    }

    private func loadHolidays(from: LocalDate, to: LocalDate) async {
        for year in Set([from.year, to.year]) where !holidayYears.contains(year) {
            guard let list = try? await service.holidays(year: year) else { continue }
            holidayYears.insert(year)
            for h in list { holidays[h.date, default: []].append(h) }
        }
    }
}

// MARK: - Tela

private struct ActsAgendaContent: View {
    @Bindable var model: ActsAgendaModel
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var center = ActsActionCenter()
    @State private var previewer = FilePreviewer()
    @State private var createRequest: ActsAgendaCreateRequest?
    @State private var showFilters = false
    @State private var showIcal = false
    @State private var directory = ActsDirectory.shared

    private var canCreate: Bool { ActsPerms.canCreate(session) }

    var body: some View {
        VStack(spacing: 0) {
            ActsAgendaControls(model: model)
            ActsAgendaFilterChips(model: model, directory: directory, meId: session.me?.user.id) { showFilters = true }
            if let total = model.truncatedTotal {
                OBanner("Exibindo \(model.items.count) de \(total) atividades. Reduza o período ou aplique filtros para consultar as demais.",
                        tone: .warning)
                    .padding(.horizontal, OSpace.page)
                    .padding(.bottom, OSpace.sm)
            }
            content
        }
        .oScreenBackground()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { menu }
        }
        .sheet(isPresented: $showFilters) {
            ActsAgendaFiltersSheet(initial: model.filters) { model.filters = $0 }
        }
        .sheet(isPresented: $showIcal) { ActsIcalSheet() }
        .sheet(item: $createRequest) { request in
            ActivityFormScreen(activityId: nil, type: .task, context: ActivityFormContext(date: request.date))
        }
        .actsActions(center)
        .filePreview(previewer)
        .actsDestinations()
        .task { await directory.ensure(session) }
        .task(id: ActsAgendaLoadKey(query: model.query, version: ChangeFeed.shared.version(for: .activities))) {
            await model.load()
        }
    }

    @ViewBuilder private var content: some View {
        if !model.loadedOnce {
            ActsSkeletonCard()
        } else if let error = model.error, model.items.isEmpty {
            OErrorState(error: error) { await model.load() }
        } else {
            switch model.mode {
            case .list:
                ActsAgendaListView(model: model, center: center, canCreate: canCreate, onCreate: { create($0) })
            case .day:
                ActsAgendaDayView(model: model, canCreate: canCreate, onCreate: { create($0) })
            case .week:
                ActsAgendaWeekView(model: model, canCreate: canCreate, onCreate: { create($0) })
            case .month:
                ActsAgendaMonthView(model: model, center: center, canCreate: canCreate, onCreate: { create($0) })
            }
        }
    }

    private var menu: some View {
        Menu {
            Button { showFilters = true } label: { Label("Filtros", icon: .filter) }
            Menu {
                ForEach(ActivityType.scheduled, id: \.self) { t in
                    Button {
                        var f = model.filters
                        if f.types.contains(t) { f.types.remove(t) } else { f.types.insert(t) }
                        if f.types.isEmpty { f.types = Set(ActivityType.scheduled) }
                        model.filters = f
                    } label: {
                        if model.filters.types.contains(t) { Label(t.plural, icon: .check) } else { Text(t.plural) }
                    }
                }
            } label: { Label("Exibir", icon: .eye) }
            Divider()
            Button { showIcal = true } label: { Label("Assinar no calendário", icon: .calendarPlus) }
            Button { export(pdf: false) } label: { Label("Exportar planilha", icon: .fileExcel) }
            Button { export(pdf: true) } label: { Label("Imprimir", icon: .print) }
        } label: {
            IconView(.ellipsisV, size: 20).foregroundStyle(Color.oText).frame(width: 32, height: 32).contentShape(Rectangle())
        }
        .accessibilityLabel("Opções da agenda")
        .accessibilityIdentifier("agenda.menu")
    }

    private func create(_ date: Date) {
        guard canCreate else { return }
        createRequest = ActsAgendaCreateRequest(date: date)
    }

    private func export(pdf: Bool) {
        let q = model.query
        let svc = model.service
        Task {
            await previewer.open({
                if pdf { return try await svc.printPDF(q) }
                return try await svc.exportSpreadsheet(q)
            }, toasts: toasts)
        }
    }
}

// MARK: - Controles

private struct ActsAgendaControls: View {
    @Bindable var model: ActsAgendaModel

    private var modeTabs: [(ActsAgendaMode, String)] {
        ActsAgendaMode.allCases.map { mode -> (ActsAgendaMode, String) in (mode, mode.title) }
    }

    var body: some View {
        VStack(spacing: 0) {
            OTabs(selection: $model.mode, tabs: modeTabs)
                .accessibilityIdentifier("agenda.mode")
            HStack(spacing: OSpace.xs) {
                Text(model.title)
                    .font(.oTitle3)
                    .foregroundStyle(Color.oText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                OButton("Hoje", variant: .secondary, size: .small) { model.goToday() }
                    .accessibilityIdentifier("agenda.today")
                OIconButton(.angleLeft, label: "Período anterior", size: 20) { model.move(-1) }
                    .accessibilityIdentifier("agenda.prev")
                OIconButton(.angleRight, label: "Próximo período", size: 20) { model.move(1) }
                    .accessibilityIdentifier("agenda.next")
            }
            .padding(.horizontal, OSpace.page)
            .padding(.top, OSpace.sm)
        }
    }
}

/// Fichas de filtro (Filtros, Pessoas, Exibir, Status), brancas com contorno e a seta "˅", como os `FilterChips` do
/// web; as ativas ficam no azul claro.
private struct ActsAgendaFilterChips: View {
    @Bindable var model: ActsAgendaModel
    let directory: ActsDirectory
    let meId: String?
    let onOpenFilters: () -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: OSpace.sm) {
                OChip(title: "Filtros", icon: .filter) { onOpenFilters() }
                    .accessibilityIdentifier("agenda.filters")
                peopleChip
                typesChip
                statusChip
            }
            .padding(.horizontal, OSpace.page)
            .padding(.vertical, OSpace.sm)
        }
    }

    private var peopleChip: some View {
        let people = model.filters.people
        return Menu {
            Button {
                var next = model.filters
                next.people = []
                next.roles = Set(ActsAgendaFilters.allRoles)
                model.filters = next
            } label: {
                if people.isEmpty { Label("Todas as pessoas", icon: .check) } else { Text("Todas as pessoas") }
            }
            if let meId {
                Button {
                    var next = model.filters
                    next.people = [meId]
                    model.filters = next
                } label: {
                    if people == [meId] { Label("Minhas atribuições", icon: .check) } else { Text("Minhas atribuições") }
                }
            }
            Divider()
            Button { onOpenFilters() } label: { Label("Escolher pessoas", icon: .users) }
        } label: {
            ActsChipLabel(title: people.isEmpty ? "Pessoas" : "Pessoas: \(peopleLabel(people))", isSelected: !people.isEmpty)
        }
        .accessibilityLabel("Pessoas")
    }

    private var typesChip: some View {
        let types = model.filters.types
        let partial = types.count < ActivityType.scheduled.count
        return Menu {
            ForEach(ActivityType.scheduled, id: \.self) { t in
                Button {
                    var next = model.filters
                    if next.types.contains(t) { next.types.remove(t) } else { next.types.insert(t) }
                    if next.types.isEmpty { next.types = Set(ActivityType.scheduled) }
                    model.filters = next
                } label: {
                    if types.contains(t) { Label(t.plural, icon: .check) } else { Text(t.plural) }
                }
            }
            if partial {
                Divider()
                Button {
                    var next = model.filters
                    next.types = Set(ActivityType.scheduled)
                    model.filters = next
                } label: { Label("Exibir todos", icon: .undo) }
            }
        } label: {
            let shown = ActivityType.scheduled.filter { types.contains($0) }.map(\.plural).joined(separator: ", ")
            ActsChipLabel(title: partial ? "Exibir: \(shown)" : "Exibir", isSelected: partial)
        }
        .accessibilityLabel("Exibir")
    }

    private var statusChip: some View {
        let status = model.filters.status
        return Menu {
            ForEach(Array(ActsAgendaFilters.statusOptions.enumerated()), id: \.offset) { _, option in
                Button {
                    var next = model.filters
                    next.status = option.0
                    model.filters = next
                } label: {
                    if status == option.0 { Label(option.1, icon: .check) } else { Text(option.1) }
                }
            }
        } label: {
            ActsChipLabel(title: status == "ALL" ? "Status" : "Status: \(ActsAgendaFilters.statusLabel(status))", isSelected: status != "ALL")
        }
        .accessibilityLabel("Status")
    }

    private func peopleLabel(_ ids: [String]) -> String {
        if ids.count == 1, ids.first == meId { return "minhas atribuições" }
        return ids.map { $0 == meId ? "eu" : directory.name($0) }.joined(separator: ", ")
    }
}

// MARK: - Lista

private struct ActsAgendaListView: View {
    let model: ActsAgendaModel
    let center: ActsActionCenter
    let canCreate: Bool
    let onCreate: (Date) -> Void

    var body: some View {
        let days = model.byDay.keys.filter { $0 >= model.rangeFrom && $0 <= model.rangeTo }.sorted()
        if days.isEmpty {
            ScrollView {
                OEmptyState(icon: .calendar, title: "Nenhuma atividade neste período",
                            message: "Altere o período ou os filtros para ver outras atividades.",
                            actionTitle: canCreate ? "Adicionar atividade" : nil,
                            action: canCreate ? { onCreate(ActsClock.instant(model.anchor, hour: 0, minute: 0, model.tz)) } : nil)
                    .padding(.top, OSpace.xxxl)
            }
            .refreshable { await model.load() }
        } else {
            ScrollViewReader { proxy in
                List {
                    ForEach(days, id: \.self) { day in
                        Section {
                            ForEach(model.dayItems(day)) { a in
                                ActsRow(activity: a, center: center, showsDate: false)
                                    .actsRowActions(a, center: center)
                                    .listRowInsets(EdgeInsets(top: 0, leading: OSpace.md, bottom: 0, trailing: OSpace.lg))
                                    .listRowBackground(Color.oSurface)
                                    .listRowSeparatorTint(Color.oBorderSubtle)
                            }
                        } header: {
                            ActsAgendaDayHeader(day: day, tz: model.tz, holiday: model.holidayNames(day),
                                            count: model.dayItems(day).count, canCreate: canCreate) {
                                onCreate(ActsClock.instant(day, hour: 0, minute: 0, model.tz))
                            }
                            .id("day-\(day.iso)")
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .listSectionSpacing(OSpace.md)
                .scrollContentBackground(.hidden)
                .background(Color.oCanvas)
                .refreshable { await model.load() }
                .accessibilityIdentifier("agenda.list")
                .onAppear { scrollToToday(proxy, days: days) }
            }
        }
    }

    private func scrollToToday(_ proxy: ScrollViewProxy, days: [LocalDate]) {
        let today = model.today
        guard let target = days.first(where: { $0 >= today }), target != days.first else { return }
        Task { @MainActor in proxy.scrollTo("day-\(target.iso)", anchor: .top) }
    }
}

/// Cabeçalho do dia na lista: "Hoje · qua., 17 de dez.", o feriado e o "+" para criar no dia.
struct ActsAgendaDayHeader: View {
    let day: LocalDate
    let tz: TimeZone
    let holiday: String?
    var count = 0
    let canCreate: Bool
    let onAdd: () -> Void

    var body: some View {
        let isToday = day == ActsClock.today(tz)
        HStack(spacing: OSpace.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text(ActsText.dayHeader(day, tz))
                    .font(.oSubheadlineMedium)
                    .foregroundStyle(isToday ? Color.oPrimaryText : Color.oText)
                if let holiday {
                    Text(holiday).font(.oCaption).foregroundStyle(Color.oDanger).lineLimit(1)
                }
            }
            Spacer(minLength: OSpace.sm)
            if count > 0 {
                Text(ActsText.plural(count)).font(.oCaption).foregroundStyle(Color.oTextMuted)
            }
            if canCreate {
                Button(action: onAdd) {
                    IconView(.plus, size: 20).foregroundStyle(Color.oPrimary).frame(width: 32, height: 32).contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Adicionar atividade em \(BR.date(day))")
            }
        }
        .padding(.vertical, OSpace.xxs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .textCase(nil)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Filtros

private struct ActsAgendaFiltersSheet: View {
    let onApply: (ActsAgendaFilters) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var draft: ActsAgendaFilters
    @State private var directory = ActsDirectory.shared

    init(initial: ActsAgendaFilters, onApply: @escaping (ActsAgendaFilters) -> Void) {
        self.onApply = onApply
        _draft = State(initialValue: initial)
    }

    var body: some View {
        let meId = session.me?.user.id
        OFormSheet("Filtros da agenda", confirmTitle: "Aplicar", onConfirm: { apply() }) {
            OFormSection("Exibir") {
                ForEach(ActivityType.scheduled, id: \.self) { t in
                    OCheckbox(title: t.plural, isOn: typeBinding(t))
                }
            }
            OFormSection("Status") {
                OSelectField(nil, selection: $draft.status, options: ActsAgendaFilters.statusOptions)
            }
            OFormSection("Atribuição") {
                ForEach(ActsAgendaFilters.allRoles, id: \.self) { role in
                    OCheckbox(title: ActsAgendaFilters.roleLabel(role), isOn: roleBinding(role))
                }
                Text("Vale quando há pessoas escolhidas abaixo.").font(.oFootnote).foregroundStyle(Color.oTextMuted)
            }
            OFormSection("Pessoas") {
                OCheckbox(title: "Todas as pessoas", isOn: Binding(
                    get: { draft.people.isEmpty },
                    set: { on in draft.people = on ? [] : (meId.map { [$0] } ?? []) }))
                ForEach(directory.activeMembers) { m in
                    OCheckbox(title: m.userId == meId ? "\(m.name) (eu)" : m.name, isOn: personBinding(m.userId))
                }
            }
            OButton("Restaurar padrão", icon: .undo, variant: .ghost, size: .small) { draft = ActsAgendaFilters() }
        }
        .task { await directory.ensure(session) }
    }

    private func apply() {
        var next = draft
        if next.types.isEmpty { next.types = Set(ActivityType.scheduled) }
        if next.roles.isEmpty { next.roles = Set(ActsAgendaFilters.allRoles) }
        onApply(next)
        dismiss()
    }

    private func typeBinding(_ t: ActivityType) -> Binding<Bool> {
        Binding(get: { draft.types.contains(t) }, set: { on in
            if on { draft.types.insert(t) } else { draft.types.remove(t) }
        })
    }

    private func roleBinding(_ role: String) -> Binding<Bool> {
        Binding(get: { draft.roles.contains(role) }, set: { on in
            if on { draft.roles.insert(role) } else { draft.roles.remove(role) }
        })
    }

    private func personBinding(_ id: String) -> Binding<Bool> {
        Binding(get: { draft.people.contains(id) }, set: { on in
            if on { if !draft.people.contains(id) { draft.people.append(id) } } else { draft.people.removeAll { $0 == id } }
        })
    }
}
