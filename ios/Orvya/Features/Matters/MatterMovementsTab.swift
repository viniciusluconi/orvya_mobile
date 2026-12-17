import OrvyaKit
import SwiftUI

/// Aba Andamentos: pesquisa, fonte (tribunal, manuais, publicações), instância, realce do andamento aberto pela
/// notificação (`movementId`), sugestões de audiência lidas dos andamentos e ações (criar atividade, editar e excluir
/// andamentos manuais).
struct MatterMovementsTab: View {
    let matter: MatterDetail
    let model: MatterDetailModel
    let open: (MatterDetailSheet) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var search = ""
    @State private var query = ""
    @State private var source = "ALL"
    @State private var instanceId = ""
    @State private var items: [MatterMovement] = []
    @State private var total: Int? = nil
    @State private var cursor: String? = nil
    @State private var loading = false
    @State private var loadingMore = false
    @State private var error: Error? = nil
    @State private var loadedOnce = false
    @State private var highlighted: String? = nil
    @State private var pendingFocus: String? = nil
    @State private var started = false
    @State private var suggestions: [String: HearingSuggestion] = [:]
    @State private var deleting: MatterMovement? = nil

    private var readOnly: Bool { session.me?.isReadOnly ?? false }
    private var instance: String? { instanceId.isEmpty ? nil : instanceId }
    private var sourceParam: String? { source == "ALL" ? nil : source }

