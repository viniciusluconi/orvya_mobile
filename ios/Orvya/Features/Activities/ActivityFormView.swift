import OrvyaKit
import SwiftUI

/// Formulário de criação e edição de tarefa, evento, prazo e audiência (`ActivityFormModal` do web).
struct ActivityFormView: View {
    let request: ActivityFormRequest

    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var existing: ActivityDetail?
    @State private var loadError: Error?
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Group {
                if request.editId == nil || existing != nil {
                    ActivityFormContent(type: existing?.activity.type ?? request.type, context: request.context, existing: existing) {
                        existing = nil
                        loaded = false
                        Task { await load() }
                    }
                } else if let loadError {
                    ErrorStateView(error: loadError) { await load() }
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } } }
                } else {
                    LoadingStateView()
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } } }
                }
            }
            .navigationTitle(request.editId == nil ? request.type.addTitle : (existing?.activity.type ?? request.type).editTitle)
            .navigationBarTitleDisplayMode(.inline)
        }
        .task { if request.editId != nil, !loaded { await load() } }
    }

    private func load() async {
        guard let id = request.editId else { return }
        do {
            existing = try await ActivitiesService(client: session.client).detail(id: id)
            loadError = nil
            loaded = true
        } catch {
            loadError = error
        }
    }
}

private struct ActivityFormContent: View {
    let type: ActivityType
    let context: ActivityFormContext
    let existing: ActivityDetail?
    /// Recarrega a versão mais recente depois de um conflito de versão.
    let reload: () -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var directory = ActivityDirectory.shared

    // Campos do formulário.
    @State private var titleItem: ActivityTitleCatalogItem?
    @State private var dueEnabled = false
    @State private var dueDate = Date()
    @State private var start = Date()
    @State private var end = Date()
    @State private var hearingEndEnabled = false
    @State private var allDay = false
    @State private var taskListId = ""
    @State private var matter: SuggestOption?
    @State private var responsible: ResponsibleChoice?
    @State private var participants: Set<String> = []
    @State private var priority = 0
    @State private var location = ""
    @State private var modality = ""
    @State private var courthouse = ""
    @State private var courtRoom = ""
    @State private var meetingUrl = ""
    @State private var alertAmount = ""
    @State private var alertUnit = "HOURS"
    @State private var externalEmails = ""
    @State private var recurrenceRule = ""
    @State private var recurrenceUntil: LocalDate?
    @State private var description = ""
    @State private var pendingFiles: [PickedFile] = []

    @State private var lists: [ActivityTaskList] = []
    @State private var newListName = ""
    @State private var showNewList = false
    @State private var showRecurrence = false
    @State private var askScope = false
    @State private var localErrors: [String: String] = [:]
    @State private var runner = ActionRunner()
    @State private var seeded = false
    @State private var seededVersion = 0
    @State private var lastGeneratedDescription = ""
    @State private var confirmDiscard = false
    @State private var conflict = false

    private var timed: Bool { type == .event || type == .hearing }
    private var online: Bool { ActivityModality.isOnline(modality) }
    private var legacyTitle: String? {
        guard let a = existing?.activity, a.titleItemId == nil else { return nil }
        return a.title
    }

