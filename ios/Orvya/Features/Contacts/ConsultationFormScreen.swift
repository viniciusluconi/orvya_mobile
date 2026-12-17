import OrvyaKit
import SwiftUI

/// Adicionar ou editar atendimento (web: `ConsultationFormModal`): clientes, assunto, processo, responsável e, na
/// criação, o primeiro registro. Aberto pelo "Adicionar", pela lista, pelo contato (cliente já escolhido) ou pelo
/// processo (processo já escolhido).
struct ConsultationFormScreen: View {
    let consultationId: String?
    let contactId: String?
    let matterId: String?

    init(consultationId: String?, contactId: String?, matterId: String?) {
        self.consultationId = consultationId
        self.contactId = contactId
        self.matterId = matterId
    }

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss

    @State private var clients: [PickedEntity] = []
    @State private var matter: PickedEntity?
    @State private var subject = ""
    @State private var responsibleId: String?
    @State private var note = ""
    @State private var loading = true
    @State private var loadError: Error?
    @State private var didLoad = false
    @State private var runner = ActionRunner()
    @State private var localErrors: [String: String] = [:]

    private var isEditing: Bool { consultationId != nil }
    private var readOnly: Bool { session.me?.isReadOnly ?? true }

    var body: some View {
        OFormSheet(isEditing ? "Editar atendimento" : "Adicionar atendimento",
                   confirmTitle: "Salvar",
                   isSaving: runner.isRunning,
                   canConfirm: !loading && loadError == nil && !readOnly,
                   error: bannerError,
                   onConfirm: { Task { await save() } }) {
            if loading {
                OLoadingView().frame(minHeight: 280)
            } else if let loadError {
                OErrorState(error: loadError) { await load() }.frame(minHeight: 280)
            } else {
                fields
            }
        }
        .task { await load() }
    }

    @ViewBuilder
    private var fields: some View {
        ContactsUI.MultiContactField(label: "Clientes", selection: $clients, required: true, error: err("clientIds"))
            .accessibilityIdentifier("consultation.form.clients")
        OTextField("Assunto", text: Binding(get: { subject }, set: { subject = String($0.prefix(300)) }),
                   placeholder: "Digite o assunto do atendimento", required: true, error: err("subject"),
                   identifier: "consultation.form.subject")
        OEntityField("Processo", type: .matter, selection: $matter, placeholder: "Digite o título ou número do processo",
                     error: err("matterId"), identifier: "consultation.form.matter")
        OMemberField("Responsável", selection: $responsibleId, allowsNone: true, error: err("responsibleId"))
        if !isEditing {
            OTextArea("Primeiro registro", text: $note, placeholder: "Registre a conversa ou reunião com o cliente",
                      minHeight: 140, error: err("noteHtml"), identifier: "consultation.form.note")
        }
    }

    private var bannerError: String? {
        if !localErrors.isEmpty { return APIError.validationMessage }
        guard let error = runner.error else { return nil }
        return error.fieldMessages.isEmpty ? error.userMessage : APIError.validationMessage
    }

    private func err(_ path: String) -> String? { localErrors[path] ?? runner.message(for: path) }

    // MARK: Carregar e salvar

    private func load() async {
        guard !didLoad else { return }
        loading = true
        defer { loading = false }
        do {
            if let consultationId {
                let c = try await ConsultationsService(client: session.client).get(consultationId)
                clients = c.clients.map { PickedEntity(id: $0.id, label: $0.name) }
                subject = c.subject
                matter = c.matter.map { PickedEntity(id: $0.id, label: $0.title) }
                responsibleId = c.responsibleId
            } else {
                responsibleId = session.me?.user.id
                if let contactId {
                    let contact = try? await ContactsService(client: session.client).get(contactId)
                    clients = [PickedEntity(id: contactId, label: contact?.name ?? "Cliente")]
                }
                if let matterId {
                    let detail = try? await MattersService(client: session.client).get(matterId)
                    matter = PickedEntity(id: matterId, label: detail?.title ?? "Processo")
                }
            }
            didLoad = true
            loadError = nil
        } catch {
            loadError = error
        }
    }

    private func save() async {
        var e: [String: String] = [:]
        if clients.isEmpty { e["clientIds"] = "Informe ao menos um cliente" }
        if subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { e["subject"] = "Obrigatório" }
        if !isEditing, note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { e["noteHtml"] = "Obrigatório" }
        localErrors = e
        guard e.isEmpty else {
            toasts.error(APIError.validationMessage)
            return
        }
        let service = ConsultationsService(client: session.client)
        let input = ConsultationInput(clientIds: clients.map(\.id), subject: subject, matterId: matter?.id, responsibleId: responsibleId,
                                      noteHtml: isEditing ? nil : ConsultationHTML.html(fromPlainText: note))
        let id = consultationId
        let ok = await runner.run { _ in
            if let id {
                _ = try await service.update(id, input)
            } else {
                _ = try await service.create(input)
            }
        }
        if ok {
            toasts.success(isEditing ? "O atendimento foi atualizado." : "O atendimento foi adicionado.")
            ChangeFeed.shared.bump(.consultations)
            // Criar o atendimento marca os contatos como clientes.
            if !isEditing { ChangeFeed.shared.bump(.contacts) }
            dismiss()
        } else if let error = runner.error {
            toasts.error(error.fieldMessages.isEmpty ? error.userMessage : APIError.validationMessage)
        }
    }
}

