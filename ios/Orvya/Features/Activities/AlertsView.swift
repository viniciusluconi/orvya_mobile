import Observation
import OrvyaKit
import SwiftUI
import UserNotifications

/// Contador de avisos não lidos da aba Notificações (e do ícone do app). Consulta `GET /alerts/counts` a cada 30 s
/// enquanto a sessão está aberta; para quando a tela principal é descartada (troca de conta ou de escritório).
@MainActor
@Observable
final class AlertsBadge {
    static let shared = AlertsBadge()

    var unread = 0
    @ObservationIgnored private var client: APIClient?
    @ObservationIgnored private var token = UUID()

    func start(client: APIClient) async {
        let token = UUID()
        self.token = token
        self.client = client
        unread = 0
        while !Task.isCancelled, self.token == token {
            await refresh()
            try? await Task.sleep(for: .seconds(30))
        }
        if self.token == token {
            self.client = nil
            unread = 0
        }
    }

    /// Atualização imediata (depois de marcar avisos ou ao abrir a aba).
    func refresh() async {
        guard let client else { return }
        let token = self.token
        guard let counts = try? await AlertsService(client: client).counts(), token == self.token else { return }
        unread = counts.unread
        Self.setAppBadge(counts.unread)
    }

    private static func setAppBadge(_ n: Int) {
        UNUserNotificationCenter.current().setBadgeCount(n)
    }
}

/// Raiz da aba Notificações (`/app/alerts`): todas as notificações, Não lidas ou Lidas, marcar uma, várias ou todas,
/// importantes, sugestões de audiência e abertura do destino de cada aviso.
struct AlertsView: View {
    init() {}

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(AppRouter.self) private var router
    @State private var unreadOnly = true
    @State private var loader: PagedLoader<AlertItem>?
    @State private var loaderKey = ""
    @State private var editMode: EditMode = .inactive
    @State private var selection: Set<String> = []
    @State private var busy = false
    @State private var pendingIds: Set<String> = []
    @State private var center = ActivityActionCenter()
    @State private var review: SuggestionReview?

    struct SuggestionReview: Identifiable {
        let alert: AlertItem
        let suggestion: HearingSuggestion
        var id: String { alert.id + suggestion.movementId }
    }

    private var key: String { "\(unreadOnly)-\(session.contextVersion)" }

