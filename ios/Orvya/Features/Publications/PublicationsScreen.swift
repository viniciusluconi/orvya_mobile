import OrvyaKit
import SwiftUI

/// Rótulo com ícone do catálogo como `Image` simples (menus nativos e ações de deslizar só aceitam imagem e texto).
func pubLabel(_ title: String, _ icon: OIcon) -> some View {
    Label { Text(title) } icon: { Image(icon).renderingMode(.template) }
}

/// Ações de tratamento (linha, lote e página).
enum PubAction: String, Identifiable, Sendable {
    case complete, discard, restore, exclude
    var id: String { rawValue }

    func run(_ svc: PublicationsService, id: String) async throws {
        switch self {
        case .complete: _ = try await svc.complete(id: id)
        case .discard: _ = try await svc.discard(id: id)
        case .restore: _ = try await svc.restore(id: id)
        case .exclude: _ = try await svc.exclude(id: id)
        }
    }

    var singleSuccess: String {
        switch self {
        case .complete: "A publicação foi concluída."
        case .discard: "A publicação foi dispensada."
        case .restore: "A publicação voltou para Recebidas."
        case .exclude: "A publicação foi excluída do aplicativo."
        }
    }

    func done(_ n: Int) -> String {
        let noun = n == 1 ? "publicação" : "publicações"
        switch self {
        case .complete: return "\(n) \(noun) \(n == 1 ? "concluída" : "concluídas") com sucesso."
        case .discard: return "\(n) \(noun) \(n == 1 ? "dispensada" : "dispensadas") com sucesso."
        case .restore: return "\(n) \(noun) \(n == 1 ? "restaurada" : "restauradas") com sucesso."
        case .exclude: return "\(n) \(noun) \(n == 1 ? "excluída do aplicativo" : "excluídas do aplicativo") com sucesso."
        }
    }

    static func confirmTitle(_ action: PubAction, count: Int) -> String {
        if action == .exclude {
            return count > 1 ? "Estas \(count) publicações não são do escritório?" : "Esta publicação não é do escritório?"
        }
        return count > 1 ? "Dispensar \(count) publicações?" : "Dispensar publicação?"
    }

    static func confirmMessage(_ action: PubAction, count: Int) -> String {
        if action == .exclude {
            let arrived = count > 1 ? "elas chegaram" : "ela chegou"
            let removed = count > 1 ? "As publicações serão excluídas" : "A publicação será excluída"
            return "Use quando \(arrived) por engano (homônimo ou outro advogado). \(removed) do aplicativo e não voltará nas próximas capturas. Esta ação não pode ser desfeita."
        }
        return count > 1 ? "Elas ficarão na aba Dispensadas e poderão ser restauradas." : "Ela ficará na aba Dispensadas e poderá ser restaurada."
    }
}

/// Confirmação pendente (linha ou lote).
struct PubPendingConfirm: Identifiable {
    let action: PubAction
    let ids: [String]
    var id: String { action.rawValue + ids.joined(separator: ",") }
}

/// Fila do "Atividades" em lote: cada publicação é revisada no formulário de conclusão.
struct PubQueue: Identifiable {
    let id = UUID()
    let ids: [String]
}

/// Atividade sugerida pela triagem do Assistente (botão da linha).
struct PubSuggested: Identifiable {
    let publication: Publication
    let type: ActivityType
    let title: String
    let dueDate: LocalDate?
    let startAt: Date?
    let note: String?
    var id: String { publication.id + type.rawValue }
}

// MARK: - Tela raiz

/// Publicações (web: modules/publications): Recebidas → Concluídas | Dispensadas, com contadores, busca, período,
/// triagem do Assistente, tratamento por deslizar, seleção em lote, importação e configurações.
struct PublicationsScreen: View {
    @Environment(SessionStore.self) private var session
    @State private var model: PubListModel?

