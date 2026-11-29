import OrvyaKit
import SwiftUI
import UIKit

/// Raiz da aba Agenda (`/app/calendar`): lista por dia (com a faixa da semana) e mês sobre `GET /activities?view=calendar`.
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

/// A agenda no padrão do Astrea: o ano na barra, o mês com setas, a faixa da semana (ou a grade do mês) e a lista por dia,
/// com a coluna do dia à esquerda e os cartões à direita; "Hoje" flutua no canto quando o dia escolhido não é hoje.
/// Os cards da Área de trabalho abrem a agenda já num período ou nas atrasadas.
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
    @State private var scroll = ScrollRequest()
    @ScaledMetric(relativeTo: .title) private var dayColumnWidth: CGFloat = 48
    /// Altura de uma linha de texto `.body` (a do botão "Hoje"), para a folga do fim da lista.
    @ScaledMetric(relativeTo: .body) private var bodyLine: CGFloat = 22

    /// Pedido de rolagem da lista até um dia (o `token` muda a cada pedido, mesmo que o dia se repita).
    private struct ScrollRequest {
        var day: LocalDate?
        var animated = false
        var token = 0
    }

    private var tz: TimeZone { session.activityTimeZone }
    private var today: LocalDate { LocalDate(Date(), timeZone: tz) }
    /// Coluna do dia na lista: acompanha o Dynamic Type, com limite para sobrar espaço aos cartões.
    private var dayColumn: CGFloat { min(dayColumnWidth, 88) }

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
                StateMessageView(title: "Gerencie todas as atividades do seu escritório",
                                 message: "Tarefas, eventos, prazos e audiências da equipe em um só lugar.",
                                 systemImage: "calendar") {
                    AddActivityMenu(center: center, context: { context(for: today) })
                        .font(.orvya(.body, weight: .semibold))
                        .buttonStyle(.borderedProminent)
                        .padding(.top, 6)
                }
            } else {
                content
            }
        }
        // O topo fixo fica por dentro da pesquisa: o campo da lupa abre logo abaixo da barra, acima de Lista/Mês e da
        // semana (com o topo aplicado por fora, o campo aparecia embaixo dele, longe da lupa).
        .safeAreaInset(edge: .top, spacing: 0) {
            if !moduleEmpty { header }
        }
        // Título compacto e central, como no Astrea: o ano do período (ou o título do atalho do Início).
        .navigationTitle(barTitle)
        .navigationBarTitleDisplayMode(.inline)
        .orvyaSearch(text: $search, prompt: "Pesquisar atividade")
        .hidesTabBar(editMode.isEditing)
        .navigationBarBackButtonHidden(editMode.isEditing)
        .toolbar { toolbar }
        .environment(\.editMode, $editMode)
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
                // A lista abre no dia escolhido (hoje, por padrão), como no Astrea.
                requestScroll(to: anchor, animated: false)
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

    /// Topo fixo: Lista ou Mês, o mês com setas, a faixa da semana (na lista), os filtros ativos e o aviso de corte.
    private var header: some View {
        let counts = Dictionary(grouping: items) { $0.scheduleDay(timeZone: tz)?.iso ?? "" }.mapValues(\.count)
        return VStack(spacing: 6) {
            Picker("Visualização da agenda", selection: Binding(get: { mode }, set: { mode = $0; range = nil; overdue = false; selection = []; requestScroll(to: anchor) })) {
                ForEach(AgendaMode.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("activities.agenda.modo")
            .padding(.horizontal, 16)
            monthHeader
            if mode == .list && !overdue {
                AgendaWeekStrip(selected: anchor, today: today, count: { counts[$0.iso] ?? 0 }) { day in
                    select(day)
                }
                .padding(.horizontal, 8)
            }
            if filters.activeCount > 0 || overdue {
                chips
            }
            if let page, page.truncated == true {
                BannerView(text: "Exibindo \(page.items.count) de \(page.total ?? page.items.count) atividades. Reduza o período ou aplique filtros para consultar as demais.")
                    .padding(.horizontal, 16)
            }
        }
        .padding(.top, 4)
        .padding(.bottom, 8)
        // Mesmo fundo da lista, com a linha fina do web entre o topo fixo e os dias que rolam.
        .background(Color.orvyaCanvas)
        .overlay(alignment: .bottom) { OrvyaDivider() }
        // O topo não rola: nos maiores tamanhos de texto ele para no primeiro de acessibilidade, para a lista continuar
        // com espaço na tela (os dias e os cartões que rolam seguem o tamanho escolhido).
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    /// O mês com as setas, como no Astrea; nas atrasadas e nos intervalos do Início, o título do período.
    private var monthHeader: some View {
        HStack(spacing: 0) {
            periodButton("chevron.left", label: "Período anterior") { move(-1) }
            Text(headerTitle)
                .font(.orvya(.title3, weight: .bold))
                .foregroundStyle(Color.orvyaInk)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
                .accessibilityLabel(periodTitle)
                .accessibilityAddTraits(.isHeader)
            periodButton("chevron.right", label: "Próximo período") { move(1) }
        }
        .padding(.horizontal, 8)
    }

    private func periodButton(_ systemImage: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.orvya(.body, weight: .semibold))
                .foregroundStyle(Color.brandPrimary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressDimStyle())
        .accessibilityLabel(label)
        // Nas atrasadas não há período para avançar ou voltar.
        .disabled(overdue)
        .opacity(overdue ? 0 : 1)
        .accessibilityHidden(overdue)
    }

    private var chips: some View {
        ScrollView(.horizontal) {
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
            .padding(.horizontal, 16)
        }
        .scrollIndicators(.hidden)
    }

    private func chip(_ text: String, remove: @escaping () -> Void) -> some View {
        Button(action: remove) {
            HStack(spacing: 6) {
                Text(text).lineLimit(1)
                Image(systemName: "xmark")
                    .font(.orvya(.caption2, weight: .semibold))
                    .foregroundStyle(Color.orvyaIcon)
            }
            .font(.orvya(.footnote, weight: .medium))
            .foregroundStyle(Color.orvyaInk)
            .padding(.horizontal, 12)
            .frame(minHeight: 32)
            .background(Color.orvyaSoft, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(PressDimStyle())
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

    /// Texto do cabeçalho: o mês em caixa alta (o ano fica na barra), o intervalo do atalho ou "Atividades atrasadas".
    private var headerTitle: String {
        if overdue || (mode == .list && range != nil) { return periodTitle }
        return AgendaDayText.month(anchor)
    }

    /// Título da barra: o do atalho do Início enquanto a agenda mostra o período dele (ao trocar de mês, de dia fora do
    /// intervalo, de visualização ou tirar "Atrasadas", o título "Hoje" ou "Atrasados" deixaria de valer) e, nos demais
    /// casos, como no Astrea, o ano do período.
    private var barTitle: String {
        if let title, !configured || (mode == initialMode && range == initialRange && overdue == initialOverdue) { return title }
        if overdue { return "Agenda" }
        if mode == .list, let range {
            return range.lowerBound.year == range.upperBound.year ? String(range.lowerBound.year) : "Agenda"
        }
        return String(anchor.year)
    }

    private func shortDate(_ d: LocalDate) -> String { String(format: "%02d/%02d", d.day, d.month) }

    private func move(_ dir: Int) {
        range = nil
        selection = []
        let next = ActivityClock.addingMonths(anchor, dir)
        // Ao voltar ao mês atual, o dia escolhido é hoje, como no Calendário do iPhone.
        anchor = next.year == today.year && next.month == today.month ? today : next
        requestScroll(to: anchor)
    }

    /// Escolhe o dia na faixa da semana ou na grade do mês; na lista, um dia fora do período exibido leva ao mês dele.
    private func select(_ day: LocalDate) {
        if mode == .list, !period.contains(day) { range = nil }
        anchor = day
        requestScroll(to: day)
    }

    /// "Hoje": volta ao dia de hoje no mês atual, saindo das atrasadas e dos intervalos.
    private func goToToday() {
        range = nil
        overdue = false
        anchor = today
        requestScroll(to: today)
    }

    // MARK: Conteúdo

    private var items: [Activity] { page?.items ?? [] }

    @ViewBuilder private var content: some View {
        if let error, page == nil {
            ErrorStateView(error: error) { await load() }
        } else if page == nil {
            LoadingStateView()
        } else {
            ScrollViewReader { proxy in
                List(selection: $selection) {
                    switch mode {
                    case .list: listRows
                    case .month: monthRows
                    }
                }
                .listStyle(.plain)
                .orvyaCanvas()
                // Folga no fim para o último cartão passar acima do botão "Hoje" (16 pt de margem, o botão, que cresce
                // com o Dynamic Type, e 12 pt de respiro).
                .contentMargins(.bottom, 28 + max(44, bodyLine), for: .scrollContent)
                .refreshable { await load() }
                .accessibilityIdentifier("activities.lista")
                .overlay {
                    if loading && shownQuery != query {
                        ProgressView().padding().orvyaSurface(RoundedRectangle(cornerRadius: 10))
                    }
                }
                .overlay(alignment: .bottomLeading) { todayButton }
                .onAppear { retryScroll() }
                // Depois da carga de um período novo, a rolagem pedida acontece no ciclo seguinte, já com os dias dele.
                .onChange(of: shownQuery) { retryScroll() }
                .onChange(of: scroll.token) { scrollIfNeeded(proxy) }
            }
        }
    }

    /// "Hoje" flutuante no canto inferior esquerdo, como no Astrea, quando o dia escolhido não é hoje.
    @ViewBuilder private var todayButton: some View {
        if !editMode.isEditing && (overdue || anchor != today || !period.contains(today)) {
            FloatingPill(title: "Hoje", systemImage: !overdue && anchor < today ? "arrow.down" : "arrow.up") { goToToday() }
                .accessibilityIdentifier("activities.agenda.hoje")
                .padding(.leading, 16)
                .padding(.bottom, 16)
        }
    }

    /// Dias da lista: todos os do período exibido, como no Astrea (os vazios com "Sem atividades neste dia"); nas
    /// atrasadas e na pesquisa, só os dias com atividade ("Sem data" no fim).
    private var dayGroups: [ActivityDayGroup] {
        let groups = ActivityDayGroup.group(items, tz: tz)
        guard let p = shownPeriod, shownQuery?.q == nil else { return groups }
        var byDay: [String: ActivityDayGroup] = [:]
        for g in groups {
            if let d = g.day { byDay[d.iso] = g }
        }
        var days: [LocalDate] = []
        var d = p.lowerBound
        while d <= p.upperBound && days.count < 62 {
            days.append(d)
            d = d.adding(days: 1)
        }
        let listed = Set(days.map(\.iso))
        let outside = groups.compactMap(\.day).filter { !listed.contains($0.iso) }
        let dated = (days + outside).sorted().map { byDay[$0.iso] ?? ActivityDayGroup(day: $0, items: []) }
        return dated + groups.filter { $0.day == nil }
    }

    /// Período dos itens exibidos (o da última carga): na troca de mês, a lista não mostra os dias vazios do mês novo.
    private var shownPeriod: ClosedRange<LocalDate>? {
        guard let q = shownQuery, q.status != "OVERDUE", let from = q.from, let to = q.to, from <= to else { return nil }
        return from...to
    }

    @ViewBuilder private var listRows: some View {
        let days = dayGroups
        // A coluna do dia ganha o mês quando a lista passa de um mês (atrasadas e alguns intervalos).
        let showsMonth = shownPeriod.map { $0.lowerBound.month != $0.upperBound.month || $0.lowerBound.year != $0.upperBound.year } ?? true
        if days.isEmpty {
            emptyRow(overdue ? "Nenhuma atividade atrasada." : shownQuery?.q != nil ? "Nenhuma atividade encontrada para a pesquisa." : "Nenhuma atividade no período.")
        }
        ForEach(days) { g in
            dayHeader(g, showsMonth: showsMonth)
            ForEach(g.items) { a in card(a) }
        }
    }

    @ViewBuilder private var monthRows: some View {
        let byDay = Dictionary(grouping: items) { $0.scheduleDay(timeZone: tz)?.iso ?? "" }
        AgendaMonthGrid(month: anchor, selected: anchor, today: today,
                        count: { byDay[$0.iso]?.count ?? 0 },
                        colors: { Array(Set((byDay[$0.iso] ?? []).map(\.type))).sorted { $0.rawValue < $1.rawValue }.map(\.tint) }) { day in
            select(day)
        }
        // Deslizar para os lados troca o mês; o gesto simultâneo não trava a rolagem vertical da lista.
        .simultaneousGesture(
            DragGesture(minimumDistance: 24).onEnded { v in
                let dx = v.translation.width
                guard abs(dx) > 60, abs(dx) > abs(v.translation.height) * 2 else { return }
                move(dx < 0 ? 1 : -1)
            }
        )
        .agendaRow(EdgeInsets(top: 4, leading: 8, bottom: 8, trailing: 8))
        .selectionDisabled()
        let dayItems = byDay[anchor.iso] ?? []
        dayHeader(ActivityDayGroup(day: anchor, items: dayItems), showsMonth: false)
        ForEach(dayItems) { a in card(a) }
    }

    /// Cabeçalho do dia, como no Astrea: a coluna do dia à esquerda e, nos dias vazios, "Sem atividades neste dia".
    private func dayHeader(_ g: ActivityDayGroup, showsMonth: Bool) -> some View {
        HStack(alignment: .center, spacing: 14) {
            AgendaDayColumn(day: g.day, today: today, showsMonth: showsMonth)
                .frame(width: dayColumn)
            if g.items.isEmpty {
                Text("Sem atividades neste dia")
                    .font(.orvya(.subheadline))
                    .foregroundStyle(Color.graphite)
                    .frame(maxWidth: .infinity)
            } else {
                Spacer(minLength: 0)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(g.items.isEmpty ? "\(g.title(today: today)), sem atividades" : g.title(today: today))
        .accessibilityAddTraits(.isHeader)
        .agendaRow(EdgeInsets(top: 12, leading: 16, bottom: 6, trailing: 16))
        .selectionDisabled()
        .id(g.day.map { Self.dayRowID($0) } ?? "dia-sem-data")
    }

    /// Cartão da atividade à direita da coluna do dia (só o horário: a data já está na coluna).
    private func card(_ a: Activity) -> some View {
        ActivityRow(activity: a, center: center, showsDate: false, bordered: true, showsResponsible: false)
            .activityRowActions(a, center: center)
            .agendaRow(EdgeInsets(top: 4, leading: 16 + dayColumn + 14, bottom: 6, trailing: 16))
    }

    private func emptyRow(_ text: String) -> some View {
        Text(text)
            .font(.orvya(.subheadline))
            .foregroundStyle(Color.graphite)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
            .agendaRow(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
            .selectionDisabled()
    }

    private static func dayRowID(_ day: LocalDate) -> String { "dia-\(day.iso)" }

    // MARK: Rolagem

    private func requestScroll(to day: LocalDate, animated: Bool = true) {
        scroll = ScrollRequest(day: day, animated: animated, token: scroll.token + 1)
    }

    /// Tenta de novo o pedido pendente no próximo ciclo (a lista acabou de aparecer ou de receber outro período).
    private func retryScroll() {
        guard scroll.day != nil else { return }
        scroll.animated = false
        scroll.token += 1
    }

    /// Rola até o dia pedido quando a lista já mostra o período atual (senão, espera a carga dele).
    private func scrollIfNeeded(_ proxy: ScrollViewProxy) {
        guard let target = scroll.day, shownQuery == query else { return }
        let animated = scroll.animated
        scroll.day = nil
        guard mode == .list, dayGroups.contains(where: { $0.day == target }) else { return }
        if animated {
            withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo(Self.dayRowID(target), anchor: .top) }
        } else {
            proxy.scrollTo(Self.dayRowID(target), anchor: .top)
        }
    }

    // MARK: Barra

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if !editMode.isEditing {
            // Como no Astrea: um botão à esquerda (as demais ações da agenda) e, à direita, filtros e adicionar juntos (no
            // iOS 26, a cápsula de vidro). Nos atalhos do Início, o botão da esquerda fica ao lado do voltar.
            ToolbarItem(placement: .topBarLeading) { Group { moreMenu }.orvyaHeaderTint() }
            ToolbarItemGroup(placement: .topBarTrailing) { Group {
                Button { showFilters = true } label: {
                    Label(filters.activeCount > 0 ? "Filtros da agenda (\(filters.activeCount))" : "Filtros da agenda", systemImage: OrvyaIcon.filter)
                }
                .accessibilityIdentifier("activities.filtros")
                AddActivityMenu(center: center, context: { context(for: overdue ? today : anchor) })
            }.orvyaHeaderTint() }
        }
        if editMode.isEditing {
            ToolbarItem(placement: .topBarTrailing) { Group {
                Button("OK") { editMode = .inactive; selection = [] }
            }.orvyaHeaderTint() }
            ToolbarItemGroup(placement: .bottomBar) {
                Button(selection.count == items.count ? "Limpar seleção" : "Selecionar todas") {
                    selection = selection.count == items.count ? [] : Set(items.map(\.id))
                }
                Spacer()
                ActivityBulkMenu(chosen: items.filter { selection.contains($0.id) }, bulk: bulk) { failed in finishBulk(failed) }
            }
        }
    }

    /// Demais ações da agenda: seleção em lote, atrasadas, comentários recentes, assinatura e planilha.
    private var moreMenu: some View {
        Menu {
            if !session.activityReadOnly {
                Button { editMode = .active } label: { Label("Selecionar", systemImage: OrvyaIcon.select) }
            }
            Button { overdue = true; mode = .list } label: { Label("Atividades atrasadas", systemImage: "exclamationmark.triangle") }
            Button { router.push(ActivitiesRoute.comments) } label: { Label("Comentários recentes", systemImage: "text.bubble") }
            Button { showIcal = true } label: { Label("Assinar no calendário", systemImage: "calendar.badge.plus") }
            Button { export() } label: { Label("Exportar planilha", systemImage: "tablecells") }
        } label: {
            Label("Mais", systemImage: "ellipsis")
        }
        .accessibilityIdentifier("activities.agenda.mais")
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
            // Criada a primeira atividade do escritório (a carga roda de novo a cada alteração), a agenda sai do estado
            // inicial do módulo, mesmo que a atividade nova seja de outro período.
            if moduleEmpty { await checkEmpty() }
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

private extension View {
    /// Linha da agenda sem separador nem fundo próprio (os cartões têm a borda deles), com as margens informadas.
    func agendaRow(_ insets: EdgeInsets) -> some View {
        listRowInsets(insets)
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}

/// Datas da agenda em caixa alta, como no Astrea ("SEG", "NOVEMBRO", "NOV").
private enum AgendaDayText {
    private static let months = ActivityClock.calendar(.utc).standaloneMonthSymbols
    private static let shortMonths = ActivityClock.calendar(.utc).shortStandaloneMonthSymbols

    /// "SEG", "SÁB".
    static func weekday(_ day: LocalDate) -> String {
        ActivityClock.weekdaySymbols[ActivityClock.weekday(day) - 1].uppercased(with: BR.locale)
    }

    /// "NOVEMBRO".
    static func month(_ day: LocalDate) -> String {
        let name = months.indices.contains(day.month - 1) ? months[day.month - 1] : BR.monthYear(day)
        return name.uppercased(with: BR.locale)
    }

    /// "NOV" ou, em outro ano, "NOV 2025".
    static func shortMonth(_ day: LocalDate, today: LocalDate) -> String {
        let raw = shortMonths.indices.contains(day.month - 1) ? shortMonths[day.month - 1] : ""
        let name = raw.replacingOccurrences(of: ".", with: "").uppercased(with: BR.locale)
        return day.year == today.year ? name : "\(name) \(day.year)"
    }
}

// MARK: - Semana

/// Faixa da semana do Astrea (domingo a sábado, como a agenda do web): o dia da semana em caixa alta, o dia escolhido num
/// círculo azul claro, hoje em azul e um ponto sob os dias com atividade no período carregado. Deslizar troca a semana.
private struct AgendaWeekStrip: View {
    let selected: LocalDate
    let today: LocalDate
    let count: (LocalDate) -> Int
    let onSelect: (LocalDate) -> Void

    @ScaledMetric(relativeTo: .title3) private var scaledCircle: CGFloat = 40
    /// O círculo cresce com o texto até caber nas sete colunas do iPhone mais estreito (sem invadir o dia vizinho).
    private var circle: CGFloat { min(scaledCircle, 46) }

    var body: some View {
        let first = ActivityClock.startOfWeek(selected)
        HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { i in
                cell(first.adding(days: i))
            }
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 24).onEnded { v in
                let dx = v.translation.width
                guard abs(dx) > 50, abs(dx) > abs(v.translation.height) * 2 else { return }
                onSelect(selected.adding(days: dx < 0 ? 7 : -7))
            }
        )
    }

    private func cell(_ day: LocalDate) -> some View {
        let isSelected = day == selected
        let isToday = day == today
        let n = count(day)
        return Button { onSelect(day) } label: {
            VStack(spacing: 4) {
                Text(AgendaDayText.weekday(day))
                    .font(.orvya(.caption, weight: .medium))
                    .foregroundStyle(isSelected ? Color.brandPrimary : Color.orvyaInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(String(day.day))
                    .font(.orvya(.title3, weight: isSelected || isToday ? .semibold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(isSelected || isToday ? Color.brandPrimary : Color.orvyaInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(width: circle, height: circle)
                    .background {
                        if isSelected { Circle().fill(Color.orvyaBlue100) }
                    }
                Circle()
                    .fill(n > 0 ? Color.brandPrimary : Color.clear)
                    .frame(width: 6, height: 6)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityText(day, count: n, isToday: isToday))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func accessibilityText(_ day: LocalDate, count n: Int, isToday: Bool) -> String {
        var parts = [BR.longDate(day)]
        if isToday { parts.insert("Hoje", at: 0) }
        if n > 0 { parts.append(ActivityText.plural(n)) }
        return parts.joined(separator: ", ")
    }
}

/// Coluna do dia na lista da agenda, como no Astrea: o dia da semana em caixa alta e o número grande em negrito (em azul
/// hoje); o mês aparece embaixo quando a lista passa de um mês.
private struct AgendaDayColumn: View {
    let day: LocalDate?
    let today: LocalDate
    let showsMonth: Bool

    var body: some View {
        if let day {
            VStack(spacing: 0) {
                Text(AgendaDayText.weekday(day))
                    .font(.orvya(.caption, weight: .semibold))
                Text(String(day.day))
                    .font(.orvya(.title, weight: .bold))
                    .monospacedDigit()
                if showsMonth {
                    Text(AgendaDayText.shortMonth(day, today: today))
                        .font(.orvya(.caption2, weight: .medium))
                        .foregroundStyle(Color.graphite)
                }
            }
            .foregroundStyle(day == today ? Color.brandPrimary : Color.orvyaInk)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
        } else {
            Text("SEM DATA")
                .font(.orvya(.caption, weight: .semibold))
                .foregroundStyle(Color.orvyaInk)
                .multilineTextAlignment(.center)
        }
    }
}

// MARK: - Mês

/// Grade do mês (domingo a sábado, como o web): linhas e colunas fixas (uma grade preguiçosa dentro da linha da lista
/// calcula mal a altura e distorce as células). O dia escolhido fica no círculo azul claro e hoje em azul; embaixo do
/// número, as cores dos tipos de atividade do dia.
struct AgendaMonthGrid: View {
    let month: LocalDate
    let selected: LocalDate?
    let today: LocalDate
    let count: (LocalDate) -> Int
    var colors: (LocalDate) -> [Color] = { _ in [] }
    let onSelect: (LocalDate) -> Void

    @ScaledMetric(relativeTo: .body) private var scaledCircle: CGFloat = 36
    /// O círculo cresce com o texto até caber nas sete colunas do iPhone mais estreito (sem invadir o dia vizinho).
    private var circle: CGFloat { min(scaledCircle, 46) }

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
                    Text(ActivityClock.weekdaySymbols[i].uppercased(with: BR.locale))
                        .font(.orvya(.caption, weight: .medium))
                        .foregroundStyle(Color.orvyaInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.bottom, 4)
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
        let isSelected = day == selected
        let isToday = day == today
        return Button { onSelect(day) } label: {
            VStack(spacing: 3) {
                Text(String(day.day))
                    .font(.orvya(.body, weight: isSelected || isToday ? .semibold : .regular))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(isSelected || isToday ? Color.brandPrimary : inMonth ? Color.orvyaInk : Color.graphite.opacity(0.6))
                    .frame(width: circle, height: circle)
                    .background {
                        if isSelected { Circle().fill(Color.orvyaBlue100) }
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
        .accessibilityLabel("\(isToday ? "Hoje, " : "")\(BR.longDate(day)), \(n == 0 ? "sem atividades" : n == 1 ? "1 atividade" : "\(n) atividades")")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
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
                ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Cancelar") { dismiss() } }.orvyaHeaderTint() }
                ToolbarItem(placement: .confirmationAction) { Group {
                    Button("Aplicar") {
                        var next = draft
                        if next.roles.isEmpty { next.roles = AgendaFilters.allRoles }
                        if next.types.isEmpty { next.types = Set(ActivityType.scheduled) }
                        onApply(next)
                        dismiss()
                    }
                    .accessibilityIdentifier("activities.filtros.aplicar")
                }.orvyaHeaderTint() }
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
                Text(title).foregroundStyle(Color.orvyaInk)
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
                            Text(feed.url).font(.orvya(.footnote)).textSelection(.enabled)
                            if let url = URL(string: feed.webcalUrl) {
                                Button { openURL(url) } label: { Label("Assinar no Calendário do iPhone", systemImage: "calendar.badge.plus") }
                                    .accessibilityIdentifier("activities.ical.assinar")
                            }
                            Button {
                                UIPasteboard.general.string = feed.url
                                toasts.success("Link copiado.")
                            } label: { Label("Copiar link", systemImage: OrvyaIcon.copy) }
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
                                .font(.orvya(.footnote))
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
            .toolbar { ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Fechar") { dismiss() } }.orvyaHeaderTint() } }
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
