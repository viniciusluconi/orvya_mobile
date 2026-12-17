import OrvyaKit
import SwiftUI

/// Operações de controle de uma busca (linha, lote e detalhe).
enum LsOperation: String, Sendable {
    case retry, pause, resume, remove

    func run(_ svc: LawsuitSearchService, id: String) async throws {
        switch self {
        case .retry: _ = try await svc.retry(id: id)
        case .pause: _ = try await svc.pause(id: id)
        case .resume: _ = try await svc.resume(id: id)
        case .remove: try await svc.remove(id: id)
        }
    }

    func success(isLink: Bool) -> String {
        switch self {
        case .retry: isLink ? "Sincronização agendada. O monitoramento continua em segundo plano." : "Busca reiniciada. Avisaremos quando o resultado estiver pronto."
        case .pause: "Busca pausada."
        case .resume: "Busca retomada."
        case .remove: "Busca removida."
        }
    }

    static let removeMessage = "A busca será interrompida e seu histórico será removido. Processos já importados continuam cadastrados e monitorados."
}

/// Monitor de buscas (web: modules/lawsuitSearch, ResultsPage): consultas por processo, por advogado (OAB) e processos
/// em monitoramento, com situação, resultados, controles e nova busca. Enquanto houver busca pendente, a lista se
/// atualiza sozinha.
struct LawsuitSearchScreen: View {
    @Environment(SessionStore.self) private var session
    @State private var model: LsListModel?

    var body: some View {
        Group {
            if session.me?.feature("lawsuitSearch") == false {
                PubLockedState(title: "Busca automática indisponível",
                               message: "A busca automática de processos está desativada para o seu escritório.")
            } else if let model {
                LsListView(model: model)
            } else {
                OLoadingView()
            }
        }
        .task {
            if model == nil { model = LsListModel(client: session.client) }
        }
    }
}

@MainActor
@Observable
final class LsListModel {
    static let pageSize = 25
    let service: LawsuitSearchService
    var group: LawsuitSearchGroup = .individual
    var status: LawsuitSearchStatusFilter?
    var searchText = ""
    private(set) var query = ""
    private(set) var loader: PagedLoader<LawsuitSearch>
    private(set) var listID = 0
    var selecting = false
    var selection = Set<String>()
    private(set) var busy = false
    @ObservationIgnored private var wasPending: [String: Bool] = [:]

    init(client: APIClient) {
        service = LawsuitSearchService(client: client)
        loader = PagedLoader { _ in Page(items: [], nextCursor: nil, total: 0) }
        loader = makeLoader()
    }

    private func makeLoader() -> PagedLoader<LawsuitSearch> {
        let service = service
        let group = group
        let status = group == .links ? nil : status
        let q = query
        return PagedLoader { cursor in
            try await service.list(group: group, status: status, query: q, limit: LsListModel.pageSize, cursor: cursor)
        }
    }

    func rebuild() {
        selection = []
        wasPending = [:]
        loader = makeLoader()
        listID += 1
    }

    func commitSearch() {
        let trimmed = String(searchText.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        guard trimmed != query else { return }
        query = trimmed
        rebuild()
    }

    var hasPending: Bool { loader.items.contains(where: \.isPending) }

    /// Atualização periódica: com mais de uma página carregada, atualiza no lugar as linhas da primeira (recarregar
    /// encolheria a lista e a rolagem pularia).
    func poll() async {
        guard hasPending else { return }
        if loader.items.count > Self.pageSize {
            let status = group == .links ? nil : status
            if let page = try? await service.list(group: group, status: status, query: query, limit: Self.pageSize, cursor: nil) {
                for item in page.items { loader.replace(item) }
            }
        } else {
            await loader.reload()
        }
    }

    /// Buscas que saíram de "em andamento" desde a última leitura (para o aviso).
    func finished() -> [LawsuitSearch] {
        var out: [LawsuitSearch] = []
        for s in loader.items {
            let before = wasPending[s.id]
            wasPending[s.id] = s.isPending
            if before == true, !s.isPending, !s.isPaused, !s.isSuspended { out.append(s) }
        }
        return out
    }

    var selectedRows: [LawsuitSearch] { loader.items.filter { selection.contains($0.id) } }

    func toggle(_ id: String) {
        if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
    }

    /// Uma chamada por busca; devolve as que falharam e a primeira mensagem.
    func operate(_ op: LsOperation, _ rows: [LawsuitSearch]) async -> (failed: [String], message: String?) {
        busy = true
        defer { busy = false }
        var failed: [String] = []
        var message: String?
        for s in rows {
            do {
                try await op.run(service, id: s.id)
            } catch {
                failed.append(s.id)
                message = message ?? pubErrorText(error)
            }
        }
        return (failed, message)
    }
}

private struct LsListView: View {
    @Bindable var model: LsListModel
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(AppRouter.self) private var router
    @State private var showNew = false
    @State private var toRemove: [LawsuitSearch]?

