import OrvyaKit
import SwiftUI

/// Aba Documentos do processo: pesquisa, tipo, lista paginada, visualizar/baixar (Quick Look), abrir links, excluir e
/// "Adicionar" (enviar arquivos, link e gerar pelo modelo).
struct MatterDocumentsTab: View {
    let matter: MatterDetail
    let model: MatterDetailModel
    let open: (MatterDetailSheet) -> Void
    @Environment(SessionStore.self) private var session
    @State private var list: MatterDocumentsModel? = nil

    var body: some View {
        Group {
            if let list {
                MatterDocumentsList(list: list, matter: matter, open: open)
            } else {
                OLoadingView()
            }
        }
        .task { if list == nil { list = MatterDocumentsModel(client: session.client, matterId: matter.id) } }
        .onChange(of: model.refreshToken) { _, _ in
            Task { await list?.loader.reload() }
        }
    }
}

@MainActor
@Observable
final class MatterDocumentsModel {
    let linked: MattersLinkedService
    let matterId: String
    var q = ""
    var kind = "ALL"
    @ObservationIgnored private(set) var loader: PagedLoader<MatterDocumentRow>!

    init(client: APIClient, matterId: String) {
        linked = MattersLinkedService(client: client)
        self.matterId = matterId
        loader = PagedLoader { [weak self] cursor in
            guard let self else { return Page(items: [], nextCursor: nil, total: 0) }
            return try await self.linked.documents(matterId: self.matterId, q: self.q.nilIfBlank, kind: self.kind == "ALL" ? nil : self.kind, cursor: cursor)
        }
    }
}

private struct MatterDocumentsList: View {
    @Bindable var list: MatterDocumentsModel
    let matter: MatterDetail
    let open: (MatterDetailSheet) -> Void
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(AppRouter.self) private var router
    @Environment(\.openURL) private var openURL
    @State private var search = ""
    @State private var previewer = FilePreviewer()
    @State private var deleting: MatterDocumentRow? = nil

    private var readOnly: Bool { session.me?.isReadOnly ?? false }
    private var tz: TimeZone { session.me?.timeZone ?? .current }

