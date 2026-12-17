import OrvyaKit
import SwiftUI

/// Atividades do processo (inclui os registros): sempre todas, sem filtros nem delimitações (decisão do dono do produto,
/// 28/11/2026), na ordem padrão do servidor e com rolagem contínua.
struct MatterActivitiesTab: View {
    let matter: MatterDetail
    let refreshToken: Int
    let open: (MatterSheet) -> Void

    @Environment(SessionStore.self) var session
    @State var query: MatterActivityQuery
    @State var items: [MatterActivityRow] = []
    @State var total: Int? = nil
    @State var cursor: String? = nil
    @State var loading = false
    @State var loadingMore = false
    @State var error: Error? = nil
    @State var members: [MemberLookup] = []

    init(matter: MatterDetail, initialStatus: String?, refreshToken: Int, open: @escaping (MatterSheet) -> Void) {
        self.matter = matter
        self.refreshToken = refreshToken
        self.open = open
        // Sempre todas as atividades: o filtro inicial (ex.: "atrasadas" vindo da visão geral) não se aplica.
        var q = MatterActivityQuery()
        q.status = "ALL"
        _query = State(initialValue: q)
    }

    private var linked: MattersLinkedService { MattersLinkedService(client: session.client) }
    private var tz: TimeZone { session.matterTimeZone }

    private var createTypes: [String] {
        guard !session.matterReadOnly else { return [] }
        return ["TASK", "EVENT", "DEADLINE", "HEARING", "RECORD"].filter { t in
            ActivityType(rawValue: t).map { session.member?.canCreateActivity($0) ?? false } ?? false
        }
    }

