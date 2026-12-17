import OrvyaKit
import SwiftUI

/// Formulário de criação e edição de tarefa, evento, prazo, audiência e registro (`ActivityFormModal` e
/// `ActivityRecordModal` do web). Ao criar, o tipo pode ser trocado no alto; na edição, o tipo é o da atividade.
struct ActivityFormScreen: View {
    let activityId: String?
    let type: ActivityType
    let context: ActivityFormContext?
    private let duplicateSource: Activity?

    init(activityId: String?, type: ActivityType, context: ActivityFormContext?) {
        self.activityId = activityId
        self.type = type
        self.context = context
        duplicateSource = nil
        _chosenType = State(initialValue: type)
    }

    /// Nova atividade preenchida com os dados de outra (Duplicar).
    init(duplicating activity: Activity) {
        activityId = nil
        type = activity.type
        context = nil
        duplicateSource = activity
        _chosenType = State(initialValue: activity.type)
    }

    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var chosenType: ActivityType
    @State private var existing: ActivityDetail?
    @State private var loadError: Error?

    var body: some View {
        Group {
            if activityId == nil {
                if chosenType == .record {
                    ActsRecordForm(existing: nil, context: context, typeSelection: $chosenType)
                } else {
                    ActsActivityForm(type: chosenType, existing: nil, duplicate: duplicateSource, context: context,
                                     typeSelection: duplicateSource == nil ? $chosenType : nil, reload: {})
                }
            } else if let existing {
                if existing.activity.isRecord {
                    ActsRecordForm(existing: existing, context: nil, typeSelection: nil)
                } else {
                    ActsActivityForm(type: existing.activity.type, existing: existing, duplicate: nil, context: nil,
                                     typeSelection: nil, reload: { Task { await reload() } })
                        .id(existing.activity.version)
                }
            } else {
                loadingView
            }
        }
        .task {
            if activityId != nil, existing == nil { await load() }
        }
    }

    private var loadingView: some View {
        NavigationStack {
            Group {
                if let loadError {
                    OErrorState(error: loadError) { await load() }
                } else {
                    OLoadingView()
                }
            }
            .oScreenBackground()
            .navigationTitle(type.editTitle.capitalizedFirst)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { OCloseButton { dismiss() } }
            }
        }
    }

    private func load() async {
        guard let id = activityId else { return }
        do {
            existing = try await ActivitiesService(client: session.client).detail(id: id)
            loadError = nil
        } catch APIError.cancelled {
        } catch is CancellationError {
        } catch {
            loadError = error
        }
    }

    private func reload() async {
        existing = nil
        loadError = nil
        await load()
    }
}

// MARK: - Seletor de tipo

/// Tipos que a pessoa pode criar, em fichas (só na criação).
private struct ActsTypeSelector: View {
    @Binding var selection: ActivityType
    @Environment(SessionStore.self) private var session

    var body: some View {
        let types = ActsPerms.creatableTypes(session) + (ActsPerms.readOnly(session) ? [] : [ActivityType.record])
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: OSpace.sm) {
                ForEach(types, id: \.self) { t in
                    OChip(title: t.label, icon: ActsStyle.icon(t), isSelected: selection == t) { selection = t }
                        .accessibilityIdentifier("activity.form.type.\(t.rawValue.lowercased())")
                }
            }
        }
    }
}

// MARK: - Atividade

private struct ActsActivityForm: View {
    let type: ActivityType
    let existing: ActivityDetail?
    let duplicate: Activity?
    let context: ActivityFormContext?
    let typeSelection: Binding<ActivityType>?
    let reload: () -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var directory = ActsDirectory.shared

    @State private var titleItem: ActivityTitleCatalogItem?
    @State private var dueEnabled = false
    @State private var dueDate = Date()
    @State private var start = Date()
    @State private var end = Date()
    @State private var hearingEndEnabled = false
    @State private var allDay = false
    @State private var taskListId: String?
    @State private var lists: [ActivityTaskList] = []
    @State private var matter: PickedEntity?
    @State private var consultation: PickedEntity?
    @State private var responsible: ActsResponsible?
    @State private var participants: [String] = []
    @State private var priority = 0
    @State private var modality = ""
    @State private var location = ""
    @State private var courthouse = ""
    @State private var courtRoom = ""
    @State private var meetingUrl = ""
    @State private var alertAmount = ""
    @State private var alertUnit = "HOURS"
    @State private var externalEmails = ""
    @State private var recurrenceRule = ""
    @State private var recurrenceUntil: Date?
    @State private var description = ""
    @State private var pendingFiles: [PickedFile] = []