    private var readOnly: Bool { session.me?.isReadOnly == true }
    private var canCreate: Bool { !readOnly && session.member?.can(.recordsCreate) == true }
    private var tz: TimeZone { session.me?.timeZone ?? .current }

    var body: some View {
        VStack(spacing: 0) {
            header
            OPagedList(model.loader, emptyIcon: emptyIcon, emptyTitle: emptyTitle, emptyMessage: emptyMessage) { s in
                row(s)
            }
            .id(model.listID)
            .accessibilityIdentifier("lawsuitSearch.list")
        }
        .oScreenBackground()
        .safeAreaInset(edge: .bottom) {
            if model.selecting { selectionBar }
        }
        .toolbar { toolbar }
        .sheet(isPresented: $showNew) {
            LawsuitSearchFormScreen(initialKind: model.group == .batch ? .oab : .cnj) { created in
                if model.group != created || model.status != nil {
                    model.group = created
                    model.status = nil
                }
            }
        }
        .confirmationDialog(removeTitle, isPresented: isPresent($toRemove), titleVisibility: .visible, presenting: toRemove) { rows in
            Button(rows.count > 1 ? "Remover buscas" : "Remover", role: .destructive) { Task { await operate(.remove, rows) } }
            Button("Cancelar", role: .cancel) {}
        } message: { _ in
            Text(LsOperation.removeMessage)
        }
        .onChange(of: model.group) { _, _ in model.rebuild() }
        .onChange(of: model.status) { _, _ in model.rebuild() }
        .onChange(of: ChangeFeed.shared.version(for: .lawsuitSearches)) { _, _ in
            Task { await model.loader.reload() }
        }
        .task(id: model.searchText) {
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            model.commitSearch()
        }
        .task(id: model.listID) {
            // Sem SSE para o Monitor: relê enquanto houver busca, importação automática ou coleta pendente.
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                guard !Task.isCancelled else { break }
                guard model.hasPending else { _ = model.finished(); continue }
                await model.poll()
                announce(model.finished())
            }
        }
    }

    private var removeTitle: String {
        guard let rows = toRemove else { return "" }
        return rows.count > 1 ? "Remover \(PubText.count(rows.count, "busca", "buscas"))?" : "Remover busca?"
    }

