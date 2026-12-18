import OrvyaKit
import SwiftUI

/// Aba, busca e período da lista de onde a publicação foi aberta (a página navega pela mesma lista).
struct PublicationListContext: Hashable, Sendable {
    var status: PublicationStatus
    var query: String
    var period: PublicationPeriod
}

/// Ações de tratamento em lote (sem endpoint em lote: uma chamada por publicação, cinco por vez).
enum PublicationBulkAction: String, Identifiable, Sendable {
    case complete, discard, restore, exclude
    var id: String { rawValue }

    var running: String {
        switch self {
        case .complete: "Concluindo"
        case .discard: "Dispensando"
        case .restore: "Restaurando"
        case .exclude: "Excluindo do aplicativo"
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

    func run(_ svc: PublicationsService, id: String) async throws {
        switch self {
        case .complete: _ = try await svc.complete(id: id)
        case .discard: _ = try await svc.discard(id: id)
        case .restore: _ = try await svc.restore(id: id)
        case .exclude: _ = try await svc.exclude(id: id)
        }
    }
}

/// Publicações: Recebidas → Concluídas | Dispensadas, com contadores, período, busca, seleção e tratamento em lote.
struct PublicationsListView: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts

    @State private var status: PublicationStatus = .received
    @State private var searchText = ""
    @State private var query = ""
    @State private var period: PublicationPeriod = .all
    @State private var counts: PublicationCounts?
    @State private var countsError: Error?
    @State private var loader: PagedLoader<Publication>?
    @State private var selection = Set<String>()
    @State private var editMode: EditMode = .inactive
    @State private var showImport = false
    @State private var bulkBusy = false
    @State private var selectingAll = false
    @State private var pendingConfirm: PublicationBulkAction?
    @State private var rowConfirm: RowConfirm?
    @State private var activitiesQueue: PublicationQueue?
    @State private var showSettings = false
    /// Triagem guardada do Assistente por publicação (lida sem gastar créditos).
    @State private var triage: [String: CaptainTriageSummary] = [:]

    init() {}

    struct RowConfirm: Identifiable {
        let action: PublicationBulkAction
        let publication: Publication
        var id: String { action.rawValue + publication.id }
    }

    private var service: PublicationsService { PublicationsService(client: session.client) }
    private var readOnly: Bool { session.me?.isReadOnly == true }
    private var canAccess: Bool { session.member?.can(.publicationsAccess) == true }
    private var selectable: Bool { status != .assigned && !readOnly }
    private var noPlan: Bool { (session.me?.plan?.limits.publicationNames ?? 0) == 0 }
    private var context: PublicationListContext { PublicationListContext(status: status, query: query, period: period) }

    var body: some View {
        Group {
            if session.me?.feature("publications") == false {
                PubLockedView(title: "Indisponível no seu plano", message: "As publicações não estão incluídas no plano do escritório.")
            } else if !canAccess {
                PubLockedView(title: "Você não tem acesso às publicações", message: "Seu perfil não permite ver publicações. Fale com o administrador do escritório.")
            } else {
                content
            }
        }
        .navigationTitle("Publicações")
        .hidesTabBar(editMode.isEditing)
        .toolbar { toolbar }
        .navigationDestination(isPresented: $showSettings) { PublicationSettingsView() }
        .sheet(isPresented: $showImport) {
            PublicationImportSheet {
                status = .received
                Task { await refreshAll() }
            }
        }
        .sheet(item: $activitiesQueue) { queue in
            PublicationBulkActivitiesFlow(queue: queue) { id in
                selection.remove(id)
                Task { await refreshAll() }
            }
        }
        .confirmationDialog(confirmTitle(pendingConfirm, count: selection.count), isPresented: Binding(get: { pendingConfirm != nil }, set: { if !$0 { pendingConfirm = nil } }),
                            titleVisibility: .visible, presenting: pendingConfirm) { action in
            Button(action == .exclude ? "Excluir do aplicativo" : "Dispensar", role: action == .exclude ? .destructive : nil) {
                Task { await runBulk(action) }
            }
            Button("Cancelar", role: .cancel) {}
        } message: { action in
            Text(confirmMessage(action, count: selection.count))
        }
        .confirmationDialog(confirmTitle(rowConfirm?.action, count: 1), isPresented: Binding(get: { rowConfirm != nil }, set: { if !$0 { rowConfirm = nil } }),
                            titleVisibility: .visible, presenting: rowConfirm) { item in
            Button(item.action == .exclude ? "Excluir do aplicativo" : "Dispensar", role: item.action == .exclude ? .destructive : nil) {
                Task { await runSingle(item.action, item.publication) }
            }
            Button("Cancelar", role: .cancel) {}
        } message: { item in
            Text(confirmMessage(item.action, count: 1))
        }
        .task(id: session.contextVersion) {
            guard canAccess, session.me?.feature("publications") != false else { return }
            await loadCounts()
        }
        .task(id: context) {
            guard canAccess, session.me?.feature("publications") != false else { return }
            selection = []
            let svc = service
            let ctx = context
            let next = PagedLoader<Publication> { cursor in
                try await svc.list(status: ctx.status, query: ctx.query, period: ctx.period, limit: 20, cursor: cursor)
            }
            loader = next
            await next.reload()
        }
        .task(id: searchText) {
            // A busca vale ao parar de digitar (350 ms), como nas demais listagens.
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed != query { query = trimmed }
        }
        // Urgência e resumo da triagem do Assistente para as publicações carregadas (as novas páginas também).
        .task(id: triageKey) { await loadTriage() }
        .onChange(of: status) { _, _ in
            // Concluídas não têm seleção: sai do modo de seleção (a barra de baixo sumia e a de abas ficava escondida).
            if !selectable, editMode.isEditing { editMode = .inactive }
        }
    }

    // MARK: Conteúdo

    @ViewBuilder private var content: some View {
        if counts == nil && countsError == nil {
            LoadingStateView()
        } else if let countsError, counts == nil {
            ErrorStateView(error: countsError) { await refreshAll() }
        } else if counts?.isEmpty == true {
            emptyOffice
        } else {
            list
        }
    }

    private var emptyOffice: some View {
        OrvyaUnavailableView {
            Label("Receba e trate as publicações do seu escritório", systemImage: "newspaper")
        } description: {
            Text("Cadastre os nomes a acompanhar nos diários oficiais.")
        } actions: {
            // Botões do design system (principal e secundário), na largura dos estados de erro.
            NavigationLink { PublicationSettingsView() } label: { Text("Configurar publicações") }
                .buttonStyle(.orvyaPrimary)
                .frame(maxWidth: 260)
                .accessibilityIdentifier("publications.configurar.vazio")
            if !readOnly {
                Button("Importar publicações") { showImport = true }
                    .buttonStyle(.orvyaSecondary)
                    .frame(maxWidth: 260)
            }
        }
        .refreshable { await refreshAll() }
    }

    private var list: some View {
        List(selection: selectable ? $selection : nil) {
            Group {
                Section {
                    Picker("Situação das publicações", selection: $status) {
                        ForEach(PublicationStatus.allCases, id: \.self) { s in
                            Text(tabTitle(s)).tag(s)
                        }
                    }
                    .pickerStyle(.segmented)
                    .listRowSeparator(.hidden)
                    .accessibilityIdentifier("publications.abas")
                    if noPlan {
                        BannerView(text: "A captura automática é dos planos pagos. A importação continua disponível.", tone: .info, systemImage: "info.circle")
                            .listRowSeparator(.hidden)
                    }
                    if period != .all {
                        HStack {
                            Label(period.label, systemImage: "calendar")
                                .font(.orvya(.footnote))
                            Spacer()
                            Button("Limpar") { period = .all }
                                .font(.orvya(.footnote))
                                .buttonStyle(.borderless)
                                .accessibilityLabel("Remover filtro de período")
                        }
                        .listRowSeparator(.hidden)
                    }
                    if editMode.isEditing, selectable, let total = loader?.total, total > 0 {
                        HStack {
                            Text(selection.isEmpty ? "Nenhuma selecionada" : PubText.count(selection.count, "selecionada", "selecionadas"))
                                .font(.orvya(.footnote)).foregroundStyle(Color.graphite)
                            Spacer()
                            if selectingAll {
                                ProgressView()
                            } else if selection.count < total {
                                Button("Selecionar todas (\(total))") { Task { await selectAll() } }
                                    .font(.orvya(.footnote))
                                    .buttonStyle(.borderless)
                                    .accessibilityIdentifier("publications.selecionarTodas")
                            } else {
                                Button("Limpar seleção") { selection = [] }
                                    .font(.orvya(.footnote))
                                    .buttonStyle(.borderless)
                            }
                        }
                    }
                }
                rows
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .listStyle(.plain)
        .environment(\.editMode, $editMode)
        .orvyaSearch(text: $searchText, prompt: "Buscar publicações") { query = searchText.trimmingCharacters(in: .whitespacesAndNewlines) }
        // Rolar os resultados da pesquisa recolhe o teclado.
        .scrollDismissesKeyboard(.immediately)
        .refreshable { await refreshAll() }
        .accessibilityIdentifier("publications.lista")
        .overlay {
            if bulkBusy {
                ProgressView("Atualizando publicações…")
                    .padding(20)
                    .orvyaSurface(RoundedRectangle(cornerRadius: 12))
            }
        }
    }

    @ViewBuilder private var rows: some View {
        if let loader {
            if !loader.loadedOnce && loader.isLoading {
                ProgressView().frame(maxWidth: .infinity).listRowSeparator(.hidden)
            } else if let error = loader.error, loader.items.isEmpty {
                ErrorStateView(error: error) { await loader.reload() }
                    .listRowSeparator(.hidden)
            } else if loader.items.isEmpty {
                emptyList.listRowSeparator(.hidden)
            } else {
                ForEach(loader.items) { p in
                    NavigationLink {
                        // Fora do caminho do roteador: os links do detalhe (processo, atividade) abrem pelo destino.
                        PublicationDetailView(id: p.id, context: context)
                            .environment(\.routePresentation, .pushView)
                    } label: {
                        PublicationRow(publication: p, timeZone: session.me?.timeZone ?? .saoPaulo, triage: triage[p.id])
                    }
                    .accessibilityIdentifier("publications.item")
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) { swipe(p) }
                    .swipeActions(edge: .leading, allowsFullSwipe: true) { leadingSwipe(p) }
                    .contextMenu { menu(p) }
                    .task { await loader.loadMoreIfNeeded(current: p) }
                }
                if loader.isLoadingMore {
                    ProgressView().frame(maxWidth: .infinity).listRowSeparator(.hidden)
                }
            }
        }
    }

    @ViewBuilder private var emptyList: some View {
        if !query.isEmpty || period != .all {
            EmptyStateView(title: "Nenhuma publicação encontrada", systemImage: "magnifyingglass")
        } else if status == .received {
            EmptyStateView(title: "Tudo tratado por aqui!", message: "Não há publicações aguardando tratamento.", systemImage: "checkmark.seal")
        } else {
            EmptyStateView(title: status == .assigned ? "Nenhuma publicação concluída" : "Nenhuma publicação dispensada", systemImage: "newspaper")
        }
    }

    // MARK: Ações por linha

    @ViewBuilder private func swipe(_ p: Publication) -> some View {
        if !readOnly, p.statusValue != .assigned {
            // Sem `role: .destructive`: com ele a lista tira a linha antes da confirmação e ela volta se a pessoa desistir.
            Button { rowConfirm = RowConfirm(action: .exclude, publication: p) } label: {
                Label("Excluir", systemImage: OrvyaIcon.delete)
            }
            .tint(Color.statusDanger)
            .accessibilityLabel("Não é do escritório (excluir)")
            if p.statusValue == .received {
                Button { rowConfirm = RowConfirm(action: .discard, publication: p) } label: {
                    Label("Dispensar", systemImage: "archivebox")
                }
                .tint(.gray)
            }
        }
    }

    @ViewBuilder private func leadingSwipe(_ p: Publication) -> some View {
        if !readOnly {
            if p.statusValue == .received {
                Button { Task { await runSingle(.complete, p) } } label: { Label("Concluir", systemImage: OrvyaIcon.complete) }
                    .tint(Color.statusSuccess)
            } else if p.statusValue == .rejected {
                Button { Task { await runSingle(.restore, p) } } label: { Label("Restaurar", systemImage: "arrow.uturn.backward") }
                    .tint(Color.brandPrimary)
            }
        }
    }

    @ViewBuilder private func menu(_ p: Publication) -> some View {
        if let n = p.processNumber {
            Button { pubCopy(n, message: "Número do processo copiado.", toasts: toasts) } label: { Label("Copiar número do processo", systemImage: OrvyaIcon.copy) }
        }
        if !readOnly {
            if p.statusValue == .received {
                Button { Task { await runSingle(.complete, p) } } label: { Label("Concluir", systemImage: OrvyaIcon.complete) }
                Button { rowConfirm = RowConfirm(action: .discard, publication: p) } label: { Label("Dispensar", systemImage: "archivebox") }
            }
            if p.statusValue == .rejected {
                Button { Task { await runSingle(.restore, p) } } label: { Label("Restaurar", systemImage: "arrow.uturn.backward") }
            }
            if p.statusValue != .assigned {
                Button(role: .destructive) { rowConfirm = RowConfirm(action: .exclude, publication: p) } label: {
                    DestructiveLabel("Não é do escritório (excluir)", systemImage: OrvyaIcon.delete)
                }
            }
        }
    }

    // MARK: Barra

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if canAccess, session.me?.feature("publications") != false {
            // Como nas demais listas: "Selecionar" fica no menu (com o ícone da seleção) e, na seleção, só o "OK".
            ToolbarItemGroup(placement: .topBarTrailing) { Group {
                if editMode.isEditing {
                    Button("OK") {
                        withAnimation { editMode = .inactive }
                        selection = []
                    }
                    .disabled(bulkBusy)
                    .accessibilityIdentifier("publications.selecaoFim")
                } else {
                    Menu {
                        Picker("Período", selection: $period) {
                            ForEach(PublicationPeriod.allCases, id: \.self) { Text($0.label).tag($0) }
                        }
                        Divider()
                        Button { showImport = true } label: { Label("Importar publicações", systemImage: "square.and.arrow.down") }
                            .disabled(readOnly)
                            .accessibilityIdentifier("publications.importar")
                        Button { showSettings = true } label: { Label("Configurar publicações", systemImage: "gearshape") }
                            .accessibilityIdentifier("publications.configurar")
                        if selectable, loader?.items.isEmpty == false {
                            Divider()
                            Button { withAnimation { editMode = .active } } label: { Label("Selecionar", systemImage: OrvyaIcon.select) }
                                .accessibilityIdentifier("publications.selecionar")
                        }
                    } label: {
                        Label("Mais opções", systemImage: OrvyaIcon.more)
                    }
                    .accessibilityIdentifier("publications.menu")
                }
            }.orvyaHeaderTint() }
            if editMode.isEditing, selectable {
                ToolbarItemGroup(placement: .bottomBar) {
                    if status == .received {
                        Button("Atividades") { activitiesQueue = PublicationQueue(ids: orderedSelection) }
                            .disabled(selection.isEmpty || bulkBusy)
                            .accessibilityIdentifier("publications.lote.atividades")
                        Spacer()
                        Button("Concluir") { Task { await runBulk(.complete) } }
                            .disabled(selection.isEmpty || bulkBusy)
                            .accessibilityIdentifier("publications.lote.concluir")
                        Spacer()
                        Button("Dispensar") { pendingConfirm = .discard }
                            .disabled(selection.isEmpty || bulkBusy)
                    } else {
                        Button("Restaurar") { Task { await runBulk(.restore) } }
                            .disabled(selection.isEmpty || bulkBusy)
                    }
                    Spacer()
                    Button("Excluir", role: .destructive) { pendingConfirm = .exclude }
                        .disabled(selection.isEmpty || bulkBusy)
                        .accessibilityLabel("Não é do escritório (excluir)")
                }
            }
        }
    }

    private var orderedSelection: [String] {
        let ids = loader?.items.map(\.id) ?? []
        let inList = ids.filter { selection.contains($0) }
        return inList + selection.filter { !ids.contains($0) }.sorted()
    }

    private func tabTitle(_ s: PublicationStatus) -> String {
        guard let c = counts?.count(for: s) else { return s.tabLabel }
        return "\(s.tabLabel) (\(c))"
    }

    private func confirmTitle(_ action: PublicationBulkAction?, count: Int) -> String {
        switch action {
        case .exclude: count > 1 ? "Estas \(count) publicações não são do escritório?" : "Esta publicação não é do escritório?"
        default: count > 1 ? "Dispensar \(count) publicações?" : "Dispensar publicação?"
        }
    }

    private func confirmMessage(_ action: PublicationBulkAction, count: Int) -> String {
        if action == .exclude {
            return "Use quando \(count > 1 ? "elas chegaram" : "ela chegou") por engano (homônimo ou outro advogado). \(count > 1 ? "As publicações serão excluídas" : "A publicação será excluída") do aplicativo e não voltará nas próximas capturas. Esta ação não pode ser desfeita."
        }
        return count > 1 ? "Elas ficarão na aba Dispensadas e poderão ser restauradas." : "Ela ficará na aba Dispensadas e poderá ser restaurada."
    }

    // MARK: Dados

    private var triageKey: String {
        guard CaptainStore.shared.isVisible else { return "" }
        return (loader?.items.map(\.id) ?? []).joined(separator: ",")
    }

    private func loadTriage() async {
        guard CaptainStore.shared.isVisible, let ids = loader?.items.map(\.id) else { return }
        let missing = ids.filter { triage[$0] == nil }
        guard !missing.isEmpty else { return }
        guard let loaded = try? await CaptainService(client: session.client).triageList(ids: missing) else { return }
        triage.merge(loaded) { _, new in new }
    }

    private func loadCounts() async {
        do {
            let loaded = try await service.counts()
            counts = loaded
            countsError = nil
            PublicationsBadge.shared.update(loaded)
        } catch APIError.cancelled {
        } catch {
            countsError = error
        }
    }

    private func refreshAll() async {
        await loadCounts()
        await loader?.reload()
    }

    /// "Selecionar todos os resultados": percorre as páginas da lista atual (100 por vez).
    private func selectAll() async {
        selectingAll = true
        defer { selectingAll = false }
        let svc = service
        let ctx = context
        var cursor: String?
        var ids = Set<String>()
        do {
            repeat {
                let page = try await svc.list(status: ctx.status, query: ctx.query, period: ctx.period, limit: 100, cursor: cursor)
                ids.formUnion(page.items.map(\.id))
                cursor = page.nextCursor
            } while cursor != nil
            selection = ids
        } catch {
            toasts.error(error)
        }
    }

    private func runSingle(_ action: PublicationBulkAction, _ p: Publication) async {
        do {
            try await action.run(service, id: p.id)
            switch action {
            case .complete: toasts.success("A publicação foi concluída.")
            case .discard: toasts.success("A publicação foi dispensada.")
            case .restore: toasts.success("A publicação voltou para Recebidas.")
            case .exclude: toasts.success("A publicação foi excluída do aplicativo.")
            }
            loader?.remove(id: p.id)
            await loadCounts()
        } catch {
            toasts.error(error)
        }
    }

    /// Cinco por vez; as que falham continuam selecionadas.
    private func runBulk(_ action: PublicationBulkAction) async {
        guard !bulkBusy, !readOnly else { return }
        let ids = orderedSelection
        guard !ids.isEmpty else { return }
        bulkBusy = true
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
                            return (id, (error as? LocalizedError)?.errorDescription ?? APIError.genericMessage)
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
        bulkBusy = false
        let ok = ids.count - failed.count
        if failed.isEmpty {
            toasts.success(action.done(ok))
        } else if ok > 0 {
            toasts.error("\(ok) de \(ids.count) publicações alteradas. \(failed.count) não \(failed.count == 1 ? "pôde ser alterada" : "puderam ser alteradas"): \(firstError ?? ""). As que falharam permanecem selecionadas.")
        } else {
            toasts.error(failed.count == 1 ? "A publicação não foi alterada. \(firstError ?? "")" : "Nenhuma das \(failed.count) publicações foi alterada. \(firstError ?? "")")
        }
        selection = Set(failed)
        if failed.isEmpty { editMode = .inactive }
        await refreshAll()
    }
}

/// Linha da lista: data, diário, processo (vinculado ou sugerido), situação, trecho e atividades criadas.
struct PublicationRow: View {
    let publication: Publication
    let timeZone: TimeZone
    /// Triagem guardada do Assistente (urgência e resumo), quando houver.
    var triage: CaptainTriageSummary? = nil

