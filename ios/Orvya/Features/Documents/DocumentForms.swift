import OrvyaKit
import SwiftUI

/// Vínculos já escolhidos pela tela que abre o formulário (processo, atendimento e pessoa).
struct DocLibContext: Hashable {
    var matter: PickedEntity?
    var consultation: PickedEntity?
    var contact: PickedEntity?

    init(matter: PickedEntity? = nil, consultation: PickedEntity? = nil, contact: PickedEntity? = nil) {
        self.matter = matter
        self.consultation = consultation
        self.contact = contact
    }
}

// MARK: - Enviar, adicionar link e editar

/// Enviar documento (vários arquivos), adicionar link ou editar documento (`DocumentFormModal` do web): descrição,
/// processo ou atendimento, pessoa, responsável e compartilhar com o cliente; na edição, substituir o arquivo.
struct DocLibFormSheet: View {
    enum Mode: Equatable {
        case upload
        case link
        case edit(id: String)
    }

    let mode: Mode
    let context: DocLibContext
    let onSaved: (DocumentRecord?) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss

    @State private var files: [PickedFile] = []
    @State private var text = ""
    @State private var url = ""
    @State private var matter: PickedEntity?
    @State private var consultation: PickedEntity?
    @State private var contact: PickedEntity?
    @State private var responsibleId: String?
    @State private var shareWithClient = false
    @State private var existing: DocumentRecord?
    @State private var loading: Bool
    @State private var loadError: Error?
    @State private var runner = ActionRunner()
    @State private var localErrors: [String: String] = [:]
    @State private var started = false

    init(mode: Mode, context: DocLibContext = DocLibContext(), onSaved: @escaping (DocumentRecord?) -> Void) {
        self.mode = mode
        self.context = context
        self.onSaved = onSaved
        _matter = State(initialValue: context.matter)
        _consultation = State(initialValue: context.consultation)
        _contact = State(initialValue: context.contact)
        if case .edit = mode { _loading = State(initialValue: true) } else { _loading = State(initialValue: false) }
    }

    private var service: DocumentsService { DocumentsService(client: session.client) }
    private var editId: String? { if case let .edit(id) = mode { return id }; return nil }
    private var isLinkKind: Bool { mode == .link || existing?.kind == "LINK" }
    private var isStandardHTML: Bool { existing?.isStandardHTML == true }

    private var title: String {
        switch mode {
        case .upload: "Enviar documento"
        case .link: "Adicionar link"
        case .edit: isLinkKind ? "Editar link" : isStandardHTML ? "Editar documento padrão" : "Editar documento"
        }
    }

    private var confirmTitle: String {
        switch mode {
        case .upload: "Enviar"
        case .link: "Adicionar"
        case .edit: "Salvar"
        }
    }

    private var generalError: String? {
        guard let error = runner.error else { return nil }
        return error.fieldMessages.isEmpty ? error.userMessage : APIError.validationMessage
    }

    var body: some View {
        OFormSheet(title, confirmTitle: confirmTitle, isSaving: runner.isRunning,
                   canConfirm: !loading && loadError == nil && session.me?.isReadOnly != true,
                   error: generalError, onConfirm: { Task { await save() } }) {
            if loading {
                OLoadingView().frame(minHeight: 240)
            } else if let loadError {
                OErrorState(error: loadError) { await load() }.frame(minHeight: 320)
            } else {
                fields
            }
        }
        .task {
            guard !started else { return }
            started = true
            if responsibleId == nil, editId == nil { responsibleId = session.me?.user.id }
            await load()
        }
        .onChange(of: matter) { _, value in if value != nil { consultation = nil } }
        .onChange(of: consultation) { _, value in if value != nil { matter = nil } }
        .onChange(of: text) { _, value in
            if value.count > DocumentLabels.descriptionMax { text = String(value.prefix(DocumentLabels.descriptionMax)) }
        }
    }