    var body: some View {
        ScrollViewReader { proxy in
            List {
                // Busca e filtros na largura toda sobre o fundo cinza; os andamentos num cartão branco.
                Section {
                    controls
                        .padding(.horizontal, -OSpace.page)
                        .listRowInsets(EdgeInsets())
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                }
                content
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(OSpace.md)
            .contentMargins(.horizontal, OSpace.page, for: .scrollContent)
            .scrollContentBackground(.hidden)
            .background(Color.oCanvas)
            .environment(\.defaultMinListRowHeight, 1)
            .scrollDismissesKeyboard(.immediately)
            .refreshable { await reload() }
            .accessibilityIdentifier("matter.movements")
            .onChange(of: highlighted) { _, id in
                guard let id else { return }
                Task {
                    try? await Task.sleep(nanoseconds: 150_000_000)
                    proxy.scrollTo(id, anchor: .center)
                    try? await Task.sleep(nanoseconds: 3_000_000_000)
                    if highlighted == id { withAnimation { highlighted = nil } }
                }
            }
        }
        .task(id: "\(instanceId)|\(source)|\(query)|\(model.refreshToken)") {
            if !started {
                started = true
                pendingFocus = model.focusMovementId
                if let initial = model.initialSource, source != initial {
                    source = initial
                    return
                }
            }
            await reload()
        }
        .task(id: search) {
            guard search != query else { return }
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            query = search
        }
        .task(id: model.refreshToken) { await loadSuggestions() }
        .confirmationDialog("Excluir andamento?", isPresented: isPresent($deleting), titleVisibility: .visible, presenting: deleting) { mv in
            Button("Excluir andamento", role: .destructive) { Task { await delete(mv) } }
            Button("Cancelar", role: .cancel) {}
        } message: { _ in
            Text("Esta ação não poderá ser desfeita.")
        }
    }

    // MARK: Controles

    private var controls: some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            HStack(spacing: OSpace.sm) {
                OSearchField(text: $search, placeholder: "Pesquisar andamentos", identifier: "matter.movements.search")
                if !readOnly {
                    OIconButton(.plus, label: "Adicionar andamento", tint: .oText) { open(.movement(nil)) }
                        .accessibilityIdentifier("matter.movements.add")
                }
            }
            .padding(.horizontal, OSpace.page)
            OChips(selection: $source, options: [("ALL", "Todos"), ("AUTOMATIC", "Do tribunal"), ("MANUAL", "Manuais"), ("PUBLICATION", "Publicações")])
            if !matter.instances.isEmpty {
                instanceMenu.padding(.horizontal, OSpace.page)
            }
        }
        .padding(.top, OSpace.sm)
    }

    private var instanceLabel: String {
        if instanceId.isEmpty { return "Todas as instâncias" }
        if instanceId == "ROOT" { return "Processo principal" }
        return matter.instances.first { $0.id == instanceId }?.label ?? "Instância"
    }

    private var instanceMenu: some View {
        Menu {
            Picker("Instância", selection: $instanceId) {
                Text("Todas as instâncias").tag("")
                Text("Processo principal").tag("ROOT")
                ForEach(matter.instances) { i in Text(i.label).tag(i.id) }
            }
        } label: {
            MattersMenuChipLabel(instanceLabel, icon: .landmark, isSelected: !instanceId.isEmpty)
        }
        .accessibilityLabel("Instância: \(instanceLabel)")
    }

    // MARK: Conteúdo

    @ViewBuilder
    private var content: some View {
        if loading && items.isEmpty {
            Section {
                OSkeletonList(rows: 4)
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.oSurface)
            }
        } else if let error, items.isEmpty {
            OErrorState(error: error) { await reload() }
                .frame(minHeight: 300)
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
        } else if items.isEmpty && loadedOnce {
            OEmptyState(icon: .history, title: source == "PUBLICATION" ? "Nenhuma publicação vinculada" : "Nenhum andamento encontrado",
                        message: matter.isMonitored ? "Os andamentos do tribunal aparecem aqui após a coleta automática."
                            : "Adicione andamentos manuais ou vincule o processo ao tribunal.")
                .frame(minHeight: 300)
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
        } else {
            Section {
                ForEach(items) { mv in
                    MattersMovementCard(movement: mv, instanceLabel: label(mv), suggestion: suggestions[mv.id], matterId: matter.id,
                                       showMatter: false, query: query,
                                       onCreate: { type, date in open(.activity(type, date)) },
                                       onVoted: { Task { await loadSuggestions() } })
                        .id(mv.id)
                        .listRowInsets(EdgeInsets(top: 0, leading: OSpace.lg, bottom: 0, trailing: OSpace.lg))
                        .listRowSeparatorTint(Color.oBorderSubtle)
                        .listRowBackground(highlighted == mv.id ? Color.oPrimarySoft : Color.oSurface)
                        .contextMenu { menu(mv) }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            if canDelete(mv) {
                                Button(role: .destructive) { deleting = mv } label: { Label("Excluir", icon: .trashAlt) }
                            }
                            if canEdit(mv) {
                                Button { open(.movement(mv)) } label: { Label("Editar", icon: .edit) }
                                    .tint(Color.oPrimary)
                            }
                        }
                        .task { await loadMoreIfNeeded(mv) }
                }
            } header: {
                if let total, loadedOnce {
                    Text(total == 1 ? "1 andamento" : "\(BR.integer(total)) andamentos")
                        .font(.oFootnote)
                        .foregroundStyle(Color.oTextMuted)
                        .textCase(nil)
                }
            }
            if loadingMore {
                HStack { Spacer(); ProgressView(); Spacer() }
                    .padding(.vertical, OSpace.md)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
        }
    }

    @ViewBuilder
    private func menu(_ mv: MatterMovement) -> some View {
        if !readOnly {
            ForEach([ActivityType.deadline, .hearing, .task].filter { session.member?.canCreateActivity($0) ?? false }, id: \.self) { type in
                Button { open(.activity(type, nil)) } label: {
                    Label("Criar \(type.label.lowercased())", icon: MattersActivityStyle.icon(type))
                }
            }
        }
        if canEdit(mv) {
            Button { open(.movement(mv)) } label: { Label("Editar andamento", icon: .edit) }
        }
        Button {
            UIPasteboard.general.string = MatterHTML.plainText(mv.contentHtml)
            toasts.success("Texto do andamento copiado.")
        } label: { Label("Copiar texto", icon: .copy) }
        if canDelete(mv) {
            Button(role: .destructive) { deleting = mv } label: { Label("Excluir andamento", icon: .trashAlt) }
        }
    }

    private func canEdit(_ mv: MatterMovement) -> Bool { !readOnly && mv.isManual && mv.permissions?.canEdit == true }
    private func canDelete(_ mv: MatterMovement) -> Bool { !readOnly && mv.permissions?.canDelete == true }

    private func label(_ mv: MatterMovement) -> String? {
        guard let iid = mv.instanceId else { return nil }
        return matter.instances.first { $0.id == iid }?.label
    }

    // MARK: Carga

    /// Primeira página; com andamento a realçar, carrega até a posição dele.
    private func reload() async {
        let service = model.service
        let id = matter.id
        let q = query.nilIfBlank
        let src = sourceParam
        let inst = instance
        loading = true
        defer { loading = false }
        do {
            var limit = 30
            if let focus = pendingFocus {
                do {
                    let position = try await service.movementPosition(id, movementId: focus, q: q, source: src, instanceId: inst)
                    limit = min(200, max(30, position + 10))
                } catch {
                    pendingFocus = nil
                }
            }
            let page = try await service.movements(id, limit: limit, q: q, source: src, instanceId: inst)
            items = page.items
            total = page.total
            cursor = page.nextCursor
            error = nil
            loadedOnce = true
            if let focus = pendingFocus {
                var rounds = 0
                while !items.contains(where: { $0.id == focus }), let next = cursor, rounds < 20 {
                    let more = try await service.movements(id, limit: 200, cursor: next, q: q, source: src, instanceId: inst)
                    items += more.items
                    cursor = more.nextCursor
                    rounds += 1
                }
                pendingFocus = nil
                model.focusMovementId = nil
                if items.contains(where: { $0.id == focus }) { highlighted = focus }
            }
        } catch APIError.cancelled {
        } catch is CancellationError {
        } catch {
            self.error = error
            loadedOnce = true
        }
    }

    private func loadMoreIfNeeded(_ mv: MatterMovement) async {
        guard mv.id == items.last?.id, let next = cursor, !loadingMore else { return }
        let service = model.service
        let id = matter.id
        loadingMore = true
        defer { loadingMore = false }
        if let page = try? await service.movements(id, limit: 30, cursor: next, q: query.nilIfBlank, source: sourceParam, instanceId: instance) {
            let known = Set(items.map(\.id))
            items += page.items.filter { !known.contains($0.id) }
            cursor = page.nextCursor
        }
    }

    private func loadSuggestions() async {
        guard matter.isLawsuit else { return }
        guard let list = try? await AlertsService(client: session.client).matterSuggestions(matterId: matter.id) else { return }
        var map: [String: HearingSuggestion] = [:]
        for s in list where s.feedback != "DOWN" { map[s.movementId] = s }
        suggestions = map
    }

    private func delete(_ mv: MatterMovement) async {
        let service = model.service
        if await mattersRun(toasts, success: "O andamento foi excluído.", { try await service.deleteMovement(mv.matterId, movementId: mv.id) }) {
            items.removeAll { $0.id == mv.id }
            ChangeFeed.shared.bump(.matters)
        }
    }
}