    var body: some View {
        let p = publication
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(BR.date(p.publishedAt, timeZone: timeZone)).font(.orvya(.subheadline, weight: .semibold))
                if let j = p.journal, !j.isEmpty { Text(j).font(.orvya(.subheadline)).foregroundStyle(Color.graphite).lineLimit(1) }
                Spacer(minLength: 0)
                if let t = triage, p.statusValue == .received { CaptainUrgencyTag(urgency: t.urgencyValue) }
                if let s = p.statusValue, s != .received { StatusBadge(text: s.label, tone: s.tone) }
            }
            if let number = p.processNumber {
                Group {
                    if let m = p.matter {
                        Text(m.fullTitle(processNumber: number)).foregroundStyle(Color.brandPrimary)
                    } else {
                        Text(number)
                    }
                }
                .font(.orvya(.footnote).monospacedDigit())
                .lineLimit(2)
            } else if let m = p.matter {
                Text(m.fullTitle()).font(.orvya(.footnote)).foregroundStyle(Color.brandPrimary).lineLimit(2)
            }
            if let t = triage, let line = Self.captainLine(t) {
                // A triagem do Assistente numa caixa azul clara (a identidade do Assistente, como no web): o ato, o prazo
                // sugerido e o resumo; o trecho da publicação segue embaixo, mais curto.
                HStack(alignment: .top, spacing: 8) {
                    CaptainEmblemMark(size: 14)
                        .padding(.top, 2)
                    Text(line)
                        .font(.orvya(.footnote))
                        .lineLimit(3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Color.captainBlock, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.captainBlockBorder, lineWidth: 1))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Assistente: \(String(line.characters))")
            }
            let excerpt = PubText.excerpt(p.content)
            Text(excerpt.isEmpty ? "Conteúdo da publicação não informado." : excerpt)
                .font(.orvya(.subheadline))
                .foregroundStyle(excerpt.isEmpty || triage != nil ? Color.graphite : Color.orvyaInk)
                .lineLimit(triage == nil ? 3 : 2)
            VStack(alignment: .leading, spacing: 2) {
                if p.matter != nil {
                    if p.activitiesCount > 0 {
                        Text(p.activitiesCount == 1 ? "1 atividade criada" : "\(p.activitiesCount) atividades criadas")
                    }
                } else if p.statusValue == .received, p.cnjNumber != nil {
                    if p.matterSuggestion != nil {
                        Text("Processo com o mesmo número encontrado.")
                    } else {
                        Text("Nenhum processo cadastrado com este número.")
                    }
                }
                if let who = p.treatedByName, let at = p.treatedAt, p.statusValue != .received {
                    Text("\(p.statusValue == .assigned ? "Concluída" : "Dispensada") por \(who) em \(BR.dateTime(at, timeZone: timeZone))")
                }
            }
            .font(.orvya(.caption))
            .foregroundStyle(Color.graphite)
        }
        .accessibilityElement(children: .combine)
    }

    /// Linha da triagem, como no web: o ato (em destaque), " · prazo sugerido até dd/mm/aaaa" (no azul do Assistente) e
    /// " — o resumo" (em cinza). Nula quando a triagem não tem nada a mostrar.
    static func captainLine(_ t: CaptainTriageSummary) -> AttributedString? {
        let act = t.actDescription.nilIfBlank ?? t.actLabel.nilIfBlank
        guard act != nil || !t.summary.isEmpty else { return nil }
        var line = AttributedString()
        if let act {
            var a = AttributedString(act)
            a.font = Font.orvya(.footnote, weight: .semibold)
            a.foregroundColor = Color.orvyaInk
            line += a
        }
        if let due = t.deadline?.dueDate {
            var lead = AttributedString(act == nil ? "Prazo sugerido até " : " · prazo sugerido até ")
            lead.foregroundColor = Color.orvyaInk
            var date = AttributedString(BR.date(due))
            date.font = Font.orvya(.footnote, weight: .semibold).monospacedDigit()
            date.foregroundColor = Color.captainAccent
            line += lead + date
        }
        if !t.summary.isEmpty {
            var summary = AttributedString(line.characters.isEmpty ? t.summary : " — \(t.summary)")
            summary.foregroundColor = Color.graphite
            line += summary
        }
        return line
    }
}

/// Fila de "Adicionar atividades" em lote: cada publicação é revisada no formulário de conclusão.
struct PublicationQueue: Identifiable {
    let id = UUID()
    let ids: [String]
}
