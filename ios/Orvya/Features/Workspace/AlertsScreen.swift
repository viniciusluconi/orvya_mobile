import OrvyaKit
import SwiftUI

/// Notificações (`/app/alerts` do web): abas Importantes, Todas e por categoria, Não lidas ou Lidas, marcar uma, várias
/// ou todas, importantes, sugestões de audiência e abertura do destino de cada aviso (que fica lido ao abrir).
struct AlertsScreen: View {
    @Environment(SessionStore.self) private var session
    @State private var model: AlertsListModel?

    var body: some View {
        Group {
            if let model {
                AlertsListView(model: model)
            } else {
                OLoadingView()
            }
        }
        .navigationTitle("Notificações")
        .navigationBarTitleDisplayMode(.inline)
        .oScreenBackground()
        .task {
            if model == nil { model = AlertsListModel(client: session.client) }
        }
    }
}

// MARK: - Modelo

enum AlertsTabKey: Hashable, Sendable {
    case important, all
    case category(AlertCategory)

    var category: AlertCategory? {
        if case let .category(c) = self { return c }
        return nil
    }
}

@MainActor
@Observable
final class AlertsListModel {
    let service: AlertsService
    let activities: ActivitiesService
    private(set) var tab: AlertsTabKey = .all
    private(set) var unreadOnly = true
    private(set) var loader: PagedLoader<AlertItem>
    private(set) var counts: AlertCounts?
    private(set) var pending: Set<String> = []
    private(set) var isBusy = false
    var isSelecting = false
    var selection: Set<String> = []

    init(client: APIClient) {
        let service = AlertsService(client: client)
        self.service = service
        activities = ActivitiesService(client: client)
        loader = AlertsListModel.makeLoader(service: service, tab: .all, unreadOnly: true)
    }

    private static func makeLoader(service: AlertsService, tab: AlertsTabKey, unreadOnly: Bool) -> PagedLoader<AlertItem> {
        let base = AlertListQuery(category: tab.category, importantOnly: tab == .important, read: unreadOnly ? .unread : .read, limit: 30)
        return PagedLoader { cursor in
            var query = base
            query.cursor = cursor
            return try await service.list(query)
        }
    }

    func setTab(_ value: AlertsTabKey) async {
        guard value != tab else { return }
        tab = value
        await rebuild()
    }

    func setUnreadOnly(_ value: Bool) async {
        guard value != unreadOnly else { return }
        unreadOnly = value
        await rebuild()
    }

    private func rebuild() async {
        selection = []
        loader = AlertsListModel.makeLoader(service: service, tab: tab, unreadOnly: unreadOnly)
        await reload()
    }

    /// Lista, contadores das abas e o número do sino.
    func reload() async {
        await loader.reload()
        await refreshCounts()
    }

    func refreshCounts() async {
        if let value = try? await service.counts() { counts = value }
        await Badges.shared.refreshAlerts()
    }

    // MARK: Uma notificação

    func setRead(_ alert: AlertItem, _ read: Bool, toasts: ToastCenter) async {
        guard !pending.contains(alert.id) else { return }
        pending.insert(alert.id)
        defer { pending.remove(alert.id) }
        do {
            let updated: AlertItem
            if read {
                updated = try await service.markRead(id: alert.id, createdAt: alert.createdAt)
            } else {
                updated = try await service.markUnread(id: alert.id)
            }
            // Continua no lugar, na nova situação, até a lista ser recarregada (como no web).
            loader.replace(alert.applying(updated))
            await refreshCounts()
        } catch {
            toasts.error(error)
        }
    }

    func toggleImportant(_ alert: AlertItem, toasts: ToastCenter) async {
        guard !pending.contains(alert.id) else { return }
        pending.insert(alert.id)
        defer { pending.remove(alert.id) }
        do {
            let updated = try await service.setImportant(id: alert.id, !alert.important)
            loader.replace(alert.applying(updated))
            await refreshCounts()
        } catch {
            toasts.error(error)
        }
    }

    // MARK: Todas e em lote