    var body: some View {
        let tz = session.activityTimeZone
        Form {
            if let s = context.hearingSuggestion {
                Section { Text("Sugestão do tribunal: \(s.title)").font(.footnote).foregroundStyle(.secondary) }
            }
            if conflict {
                Section {
                    BannerView(text: "Esta atividade foi alterada por outra pessoa. Recarregue para ver a versão mais recente.", tone: .warning)
                    Button("Recarregar a versão mais recente") { reload() }
                }
            }
            Section {
                NavigationLink {
                    ActivityTitlePicker(type: type, selection: $titleItem, legacyTitle: legacyTitle) { item in selectTitle(item) }
                } label: {
                    LabeledContent("Título") {
                        Text(titleItem?.name ?? legacyTitle.map { "\($0) (título atual)" } ?? "Selecione um título")
                            .foregroundStyle(titleItem == nil && legacyTitle == nil ? .secondary : .primary)
                            .lineLimit(2)
                    }
                }
                .accessibilityIdentifier("activities.titulo")
                FieldErrorText(message: error("titleItemId") ?? error("title"))
            } header: {
                Text("Título d\(type.article) \(type.noun)")
            }

            whenSection
            if type != .task { alertSection }
            if timed { placeSection }

            Section {
                if type == .task {
                    Picker("Lista de tarefas", selection: $taskListId) {
                        ForEach(lists) { l in Text(l.name).tag(l.id) }
                    }
                    .accessibilityIdentifier("activities.lista.tarefas")
                    Button("Criar nova lista") { newListName = ""; showNewList = true }
                    FieldErrorText(message: error("taskListId"))
                }
                EntityPicker(title: matterLabel, type: type == .task || type == .event ? .matterOrConsultation : .matter, selection: $matter)
                FieldErrorText(message: error("matterId") ?? error("consultationId"))
                NavigationLink {
                    ResponsibleList(current: responsible, popsOnSelect: true) { choice in responsible = choice }
                        .navigationTitle("Responsável")
                } label: {
                    LabeledContent("Responsável") { Text(responsibleLabel).foregroundStyle(responsible == nil ? .secondary : .primary) }
                }
                .accessibilityIdentifier("activities.responsavel")
                FieldErrorText(message: error("responsibleId") ?? error("responsibleTeamId"))
                NavigationLink {
                    MemberPicker(title: "Envolver mais pessoas", selection: $participants)
                } label: {
                    LabeledContent("Envolvidos") {
                        Text(participants.isEmpty ? "Ninguém" : participants.map { directory.name($0) }.sorted().joined(separator: ", "))
                            .foregroundStyle(.secondary).lineLimit(2)
                    }
                }
                FieldErrorText(message: error("participantIds"))
                if type == .task {
                    Picker("Prioridade", selection: $priority) {
                        ForEach(ActivityPriority.levels, id: \.self) { Text(ActivityPriority.label($0)).tag($0) }
                    }
                }
            } footer: {
                Text("Os envolvidos veem a atividade e recebem notificações.")
            }

            if type == .event {
                Section("Enviar resumo a pessoas externas") {
                    TextField("E-mails separados por vírgula", text: $externalEmails)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    FieldErrorText(message: error("externalEmails"))
                }
            }

            Section("Observações") {
                TextField("Digite as observações", text: $description, axis: .vertical)
                    .lineLimit(3...12)
                    .accessibilityIdentifier("activities.observacoes")
                FieldErrorText(message: error("description"))
            }

            if existing == nil {
                Section {
                    PickedFilesList(files: $pendingFiles)
                    AttachmentPicker(files: $pendingFiles)
                } header: {
                    Text("Anexos")
                } footer: {
                    Text("Enviados depois de salvar.")
                }
            }
        }
        .environment(\.timeZone, tz)
        .disabled(runner.isRunning)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancelar") { if isDirty { confirmDiscard = true } else { dismiss() } }
                    .disabled(runner.isRunning)
            }
            ToolbarItem(placement: .confirmationAction) {
                if runner.isRunning {
                    ProgressView()
                } else {
                    Button("Salvar") { Task { await submit() } }
                        .accessibilityIdentifier("activities.salvar")
                }
            }
        }
        .interactiveDismissDisabled(runner.isRunning || isDirty)
        .confirmationDialog("Descartar as alterações?", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Descartar", role: .destructive) { dismiss() }
            Button("Continuar editando", role: .cancel) {}
        }
        .confirmationDialog("Editar evento recorrente", isPresented: $askScope, titleVisibility: .visible) {
            Button("Somente esta") { Task { await save(following: false) } }
            Button("Esta e as próximas") { Task { await save(following: true) } }
                .accessibilityIdentifier("activities.escopo.proximas")
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Aplicar as alterações só a esta ocorrência ou também às próximas?")
        }
        .alert("Nova lista de tarefas", isPresented: $showNewList) {
            TextField("Nome da lista", text: $newListName)
            Button("Criar") { Task { await createList() } }
            Button("Cancelar", role: .cancel) {}
        }
        .sheet(isPresented: $showRecurrence) {
            RecurrenceSheet(rule: recurrenceRule, until: recurrenceUntil) { rule, until in
                recurrenceRule = rule
                recurrenceUntil = until
            }
        }
        .task {
            await directory.ensure(session)
            if !seeded { seed() }
            await loadLists()
        }
    }

    // MARK: Seções por tipo

    @ViewBuilder private var whenSection: some View {
        switch type {
        case .task:
            Section("Data") {
                Toggle("Com data", isOn: $dueEnabled)
                if dueEnabled { DatePicker("Data", selection: $dueDate, displayedComponents: [.date]) }
                FieldErrorText(message: error("dueDate"))
            }
        case .deadline:
            Section("Data limite") {
                DatePicker("Data limite", selection: $dueDate, displayedComponents: [.date])
                    .accessibilityIdentifier("activities.dataLimite")
                FieldErrorText(message: error("dueDate"))
            }
        case .event:
            Section {
                Toggle("Dia inteiro", isOn: $allDay)
                DatePicker("De", selection: $start, displayedComponents: eventComponents)
                    .onChange(of: start) { _, new in
                        // Mantém a duração ao mover o início (não na carga do formulário).
                        if let last = lastStart, last != new { end = end.addingTimeInterval(new.timeIntervalSince(last)) }
                        lastStart = new
                    }
                DatePicker("Até", selection: $end, in: start..., displayedComponents: eventComponents)
                FieldErrorText(message: error("startAt") ?? error("endAt"))
                Button {
                    showRecurrence = true
                } label: {
                    LabeledContent("Recorrência") {
                        Text(recurrenceRule.isEmpty ? "Não se repete" : recurrenceSummary)
                    }
                }
                .foregroundStyle(.primary)
                if !recurrenceRule.isEmpty {
                    Button("Remover recorrência", role: .destructive) { recurrenceRule = ""; recurrenceUntil = nil }
                }
                FieldErrorText(message: error("recurrenceRule") ?? error("recurrenceUntil"))
            } header: { Text("Quando") }
        case .hearing:
            Section("Quando") {
                DatePicker("Data e hora de início", selection: $start, displayedComponents: [.date, .hourAndMinute])
                Toggle("Informar término", isOn: $hearingEndEnabled)
                if hearingEndEnabled {
                    DatePicker("Até", selection: $end, displayedComponents: [.hourAndMinute])
                }
                FieldErrorText(message: error("startAt") ?? error("endAt"))
            }
        case .record:
            EmptyView()
        }
    }

    private var alertSection: some View {
        Section {
            HStack {
                TextField("Antecedência", text: $alertAmount)
                    .keyboardType(.numberPad)
                    .frame(maxWidth: 120)
                    .accessibilityLabel("Antecedência do aviso")
                Spacer()
                if type == .deadline {
                    Text(alertAmount == "1" ? "dia antes" : "dias antes").foregroundStyle(.secondary)
                } else {
                    Picker("Unidade", selection: $alertUnit) {
                        Text(alertAmount == "1" ? "hora antes" : "horas antes").tag("HOURS")
                        Text(alertAmount == "1" ? "dia antes" : "dias antes").tag("DAYS")
                    }
                    .labelsHidden()
                }
            }
            FieldErrorText(message: error("alertAmount") ?? error("alertUnit"))
        } header: {
            Text("Avisar com antecedência")
        } footer: {
            Text("Em branco, sem aviso antecipado.")
        }
    }

    private var placeSection: some View {
        Section("Local") {
            Picker("Modalidade", selection: $modality) {
                Text("Selecione").tag("")
                ForEach(ActivityModality.all, id: \.self) { Text(ActivityModality.label($0)).tag($0) }
            }
            if online {
                TextField("Link (https://)", text: $meetingUrl)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                FieldErrorText(message: error("meetingUrl"))
            } else {
                TextField("Endereço ou local", text: $location)
                if type == .hearing {
                    TextField("Fórum", text: $courthouse)
                    TextField("Sala do fórum", text: $courtRoom)
                }
                FieldErrorText(message: error("location") ?? error("courthouse") ?? error("courtRoom"))
            }
        }
    }

    // MARK: Apoio

    private var eventComponents: DatePickerComponents { allDay ? .date : [.date, .hourAndMinute] }

    private var matterLabel: String {
        switch type {
        case .task, .event: "Processo ou atendimento"
        case .hearing: "Processo (obrigatório)"
        default: "Processo"
        }
    }

    private var responsibleLabel: String {
        switch responsible {
        case let .user(id): directory.name(id)
        case let .team(id): directory.teamName(id) ?? existing?.activity.responsibleTeam?.name ?? "Equipe"
        case nil: "Selecione"
        }
    }

    private var recurrenceSummary: String {
        let until = recurrenceUntil.map { " até \(BR.date($0))" } ?? ""
        return ActivityRecurrence.label(recurrenceRule) + until
    }

    private var isDirty: Bool {
        guard seeded else { return false }
        return payload() != seededPayload || !pendingFiles.isEmpty
    }

    @State private var seededPayload: ActivityInput?
    @State private var lastStart: Date?

    private func error(_ field: String) -> String? { localErrors[field] ?? runner.message(for: field) }

    private func seed() {
        let tz = session.activityTimeZone
        let me = session.me?.user.id
        let s = context.hearingSuggestion
        if let d = existing {
            let a = d.activity
            titleItem = a.titleItemId.map { ActivityTitleCatalogItem(id: $0, type: a.type.rawValue, name: a.title, defaultDescription: nil) }
            dueEnabled = a.dueDate != nil
            dueDate = ActivityClock.noon(a.dueDate ?? LocalDate(Date(), timeZone: tz), tz)
            start = a.startAt ?? ActivityClock.nextHalfHour(tz)
            end = a.endAt ?? start.addingTimeInterval(1800)
            hearingEndEnabled = a.type == .hearing && a.endAt != nil
            allDay = a.allDay
            taskListId = a.taskListId ?? ""
            if let m = a.matter {
                matter = SuggestOption(id: m.id, label: m.title, kind: "MATTER")
            } else if let c = a.consultation {
                matter = SuggestOption(id: c.id, label: c.subject, kind: "CONSULTATION")
            }
            responsible = a.responsibleTeamId.map(ResponsibleChoice.team) ?? a.responsibleId.map(ResponsibleChoice.user)
            participants = Set(a.participantIds)
            priority = a.priority
            location = a.location ?? ""
            modality = a.modality ?? ""
            courthouse = a.courthouse ?? ""
            courtRoom = a.courtRoom ?? ""
            meetingUrl = a.meetingUrl ?? ""
            alertAmount = a.alertAmount.map(String.init) ?? ""
            alertUnit = a.alertUnit ?? (a.type == .deadline ? "DAYS" : "HOURS")
            externalEmails = a.externalEmails.joined(separator: ", ")
            recurrenceRule = a.recurrenceRule ?? ""
            recurrenceUntil = a.recurrenceUntil
            description = a.description ?? ""
            seededVersion = a.version
        } else {
            let day = s?.date ?? context.date ?? LocalDate(Date(), timeZone: tz)
            dueEnabled = type == .deadline || context.date != nil
            dueDate = ActivityClock.noon(day, tz)
            if let s, let date = s.date {
                let parts = (s.time ?? "").split(separator: ":").compactMap { Int($0) }
                start = ActivityClock.instant(date, hour: parts.first ?? 9, minute: parts.count > 1 ? parts[1] : 0, tz)
            } else if let ctxStart = context.start {
                start = ctxStart
            } else if context.date != nil {
                start = ActivityClock.moving(ActivityClock.nextHalfHour(tz), to: day, tz)
            } else {
                start = ActivityClock.nextHalfHour(tz)
            }
            end = start.addingTimeInterval(type == .hearing ? 3600 : 1800)
            taskListId = context.taskListId ?? ""
            matter = context.matter
            responsible = me.map(ResponsibleChoice.user)
            location = s?.location ?? ""
            modality = s?.modality ?? ""
            courthouse = s?.courthouse ?? ""
            courtRoom = s?.courtRoom ?? ""
            meetingUrl = s?.meetingUrl ?? ""
            alertUnit = type == .deadline ? "DAYS" : "HOURS"
            description = s?.excerpt.map { "Andamento do tribunal:\n\($0)" } ?? ""
            lastGeneratedDescription = description
        }
        // Remarcação sugerida pelo andamento: data, hora e local detectados no lugar dos atuais.
        if existing != nil, let s {
            if let date = s.date {
                let parts = (s.time ?? "").split(separator: ":").compactMap { Int($0) }
                let hm = ActivityClock.hourMinute(start, tz)
                start = ActivityClock.instant(date, hour: parts.first ?? hm.hour, minute: parts.count > 1 ? parts[1] : (parts.isEmpty ? hm.minute : 0), tz)
                end = start.addingTimeInterval(3600)
            }
            hearingEndEnabled = false
            if let v = s.location { location = v }
            if let v = s.modality { modality = v }
            if let v = s.courthouse { courthouse = v }
            if let v = s.courtRoom { courtRoom = v }
            if let v = s.meetingUrl { meetingUrl = v }
        }
        seeded = true
        lastStart = start
        seededPayload = payload()
    }

    private func loadLists() async {
        guard type == .task else { return }
        do {
            lists = try await ActivitiesService(client: session.client).taskLists()
            if taskListId.isEmpty || !lists.contains(where: { $0.id == taskListId }) {
                if existing?.activity.taskListId == nil || taskListId.isEmpty {
                    taskListId = lists.first(where: \.isDefault)?.id ?? lists.first?.id ?? ""
                    if existing == nil { seededPayload?.taskListId = taskListId.nilIfBlank }
                }
            }
        } catch {
            toasts.error(error)
        }
    }

    private func createList() async {
        guard let name = newListName.nilIfBlank else { return }
        do {
            let l = try await ActivitiesService(client: session.client).createTaskList(name: String(name.prefix(60)))
            lists = try await ActivitiesService(client: session.client).taskLists()
            taskListId = l.id
            ActivityEvents.shared.changed()
        } catch {
            toasts.error(error)
        }
    }

    /// Ao trocar o título, a observação padrão do item entra se a pessoa ainda não mexeu no texto.
    private func selectTitle(_ item: ActivityTitleCatalogItem?) {
        guard existing == nil else { return }
        if description == lastGeneratedDescription {
            let base = context.hearingSuggestion?.excerpt.map { "Andamento do tribunal:\n\($0)" } ?? ""
            let next = [item?.defaultDescription, base.nilIfBlank].compactMap { $0?.nilIfBlank }.joined(separator: "\n\n")
            description = next
            lastGeneratedDescription = next
        }
    }

    /// Corpo do pedido, com as mesmas regras de `toPayload` do web.
    private func payload() -> ActivityInput {
        let tz = session.activityTimeZone
        var p = ActivityInput(type: existing == nil ? type : nil, title: titleItem?.name ?? legacyTitle ?? "")
        p.titleItemId = titleItem?.id
        p.description = description.nilIfBlank
        p.priority = type == .task ? priority : (existing?.activity.priority ?? priority)
        if timed {
            let startDay = LocalDate(start, timeZone: tz)
            p.startAt = type == .event && allDay ? ActivityClock.instant(startDay, hour: 0, minute: 0, tz) : start
            if type == .event {
                p.endAt = allDay ? ActivityClock.instant(LocalDate(end, timeZone: tz), hour: 0, minute: 0, tz) : end
            } else if hearingEndEnabled {
                let hm = ActivityClock.hourMinute(end, tz)
                p.endAt = ActivityClock.instant(startDay, hour: hm.hour, minute: hm.minute, tz)
            }
        }
        p.allDay = type == .event ? allDay : false
        if type == .task {
            p.dueDate = dueEnabled ? LocalDate(dueDate, timeZone: tz) : nil
        } else if type == .deadline {
            p.dueDate = LocalDate(dueDate, timeZone: tz)
        }
        p.taskListId = type == .task ? taskListId.nilIfBlank : existing?.activity.taskListId
        if let m = matter {
            if m.kind == "CONSULTATION" { p.consultationId = m.id } else { p.matterId = m.id }
        }
        switch responsible {
        case let .user(id): p.responsibleId = id
        case let .team(id): p.responsibleTeamId = id
        case nil: break
        }
        p.participantIds = participants.sorted()
        p.location = timed && !online ? location.nilIfBlank : nil
        p.modality = timed ? modality.nilIfBlank : nil
        p.courthouse = type == .hearing && !online ? courthouse.nilIfBlank : nil
        p.courtRoom = type == .hearing && !online ? courtRoom.nilIfBlank : nil
        p.meetingUrl = timed && online ? meetingUrl.nilIfBlank : nil
        let amount = Int(alertAmount.trimmingCharacters(in: .whitespaces))
        p.alertAmount = type != .task ? amount : nil
        p.alertUnit = type != .task && amount != nil ? (type == .deadline ? "DAYS" : alertUnit) : nil
        p.externalEmails = type == .event
            ? externalEmails.split(whereSeparator: { ",; \n".contains($0) }).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            : existing?.activity.externalEmails ?? []
        p.recurrenceRule = type == .event ? recurrenceRule.nilIfBlank : existing?.activity.recurrenceRule
        p.recurrenceUntil = type == .event && !recurrenceRule.isEmpty ? recurrenceUntil : nil
        p.parentActivityId = existing?.activity.parentActivityId ?? context.parentActivityId
        if existing == nil {
            p.sourcePublicationId = context.publicationId
            p.sourceMovementId = context.movementId
        }
        return p
    }

    /// Validação local dos obrigatórios (o servidor confere tudo de novo).
    private func validate(_ p: ActivityInput) -> [String: String] {
        var e: [String: String] = [:]
        let keepsLegacy = existing != nil && legacyTitle != nil && titleItem == nil
        if p.titleItemId == nil && !keepsLegacy { e["titleItemId"] = "Selecione um título cadastrado." }
        if p.responsibleId == nil && p.responsibleTeamId == nil { e["responsibleId"] = "Obrigatório" }
        if type == .task && p.taskListId == nil { e["taskListId"] = "Obrigatório" }
        if type == .deadline && p.dueDate == nil { e["dueDate"] = "Obrigatório" }
        if type == .hearing && p.matterId == nil { e["matterId"] = "Obrigatório" }
        if let s = p.startAt, let en = p.endAt, en < s { e["endAt"] = "O término deve ser após o início" }
        if !alertAmount.trimmingCharacters(in: .whitespaces).isEmpty {
            if let n = p.alertAmount, (1...365).contains(n) {} else { e["alertAmount"] = "Informe de 1 a 365" }
        }
        if let url = p.meetingUrl, !(url.lowercased().hasPrefix("http://") || url.lowercased().hasPrefix("https://")) {
            e["meetingUrl"] = "Informe um link válido, começando com http:// ou https://"
        }
        if p.description?.count ?? 0 > 10000 { e["description"] = "Máximo de 10000 caracteres" }
        if let until = p.recurrenceUntil, until < LocalDate(Date(), timeZone: session.activityTimeZone) { e["recurrenceUntil"] = "A data final deve ser futura" }
        return e
    }

    private func submit() async {
        let p = payload()
        localErrors = validate(p)
        guard localErrors.isEmpty else {
            toasts.error(APIError.validationMessage)
            return
        }
        if let a = existing?.activity, a.isRecurring {
            askScope = true
            return
        }
        await save(following: false)
    }

    private func save(following: Bool) async {
        let p = payload()
        var saved: ActivityDetail?
        conflict = false
        let ok = await runner.run { _ in
            let svc = ActivitiesService(client: session.client)
            if let d = existing {
                saved = try await svc.update(id: d.id, p, version: seededVersion, following: following)
            } else {
                saved = try await svc.create(p)
            }
        }
        guard ok, let saved else {
            if runner.error?.code == "VERSION_CONFLICT" { conflict = true }
            toasts.error(runner.error?.userMessage ?? APIError.genericMessage)
            return
        }
        let noun = type.noun.capitalizedFirst
        toasts.success("\(noun) \(existing == nil ? "adicionad" : "atualizad")\(type.article).")
        if existing == nil, !pendingFiles.isEmpty {
            let files = pendingFiles.map { ActivityUploadFile(name: $0.name, data: $0.data, mimeType: $0.mimeType) }
            do {
                _ = try await ActivitiesService(client: session.client).uploadAttachments(id: saved.id, files: files)
                toasts.success(files.count > 1 ? "Anexos enviados." : "Anexo enviado.")
            } catch {
                // A atividade já existe: os anexos podem ser reenviados na aba Documentos.
                toasts.error("\(noun) adicionad\(type.article), mas os anexos não foram enviados: \((error as? APIError)?.userMessage ?? APIError.genericMessage)")
            }
        }
        ActivityEvents.shared.changed()
        context.onSaved?(saved)
        dismiss()
    }
}


