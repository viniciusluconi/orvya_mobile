import OrvyaKit
import SwiftUI

// Folhas de atividades a partir da publicação: "Criar atividades e concluir" (assign com as sugestões do texto), a fila
// em lote e a atividade avulsa ligada à publicação.

// MARK: - Criar atividades e concluir

/// Linha revisável do formulário de conclusão (uma atividade a criar).
struct PubAssignRow: Identifiable, Equatable {
    let id = UUID()
    var checked: Bool
    var type: ActivityType
    var title: String
    /// Prazo e tarefa: o dia; audiência e evento: dia e hora.
    var date: Date?
    var responsibleId: String?
    var reason: String?

    var isTimed: Bool { type == .hearing || type == .event }
    var requiresDate: Bool { type != .task }
    var isValid: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (!requiresDate || date != nil) && responsibleId != nil
    }
}

/// "Criar atividades e concluir" (AssignModal do web): no processo vinculado (pelo número ou escolhido aqui), cria as
/// atividades sugeridas pelo texto, revisáveis, e conclui a publicação.
struct PubAssignSheet: View {
    let publication: Publication
    var title = "Criar atividades e concluir"
    var dismissOnDone = true
    let onDone: (PublicationAssignResult) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var matter: PickedEntity?
    @State private var rows: [PubAssignRow] = []
    @State private var loaded = false
    @State private var suggestionsFailed = false
    @State private var matterError: String?
    @State private var formError: String?
    @State private var saving = false
    @State private var showContent = false

    init(publication: Publication, title: String = "Criar atividades e concluir", dismissOnDone: Bool = true,
         onDone: @escaping (PublicationAssignResult) -> Void) {
        self.publication = publication
        self.title = title
        self.dismissOnDone = dismissOnDone
        self.onDone = onDone
        let ref = publication.matter ?? publication.matterSuggestion
        _matter = State(initialValue: ref.map { PickedEntity(id: $0.id, label: $0.label, sublabel: $0.sublabel) })
    }

    private var tz: TimeZone { session.me?.timeZone ?? .current }
    private var myId: String? { session.me?.user.id }

    var body: some View {
        OFormSheet(title, confirmTitle: "Salvar e concluir", isSaving: saving, canConfirm: loaded, error: formError) {
            Task { await save() }
        } content: {
            contentDisclosure
            OEntityField("Processo", type: .matter, selection: $matter, placeholder: "Título ou número", required: true,
                         error: matterError, identifier: "publication.assign.matter")
                .onChange(of: matter) { _, _ in matterError = nil }
            OFormSection("Atividades sugeridas") {
                activities
            }
        }
        .task { await load() }
    }