    @ViewBuilder
    private var fields: some View {
        fileSection
        if isLinkKind {
            OTextField("Link", text: $url, placeholder: "https://", required: true, error: err("url"), keyboard: .URL,
                       contentType: .URL, autocapitalization: .never, identifier: "documents.form.url", leadingIcon: .link)
        }
        VStack(alignment: .trailing, spacing: 4) {
            OTextArea(isStandardHTML ? "Título" : "Descrição", text: $text, placeholder: "Ex.: Contrato de honorários assinado",
                      minHeight: 72, error: err("description") ?? err("title"), identifier: "documents.form.description")
            Text("\(text.count)/\(DocumentLabels.descriptionMax)").font(.oCaption).foregroundStyle(Color.oTextSubtle)
        }
        OFormSection("Vínculos") {
            OEntityField("Processo", type: .matter, selection: $matter, placeholder: "Nenhum", error: err("matterId"),
                         identifier: "documents.form.matter")
            OEntityField("Atendimento", type: .consultation, selection: $consultation, placeholder: "Nenhum",
                         error: err("consultationId"), identifier: "documents.form.consultation")
            Text("O documento fica ligado a um processo ou a um atendimento.")
                .font(.oFootnote)
                .foregroundStyle(Color.oTextMuted)
            OEntityField("Pessoa", type: .contact, selection: $contact, placeholder: "Nenhuma", error: err("contactId"),
                         identifier: "documents.form.contact")
            OMemberField("Responsável", selection: $responsibleId, allowsNone: false, required: true, error: err("responsibleId"))
        }
        OToggleRow("Compartilhar com o cliente", subtitle: "Publica o documento no portal do cliente.", isOn: $shareWithClient,
                   identifier: "documents.form.share")
        if isStandardHTML, let html = existing?.contentHtml, !html.isEmpty {
            OSectionCard("Conteúdo", icon: .fileEdit) {
                Text(DocLibHTML.plainText(html))
                    .font(.oSubheadline)
                    .foregroundStyle(Color.oText)
                    .lineLimit(12)
                Text("O texto do documento padrão é editado no Orvya para computador. Aqui você altera o título e os vínculos.")
                    .font(.oFootnote)
                    .foregroundStyle(Color.oTextMuted)
            }
        }
    }

    @ViewBuilder
    private var fileSection: some View {
        if mode == .upload {
            OFormSection("Arquivos") {
                PickedFilesList(files: $files)
                AttachmentPicker(files: $files, label: files.isEmpty ? "Escolher arquivos" : "Adicionar mais arquivos")
                if let error = err("files") {
                    Text(error).font(.oFootnote).foregroundStyle(Color.oDanger)
                } else {
                    Text("Até \(MultipartForm.maxFiles) arquivos de até 25 MB cada (29 MB por envio). Escolha em Arquivos, Fotos ou digitalize com a câmera.")
                        .font(.oFootnote)
                        .foregroundStyle(Color.oTextMuted)
                }
            }
        } else if editId != nil, !isLinkKind, !isStandardHTML {
            OFormSection("Arquivo") {
                if files.isEmpty, let name = existing?.fileName {
                    HStack(spacing: OSpace.md) {
                        DocLibFileIcon(icon: DocLibFileType.icon(fileName: name), size: 32)
                        Text(name).font(.oCallout).foregroundStyle(Color.oText).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 0)
                    }
                }
                PickedFilesList(files: $files)
                if files.isEmpty {
                    AttachmentPicker(files: $files, maxFiles: 1, label: "Substituir arquivo")
                }
            }
        }
    }

    private func err(_ path: String) -> String? { localErrors[path] ?? runner.message(for: path) }

    private var links: DocumentLinks {
        DocumentLinks(matterId: matter?.id, consultationId: matter == nil ? consultation?.id : nil, contactId: contact?.id,
                      responsibleId: responsibleId, shareWithClient: shareWithClient)
    }

    private func load() async {
        guard let editId else { return }
        loading = true
        defer { loading = false }
        do {
            let d = try await service.get(editId)
            existing = d
            text = d.description
            url = d.url ?? ""
            matter = d.matter.map { PickedEntity(id: $0.id, label: $0.title) }
            consultation = d.consultation.map { PickedEntity(id: $0.id, label: $0.subject) }
            contact = d.contact.map { PickedEntity(id: $0.id, label: $0.name) }
            responsibleId = d.responsibleId
            shareWithClient = d.shareWithClient
            loadError = nil
        } catch {
            loadError = error
        }
    }

    private func save() async {
        var e: [String: String] = [:]
        let description = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if description.isEmpty { e["description"] = "Obrigatório" }
        if mode == .upload, files.isEmpty { e["files"] = "Selecione ao menos um arquivo" }
        if isLinkKind, url.trimmingCharacters(in: .whitespaces).isEmpty { e["url"] = "Obrigatório" }
        if responsibleId == nil { e["responsibleId"] = "Obrigatório" }
        localErrors = e
        guard e.isEmpty else {
            toasts.error(APIError.validationMessage)
            return
        }
        let svc = service
        let links = self.links
        let uploads = files.map { DocumentUploadFile(data: $0.data, fileName: $0.name, mimeType: $0.mimeType) }
        let address = url.trimmingCharacters(in: .whitespaces)
        let mode = self.mode
        let linkKind = isLinkKind
        var saved: DocumentRecord?
        var message = ""
        let ok = await runner.run { _ in
            switch mode {
            case .upload:
                let created = try await svc.upload(files: uploads, description: description, links: links)
                saved = created.count == 1 ? created.first : nil
                message = created.count > 1 ? "\(created.count) documentos foram adicionados." : "O documento foi adicionado."
            case .link:
                saved = try await svc.createLink(DocumentLinkInput(url: address, description: description, links: links))
                message = "O link foi adicionado."
            case let .edit(id):
                let patch = DocumentUpdate(description: description, links: links, url: linkKind ? address : nil)
                if let file = uploads.first {
                    saved = try await svc.replaceFile(id, file: file, patch: patch)
                } else {
                    saved = try await svc.update(id, patch)
                }
                message = linkKind ? "O link foi alterado." : "O documento foi alterado."
            }
        }
        guard ok else { return }
        toasts.success(message)
        ChangeFeed.shared.bump(.documents)
        onSaved(saved)
        dismiss()
    }
}