// MARK: - Andamento

/// Um andamento no formato das consultas dos tribunais: data, movimento (nome em destaque e complemento), selos,
/// "movimentado por", atividades criadas a partir dele e a sugestão de audiência.
struct MattersMovementCard: View {
    let movement: MatterMovement
    var instanceLabel: String?
    var suggestion: HearingSuggestion?
    var matterId: String
    var showMatter = false
    var query = ""
    var onCreate: ((ActivityType, Date?) -> Void)?
    var onVoted: (() -> Void)?
    @Environment(SessionStore.self) private var session

    init(movement: MatterMovement, instanceLabel: String? = nil, suggestion: HearingSuggestion? = nil, matterId: String, showMatter: Bool = false,
         query: String = "", onCreate: ((ActivityType, Date?) -> Void)? = nil, onVoted: (() -> Void)? = nil) {
        self.movement = movement
        self.instanceLabel = instanceLabel
        self.suggestion = suggestion
        self.matterId = matterId
        self.showMatter = showMatter
        self.query = query
        self.onCreate = onCreate
        self.onVoted = onVoted
    }

    private var tz: TimeZone { session.me?.timeZone ?? .current }
    private var parsed: MatterMovementText { movement.parsed }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(dateText).font(.oFootnoteMedium).foregroundStyle(Color.oTextMuted).monospacedDigit()
                if let kind = parsed.kind {
                    OBadge(kind.rawValue, tone: tone(kind))
                }
                Spacer(minLength: 0)
            }
            if showMatter, let mm = movement.matter {
                NavigationLink(value: AppRoute.matter(id: mm.id, tab: "events", movementId: movement.id)) {
                    Text(mm.title)
                        .font(.oSubheadlineMedium)
                        .foregroundStyle(Color.oPrimaryText)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                .buttonStyle(.borderless)
            }
            text
            meta
            ForEach(movement.linkedActivities ?? []) { a in
                NavigationLink(value: AppRoute.activity(id: a.id)) {
                    HStack(spacing: 5) {
                        IconView(.calendarCheck, size: 12)
                        Text(activityText(a)).lineLimit(2).multilineTextAlignment(.leading)
                    }
                    .font(.oFootnote)
                    .foregroundStyle(Color.oPrimaryText)
                }
                .buttonStyle(.borderless)
            }
            if let suggestion {
                MatterHearingSuggestionBox(suggestion: suggestion, matterId: matterId, timeZone: tz, onCreate: onCreate, onVoted: onVoted)
            }
        }
        .padding(.vertical, OSpace.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("matter.movement.\(movement.id)")
    }

    @ViewBuilder
    private var text: some View {
        if movement.isManual && query.isEmpty {
            MattersExpandableText(text: MatterHTML.plainText(movement.contentHtml))
        } else {
            if !parsed.title.isEmpty {
                Text(parsed.title).font(.oHeadline).foregroundStyle(Color.oText).textSelection(.enabled)
            }
            if !parsed.body.isEmpty {
                MattersExpandableText(text: parsed.body, color: parsed.title.isEmpty ? Color.oText : Color.oTextMuted)
            }
        }
    }

    @ViewBuilder
    private var meta: some View {
        let by = movement.movedBy
        if movement.isManual || movement.source == "PUBLICATION" || movement.shareWithClient || instanceLabel != nil {
            HStack(spacing: 6) {
                if movement.isManual { OBadge("Registro manual", tone: .neutral) }
                if movement.source == "PUBLICATION" { OBadge("Publicação", tone: .primary, icon: .bullhorn) }
                if movement.shareWithClient { OBadge("Compartilhado com o cliente", tone: .success) }
                if let instanceLabel { Text(instanceLabel).font(.oCaption).foregroundStyle(Color.oTextMuted).lineLimit(1) }
            }
        }
        if let by {
            Text("Movimentado por \(by)").font(.oFootnote).foregroundStyle(Color.oTextMuted).lineLimit(1)
        }
    }

    private var dateText: String {
        let day = BR.date(movement.occurredAt, timeZone: tz)
        let time = BR.time(movement.occurredAt, timeZone: tz)
        return time == "00:00" ? day : "\(day) · \(time)"
    }

    private func activityText(_ a: MatterMovementActivity) -> String {
        [a.title, a.startAt.map { BR.dateTime($0, timeZone: tz) }, a.status != "OPEN" ? MatterActivityLabels.status(a.status) : nil]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    private func tone(_ kind: MatterMovementKind) -> OTone {
        switch kind {
        case .hearing: .navy
        case .summons: .warning
        case .deadline: .danger
        case .decision: .primary
        }
    }
}

