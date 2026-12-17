import OrvyaKit
import SwiftUI

/// Documentos (`/app/documents`): busca, tipo, filtros (período, responsável, cliente, processo ou atendimento,
/// origem), ordenação por edição, abrir no Quick Look, enviar arquivos, gerar de modelo, links, modelos e ações em lote.
struct DocumentsScreen: View {
    @Environment(SessionStore.self) private var session
    @State private var model: DocLibListModel?

    var body: some View {
        Group {
            if let model {
                DocLibListView(model: model)
            } else {
                OLoadingView()
            }
        }
        .task { if model == nil { model = DocLibListModel(client: session.client) } }
    }
}

/// Estado da lista: filtros, vínculos escolhidos nos filtros e o carregador por cursor.
@MainActor
@Observable
final class DocLibListModel {
    var filters = DocumentFilters()
    /// Rótulos dos filtros por vínculo (as fichas mostram o nome).
    var contactFilter: PickedEntity?
    var matterFilter: PickedEntity?
    var consultationFilter: PickedEntity?
    let service: DocumentsService
    @ObservationIgnored private(set) var loader: PagedLoader<DocumentRecord>!

    init(client: APIClient) {
        service = DocumentsService(client: client)
        loader = PagedLoader { [weak self] cursor in
            guard let self else { throw APIError.cancelled }
            return try await self.service.list(self.filters, cursor: cursor)
        }
    }

    /// Filtros do painel (sem busca, tipo e ordenação), para o contador do botão.
    var panelFilterCount: Int {
        var n = 0
        if !filters.responsibleId.isEmpty { n += 1 }
        if filters.contactId != nil { n += 1 }
        if filters.matterId != nil || filters.consultationId != nil { n += 1 }
        if filters.from != nil || filters.to != nil { n += 1 }
        return n
    }

    func clearFilters() {
        let sort = filters.sort
        filters = DocumentFilters()
        filters.sort = sort
        contactFilter = nil
        matterFilter = nil
        consultationFilter = nil
    }
}

private enum DocLibFormRequest: Identifiable {
    case upload
    case link
    case generate
    case edit(String)

    var id: String {
        switch self {
        case .upload: "upload"
        case .link: "link"
        case .generate: "generate"
        case let .edit(id): "edit-\(id)"
        }
    }
}

private struct DocLibListView: View {
    @Bindable var model: DocLibListModel
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(AppRouter.self) private var router
    @Environment(\.openURL) private var openURL

    @State private var members: [MemberLookup] = []
    @State private var selecting = false
    @State private var selection = Set<String>()
    @State private var showFilters = false
    @State private var showTemplates = false
    @State private var form: DocLibFormRequest?
    @State private var deleting: DocumentRecord?
    @State private var confirmBatchDelete = false
    @State private var showResponsible = false
    @State private var batchRunning = false
    @State private var selectingAll = false
    @State private var shareFiles: DocLibShareFiles?
    @State private var signing: SigComposeSeed?
    @State private var previewer = FilePreviewer()

    private var loader: PagedLoader<DocumentRecord> { model.loader }
    private var readOnly: Bool { session.me?.isReadOnly == true }
    private var timeZone: TimeZone { session.me?.timeZone ?? .current }
    private var odsignEnabled: Bool { session.me?.flag("odsign") == true }
    private var showsEmptyIntro: Bool {
        loader.loadedOnce && loader.items.isEmpty && loader.error == nil && !model.filters.isFiltering
    }

    var body: some View {
        base
            .sheet(isPresented: $showFilters) {
                DocLibFiltersSheet(model: model, members: members)
            }
            .sheet(item: $form) { request in formSheet(request) }
            .sheet(isPresented: $showResponsible) {
                DocLibResponsibleSheet(count: selection.count) { responsibleId in
                    Task { await runBatch(.responsible, responsibleId: responsibleId) }
                }
            }
            .sheet(item: $shareFiles) { files in DocLibShareSheet(files: files) }
            .sheet(item: $signing) { seed in
                EnvelopeComposeSheet(seed: seed) { id in router.push(.envelope(id: id)) }
            }
    }