// MARK: - Gerar a partir de modelo

/// Gerar documento a partir de modelo (`GeneratedDocumentForm`): modelo, vínculos, responsável, título e formato;
/// depois as variáveis próprias do modelo Word. O documento gerado fica salvo e abre em seguida.
struct DocLibGenerateSheet: View {
    let context: DocLibContext
    let onGenerated: (DocumentRecord) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss

    @State private var templates: [DocumentTemplate]?
    @State private var loadError: Error?
    @State private var pdfAvailable = false
    @State private var templateId = ""
    @State private var matter: PickedEntity?
    @State private var consultation: PickedEntity?
    @State private var contact: PickedEntity?
    @State private var responsibleId: String?
    @State private var customTitle: String?
    @State private var previewTitle: String?
    @State private var format: DocumentGenerateInput.Format = .docx
    @State private var askingVariables = false
    @State private var customValues: [String: String] = [:]
    @State private var runner = ActionRunner()

    init(context: DocLibContext = DocLibContext(), templateId: String = "", onGenerated: @escaping (DocumentRecord) -> Void) {
        self.context = context
        self.onGenerated = onGenerated
        _templateId = State(initialValue: templateId)
        _matter = State(initialValue: context.matter)
        _consultation = State(initialValue: context.consultation)
        _contact = State(initialValue: context.contact)
    }

    private var service: DocumentsService { DocumentsService(client: session.client) }
    private var template: DocumentTemplate? { templates?.first { $0.id == templateId } }
    private var effectiveTitle: String { customTitle ?? previewTitle ?? template?.baseTitle ?? "" }
    private var pdfEnabled: Bool { template.map { !$0.isDocx } ?? true || pdfAvailable }

    private var canGenerate: Bool {
        !(templateId.isEmpty || responsibleId == nil || effectiveTitle.trimmingCharacters(in: .whitespaces).isEmpty
            || (format == .pdf && !pdfEnabled) || session.me?.isReadOnly == true)
    }

    private var generalError: String? {
        guard let error = runner.error else { return nil }
        return error.fieldMessages.first?.value ?? error.userMessage
    }

    private struct TitleKey: Hashable {
        let templateId: String
        let matter: String?
        let consultation: String?
        let contact: String?
        let responsible: String?
    }

    var body: some View {
        OFormSheet(askingVariables ? "Completar o documento" : "Gerar documento", confirmTitle: "Gerar",
                   isSaving: runner.isRunning, canConfirm: canGenerate, error: generalError,
                   onConfirm: { Task { await generate(complete: askingVariables) } }) {
            if let loadError, templates == nil {
                OErrorState(error: loadError) { await loadTemplates() }.frame(minHeight: 320)
            } else if let templates {
                if templates.isEmpty {
                    OEmptyState(icon: .th, title: "Nenhum modelo cadastrado",
                                message: "Cadastre modelos em Documentos › Modelos para gerar documentos.")
                        .frame(minHeight: 320)
                } else if askingVariables, let template {
                    variablesForm(template)
                } else {
                    mainForm(templates)
                }
            } else {
                OLoadingView().frame(minHeight: 240)
            }
        }
        .task {
            if responsibleId == nil { responsibleId = session.me?.user.id }
            if templates == nil { await loadTemplates() }
        }
        .task(id: TitleKey(templateId: templateId, matter: matter?.id, consultation: consultation?.id, contact: contact?.id,
                           responsible: responsibleId)) {
            await refreshTitle()
        }
        .onChange(of: matter) { _, value in if value != nil { consultation = nil } }
        .onChange(of: consultation) { _, value in if value != nil { matter = nil } }
        .onChange(of: templateId) { _, _ in
            customTitle = nil
            previewTitle = nil
            customValues = [:]
            format = .docx
        }
    }

