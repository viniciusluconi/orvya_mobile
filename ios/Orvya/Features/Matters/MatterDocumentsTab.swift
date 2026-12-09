import OrvyaKit
import SwiftUI

/// Documentos do processo: busca, tipo, abrir (Quick Look) ou link, excluir (também em lote) e adicionar.
struct MatterDocumentsTab: View {
    let matter: MatterDetail
    let refreshToken: Int
    let open: (MatterSheet) -> Void
    let onChanged: () async -> Void

    @Environment(SessionStore.self) var session
    @Environment(ToastCenter.self) var toasts
    @Environment(\.openURL) var openURL
    @Environment(AppRouter.self) var router
    @State var term = ""
    @State var q = ""
    @State var kind: String? = nil
    @State var items: [MatterDocumentRow] = []
    @State var total: Int? = nil
    @State var cursor: String? = nil
    @State var loading = false
    @State var loadingMore = false
    @State var error: Error? = nil
    @State var editMode: EditMode = .inactive
    @State var selection = Set<String>()
    @State var askDelete: [MatterDocumentRow] = []
    @State var previewer = FilePreviewer()
    @State var deleting = false
    @State var appeared = false

    private var linked: MattersLinkedService { MattersLinkedService(client: session.client) }
    private var readOnly: Bool { session.matterReadOnly }

