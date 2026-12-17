import Observation
import OrvyaKit
import SwiftUI

/// Atividades: a lista de tarefas, eventos, prazos e audiências com as abas Pendentes, Hoje, Atrasadas, Próximas e
/// Concluídas, busca, filtros de tipo, responsável e prioridade, ações rápidas no deslizar, seleção em lote, lixeira e
/// comentários recentes.
struct ActivitiesScreen: View {
    @Environment(SessionStore.self) private var session
    @State private var model: ActsListModel?

    var body: some View {
        Group {
            if let model {
                ActsListContent(model: model)
            } else {
                OLoadingView()
            }
        }
        .task {
            if model == nil {
                model = ActsListModel(client: session.client, tz: session.me?.timeZone ?? .current, meId: session.me?.user.id)
            }
        }
    }
}

// MARK: - Modelo

enum ActsListTab: String, CaseIterable, Hashable {
    case pending, today, overdue, upcoming, done, all

    var title: String {
        switch self {
        case .pending: "Pendentes"
        case .today: "Hoje"
        case .overdue: "Atrasadas"
        case .upcoming: "Próximas"
        case .done: "Concluídas"
        case .all: "Todas"
        }
    }

    var emptyTitle: String {
        switch self {
        case .pending: "Nenhuma atividade pendente"
        case .today: "Nada para hoje"
        case .overdue: "Nenhuma atividade atrasada"
        case .upcoming: "Nenhuma atividade próxima"
        case .done: "Nenhuma atividade concluída"
        case .all: "Nenhuma atividade"
        }
    }
}

enum ActsSort: String, CaseIterable, Hashable {
    case dateAsc = "dueDate:asc"
    case dateDesc = "dueDate:desc"
    case priority = "priority:desc"
    case title = "title:asc"
    case created = "createdAt:desc"

    var title: String {
        switch self {
        case .dateAsc: "Data (mais próximas)"
        case .dateDesc: "Data (mais distantes)"
        case .priority: "Prioridade"
        case .title: "Título"
        case .created: "Criadas recentemente"
        }
    }
}

/// Filtros da lista (além da aba e da busca).
struct ActsListFilters: Equatable {
    var types: Set<ActivityType> = []
    var responsible: ActsResponsible?
    var priority: Int?

    var count: Int {
        (types.isEmpty ? 0 : 1) + (responsible == nil ? 0 : 1) + (priority == nil ? 0 : 1)
    }
}

struct ActsListKey: Hashable {
    let tab: ActsListTab
    let search: String
    let types: [String]
    let responsible: ActsResponsible?
    let priority: Int?
    let sort: ActsSort
}

@MainActor
@Observable
final class ActsListModel {
    var tab: ActsListTab = .pending
    var search = ""
    var filters = ActsListFilters()
    var sort: ActsSort = .dateAsc
    private(set) var loader: PagedLoader<Activity>
    private(set) var counts: [ActsListTab: Int] = [:]
    @ObservationIgnored private var appliedKey: ActsListKey

    let service: ActivitiesService
    let tz: TimeZone
    let meId: String?

    init(client: APIClient, tz: TimeZone, meId: String?) {
        let service = ActivitiesService(client: client)
        self.service = service
        self.tz = tz
        self.meId = meId
        let initialQuery = ActsListModel.makeQuery(tab: .pending, search: "", filters: ActsListFilters(), sort: .dateAsc, tz: tz)
        loader = ActsListModel.makeLoader(service: service, query: initialQuery)
        appliedKey = ActsListKey(tab: .pending, search: "", types: [], responsible: nil, priority: nil, sort: .dateAsc)
    }

    var key: ActsListKey {
        ActsListKey(tab: tab, search: search.trimmingCharacters(in: .whitespacesAndNewlines),
                    types: filters.types.map(\.rawValue).sorted(), responsible: filters.responsible,
                    priority: filters.priority, sort: sort)
    }

    var currentQuery: ActivityListQuery {
        Self.makeQuery(tab: tab, search: search, filters: filters, sort: sort, tz: tz)
    }

    /// Aplica a aba, a busca e os filtros atuais (a busca espera a digitação parar).
    func applyIfNeeded() async {
        let next = key
        guard next != appliedKey else { return }
        if next.search != appliedKey.search {
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
        }
        appliedKey = next
        loader = Self.makeLoader(service: service, query: currentQuery)
        await loader.reload()
        await loadCounts()
    }

    func refresh() async {
        await loader.reload()
        await loadCounts()
    }