    var body: some View {
        Group {
            if session.me?.feature("publications") == false {
                PubLockedState(title: "Indisponível no seu plano", message: "As publicações não estão incluídas no plano do escritório.")
            } else if session.member?.can(.publicationsAccess) != true {
                PubLockedState(title: "Você não tem acesso às publicações",
                               message: "Seu perfil não permite ver publicações. Fale com o administrador do escritório.")
            } else if let model {
                PubListView(model: model)
            } else {
                OLoadingView()
            }
        }
        .navigationDestination(for: PubRoute.self) { route in
            switch route {
            case let .detail(id, context): PublicationDetailScreen(id: id, context: context)
            case .settings: PubSettingsScreen()
            }
        }
        .task {
            if model == nil { model = PubListModel(client: session.client) }
        }
    }
}

@MainActor
@Observable
final class PubListModel {
    let service: PublicationsService
    let captain: CaptainService
    var status: PublicationStatus = .received
    var searchText = ""
    private(set) var query = ""
    var period: PublicationPeriod = .all
    private(set) var counts: PublicationCounts?
    private(set) var countsError: Error?
    private(set) var loader: PagedLoader<Publication>
    private(set) var listID = 0
    private(set) var triage: [String: CaptainTriageSummary] = [:]
    var selecting = false
    var selection = Set<String>()
    private(set) var bulkBusy = false
    private(set) var selectingAll = false

    init(client: APIClient) {
        service = PublicationsService(client: client)
        captain = CaptainService(client: client)
        loader = PagedLoader { _ in Page(items: [], nextCursor: nil, total: 0) }
        loader = makeLoader()
    }

    var context: PubListContext { PubListContext(status: status, query: query, period: period) }
    var canSelect: Bool { status != .assigned }

    private func makeLoader() -> PagedLoader<Publication> {
        let service = service
        let status = status
        let q = query
        let period = period
        return PagedLoader { [weak self] cursor in
            if cursor == nil, let model = self { Task { await model.loadCounts() } }
            return try await service.list(status: status, query: q, period: period, limit: 20, cursor: cursor)
        }
    }

    /// Nova consulta (aba, busca ou período): a lista é recriada.
    func rebuild() {
        selection = []
        if !canSelect { selecting = false }
        loader = makeLoader()
        listID += 1
    }

    func commitSearch() {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed != query else { return }
        query = trimmed
        rebuild()
    }

    func loadCounts() async {
        do {
            counts = try await service.counts()
            countsError = nil
        } catch APIError.cancelled {
        } catch is CancellationError {
        } catch {
            if counts == nil { countsError = error }
        }
    }

    func refreshAll() async {
        await loadCounts()
        await loader.reload()
    }

    var triageKey: String { loader.items.map(\.id).joined(separator: ",") }

    func loadTriage() async {
        let missing = loader.items.map(\.id).filter { triage[$0] == nil }
        guard !missing.isEmpty else { return }
        guard let loaded = try? await captain.triageList(ids: missing) else { return }
        triage.merge(loaded) { _, new in new }
    }

    func triage(for id: String) -> CaptainTriageSummary? { triage[id] }

    func toggle(_ id: String) {
        if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
    }

    /// Seleção na ordem da lista.
    var orderedSelection: [String] {
        let ids = loader.items.map(\.id)
        let inList = ids.filter { selection.contains($0) }
        return inList + selection.filter { !ids.contains($0) }.sorted()
    }

    /// "Selecionar todas": percorre as páginas da lista atual (100 por vez).
    func selectAll() async throws {
        selectingAll = true
        defer { selectingAll = false }
        let ctx = context
        var cursor: String?
        var ids = Set<String>()
        repeat {
            let page = try await service.list(status: ctx.status, query: ctx.query, period: ctx.period, limit: 100, cursor: cursor)
            ids.formUnion(page.items.map(\.id))
            cursor = page.nextCursor
        } while cursor != nil
        selection = ids
    }