    private var base: some View {
        content
            .toolbar { toolbar }
            .safeAreaInset(edge: .bottom) {
                if selecting { selectionBar }
            }
            .task(id: model.filters) {
                if loader.loadedOnce {
                    try? await Task.sleep(nanoseconds: 350_000_000)
                    guard !Task.isCancelled else { return }
                }
                selection = []
                await loader.reload()
            }
            .task { await MembersCache.shared.load(client: session.client) { members = $0 } }
            .onChange(of: ChangeFeed.shared.version(for: .documents)) { _, _ in
                Task { await loader.reload() }
            }
            .confirmationDialog("Deseja excluir este documento?", isPresented: isPresent($deleting), titleVisibility: .visible, presenting: deleting) { d in
                Button("Excluir", role: .destructive) { Task { await delete(d) } }
                Button("Cancelar", role: .cancel) {}
            } message: { d in
                Text(d.description)
            }
            .confirmationDialog("Excluir \(DocLibText.documents(selection.count))?", isPresented: $confirmBatchDelete, titleVisibility: .visible) {
                Button("Excluir", role: .destructive) { Task { await runBatch(.delete) } }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Os documentos selecionados serão excluídos. Esta ação não pode ser desfeita.")
            }
            .navigationDestination(isPresented: $showTemplates) { DocLibTemplatesScreen() }
            .filePreview(previewer)
    }

    // MARK: Conteúdo