    var body: some View {
        List(selection: $selection) {
            Group {
                Section {
                    // Campo de busca da própria aba (o .searchable ficaria na barra do processo, comum a todas as abas).
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(Color.orvyaIcon)
                            .accessibilityHidden(true)
                        TextField("Pesquisar documentos", text: $term)
                            .submitLabel(.search)
                            .autocorrectionDisabled()
                            .accessibilityIdentifier("matters.documentos.busca")
                        if !term.isEmpty {
                            // .borderless: só o X responde, sem o toque na linha limpar o campo.
                            Button { term = "" } label: {
                                Image(systemName: "xmark.circle.fill").orvyaActionIcon()
                                    .foregroundStyle(Color.orvyaIcon)
                                    .frame(width: 32, height: 32)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Limpar pesquisa")
                        }
                    }
                    // Busca e tipo não entram na seleção em lote.
                    .selectionDisabled()
                    Picker("Tipo de documento", selection: $kind) {
                        Text("Todos os tipos").tag(String?.none)
                        ForEach(MatterDocumentLabels.kinds, id: \.value) { k in Text(k.label).tag(String?.some(k.value)) }
                    }
                    .selectionDisabled()
                }
                Section {
                    if loading && items.isEmpty {
                        HStack { Spacer(); ProgressView(); Spacer() }
                    } else if let error, items.isEmpty {
                        ErrorStateView(error: error) { await reload() }
                            .listRowBackground(Color.clear)
                    } else if items.isEmpty {
                        EmptyStateView(title: q.isEmpty && kind == nil ? "Nenhum documento" : "Nenhum documento encontrado", systemImage: "doc")
                            .listRowBackground(Color.clear)
                    }
                    ForEach(items) { d in
                        row(d)
                            .task { await loadMore(d) }
                    }
                    if loadingMore { HStack { Spacer(); ProgressView(); Spacer() } }
                } header: {
                    MatterSectionHeader(title: total.map { $0 == 1 ? "1 documento" : "\(BR.integer($0)) documentos" } ?? "Documentos") {
                        HStack(spacing: 4) {
                            if !readOnly, !items.isEmpty {
                                Button(editMode == .active ? "OK" : "Selecionar") {
                                    editMode = editMode == .active ? .inactive : .active
                                    selection = []
                                }
                                .accessibilityIdentifier("matters.documentos.selecionar")
                            }
                            if !readOnly {
                                Menu {
                                    Button { open(.upload) } label: { Label("Arquivo", systemImage: "doc.badge.plus") }
                                    Button { open(.generate) } label: { Label("Gerar documento", systemImage: "doc.text") }
                                    Button { open(.link) } label: { Label("Link", systemImage: "link") }
                                } label: {
                                    MatterHeaderIcon("plus")
                                }
                                .accessibilityLabel("Adicionar documento")
                                .accessibilityIdentifier("matters.documentos.adicionar")
                            }
                        }
                    }
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .listStyle(.insetGrouped)
        .environment(\.editMode, $editMode)
        .scrollDismissesKeyboard(.immediately)
        .refreshable { await reload() }
        .task(id: "\(q)|\(kind ?? "")|\(refreshToken)") { await reload() }
        .onAppear {
            // De volta de "Detalhes e edição" (empilhado nesta folha): a lista mostra o que foi editado ou excluído lá.
            if appeared { Task { await reload() } } else { appeared = true }
        }
        .task(id: term) {
            guard term != q else { return }
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            q = term
        }
        .orvyaBottomInset {
            // Barra da seleção (cápsula de vidro no iOS 26), como a da lista de processos.
            if editMode == .active {
                SelectionBottomBar {
                    Text(matterSelectionText(selection.count)).font(.orvya(.footnote)).foregroundStyle(Color.graphite)
                    Spacer()
                    Button("Excluir", role: .destructive) {
                        askDelete = items.filter { selection.contains($0.id) && $0.canEdit == true }
                        if askDelete.isEmpty { toasts.info("Você não pode excluir os documentos selecionados.") }
                    }
                    .font(.orvya(.body, weight: .medium))
                    .disabled(selection.isEmpty || deleting)
                }
            }
        }
        .confirmDelete(askDelete.count == 1 ? "Excluir documento?" : "Excluir \(askDelete.count) documentos?",
                       message: askDelete.count == 1 ? "O documento será excluído. Esta ação não pode ser desfeita." : "Os documentos selecionados serão excluídos. Esta ação não pode ser desfeita.",
                       isPresented: Binding(get: { !askDelete.isEmpty }, set: { if !$0 { askDelete = [] } })) {
            let targets = askDelete
            Task { await delete(targets) }
        }
        .filePreview(previewer)
        .accessibilityIdentifier("matters.documentos")
    }

    private func row(_ d: MatterDocumentRow) -> some View {
        rowContent(d)
            .accessibilityIdentifier("matters.documento.\(d.id)")
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                if !readOnly, d.canEdit == true {
                    Button(role: .destructive) { askDelete = [d] } label: { Label("Excluir", systemImage: OrvyaIcon.delete) }
                }
            }
            .contextMenu {
                Button { openDocument(d) } label: { Label(d.isLink ? "Abrir link" : "Abrir", systemImage: "eye") }
                Button { router.push(.document(id: d.id)) } label: { Label("Detalhes e edição", systemImage: OrvyaIcon.details) }
                if !readOnly, d.canEdit == true {
                    Button(role: .destructive) { askDelete = [d] } label: { DestructiveLabel("Excluir", systemImage: OrvyaIcon.delete) }
                }
            }
    }

    /// Fora da seleção, o toque abre o documento; na seleção, só marca a linha (sem abrir o arquivo no meio dela).
    @ViewBuilder
    private func rowContent(_ d: MatterDocumentRow) -> some View {
        if editMode == .active {
            rowLabel(d)
                .contentShape(Rectangle())
        } else {
            Button {
                openDocument(d)
            } label: {
                rowLabel(d)
            }
        }
    }

    /// Ícone do tipo, descrição e, em grafite, o tipo, o arquivo ou link, o tamanho, a data e o selo de compartilhado
    /// (o mesmo da lista de documentos).
    private func rowLabel(_ d: MatterDocumentRow) -> some View {
        HStack(spacing: 10) {
            Image(systemName: d.isLink ? "link" : d.kind == "STANDARD" ? "doc.text" : "doc")
                .foregroundStyle(Color.brandPrimary)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(d.description).foregroundStyle(Color.orvyaInk).lineLimit(2).multilineTextAlignment(.leading)
                HStack(spacing: 6) {
                    Text(detail(d)).font(.orvya(.caption)).foregroundStyle(Color.graphite).lineLimit(1)
                    if d.shareWithClient == true {
                        StatusBadge(text: "Compartilhado", tone: .info)
                            .accessibilityLabel("Compartilhado com o cliente")
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func detail(_ d: MatterDocumentRow) -> String {
        var parts: [String] = [MatterDocumentLabels.kind(d.kind)]
        if d.isLink, let url = d.url { parts.append(url) }
        if let f = d.fileName { parts.append(f) }
        if let size = d.sizeBytes { parts.append(BR.fileSize(size)) }
        if let created = d.createdAt { parts.append(BR.date(created, timeZone: session.matterTimeZone)) }
        return parts.joined(separator: " · ")
    }

    private func openDocument(_ d: MatterDocumentRow) {
        if d.isLink, let raw = d.url, let url = URL(string: raw.contains("://") ? raw : "https://\(raw)") {
            openURL(url)
            return
        }
        let linked = linked
        let id = d.id
        let name = d.fileName ?? d.description
        Task { await previewer.open({ try await linked.downloadDocument(id, fallbackName: name) }, toasts: toasts) }
    }

    private func reload() async {
        loading = true
        defer { loading = false }
        do {
            let page = try await linked.documents(matterId: matter.id, q: q, kind: kind)
            items = page.items
            total = page.total
            cursor = page.nextCursor
            error = nil
        } catch APIError.cancelled {
        } catch {
            self.error = error
        }
    }

    private func loadMore(_ d: MatterDocumentRow) async {
        guard d.id == items.last?.id, let next = cursor, !loadingMore else { return }
        loadingMore = true
        defer { loadingMore = false }
        if let page = try? await linked.documents(matterId: matter.id, q: q, kind: kind, cursor: next) {
            let known = Set(items.map(\.id))
            items += page.items.filter { !known.contains($0.id) }
            cursor = page.nextCursor
        }
    }

    /// Exclusão individual ou em lote (uma chamada por documento, como o web).
    private func delete(_ targets: [MatterDocumentRow]) async {
        deleting = true
        defer { deleting = false }
        var failed: [String] = []
        var lastError: Error?
        for d in targets {
            do { try await linked.deleteDocument(d.id) } catch {
                failed.append(d.id)
                lastError = error
            }
        }
        let done = targets.count - failed.count
        if failed.isEmpty {
            toasts.success(done == 1 ? "O documento foi excluído." : "\(done) documentos excluídos.")
        } else if let lastError {
            toasts.error("\(done) de \(targets.count) documentos excluídos. \((lastError as? LocalizedError)?.errorDescription ?? "")")
        }
        selection = Set(failed)
        if failed.isEmpty { editMode = .inactive }
        await reload()
        await onChanged()
    }
}

/// Envio de arquivos (até 20, 25 MB cada) vinculados ao processo e ao cliente principal.
struct MatterUploadFormView: View {
    let matter: MatterDetail
    let onSaved: () -> Void

    @Environment(SessionStore.self) var session
    @Environment(ToastCenter.self) var toasts
    @Environment(\.dismiss) var dismiss
    @State var files: [PickedFile] = []
    @State var description = ""
    @State var responsibleId: String? = nil
    @State var share = false
    @State var runner = ActionRunner()
    @State var localError: String? = nil
    @State var baseline = FormBaseline()
    @State var confirmDiscard = false

    /// O que a pessoa preenche no formulário, para perguntar antes de descartar (os arquivos pelo id, sem comparar o conteúdo).
    private struct Snapshot: Equatable {
        let fileIds: [UUID]
        let description: String
        let responsibleId: String?
        let share: Bool
    }

    private var snapshot: Snapshot {
        Snapshot(fileIds: files.map(\.id), description: description, responsibleId: responsibleId, share: share)
    }

    private var dirty: Bool { baseline.isDirty(snapshot) }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    if let error = runner.error, error.fieldMessages.isEmpty {
                        Section { FieldErrorText(message: error.userMessage) }
                    }
                    Section {
                        AttachmentPicker(files: $files)
                        PickedFilesList(files: $files)
                        FieldErrorText(message: localError ?? runner.message(for: "files"))
                    }
                    Section {
                        TextField("Descrição", text: $description, axis: .vertical)
                            .accessibilityIdentifier("matters.documento.descricao")
                        FieldErrorText(message: runner.message(for: "description"))
                        LabeledContent("Processo", value: matter.title)
                        if let client = matter.mainClient { LabeledContent("Cliente", value: client.contactName) }
                        MatterMemberField(title: "Responsável", userId: $responsibleId)
                        Toggle("Compartilhar com o cliente no portal", isOn: $share)
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .navigationTitle("Enviar documento")
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .disabled(runner.isRunning)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group {
                    SheetCloseButton("Cancelar") { if dirty { confirmDiscard = true } else { dismiss() } }
                }.orvyaHeaderTint() }
            }
            // Fixo embaixo, no plural com vários arquivos.
            .orvyaBottomAction(files.count > 1 ? "Enviar documentos" : "Enviar documento", isLoading: runner.isRunning,
                               identifier: "matters.documento.enviar") {
                Task { await save() }
            }
            .task {
                if responsibleId == nil { responsibleId = session.me?.user.id }
                baseline.capture(snapshot)
            }
            .orvyaDiscardGuard(isDirty: dirty, isBusy: runner.isRunning, isPresented: $confirmDiscard) { dismiss() }
        }
    }

    private func save() async {
        if files.isEmpty { localError = "Escolha ao menos um arquivo."; return }
        let text = description.trimmingCharacters(in: .whitespacesAndNewlines).nilIfBlank ?? (files.count == 1 ? files[0].name : "")
        guard !text.isEmpty else { localError = "Informe a descrição."; return }
        localError = nil
        var form = MattersLinkedService.uploadForm(description: text, matterId: matter.id, contactId: matter.mainClient?.contactId,
                                                   responsibleId: responsibleId, shareWithClient: share)
        form.addFiles("files", files)
        let linked = MattersLinkedService(client: session.client)
        let body = form
        let ok = await runner.run { _ in _ = try await linked.uploadDocuments(body) }
        guard ok else { return }
        toasts.success(files.count == 1 ? "Documento enviado." : "\(files.count) documentos enviados.")
        onSaved()
        dismiss()
    }
}

/// Documento por link (URL externa) vinculado ao processo.
struct MatterLinkFormView: View {
    let matter: MatterDetail
    let onSaved: () -> Void

    @Environment(SessionStore.self) var session
    @Environment(ToastCenter.self) var toasts
    @Environment(\.dismiss) var dismiss
    @State var url = ""
    @State var description = ""
    @State var responsibleId: String? = nil
    @State var share = false
    @State var runner = ActionRunner()
    @State var baseline = FormBaseline()
    @State var confirmDiscard = false

    /// O que a pessoa preenche no formulário, para perguntar antes de descartar.
    private struct Snapshot: Equatable {
        let texts: [String]
        let responsibleId: String?
        let share: Bool
    }

    private var snapshot: Snapshot {
        Snapshot(texts: [url, description], responsibleId: responsibleId, share: share)
    }

    private var dirty: Bool { baseline.isDirty(snapshot) }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    if let error = runner.error, error.fieldMessages.isEmpty {
                        Section { FieldErrorText(message: error.userMessage) }
                    }
                    Section {
                        TextField("Link (https://)", text: $url)
                            .keyboardType(.URL)
                            .textContentType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .accessibilityIdentifier("matters.link.url")
                        FieldErrorText(message: runner.message(for: "url"))
                        TextField("Descrição", text: $description, axis: .vertical)
                        FieldErrorText(message: runner.message(for: "description"))
                    }
                    Section {
                        MatterMemberField(title: "Responsável", userId: $responsibleId)
                        Toggle("Compartilhar com o cliente no portal", isOn: $share)
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .navigationTitle("Adicionar link")
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .disabled(runner.isRunning)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group {
                    SheetCloseButton("Cancelar") { if dirty { confirmDiscard = true } else { dismiss() } }
                }.orvyaHeaderTint() }
            }
            .orvyaBottomAction("Adicionar link",
                               isEnabled: !(url.trimmingCharacters(in: .whitespaces).isEmpty || description.trimmingCharacters(in: .whitespaces).isEmpty),
                               isLoading: runner.isRunning, identifier: "matters.link.salvar") {
                Task { await save() }
            }
            .task {
                if responsibleId == nil { responsibleId = session.me?.user.id }
                baseline.capture(snapshot)
            }
            .orvyaDiscardGuard(isDirty: dirty, isBusy: runner.isRunning, isPresented: $confirmDiscard) { dismiss() }
        }
    }