    /// Executa a ação em lote (cinco por vez); devolve as que falharam e a primeira mensagem de erro.
    func runBulk(_ action: PubAction, ids: [String]) async -> (failed: [String], message: String?) {
        bulkBusy = true
        defer { bulkBusy = false }
        let svc = service
        var failed: [String] = []
        var firstError: String?
        var offset = 0
        while offset < ids.count {
            let chunk = Array(ids[offset..<min(ids.count, offset + 5)])
            let results = await withTaskGroup(of: (String, String?).self, returning: [(String, String?)].self) { group in
                for id in chunk {
                    group.addTask {
                        do {
                            try await action.run(svc, id: id)
                            return (id, nil)
                        } catch {
                            return (id, pubErrorText(error))
                        }
                    }
                }
                var out: [(String, String?)] = []
                for await r in group { out.append(r) }
                return out
            }
            for (id, message) in results where message != nil {
                failed.append(id)
                if firstError == nil { firstError = message }
            }
            offset += 5
        }
        return (failed, firstError)
    }
}

// MARK: - Lista

private struct PubListView: View {
    @Bindable var model: PubListModel
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(AppRouter.self) private var router
    @State private var confirm: PubPendingConfirm?
    @State private var suggested: PubSuggested?
    @State private var showImport = false
    @State private var badges = Badges.shared

    private var readOnly: Bool { session.me?.isReadOnly == true }
    private var tz: TimeZone { session.me?.timeZone ?? .current }
    private var noPlan: Bool { (session.me?.plan?.limits.publicationNames ?? 0) == 0 }

    var body: some View {
        VStack(spacing: 0) {
            header
            content
        }
        .oScreenBackground()
        .safeAreaInset(edge: .bottom) {
            if model.selecting { PubSelectionBar(model: model, readOnly: readOnly, perform: perform) }
        }
        .toolbar { toolbar }
        .sheet(isPresented: $showImport) {
            PubImportSheet {
                model.status = .received
                model.rebuild()
            }
        }
        .sheet(item: $suggested) { s in
            PubActivitySheet(publication: s.publication, type: s.type, presetTitle: s.title, presetDue: s.dueDate,
                             presetStart: s.startAt, presetNote: s.note) {
                Task { await model.loader.reload() }
            }
        }
        .confirmationDialog(confirm.map { PubAction.confirmTitle($0.action, count: $0.ids.count) } ?? "",
                            isPresented: isPresent($confirm), titleVisibility: .visible, presenting: confirm) { item in
            Button(item.action == .exclude ? "Excluir do aplicativo" : "Dispensar", role: item.action == .exclude ? .destructive : nil) {
                Task { await run(item.action, ids: item.ids) }
            }
            Button("Cancelar", role: .cancel) {}
        } message: { item in
            Text(PubAction.confirmMessage(item.action, count: item.ids.count))
        }
        .onChange(of: model.status) { _, _ in model.rebuild() }
        .onChange(of: model.period) { _, _ in model.rebuild() }
        .onChange(of: ChangeFeed.shared.version(for: .publications)) { _, _ in
            Task { await model.refreshAll() }
        }
        .task(id: model.searchText) {
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            model.commitSearch()
        }
        .task(id: model.triageKey) {
            guard badges.assistantVisible else { return }
            await model.loadTriage()
        }
        .task { if model.counts == nil { await model.loadCounts() } }
    }

