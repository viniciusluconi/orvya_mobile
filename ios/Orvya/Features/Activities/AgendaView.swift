import OrvyaKit
import SwiftUI
import UIKit

/// Raiz da aba Agenda (`/app/calendar`): lista, mês, semana e dia sobre `GET /activities?view=calendar`.
struct AgendaView: View {
    init() {}

    var body: some View {
        AgendaScreen()
    }
}

enum AgendaMode: String, CaseIterable, Identifiable {
    case list, month
    var id: String { rawValue }

    var label: String {
        switch self {
        case .list: "Lista"
        case .month: "Mês"
        }
    }
}

/// Filtros da agenda (`?filters=` do web): pessoas e atribuições, tipos e situação.
struct AgendaFilters: Equatable, Hashable {
    static let allRoles: Set<String> = ["RESPONSIBLE", "PARTICIPANT", "CREATOR"]

    var people: [String] = []
    var roles: Set<String> = AgendaFilters.allRoles
    var types: Set<ActivityType> = Set(ActivityType.scheduled)
    /// OPEN (padrão), DONE, CANCELED ou ALL.
    var status = "OPEN"

    var activeCount: Int {
        [!people.isEmpty, types.count < ActivityType.scheduled.count, status != "ALL"].filter { $0 }.count
    }

    static func statusLabel(_ s: String) -> String {
        switch s {
        case "OPEN": "A concluir"
        case "DONE": "Concluídas"
        case "CANCELED": "Canceladas"
        default: "Todas"
        }
    }
}

/// A agenda; os cards da Área de trabalho abrem já num período ou nas atrasadas.
struct AgendaScreen: View {
    var initialMode: AgendaMode = .list
    var initialDate: LocalDate?
    /// Intervalo próprio na lista (ex.: próximos 7 dias).
    var initialRange: ClosedRange<LocalDate>?
    var initialOverdue = false
    var title: String?

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(AppRouter.self) private var router
    @State private var mode: AgendaMode = .list
    @State private var anchor = LocalDate.today
    @State private var range: ClosedRange<LocalDate>?
    @State private var overdue = false
    @State private var filters = AgendaFilters()
    @State private var search = ""
    @State private var debouncedSearch = ""
    @State private var page: ActivityCalendarPage?
    /// Consulta dos itens exibidos: o indicador sobre a lista só aparece quando o período ou os filtros mudaram.
    @State private var shownQuery: ActivityListQuery?
    @State private var error: Error?
    @State private var loading = false
    @State private var moduleEmpty = false
    @State private var configured = false
    @State private var center = ActivityActionCenter()
    @State private var bulk = ActivityBulkCenter()
    @State private var events = ActivityEvents.shared
    @State private var editMode: EditMode = .inactive
    @State private var selection: Set<String> = []
    @State private var showFilters = false
    @State private var showIcal = false
    @State private var previewer = FilePreviewer()

    private var tz: TimeZone { session.activityTimeZone }
    private var today: LocalDate { LocalDate(Date(), timeZone: tz) }

    private var period: ClosedRange<LocalDate> {
        if mode == .list, let range { return range }
        switch mode {
        case .list: return ActivityClock.startOfMonth(anchor)...ActivityClock.endOfMonth(anchor)
        case .month:
            let first = ActivityClock.startOfWeek(ActivityClock.startOfMonth(anchor))
            return first...ActivityClock.startOfWeek(ActivityClock.endOfMonth(anchor)).adding(days: 6)
        }
    }

    private var query: ActivityListQuery {
        var q = ActivityListQuery()
        if overdue {
            q.status = "OVERDUE"
        } else {
            q.from = period.lowerBound
            q.to = period.upperBound
            q.status = filters.status == "ALL" ? nil : filters.status
        }
        if filters.types.count < ActivityType.scheduled.count {
            q.types = ActivityType.scheduled.filter { filters.types.contains($0) }
        }
        if !filters.people.isEmpty {
            q.people = filters.people
            if filters.roles.count < 3 { q.roles = ["RESPONSIBLE", "PARTICIPANT", "CREATOR"].filter { filters.roles.contains($0) } }
        }
        q.q = debouncedSearch.nilIfBlank
        return q
    }

