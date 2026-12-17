import OrvyaKit
import SwiftUI
import UniformTypeIdentifiers

/// Modelos de documento (`/app/documents/templates`): lista para todos (baixar e gerar documento); para administradores,
/// adicionar e editar modelos Word, renomear modelos de texto, duplicar, mudar a ordem e excluir.
struct DocLibTemplatesScreen: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(AppRouter.self) private var router

    @State private var loader: Loader<[DocumentTemplate]>?
    @State private var docxEditing: DocLibTemplateRequest?
    @State private var renaming: DocumentTemplate?
    @State private var generating: DocumentTemplate?
    @State private var deleting: DocumentTemplate?
    @State private var previewer = FilePreviewer()

    private var service: DocumentsService { DocumentsService(client: session.client) }
    private var readOnly: Bool { session.me?.isReadOnly == true }
    private var isAdmin: Bool { session.member?.can(.adminAccess) == true && !readOnly }
    private var timeZone: TimeZone { session.me?.timeZone ?? .current }

    var body: some View {
        Group {
            if let loader {
                OAsyncContent(loader) { list in
                    if list.isEmpty {
                        OEmptyState(icon: .th, title: "Nenhum modelo cadastrado", message: "Crie modelos com variáveis para gerar documentos.",
                                    actionTitle: isAdmin ? "Adicionar modelo Word" : nil,
                                    action: isAdmin ? { docxEditing = DocLibTemplateRequest(template: nil) } : nil)
                    } else {
                        templatesList(list)
                    }
                }
            } else {
                OLoadingView()
            }
        }
        .oScreenBackground()
        .navigationTitle("Modelos de documento")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isAdmin {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { docxEditing = DocLibTemplateRequest(template: nil) } label: {
                        IconView(.plus, size: 20).foregroundStyle(Color.oText).frame(width: 36, height: 36).contentShape(Rectangle())
                    }
                    .accessibilityLabel("Adicionar modelo Word")
                    .accessibilityIdentifier("templates.add")
                }
            }
        }
        .task {
            if loader == nil {
                let service = service
                loader = Loader { try await service.templates() }
            }
        }
        .sheet(item: $docxEditing) { request in
            DocLibDocxTemplateSheet(template: request.template) { Task { await loader?.load() } }
        }
        .sheet(item: $renaming) { template in
            DocLibRenameTemplateSheet(template: template) { Task { await loader?.load() } }
        }
        .sheet(item: $generating) { template in
            DocLibGenerateSheet(templateId: template.id) { doc in router.push(.document(id: doc.id)) }
        }
        .confirmationDialog("Excluir o modelo \"\(deleting?.title ?? "")\"?", isPresented: isPresent($deleting), titleVisibility: .visible, presenting: deleting) { t in
            Button("Excluir", role: .destructive) { Task { await remove(t) } }
            Button("Cancelar", role: .cancel) {}
        } message: { _ in
            Text("Documentos já gerados não serão afetados.")
        }
        .filePreview(previewer)
    }

    private func templatesList(_ list: [DocumentTemplate]) -> some View {
        List {
            Section {
                ForEach(Array(list.enumerated()), id: \.element.id) { index, t in
                    templateRow(t, index: index, count: list.count)
                }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(OSpace.md)
        .contentMargins(.horizontal, OSpace.page, for: .scrollContent)
        .scrollContentBackground(.hidden)
        .background(Color.oCanvas)
        .refreshable { await loader?.load() }
        .accessibilityIdentifier("templates.list")
    }

    /// Linha do modelo num cartão branco: toque baixa; deslizar e o menu de contexto trazem as demais ações.
    private func templateRow(_ t: DocumentTemplate, index: Int, count: Int) -> some View {
        Button { download(t) } label: { row(t) }
            .buttonStyle(.plain)
            .listRowInsets(EdgeInsets(top: 0, leading: OSpace.lg, bottom: 0, trailing: OSpace.lg))
            .listRowSeparatorTint(Color.oBorderSubtle)
            .listRowBackground(Color.oSurface)
            .accessibilityIdentifier("templates.row.\(t.id)")
            .swipeActions(edge: .trailing) {
                if isAdmin {
                    Button(role: .destructive) { deleting = t } label: { Label("Excluir", icon: .trashAlt) }
                    Button { Task { await duplicate(t) } } label: { Label("Duplicar", icon: .clone) }
                        .tint(Color.oTextMuted)
                }
            }
            .contextMenu { menu(t, index: index, count: count) }
    }

    private func row(_ t: DocumentTemplate) -> some View {
        HStack(spacing: OSpace.md) {
            DocLibFileIcon(icon: t.isDocx ? .fileWord : .fileEdit)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(t.title).font(.oHeadline).foregroundStyle(Color.oText).lineLimit(2)
                    OBadge(t.isDocx ? "Word" : "Texto", tone: .neutral, style: .outline)
                }
                let meta = [t.authorName, t.updatedAt.map { BR.date($0, timeZone: timeZone) }].compactMap { $0 }
                if !meta.isEmpty {
                    Text(meta.joined(separator: " · ")).font(.oFootnote).foregroundStyle(Color.oTextMuted)
                }
                if !t.customVariables.isEmpty {
                    Text("\(t.customVariables.count) \(t.customVariables.count == 1 ? "variável própria" : "variáveis próprias")")
                        .font(.oFootnote)
                        .foregroundStyle(Color.oTextSubtle)
                }
            }
            Spacer(minLength: 0)
            IconView(.download, size: 16).foregroundStyle(Color.oTextSubtle)
        }
        .padding(.vertical, OSpace.md)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func menu(_ t: DocumentTemplate, index: Int, count: Int) -> some View {
        Button { download(t) } label: { Label("Baixar modelo", icon: .download) }
        if !readOnly {
            Button { generating = t } label: { Label("Gerar documento", icon: .fileEdit) }
        }
        if isAdmin {
            Divider()
            Button { edit(t) } label: { Label(t.isDocx ? "Editar" : "Renomear", icon: .edit) }
            Button { Task { await duplicate(t) } } label: { Label("Duplicar", icon: .clone) }
            if index > 0 {
                Button { Task { await move(t, by: -1) } } label: { Label("Mover para cima", icon: .arrowUp) }
            }
            if index < count - 1 {
                Button { Task { await move(t, by: 1) } } label: { Label("Mover para baixo", icon: .arrowDown) }
            }
            Button(role: .destructive) { deleting = t } label: { Label("Excluir", icon: .trashAlt) }
        }
    }

    private func edit(_ t: DocumentTemplate) {
        if t.isDocx { docxEditing = DocLibTemplateRequest(template: t) } else { renaming = t }
    }

    private func download(_ t: DocumentTemplate) {
        let svc = service
        let id = t.id
        let name = "\(t.title).docx"
        Task { await previewer.open({ try await svc.downloadTemplate(id, fallbackName: name) }, toasts: toasts) }
    }

    private func duplicate(_ t: DocumentTemplate) async {
        do {
            _ = try await service.duplicateTemplate(t.id)
            toasts.success("Modelo duplicado.")
            await loader?.load()
        } catch {
            toasts.error(error)
        }
    }

    private func remove(_ t: DocumentTemplate) async {
        deleting = nil
        do {
            try await service.deleteTemplate(t.id)
            toasts.success("O modelo foi excluído.")
            await loader?.load()
        } catch {
            toasts.error(error)
        }
    }

    private func move(_ t: DocumentTemplate, by delta: Int) async {
        guard let list = loader?.value, let i = list.firstIndex(where: { $0.id == t.id }) else { return }
        let j = i + delta
        guard j >= 0, j < list.count else { return }
        var reordered = list
        reordered.swapAt(i, j)
        loader?.set(reordered)
        do {
            try await service.reorderTemplates(reordered.map(\.id))
        } catch {
            toasts.error(error)
        }
        await loader?.load()
    }
}

