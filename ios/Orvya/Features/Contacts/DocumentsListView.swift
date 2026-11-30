import OrvyaKit
import SwiftUI

@MainActor
@Observable
private final class DocumentsListModel {
    var filters = DocumentFilters()
    var clientFilter: SuggestOption?
    var linkFilter: SuggestOption?
    @ObservationIgnored private var service: DocumentsService?
    @ObservationIgnored private(set) var loader: PagedLoader<DocumentRecord>!

    init() {
        loader = PagedLoader { [weak self] cursor in
            guard let self, let service = self.service else { throw APIError.cancelled }
            return try await service.list(self.filters, cursor: cursor)
        }
    }

    func configure(_ client: APIClient) {
        if service == nil { service = DocumentsService(client: client) }
    }
}

/// Abre um documento: link no navegador; arquivo ou documento padrão no Quick Look (com compartilhar e salvar).
@MainActor
enum DocumentsOpener {
    static func open(_ d: DocumentRecord, service: DocumentsService, previewer: FilePreviewer, toasts: ToastCenter, openURL: OpenURLAction) async {
        if d.isLink {
            if let url = d.linkURL { openURL(url) } else { toasts.error("Link inválido.") }
            return
        }
        await previewer.open({ try await service.file(for: d) }, toasts: toasts)
    }
}