    private func save() async {
        let linked = MattersLinkedService(client: session.client)
        let u = url.trimmingCharacters(in: .whitespacesAndNewlines)
        let d = description.trimmingCharacters(in: .whitespacesAndNewlines)
        let r = responsibleId
        let s = share
        let id = matter.id
        let ok = await runner.run { _ in _ = try await linked.createLink(url: u, description: d, matterId: id, responsibleId: r, shareWithClient: s) }
        guard ok else { return }
        toasts.success("Link adicionado.")
        onSaved()
        dismiss()
    }
}

/// "Gerar documento" pelo modelo do escritório (DOCX ou PDF), com as variáveis próprias do modelo.
struct MatterGenerateDocumentView: View {
    let matter: MatterDetail
    let onSaved: () -> Void

    @Environment(SessionStore.self) var session
    @Environment(ToastCenter.self) var toasts
    @Environment(\.dismiss) var dismiss
    @State var templates: [MatterDocumentTemplate] = []
    @State var templateId = ""
    @State var title = ""
    @State var format = "DOCX"
    @State var pdfAvailable = false
    @State var values: [String: String] = [:]
    @State var responsibleId: String? = nil
    @State var runner = ActionRunner()
    @State var loadError: Error? = nil
    @State var previewer = FilePreviewer()
    @State var baseline = FormBaseline()
    @State var confirmDiscard = false

