import OrvyaKit
import SwiftUI

/// Raiz da seção Processos (`/app/matters` do web): pesquisa, situação, filtros, ordenação, lista paginada com o total,
/// ações por linha (deslizar e toque longo) e ações em lote.
struct MattersScreen: View {
    @Environment(SessionStore.self) private var session
    @State private var model: MattersListModel? = nil
    @State private var version = -1

    var body: some View {
        Group {
            if let model {
                MattersListView(model: model)
            } else {
                OLoadingView()
            }
        }
        .oScreenBackground()
        .task(id: session.contextVersion) {
            if model == nil || version != session.contextVersion {
                version = session.contextVersion
                model = MattersListModel(client: session.client)
            }
        }
    }
}

/// Estado da lista: filtros aplicados, ordenação, pesquisa, resultado paginado e o andamento das ações em lote.
@MainActor
@Observable
final class MattersListModel {
    let service: MattersService
    var filters = MatterFilters.default
    var sort: MatterSort = .lastMovementDesc
    var query = ""
    /// Nomes dos filtros escolhidos por busca (`client:ID`, `team:ID`, `user:ID`), para as etiquetas.
    var labels: [String: String] = [:]
    private(set) var grandTotal: Int?
    private(set) var bulkProgress: Double?
    private(set) var bulkMessage: String?
    @ObservationIgnored private(set) var loader: PagedLoader<MatterListItem>!

    init(client: APIClient) {
        service = MattersService(client: client)
        loader = PagedLoader { [weak self] cursor in
            guard let self else { return Page(items: [], nextCursor: nil, total: 0) }
            return try await self.fetch(cursor)
        }
    }

    var effectiveFilters: MatterFilters {
        var f = filters
        f.q = query.nilIfBlank
        return f
    }

    /// Filtros do painel em vigor (a situação tem seletor próprio e não conta, como no web).
    var filterCount: Int { filters.activeCount - (filters.status != "ALL" ? 1 : 0) }

    var isBulkRunning: Bool { bulkProgress != nil }

    private func fetch(_ cursor: String?) async throws -> Page<MatterListItem> {
        let page = try await service.search(effectiveFilters, sort: sort, limit: 30, cursor: cursor)
        if cursor == nil { grandTotal = page.grandTotal }
        return page.page
    }

    /// Envia o lote e acompanha a tarefa; devolve os ids que falharam (continuam selecionados).
    func runBulk(_ action: MatterBulkAction, ids: [String], clientId: String? = nil, responsibleId: String? = nil, toasts: ToastCenter) async -> Set<String> {
        guard !ids.isEmpty, !isBulkRunning else { return Set(ids) }
        bulkProgress = 0
        bulkMessage = action.runningMessage(count: ids.count) + "…"
        defer {
            bulkProgress = nil
            bulkMessage = nil
        }
        do {
            let result = try await service.runBulk(action, ids: ids, clientId: clientId, responsibleId: responsibleId) { p in
                Task { @MainActor [weak self] in self?.bulkProgress = p }
            }
            let message = action.doneMessage(done: result.done, failed: result.failed.count)
            if result.failed.isEmpty {
                toasts.success(message)
            } else {
                var reason = ""
                if let first = result.errors.first {
                    reason = " " + (first.title.map { "\($0): " } ?? "") + first.message
                }
                toasts.error(message + reason + " Os que falharam continuam selecionados.")
            }
            ChangeFeed.shared.bump(.matters)
            await loader.reload()
            return Set(result.failed)
        } catch {
            toasts.error(error)
            await loader.reload()
            return Set(ids)
        }
    }
}

// MARK: - Lista

private struct MattersListView: View {
    @Bindable var model: MattersListModel
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(AppRouter.self) private var router

    @State private var search = ""
    @State private var showFilters = false
    @State private var editMode: EditMode = .inactive
    @State private var selection = Set<String>()
    @State private var bulkParam: MattersBulkParam? = nil
    @State private var bulkAsk: MattersBulkAsk? = nil
    @State private var rowDelete: MatterListItem? = nil
    @State private var selectingAll = false
    @State private var showMovements = false
    @State private var previewer = FilePreviewer()

    private var loader: PagedLoader<MatterListItem> { model.loader }
    private var readOnly: Bool { session.me?.isReadOnly ?? false }
    private var tz: TimeZone { session.me?.timeZone ?? .current }
    private var selecting: Bool { editMode == .active }