struct DocLibTemplateRequest: Identifiable {
    let id = UUID()
    let template: DocumentTemplate?
}

// MARK: - Modelo Word

/// Modelo Word (`DocxTemplateEditor`): título, nome do arquivo gerado (com `${variáveis}`), o arquivo .docx conferido no
/// servidor e o título de cada variável própria; as variáveis disponíveis podem ser copiadas.
struct DocLibDocxTemplateSheet: View {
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
    @State private var localErrors: [String: String] = [:]
    @State private var inspecting = false
    @State private var showImporter = false
    @State private var groups: [DocumentDocxVariableGroup] = []
    @State private var runner = ActionRunner()
    @State private var started = false

    private static let maxBytes = 10 * 1024 * 1024
    private static let docxType = UTType(filenameExtension: "docx") ?? .data
    private var service: DocumentsService { DocumentsService(client: session.client) }

    private var generalError: String? {
        guard let error = runner.error else { return nil }
        return error.fieldMessages.isEmpty ? error.userMessage : APIError.validationMessage
    }

    var body: some View {
        OFormSheet(template == nil ? "Adicionar modelo Word" : "Editar modelo de documento", isSaving: runner.isRunning,
                   canConfirm: !inspecting, error: generalError, onConfirm: { Task { await save() } }) {
            OTextField("Título do modelo", text: $title, required: true, error: err("title"), identifier: "templates.form.title")
            OTextField("Nome do arquivo gerado", text: $fileName, placeholder: "Ex.: Procuração - ${Nome_pessoa}", required: true,
                       help: "Pode usar variáveis, como ${Nome_pessoa}.", error: err("fileName"), autocapitalization: .never,
                       identifier: "templates.form.fileName")
            fileField
            if !variables.isEmpty { variablesSection }
            if !groups.isEmpty { availableSection }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [Self.docxType], allowsMultipleSelection: false) { result in
            switch result {
            case let .success(urls):
                guard let url = urls.first else { return }
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: url) {
                    Task { await pick(DocumentUploadFile(data: data, fileName: url.lastPathComponent)) }
                } else {
                    fileError = "Não foi possível ler o arquivo."
                }
            case let .failure(error):
                toasts.error(error)
            }
        }
        .task {
            guard !started else { return }
            started = true
            if let template {
                title = template.title
                fileName = (template.fileName?.nilIfBlank) ?? template.title
                variables = template.customVariables
            }
            groups = (try? await service.docxVariables()) ?? []
        }
    }

    private var fileField: some View {
        OFormSection("Arquivo Word (.docx)") {
            if let file {
                HStack(spacing: OSpace.md) {
                    DocLibFileIcon(icon: .fileWord, size: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(file.fileName).font(.oCallout).foregroundStyle(Color.oText).lineLimit(1).truncationMode(.middle)
                        Text(BR.fileSize(file.data.count)).font(.oCaption).foregroundStyle(Color.oTextMuted)
                    }
                    Spacer(minLength: 0)
                }
            } else if let current = template?.sourceName ?? template?.fileName {
                HStack(spacing: OSpace.md) {
                    DocLibFileIcon(icon: .fileWord, size: 32)
                    Text(current).font(.oCallout).foregroundStyle(Color.oText).lineLimit(1)
                    Spacer(minLength: 0)
                }
            }
            if inspecting {
                HStack(spacing: OSpace.sm) {
                    ProgressView()
                    Text("Conferindo o arquivo…").font(.oFootnote).foregroundStyle(Color.oTextMuted)
                }
            }
            OButton(file == nil && template == nil ? "Escolher arquivo" : "Trocar arquivo", icon: .fileUpload, variant: .secondary, fullWidth: true) {
                showImporter = true
            }
            .disabled(inspecting)
            .accessibilityIdentifier("templates.form.file")
            if let message = fileError ?? err("file") {
                Text(message).font(.oFootnote).foregroundStyle(Color.oDanger)
            } else {
                Text("Arquivo Word de até 10 MB, com as variáveis no formato ${Variavel}.").font(.oFootnote).foregroundStyle(Color.oTextMuted)
            }
        }
    }

    private var variablesSection: some View {
        OFormSection("Variáveis próprias") {
            Text("Dê um título a cada variável. Ele é perguntado ao gerar o documento.")
                .font(.oFootnote)
                .foregroundStyle(Color.oTextMuted)
            ForEach(Array(variables.enumerated()), id: \.element.name) { index, v in
                OTextField("${\(v.name)}", text: labelBinding(index), placeholder: "Título da variável", required: true,
                           error: err("customVariables.\(index).label"))
            }
        }
    }

    private var availableSection: some View {
        OFormSection("Variáveis disponíveis") {
            Text("Toque para copiar e cole no seu arquivo Word.").font(.oFootnote).foregroundStyle(Color.oTextMuted)
            ForEach(groups) { g in
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(g.variables, id: \.name) { v in
                            Button {
                                UIPasteboard.general.string = v.token
                                toasts.success("Variável copiada.")
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(v.label).font(.oCallout).foregroundStyle(Color.oText)
                                        Text(v.token).font(.oCaption).foregroundStyle(Color.oTextMuted)
                                    }
                                    Spacer()
                                    IconView(.copy, size: 16).foregroundStyle(Color.oTextMuted)
                                }
                                .padding(.vertical, 6)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } label: {
                    Text(g.title).font(.oCalloutMedium).foregroundStyle(Color.oText)
                }
                .tint(Color.oTextMuted)
            }
        }
    }

    private func labelBinding(_ index: Int) -> Binding<String> {
        Binding(get: { index < variables.count ? variables[index].label : "" },
                set: { if index < variables.count { variables[index].label = String($0.prefix(120)) } })
    }

    private func err(_ path: String) -> String? { localErrors[path] ?? runner.message(for: path) }

    /// Confere o .docx no servidor e monta as variáveis próprias (mantendo os títulos já dados).
    private func pick(_ picked: DocumentUploadFile) async {
        fileError = nil
        guard picked.data.count <= Self.maxBytes else {
            fileError = "O arquivo passa de 10 MB."
            return
        }
        inspecting = true
        defer { inspecting = false }
        do {
            let result = try await service.inspectDocx(picked)
            let previous = variables
            variables = result.custom.map { name in
                DocumentTemplate.CustomVariable(name: name, label: previous.first { $0.name == name }?.label ?? "")
            }
            file = picked
            if title.trimmingCharacters(in: .whitespaces).isEmpty {
                title = (picked.fileName as NSString).deletingPathExtension
            }
            if fileName.trimmingCharacters(in: .whitespaces).isEmpty { fileName = title }
        } catch let error as APIError {
            fileError = error.fieldMessages["file"] ?? error.userMessage
        } catch {
            fileError = APIError.genericMessage
        }
    }

    private func save() async {
        var e: [String: String] = [:]
        if title.trimmingCharacters(in: .whitespaces).isEmpty { e["title"] = "Obrigatório" }
        if fileName.trimmingCharacters(in: .whitespaces).isEmpty { e["fileName"] = "Obrigatório" }
        if template == nil && file == nil { e["file"] = "Escolha o arquivo Word." }
        for (i, v) in variables.enumerated() where v.label.trimmingCharacters(in: .whitespaces).isEmpty {
            e["customVariables.\(i).label"] = "Dê um título à variável."
        }
        localErrors = e
        guard e.isEmpty else {
            toasts.error(APIError.validationMessage)
            return
        }
        let svc = service
        let id = template?.id
        let title = self.title
        let fileName = self.fileName
        let variables = self.variables.map { DocumentTemplate.CustomVariable(name: $0.name, label: $0.label.trimmingCharacters(in: .whitespaces)) }
        let file = self.file
        let ok = await runner.run { _ in
            _ = try await svc.saveDocxTemplate(id: id, title: title, fileName: fileName, customVariables: variables, file: file)
        }
        guard ok else { return }
        toasts.success("Modelo salvo.")
        onSaved()
        dismiss()
    }
}