    private var template: MatterDocumentTemplate? { templates.first { $0.id == templateId } }

    /// O que a pessoa preenche no formulário, para perguntar antes de descartar (variáveis apagadas contam como vazias).
    private struct Snapshot: Equatable {
        let texts: [String]
        let values: [String: String]
        let responsibleId: String?
    }

    private var snapshot: Snapshot {
        Snapshot(texts: [templateId, title, format], values: values.filter { !$0.value.isEmpty }, responsibleId: responsibleId)
    }

    private var dirty: Bool { baseline.isDirty(snapshot) }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    if let error = runner.error, error.fieldMessages.isEmpty {
                        Section { FieldErrorText(message: error.userMessage) }
                    }
                    if let loadError {
                        Section { ErrorStateView(error: loadError) { await load() } }
                    }
                    Section {
                        Picker("Modelo", selection: $templateId) {
                            Text("Selecione").tag("")
                            ForEach(templates) { t in Text(t.title).tag(t.id) }
                        }
                        .accessibilityIdentifier("matters.gerar.modelo")
                        FieldErrorText(message: runner.message(for: "templateId"))
                        TextField("Título", text: $title, axis: .vertical)
                        FieldErrorText(message: runner.message(for: "title"))
                        // Com uma opção só, um controle segmentado de um segmento: mostra o formato como valor.
                        if pdfAvailable {
                            Picker("Formato", selection: $format) {
                                Text("Word (DOCX)").tag("DOCX")
                                Text("PDF").tag("PDF")
                            }
                        } else {
                            LabeledContent("Formato", value: "Word (DOCX)")
                        }
                        LabeledContent("Processo", value: matter.title)
                        if let client = matter.mainClient { LabeledContent("Pessoa", value: client.contactName) }
                        MatterMemberField(title: "Responsável", userId: $responsibleId)
                        FieldErrorText(message: runner.message(for: "responsibleId"))
                    }
                    if let vars = template?.customVariables, !vars.isEmpty {
                        Section("Variáveis do modelo") {
                            ForEach(vars) { v in
                                TextField(v.label, text: Binding(get: { values[v.name] ?? "" }, set: { values[v.name] = $0 }), axis: .vertical)
                            }
                        }
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .navigationTitle("Gerar documento")
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .disabled(runner.isRunning)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group {
                    SheetCloseButton("Cancelar") { if dirty { confirmDiscard = true } else { dismiss() } }
                }.orvyaHeaderTint() }
            }
            .orvyaBottomAction("Gerar documento", isEnabled: !(templateId.isEmpty || responsibleId == nil),
                               isLoading: runner.isRunning, identifier: "matters.gerar.salvar") {
                Task { await save() }
            }
            .task {
                await load()
                baseline.capture(snapshot)
            }
            .onChange(of: templateId) { _, _ in
                if let t = template { title = t.fileName?.nilIfBlank ?? t.title }
            }
            .filePreview(previewer)
            .onChange(of: previewer.previewURL) { old, new in
                if old != nil, new == nil { dismiss() }
            }
            .orvyaDiscardGuard(isDirty: dirty, isBusy: runner.isRunning, isPresented: $confirmDiscard) { dismiss() }
        }
    }

    private func load() async {
        if responsibleId == nil { responsibleId = session.me?.user.id }
        let linked = MattersLinkedService(client: session.client)
        do {
            templates = try await linked.templates()
            pdfAvailable = (try? await linked.templateCapabilities().pdfAvailable) ?? false
            loadError = nil
        } catch {
            loadError = error
        }
    }

    private func save() async {
        guard let responsibleId, let template else { return }
        let input = MatterGenerateDocumentInput(templateId: template.id, title: title.nilIfBlank ?? template.title, matterId: matter.id,
                                                contactId: matter.mainClient?.contactId, responsibleId: responsibleId, format: format, customValues: values)
        let linked = MattersLinkedService(client: session.client)
        var created: MatterDocumentRow?
        let ok = await runner.run { _ in created = try await linked.generateDocument(input) }
        guard ok, let created else { return }
        toasts.success("Documento gerado.")
        onSaved()
        let id = created.id
        let name = created.fileName ?? created.description
        // Abre o arquivo gerado para conferir, compartilhar ou salvar.
        await previewer.open({ try await linked.downloadDocument(id, fallbackName: name) }, toasts: toasts)
        if previewer.previewURL == nil { dismiss() }
    }
}