// MARK: - Transformar em processo

extension ContactsUI {
    /// "Transformar em processo" do atendimento: `/convert` pré-preenche e `POST /matters` cria o processo com os
    /// clientes e o vínculo `fromConsultationId`. Campos essenciais; o restante se completa no processo.
    struct ConvertToMatterSheet: View {
        let consultationId: String
        let onCreated: (String) -> Void

        init(consultationId: String, onCreated: @escaping (String) -> Void) {
            self.consultationId = consultationId
            self.onCreated = onCreated
        }

        @Environment(SessionStore.self) private var session
        @Environment(ToastCenter.self) private var toasts
        @Environment(\.dismiss) private var dismiss

        @State private var clients: [ConsultationClientRef] = []
        @State private var roles: [String: PickedEntity] = [:]
        @State private var type = "LAWSUIT"
        @State private var cnj = ""
        @State private var responsibleId: String?
        @State private var visibility = "PUBLIC"
        @State private var notes = ""
        @State private var origin: String?
        @State private var loading = true
        @State private var loadError: Error?
        @State private var runner = ActionRunner()

        private static let types: [(String, String)] = [("LAWSUIT", "Judicial"), ("CASE", "Extrajudicial")]
        private static let visibilities: [(String, String)] = [("PUBLIC", "Público"), ("PRIVATE", "Privado")]

        var body: some View {
            OFormSheet("Transformar em processo", confirmTitle: "Criar", isSaving: runner.isRunning,
                       canConfirm: !loading && loadError == nil && !clients.isEmpty,
                       error: runner.error.flatMap { $0.fieldMessages.isEmpty ? $0.userMessage : nil },
                       onConfirm: { Task { await save() } }) {
                if loading {
                    OLoadingView().frame(minHeight: 280)
                } else if let loadError {
                    OErrorState(error: loadError) { await load() }.frame(minHeight: 280)
                } else {
                    form
                }
            }
            .task { await load() }
        }

        @ViewBuilder
        private var form: some View {
            if let origin {
                OBanner("Os clientes e o vínculo com “\(origin)” vão para o cadastro do processo; os registros ficam no atendimento.")
            }
            OSelectField("Tipo", selection: $type, options: Self.types)
            if type == "LAWSUIT" {
                OTextField("Número do processo (CNJ)", text: Binding(get: { cnj }, set: { cnj = ContactsUI.Masks.cnj($0) }),
                           placeholder: "0000000-00.0000.0.00.0000", error: runner.message(for: "cnjNumber"), keyboard: .numberPad)
            }
            OFormSection("Clientes") {
                ForEach(clients) { c in
                    VStack(alignment: .leading, spacing: OSpace.sm) {
                        HStack(spacing: OSpace.sm) {
                            OAvatar(name: c.name, size: 28)
                            Text(c.name).font(.oCalloutMedium).foregroundStyle(Color.oText)
                        }
                        OEntityField("Qualificação", type: .stakeholderRole,
                                     selection: Binding(get: { roles[c.id] }, set: { roles[c.id] = $0 }),
                                     placeholder: "Ex.: Autor, Requerente", required: true)
                    }
                    .oCard(padding: OSpace.md)
                }
                if let message = runner.message(for: "parties") {
                    Text(message).font(.oFootnote).foregroundStyle(Color.oDanger)
                }
            }
            OMemberField("Responsável", selection: $responsibleId, allowsNone: false, required: true, error: runner.message(for: "responsibleId"))
            OSelectField("Visibilidade", selection: $visibility, options: Self.visibilities)
            OTextArea("Observações", text: $notes)
        }

        private func load() async {
            loading = true
            defer { loading = false }
            do {
                let c = try await ConsultationsService(client: session.client).convert(consultationId, type: type)
                clients = c.clients
                origin = c.title
                notes = c.notes ?? ""
                responsibleId = c.responsibleId ?? session.me?.user.id
                loadError = nil
            } catch {
                loadError = error
            }
        }

        private func save() async {
            guard !clients.contains(where: { roles[$0.id] == nil }) else {
                toasts.error("Informe a qualificação de cada cliente.")
                return
            }
            var draft = ConsultationMatterDraft()
            draft.type = type
            draft.parties = clients.enumerated().map { index, c in
                ConsultationMatterDraft.Party(contactId: c.id, roleId: roles[c.id]?.id, isMainClient: index == 0)
            }
            draft.cnjNumber = type == "LAWSUIT" ? cnj : nil
            draft.responsibleId = responsibleId
            draft.visibility = visibility
            draft.notes = notes
            draft.fromConsultationId = consultationId
            let service = ConsultationsService(client: session.client)
            let body = draft
            var createdId: String?
            let ok = await runner.run { _ in createdId = try await service.createMatter(body).id }
            if ok, let createdId {
                toasts.success("Processo criado.")
                ChangeFeed.shared.bump(.matters)
                ChangeFeed.shared.bump(.consultations)
                dismiss()
                onCreated(createdId)
            } else if let error = runner.error {
                toasts.error(error.fieldMessages.first.map { $0.value } ?? error.userMessage)
            }
        }
    }
}