    var body: some View {
        OPagedList(list.loader, emptyIcon: .fileAlt, emptyTitle: "Nenhum documento",
                   emptyMessage: readOnly ? nil : "Envie arquivos, adicione links ou gere documentos pelos modelos.") {
            header
        } row: { d in
            Button { openDocument(d) } label: {
                MatterDocumentRowView(document: d, timeZone: tz)
            }
            .buttonStyle(.plain)
            .contextMenu { menu(d) }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                if canDelete(d) {
                    Button(role: .destructive) { deleting = d } label: { Label("Excluir", icon: .trashAlt) }
                }
            }
        }
        .task(id: search) {
            guard search != list.q else { return }
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            list.q = search
            await list.loader.reload()
        }
        .onChange(of: list.kind) { _, _ in Task { await list.loader.reload() } }
        .filePreview(previewer)
        .confirmationDialog("Excluir documento?", isPresented: isPresent($deleting), titleVisibility: .visible, presenting: deleting) { d in
            Button("Excluir documento", role: .destructive) { Task { await delete(d) } }
            Button("Cancelar", role: .cancel) {}
        } message: { d in
            Text("“\(d.description)” será excluído. Esta ação não poderá ser desfeita.")
        }
        .accessibilityIdentifier("matter.documents")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            HStack(spacing: OSpace.sm) {
                OSearchField(text: $search, placeholder: "Pesquisar documentos", identifier: "matter.documents.search")
                if !readOnly {
                    Menu {
                        Button { open(.upload) } label: { Label("Enviar arquivos", icon: .upload) }
                        Button { open(.link) } label: { Label("Adicionar link", icon: .link) }
                        Button { open(.generate) } label: { Label("Gerar documento", icon: .fileSignature) }
                    } label: {
                        IconView(.plus, size: 18)
                            .foregroundStyle(Color.oPrimaryText)
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(Color.oPrimarySoft))
                            .contentShape(Circle())
                    }
                    .accessibilityLabel("Adicionar documento")
                    .accessibilityIdentifier("matter.documents.add")
                }
            }
            .padding(.horizontal, OSpace.page)
            OChips(selection: $list.kind, options: [("ALL", "Todos")] + MatterDocumentLabels.kinds.map { ($0.value, $0.label) })
            if let total = list.loader.total, list.loader.loadedOnce, total > 0 {
                Text(total == 1 ? "1 documento" : "\(BR.integer(total)) documentos")
                    .font(.oFootnote)
                    .foregroundStyle(Color.oTextMuted)
                    .padding(.horizontal, OSpace.page)
            }
        }
        .padding(.vertical, OSpace.sm)
    }

    @ViewBuilder
    private func menu(_ d: MatterDocumentRow) -> some View {
        Button { openDocument(d) } label: { Label(d.isLink ? "Abrir link" : "Visualizar", icon: d.isLink ? .externalLink : .eye) }
        if d.isLink, let url = d.url {
            Button {
                UIPasteboard.general.string = url
                toasts.success("Link copiado.")
            } label: { Label("Copiar link", icon: .copy) }
        }
        Button { router.push(.document(id: d.id)) } label: { Label("Detalhes do documento", icon: .infoCircle) }
        if canDelete(d) {
            Button(role: .destructive) { deleting = d } label: { Label("Excluir", icon: .trashAlt) }
        }
    }

    private func canDelete(_ d: MatterDocumentRow) -> Bool { !readOnly && d.canEdit != false }

    private func openDocument(_ d: MatterDocumentRow) {
        if d.isLink {
            if let url = d.url.flatMap(URL.init(string:)) { openURL(url) }
            return
        }
        let linked = list.linked
        let id = d.id
        let name = d.fileName ?? d.description
        Task { await previewer.open({ try await linked.downloadDocument(id, fallbackName: name) }, toasts: toasts) }
    }

    private func delete(_ d: MatterDocumentRow) async {
        let linked = list.linked
        if await mattersRun(toasts, success: "Documento excluído.", { try await linked.deleteDocument(d.id) }) {
            list.loader.remove(id: d.id)
            ChangeFeed.shared.bump(.documents)
        }
    }
}

/// Linha do documento: ícone pelo tipo do arquivo, descrição, nome, tamanho e data.
private struct MatterDocumentRowView: View {
    let document: MatterDocumentRow
    let timeZone: TimeZone