    var body: some View {
        List {
            Group {
                Section {
                    if loading && items.isEmpty {
                        HStack { Spacer(); ProgressView(); Spacer() }
                    } else if let error, items.isEmpty {
                        ErrorStateView(error: error) { await reload() }
                            .listRowBackground(Color.clear)
                    } else if items.isEmpty {
                        EmptyStateView(title: "Nenhuma atividade", systemImage: "checklist")
                            .listRowBackground(Color.clear)
                    }
                    ForEach(items) { a in
                        RouteLink(AppRoute.activity(id: a.id)) {
                            MatterActivityRowView(activity: a, responsibleName: responsibleName(a), timeZone: tz)
                        }
                        .task { await loadMore(a) }
                    }
                    if loadingMore { HStack { Spacer(); ProgressView(); Spacer() } }
                } header: {
                    MatterSectionHeader(title: total.map { $0 == 1 ? "1 atividade" : "\(BR.integer($0)) atividades" } ?? "Atividades") {
                        if !createTypes.isEmpty {
                            Menu {
                                ForEach(createTypes, id: \.self) { t in
                                    Button {
                                        open(t == "RECORD" ? .record : .activity(type: t, movementId: nil, suggestion: nil))
                                    } label: {
                                        Label(MatterActivityLabels.type(t), systemImage: MatterActivityIcons.symbol(t))
                                    }
                                }
                            } label: {
                                MatterHeaderIcon("plus")
                            }
                            .accessibilityLabel("Adicionar atividade")
                            .accessibilityIdentifier("matters.atividades.adicionar")
                        }
                    }
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .listStyle(.insetGrouped)
        .environment(\.locale, BR.locale)
        .refreshable { await reload() }
        .task(id: reloadKey) { await reload() }
        .task { if members.isEmpty { members = (try? await LookupService(client: session.client).members()) ?? [] } }
        .accessibilityIdentifier("matters.atividades")
    }

    private var reloadKey: String { "\(matter.id)|\(refreshToken)" }

    private var effective: MatterActivityQuery { query }

    private func reload() async {
        loading = true
        defer { loading = false }
        do {
            let page = try await linked.activities(matterId: matter.id, query: effective)
            items = page.items
            total = page.total
            cursor = page.nextCursor
            error = nil
        } catch APIError.cancelled {
        } catch {
            self.error = error
        }
    }

    private func loadMore(_ a: MatterActivityRow) async {
        guard a.id == items.last?.id, let next = cursor, !loadingMore else { return }
        loadingMore = true
        defer { loadingMore = false }
        if let page = try? await linked.activities(matterId: matter.id, query: effective, cursor: next) {
            let known = Set(items.map(\.id))
            items += page.items.filter { !known.contains($0.id) }
            cursor = page.nextCursor
        }
    }

    private func responsibleName(_ a: MatterActivityRow) -> String? {
        if let team = a.responsibleTeam { return "Equipe \(team.name)" }
        guard let id = a.responsibleId else { return nil }
        if id == session.me?.user.id { return session.me?.user.name }
        return members.first { $0.userId == id }?.name
    }
}

/// Linha da atividade: tipo, título, data (vermelha se atrasada), situação e responsável.
struct MatterActivityRowView: View {
    let activity: MatterActivityRow
    let responsibleName: String?
    let timeZone: TimeZone

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: MatterActivityIcons.symbol(activity.type))
                .foregroundStyle(Color.orvyaIcon)
                .frame(width: 22)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(activity.title)
                    .foregroundStyle(Color.orvyaInk)
                    .strikethrough(activity.status == "CANCELED")
                    .lineLimit(2)
                if activity.type == "RECORD", let d = activity.description?.nilIfBlank {
                    Text(MatterHTML.plainText(d)).font(.orvya(.footnote)).foregroundStyle(Color.graphite).lineLimit(3)
                }
                HStack(spacing: 6) {
                    Text(MatterActivityLabels.type(activity.type))
                    if let when { Text(when).foregroundStyle(activity.overdue == true ? Color.statusDanger : Color.graphite) }
                }
                .font(.orvya(.footnote))
                .foregroundStyle(Color.graphite)
                HStack(spacing: 6) {
                    if activity.type != "RECORD" {
                        StatusBadge(text: activity.overdue == true ? "Atrasada" : MatterActivityLabels.status(activity.status),
                                    tone: activity.overdue == true ? .danger : activity.status == "DONE" ? .success : .neutral)
                    }
                    if let p = activity.priority, p > 0 {
                        StatusBadge(text: MatterActivityLabels.priorities.first { $0.value == p }?.label ?? "", tone: p == 3 ? .danger : .warning)
                    }
                    if let responsibleName { Text(responsibleName).font(.orvya(.caption)).foregroundStyle(Color.graphite).lineLimit(1) }
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var when: String? {
        if let s = activity.startAt, activity.allDay != true, activity.type != "DEADLINE" { return BR.dateTime(s, timeZone: timeZone) }
        if let d = activity.dueDate { return BR.date(d) }
        if let s = activity.startAt { return BR.date(s, timeZone: timeZone) }
        return nil
    }
}

/// Prazo, audiência, tarefa ou evento já vinculado ao processo (e ao andamento de origem, quando houver).
struct MatterActivityFormView: View {
    let matter: MatterChoice
    let type: String
    let movementId: String?
    let suggestion: MatterHearingSuggestion?
    let onSaved: () -> Void

    @Environment(SessionStore.self) var session
    @Environment(ToastCenter.self) var toasts
    @Environment(\.dismiss) var dismiss

    @State var titleItems: [MatterActivityTitleItem] = []
    @State var titleItemId = ""
    @State var newTitle = ""
    @State var creatingTitle = false
    @State var taskLists: [MatterTaskList] = []
    @State var taskListId = ""
    @State var responsible: SuggestOption? = nil
    @State var priority = 0
    @State var due = Date()
    @State var taskDue: LocalDate? = nil
    @State var start = Date()
    @State var end = Date().addingTimeInterval(3600)
    @State var allDay = false
    @State var modality = ""
    @State var location = ""
    @State var courthouse = ""
    @State var courtRoom = ""
    @State var meetingUrl = ""
    @State var description = ""
    @State var runner = ActionRunner()
    @State var loadError: Error? = nil
    @State var localErrors: [String: String] = [:]
    @State var prepared = false
    @State var baseline = FormBaseline()
    @State var confirmDiscard = false

    private var typeLabel: String { MatterActivityLabels.type(type) }

    /// O que a pessoa preenche no formulário, para perguntar antes de descartar.
    private struct Snapshot: Equatable {
        let texts: [String]
        let responsibleId: String?
        let priority: Int
        let dates: [Date]
        let taskDue: LocalDate?
        let allDay: Bool
    }

    private var snapshot: Snapshot {
        Snapshot(texts: [titleItemId, newTitle, modality, location, courthouse, courtRoom, meetingUrl, description],
                 responsibleId: responsible?.id, priority: priority, dates: [due, start, end], taskDue: taskDue, allDay: allDay)
    }

    private var dirty: Bool { baseline.isDirty(snapshot) }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    if let error = runner.error, error.fieldMessages.isEmpty {
                        Section { FieldErrorText(message: error.userMessage) }
                    }
                    if let loadError {
                        Section { ErrorStateView(error: loadError) { await retryPrepare() } }
                    }
                    Section {
                        LabeledContent("Processo", value: matter.title)
                        if let suggestion {
                            Text("Sugestão do tribunal: \(suggestion.title)").font(.orvya(.footnote)).foregroundStyle(Color.graphite)
                        }
                    }
                    Section("Título") {
                        Picker("Título", selection: $titleItemId) {
                            Text("Selecione").tag("")
                            ForEach(titleItems) { item in Text(item.name).tag(item.id) }
                        }
                        .accessibilityIdentifier("matters.atividade.titulo")
                        FieldErrorText(message: localErrors["titleItemId"] ?? runner.message(for: "titleItemId") ?? runner.message(for: "title"))
                        TextField("Novo título", text: $newTitle)
                            .submitLabel(.done)
                            .onSubmit { Task { await createTitle() } }
                        // Campo cinza de adicionar, na linha de baixo do novo título (sem o texto azul de link).
                        Button { Task { await createTitle() } } label: {
                            Label("Adicionar", systemImage: "plus")
                        }
                        .orvyaAddField()
                        .disabled(newTitle.trimmingCharacters(in: .whitespaces).isEmpty || creatingTitle)
                    }
                    dateSection
                    if type == "HEARING" { hearingSection }
                    Section {
                        MatterSuggestField(title: "Responsável", type: .responsible, selection: $responsible, placeholder: "Usuário ou equipe", identifier: "matters.atividade.responsavel")
                        FieldErrorText(message: localErrors["responsibleId"] ?? runner.message(for: "responsibleId"))
                        Picker("Prioridade", selection: $priority) {
                            ForEach(MatterActivityLabels.priorities, id: \.value) { Text($0.label).tag($0.value) }
                        }
                        // Tarefa vai para a lista padrão (obrigatória no backend), sem escolha na tela.
                        if type == "TASK" { FieldErrorText(message: runner.message(for: "taskListId")) }
                    }
                    Section("Descrição") {
                        TextField("Observações", text: $description, axis: .vertical)
                            .lineLimit(3...10)
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .navigationTitle("Adicionar \(typeLabel.lowercased())")
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .environment(\.locale, BR.locale)
            .disabled(runner.isRunning)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group {
                    SheetCloseButton("Cancelar") { if dirty { confirmDiscard = true } else { dismiss() } }
                }.orvyaHeaderTint() }
            }
            // Fixo embaixo, com o mesmo texto do título ("Adicionar prazo", "Adicionar audiência"...).
            .orvyaBottomAction("Adicionar \(typeLabel.lowercased())", isLoading: runner.isRunning, identifier: "matters.atividade.salvar") {
                Task { await save() }
            }
            .task {
                await prepare(force: false)
                // Depois do responsável padrão e da sugestão do tribunal: o preenchimento automático não conta como alteração.
                baseline.capture(snapshot)
            }
            .onChange(of: titleItemId) { _, id in
                if description.isEmpty, let d = titleItems.first(where: { $0.id == id })?.defaultDescription { description = d }
            }
            .orvyaDiscardGuard(isDirty: dirty, isBusy: runner.isRunning, isPresented: $confirmDiscard) { dismiss() }
        }
    }

