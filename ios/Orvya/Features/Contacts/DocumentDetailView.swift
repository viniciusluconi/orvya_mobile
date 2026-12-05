import OrvyaKit
import SwiftUI
import UniformTypeIdentifiers

/// Detalhe do documento: abrir/visualizar (Quick Look com compartilhar e salvar), link externo, PDF/DOCX do documento
/// padrão, vínculos, compartilhar com o cliente, editar e excluir.
struct DocumentDetailView: View {
    let id: String

    init(id: String) { self.id = id }

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss

    @State private var state: LoadState<DocumentRecord> = .idle
    @State private var members: [MemberLookup] = []
    @State private var showEdit = false
    @State private var confirmDelete = false
    @State private var previewer = FilePreviewer()

    private var service: DocumentsService { DocumentsService(client: session.client) }
    private var readOnly: Bool { session.contactsReadOnly }
    private var timeZone: TimeZone { session.me?.timeZone ?? .saoPaulo }

    var body: some View {
        Group {
            switch state {
            case .idle, .loading: LoadingStateView()
            case let .failed(error): ErrorStateView(error: error) { await load() }
            case let .loaded(d): content(d)
            }
        }
        .navigationTitle("Documento")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let d = state.value, !readOnly, d.canEdit {
                ToolbarItem(placement: .topBarTrailing) { Group {
                    Menu {
                        Button { showEdit = true } label: { Label("Editar", systemImage: OrvyaIcon.edit) }
                            .accessibilityIdentifier("documents.detail.editar")
                        Button { Task { await setShared(d, !d.shareWithClient) } } label: {
                            Label(d.shareWithClient ? "Ocultar do cliente" : "Compartilhar com o cliente", systemImage: d.shareWithClient ? "eye.slash" : "person.crop.circle.badge.checkmark")
                        }
                        Divider()
                        Button(role: .destructive) { confirmDelete = true } label: { DestructiveLabel("Excluir", systemImage: OrvyaIcon.delete) }
                            .accessibilityIdentifier("documents.detail.excluir")
                    } label: {
                        Label("Mais ações", systemImage: "ellipsis")
                    }
                    .accessibilityIdentifier("documents.detail.mais")
                }.orvyaHeaderTint() }
            }
        }
        .task { await load() }
        .task { if members.isEmpty { members = (try? await LookupService(client: session.client).members()) ?? [] } }
        .sheet(isPresented: $showEdit) {
            DocumentFormSheet(mode: .edit(id: id)) { Task { await load() } }
        }
        .confirmDelete("Deseja excluir este documento?", message: state.value?.description, isPresented: $confirmDelete) {
            Task { await delete() }
        }
        .filePreview(previewer)
    }

    private func content(_ d: DocumentRecord) -> some View {
        List {
            Group {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(d.description).font(.orvya(.title3, weight: .semibold)).textSelection(.enabled)
                        HStack(spacing: 6) {
                            StatusBadge(text: d.kindLabel, tone: .info)
                            if d.shareWithClient { StatusBadge(text: "Compartilhado com o cliente", tone: .success) }
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("documents.detail.header")
                }
                Section {
                    // Sem o "Compartilhar link": os botões de encaminhar e enviar saíram do app (decisão do dono do produto).
                    if d.isLink {
                        Button { if let url = d.linkURL { openURL(url) } } label: { Label("Abrir link", systemImage: "safari") }
                            .accessibilityIdentifier("documents.detail.abrir")
                    } else {
                        Button { Task { await DocumentsOpener.open(d, service: service, previewer: previewer, toasts: toasts, openURL: openURL) } } label: {
                            Label(d.isStandardHTML ? "Visualizar PDF" : "Abrir", systemImage: "eye")
                        }
                        .accessibilityIdentifier("documents.detail.abrir")
                        if d.isStandardHTML {
                            Button { export(d, "docx") } label: { Label("Baixar DOCX", systemImage: "arrow.down.doc") }
                        }
                    }
                } footer: {
                    if !d.isLink { Text("No visualizador, você pode compartilhar, salvar em Arquivos ou imprimir.") }
                }
                Section("Informações") {
                    if d.isLink {
                        InfoRow(label: "Link", value: d.url)
                    } else if let name = d.fileName {
                        InfoRow(label: "Arquivo", value: name)
                        if let size = d.sizeBytes { InfoRow(label: "Tamanho", value: BR.fileSize(size)) }
                    }
                    if let t = d.template { InfoRow(label: "Modelo", value: t.title) }
                    InfoRow(label: "Responsável", value: members.first { $0.userId == d.responsibleId }?.name)
                    InfoRow(label: "Criado em", value: d.createdAt.map { BR.dateTime($0, timeZone: timeZone) })
                    InfoRow(label: "Última edição", value: d.updatedAt.map { BR.dateTime($0, timeZone: timeZone) })
                }
                if d.matter != nil || d.consultation != nil || d.contact != nil {
                    Section("Vínculos") {
                        if let m = d.matter {
                            RouteLink(AppRoute.matter(id: m.id)) { LabeledContent("Processo", value: m.title) }
                        }
                        if let c = d.consultation {
                            RouteLink(AppRoute.consultation(id: c.id)) { LabeledContent("Atendimento", value: c.subject) }
                        }
                        if let p = d.contact {
                            RouteLink(AppRoute.contact(id: p.id)) { LabeledContent("Pessoa", value: p.name) }
                        }
                    }
                }
                if d.isStandardHTML, let html = d.contentHtml, !html.isEmpty {
                    Section("Conteúdo") {
                        ContactsHTMLText(html: html)
                    }
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .listStyle(.insetGrouped)
        .refreshable { await load() }
        .accessibilityIdentifier("documents.detail")
    }

    private func export(_ d: DocumentRecord, _ format: String) {
        let svc = service
        Task { await previewer.open({ try await svc.export(d.id, format: format, fallbackName: d.description) }, toasts: toasts) }
    }

    private func load() async {
        if state.value == nil { state = .loading }
        do {
            state = .loaded(try await service.get(id))
        } catch APIError.cancelled {
        } catch {
            if state.value == nil || (error as? APIError)?.isNotFound == true { state = .failed(error) } else { toasts.error(error) }
        }
    }

    private func setShared(_ d: DocumentRecord, _ shared: Bool) async {
        do {
            state = .loaded(try await service.update(d.id, DocumentUpdate(shareWithClient: shared)))
            toasts.success(shared ? "Documento compartilhado com o cliente." : "Documento ocultado do cliente.")
        } catch {
            toasts.error(error)
        }
    }

    private func delete() async {
        do {
            try await service.delete(id)
            toasts.success("O documento foi excluído.")
            dismiss()
        } catch {
            toasts.error(error)
        }
    }
}

// MARK: - Modelos de documento

/// Modelos de documento (`/app/documents/templates`): lista para todos; gestão (Word, renomear, ordem, duplicar,
/// baixar, excluir) só para administradores.
struct DocumentTemplatesView: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts

    @State private var state: LoadState<[DocumentTemplate]> = .idle
    @State private var editMode: EditMode = .inactive
    @State private var docxEditing: DocumentsTemplateRequest?
    @State private var htmlEditing: DocumentsTemplateRequest?
    @State private var deleting: DocumentTemplate?
    @State private var previewer = FilePreviewer()

    private var service: DocumentsService { DocumentsService(client: session.client) }
    private var isAdmin: Bool { session.contactsIsAdmin && !session.contactsReadOnly }

    var body: some View {
        Group {
            switch state {
            case .idle, .loading: LoadingStateView()
            case let .failed(error): ErrorStateView(error: error) { await load() }
            case let .loaded(list):
                if list.isEmpty {
                    EmptyStateView(title: "Nenhum modelo cadastrado", message: "Crie modelos com variáveis para gerar documentos.", systemImage: "doc.badge.gearshape")
                } else {
                    templatesList(list)
                }
            }
        }
        .navigationTitle("Modelos")
        .navigationBarTitleDisplayMode(.inline)
        .environment(\.editMode, $editMode)
        .toolbar {
            if isAdmin {
                ToolbarItemGroup(placement: .topBarTrailing) { Group {
                    if (state.value?.count ?? 0) > 1 {
                        Button(editMode.isEditing ? "OK" : "Ordenar") { editMode = editMode.isEditing ? .inactive : .active }
                    }
                    Menu {
                        Button { docxEditing = DocumentsTemplateRequest(template: nil) } label: { Label("Modelo Word (.docx)", systemImage: "doc.badge.plus") }
                        Button { htmlEditing = DocumentsTemplateRequest(template: nil) } label: { Label("Modelo de texto", systemImage: "text.badge.plus") }
                    } label: {
                        Label("Adicionar modelo", systemImage: "plus")
                    }
                    .accessibilityIdentifier("templates.novo")
                }.orvyaHeaderTint() }
            }
        }
        .task { await load() }
        .sheet(item: $docxEditing) { r in DocxTemplateSheet(template: r.template) { Task { await load() } } }
        .sheet(item: $htmlEditing) { r in HTMLTemplateSheet(template: r.template) { Task { await load() } } }
        .confirmDelete("Excluir o modelo \"\(deleting?.title ?? "")\"?", message: "Documentos já gerados não serão afetados.",
                       isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            if let t = deleting { Task { await remove(t) } }
        }
        .filePreview(previewer)
    }

    private func templatesList(_ list: [DocumentTemplate]) -> some View {
        List {
            Group {
                ForEach(list) { t in
                    Button {
                        guard isAdmin else { download(t); return }
                        if t.isDocx { docxEditing = DocumentsTemplateRequest(template: t) } else { htmlEditing = DocumentsTemplateRequest(template: t) }
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(t.title).font(.orvya(.body, weight: .semibold)).foregroundStyle(Color.orvyaInk).lineLimit(2)
                                StatusBadge(text: t.isDocx ? "Word" : "Texto", tone: .neutral)
                            }
                            Text([t.authorName, t.updatedAt.map { BR.date($0, timeZone: session.me?.timeZone ?? .saoPaulo) }].compactMap { $0 }.joined(separator: " · "))
                                .font(.orvya(.caption)).foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityIdentifier("templates.row.\(t.id)")
                    .swipeActions {
                        if isAdmin {
                            Button(role: .destructive) { deleting = t } label: { Label("Excluir", systemImage: OrvyaIcon.delete) }
                            Button { Task { await duplicate(t) } } label: { Label("Duplicar", systemImage: OrvyaIcon.duplicate) }
                                .tint(Color.brandPrimary)
                        }
                    }
                    .contextMenu {
                        Button { download(t) } label: { Label("Baixar modelo", systemImage: "square.and.arrow.down") }
                        if isAdmin {
                            Button { if t.isDocx { docxEditing = DocumentsTemplateRequest(template: t) } else { htmlEditing = DocumentsTemplateRequest(template: t) } } label: {
                                Label("Editar", systemImage: OrvyaIcon.edit)
                            }
                            Button { Task { await duplicate(t) } } label: { Label("Duplicar", systemImage: OrvyaIcon.duplicate) }
                            Button { Task { await move(t, by: -1) } } label: { Label("Mover para cima", systemImage: "arrow.up") }
                            Button { Task { await move(t, by: 1) } } label: { Label("Mover para baixo", systemImage: "arrow.down") }
                            Button(role: .destructive) { deleting = t } label: { DestructiveLabel("Excluir", systemImage: OrvyaIcon.delete) }
                        }
                    }
                }
                .onMove(perform: moveAction())
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .refreshable { await load() }
        .accessibilityIdentifier("templates.lista")
    }

    private func moveAction() -> ((IndexSet, Int) -> Void)? {
        guard isAdmin else { return nil }
        return { from, to in Task { await reorder(from: from, to: to) } }
    }

    private func load() async {
        if state.value == nil { state = .loading }
        do {
            state = .loaded(try await service.templates())
        } catch APIError.cancelled {
        } catch {
            if state.value == nil { state = .failed(error) } else { toasts.error(error) }
        }
    }

    private func download(_ t: DocumentTemplate) {
        let svc = service
        Task { await previewer.open({ try await svc.downloadTemplate(t.id, fallbackName: "\(t.title).docx") }, toasts: toasts) }
    }

    private func duplicate(_ t: DocumentTemplate) async {
        do {
            _ = try await service.duplicateTemplate(t.id)
            toasts.success("Modelo duplicado.")
            await load()
        } catch {
            toasts.error(error)
        }
    }

    private func remove(_ t: DocumentTemplate) async {
        deleting = nil
        do {
            try await service.deleteTemplate(t.id)
            toasts.success("O modelo foi excluído.")
            await load()
        } catch {
            toasts.error(error)
        }
    }

    private func move(_ t: DocumentTemplate, by delta: Int) async {
        guard var ids = state.value?.map(\.id), let i = ids.firstIndex(of: t.id) else { return }
        let j = i + delta
        guard j >= 0, j < ids.count else { return }
        ids.swapAt(i, j)
        await save(order: ids)
    }

    private func reorder(from: IndexSet, to: Int) async {
        guard var ids = state.value?.map(\.id) else { return }
        ids.move(fromOffsets: from, toOffset: to)
        await save(order: ids)
    }

    private func save(order ids: [String]) async {
        if let list = state.value {
            let byId = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            state = .loaded(ids.compactMap { byId[$0] })
        }
        do {
            try await service.reorderTemplates(ids)
        } catch {
            toasts.error(error)
        }
        await load()
    }
}

struct DocumentsTemplateRequest: Identifiable {
    let id = UUID()
    let template: DocumentTemplate?
}

/// Modelo Word (`DocxTemplateEditor`): título, nome do arquivo gerado (com `${variáveis}`), arquivo .docx conferido no
/// servidor e o título de cada variável própria; lista das variáveis disponíveis para copiar.
private struct DocxTemplateSheet: View {
    let template: DocumentTemplate?
    let onSaved: () -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var fileName = ""
    @State private var file: DocumentUploadFile?
    @State private var variables: [DocumentTemplate.CustomVariable] = []
    @State private var fileError: String?
    @State private var inspecting = false
    @State private var showImporter = false
    @State private var groups: [DocumentDocxVariableGroup] = []
    @State private var runner = ActionRunner()
    @State private var previewer = FilePreviewer()
    @State private var didInit = false
    @State var baseline = FormBaseline()
    @State var confirmDiscard = false

    /// O que a pessoa preenche no modelo (o arquivo novo pelo nome), para perguntar antes de descartar.
    private struct Snapshot: Equatable {
        let title: String
        let fileName: String
        let newFile: String?
        let variables: [DocumentTemplate.CustomVariable]
    }

    private var snapshot: Snapshot { Snapshot(title: title, fileName: fileName, newFile: file?.fileName, variables: variables) }

    private var dirty: Bool { baseline.isDirty(snapshot) }

    private var service: DocumentsService { DocumentsService(client: session.client) }
    private static let docxType = UTType(filenameExtension: "docx") ?? .data

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        TextField("Título do modelo", text: $title)
                            .onChange(of: title) { _, v in if v.count > 200 { title = String(v.prefix(200)) } }
                        FieldErrorText(message: runner.message(for: "title"))
                        TextField("Nome do arquivo gerado", text: $fileName, prompt: Text("Ex.: Procuração - ${Nome_pessoa}"))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        FieldErrorText(message: runner.message(for: "fileName"))
                    }
                    Section {
                        if let file {
                            Label(file.fileName, systemImage: "doc")
                        } else if let source = template?.sourceName {
                            Button { downloadCurrent() } label: { Label("Baixar \(source)", systemImage: "square.and.arrow.down") }
                        }
                        // Campo cinza de adicionar, como o "Escolher arquivos" dos documentos.
                        Button { showImporter = true } label: {
                            Label(file == nil && template == nil ? "Escolher arquivo Word" : "Trocar arquivo Word", systemImage: "folder")
                        }
                        .orvyaAddField()
                        .disabled(inspecting || runner.isRunning)
                        if inspecting { ProgressView("Conferindo o arquivo…") }
                        FieldErrorText(message: fileError ?? runner.message(for: "file"))
                    } header: {
                        Text("Arquivo Word (.docx)")
                    } footer: {
                        Text("Até 10 MB. Para um campo próprio, escreva no Word, por exemplo, ${Valor_acordado}.")
                    }
                    if !variables.isEmpty {
                        Section {
                            ForEach(variables.indices, id: \.self) { i in
                                TextField("${\(variables[i].name)}", text: Binding(get: { i < variables.count ? variables[i].label : "" },
                                                                                 set: { v in if i < variables.count { variables[i].label = String(v.prefix(80)) } }))
                                FieldErrorText(message: runner.message(for: "customVariables.\(i).label"))
                            }
                        } header: {
                            Text("Variáveis próprias")
                        } footer: {
                            Text("Dê um título a cada variável.")
                        }
                    }
                    ForEach(groups) { g in
                        Section(g.title) {
                            ForEach(g.variables, id: \.name) { v in
                                Button {
                                    UIPasteboard.general.string = v.token
                                    toasts.info("Variável copiada.")
                                } label: {
                                    LabeledContent(v.label) { Text(v.token).font(.orvya(.caption).monospaced()).foregroundStyle(.secondary) }
                                }
                                .foregroundStyle(Color.orvyaInk)
                                .accessibilityHint("Copiar")
                            }
                        }
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .scrollDismissesKeyboard(.interactively)
            .disabled(runner.isRunning)
            .navigationTitle(template == nil ? "Adicionar modelo" : "Editar modelo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group {
                    SheetCloseButton("Cancelar") { if dirty { confirmDiscard = true } else { dismiss() } }.disabled(runner.isRunning)
                }.orvyaHeaderTint() }
            }
            // Fixo embaixo, sempre à mão (sobe com o teclado).
            .orvyaBottomAction(template == nil ? "Adicionar modelo" : "Salvar",
                               isEnabled: !(inspecting || fileError != nil || title.trimmingCharacters(in: .whitespaces).isEmpty
                                   || fileName.trimmingCharacters(in: .whitespaces).isEmpty),
                               isLoading: runner.isRunning, identifier: "templates.salvar") {
                Task { await save() }
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [Self.docxType]) { result in
                switch result {
                case let .success(url):
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    guard let data = try? Data(contentsOf: url) else { fileError = "Não foi possível ler o arquivo."; return }
                    Task { await choose(DocumentUploadFile(data: data, fileName: url.lastPathComponent)) }
                case let .failure(error):
                    toasts.error(error)
                }
            }
            .task {
                guard !didInit else { return }
                didInit = true
                title = template?.title ?? ""
                fileName = template?.fileName?.nilIfBlank ?? template?.title ?? ""
                variables = template?.customVariables ?? []
                baseline.capture(snapshot)
                groups = (try? await service.docxVariables()) ?? []
            }
            .filePreview(previewer)
            .orvyaDiscardGuard(isDirty: dirty, isPresented: $confirmDiscard) { dismiss() }
        }
    }

    private func downloadCurrent() {
        guard let t = template else { return }
        let svc = service
        Task { await previewer.open({ try await svc.downloadTemplate(t.id, fallbackName: t.sourceName ?? "modelo.docx") }, toasts: toasts) }
    }

    private func choose(_ next: DocumentUploadFile) async {
        fileError = nil
        file = nil
        guard next.fileName.lowercased().hasSuffix(".docx"), next.data.count <= 10 * 1024 * 1024 else {
            fileError = "Selecione um arquivo .docx de até 10 MB."
            return
        }
        inspecting = true
        defer { inspecting = false }
        do {
            let result = try await service.inspectDocx(next)
            file = next
            let previous = variables
            variables = result.custom.map { name in DocumentTemplate.CustomVariable(name: name, label: previous.first { $0.name == name }?.label ?? "") }
            let base = (next.fileName as NSString).deletingPathExtension
            if title.isEmpty { title = base }
            if fileName.isEmpty { fileName = base }
        } catch let e as APIError {
            fileError = e.fieldMessages["file"] ?? e.userMessage
        } catch {
            fileError = APIError.genericMessage
        }
    }

    private func save() async {
        if file == nil, template?.isDocx != true {
            fileError = "Selecione um arquivo .docx"
            return
        }
        let svc = service
        let id = template?.id
        let t = title, f = fileName, vars = variables, upload = file
        if await runner.run({ _ in _ = try await svc.saveDocxTemplate(id: id, title: t, fileName: f, customVariables: vars, file: upload) }) {
            toasts.success("Modelo salvo.")
            onSaved()
            dismiss()
        } else if let error = runner.error {
            if let msg = error.fieldMessages["file"] { fileError = msg }
            toasts.error(error.fieldMessages.first?.value ?? error.userMessage)
        }
    }
}