    var body: some View {
        HStack(spacing: OSpace.md) {
            IconTile(icon: icon, tone: tone, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(document.description).font(.oCalloutMedium).foregroundStyle(Color.oText).lineLimit(2).multilineTextAlignment(.leading)
                if let detail {
                    Text(detail).font(.oFootnote).foregroundStyle(Color.oTextMuted).lineLimit(1).truncationMode(.middle)
                }
            }
            Spacer(minLength: 0)
            if document.shareWithClient == true {
                IconView(.users, size: 14).foregroundStyle(Color.oSuccess).accessibilityLabel("Compartilhado com o cliente")
            }
        }
        .padding(.vertical, OSpace.md)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var detail: String? {
        var parts: [String] = []
        if document.isLink {
            if let url = document.url { parts.append(url) }
        } else {
            if let name = document.fileName, name != document.description { parts.append(name) }
            if let size = document.sizeBytes, size > 0 { parts.append(BR.fileSize(size)) }
        }
        if let template = document.template { parts.append(template.title) }
        if let date = document.createdAt { parts.append(BR.date(date, timeZone: timeZone)) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var icon: OIcon {
        if document.isLink { return .link }
        if document.kind == "STANDARD" { return .fileSignature }
        let mime = document.mimeType ?? ""
        let name = (document.fileName ?? "").lowercased()
        if mime.contains("pdf") || name.hasSuffix(".pdf") { return .filePdf }
        if mime.hasPrefix("image/") { return .fileImage }
        if mime.contains("word") || name.hasSuffix(".docx") || name.hasSuffix(".doc") { return .fileWord }
        if mime.contains("sheet") || mime.contains("excel") || name.hasSuffix(".xlsx") || name.hasSuffix(".csv") { return .fileExcel }
        if mime.contains("zip") { return .fileZipper }
        return .fileAlt
    }

    private var tone: OTone {
        switch icon {
        case .filePdf: .danger
        case .fileWord, .link: .primary
        case .fileExcel: .success
        default: .neutral
        }
    }
}

// MARK: - Enviar arquivos

struct MatterUploadSheet: View {
    let matter: MatterDetail
    let onSaved: () -> Void
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var files: [PickedFile] = []
    @State private var description = ""
    @State private var responsible: String? = nil
    @State private var share = false
    @State private var runner = ActionRunner()
    @State private var localError: String? = nil

    init(matter: MatterDetail, onSaved: @escaping () -> Void) {
        self.matter = matter
        self.onSaved = onSaved
    }

    var body: some View {
        OFormSheet("Enviar arquivos", confirmTitle: "Enviar", isSaving: runner.isRunning, canConfirm: !files.isEmpty,
                   error: localError ?? runner.error?.userMessage) {
            Task { await save() }
        } content: {
            Text(matter.title).font(.oSubheadline).foregroundStyle(Color.oTextMuted)
            AttachmentPicker(files: $files, label: "Escolher arquivos")
            PickedFilesList(files: $files)
            OTextField("Descrição", text: $description, placeholder: files.count == 1 ? files[0].name : "Descrição dos documentos",
                       help: "Sem descrição, cada documento leva o nome do arquivo.", error: runner.message(for: "description"),
                       identifier: "matter.upload.description")
            OMemberField("Responsável", selection: $responsible)
            OToggleRow("Compartilhar com o cliente", subtitle: "O documento aparece no portal do cliente.", isOn: $share)
        }
        .task { if responsible == nil { responsible = session.me?.user.id } }
    }

    private func save() async {
        guard !files.isEmpty else {
            localError = "Escolha ao menos um arquivo."
            return
        }
        localError = nil
        let linked = MattersLinkedService(client: session.client)
        let text = description.nilIfBlank ?? (files.count == 1 ? files[0].name : "")
        var form = MattersLinkedService.uploadForm(description: text, matterId: matter.id, contactId: matter.mainClient?.contactId,
                                                   responsibleId: responsible, shareWithClient: share)
        form.addFiles("files", files)
        let body = form
        let count = files.count
        let ok = await runner.run { _ in _ = try await linked.uploadDocuments(body) }
        guard ok else { return }
        toasts.success(count == 1 ? "Documento enviado." : "\(count) documentos enviados.")
        onSaved()
        dismiss()
    }
}

// MARK: - Link

struct MatterLinkSheet: View {
    let matter: MatterDetail
    let onSaved: () -> Void
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var url = ""
    @State private var description = ""
    @State private var responsible: String? = nil
    @State private var share = false
    @State private var runner = ActionRunner()
    @State private var localError: String? = nil

    init(matter: MatterDetail, onSaved: @escaping () -> Void) {
        self.matter = matter
        self.onSaved = onSaved
    }

    var body: some View {
        OFormSheet("Adicionar link", isSaving: runner.isRunning, error: localError ?? runner.error?.userMessage) {
            Task { await save() }
        } content: {
            OTextField("Endereço (URL)", text: $url, placeholder: "https://", required: true, error: runner.message(for: "url"),
                       keyboard: .URL, autocapitalization: .never, identifier: "matter.link.url")
            OTextField("Descrição", text: $description, placeholder: "Descrição do link", required: true,
                       error: runner.message(for: "description"), identifier: "matter.link.description")
            OMemberField("Responsável", selection: $responsible)
            OToggleRow("Compartilhar com o cliente", isOn: $share)
        }
        .task { if responsible == nil { responsible = session.me?.user.id } }
    }

    private func save() async {
        let u = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard u.lowercased().hasPrefix("http://") || u.lowercased().hasPrefix("https://"), !u.contains(" ") else {
            localError = "Informe um endereço que comece com https://."
            return
        }
        guard let d = description.nilIfBlank else {
            localError = "Informe a descrição do link."
            return
        }
        localError = nil
        let linked = MattersLinkedService(client: session.client)
        let id = matter.id
        let r = responsible
        let s = share
        let ok = await runner.run { _ in _ = try await linked.createLink(url: u, description: d, matterId: id, responsibleId: r, shareWithClient: s) }
        guard ok else { return }
        toasts.success("Link adicionado.")
        onSaved()
        dismiss()
    }
}

// MARK: - Gerar documento

struct MatterGenerateSheet: View {
    let matter: MatterDetail
    let onSaved: () -> Void
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var templates: [MatterDocumentTemplate] = []
    @State private var pdfAvailable = false
    @State private var loading = true
    @State private var loadError: Error? = nil
    @State private var templateId: String? = nil
    @State private var title = ""
    @State private var format = "DOCX"
    @State private var contactId: String? = nil
    @State private var responsible: String? = nil
    @State private var values: [String: String] = [:]
    @State private var runner = ActionRunner()
    @State private var localError: String? = nil

    init(matter: MatterDetail, onSaved: @escaping () -> Void) {
        self.matter = matter
        self.onSaved = onSaved
    }

    private var template: MatterDocumentTemplate? { templates.first { $0.id == templateId } }

    private var clients: [MatterParty] {
        var seen = Set<String>()
        return matter.parties.filter { $0.isClient && seen.insert($0.contactId).inserted }
    }

    var body: some View {
        OFormSheet("Gerar documento", confirmTitle: "Gerar", isSaving: runner.isRunning, canConfirm: templateId != nil,
                   error: localError ?? runner.error?.userMessage) {
            Task { await save() }
        } content: {
            if loading {
                OLoadingView(message: "Carregando modelos…").frame(height: 160)
            } else if let loadError {
                OErrorState(error: loadError) { await load() }.frame(minHeight: 240)
            } else if templates.isEmpty {
                OEmptyState(icon: .fileSignature, title: "Nenhum modelo cadastrado", message: "Cadastre modelos em Documentos no Orvya web.")
                    .frame(minHeight: 240)
            } else {
                fields
            }
        }
        .task { await load() }
        .onChange(of: templateId) { _, _ in
            if let template { title = template.title }
            values = [:]
            if template?.isWord == false { format = pdfAvailable ? "PDF" : "DOCX" }
        }
    }

    @ViewBuilder
    private var fields: some View {
        OSelectField("Modelo", selection: $templateId, options: templates.map { (Optional($0.id), $0.title) }, required: true)
        OTextField("Título do documento", text: $title, required: true, error: runner.message(for: "title"), identifier: "matter.generate.title")
        if pdfAvailable {
            OSelectField("Formato", selection: $format, options: [("DOCX", "Word (DOCX)"), ("PDF", "PDF")])
        }
        if clients.count > 1 {
            OSelectField("Cliente", selection: $contactId, options: clients.map { (Optional($0.contactId), $0.contactName) })
        }
        OMemberField("Responsável", selection: $responsible, allowsNone: false, required: true)
        if let vars = template?.customVariables, !vars.isEmpty {
            OFormSection("Campos do modelo") {
                ForEach(vars) { v in
                    OTextField(v.label, text: Binding(get: { values[v.name] ?? "" }, set: { values[v.name] = $0 }))
                }
            }
        }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        let linked = MattersLinkedService(client: session.client)
        do {
            templates = try await linked.templates()
            pdfAvailable = (try? await linked.templateCapabilities().pdfAvailable) ?? false
            loadError = nil
            if responsible == nil { responsible = session.me?.user.id }
            if contactId == nil { contactId = matter.mainClient?.contactId }
        } catch {
            loadError = error
        }
    }

    private func save() async {
        guard let templateId else {
            localError = "Escolha o modelo."
            return
        }
        guard let name = title.nilIfBlank else {
            localError = "Informe o título do documento."
            return
        }
        guard let responsible else {
            localError = "Selecione o responsável."
            return
        }
        localError = nil
        let input = MatterGenerateDocumentInput(templateId: templateId, title: name, matterId: matter.id, contactId: contactId,
                                                responsibleId: responsible, format: format, customValues: values)
        let linked = MattersLinkedService(client: session.client)
        let ok = await runner.run { _ in _ = try await linked.generateDocument(input) }
        guard ok else { return }
        toasts.success("Documento gerado.")
        onSaved()
        dismiss()
    }
}
