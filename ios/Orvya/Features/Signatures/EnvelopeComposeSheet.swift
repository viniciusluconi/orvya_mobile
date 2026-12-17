import OrvyaKit
import SwiftUI
import UniformTypeIdentifiers

// Configurar envelope (`EnvelopeComposePage` do web): documentos (do aparelho ou do Orvya), destinatários com função,
// forma de envio, autenticação, papel e ordem, vínculos no Orvya, assunto e mensagem e, opcionalmente, campos
// posicionados. Salva o rascunho no ODSign ou envia para assinatura.

struct SigAttachmentDraft: Identifiable, Equatable {
    let id = UUID()
    var name = ""
    var help = ""
    var required = true
}

struct SigRecipientDraft: Identifiable, Equatable {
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
    var attachments: [SigAttachmentDraft] = []
    var contactId: String?
    var contactName: String?

    var signs: Bool { OdsignCatalog.signs(type) }
    var phoneNeeded: Bool {
        OdsignCatalog.phoneNeeded(type: type, channel: channel, authMethod: signs ? authMethod : nil, whatsappAuth: whatsappAuth, smsAuth: smsAuth)
    }
}

struct SigFieldDraft: Identifiable, Equatable {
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

enum SigComposeDoc: Identifiable, Equatable {
    case upload(PickedFile)
    case document(id: String, name: String, size: Int?)
    case original(envelopeId: String, name: String)

    var id: String {
        switch self {
        case let .upload(f): "u-\(f.id)"
        case let .document(id, _, _): "d-\(id)"
        case let .original(id, _): "o-\(id)"
        }
    }

    var name: String {
        switch self {
        case let .upload(f): f.name
        case let .document(_, name, _): name
        case let .original(_, name): name
        }
    }

    var origin: String {
        switch self {
        case let .upload(f): "Carregado agora · \(BR.fileSize(f.size))"
        case let .document(_, _, size): "Documento do Orvya\(size.map { " · \(BR.fileSize($0))" } ?? "")"
        case .original: "Documento original do envelope copiado"
        }
    }
}

/// Configurar envelope (novo, cópia, com contato ou com documento do Orvya). `onCreated` recebe o id do envelope.
struct EnvelopeComposeSheet: View {
    let seed: SigComposeSeed
    let onCreated: (String) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss

    @State private var connection: Loader<OdsignConnection>?
    @State private var docs: [SigComposeDoc] = []
    @State private var picked: [PickedFile] = []
    @State private var recipients: [SigRecipientDraft] = [SigRecipientDraft()]
    @State private var soleSigner = false
    @State private var signingOrder = false
    @State private var subject = ""
    @State private var subjectTouched = false
    @State private var message = ""
    @State private var contact: PickedEntity?
    @State private var matter: PickedEntity?
    @State private var autoArchive = true
    @State private var fields: [SigFieldDraft] = []
    @State private var showFields = false
    @State private var errors: [String: String] = [:]
    /// `true` enviando, `false` salvando o rascunho.
    @State private var submitting: Bool?
    @State private var prefilled = false
    @State private var prefillNote: String?
    @State private var pickingDocuments = false
    @State private var confirmDiscard = false
    @State private var dirty = false
    /// Destinatários depois do pré-preenchimento, para saber se a pessoa mexeu neles.
    @State private var baselineRecipients: [SigRecipientDraft]?

    init(seed: SigComposeSeed = SigComposeSeed(), onCreated: @escaping (String) -> Void) {
        self.seed = seed
        self.onCreated = onCreated
    }

    private var service: OdsignService { OdsignService(client: session.client) }
    private var readOnly: Bool { session.me?.isReadOnly == true }
    private var isDirty: Bool { dirty || (baselineRecipients.map { $0 != recipients } ?? false) }

