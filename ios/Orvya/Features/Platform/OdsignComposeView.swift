import OrvyaKit
import SwiftUI
import UniformTypeIdentifiers

// ODSign › Configurar envelope: documentos, destinatários, vínculos, mensagem e campos; envia ou salva rascunho.

struct OdsignAttachmentDraft: Identifiable, Equatable {
    let id = UUID()
    var name = ""
    var help = ""
    var required = true
}

struct OdsignRecipientDraft: Identifiable, Equatable {
    let id = UUID()
    var name = ""
    var email = ""
    var type = "signer"
    var routingOrder: Int?
    var channel = "email"
    var phone = ""
    var authMethod = "signature"
    var requireTaxId = true
    var whatsappAuth = false
    var smsAuth = false
    var signAs: [String] = []
    var signAsLabel = ""
    var initials = false
    var attachments: [OdsignAttachmentDraft] = []
    var contactId: String?
    var contactName: String?

    var signs: Bool { OdsignCatalog.signs(type) }
    var phoneNeeded: Bool { OdsignCatalog.phoneNeeded(type: type, channel: channel, authMethod: signs ? authMethod : nil, whatsappAuth: whatsappAuth, smsAuth: smsAuth) }
}

struct OdsignFieldDraft: Identifiable, Equatable {
    let id = UUID()
    var recipientIndex = 0
    var documentIndex = 0
    var type = "signature"
    var page = 1
    var x: Double = 72
    var y: Double = 740
    var width: Double?
    var height: Double?
    var required = true
}

enum OdsignComposeDoc: Identifiable, Equatable {
    case upload(PickedFile)
    case document(OdsignOrvyaDocument)
    case original(envelopeId: String, name: String)

    var id: String {
        switch self {
        case let .upload(f): "u-\(f.id)"
        case let .document(d): "d-\(d.id)"
        case let .original(id, _): "o-\(id)"
        }
    }

    var name: String {
        switch self {
        case let .upload(f): f.name
        case let .document(d): d.name
        case let .original(_, name): name
        }
    }

    var origin: String {
        switch self {
        case let .upload(f): "Carregado agora · \(BR.fileSize(f.size))"
        case let .document(d): "Documento do Orvya\(d.sizeBytes.map { " · \(BR.fileSize($0))" } ?? "")"
        case .original: "Documento original do envelope copiado"
        }
    }
}

struct OdsignComposeView: View {
    let seed: OdsignComposeSeed
    let onCreated: (String) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss

    @State private var connection: Loader<OdsignConnection>?
    @State private var docs: [OdsignComposeDoc] = []
    @State private var picked: [PickedFile] = []
    @State private var recipients: [OdsignRecipientDraft] = [OdsignRecipientDraft()]
    @State private var soleSigner = false
    @State private var signingOrder = false
    @State private var subject = ""
    @State private var subjectTouched = false
    @State private var message = ""
    @State private var contact: SuggestOption?
    @State private var matter: SuggestOption?
    @State private var autoArchive: Bool?
    @State private var fields: [OdsignFieldDraft] = []
    @State private var errors: [String: String] = [:]
    @State private var submitting: Bool?
    @State private var prefilled = false
    @State private var prefillNote: String?
    @State private var pickingDocuments = false
    @State private var confirmDiscard = false
    @State private var dirty = false

    private var service: OdsignService { OdsignService(client: session.client) }

