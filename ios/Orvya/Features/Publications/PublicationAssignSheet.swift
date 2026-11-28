import OrvyaKit
import SwiftUI

/// Linha revisável do formulário de conclusão (uma atividade a criar).
struct PubAssignRow: Identifiable, Equatable {
    let id = UUID()
    var checked: Bool
    var type: ActivityType
    var title: String
    /// Prazo e tarefa: o dia; audiência e evento: dia e hora.
    var date: Date?
    var responsibleId: String
    var reason: String?

    var isTimed: Bool { type == .hearing || type == .event }
    var requiresDate: Bool { type != .task }
    var isValid: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (!requiresDate || date != nil)
    }
}

/// "Criar atividades e concluir": no processo vinculado (pelo CNJ ou escolhido aqui), cria as atividades sugeridas pelo
/// texto (revisáveis) e, opcionalmente, aplica um workflow; ao salvar, a publicação fica concluída.
struct PublicationAssignSheet: View {
    let publication: Publication
    var title = "Adicionar atividade"
    /// Na fila em lote, quem segue para a próxima é a fila (a folha continua aberta).
    var dismissOnDone = true
    let onDone: (PublicationAssignResult) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss

    @State private var matter: SuggestOption?
    @State private var rows: [PubAssignRow] = []
    @State private var loaded = false
    @State private var suggestionsFailed = false
    @State private var members: [MemberLookup] = []
    @State private var workflows: [Workflow] = []
    @State private var workflowsError: Error?
    @State private var workflowId = ""
    @State private var matterError: String?
    @State private var saving = false
    @State private var showContent = false
    @State private var confirmDiscard = false
    @State private var initialSnapshot: String?

    init(publication: Publication, title: String = "Adicionar atividade", dismissOnDone: Bool = true, onDone: @escaping (PublicationAssignResult) -> Void) {
        self.publication = publication
        self.title = title
        self.dismissOnDone = dismissOnDone
        self.onDone = onDone
        let ref = publication.matter ?? publication.matterSuggestion
        _matter = State(initialValue: ref.map { SuggestOption(id: $0.id, label: $0.label, sublabel: $0.sublabel) })
    }