    var body: some View {
        NavigationStack {
            Group {
                if let connection {
                    OAsyncContent(connection) { c in
                        if c.connected {
                            form(c)
                        } else {
                            notConnected(c)
                        }
                    }
                } else {
                    OLoadingView()
                }
            }
            .oScreenBackground()
            .navigationTitle("Configurar envelope")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    OCloseButton { if isDirty { confirmDiscard = true } else { dismiss() } }
                        .disabled(submitting != nil)
                        .accessibilityIdentifier("compose.cancel")
                }
            }
            .confirmationDialog("Descartar o envelope?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Descartar", role: .destructive) { dismiss() }
                Button("Continuar editando", role: .cancel) {}
            }
            .sheet(isPresented: $pickingDocuments) {
                SigOrvyaDocumentsSheet(allowed: rules.extensions) { list in addOrvyaDocuments(list) }
            }
        }
        .interactiveDismissDisabled(isDirty || submitting != nil)
        .task {
            if connection == nil {
                let service = service
                connection = Loader { try await service.connection() }
            }
            guard let connection else { return }
            if connection.value == nil { await connection.load() }
            if !prefilled { autoArchive = connection.value?.autoArchive ?? true }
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
        let types = rules.extensions.compactMap { UTType(filenameExtension: $0) }
        return types.isEmpty ? [.pdf] : types
    }

    // MARK: Telas

    private func notConnected(_ c: OdsignConnection) -> some View {
        ScrollView {
            VStack(spacing: OSpace.lg) {
                SigConnectionBanner(connection: c)
                if c.status == nil {
                    SigNotConnectedView(connection: c) { await connection?.load() }
                }
            }
            .padding(OSpace.page)
        }
    }

    private func form(_ c: OdsignConnection) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: OSpace.xl) {
                topBanners(c)
                documentsSection
                recipientsSection(c)
                linksSection
                messageSection
                fieldsSection
                Text("O rascunho fica no ODSign e não sai para ninguém até você usar Enviar envelope.")
                    .font(.oFootnote)
                    .foregroundStyle(Color.oTextMuted)
            }
            .padding(OSpace.page)
            .oReadableWidth(680)
        }
        .scrollDismissesKeyboard(.interactively)
        .disabled(submitting != nil)
        .safeAreaInset(edge: .bottom) { bottomBar(c) }
    }

    @ViewBuilder
    private func topBanners(_ c: OdsignConnection) -> some View {
        if !errors.isEmpty {
            OBanner(errors["envelope"] ?? "Revise os campos indicados.", tone: .danger)
                .accessibilityIdentifier("compose.error")
        }
        if let note = prefillNote { OBanner(note, tone: .primary, icon: .copy) }
        if let usage = c.plan?.usage("envelopes") {
            if let limit = usage.limit, (usage.remaining ?? 1) <= 0 {
                OBanner("O limite de \(limit) envelopes do mês do plano \(c.plan?.name ?? "") do ODSign foi atingido. O ODSign recusa novos envios até o próximo mês ou até a conta mudar de plano; o rascunho continua disponível.",
                        tone: .warning)
            } else {
                Text("Plano \(c.plan?.name ?? "") do ODSign: \(usage.limit == nil ? "\(usage.used) envelopes no mês, sem limite" : "\(usage.used) de \(usage.limit ?? 0) envelopes no mês").")
                    .font(.oFootnote)
                    .foregroundStyle(Color.oTextMuted)
            }
        }
    }

    private func bottomBar(_ c: OdsignConnection) -> some View {
        HStack(spacing: OSpace.sm) {
            OButton("Salvar rascunho", variant: .secondary, fullWidth: true, isLoading: submitting == false) {
                Task { await submit(send: false) }
            }
            .disabled(submitting != nil || readOnly)
            .accessibilityIdentifier("compose.draft")
            OButton("Enviar envelope", icon: .paperPlane, fullWidth: true, isLoading: submitting == true) {
                Task { await submit(send: true) }
            }
            .disabled(submitting != nil || readOnly || !c.connected)
            .accessibilityIdentifier("compose.send")
        }
        .padding(.horizontal, OSpace.page)
        .padding(.vertical, OSpace.sm)
        .background {
            Color.oSurface.ignoresSafeArea(edges: .bottom)
        }
        .overlay(alignment: .top) { ODivider() }
    }

    // MARK: Documentos

    private var documentsSection: some View {
        OFormSection("Documentos") {
            if !docs.isEmpty {
                ORowGroup {
                    ForEach(Array(docs.enumerated()), id: \.element.id) { i, d in
                        if i > 0 { ODivider() }
                        documentRow(d, index: i)
                    }
                }
            }
            if docs.count < rules.maxFiles {
                AttachmentPicker(files: $picked, maxFiles: max(1, rules.maxFiles - docs.count), allowedTypes: allowedTypes,
                                 label: "Carregar arquivos")
                OButton("Escolher dos documentos do Orvya", icon: .fileAlt, variant: .outline, fullWidth: true) { pickingDocuments = true }
                    .accessibilityIdentifier("compose.orvyaDocuments")
            }
            if let error = errors["documents"] {
                Text(error).font(.oFootnote).foregroundStyle(Color.oDanger)
            }
            Text("\(rules.label) · até \(rules.maxMb) MB por arquivo e \(rules.maxFiles) documentos por envelope.")
                .font(.oFootnote)
                .foregroundStyle(Color.oTextMuted)
        }
    }

    private func documentRow(_ d: SigComposeDoc, index i: Int) -> some View {
        HStack(spacing: OSpace.md) {
            DocLibFileIcon(icon: DocLibFileType.icon(fileName: d.name), size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(d.name).font(.oCallout).foregroundStyle(Color.oText).lineLimit(2)
                Text(d.origin).font(.oCaption).foregroundStyle(Color.oTextMuted)
                if let error = errors["documents.\(i)"] {
                    Text(error).font(.oFootnote).foregroundStyle(Color.oDanger)
                }
            }
            Spacer(minLength: 0)
            Menu {
                if i > 0 { Button { move(i, -1) } label: { Label("Mover para cima", icon: .arrowUp) } }
                if i < docs.count - 1 { Button { move(i, 1) } label: { Label("Mover para baixo", icon: .arrowDown) } }
                Button(role: .destructive) { removeDocument(i) } label: { Label("Remover", icon: .trashAlt) }
            } label: {
                IconView(.ellipsisH, size: 20).foregroundStyle(Color.oText).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Ações de \(d.name)")
        }
        .padding(.vertical, OSpace.xs)
    }

    // MARK: Destinatários

    private func recipientsSection(_ c: OdsignConnection) -> some View {
        OFormSection("Destinatários") {
            ORowGroup {
                OToggleRow("Sou o único signatário", isOn: Binding(get: { soleSigner }, set: { toggleSole($0) }),
                           identifier: "compose.soleSigner")
                ODivider()
                OToggleRow("Definir a ordem de assinatura", subtitle: "Cada ordem recebe o convite quando todos da anterior concluírem.",
                           isOn: $signingOrder, identifier: "compose.signingOrder")
                    .disabled(soleSigner)
            }
            ForEach(Array(recipients.enumerated()), id: \.element.id) { i, r in
                recipientRow(r, index: i, plan: c.plan)
            }
            if !soleSigner && recipients.count < OdsignCatalog.maxRecipients {
                OButton("Adicionar destinatário", icon: .userPlus, variant: .outline, fullWidth: true) {
                    recipients.append(SigRecipientDraft(routingOrder: signingOrder ? recipients.count + 1 : nil))
                }
                .accessibilityIdentifier("compose.addRecipient")
            }
            Text("Lembretes e validade seguem os padrões da conta no ODSign.")
                .font(.oFootnote)
                .foregroundStyle(Color.oTextMuted)
        }
    }

    private func recipientRow(_ r: SigRecipientDraft, index i: Int, plan: OdsignPlan?) -> some View {
        HStack(spacing: OSpace.sm) {
            NavigationLink {
                SigRecipientEditor(draft: $recipients[i], index: i, signingOrder: signingOrder, locked: soleSigner, plan: plan,
                                   errors: errors, service: service)
            } label: {
                HStack(spacing: OSpace.md) {
                    OAvatar(name: r.name.isEmpty ? "?" : r.name, size: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(r.name.isEmpty ? "Destinatário \(i + 1)" : r.name).font(.oHeadline).foregroundStyle(Color.oText).lineLimit(1)
                        Text(recipientSummary(r, index: i)).font(.oFootnote).foregroundStyle(Color.oTextMuted).lineLimit(2)
                        if errors.keys.contains(where: { $0.hasPrefix("recipients.\(i).") }) {
                            Text("Revise os dados deste destinatário.").font(.oFootnote).foregroundStyle(Color.oDanger)
                        }
                    }
                    Spacer(minLength: 0)
                    OChevron()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("compose.recipient.\(i)")
            if recipients.count > 1 && !soleSigner {
                OIconButton(.times, label: "Remover destinatário \(i + 1)", size: 20, tint: .oText) { removeRecipient(i) }
            }
        }
        .oCard(padding: OSpace.md)
    }

    private func recipientSummary(_ r: SigRecipientDraft, index i: Int) -> String {
        [signingOrder ? "Ordem \(r.routingOrder ?? i + 1)" : nil,
         OdsignCatalog.recipientTypes.first(where: { $0.value == r.type })?.label,
         r.channel == "email" ? r.email.nilIfBlank : r.phone.nilIfBlank]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    // MARK: Vínculos, mensagem e campos

    private var linksSection: some View {
        OFormSection("Vincular no Orvya") {
            OEntityField("Contato", type: .contact, selection: $contact, placeholder: "Nenhum", error: errors["contactId"],
                         identifier: "compose.contact")
            OEntityField("Processo ou caso", type: .matter, selection: $matter, placeholder: "Nenhum", error: errors["matterId"],
                         identifier: "compose.matter")
            OToggleRow("Ao concluir, guardar o documento assinado no contato ou no processo", isOn: $autoArchive)
        }
    }

    private var messageSection: some View {
        OFormSection("Mensagem") {
            VStack(alignment: .trailing, spacing: 4) {
                OTextField("Assunto", text: Binding(get: { subject }, set: {
                    subject = String($0.prefix(100))
                    subjectTouched = true
                    dirty = true
                }), required: true, help: "O assunto vai no convite: inclua o número do contrato ou do processo.",
                           error: errors["subject"], identifier: "compose.subject")
                Text("\(subject.count)/100").font(.oCaption).foregroundStyle(Color.oTextSubtle)
            }
            OTextArea("Mensagem (opcional)", text: Binding(get: { message }, set: { message = $0; dirty = true }),
                      placeholder: "Aparece no convite e na tela de assinatura.", error: errors["message"], identifier: "compose.message")
        }
    }

    private var fieldsSection: some View {
        VStack(alignment: .leading, spacing: OSpace.md) {
            DisclosureGroup(isExpanded: $showFields) {
                VStack(alignment: .leading, spacing: OSpace.md) {
                    Text("Sem campos, as assinaturas vão para o fim do documento. Posição em pontos PDF, a partir do canto superior esquerdo (A4: 595 × 842).")
                        .font(.oFootnote)
                        .foregroundStyle(Color.oTextMuted)
                    ForEach(Array(fields.enumerated()), id: \.element.id) { i, _ in
                        SigFieldEditor(field: $fields[i], recipients: recipients, docs: docs) {
                            fields.remove(at: i)
                        }
                    }
                    OButton("Adicionar campo", icon: .plus, variant: .outline, fullWidth: true) {
                        fields.append(SigFieldDraft())
                        dirty = true
                    }
                    if let error = errors.first(where: { $0.key.hasPrefix("fields") })?.value {
                        Text(error).font(.oFootnote).foregroundStyle(Color.oDanger)
                    }
                }
                .padding(.top, OSpace.sm)
            } label: {
                Text(fields.isEmpty ? "Campos no documento (opcional)" : "Campos no documento (\(fields.count))")
                    .oOverlineText()
            }
            .tint(Color.oTextMuted)
        }
    }

    // MARK: Ações do formulário

    private func move(_ i: Int, _ delta: Int) {
        let j = i + delta
        guard docs.indices.contains(i), docs.indices.contains(j) else { return }
        docs.swapAt(i, j)
        dirty = true
    }

    private func removeDocument(_ i: Int) {
        guard docs.indices.contains(i) else { return }
        docs.remove(at: i)
        fields = fields.filter { $0.documentIndex != i }.map { f in
            var f = f
            if f.documentIndex > i { f.documentIndex -= 1 }
            return f
        }
        dirty = true
    }

    private func toggleSole(_ on: Bool) {
        soleSigner = on
        dirty = true
        guard on, let me = session.me else { return }
        signingOrder = false
        recipients = [SigRecipientDraft(name: me.user.name, email: me.user.email, authMethod: "signature")]
    }

    private func removeRecipient(_ i: Int) {
        guard recipients.indices.contains(i), recipients.count > 1 else { return }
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
        let fresh = list.filter { d in
            !docs.contains { doc in
                if case let .document(id, _, _) = doc { return id == d.id }
                return false
            }
        }
        guard !fresh.isEmpty else {
            toasts.info(list.count == 1 ? "Esse documento já está no envelope." : "Esses documentos já estão no envelope.")
            return
        }
        let room = rules.maxFiles - docs.count
        guard room > 0 else {
            toasts.error("Um envelope aceita até \(rules.maxFiles) documentos.")
            return
        }
        docs += fresh.prefix(room).map { SigComposeDoc.document(id: $0.id, name: $0.name, size: $0.sizeBytes) }
        dirty = true
        errors["documents"] = nil
        let added = min(fresh.count, room)
        toasts.success(added == 1 ? "Documento adicionado ao envelope." : "\(added) documentos adicionados ao envelope.")
    }

    /// Pré-preenchimento: cópia de envelope (como no app do ODSign), documento do Orvya e/ou contato.
    private func prefill() async {
        guard !prefilled else { return }
        prefilled = true
        let service = service
        if let docId = seed.documentId {
            docs = [.document(id: docId, name: seed.documentName ?? "documento.pdf", size: seed.documentSize)]
            matter = seed.matter
            contact = seed.contact
        }
        if let copy = seed.copyFrom {
            do {
                let e = try await service.envelope(id: copy)
                applyCopy(e)
            } catch {
                toasts.error(error)
            }
        } else if let contactId = seed.contactId {
            if let p = try? await service.contactPrefill(id: contactId) {
                contact = PickedEntity(id: p.id, label: p.name)
                recipients = [SigRecipientDraft(name: p.name, email: p.email ?? "", phone: p.phone ?? "", contactId: p.id, contactName: p.name)]
            }
        }
        dirty = false
        baselineRecipients = recipients
    }

    private func applyCopy(_ e: OdsignEnvelopeDetail) {
        subject = e.summary.subject
        subjectTouched = true
        message = e.message ?? ""
        signingOrder = e.signingOrder
        recipients = e.recipients.map { r in
            SigRecipientDraft(
                name: r.name, email: r.email ?? "", type: r.type, routingOrder: e.signingOrder ? r.routingOrder : nil,
                channel: r.channel ?? "email", phone: r.phone.map { "+\($0.filter(\.isNumber))" } ?? "",
                authMethod: OdsignCatalog.signs(r.type) ? (r.authMethod ?? "signature") : "",
                requireTaxId: r.requireTaxId ?? true, whatsappAuth: r.whatsappAuth, smsAuth: r.smsAuth, signAs: r.signAs,
                signAsLabel: r.signAsLabel ?? "", initials: r.initials,
                attachments: r.attachmentRequests.map { SigAttachmentDraft(name: $0.name, help: $0.help ?? "", required: $0.required) },
                contactId: r.contact?.id, contactName: r.contact?.name)
        }
        if recipients.isEmpty { recipients = [SigRecipientDraft()] }
        contact = e.summary.contact.map { PickedEntity(id: $0.id, label: $0.name ?? "Contato") }
        matter = e.summary.matter.map { PickedEntity(id: $0.id, label: $0.title) }
        if e.summary.status == "completed" {
            docs = [.original(envelopeId: e.id, name: "\(e.summary.subject)-original.pdf")]
            prefillNote = "Cópia de “\(e.summary.subject)”."
        } else {
            prefillNote = "Cópia de “\(e.summary.subject)”. O ODSign só libera os arquivos de envelopes concluídos: carregue os documentos de novo."
        }
    }

    /// As mesmas conferências da tela do web antes de chamar a API (o servidor confere de novo).
    private func validate() -> [String: String] {
        var out: [String: String] = [:]
        if docs.isEmpty { out["documents"] = "Adicione pelo menos um documento." }
        let uploadBytes = docs.reduce(0) { sum, d in
            if case let .upload(f) = d { return sum + f.size }
            return sum
        }
        if uploadBytes > MultipartForm.maxTotalBytes {
            out["documents"] = "Os arquivos carregados somam \(BR.fileSize(uploadBytes)); o limite por envio é de \(BR.fileSize(MultipartForm.maxTotalBytes)). Guarde os maiores em Documentos e escolha-os nos documentos do Orvya."
        }
        if subject.trimmingCharacters(in: .whitespaces).isEmpty { out["subject"] = "Informe o assunto." }
        for (i, r) in recipients.enumerated() {
            validateRecipient(r, index: i, into: &out)
        }
        for (i, f) in fields.enumerated() {
            if f.documentIndex >= max(1, docs.count) { out["fields.\(i).documentIndex"] = "Documento inexistente." }
            if f.recipientIndex >= recipients.count { out["fields.\(i).recipientIndex"] = "Destinatário inexistente." }
        }
        return out
    }

    private func validateRecipient(_ r: SigRecipientDraft, index i: Int, into out: inout [String: String]) {
        let p = "recipients.\(i)"
        if r.name.trimmingCharacters(in: .whitespaces).isEmpty { out["\(p).name"] = "Informe o nome." }
        let email = r.email.trimmingCharacters(in: .whitespaces)
        if email.isEmpty ? r.channel == "email" : !OdsignCatalog.emailValid(email) { out["\(p).email"] = "Informe um e-mail válido." }
        let phone = r.phoneNeeded ? r.phone.trimmingCharacters(in: .whitespaces) : ""
        let tokenByPhone = r.authMethod == "sms" || r.authMethod == "whatsapp"
        if !phone.isEmpty && !OdsignCatalog.phoneValid(phone) {
            out["\(p).phone"] = "Informe um celular válido com DDD."
        } else if phone.isEmpty && r.channel != "email" {
            out["\(p).phone"] = "Informe o celular com DDD."
        }
        if r.signs {
            let hasSignatureField = fields.contains { $0.recipientIndex == i && $0.type == "signature" }
            if r.authMethod.isEmpty && !hasSignatureField { out["\(p).authMethod"] = "Escolha a forma de autenticação." }
            if r.authMethod == "email" && r.channel != "email" { out["\(p).authMethod"] = "O token por e-mail exige o e-mail como forma de envio." }
            if phone.isEmpty && (tokenByPhone || r.whatsappAuth || r.smsAuth) && out["\(p).phone"] == nil {
                out["\(p).phone"] = tokenByPhone ? "Informe o celular que recebe o token." : "Informe o celular que recebe o código."
            }
            if r.signAs.contains("other") && r.signAsLabel.trimmingCharacters(in: .whitespaces).isEmpty {
                out["\(p).signAsLabel"] = "Informe o papel."
            }
            for (j, a) in r.attachments.enumerated() where a.name.trimmingCharacters(in: .whitespaces).isEmpty {
                out["\(p).attachmentRequests.\(j).name"] = "Informe o nome do documento."
            }
            let names = r.attachments.map { $0.name.trimmingCharacters(in: .whitespaces).lowercased() }
            if Set(names).count != names.count { out["\(p).attachmentRequests"] = "Cada documento pedido precisa de um nome diferente." }
        }
        if signingOrder, let order = r.routingOrder, !(1...50).contains(order) { out["\(p).routingOrder"] = "Use de 1 a 50." }
    }

    private func buildDraft(send: Bool) -> (OdsignEnvelopeDraft, [OdsignUpload]) {
        var uploads: [OdsignUpload] = []
        var tokens: [String] = []
        for d in docs {
            switch d {
            case let .upload(f):
                tokens.append("upload:\(uploads.count)")
                uploads.append(OdsignUpload(fileName: f.name, data: f.data, mimeType: f.mimeType))
            case let .document(id, _, _):
                tokens.append("document:\(id)")
            case let .original(id, _):
                tokens.append("odsign:\(id)")
            }
        }
        let order = signingOrder
        let inputs: [OdsignRecipientInput] = recipients.enumerated().map { i, r in
            Self.recipientInput(r, index: i, signingOrder: order)
        }
        let fieldInputs = fields.map {
            OdsignFieldInput(recipientIndex: $0.recipientIndex, documentIndex: $0.documentIndex, type: $0.type, page: $0.page,
                             x: $0.x, y: $0.y, width: $0.width, height: $0.height, required: $0.required)
        }
        let draft = OdsignEnvelopeDraft(
            subject: subject.trimmingCharacters(in: .whitespaces),
            message: message.nilIfBlank,
            signingOrder: signingOrder, send: send, documents: tokens, recipients: inputs, fields: fieldInputs,
            contactId: contact?.id, matterId: matter?.id, autoArchive: autoArchive)
        return (draft, uploads)
    }

    private static func recipientInput(_ r: SigRecipientDraft, index i: Int, signingOrder: Bool) -> OdsignRecipientInput {
        let signs = r.signs
        let attachments = signs
            ? r.attachments.map { OdsignRecipientInput.AttachmentRequest(name: $0.name.trimmingCharacters(in: .whitespaces), help: $0.help.nilIfBlank, required: $0.required) }
            : []
        return OdsignRecipientInput(
            name: r.name.trimmingCharacters(in: .whitespaces),
            email: r.email.nilIfBlank,
            type: r.type,
            routingOrder: signingOrder ? (r.routingOrder ?? i + 1) : nil,
            channel: r.channel,
            phone: r.phoneNeeded ? r.phone.nilIfBlank : nil,
            authMethod: signs && !r.authMethod.isEmpty ? r.authMethod : nil,
            requireTaxId: signs && (r.requireTaxId || r.signAs.contains("witness")),
            whatsappAuth: signs && r.whatsappAuth,
            smsAuth: signs && r.smsAuth,
            signAs: signs ? r.signAs : [],
            signAsLabel: signs && r.signAs.contains("other") ? r.signAsLabel.nilIfBlank : nil,
            initials: signs && r.initials,
            attachmentRequests: attachments,
            contactId: r.contactId)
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
        let (draft, uploads) = buildDraft(send: send)
        let service = service
        do {
            let created = try await service.create(draft, uploads: uploads)
            toasts.success(send ? "Envelope enviado para assinatura." : "Rascunho salvo no ODSign.")
            finish(created.id)
        } catch let error as APIError {
            errors = error.fieldMessages
            if error.code == "ODSIGN_VALIDATION", send, let draftId = await findDraft(subject: draft.subject) {
                // O ODSign guardou o envelope como rascunho, com pendências: abre o rascunho em vez de duplicar.
                toasts.info("O ODSign salvou o envelope como rascunho, com pendências. \(error.userMessage)")
                finish(draftId)
            } else {
                toasts.error(error)
            }
        } catch {
            toasts.error(error)
        }
    }

    private func finish(_ id: String) {
        dirty = false
        baselineRecipients = recipients
        ChangeFeed.shared.bump(.envelopes)
        dismiss()
        onCreated(id)
    }

    /// Rascunho recém-guardado pelo ODSign numa criação com pendências.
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

// MARK: - Destinatário

/// Destinatário: contato do Orvya, nome, função, forma de envio, autenticação, papel, rubrica e documentos pedidos.
struct SigRecipientEditor: View {
    @Binding var draft: SigRecipientDraft
    let index: Int
    let signingOrder: Bool
    let locked: Bool
    let plan: OdsignPlan?
    let errors: [String: String]
    let service: OdsignService

    @Environment(ToastCenter.self) private var toasts
    @State private var contact: PickedEntity?

    private func e(_ field: String) -> String? { errors["recipients.\(index).\(field)"] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: OSpace.xl) {
                contactSection
                identitySection
                channelSection
                if draft.signs {
                    authSection
                    roleSection
                    attachmentsSection
                }
            }
            .padding(OSpace.page)
            .oReadableWidth(680)
        }
        .scrollDismissesKeyboard(.interactively)
        .oScreenBackground()
        .navigationTitle("Destinatário \(index + 1)")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: contact) { _, option in
            guard let option else { return }
            Task { await applyContact(option) }
        }
    }

    private var contactSection: some View {
        OFormSection("Contato do Orvya") {
            OEntityField(nil, type: .contact, selection: $contact, placeholder: "Buscar contato", identifier: "recipient.contact")
                .disabled(locked)
            if let name = draft.contactName {
                HStack(spacing: OSpace.sm) {
                    IconView(.userCheck, size: 16).foregroundStyle(Color.oSuccess)
                    Text(name).font(.oSubheadlineMedium).foregroundStyle(Color.oText)
                    Spacer()
                    OTextLink("Desvincular") {
                        draft.contactId = nil
                        draft.contactName = nil
                    }
                    .font(.oFootnoteMedium)
                }
            }
            Text("Preenche nome, e-mail e celular com os dados do contato e liga o envelope à aba Assinaturas dele.")
                .font(.oFootnote)
                .foregroundStyle(Color.oTextMuted)
        }
    }

    private var identitySection: some View {
        OFormSection("Quem recebe") {
            if signingOrder {
                OFieldFrame(label: "Ordem de assinatura", error: e("routingOrder")) {
                    Stepper("Ordem \(draft.routingOrder ?? index + 1)",
                            value: Binding(get: { draft.routingOrder ?? index + 1 }, set: { draft.routingOrder = $0 }), in: 1...50)
                        .font(.oCallout)
                }
            }
            OTextField("Nome", text: $draft.name, required: true, error: e("name"), contentType: .name, autocapitalization: .words,
                       identifier: "recipient.name")
                .disabled(locked)
            OSelectField("Função no envelope", selection: $draft.type, options: OdsignCatalog.recipientTypes.map { ($0.value, $0.label) })
            if let hint = OdsignCatalog.recipientTypes.first(where: { $0.value == draft.type })?.hint {
                Text(hint).font(.oFootnote).foregroundStyle(Color.oTextMuted)
            }
        }
    }

    private var channelSection: some View {
        OFormSection("Forma de envio") {
            OSelectField("Enviar por", selection: $draft.channel,
                         options: OdsignCatalog.channels.map { ($0.value, availabilityLabel("channels", $0.value, $0.label, current: draft.channel)) })
            OTextField(draft.channel == "email" ? "E-mail" : "E-mail (opcional)", text: $draft.email, required: draft.channel == "email",
                       error: e("email"), keyboard: .emailAddress, contentType: .emailAddress, autocapitalization: .never,
                       identifier: "recipient.email")
                .disabled(locked)
            if draft.phoneNeeded {
                OTextField("Celular", text: $draft.phone, placeholder: "(11) 98765-4321", required: true,
                           help: "Com DDD; para outro país, comece com + e o código do país.", error: e("phone"),
                           keyboard: .phonePad, contentType: .telephoneNumber, identifier: "recipient.phone")
            } else if let error = e("phone") {
                Text(error).font(.oFootnote).foregroundStyle(Color.oDanger)
            }
        }
    }

    private var authSection: some View {
        OFormSection("Autenticação") {
            OSelectField("Forma de autenticação", selection: $draft.authMethod, options: authOptions, error: e("authMethod"))
            if let hint = OdsignCatalog.authMethods.first(where: { $0.value == draft.authMethod })?.hint {
                Text(hint).font(.oFootnote).foregroundStyle(Color.oTextMuted)
            }
            ORowGroup {
                OToggleRow("Pedir o CPF ou o CNPJ antes de assinar", isOn: $draft.requireTaxId)
                ODivider()
                OToggleRow("Exigir código por SMS para abrir o documento", isOn: $draft.smsAuth)
                ODivider()
                OToggleRow("Exigir código pelo WhatsApp para abrir o documento", isOn: $draft.whatsappAuth)
            }
        }
    }

    private var authOptions: [(String, String)] {
        OdsignCatalog.authMethods.map { m in
            if m.value == "email" && draft.channel != "email" { return (m.value, "\(m.label) (só com envio por e-mail)") }
            return (m.value, availabilityLabel("auth_methods", m.value, m.label, current: draft.authMethod))
        }
    }

    private var roleSection: some View {
        OFormSection("Papel na assinatura") {
            ForEach(0..<OdsignCatalog.maxSignAs, id: \.self) { slot in
                if slot == 0 || draft.signAs.count >= slot {
                    OSelectField(slot == 0 ? "Papel" : "Papel \(slot + 1)", selection: signAsBinding(slot), options: signAsOptions(slot))
                        .disabled(slot > 0 && draft.signAs.contains { OdsignCatalog.signAsActions.contains($0) })
                }
            }
            if draft.signAs.contains("other") {
                OTextField("Nome do papel", text: Binding(get: { draft.signAsLabel }, set: { draft.signAsLabel = String($0.prefix(60)) }),
                           required: true, error: e("signAsLabel"))
            }
            if let error = e("signAs") { Text(error).font(.oFootnote).foregroundStyle(Color.oDanger) }
            Text(draft.signAs.contains("witness")
                 ? "Testemunha sempre informa o CPF antes de assinar."
                 : "Até 3 papéis. Aprovar, Homologar e Acusar recebimento ficam sozinhos.")
                .font(.oFootnote)
                .foregroundStyle(Color.oTextMuted)
            OToggleRow("Rubricar todas as páginas", isOn: $draft.initials)
        }
    }

    private func signAsOptions(_ slot: Int) -> [(String, String)] {
        let first: (String, String) = ("", slot == 0 ? "Assinar" : "Tirar este papel")
        let rest = OdsignCatalog.signAs
            .filter { (slot == 0 || !$0.action) && ($0.value == current(slot) || !draft.signAs.contains($0.value)) }
            .map { ($0.value, $0.label) }
        return [first] + rest
    }

    private var attachmentsSection: some View {
        OFormSection("Documentos pedidos a quem assina") {
            ForEach(Array(draft.attachments.enumerated()), id: \.element.id) { j, _ in
                attachmentCard(j)
            }
            if draft.attachments.count < OdsignCatalog.maxAttachmentRequests {
                Menu {
                    ForEach(OdsignCatalog.attachmentSuggestions.filter { s in !draft.attachments.contains { $0.name == s } }, id: \.self) { s in
                        Button(s) { draft.attachments.append(SigAttachmentDraft(name: s)) }
                    }
                    Button("Outro documento") { draft.attachments.append(SigAttachmentDraft()) }
                } label: {
                    HStack(spacing: 6) {
                        IconView(.plus, size: 16)
                        Text("Pedir documento")
                    }
                    .oButtonText()
                    .foregroundStyle(Color.oText)
                    .frame(maxWidth: .infinity, minHeight: OSize.control)
                    .background(Capsule().fill(Color.oSurface))
                    .overlay(Capsule().strokeBorder(Color.oBorder, lineWidth: 1))
                }
            }
            if let error = e("attachmentRequests") { Text(error).font(.oFootnote).foregroundStyle(Color.oDanger) }
            Text("A pessoa envia os documentos ao assinar (exige a funcionalidade no plano do ODSign).")
                .font(.oFootnote)
                .foregroundStyle(Color.oTextMuted)
        }
    }

    private func attachmentCard(_ j: Int) -> some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            HStack {
                Text("Documento \(j + 1)").font(.oSubheadlineMedium).foregroundStyle(Color.oText)
                Spacer()
                OIconButton(.trashAlt, label: "Remover documento pedido \(j + 1)", size: 20, tint: .oText) {
                    if draft.attachments.indices.contains(j) { draft.attachments.remove(at: j) }
                }
            }
            OTextField("Nome do documento", text: attachmentBinding(j, \.name, limit: 80), required: true,
                       error: e("attachmentRequests.\(j).name"))
            OTextField("Instrução (opcional)", text: attachmentBinding(j, \.help, limit: 200), placeholder: "Ex.: dos últimos 3 meses")
            OToggleRow("Obrigatório", isOn: Binding(get: { draft.attachments.indices.contains(j) ? draft.attachments[j].required : true },
                                                     set: { if draft.attachments.indices.contains(j) { draft.attachments[j].required = $0 } }))
        }
        .oCard(padding: OSpace.md)
    }

    private func attachmentBinding(_ j: Int, _ key: WritableKeyPath<SigAttachmentDraft, String>, limit: Int) -> Binding<String> {
        Binding(get: { draft.attachments.indices.contains(j) ? draft.attachments[j][keyPath: key] : "" },
                set: { if draft.attachments.indices.contains(j) { draft.attachments[j][keyPath: key] = String($0.prefix(limit)) } })
    }

    private func availabilityLabel(_ kind: String, _ value: String, _ label: String, current: String) -> String {
        guard let a = plan?.availability(kind, value), !a.available, value != current else { return label }
        return "\(label) (fora do plano\(plan?.name.map { " \($0)" } ?? ""))"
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

    private func applyContact(_ option: PickedEntity) async {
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

// MARK: - Campo posicionado

/// Campo no documento: destinatário, documento, tipo, página, posição e tamanho.
struct SigFieldEditor: View {
    @Binding var field: SigFieldDraft
    let recipients: [SigRecipientDraft]
    let docs: [SigComposeDoc]
    let onRemove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: OSpace.md) {
            HStack {
                Text(OdsignCatalog.fieldTypes.first(where: { $0.value == field.type })?.label ?? "Campo")
                    .font(.oSubheadlineMedium)
                    .foregroundStyle(Color.oText)
                Spacer()
                OIconButton(.trashAlt, label: "Remover campo", size: 20, tint: .oText, action: onRemove)
            }
            OSelectField("Destinatário", selection: $field.recipientIndex,
                         options: recipients.enumerated().map { ($0.offset, $0.element.name.isEmpty ? "Destinatário \($0.offset + 1)" : $0.element.name) })
            OSelectField("Documento", selection: $field.documentIndex, options: documentOptions)
            OSelectField("Tipo", selection: Binding(get: { field.type }, set: {
                field.type = $0
                field.width = nil
                field.height = nil
            }), options: OdsignCatalog.fieldTypes.map { ($0.value, $0.label) })
            OFieldFrame(label: "Página") {
                Stepper("Página \(field.page)", value: $field.page, in: 1...9999).font(.oCallout)
            }
            HStack(spacing: OSpace.sm) {
                SigNumberField(label: "X", value: Binding<Double?>(get: { field.x }, set: { field.x = $0 ?? 0 }), placeholder: "72")
                SigNumberField(label: "Y", value: Binding<Double?>(get: { field.y }, set: { field.y = $0 ?? 0 }), placeholder: "740")
            }
            HStack(spacing: OSpace.sm) {
                let defaults = OdsignCatalog.fieldTypes.first(where: { $0.value == field.type })
                SigNumberField(label: "Largura", value: $field.width, placeholder: defaults.map { String(Int($0.width)) } ?? "")
                SigNumberField(label: "Altura", value: $field.height, placeholder: defaults.map { String(Int($0.height)) } ?? "")
            }
            OToggleRow("Obrigatório", isOn: $field.required)
        }
        .oCard(padding: OSpace.md)
    }

    private var documentOptions: [(Int, String)] {
        if docs.isEmpty { return [(0, "Documento 1")] }
        return docs.enumerated().map { ($0.offset, $0.element.name) }
    }
}