    /// Todas da aba aberta (categoria, importantes ou todas).
    func markAll(read: Bool, toasts: ToastCenter) async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            if read {
                try await service.markAllRead(category: tab.category, importantOnly: tab == .important)
                toasts.success("Notificações marcadas como lidas.")
            } else {
                try await service.markAllUnread(category: tab.category, importantOnly: tab == .important)
                toasts.success("Notificações marcadas como não lidas.")
            }
            await reload()
        } catch {
            toasts.error(error)
        }
    }

    enum BulkAction: Sendable {
        case read, unread, important, notImportant

        var label: String {
            switch self {
            case .read: "Marcar como lidas"
            case .unread: "Marcar como não lidas"
            case .important: "Marcar como importantes"
            case .notImportant: "Remover dos importantes"
            }
        }

        var icon: OIcon {
            switch self {
            case .read: .checkDouble
            case .unread: .envelope
            case .important: .star
            case .notImportant: .timesCircle
            }
        }

        func applies(to alert: AlertItem) -> Bool {
            switch self {
            case .read: alert.isUnread
            case .unread: !alert.isUnread
            case .important: !alert.important
            case .notImportant: alert.important
            }
        }
    }

    func bulk(_ action: BulkAction, toasts: ToastCenter) async {
        let rows = loader.items.filter { selection.contains($0.id) && action.applies(to: $0) }
        guard !rows.isEmpty else {
            toasts.info("Nenhuma das notificações selecionadas precisa desta ação.")
            return
        }
        isBusy = true
        var failed = 0
        for row in rows {
            do {
                switch action {
                case .read: _ = try await service.markRead(id: row.id, createdAt: row.createdAt)
                case .unread: _ = try await service.markUnread(id: row.id)
                case .important: _ = try await service.setImportant(id: row.id, true)
                case .notImportant: _ = try await service.setImportant(id: row.id, false)
                }
            } catch {
                failed += 1
            }
        }
        isBusy = false
        if failed == 0 {
            toasts.success(rows.count == 1 ? "1 notificação atualizada." : "\(rows.count) notificações atualizadas.")
        } else {
            toasts.error("\(rows.count - failed) de \(rows.count) notificações atualizadas.")
        }
        selection = []
        isSelecting = false
        await reload()
    }

    // MARK: Sugestões de audiência

    /// Repetir o voto o desfaz; o negativo oculta a sugestão.
    func vote(_ alert: AlertItem, _ suggestion: HearingSuggestion, up: Bool, toasts: ToastCenter) async {
        guard !pending.contains(alert.id) else { return }
        pending.insert(alert.id)
        defer { pending.remove(alert.id) }
        let value = up ? "UP" : "DOWN"
        do {
            if suggestion.feedback == value {
                try await service.removeSuggestionVote(alertId: alert.id, movementId: suggestion.movementId)
            } else {
                try await service.voteSuggestion(alertId: alert.id, movementId: suggestion.movementId, up: up)
                toasts.success(up ? "Obrigado! A sugestão foi marcada como correta."
                                  : "Sugestão marcada como incorreta. Ela não será exibida novamente.")
            }
            await loader.reload()
        } catch {
            toasts.error(error)
        }
    }

    func markSuggestionHandled(alertId: String, movementId: String, toasts: ToastCenter) async {
        do {
            try await service.markSuggestionHandled(alertId: alertId, movementId: movementId)
        } catch {
            toasts.error(error)
        }
        await loader.reload()
    }
}

/// Formulário da audiência aberto por uma sugestão; ao salvar (a lista de atividades muda), a sugestão sai do aviso.
struct AlertsHearingFormRequest: Identifiable {
    let id = UUID()
    let alertId: String
    let movementId: String
    let matterId: String
    let matterTitle: String
    /// Audiência a redesignar (edição); `nil` cria uma nova.
    let activityId: String?
    let date: LocalDate?
    let activitiesVersion: Int
}

/// Revisão da sugestão (cancelar, escolher entre audiências ou só consultar).
struct AlertsHearingReviewRequest: Identifiable {
    let alert: AlertItem
    let suggestion: HearingSuggestion
    var id: String { alert.id + ":" + suggestion.movementId }
}

// MARK: - Lista