    @State private var showTitlePicker = false
    @State private var askScope = false
    @State private var localErrors: [String: String] = [:]
    @State private var runner = ActionRunner()
    @State private var uploading = false
    @State private var seeded = false
    @State private var lastGeneratedDescription = ""

    private var tz: TimeZone { session.me?.timeZone ?? .current }
    private var timed: Bool { type == .event || type == .hearing }
    private var online: Bool { ActivityModality.isOnline(modality) }
    private var isEditing: Bool { existing != nil }

    /// Título antigo, sem item da tabela (mantido até a pessoa escolher outro).
    private var legacyTitle: String? {
        guard let a = existing?.activity, a.titleItemId == nil else { return nil }
        return a.title
    }

    private var conflict: Bool { runner.error?.code == "VERSION_CONFLICT" }

    var body: some View {
        OFormSheet(isEditing ? type.editTitle.capitalizedFirst : type.addTitle.capitalizedFirst,
                   confirmTitle: isEditing ? "Salvar" : "Adicionar",
                   isSaving: runner.isRunning || uploading,
                   error: generalError,
                   onConfirm: { Task { await submit() } }) {
            if let typeSelection {
                ActsTypeSelector(selection: typeSelection)
            }
            if conflict { conflictBanner }
            titleField
            whenFields
            if timed { placeFields }
            if type != .task { alertFields }
            linkFields
            if type == .event {
                OTextField("Enviar resumo a pessoas externas", text: $externalEmails, placeholder: "E-mails separados por vírgula",
                           error: error("externalEmails"), keyboard: .emailAddress, autocapitalization: .never)
            }
            OTextArea("Observações", text: $description, placeholder: "Digite as observações", error: error("description"),
                      identifier: "activity.form.description")
            if !isEditing { attachmentsField }
        }
        .environment(\.timeZone, tz)
        .interactiveDismissDisabled(runner.isRunning || uploading)
        .sheet(isPresented: $showTitlePicker) {
            ActsTitlePickerSheet(type: type, selectedId: titleItem?.id, legacyTitle: legacyTitle) { item in
                selectTitle(item)
            }
        }
        .confirmationDialog("Editar atividade recorrente", isPresented: $askScope, titleVisibility: .visible) {
            Button("Somente esta") { Task { await save(following: false) } }
            Button("Esta e as próximas") { Task { await save(following: true) } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Aplicar as alterações só a esta ocorrência ou também às próximas?")
        }
        .onChange(of: type) { _, _ in
            titleItem = nil
            localErrors = [:]
            alertUnit = type == .deadline ? "DAYS" : "HOURS"
            if type == .deadline { dueEnabled = true }
            if type == .task {
                alertAmount = ""
                if lists.isEmpty { Task { await loadLists() } }
            }
        }
        .onChange(of: matter) { _, value in if value != nil { consultation = nil } }
        .onChange(of: consultation) { _, value in if value != nil { matter = nil } }
        .task {
            if !seeded { seed() }
            await directory.ensure(session)
            await loadLists()
        }
    }

    private var generalError: String? {
        guard let e = runner.error, !conflict else { return nil }
        return e.fieldMessages.isEmpty ? e.userMessage : nil
    }

    private var conflictBanner: some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            OBanner("Esta atividade foi alterada por outra pessoa. Recarregue para ver a versão mais recente.", tone: .warning)
            OButton("Recarregar", icon: .syncAlt, variant: .secondary, size: .small) { reload() }
        }
    }

    // MARK: Campos

    private var titleField: some View {
        let message = error("titleItemId") ?? error("title")
        let text = titleItem?.name ?? legacyTitle.map { "\($0) (título atual)" }
        return OFieldFrame(label: "Título d\(type.article) \(type.noun)", required: true, error: message) {
            Button { showTitlePicker = true } label: {
                HStack(spacing: OSpace.sm) {
                    Text(text ?? "Selecione um título")
                        .font(.oCallout)
                        .foregroundStyle(text == nil ? Color.oTextSubtle : Color.oText)
                        .multilineTextAlignment(.leading)
                        .lineLimit(3)
                    Spacer(minLength: OSpace.sm)
                    IconView(.angleDown, size: 16).foregroundStyle(Color.oTextMuted)
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Título")
            .accessibilityValue(text ?? "Selecione um título")
            .accessibilityIdentifier("activity.form.title")
        }
    }

    @ViewBuilder private var whenFields: some View {
        switch type {
        case .task:
            OToggleRow("Definir data", isOn: $dueEnabled)
            if dueEnabled {
                ODateField("Data", date: $dueDate, error: error("dueDate"))
            }
            if let e = error("taskListId") { OBanner(e, tone: .danger) }
            if lists.count > 1 {
                OSelectField("Lista de tarefas", selection: $taskListId, options: lists.map { (Optional($0.id), $0.name) })
            }
            OSelectField("Prioridade", selection: $priority, options: ActivityPriority.levels.map { ($0, ActivityPriority.label($0)) })
        case .deadline:
            ODateField("Data limite", date: $dueDate, required: true, error: error("dueDate"))
        case .event:
            OToggleRow("Dia inteiro", isOn: $allDay)
            ODateField("De", date: startBinding, components: allDay ? [.date] : [.date, .hourAndMinute], required: true, error: error("startAt"))
            ODateField("Até", date: $end, components: allDay ? [.date] : [.date, .hourAndMinute], required: true, error: error("endAt"))
            OSelectField("Repetir", selection: $recurrenceRule, options: recurrenceOptions, error: error("recurrenceRule"))
            if !recurrenceRule.isEmpty {
                OOptionalDateField("Termina em", date: $recurrenceUntil, placeholder: "Sem data final")
                if let e = error("recurrenceUntil") { Text(e).font(.oFootnote).foregroundStyle(Color.oDanger) }
            }
        case .hearing:
            ODateField("Data e hora", date: $start, components: [.date, .hourAndMinute], required: true,
                       error: error("startAt") ?? (hearingEndEnabled ? nil : error("endAt")))
            OToggleRow("Informar término", isOn: $hearingEndEnabled)
            if hearingEndEnabled {
                ODateField("Até", date: $end, components: [.hourAndMinute], error: error("endAt"))
            }
        case .record:
            EmptyView()
        }
    }

    /// Ao mover o início do evento, o término acompanha (mantém a duração).
    private var startBinding: Binding<Date> {
        Binding(get: { start }, set: { new in
            let delta = new.timeIntervalSince(start)
            start = new
            end = end.addingTimeInterval(delta)
            if end < new { end = new.addingTimeInterval(1800) }
        })
    }

    private var recurrenceOptions: [(String, String)] {
        var list: [(String, String)] = [("", "Não se repete")]
        for rule in ActivityRecurrence.all { list.append((rule, ActivityRecurrence.label(rule))) }
        return list
    }

    @ViewBuilder private var placeFields: some View {
        OSelectField("Modalidade", selection: $modality, options: modalityOptions)
        if online {
            OTextField("Link", text: $meetingUrl, placeholder: "https://", error: error("meetingUrl"), keyboard: .URL,
                       contentType: .URL, autocapitalization: .never, leadingIcon: .link)
        } else {
            OTextField("Endereço ou local", text: $location, placeholder: "Digite o endereço ou local", error: error("location"),
                       leadingIcon: .mapMarkerAlt)
            if type == .hearing {
                OTextField("Fórum", text: $courthouse, placeholder: "Digite o fórum", error: error("courthouse"), leadingIcon: .landmark)
                OTextField("Sala do fórum", text: $courtRoom, placeholder: "Digite a sala", error: error("courtRoom"))
            }
        }
    }

    private var modalityOptions: [(String, String)] {
        var list: [(String, String)] = [("", "Selecione")]
        for m in ActivityModality.all { list.append((m, ActivityModality.label(m))) }
        return list
    }

    private var alertFields: some View {
        HStack(alignment: .top, spacing: OSpace.md) {
            OTextField("Avisar com antecedência", text: $alertAmount, placeholder: "Ex.: 2",
                       help: "Em branco, sem aviso.", error: error("alertAmount"), keyboard: .numberPad)
            if type == .deadline {
                Text(alertAmount == "1" ? "dia antes" : "dias antes")
                    .font(.oCallout)
                    .foregroundStyle(Color.oText)
                    .padding(.top, 36)
            } else {
                OSelectField("Unidade", selection: $alertUnit,
                             options: [("HOURS", alertAmount == "1" ? "hora antes" : "horas antes"), ("DAYS", alertAmount == "1" ? "dia antes" : "dias antes")])
                    .frame(maxWidth: 160)
            }
        }
    }

    @ViewBuilder private var linkFields: some View {
        OEntityField(type == .hearing ? "Processo" : "Processo ou caso", type: .matter, selection: $matter,
                     placeholder: "Encontre um processo", required: type == .hearing, error: error("matterId"),
                     identifier: "activity.form.matter")
        if type == .task || type == .event {
            OEntityField("Atendimento", type: .consultation, selection: $consultation, placeholder: "Encontre um atendimento",
                         error: error("consultationId"), identifier: "activity.form.consultation")
        }
        OSelectField("Responsável", selection: $responsible, options: responsibleOptions, required: true,
                     error: error("responsibleId") ?? error("responsibleTeamId"))
            .accessibilityIdentifier("activity.form.responsible")
        VStack(alignment: .leading, spacing: 4) {
            OMembersMultiField("Envolver mais pessoas", selection: $participants)
            Text(error("participantIds") ?? "Elas veem a atividade e recebem notificações.")
                .font(.oFootnote)
                .foregroundStyle(error("participantIds") == nil ? Color.oTextMuted : Color.oDanger)
        }
    }

    private var responsibleOptions: [(ActsResponsible?, String)] {
        let me = session.me?.user.id
        var list: [(ActsResponsible?, String)] = [(nil, "Selecione")]
        for m in directory.activeMembers {
            list.append((ActsResponsible.user(m.userId), m.userId == me ? "\(m.name) (eu)" : m.name))
        }
        // Responsável atual inativo continua na lista para não sumir do campo.
        if case let .user(id) = responsible, !directory.activeMembers.contains(where: { $0.userId == id }) {
            list.append((ActsResponsible.user(id), directory.name(id)))
        }
        for t in directory.assignableTeams {
            list.append((ActsResponsible.team(t.id), "Equipe: \(t.name)"))
        }
        if case let .team(id) = responsible, !directory.assignableTeams.contains(where: { $0.id == id }) {
            list.append((ActsResponsible.team(id), existing?.activity.responsibleTeam?.name ?? "Equipe"))
        }
        return list
    }

    private var attachmentsField: some View {
        OFormSection("Anexos") {
            VStack(spacing: 0) { PickedFilesList(files: $pendingFiles) }
            AttachmentPicker(files: $pendingFiles)
            Text("Enviados depois de salvar.").font(.oFootnote).foregroundStyle(Color.oTextMuted)
        }
    }

    // MARK: Preenchimento

    private func error(_ field: String) -> String? { localErrors[field] ?? runner.message(for: field) }

    private func seed() {
        let me = session.me?.user.id
        if let a = existing?.activity ?? duplicate {
            seed(from: a)
        } else {
            let ctx = context
            let day = ctx?.date.map { LocalDate($0, timeZone: tz) } ?? ActsClock.today(tz)
            dueEnabled = type == .deadline || ctx?.date != nil
            dueDate = ActsClock.noon(day, tz)
            start = suggestedStart(ctx?.date, day: day)
            end = start.addingTimeInterval(type == .hearing ? 3600 : 1800)
            if let id = ctx?.matterId { matter = PickedEntity(id: id, label: ctx?.matterTitle ?? "Processo") }
            if let id = ctx?.consultationId, matter == nil { consultation = PickedEntity(id: id, label: ctx?.consultationTitle ?? "Atendimento") }
            responsible = me.map { .user($0) }
            alertUnit = type == .deadline ? "DAYS" : "HOURS"
        }
        seeded = true
    }

    /// Início sugerido: a hora tocada na agenda (em ponto ou meia hora) ou a próxima meia hora no dia escolhido.
    private func suggestedStart(_ date: Date?, day: LocalDate) -> Date {
        guard let date else { return ActsClock.nextHalfHour(tz) }
        let hm = ActsClock.hourMinute(date, tz)
        if (hm.hour != 0 || hm.minute != 0), hm.minute % 30 == 0, hm.hour != 12 || hm.minute != 0 {
            return date
        }
        return ActsClock.moving(ActsClock.nextHalfHour(tz), to: day, tz)
    }

    private func seed(from a: Activity) {
        titleItem = a.titleItemId.map { ActivityTitleCatalogItem(id: $0, type: a.type.rawValue, name: a.title, defaultDescription: nil) }
        dueEnabled = a.dueDate != nil || a.type == .deadline
        dueDate = ActsClock.noon(a.dueDate ?? ActsClock.today(tz), tz)
        start = a.startAt ?? ActsClock.nextHalfHour(tz)
        end = a.endAt ?? start.addingTimeInterval(1800)
        hearingEndEnabled = a.type == .hearing && a.endAt != nil
        allDay = a.allDay
        taskListId = a.taskListId
        if let m = a.matter { matter = PickedEntity(id: m.id, label: m.title, sublabel: m.cnjNumber.map { BR.cnj($0) }) }
        if let c = a.consultation { consultation = PickedEntity(id: c.id, label: c.subject) }
        responsible = ActsResponsible.of(a)
        participants = a.participantIds
        priority = a.priority
        location = a.location ?? ""
        modality = a.modality ?? ""
        courthouse = a.courthouse ?? ""
        courtRoom = a.courtRoom ?? ""
        meetingUrl = a.meetingUrl ?? ""
        alertAmount = a.alertAmount.map(String.init) ?? ""
        alertUnit = a.alertUnit ?? (a.type == .deadline ? "DAYS" : "HOURS")
        externalEmails = a.externalEmails.joined(separator: ", ")
        recurrenceRule = existing == nil ? "" : (a.recurrenceRule ?? "")
        recurrenceUntil = existing == nil ? nil : a.recurrenceUntil.map { ActsClock.noon($0, tz) }
        description = a.description ?? ""
        lastGeneratedDescription = description
    }

    private func loadLists() async {
        guard type == .task else { return }
        guard let result = try? await ActivitiesService(client: session.client).taskLists() else { return }
        lists = result
        if taskListId == nil || !result.contains(where: { $0.id == taskListId }) {
            taskListId = result.first(where: \.isDefault)?.id ?? result.first?.id
        }
    }

    /// Ao trocar o título, a observação padrão do item entra se a pessoa ainda não mexeu no texto.
    private func selectTitle(_ item: ActivityTitleCatalogItem) {
        titleItem = item
        localErrors["titleItemId"] = nil
        guard !isEditing else { return }
        if description == lastGeneratedDescription {
            let next = item.defaultDescription?.nilIfBlank ?? ""
            description = next
            lastGeneratedDescription = next
        }
    }

    // MARK: Envio

    /// Corpo do pedido, com as mesmas regras de `toPayload` do web.
    private func payload() -> ActivityInput {
        let prior = existing?.activity
        var p = ActivityInput(type: isEditing ? nil : type, title: titleItem?.name ?? legacyTitle ?? "")
        p.titleItemId = titleItem?.id
        p.description = description.nilIfBlank
        p.priority = type == .task ? priority : (prior?.priority ?? 0)
        if timed {
            let startDay = LocalDate(start, timeZone: tz)
            p.startAt = type == .event && allDay ? ActsClock.instant(startDay, hour: 0, minute: 0, tz) : start
            if type == .event {
                p.endAt = allDay ? ActsClock.instant(LocalDate(end, timeZone: tz), hour: 0, minute: 0, tz) : end
            } else if hearingEndEnabled {
                let hm = ActsClock.hourMinute(end, tz)
                p.endAt = ActsClock.instant(startDay, hour: hm.hour, minute: hm.minute, tz)
            }
        }
        p.allDay = type == .event ? allDay : false
        if type == .task {
            p.dueDate = dueEnabled ? LocalDate(dueDate, timeZone: tz) : nil
        } else if type == .deadline {
            p.dueDate = LocalDate(dueDate, timeZone: tz)
        }
        p.taskListId = type == .task ? taskListId : prior?.taskListId
        p.matterId = matter?.id
        p.consultationId = (type == .task || type == .event) ? consultation?.id : nil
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
            : prior?.externalEmails ?? []
        p.recurrenceRule = type == .event ? recurrenceRule.nilIfBlank : prior?.recurrenceRule
        p.recurrenceUntil = type == .event && !recurrenceRule.isEmpty ? recurrenceUntil.map { LocalDate($0, timeZone: tz) } : nil
        p.parentActivityId = prior?.parentActivityId ?? duplicate?.parentActivityId
        if !isEditing {
            p.sourcePublicationId = context?.publicationId
        }
        return p
    }

    /// Validação local dos obrigatórios (o servidor confere tudo de novo).
    private func validate(_ p: ActivityInput) -> [String: String] {
        var e: [String: String] = [:]
        let keepsLegacy = isEditing && legacyTitle != nil && titleItem == nil
        if p.titleItemId == nil && !keepsLegacy { e["titleItemId"] = "Selecione um título cadastrado." }
        if p.responsibleId == nil && p.responsibleTeamId == nil { e["responsibleId"] = "Obrigatório" }
        if type == .deadline && p.dueDate == nil { e["dueDate"] = "Obrigatório" }
        if type == .hearing && p.matterId == nil { e["matterId"] = "Obrigatório" }
        if let s = p.startAt, let en = p.endAt, en < s { e["endAt"] = "O término deve ser após o início" }
        // Tarefa não tem aviso (o campo some): o valor que ficou de outro tipo não conta.
        if type != .task, !alertAmount.trimmingCharacters(in: .whitespaces).isEmpty {
            if let n = p.alertAmount, (1...365).contains(n) {} else { e["alertAmount"] = "Informe de 1 a 365" }
        }
        if let url = p.meetingUrl, !(url.lowercased().hasPrefix("http://") || url.lowercased().hasPrefix("https://")) {
            e["meetingUrl"] = "Informe um link válido, começando com http:// ou https://"
        }
        if (p.description?.count ?? 0) > 10000 { e["description"] = "Máximo de 10000 caracteres" }
        if let until = p.recurrenceUntil, until < ActsClock.today(tz) { e["recurrenceUntil"] = "A data final deve ser futura" }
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
        let client = session.client
        let editing = existing
        var saved: ActivityDetail?
        let ok = await runner.run { _ in
            let svc = ActivitiesService(client: client)
            if let d = editing {
                saved = try await svc.update(id: d.id, p, version: d.activity.version, following: following)
            } else {
                saved = try await svc.create(p)
            }
        }
        guard ok, let saved else {
            if let e = runner.error, !e.fieldMessages.isEmpty { toasts.error(APIError.validationMessage) }
            return
        }
        let noun = type.noun.capitalizedFirst
        toasts.success("\(noun) \(editing == nil ? "adicionad" : "atualizad")\(type.article).")
        if editing == nil, !pendingFiles.isEmpty {
            uploading = true
            defer { uploading = false }
            let files = pendingFiles.map { ActivityUploadFile(name: $0.name, data: $0.data, mimeType: $0.mimeType) }
            do {
                _ = try await ActivitiesService(client: client).uploadAttachments(id: saved.id, files: files)
            } catch {
                toasts.error("\(noun) adicionad\(type.article), mas os anexos não foram enviados: \(ActsText.errorMessage(error))")
            }
        }
        ChangeFeed.shared.bump(.activities)
        dismiss()
    }
}

// MARK: - Registro

/// Registro do processo: processo, texto, responsável, data e hora opcional. No iPhone o texto é simples (parágrafos).
private struct ActsRecordForm: View {
    let existing: ActivityDetail?
    let context: ActivityFormContext?
    let typeSelection: Binding<ActivityType>?

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var matter: PickedEntity?
    @State private var text = ""
    @State private var responsibleId: String?
    @State private var day = Date()
    @State private var hasTime = false
    @State private var time = Date()
    @State private var pendingFiles: [PickedFile] = []
    @State private var runner = ActionRunner()
    @State private var uploading = false
    @State private var errors: [String: String] = [:]
    @State private var seeded = false

    private var tz: TimeZone { session.me?.timeZone ?? .current }

    var body: some View {
        OFormSheet(existing == nil ? "Adicionar registro" : "Editar registro",
                   confirmTitle: existing == nil ? "Adicionar" : "Salvar",
                   isSaving: runner.isRunning || uploading,
                   error: generalError,
                   onConfirm: { Task { await save() } }) {
            if let typeSelection {
                ActsTypeSelector(selection: typeSelection)
            }
            OEntityField("Processo", type: .matter, selection: $matter, placeholder: "Encontre um processo", required: true,
                         error: errors["matterId"] ?? runner.message(for: "matterId"), identifier: "activity.record.matter")
            if ActsText.hasRichFormatting(existing?.activity.description) {
                OBanner("Este registro tem formatação feita no computador; ao salvar no iPhone, ela vira texto simples.", tone: .warning)
            }
            OTextArea("Registro", text: $text, placeholder: "Texto do registro", minHeight: 140,
                      error: errors["contentHtml"] ?? runner.message(for: "contentHtml"), identifier: "activity.record.text")
            OMemberField("Responsável", selection: $responsibleId)
            ODateField("Data", date: $day, required: true, error: errors["date"] ?? runner.message(for: "date"))
            OToggleRow("Informar hora", isOn: $hasTime)
            if hasTime {
                ODateField("Hora", date: $time, components: [.hourAndMinute], error: runner.message(for: "time"))
            }
            if existing == nil {
                OFormSection("Anexos") {
                    VStack(spacing: 0) { PickedFilesList(files: $pendingFiles) }
                    AttachmentPicker(files: $pendingFiles)
                }
            }
        }
        .environment(\.timeZone, tz)
        .interactiveDismissDisabled(runner.isRunning || uploading)
        .task { if !seeded { seed() } }
    }

    private var generalError: String? {
        guard let e = runner.error else { return nil }
        return e.fieldMessages.isEmpty ? e.userMessage : nil
    }

    private func seed() {
        if let d = existing {
            let a = d.activity
            if let m = a.matter { matter = PickedEntity(id: m.id, label: m.title) }
            text = ActsText.plainText(fromHTML: a.description)
            responsibleId = a.responsibleId
            let startAt = a.startAt ?? a.createdAt
            day = ActsClock.noon(LocalDate(startAt, timeZone: tz), tz)
            hasTime = !a.allDay
            time = startAt
        } else {
            if let id = context?.matterId { matter = PickedEntity(id: id, label: context?.matterTitle ?? "Processo") }
            responsibleId = session.me?.user.id
            let d = context?.date.map { LocalDate($0, timeZone: tz) } ?? ActsClock.today(tz)
            day = ActsClock.noon(d, tz)
            time = Date()
        }
        seeded = true
    }

    private func save() async {
        var e: [String: String] = [:]
        if matter == nil { e["matterId"] = "Obrigatório" }
        if text.nilIfBlank == nil { e["contentHtml"] = "Obrigatório" }
        errors = e
        guard e.isEmpty, let matterId = matter?.id else {
            toasts.error(APIError.validationMessage)
            return
        }
        let hm = ActsClock.hourMinute(time, tz)
        let input = ActivityRecordInput(contentHtml: ActsText.html(fromPlain: text), matterId: matterId, responsibleId: responsibleId,
                                        date: LocalDate(day, timeZone: tz),
                                        time: hasTime ? String(format: "%02d:%02d", hm.hour, hm.minute) : nil)
        let client = session.client
        let editing = existing
        var saved: ActivityDetail?
        let ok = await runner.run { _ in
            let svc = ActivitiesService(client: client)
            if let d = editing {
                saved = try await svc.updateRecord(id: d.id, input)
            } else {
                saved = try await svc.createRecord(input)
            }
        }
        guard ok, let saved else { return }
        toasts.success(editing == nil ? "O registro foi adicionado." : "O registro foi atualizado.")
        if editing == nil, !pendingFiles.isEmpty {
            uploading = true
            defer { uploading = false }
            let files = pendingFiles.map { ActivityUploadFile(name: $0.name, data: $0.data, mimeType: $0.mimeType) }
            do {
                _ = try await ActivitiesService(client: client).uploadAttachments(id: saved.id, files: files)
            } catch {
                toasts.error("O registro foi adicionado, mas os anexos não foram enviados: \(ActsText.errorMessage(error))")
            }
        }
        ChangeFeed.shared.bump(.activities)
        dismiss()
    }
}

// MARK: - Títulos tabelados

/// Escolha do título no catálogo do tipo, com busca e cadastro de item novo (`ActivityTitleSelect` + `TitleItemModal`).
private struct ActsTitlePickerSheet: View {
    let type: ActivityType
    let selectedId: String?
    let legacyTitle: String?
    let onSelect: (ActivityTitleCatalogItem) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var items: [ActivityTitleCatalogItem] = []
    @State private var error: Error?
    @State private var loading = true
    @State private var query = ""
    @State private var creating = false

    private var canRegister: Bool {
        !ActsPerms.readOnly(session) && session.member?.canCreateActivity(type) == true
    }

    var body: some View {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let shown = items.filter { q.isEmpty || $0.name.lowercased().contains(q) }
        NavigationStack {
            VStack(spacing: 0) {
                OSearchField(text: $query, placeholder: "Buscar título", identifier: "activity.title.search")
                    .padding(.horizontal, OSpace.page)
                    .padding(.vertical, OSpace.md)
                if let error, items.isEmpty {
                    OErrorState(error: error) { await load() }
                } else if loading && items.isEmpty {
                    OLoadingView(message: "Carregando títulos…")
                } else if items.isEmpty {
                    OEmptyState(icon: .listPlus, title: "Nenhum título cadastrado",
                                message: canRegister ? "Cadastre o primeiro título deste tipo." : nil,
                                actionTitle: canRegister ? "Cadastrar título" : nil,
                                action: canRegister ? { creating = true } : nil)
                } else if shown.isEmpty {
                    OEmptyState(icon: .search, title: "Nenhum resultado", message: "Nenhum título com “\(query)”.",
                                actionTitle: canRegister ? "Cadastrar “\(query)”" : nil,
                                action: canRegister ? { creating = true } : nil)
                } else {
                    List {
                        if let legacyTitle {
                            Text("\(legacyTitle) (título atual)")
                                .font(.oCallout)
                                .foregroundStyle(Color.oTextMuted)
                                .listRowBackground(Color.oSurface)
                        }
                        ForEach(shown) { item in
                            Button {
                                onSelect(item)
                                dismiss()
                            } label: {
                                OListRow(item.name, subtitle: item.defaultDescription?.nilIfBlank) {
                                    EmptyView()
                                } trailing: {
                                    if item.id == selectedId { IconView(.check, size: 16).foregroundStyle(Color.oPrimary) }
                                }
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(Color.oSurface)
                            .listRowSeparatorTint(Color.oBorderSubtle)
                            .accessibilityIdentifier("activity.title.item")
                        }
                    }
                    .listStyle(.insetGrouped)
                    .scrollContentBackground(.hidden)
                    .background(Color.oCanvas)
                }
            }
            .oScreenBackground()
            .navigationTitle("Título d\(type.article) \(type.noun)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { OCloseButton { dismiss() } }
                if canRegister {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { creating = true } label: { IconView(.plus, size: 20) }
                            .accessibilityLabel("Cadastrar título")
                            .accessibilityIdentifier("activity.title.new")
                    }
                }
            }
            .sheet(isPresented: $creating) {
                ActsTitleItemFormSheet(type: type, initialName: query) { item in
                    onSelect(item)
                    dismiss()
                }
            }
            .task { await load() }
            .refreshable { await load() }
        }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            items = try await ActivitiesService(client: session.client).titleItems(type: type)
            error = nil
        } catch APIError.cancelled {
        } catch is CancellationError {
        } catch {
            self.error = error
        }
    }
}