    var body: some View {
        Group {
            if let loader { list(loader) } else { LoadingStateView() }
        }
        .navigationTitle("Notificações")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(editMode.isEditing)
        .environment(\.editMode, $editMode)
        // Sem o espaço padrão entre o filtro e a lista: nele as linhas apareciam rolando acima do título fixo do grupo
        // ("Hoje", "Ontem"); o respiro fica na margem de baixo do próprio filtro, no fundo dele.
        .safeAreaInset(edge: .top, spacing: 0) { header }
        .hidesTabBar(editMode.isEditing)
        .toolbar { toolbar }
        .activityActions(center)
        .sheet(item: $review) { r in
            HearingSuggestionReviewSheet(alert: r.alert, suggestion: r.suggestion, center: center) { await reloadAll() }
        }
        .activitiesDestinations()
        .task(id: key) {
            makeLoader()
            await reloadAll()
            // Atualiza a cada 60 s, como a página do web (o push cobre o segundo plano).
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                if Task.isCancelled { break }
                if !editMode.isEditing { await reloadAll() }
            }
        }
    }

    /// Todas as notificações (sem categoria nem só as importantes), não lidas ou lidas.
    private func makeLoader() {
        guard loaderKey != key || loader == nil else { return }
        loaderKey = key
        selection = []
        let client = session.client
        let read: AlertListQuery.ReadFilter = unreadOnly ? .unread : .read
        loader = PagedLoader { cursor in
            try await AlertsService(client: client).list(AlertListQuery(category: nil, importantOnly: false, read: read, limit: 30, cursor: cursor))
        }
    }

    private func reloadAll() async {
        await loader?.reload()
        await AlertsBadge.shared.refresh()
    }

    // MARK: Cabeçalho

    /// O único filtro da tela: Não lidas ou Lidas.
    private var header: some View {
        Picker("Filtrar por leitura", selection: $unreadOnly) {
            Text("Não lidas").tag(true)
            Text("Lidas").tag(false)
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("alerts.leitura")
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 10)
        // Mesmo fundo da lista: sem faixa de outra cor sob a barra de navegação.
        .background(Color.orvyaCanvas)
    }

    // MARK: Lista

    private var emptyTitle: String { unreadOnly ? "Nenhuma notificação não lida" : "Nenhuma notificação lida" }

    @ViewBuilder private func list(_ loader: PagedLoader<AlertItem>) -> some View {
        if !loader.loadedOnce && loader.isLoading {
            LoadingStateView()
        } else if let error = loader.error, loader.items.isEmpty {
            ErrorStateView(error: error) { await reloadAll() }
        } else if loader.items.isEmpty {
            List {
                Group {
                    EmptyStateView(title: emptyTitle, systemImage: "bell.slash")
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .listStyle(.plain)
            .refreshable { await reloadAll() }
        } else {
            let groups = dayGroups(loader.items)
            List(selection: $selection) {
                Group {
                    ForEach(groups, id: \.title) { g in
                        Section(g.title) {
                            ForEach(g.items) { a in
                                row(a, loader: loader)
                            }
                        }
                    }
                    if loader.isLoadingMore {
                        HStack { Spacer(); ProgressView(); Spacer() }
                            .listRowSeparator(.hidden)
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .listStyle(.plain)
            .refreshable { await reloadAll() }
            .accessibilityIdentifier("alerts.lista")
        }
    }

    /// Linha com o toque que abre o aviso, as divisórias finas entre as margens, o deslizar e o menu de contexto.
    private func row(_ a: AlertItem, loader: PagedLoader<AlertItem>) -> some View {
        AlertRow(alert: a, busy: pendingIds.contains(a.id),
                 onSuggestion: { s in openSuggestion(a, s) },
                 onVote: { s, up in Task { await vote(a, s, up: up) } })
            .contentShape(Rectangle())
            // Na seleção o toque fica com a lista (marcar a linha); fora dela, abre o aviso.
            // Os botões das sugestões continuam respondendo nos dois casos.
            .gesture(TapGesture().onEnded { open(a) }, including: editMode.isEditing ? .subviews : .all)
            .listRowInsets(EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16))
            .listRowSeparatorTint(Color.orvyaLine)
            .alignmentGuide(.listRowSeparatorLeading) { d in d[.leading] }
            .alignmentGuide(.listRowSeparatorTrailing) { d in d[.trailing] }
            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                Button { Task { await toggleRead(a) } } label: {
                    Label(a.isUnread ? "Lida" : "Não lida", systemImage: a.isUnread ? OrvyaIcon.markRead : OrvyaIcon.markUnread)
                }
                .tint(Color.brandPrimary)
            }
            .swipeActions(edge: .trailing) {
                Button { Task { await toggleImportant(a) } } label: {
                    Label(a.important ? "Remover dos importantes" : "Importante", systemImage: a.important ? OrvyaIcon.unimportant : OrvyaIcon.important)
                }
                .tint(a.important ? Color.graphite : Color.statusDanger)
            }
            .contextMenu {
                Button { Task { await toggleRead(a) } } label: {
                    Label(a.isUnread ? "Marcar como lida" : "Marcar como não lida", systemImage: a.isUnread ? OrvyaIcon.markRead : OrvyaIcon.markUnread)
                }
                Button { Task { await toggleImportant(a) } } label: {
                    Label(a.important ? "Remover dos importantes" : "Marcar como importante", systemImage: a.important ? OrvyaIcon.unimportant : OrvyaIcon.important)
                }
                if a.link != nil {
                    Button { open(a) } label: { Label("Abrir", systemImage: "arrow.up.forward.app") }
                }
            }
            .task { await loader.loadMoreIfNeeded(current: a) }
    }

    private struct DayGroup { let title: String; let items: [AlertItem] }

    /// Grupos seguidos de Hoje, Ontem e Anteriores (no fuso da pessoa).
    private func dayGroups(_ rows: [AlertItem]) -> [DayGroup] {
        let tz = session.activityTimeZone
        let today = LocalDate(Date(), timeZone: tz)
        var out: [DayGroup] = []
        for r in rows {
            let d = LocalDate(r.createdAt, timeZone: tz)
            let title = d == today ? "Hoje" : d == today.adding(days: -1) ? "Ontem" : "Anteriores"
            if out.last?.title == title {
                let last = out.removeLast()
                out.append(DayGroup(title: title, items: last.items + [r]))
            } else {
                out.append(DayGroup(title: title, items: [r]))
            }
        }
        return out
    }

    // MARK: Barra

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        // Como na Agenda: na seleção, o topo fica só com o "OK" (o menu "Mais" repetia "Selecionar" e as ações de todas)
        // e as ações das escolhidas ficam na barra de baixo.
        if !editMode.isEditing {
            ToolbarItem(placement: .topBarTrailing) { Group {
                Menu {
                    if unreadOnly {
                        Button { Task { await markAll(read: true) } } label: { Label("Marcar todas como lidas", systemImage: OrvyaIcon.markRead) }
                            .accessibilityIdentifier("alerts.marcarTodasLidas")
                    } else {
                        Button { Task { await markAll(read: false) } } label: { Label("Marcar todas como não lidas", systemImage: OrvyaIcon.markUnread) }
                    }
                    Button { editMode = .active } label: { Label("Selecionar", systemImage: OrvyaIcon.select) }
                    Button { router.push(ActivitiesRoute.comments) } label: { Label("Comentários recentes", systemImage: "text.bubble") }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .accessibilityLabel("Mais")
                .disabled(busy)
                .accessibilityIdentifier("alerts.mais")
            }.orvyaHeaderTint() }
        }
        if editMode.isEditing {
            ToolbarItem(placement: .topBarTrailing) { Group {
                Button("OK") { editMode = .inactive; selection = [] }
            }.orvyaHeaderTint() }
            ToolbarItemGroup(placement: .bottomBar) {
                let items = loader?.items ?? []
                Button(selection.count == items.count ? "Limpar seleção" : "Selecionar todas") {
                    selection = selection.count == items.count ? [] : Set(items.map(\.id))
                }
                Spacer()
                Menu {
                    let chosen = items.filter { selection.contains($0.id) }
                    Button { Task { await bulk(chosen.filter(\.isUnread)) { try await $0.markRead(id: $1.id, createdAt: $1.createdAt) } } } label: {
                        Label("Marcar como lidas", systemImage: OrvyaIcon.markRead)
                    }
                    Button { Task { await bulk(chosen.filter { !$0.isUnread }) { try await $0.markUnread(id: $1.id) } } } label: {
                        Label("Marcar como não lidas", systemImage: OrvyaIcon.markUnread)
                    }
                    Button { Task { await bulk(chosen.filter { !$0.important }) { try await $0.setImportant(id: $1.id, true) } } } label: {
                        Label("Marcar como importantes", systemImage: OrvyaIcon.important)
                    }
                    Button { Task { await bulk(chosen.filter(\.important)) { try await $0.setImportant(id: $1.id, false) } } } label: {
                        Label("Remover dos importantes", systemImage: OrvyaIcon.unimportant)
                    }
                } label: {
                    Text(selection.isEmpty ? "Ações" : "Ações (\(selection.count))")
                }
                .disabled(selection.isEmpty || busy)
            }
        }
    }

    // MARK: Ações

    private var service: AlertsService { AlertsService(client: session.client) }

    /// Com vínculo, marca como lida e abre o destino; sem vínculo, só fica lida.
    private func open(_ a: AlertItem) {
        if a.isUnread { Task { await setRead(a, true) } }
        if let link = a.link { router.open(link: link) }
    }

    private func setRead(_ a: AlertItem, _ read: Bool) async {
        guard !pendingIds.contains(a.id) else { return }
        pendingIds.insert(a.id)
        defer { pendingIds.remove(a.id) }
        do {
            let updated: AlertItem
            if read {
                updated = try await service.markRead(id: a.id, createdAt: a.createdAt)
            } else {
                updated = try await service.markUnread(id: a.id)
            }
            // Continua no lugar, na nova situação, até a lista ser recarregada.
            loader?.replace(a.applying(updated))
            await AlertsBadge.shared.refresh()
        } catch {
            toasts.error(error)
        }
    }

    private func toggleRead(_ a: AlertItem) async { await setRead(a, a.isUnread) }

    private func toggleImportant(_ a: AlertItem) async {
        guard !pendingIds.contains(a.id) else { return }
        pendingIds.insert(a.id)
        defer { pendingIds.remove(a.id) }
        do {
            let updated = try await service.setImportant(id: a.id, !a.important)
            loader?.replace(a.applying(updated))
        } catch {
            toasts.error(error)
        }
    }

    /// Marca todas as notificações (de todas as categorias) como lidas ou não lidas.
    private func markAll(read: Bool) async {
        busy = true
        defer { busy = false }
        do {
            if read {
                try await service.markAllRead(category: nil, importantOnly: false)
                toasts.success("Notificações marcadas como lidas.")
            } else {
                try await service.markAllUnread(category: nil, importantOnly: false)
                toasts.success("Notificações marcadas como não lidas.")
            }
            await reloadAll()
        } catch {
            toasts.error(error)
        }
    }

    private func bulk(_ rows: [AlertItem], _ send: @escaping (AlertsService, AlertItem) async throws -> AlertItem) async {
        guard !rows.isEmpty else {
            toasts.info("Nenhuma das notificações selecionadas precisa desta ação.")
            return
        }
        busy = true
        defer { busy = false }
        var failed = 0
        for r in rows {
            do { _ = try await send(service, r) } catch { failed += 1 }
        }
        if failed == 0 { toasts.success(rows.count == 1 ? "1 notificação atualizada." : "\(rows.count) notificações atualizadas.") }
        else { toasts.error("\(rows.count - failed) de \(rows.count) notificações atualizadas.") }
        selection = []
        editMode = .inactive
        await reloadAll()
    }

    // MARK: Sugestões de audiência

    /// Criar (ou redesignar a única audiência ativa) abre o formulário preenchido; os demais casos passam pela revisão.
    private func openSuggestion(_ a: AlertItem, _ s: HearingSuggestion) {
        guard let matter = a.matter else { return }
        let candidates = s.activities.filter(\.canApply)
        let direct = s.canApply && !session.activityReadOnly && (s.action == "CREATE" || (s.action == "RESCHEDULE" && candidates.count == 1))
        if direct {
            HearingSuggestionFlow.openForm(center: center, alert: a, matter: matter, suggestion: s, activityId: candidates.first?.id, session: session, toasts: toasts) {
                Task { await reloadAll() }
            }
        } else {
            review = SuggestionReview(alert: a, suggestion: s)
        }
    }

    /// Repetir o voto o desfaz; o negativo oculta a sugestão.
    private func vote(_ a: AlertItem, _ s: HearingSuggestion, up: Bool) async {
        guard !pendingIds.contains(a.id) else { return }
        pendingIds.insert(a.id)
        defer { pendingIds.remove(a.id) }
        do {
            let value = up ? "UP" : "DOWN"
            if s.feedback == value {
                try await service.removeSuggestionVote(alertId: a.id, movementId: s.movementId)
            } else {
                try await service.voteSuggestion(alertId: a.id, movementId: s.movementId, up: up)
                toasts.success(up ? "Obrigado! A sugestão foi marcada como correta." : "Sugestão marcada como incorreta. Ela não será exibida novamente.")
            }
            await loader?.reload()
        } catch {
            toasts.error(error)
        }
    }
}

/// Uma notificação no padrão do Astrea: círculo na cor da categoria com o ícone branco (a estrela dourada nas
/// importantes), a categoria em grafite, o título em seminegrito, o vínculo, o texto, a hora, o ponto azul das não
/// lidas e as sugestões de audiência.
private struct AlertRow: View {
    let alert: AlertItem
    let busy: Bool
    let onSuggestion: (HearingSuggestion) -> Void
    let onVote: (HearingSuggestion, Bool) -> Void

    @Environment(SessionStore.self) private var session
    @ScaledMetric(relativeTo: .body) private var circleSize: CGFloat = 44

    var body: some View {
        let a = alert
        let category = a.categoryValue
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: a.important ? "star.fill" : Self.icon(category))
                .font(.orvya(.body, weight: .semibold))
                .foregroundStyle(Color.white)
                .frame(width: circleSize, height: circleSize)
                .background(a.important ? Color.orvyaGold : Self.tint(category), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .center, spacing: 8) {
                    Text(a.important ? "\(category.label) • Importante" : category.label)
                        .font(.orvya(.subheadline))
                        .foregroundStyle(Color.graphite)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if a.isUnread {
                        Circle()
                            .fill(Color.brandPrimary)
                            .frame(width: 9, height: 9)
                            .accessibilityLabel("Não lida")
                    }
                }
                Text(AlertItem.formatText(a.title))
                    .font(.orvya(.body, weight: .semibold))
                    .foregroundStyle(Color.orvyaInk)
                    .lineLimit(2)
                if let ctx = a.contextText {
                    Text(ctx)
                        .font(.orvya(.subheadline))
                        .foregroundStyle(Color.orvyaInk)
                        .lineLimit(2)
                }
                if let body = a.body?.nilIfBlank {
                    Text(AlertItem.formatText(body))
                        .font(.orvya(.subheadline))
                        .foregroundStyle(Color.graphite)
                        .lineLimit(3)
                }
                Text(timeLabel(a.createdAt))
                    .font(.orvya(.subheadline))
                    .monospacedDigit()
                    .foregroundStyle(Color.graphite)
                if a.matter != nil, !a.hearingSuggestions.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(a.hearingSuggestions) { s in
                            HStack(spacing: 8) {
                                Button { onSuggestion(s) } label: {
                                    Label(s.summary, systemImage: "calendar.badge.checkmark")
                                        .font(.orvya(.footnote))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .overlay(Capsule().strokeBorder(Color.brandPrimary.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: s.isLowConfidence ? [4, 3] : [])))
                                        // Área de toque de 44 pt em volta da cápsula, sem mudar o desenho.
                                        .frame(minHeight: 44)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.borderless)
                                .accessibilityHint(s.isLowConfidence ? "Sugestão com baixa confiança: confira a data no andamento." : "")
                                Button { onVote(s, true) } label: {
                                    Image(systemName: s.feedback == "UP" ? "hand.thumbsup.fill" : "hand.thumbsup").orvyaActionIcon()
                                        .frame(minWidth: 44, minHeight: 44)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.borderless)
                                .disabled(busy)
                                .accessibilityLabel("Sugestão correta")
                                .accessibilityAddTraits(s.feedback == "UP" ? .isSelected : [])
                                Button { onVote(s, false) } label: {
                                    Image(systemName: s.feedback == "DOWN" ? "hand.thumbsdown.fill" : "hand.thumbsdown").orvyaActionIcon()
                                        .frame(minWidth: 44, minHeight: 44)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.borderless)
                                .disabled(busy)
                                .accessibilityLabel("Sugestão incorreta")
                                .accessibilityAddTraits(s.feedback == "DOWN" ? .isSelected : [])
                            }
                        }
                    }
                    .padding(.top, 4)
                }
            }
        }
        .opacity(busy ? 0.6 : 1)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("alerts.item")
    }

    /// "agora", "12 min", a hora de hoje e de ontem, e a data das anteriores.
    private func timeLabel(_ d: Date) -> String {
        let tz = session.activityTimeZone
        let minutes = Int(Date().timeIntervalSince(d) / 60)
        if minutes < 1 { return "agora" }
        if minutes < 60 { return "\(minutes) min" }
        let today = LocalDate(Date(), timeZone: tz)
        let day = LocalDate(d, timeZone: tz)
        if day == today || day == today.adding(days: -1) { return BR.time(d, timeZone: tz) }
        return day.year == today.year ? String(format: "%02d/%02d", day.day, day.month) : BR.date(day)
    }

    /// Ícone de cada categoria (os mesmos do web), em branco no círculo.
    static func icon(_ c: AlertCategory) -> String {
        switch c {
        case .publication: "doc.text"
        case .movement: "chart.line.uptrend.xyaxis"
        case .lawsuit: "folder"
        case .task: "checklist"
        case .calendar: "calendar"
        case .financial: "dollarsign"
        case .customerPortal: "person.2"
        case .integration: "powerplug"
        case .other: "bell"
        }
    }

    /// Cor do círculo de cada categoria, na paleta do Orvya: publicações, andamentos e processos no Azul Profundo;
    /// tarefas e agenda na cor do tipo de atividade (tarefa e evento); financeiro em verde; os demais em grafite.
    static func tint(_ c: AlertCategory) -> Color {
        switch c {
        case .publication, .movement, .lawsuit: .brandPrimary
        case .task: ActivityType.task.tint
        case .calendar: ActivityType.event.tint
        case .financial: .statusSuccess
        case .customerPortal, .integration, .other: .graphite
        }
    }
}