private struct AlertsListView: View {
    @Bindable var model: AlertsListModel
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(AppRouter.self) private var router
    @State private var review: AlertsHearingReviewRequest?
    @State private var form: AlertsHearingFormRequest?
    @State private var activeForm: AlertsHearingFormRequest?
    @State private var confirmMarkAll = false

    private var timeZone: TimeZone { session.me?.timeZone ?? .current }
    private var readOnly: Bool { session.me?.isReadOnly == true }

    var body: some View {
        list
            .safeAreaInset(edge: .top, spacing: 0) { header }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if model.isSelecting { selectionBar }
            }
            .toolbar { toolbar }
            .sheet(item: $review) { request in
                AlertsHearingReviewSheet(alert: request.alert, suggestion: request.suggestion, readOnly: readOnly,
                                         activities: model.activities, alerts: model.service) { activityId in
                    reviewWantsForm(request, activityId: activityId)
                } onDone: {
                    await model.reload()
                }
            }
            .background {
                Color.clear
                    .sheet(item: $form, onDismiss: formDismissed) { request in
                        ActivityFormScreen(activityId: request.activityId, type: .hearing, context: formContext(request))
                    }
            }
            .task {
                if !model.loader.loadedOnce { await model.reload() }
                // Atualiza a cada 60 s, como a página do web (o push cobre o segundo plano).
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(60))
                    if Task.isCancelled { break }
                    if !model.isSelecting { await model.reload() }
                }
            }
            .accessibilityIdentifier("alerts.screen")
    }

    // MARK: Cabeçalho

    private var tabs: [(value: AlertsTabKey, title: String, count: Int?)] {
        var out: [(value: AlertsTabKey, title: String, count: Int?)] = [
            (value: .important, title: "Importantes", count: model.counts?.important),
            (value: .all, title: "Todas", count: model.counts?.unread),
        ]
        for category in AlertCategory.allCases {
            out.append((value: .category(category), title: category.label, count: model.counts?.byCategory[category.rawValue]))
        }
        return out
    }

    private var tabBinding: Binding<AlertsTabKey> {
        Binding(get: { model.tab }, set: { value in Task { await model.setTab(value) } })
    }

    private var readBinding: Binding<Bool> {
        Binding(get: { model.unreadOnly }, set: { value in Task { await model.setUnreadOnly(value) } })
    }

    private var header: some View {
        VStack(spacing: 0) {
            OTabs(selection: tabBinding, tabs: tabs)
                .accessibilityIdentifier("alerts.tabs")
            HStack(spacing: OSpace.sm) {
                HStack(spacing: OSpace.sm) {
                    OChip(title: "Não lidas", isSelected: model.unreadOnly) { readBinding.wrappedValue = true }
                    OChip(title: "Lidas", isSelected: !model.unreadOnly) { readBinding.wrappedValue = false }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Filtrar por leitura")
                .accessibilityIdentifier("alerts.readFilter")
                Spacer(minLength: 0)
                OButton(model.unreadOnly ? "Marcar todas como lidas" : "Marcar todas como não lidas",
                        icon: model.unreadOnly ? .checkDouble : .envelope, variant: .secondary, size: .small,
                        isLoading: model.isBusy) {
                    confirmMarkAll = true
                }
                .disabled(model.loader.items.isEmpty)
                .accessibilityIdentifier("alerts.markAll")
            }
            .padding(.horizontal, OSpace.page)
            .padding(.vertical, OSpace.sm)
        }
        .background(Color.oCanvas)
        .confirmationDialog(model.unreadOnly ? "Marcar todas as notificações desta aba como lidas?" : "Marcar todas as notificações desta aba como não lidas?",
                            isPresented: $confirmMarkAll, titleVisibility: .visible) {
            Button(model.unreadOnly ? "Marcar todas como lidas" : "Marcar todas como não lidas") {
                let read = model.unreadOnly
                Task { await model.markAll(read: read, toasts: toasts) }
            }
            Button("Cancelar", role: .cancel) {}
        }
    }

    // MARK: Lista

    @ViewBuilder
    private var list: some View {
        let loader = model.loader
        List {
            if !loader.loadedOnce && loader.isLoading {
                OSkeletonList()
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.oSurface)
            } else if let error = loader.error, loader.items.isEmpty {
                OErrorState(error: error) { await model.reload() }
                    .frame(minHeight: 360)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            } else if loader.items.isEmpty && loader.loadedOnce {
                OEmptyState(icon: .bellSlash, title: emptyTitle)
                    .frame(minHeight: 360)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            } else {
                ForEach(dayGroups(loader.items), id: \.title) { group in
                    Section {
                        ForEach(group.items) { alert in
                            row(alert)
                        }
                    } header: {
                        Text(group.title)
                            .font(.oFootnote)
                            .foregroundStyle(Color.oTextMuted)
                            .textCase(nil)
                            .accessibilityAddTraits(.isHeader)
                    }
                }
                if loader.isLoadingMore {
                    HStack { Spacer(); ProgressView(); Spacer() }
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                } else if loader.hasMore, loader.loadMoreError != nil {
                    OButton("Tentar novamente", variant: .ghost, size: .small) {
                        Task { await loader.loadMore() }
                    }
                    .frame(maxWidth: .infinity)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(OSpace.md)
        .scrollContentBackground(.hidden)
        .background(Color.oCanvas)
        .environment(\.defaultMinListRowHeight, 1)
        .refreshable { await model.reload() }
        .accessibilityIdentifier("alerts.list")
    }

    private var emptyTitle: String {
        let status = model.unreadOnly ? "não lida" : "lida"
        switch model.tab {
        case .important: return "Nenhuma notificação importante \(status)"
        case .all: return "Nenhuma notificação \(status)"
        case .category: return "Nenhuma notificação \(status) nesta categoria"
        }
    }

    private func row(_ alert: AlertItem) -> some View {
        AlertsRow(
            alert: alert,
            timeZone: timeZone,
            busy: model.pending.contains(alert.id),
            isSelecting: model.isSelecting,
            isSelected: model.selection.contains(alert.id),
            onOpen: { open(alert) },
            onToggleRead: { Task { await model.setRead(alert, alert.isUnread, toasts: toasts) } },
            onToggleImportant: { Task { await model.toggleImportant(alert, toasts: toasts) } },
            onSuggestion: { suggestion in openSuggestion(alert, suggestion) },
            onVote: { suggestion, up in Task { await model.vote(alert, suggestion, up: up, toasts: toasts) } }
        )
        .listRowInsets(EdgeInsets(top: 0, leading: OSpace.lg, bottom: 0, trailing: OSpace.xs))
        .listRowSeparatorTint(Color.oBorderSubtle)
        .listRowBackground(model.selection.contains(alert.id) ? Color.oPrimarySoft : Color.oSurface)
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button {
                Task { await model.setRead(alert, alert.isUnread, toasts: toasts) }
            } label: {
                Label { Text(alert.isUnread ? "Lida" : "Não lida") } icon: { Image(alert.isUnread ? OIcon.check : OIcon.envelope) }
            }
            .tint(Color.oPrimary)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button {
                Task { await model.toggleImportant(alert, toasts: toasts) }
            } label: {
                Label { Text(alert.important ? "Remover" : "Importante") } icon: { Image(OIcon.star) }
            }
            .tint(alert.important ? Color.oTextMuted : Color.oGold)
        }
        .contextMenu {
            Button {
                Task { await model.setRead(alert, alert.isUnread, toasts: toasts) }
            } label: {
                Label(alert.isUnread ? "Marcar como lida" : "Marcar como não lida", icon: alert.isUnread ? .check : .envelope)
            }
            Button {
                Task { await model.toggleImportant(alert, toasts: toasts) }
            } label: {
                Label(alert.important ? "Remover dos importantes" : "Marcar como importante", icon: .star)
            }
            if alert.link != nil {
                Button { open(alert) } label: { Label("Abrir", icon: .externalLink) }
            }
        }
        .task { await model.loader.loadMoreIfNeeded(current: alert) }
    }

    private struct DayGroup {
        let title: String
        let items: [AlertItem]
    }

    /// Grupos de Hoje, Ontem e Anteriores (no fuso da pessoa), na ordem da lista.
    private func dayGroups(_ rows: [AlertItem]) -> [DayGroup] {
        let today = LocalDate(Date(), timeZone: timeZone)
        let yesterday = today.adding(days: -1)
        var buckets: [String: [AlertItem]] = [:]
        for row in rows {
            let day = LocalDate(row.createdAt, timeZone: timeZone)
            let title = day == today ? "Hoje" : (day == yesterday ? "Ontem" : "Anteriores")
            buckets[title, default: []].append(row)
        }
        return ["Hoje", "Ontem", "Anteriores"].compactMap { (title: String) -> DayGroup? in
            guard let items = buckets[title], !items.isEmpty else { return nil }
            return DayGroup(title: title, items: items)
        }
    }

    // MARK: Barra

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            if model.isSelecting {
                Button("OK") {
                    model.isSelecting = false
                    model.selection = []
                }
                .font(.inter(16, .semibold))
                .accessibilityIdentifier("alerts.select.done")
            } else {
                Menu {
                    Button {
                        model.isSelecting = true
                    } label: {
                        Label("Selecionar", icon: .checkSquare)
                    }
                    .disabled(model.loader.items.isEmpty)
                    Button {
                        let read = model.unreadOnly
                        Task { await model.markAll(read: read, toasts: toasts) }
                    } label: {
                        Label(model.unreadOnly ? "Marcar todas como lidas" : "Marcar todas como não lidas",
                              icon: model.unreadOnly ? .checkDouble : .envelope)
                    }
                    .disabled(model.loader.items.isEmpty || model.isBusy)
                    Button {
                        Task { await model.reload() }
                    } label: {
                        Label("Atualizar", icon: .syncAlt)
                    }
                } label: {
                    IconView(.ellipsisV, size: 20).foregroundStyle(Color.oText)
                }
                .accessibilityLabel("Mais ações das notificações")
                .accessibilityIdentifier("alerts.more")
            }
        }
    }

    private var selectionBar: some View {
        let items = model.loader.items
        let allSelected = !items.isEmpty && model.selection.count == items.count
        return HStack(spacing: OSpace.md) {
            Button(allSelected ? "Limpar seleção" : "Selecionar todas") {
                model.selection = allSelected ? [] : Set(items.map(\.id))
            }
            .font(.oSubheadlineMedium)
            .foregroundStyle(Color.oPrimaryText)
            Spacer(minLength: 0)
            Menu {
                ForEach([AlertsListModel.BulkAction.read, .unread, .important, .notImportant], id: \.label) { action in
                    Button {
                        Task { await model.bulk(action, toasts: toasts) }
                    } label: {
                        Label(action.label, icon: action.icon)
                    }
                }
            } label: {
                Text(model.selection.isEmpty ? "Ações" : "Ações (\(model.selection.count))")
                    .oButtonText()
                    .foregroundStyle(Color.oOnPrimary)
                    .padding(.horizontal, 18)
                    .frame(minHeight: OSize.controlSmall)
                    .background(Capsule().fill(Color.oPrimary))
            }
            .disabled(model.selection.isEmpty || model.isBusy)
            .opacity(model.selection.isEmpty ? 0.5 : 1)
            .accessibilityIdentifier("alerts.select.actions")
        }
        .padding(.horizontal, OSpace.page)
        .padding(.vertical, OSpace.md)
        .background(Color.oSurface)
        .overlay(alignment: .top) { ODivider() }
    }

    // MARK: Ações

    /// Com vínculo, marca como lida e abre o destino (fechando a folha); sem vínculo, só fica lida.
    private func open(_ alert: AlertItem) {
        if model.isSelecting {
            if model.selection.contains(alert.id) { model.selection.remove(alert.id) } else { model.selection.insert(alert.id) }
            return
        }
        let current = self.model
        let center = self.toasts
        if alert.isUnread {
            Task { await current.setRead(alert, true, toasts: center) }
        }
        if let link = alert.link {
            router.open(link: link)
        }
    }

    /// Criar (ou redesignar a única audiência ativa) abre o formulário; os demais casos passam pela revisão.
    private func openSuggestion(_ alert: AlertItem, _ suggestion: HearingSuggestion) {
        guard alert.matter != nil else { return }
        let candidates = suggestion.activities.filter(\.canApply)
        let canCreate = session.member?.canCreateActivity(.hearing) != false
        let direct = suggestion.canApply && !readOnly && canCreate
            && (suggestion.action == "CREATE" || (suggestion.action == "RESCHEDULE" && candidates.count == 1))
        if direct {
            openForm(alert, suggestion, activityId: suggestion.action == "RESCHEDULE" ? candidates.first?.id : nil)
        } else {
            review = AlertsHearingReviewRequest(alert: alert, suggestion: suggestion)
        }
    }

    private func openForm(_ alert: AlertItem, _ suggestion: HearingSuggestion, activityId: String?) {
        guard let matter = alert.matter else { return }
        let request = AlertsHearingFormRequest(alertId: alert.id, movementId: suggestion.movementId, matterId: matter.id,
                                               matterTitle: matter.title, activityId: activityId, date: suggestion.date,
                                               activitiesVersion: ChangeFeed.shared.version(for: .activities))
        activeForm = request
        form = request
    }

    private func reviewWantsForm(_ request: AlertsHearingReviewRequest, activityId: String?) {
        review = nil
        let alert = request.alert
        let suggestion = request.suggestion
        let id = suggestion.action == "RESCHEDULE" ? activityId : nil
        // O formulário abre depois que a revisão termina de fechar (uma folha por vez).
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            openForm(alert, suggestion, activityId: id)
        }
    }

    private func formContext(_ request: AlertsHearingFormRequest) -> ActivityFormContext? {
        guard request.activityId == nil else { return nil }
        return ActivityFormContext(matterId: request.matterId, matterTitle: request.matterTitle, date: request.date?.localDate)
    }

    /// Salvou (a lista de atividades mudou): a sugestão deixa de aparecer no aviso.
    private func formDismissed() {
        guard let request = activeForm else { return }
        activeForm = nil
        guard ChangeFeed.shared.version(for: .activities) != request.activitiesVersion else { return }
        let current = self.model
        let center = self.toasts
        Task { await current.markSuggestionHandled(alertId: request.alertId, movementId: request.movementId, toasts: center) }
    }
}