    // MARK: Cabeçalho

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            OTabs(selection: $model.group, tabs: groupTabs)
                .accessibilityIdentifier("lawsuitSearch.tabs")
            OSearchField(text: $model.searchText, placeholder: model.group == .links ? "Número CNJ" : "Número CNJ ou OAB",
                         identifier: "lawsuitSearch.search") {
                model.commitSearch()
            }
            .padding(.horizontal, OSpace.page)
            .padding(.top, OSpace.md)
            if model.group != .links {
                OChips(selection: $model.status, options: statusOptions)
            } else if let total = model.loader.total {
                Text("\(PubText.count(total, "processo", "processos")) em monitoramento")
                    .font(.oFootnote).foregroundStyle(Color.oTextMuted)
                    .padding(.horizontal, OSpace.page)
                    .padding(.vertical, OSpace.sm)
            }
            ODivider()
        }
        .background(Color.oBackground)
    }

    private var groupTabs: [(LawsuitSearchGroup, String)] {
        LawsuitSearchGroup.allCases.map { ($0, $0.label) }
    }

    private var statusOptions: [(LawsuitSearchStatusFilter?, String)] {
        var out: [(LawsuitSearchStatusFilter?, String)] = [(nil, "Todas")]
        for s in LawsuitSearchStatusFilter.allCases { out.append((s, s.label)) }
        return out
    }

    // MARK: Linhas

    @ViewBuilder private func row(_ s: LawsuitSearch) -> some View {
        Group {
            if model.selecting {
                Button { model.toggle(s.id) } label: {
                    HStack(alignment: .top, spacing: OSpace.md) {
                        PubSelectMark(isOn: model.selection.contains(s.id)).padding(.top, OSpace.md)
                        LsRow(search: s, tz: tz)
                    }
                }
                .buttonStyle(.plain)
            } else {
                NavigationLink(value: AppRoute.lawsuitSearch(id: s.id)) {
                    LsRow(search: s, tz: tz)
                }
            }
        }
        .accessibilityIdentifier("lawsuitSearch.item")
        .swipeActions(edge: .trailing, allowsFullSwipe: false) { swipe(s) }
        .contextMenu { menu(s) }
    }

    private func canRetry(_ s: LawsuitSearch) -> Bool { canCreate && s.status == "FAILED" && s.canRetry != false }

    @ViewBuilder private func swipe(_ s: LawsuitSearch) -> some View {
        if !model.selecting {
            if !readOnly, s.canManageSearch {
                Button { toRemove = [s] } label: { pubLabel("Remover", .trashAlt) }
                    .tint(Color.oDanger)
            }
            if canRetry(s) {
                Button { Task { await operate(.retry, [s]) } } label: { pubLabel(s.isLink ? "Sincronizar" : "Tentar de novo", .syncAlt) }
                    .tint(Color.oPrimary)
            }
            if canCreate, s.canPauseSearch {
                Button { Task { await operate(.pause, [s]) } } label: { pubLabel("Pausar", .pause) }
                    .tint(Color.oWarning)
            }
            if canCreate, s.canResumeSearch {
                Button { Task { await operate(.resume, [s]) } } label: { pubLabel("Retomar", .play) }
                    .tint(Color.oSuccess)
            }
        }
    }

    @ViewBuilder private func menu(_ s: LawsuitSearch) -> some View {
        if let n = s.cnjFormatted, !n.isEmpty {
            Button { pubCopy(n, message: "Número do processo copiado.", toasts: toasts) } label: { pubLabel("Copiar número", .copy) }
        }
        if let m = s.matterId {
            Button { router.push(.matter(id: m)) } label: { pubLabel("Abrir processo", .folder) }
        }
        if canRetry(s) {
            Button { Task { await operate(.retry, [s]) } } label: { pubLabel(s.isLink ? "Tentar sincronizar novamente" : "Tentar novamente", .syncAlt) }
        }
        if canCreate, s.canPauseSearch {
            Button { Task { await operate(.pause, [s]) } } label: { pubLabel("Pausar busca", .pause) }
        }
        if canCreate, s.canResumeSearch {
            Button { Task { await operate(.resume, [s]) } } label: { pubLabel("Retomar busca", .play) }
        }
        if !readOnly, s.canManageSearch {
            Button(role: .destructive) { toRemove = [s] } label: { pubLabel("Remover busca", .trashAlt) }
        }
    }

    private var filtered: Bool { !model.query.isEmpty || (model.group != .links && model.status != nil) }

    private var emptyIcon: OIcon {
        if filtered { return .search }
        return model.group == .links ? .monitorCloud : .globe
    }

    private var emptyTitle: String {
        if filtered { return "Nenhum registro encontrado" }
        return model.group == .links ? "Nenhum processo em monitoramento" : "Nenhuma consulta feita"
    }

    private var emptyMessage: String? {
        if filtered { return nil }
        return model.group == .links
            ? "Vincule um processo ao tribunal para acompanhá-lo aqui."
            : "Busque processos pelo número CNJ, pela OAB ou por tribunal no menu ⋮ › Buscar processos."
    }

    // MARK: Barra

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Button { showNew = true } label: { pubLabel("Buscar processos", .search) }
                    .disabled(!canCreate)
                    .accessibilityIdentifier("lawsuitSearch.new")
                if !readOnly, model.selecting || !model.loader.items.isEmpty {
                    Button {
                        withAnimation { model.selecting.toggle() }
                        if !model.selecting { model.selection = [] }
                    } label: {
                        pubLabel(model.selecting ? "Cancelar seleção" : "Selecionar", .checkSquare)
                    }
                    .accessibilityIdentifier("lawsuitSearch.select")
                }
            } label: {
                IconView(.ellipsisV, size: 20).foregroundStyle(Color.oText)
            }
            .accessibilityLabel("Mais opções")
            .accessibilityIdentifier("lawsuitSearch.menu")
        }
    }

    private var selectionBar: some View {
        let rows = model.selectedRows
        let retry = rows.filter { canRetry($0) }
        let pause = rows.filter { canCreate && $0.canPauseSearch }
        let resume = rows.filter { canCreate && $0.canResumeSearch }
        let remove = readOnly ? [] : rows.filter(\.canManageSearch)
        let items = model.loader.items
        return VStack(spacing: OSpace.sm) {
            HStack {
                Text(rows.isEmpty ? "Nenhuma selecionada" : PubText.count(rows.count, "selecionada", "selecionadas"))
                    .font(.oFootnoteMedium).foregroundStyle(Color.oTextMuted)
                Spacer()
                if model.busy {
                    ProgressView()
                } else {
                    OTextLink(!items.isEmpty && model.selection.count == items.count ? "Limpar seleção" : "Selecionar todas") {
                        model.selection = model.selection.count == items.count ? [] : Set(items.map(\.id))
                    }
                    .font(.oFootnoteMedium)
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: OSpace.sm) {
                    OButton("Tentar novamente (\(retry.count))", icon: .syncAlt, variant: .outline, size: .small) {
                        Task { await operate(.retry, retry) }
                    }
                    .disabled(retry.isEmpty)
                    OButton("Pausar (\(pause.count))", icon: .pause, variant: .outline, size: .small) {
                        Task { await operate(.pause, pause) }
                    }
                    .disabled(pause.isEmpty)
                    OButton("Retomar (\(resume.count))", icon: .play, variant: .outline, size: .small) {
                        Task { await operate(.resume, resume) }
                    }
                    .disabled(resume.isEmpty)
                    OButton("Remover (\(remove.count))", icon: .trashAlt, variant: .dangerGhost, size: .small) {
                        toRemove = remove
                    }
                    .disabled(remove.isEmpty)
                }
            }
            .disabled(model.busy)
        }
        .padding(.horizontal, OSpace.page)
        .padding(.vertical, OSpace.md)
        .background(Color.oSurface)
        .overlay(alignment: .top) { ODivider() }
    }

    // MARK: Ações

    private func operate(_ op: LsOperation, _ rows: [LawsuitSearch]) async {
        guard !rows.isEmpty, !model.busy else { return }
        let result = await model.operate(op, rows)
        if result.failed.isEmpty {
            toasts.success(rows.count == 1 ? op.success(isLink: rows[0].isLink) : "\(rows.count) buscas atualizadas.")
            if model.selecting { model.selecting = false }
        } else {
            toasts.error((rows.count > 1 ? "\(rows.count - result.failed.count) de \(rows.count) buscas atualizadas. " : "")
                + (result.message ?? APIError.genericMessage))
        }
        model.selection = Set(result.failed)
        await model.loader.reload()
        _ = model.finished()
    }

    /// Avisa quando uma busca acompanhada nesta tela sai de "em andamento".
    private func announce(_ items: [LawsuitSearch]) {
        for s in items {
            if s.isLink {
                if s.status == "FAILED" {
                    toasts.error("Não foi possível sincronizar \(s.title): \(s.errorMessage ?? "tente novamente.")")
                } else {
                    toasts.success("Monitoramento de \(s.title) sincronizado.")
                }
            } else if s.status == "FAILED" {
                toasts.error("Busca \(s.title) não concluída: \(s.errorMessage ?? "tente novamente.")")
            } else {
                let found = s.status == "NOT_FOUND" ? "nenhum processo encontrado" : PubText.count(s.resultCount, "processo encontrado", "processos encontrados")
                toasts.success("Busca \(s.title) concluída: \(found).")
            }
        }
    }
}