    @ViewBuilder
    private var dateSection: some View {
        Section("Data") {
            switch type {
            case "DEADLINE":
                DatePicker("Prazo", selection: $due, displayedComponents: .date)
                    .accessibilityIdentifier("matters.atividade.prazo")
                FieldErrorText(message: runner.message(for: "dueDate"))
            case "TASK":
                MatterOptionalDateField(title: "Data", date: $taskDue)
            case "EVENT":
                Toggle("Dia inteiro", isOn: $allDay)
                DatePicker("Início", selection: $start, displayedComponents: allDay ? [.date] : [.date, .hourAndMinute])
                DatePicker("Término", selection: $end, in: start..., displayedComponents: allDay ? [.date] : [.date, .hourAndMinute])
                FieldErrorText(message: runner.message(for: "startAt") ?? runner.message(for: "endAt"))
            default:
                DatePicker("Data e hora", selection: $start, displayedComponents: [.date, .hourAndMinute])
                FieldErrorText(message: runner.message(for: "startAt"))
            }
        }
    }

    private var hearingSection: some View {
        Section("Local") {
            Picker("Modalidade", selection: $modality) {
                Text("Não informada").tag("")
                ForEach(MatterActivityLabels.modalities, id: \.value) { Text($0.label).tag($0.value) }
            }
            TextField("Local", text: $location)
            TextField("Fórum", text: $courthouse)
            TextField("Sala", text: $courtRoom)
            TextField("Link da sala virtual (https://)", text: $meetingUrl)
                .keyboardType(.URL)
                .textContentType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            FieldErrorText(message: runner.message(for: "meetingUrl"))
        }
    }