// MARK: - Linha

/// Uma notificação, como no web: ícone da categoria (azul enquanto não lida), título, hora curta, o vínculo, o texto,
/// as sugestões de audiência e, à direita, a bolinha de lida/não lida e a estrela de importante.
private struct AlertsRow: View {
    let alert: AlertItem
    let timeZone: TimeZone
    let busy: Bool
    let isSelecting: Bool
    let isSelected: Bool
    let onOpen: () -> Void
    let onToggleRead: () -> Void
    let onToggleImportant: () -> Void
    let onSuggestion: (HearingSuggestion) -> Void
    let onVote: (HearingSuggestion, Bool) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: OSpace.sm) {
            VStack(alignment: .leading, spacing: 0) {
                Button(action: onOpen) {
                    mainContent
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("alerts.item.\(alert.id)")
                if alert.matter != nil, !alert.hearingSuggestions.isEmpty, !isSelecting {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(alert.hearingSuggestions) { suggestion in
                            AlertsHearingChip(suggestion: suggestion, busy: busy) {
                                onSuggestion(suggestion)
                            } onVote: { up in
                                onVote(suggestion, up)
                            }
                        }
                    }
                    .padding(.leading, 28)
                    .padding(.bottom, OSpace.md)
                }
            }
            if !isSelecting {
                sideButtons
            }
        }
        .opacity(busy ? 0.6 : 1)
    }

    private var mainContent: some View {
        HStack(alignment: .top, spacing: OSpace.md) {
            if isSelecting {
                AlertsSelectionMark(isSelected: isSelected)
            }
            IconView(Self.icon(alert.categoryValue), size: 16)
                .foregroundStyle(alert.isUnread ? Color.oText : Color.oTextMuted)
                .frame(width: 16, height: 22)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: OSpace.sm) {
                    Text(AlertItem.formatText(alert.title))
                        .font(alert.isUnread ? .oHeadline : .oCallout)
                        .foregroundStyle(Color.oText)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: OSpace.xs)
                    Text(timeLabel)
                        .font(.oFootnote)
                        .monospacedDigit()
                        .foregroundStyle(Color.oTextMuted)
                }
                if let context = alert.contextText {
                    Text(context)
                        .font(.oSubheadline)
                        .foregroundStyle(Color.oText)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                if let text = alert.body?.nilIfBlank {
                    Text(AlertItem.formatText(text))
                        .font(.oSubheadline)
                        .foregroundStyle(Color.oTextMuted)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
            }
        }
        .padding(.vertical, OSpace.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
        .accessibilityHint(alert.link == nil ? "" : "Abre o registro")
    }

    private var sideButtons: some View {
        VStack(spacing: 0) {
            Button(action: onToggleRead) {
                Group {
                    if alert.isUnread {
                        Circle().fill(Color.oPrimary)
                    } else {
                        Circle().strokeBorder(Color.oBorder, lineWidth: 1.5)
                    }
                }
                .frame(width: 10, height: 10)
                .frame(width: 36, height: 36)
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .disabled(busy)
            .accessibilityLabel(alert.isUnread ? "Marcar como lida" : "Marcar como não lida")
            .accessibilityIdentifier("alerts.item.read")
            Button(action: onToggleImportant) {
                IconView(.star, size: 16)
                    .foregroundStyle(alert.important ? Color.oGold : Color.oTextSubtle)
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .disabled(busy)
            .accessibilityLabel(alert.important ? "Remover dos importantes" : "Marcar como importante")
            .accessibilityAddTraits(alert.important ? .isSelected : [])
            .accessibilityIdentifier("alerts.item.important")
        }
        .padding(.top, 4)
    }

    private var accessibilityText: String {
        var parts: [String] = []
        if alert.isUnread { parts.append("Não lida") }
        if alert.important { parts.append("Importante") }
        parts.append(AlertItem.formatText(alert.title))
        parts.append(alert.categoryValue.label)
        if let context = alert.contextText { parts.append(context) }
        if let text = alert.body?.nilIfBlank { parts.append(AlertItem.formatText(text)) }
        parts.append(BR.dateTime(alert.createdAt, timeZone: timeZone))
        return parts.joined(separator: ", ")
    }

    /// "agora", "12 min", a hora de hoje e de ontem, e a data das anteriores (sem o ano no ano corrente).
    private var timeLabel: String {
        let minutes = Int(Date().timeIntervalSince(alert.createdAt) / 60)
        if minutes < 1 { return "agora" }
        if minutes < 60 { return "\(minutes) min" }
        let today = LocalDate(Date(), timeZone: timeZone)
        let day = LocalDate(alert.createdAt, timeZone: timeZone)
        if day == today || day == today.adding(days: -1) { return BR.time(alert.createdAt, timeZone: timeZone) }
        return day.year == today.year ? String(format: "%02d/%02d", day.day, day.month) : BR.date(day)
    }

    /// Ícone de cada categoria (ALERT_ICON do web).
    static func icon(_ category: AlertCategory) -> OIcon {
        switch category {
        case .publication: .fileAlt
        case .movement: .globe
        case .lawsuit: .folder
        case .task: .tasks
        case .calendar: .calendarAlt
        case .financial: .usdCircle
        case .customerPortal: .users
        case .integration: .plug
        case .other: .bell
        }
    }
}

/// Marca de seleção (círculo) no modo de seleção.
private struct AlertsSelectionMark: View {
    let isSelected: Bool

    var body: some View {
        ZStack {
            Circle().fill(isSelected ? Color.oPrimary : Color.clear)
            Circle().strokeBorder(isSelected ? Color.oPrimary : Color.oBorder, lineWidth: 1.5)
            if isSelected { IconView(.check, size: 12).foregroundStyle(Color.oOnPrimary) }
        }
        .frame(width: 22, height: 22)
        .padding(.top, 1)
        .accessibilityHidden(true)
    }
}