    private var contentDisclosure: some View {
        DisclosureGroup(isExpanded: $showContent) {
            Text(PubText.plain(publication.content))
                .font(.oFootnote)
                .foregroundStyle(Color.oText)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, OSpace.sm)
        } label: {
            Text("Conteúdo da publicação").font(.oSubheadlineMedium).foregroundStyle(Color.oText)
        }
        .tint(Color.oTextMuted)
        .oCard(padding: OSpace.md)
    }

    @ViewBuilder private var activities: some View {
        if !loaded {
            HStack(spacing: OSpace.sm) {
                ProgressView()
                Text("Buscando prazos e datas no texto…").font(.oFootnote).foregroundStyle(Color.oTextMuted)
            }
        } else {
            if suggestionsFailed {
                OBanner("A análise falhou; revise as atividades manualmente.", tone: .danger)
            } else if rows.isEmpty {
                Text("Nenhum prazo ou audiência encontrado no texto.").font(.oFootnote).foregroundStyle(Color.oTextMuted)
            }
            ForEach($rows) { $row in
                PubAssignRowEditor(row: $row, types: typeOptions(including: row.type), tz: tz) {
                    let target = row.id
                    rows.removeAll { $0.id == target }
                }
            }
            OButton("Adicionar atividade", icon: .plus, variant: .outline, size: .small) {
                let type: ActivityType = session.member?.canCreateActivity(.deadline) == true ? .deadline : .task
                rows.append(PubAssignRow(checked: true, type: type, title: "", date: nil, responsibleId: myId, reason: nil))
            }
            .accessibilityIdentifier("publication.assign.add")
        }
    }

    /// Tipos que o perfil cria (Colaborador não cria prazo nem audiência), mais o atual da linha.
    private func typeOptions(including current: ActivityType) -> [(ActivityType, String)] {
        ActivityType.scheduled
            .filter { $0 == current || session.member?.canCreateActivity($0) != false }
            .map { ($0, $0.label) }
    }

    private func load() async {
        guard !loaded else { return }
        let list = try? await PublicationsService(client: session.client).suggestions(id: publication.id)
        suggestionsFailed = list == nil
        let zone = tz
        var built: [PubAssignRow] = []
        for s in list ?? [] {
            let type = s.activityType ?? .task
            let date: Date? = s.startAt ?? s.dueDate.map { PubDates.nineAM($0, in: zone) }
            built.append(PubAssignRow(checked: session.member?.canCreateActivity(type) != false, type: type, title: s.title,
                                      date: date, responsibleId: myId, reason: s.reason))
        }
        rows = built
        loaded = true
    }

    private func save() async {
        guard let matter else {
            matterError = "Selecione o processo"
            formError = APIError.validationMessage
            return
        }
        let chosen = rows.filter(\.checked)
        if chosen.contains(where: { !$0.isValid }) {
            formError = "Preencha título, data e responsável das atividades selecionadas."
            return
        }
        formError = nil
        let zone = tz
        var inputs: [PublicationActivityInput] = []
        for r in chosen {
            inputs.append(PublicationActivityInput(
                type: r.type,
                title: r.title.trimmingCharacters(in: .whitespacesAndNewlines),
                dueDate: r.isTimed ? nil : r.date.map { PubDates.local($0, in: zone) },
                startAt: r.isTimed ? r.date : nil,
                responsibleId: r.responsibleId ?? ""))
        }
        saving = true
        defer { saving = false }
        do {
            let result = try await PublicationsService(client: session.client).assign(
                id: publication.id, PublicationAssignInput(matterId: matter.id, createActivities: inputs, workflowId: nil))
            let n = result.createdActivities.count
            toasts.success(n > 0 ? "\(PubText.count(n, "atividade criada", "atividades criadas")) e publicação concluída." : "Publicação concluída no processo.")
            ChangeFeed.shared.bump(.publications)
            ChangeFeed.shared.bump(.activities)
            ChangeFeed.shared.bump(.matters)
            await Badges.shared.refreshPublications()
            onDone(result)
            if dismissOnDone { dismiss() }
        } catch let e as APIError {
            matterError = e.fieldMessages["matterId"]
            formError = e.userMessage
        } catch {
            formError = pubErrorText(error)
        }
    }
}

/// Uma atividade revisável no formulário de conclusão.
private struct PubAssignRowEditor: View {
    @Binding var row: PubAssignRow
    let types: [(ActivityType, String)]
    let tz: TimeZone
    let onRemove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: OSpace.md) {
            HStack {
                OCheckbox(title: "Criar esta atividade", isOn: $row.checked)
                OIconButton(.trashAlt, label: "Remover da lista", size: 20, tint: .oDanger, action: onRemove)
            }
            OSelectField("Tipo", selection: $row.type, options: types)
            OTextField("Título", text: $row.title, required: true,
                       error: row.checked && row.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Obrigatório" : nil)
            dateField
            OMemberField("Responsável", selection: $row.responsibleId, allowsNone: false, required: true)
            if let r = row.reason, !r.isEmpty {
                Text(r).font(.oFootnote).foregroundStyle(Color.oTextMuted)
            }
        }
        .oCard(padding: OSpace.md)
        .opacity(row.checked ? 1 : 0.6)
    }

    @ViewBuilder private var dateField: some View {
        let label = row.isTimed ? "Data e hora" : (row.type == .deadline ? "Data fatal" : "Vencimento")
        let components: DatePickerComponents = row.isTimed ? [.date, .hourAndMinute] : [.date]
        if row.requiresDate {
            ODateField(label, date: Binding(get: { row.date ?? PubDates.nineAM(LocalDate(Date(), timeZone: tz), in: tz) },
                                            set: { row.date = $0 }),
                       components: components, required: true,
                       error: row.checked && row.date == nil ? "Informe a data" : nil)
                .environment(\.timeZone, tz)
                .onAppear {
                    if row.date == nil { row.date = PubDates.nineAM(LocalDate(Date(), timeZone: tz), in: tz) }
                }
        } else {
            OOptionalDateField(label, date: $row.date, components: components, placeholder: "Sem vencimento")
                .environment(\.timeZone, tz)
        }
    }
}

