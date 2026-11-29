import Observation
import OrvyaKit
import SwiftUI

/// Raiz da aba Processos: lista com busca, filtros, ordenação, seleção e ações em lote (`/app/matters`).
struct MattersListView: View {
    @Environment(SessionStore.self) var session

    init() {}

    var body: some View {
        MattersListContent(client: session.client)
            .id(session.contextVersion)
    }
}

/// Estado da lista: filtros aplicados, ordenação, busca e o resultado paginado.
@MainActor
@Observable
final class MattersListModel {
    let service: MattersService
    var filters = MatterFilters.default
    var sort = MatterSort.lastMovementDesc
    var query = ""
    /// Nomes dos filtros escolhidos por busca (cliente, equipe), para as etiquetas.
    var labels: [String: String] = [:]
    private(set) var grandTotal: Int? = nil
    private(set) var bulkProgress: Double? = nil
    private(set) var bulkMessage: String? = nil
    @ObservationIgnored private(set) var loader: PagedLoader<MatterListItem>! = nil

    init(client: APIClient) {
        service = MattersService(client: client)
        loader = PagedLoader { [weak self] cursor in
            guard let self else { return Page(items: [], nextCursor: nil, total: 0) }
            return try await self.fetch(cursor)
        }
    }

    var effectiveFilters: MatterFilters {
        var f = filters
        f.q = query.trimmingCharacters(in: .whitespacesAndNewlines).nilIfBlank
        return f
    }

    private func fetch(_ cursor: String?) async throws -> Page<MatterListItem> {
        let page = try await service.search(effectiveFilters, sort: sort, limit: 30, cursor: cursor)
        if cursor == nil { grandTotal = page.grandTotal }
        return page.page
    }

    var isBulkRunning: Bool { bulkProgress != nil }

    /// Envia o lote e acompanha a tarefa; os que falharam voltam selecionados.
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
                    reason = " " + (first.title.map { title in "\(title): " } ?? "") + first.message
                }
                toasts.error(message + reason + " Os que falharam permanecem selecionados.")
            }
            await loader.reload()
            return Set(result.failed)
        } catch {
            toasts.error(error)
            await loader.reload()
            return Set(ids)
        }
    }
}

private struct MattersListContent: View {
    @Environment(SessionStore.self) var session
    @Environment(ToastCenter.self) var toasts
    @Environment(AppRouter.self) var router

    @State var model: MattersListModel
    @State var search = ""
    @State var editMode: EditMode = .inactive
    @State var selection = Set<String>()
    @State var showFilters = false
    @State var showNewMatter = false
    @State var showHistory = false
    @State var bulkSheet: MattersBulkSheet? = nil
    @State var confirm: MattersBulkAskAction? = nil
    @State var selectingAll = false
    @State var rowDelete: MatterListItem? = nil
    @State var previewer = FilePreviewer()

    init(client: APIClient) {
        _model = State(initialValue: MattersListModel(client: client))
    }

    private var readOnly: Bool { session.matterReadOnly }
    private var loader: PagedLoader<MatterListItem> { model.loader }
    private var isSelecting: Bool { editMode == .active }