    private struct LoadKey: Hashable {
        let query: ActivityListQuery
        let revision: Int
        let configured: Bool
    }

    var body: some View {
        Group {
            if moduleEmpty {
                ContentUnavailableView {
                    Label("Gerencie todas as atividades do seu escritório", systemImage: "calendar")
                } description: {
                    Text("Tarefas, eventos, prazos e audiências da equipe em um só lugar.")
                } actions: {
                    AddActivityMenu(center: center, context: { context(for: today) })
                        .buttonStyle(.borderedProminent)
                }
            } else {
                content
            }
        }
        .navigationTitle(title ?? "Agenda")
        // Título compacto, como no Calendário do iOS: o título grande ficava escondido atrás dos controles do topo.
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, prompt: "Pesquisar atividade")
        .hidesTabBar(editMode.isEditing)
        .navigationBarBackButtonHidden(editMode.isEditing)
        .toolbar { toolbar }
        .environment(\.editMode, $editMode)
        .safeAreaInset(edge: .top) { header }
        .activityActions(center)
        .activityBulk(bulk, total: selection.count) { failed in finishBulk(failed) }
        .filePreview(previewer)
        .sheet(isPresented: $showFilters) {
            AgendaFiltersSheet(filters: filters) { next in
                // Mudar tipos ou situação sai da visão "atrasadas"; mudar só as pessoas a mantém.
                if next.status != filters.status || next.types != filters.types { overdue = false }
                filters = next
            }
        }
        .sheet(isPresented: $showIcal) { AgendaIcalSheet() }
        .activitiesDestinations()
        .task {
            if !configured {
                configured = true
                mode = initialMode
                anchor = initialDate ?? today
                range = initialRange
                overdue = initialOverdue
                await checkEmpty()
            }
        }
        .task(id: search) {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            debouncedSearch = search
        }
        .task(id: LoadKey(query: query, revision: events.revision, configured: configured)) {
            guard configured else { return }
            await load()
        }
    }

    // MARK: Cabeçalho

    private var header: some View {
        VStack(spacing: 8) {
            Picker("Visualização da agenda", selection: Binding(get: { mode }, set: { mode = $0; range = nil; overdue = false; selection = [] })) {
                ForEach(AgendaMode.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("activities.agenda.modo")
            HStack {
                Button { move(-1) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 32) }
                    .accessibilityLabel("Período anterior")
                    .disabled(overdue)
                Spacer()
                Text(periodTitle).font(.headline).lineLimit(1).minimumScaleFactor(0.8)
                Spacer()
                Button { move(1) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 32) }
                    .accessibilityLabel("Próximo período")
                    .disabled(overdue)
            }
            if filters.activeCount > 0 || overdue {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        if overdue { chip("Atrasadas") { overdue = false } }
                        if !filters.people.isEmpty { chip("Pessoas: \(peopleLabel)") { filters.people = []; filters.roles = AgendaFilters.allRoles } }
                        if filters.types.count < ActivityType.scheduled.count {
                            chip("Exibir: \(ActivityType.scheduled.filter { filters.types.contains($0) }.map(\.plural).joined(separator: ", "))") {
                                filters.types = Set(ActivityType.scheduled); overdue = false
                            }
                        }
                        if filters.status != "ALL", !overdue { chip("Situação: \(AgendaFilters.statusLabel(filters.status))") { filters.status = "ALL" } }
                    }
                }
            }
            if let page, page.truncated == true {
                BannerView(text: "Exibindo \(page.items.count) de \(page.total ?? page.items.count) atividades. Reduza o período ou aplique filtros para consultar as demais.")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 8)
        // Mesmo fundo da lista agrupada: sem a faixa de outra cor entre os controles e o calendário.
        .background(Color.orvyaCanvas)
    }

    private func chip(_ text: String, remove: @escaping () -> Void) -> some View {
        Button(action: remove) {
            HStack(spacing: 4) {
                Text(text).lineLimit(1)
                Image(systemName: "xmark.circle.fill")
            }
            .font(.footnote)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color(.secondarySystemFill), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Remover filtro \(text)")
    }

    private var peopleLabel: String {
        let dir = ActivityDirectory.shared
        let me = session.me?.user.id
        if filters.people == [me ?? ""] { return "minhas atribuições" }
        return filters.people.map { $0 == me ? "eu" : dir.name($0) }.joined(separator: ", ")
    }

    private var periodTitle: String {
        if overdue { return "Atividades atrasadas" }
        let p = period
        if mode == .list, range != nil {
            if p.lowerBound == p.upperBound { return p.lowerBound == today ? "Hoje, \(BR.longDate(p.lowerBound))" : BR.longDate(p.lowerBound) }
            return "\(shortDate(p.lowerBound)) – \(shortDate(p.upperBound))/\(p.upperBound.year)"
        }
        return BR.monthYear(anchor)
    }

    private func shortDate(_ d: LocalDate) -> String { String(format: "%02d/%02d", d.day, d.month) }

    private func move(_ dir: Int) {
        range = nil
        selection = []
        let next = ActivityClock.addingMonths(anchor, dir)
        // Ao voltar ao mês atual, o dia selecionado é hoje, como no Calendário do iPhone.
        anchor = next.year == today.year && next.month == today.month ? today : next
    }

    // MARK: Conteúdo

    private var items: [Activity] { page?.items ?? [] }

    @ViewBuilder private var content: some View {
        if let error, page == nil {
            ErrorStateView(error: error) { await load() }
        } else if page == nil {
            LoadingStateView()
        } else {
            List(selection: $selection) {
                switch mode {
                case .list: listSections
                case .month: monthSections
                }
            }
            .orvyaCanvas()
            .listStyle(.insetGrouped)
            .refreshable { await load() }
            .overlay {
                if loading && !items.isEmpty && shownQuery != query {
                    ProgressView().padding().orvyaSurface(RoundedRectangle(cornerRadius: 10))
                }
            }
            .accessibilityIdentifier("activities.lista")
        }
    }

    private var groups: [ActivityDayGroup] { ActivityDayGroup.group(items, tz: tz) }

    @ViewBuilder private var listSections: some View {
        if items.isEmpty {
            Section { emptyRow(overdue ? "Nenhuma atividade atrasada." : "Nenhuma atividade no período.") }
        }
        ForEach(groups) { g in
            Section(g.title(today: today)) {
                ForEach(g.items) { a in row(a, showsDate: false) }
            }
        }
    }

    @ViewBuilder private var monthSections: some View {
        let byDay = Dictionary(grouping: items) { $0.scheduleDay(timeZone: tz)?.iso ?? "" }
        Section {
            AgendaMonthGrid(month: anchor, selected: anchor, today: today,
                            count: { byDay[$0.iso]?.count ?? 0 },
                            colors: { Array(Set((byDay[$0.iso] ?? []).map(\.type))).sorted { $0.rawValue < $1.rawValue }.map(\.tint) }) { day in
                anchor = day
            }
            .listRowInsets(EdgeInsets(top: 8, leading: 4, bottom: 8, trailing: 4))
            .selectionDisabled()
            // Deslizar para os lados troca o mês; o gesto simultâneo não trava a rolagem vertical da lista.
            .simultaneousGesture(
                DragGesture(minimumDistance: 24).onEnded { v in
                    let dx = v.translation.width
                    guard abs(dx) > 60, abs(dx) > abs(v.translation.height) * 2 else { return }
                    move(dx < 0 ? 1 : -1)
                }
            )
        }
        let dayItems = byDay[anchor.iso] ?? []
        Section(ActivityDayGroup(day: anchor, items: dayItems).title(today: today)) {
            if dayItems.isEmpty { emptyRow("Nenhuma atividade neste dia.") }
            ForEach(dayItems) { a in row(a, showsDate: false) }
        }
    }

    /// Nas seções por dia a linha mostra só o horário (a data já está no cabeçalho).
    private func row(_ a: Activity, showsDate: Bool = true) -> some View {
        ActivityRow(activity: a, center: center, showsDate: showsDate)
            .activityRowActions(a, center: center)
    }

    private func emptyRow(_ text: String) -> some View {
        Text(text).foregroundStyle(.secondary).selectionDisabled()
    }

    // MARK: Barra

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            // À esquerda fica só o botão do menu lateral; Hoje (ou OK, na seleção) abre o grupo da direita.
            if editMode.isEditing {
                Button("OK") { editMode = .inactive; selection = [] }
            } else {
                Button("Hoje") { anchor = today; range = nil; overdue = false }
                    .accessibilityIdentifier("activities.agenda.hoje")
            }
            if !editMode.isEditing {
                Button { showFilters = true } label: {
                    Label(filters.activeCount > 0 ? "Filtros da agenda (\(filters.activeCount))" : "Filtros da agenda", systemImage: "line.3.horizontal.decrease")
                }
                .accessibilityIdentifier("activities.filtros")
                AddActivityMenu(center: center, context: { context(for: mode == .list ? today : anchor) })
                Menu {
                    if !session.activityReadOnly {
                        Button { editMode = .active } label: { Label("Selecionar", systemImage: "checkmark") }
                    }
                    Button { overdue = true; mode = .list } label: { Label("Atividades atrasadas", systemImage: "exclamationmark.triangle") }
                    Button { router.push(ActivitiesRoute.comments) } label: { Label("Comentários recentes", systemImage: "text.bubble") }
                    Button { showIcal = true } label: { Label("Assinar no calendário", systemImage: "calendar.badge.plus") }
                    Button { export() } label: { Label("Exportar planilha", systemImage: "tablecells") }
                    Button { router.push(.module("dashboards")) } label: { Label("Business Intelligence", systemImage: "chart.line.uptrend.xyaxis") }
                } label: {
                    Label("Mais", systemImage: "ellipsis")
                }
                .accessibilityIdentifier("activities.agenda.mais")
            }
        }
        if editMode.isEditing {
            ToolbarItemGroup(placement: .bottomBar) {
                Button(selection.count == items.count ? "Limpar seleção" : "Selecionar todas") {
                    selection = selection.count == items.count ? [] : Set(items.map(\.id))
                }
                Spacer()
                ActivityBulkMenu(chosen: items.filter { selection.contains($0.id) }, bulk: bulk) { failed in finishBulk(failed) }
            }
        }
    }

    private func finishBulk(_ failed: [String]) {
        selection = Set(failed)
        if failed.isEmpty { editMode = .inactive }
    }

    private func context(for day: LocalDate) -> ActivityFormContext {
        var c = ActivityFormContext()
        c.date = day
        return c
    }

    // MARK: Dados

    private func load() async {
        let q = query
        loading = true
        defer { loading = false }
        do {
            let result = try await ActivitiesService(client: session.client).calendar(q)
            page = result
            shownQuery = q
            error = nil
            let ids = Set(result.items.map(\.id))
            selection = selection.filter { ids.contains($0) }
        } catch APIError.cancelled {
        } catch is CancellationError {
        } catch {
            self.error = error
            if page != nil { toasts.error(error) }
        }
    }

    /// Estado inicial do módulo (nenhuma atividade no escritório) é diferente de um período vazio.
    private func checkEmpty() async {
        var q = ActivityListQuery()
        q.limit = 1
        if let p = try? await ActivitiesService(client: session.client).list(q) {
            moduleEmpty = (p.total ?? p.items.count) == 0
        }
    }

    private func export() {
        let q = query
        Task { await previewer.open({ try await ActivitiesService(client: session.client).exportSpreadsheet(q) }, toasts: toasts) }
    }
}