// MARK: - Título da tabela

/// Escolha do título no catálogo do tipo, com cadastro de item novo (`ActivityTitleSelect` + `TitleItemModal`).
struct ActivityTitlePicker: View {
    let type: ActivityType
    @Binding var selection: ActivityTitleCatalogItem?
    let legacyTitle: String?
    let onSelect: (ActivityTitleCatalogItem?) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var items: [ActivityTitleCatalogItem] = []
    @State private var error: Error?
    @State private var loading = true
    @State private var query = ""
    @State private var creating = false

    var body: some View {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let shown = items.filter { q.isEmpty || $0.name.lowercased().contains(q) }
        List {
            if let error {
                ErrorStateView(error: error) { await load() }
            } else if loading && items.isEmpty {
                LoadingStateView(message: "Carregando títulos…")
            } else if items.isEmpty {
                EmptyStateView(title: "Nenhum título cadastrado", message: "Cadastre o primeiro título deste tipo.", systemImage: "text.badge.plus")
            }
            if let legacyTitle {
                Section { Text("\(legacyTitle) (título atual)").foregroundStyle(.secondary) }
            }
            ForEach(shown) { item in
                Button {
                    selection = item
                    onSelect(item)
                    dismiss()
                } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(item.name).foregroundStyle(.primary)
                            if let d = item.defaultDescription?.nilIfBlank { Text(d).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                        }
                        Spacer()
                        if selection?.id == item.id { Image(systemName: "checkmark").foregroundStyle(Color.brandPrimary) }
                    }
                }
                .accessibilityIdentifier("activities.tituloItem")
            }
        }
        .searchable(text: $query, prompt: "Buscar título")
        .navigationTitle("Título")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { creating = true } label: { Label("Cadastrar item", systemImage: "plus") }
                    .accessibilityIdentifier("activities.tituloNovo")
            }
        }
        .sheet(isPresented: $creating) {
            TitleItemFormSheet(type: type, initialName: query) { item in
                items = (items.filter { $0.id != item.id } + [item]).sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
                selection = item
                onSelect(item)
                dismiss()
            }
        }
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            items = try await ActivitiesService(client: session.client).titleItems(type: type)
            error = nil
            // O placeholder da edição vira o item completo (com a observação padrão).
            if let s = selection, let full = items.first(where: { $0.id == s.id }) { selection = full }
        } catch APIError.cancelled {
        } catch {
            self.error = error
        }
    }
}

