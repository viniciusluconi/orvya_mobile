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
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Fechar") { dismiss() } }.orvyaHeaderTint() } }
                } else {
                    LoadingStateView()
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Fechar") { dismiss() } }.orvyaHeaderTint() } }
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
    @State private var showRecurrence = false
    @State private var askScope = false
    @State private var localErrors: [String: String] = [:]
    @State private var runner = ActionRunner()
    /// Envio dos anexos depois de criar: a folha segue bloqueada, para um segundo toque não criar outra atividade.
    @State private var uploading = false
    @State private var seeded = false
    @State private var seededVersion = 0
    @State private var lastGeneratedDescription = ""
    @State var confirmDiscard = false
    @State private var conflict = false

    private var timed: Bool { type == .event || type == .hearing }
    private var online: Bool { ActivityModality.isOnline(modality) }
    private var legacyTitle: String? {
        guard let a = existing?.activity, a.titleItemId == nil else { return nil }
        return a.title
    }

    var body: some View {
        let tz = session.activityTimeZone
        // Como os formulários do Astrea: o título grande no alto, os campos preenchidos com o rótulo em cima e a ação
        // principal fixa embaixo ("Adicionar tarefa", "Adicionar prazo"… na criação; "Salvar" na edição); na barra, só o X
        // de fechar.
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                notices
                titleField
                whenFields
                if type != .task { alertField }
                if timed { placeFields }
                linkFields
                if type == .event { externalEmailsField }
                notesField
                if existing == nil { attachmentsField }
            }
            .padding(.horizontal, OrvyaLayout.margin)
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
        .orvyaCanvas()
        .environment(\.timeZone, tz)
        .scrollDismissesKeyboard(.interactively)
        .disabled(runner.isRunning || uploading)
        .orvyaBottomAction(existing == nil ? type.addTitle : "Salvar", isLoading: runner.isRunning || uploading, identifier: "activities.salvar") {
            Task { await submit() }
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Group {
                SheetCloseButton("Fechar") { if isDirty { confirmDiscard = true } else { dismiss() } }
                    .disabled(runner.isRunning || uploading)
            }.orvyaHeaderTint() }
        }
        .interactiveDismissDisabled(runner.isRunning || uploading || isDirty)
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
        .sheet(isPresented: $showRecurrence) {
            RecurrenceSheet(rule: recurrenceRule, until: recurrenceUntil) { rule, until in
                recurrenceRule = rule
                recurrenceUntil = until
            }
        }
        .task {
            // Preenche antes de esperar a lista de pessoas (que só dá os nomes): esperar mostrava os campos vazios e
            // depois apagava o que já tinha sido digitado nas observações.
            if !seeded { seed() }
            await directory.ensure(session)
            await loadLists()
        }
    }

    // MARK: Campos

    /// Sugestão do tribunal e o aviso de conflito de versão, acima do título.
    @ViewBuilder private var notices: some View {
        if let s = context.hearingSuggestion {
            Text("Sugestão do tribunal: \(s.title)")
                .font(.orvya(.footnote))
                .foregroundStyle(Color.graphite)
        }
        if conflict {
            VStack(alignment: .leading, spacing: 12) {
                BannerView(text: "Esta atividade foi alterada por outra pessoa. Recarregue para ver a versão mais recente.",
                           tone: .warning, systemImage: "exclamationmark.triangle")
                Button("Recarregar") { reload() }
                    .buttonStyle(.orvyaSecondary)
            }
        }
    }

    /// Título no padrão do Astrea (rótulo, texto grande e a linha embaixo), escolhido na tabela de títulos do tipo.
    private var titleField: some View {
        let message = error("titleItemId") ?? error("title")
        let text = titleItem?.name ?? legacyTitle.map { "\($0) (título atual)" }
        return VStack(alignment: .leading, spacing: 8) {
            NavigationLink {
                ActivityTitlePicker(type: type, selection: $titleItem, legacyTitle: legacyTitle) { item in selectTitle(item) }
            } label: {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Título d\(type.article) \(type.noun)*")
                        .font(.orvya(.subheadline))
                        .foregroundStyle(Color.graphite)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(text ?? "Selecione um título")
                            .font(.orvya(.title, weight: .semibold))
                            .foregroundStyle(text == nil ? Color.graphite : Color.orvyaInk)
                            .multilineTextAlignment(.leading)
                            .lineLimit(4)
                        Spacer(minLength: 8)
                        // Seta para a direita nos campos, não para baixo (pedido do dono do produto em 30/11/2026).
                        Image(systemName: "chevron.right")
                            .font(.orvya(.footnote, weight: .semibold))
                            .foregroundStyle(Color.orvyaIcon)
                            .accessibilityHidden(true)
                    }
                    Rectangle()
                        .fill(message == nil ? Color.orvyaLine : Color.statusDanger)
                        .frame(height: OrvyaDivider.thickness)
                }
                // Só o texto, sem a barra do tipo à esquerda (como nas listas).
                .padding(.vertical, ActivityTypeBar.inset)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressDimStyle())
            .accessibilityIdentifier("activities.titulo")
            FieldErrorText(message: message)
        }
    }

    @ViewBuilder private var whenFields: some View {
        switch type {
        case .task:
            FieldBlock(label: "Data", error: error("dueDate")) {
                HStack(spacing: 12) {
                    Image(systemName: "calendar")
                        .foregroundStyle(Color.orvyaIcon)
                        .accessibilityHidden(true)
                    if dueEnabled {
                        DatePicker("Data", selection: $dueDate, displayedComponents: [.date])
                            .labelsHidden()
                            .datePickerStyle(.compact)
                    } else {
                        Text("Sem data")
                            .font(.orvya(.body))
                            .foregroundStyle(Color.graphite)
                    }
                    Spacer(minLength: 8)
                    Toggle("Com data", isOn: $dueEnabled)
                        .labelsHidden()
                }
                .orvyaFieldBackground()
            }
        case .deadline:
            FieldBlock(label: "Data limite", required: true, error: error("dueDate")) {
                dateField {
                    DatePicker("Data limite", selection: $dueDate, displayedComponents: [.date])
                        .accessibilityIdentifier("activities.dataLimite")
                }
            }
        case .event:
            VStack(alignment: .leading, spacing: 24) {
                toggleField("Dia inteiro", systemImage: "sun.max", isOn: $allDay)
                FieldBlock(label: "De", required: true, error: error("startAt")) {
                    dateField {
                        DatePicker("De", selection: $start, displayedComponents: eventComponents)
                            .onChange(of: start) { _, new in
                                // Mantém a duração ao mover o início (não na carga do formulário).
                                if let last = lastStart, last != new { end = end.addingTimeInterval(new.timeIntervalSince(last)) }
                                lastStart = new
                            }
                    }
                }
                FieldBlock(label: "Até", required: true, error: error("endAt")) {
                    dateField {
                        DatePicker("Até", selection: $end, in: start..., displayedComponents: eventComponents)
                    }
                }
                FieldBlock(label: "Recorrência", error: error("recurrenceRule") ?? error("recurrenceUntil")) {
                    Button {
                        showRecurrence = true
                    } label: {
                        FilledValueLabel(text: recurrenceRule.isEmpty ? nil : recurrenceSummary, placeholder: "Não se repete", systemImage: "repeat")
                    }
                    .buttonStyle(PressDimStyle())
                    if !recurrenceRule.isEmpty {
                        Button(role: .destructive) {
                            recurrenceRule = ""
                            recurrenceUntil = nil
                        } label: {
                            Label("Remover recorrência", systemImage: "xmark")
                                .font(.orvya(.subheadline))
                                .foregroundStyle(Color.statusDanger)
                                .frame(minHeight: 44)
                        }
                        .buttonStyle(PressDimStyle())
                    }
                }
            }
        case .hearing:
            VStack(alignment: .leading, spacing: 24) {
                FieldBlock(label: "Data e hora de início", required: true, error: hearingStartError) {
                    dateField {
                        DatePicker("Data e hora de início", selection: $start, displayedComponents: [.date, .hourAndMinute])
                    }
                }
                toggleField("Informar término", systemImage: "clock", isOn: $hearingEndEnabled)
                if hearingEndEnabled {
                    FieldBlock(label: "Até", error: error("endAt")) {
                        dateField(systemImage: "clock") {
                            DatePicker("Até", selection: $end, displayedComponents: [.hourAndMinute])
                        }
                    }
                }
            }
        case .record:
            EmptyView()
        }
    }

    /// "Avisar com antecedência": o número num campo curto e a unidade em opções de rádio, como no Astrea.
    private var alertField: some View {
        VStack(alignment: .leading, spacing: 8) {
            FieldBlock(label: "Avisar com antecedência", error: error("alertAmount") ?? error("alertUnit")) {
                HStack(spacing: 16) {
                    TextField("", text: $alertAmount)
                        .font(.orvya(.body))
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.center)
                        .frame(width: 44)
                        .orvyaFieldBackground(error: error("alertAmount") != nil)
                        .accessibilityLabel("Antecedência do aviso")
                    if type == .deadline {
                        Text(alertAmount == "1" ? "dia antes" : "dias antes")
                            .font(.orvya(.body))
                            .foregroundStyle(Color.orvyaInk)
                    } else {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 16) {
                                unitOption("HOURS")
                                unitOption("DAYS")
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                unitOption("HOURS")
                                unitOption("DAYS")
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
            Text("Em branco, sem aviso antecipado.")
                .font(.orvya(.footnote))
                .foregroundStyle(Color.graphite)
        }
    }

    private func unitOption(_ unit: String) -> some View {
        let one = alertAmount == "1"
        let title = unit == "HOURS" ? (one ? "hora antes" : "horas antes") : (one ? "dia antes" : "dias antes")
        return FormRadioOption(title: title, selected: alertUnit == unit) { alertUnit = unit }
    }

    /// Modalidade e, conforme ela, o link da sala virtual ou o endereço (e fórum e sala, na audiência).
    private var placeFields: some View {
        VStack(alignment: .leading, spacing: 24) {
            FieldBlock(label: "Modalidade") {
                Menu {
                    Picker("Modalidade", selection: $modality) {
                        Text("Selecione").tag("")
                        ForEach(ActivityModality.all, id: \.self) { Text(ActivityModality.label($0)).tag($0) }
                    }
                } label: {
                    FilledValueLabel(text: modality.isEmpty ? nil : ActivityModality.label(modality), placeholder: "Selecione", systemImage: "rectangle.on.rectangle")
                }
                .accessibilityLabel("Modalidade")
                .accessibilityValue(modality.isEmpty ? "Selecione" : ActivityModality.label(modality))
            }
            if online {
                FieldBlock(label: "Link", error: error("meetingUrl")) {
                    FilledTextField(placeholder: "https://", text: $meetingUrl, systemImage: "link", error: error("meetingUrl") != nil)
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
            } else {
                FieldBlock(label: "Endereço ou local", error: error("location")) {
                    FilledTextField(placeholder: "Digite o endereço ou local", text: $location, systemImage: "mappin.and.ellipse", error: error("location") != nil)
                }
                if type == .hearing {
                    FieldBlock(label: "Fórum", error: error("courthouse")) {
                        FilledTextField(placeholder: "Digite o fórum", text: $courthouse, systemImage: "building.columns", error: error("courthouse") != nil)
                    }
                    FieldBlock(label: "Sala do fórum", error: error("courtRoom")) {
                        FilledTextField(placeholder: "Digite a sala", text: $courtRoom, systemImage: "door.left.hand.closed", error: error("courtRoom") != nil)
                    }
                }
            }
        }
    }

    /// Processo, responsável, envolvidos e, na tarefa, a prioridade.
    private var linkFields: some View {
        let matterError = error("matterId") ?? error("consultationId")
        let matterSearch: SuggestType = type == .task || type == .event ? .matterOrConsultation : .matter
        return VStack(alignment: .leading, spacing: 24) {
            // Tarefa vai sempre para a lista padrão da pessoa (o backend exige uma lista; o app não mostra listas).
            if type == .task, let message = error("taskListId") {
                FieldErrorText(message: message)
            }
            FieldBlock(label: matterLabel, required: type == .hearing, error: matterError) {
                FormMatterField(title: matterLabel, type: matterSearch, placeholder: matterPlaceholder, selection: $matter, error: matterError != nil)
            }
            FieldBlock(label: "Responsável", required: true, error: error("responsibleId") ?? error("responsibleTeamId")) {
                NavigationLink {
                    ResponsibleList(current: responsible, popsOnSelect: true) { choice in responsible = choice }
                        .navigationTitle("Responsável")
                } label: {
                    FilledValueLabel(text: responsible == nil ? nil : responsibleLabel, placeholder: "Selecione", systemImage: "person")
                }
                .buttonStyle(PressDimStyle())
                .accessibilityIdentifier("activities.responsavel")
            }
            VStack(alignment: .leading, spacing: 8) {
                FieldBlock(label: "Envolvidos", error: error("participantIds")) {
                    NavigationLink {
                        MemberPicker(title: "Envolver mais pessoas", selection: $participants)
                    } label: {
                        FilledValueLabel(text: participants.isEmpty ? nil : participantNames, placeholder: "Ninguém", systemImage: "person.badge.plus")
                    }
                    .buttonStyle(PressDimStyle())
                }
                Text("Os envolvidos veem a atividade e recebem notificações.")
                    .font(.orvya(.footnote))
                    .foregroundStyle(Color.graphite)
            }
            if type == .task {
                // Menu suspenso no formato de campo, como a Modalidade (antes eram abas), a pedido do dono do produto
                // (30/11/2026): o campo mostra a prioridade escolhida e o menu marca a atual.
                FieldBlock(label: "Prioridade") {
                    Menu {
                        Picker("Prioridade", selection: $priority) {
                            ForEach(priorityOptions) { option in
                                Text(option.title).tag(option.value)
                            }
                        }
                    } label: {
                        FilledValueLabel(text: priorityTitle, placeholder: ActivityPriority.label(0), systemImage: OrvyaIcon.priority)
                    }
                    .accessibilityLabel("Prioridade")
                    .accessibilityValue(priorityTitle)
                }
            }
        }
    }

    private var externalEmailsField: some View {
        FieldBlock(label: "Enviar resumo a pessoas externas", error: error("externalEmails")) {
            FilledTextField(placeholder: "E-mails separados por vírgula", text: $externalEmails, systemImage: "envelope", error: error("externalEmails") != nil)
                .keyboardType(.emailAddress)
                .submitLabel(.done)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
        }
    }

    private var notesField: some View {
        FieldBlock(label: "Observações", error: error("description")) {
            TextField("Digite as observações", text: $description, axis: .vertical)
                .font(.orvya(.body))
                .lineLimit(4...12)
                .padding(.vertical, 14)
                .orvyaFieldBackground(error: error("description") != nil)
                .accessibilityIdentifier("activities.observacoes")
        }
    }

    private var attachmentsField: some View {
        VStack(alignment: .leading, spacing: 8) {
            FieldBlock(label: "Anexos") {
                PickedFilesList(files: $pendingFiles)
                AttachmentPicker(files: $pendingFiles)
                    .labelStyle(FormFieldLabelStyle())
            }
            Text("Enviados depois de salvar.")
                .font(.orvya(.footnote))
                .foregroundStyle(Color.graphite)
        }
    }

    /// Data (ou hora) no campo preenchido: ícone à esquerda e o seletor compacto do sistema.
    private func dateField<Content: View>(systemImage: String = "calendar", @ViewBuilder picker: () -> Content) -> some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .foregroundStyle(Color.orvyaIcon)
                .accessibilityHidden(true)
            picker()
                .labelsHidden()
                .datePickerStyle(.compact)
            Spacer(minLength: 0)
        }
        .orvyaFieldBackground()
    }

    /// Chave ("Dia inteiro", "Informar término") num campo preenchido, com o ícone à esquerda.
    private func toggleField(_ title: String, systemImage: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            HStack(spacing: 12) {
                Image(systemName: systemImage)
                    .foregroundStyle(Color.orvyaIcon)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.orvya(.body))
                    .foregroundStyle(Color.orvyaInk)
            }
        }
        .orvyaFieldBackground()
    }

    // MARK: Apoio

    private var eventComponents: DatePickerComponents { allDay ? .date : [.date, .hourAndMinute] }

    /// Na audiência sem término informado, um erro do término aparece junto do início.
    private var hearingStartError: String? {
        if let message = error("startAt") { return message }
        return hearingEndEnabled ? nil : error("endAt")
    }

    /// Rótulos do web: "Processo ou atendimento" na tarefa e no evento; "Processo" (obrigatório na audiência) nos demais.
    private var matterLabel: String {
        type == .task || type == .event ? "Processo ou atendimento" : "Processo"
    }

    private var matterPlaceholder: String {
        type == .task || type == .event ? "Encontre um processo ou atendimento" : "Encontre um processo"
    }

    private var participantNames: String {
        participants.map { directory.name($0) }.sorted().joined(separator: ", ")
    }

    /// Alta, Média, Baixa e Sem prioridade, na ordem das listas de escolha do web.
    private var priorityOptions: [ChoiceOption<Int>] {
        ActivityPriority.levels.map { ChoiceOption(value: $0, title: ActivityPriority.label($0)) }
    }

    /// Texto da prioridade escolhida no campo ("Alta", "Média", "Baixa" ou "Sem prioridade").
    private var priorityTitle: String {
        priorityOptions.first { $0.value == priority }?.title ?? ActivityPriority.label(priority)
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
            description = context.description ?? s?.excerpt.map { "Andamento do tribunal:\n\($0)" } ?? ""
            lastGeneratedDescription = description
            if let item = context.titleItem { titleItem = item }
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

    /// Ao trocar o título, a observação padrão do item entra se a pessoa ainda não mexeu no texto.
    private func selectTitle(_ item: ActivityTitleCatalogItem?) {
        guard existing == nil else { return }
        if description == lastGeneratedDescription {
            let base = context.description ?? context.hearingSuggestion?.excerpt.map { "Andamento do tribunal:\n\($0)" } ?? ""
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
            uploading = true
            defer { uploading = false }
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

// MARK: - Controles do formulário

/// Opção de rádio do Astrea ("horas antes", "dias antes"): o círculo preenchido em azul quando escolhida.
private struct FormRadioOption: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .font(.orvya(.title3))
                    .foregroundStyle(selected ? Color.buttonPrimary : Color.orvyaIcon)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.orvya(.body))
                    .foregroundStyle(Color.orvyaInk)
                    .lineLimit(1)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressDimStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Processo ou atendimento num campo preenchido, com a mesma busca do `EntityPicker` (folha com `SuggestSearchList`) e
/// o X para limpar a escolha.
private struct FormMatterField: View {
    let title: String
    let type: SuggestType
    let placeholder: String
    @Binding var selection: SuggestOption?
    var error = false

    @State private var presented = false

    var body: some View {
        Button {
            presented = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "folder")
                    .foregroundStyle(Color.orvyaIcon)
                    .accessibilityHidden(true)
                Text(selection?.label ?? placeholder)
                    .font(.orvya(.body))
                    .foregroundStyle(selection == nil ? Color.graphite : Color.orvyaInk)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if selection == nil {
                    Image(systemName: "chevron.right")
                        .font(.orvya(.footnote, weight: .semibold))
                        .foregroundStyle(Color.orvyaIcon)
                        .accessibilityHidden(true)
                } else {
                    // Lugar do X de limpar, desenhado por cima.
                    Color.clear.frame(width: 28, height: 1)
                }
            }
            .orvyaFieldBackground(error: error)
            .contentShape(RoundedRectangle(cornerRadius: OrvyaRadius.control, style: .continuous))
        }
        .buttonStyle(PressDimStyle())
        .accessibilityLabel(title)
        .accessibilityValue(selection?.label ?? placeholder)
        .accessibilityIdentifier("picker.\(type.rawValue)")
        .overlay(alignment: .trailing) {
            if selection != nil {
                Button {
                    selection = nil
                } label: {
                    Image(systemName: "xmark.circle.fill").orvyaActionIcon()
                        .foregroundStyle(Color.orvyaIcon)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressDimStyle())
                .padding(.trailing, 4)
                .accessibilityLabel("Limpar \(title.lowercased())")
            }
        }
        .sheet(isPresented: $presented) {
            NavigationStack {
                SuggestSearchList(type: type, title: title) { option in
                    selection = option
                    presented = false
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Cancelar") { presented = false } }.orvyaHeaderTint() }
                    if selection != nil {
                        ToolbarItem(placement: .destructiveAction) { Group { Button("Limpar") { selection = nil; presented = false } }.orvyaHeaderTint() }
                    }
                }
            }
            .presentationDetents([.large])
        }
    }
}