// MARK: - Mês

/// Grade do mês (domingo a sábado): linhas e colunas fixas (uma grade preguiçosa dentro da linha da lista calcula mal a
/// altura e distorce as células), com o número de atividades e as cores dos tipos de cada dia.
struct AgendaMonthGrid: View {
    let month: LocalDate
    let selected: LocalDate?
    let today: LocalDate
    let count: (LocalDate) -> Int
    var colors: (LocalDate) -> [Color] = { _ in [] }
    let onSelect: (LocalDate) -> Void

    @ScaledMetric(relativeTo: .body) private var circle: CGFloat = 34

    private var weeks: [[LocalDate]] {
        let first = ActivityClock.startOfWeek(ActivityClock.startOfMonth(month))
        let last = ActivityClock.startOfWeek(ActivityClock.endOfMonth(month)).adding(days: 6)
        let total = (Calendar.utc.dateComponents([.day], from: first.utcDate, to: last.utcDate).day ?? 34) + 1
        let days = (0..<total).map { first.adding(days: $0) }
        return stride(from: 0, to: days.count, by: 7).map { Array(days[$0..<min($0 + 7, days.count)]) }
    }

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { i in
                    Text(ActivityClock.weekdaySymbols[i])
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
            ForEach(weeks, id: \.first) { week in
                HStack(spacing: 0) {
                    ForEach(week, id: \.self) { day in cell(day) }
                }
            }
        }
    }

    private func cell(_ day: LocalDate) -> some View {
        let n = count(day)
        let inMonth = day.month == month.month
        let dots = colors(day)
        return Button { onSelect(day) } label: {
            VStack(spacing: 3) {
                Text("\(day.day)")
                    .font(.body.weight(day == today ? .semibold : .regular))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(day == selected ? Color.white : inMonth ? Color.primary : Color.secondary)
                    .frame(width: circle, height: circle)
                    .background {
                        if day == selected { Circle().fill(Color.buttonPrimary) }
                        else if day == today { Circle().strokeBorder(Color.brandPrimary, lineWidth: 1.5) }
                    }
                HStack(spacing: 2) {
                    if dots.isEmpty {
                        if n > 0 { Circle().fill(Color.brandPrimary).frame(width: 5, height: 5) }
                    } else {
                        ForEach(Array(dots.prefix(3).enumerated()), id: \.offset) { _, c in
                            Circle().fill(c).frame(width: 5, height: 5)
                        }
                    }
                }
                .frame(height: 5)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(BR.longDate(day)), \(n == 0 ? "sem atividades" : n == 1 ? "1 atividade" : "\(n) atividades")")
        .accessibilityAddTraits(day == selected ? .isSelected : [])
    }
}

// MARK: - Filtros

struct AgendaFiltersSheet: View {
    let filters: AgendaFilters
    let onApply: (AgendaFilters) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var draft = AgendaFilters()
    @State private var directory = ActivityDirectory.shared

    var body: some View {
        let me = session.me?.user.id ?? ""
        NavigationStack {
            Form {
                Section("Pessoas") {
                    personRow("Todas as pessoas", selected: draft.people.isEmpty) { draft.people = [] }
                    personRow("Somente eu", selected: draft.people == [me]) { draft.people = [me] }
                    ForEach(directory.activeMembers) { m in
                        personRow(m.userId == me ? "\(m.name) (eu)" : m.name, selected: draft.people.contains(m.userId)) {
                            if draft.people.contains(m.userId) { draft.people.removeAll { $0 == m.userId } } else { draft.people.append(m.userId) }
                        }
                    }
                }
                Section {
                    roleToggle("Responsáveis", "RESPONSIBLE")
                    roleToggle("Envolvidos", "PARTICIPANT")
                    roleToggle("Quem criou", "CREATOR")
                } header: {
                    Text("Atribuição")
                } footer: {
                    Text("Vale para as pessoas escolhidas acima.")
                }
                .disabled(draft.people.isEmpty)
                Section("Exibir") {
                    ForEach(ActivityType.scheduled, id: \.self) { t in
                        Toggle(t.plural, isOn: Binding(get: { draft.types.contains(t) }, set: { on in if on { draft.types.insert(t) } else { draft.types.remove(t) } }))
                    }
                }
                Section("Situação") {
                    Picker("Situação", selection: $draft.status) {
                        ForEach(["OPEN", "DONE", "CANCELED", "ALL"], id: \.self) { Text(AgendaFilters.statusLabel($0)).tag($0) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
            }
            .orvyaCanvas()
            .navigationTitle("Filtros da agenda")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Aplicar") {
                        var next = draft
                        if next.roles.isEmpty { next.roles = AgendaFilters.allRoles }
                        if next.types.isEmpty { next.types = Set(ActivityType.scheduled) }
                        onApply(next)
                        dismiss()
                    }
                    .accessibilityIdentifier("activities.filtros.aplicar")
                }
                ToolbarItem(placement: .bottomBar) {
                    Button("Limpar filtros") { draft = AgendaFilters(); draft.status = "ALL" }
                }
            }
            .task { draft = filters; await directory.ensure(session) }
        }
    }

    private func personRow(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title).foregroundStyle(.primary)
                Spacer()
                if selected { Image(systemName: "checkmark").foregroundStyle(Color.brandPrimary) }
            }
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func roleToggle(_ title: String, _ role: String) -> some View {
        Toggle(title, isOn: Binding(get: { draft.roles.contains(role) }, set: { on in if on { draft.roles.insert(role) } else { draft.roles.remove(role) } }))
    }
}

