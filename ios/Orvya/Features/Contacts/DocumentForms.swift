import OrvyaKit
import SwiftUI

/// Contexto de criação (processo/atendimento e pessoa já escolhidos pela tela de origem).
struct DocumentsContext: Hashable {
    var link: SuggestOption?
    var person: SuggestOption?

    init(link: SuggestOption? = nil, person: SuggestOption? = nil) {
        self.link = link
        self.person = person
    }

    static func matter(id: String, title: String) -> SuggestOption { SuggestOption(id: id, label: title, kind: "MATTER") }
    static func consultation(id: String, subject: String) -> SuggestOption { SuggestOption(id: id, label: subject, kind: "CONSULTATION") }
}

/// Enviar documento (arquivos), adicionar link ou editar documento (`DocumentFormModal`).
struct DocumentFormSheet: View {
    enum Mode: Equatable {
        case upload
        case link
        case edit(id: String)
    }

    let mode: Mode
    let context: DocumentsContext
    let onSaved: () -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss

    @State private var files: [PickedFile] = []
    @State private var description = ""
    @State private var url = ""
    @State private var link: SuggestOption?
    @State private var person: SuggestOption?
    @State private var responsibleId: String?
    @State private var shareWithClient = false
    @State private var existing: DocumentRecord?
    @State private var loading: Bool
    @State private var loadError: Error?
    @State private var runner = ActionRunner()
    @State private var localErrors: [String: String] = [:]
    @State var baseline = FormBaseline()
    @State var confirmDiscard = false

    /// O que a pessoa preenche no formulário (arquivos escolhidos, textos e vínculos), para perguntar antes de descartar.
    private struct Snapshot: Equatable {
        let files: [UUID]
        let texts: [String]
        let options: [String?]
        let shareWithClient: Bool
    }

    private var snapshot: Snapshot {
        Snapshot(files: files.map(\.id), texts: [description, url], options: [link?.id, person?.id, responsibleId],
                 shareWithClient: shareWithClient)
    }

    private var dirty: Bool { baseline.isDirty(snapshot) }