/// Sugestão de audiência lida do andamento: criar, abrir ou cancelar a audiência apontada e votar se está correta.
private struct MatterHearingSuggestionBox: View {
    let suggestion: HearingSuggestion
    let matterId: String
    let timeZone: TimeZone
    let onCreate: ((ActivityType, Date?) -> Void)?
    let onVoted: (() -> Void)?
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(AppRouter.self) private var router
    @State private var cancelling: HearingSuggestion.Candidate? = nil

    private var readOnly: Bool { session.me?.isReadOnly ?? false }

    var body: some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            HStack(spacing: 6) {
                IconView(.sparkles, size: 12).foregroundStyle(Color.oCaptain)
                Text(suggestion.eventLabel).font(.oFootnoteMedium).foregroundStyle(Color.oText)
                if suggestion.isLowConfidence { OBadge("Confira", tone: .warning) }
                Spacer(minLength: 0)
            }
            Text(suggestion.summary).font(.oFootnote).foregroundStyle(Color.oTextMuted)
            actions
            votes
        }
        .padding(OSpace.md)
        .background(Color.oCaptainSoft, in: RoundedRectangle(cornerRadius: ORadius.control, style: .continuous))
        .confirmationDialog("Cancelar audiência?", isPresented: isPresent($cancelling), titleVisibility: .visible, presenting: cancelling) { c in
            Button("Cancelar audiência", role: .destructive) { Task { await cancel(c) } }
            Button("Voltar", role: .cancel) {}
        } message: { c in
            Text("A audiência “\(c.title)” será marcada como cancelada.")
        }
    }

    @ViewBuilder
    private var actions: some View {
        if !readOnly, suggestion.canApply {
            switch suggestion.action {
            case "CREATE":
                OButton("Criar audiência", icon: .calendarPlus, size: .small) { onCreate?(.hearing, startDate) }
            case "CANCEL":
                ForEach(suggestion.activities.filter(\.canApply)) { c in
                    OButton("Cancelar “\(c.title)”", icon: .ban, variant: .dangerGhost, size: .small) { cancelling = c }
                }
            default:
                ForEach(suggestion.activities) { c in
                    OButton("Abrir “\(c.title)”", icon: .externalLink, variant: .ghost, size: .small) { router.push(.activity(id: c.id)) }
                }
            }
        }
    }

    private var votes: some View {
        HStack(spacing: OSpace.sm) {
            Text("A leitura está correta?").font(.oCaption).foregroundStyle(Color.oTextMuted)
            Spacer(minLength: 0)
            voteButton(up: true)
            voteButton(up: false)
        }
    }

    private func voteButton(up: Bool) -> some View {
        let selected = suggestion.feedback == (up ? "UP" : "DOWN")
        return Button {
            Task { await vote(up: up, selected: selected) }
        } label: {
            IconView(up ? .thumbsUp : .thumbsDown, size: 16)
                .foregroundStyle(selected ? Color.oPrimary : Color.oTextMuted)
                .frame(width: 32, height: 32)
                .background(Circle().fill(selected ? Color.oPrimarySoft : Color.clear))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(up ? "Leitura correta" : "Leitura incorreta")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// Data e hora sugeridas, no fuso da pessoa.
    private var startDate: Date? {
        guard let d = suggestion.date else { return nil }
        var comps = DateComponents(year: d.year, month: d.month, day: d.day, hour: 9, minute: 0)
        if let time = suggestion.time {
            let parts = time.split(separator: ":").compactMap { Int($0) }
            if parts.count >= 2 {
                comps.hour = parts[0]
                comps.minute = parts[1]
            }
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.date(from: comps)
    }

    private func vote(up: Bool, selected: Bool) async {
        let service = AlertsService(client: session.client)
        let id = matterId
        let movementId = suggestion.movementId
        await mattersRun(toasts, success: nil) {
            if selected {
                try await service.removeMatterSuggestionVote(matterId: id, movementId: movementId)
            } else {
                try await service.voteMatterSuggestion(matterId: id, movementId: movementId, up: up)
            }
        }
        onVoted?()
    }

    private func cancel(_ c: HearingSuggestion.Candidate) async {
        let linked = MattersLinkedService(client: session.client)
        let movementId = suggestion.movementId
        if await mattersRun(toasts, success: "Audiência cancelada.", { try await linked.cancelActivity(c.id, sourceMovementId: movementId) }) {
            ChangeFeed.shared.bump(.activities)
            onVoted?()
        }
    }
}

// MARK: - Andamentos de todos os processos

/// Andamentos globais (`/app/matters/history` do web): todos os processos visíveis, com pesquisa e fonte.
struct MattersAllMovementsScreen: View {
    @Environment(SessionStore.self) private var session
    @State private var model: MattersAllMovementsModel? = nil

    var body: some View {
        Group {
            if let model {
                MattersAllMovementsList(model: model)
            } else {
                OLoadingView()
            }
        }
        .oScreenBackground()
        .navigationTitle("Andamentos")
        .navigationBarTitleDisplayMode(.inline)
        .task { if model == nil { model = MattersAllMovementsModel(client: session.client) } }
    }
}

@MainActor
@Observable
final class MattersAllMovementsModel {
    let service: MattersService
    var q = ""
    var source = "ALL"
    @ObservationIgnored private(set) var loader: PagedLoader<MatterMovement>!

    init(client: APIClient) {
        service = MattersService(client: client)
        loader = PagedLoader { [weak self] cursor in
            guard let self else { return Page(items: [], nextCursor: nil, total: 0) }
            return try await self.service.allMovements(limit: 30, cursor: cursor, q: self.q.nilIfBlank, source: self.source == "ALL" ? nil : self.source)
        }
    }
}

private struct MattersAllMovementsList: View {
    @Bindable var model: MattersAllMovementsModel
    @State private var search = ""

    var body: some View {
        OPagedList(model.loader, emptyIcon: .history, emptyTitle: "Nenhum andamento encontrado") {
            VStack(alignment: .leading, spacing: OSpace.sm) {
                OSearchField(text: $search, placeholder: "Pesquisar andamentos", identifier: "matters.movements.search")
                    .padding(.horizontal, OSpace.page)
                OChips(selection: $model.source, options: [("ALL", "Todos"), ("AUTOMATIC", "Do tribunal"), ("MANUAL", "Manuais")])
            }
            .padding(.vertical, OSpace.sm)
        } row: { mv in
            MattersMovementCard(movement: mv, matterId: mv.matterId, showMatter: true, query: model.q)
        }
        .task(id: search) {
            guard search != model.q else { return }
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            model.q = search
            await model.loader.reload()
        }
        .onChange(of: model.source) { _, _ in Task { await model.loader.reload() } }
    }
}

// MARK: - Formulário do andamento manual

/// Andamento manual (criar e editar): data, horário opcional, texto, responsável, instância e compartilhar com o cliente.
struct MatterMovementFormSheet: View {
    let matter: MatterDetail
    let movement: MatterMovement?
    let onSaved: () -> Void
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date()
    @State private var hasTime = false
    @State private var time = Date()
    @State private var text = ""
    @State private var responsible: String? = nil
    @State private var instanceId = ""
    @State private var share = false
    @State private var runner = ActionRunner()
    @State private var prepared = false
    @State private var localError: String? = nil

    init(matter: MatterDetail, movement: MatterMovement?, onSaved: @escaping () -> Void) {
        self.matter = matter
        self.movement = movement
        self.onSaved = onSaved
    }

    private var tz: TimeZone { session.me?.timeZone ?? .current }

    var body: some View {
        OFormSheet(movement == nil ? "Adicionar andamento" : "Editar andamento", isSaving: runner.isRunning,
                   error: localError ?? runner.error?.userMessage) {
            Task { await save() }
        } content: {
            ODateField("Data", date: $date, required: true)
            OToggleRow("Informar horário", isOn: $hasTime)
            if hasTime {
                ODateField("Horário", date: $time, components: [.hourAndMinute])
            }
            OTextArea("Andamento", text: $text, placeholder: "Descreva o andamento", minHeight: 140,
                      error: runner.message(for: "contentHtml"), identifier: "matter.movement.text")
            OMemberField("Responsável", selection: $responsible)
            if !matter.instances.isEmpty {
                OSelectField("Instância", selection: $instanceId,
                             options: [("", "Processo principal")] + matter.instances.map { ($0.id, $0.label) })
            }
            OToggleRow("Compartilhar com o cliente", subtitle: "O andamento aparece no portal do cliente.", isOn: $share)
        }
        .task { prepare() }
    }

    private func prepare() {
        guard !prepared else { return }
        prepared = true
        responsible = session.me?.user.id
        guard let movement else { return }
        date = LocalDate(movement.occurredAt, timeZone: tz).localDate
        let t = BR.time(movement.occurredAt, timeZone: tz)
        hasTime = t != "00:00"
        let parts = t.split(separator: ":").compactMap { Int($0) }
        if parts.count == 2 {
            time = Calendar.current.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: Date()) ?? Date()
        }
        text = MatterHTML.toEditableText(movement.contentHtml)
        responsible = movement.responsibleId
        instanceId = movement.instanceId ?? ""
        share = movement.shareWithClient
    }

    private func save() async {
        guard let html = text.nilIfBlank.map({ MatterHTML.fromPlainText($0) }) else {
            localError = "Descreva o andamento."
            return
        }
        localError = nil
        let input = MatterMovementInput(contentHtml: html, responsibleId: responsible, date: LocalDate(date),
                                        time: hasTime ? BR.time(time) : nil,
                                        instanceId: instanceId.isEmpty ? nil : instanceId, shareWithClient: share)
        let service = MattersService(client: session.client)
        let matterId = matter.id
        let editing = movement?.id
        let ok = await runner.run { _ in
            if let editing {
                _ = try await service.updateMovement(matterId, movementId: editing, input)
            } else {
                _ = try await service.createMovement(matterId, input)
            }
        }
        guard ok else { return }
        toasts.success(editing == nil ? "Andamento adicionado." : "Andamento salvo.")
        onSaved()
        dismiss()
    }
}