/// "Atividades" em lote: cada publicação selecionada abre o formulário de conclusão com o próprio processo e as
/// próprias sugestões; a que não carrega pode ser pulada.
struct PubBulkActivitiesFlow: View {
    let queue: PubQueue
    let onProcessed: (String) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var index = 0
    @State private var publication: Publication?
    @State private var error: Error?

    var body: some View {
        Group {
            if let publication {
                PubAssignSheet(publication: publication, title: "Publicação \(index + 1) de \(queue.ids.count)", dismissOnDone: false) { _ in
                    onProcessed(publication.id)
                    next()
                }
                .id(publication.id)
            } else {
                NavigationStack {
                    Group {
                        if let error {
                            VStack(spacing: OSpace.md) {
                                OErrorState(error: error) { await load() }
                                OButton("Pular publicação", icon: .arrowRight, variant: .outline) { next() }
                                    .padding(.bottom, OSpace.xxl)
                            }
                        } else {
                            OLoadingView(message: "Carregando publicação…")
                        }
                    }
                    .oScreenBackground()
                    .navigationTitle("Publicação \(index + 1) de \(queue.ids.count)")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { OCloseButton { dismiss() } }
                    }
                }
            }
        }
        .task(id: index) { await load() }
    }

    private func next() {
        if index + 1 < queue.ids.count {
            publication = nil
            error = nil
            index += 1
        } else {
            dismiss()
        }
    }

    private func load() async {
        guard queue.ids.indices.contains(index) else { return }
        do {
            publication = try await PublicationsService(client: session.client).detail(id: queue.ids[index])
            error = nil
        } catch APIError.cancelled {
        } catch is CancellationError {
        } catch {
            self.error = error
        }
    }
}

// MARK: - Atividade avulsa

/// Atividade ligada à publicação sem concluí-la (prazo, audiência, tarefa ou evento), com o título tabelado do tipo.
struct PubActivitySheet: View {
    let publication: Publication
    let type: ActivityType
    var presetTitle: String?
    var presetDue: LocalDate?
    var presetStart: Date?
    var presetNote: String?
    let onSaved: () -> Void

    init(publication: Publication, type: ActivityType, presetTitle: String? = nil, presetDue: LocalDate? = nil,
         presetStart: Date? = nil, presetNote: String? = nil, onSaved: @escaping () -> Void) {
        self.publication = publication
        self.type = type
        self.presetTitle = presetTitle
        self.presetDue = presetDue
        self.presetStart = presetStart
        self.presetNote = presetNote
        self.onSaved = onSaved
        _matter = State(initialValue: publication.matter.map { PickedEntity(id: $0.id, label: $0.label, sublabel: $0.sublabel) })
    }

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var titleItem: ActivityTitleCatalogItem?
    @State private var date = Date()
    @State private var endDate = Date()
    @State private var hasDueDate = true
    @State private var responsibleId: String?
    @State private var matter: PickedEntity?
    @State private var descriptionText = ""
    @State private var taskListId: String?
    @State private var runner = ActionRunner()
    @State private var prepared = false
    @State private var showTitles = false
    @State private var formError: String?

    private var tz: TimeZone { session.me?.timeZone ?? .current }
    private var timed: Bool { type == .hearing || type == .event }
    private var canSave: Bool {
        prepared && titleItem != nil && responsibleId != nil && !(type == .hearing && matter == nil)
    }
    private var baseDescription: String {
        "Criada a partir da publicação de \(BR.date(publication.publishedAt, timeZone: tz))\(publication.journal.map { " (\($0))" } ?? "")."
    }