/// Número (pontos PDF) num campo do desenho do web.
private struct SigNumberField: View {
    let label: String
    @Binding var value: Double?
    var placeholder = ""

    var body: some View {
        OFieldFrame(label: label) {
            TextField(placeholder, value: $value, format: .number)
                .font(.oCallout)
                .keyboardType(.decimalPad)
                .accessibilityLabel(label)
        }
    }
}

// MARK: - Documentos do Orvya

/// Documentos do Orvya para incluir no envelope (arquivos e documentos padrão, que vão em PDF).
struct SigOrvyaDocumentsSheet: View {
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
            VStack(spacing: 0) {
                OSearchField(text: $query, placeholder: "Descrição ou nome do arquivo", identifier: "compose.documents.search")
                    .padding(OSpace.page)
                content
            }
            .oScreenBackground()
            .navigationTitle("Documentos do Orvya")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { OCloseButton { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(picked.isEmpty ? "Adicionar" : "Adicionar (\(picked.count))") {
                        onPick(rows.filter { picked.contains($0.id) })
                        dismiss()
                    }
                    .font(.inter(16, .semibold))
                    .disabled(picked.isEmpty)
                    .accessibilityIdentifier("compose.documents.add")
                }
            }
            .task(id: query) {
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard !Task.isCancelled else { return }
                await load()
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if let error, rows.isEmpty {
            OErrorState(error: error) { await load() }
        } else if rows.isEmpty && loading {
            OLoadingView()
        } else if rows.isEmpty {
            OEmptyState(icon: .fileAlt, title: "Nenhum documento com arquivo encontrado",
                        message: query.isEmpty ? nil : "Tente outra descrição ou outro nome de arquivo.")
        } else {
            List {
                Section {
                    ForEach(rows) { d in
                        row(d)
                            .listRowInsets(EdgeInsets(top: 0, leading: OSpace.lg, bottom: 0, trailing: OSpace.lg))
                            .listRowSeparatorTint(Color.oBorderSubtle)
                            .listRowBackground(Color.oSurface)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .contentMargins(.horizontal, OSpace.page, for: .scrollContent)
            .scrollContentBackground(.hidden)
            .background(Color.oCanvas)
            .scrollDismissesKeyboard(.immediately)
        }
    }

    private func row(_ d: OdsignOrvyaDocument) -> some View {
        let ok = allowed.contains(d.fileExtension)
        let selected = picked.contains(d.id)
        return Button {
            if selected { picked.remove(d.id) } else { picked.insert(d.id) }
        } label: {
            HStack(spacing: OSpace.md) {
                IconView(selected ? .checkCircle : .circle, size: 20)
                    .foregroundStyle(selected ? Color.oPrimary : Color.oBorder)
                DocLibFileIcon(icon: DocLibFileType.icon(fileName: d.name), size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(d.description).font(.oCalloutMedium).foregroundStyle(Color.oText).lineLimit(2)
                    Text(detail(d, ok: ok)).font(.oFootnote).foregroundStyle(Color.oTextMuted).lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, OSpace.sm)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!ok)
        .opacity(ok ? 1 : 0.5)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func detail(_ d: OdsignOrvyaDocument, ok: Bool) -> String {
        let size = d.sizeBytes.map { " · \(BR.fileSize($0))" } ?? ""
        let note: String
        if ok {
            note = ""
        } else if OdsignCatalog.fileExtensions.contains(d.fileExtension) {
            note = " · formato fora do plano do ODSign"
        } else {
            note = " · formato não aceito pelo ODSign"
        }
        return "\(d.name)\(size)\(note)"
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            rows = try await OdsignService(client: session.client).orvyaDocuments(search: query)
            error = nil
        } catch is CancellationError {
        } catch APIError.cancelled {
        } catch {
            self.error = error
        }
    }
}