/// O "Anexar" do `AttachmentPicker` como campo preenchido: o menu de origens abre ao tocar em qualquer ponto do campo.
private struct FormFieldLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 12) {
            configuration.icon
                .foregroundStyle(Color.orvyaIcon)
                .accessibilityHidden(true)
            configuration.title
                .font(.orvya(.body))
                .foregroundStyle(Color.orvyaInk)
            Spacer(minLength: 8)
            Image(systemName: "plus")
                .font(.orvya(.footnote, weight: .semibold))
                .foregroundStyle(Color.orvyaIcon)
                .accessibilityHidden(true)
        }
        .orvyaFieldBackground()
        .contentShape(RoundedRectangle(cornerRadius: OrvyaRadius.control, style: .continuous))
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
            Group {
                if let legacyTitle {
                    Section { Text("\(legacyTitle) (título atual)").foregroundStyle(Color.graphite) }
                }
                ForEach(shown) { item in
                    Button {
                        selection = item
                        onSelect(item)
                        dismiss()
                    } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(item.name).foregroundStyle(Color.orvyaInk)
                                if let d = item.defaultDescription?.nilIfBlank { Text(d).font(.orvya(.caption)).foregroundStyle(Color.graphite).lineLimit(2) }
                            }
                            Spacer()
                            if selection?.id == item.id { Image(systemName: "checkmark").foregroundStyle(Color.brandPrimary) }
                        }
                    }
                    .accessibilityIdentifier("activities.tituloItem")
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .overlay {
            // Estados por cima da lista, centralizados (dentro de uma linha ficavam espremidos).
            if let error, items.isEmpty {
                ErrorStateView(error: error) { await load() }
            } else if loading && items.isEmpty {
                LoadingStateView(message: "Carregando títulos…")
            } else if items.isEmpty {
                EmptyStateView(title: "Nenhum título cadastrado", message: "Toque em + para cadastrar o primeiro.", systemImage: "text.badge.plus")
            } else if shown.isEmpty {
                OrvyaUnavailableView {
                    Label("Nenhum resultado", systemImage: "magnifyingglass")
                } description: {
                    Text("Nenhum título com “\(query)”.")
                }
            }
        }
        .searchable(text: $query, prompt: "Buscar título")
        .navigationTitle("Título")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { Group {
                Button { creating = true } label: { Label("Cadastrar título", systemImage: "plus") }
                    .accessibilityIdentifier("activities.tituloNovo")
            }.orvyaHeaderTint() }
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
                Group {
                    Section {
                        TextField("Título", text: $name)
                            .submitLabel(.done)
                            .accessibilityIdentifier("activities.tituloNovo.nome")
                        FieldErrorText(message: nameError ?? runner.message(for: "name"))
                    } header: { Text("Título") }
                    Section {
                        TextField("Observação padrão", text: $defaultDescription, axis: .vertical).lineLimit(3...8)
                        FieldErrorText(message: runner.message(for: "defaultDescription"))
                    } header: { Text("Observação padrão") } footer: { Text("Preenchida nas novas atividades deste título.") }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .scrollDismissesKeyboard(.interactively)
            .disabled(runner.isRunning)
            .navigationTitle("Novo título")
            .navigationBarTitleDisplayMode(.inline)
            .orvyaBottomAction("Cadastrar título", isLoading: runner.isRunning, identifier: "activities.tituloNovo.salvar") {
                Task { await save() }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Cancelar") { dismiss() } }.orvyaHeaderTint() }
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
                Group {
                    Picker("Repete", selection: $selected) {
                        ForEach(ActivityRecurrence.all, id: \.self) { Text("Repetir \(ActivityRecurrence.label($0).lowercased())").tag($0) }
                    }
                    Section {
                        Toggle("Termina em uma data", isOn: $hasEnd)
                        if hasEnd { DatePicker("Termina", selection: $endDate, displayedComponents: [.date]) }
                        FieldErrorText(message: error)
                    } footer: { Text("Sem data, a repetição não tem fim.") }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .environment(\.timeZone, tz)
            .navigationTitle("Recorrência do evento")
            .navigationBarTitleDisplayMode(.inline)
            .orvyaBottomAction("Salvar", identifier: "activities.recorrencia.salvar") {
                let day = hasEnd ? LocalDate(endDate, timeZone: tz) : nil
                if let day, day < LocalDate(Date(), timeZone: tz) { error = "A data final deve ser futura"; return }
                onSave(selected, day)
                dismiss()
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Cancelar") { dismiss() } }.orvyaHeaderTint() }
            }
            .onAppear {
                selected = rule.isEmpty ? "WEEKLY" : rule
                hasEnd = until != nil
                endDate = ActivityClock.noon(until ?? LocalDate(Date(), timeZone: tz).adding(days: 30), tz)
            }
        }
        // Com o texto grande, a altura média cortava a data final: a folha também abre inteira.
        .presentationDetents([.medium, .large])
    }
}