    @ViewBuilder
    private func mainForm(_ list: [DocumentTemplate]) -> some View {
        OSelectField("Modelo", selection: $templateId, options: [("", "Escolha o modelo")] + list.map { ($0.id, $0.title) },
                     required: true, error: runner.message(for: "templateId"))
            .accessibilityIdentifier("documents.generate.template")
        OFormSection("Vínculos") {
            OEntityField("Processo", type: .matter, selection: $matter, placeholder: "Nenhum")
            OEntityField("Atendimento", type: .consultation, selection: $consultation, placeholder: "Nenhum")
            OEntityField("Pessoa", type: .contact, selection: $contact, placeholder: "Nenhuma")
            OMemberField("Responsável", selection: $responsibleId, allowsNone: false, required: true,
                         error: runner.message(for: "responsibleId"))
        }
        OFormSection("Documento") {
            OTextField("Título", text: Binding(get: { effectiveTitle }, set: { customTitle = String($0.prefix(500)) }),
                       required: true, error: runner.message(for: "title"), identifier: "documents.generate.title")
            VStack(alignment: .leading, spacing: 6) {
                Text("Formato").font(.oSubheadlineMedium).foregroundStyle(Color.oText)
                Picker("Formato", selection: $format) {
                    Text("Word (.docx)").tag(DocumentGenerateInput.Format.docx)
                    Text("PDF").tag(DocumentGenerateInput.Format.pdf)
                }
                .pickerStyle(.segmented)
                if !pdfEnabled {
                    Text("PDF indisponível no momento.").font(.oFootnote).foregroundStyle(Color.oTextMuted)
                }
            }
        }
    }

    @ViewBuilder
    private func variablesForm(_ template: DocumentTemplate) -> some View {
        OBanner("Preencha as informações próprias do modelo \(template.title). Campos vazios ficam em branco no documento.",
                tone: .primary)
        ForEach(template.customVariables, id: \.name) { v in
            OTextArea(v.label.isEmpty ? v.name : v.label,
                      text: Binding(get: { customValues[v.name] ?? "" }, set: { customValues[v.name] = String($0.prefix(2000)) }),
                      minHeight: 44)
        }
        OButton("Alterar modelo e vínculos", icon: .angleLeft, variant: .ghost) { askingVariables = false }
            .disabled(runner.isRunning)
    }

    private func input() -> DocumentGenerateInput? {
        guard let responsibleId, !templateId.isEmpty else { return nil }
        return DocumentGenerateInput(templateId: templateId, title: effectiveTitle, matterId: matter?.id,
                                     consultationId: matter == nil ? consultation?.id : nil, contactId: contact?.id,
                                     responsibleId: responsibleId, format: format, customValues: customValues)
    }

    private func loadTemplates() async {
        let svc = service
        do {
            let list = try await svc.templates()
            templates = list
            loadError = nil
            pdfAvailable = (try? await svc.capabilities().pdfAvailable) ?? false
        } catch APIError.cancelled {
        } catch {
            loadError = error
        }
    }

    /// Título calculado com as variáveis do nome do arquivo do modelo, enquanto a pessoa não o edita.
    private func refreshTitle() async {
        guard customTitle == nil, let template, template.hasTitleVariables, var body = input() else { return }
        body.title = template.baseTitle
        try? await Task.sleep(nanoseconds: 250_000_000)
        guard !Task.isCancelled else { return }
        let request = body
        previewTitle = try? await service.previewTitle(request)
    }