/// Cadastro de item da tabela de títulos (nome e observação padrão).
struct TitleItemFormSheet: View {
    let type: ActivityType
    var initialName = ""
    let onSaved: (ActivityTitleCatalogItem) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var defaultDescription = ""
    @State private var runner = ActionRunner()
    @State private var nameError: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Título", text: $name)
                        .accessibilityIdentifier("activities.tituloNovo.nome")
                    FieldErrorText(message: nameError ?? runner.message(for: "name"))
                } header: { Text("Título") }
                Section {
                    TextField("Observação padrão", text: $defaultDescription, axis: .vertical).lineLimit(3...8)
                    FieldErrorText(message: runner.message(for: "defaultDescription"))
                } header: { Text("Observação padrão") } footer: { Text("Preenchida nas novas atividades deste título.") }
            }
            .disabled(runner.isRunning)
            .navigationTitle("Cadastrar item — \(type.label)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if runner.isRunning { ProgressView() } else {
                        Button("Salvar") { Task { await save() } }.accessibilityIdentifier("activities.tituloNovo.salvar")
                    }
                }
            }
            .onAppear { if name.isEmpty { name = initialName } }
        }
    }

    private func save() async {
        guard let n = name.nilIfBlank else { nameError = "Obrigatório"; return }
        guard n.count <= 500 else { nameError = "Máximo de 500 caracteres"; return }
        nameError = nil
        var saved: ActivityTitleCatalogItem?
        let ok = await runner.run { _ in
            saved = try await ActivitiesService(client: session.client).createTitleItem(type: type, name: n, defaultDescription: defaultDescription)
        }
        guard ok, let saved else {
            if let e = runner.error { toasts.error(e.userMessage) }
            return
        }
        toasts.success("Item cadastrado.")
        onSaved(saved)
        dismiss()
    }
}