/// Modelo de texto (HTML com `{{grupo.campo}}`): no iPhone o conteúdo é escrito como texto simples, com as variáveis
/// inseridas pelo menu; modelos com formatação rica mantêm o conteúdo e só têm o título alterado aqui.
private struct HTMLTemplateSheet: View {
    let template: DocumentTemplate?
    let onSaved: () -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var text = ""
    @State private var groups: [DocumentTemplateVariableGroup] = []
    @State private var runner = ActionRunner()
    @State private var didInit = false
    @State var baseline = FormBaseline()
    @State var confirmDiscard = false

    /// O que a pessoa preenche no modelo, para perguntar antes de descartar.
    private struct Snapshot: Equatable {
        let title: String
        let text: String
    }

    private var snapshot: Snapshot { Snapshot(title: title, text: text) }

    private var dirty: Bool { baseline.isDirty(snapshot) }

    private var keepsRichContent: Bool { template.map { ConsultationHTML.hasRichFormatting($0.contentHtml ?? "") } ?? false }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        TextField("Título", text: $title, prompt: Text("Ex.: Procuração PF"))
                            .onChange(of: title) { _, v in if v.count > 200 { title = String(v.prefix(200)) } }
                        FieldErrorText(message: runner.message(for: "title"))
                    }
                    if keepsRichContent, let html = template?.contentHtml {
                        Section {
                            ContactsHTMLText(html: html)
                        } header: {
                            Text("Conteúdo")
                        } footer: {
                            Text("Este modelo tem formatação (negrito, listas, tabelas). O conteúdo é mantido; edite o texto no Orvya para computador.")
                        }
                    } else {
                        Section {
                            TextField("Conteúdo", text: $text, prompt: Text("Escreva o modelo e insira as variáveis"), axis: .vertical)
                                .lineLimit(8...30)
                            FieldErrorText(message: runner.message(for: "contentHtml"))
                            Menu {
                                ForEach(groups) { g in
                                    Section(g.group) {
                                        ForEach(g.items, id: \.key) { v in
                                            Button(v.label) { text += (text.isEmpty || text.hasSuffix(" ") || text.hasSuffix("\n") ? "" : " ") + "{{\(v.key)}}" }
                                        }
                                    }
                                }
                            } label: {
                                Label("Inserir variável", systemImage: "curlybraces")
                            }
                            // Campo cinza de adicionar (o rótulo do menu segue o estilo de botão), sem o texto azul.
                            .orvyaAddField()
                        } header: {
                            Text("Conteúdo")
                        } footer: {
                            Text("A variável entra no fim do texto; cada linha vira um parágrafo.")
                        }
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .scrollDismissesKeyboard(.interactively)
            .disabled(runner.isRunning)
            .navigationTitle(template == nil ? "Adicionar modelo" : "Editar modelo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group {
                    SheetCloseButton("Cancelar") { if dirty { confirmDiscard = true } else { dismiss() } }.disabled(runner.isRunning)
                }.orvyaHeaderTint() }
            }
            // Fixo embaixo, sempre à mão (sobe com o teclado).
            .orvyaBottomAction(template == nil ? "Adicionar modelo" : "Salvar",
                               isEnabled: !(title.trimmingCharacters(in: .whitespaces).isEmpty
                                   || (!keepsRichContent && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)),
                               isLoading: runner.isRunning, identifier: "templates.salvar") {
                Task { await save() }
            }
            .task {
                guard !didInit else { return }
                didInit = true
                title = template?.title ?? ""
                text = template.map { ConsultationHTML.plainText($0.contentHtml ?? "") } ?? ""
                baseline.capture(snapshot)
                groups = (try? await DocumentsService(client: session.client).templateVariables()) ?? []
            }
            .orvyaDiscardGuard(isDirty: dirty, isPresented: $confirmDiscard) { dismiss() }
        }
    }

    private func save() async {
        let svc = DocumentsService(client: session.client)
        let id = template?.id
        let t = title
        let html = keepsRichContent ? (template?.contentHtml ?? "") : ConsultationHTML.html(fromPlainText: text)
        if await runner.run({ _ in _ = try await svc.saveHTMLTemplate(id: id, title: t, contentHtml: html) }) {
            toasts.success(template == nil ? "O modelo foi adicionado." : "O modelo foi alterado.")
            onSaved()
            dismiss()
        } else if let error = runner.error {
            toasts.error(error.fieldMessages.first?.value ?? error.userMessage)
        }
    }
}