    var body: some View {
        content
            .navigationTitle("Processos")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Pesquisar processos")
            .toolbar { toolbar }
            .environment(\.editMode, $editMode)
            .task {
                if !loader.loadedOnce { await loader.reload() }
            }
            .task(id: search) {
                guard search != model.query else { return }
                try? await Task.sleep(nanoseconds: 350_000_000)
                guard !Task.isCancelled else { return }
                model.query = search
                selection = []
                await loader.reload()
            }
            .sheet(isPresented: $showFilters) {
                MatterFiltersSheet(initial: model.filters, labels: model.labels) { filters, labels in
                    model.filters = filters
                    model.labels = labels
                    selection = []
                    Task { await loader.reload() }
                }
            }
            .sheet(isPresented: $showNewMatter) {
                MatterFormView(mode: .create(MatterFormPrefill())) { saved in
                    showNewMatter = false
                    Task { await loader.reload() }
                    router.push(.matter(id: saved.id))
                }
            }
            .sheet(item: $bulkSheet) { sheet in
                MattersBulkParamsSheet(kind: sheet, count: selection.count) { clientId, responsibleId in
                    bulkSheet = nil
                    Task { await bulk(sheet == .client ? .changeClient : .changeResponsible, clientId: clientId, responsibleId: responsibleId) }
                }
            }
            .confirmationDialog(confirm?.title ?? "", isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }), titleVisibility: .visible, presenting: confirm) { ask in
                Button(ask.confirmLabel, role: ask.action == .delete ? .destructive : nil) {
                    Task { await bulk(ask.action) }
                }
                Button("Cancelar", role: .cancel) {}
            } message: { ask in
                Text(ask.message)
            }
            .confirmDelete("Excluir \(rowDelete?.title ?? "processo")?", message: MatterDetailTexts.deleteMessage,
                           isPresented: Binding(get: { rowDelete != nil }, set: { if !$0 { rowDelete = nil } })) {
                if let item = rowDelete { Task { await deleteRow(item) } }
            }
            .navigationDestination(isPresented: $showHistory) { MattersHistoryView() }
            .safeAreaInset(edge: .bottom) { bulkBar }
            .filePreview(previewer)
    }

    // MARK: - Conteúdo

    @ViewBuilder
    private var content: some View {
        if !loader.loadedOnce && loader.isLoading {
            LoadingStateView()
        } else if let error = loader.error, loader.items.isEmpty {
            ErrorStateView(error: error) { await loader.reload() }
        } else if loader.loadedOnce, loader.items.isEmpty, model.grandTotal == 0, !model.effectiveFilters.isFiltering {
            StateMessageView(title: "Nenhum processo", message: "Busque nos tribunais ou adicione manualmente.", systemImage: "folder") {
                if !readOnly {
                    Button("Adicionar processo") { showNewMatter = true }
                        .buttonStyle(.orvyaPrimary)
                        .frame(maxWidth: 260)
                        .padding(.top, 6)
                        .accessibilityIdentifier("matters.empty.add")
                }
            }
            .background(Color.orvyaCanvas)
            .refreshable { await loader.reload() }
        } else {
            list
        }
    }

    private var list: some View {
        List(selection: $selection) {
            if !chips.isEmpty || model.effectiveFilters.isFiltering {
                Section {
                    if !chips.isEmpty {
                        chipsBar
                            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                            .listRowSeparator(.hidden)
                    }
                    if model.effectiveFilters.isFiltering, let total = loader.total {
                        Text("\(BR.integer(total)) de \(BR.integer(model.grandTotal ?? total)) processos")
                            .font(.orvya(.footnote))
                            .foregroundStyle(Color.graphite)
                            .listRowSeparator(.hidden)
                            .accessibilityIdentifier("matters.count")
                    }
                }
            }
            if loader.items.isEmpty {
                EmptyStateView(title: "Nenhum processo encontrado", systemImage: "magnifyingglass")
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
            ForEach(loader.items) { item in
                row(item)
                    .task { await loader.loadMoreIfNeeded(current: item) }
            }
            if loader.isLoadingMore {
                HStack { Spacer(); ProgressView(); Spacer() }
                    .listRowSeparator(.hidden)
            }
        }
        .orvyaCanvas()
        .listStyle(.plain)
        .refreshable { await loader.reload() }
        .accessibilityIdentifier("matters.lista")
    }

    /// Etiquetas dos filtros em vigor, em cápsulas cinza névoa; o toque remove o filtro.
    private var chipsBar: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(chips) { chip in
                    Button {
                        chip.clear()
                        selection = []
                        Task { await loader.reload() }
                    } label: {
                        HStack(spacing: 6) {
                            Text(chip.label).lineLimit(1)
                            Image(systemName: "xmark")
                                .font(.orvya(.caption2, weight: .semibold))
                                .foregroundStyle(Color.orvyaIcon)
                        }
                        .font(.orvya(.footnote, weight: .medium))
                        .foregroundStyle(Color.orvyaInk)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Color.orvyaSoft, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remover filtro \(chip.label)")
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    /// Linha sem seta, com o toque na largura toda e a divisória fina entre as margens da tela.
    private func row(_ item: MatterListItem) -> some View {
        RouteLink(.matter(id: item.id)) {
            MatterListRow(item: item)
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
        }
        .accessibilityIdentifier("matters.row.\(item.id)")
        .listRowInsets(EdgeInsets())
        .listRowSeparatorTint(Color.orvyaLine)
        .alignmentGuide(.listRowSeparatorLeading) { _ in 16 }
        .alignmentGuide(.listRowSeparatorTrailing) { d in d[.trailing] - 16 }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if !readOnly, canEdit(item) {
                Button {
                    Task { await toggleImportant(item) }
                } label: {
                    Label(item.isImportant ? "Desmarcar" : "Importante", systemImage: "exclamationmark")
                }
                .tint(.statusDanger)
                Button {
                    Task { await toggleStatus(item) }
                } label: {
                    Label(item.status == "ACTIVE" ? "Encerrar" : "Ativar", systemImage: item.status == "ACTIVE" ? "archivebox" : "arrow.uturn.backward")
                }
                .tint(.graphite)
            }
        }
        .contextMenu {
            if let cnj = item.cnjNumber {
                Button {
                    UIPasteboard.general.string = BR.cnj(cnj)
                    toasts.success("Número do processo copiado.")
                } label: { Label("Copiar número do processo", systemImage: "doc.on.doc") }
            }
            if !readOnly, canEdit(item) {
                Button {
                    Task { await toggleImportant(item) }
                } label: { Label(item.isImportant ? "Desmarcar como importante" : "Marcar como importante", systemImage: "exclamationmark") }
                Button {
                    Task { await toggleStatus(item) }
                } label: { Label(item.status == "ACTIVE" ? "Encerrar" : "Ativar", systemImage: item.status == "ACTIVE" ? "archivebox" : "arrow.uturn.backward") }
            }
            if !readOnly, canDelete(item) {
                Button(role: .destructive) { rowDelete = item } label: { DestructiveLabel("Excluir", systemImage: "trash") }
            }
        }
    }

    // MARK: - Barra de ferramentas

    /// Topo no padrão do Astrea: a seleção em círculo à esquerda (vira "OK" durante a seleção) e, à direita, a cápsula
    /// com os filtros, as demais opções e o +.
    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if !readOnly {
            ToolbarItem(placement: .topBarLeading) { Group {
                if isSelecting {
                    Button("OK") {
                        editMode = .inactive
                        selection = []
                    }
                    .accessibilityIdentifier("matters.selecionar.ok")
                } else {
                    Button { editMode = .active } label: {
                        Image(systemName: "checkmark.circle")
                    }
                    .accessibilityLabel("Selecionar")
                    .accessibilityIdentifier("matters.selecionar")
                }
            }.orvyaHeaderTint() }
        }
        if !isSelecting {
            ToolbarItemGroup(placement: .topBarTrailing) { Group {
                Button {
                    showFilters = true
                } label: {
                    Image(systemName: "line.3.horizontal.decrease")
                }
                .accessibilityLabel(model.filters.activeCount > 0 ? "Filtros (\(model.filters.activeCount))" : "Filtros")
                .accessibilityIdentifier("matters.filtros")
                Menu {
                    Picker("Ordenar", selection: Binding(get: { model.sort }, set: { value in
                        model.sort = value
                        selection = []
                        Task { await loader.reload() }
                    })) {
                        ForEach(MatterSort.allCases) { sort in Text(sort.label).tag(sort) }
                    }
                    .pickerStyle(.menu)
                    Button { showHistory = true } label: { Label("Andamentos", systemImage: "clock.arrow.circlepath") }
                        .accessibilityIdentifier("matters.andamentos")
                    Section("Exportar") {
                        Button { export(nil) } label: {
                            Label("Planilha (XLSX)", systemImage: "tablecells")
                        }
                        Button { export("LISTA") } label: {
                            Label("Lista (PDF)", systemImage: "list.bullet.rectangle")
                        }
                        Button { export("FICHA") } label: {
                            Label("Fichas (PDF)", systemImage: "doc.richtext")
                        }
                        Button { export("RESUMO") } label: {
                            Label("Resumo (PDF)", systemImage: "chart.bar.doc.horizontal")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .accessibilityLabel("Mais opções")
                .accessibilityIdentifier("matters.mais")
                if !readOnly {
                    Menu {
                        Button { showNewMatter = true } label: { Label("Processo", systemImage: "briefcase") }
                            .accessibilityIdentifier("matters.novo.processo")
                        if session.me?.feature("lawsuitSearch") == true {
                            Button { router.push(.module("lawsuitSearch")) } label: { Label("Busca de processos automática", systemImage: "magnifyingglass") }
                        }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Adicionar")
                    .accessibilityIdentifier("matters.novo")
                }
            }.orvyaHeaderTint() }
        }
    }

    // MARK: - Lote

    /// Barra opaca do lote (progresso ou ações da seleção), com a linha fina por cima, sobre a barra de abas.
    @ViewBuilder
    private var bulkBar: some View {
        if let progress = model.bulkProgress {
            VStack(spacing: 0) {
                OrvyaDivider()
                VStack(alignment: .leading, spacing: 6) {
                    Text(model.bulkMessage ?? "Processando…").font(.orvya(.footnote))
                    ProgressView(value: progress)
                }
                .padding(.horizontal)
                .padding(.vertical, 12)
                .accessibilityIdentifier("matters.lote.progresso")
            }
            .background(Color.orvyaCanvas)
        } else if isSelecting {
            VStack(spacing: 0) {
                OrvyaDivider()
                bulkActions
            }
            .background(Color.orvyaCanvas)
        }
    }

    /// Ações da seleção em lote: o menu de ações, a contagem e "Todos".
    private var bulkActions: some View {
        HStack {
            Menu {
                Button { bulkSheet = .client } label: { Label("Alterar clientes", systemImage: "person.crop.circle") }
                Button { bulkSheet = .responsible } label: { Label("Alterar responsáveis", systemImage: "person.2") }
                Divider()
                Button { Task { await bulk(.markImportant) } } label: { Label("Marcar como importante", systemImage: "exclamationmark") }
                Button { Task { await bulk(.unmarkImportant) } } label: { Label("Remover marca de importante", systemImage: "exclamationmark") }
                Button { confirm = .close(selection.count) } label: { Label("Encerrar", systemImage: "archivebox") }
                Button { Task { await bulk(.activate) } } label: { Label("Ativar", systemImage: "arrow.uturn.backward") }
                Button { confirm = .monitor(selection.count) } label: { Label("Vincular ao tribunal", systemImage: "wifi") }
                Button { Task { await bulk(.unlink) } } label: { Label("Desvincular do tribunal", systemImage: "wifi.slash") }
                Divider()
                Button(role: .destructive) { confirm = .delete(selection.count) } label: { DestructiveLabel("Excluir", systemImage: "trash") }
            } label: {
                Label("Ações", systemImage: "ellipsis.circle")
                    .font(.orvya(.body, weight: .medium))
            }
            .disabled(selection.isEmpty || model.isBulkRunning)
            .accessibilityIdentifier("matters.lote.acoes")
            Spacer()
            Text(matterSelectionText(selection.count))
                .font(.orvya(.footnote))
                .foregroundStyle(Color.graphite)
            Spacer()
            if let total = loader.total, total > selection.count {
                Button(selectingAll ? "Selecionando…" : "Todos (\(total))") {
                    Task { await selectAll() }
                }
                .font(.orvya(.body, weight: .medium))
                .disabled(selectingAll)
                .accessibilityIdentifier("matters.lote.todos")
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 12)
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

    // MARK: - Ações por linha

    private func canEdit(_ item: MatterListItem) -> Bool {
        session.member?.canEditRecord(createdById: item.createdById, responsibleId: item.responsibleId) ?? false
    }

    private func canDelete(_ item: MatterListItem) -> Bool {
        session.member?.canDeleteRecord(createdById: item.createdById) ?? false
    }

    private func toggleImportant(_ item: MatterListItem) async {
        await matterPerform(toasts, success: item.isImportant ? "Marca de importante removida." : "Processo marcado como importante.") {
            try await model.service.setImportant(item.id, !item.isImportant)
        }
        await loader.reload()
    }

    private func toggleStatus(_ item: MatterListItem) async {
        let closing = item.status == "ACTIVE"
        await matterPerform(toasts, success: closing ? "O processo foi encerrado." : "O processo foi ativado.") {
            if closing {
                _ = try await model.service.close(item.id)
            } else {
                _ = try await model.service.reopen(item.id)
            }
        }
        await loader.reload()
    }

    private func deleteRow(_ item: MatterListItem) async {
        if await matterPerform(toasts, success: "O processo foi excluído", { try await model.service.delete(item.id) }) {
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

    // MARK: - Etiquetas dos filtros

    private struct Chip: Identifiable {
        let id: String
        let label: String
        let clear: () -> Void
    }

    private var chips: [Chip] {
        var out: [Chip] = []
        let f = model.filters
        if f.status != "ALL" {
            out.append(Chip(id: "status", label: "Situação: \(f.status == "ACTIVE" ? "Ativos" : "Encerrados")") { model.filters.status = "ALL" })
        }
        if let lm = f.lastMovement {
            var text = MatterLabels.lastMovementKind(lm.kind)
            if lm.from != nil || lm.to != nil {
                text += " \(lm.from.map { BR.date($0) } ?? "…") a \(lm.to.map { BR.date($0) } ?? "…")"
            }
            out.append(Chip(id: "lm", label: text) { model.filters.lastMovement = nil })
        }
        for id in f.responsibleIds {
            out.append(Chip(id: "r\(id)", label: "Responsável \(model.labels["user:\(id)"] ?? "")".trimmingCharacters(in: .whitespaces)) {
                model.filters.responsibleIds.removeAll { $0 == id }
            })
        }
        for id in f.clientIds {
            out.append(Chip(id: "c\(id)", label: "Contato \(model.labels["client:\(id)"] ?? "")".trimmingCharacters(in: .whitespaces)) {
                model.filters.clientIds.removeAll { $0 == id }
            })
        }
        if let team = f.teamId {
            out.append(Chip(id: "team", label: "Equipe \(model.labels["team:\(team)"] ?? "")".trimmingCharacters(in: .whitespaces)) { model.filters.teamId = nil })
        }
        if f.type != "ALL" {
            out.append(Chip(id: "type", label: MatterLabels.type(f.type)) { model.filters.type = "ALL" })
        }
        if f.important == true {
            out.append(Chip(id: "imp", label: "Importantes") { model.filters.important = nil })
        }
        for m in f.monitorStatus {
            out.append(Chip(id: "m\(m)", label: MatterLabels.monitorStatus(m)) { model.filters.monitorStatus.removeAll { $0 == m } })
        }
        for i in f.instances {
            out.append(Chip(id: "i\(i)", label: "Grau \(MatterLabels.instance(i))") { model.filters.instances = [] })
        }
        return out
    }
}

/// Linha da lista no padrão do Astrea: as partes em seminegrito e, embaixo, em grafite, o número do processo (com o
/// ícone do monitoramento: verde ativo, âmbar com problema), a classe e o juízo; cada linha some quando falta o dado.
struct MatterListRow: View {
    let item: MatterListItem

    var body: some View {
        let classe = item.actionType ?? (item.isCase ? "Extrajudicial" : nil)
        let juizo = item.forum.map { MatterCourtText.format($0.components(separatedBy: " / ")) }
        VStack(alignment: .leading, spacing: 4) {
            Text(item.title)
                .font(.orvya(.body, weight: .semibold))
                .foregroundStyle(Color.orvyaInk)
                .lineLimit(2)
            HStack(spacing: 6) {
                detail(Text(item.displayNumber).monospacedDigit())
                if item.isMonitored {
                    MatterMonitorIcon(monitored: item.isMonitored, status: item.monitorStatus)
                }
            }
            if let classe, !classe.isEmpty {
                detail(Text(classe))
            }
            if let juizo, !juizo.isEmpty {
                detail(Text(juizo))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// Linha de detalhe em grafite, numa linha só.
    private func detail(_ text: Text) -> some View {
        text
            .font(.orvya(.subheadline))
            .foregroundStyle(Color.graphite)
            .lineLimit(1)
    }
}

/// Folhas de parâmetro do lote.
enum MattersBulkSheet: String, Identifiable {
    case client, responsible
    var id: String { rawValue }
}

/// Confirmações do lote.
enum MattersBulkAskAction: Identifiable {
    case close(Int), monitor(Int), delete(Int)

    var id: String { "\(action.rawValue)" }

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
        case .close: "Somente os processos selecionados serão encerrados. Prazos, audiências e demais atividades abertas continuarão pendentes."
        case let .monitor(n): "Cada número CNJ distinto ocupará uma vaga de monitoramento (\(n == 1 ? "1 processo selecionado" : "\(n) processos selecionados"))."
        case .delete: "Esta operação irá excluir os processos, prazos e audiências vinculados e todas as informações relacionadas. Contatos e atendimentos serão mantidos; documentos e apensos serão desvinculados. Ela não poderá ser desfeita. Processos com lançamentos financeiros vinculados não serão excluídos."
        }
    }

    var confirmLabel: String {
        switch self {
        case .close: "Encerrar processos"
        case .monitor: "Confirmar"
        case .delete: "Excluir mesmo assim"
        }
    }
}

/// "Alterar clientes" / "Alterar responsáveis" do lote.
struct MattersBulkParamsSheet: View {
    let kind: MattersBulkSheet
    let count: Int
    let onApply: (_ clientId: String?, _ responsibleId: String?) -> Void

    @Environment(\.dismiss) var dismiss
    @State var client: SuggestOption? = nil
    @State var responsible: String? = nil

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(count == 1 ? "1 processo selecionado" : "\(count) processos selecionados").foregroundStyle(.secondary)
                    if kind == .client {
                        MatterSuggestField(title: "Novo cliente", type: .contact, selection: $client, placeholder: "Digite o nome do cliente")
                    } else {
                        MatterMemberField(title: "Responsável", userId: $responsible)
                    }
                }
            }
            .orvyaCanvas()
            .navigationTitle(kind == .client ? "Alterar clientes" : "Alterar responsáveis")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Cancelar") { dismiss() } }.orvyaHeaderTint() }
                ToolbarItem(placement: .confirmationAction) { Group {
                    Button("Aplicar") { onApply(client?.id, responsible) }
                        .disabled(kind == .client ? client == nil : responsible == nil)
                        .accessibilityIdentifier("matters.lote.aplicar")
                }.orvyaHeaderTint() }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