    private var tz: TimeZone { session.me?.timeZone ?? .saoPaulo }
    private var myId: String { session.me?.user.id ?? "" }
    private var activeMembers: [MemberLookup] { members.filter { $0.status == nil || $0.status == "ACTIVE" } }
    private var workflowsEnabled: Bool { session.me?.feature("workflows") != false }
    private var dirty: Bool { initialSnapshot != nil && snapshot != initialSnapshot }
    private var snapshot: String {
        "\(matter?.id ?? "")|\(workflowId)|" + rows.map { "\($0.checked)\($0.type.rawValue)\($0.title)\($0.date?.timeIntervalSince1970 ?? 0)\($0.responsibleId)" }.joined(separator: ";")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DisclosureGroup("Conteúdo da publicação", isExpanded: $showContent) {
                        Text(PubText.plain(publication.content)).font(.footnote).textSelection(.enabled)
                    }
                }
                Section {
                    EntityPicker(title: "Processo", type: .matter, selection: $matter, allowsClear: false, placeholder: "Título ou número")
                        .onChange(of: matter) { _, _ in matterError = nil }
                    FieldErrorText(message: matterError)
                } header: {
                    Text("Processo")
                }
                activitySections
                if workflowsEnabled {
                    Section {
                        if let workflowsError {
                            Text((workflowsError as? LocalizedError)?.errorDescription ?? APIError.genericMessage).font(.footnote).foregroundStyle(Color.statusDanger)
                        }
                        Picker("Aplicar workflow", selection: $workflowId) {
                            Text("Nenhum").tag("")
                            ForEach(workflows) { w in
                                Text("\(w.title) (\(w.activityCount) atividades)").tag(w.id)
                            }
                        }
                        .accessibilityIdentifier("publications.atribuir.workflow")
                    } footer: {
                        Text("As datas partem da primeira atividade (ou da publicação).")
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { if dirty { confirmDiscard = true } else { dismiss() } }
                        .disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if saving {
                        ProgressView()
                    } else {
                        Button("Salvar e concluir") { Task { await save() } }
                            .disabled(!loaded)
                            .accessibilityIdentifier("publications.salvar")
                    }
                }
            }
            .confirmationDialog("Descartar as alterações?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Descartar", role: .destructive) { dismiss() }
                Button("Continuar editando", role: .cancel) {}
            }
            .interactiveDismissDisabled(dirty || saving)
            .task { await load() }
        }
    }

    @ViewBuilder private var activitySections: some View {
        if loaded {
            if suggestionsFailed {
                Section { Text("A análise falhou; revise as atividades manualmente.").font(.footnote).foregroundStyle(Color.statusDanger) }
            } else if rows.isEmpty {
                Section { Text("Nenhum prazo ou audiência encontrado no texto.").font(.footnote).foregroundStyle(.secondary) } header: { Text("Atividades sugeridas") }
            }
            ForEach($rows) { $row in
                Section {
                    Toggle("Criar esta atividade", isOn: $row.checked)
                    Picker("Tipo", selection: $row.type) {
                        ForEach(typeOptions(including: row.type), id: \.self) { t in
                            Text(t.label).tag(t)
                        }
                    }
                    TextField("Título", text: $row.title, axis: .vertical)
                        .lineLimit(1...3)
                    if row.checked, row.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        FieldErrorText(message: "Obrigatório")
                    }
                    if row.date != nil {
                        DatePicker(row.isTimed ? "Data e hora" : row.type == .deadline ? "Data fatal" : "Vencimento",
                                   selection: Binding(get: { row.date ?? Date() }, set: { row.date = $0 }),
                                   displayedComponents: row.isTimed ? [.date, .hourAndMinute] : [.date])
                            .environment(\.timeZone, tz)
                        if !row.requiresDate {
                            Button("Remover vencimento", role: .destructive) { row.date = nil }
                                .font(.footnote)
                        }
                    } else {
                        Button(row.requiresDate ? "Definir data" : "Definir vencimento") {
                            row.date = PubDates.nineAM(LocalDate(Date(), timeZone: tz), in: tz)
                        }
                        if row.checked, row.requiresDate { FieldErrorText(message: "Informe a data") }
                    }
                    Picker("Responsável", selection: $row.responsibleId) {
                        ForEach(activeMembers) { m in Text(m.name).tag(m.userId) }
                        if !activeMembers.contains(where: { $0.userId == row.responsibleId }) {
                            Text(session.me?.user.name ?? "Eu").tag(row.responsibleId)
                        }
                    }
                    Button("Remover da lista", role: .destructive) {
                        let target = row.id
                        rows.removeAll { $0.id == target }
                    }
                    .font(.footnote)
                } header: {
                    Text(row.type.label)
                } footer: {
                    if let r = row.reason, !r.isEmpty { Text(r) }
                }
            }
            Section {
                Button {
                    let type: ActivityType = session.member?.canCreateActivity(.deadline) == true ? .deadline : .task
                    rows.append(PubAssignRow(checked: true, type: type, title: "", date: nil, responsibleId: myId, reason: nil))
                } label: {
                    Label("Adicionar atividade", systemImage: "plus")
                }
                .accessibilityIdentifier("publications.atribuir.adicionar")
            }
        } else {
            Section {
                HStack { ProgressView(); Text("Buscando prazos e datas no texto…").font(.footnote).foregroundStyle(.secondary) }
            } header: { Text("Atividades sugeridas") }
        }
    }

    /// Tipos que o perfil cria (Colaborador não cria prazo nem audiência), mais o atual da linha.
    private func typeOptions(including current: ActivityType) -> [ActivityType] {
        ActivityType.scheduled.filter { $0 == current || session.member?.canCreateActivity($0) == true }
    }

    // MARK: Dados

    private func load() async {
        guard !loaded else { return }
        let client = session.client
        members = (try? await LookupService(client: client).members()) ?? []
        let list = try? await PublicationsService(client: client).suggestions(id: publication.id)
        suggestionsFailed = list == nil
        rows = (list ?? []).map { s in
            let type = s.activityType ?? .task
            let date: Date? = s.startAt ?? s.dueDate.map { PubDates.nineAM($0, in: tz) }
            return PubAssignRow(checked: session.member?.canCreateActivity(type) == true, type: type, title: s.title, date: date, responsibleId: myId, reason: s.reason)
        }
        loaded = true
        initialSnapshot = snapshot
        if workflowsEnabled {
            do {
                workflows = try await WorkflowsService(client: client).list()
                workflowsError = nil
            } catch {
                workflowsError = error
            }
        }
    }

    private func save() async {
        guard let matter else {
            matterError = "Selecione o processo"
            toasts.error(APIError.validationMessage)
            return
        }
        let chosen = rows.filter(\.checked)
        if chosen.contains(where: { !$0.isValid }) {
            toasts.error("Preencha título e data das atividades selecionadas")
            return
        }
        let activities = chosen.map { r in
            PublicationActivityInput(type: r.type, title: r.title.trimmingCharacters(in: .whitespacesAndNewlines),
                                     dueDate: r.isTimed ? nil : r.date.map { PubDates.local(from: $0, in: tz) },
                                     startAt: r.isTimed ? r.date : nil, responsibleId: r.responsibleId)
        }
        saving = true
        defer { saving = false }
        do {
            let result = try await PublicationsService(client: session.client).assign(
                id: publication.id, PublicationAssignInput(matterId: matter.id, createActivities: activities, workflowId: workflowId.isEmpty ? nil : workflowId))
            let n = result.createdActivities.count
            toasts.success(n > 0 ? "\(n) atividade(s) criada(s) e publicação concluída." : "Publicação concluída no processo.")
            onDone(result)
            if dismissOnDone { dismiss() }
        } catch let e as APIError {
            matterError = e.fieldMessages["matterId"]
            toasts.error(e)
        } catch {
            toasts.error(error)
        }
    }
}

/// "Adicionar atividades" em lote: cada publicação selecionada abre o formulário de conclusão com o próprio processo e
/// as próprias sugestões; a que não carrega pode ser pulada.
struct PublicationBulkActivitiesFlow: View {
    let queue: PublicationQueue
    let onProcessed: (String) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var index = 0
    @State private var publication: Publication?
    @State private var error: Error?

    var body: some View {
        Group {
            if let publication {
                PublicationAssignSheet(publication: publication, title: "Adicionar atividades — \(index + 1) de \(queue.ids.count)", dismissOnDone: false) { _ in
                    onProcessed(publication.id)
                    next()
                }
                .id(publication.id)
            } else {
                NavigationStack {
                    Group {
                        if let error {
                            ErrorStateView(error: error) { await load() }
                        } else {
                            LoadingStateView(message: "Carregando publicação…")
                        }
                    }
                    .navigationTitle("Adicionar atividades — \(index + 1) de \(queue.ids.count)")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Fechar") { dismiss() } }
                        if error != nil {
                            ToolbarItem(placement: .confirmationAction) { Button("Pular publicação") { next() } }
                        }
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
        } catch {
            self.error = error
        }
    }
}