    var body: some View {
        NavigationStack {
            PlatformLoadView(loader: connection) { c in
                if !c.connected {
                    List {
                        Group {
                            OdsignConnectionBanner(connection: c)
                            if c.status == nil { OdsignNotConnectedView(connection: c) }
                        }
                        .orvyaRowDividers()
                    }
                    .orvyaCanvas()
                } else {
                    form(c)
                }
            }
            .navigationTitle("Configurar envelope")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group {
                    SheetCloseButton("Cancelar") { if dirty { confirmDiscard = true } else { dismiss() } }
                }.orvyaHeaderTint() }
            }
            .confirmationDialog("Descartar o envelope?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Descartar", role: .destructive) { dismiss() }
                Button("Continuar editando", role: .cancel) {}
            }
            .interactiveDismissDisabled(dirty || submitting != nil)
            .sheet(isPresented: $pickingDocuments) {
                OdsignOrvyaDocumentsSheet(allowed: rules.extensions) { list in addOrvyaDocuments(list) }
            }
        }
        .task {
            if connection == nil {
                let service = service
                connection = Loader { try await service.connection() }
            }
            await connection?.load()
            if autoArchive == nil { autoArchive = connection?.value?.autoArchive ?? true }
            await prefill()
        }
        .onChange(of: picked) { _, files in
            guard !files.isEmpty else { return }
            addUploads(files)
            picked = []
        }
        .onChange(of: docs) { _, list in
            if !subjectTouched { subject = list.first.map { String("Assine: \($0.name)".prefix(100)) } ?? "" }
        }
    }

    // MARK: Regras do plano

    private var rules: (extensions: [String], maxFiles: Int, maxMb: Int, label: String) {
        let plan = connection?.value?.plan
        let ext = (plan?.fileTypes.isEmpty == false ? plan?.fileTypes : nil) ?? OdsignCatalog.fileExtensions
        let label = ext.map { $0.uppercased() }.joined(separator: ", ")
        return (ext, plan?.maxFiles ?? OdsignCatalog.maxFiles, plan?.maxFileMb ?? 25, label)
    }

    private var allowedTypes: [UTType] {
        rules.extensions.compactMap { UTType(filenameExtension: $0) }
    }

    @ViewBuilder
    private func form(_ c: OdsignConnection) -> some View {
        Form {
            Group {
                if !errors.isEmpty {
                    Section { BannerView(text: errors["envelope"] ?? "Revise os campos indicados.", tone: .danger, systemImage: "exclamationmark.triangle") }
                }
                if let note = prefillNote { Section { BannerView(text: note, tone: .info, systemImage: "doc.on.doc") } }
                if let usage = c.plan?.usage("envelopes") {
                    Section {
                        if let limit = usage.limit, (usage.remaining ?? 0) <= 0 {
                            BannerView(text: "O limite de \(limit) envelopes do mês do plano \(c.plan?.name ?? "") do ODSign foi atingido. O ODSign recusa novos envios até o próximo mês ou até a conta mudar de plano; o rascunho continua disponível.", tone: .warning, systemImage: "exclamationmark")
                        } else {
                            Text("Plano \(c.plan?.name ?? "") do ODSign: \(usage.limit == nil ? "\(usage.used) envelopes no mês, sem limite" : "\(usage.used) de \(usage.limit ?? 0) envelopes no mês").")
                                .font(.orvya(.footnote)).foregroundStyle(.secondary)
                        }
                    }
                }

                Section {
                    ForEach(Array(docs.enumerated()), id: \.element.id) { i, d in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(d.name).lineLimit(2)
                            Text(d.origin).font(.orvya(.caption)).foregroundStyle(.secondary)
                            FieldErrorText(message: errors["documents.\(i)"])
                        }
                        .contextMenu {
                            if i > 0 { Button { move(i, -1) } label: { Label("Mover para cima", systemImage: "arrow.up") } }
                            if i < docs.count - 1 { Button { move(i, 1) } label: { Label("Mover para baixo", systemImage: "arrow.down") } }
                            Button(role: .destructive) { docs.remove(at: i); dirty = true } label: { DestructiveLabel("Remover", systemImage: OrvyaIcon.delete) }
                        }
                    }
                    .onDelete { docs.remove(atOffsets: $0); dirty = true }
                    .onMove { docs.move(fromOffsets: $0, toOffset: $1); dirty = true }
                    if docs.count < rules.maxFiles {
                        AttachmentPicker(files: $picked, maxFiles: rules.maxFiles - docs.count, allowedTypes: allowedTypes, label: "Carregar arquivos")
                        // Campo cinza de adicionar, como o "Carregar arquivos" acima (sem o texto azul de link).
                        Button { pickingDocuments = true } label: { Label("Escolher dos documentos do Orvya", systemImage: "doc.text") }
                            .orvyaAddField()
                            .accessibilityIdentifier("odsign.documentosOrvya")
                    }
                    FieldErrorText(message: errors["documents"])
                } header: {
                    Text("Documentos")
                } footer: {
                    Text("\(rules.label) · até \(rules.maxMb) MB por arquivo e \(rules.maxFiles) documentos por envelope. Toque e segure para mudar a ordem.")
                }

                Section {
                    Toggle("Sou o único signatário", isOn: Binding(get: { soleSigner }, set: { toggleSole($0) }))
                    Toggle("Definir a ordem de assinatura", isOn: $signingOrder).disabled(soleSigner)
                    ForEach(Array(recipients.enumerated()), id: \.element.id) { i, r in
                        NavigationLink {
                            OdsignRecipientEditor(draft: $recipients[i], index: i, signingOrder: signingOrder, locked: soleSigner, plan: c.plan, errors: errors, service: service)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(r.name.isEmpty ? "Destinatário \(i + 1)" : r.name)
                                Text([signingOrder ? "Ordem \(r.routingOrder ?? i + 1)" : nil, OdsignCatalog.recipientTypes.first { $0.value == r.type }?.label,
                                      r.channel == "email" ? r.email.nilIfBlank : r.phone.nilIfBlank].compactMap { $0 }.joined(separator: " · "))
                                    .font(.orvya(.caption)).foregroundStyle(.secondary)
                                if errors.keys.contains(where: { $0.hasPrefix("recipients.\(i).") }) {
                                    Text("Revise os dados deste destinatário.").font(.orvya(.caption)).foregroundStyle(Color.statusDanger)
                                }
                            }
                        }
                        .accessibilityIdentifier("odsign.destinatario.\(i)")
                    }
                    .onDelete { offsets in
                        guard recipients.count > offsets.count else { return }
                        for i in offsets.sorted(by: >) { removeRecipient(i) }
                    }
                    if !soleSigner && recipients.count < OdsignCatalog.maxRecipients {
                        Button {
                            recipients.append(OdsignRecipientDraft(routingOrder: signingOrder ? recipients.count + 1 : nil))
                            dirty = true
                        } label: { Label("Adicionar destinatário", systemImage: "person.badge.plus") }
                            .orvyaAddField()
                            .accessibilityIdentifier("odsign.adicionarDestinatario")
                    }
                } header: {
                    Text("Destinatários")
                } footer: {
                    Text(signingOrder ? "Cada ordem recebe o convite quando todos da anterior concluírem; destinatários com o mesmo número recebem juntos. Lembretes e validade seguem os padrões da conta no ODSign." : "Lembretes e validade seguem os padrões da conta no ODSign.")
                }

                Section("Vincular no Orvya") {
                    EntityPicker(title: "Contato", type: .contact, selection: $contact)
                    FieldErrorText(message: errors["contactId"])
                    EntityPicker(title: "Processo ou caso", type: .matter, selection: $matter)
                    FieldErrorText(message: errors["matterId"])
                    Toggle("Ao concluir, guardar o documento assinado no contato ou no processo", isOn: Binding(get: { autoArchive ?? true }, set: { autoArchive = $0 }))
                }

                Section {
                    TextField("Assunto", text: Binding(get: { subject }, set: { subject = String($0.prefix(100)); subjectTouched = true; dirty = true }))
                        .accessibilityIdentifier("odsign.assunto")
                    FieldErrorText(message: errors["subject"])
                    TextField("Mensagem (opcional)", text: $message, axis: .vertical)
                        .lineLimit(3...8)
                    FieldErrorText(message: errors["message"])
                } header: {
                    Text("Mensagem")
                } footer: {
                    Text("O assunto vai no convite: inclua o número do contrato ou do processo. A mensagem aparece no convite e na tela de assinatura.")
                }

                Section {
                    ForEach($fields) { $f in
                        OdsignFieldEditor(field: $f, recipients: recipients, docs: docs)
                    }
                    .onDelete { fields.remove(atOffsets: $0) }
                    Button {
                        fields.append(OdsignFieldDraft())
                        dirty = true
                    } label: { Label("Adicionar campo", systemImage: "plus") }
                    .orvyaAddField()
                    if errors.keys.contains(where: { $0.hasPrefix("fields") }) {
                        FieldErrorText(message: errors.first { $0.key.hasPrefix("fields") }?.value)
                    }
                } header: {
                    Text("Campos no documento")
                } footer: {
                    Text("Opcional. Sem campos, as assinaturas vão para o fim do documento. Posição em pontos PDF, a partir do canto superior esquerdo (A4: 595 × 842).")
                }

                Section {
                } footer: {
                    Text("O rascunho fica no ODSign e não sai para ninguém até você usar Enviar envelope.")
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: recipients) { _, _ in dirty = true }
        // As duas ações fixas embaixo, como no rodapé do web: salvar o rascunho (cinza) e enviar o envelope (azul).
        .orvyaBottomBar {
            Button { Task { await submit(send: false) } } label: {
                if submitting == false {
                    ProgressView().accessibilityLabel("Salvar rascunho")
                } else {
                    Text("Salvar rascunho")
                }
            }
            .buttonStyle(.orvyaSecondary)
            .disabled(submitting != nil || session.me?.isReadOnly == true)
            .accessibilityIdentifier("odsign.salvarRascunho")
            Button { Task { await submit(send: true) } } label: {
                if submitting == true {
                    ProgressView().accessibilityLabel("Enviar envelope")
                } else {
                    Text("Enviar envelope")
                }
            }
            .buttonStyle(.orvyaPrimary)
            .disabled(submitting != nil || session.me?.isReadOnly == true || connection?.value?.connected != true)
            .accessibilityIdentifier("platform.salvar")
        }
    }

    // MARK: Ações do formulário

    private func move(_ i: Int, _ delta: Int) {
        let item = docs.remove(at: i)
        docs.insert(item, at: i + delta)
        dirty = true
    }

    private func toggleSole(_ on: Bool) {
        soleSigner = on
        dirty = true
        guard on, let me = session.me else { return }
        signingOrder = false
        recipients = [OdsignRecipientDraft(name: me.user.name, email: me.user.email, authMethod: "signature")]
    }

    private func removeRecipient(_ i: Int) {
        recipients.remove(at: i)
        fields = fields.filter { $0.recipientIndex != i }.map { f in
            var f = f
            if f.recipientIndex > i { f.recipientIndex -= 1 }
            return f
        }
    }

    private func addUploads(_ files: [PickedFile]) {
        var rejected: [String] = []
        for f in files {
            let ext = (f.name as NSString).pathExtension.lowercased()
            if !rules.extensions.contains(ext) {
                rejected.append("\(f.name): envie \(rules.label).")
            } else if f.size > rules.maxMb * 1024 * 1024 {
                rejected.append("\(f.name): passa de \(rules.maxMb) MB, o limite do ODSign por arquivo.")
            } else if docs.count >= rules.maxFiles {
                rejected.append("Um envelope aceita até \(rules.maxFiles) documentos.")
            } else {
                docs.append(.upload(f))
            }
        }
        dirty = true
        errors["documents"] = nil
        if let first = rejected.first { toasts.error(first) }
    }

    private func addOrvyaDocuments(_ list: [OdsignOrvyaDocument]) {
        let fresh = list.filter { d in !docs.contains { if case let .document(x) = $0 { return x.id == d.id }; return false } }
        guard !fresh.isEmpty else { toasts.info(list.count == 1 ? "Esse documento já está no envelope." : "Esses documentos já estão no envelope."); return }
        let room = rules.maxFiles - docs.count
        guard room > 0 else { toasts.error("Um envelope aceita até \(rules.maxFiles) documentos."); return }
        docs += fresh.prefix(room).map { OdsignComposeDoc.document($0) }
        dirty = true
        errors["documents"] = nil
        toasts.success(fresh.count == 1 ? "Documento adicionado ao envelope." : "\(min(fresh.count, room)) documentos adicionados ao envelope.")
    }

    /// Pré-preenchimento: cópia de envelope (como no app do ODSign) ou contato.
    private func prefill() async {
        guard !prefilled else { return }
        prefilled = true
        let service = service
        if let copy = seed.copyFrom {
            do {
                let e = try await service.envelope(id: copy)
                subject = e.summary.subject
                subjectTouched = true
                message = e.message ?? ""
                signingOrder = e.signingOrder
                recipients = e.recipients.map { r in
                    OdsignRecipientDraft(
                        name: r.name, email: r.email ?? "", type: r.type, routingOrder: e.signingOrder ? r.routingOrder : nil, channel: r.channel ?? "email",
                        phone: r.phone.map { "+\($0.filter(\.isNumber))" } ?? "", authMethod: OdsignCatalog.signs(r.type) ? (r.authMethod ?? "signature") : "",
                        requireTaxId: r.requireTaxId ?? true, whatsappAuth: r.whatsappAuth, smsAuth: r.smsAuth, signAs: r.signAs, signAsLabel: r.signAsLabel ?? "",
                        initials: r.initials, attachments: r.attachmentRequests.map { OdsignAttachmentDraft(name: $0.name, help: $0.help ?? "", required: $0.required) },
                        contactId: r.contact?.id, contactName: r.contact?.name)
                }
                if recipients.isEmpty { recipients = [OdsignRecipientDraft()] }
                contact = e.summary.contact.map { SuggestOption(id: $0.id, label: $0.name ?? "Contato") }
                matter = e.summary.matter.map { SuggestOption(id: $0.id, label: $0.title) }
                if e.summary.status == "completed" {
                    docs = [.original(envelopeId: e.id, name: "\(e.summary.subject)-original.pdf")]
                    prefillNote = "Cópia de “\(e.summary.subject)”."
                } else {
                    prefillNote = "Cópia de “\(e.summary.subject)”. O ODSign só libera os arquivos de envelopes concluídos: carregue os documentos de novo."
                }
                dirty = false
            } catch {
                toasts.error(error)
            }
        } else if let contactId = seed.contactId {
            if let p = try? await service.contactPrefill(id: contactId) {
                contact = SuggestOption(id: p.id, label: p.name)
                recipients = [OdsignRecipientDraft(name: p.name, email: p.email ?? "", phone: p.phone ?? "", contactId: p.id, contactName: p.name)]
            }
        }
    }

    /// As mesmas conferências da tela do web antes de chamar a API (o servidor confere de novo).
    private func validate() -> [String: String] {
        var out: [String: String] = [:]
        if docs.isEmpty { out["documents"] = "Adicione pelo menos um documento." }
        let uploadBytes = docs.reduce(0) { sum, d in if case let .upload(f) = d { return sum + f.size }; return sum }
        if uploadBytes > MultipartForm.maxTotalBytes {
            out["documents"] = "Os arquivos carregados somam \(BR.fileSize(uploadBytes)); o limite por envio é de \(BR.fileSize(MultipartForm.maxTotalBytes)). Guarde os maiores em Documentos e escolha-os nos documentos do Orvya."
        }
        if subject.trimmingCharacters(in: .whitespaces).isEmpty { out["subject"] = "Informe o assunto." }
        for (i, r) in recipients.enumerated() {
            let p = "recipients.\(i)"
            if r.name.trimmingCharacters(in: .whitespaces).isEmpty { out["\(p).name"] = "Informe o nome." }
            let email = r.email.trimmingCharacters(in: .whitespaces)
            if email.isEmpty ? r.channel == "email" : !OdsignCatalog.emailValid(email) { out["\(p).email"] = "Informe um e-mail válido." }
            let phone = r.phoneNeeded ? r.phone.trimmingCharacters(in: .whitespaces) : ""
            let tokenByPhone = r.authMethod == "sms" || r.authMethod == "whatsapp"
            if !phone.isEmpty && !OdsignCatalog.phoneValid(phone) { out["\(p).phone"] = "Informe um celular válido com DDD." }
            else if phone.isEmpty && r.channel != "email" { out["\(p).phone"] = "Informe o celular com DDD." }
            if r.signs {
                let hasSignatureField = fields.contains { $0.recipientIndex == i && $0.type == "signature" }
                if r.authMethod.isEmpty && !hasSignatureField { out["\(p).authMethod"] = "Escolha a forma de autenticação." }
                if r.authMethod == "email" && r.channel != "email" { out["\(p).authMethod"] = "O token por e-mail exige o e-mail como forma de envio." }
                if phone.isEmpty && (tokenByPhone || r.whatsappAuth || r.smsAuth) && out["\(p).phone"] == nil {
                    out["\(p).phone"] = tokenByPhone ? "Informe o celular que recebe o token." : "Informe o celular que recebe o código."
                }
                if r.signAs.contains("other") && r.signAsLabel.trimmingCharacters(in: .whitespaces).isEmpty { out["\(p).signAsLabel"] = "Informe o papel." }
                for (j, a) in r.attachments.enumerated() where a.name.trimmingCharacters(in: .whitespaces).isEmpty {
                    out["\(p).attachmentRequests.\(j).name"] = "Informe o nome do documento."
                }
                let names = r.attachments.map { $0.name.trimmingCharacters(in: .whitespaces).lowercased() }
                if Set(names).count != names.count { out["\(p).attachmentRequests"] = "Cada documento pedido precisa de um nome diferente." }
            }
            if signingOrder, let order = r.routingOrder, !(1...50).contains(order) { out["\(p).routingOrder"] = "Use de 1 a 50." }
        }
        for (i, f) in fields.enumerated() {
            if f.documentIndex >= max(1, docs.count) { out["fields.\(i).documentIndex"] = "Documento inexistente." }
            if f.recipientIndex >= recipients.count { out["fields.\(i).recipientIndex"] = "Destinatário inexistente." }
        }
        return out
    }

    private func submit(send: Bool) async {
        let found = validate()
        errors = found
        guard found.isEmpty else {
            toasts.error(APIError.validationMessage)
            return
        }
        submitting = send
        defer { submitting = nil }
        var uploads: [OdsignUpload] = []
        var tokens: [String] = []
        for d in docs {
            switch d {
            case let .upload(f):
                tokens.append("upload:\(uploads.count)")
                uploads.append(OdsignUpload(fileName: f.name, data: f.data, mimeType: f.mimeType))
            case let .document(doc): tokens.append("document:\(doc.id)")
            case let .original(id, _): tokens.append("odsign:\(id)")
            }
        }
        let draft = OdsignEnvelopeDraft(
            subject: subject.trimmingCharacters(in: .whitespaces),
            message: message.trimmingCharacters(in: .whitespacesAndNewlines).nilIfBlank,
            signingOrder: signingOrder, send: send, documents: tokens,
            recipients: recipients.enumerated().map { i, r in
                let signs = r.signs
                return OdsignRecipientInput(
                    name: r.name.trimmingCharacters(in: .whitespaces), email: r.email.trimmingCharacters(in: .whitespaces).nilIfBlank, type: r.type,
                    routingOrder: signingOrder ? (r.routingOrder ?? i + 1) : nil, channel: r.channel,
                    phone: r.phoneNeeded ? r.phone.trimmingCharacters(in: .whitespaces).nilIfBlank : nil,
                    authMethod: signs && !r.authMethod.isEmpty ? r.authMethod : nil,
                    requireTaxId: signs && (r.requireTaxId || r.signAs.contains("witness")), whatsappAuth: signs && r.whatsappAuth, smsAuth: signs && r.smsAuth,
                    signAs: signs ? r.signAs : [], signAsLabel: signs && r.signAs.contains("other") ? r.signAsLabel.trimmingCharacters(in: .whitespaces).nilIfBlank : nil,
                    initials: signs && r.initials,
                    attachmentRequests: signs ? r.attachments.map { OdsignRecipientInput.AttachmentRequest(name: $0.name.trimmingCharacters(in: .whitespaces), help: $0.help.nilIfBlank, required: $0.required) } : [],
                    contactId: r.contactId)
            },
            fields: fields.map { OdsignFieldInput(recipientIndex: $0.recipientIndex, documentIndex: $0.documentIndex, type: $0.type, page: $0.page, x: $0.x, y: $0.y, width: $0.width, height: $0.height, required: $0.required) },
            contactId: contact?.id, matterId: matter?.id, autoArchive: autoArchive)
        let service = service
        do {
            let created = try await service.create(draft, uploads: uploads)
            toasts.success(send ? "Envelope enviado para assinatura." : "Rascunho salvo no ODSign.")
            dirty = false
            dismiss()
            onCreated(created.id)
        } catch let error as APIError {
            errors = error.fieldMessages
            if error.code == "ODSIGN_VALIDATION", send, let draftId = await findDraft(subject: draft.subject) {
                // O ODSign guardou o envelope como rascunho, com pendências: abre o rascunho em vez de duplicar.
                toasts.info("O ODSign salvou o envelope como rascunho, com pendências. \(error.userMessage)")
                dirty = false
                dismiss()
                onCreated(draftId)
            } else {
                toasts.error(error)
            }
        } catch {
            toasts.error(error)
        }
    }

    /// Rascunho recém-guardado pelo ODSign numa criação com pendências (o Orvya já gravou os vínculos dele).
    private func findDraft(subject: String) async -> String? {
        var q = OdsignListQuery()
        q.folder = "drafts"
        q.q = subject
        q.period = "1d"
        q.limit = 5
        let page = try? await service.envelopes(q)
        let recent = Date().addingTimeInterval(-300)
        return page?.items.first { $0.subject == subject && ($0.updatedAt ?? .distantPast) > recent }?.id
    }
}