    private func prepare(force: Bool) async {
        guard force || !prepared else { return }
        prepared = true
        let linked = MattersLinkedService(client: session.client)
        if responsible == nil, let me = session.me {
            responsible = SuggestOption(id: me.user.id, label: me.user.name, kind: "USER")
        }
        do {
            titleItems = try await linked.titleItems(type: type)
            if type == "TASK" {
                taskLists = try await linked.taskLists()
                taskListId = taskLists.first { $0.isDefault == true }?.id ?? taskLists.first?.id ?? ""
            }
            loadError = nil
        } catch {
            loadError = error
        }
        if let s = suggestion { applySuggestion(s) }
    }

    /// Nova tentativa depois de um erro de carga: se a pessoa ainda não mexeu em nada, o retrato passa a incluir o que a
    /// carga preencheu (sugestão do tribunal), para isso não contar como alteração.
    private func retryPrepare() async {
        let clean = !dirty
        await prepare(force: true)
        if clean { baseline.capture(snapshot, force: true) }
    }

    /// Formulário preenchido com o que o andamento trouxe (data, hora, modalidade, local, link).
    private func applySuggestion(_ s: MatterHearingSuggestion) {
        if let item = titleItems.first(where: { $0.name.caseInsensitiveCompare(s.title) == .orderedSame }) {
            titleItemId = item.id
        } else {
            newTitle = s.title
        }
        if let d = s.date.flatMap(LocalDate.init(iso:)) {
            let parts = (s.time ?? "09:00").split(separator: ":").compactMap { Int($0) }
            start = matterInstant(d, hour: parts.first ?? 9, minute: parts.count > 1 ? parts[1] : 0, timeZone: session.matterTimeZone)
        }
        modality = s.modality ?? ""
        location = s.location ?? ""
        courthouse = s.courthouse ?? ""
        courtRoom = s.courtRoom ?? ""
        meetingUrl = s.meetingUrl ?? ""
        if description.isEmpty, let e = s.excerpt { description = e }
    }

    private func createTitle() async {
        let name = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        creatingTitle = true
        defer { creatingTitle = false }
        do {
            let item = try await MattersLinkedService(client: session.client).createTitleItem(type: type, name: name)
            titleItems.append(item)
            titleItems.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            titleItemId = item.id
            newTitle = ""
        } catch {
            toasts.error(error)
        }
    }

