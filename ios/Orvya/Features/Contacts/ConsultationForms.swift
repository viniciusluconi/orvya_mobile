import OrvyaKit
import SwiftUI

/// "Adicionar/Editar atendimento" (`ConsultationFormModal`): clientes, assunto, processo e primeiro registro.
struct ConsultationFormSheet: View {
    let editId: String?
    let onSaved: (Consultation) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss

    @State private var clients: [SuggestOption]
    @State private var matter: SuggestOption?
    @State private var subject = ""
    @State private var note = ""
    @State private var loading: Bool
    @State private var loadError: Error?
    @State private var runner = ActionRunner()
    @State private var localErrors: [String: String] = [:]
    @State var baseline = FormBaseline()
    @State var confirmDiscard = false

    /// O que a pessoa preenche no formulário, para perguntar antes de descartar.
    private struct Snapshot: Equatable {
        let clientIds: [String]
        let matterId: String?
        let subject: String
        let note: String
    }

    private var snapshot: Snapshot {
        Snapshot(clientIds: clients.map(\.id), matterId: matter?.id, subject: subject, note: note)
    }

    private var dirty: Bool { baseline.isDirty(snapshot) }

    init(editId: String? = nil, clients: [SuggestOption] = [], matter: SuggestOption? = nil, onSaved: @escaping (Consultation) -> Void) {
        self.editId = editId
        self.onSaved = onSaved
        _clients = State(initialValue: clients)
        _matter = State(initialValue: matter)
        _loading = State(initialValue: editId != nil)
    }

    private var service: ConsultationsService { ConsultationsService(client: session.client) }

    var body: some View {
        NavigationStack {
            Group {
                if loading {
                    LoadingStateView()
                } else if let loadError {
                    ErrorStateView(error: loadError) { await load() }
                } else {
                    Form {
                        Group {
                            Section {
                                ContactsMultiContactPicker(title: "Clientes", selection: $clients)
                                FieldErrorText(message: err("clientIds"))
                            } header: {
                                Text("Clientes")
                            }
                            Section {
                                TextField("Assunto", text: $subject, prompt: Text("Digite o assunto do atendimento"), axis: .vertical)
                                    .lineLimit(1...3)
                                    .accessibilityIdentifier("consultations.form.subject")
                                    .onChange(of: subject) { _, v in if v.count > 300 { subject = String(v.prefix(300)) } }
                                FieldErrorText(message: err("subject"))
                                EntityPicker(title: "Processo", type: .matter, selection: $matter, placeholder: "Nenhum")
                                FieldErrorText(message: err("matterId"))
                            }
                            if editId == nil {
                                Section {
                                    TextField("Primeiro registro", text: $note, prompt: Text("Registre a conversa ou reunião com o cliente"), axis: .vertical)
                                        .lineLimit(4...12)
                                        .accessibilityIdentifier("consultations.form.note")
                                    FieldErrorText(message: err("noteHtml"))
                                } header: {
                                    Text("Primeiro registro")
                                }
                            }
                        }
                        .orvyaRowDividers()
                    }
                    .orvyaCanvas()
                    .scrollDismissesKeyboard(.interactively)
                    .disabled(runner.isRunning)
                    // Ação principal fixa embaixo, só com o formulário na tela (não no carregando nem no erro).
                    .orvyaBottomAction(editId == nil ? "Adicionar atendimento" : "Salvar",
                                       isEnabled: !(loading || loadError != nil || session.contactsReadOnly),
                                       isLoading: runner.isRunning, identifier: "consultations.salvar") {
                        Task { await save() }
                    }
                }
            }
            .navigationTitle(editId == nil ? "Adicionar atendimento" : "Editar atendimento")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group {
                    SheetCloseButton("Cancelar") { if dirty { confirmDiscard = true } else { dismiss() } }
                        .disabled(runner.isRunning)
                }.orvyaHeaderTint() }
            }
            .task {
                await load()
                if loadError == nil { baseline.capture(snapshot) }
            }
            .orvyaDiscardGuard(isDirty: dirty, isBusy: runner.isRunning, isPresented: $confirmDiscard) { dismiss() }
        }
    }

    private func err(_ path: String) -> String? { localErrors[path] ?? runner.message(for: path) }

    private func load() async {
        guard let editId, loading || loadError != nil else { return }
        loading = true
        defer { loading = false }
        do {
            let c = try await service.get(editId)
            clients = c.clients.map { SuggestOption(id: $0.id, label: $0.name) }
            subject = c.subject
            matter = c.matter.map { SuggestOption(id: $0.id, label: $0.title, kind: "MATTER") }
            loadError = nil
            // Retrato depois de preencher (também quando o "Tentar novamente" recarrega).
            baseline.capture(snapshot, force: true)
        } catch {
            loadError = error
        }
    }

    private func save() async {
        var e: [String: String] = [:]
        if clients.isEmpty { e["clientIds"] = "Informe ao menos um cliente" }
        if subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { e["subject"] = "Obrigatório" }
        if editId == nil, note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { e["noteHtml"] = "Obrigatório" }
        localErrors = e
        guard e.isEmpty else { toasts.error(APIError.validationMessage); return }
        let svc = service
        let input = ConsultationInput(clientIds: clients.map(\.id), subject: subject, matterId: matter?.id,
                                      noteHtml: editId == nil ? ConsultationHTML.html(fromPlainText: note) : nil)
        var saved: Consultation?
        let ok = await runner.run { _ in
            if let editId {
                saved = try await svc.update(editId, input)
            } else {
                saved = try await svc.create(input)
            }
        }
        if ok, let saved {
            toasts.success(editId == nil ? "O atendimento foi adicionado." : "O atendimento foi atualizado.")
            onSaved(saved)
            dismiss()
        } else if let error = runner.error {
            toasts.error(error.fieldMessages.isEmpty ? error.userMessage : APIError.validationMessage)
        }
    }
}