    // MARK: Cabeçalho

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            OTabs(selection: $model.status, tabs: tabItems)
                .accessibilityIdentifier("publications.tabs")
            VStack(alignment: .leading, spacing: OSpace.sm) {
                OSearchField(text: $model.searchText, placeholder: "Pesquisar publicações", identifier: "publications.search") {
                    model.commitSearch()
                }
                if model.period != .all {
                    HStack(spacing: OSpace.sm) {
                        OChip(title: model.period.label, icon: .calendar, isSelected: true) { model.period = .all }
                            .accessibilityLabel("Período: \(model.period.label). Toque para remover")
                        Spacer()
                    }
                }
                if noPlan {
                    OBanner("A captura automática é dos planos pagos. A importação continua disponível.", tone: .primary)
                }
            }
            .padding(.horizontal, OSpace.page)
            .padding(.vertical, OSpace.md)
            ODivider()
        }
        .background(Color.oBackground)
    }

    private var tabItems: [(value: PublicationStatus, title: String, count: Int?)] {
        var out: [(value: PublicationStatus, title: String, count: Int?)] = []
        for s in PublicationStatus.allCases {
            out.append((value: s, title: s.tabLabel, count: model.counts?.count(for: s)))
        }
        return out
    }

    // MARK: Conteúdo

    @ViewBuilder private var content: some View {
        if model.counts == nil, let error = model.countsError {
            OErrorState(error: error) { await model.refreshAll() }
        } else if model.counts == nil {
            OSkeletonList()
            Spacer(minLength: 0)
        } else if model.counts?.isEmpty == true, model.query.isEmpty, model.period == .all {
            emptyOffice
        } else {
            list
        }
    }

    private var emptyOffice: some View {
        ScrollView {
            VStack(spacing: OSpace.md) {
                IconView(.bullhorn, size: 26)
                    .foregroundStyle(Color.oPrimary)
                    .frame(width: 60, height: 60)
                    .background(Circle().fill(Color.oPrimarySoft))
                Text("Receba e trate as publicações do seu escritório").font(.oHeadline).multilineTextAlignment(.center)
                Text("Cadastre os nomes a acompanhar nos diários oficiais.").font(.oSubheadline).foregroundStyle(Color.oTextMuted)
                    .multilineTextAlignment(.center)
                OButton("Configurar publicações", icon: .cog) { router.path.append(PubRoute.settings) }
                    .accessibilityIdentifier("publications.empty.settings")
                if !readOnly {
                    OButton("Importar publicações", icon: .fileUpload, variant: .outline) { showImport = true }
                }
            }
            .frame(maxWidth: 420)
            .padding(OSpace.xxl)
            .frame(maxWidth: .infinity)
            .padding(.top, OSpace.xxxl)
        }
        .refreshable { await model.refreshAll() }
    }

    private var list: some View {
        OPagedList(model.loader, emptyIcon: emptyIcon, emptyTitle: emptyTitle, emptyMessage: emptyMessage) { p in
            row(p)
        }
        .id(model.listID)
        .accessibilityIdentifier("publications.list")
    }

    @ViewBuilder private func row(_ p: Publication) -> some View {
        let triage = badges.assistantVisible ? model.triage(for: p.id) : nil
        let selectable = model.selecting && p.statusValue != .assigned
        Group {
            if model.selecting {
                Button {
                    if selectable { model.toggle(p.id) }
                } label: {
                    HStack(alignment: .top, spacing: OSpace.md) {
                        PubSelectMark(isOn: model.selection.contains(p.id)).padding(.top, OSpace.md)
                        PubRow(publication: p, tz: tz, triage: triage, onSuggested: nil)
                    }
                }
                .buttonStyle(.plain)
                .disabled(!selectable)
            } else {
                NavigationLink(value: PubRoute.detail(id: p.id, context: model.context)) {
                    PubRow(publication: p, tz: tz, triage: triage, onSuggested: suggestionAction(p, triage: triage))
                }
            }
        }
        .accessibilityIdentifier("publications.item")
        .swipeActions(edge: .leading, allowsFullSwipe: true) { leadingSwipe(p) }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) { trailingSwipe(p) }
        .contextMenu { menu(p) }
    }

    private func suggestionAction(_ p: Publication, triage: CaptainTriageSummary?) -> (() -> Void)? {
        guard !readOnly, p.statusValue == .received, let deadline = triage?.deadline,
              session.member?.canCreateActivity(.deadline) == true else { return nil }
        return {
            suggested = PubSuggested(publication: p, type: .deadline, title: deadline.title, dueDate: deadline.dueDate, startAt: nil,
                                     note: deadline.title.nilIfBlank.map { "Sugestão do Assistente: \($0)." })
        }
    }

    @ViewBuilder private func leadingSwipe(_ p: Publication) -> some View {
        if !readOnly, !model.selecting {
            if p.statusValue == .received {
                Button { Task { await run(.complete, ids: [p.id]) } } label: { pubLabel("Concluir", .check) }
                    .tint(Color.oSuccess)
            } else if p.statusValue == .rejected {
                Button { Task { await run(.restore, ids: [p.id]) } } label: { pubLabel("Restaurar", .undo) }
                    .tint(Color.oPrimary)
            }
        }
    }

    @ViewBuilder private func trailingSwipe(_ p: Publication) -> some View {
        if !readOnly, !model.selecting, p.statusValue != .assigned {
            // Sem `role: .destructive`: a lista tiraria a linha antes da confirmação.
            Button { confirm = PubPendingConfirm(action: .exclude, ids: [p.id]) } label: { pubLabel("Excluir", .trashAlt) }
                .tint(Color.oDanger)
                .accessibilityLabel("Não é do escritório (excluir)")
            if p.statusValue == .received {
                Button { confirm = PubPendingConfirm(action: .discard, ids: [p.id]) } label: { pubLabel("Dispensar", .archive) }
                    .tint(Color.oTextMuted)
            }
        }
    }

    @ViewBuilder private func menu(_ p: Publication) -> some View {
        if let n = p.processNumber {
            Button { pubCopy(n, message: "Número do processo copiado.", toasts: toasts) } label: { pubLabel("Copiar número do processo", .copy) }
        }
        if let m = p.matter {
            Button { router.push(.matter(id: m.id)) } label: { pubLabel("Abrir processo", .folder) }
        }
        if !readOnly {
            if p.statusValue == .received {
                Button { Task { await run(.complete, ids: [p.id]) } } label: { pubLabel("Concluir", .check) }
                Button { confirm = PubPendingConfirm(action: .discard, ids: [p.id]) } label: { pubLabel("Dispensar", .archive) }
            }
            if p.statusValue == .rejected {
                Button { Task { await run(.restore, ids: [p.id]) } } label: { pubLabel("Restaurar", .undo) }
            }
            if p.statusValue != .assigned {
                Button(role: .destructive) { confirm = PubPendingConfirm(action: .exclude, ids: [p.id]) } label: {
                    pubLabel("Não é do escritório", .trashAlt)
                }
            }
        }
    }

    private var emptyIcon: OIcon {
        if !model.query.isEmpty || model.period != .all { return .search }
        return model.status == .received ? .checkCircle : .bullhorn
    }

    private var emptyTitle: String {
        if !model.query.isEmpty || model.period != .all { return "Nenhuma publicação encontrada" }
        switch model.status {
        case .received: return "Tudo tratado por aqui!"
        case .assigned: return "Nenhuma publicação concluída"
        case .rejected: return "Nenhuma publicação dispensada"
        }
    }

    private var emptyMessage: String? {
        model.status == .received && model.query.isEmpty && model.period == .all ? "Não há publicações aguardando tratamento." : nil
    }

    // MARK: Barra

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Picker(selection: $model.period) {
                    ForEach(PublicationPeriod.allCases, id: \.self) { Text($0.label).tag($0) }
                } label: {
                    pubLabel("Período", .calendar)
                }
                .pickerStyle(.menu)
                Divider()
                if model.canSelect, !readOnly, model.loader.items.isEmpty == false {
                    Button {
                        withAnimation { model.selecting.toggle() }
                        if !model.selecting { model.selection = [] }
                    } label: {
                        pubLabel(model.selecting ? "Cancelar seleção" : "Selecionar", .checkSquare)
                    }
                    .accessibilityIdentifier("publications.select")
                }
                Button { showImport = true } label: { pubLabel("Importar publicações", .fileUpload) }
                    .disabled(readOnly)
                    .accessibilityIdentifier("publications.import")
                Button { router.path.append(PubRoute.settings) } label: { pubLabel("Configurar publicações", .cog) }
                    .accessibilityIdentifier("publications.settings")
            } label: {
                IconView(.ellipsisV, size: 20).foregroundStyle(Color.oText)
            }
            .accessibilityLabel("Mais opções")
            .accessibilityIdentifier("publications.menu")
        }
    }

    // MARK: Ações

    private func perform(_ action: PubAction) {
        let ids = model.orderedSelection
        guard !ids.isEmpty else { return }
        switch action {
        case .discard, .exclude: confirm = PubPendingConfirm(action: action, ids: ids)
        case .complete, .restore: Task { await run(action, ids: ids) }
        }
    }

    private func run(_ action: PubAction, ids: [String]) async {
        guard !ids.isEmpty, !readOnly, !model.bulkBusy else { return }
        let result = await model.runBulk(action, ids: ids)
        let ok = ids.count - result.failed.count
        if ids.count == 1 {
            if result.failed.isEmpty { toasts.success(action.singleSuccess) } else { toasts.error(result.message ?? APIError.genericMessage) }
        } else if result.failed.isEmpty {
            toasts.success(action.done(ok))
        } else if ok > 0 {
            toasts.error("\(ok) de \(ids.count) publicações alteradas. \(result.failed.count) não \(result.failed.count == 1 ? "pôde ser alterada" : "puderam ser alteradas"): \(result.message ?? ""). As que falharam permanecem selecionadas.")
        } else {
            toasts.error("Nenhuma das \(result.failed.count) publicações foi alterada. \(result.message ?? "")")
        }
        if model.selecting {
            model.selection = Set(result.failed)
            if result.failed.isEmpty { model.selecting = false }
        }
        for id in ids where !result.failed.contains(id) { model.loader.remove(id: id) }
        await model.loadCounts()
        await Badges.shared.refreshPublications()
        ChangeFeed.shared.bump(.matters)
    }
}