// MARK: - Sugestões de audiência

enum HearingSuggestionFlow {
    /// Formulário da audiência já preenchido com o que o andamento trouxe; ao salvar, a sugestão sai do aviso.
    @MainActor
    static func openForm(center: ActivityActionCenter, alert: AlertItem, matter: AlertMatterRef, suggestion: HearingSuggestion, activityId: String?,
                         session: SessionStore, toasts: ToastCenter, onDone: @escaping @MainActor () -> Void) {
        var c = ActivityFormContext()
        c.matter = SuggestOption(id: matter.id, label: matter.title, kind: "MATTER")
        c.movementId = suggestion.movementId
        c.hearingSuggestion = suggestion
        let client = session.client
        c.onSaved = { _ in
            Task { @MainActor in
                do {
                    try await AlertsService(client: client).markSuggestionHandled(alertId: alert.id, movementId: suggestion.movementId)
                } catch {
                    toasts.error(error)
                }
                onDone()
            }
        }
        center.sheet = .form(ActivityFormRequest(type: .hearing, editId: suggestion.action == "RESCHEDULE" ? activityId : nil, context: c))
    }
}

/// Revisão: cancelar, escolher entre várias audiências ou só consultar.
struct HearingSuggestionReviewSheet: View {
    let alert: AlertItem
    let suggestion: HearingSuggestion
    let center: ActivityActionCenter
    let onDone: () async -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var activityId = ""
    @State private var saving = false