/// Documentos (`/app/documents`): busca, ordenação, filtros, abrir/baixar, editar, excluir e ações em lote.
struct DocumentsListView: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.openURL) private var openURL

    @State private var model = DocumentsListModel()
    @State private var members: [MemberLookup] = []
    @State private var editMode: EditMode = .inactive
    @State private var selection = Set<String>()
    @State private var showFilters = false
    @State private var formMode: DocumentsFormRequest?
    @State private var showGenerate = false
    @State private var deleting: DocumentRecord?
    @State private var confirmBatchDelete = false
    @State private var showResponsible = false
    @State private var batchRunning = false
    @State private var selectingAll = false
    @State private var shareFiles: DocumentsShareFiles?
    @State private var showTemplates = false
    @State private var appeared = false
    @State private var previewer = FilePreviewer()

    private var loader: PagedLoader<DocumentRecord> { model.loader }
    private var readOnly: Bool { session.contactsReadOnly }
    private var service: DocumentsService { DocumentsService(client: session.client) }

    var body: some View {
        content
            .navigationTitle("Documentos")
            .orvyaSearch(text: $model.filters.q, prompt: "Buscar documentos")
            .environment(\.editMode, $editMode)
            .hidesTabBar(editMode.isEditing)
            .toolbar { toolbar }
            .task(id: model.filters) {
                model.configure(session.client)
                if loader.loadedOnce { try? await Task.sleep(nanoseconds: 350_000_000) }
                guard !Task.isCancelled else { return }
                selection = []
                await loader.reload()
            }
            .task {
                if members.isEmpty { members = (try? await LookupService(client: session.client).members()) ?? [] }
            }
            .sheet(isPresented: $showFilters) {
                DocumentsFiltersSheet(filters: $model.filters, client: $model.clientFilter, link: $model.linkFilter, members: members)
            }
            .sheet(item: $formMode) { request in
                DocumentFormSheet(mode: request.mode) { Task { await loader.reload() } }
            }
            .sheet(isPresented: $showGenerate) {
                DocumentGenerateSheet { _ in Task { await loader.reload() } }
            }
            .sheet(isPresented: $showResponsible) {
                DocumentsResponsibleSheet(count: selection.count) { responsibleId in
                    Task { await runBatch(.responsible, responsibleId: responsibleId) }
                }
            }
            .sheet(item: $shareFiles) { files in
                DocumentsShareSheet(files: files)
            }
            .confirmDelete("Deseja excluir este documento?", message: deleting?.description,
                           isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
                if let d = deleting { Task { await delete(d) } }
            }
            .confirmationDialog("Excluir \(ContactsPlural.documents(selection.count))?", isPresented: $confirmBatchDelete, titleVisibility: .visible) {
                Button("Excluir", role: .destructive) { Task { await runBatch(.delete) } }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Os documentos selecionados serão excluídos. Esta ação não pode ser desfeita.")
            }
            .navigationDestination(isPresented: $showTemplates) { DocumentTemplatesView() }
            .filePreview(previewer)
            .onAppear {
                if appeared, loader.loadedOnce { Task { await loader.reload() } }
                appeared = true
            }
    }

    private func memberName(_ id: String?) -> String? {
        guard let id else { return nil }
        return members.first { $0.userId == id }?.name
    }

    @ViewBuilder
    private var content: some View {
        if !loader.loadedOnce && loader.isLoading {
            LoadingStateView()
        } else if let error = loader.error, loader.items.isEmpty {
            ErrorStateView(error: error) { await loader.reload() }
        } else if loader.loadedOnce, loader.items.isEmpty, !model.filters.isFiltering {
            OrvyaUnavailableView {
                Label("Crie, padronize e gerencie seus documentos", systemImage: "doc.on.doc")
            } description: {
                Text("Envie arquivos e gere documentos a partir de modelos.")
            } actions: {
                if !readOnly {
                    VStack(spacing: 10) {
                        Button("Enviar documento") { formMode = DocumentsFormRequest(mode: .upload) }
                            .buttonStyle(.orvyaPrimary)
                        Button("Gerar documento") { showGenerate = true }
                            .buttonStyle(.orvyaSecondary)
                    }
                    .frame(maxWidth: 280)
                }
            }
            .background(Color.orvyaCanvas)
        } else {
            List(selection: $selection) {
                Group {
                    if model.filters.isFiltering || editMode.isEditing {
                        Section {
                            HStack {
                                Text(countText)
                                    .font(.orvya(.footnote)).foregroundStyle(.secondary)
                                Spacer()
                                if model.filters.isFiltering {
                                    Button("Limpar filtros") {
                                        let sort = model.filters.sort
                                        model.filters = DocumentFilters()
                                        model.filters.sort = sort
                                        model.clientFilter = nil
                                        model.linkFilter = nil
                                    }
                                    .font(.orvya(.footnote))
                                    .buttonStyle(.borderless)
                                }
                            }
                        }
                    }
                    if loader.items.isEmpty {
                        EmptyStateView(title: "Nenhum documento encontrado", systemImage: "magnifyingglass").listRowSeparator(.hidden)
                    }
                    ForEach(loader.items) { d in
                        NavigationLink(value: AppRoute.document(id: d.id)) {
                            DocumentRow(document: d, responsible: memberName(d.responsibleId), timeZone: session.me?.timeZone ?? .saoPaulo)
                        }
                        .tag(d.id)
                        .accessibilityIdentifier("documents.row.\(d.id)")
                        .task { await loader.loadMoreIfNeeded(current: d) }
                        .swipeActions(edge: .leading) {
                            Button { Task { await open(d) } } label: { Label(d.isLink ? "Abrir link" : "Abrir", systemImage: d.isLink ? "safari" : "eye") }
                                .tint(Color.brandPrimary)
                        }
                        .swipeActions(edge: .trailing) {
                            if !readOnly, d.canEdit {
                                Button(role: .destructive) { deleting = d } label: { Label("Excluir", systemImage: OrvyaIcon.delete) }
                                Button { formMode = DocumentsFormRequest(mode: .edit(id: d.id)) } label: { Label("Editar", systemImage: OrvyaIcon.edit) }
                                    .tint(Color.brandPrimary)
                            }
                        }
                        .contextMenu { rowMenu(d) }
                    }
                    if loader.isLoadingMore {
                        HStack { Spacer(); ProgressView(); Spacer() }.listRowSeparator(.hidden)
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .listStyle(.plain)
            // A pesquisa do cabeçalho abre o teclado; rolar os resultados o fecha.
            .scrollDismissesKeyboard(.immediately)
            .refreshable { await loader.reload() }
            .accessibilityIdentifier("documents.lista")
        }
    }

    private var countText: String {
        if editMode.isEditing {
            if selection.isEmpty { return "Toque para selecionar" }
            return "\(ContactsPlural.documents(selection.count)) \(selection.count == 1 ? "selecionado" : "selecionados")"
        }
        return ContactsPlural.documents(loader.total ?? loader.items.count)
    }

    @ViewBuilder
    private func rowMenu(_ d: DocumentRecord) -> some View {
        Button { Task { await open(d) } } label: { Label(d.isLink ? "Abrir link" : "Abrir", systemImage: d.isLink ? "safari" : "eye") }
        if d.isStandardHTML {
            Button {
                let svc = service
                Task { await previewer.open({ try await svc.export(d.id, format: "docx", fallbackName: d.description) }, toasts: toasts) }
            } label: { Label("Baixar DOCX", systemImage: "arrow.down.doc") }
        }
        if !readOnly, d.canEdit {
            Button { formMode = DocumentsFormRequest(mode: .edit(id: d.id)) } label: { Label("Editar", systemImage: OrvyaIcon.edit) }
            Button { Task { await setShared(d, !d.shareWithClient) } } label: {
                Label(d.shareWithClient ? "Ocultar do cliente" : "Compartilhar com o cliente", systemImage: d.shareWithClient ? "eye.slash" : "person.crop.circle.badge.checkmark")
            }
            Button(role: .destructive) { deleting = d } label: { DestructiveLabel("Excluir", systemImage: OrvyaIcon.delete) }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) { Group {
            if editMode.isEditing {
                Button("OK") { editMode = .inactive; selection = [] }
            } else {
                Menu {
                    Picker("Ordenação", selection: $model.filters.sort) {
                        ForEach(DocumentSort.allCases, id: \.self) { s in Text(s.label).tag(s) }
                    }
                    Button { showFilters = true } label: { Label("Filtros", systemImage: OrvyaIcon.filter) }
                        .accessibilityIdentifier("documents.filtros")
                    Button { showTemplates = true } label: { Label("Modelos", systemImage: "square.grid.2x2") }
                        .accessibilityIdentifier("documents.modelos")
                } label: {
                    Label("Opções", systemImage: OrvyaIcon.more)
                }
                .accessibilityIdentifier("documents.opcoes")
                Menu {
                    if !readOnly {
                        Button { formMode = DocumentsFormRequest(mode: .upload) } label: { Label("Enviar documento", systemImage: "doc.badge.plus") }
                            .accessibilityIdentifier("documents.enviar")
                        Button { formMode = DocumentsFormRequest(mode: .link) } label: { Label("Adicionar link", systemImage: "link.badge.plus") }
                            .accessibilityIdentifier("documents.link")
                        Button { showGenerate = true } label: { Label("Gerar documento", systemImage: "doc.text") }
                            .accessibilityIdentifier("documents.gerarMenu")
                    }
                    if !loader.items.isEmpty {
                        Divider()
                        Button { editMode = .active } label: { Label("Selecionar", systemImage: OrvyaIcon.select) }
                    }
                } label: {
                    Label("Novo documento", systemImage: "plus")
                }
                .accessibilityIdentifier("documents.novo")
            }
        }.orvyaHeaderTint() }
        if editMode.isEditing {
            ToolbarItemGroup(placement: .bottomBar) {
                Button(selectingAll ? "Selecionando…" : "Todos os resultados") { Task { await selectAll() } }
                    .disabled(selectingAll || batchRunning)
                Spacer()
                Menu {
                    Button { Task { await downloadSelected() } } label: { Label("Baixar arquivos", systemImage: "square.and.arrow.down") }
                    if !readOnly {
                        Button { showResponsible = true } label: { Label("Alterar responsável", systemImage: OrvyaIcon.responsible) }
                        Button { Task { await runBatch(.share) } } label: { Label("Compartilhar com clientes", systemImage: "person.crop.circle.badge.checkmark") }
                        Button { Task { await runBatch(.unshare) } } label: { Label("Ocultar dos clientes", systemImage: "eye.slash") }
                        Divider()
                        Button(role: .destructive) { confirmBatchDelete = true } label: { DestructiveLabel("Excluir", systemImage: OrvyaIcon.delete) }
                    }
                } label: {
                    Text(batchRunning ? "Processando…" : "Ações (\(selection.count))")
                }
                .disabled(selection.isEmpty || batchRunning)
                .accessibilityIdentifier("documents.acoesLote")
            }
        }
    }

    // MARK: Ações

    private func open(_ d: DocumentRecord) async {
        await DocumentsOpener.open(d, service: service, previewer: previewer, toasts: toasts, openURL: openURL)
    }

    private func delete(_ d: DocumentRecord) async {
        deleting = nil
        do {
            try await service.delete(d.id)
            loader.remove(id: d.id)
            toasts.success("O documento foi excluído.")
        } catch {
            toasts.error(error)
        }
    }

    private func setShared(_ d: DocumentRecord, _ shared: Bool) async {
        do {
            let updated = try await service.update(d.id, DocumentUpdate(shareWithClient: shared))
            loader.replace(updated)
            toasts.success(shared ? "Documento compartilhado com o cliente." : "Documento ocultado do cliente.")
        } catch {
            toasts.error(error)
        }
    }

    private func selectAll() async {
        selectingAll = true
        defer { selectingAll = false }
        do {
            selection = Set(try await service.all(model.filters).map(\.id))
        } catch {
            toasts.error(error)
        }
    }

    private func runBatch(_ action: DocumentBatchAction, responsibleId: String? = nil) async {
        guard !selection.isEmpty, !batchRunning else { return }
        batchRunning = true
        defer { batchRunning = false }
        let ids = Array(selection)
        do {
            let r = try await service.batchAll(ids: ids, action: action, responsibleId: responsibleId)
            selection = Set(r.failed)
            if selection.isEmpty { editMode = .inactive }
            await loader.reload()
            let done: (one: String, many: String, verb: String) = switch action {
            case .delete: (one: "excluído", many: "excluídos", verb: "excluído")
            case .responsible: (one: "atualizado", many: "atualizados", verb: "alterado")
            case .share: (one: "compartilhado", many: "compartilhados", verb: "alterado")
            case .unshare: (one: "ocultado", many: "ocultados", verb: "alterado")
            }
            ContactsBatchMessage.show(ok: r.updated.count, failed: r.failed.count, total: ids.count, noun: ContactsPlural.documents, done: done,
                                      detail: r.failed.isEmpty ? nil : "Verifique suas permissões. Os que falharam permanecem selecionados.", toasts: toasts)
        } catch {
            toasts.error(error)
        }
    }

    /// "Baixar arquivos": baixa um a um (links são ignorados) e oferece compartilhar ou salvar em Arquivos.
    private func downloadSelected() async {
        guard !batchRunning else { return }
        batchRunning = true
        defer { batchRunning = false }
        let svc = service
        let known = Dictionary(loader.items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var urls: [URL] = []
        var links = 0
        var failed = 0
        var firstError: String?
        for id in Array(selection) {
            do {
                let d: DocumentRecord
                if let cached = known[id] { d = cached } else { d = try await svc.get(id) }
                if d.isLink { links += 1; continue }
                let file = try await svc.file(for: d)
                urls.append(try TemporaryFiles.write(file))
            } catch {
                failed += 1
                if firstError == nil { firstError = (error as? APIError)?.userMessage ?? APIError.genericMessage }
            }
        }
        let linksNote = links > 0 ? " \(links) link(s) ignorado(s). Abra os links em seus registros." : ""
        if urls.isEmpty {
            if failed > 0 { toasts.error((failed == 1 ? "Não foi possível baixar o arquivo." : "Não foi possível baixar os \(failed) arquivos.") + " " + (firstError ?? "")) }
            else { toasts.info("Nenhum arquivo para baixar." + linksNote) }
            return
        }
        if failed > 0 {
            toasts.error("\(urls.count) de \(urls.count + failed) arquivos baixados. \(failed) não \(failed == 1 ? "pôde ser baixado" : "puderam ser baixados").")
        } else {
            toasts.success("\(urls.count) \(urls.count == 1 ? "arquivo baixado" : "arquivos baixados") com sucesso." + linksNote)
        }
        shareFiles = DocumentsShareFiles(urls: urls)
    }
}

struct DocumentsFormRequest: Identifiable {
    let id = UUID()
    let mode: DocumentFormSheet.Mode
}

struct DocumentsShareFiles: Identifiable {
    let id = UUID()
    let urls: [URL]
}

/// Arquivos baixados em lote: compartilhar, salvar em Arquivos ou enviar por outro app.
private struct DocumentsShareSheet: View {
    let files: DocumentsShareFiles
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Group {
                    Section {
                        ShareLink(items: files.urls) {
                            Label("Compartilhar ou salvar \(files.urls.count == 1 ? "o arquivo" : "os \(files.urls.count) arquivos")", systemImage: "square.and.arrow.up")
                        }
                    }
                    Section("Arquivos") {
                        ForEach(files.urls, id: \.self) { url in
                            Label(url.lastPathComponent, systemImage: "doc")
                        }
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .navigationTitle("Arquivos baixados")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Group { Button("OK") { dismiss() } }.orvyaHeaderTint() } }
        }
        .presentationDetents([.medium, .large])
    }
}

/// "Alterar responsável" do lote.
private struct DocumentsResponsibleSheet: View {
    let count: Int
    let onApply: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var responsibleId: String?

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        ContactsMemberSelect(title: "Novo responsável", selection: $responsibleId, noneLabel: "Escolha o responsável")
                    } footer: {
                        Text("\(ContactsPlural.documents(count)) \(count == 1 ? "selecionado" : "selecionados").")
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .navigationTitle("Alterar responsável")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Cancelar") { dismiss() } }.orvyaHeaderTint() }
            }
            .orvyaBottomAction("Alterar responsável", isEnabled: responsibleId != nil, identifier: "documents.responsavel.aplicar") {
                if let responsibleId { onApply(responsibleId) }
                dismiss()
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Linha da lista: tipo, descrição, arquivo/link/modelo, vínculos, responsável e última edição.
struct DocumentRow: View {
    let document: DocumentRecord
    let responsible: String?
    let timeZone: TimeZone

    private var icon: String {
        let d = document
        if d.isLink { return "link" }
        if d.isStandardHTML { return "doc.text" }
        if d.isPDF { return "doc.richtext" }
        if d.mimeType?.hasPrefix("image/") == true { return "photo" }
        return "doc"
    }

    var body: some View {
        let d = document
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(Color.brandPrimary)
                .frame(width: 28)
                .accessibilityLabel(d.kindLabel)
            VStack(alignment: .leading, spacing: 3) {
                Text(d.description).font(.orvya(.body, weight: .semibold)).lineLimit(2)
                if !d.subtitle.isEmpty {
                    Text(d.subtitle).font(.orvya(.caption)).foregroundStyle(.secondary).lineLimit(1)
                }
                let link = d.matter?.title ?? d.consultation?.subject
                if link != nil || d.contact != nil {
                    Text([link, d.contact?.name].compactMap { $0 }.joined(separator: " · "))
                        .font(.orvya(.caption)).foregroundStyle(.secondary).lineLimit(1)
                }
                HStack(spacing: 6) {
                    Text([responsible, d.updatedAt.map { BR.date($0, timeZone: timeZone) }].compactMap { $0 }.joined(separator: " · "))
                    if d.shareWithClient { StatusBadge(text: "Compartilhado", tone: .info) }
                }
                .font(.orvya(.caption))
                .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Filtros: período (criados/atualizados entre), responsável, cliente, processo ou atendimento e origem.
private struct DocumentsFiltersSheet: View {
    @Binding var filters: DocumentFilters
    @Binding var client: SuggestOption?
    @Binding var link: SuggestOption?
    let members: [MemberLookup]
    @Environment(\.dismiss) private var dismiss
    @State private var draft = DocumentFilters()
    @State private var draftClient: SuggestOption?
    @State private var draftLink: SuggestOption?

    /// "De" depois de "Até": o "Aplicar filtros" fica desabilitado e o aviso explica por quê.
    private var invalidRange: Bool {
        if let f = draft.from, let t = draft.to { return f > t }
        return false
    }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        Picker("Tipo de período", selection: $draft.period) {
                            Text("Criados entre").tag(DocumentFilters.Period.created)
                            Text("Atualizados entre").tag(DocumentFilters.Period.updated)
                        }
                        ContactsOptionalDateField(title: "De", date: $draft.from)
                        ContactsOptionalDateField(title: "Até", date: $draft.to)
                    } header: {
                        Text("Período")
                    } footer: {
                        if invalidRange {
                            Text("A data inicial precisa ser anterior à final.").foregroundStyle(Color.statusDanger)
                        }
                    }
                    Section {
                        Picker("Responsável", selection: $draft.responsibleId) {
                            Text("Todos os responsáveis").tag("")
                            ForEach(members) { m in Text(m.name).tag(m.userId) }
                        }
                        EntityPicker(title: "Cliente", type: .contact, selection: $draftClient, placeholder: "Todos os clientes")
                        EntityPicker(title: "Processo ou atendimento", type: .matterOrConsultation, selection: $draftLink, placeholder: "Todos")
                        Picker("Origem", selection: $draft.kind) {
                            Text("Todas as origens").tag("")
                            ForEach(ContactsOption.list(DocumentLabels.kinds)) { Text($0.label).tag($0.value) }
                        }
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .navigationTitle("Filtros dos documentos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Cancelar") { dismiss() } }.orvyaHeaderTint() }
            }
            // "Limpar" e "Aplicar filtros" fixos embaixo, lado a lado.
            .orvyaBottomBar {
                Button("Limpar") {
                    draft = DocumentFilters()
                    draftClient = nil
                    draftLink = nil
                }
                .buttonStyle(.orvyaSecondary)
                .accessibilityIdentifier("documents.filtros.limpar")
                Button("Aplicar filtros") {
                    var next = draft
                    next.q = filters.q
                    next.sort = filters.sort
                    next.contactId = draftClient?.id
                    next.matterId = draftLink?.kind == "CONSULTATION" ? nil : draftLink?.id
                    next.consultationId = draftLink?.kind == "CONSULTATION" ? draftLink?.id : nil
                    filters = next
                    client = draftClient
                    link = draftLink
                    dismiss()
                }
                .buttonStyle(.orvyaPrimary)
                .disabled(invalidRange)
                .accessibilityIdentifier("documents.filtros.aplicar")
            }
            .onAppear {
                draft = filters
                draftClient = client
                draftLink = link
            }
        }
    }
}