// MARK: - Barra de seleção

private struct PubSelectionBar: View {
    @Bindable var model: PubListModel
    let readOnly: Bool
    let perform: (PubAction) -> Void
    @Environment(ToastCenter.self) private var toasts
    @State private var queue: PubQueue?

    var body: some View {
        VStack(spacing: OSpace.sm) {
            HStack {
                Text(model.selection.isEmpty ? "Nenhuma selecionada" : PubText.count(model.selection.count, "selecionada", "selecionadas"))
                    .font(.oFootnoteMedium)
                    .foregroundStyle(Color.oTextMuted)
                Spacer()
                if model.selectingAll || model.bulkBusy {
                    ProgressView()
                } else if let total = model.loader.total, model.selection.count < total {
                    OTextLink("Selecionar todas (\(total))") {
                        Task {
                            do { try await model.selectAll() } catch { toasts.error(error) }
                        }
                    }
                    .font(.oFootnoteMedium)
                } else if !model.selection.isEmpty {
                    OTextLink("Limpar seleção") { model.selection = [] }.font(.oFootnoteMedium)
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: OSpace.sm) {
                    if model.status == .received {
                        OButton("Atividades", icon: .calendarPlus, variant: .outline, size: .small) { queue = PubQueue(ids: model.orderedSelection) }
                        OButton("Concluir", icon: .check, size: .small) { perform(.complete) }
                        OButton("Dispensar", icon: .archive, variant: .secondary, size: .small) { perform(.discard) }
                    } else if model.status == .rejected {
                        OButton("Restaurar", icon: .undo, size: .small) { perform(.restore) }
                    }
                    OButton("Não é do escritório", icon: .trashAlt, variant: .dangerGhost, size: .small) { perform(.exclude) }
                }
            }
            .disabled(model.selection.isEmpty || model.bulkBusy || readOnly)
        }
        .padding(.horizontal, OSpace.page)
        .padding(.vertical, OSpace.md)
        .background(Color.oSurface)
        .overlay(alignment: .top) { ODivider() }
        .sheet(item: $queue) { q in
            PubBulkActivitiesFlow(queue: q) { id in
                model.selection.remove(id)
                ChangeFeed.shared.bump(.publications)
            }
        }
    }
}