    private func generate(complete: Bool) async {
        guard var body = input() else { return }
        body.title = effectiveTitle.trimmingCharacters(in: .whitespaces)
        let svc = service
        if !complete {
            // O modelo pode ter mudado: relê para saber das variáveis próprias.
            do {
                let current = try await svc.templates()
                templates = current
                guard let chosen = current.first(where: { $0.id == templateId }) else {
                    templateId = ""
                    toasts.error("Este modelo foi excluído. Escolha outro modelo.")
                    return
                }
                if !chosen.customVariables.isEmpty {
                    askingVariables = true
                    return
                }
            } catch {
                toasts.error(error)
                return
            }
        }
        var generated: DocumentRecord?
        let request = body
        let ok = await runner.run { _ in generated = try await svc.generate(request) }
        guard ok, let doc = generated else { return }
        toasts.success("Documento gerado e salvo.")
        ChangeFeed.shared.bump(.documents)
        dismiss()
        onGenerated(doc)
    }
}

// MARK: - Filtros

/// Painel dos filtros: período (criados/atualizados entre), responsável, cliente, processo ou atendimento e origem.
struct DocLibFiltersSheet: View {
    let model: DocLibListModel
    let members: [MemberLookup]
    @Environment(\.dismiss) private var dismiss

    @State private var draft = DocumentFilters()
    @State private var contact: PickedEntity?
    @State private var matter: PickedEntity?
    @State private var consultation: PickedEntity?
    @State private var loaded = false

    private var invalidRange: Bool {
        if let f = draft.from, let t = draft.to { return f > t }
        return false
    }

    var body: some View {
        OFormSheet("Filtros dos documentos", confirmTitle: "Aplicar", canConfirm: !invalidRange, onConfirm: apply) {
            OFormSection("Período") {
                OSelectField("Tipo de período", selection: $draft.period,
                             options: [(DocumentFilters.Period.created, "Criados entre"), (DocumentFilters.Period.updated, "Atualizados entre")])
                OOptionalDateField("De", date: dateBinding(\.from))
                OOptionalDateField("Até", date: dateBinding(\.to))
                if invalidRange {
                    Text("A data inicial precisa ser anterior à final.").font(.oFootnote).foregroundStyle(Color.oDanger)
                }
            }
            OFormSection("Pessoas e vínculos") {
                OSelectField("Responsável", selection: $draft.responsibleId,
                             options: [("", "Todos os responsáveis")] + members.map { ($0.userId, $0.name) })
                OEntityField("Cliente", type: .contact, selection: $contact, placeholder: "Todos os clientes")
                OEntityField("Processo", type: .matter, selection: $matter, placeholder: "Todos os processos")
                OEntityField("Atendimento", type: .consultation, selection: $consultation, placeholder: "Todos os atendimentos")
            }
            OSelectField("Origem", selection: $draft.kind, options: [("", "Todas as origens")] + DocumentLabels.kinds)
            OButton("Limpar filtros", icon: .funnelX, variant: .secondary, fullWidth: true) {
                let keep = draft
                draft = DocumentFilters()
                draft.q = keep.q
                draft.sort = keep.sort
                draft.kind = ""
                contact = nil
                matter = nil
                consultation = nil
            }
            .accessibilityIdentifier("documents.filters.clear")
        }
        .onChange(of: matter) { _, value in if value != nil { consultation = nil } }
        .onChange(of: consultation) { _, value in if value != nil { matter = nil } }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            draft = model.filters
            contact = model.contactFilter
            matter = model.matterFilter
            consultation = model.consultationFilter
        }
    }

    private func dateBinding(_ key: WritableKeyPath<DocumentFilters, LocalDate?>) -> Binding<Date?> {
        Binding(get: { draft[keyPath: key]?.localDate }, set: { draft[keyPath: key] = $0.map { LocalDate($0) } })
    }

    private func apply() {
        var next = draft
        next.q = model.filters.q
        next.sort = model.filters.sort
        next.contactId = contact?.id
        next.matterId = matter?.id
        next.consultationId = matter == nil ? consultation?.id : nil
        model.contactFilter = contact
        model.matterFilter = matter
        model.consultationFilter = matter == nil ? consultation : nil
        model.filters = next
        dismiss()
    }
}

// MARK: - Responsável em lote

/// "Alterar responsável" dos documentos selecionados.
struct DocLibResponsibleSheet: View {
    let count: Int
    let onApply: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var responsibleId: String?

    var body: some View {
        OFormSheet("Alterar responsável", confirmTitle: "Aplicar", canConfirm: responsibleId != nil, onConfirm: {
            if let responsibleId { onApply(responsibleId) }
            dismiss()
        }) {
            Text("\(DocLibText.selected(count)).").font(.oSubheadline).foregroundStyle(Color.oTextMuted)
            OMemberField("Novo responsável", selection: $responsibleId, allowsNone: false, required: true)
        }
        .presentationDetents([.medium, .large])
    }
}