    var body: some View {
        listView
            .environment(\.editMode, $editMode)
            .toolbar { toolbarContent }
            .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
            .task {
                if !loader.loadedOnce, !loader.isLoading { await loader.reload() }
            }
            .task(id: search) { await applySearch() }
            .onChange(of: model.sort) { _, _ in reload() }
            .onChange(of: model.filters) { _, _ in reload() }
            .onChange(of: ChangeFeed.shared.version(for: .matters)) { _, _ in
                Task { await loader.reload() }
            }
            .sheet(isPresented: $showFilters) {
                MatterListFiltersSheet(initial: model.filters, labels: model.labels) { filters, labels in
                    model.labels = labels
                    model.filters = filters
                }
            }
            .sheet(item: $bulkParam) { param in
                MattersBulkParamsSheet(param: param, count: selection.count) { clientId, responsibleId in
                    Task { await bulk(param == .client ? .changeClient : .changeResponsible, clientId: clientId, responsibleId: responsibleId) }
                }
            }
            .confirmationDialog(bulkAsk?.title ?? "", isPresented: isPresent($bulkAsk), titleVisibility: .visible, presenting: bulkAsk) { ask in
                Button(ask.confirmTitle, role: ask.action == .delete ? .destructive : nil) {
                    Task { await bulk(ask.action) }
                }
                Button("Cancelar", role: .cancel) {}
            } message: { ask in
                Text(ask.message)
            }
            .confirmationDialog("Excluir \(rowDelete?.title ?? "processo")?", isPresented: isPresent($rowDelete), titleVisibility: .visible,
                                presenting: rowDelete) { item in
                Button("Excluir processo", role: .destructive) { Task { await deleteRow(item) } }
                Button("Cancelar", role: .cancel) {}
            } message: { _ in
                Text(MattersTexts.deleteMessage)
            }
            .navigationDestination(isPresented: $showMovements) { MattersAllMovementsScreen() }
            .filePreview(previewer)
    }

    // MARK: Lista

    @ViewBuilder
    private var listView: some View {
        if selecting {
            styled(List(selection: $selection) { rows })
        } else {
            styled(List { rows })
        }
    }

    private func styled<L: View>(_ list: L) -> some View {
        list
            .listStyle(.insetGrouped)
            .listSectionSpacing(OSpace.md)
            .contentMargins(.horizontal, OSpace.page, for: .scrollContent)
            .scrollContentBackground(.hidden)
            .background(Color.oCanvas)
            .environment(\.defaultMinListRowHeight, 1)
            .scrollDismissesKeyboard(.immediately)
            .refreshable { await loader.reload() }
            .accessibilityIdentifier("matters.list")
    }

    @ViewBuilder
    private var rows: some View {
        // Cabeçalho (busca, filtros) na largura toda sobre o fundo cinza; as linhas num cartão branco.
        Section {
            headerRow
                .modifier(MattersFixedRow(fullWidth: true))
            if !chips.isEmpty {
                chipsRow
                    .modifier(MattersFixedRow(fullWidth: true))
            }
        }
        stateRows
    }

    @ViewBuilder
    private var stateRows: some View {
        if !loader.loadedOnce && loader.isLoading {
            Section {
                OSkeletonList()
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.oSurface)
                    .selectionDisabled()
            }
        } else if let error = loader.error, loader.items.isEmpty {
            OErrorState(error: error) { await loader.reload() }
                .frame(minHeight: 360)
                .modifier(MattersFixedRow())
        } else if loader.loadedOnce && loader.items.isEmpty {
            emptyState
                .frame(minHeight: 360)
                .modifier(MattersFixedRow())
        } else {
            Section {
                ForEach(loader.items) { item in
                    itemRow(item)
                }
            } header: {
                if loader.loadedOnce, let total = loader.total {
                    Text(countText(total))
                        .font(.oFootnote)
                        .foregroundStyle(Color.oTextMuted)
                        .textCase(nil)
                        .accessibilityIdentifier("matters.count")
                }
            }
            if loader.isLoadingMore {
                HStack { Spacer(); ProgressView(); Spacer() }
                    .padding(.vertical, OSpace.md)
                    .modifier(MattersFixedRow())
            } else if loader.hasMore, loader.loadMoreError != nil {
                VStack(spacing: 6) {
                    Text("Não foi possível carregar mais processos.").font(.oFootnote).foregroundStyle(Color.oTextMuted)
                    OButton("Tentar novamente", variant: .ghost, size: .small) { Task { await loader.loadMore() } }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, OSpace.md)
                .modifier(MattersFixedRow())
            }
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if model.grandTotal == 0 && !model.effectiveFilters.isFiltering {
            OEmptyState(icon: .folder, title: "Nenhum processo", message: "Busque nos tribunais ou adicione manualmente.",
                        actionTitle: readOnly ? nil : "Adicionar processo",
                        action: readOnly ? nil : { router.present(.quickAdd(.matter)) })
        } else {
            OEmptyState(icon: .search, title: "Nenhum processo encontrado", message: "Revise a pesquisa ou os filtros.")
        }
    }