/// Destinatário: nome, função, forma de envio, autenticação, papel, rubrica e documentos pedidos.
struct OdsignRecipientEditor: View {
    @Binding var draft: OdsignRecipientDraft
    let index: Int
    let signingOrder: Bool
    let locked: Bool
    let plan: OdsignPlan?
    let errors: [String: String]
    let service: OdsignService

    @Environment(ToastCenter.self) private var toasts
    @State private var contact: SuggestOption?

    private func e(_ field: String) -> String? { errors["recipients.\(index).\(field)"] }

    private func availabilityLabel(_ kind: String, _ value: String, _ label: String, current: String) -> String {
        guard let a = plan?.availability(kind, value), !a.available, value != current else { return label }
        return "\(label) (fora do plano\(plan?.name.map { " \($0)" } ?? ""))"
    }

    var body: some View {
        Form {
            Group {
                Section {
                    EntityPicker(title: "Contato do Orvya", type: .contact, selection: $contact)
                        .disabled(locked)
                    if let name = draft.contactName {
                        HStack {
                            Label(name, systemImage: "person.crop.circle.badge.checkmark").font(.orvya(.subheadline))
                            Spacer()
                            Button("Desvincular") { draft.contactId = nil; draft.contactName = nil }.buttonStyle(.borderless)
                        }
                    }
                } footer: {
                    Text("Preenche nome, e-mail e celular com os dados do contato e liga o envelope à aba Assinaturas dele.")
                }
                Section {
                    if signingOrder {
                        Stepper("Ordem: \(draft.routingOrder ?? index + 1)", value: Binding(get: { draft.routingOrder ?? index + 1 }, set: { draft.routingOrder = $0 }), in: 1...50)
                        FieldErrorText(message: e("routingOrder"))
                    }
                    TextField("Nome", text: $draft.name).textContentType(.name).disabled(locked)
                        .accessibilityIdentifier("odsign.destinatario.nome")
                    FieldErrorText(message: e("name"))
                    Picker("Função no envelope", selection: $draft.type) {
                        ForEach(OdsignCatalog.recipientTypes, id: \.value) { Text($0.label).tag($0.value) }
                    }
                    Text(OdsignCatalog.recipientTypes.first { $0.value == draft.type }?.hint ?? "").font(.orvya(.caption)).foregroundStyle(.secondary)
                }
                Section("Forma de envio") {
                    Picker("Enviar por", selection: $draft.channel) {
                        ForEach(OdsignCatalog.channels, id: \.value) { c in
                            Text(availabilityLabel("channels", c.value, c.label, current: draft.channel)).tag(c.value)
                        }
                    }
                    TextField(draft.channel == "email" ? "E-mail" : "E-mail (opcional com WhatsApp ou SMS)", text: $draft.email)
                        .keyboardType(.emailAddress).textContentType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled().disabled(locked)
                        .accessibilityIdentifier("odsign.destinatario.email")
                    FieldErrorText(message: e("email"))
                    if draft.phoneNeeded {
                        TextField("Celular com DDD", text: $draft.phone).keyboardType(.phonePad).textContentType(.telephoneNumber)
                        Text("Com DDD; para outro país, comece com + e o código do país.").font(.orvya(.caption)).foregroundStyle(.secondary)
                    }
                    FieldErrorText(message: e("phone"))
                }
                if draft.signs {
                    Section("Autenticação") {
                        Picker("Forma de autenticação", selection: $draft.authMethod) {
                            ForEach(OdsignCatalog.authMethods, id: \.value) { m in
                                let emailOnly = m.value == "email" && draft.channel != "email"
                                Text(emailOnly ? "\(m.label) (só com envio por e-mail)" : availabilityLabel("auth_methods", m.value, m.label, current: draft.authMethod)).tag(m.value)
                            }
                        }
                        Text(OdsignCatalog.authMethods.first { $0.value == draft.authMethod }?.hint ?? "").font(.orvya(.caption)).foregroundStyle(.secondary)
                        FieldErrorText(message: e("authMethod"))
                        Toggle("Pedir o CPF ou o CNPJ antes de assinar", isOn: $draft.requireTaxId)
                        Toggle("Exigir código por SMS para abrir o documento", isOn: $draft.smsAuth)
                        Toggle("Exigir código pelo WhatsApp para abrir o documento", isOn: $draft.whatsappAuth)
                    }
                    Section {
                        ForEach(0..<OdsignCatalog.maxSignAs, id: \.self) { slot in
                            if slot == 0 || draft.signAs.count >= slot {
                                Picker(slot == 0 ? "Papel" : "Papel \(slot + 1)", selection: signAsBinding(slot)) {
                                    Text(slot == 0 ? "Assinar" : "Tirar este papel").tag("")
                                    ForEach(OdsignCatalog.signAs.filter { (slot == 0 || !$0.action) && ($0.value == current(slot) || !draft.signAs.contains($0.value)) }, id: \.value) {
                                        Text($0.label).tag($0.value)
                                    }
                                }
                                .disabled(slot > 0 && draft.signAs.contains { OdsignCatalog.signAsActions.contains($0) })
                            }
                        }
                        if draft.signAs.contains("other") {
                            TextField("Nome do papel", text: Binding(get: { draft.signAsLabel }, set: { draft.signAsLabel = String($0.prefix(60)) }))
                            FieldErrorText(message: e("signAsLabel"))
                        }
                        FieldErrorText(message: e("signAs"))
                        Toggle("Rubricar todas as páginas", isOn: $draft.initials)
                    } header: {
                        Text("Papel na assinatura")
                    } footer: {
                        Text(draft.signAs.contains("witness") ? "Testemunha sempre informa o CPF antes de assinar." : "Até 3 papéis. Aprovar, Homologar e Acusar recebimento ficam sozinhos.")
                    }
                    Section {
                        ForEach($draft.attachments) { $a in
                            VStack(alignment: .leading) {
                                TextField("Nome do documento", text: Binding(get: { a.name }, set: { a.name = String($0.prefix(80)) }))
                                TextField("Instrução (opcional). Ex.: dos últimos 3 meses", text: Binding(get: { a.help }, set: { a.help = String($0.prefix(200)) }))
                                    .font(.orvya(.subheadline))
                                Toggle("Obrigatório", isOn: $a.required)
                            }
                        }
                        .onDelete { draft.attachments.remove(atOffsets: $0) }
                        if draft.attachments.count < OdsignCatalog.maxAttachmentRequests {
                            Menu {
                                ForEach(OdsignCatalog.attachmentSuggestions.filter { s in !draft.attachments.contains { $0.name == s } }, id: \.self) { s in
                                    Button(s) { draft.attachments.append(OdsignAttachmentDraft(name: s)) }
                                }
                                Button("Outro documento") { draft.attachments.append(OdsignAttachmentDraft()) }
                            } label: { Label("Pedir documento", systemImage: "plus") }
                            // Campo cinza de adicionar (o menu de sugestões abre ao tocar), sem o texto azul de link.
                            .orvyaAddField()
                        }
                        FieldErrorText(message: e("attachmentRequests"))
                    } header: {
                        Text("Documentos pedidos a quem assina")
                    } footer: {
                        Text("A pessoa envia os documentos ao assinar (exige a funcionalidade no plano do ODSign).")
                    }
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Destinatário \(index + 1)")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: contact) { _, option in
            guard let option else { return }
            Task {
                do {
                    let p = try await service.contactPrefill(id: option.id)
                    draft.name = p.name
                    if let email = p.email { draft.email = email }
                    if let phone = p.phone { draft.phone = phone }
                    draft.contactId = p.id
                    draft.contactName = p.name
                } catch {
                    toasts.error(error)
                }
                contact = nil
            }
        }
    }

    private func current(_ slot: Int) -> String { slot < draft.signAs.count ? draft.signAs[slot] : "" }

    private func signAsBinding(_ slot: Int) -> Binding<String> {
        Binding(get: { current(slot) }, set: { value in
            var list = draft.signAs
            if value.isEmpty {
                if slot < list.count { list.remove(at: slot) }
            } else if OdsignCatalog.signAsActions.contains(value) {
                list = [value]
            } else if slot < list.count {
                list[slot] = value
            } else {
                list.append(value)
            }
            draft.signAs = Array(list.prefix(OdsignCatalog.maxSignAs))
        })
    }
}

/// Campo posicionado: destinatário, documento, tipo, página, posição e tamanho.
struct OdsignFieldEditor: View {
    @Binding var field: OdsignFieldDraft
    let recipients: [OdsignRecipientDraft]
    let docs: [OdsignComposeDoc]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Destinatário", selection: $field.recipientIndex) {
                ForEach(Array(recipients.enumerated()), id: \.offset) { i, r in Text(r.name.isEmpty ? "Destinatário \(i + 1)" : r.name).tag(i) }
            }
            Picker("Documento", selection: $field.documentIndex) {
                if docs.isEmpty { Text("Documento 1").tag(0) }
                ForEach(Array(docs.enumerated()), id: \.offset) { i, d in Text(d.name).tag(i) }
            }
            Picker("Tipo", selection: Binding(get: { field.type }, set: { field.type = $0; field.width = nil; field.height = nil })) {
                ForEach(OdsignCatalog.fieldTypes, id: \.value) { Text($0.label).tag($0.value) }
            }
            Stepper("Página \(field.page)", value: $field.page, in: 1...9999)
            HStack {
                LabeledContent("X") { TextField("X", value: $field.x, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
                LabeledContent("Y") { TextField("Y", value: $field.y, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
            }
            HStack {
                let defaults = OdsignCatalog.fieldTypes.first { $0.value == field.type }
                LabeledContent("Largura") { TextField(defaults.map { String(Int($0.width)) } ?? "", value: $field.width, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
                LabeledContent("Altura") { TextField(defaults.map { String(Int($0.height)) } ?? "", value: $field.height, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
            }
            Toggle("Obrigatório", isOn: $field.required)
        }
    }
}

/// Documentos do Orvya para incluir no envelope (arquivos e documentos padrão, que vão em PDF).
struct OdsignOrvyaDocumentsSheet: View {
    let allowed: [String]
    let onPick: ([OdsignOrvyaDocument]) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var rows: [OdsignOrvyaDocument] = []
    @State private var loading = false
    @State private var error: Error?
    @State private var picked = Set<String>()

    var body: some View {
        NavigationStack {
            List {
                Group {
                    if let error {
                        ErrorStateView(error: error) { await load() }
                    } else if rows.isEmpty && !loading {
                        EmptyStateView(title: "Nenhum documento com arquivo encontrado", message: query.isEmpty ? nil : "Tente outra descrição ou outro nome de arquivo.", systemImage: "doc")
                    }
                    ForEach(rows) { d in
                        let ok = allowed.contains(d.fileExtension)
                        Button {
                            if picked.contains(d.id) { picked.remove(d.id) } else { picked.insert(d.id) }
                        } label: {
                            HStack {
                                Image(systemName: picked.contains(d.id) ? "checkmark.circle.fill" : "circle").foregroundStyle(Color.brandPrimary).accessibilityHidden(true)
                                VStack(alignment: .leading) {
                                    Text(d.description).foregroundStyle(Color.orvyaInk)
                                    Text("\(d.name)\(d.sizeBytes.map { " · \(BR.fileSize($0))" } ?? "")\(ok ? "" : (OdsignCatalog.fileExtensions.contains(d.fileExtension) ? " · formato fora do plano do ODSign" : " · formato não aceito pelo ODSign"))")
                                        .font(.orvya(.caption)).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .disabled(!ok)
                        .accessibilityAddTraits(picked.contains(d.id) ? .isSelected : [])
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .overlay { if loading && rows.isEmpty { ProgressView() } }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Descrição ou nome do arquivo")
            // Rolar os resultados da pesquisa recolhe o teclado, como nas demais listas.
            .scrollDismissesKeyboard(.immediately)
            .navigationTitle("Documentos do Orvya")
            .navigationBarTitleDisplayMode(.inline)
            // Vários documentos marcados de uma vez: a ação fixa embaixo diz quantos entram no envelope.
            .orvyaBottomAction(picked.isEmpty ? "Adicionar documentos" : picked.count == 1 ? "Adicionar 1 documento" : "Adicionar \(picked.count) documentos",
                               isEnabled: !picked.isEmpty, identifier: "odsign.documentosOrvya.adicionar") {
                onPick(rows.filter { picked.contains($0.id) })
                dismiss()
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Fechar") { dismiss() } }.orvyaHeaderTint() }
            }
            .task(id: query) {
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard !Task.isCancelled else { return }
                await load()
            }
        }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            rows = try await OdsignService(client: session.client).orvyaDocuments(search: query)
            error = nil
        } catch {
            self.error = error
        }
    }
}