/// Cria um processo a partir de clientes: "Transformar em processo" do atendimento (`/convert` + `POST /matters` com
/// `fromConsultationId`) e "Adicionar processo" do contato. Campos essenciais; o restante se completa no processo.
struct ContactsMatterSheet: View {
    struct Client: Identifiable, Hashable {
        let id: String
        let name: String
    }

    let fromConsultationId: String?
    let onCreated: (String) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss

    @State private var clients: [Client]
    @State private var roles: [String: SuggestOption] = [:]
    @State private var type = "LAWSUIT"
    @State private var cnj = ""
    @State private var responsibleId: String?
    @State private var visibility = "PUBLIC"
    @State private var notes = ""
    @State private var title: String?
    @State private var loading: Bool
    @State private var loadError: Error?
    @State private var runner = ActionRunner()
    @State var baseline = FormBaseline()
    @State var confirmDiscard = false

    /// O que a pessoa preenche no formulário, para perguntar antes de descartar.
    private struct Snapshot: Equatable {
        let roleIds: [String: String]
        let type: String
        let cnj: String
        let responsibleId: String?
        let visibility: String
        let notes: String
    }

    private var snapshot: Snapshot {
        Snapshot(roleIds: roles.mapValues(\.id), type: type, cnj: cnj, responsibleId: responsibleId,
                 visibility: visibility, notes: notes)
    }

    private var dirty: Bool { baseline.isDirty(snapshot) }

    init(clients: [Client], fromConsultationId: String? = nil, onCreated: @escaping (String) -> Void) {
        self.fromConsultationId = fromConsultationId
        self.onCreated = onCreated
        _clients = State(initialValue: clients)
        _loading = State(initialValue: fromConsultationId != nil)
    }

    private var consultations: ConsultationsService { ConsultationsService(client: session.client) }