    init(mode: Mode, context: DocumentsContext = DocumentsContext(), onSaved: @escaping () -> Void) {
        self.mode = mode
        self.context = context
        self.onSaved = onSaved
        _link = State(initialValue: context.link)
        _person = State(initialValue: context.person)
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

    /// Ação principal, fixa embaixo: o verbo e o objeto do título na criação (no plural com vários arquivos) e "Salvar"
    /// na edição.
    private var actionTitle: String {
        switch mode {
        case .upload: files.count > 1 ? "Enviar documentos" : "Enviar documento"
        case .link: "Adicionar link"
        case .edit: "Salvar"
        }
    }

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
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group {
                    SheetCloseButton("Cancelar") { if dirty { confirmDiscard = true } else { dismiss() } }.disabled(runner.isRunning)
                }.orvyaHeaderTint() }
            }
            .task {
                if responsibleId == nil, editId == nil { responsibleId = session.me?.user.id }
                await load()
                // Na edição, só depois de carregar o documento (se falhar, `load` guarda o retrato ao tentar de novo).
                if loadError == nil { baseline.capture(snapshot) }
            }
            .orvyaDiscardGuard(isDirty: dirty, isPresented: $confirmDiscard) { dismiss() }
        }
    }

    private var form: some View {
        Form {
            Group {
                if mode == .upload {
                    Section {
                        PickedFilesList(files: $files)
                        AttachmentPicker(files: $files, label: files.isEmpty ? "Escolher arquivos" : "Adicionar mais arquivos")
                        FieldErrorText(message: err("files"))
                    } header: {
                        Text("Arquivos")
                    } footer: {
                        Text("Até \(MultipartForm.maxFiles) arquivos de até 25 MB cada (29 MB por envio).")
                    }
                } else if editId != nil, !isLinkKind, !isStandardHTML {
                    Section {
                        if let name = existing?.fileName { Label(name, systemImage: "doc") }
                        PickedFilesList(files: $files)
                        if files.isEmpty {
                            AttachmentPicker(files: $files, maxFiles: 1, label: "Substituir arquivo")
                        }
                    } header: {
                        Text("Arquivo")
                    }
                }
                if isLinkKind {
                    Section {
                        TextField("Link", text: $url, prompt: Text("https://"))
                            .keyboardType(.URL)
                            .textContentType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .accessibilityIdentifier("documents.form.url")
                        FieldErrorText(message: err("url"))
                    } header: {
                        Text("Link")
                    }
                }
                Section {
                    TextField(isStandardHTML ? "Título" : "Descrição", text: $description, prompt: Text("Ex.: Contrato de honorários assinado"), axis: .vertical)
                        .lineLimit(1...4)
                        .accessibilityIdentifier("documents.form.description")
                        .onChange(of: description) { _, v in if v.count > DocumentLabels.descriptionMax { description = String(v.prefix(DocumentLabels.descriptionMax)) } }
                    FieldErrorText(message: err("description") ?? err("title"))
                } header: {
                    Text(isStandardHTML ? "Título" : "Descrição")
                } footer: {
                    Text("\(description.count)/\(DocumentLabels.descriptionMax)")
                }
                Section("Vínculos") {
                    EntityPicker(title: "Processo ou atendimento", type: .matterOrConsultation, selection: $link, placeholder: "Nenhum")
                    FieldErrorText(message: err("matterId") ?? err("consultationId"))
                    EntityPicker(title: "Pessoa", type: .contact, selection: $person, placeholder: "Nenhuma")
                    FieldErrorText(message: err("contactId"))
                    ContactsMemberSelect(title: "Responsável", selection: $responsibleId, allowsNone: false)
                    FieldErrorText(message: err("responsibleId"))
                }
                if editId == nil {
                    Section {
                        Toggle("Compartilhar com o cliente", isOn: $shareWithClient)
                    } footer: {
                        Text("Publica o documento no portal do cliente.")
                    }
                }
                if isStandardHTML, let html = existing?.contentHtml, !html.isEmpty {
                    Section {
                        ContactsHTMLText(html: html)
                    } header: {
                        Text("Conteúdo")
                    } footer: {
                        Text("O texto é editado no Orvya para computador. Aqui você altera o título e os vínculos.")
                    }
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .scrollDismissesKeyboard(.interactively)
        .disabled(runner.isRunning)
        // Ação principal fixa embaixo, só com o formulário na tela (não no carregando nem no erro).
        .orvyaBottomAction(actionTitle, isEnabled: !(loading || loadError != nil || session.contactsReadOnly),
                           isLoading: runner.isRunning, identifier: "documents.salvar") {
            Task { await save() }
        }
    }

    private func err(_ path: String) -> String? { localErrors[path] ?? runner.message(for: path) }

    private var links: DocumentLinks {
        DocumentLinks(matterId: link?.kind == "CONSULTATION" ? nil : link?.id,
                      consultationId: link?.kind == "CONSULTATION" ? link?.id : nil,
                      contactId: person?.id,
                      responsibleId: responsibleId,
                      shareWithClient: editId == nil ? shareWithClient : nil)
    }

    private func load() async {
        guard let editId, loading || loadError != nil else { return }
        loading = true
        defer { loading = false }
        do {
            let d = try await service.get(editId)
            existing = d
            description = d.description
            url = d.url ?? ""
            if let m = d.matter {
                link = DocumentsContext.matter(id: m.id, title: m.title)
            } else if let c = d.consultation {
                link = DocumentsContext.consultation(id: c.id, subject: c.subject)
            } else {
                link = nil
            }
            person = d.contact.map { SuggestOption(id: $0.id, label: $0.name) }
            responsibleId = d.responsibleId
            loadError = nil
            baseline.capture(snapshot)
        } catch {
            loadError = error
        }
    }

    private func save() async {
        var e: [String: String] = [:]
        if description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { e["description"] = "Obrigatório" }
        if mode == .upload, files.isEmpty { e["files"] = "Selecione ao menos um arquivo" }
        if isLinkKind, url.trimmingCharacters(in: .whitespaces).isEmpty { e["url"] = "Obrigatório" }
        localErrors = e
        guard e.isEmpty else { toasts.error(APIError.validationMessage); return }
        let svc = service
        let links = self.links
        let text = description.trimmingCharacters(in: .whitespacesAndNewlines)
        let uploads = files.map { DocumentUploadFile(data: $0.data, fileName: $0.name, mimeType: $0.mimeType) }
        let address = url.trimmingCharacters(in: .whitespaces)
        var message = ""
        let ok = await runner.run { _ in
            switch mode {
            case .upload:
                let created = try await svc.upload(files: uploads, description: text, links: links)
                message = created.count > 1 ? "\(created.count) documentos foram adicionados." : "O documento foi adicionado."
            case .link:
                _ = try await svc.createLink(DocumentLinkInput(url: address, description: text, links: links))
                message = "O link foi adicionado."
            case let .edit(id):
                let patch = DocumentUpdate(description: text, links: links, url: isLinkKind ? address : nil)
                if let file = uploads.first {
                    _ = try await svc.replaceFile(id, file: file, patch: patch)
                } else {
                    _ = try await svc.update(id, patch)
                }
                message = isLinkKind ? "O link foi alterado." : "O documento foi alterado."
            }
        }
        if ok {
            toasts.success(message)
            onSaved()
            dismiss()
        } else if let error = runner.error {
            toasts.error(error.fieldMessages.isEmpty ? error.userMessage : APIError.validationMessage)
        }
    }
}

/// Gerar documento a partir de modelo (`GeneratedDocumentForm`): modelo, vínculos, responsável, título e formato;
/// depois as variáveis próprias do modelo Word. Gera, salva e abre o arquivo.
struct DocumentGenerateSheet: View {
    let context: DocumentsContext
    let onGenerated: (DocumentRecord) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss

    @State private var templates: LoadState<[DocumentTemplate]> = .idle
    @State private var pdfAvailable = false
    @State private var templateId = ""
    @State private var link: SuggestOption?
    @State private var person: SuggestOption?
    @State private var responsibleId: String?
    @State private var customTitle: String?
    @State private var previewTitle: String?
    @State private var format: DocumentGenerateInput.Format = .docx
    @State private var askingVariables = false
    @State private var customValues: [String: String] = [:]
    @State private var runner = ActionRunner()
    @State private var previewer = FilePreviewer()
    @State var baseline = FormBaseline()
    @State var confirmDiscard = false

    /// O que a pessoa escolhe e preenche (modelo, vínculos, título, formato e variáveis), para perguntar antes de descartar.
    private struct Snapshot: Equatable {
        let options: [String?]
        let format: DocumentGenerateInput.Format
        let customValues: [String: String]
    }

    private var snapshot: Snapshot {
        Snapshot(options: [templateId, link?.id, person?.id, responsibleId, customTitle], format: format, customValues: customValues)
    }

    private var dirty: Bool { baseline.isDirty(snapshot) }

    init(context: DocumentsContext = DocumentsContext(), onGenerated: @escaping (DocumentRecord) -> Void) {
        self.context = context
        self.onGenerated = onGenerated
        _link = State(initialValue: context.link)
        _person = State(initialValue: context.person)
    }

    private var service: DocumentsService { DocumentsService(client: session.client) }
    private var template: DocumentTemplate? { templates.value?.first { $0.id == templateId } }
    private var effectiveTitle: String { customTitle ?? previewTitle ?? template?.baseTitle ?? "" }
    private var pdfEnabled: Bool { template.map { !$0.isDocx } ?? true || pdfAvailable }

    var body: some View {
        NavigationStack {
            Group {
                switch templates {
                case .idle, .loading: LoadingStateView()
                case let .failed(error): ErrorStateView(error: error) { await loadTemplates() }
                case let .loaded(list):
                    if list.isEmpty {
                        EmptyStateView(title: "Nenhum modelo cadastrado", message: "Cadastre modelos em Documentos › Modelos.", systemImage: "doc.badge.gearshape")
                    } else if askingVariables, let template {
                        variablesForm(template)
                    } else {
                        mainForm(list)
                    }
                }
            }
            .navigationTitle(askingVariables ? "Completar o documento" : "Gerar documento")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group {
                    // Fechar só com o ícone, como nas demais folhas; na etapa das variáveis, a seta volta ao formulário.
                    if askingVariables {
                        Button { askingVariables = false } label: {
                            Image(systemName: "chevron.left")
                                .fontWeight(.semibold)
                        }
                        .accessibilityLabel("Voltar")
                        .disabled(runner.isRunning)
                    } else {
                        SheetCloseButton("Cancelar") { if dirty { confirmDiscard = true } else { dismiss() } }
                            .disabled(runner.isRunning)
                    }
                }.orvyaHeaderTint() }
            }
            .task {
                if responsibleId == nil { responsibleId = session.me?.user.id }
                await loadTemplates()
                baseline.capture(snapshot)
            }
            .task(id: TitleKey(templateId: templateId, link: link?.id, person: person?.id, responsible: responsibleId)) { await refreshTitle() }
            .filePreview(previewer)
            .orvyaDiscardGuard(isDirty: dirty, isPresented: $confirmDiscard) { dismiss() }
        }
    }

    private struct TitleKey: Hashable { let templateId: String; let link: String?; let person: String?; let responsible: String? }

    /// Modelo, responsável e título escolhidos (e o PDF só quando disponível).
    private var canGenerate: Bool {
        !(templateId.isEmpty || responsibleId == nil || effectiveTitle.isEmpty || (format == .pdf && !pdfEnabled) || session.contactsReadOnly)
    }

    private func mainForm(_ list: [DocumentTemplate]) -> some View {
        Form {
            Group {
                Section {
                    Picker("Modelo", selection: $templateId) {
                        Text("Escolha o modelo").tag("")
                        ForEach(list) { t in Text(t.title).tag(t.id) }
                    }
                    .accessibilityIdentifier("documents.gerar.modelo")
                    .onChange(of: templateId) { _, _ in
                        customTitle = nil
                        previewTitle = nil
                        customValues = [:]
                        format = .docx
                    }
                    FieldErrorText(message: runner.message(for: "templateId"))
                }
                Section("Vínculos") {
                    EntityPicker(title: "Processo ou atendimento", type: .matterOrConsultation, selection: $link, placeholder: "Nenhum")
                    EntityPicker(title: "Pessoa", type: .contact, selection: $person, placeholder: "Nenhuma")
                    ContactsMemberSelect(title: "Responsável", selection: $responsibleId, allowsNone: false)
                    FieldErrorText(message: runner.message(for: "responsibleId"))
                }
                Section {
                    TextField("Título", text: Binding(get: { effectiveTitle }, set: { customTitle = String($0.prefix(500)) }), axis: .vertical)
                        .lineLimit(1...3)
                        .accessibilityIdentifier("documents.gerar.titulo")
                    FieldErrorText(message: runner.message(for: "title"))
                    Picker("Formato", selection: $format) {
                        Text("Word (.docx)").tag(DocumentGenerateInput.Format.docx)
                        Text("PDF").tag(DocumentGenerateInput.Format.pdf)
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("Documento")
                } footer: {
                    if !pdfEnabled { Text("PDF indisponível no momento.") }
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .scrollDismissesKeyboard(.interactively)
        .disabled(runner.isRunning)
        // Fixo embaixo nas duas etapas (com variáveis próprias, a próxima pede os valores antes de gerar).
        .orvyaBottomAction("Gerar documento", isEnabled: canGenerate, isLoading: runner.isRunning, identifier: "documents.gerar") {
            Task { await generate(complete: askingVariables) }
        }
    }

    private func variablesForm(_ template: DocumentTemplate) -> some View {
        Form {
            Group {
                Section {
                    ForEach(template.customVariables, id: \.name) { v in
                        TextField(v.label, text: Binding(get: { customValues[v.name] ?? "" }, set: { customValues[v.name] = String($0.prefix(2000)) }), axis: .vertical)
                            .lineLimit(1...4)
                    }
                } footer: {
                    Text("Campos vazios ficam em branco no documento.")
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .scrollDismissesKeyboard(.interactively)
        .disabled(runner.isRunning)
        .orvyaBottomAction("Gerar documento", isEnabled: canGenerate, isLoading: runner.isRunning, identifier: "documents.gerar") {
            Task { await generate(complete: askingVariables) }
        }
    }

    private func input() -> DocumentGenerateInput? {
        guard let responsibleId, !templateId.isEmpty else { return nil }
        return DocumentGenerateInput(templateId: templateId, title: customTitle ?? template?.baseTitle ?? "",
                                     matterId: link?.kind == "CONSULTATION" ? nil : link?.id,
                                     consultationId: link?.kind == "CONSULTATION" ? link?.id : nil,
                                     contactId: person?.id, responsibleId: responsibleId, format: format, customValues: customValues)
    }

    private func loadTemplates() async {
        if templates.value == nil { templates = .loading }
        let svc = service
        do {
            async let list = svc.templates()
            async let caps = svc.capabilities()
            templates = .loaded(try await list)
            pdfAvailable = (try? await caps.pdfAvailable) ?? false
        } catch APIError.cancelled {
        } catch {
            templates = .failed(error)
        }
    }

    /// Título calculado com as variáveis do nome do arquivo do modelo (`/generated-title`), enquanto não for editado.
    private func refreshTitle() async {
        guard customTitle == nil, let template, template.hasTitleVariables, var body = input() else { return }
        body.title = template.baseTitle
        try? await Task.sleep(nanoseconds: 250_000_000)
        guard !Task.isCancelled else { return }
        previewTitle = try? await service.previewTitle(body)
    }

    private func generate(complete: Bool) async {
        guard var body = input() else { return }
        body.title = effectiveTitle
        let svc = service
        if !complete {
            // O modelo pode ter mudado: relê para saber das variáveis próprias.
            do {
                let current = try await svc.templates()
                templates = .loaded(current)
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
        guard ok, let doc = generated else {
            if let error = runner.error { toasts.error(error.fieldMessages.first?.value ?? error.userMessage) }
            return
        }
        onGenerated(doc)
        await previewer.open({ try await svc.file(for: doc) }, toasts: toasts)
        if previewer.previewURL != nil {
            toasts.success("Documento gerado e salvo.")
        } else {
            toasts.info("O documento foi salvo, mas o download não foi concluído. Use Abrir na lista para tentar novamente.")
        }
        askingVariables = false
        // O documento já foi gerado e salvo: fechar agora não perde nada.
        baseline.capture(snapshot, force: true)
    }
}
