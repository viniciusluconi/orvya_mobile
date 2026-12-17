import OrvyaKit
import SwiftUI

/// Filtros do Monitor de buscas (aba, situação e busca por CNJ/OAB).
struct LawsuitSearchFilter: Hashable, Sendable {
    var group: LawsuitSearchGroup
    var status: LawsuitSearchStatusFilter?
    var query: String
}

/// Operações de controle de uma busca (linha, lote e detalhe).
enum LawsuitSearchOperation: String, Sendable {
    case retry, pause, resume, remove

    var label: String {
        switch self {
        case .retry: "Tentar novamente"
        case .pause: "Pausar busca"
        case .resume: "Retomar busca"
        case .remove: "Remover busca"
        }
    }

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
}

let lawsuitRemoveMessage = "A busca será interrompida e seu histórico será removido. Processos já importados continuam cadastrados e monitorados."

/// Monitor de buscas: buscas por processo, por advogado (OAB) e vínculos em monitoramento, com situação, resultados e
/// controles. Enquanto houver busca pendente, a lista se atualiza a cada 2,5 s.
struct LawsuitSearchView: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(AppRouter.self) private var router

    @State private var group: LawsuitSearchGroup = .individual
    @State private var status: LawsuitSearchStatusFilter?
    @State private var searchText = ""
    @State private var query = ""
    @State private var loader: PagedLoader<LawsuitSearch>?
    @State private var selection = Set<String>()
    @State private var editMode: EditMode = .inactive
    @State private var busy = false
    @State private var toRemove: LawsuitSearch?
    @State private var confirmBulkRemove = false
    @State private var showNew = false
    @State private var wasPending: [String: Bool] = [:]

    init() {}

    /// Buscas por página da lista.
    private static let pageSize = 25

    private var service: LawsuitSearchService { LawsuitSearchService(client: session.client) }
    private var enabled: Bool { session.me?.feature("lawsuitSearch") != false }
    private var readOnly: Bool { session.me?.isReadOnly == true }
    private var canCreate: Bool { enabled && !readOnly && session.member?.can(.recordsCreate) == true }
    private var filter: LawsuitSearchFilter { LawsuitSearchFilter(group: group, status: group == .links ? nil : status, query: query) }

    var body: some View {
        Group {
            if !enabled {
                PubLockedView(title: "Busca automática indisponível", message: "A busca automática de processos está desativada para o seu escritório.")
            } else {
                list
            }
        }
        .navigationTitle("Monitor de buscas")
        .hidesTabBar(editMode.isEditing)
        .toolbar { toolbar }
        .navigationDestination(isPresented: $showNew) {
            LawsuitNewSearchView(initialKind: group == .batch ? .oab : .cnj) { created in
                group = created
                status = nil
                Task { await loader?.reload() }
            }
        }
        .confirmationDialog("Remover busca?", isPresented: Binding(get: { toRemove != nil }, set: { if !$0 { toRemove = nil } }), titleVisibility: .visible, presenting: toRemove) { s in
            Button("Remover", role: .destructive) { Task { await operate(.remove, [s]) } }
            Button("Cancelar", role: .cancel) {}
        } message: { _ in
            Text(lawsuitRemoveMessage)
        }
        // Só as que a pessoa pode remover, como no item "Remover buscas (n)" do menu (antes contava e enviava todas as
        // selecionadas, e as demais voltavam com erro).
        .confirmationDialog("Remover \(PubText.count(removableRows.count, "busca", "buscas"))?", isPresented: $confirmBulkRemove, titleVisibility: .visible) {
            Button("Remover buscas", role: .destructive) { Task { await operate(.remove, removableRows) } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text(lawsuitRemoveMessage)
        }
        .task(id: filter) {
            guard enabled else { return }
            selection = []
            let svc = service
            let f = filter
            let next = PagedLoader<LawsuitSearch> { cursor in
                try await svc.list(group: f.group, status: f.status, query: f.query, limit: Self.pageSize, cursor: cursor)
            }
            loader = next
            wasPending = [:]
            await next.reload()
            track(next.items)
            // Polling enquanto houver busca, importação automática ou coleta pendente (não há SSE para o Monitor).
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                guard !Task.isCancelled else { break }
                guard next.items.contains(where: \.isPending) else { continue }
                if next.items.count > Self.pageSize {
                    // A pessoa rolou e carregou mais páginas: recarregar voltaria só à primeira (a lista encolhia e a rolagem
                    // pulava a cada 2,5 s). Atualiza no lugar as linhas da primeira página; as demais, ao puxar para atualizar.
                    if let page = try? await svc.list(group: f.group, status: f.status, query: f.query, limit: Self.pageSize, cursor: nil) {
                        for item in page.items { next.replace(item) }
                    }
                } else {
                    await next.reload()
                }
                track(next.items)
            }
        }
        .task(id: searchText) {
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            let trimmed = String(searchText.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
            if trimmed != query { query = trimmed }
        }
    }

    private var list: some View {
        List(selection: readOnly ? nil : $selection) {
            Group {
                Section {
                    Picker("Seções do Monitor de buscas", selection: $group) {
                        ForEach(LawsuitSearchGroup.allCases, id: \.self) { Text(short($0)).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowSeparator(.hidden)
                    .accessibilityIdentifier("lawsuit.abas")
                    if group != .links {
                        Picker("Situação", selection: $status) {
                            Text("Todas as situações").tag(LawsuitSearchStatusFilter?.none)
                            ForEach(LawsuitSearchStatusFilter.allCases, id: \.self) { Text($0.label).tag(Optional($0)) }
                        }
                        .accessibilityIdentifier("lawsuit.situacao")
                    } else if let total = loader?.total {
                        Text("\(PubText.count(total, "processo", "processos")) em monitoramento").font(.orvya(.footnote)).foregroundStyle(Color.graphite)
                    }
                }
                rows
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .listStyle(.plain)
        .environment(\.editMode, $editMode)
        .orvyaSearch(text: $searchText, prompt: group == .links ? "Número CNJ" : "Número CNJ ou OAB") { query = String(searchText.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40)) }
        // Rolar os resultados da pesquisa recolhe o teclado.
        .scrollDismissesKeyboard(.immediately)
        .refreshable { await loader?.reload() }
        .accessibilityIdentifier("lawsuit.lista")
        .overlay {
            if busy {
                ProgressView().padding(20).orvyaSurface(RoundedRectangle(cornerRadius: 12))
            }
        }
    }

    @ViewBuilder private var rows: some View {
        if let loader {
            if !loader.loadedOnce && loader.isLoading {
                ProgressView().frame(maxWidth: .infinity).listRowSeparator(.hidden)
            } else if let error = loader.error, loader.items.isEmpty {
                ErrorStateView(error: error) { await loader.reload() }.listRowSeparator(.hidden)
            } else if loader.items.isEmpty {
                empty.listRowSeparator(.hidden)
            } else {
                ForEach(loader.items) { s in
                    NavigationLink {
                        LawsuitSearchDetailView(id: s.id, canCreate: canCreate)
                            .environment(\.routePresentation, .pushView)
                    } label: {
                        LawsuitSearchRow(search: s, timeZone: session.me?.timeZone ?? .saoPaulo)
                    }
                    .accessibilityIdentifier("lawsuit.item")
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) { swipe(s) }
                    .contextMenu { menu(s) }
                    .task { await loader.loadMoreIfNeeded(current: s) }
                }
                if loader.isLoadingMore { ProgressView().frame(maxWidth: .infinity).listRowSeparator(.hidden) }
            }
        }
    }

    @ViewBuilder private var empty: some View {
        if !query.isEmpty || (group != .links && status != nil) {
            EmptyStateView(title: "Nenhum registro encontrado", systemImage: "magnifyingglass")
        } else if group == .links {
            EmptyStateView(title: "Nenhum processo em monitoramento", message: "Vincule um processo ao tribunal para acompanhá-lo aqui.", systemImage: "dot.radiowaves.left.and.right")
        } else {
            OrvyaUnavailableView {
                Label("Nenhuma consulta feita", systemImage: "magnifyingglass")
            } actions: {
                Button("Buscar processos") { showNew = true }
                    .buttonStyle(.orvyaPrimary)
                    .frame(maxWidth: 260)
                    .disabled(!canCreate)
            }
        }
    }

    @ViewBuilder private func swipe(_ s: LawsuitSearch) -> some View {
        if !readOnly, s.canManageSearch {
            // Sem `role: .destructive`: com ele a lista tira a linha antes da confirmação e ela volta se a pessoa desistir.
            Button { toRemove = s } label: { Label("Remover", systemImage: OrvyaIcon.delete) }
                .tint(Color.statusDanger)
        }
        if canCreate, s.status == "FAILED", s.canRetry != false {
            Button { Task { await operate(.retry, [s]) } } label: { Label(s.isLink ? "Sincronizar" : "Tentar novamente", systemImage: "arrow.clockwise") }
                .tint(Color.brandPrimary)
        }
        if canCreate, s.canPauseSearch {
            Button { Task { await operate(.pause, [s]) } } label: { Label("Pausar", systemImage: "pause") }
                .tint(Color.statusWarning)
        }
        if canCreate, s.canResumeSearch {
            Button { Task { await operate(.resume, [s]) } } label: { Label("Retomar", systemImage: "play") }
                .tint(Color.statusSuccess)
        }
    }

    @ViewBuilder private func menu(_ s: LawsuitSearch) -> some View {
        if let n = s.cnjFormatted, !n.isEmpty {
            Button { pubCopy(n, message: "Número do processo copiado.", toasts: toasts) } label: { Label("Copiar número", systemImage: OrvyaIcon.copy) }
        }
        if let m = s.matterId {
            Button { router.push(.matter(id: m)) } label: { Label("Abrir processo", systemImage: "briefcase") }
        }
        if canCreate, s.status == "FAILED", s.canRetry != false {
            Button { Task { await operate(.retry, [s]) } } label: { Label(s.isLink ? "Tentar sincronizar novamente" : "Tentar novamente", systemImage: "arrow.clockwise") }
        }
        if canCreate, s.canPauseSearch {
            Button { Task { await operate(.pause, [s]) } } label: { Label("Pausar busca", systemImage: "pause") }
        }
        if canCreate, s.canResumeSearch {
            Button { Task { await operate(.resume, [s]) } } label: { Label("Retomar busca", systemImage: "play") }
        }
        if !readOnly, s.canManageSearch {
            Button(role: .destructive) { toRemove = s } label: { DestructiveLabel("Remover busca", systemImage: OrvyaIcon.delete) }
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if enabled {
            ToolbarItemGroup(placement: .topBarTrailing) { Group {
                // Sem buscas na aba, não há o que selecionar.
                if !readOnly, editMode.isEditing || loader?.items.isEmpty == false {
                    Button(editMode.isEditing ? "OK" : "Selecionar") {
                        withAnimation { editMode = editMode.isEditing ? .inactive : .active }
                        if !editMode.isEditing { selection = [] }
                    }
                    .accessibilityIdentifier("lawsuit.selecionar")
                }
                Button { showNew = true } label: { Label("Buscar processos", systemImage: "plus") }
                    .disabled(!canCreate)
                    .accessibilityIdentifier("lawsuit.novo")
            }.orvyaHeaderTint() }
            if editMode.isEditing {
                // Como na agenda e na lixeira: selecionar todas à esquerda e o menu das ações (com os ícones da linha) à direita.
                ToolbarItemGroup(placement: .bottomBar) {
                    let rows = selectedRows
                    let items = loader?.items ?? []
                    Button(!items.isEmpty && selection.count == items.count ? "Limpar seleção" : "Selecionar todas") {
                        selection = selection.count == items.count ? [] : Set(items.map(\.id))
                    }
                    .disabled(items.isEmpty || busy)
                    Spacer()
                    Menu("Ações (\(rows.count))") {
                        let retry = rows.filter { canCreate && $0.status == "FAILED" && $0.canRetry != false }
                        let pause = rows.filter { canCreate && $0.canPauseSearch }
                        let resume = rows.filter { canCreate && $0.canResumeSearch }
                        let remove = removableRows
                        Button { Task { await operate(.retry, retry) } } label: { Label("Tentar novamente (\(retry.count))", systemImage: "arrow.clockwise") }
                            .disabled(retry.isEmpty)
                        Button { Task { await operate(.pause, pause) } } label: { Label("Pausar buscas (\(pause.count))", systemImage: "pause") }
                            .disabled(pause.isEmpty)
                        Button { Task { await operate(.resume, resume) } } label: { Label("Retomar buscas (\(resume.count))", systemImage: "play") }
                            .disabled(resume.isEmpty)
                        Button(role: .destructive) { confirmBulkRemove = true } label: { DestructiveLabel("Remover buscas (\(remove.count))", systemImage: OrvyaIcon.delete) }
                            .disabled(remove.isEmpty)
                    }
                    .disabled(rows.isEmpty || busy)
                    .accessibilityIdentifier("lawsuit.lote")
                }
            }
        }
    }

    private var selectedRows: [LawsuitSearch] { (loader?.items ?? []).filter { selection.contains($0.id) } }
    private var removableRows: [LawsuitSearch] { readOnly ? [] : selectedRows.filter(\.canManageSearch) }

    private func short(_ g: LawsuitSearchGroup) -> String {
        switch g {
        case .individual: "Processual"
        case .batch: "Advogado"
        case .links: "Monitorados"
        }
    }

    /// Avisa quando uma busca acompanhada nesta tela sai de "em andamento".
    private func track(_ items: [LawsuitSearch]) {
        for s in items {
            let before = wasPending[s.id]
            let pending = s.isPending
            wasPending[s.id] = pending
            guard before == true, !pending, !s.isPaused, !s.isSuspended else { continue }
            if s.isLink {
                if s.status == "FAILED" { toasts.error("Não foi possível sincronizar \(s.title): \(s.errorMessage ?? "tente novamente.")") } else { toasts.success("Monitoramento de \(s.title) sincronizado.") }
            } else if s.status == "FAILED" {
                toasts.error("Busca \(s.title) não concluída: \(s.errorMessage ?? "tente novamente.")")
            } else {
                toasts.success("Busca \(s.title) concluída: \(s.status == "NOT_FOUND" ? "nenhum processo encontrado" : PubText.count(s.resultCount, "processo encontrado", "processos encontrados")).")
            }
        }
    }

    /// Ações individuais ou em lote (uma chamada por busca); as que falham continuam selecionadas.
    private func operate(_ op: LawsuitSearchOperation, _ rows: [LawsuitSearch]) async {
        guard !rows.isEmpty, !busy else { return }
        busy = true
        let svc = service
        var failed: [String] = []
        var message: String?
        for s in rows {
            do {
                try await op.run(svc, id: s.id)
            } catch {
                failed.append(s.id)
                message = message ?? (error as? LocalizedError)?.errorDescription
            }
        }
        busy = false
        if failed.isEmpty {
            toasts.success(rows.count == 1 ? op.success(isLink: rows[0].isLink) : "\(rows.count) buscas atualizadas.")
            if editMode.isEditing { editMode = .inactive }
        } else {
            toasts.error((rows.count > 1 ? "\(rows.count - failed.count) de \(rows.count) buscas atualizadas. " : "") + (message ?? APIError.genericMessage))
        }
        selection = Set(failed)
        toRemove = nil
        await loader?.reload()
        if let items = loader?.items { track(items) }
    }
}

/// Linha do Monitor: data, busca (número, OAB ou processo), tipo/fonte, situação e resultados.
struct LawsuitSearchRow: View {
    let search: LawsuitSearch
    let timeZone: TimeZone

    var body: some View {
        let s = search
        let situation = s.situation
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(s.title).font(.orvya(.subheadline, weight: .semibold).monospacedDigit()).lineLimit(2)
                Spacer(minLength: 8)
                StatusBadge(text: situation.label, tone: situation.tone.statusTone)
            }
            Text(s.isLink ? (s.matterTitle ?? "Processo cadastrado") : s.kindLabel)
                .font(.orvya(.footnote)).foregroundStyle(Color.graphite).lineLimit(2)
            HStack(spacing: 6) {
                if let source = s.sourceLabel { Text(source).lineLimit(1) }
                if let at = s.createdAt { Text("· \(s.isLink ? "desde " : "")\(BR.dateTime(at, timeZone: timeZone))") }
            }
            .font(.orvya(.caption)).foregroundStyle(Color.graphite)
            HStack(spacing: 6) {
                Text(s.resultSummary).font(.orvya(.caption))
                if s.isPending { ProgressView().controlSize(.small) }
            }
        }
        .accessibilityElement(children: .combine)
    }
}