// MARK: - Renomear modelo de texto

/// Modelo de texto (HTML): o conteúdo é editado no Orvya para computador; aqui só o título.
struct DocLibRenameTemplateSheet: View {
    let template: DocumentTemplate
    let onSaved: () -> Void

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var runner = ActionRunner()
    @State private var started = false

    var body: some View {
        OFormSheet("Renomear modelo", isSaving: runner.isRunning, canConfirm: !title.trimmingCharacters(in: .whitespaces).isEmpty,
                   error: runner.error?.userMessage, onConfirm: { Task { await save() } }) {
            OTextField("Título", text: $title, required: true, error: runner.message(for: "title"))
            OBanner("O conteúdo dos modelos de texto é editado no Orvya para computador.", tone: .neutral)
        }
        .presentationDetents([.medium, .large])
        .onAppear {
            guard !started else { return }
            started = true
            title = template.title
        }
    }

    private func save() async {
        let svc = DocumentsService(client: session.client)
        let id = template.id
        let newTitle = title
        let ok = await runner.run { _ in
            let full = try await svc.template(id)
            _ = try await svc.saveHTMLTemplate(id: id, title: newTitle, contentHtml: full.contentHtml ?? "")
        }
        guard ok else { return }
        toasts.success("O modelo foi alterado.")
        onSaved()
        dismiss()
    }
}