// MARK: - Recorrência

struct RecurrenceSheet: View {
    let rule: String
    let until: LocalDate?
    let onSave: (String, LocalDate?) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var selected = "WEEKLY"
    @State private var hasEnd = false
    @State private var endDate = Date()
    @State private var error: String?

    var body: some View {
        let tz = session.activityTimeZone
        NavigationStack {
            Form {
                Picker("Repete", selection: $selected) {
                    ForEach(ActivityRecurrence.all, id: \.self) { Text("Repetir \(ActivityRecurrence.label($0).lowercased())").tag($0) }
                }
                Section {
                    Toggle("Termina em uma data", isOn: $hasEnd)
                    if hasEnd { DatePicker("Termina", selection: $endDate, displayedComponents: [.date]) }
                    FieldErrorText(message: error)
                } footer: { Text("Sem data, a repetição não tem fim.") }
            }
            .environment(\.timeZone, tz)
            .navigationTitle("Recorrência do evento")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salvar") {
                        let day = hasEnd ? LocalDate(endDate, timeZone: tz) : nil
                        if let day, day < LocalDate(Date(), timeZone: tz) { error = "A data final deve ser futura"; return }
                        onSave(selected, day)
                        dismiss()
                    }
                }
            }
            .onAppear {
                selected = rule.isEmpty ? "WEEKLY" : rule
                hasEnd = until != nil
                endDate = ActivityClock.noon(until ?? LocalDate(Date(), timeZone: tz).adding(days: 30), tz)
            }
        }
        .presentationDetents([.medium])
    }
}