// MARK: - iCal

/// Assinatura do feed iCal pessoal (eventos, audiências e prazos): Calendário do iPhone, Google e Outlook.
struct AgendaIcalSheet: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var feed: ActivityIcalFeed?
    @State private var error: Error?
    @State private var rotating = false
    @State private var confirmRotate = false

    var body: some View {
        NavigationStack {
            Group {
                if let error {
                    ErrorStateView(error: error) { await load() }
                } else if let feed {
                    Form {
                        Section {
                            Text(feed.url).font(.footnote.monospaced()).textSelection(.enabled)
                            if let url = URL(string: feed.webcalUrl) {
                                Button { openURL(url) } label: { Label("Assinar no Calendário do iPhone", systemImage: "calendar.badge.plus") }
                                    .accessibilityIdentifier("activities.ical.assinar")
                            }
                            Button {
                                UIPasteboard.general.string = feed.url
                                toasts.success("Link copiado.")
                            } label: { Label("Copiar link", systemImage: "doc.on.doc") }
                            if let url = URL(string: feed.url) {
                                ShareLink(item: url) { Label("Compartilhar link", systemImage: "square.and.arrow.up") }
                            }
                            if let outlook = outlookURL(feed.url) {
                                Button { openURL(outlook) } label: { Label("Abrir no Outlook", systemImage: "envelope") }
                            }
                        } header: {
                            Text("Link da sua agenda")
                        } footer: {
                            Text("Eventos, audiências e prazos em que você é responsável ou envolvido. Somente leitura; os calendários atualizam periodicamente.")
                        }
                        Section("Google Calendar") {
                            Text("1. Copie o link acima.\n2. No computador, abra calendar.google.com.\n3. Ao lado de Outras agendas, clique em + e escolha Do URL.\n4. Cole o link e escolha Adicionar agenda.")
                                .font(.footnote)
                        }
                        Section {
                            Button(role: .destructive) { confirmRotate = true } label: {
                                if rotating { ProgressView() } else { DestructiveLabel("Gerar novo link", systemImage: "arrow.triangle.2.circlepath") }
                            }
                            .disabled(rotating)
                        } footer: {
                            Text("O link atual deixará de funcionar e será necessário assinar novamente nos seus calendários.")
                        }
                    }
                    .orvyaCanvas()
                } else {
                    LoadingStateView()
                }
            }
            .navigationTitle("Assinar no calendário")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } } }
            .confirmationDialog("Gerar novo link", isPresented: $confirmRotate, titleVisibility: .visible) {
                Button("Gerar novo link", role: .destructive) { Task { await rotate() } }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("O link atual deixará de funcionar e será necessário assinar novamente nos seus calendários.")
            }
            .task { await load() }
        }
    }

    private func outlookURL(_ url: String) -> URL? {
        var c = URLComponents(string: "https://outlook.live.com/calendar/0/addfromweb")
        c?.queryItems = [URLQueryItem(name: "url", value: url), URLQueryItem(name: "name", value: "Orvya")]
        return c?.url
    }

    private func load() async {
        do {
            feed = try await ActivitiesService(client: session.client).icalFeed()
            error = nil
        } catch APIError.cancelled {
        } catch {
            self.error = error
        }
    }

    private func rotate() async {
        rotating = true
        defer { rotating = false }
        do {
            feed = try await ActivitiesService(client: session.client).rotateIcalFeed()
            toasts.success("Novo link gerado. Atualize a assinatura nos seus calendários.")
        } catch {
            toasts.error(error)
        }
    }
}