    /// Totais de Hoje e Atrasadas nas abas, com os mesmos filtros.
    func loadCounts() async {
        var result: [ActsListTab: Int] = [:]
        for t in [ActsListTab.today, .overdue] {
            var q = Self.makeQuery(tab: t, search: search, filters: filters, sort: sort, tz: tz)
            q.limit = 1
            if let page = try? await service.list(q) { result[t] = page.total ?? page.items.count }
        }
        counts = result
    }

    static func makeLoader(service: ActivitiesService, query: ActivityListQuery) -> PagedLoader<Activity> {
        PagedLoader { cursor in
            var q = query
            q.cursor = cursor
            q.limit = 30
            return try await service.list(q)
        }
    }

    static func makeQuery(tab: ActsListTab, search: String, filters: ActsListFilters, sort: ActsSort, tz: TimeZone) -> ActivityListQuery {
        var q = ActivityListQuery()
        let today = ActsClock.today(tz)
        switch tab {
        case .pending:
            q.status = ActivityStatus.open
        case .today:
            q.status = ActivityStatus.open
            q.from = today
            q.to = today
        case .overdue:
            q.status = "OVERDUE"
        case .upcoming:
            q.status = ActivityStatus.open
            q.from = today.adding(days: 1)
        case .done:
            q.status = ActivityStatus.done
        case .all:
            q.status = "ALL"
        }
        q.types = filters.types.isEmpty ? [] : ActivityType.scheduled.filter { filters.types.contains($0) }
        switch filters.responsible {
        case let .user(id): q.responsibleIds = [id]
        case let .team(id): q.responsibleTeamIds = [id]
        case nil: break
        }
        q.priority = filters.priority
        q.q = search.nilIfBlank
        q.sort = tab == .done && sort == .dateAsc ? ActsSort.dateDesc.rawValue : sort.rawValue
        return q
    }
}

// MARK: - Tela

private struct ActsListContent: View {
    @Bindable var model: ActsListModel
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(AppRouter.self) private var router
    @State private var center = ActsActionCenter()
    @State private var bulk = ActsBulkCenter()
    @State private var previewer = FilePreviewer()
    @State private var selecting = false
    @State private var selected: Set<String> = []
    @State private var showFilters = false
    @State private var directory = ActsDirectory.shared