    private func itemRow(_ item: MatterListItem) -> some View {
        rowLink(item)
            .tag(item.id)
            .listRowInsets(EdgeInsets(top: 0, leading: OSpace.lg, bottom: 0, trailing: OSpace.lg))
            .listRowSeparatorTint(Color.oBorderSubtle)
            .listRowBackground(Color.oSurface)
            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                if canEdit(item) {
                    Button { Task { await toggleImportant(item) } } label: {
                        Label(item.isImportant ? "Desmarcar" : "Importante", icon: .star)
                    }
                    .tint(Color.oGold)
                }
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                if canDelete(item) {
                    Button(role: .destructive) { rowDelete = item } label: { Label("Excluir", icon: .trashAlt) }
                }
                if canEdit(item) {
                    Button { Task { await toggleStatus(item) } } label: {
                        Label(item.status == "ACTIVE" ? "Encerrar" : "Ativar", icon: item.status == "ACTIVE" ? .archive : .undo)
                    }
                    .tint(Color.oTextMuted)
                }
            }
            .contextMenu { contextMenu(item) }
            .task { await loader.loadMoreIfNeeded(current: item) }
            .accessibilityIdentifier("matters.row.\(item.id)")
    }

    @ViewBuilder
    private func rowLink(_ item: MatterListItem) -> some View {
        if selecting {
            MattersListRow(item: item, timeZone: tz)
        } else {
            NavigationLink(value: AppRoute.matter(id: item.id)) {
                MattersListRow(item: item, timeZone: tz)
            }
        }
    }

    @ViewBuilder
    private func contextMenu(_ item: MatterListItem) -> some View {
        if let cnj = item.cnjNumber {
            Button {
                UIPasteboard.general.string = BR.cnj(cnj)
                toasts.success("Número do processo copiado.")
            } label: { Label("Copiar número do processo", icon: .copy) }
        }
        if canEdit(item) {
            Button { Task { await toggleImportant(item) } } label: {
                Label(item.isImportant ? "Desmarcar como importante" : "Marcar como importante", icon: .star)
            }
            Button { Task { await toggleStatus(item) } } label: {
                Label(item.status == "ACTIVE" ? "Encerrar" : "Ativar", icon: item.status == "ACTIVE" ? .archive : .undo)
            }
        }
        if canDelete(item) {
            Button(role: .destructive) { rowDelete = item } label: { Label("Excluir", icon: .trashAlt) }
        }
    }

    // MARK: Cabeçalho

    private var headerRow: some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            OSearchField(text: $search, placeholder: "Pesquisar processos", identifier: "matters.search")
            HStack(spacing: OSpace.sm) {
                statusMenu
                OChip(title: model.filterCount > 0 ? "Filtros (\(model.filterCount))" : "Filtros", icon: .filter,
                      isSelected: model.filterCount > 0, showsChevron: true) { showFilters = true }
                    .accessibilityIdentifier("matters.filters")
                Spacer(minLength: 0)
                sortMenu
            }
        }
        .padding(.horizontal, OSpace.page)
        .padding(.top, OSpace.sm)
        .padding(.bottom, OSpace.xs)
    }

    private var statusLabel: String {
        MatterLabels.statuses.first { $0.value == model.filters.status }?.label ?? "Situação"
    }

    private var statusMenu: some View {
        Menu {
            Picker("Situação", selection: $model.filters.status) {
                ForEach(Array(MatterLabels.statuses.enumerated()), id: \.offset) { _, option in
                    Text(option.label).tag(option.value)
                }
            }
        } label: {
            MattersMenuChipLabel(statusLabel)
        }
        .accessibilityLabel("Situação dos processos: \(statusLabel)")
        .accessibilityIdentifier("matters.status")
    }

    private var sortMenu: some View {
        Menu {
            Picker("Ordenar por", selection: $model.sort) {
                ForEach(MatterSort.allCases) { sort in
                    Text(sort.label).tag(sort)
                }
            }
        } label: {
            IconView(.sortAlt, size: 20)
                .foregroundStyle(Color.oText)
                .frame(width: 36, height: 32)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Ordenar: \(model.sort.label)")
        .accessibilityIdentifier("matters.sort")
    }

    private var chipsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: OSpace.sm) {
                ForEach(chips) { chip in
                    Button {
                        chip.clear()
                    } label: {
                        HStack(spacing: 5) {
                            Text(chip.label).lineLimit(1)
                            IconView(.times, size: 12)
                        }
                        .font(.oSubheadline)
                        .foregroundStyle(Color.oPrimaryText)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 32)
                        .background(Capsule().fill(Color.oPrimarySoft))
                        .overlay(Capsule().strokeBorder(Color.oPrimary.opacity(0.6), lineWidth: 1))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remover filtro \(chip.label)")
                }
                if chips.count > 1 {
                    OTextLink("Limpar") {
                        var cleared = MatterFilters.default
                        cleared.status = model.filters.status
                        model.filters = cleared
                    }
                    .font(.oFootnoteMedium)
                }
            }
            .padding(.horizontal, OSpace.page)
            .padding(.vertical, OSpace.xs)
        }
    }

    private func countText(_ total: Int) -> String {
        if model.effectiveFilters.isFiltering, let grand = model.grandTotal, grand != total {
            return "\(BR.integer(total)) de \(BR.integer(grand)) processos"
        }
        return total == 1 ? "1 processo" : "\(BR.integer(total)) processos"
    }

    // MARK: Barra do topo

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                moreMenu
            } label: {
                IconView(.ellipsisV, size: 20)
                    .foregroundStyle(Color.oText)
                    .frame(width: 32, height: 32)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Mais ações dos processos")
            .accessibilityIdentifier("matters.more")
        }
    }

    @ViewBuilder
    private var moreMenu: some View {
        Button { showFilters = true } label: { Label("Filtros", icon: .filter) }
        Menu {
            Picker("Ordenar por", selection: $model.sort) {
                ForEach(MatterSort.allCases) { sort in
                    Text(sort.label).tag(sort)
                }
            }
        } label: { Label("Ordenar", icon: .sortAlt) }
        if !readOnly {
            Button {
                withAnimation { editMode = selecting ? .inactive : .active }
                selection = []
            } label: {
                Label(selecting ? "Cancelar seleção" : "Selecionar", icon: .checkSquare)
            }
            .accessibilityIdentifier("matters.select")
        }
        Divider()
        Button { showMovements = true } label: { Label("Andamentos dos processos", icon: .history) }
            .accessibilityIdentifier("matters.movements")
        Menu {
            Button { export(nil) } label: { Label("Planilha (XLSX)", icon: .fileExcel) }
            Button { export("LISTA") } label: { Label("Lista (PDF)", icon: .filePdf) }
            Button { export("FICHA") } label: { Label("Fichas (PDF)", icon: .filePdf) }
            Button { export("RESUMO") } label: { Label("Resumo (PDF)", icon: .filePdf) }
        } label: { Label("Exportar", icon: .download) }
    }

    // MARK: Lote

    @ViewBuilder
    private var bottomBar: some View {
        if let progress = model.bulkProgress {
            VStack(alignment: .leading, spacing: 8) {
                Text(model.bulkMessage ?? "Processando…").font(.oFootnote).foregroundStyle(Color.oText)
                OProgressBar(value: progress)
            }
            .padding(OSpace.page)
            .background(Color.oSurface.ignoresSafeArea(edges: .bottom))
            .overlay(alignment: .top) { ODivider() }
            .accessibilityIdentifier("matters.bulk.progress")
        } else if selecting {
            HStack(spacing: OSpace.md) {
                Menu { bulkMenu } label: {
                    HStack(spacing: 6) {
                        IconView(.ellipsisH, size: 16)
                        Text("Ações")
                    }
                    .oButtonText()
                    .foregroundStyle(Color.oOnPrimary)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 36)
                    .background(Capsule().fill(Color.oPrimary))
                    .opacity(selection.isEmpty ? 0.45 : 1)
                }
                .disabled(selection.isEmpty)
                .accessibilityIdentifier("matters.bulk.actions")
                Text(selectionText).font(.oFootnote).foregroundStyle(Color.oTextMuted).lineLimit(1)
                Spacer(minLength: 0)
                if let total = loader.total, total > selection.count {
                    Button(selectingAll ? "Selecionando…" : "Todos (\(BR.integer(total)))") { Task { await selectAll() } }
                        .font(.oFootnoteMedium)
                        .foregroundStyle(Color.oPrimaryText)
                        .disabled(selectingAll)
                        .accessibilityIdentifier("matters.bulk.all")
                }
                Button("Concluir") {
                    withAnimation { editMode = .inactive }
                    selection = []
                }
                .font(.oFootnoteMedium)
                .foregroundStyle(Color.oText)
            }
            .padding(.horizontal, OSpace.page)
            .padding(.vertical, OSpace.md)
            .background(Color.oSurface.ignoresSafeArea(edges: .bottom))
            .overlay(alignment: .top) { ODivider() }
        }
    }

    private var selectionText: String {
        switch selection.count {
        case 0: "Nenhum selecionado"
        case 1: "1 selecionado"
        default: "\(BR.integer(selection.count)) selecionados"
        }
    }

    @ViewBuilder
    private var bulkMenu: some View {
        Button { bulkParam = .client } label: { Label("Alterar clientes", icon: .user) }
        Button { bulkParam = .responsible } label: { Label("Alterar responsáveis", icon: .userEdit) }
        Divider()
        Button { Task { await bulk(.markImportant) } } label: { Label("Marcar como importante", icon: .star) }
        Button { Task { await bulk(.unmarkImportant) } } label: { Label("Remover marca de importante", icon: .star) }
        Button { bulkAsk = .close(selection.count) } label: { Label("Encerrar", icon: .archive) }
        Button { Task { await bulk(.activate) } } label: { Label("Ativar", icon: .undo) }
        if session.me?.feature("lawsuitSearch") == true {
            Button { bulkAsk = .monitor(selection.count) } label: { Label("Vincular ao tribunal", icon: .wifi) }
            Button { Task { await bulk(.unlink) } } label: { Label("Desvincular do tribunal", icon: .wifiSlash) }
        }
        Divider()
        Button(role: .destructive) { bulkAsk = .delete(selection.count) } label: { Label("Excluir", icon: .trashAlt) }
    }

    private func bulk(_ action: MatterBulkAction, clientId: String? = nil, responsibleId: String? = nil) async {
        let ids = Array(selection)
        let failed = await model.runBulk(action, ids: ids, clientId: clientId, responsibleId: responsibleId, toasts: toasts)
        selection = failed
        if failed.isEmpty { editMode = .inactive }
    }

    private func selectAll() async {
        selectingAll = true
        defer { selectingAll = false }
        do {
            selection = Set(try await model.service.allIds(model.effectiveFilters, sort: model.sort))
        } catch {
            toasts.error(error)
        }
    }

    // MARK: Ações

    private func reload() {
        selection = []
        Task { await loader.reload() }
    }

    private func applySearch() async {
        guard search != model.query else { return }
        try? await Task.sleep(nanoseconds: 350_000_000)
        guard !Task.isCancelled else { return }
        model.query = search
        selection = []
        await loader.reload()
    }

    private func canEdit(_ item: MatterListItem) -> Bool {
        !readOnly && (session.member?.canEditRecord(createdById: item.createdById, responsibleId: item.responsibleId) ?? false)
    }

    private func canDelete(_ item: MatterListItem) -> Bool {
        !readOnly && (session.member?.canDeleteRecord(createdById: item.createdById) ?? false)
    }

    private func toggleImportant(_ item: MatterListItem) async {
        let service = model.service
        let marking = !item.isImportant
        await mattersRun(toasts, success: marking ? "Processo marcado como importante." : "Marca de importante removida.") {
            try await service.setImportant(item.id, marking)
        }
        await loader.reload()
    }

    private func toggleStatus(_ item: MatterListItem) async {
        let service = model.service
        let closing = item.status == "ACTIVE"
        await mattersRun(toasts, success: closing ? "O processo foi encerrado." : "O processo foi ativado.") {
            if closing {
                _ = try await service.close(item.id)
            } else {
                _ = try await service.reopen(item.id)
            }
        }
        await loader.reload()
    }

    private func deleteRow(_ item: MatterListItem) async {
        let service = model.service
        if await mattersRun(toasts, success: "O processo foi excluído.", { try await service.delete(item.id) }) {
            loader.remove(id: item.id)
        }
    }

    /// Planilha (`kind == nil`) ou PDF da lista (`LISTA`, `FICHA`, `RESUMO`) com os filtros em vigor.
    private func export(_ kind: String?) {
        let service = model.service
        let filters = model.effectiveFilters
        let sort = model.sort
        Task {
            await previewer.open({
                if let kind { return try await service.printList(kind: kind, filters, sort: sort) }
                return try await service.exportList(filters, sort: sort)
            }, toasts: toasts)
        }
    }

    // MARK: Etiquetas dos filtros

    private var chips: [MattersFilterChip] {
        var out: [MattersFilterChip] = []
        let f = model.filters
        let m = model
        if let lm = f.lastMovement {
            var text = MatterLabels.lastMovementKind(lm.kind)
            if lm.from != nil || lm.to != nil {
                text += " \(lm.from.map { BR.date($0) } ?? "…") a \(lm.to.map { BR.date($0) } ?? "…")"
            }
            out.append(MattersFilterChip(id: "lm", label: text) { m.filters.lastMovement = nil })
        }
        for id in f.responsibleIds {
            let name = m.labels["user:\(id)"] ?? MembersCache.shared.name(for: id) ?? ""
            out.append(MattersFilterChip(id: "r\(id)", label: "Responsável \(name)".trimmingCharacters(in: .whitespaces)) {
                m.filters.responsibleIds.removeAll { $0 == id }
            })
        }
        for id in f.clientIds {
            out.append(MattersFilterChip(id: "c\(id)", label: "Cliente \(m.labels["client:\(id)"] ?? "")".trimmingCharacters(in: .whitespaces)) {
                m.filters.clientIds.removeAll { $0 == id }
            })
        }
        if let team = f.teamId {
            out.append(MattersFilterChip(id: "team", label: "Equipe \(m.labels["team:\(team)"] ?? "")".trimmingCharacters(in: .whitespaces)) {
                m.filters.teamId = nil
            })
        }
        if f.type != "ALL" {
            out.append(MattersFilterChip(id: "type", label: MatterLabels.type(f.type)) { m.filters.type = "ALL" })
        }
        if f.important == true {
            out.append(MattersFilterChip(id: "imp", label: "Importantes") { m.filters.important = nil })
        }
        for status in f.monitorStatus {
            out.append(MattersFilterChip(id: "m\(status)", label: MatterLabels.monitorStatus(status)) {
                m.filters.monitorStatus.removeAll { $0 == status }
            })
        }
        for instance in f.instances {
            out.append(MattersFilterChip(id: "i\(instance)", label: "Grau \(MatterLabels.instance(instance))") {
                m.filters.instances.removeAll { $0 == instance }
            })
        }
        return out
    }
}