    var body: some View {
        let s = suggestion
        let tz = session.activityTimeZone
        let candidates = s.activities.filter(\.canApply)
        let canApply = s.canApply && !session.activityReadOnly && (s.action == "CREATE" || !activityId.isEmpty)
        NavigationStack {
            Form {
                Group {
                    Section {
                        Text(s.eventLabel).font(.orvya(.headline))
                        if let m = alert.matter { Text(m.title).foregroundStyle(Color.graphite) }
                    }
                    Section {
                        LabeledContent("Tipo", value: s.title)
                        LabeledContent("Data", value: s.date.map { BR.date($0) } ?? "Não identificada")
                        LabeledContent("Horário", value: s.time ?? "Não identificado")
                        if let m = s.modality { LabeledContent("Modalidade", value: ActivityModality.label(m)) }
                        InfoRow(label: "Local", value: s.location)
                        InfoRow(label: "Fórum", value: s.courthouse)
                        InfoRow(label: "Sala", value: s.courtRoom)
                        InfoRow(label: "Link", value: s.meetingUrl)
                    }
                    if let excerpt = s.excerpt?.nilIfBlank {
                        Section("Andamento") { Text(excerpt).font(.orvya(.footnote)).textSelection(.enabled) }
                    }
                    if s.event == "RESCHEDULED" && s.action == "CREATE" {
                        Section { Text("Não há audiência ativa neste processo: a sugestão é criar uma nova.") }
                    }
                    if s.action != "CREATE" {
                        Section("Audiência ativa") {
                            Picker("Audiência ativa", selection: $activityId) {
                                Text("Selecione a audiência").tag("")
                                ForEach(candidates) { c in
                                    Text(c.title + (c.startAt.map { " · " + BR.dateTime($0, timeZone: tz) } ?? "")).tag(c.id)
                                }
                            }
                            .pickerStyle(.inline)
                            .labelsHidden()
                        }
                    }
                    if !s.canApply || session.activityReadOnly {
                        Section { Text("Seu acesso permite consultar esta sugestão.").foregroundStyle(Color.graphite) }
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .disabled(saving)
            .navigationTitle("Sugestão de audiência")
            .navigationBarTitleDisplayMode(.inline)
            // Cancelar a audiência ou revisar a atividade no formulário (como o web), fixo embaixo; sem permissão, fica
            // desabilitado, com o aviso na lista.
            .orvyaBottomAction(s.action == "CANCEL" ? "Cancelar audiência" : "Revisar atividade", role: s.action == "CANCEL" ? .destructive : nil,
                               isEnabled: canApply, isLoading: saving,
                               identifier: "alerts.sugestao.confirmar") {
                Task { await apply() }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Fechar") { dismiss() }.disabled(saving) }.orvyaHeaderTint() }
            }
            .onAppear { if candidates.count == 1 { activityId = candidates[0].id } }
        }
    }

    private func apply() async {
        let s = suggestion
        if s.action != "CANCEL" {
            guard let matter = alert.matter else { return }
            let chosen = activityId.nilIfBlank
            let center = center
            let session = session
            let toasts = toasts
            let onDone = onDone
            let alert = alert
            dismiss()
            // O formulário abre depois que a revisão termina de fechar (uma folha por vez).
            Task {
                try? await Task.sleep(for: .milliseconds(600))
                HearingSuggestionFlow.openForm(center: center, alert: alert, matter: matter, suggestion: s, activityId: chosen,
                                               session: session, toasts: toasts) { Task { await onDone() } }
            }
            return
        }
        saving = true
        defer { saving = false }
        var canceled = false
        do {
            _ = try await ActivitiesService(client: session.client).cancel(id: activityId, reason: nil, sourceMovementId: s.movementId)
            canceled = true
            try await AlertsService(client: session.client).markSuggestionHandled(alertId: alert.id, movementId: s.movementId)
            ActivityEvents.shared.changed()
            toasts.success("Audiência cancelada.")
            await onDone()
            dismiss()
        } catch {
            if canceled {
                ActivityEvents.shared.changed()
                toasts.error("Audiência cancelada, mas a sugestão continua na notificação. \((error as? APIError)?.userMessage ?? "")")
                await onDone()
                dismiss()
            } else {
                toasts.error(error)
            }
        }
    }
}