    var body: some View {
        VStack(spacing: 0) {
            OTabs(selection: $model.tab, tabs: tabItems)
                .accessibilityIdentifier("activities.tabs")
            OSearchField(text: $model.search, placeholder: "Pesquisar atividades", identifier: "activities.search")
                .padding(.horizontal, OSpace.page)
                .padding(.top, OSpace.md)
            filterChips
            list
        }
        .oScreenBackground()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { menu }
        }
        .safeAreaInset(edge: .bottom) {
            if selecting { selectionBar }
        }
        .sheet(isPresented: $showFilters) {
            ActsListFiltersSheet(initial: model.filters) { model.filters = $0 }
        }
        .actsActions(center)
        .actsBulk(bulk, total: selectedRows.count) { failed in finishBulk(failed) }
        .filePreview(previewer)
        .actsDestinations()
        .task { await directory.ensure(session) }
        .task { if model.counts.isEmpty { await model.loadCounts() } }
        .task(id: model.key) { await model.applyIfNeeded() }
        .onChange(of: ChangeFeed.shared.version(for: .activities)) { _, _ in
            Task { await model.refresh() }
        }
    }

    private var tabItems: [(value: ActsListTab, title: String, count: Int?)] {
        var items: [(value: ActsListTab, title: String, count: Int?)] = []
        for t in ActsListTab.allCases {
            items.append((value: t, title: t.title, count: model.counts[t]))
        }
        return items
    }

    private var list: some View {
        OPagedList(model.loader, emptyIcon: .checkSquare, emptyTitle: model.tab.emptyTitle,
                   emptyMessage: model.search.isEmpty ? nil : "Nenhuma atividade com “\(model.search)”.") { a in
            if selecting {
                ActsSelectableRow(activity: a, isSelected: selected.contains(a.id)) { toggle(a.id) }
            } else {
                ActsRow(activity: a, center: center)
                    .actsRowActions(a, center: center)
            }
        }
        .accessibilityIdentifier("activities.list")
    }

    /// Fichas de filtro como no web: "Filtros" abre a folha completa; Tipo, Responsável e Prioridade abrem as opções.
    private var filterChips: some View {
        let f = model.filters
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: OSpace.sm) {
                OChip(title: f.count > 0 ? "Filtros (\(f.count))" : "Filtros", icon: .filter, isSelected: f.count > 0) {
                    showFilters = true
                }
                .accessibilityLabel(f.count > 0 ? "Filtros, \(f.count) ativos" : "Filtros")
                .accessibilityIdentifier("activities.filters")
                typeChip
                responsibleChip
                priorityChip
                if f.count > 0 {
                    OChip(title: "Limpar", icon: .funnelX) { model.filters = ActsListFilters() }
                        .accessibilityLabel("Limpar filtros")
                }
            }
            .padding(.horizontal, OSpace.page)
            .padding(.vertical, OSpace.sm)
        }
    }

    private var typeChip: some View {
        let types = model.filters.types
        let chosen = ActivityType.scheduled.filter { types.contains($0) }
        return Menu {
            Button { model.filters.types = [] } label: {
                if types.isEmpty { Label("Todos os tipos", icon: .check) } else { Text("Todos os tipos") }
            }
            Divider()
            ForEach(ActivityType.scheduled, id: \.self) { t in
                Button {
                    if types.contains(t) { model.filters.types.remove(t) } else { model.filters.types.insert(t) }
                } label: {
                    if types.contains(t) { Label(t.plural, icon: .check) } else { Text(t.plural) }
                }
            }
        } label: {
            ActsChipLabel(title: chosen.isEmpty ? "Tipo" : chosen.map(\.plural).joined(separator: ", "), isSelected: !chosen.isEmpty)
        }
        .accessibilityLabel("Tipo")
    }

    private var responsibleChip: some View {
        let current = model.filters.responsible
        let me = session.me?.user.id
        return Menu {
            Button { model.filters.responsible = nil } label: {
                if current == nil { Label("Todos", icon: .check) } else { Text("Todos") }
            }
            if let me {
                Button { model.filters.responsible = .user(me) } label: {
                    if current == .user(me) { Label("Eu", icon: .check) } else { Text("Eu") }
                }
            }
            Divider()
            ForEach(directory.activeMembers.filter { $0.userId != me }) { m in
                Button { model.filters.responsible = .user(m.userId) } label: {
                    if current == .user(m.userId) { Label(m.name, icon: .check) } else { Text(m.name) }
                }
            }
            if !directory.assignableTeams.isEmpty {
                Divider()
                ForEach(directory.assignableTeams) { t in
                    Button { model.filters.responsible = .team(t.id) } label: {
                        if current == .team(t.id) { Label("Equipe: \(t.name)", icon: .check) } else { Text("Equipe: \(t.name)") }
                    }
                }
            }
        } label: {
            ActsChipLabel(title: current.map { "Responsável: \(responsibleTitle($0))" } ?? "Responsável", isSelected: current != nil)
        }
        .accessibilityLabel("Responsável")
    }

    private var priorityChip: some View {
        let current = model.filters.priority
        return Menu {
            Button { model.filters.priority = nil } label: {
                if current == nil { Label("Todas", icon: .check) } else { Text("Todas") }
            }
            Divider()
            ForEach(ActivityPriority.levels, id: \.self) { level in
                Button { model.filters.priority = level } label: {
                    if current == level { Label(ActivityPriority.label(level), icon: .check) } else { Text(ActivityPriority.label(level)) }
                }
            }
        } label: {
            ActsChipLabel(title: current.map { "Prioridade: \(ActivityPriority.label($0))" } ?? "Prioridade", isSelected: current != nil)
        }
        .accessibilityLabel("Prioridade")
    }

    private func responsibleTitle(_ r: ActsResponsible) -> String {
        if case let .user(id) = r, id == session.me?.user.id { return "eu" }
        return directory.label(r)
    }

    private var menu: some View {
        Menu {
            if !ActsPerms.readOnly(session) {
                Button {
                    selecting = true
                    selected = []
                } label: { Label("Selecionar", icon: .checkSquare) }
            }
            Button { showFilters = true } label: { Label("Filtros", icon: .filter) }
            Menu {
                ForEach(ActsSort.allCases, id: \.self) { s in
                    Button {
                        model.sort = s
                    } label: {
                        if model.sort == s { Label(s.title, icon: .check) } else { Text(s.title) }
                    }
                }
            } label: { Label("Ordenar", icon: .sortAlt) }
            Divider()
            Button { router.path.append(ActsRoute.comments) } label: { Label("Comentários recentes", icon: .comments) }
            Button { router.path.append(ActsRoute.trash) } label: { Label("Lixeira", icon: .trashAlt) }
            Divider()
            Button { export(pdf: false) } label: { Label("Exportar planilha", icon: .fileExcel) }
            Button { export(pdf: true) } label: { Label("Imprimir", icon: .print) }
        } label: {
            IconView(.ellipsisV, size: 20).foregroundStyle(Color.oText).frame(width: 32, height: 32).contentShape(Rectangle())
        }
        .accessibilityLabel("Opções das atividades")
        .accessibilityIdentifier("activities.menu")
    }

    private var selectedRows: [Activity] {
        model.loader.items.filter { selected.contains($0.id) }
    }

    private var selectionBar: some View {
        HStack(spacing: OSpace.md) {
            OCloseButton(label: "Sair da seleção") {
                selecting = false
                selected = []
            }
            Text(selected.isEmpty ? "Nenhuma selecionada" : (selected.count == 1 ? "1 selecionada" : "\(selected.count) selecionadas"))
                .font(.oSubheadline)
                .foregroundStyle(Color.oTextMuted)
                .lineLimit(1)
            Spacer(minLength: 0)
            let all = model.loader.items
            OButton(selected.count == all.count && !all.isEmpty ? "Limpar" : "Todas", variant: .ghost, size: .small) {
                selected = selected.count == all.count ? [] : Set(all.map(\.id))
            }
            ActsBulkMenu(chosen: selectedRows, bulk: bulk) { failed in finishBulk(failed) }
        }
        .padding(.horizontal, OSpace.page)
        .padding(.vertical, OSpace.sm)
        .background(Color.oSurface.ignoresSafeArea())
        .overlay(alignment: .top) { ODivider() }
    }

    private func toggle(_ id: String) {
        if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
    }

    /// Mantém selecionadas só as que falharam; sem falhas, sai da seleção.
    private func finishBulk(_ failed: [String]) {
        selected = Set(failed)
        if failed.isEmpty { selecting = false }
    }

    private func export(pdf: Bool) {
        let q = model.currentQuery
        let svc = model.service
        Task {
            await previewer.open({
                if pdf { return try await svc.printPDF(q) }
                return try await svc.exportSpreadsheet(q)
            }, toasts: toasts)
        }
    }
}