    var body: some View {
        NavigationStack {
            Group {
                if loading {
                    LoadingStateView()
                } else if let loadError {
                    ErrorStateView(error: loadError) { await load() }
                } else {
                    form
                }
            }
            .navigationTitle("Adicionar processo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group {
                    SheetCloseButton("Cancelar") { if dirty { confirmDiscard = true } else { dismiss() } }
                        .disabled(runner.isRunning)
                }.orvyaHeaderTint() }
            }
            .task {
                if responsibleId == nil { responsibleId = session.me?.user.id }
                await load()
                if loadError == nil { baseline.capture(snapshot) }
            }
            .orvyaDiscardGuard(isDirty: dirty, isBusy: runner.isRunning, isPresented: $confirmDiscard) { dismiss() }
        }
    }

    private var form: some View {
        Form {
            Group {
                if let title {
                    Section { InfoRow(label: "Origem", value: title, systemImage: "bubble.left.and.text.bubble.right") }
                }
                Section {
                    Picker("Tipo", selection: $type) {
                        Text("Judicial").tag("LAWSUIT")
                        Text("Extrajudicial").tag("CASE")
                    }
                    .pickerStyle(.segmented)
                    if type == "LAWSUIT" {
                        TextField("Número do processo (CNJ)", text: Binding(get: { cnj }, set: { cnj = ContactsMasks.cnj($0) }),
                                  prompt: Text("0000000-00.0000.0.00.0000"))
                            .keyboardType(.numberPad)
                        FieldErrorText(message: runner.message(for: "cnjNumber"))
                    }
                }
                Section {
                    ForEach(clients) { c in
                        VStack(alignment: .leading, spacing: 6) {
                            Label(c.name, systemImage: "person")
                            EntityPicker(title: "Qualificação", type: .stakeholderRole,
                                         selection: Binding(get: { roles[c.id] }, set: { roles[c.id] = $0 }), placeholder: "Selecione")
                        }
                    }
                    FieldErrorText(message: runner.message(for: "parties"))
                } header: {
                    Text("Clientes")
                } footer: {
                    Text("Cada cliente precisa de uma qualificação (ex.: Autor, Requerente).")
                }
                Section {
                    ContactsMemberSelect(title: "Responsável", selection: $responsibleId, allowsNone: false)
                    FieldErrorText(message: runner.message(for: "responsibleId"))
                    Picker("Visibilidade", selection: $visibility) {
                        Text("Público").tag("PUBLIC")
                        Text("Privado").tag("PRIVATE")
                    }
                }
                Section("Observações") {
                    TextField("Observações", text: $notes, axis: .vertical).lineLimit(3...10)
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .scrollDismissesKeyboard(.interactively)
        .disabled(runner.isRunning)
        // Ação principal fixa embaixo, só com o formulário na tela (não no carregando nem no erro).
        .orvyaBottomAction("Adicionar processo", isEnabled: !(loading || loadError != nil || clients.isEmpty || session.contactsReadOnly),
                           isLoading: runner.isRunning, identifier: "matterFromClients.salvar") {
            Task { await save() }
        }
    }

    private func load() async {
        guard let id = fromConsultationId, loading || loadError != nil else { return }
        loading = true
        defer { loading = false }
        do {
            let c = try await consultations.convert(id, type: type)
            clients = c.clients.map { Client(id: $0.id, name: $0.name) }
            title = c.title
            notes = c.notes ?? ""
            if let r = c.responsibleId { responsibleId = r }
            loadError = nil
            baseline.capture(snapshot, force: true)
        } catch {
            loadError = error
        }
    }

    private func save() async {
        if clients.contains(where: { roles[$0.id] == nil }) {
            toasts.error("Informe a qualificação de cada cliente.")
            return
        }
        var draft = ConsultationMatterDraft()
        draft.type = type
        draft.parties = clients.enumerated().map { i, c in
            ConsultationMatterDraft.Party(contactId: c.id, roleId: roles[c.id]?.id, isMainClient: i == 0)
        }
        draft.cnjNumber = type == "LAWSUIT" ? cnj : nil
        draft.responsibleId = responsibleId
        draft.visibility = visibility
        draft.notes = notes
        draft.fromConsultationId = fromConsultationId
        let svc = consultations
        var createdId: String?
        let ok = await runner.run { _ in createdId = try await svc.createMatter(draft).id }
        if ok, let createdId {
            toasts.success("Processo criado.")
            dismiss()
            onCreated(createdId)
        } else if let error = runner.error {
            toasts.error(error.fieldMessages.first.map { $0.value } ?? error.userMessage)
        }
    }
}