    var body: some View {
        OFormSheet("Adicionar \(type.label.lowercased())", confirmTitle: "Adicionar", isSaving: runner.isRunning, canConfirm: canSave,
                   error: formError) {
            Task { await save() }
        } content: {
            titleField
            dateFields
            OMemberField("Responsável", selection: $responsibleId, allowsNone: false, required: true,
                         error: runner.message(for: "responsibleId"))
            OEntityField("Processo", type: .matter, selection: $matter, placeholder: type == .hearing ? "Obrigatório" : "Opcional",
                         required: type == .hearing, error: runner.message(for: "matterId"))
            OTextArea("Descrição", text: $descriptionText)
            Text("A atividade fica ligada à publicação, que continua em Recebidas até ser concluída.")
                .font(.oFootnote).foregroundStyle(Color.oTextMuted)
        }
        .sheet(isPresented: $showTitles) {
            PubTitlePickerSheet(type: type, initialQuery: presetTitle ?? "") { item in
                titleItem = item
            }
        }
        .task { await prepare() }
        .onChange(of: date) { _, newValue in
            if endDate < newValue { endDate = newValue.addingTimeInterval(3600) }
        }
    }

    private var titleField: some View {
        OFieldFrame(label: "Título", required: true, error: runner.message(for: "titleItemId") ?? runner.message(for: "title")) {
            Button { showTitles = true } label: {
                HStack {
                    Text(titleItem?.name ?? "Selecione um título")
                        .font(.oCallout)
                        .foregroundStyle(titleItem == nil ? Color.oTextSubtle : Color.oText)
                        .lineLimit(2)
                    Spacer(minLength: 4)
                    IconView(.angleRight, size: 16).foregroundStyle(Color.oTextMuted)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("publication.activity.title")
        }
    }

    @ViewBuilder private var dateFields: some View {
        if timed {
            ODateField("Início", date: $date, components: [.date, .hourAndMinute], required: true, error: runner.message(for: "startAt"))
                .environment(\.timeZone, tz)
            if type == .event {
                ODateField("Término", date: $endDate, components: [.date, .hourAndMinute], required: true, error: runner.message(for: "endAt"))
                    .environment(\.timeZone, tz)
            }
        } else {
            if type == .task {
                OToggleRow("Com vencimento", isOn: $hasDueDate)
            }
            if type != .task || hasDueDate {
                ODateField(type == .deadline ? "Data fatal" : "Vencimento", date: $date, required: true, error: runner.message(for: "dueDate"))
                    .environment(\.timeZone, tz)
            }
        }
    }

    private func prepare() async {
        guard !prepared else { return }
        descriptionText = [presetNote?.nilIfBlank, baseDescription].compactMap { $0 }.joined(separator: "\n\n")
        let zone = tz
        if let start = presetStart {
            date = start
        } else {
            let day = presetDue ?? LocalDate(Date(), timeZone: zone)
            date = timed ? PubDates.nineAM(day, in: zone) : PubDates.noon(day, in: zone)
        }
        endDate = date.addingTimeInterval(3600)
        responsibleId = session.me?.user.id
        let service = PublicationsService(client: session.client)
        if let presetTitle, let items = try? await service.titleItems(type: type) {
            let wanted = presetTitle.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            titleItem = items.first { $0.name.lowercased() == wanted }
        }
        if type == .task {
            let lists = (try? await service.taskLists()) ?? []
            taskListId = (lists.first { $0.isDefault == true } ?? lists.first)?.id
        }
        prepared = true
    }

    private func save() async {
        guard let titleItem, let responsibleId else {
            formError = "Selecione o título e o responsável."
            return
        }
        formError = nil
        let svc = PublicationsService(client: session.client)
        let zone = tz
        let base = [presetNote?.nilIfBlank, baseDescription].compactMap { $0 }.joined(separator: "\n\n")
        // A observação padrão do título entra junto com a origem, quando o texto ainda é o gerado.
        let description = descriptionText == base
            ? [titleItem.defaultDescription?.nilIfBlank, base].compactMap { $0 }.joined(separator: "\n\n")
            : descriptionText
        let noDue = timed || (type == .task && !hasDueDate)
        let end: Date? = type == .event ? endDate : (type == .hearing ? date.addingTimeInterval(3600) : nil)
        let input = PublicationStandaloneActivityInput(
            type: type,
            title: titleItem.name,
            titleItemId: titleItem.id,
            description: description.nilIfBlank,
            dueDate: noDue ? nil : PubDates.local(date, in: zone),
            startAt: timed ? date : nil,
            endAt: end,
            responsibleId: responsibleId,
            taskListId: type == .task ? taskListId : nil,
            matterId: matter?.id,
            sourcePublicationId: publication.id)
        let ok = await runner.run { _ in _ = try await svc.createActivity(input) }
        if ok {
            toasts.success("Atividade criada.")
            ChangeFeed.shared.bump(.activities)
            ChangeFeed.shared.bump(.publications)
            onSaved()
            dismiss()
        } else if let e = runner.error {
            formError = e.userMessage
        }
    }
}

/// Títulos tabelados do tipo (`/activity-title-items/{type}`), com busca e "Cadastrar" quando não houver o digitado.
private struct PubTitlePickerSheet: View {
    let type: ActivityType
    let initialQuery: String
    let onPick: (ActivityTitleCatalogItem) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var items: [ActivityTitleCatalogItem]?
    @State private var error: Error?
    @State private var query = ""
    @State private var creating = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                OSearchField(text: $query, placeholder: "Pesquisar título", identifier: "publication.titles.search")
                    .padding(OSpace.page)
                content
            }
            .oScreenBackground()
            .navigationTitle("Título")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { OCloseButton { dismiss() } }
            }
            .task {
                if query.isEmpty { query = initialQuery }
                await load()
            }
        }
    }

    private var filtered: [ActivityTitleCatalogItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return items ?? [] }
        return (items ?? []).filter { $0.name.lowercased().contains(q) }
    }

    private var canCreate: Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return !q.isEmpty && !(items ?? []).contains { $0.name.lowercased() == q.lowercased() }
    }

    @ViewBuilder private var content: some View {
        if let error, items == nil {
            OErrorState(error: error) { await load() }
        } else if items == nil {
            OLoadingView()
        } else {
            List {
                if canCreate {
                    Button { Task { await create() } } label: {
                        HStack(spacing: OSpace.sm) {
                            IconView(.plus, size: 16)
                            Text("Cadastrar “\(query.trimmingCharacters(in: .whitespacesAndNewlines))”").font(.oCalloutMedium)
                            Spacer()
                            if creating { ProgressView() }
                        }
                        .foregroundStyle(Color.oPrimaryText)
                    }
                    .disabled(creating)
                    .listRowBackground(Color.oSurface)
                }
                ForEach(filtered) { item in
                    Button {
                        onPick(item)
                        dismiss()
                    } label: {
                        OListRow(item.name, subtitle: item.defaultDescription)
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.oSurface)
                }
                if filtered.isEmpty, !canCreate {
                    Text("Nenhum título cadastrado para \(type.label.lowercased()).").font(.oSubheadline).foregroundStyle(Color.oTextMuted)
                        .listRowBackground(Color.clear)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color.oCanvas)
            .listRowSeparatorTint(Color.oBorderSubtle)
        }
    }

    private func load() async {
        do {
            items = try await PublicationsService(client: session.client).titleItems(type: type)
            error = nil
        } catch APIError.cancelled {
        } catch is CancellationError {
        } catch {
            self.error = error
        }
    }

    private func create() async {
        let name = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !creating else { return }
        creating = true
        defer { creating = false }
        do {
            let item = try await ActivitiesService(client: session.client).createTitleItem(type: type, name: name, defaultDescription: nil)
            onPick(item)
            dismiss()
        } catch {
            toasts.error(error)
        }
    }
}