    @ViewBuilder
    private var content: some View {
        if !loader.loadedOnce && loader.isLoading {
            VStack(spacing: 0) {
                header
                OSkeletonList()
                    .background(Color.oSurface, in: RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous))
                    .padding(.horizontal, OSpace.page)
                Spacer(minLength: 0)
            }
            .oScreenBackground()
        } else if let error = loader.error, loader.items.isEmpty {
            OErrorState(error: error) { await loader.reload() }
                .oScreenBackground()
        } else if showsEmptyIntro {
            OEmptyState(icon: .fileAlt, title: "Crie, padronize e gerencie seus documentos",
                        message: "Envie arquivos e gere documentos a partir de modelos.",
                        actionTitle: readOnly ? nil : "Enviar documento",
                        action: readOnly ? nil : { form = .upload })
                .overlay(alignment: .bottom) {
                    if !readOnly {
                        OButton("Gerar documento", icon: .fileEdit, variant: .ghost) { form = .generate }
                            .padding(.bottom, OSpace.xxxl)
                    }
                }
                .oScreenBackground()
                .accessibilityIdentifier("documents.empty")
        } else {
            list
        }
    }

    private var list: some View {
        List(selection: $selection) {
            Section {
                // Busca e filtros na largura toda, sobre o fundo cinza (fora dos cartões).
                header
                    .padding(.horizontal, -OSpace.page)
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .selectionDisabled()
            }
            if loader.items.isEmpty {
                OEmptyState(icon: .search, title: "Nenhum documento encontrado", message: "Tente outros termos ou limpe os filtros.",
                            actionTitle: "Limpar filtros", action: { model.clearFilters() })
                    .frame(minHeight: 320)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .selectionDisabled()
            } else {
                // Linhas num cartão branco arredondado, com divisórias finas.
                Section {
                    ForEach(loader.items) { d in
                        row(d)
                    }
                }
            }
            if loader.isLoadingMore {
                HStack { Spacer(); ProgressView(); Spacer() }
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .selectionDisabled()
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(OSpace.md)
        .contentMargins(.horizontal, OSpace.page, for: .scrollContent)
        .scrollContentBackground(.hidden)
        .background(Color.oCanvas)
        .environment(\.editMode, .constant(selecting ? .active : .inactive))
        .environment(\.defaultMinListRowHeight, 1)
        .scrollDismissesKeyboard(.immediately)
        .refreshable { await loader.reload() }
        .accessibilityIdentifier("documents.list")
    }

    private func row(_ d: DocumentRecord) -> some View {
        NavigationLink(value: AppRoute.document(id: d.id)) {
            DocLibRow(document: d, responsible: MembersCache.shared.name(for: d.responsibleId) ?? memberName(d.responsibleId), timeZone: timeZone)
        }
        .tag(d.id)
        .listRowInsets(EdgeInsets(top: 0, leading: OSpace.lg, bottom: 0, trailing: OSpace.lg))
        .listRowSeparatorTint(Color.oBorderSubtle)
        .listRowBackground(Color.oSurface)
        .accessibilityIdentifier("documents.row.\(d.id)")
        .task { await loader.loadMoreIfNeeded(current: d) }
        .swipeActions(edge: .leading) {
            Button { Task { await open(d) } } label: { Label(d.isLink ? "Abrir link" : "Abrir", icon: d.isLink ? .externalLink : .eye) }
                .tint(Color.oPrimary)
        }
        .swipeActions(edge: .trailing) {
            if !readOnly, d.canEdit {
                Button(role: .destructive) { deleting = d } label: { Label("Excluir", icon: .trashAlt) }
                Button { form = .edit(d.id) } label: { Label("Editar", icon: .edit) }
                    .tint(Color.oTextMuted)
            }
        }
        .contextMenu { rowMenu(d) }
    }

    private func memberName(_ id: String?) -> String? {
        guard let id else { return nil }
        return members.first { $0.userId == id }?.name
    }

    // MARK: Cabeçalho (busca, tipo e fichas de filtro)

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            OSearchField(text: $model.filters.q, placeholder: "Buscar documentos", identifier: "documents.search")
                .padding(.horizontal, OSpace.page)
                .padding(.top, OSpace.sm)
            chipsRow
            activeChips
            if model.filters.isFiltering || selecting {
                HStack {
                    Text(countText).font(.oFootnote).foregroundStyle(Color.oTextMuted)
                    Spacer()
                    if model.filters.isFiltering && !selecting {
                        OTextLink("Limpar filtros") { model.clearFilters() }
                            .font(.oFootnoteMedium)
                            .accessibilityIdentifier("documents.clearFilters")
                    }
                }
                .padding(.horizontal, OSpace.page)
                .padding(.bottom, OSpace.sm)
            }
        }
    }

    private static let kindOptions: [(String, String)] = [("", "Todos"), ("FILE", "Arquivos"), ("STANDARD", "Documentos padrão"), ("LINK", "Links")]

    /// Tipo (Todos, Arquivos, Documentos padrão, Links) e a ficha "Filtros" com a seta, que abre o painel de filtros.
    private var chipsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: OSpace.sm) {
                ForEach(Array(Self.kindOptions.enumerated()), id: \.offset) { _, option in
                    OChip(title: option.1, isSelected: model.filters.kind == option.0) { model.filters.kind = option.0 }
                }
                OChip(title: model.panelFilterCount > 0 ? "Filtros (\(model.panelFilterCount))" : "Filtros", icon: .filter,
                      isSelected: model.panelFilterCount > 0, showsChevron: true) { showFilters = true }
                    .accessibilityIdentifier("documents.filters.chip")
            }
            .padding(.horizontal, OSpace.page)
            .padding(.vertical, OSpace.sm)
        }
    }

    @ViewBuilder
    private var activeChips: some View {
        let chips = activeFilterChips
        if !chips.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: OSpace.sm) {
                    ForEach(Array(chips.enumerated()), id: \.offset) { _, chip in
                        OChip(title: chip.title, icon: .times, isSelected: true) { chip.remove() }
                            .accessibilityLabel("Remover filtro \(chip.title)")
                    }
                }
                .padding(.horizontal, OSpace.page)
                .padding(.bottom, OSpace.sm)
            }
        }
    }

    private var activeFilterChips: [(title: String, remove: () -> Void)] {
        var out: [(title: String, remove: () -> Void)] = []
        let f = model.filters
        if f.from != nil || f.to != nil {
            let what = f.period == .created ? "Criados" : "Atualizados"
            out.append((title: "\(what) \(periodText(f.from, f.to))", remove: { model.filters.from = nil; model.filters.to = nil }))
        }
        if !f.responsibleId.isEmpty {
            let name = memberName(f.responsibleId) ?? "Responsável"
            out.append((title: "Responsável: \(name)", remove: { model.filters.responsibleId = "" }))
        }
        if let c = model.contactFilter, f.contactId != nil {
            out.append((title: "Cliente: \(c.label)", remove: { model.filters.contactId = nil; model.contactFilter = nil }))
        }
        if let m = model.matterFilter, f.matterId != nil {
            out.append((title: "Processo: \(m.label)", remove: { model.filters.matterId = nil; model.matterFilter = nil }))
        }
        if let c = model.consultationFilter, f.consultationId != nil {
            out.append((title: "Atendimento: \(c.label)", remove: { model.filters.consultationId = nil; model.consultationFilter = nil }))
        }
        return out
    }

    private func periodText(_ from: LocalDate?, _ to: LocalDate?) -> String {
        if let from, let to { return "de \(BR.date(from)) a \(BR.date(to))" }
        if let from { return "a partir de \(BR.date(from))" }
        return "até \(BR.date(to))"
    }

    private var countText: String {
        if selecting {
            return selection.isEmpty ? "Toque para selecionar" : DocLibText.selected(selection.count)
        }
        return DocLibText.documents(loader.total ?? loader.items.count)
    }

    // MARK: Barra e menus

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            if selecting {
                Button("OK") {
                    selecting = false
                    selection = []
                }
                .font(.inter(16, .semibold))
                .accessibilityIdentifier("documents.select.done")
            } else {
                optionsMenu
            }
        }
    }

    private var optionsMenu: some View {
        Menu {
            if !readOnly {
                Section("Novo documento") {
                    Button { form = .upload } label: { Label("Enviar documento", icon: .fileUpload) }
                        .accessibilityIdentifier("documents.add.upload")
                    Button { form = .generate } label: { Label("Gerar documento", icon: .fileEdit) }
                        .accessibilityIdentifier("documents.add.generate")
                    Button { form = .link } label: { Label("Adicionar link", icon: .link) }
                        .accessibilityIdentifier("documents.add.link")
                }
            }
            Section("Ordenar") {
                Picker("Ordenar", selection: $model.filters.sort) {
                    ForEach(DocumentSort.allCases, id: \.self) { s in Text(s.label).tag(s) }
                }
            }
            Section {
                Button { showFilters = true } label: {
                    Label(model.panelFilterCount > 0 ? "Filtros (\(model.panelFilterCount))" : "Filtros", icon: .filter)
                }
                .accessibilityIdentifier("documents.filters")
                Button { showTemplates = true } label: { Label("Modelos", icon: .th) }
                    .accessibilityIdentifier("documents.templates")
                if !loader.items.isEmpty {
                    Button { selecting = true } label: { Label("Selecionar", icon: .checkSquare) }
                        .accessibilityIdentifier("documents.select")
                }
            }
        } label: {
            IconView(.ellipsisV, size: 20).foregroundStyle(Color.oText).frame(width: 36, height: 36).contentShape(Rectangle())
        }
        .accessibilityLabel("Opções dos documentos")
        .accessibilityIdentifier("documents.options")
    }

    @ViewBuilder
    private func rowMenu(_ d: DocumentRecord) -> some View {
        Button { Task { await open(d) } } label: { Label(d.isLink ? "Abrir link" : "Abrir", icon: d.isLink ? .externalLink : .eye) }
        if !d.isLink {
            Button { Task { await share(d) } } label: { Label("Compartilhar", icon: .shareAlt) }
        }
        if d.isStandardHTML {
            Button {
                Task { await DocLibOpener.exportDocx(d, service: model.service, previewer: previewer, toasts: toasts) }
            } label: { Label("Baixar DOCX", icon: .fileWord) }
        }
        if !readOnly, odsignEnabled, !d.isLink {
            Button { signing = SigComposeSeed(document: d) } label: { Label("Enviar para assinatura", icon: .signature) }
        }
        if !readOnly, d.canEdit {
            Divider()
            Button { form = .edit(d.id) } label: { Label("Editar", icon: .edit) }
            Button { Task { await setShared(d, !d.shareWithClient) } } label: {
                Label(d.shareWithClient ? "Ocultar do cliente" : "Compartilhar com o cliente", icon: d.shareWithClient ? .eyeSlash : .userCheck)
            }
            Button(role: .destructive) { deleting = d } label: { Label("Excluir", icon: .trashAlt) }
        }
    }

    private var selectionBar: some View {
        HStack(spacing: OSpace.md) {
            Button(selectingAll ? "Selecionando…" : "Todos os resultados") { Task { await selectAll() } }
                .font(.oSubheadlineMedium)
                .foregroundStyle(Color.oPrimaryText)
                .disabled(selectingAll || batchRunning)
            Spacer()
            Menu {
                Button { Task { await downloadSelected() } } label: { Label("Baixar arquivos", icon: .download) }
                if !readOnly {
                    Button { showResponsible = true } label: { Label("Alterar responsável", icon: .user) }
                    Button { Task { await runBatch(.share) } } label: { Label("Compartilhar com clientes", icon: .shareAlt) }
                    Button { Task { await runBatch(.unshare) } } label: { Label("Ocultar dos clientes", icon: .eyeSlash) }
                    Divider()
                    Button(role: .destructive) { confirmBatchDelete = true } label: { Label("Excluir", icon: .trashAlt) }
                }
            } label: {
                HStack(spacing: 6) {
                    if batchRunning { ProgressView().controlSize(.small).tint(Color.oOnPrimary) }
                    Text(batchRunning ? "Processando" : "Ações (\(selection.count))")
                }
                .oButtonText()
                .foregroundStyle(Color.oOnPrimary)
                .padding(.horizontal, 20)
                .frame(minHeight: OSize.control)
                .background(Capsule().fill(Color.oPrimary))
            }
            .disabled(selection.isEmpty || batchRunning)
            .accessibilityIdentifier("documents.batch")
        }
        .padding(.horizontal, OSpace.page)
        .padding(.vertical, OSpace.sm)
        .background {
            Color.oSurface.ignoresSafeArea(edges: .bottom)
        }
        .overlay(alignment: .top) { ODivider() }
    }

    @ViewBuilder
    private func formSheet(_ request: DocLibFormRequest) -> some View {
        switch request {
        case .upload: DocLibFormSheet(mode: .upload) { _ in Task { await loader.reload() } }
        case .link: DocLibFormSheet(mode: .link) { _ in Task { await loader.reload() } }
        case let .edit(id): DocLibFormSheet(mode: .edit(id: id)) { _ in Task { await loader.reload() } }
        case .generate:
            DocLibGenerateSheet { doc in
                Task { await loader.reload() }
                router.push(.document(id: doc.id))
            }
        }
    }

    // MARK: Ações

    private func open(_ d: DocumentRecord) async {
        await DocLibOpener.open(d, service: model.service, previewer: previewer, toasts: toasts, openURL: openURL)
    }

    private func share(_ d: DocumentRecord) async {
        guard !batchRunning else { return }
        batchRunning = true
        defer { batchRunning = false }
        do {
            let url = try await DocLibOpener.download(d, service: model.service)
            shareFiles = DocLibShareFiles(urls: [url])
        } catch {
            toasts.error(error)
        }
    }

    private func delete(_ d: DocumentRecord) async {
        deleting = nil
        do {
            try await model.service.delete(d.id)
            loader.remove(id: d.id)
            toasts.success("O documento foi excluído.")
            ChangeFeed.shared.bump(.documents)
        } catch {
            toasts.error(error)
        }
    }

    private func setShared(_ d: DocumentRecord, _ shared: Bool) async {
        do {
            let updated = try await model.service.update(d.id, DocumentUpdate(shareWithClient: shared))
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
            selection = Set(try await model.service.all(model.filters).map(\.id))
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
            let r = try await model.service.batchAll(ids: ids, action: action, responsibleId: responsibleId)
            selection = Set(r.failed)
            if selection.isEmpty { selecting = false }
            await loader.reload()
            ChangeFeed.shared.bump(.documents)
            report(action: action, ok: r.updated.count, failed: r.failed.count, total: ids.count)
        } catch {
            toasts.error(error)
        }
    }

    private func report(action: DocumentBatchAction, ok: Int, failed: Int, total: Int) {
        let words: (one: String, many: String) = switch action {
        case .delete: ("excluído", "excluídos")
        case .responsible: ("atualizado", "atualizados")
        case .share: ("compartilhado", "compartilhados")
        case .unshare: ("ocultado", "ocultados")
        }
        if failed == 0 {
            toasts.success("\(ok) \(ok == 1 ? "documento \(words.one)" : "documentos \(words.many)") com sucesso.")
        } else if ok > 0 {
            toasts.error("\(ok) de \(total) documentos \(words.many). \(failed) não \(failed == 1 ? "pôde ser alterado" : "puderam ser alterados"). Os que falharam permanecem selecionados.")
        } else {
            toasts.error(failed == 1 ? "O documento não pôde ser alterado. Verifique suas permissões." : "Nenhum dos \(failed) documentos pôde ser alterado. Verifique suas permissões.")
        }
    }

    /// "Baixar arquivos": baixa um a um (links ficam de fora) e abre a folha de compartilhar/salvar.
    private func downloadSelected() async {
        guard !batchRunning else { return }
        batchRunning = true
        defer { batchRunning = false }
        let service = model.service
        let known = Dictionary(loader.items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var urls: [URL] = []
        var links = 0
        var failed = 0
        var firstError: String?
        for id in Array(selection) {
            do {
                let d: DocumentRecord
                if let cached = known[id] { d = cached } else { d = try await service.get(id) }
                if d.isLink {
                    links += 1
                    continue
                }
                urls.append(try await DocLibOpener.download(d, service: service))
            } catch {
                failed += 1
                if firstError == nil { firstError = (error as? APIError)?.userMessage ?? APIError.genericMessage }
            }
        }
        let linksNote = links > 0 ? " \(links == 1 ? "1 link ignorado" : "\(links) links ignorados"). Abra os links em seus registros." : ""
        if urls.isEmpty {
            if failed > 0 {
                toasts.error((failed == 1 ? "Não foi possível baixar o arquivo." : "Não foi possível baixar os \(failed) arquivos.") + " " + (firstError ?? ""))
            } else {
                toasts.info("Nenhum arquivo para baixar." + linksNote)
            }
            return
        }
        if failed > 0 {
            toasts.error("\(urls.count) de \(urls.count + failed) arquivos baixados. \(failed) não \(failed == 1 ? "pôde ser baixado" : "puderam ser baixados").")
        } else {
            toasts.success("\(urls.count) \(urls.count == 1 ? "arquivo baixado" : "arquivos baixados") com sucesso." + linksNote)
        }
        shareFiles = DocLibShareFiles(urls: urls)
    }
}