/// Linha fixa da lista (cabeçalho, estados): sobre o fundo cinza, sem separador e fora da seleção em lote. Com
/// `fullWidth`, ocupa a largura toda (sem a margem dos cartões), como o cabeçalho da `OPagedList`.
private struct MattersFixedRow: ViewModifier {
    var fullWidth = false

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, fullWidth ? -OSpace.page : 0)
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .selectionDisabled()
    }
}

private struct MattersFilterChip: Identifiable {
    let id: String
    let label: String
    let clear: () -> Void
}

/// Linha da lista no desenho do web: número do processo (com o vínculo com o tribunal), partes, cliente, classe e juízo,
/// selos e a data do último andamento.
private struct MattersListRow: View {
    let item: MatterListItem
    let timeZone: TimeZone

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(item.displayNumber)
                    .font(.oSubheadlineMedium)
                    .monospacedDigit()
                    .foregroundStyle(Color.oText)
                    .lineLimit(1)
                MattersMonitorIcon(monitored: item.isMonitored, status: item.monitorStatus)
                Spacer(minLength: 0)
                if item.isImportant {
                    IconView(.star, size: 16).foregroundStyle(Color.oGold).accessibilityLabel("Importante")
                }
            }
            Text(item.title)
                .font(.oHeadline)
                .foregroundStyle(Color.oText)
                .lineLimit(2)
            if !item.clientNames.isEmpty {
                HStack(spacing: 5) {
                    IconView(.user, size: 12)
                    Text(item.clientNames.joined(separator: ", ")).lineLimit(1)
                }
                .font(.oFootnote)
                .foregroundStyle(Color.oTextMuted)
            }
            if let detail {
                Text(detail).font(.oFootnote).foregroundStyle(Color.oTextMuted).lineLimit(2)
            }
            footer
        }
        .padding(.vertical, OSpace.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var footer: some View {
        HStack(spacing: 6) {
            MattersStatusBadges(status: item.status, isImportant: false, isCase: item.isCase,
                               idleDays: MattersTexts.idleDays(item.lastMovementAt, timeZone: timeZone))
            Spacer(minLength: 0)
            if let last = item.lastMovementAt {
                HStack(spacing: 4) {
                    IconView(.history, size: 12)
                    Text(BR.date(last, timeZone: timeZone)).monospacedDigit()
                }
                .font(.oCaption)
                .foregroundStyle(Color.oTextMuted)
                .accessibilityLabel("Último andamento em \(BR.date(last, timeZone: timeZone))")
            }
        }
    }

    /// Classe (ou "Extrajudicial") e juízo numa linha.
    private var detail: String? {
        let juizo = item.forum.map { MatterCourtText.format($0.components(separatedBy: " / ")) }
        let parts = [item.actionType, juizo].compactMap { $0?.nilIfBlank }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

// MARK: - Lote: parâmetros e confirmações

private enum MattersBulkParam: String, Identifiable {
    case client, responsible
    var id: String { rawValue }
}

private enum MattersBulkAsk: Identifiable {
    case close(Int), monitor(Int), delete(Int)

    var id: String { action.rawValue }

    var action: MatterBulkAction {
        switch self {
        case .close: .close
        case .monitor: .createMonitors
        case .delete: .delete
        }
    }

    var title: String {
        switch self {
        case let .close(n): n == 1 ? "Encerrar o processo selecionado?" : "Encerrar \(n) processos selecionados?"
        case .monitor: "Vincular ao tribunal?"
        case let .delete(n): n == 1 ? "Excluir 1 processo?" : "Excluir \(n) processos?"
        }
    }

    var message: String {
        switch self {
        case .close:
            "Somente os processos selecionados serão encerrados. Prazos, audiências e demais atividades abertas continuarão pendentes."
        case let .monitor(n):
            "Cada número CNJ distinto ocupará uma vaga de monitoramento (\(n == 1 ? "1 processo selecionado" : "\(n) processos selecionados"))."
        case .delete:
            "Esta operação irá excluir os processos, prazos e audiências vinculados e todas as informações relacionadas. Contatos e atendimentos serão mantidos; documentos e apensos serão desvinculados. Ela não poderá ser desfeita. Processos com lançamentos financeiros vinculados não serão excluídos."
        }
    }

    var confirmTitle: String {
        switch self {
        case .close: "Encerrar processos"
        case .monitor: "Vincular"
        case .delete: "Excluir mesmo assim"
        }
    }
}

/// "Alterar clientes" / "Alterar responsáveis" do lote.
private struct MattersBulkParamsSheet: View {
    let param: MattersBulkParam
    let count: Int
    let onApply: (_ clientId: String?, _ responsibleId: String?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var client: PickedEntity? = nil
    @State private var responsible: String? = nil

    var body: some View {
        OFormSheet(param == .client ? "Alterar clientes" : "Alterar responsáveis", confirmTitle: "Alterar",
                   canConfirm: param == .client ? client != nil : responsible != nil) {
            onApply(client?.id, responsible)
            dismiss()
        } content: {
            Text(count == 1 ? "1 processo selecionado" : "\(BR.integer(count)) processos selecionados")
                .font(.oSubheadline)
                .foregroundStyle(Color.oTextMuted)
            if param == .client {
                OEntityField("Novo cliente", type: .contact, selection: $client, placeholder: "Digite o nome do cliente", required: true)
            } else {
                OMemberField("Responsável", selection: $responsible, allowsNone: false, required: true)
            }
        }
        .presentationDetents([.medium, .large])
    }
}