/// Marca de seleção redonda da linha.
struct PubSelectMark: View {
    let isOn: Bool
    var body: some View {
        ZStack {
            Circle().fill(isOn ? Color.oPrimary : Color.oSurface)
            Circle().strokeBorder(isOn ? Color.oPrimary : Color.oBorder, lineWidth: 1.5)
            if isOn { IconView(.check, size: 13).foregroundStyle(Color.oOnPrimary) }
        }
        .frame(width: 22, height: 22)
        .accessibilityHidden(true)
    }
}

// MARK: - Linha

/// Linha da lista: data, diário, processo, situação, trecho, triagem do Assistente e atividades criadas.
struct PubRow: View {
    let publication: Publication
    let tz: TimeZone
    let triage: CaptainTriageSummary?
    let onSuggested: (() -> Void)?

    var body: some View {
        let p = publication
        VStack(alignment: .leading, spacing: 6) {
            topLine(p)
            if let title = processTitle(p) {
                Text(title)
                    .font(.oSubheadline)
                    .foregroundStyle(p.matter != nil ? Color.oPrimaryText : Color.oText)
                    .monospacedDigit()
                    .lineLimit(2)
            }
            excerpt(p)
            if let t = triage, let line = PubTriageLine.make(t) {
                PubCaptainBox {
                    Text(line).font(.oFootnote).lineLimit(3)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Assistente: \(String(line.characters))")
            }
            footer(p)
            if let onSuggested {
                Button(action: onSuggested) {
                    HStack(spacing: 6) {
                        IconView(.captain, size: 14)
                        Text("Atividade sugerida").font(.oFootnoteMedium)
                    }
                    .foregroundStyle(Color.oCaptain)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 30)
                    .background(Capsule().fill(Color.oCaptainSoft))
                    .overlay(Capsule().strokeBorder(Color.oCaptain.opacity(0.3), lineWidth: 1))
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("publications.item.suggested")
            }
        }
        .padding(.vertical, OSpace.md)
        .contentShape(Rectangle())
    }

    private func topLine(_ p: Publication) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: OSpace.sm) {
            Text(BR.date(p.publishedAt, timeZone: tz)).font(.oSubheadlineMedium).foregroundStyle(Color.oText).monospacedDigit()
            if let j = p.journal, !j.isEmpty {
                Text(j).font(.oSubheadline).foregroundStyle(Color.oTextMuted).lineLimit(1)
            }
            Spacer(minLength: 0)
            if let t = triage, p.statusValue == .received {
                OBadge(t.urgencyValue.label, tone: PubStyle.urgencyTone(t.urgencyValue), style: .soft)
            }
            if let s = p.statusValue, s != .received {
                OBadge(s.label, tone: PubStyle.tone(s), style: .soft)
            }
        }
    }

    private func processTitle(_ p: Publication) -> String? {
        if let m = p.matter { return m.fullTitle(processNumber: p.processNumber) }
        return p.processNumber
    }

    private func excerpt(_ p: Publication) -> some View {
        let text = PubText.excerpt(p.content)
        return Text(text.isEmpty ? "Conteúdo da publicação não informado." : text)
            .font(.oSubheadline)
            .foregroundStyle(Color.oTextMuted)
            .lineLimit(triage == nil ? 3 : 2)
    }

    @ViewBuilder private func footer(_ p: Publication) -> some View {
        let lines = footerLines(p)
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(lines, id: \.self) { Text($0) }
            }
            .font(.oCaption)
            .foregroundStyle(Color.oTextSubtle)
        }
    }

    private func footerLines(_ p: Publication) -> [String] {
        var out: [String] = []
        if p.matter != nil {
            if p.activitiesCount > 0 { out.append(PubText.count(p.activitiesCount, "atividade criada", "atividades criadas")) }
        } else if p.statusValue == .received, p.cnjNumber != nil {
            out.append(p.matterSuggestion != nil ? "Processo com o mesmo número encontrado." : "Nenhum processo cadastrado com este número.")
        }
        if let who = p.treatedByName, let at = p.treatedAt, p.statusValue != .received {
            out.append("\(p.statusValue == .assigned ? "Concluída" : "Dispensada") por \(who) em \(BR.dateTime(at, timeZone: tz))")
        }
        return out
    }
}