/// Cadastro de item da tabela de títulos (nome e observação padrão).
private struct ActsTitleItemFormSheet: View {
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
        OFormSheet("Novo título", confirmTitle: "Cadastrar", isSaving: runner.isRunning,
                   error: runner.error.map { $0.fieldMessages.isEmpty ? $0.userMessage : nil } ?? nil,
                   onConfirm: { Task { await save() } }) {
            OTextField("Título", text: $name, required: true, error: nameError ?? runner.message(for: "name"),
                       identifier: "activity.title.new.name")
            OTextArea("Observação padrão", text: $defaultDescription, placeholder: "Preenchida nas novas atividades deste título.",
                      error: runner.message(for: "defaultDescription"))
        }
        .presentationDetents([.medium, .large])
        .onAppear { if name.isEmpty { name = initialName } }
    }

    private func save() async {
        guard let n = name.nilIfBlank else {
            nameError = "Obrigatório"
            return
        }
        guard n.count <= 500 else {
            nameError = "Máximo de 500 caracteres"
            return
        }
        nameError = nil
        let client = session.client
        let desc = defaultDescription
        let t = type
        var saved: ActivityTitleCatalogItem?
        let ok = await runner.run { _ in
            saved = try await ActivitiesService(client: client).createTitleItem(type: t, name: n, defaultDescription: desc)
        }
        guard ok, let saved else { return }
        toasts.success("Título cadastrado.")
        onSaved(saved)
        dismiss()
    }
}