/// Linha do Monitor: busca (número, OAB ou processo), tipo/fonte, data, situação e resultados.
struct LsRow: View {
    let search: LawsuitSearch
    let tz: TimeZone

    var body: some View {
        let s = search
        let situation = s.situation
        HStack(alignment: .top, spacing: OSpace.md) {
            IconTile(icon: icon, tone: PubStyle.tone(situation.tone), size: 36)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: OSpace.sm) {
                    Text(s.title).font(.oHeadline).foregroundStyle(Color.oText).monospacedDigit().lineLimit(2)
                    Spacer(minLength: OSpace.sm)
                    OBadge(situation.label, tone: PubStyle.tone(situation.tone), style: .soft)
                }
                Text(s.isLink ? (s.matterTitle ?? "Processo cadastrado") : s.kindLabel)
                    .font(.oSubheadline).foregroundStyle(Color.oTextMuted).lineLimit(2)
                if let meta = metaLine {
                    Text(meta).font(.oCaption).foregroundStyle(Color.oTextSubtle).lineLimit(1)
                }
                HStack(spacing: 6) {
                    Text(s.resultSummary).font(.oFootnoteMedium).foregroundStyle(Color.oText)
                    if s.isPending { ProgressView().controlSize(.small) }
                }
            }
        }
        .padding(.vertical, OSpace.md)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var icon: OIcon {
        if search.isLink { return .monitorCloud }
        return search.kind == .oab ? .idCard : .search
    }

    private var metaLine: String? {
        var parts: [String] = []
        if let source = search.sourceLabel, !source.isEmpty { parts.append(source) }
        if let at = search.createdAt { parts.append((search.isLink ? "desde " : "") + BR.dateTime(at, timeZone: tz)) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