    private func save() async {
        var errs: [String: String] = [:]
        if titleItemId.isEmpty { errs["titleItemId"] = newTitle.isEmpty ? "Selecione um título cadastrado." : "Toque em Adicionar para cadastrar o título." }
        if responsible == nil { errs["responsibleId"] = "Obrigatório" }
        localErrors = errs
        guard errs.isEmpty, let item = titleItems.first(where: { $0.id == titleItemId }) else { return }
        var input = MatterActivityInput(type: type, title: item.name, titleItemId: item.id, description: description, priority: priority,
                                        matterId: matter.id, sourceMovementId: movementId ?? suggestion?.movementId)
        if responsible?.kind == "TEAM" { input.responsibleTeamId = responsible?.id } else { input.responsibleId = responsible?.id }
        switch type {
        case "DEADLINE":
            input.dueDate = matterLocalDate(due)
        case "TASK":
            input.dueDate = taskDue
            input.taskListId = taskListId.isEmpty ? nil : taskListId
        case "EVENT":
            input.allDay = allDay
            input.startAt = start
            input.endAt = max(end, start)
        default:
            input.startAt = start
            input.modality = modality.isEmpty ? nil : modality
            input.location = location
            input.courthouse = courthouse
            input.courtRoom = courtRoom
            input.meetingUrl = meetingUrl
        }
        let linked = MattersLinkedService(client: session.client)
        let body = input
        let ok = await runner.run { _ in _ = try await linked.createActivity(body) }
        guard ok else { return }
        toasts.success("\(typeLabel) adicionad\(type == "TASK" || type == "HEARING" ? "a" : "o").")
        // A Agenda aberta na aba também mostra a atividade nova.
        ActivityEvents.shared.changed()
        onSaved()
        dismiss()
    }
}

/// Registro do processo (texto, responsável, data e hora), que só existe na aba Atividades.
struct MatterRecordFormView: View {
    let matter: MatterChoice
    let onSaved: () -> Void

    @Environment(SessionStore.self) var session
    @Environment(ToastCenter.self) var toasts
    @Environment(\.dismiss) var dismiss
    @State var text = ""
    @State var responsibleId: String? = nil
    @State var day = Date()
    @State var hasTime = false
    @State var time = Date()
    @State var runner = ActionRunner()
    @State var emptyError: String? = nil
    @State var baseline = FormBaseline()
    @State var confirmDiscard = false

    /// O que a pessoa preenche no formulário, para perguntar antes de descartar.
    private struct Snapshot: Equatable {
        let text: String
        let responsibleId: String?
        let dates: [Date]
        let hasTime: Bool
    }

    private var snapshot: Snapshot {
        Snapshot(text: text, responsibleId: responsibleId, dates: [day, time], hasTime: hasTime)
    }

    private var dirty: Bool { baseline.isDirty(snapshot) }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    if let error = runner.error, error.fieldMessages.isEmpty {
                        Section { FieldErrorText(message: error.userMessage) }
                    }
                    Section { LabeledContent("Processo", value: matter.title) }
                    Section("Registro") {
                        TextField("Texto do registro", text: $text, axis: .vertical)
                            .lineLimit(4...14)
                            .accessibilityIdentifier("matters.registro.texto")
                        FieldErrorText(message: emptyError ?? runner.message(for: "contentHtml"))
                    }
                    Section {
                        MatterMemberField(title: "Responsável", userId: $responsibleId)
                        DatePicker("Data", selection: $day, displayedComponents: .date)
                        Toggle("Informar hora", isOn: $hasTime)
                        if hasTime { DatePicker("Hora", selection: $time, displayedComponents: .hourAndMinute) }
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .navigationTitle("Adicionar registro")
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .environment(\.locale, BR.locale)
            .disabled(runner.isRunning)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group {
                    SheetCloseButton("Cancelar") { if dirty { confirmDiscard = true } else { dismiss() } }
                }.orvyaHeaderTint() }
            }
            .orvyaBottomAction("Adicionar registro", isLoading: runner.isRunning, identifier: "matters.registro.salvar") {
                Task { await save() }
            }
            .task {
                if responsibleId == nil { responsibleId = session.me?.user.id }
                baseline.capture(snapshot)
            }
            .orvyaDiscardGuard(isDirty: dirty, isBusy: runner.isRunning, isPresented: $confirmDiscard) { dismiss() }
        }
    }

    private func save() async {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            emptyError = "Obrigatório"
            return
        }
        emptyError = nil
        let input = MatterRecordInput(contentHtml: MatterHTML.fromPlainText(text), matterId: matter.id, responsibleId: responsibleId,
                                      date: matterLocalDate(day), time: hasTime ? matterTimeString(time) : nil)
        let linked = MattersLinkedService(client: session.client)
        let ok = await runner.run { _ in _ = try await linked.createRecord(input) }
        guard ok else { return }
        toasts.success("Registro adicionado.")
        ActivityEvents.shared.changed()
        onSaved()
        dismiss()
    }
}