// MARK: - Filtros

private struct ActsListFiltersSheet: View {
    let onApply: (ActsListFilters) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var draft: ActsListFilters
    @State private var directory = ActsDirectory.shared

    init(initial: ActsListFilters, onApply: @escaping (ActsListFilters) -> Void) {
        self.onApply = onApply
        _draft = State(initialValue: initial)
    }

    var body: some View {
        OFormSheet("Filtros", confirmTitle: "Aplicar", onConfirm: {
            onApply(draft)
            dismiss()
        }) {
            OFormSection("Tipo") {
                ForEach(ActivityType.scheduled, id: \.self) { t in
                    OCheckbox(title: t.plural, isOn: Binding(get: { draft.types.contains(t) }, set: { on in
                        if on { draft.types.insert(t) } else { draft.types.remove(t) }
                    }))
                }
                Text("Nenhum marcado mostra todos os tipos.").font(.oFootnote).foregroundStyle(Color.oTextMuted)
            }
            OFormSection("Responsável") {
                OSelectField(nil, selection: $draft.responsible, options: responsibleOptions, placeholder: "Todos")
            }
            OFormSection("Prioridade") {
                OSelectField(nil, selection: $draft.priority, options: priorityOptions, placeholder: "Todas")
            }
            OButton("Limpar filtros", icon: .funnelX, variant: .ghost, size: .small) { draft = ActsListFilters() }
        }
        .presentationDetents([.medium, .large])
        .task { await directory.ensure(session) }
    }

    private var responsibleOptions: [(ActsResponsible?, String)] {
        let me = session.me?.user.id
        var list: [(ActsResponsible?, String)] = [(nil, "Todos")]
        if let me { list.append((ActsResponsible.user(me), "Eu")) }
        list += directory.activeMembers.filter { $0.userId != me }.map { (ActsResponsible.user($0.userId), $0.name) }
        list += directory.assignableTeams.map { (ActsResponsible.team($0.id), "Equipe: \($0.name)") }
        return list
    }

    private var priorityOptions: [(Int?, String)] {
        var list: [(Int?, String)] = [(nil, "Todas")]
        for level in ActivityPriority.levels {
            list.append((Optional(level), ActivityPriority.label(level)))
        }
        return list
    }
}
