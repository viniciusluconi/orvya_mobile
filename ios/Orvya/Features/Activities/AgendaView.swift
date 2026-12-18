import OrvyaKit
import SwiftUI
import UIKit

/// Raiz da aba Agenda (`/app/calendar`), a tela de abertura do app: lista por dia (com a faixa da semana) e mês sobre
/// `GET /activities?view=calendar`.
struct AgendaView: View {
    init() {}

    var body: some View {
        AgendaScreen()
    }
}

/// Período pedido à agenda (atalhos que abrem a agenda num período ou nas atrasadas).
struct AgendaPreset: Hashable, Identifiable {
    var mode: AgendaMode = .list
    var date: LocalDate?
    var range: ClosedRange<LocalDate>?
    var overdue = false
    var title: String?
    var id: String { "\(mode.rawValue)-\(date?.iso ?? "")-\(range.map { "\($0.lowerBound.iso)-\($0.upperBound.iso)" } ?? "")-\(overdue)" }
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
/// Um `AgendaPreset` abre a agenda já num período ou nas atrasadas.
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
    /// Linhas da lista na tela, por dia (cabeçalhos e cartões): o primeiro dia visível vira o dia escolhido, e o círculo
    /// azul da faixa da semana acompanha a rolagem.
    @State private var visibleRows: [LocalDate: Int] = [:]
    /// Até quando a rolagem pedida por toque (faixa, setas, "Hoje") manda no dia escolhido, sem a lista corrigi-lo.
    @State private var followLock = Date.distantPast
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
        return q
    }

    private struct LoadKey: Hashable {
        let query: ActivityListQuery
        let revision: Int
        let configured: Bool
    }

    var body: some View {
        // Topo fixo em cima da lista (não por cima dela): Lista ou Mês, o mês com as setas e a faixa da semana. A lista
        // começa embaixo dele, e as linhas que rolam para cima saem da tela de verdade, o que mantém o dia visível certo.
        VStack(spacing: 0) {
            if !moduleEmpty { header }
            if moduleEmpty {
                StateMessageView(title: "Gerencie todas as atividades do seu escritório",
                                 message: "Tarefas, eventos, prazos e audiências da equipe em um só lugar.",
                                 systemImage: "calendar") {
                    AddActivityMenu(center: center, context: { context(for: today) })
                        .font(.orvya(.body, weight: .semibold))
                        .buttonStyle(.borderedProminent)
                        .padding(.top, 6)
                }
                .frame(maxHeight: .infinity)
            } else {
                content
                    .frame(maxHeight: .infinity)
            }
        }
        // Título compacto e central, como no Astrea: o ano do período (ou o título do atalho que abriu a agenda).
        .navigationTitle(barTitle)
        .navigationBarTitleDisplayMode(.inline)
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
        .task(id: LoadKey(query: query, revision: events.revision, configured: configured)) {
            guard configured else { return }
            await load()
        }
    }

    // MARK: Cabeçalho

    /// Topo fixo: as faixas de contexto (somente leitura, acesso de suporte, teste grátis; ficavam no Início, que saiu),
    /// Lista ou Mês, o mês com as setas na cor do texto, a faixa da semana (na lista) e o aviso de corte.
    private var header: some View {
        let byDay = Dictionary(grouping: items) { $0.scheduleDay(timeZone: tz)?.iso ?? "" }
        return VStack(spacing: 6) {
            SessionBanners()
                .padding(.horizontal, 16)
            Picker("Visualização da agenda", selection: Binding(get: { mode }, set: { mode = $0; range = nil; overdue = false; selection = []; requestScroll(to: anchor) })) {
                ForEach(AgendaMode.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("activities.agenda.modo")
            .padding(.horizontal, 16)
            monthHeader
            if mode == .list && !overdue {
                AgendaWeekStrip(selected: anchor, today: today, count: { byDay[$0.iso]?.count ?? 0 },
                                colors: { Self.typeColors(byDay[$0.iso] ?? []) }) { day in
                    select(day)
                }
                .padding(.horizontal, 8)
            }
            if let page, page.truncated == true {
                BannerView(text: "Exibindo \(page.items.count) de \(page.total ?? page.items.count) atividades. Reduza o período ou aplique filtros para consultar as demais.")
                    .padding(.horizontal, 16)
            }
        }
        .padding(.top, 4)
        .padding(.bottom, 8)
        // No iPad, o topo na mesma coluna central da lista; o fundo e a linha fina continuam na largura toda.
        .orvyaReadableColumn()
        // Mesmo fundo da lista, com a linha fina do web entre o topo fixo e os dias que rolam.
        .background(Color.orvyaCanvas)
        .overlay(alignment: .bottom) { OrvyaDivider() }
        // O topo não rola: nos maiores tamanhos de texto ele para no primeiro de acessibilidade, para a lista continuar
        // com espaço na tela (os dias e os cartões que rolam seguem o tamanho escolhido).
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    /// O mês com as setas, como no Astrea; nas atrasadas e nos intervalos de um atalho, o título do período.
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
            Image(systemName: systemImage).orvyaActionIcon()
                .foregroundStyle(Color.orvyaInk)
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

    private var periodTitle: String {
        if overdue { return "Atividades atrasadas" }
        let p = period
        if mode == .list, range != nil {
            if p.lowerBound == p.upperBound { return p.lowerBound == today ? "Hoje, \(BR.longDate(p.lowerBound))" : BR.longDate(p.lowerBound) }
            return "\(shortDate(p.lowerBound)) – \(shortDate(p.upperBound))/\(p.upperBound.year)"
        }
        return BR.monthYear(anchor)
    }

    /// Texto do cabeçalho: o mês (o ano fica na barra), o intervalo do atalho ou "Atividades atrasadas".
    private var headerTitle: String {
        if overdue || (mode == .list && range != nil) { return periodTitle }
        return AgendaDayText.month(anchor)
    }

    /// Título da barra: o do atalho que abriu a agenda enquanto ela mostra o período dele (ao trocar de mês, de dia fora do
    /// intervalo, de visualização ou sair das atrasadas, o título do atalho deixaria de valer) e, nos demais casos, como no
    /// Astrea, o ano do período.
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

    /// Sai das atrasadas e volta ao período e ao dia que estavam escolhidos (o "Todas as atividades" do "Mais").
    private func leaveOverdue() {
        overdue = false
        requestScroll(to: anchor)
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
                    Group {
                        switch mode {
                        case .list: listRows
                        case .month: monthRows
                        }
                    }
                    .orvyaRowDividers()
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

    /// "Hoje" flutuante no canto inferior esquerdo, como no Astrea, quando o dia escolhido não é hoje; nas atrasadas, ele
    /// aparece sempre e é a saída à vista delas (volta ao dia de hoje).
    @ViewBuilder private var todayButton: some View {
        if !editMode.isEditing && (overdue || anchor != today || !period.contains(today)) {
            FloatingPill(title: "Hoje", systemImage: !overdue && anchor < today ? "arrow.down" : "arrow.up") { goToToday() }
                .accessibilityIdentifier("activities.agenda.hoje")
                .padding(.leading, 16)
                .padding(.bottom, 16)
        }
    }

    /// Dias da lista: todos os do período exibido, como no Astrea (os vazios com "Sem atividades neste dia"); nas
    /// atrasadas, só os dias com atividade ("Sem data" no fim).
    private var dayGroups: [ActivityDayGroup] {
        let groups = ActivityDayGroup.group(items, tz: tz)
        guard let p = shownPeriod else { return groups }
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
        if days.isEmpty {
            emptyRow(overdue ? "Nenhuma atividade atrasada." : "Nenhuma atividade no período.")
        }
        ForEach(days) { g in
            dayHeader(g)
                .onAppear { rowShown(g.day) }
                .onDisappear { rowHidden(g.day) }
            ForEach(g.items) { a in
                card(a)
                    .onAppear { rowShown(g.day) }
                    .onDisappear { rowHidden(g.day) }
            }
        }
    }

    @ViewBuilder private var monthRows: some View {
        let byDay = Dictionary(grouping: items) { $0.scheduleDay(timeZone: tz)?.iso ?? "" }
        AgendaMonthGrid(month: anchor, selected: anchor, today: today,
                        count: { byDay[$0.iso]?.count ?? 0 },
                        colors: { (byDay[$0.iso] ?? []).map(\.type.tint) }) { day in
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
        dayHeader(ActivityDayGroup(day: anchor, items: dayItems))
        ForEach(dayItems) { a in card(a) }
    }

    /// Cabeçalho do dia, como na lista do Calendário do iPhone: "Segunda-feira – 7 de dez." em seminegrito (hoje em azul,
    /// com "Hoje") e, nos dias vazios, "Sem atividades" à direita.
    private func dayHeader(_ g: ActivityDayGroup) -> some View {
        let isToday = g.day == today
        let title = g.day.map { AgendaDayText.dayTitle($0, today: today) } ?? "Sem data"
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(isToday ? "Hoje · \(title)" : title)
                .font(.orvya(.subheadline, weight: .semibold))
                .foregroundStyle(isToday ? Color.brandPrimary : Color.orvyaInk)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 8)
            if g.items.isEmpty {
                Text("Sem atividades")
                    .font(.orvya(.footnote))
                    .foregroundStyle(Color.graphite)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(g.items.isEmpty ? "\(g.title(today: today)), sem atividades" : g.title(today: today))
        .accessibilityAddTraits(.isHeader)
        .agendaRow(EdgeInsets(top: 14, leading: 16, bottom: 4, trailing: 16))
        .selectionDisabled()
        .id(g.day.map { Self.dayRowID($0) } ?? "dia-sem-data")
    }

    /// Cores dos tipos do dia, sem repetir e na ordem em que aparecem (até três pontos na faixa da semana).
    static func typeColors(_ items: [Activity]) -> [Color] {
        var seen: [ActivityType] = []
        for a in items where !seen.contains(a.type) { seen.append(a.type) }
        return seen.prefix(3).map(\.tint)
    }

    /// Cartão da atividade em largura inteira, embaixo do cabeçalho do dia (só o horário: a data já está no cabeçalho).
    private func card(_ a: Activity) -> some View {
        ActivityRow(activity: a, center: center, showsDate: false, bordered: true, showsResponsible: false)
            .activityRowActions(a, center: center)
            .agendaRow(EdgeInsets(top: 4, leading: 16, bottom: 6, trailing: 16))
    }

    // MARK: Dia visível

    private func rowShown(_ day: LocalDate?) {
        guard let day, mode == .list else { return }
        visibleRows[day, default: 0] += 1
        followScroll()
    }

    private func rowHidden(_ day: LocalDate?) {
        guard let day else { return }
        let n = (visibleRows[day] ?? 0) - 1
        visibleRows[day] = n > 0 ? n : nil
        followScroll()
    }

    /// Na lista, o dia escolhido (o círculo azul da faixa da semana) acompanha o primeiro dia visível enquanto se rola;
    /// logo depois de uma rolagem pedida por toque, espera ela terminar. Fica dentro do período mostrado, para a troca
    /// não recarregar a lista.
    private func followScroll() {
        // Com uma rolagem pedida ainda pendente (a carga do período não chegou), quem manda é ela.
        guard mode == .list, !overdue, scroll.day == nil, Date() >= followLock,
              let first = visibleRows.keys.min(), first != anchor, period.contains(first) else { return }
        anchor = first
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
        followLock = Date().addingTimeInterval(0.8)
        scroll = ScrollRequest(day: day, animated: animated, token: scroll.token + 1)
    }

    /// Tenta de novo o pedido pendente no próximo ciclo (a lista acabou de aparecer ou de receber outro período).
    private func retryScroll() {
        guard scroll.day != nil else { return }
        followLock = Date().addingTimeInterval(0.8)
        scroll.animated = false
        scroll.token += 1
    }

    /// Rola até o dia pedido quando a lista já mostra o período atual (senão, espera a carga dele).
    private func scrollIfNeeded(_ proxy: ScrollViewProxy) {
        guard let target = scroll.day, shownQuery == query else { return }
        let animated = scroll.animated
        scroll.day = nil
        // A rolagem que vai acontecer agora não corrige o dia escolhido enquanto anda.
        followLock = Date().addingTimeInterval(0.8)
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
            // À direita, numa cápsula só (no iOS 26, a de vidro): filtros e adicionar. O botão "Mais" (seleção, atrasadas,
            // comentários recentes, lixeira, assinatura do calendário e planilha) saiu a pedido do dono do produto
            // (30/11/2026). No canto esquerdo da raiz da aba fica o botão do menu lateral (`orvyaMenuButton`, do `MainShellView`).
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
    /// Linha da agenda com a divisória de 1 pt do app embaixo (no lugar do separador do sistema), com as margens informadas.
    func agendaRow(_ insets: EdgeInsets) -> some View {
        listRowInsets(insets)
            .listRowSeparator(.hidden)
            .listRowBackground(OrvyaRowDividerBackground())
    }
}

/// Datas da agenda: dia da semana e mês curto em caixa alta, como no Astrea ("SEG", "NOV"); o mês do cabeçalho só com a
/// inicial maiúscula ("Novembro").
private enum AgendaDayText {
    private static let months = ActivityClock.calendar(.utc).standaloneMonthSymbols
    private static let shortMonths = ActivityClock.calendar(.utc).shortStandaloneMonthSymbols

    /// "SEG", "SÁB".
    static func weekday(_ day: LocalDate) -> String {
        ActivityClock.weekdaySymbols[ActivityClock.weekday(day) - 1].uppercased(with: BR.locale)
    }

    /// "Novembro" (só a inicial maiúscula, a pedido do dono do produto).
    static func month(_ day: LocalDate) -> String {
        let name = months.indices.contains(day.month - 1) ? months[day.month - 1] : BR.monthYear(day)
        return name.capitalizedFirst
    }

    /// "Segunda-feira – 7 de dez." (em outro ano, "– 7 de dez. de 2027"), como a lista do Calendário do iPhone.
    static func dayTitle(_ day: LocalDate, today: LocalDate) -> String {
        let weekdays = ActivityClock.calendar(.utc).weekdaySymbols
        let index = ActivityClock.weekday(day) - 1
        let name = weekdays.indices.contains(index) ? weekdays[index].capitalizedFirst : ""
        let month = shortMonths.indices.contains(day.month - 1) ? shortMonths[day.month - 1].lowercased(with: BR.locale) : ""
        let year = day.year == today.year ? "" : " de \(day.year)"
        return "\(name) – \(day.day) de \(month)\(year)"
    }

    /// "NOV" ou, em outro ano, "NOV 2025".
    static func shortMonth(_ day: LocalDate, today: LocalDate) -> String {
        let raw = shortMonths.indices.contains(day.month - 1) ? shortMonths[day.month - 1] : ""
        let name = raw.replacingOccurrences(of: ".", with: "").uppercased(with: BR.locale)
        return day.year == today.year ? name : "\(name) \(day.year)"
    }
}

// MARK: - Semana

/// Faixa da semana (domingo a sábado, como a agenda do web), no jeito do Calendário do iPhone: o dia da semana em caixa
/// alta, o dia escolhido no círculo azul cheio com o número em branco, hoje em azul e, embaixo, até três pontos nas cores
/// dos tipos de atividade do dia. Deslizar troca a semana.
private struct AgendaWeekStrip: View {
    let selected: LocalDate
    let today: LocalDate
    let count: (LocalDate) -> Int
    var colors: (LocalDate) -> [Color] = { _ in [] }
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
                    .foregroundStyle(isSelected ? Color.white : isToday ? Color.brandPrimary : Color.orvyaInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(width: circle, height: circle)
                    .background {
                        if isSelected { Circle().fill(Color.brandPrimary) }
                    }
                HStack(spacing: 3) {
                    let dots = colors(day)
                    if dots.isEmpty {
                        Circle().fill(n > 0 ? Color.brandPrimary : Color.clear).frame(width: 5, height: 5)
                    } else {
                        ForEach(Array(dots.enumerated()), id: \.offset) { _, c in
                            Circle().fill(c).frame(width: 5, height: 5)
                        }
                    }
                }
                .frame(height: 6)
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

// MARK: - Mês

/// Grade do mês (domingo a sábado, como o web): linhas e colunas fixas (uma grade preguiçosa dentro da linha da lista
/// calcula mal a altura e distorce as células). No jeito do Calendário do iPhone: o dia escolhido no círculo azul cheio,
/// hoje em azul, sábado e domingo em grafite e, embaixo do número, uma barra por atividade na cor do tipo (até duas, com
/// "+N" para as demais).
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
        let bars = colors(day)
        let isSelected = day == selected
        let isToday = day == today
        let weekend = [1, 7].contains(ActivityClock.weekday(day))
        return Button { onSelect(day) } label: {
            VStack(spacing: 3) {
                Text(String(day.day))
                    .font(.orvya(.body, weight: isSelected || isToday ? .semibold : .regular))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(isSelected ? Color.white : isToday ? Color.brandPrimary
                                     : !inMonth ? Color.graphite.opacity(0.6) : weekend ? Color.graphite : Color.orvyaInk)
                    .frame(width: circle, height: circle)
                    .background {
                        if isSelected { Circle().fill(Color.brandPrimary) }
                    }
                VStack(spacing: 2) {
                    if bars.isEmpty {
                        if n > 0 { Capsule().fill(Color.brandPrimary).frame(width: circle * 0.8, height: 3) }
                    } else {
                        ForEach(Array(bars.prefix(2).enumerated()), id: \.offset) { _, c in
                            Capsule().fill(c.opacity(inMonth ? 1 : 0.5)).frame(width: circle * 0.8, height: 3)
                        }
                        if n > 2 {
                            Text("+\(n - 2)")
                                .font(.orvya(size: 9, weight: .medium))
                                .foregroundStyle(Color.graphite)
                        }
                    }
                }
                .frame(height: 20, alignment: .top)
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
                Group {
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
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .navigationTitle("Filtros da agenda")
            .navigationBarTitleDisplayMode(.inline)
            // Limpar e aplicar fixos embaixo, lado a lado; o fechar continua no topo.
            .orvyaBottomBar {
                Button("Limpar filtros") { draft = AgendaFilters(); draft.status = "ALL" }
                    .buttonStyle(.orvyaSecondary)
                    .accessibilityIdentifier("activities.filtros.limpar")
                Button("Aplicar filtros") {
                    var next = draft
                    if next.roles.isEmpty { next.roles = AgendaFilters.allRoles }
                    if next.types.isEmpty { next.types = Set(ActivityType.scheduled) }
                    onApply(next)
                    dismiss()
                }
                .buttonStyle(.orvyaPrimary)
                .accessibilityIdentifier("activities.filtros.aplicar")
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Cancelar") { dismiss() } }.orvyaHeaderTint() }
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
                        Group {
                            Section {
                                Text(feed.url).font(.orvya(.footnote)).textSelection(.enabled)
                                Button {
                                    UIPasteboard.general.string = feed.url
                                    toasts.success("Link copiado.")
                                } label: { Label("Copiar link", systemImage: OrvyaIcon.copy) }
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
                        .orvyaRowDividers()
                    }
                    .orvyaCanvas()
                    // A ação principal da folha fixa embaixo; copiar, compartilhar e o Outlook continuam na lista.
                    .orvyaBottomAction("Assinar no Calendário do iPhone", isEnabled: URL(string: feed.webcalUrl) != nil,
                                       identifier: "activities.ical.assinar") {
                        if let url = URL(string: feed.webcalUrl) { openURL(url) }
                    }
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
