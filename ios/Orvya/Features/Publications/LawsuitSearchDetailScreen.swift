import OrvyaKit
import SwiftUI

/// Detalhe de uma busca (ou vínculo de monitoramento): processos encontrados, importar/cadastrar um ou vários,
/// monitorar os importados, nova tentativa, pausar, retomar e remover. Sair da tela não interrompe a busca; enquanto
/// pendente, ela se atualiza a cada 2,5 s.
struct LawsuitSearchDetailScreen: View {
    let id: String

    init(id: String) {
        self.id = id
    }

    @Environment(SessionStore.self) private var session
    @State private var model: LsDetailModel?

    var body: some View {
        Group {
            if let model {
                LsDetailView(model: model)
            } else {
                OLoadingView()
            }
        }
        .navigationTitle(model?.search?.title ?? "Resultado da busca")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if model == nil { model = LsDetailModel(client: session.client, id: id) }
        }
    }
}

@MainActor
@Observable
final class LsDetailModel {
    static let pageSize = 30
    let service: LawsuitSearchService
    let id: String
    private(set) var search: LawsuitSearch?
    private(set) var results: [LawsuitSearchResult] = []
    private(set) var nextCursor: String?
    private(set) var loadError: Error?
    private(set) var loadingMore = false
    var monitor = false
    /// Seleção da importação em lote: com `pickAll`, `pickIds` guarda as exceções (vale também para os não carregados).
    var pickAll = false
    var pickIds = Set<Int>()
    var selecting = false
    private(set) var importing: Int?
    private(set) var batchRunning = false
    private(set) var batchProgress: String?
    private(set) var operating: LsOperation?
    private(set) var retryingAuto = false

    init(client: APIClient, id: String) {
        service = LawsuitSearchService(client: client)
        self.id = id
    }

    var importBusy: Bool { batchRunning || importing != nil }

    var importable: Int { search?.importableCount ?? results.filter { !$0.isImported }.count }

    func isPicked(_ r: LawsuitSearchResult) -> Bool {
        !r.isImported && (pickAll ? !pickIds.contains(r.resultIndex) : pickIds.contains(r.resultIndex))
    }

    func togglePick(_ index: Int) {
        if pickIds.contains(index) { pickIds.remove(index) } else { pickIds.insert(index) }
    }

    var pickedCount: Int {
        let importedNow = Set(results.filter(\.isImported).map(\.resultIndex))
        return pickAll ? max(0, importable - pickIds.count) : pickIds.subtracting(importedNow).count
    }

    func loadFirstPage() async throws {
        let s = try await service.detail(id: id, limit: Self.pageSize)
        search = s
        results = s.result
        nextCursor = s.resultNextCursor
        loadError = nil
    }

    func initialLoad() async {
        do {
            try await loadFirstPage()
        } catch APIError.cancelled {
        } catch is CancellationError {
        } catch {
            if search == nil { loadError = error }
        }
    }

    /// Atualização periódica: com mais de uma página, atualiza as linhas no lugar.
    func poll() async {
        guard results.count > Self.pageSize else {
            try? await loadFirstPage()
            return
        }
        guard let s = try? await service.detail(id: id, limit: Self.pageSize) else { return }
        search = s
        var fresh: [Int: LawsuitSearchResult] = [:]
        for r in s.result { fresh[r.resultIndex] = r }
        results = results.map { fresh[$0.resultIndex] ?? $0 }
    }

    func loadMore() async throws {
        guard let cursor = nextCursor, !loadingMore else { return }
        loadingMore = true
        defer { loadingMore = false }
        let s = try await service.detail(id: id, cursor: cursor, limit: Self.pageSize)
        let known = Set(results.map(\.resultIndex))
        results += s.result.filter { !known.contains($0.resultIndex) }
        nextCursor = s.resultNextCursor
    }

    /// Recarrega todas as páginas já vistas (depois de importar, os itens mudam de situação).
    func reloadAll() async {
        let pages = max(1, Int((Double(results.count) / Double(Self.pageSize)).rounded(.up)))
        try? await loadFirstPage()
        var n = 1
        while n < pages, nextCursor != nil {
            try? await loadMore()
            n += 1
        }
    }

    func operate(_ op: LsOperation) async throws {
        guard operating == nil else { return }
        operating = op
        defer { operating = nil }
        try await op.run(service, id: id)
        if op != .remove { try? await loadFirstPage() }
    }

    func retryAutoImport() async throws {
        guard !retryingAuto else { return }
        retryingAuto = true
        defer { retryingAuto = false }
        try await service.retryAutoImport(id: id)
        try? await loadFirstPage()
    }

    func importOne(_ r: LawsuitSearchResult) async throws -> LawsuitSearchImportResult {
        importing = r.resultIndex
        defer { importing = nil }
        return try await service.importResult(id: id, resultIndex: r.resultIndex, monitor: monitor)
    }

    /// Importação em lote em segundo plano, acompanhando o job a cada 1,2 s.
    func importBatch() async throws -> LawsuitImportJob? {
        batchRunning = true
        defer {
            batchRunning = false
            batchProgress = nil
        }
        let importedNow = Set(results.filter(\.isImported).map(\.resultIndex))
        let indexes = pickAll ? [] : Array(pickIds.subtracting(importedNow)).sorted()
        let exclude = pickAll ? Array(pickIds).sorted() : []
        let started = try await service.importBatch(id: id, all: pickAll, resultIndexes: indexes, exclude: exclude, monitor: monitor)
        let noun = started.total == 1 ? "processo" : "processos"
        batchProgress = "Importando \(started.total) \(noun)…"
        var job: LawsuitImportJob?
        var attempts = 0
        while !Task.isCancelled, attempts < 600 {
            attempts += 1
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard let current = try? await service.job(id: started.jobId) else { continue }
            job = current
            if let done = current.result?.done, current.state != "completed" {
                batchProgress = "Importando \(started.total) \(noun)… \(done) de \(started.total)"
            }
            if current.isFinished { break }
        }
        pickAll = false
        pickIds = []
        selecting = false
        return job
    }
}

private struct LsDetailView: View {
    @Bindable var model: LsDetailModel
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var confirmRemove = false
    @State private var confirmBatch = false

    private var tz: TimeZone { session.me?.timeZone ?? .current }
    private var readOnly: Bool { session.me?.isReadOnly == true }
    private var canCreate: Bool {
        !readOnly && session.member?.can(.recordsCreate) == true && session.me?.feature("lawsuitSearch") != false
    }

    var body: some View {
        Group {
            if let s = model.search {
                page(s)
            } else if let error = model.loadError {
                OErrorState(error: error) { await model.initialLoad() }
            } else {
                OLoadingView()
            }
        }
        .oScreenBackground(.oCanvas)
        .toolbar { toolbar }
        .task {
            await model.initialLoad()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                guard !Task.isCancelled, model.search?.isPending == true else { continue }
                await model.poll()
            }
        }
        .confirmationDialog("Remover busca?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remover", role: .destructive) { Task { await operate(.remove) } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text(LsOperation.removeMessage)
        }
        .confirmationDialog("Importar \(PubText.count(model.pickedCount, "processo", "processos"))?", isPresented: $confirmBatch,
                            titleVisibility: .visible) {
            Button("Importar processos") { Task { await importBatch() } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text(batchMessage)
        }
    }

    private var batchMessage: String {
        let monitored = model.monitor || (model.search?.monitorsOnImport ?? false)
        return "O cadastro é feito em segundo plano, com os andamentos disponíveis. "
            + (monitored ? "O monitoramento depende das vagas do plano." : "Eles não serão monitorados.")
    }

    // MARK: Página

    private func page(_ s: LawsuitSearch) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: OSpace.lg) {
                summary(s)
                if s.isLink {
                    linkSection(s)
                } else if s.isPaused {
                    pausedSection(s)
                } else if s.autoImport == true {
                    autoImportSection(s)
                } else {
                    searchSection(s)
                }
            }
            .padding(OSpace.page)
            .oReadableWidth()
        }
        .refreshable { await model.reloadAll() }
        .accessibilityIdentifier("lawsuitSearch.detail")
    }

    /// Cabeçalho num cartão: selo, título, tipo e fonte, data e as ações rápidas em círculos (copiar o número e abrir o
    /// processo).
    private func summary(_ s: LawsuitSearch) -> some View {
        let number = s.cnjFormatted?.nilIfBlank
        let matterId = s.isLink || s.kind == .cnj ? s.matterId : nil
        return VStack(alignment: .leading, spacing: OSpace.sm) {
            HStack(spacing: OSpace.sm) {
                OBadge(s.situation.label, tone: PubStyle.tone(s.situation.tone))
                if s.isPending { ProgressView().controlSize(.small) }
            }
            Text(s.title).font(.oTitle).monospacedDigit().foregroundStyle(Color.oText).textSelection(.enabled)
                .accessibilityAddTraits(.isHeader)
            Text([s.kindLabel, s.sourceLabel].compactMap { $0 }.joined(separator: " · "))
                .font(.oSubheadline).foregroundStyle(Color.oTextMuted)
            if let at = s.createdAt {
                Text("\(s.isLink ? "Monitorado desde" : "Solicitada em") \(BR.dateTime(at, timeZone: tz))")
                    .font(.oFootnote).foregroundStyle(Color.oTextMuted)
            }
            if matterId != nil, let title = s.matterTitle?.nilIfBlank {
                Text(title).font(.oSubheadline).foregroundStyle(Color.oText).lineLimit(2)
            }
            if number != nil || matterId != nil {
                HStack(alignment: .top, spacing: OSpace.lg) {
                    if let number {
                        Button { pubCopy(number, message: "Número do processo copiado.", toasts: toasts) } label: {
                            LsHeaderActionLabel(title: "Copiar nº", icon: .copy)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Copiar número do processo")
                    }
                    if let matterId {
                        NavigationLink(value: AppRoute.matter(id: matterId)) {
                            LsHeaderActionLabel(title: "Processo", icon: .folder)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Abrir processo")
                    }
                }
                .padding(.top, OSpace.xs)
            }
            if s.oabRerunFailed {
                OBanner(s.errorMessage ?? "A última releitura semanal da OAB não foi concluída.", tone: .warning)
            }
        }
        .oCard()
    }

    // MARK: Vínculo

    @ViewBuilder private func linkSection(_ s: LawsuitSearch) -> some View {
        VStack(alignment: .leading, spacing: OSpace.md) {
            if s.isSuspended {
                OBanner("O monitoramento está suspenso pela cota. Libere uma vaga para retomar a coleta.", tone: .warning)
            } else if s.isPending {
                OBanner(s.monitoringStatus == "RUNNING" ? "Sincronizando os andamentos…" : "Aguardando a próxima coleta de andamentos.",
                        tone: .primary, icon: .clock)
            } else if s.status == "FAILED" {
                OBanner(s.errorMessage ?? "Não foi possível sincronizar os andamentos deste processo.", tone: .danger)
                OButton("Tentar sincronizar novamente", icon: .syncAlt, variant: .outline, size: .small,
                        isLoading: model.operating == .retry) {
                    Task { await operate(.retry) }
                }
                .disabled(!canCreate || s.canRetry == false || model.operating != nil)
            }
            Text(syncLine(s)).font(.oFootnote).foregroundStyle(Color.oTextMuted)
        }
        OSectionCard("Processos vinculados", icon: .monitorCloud) {
            VStack(spacing: 0) {
                ForEach(Array(model.results.enumerated()), id: \.element.id) { index, r in
                    if index > 0 { ODivider() }
                    if let mid = r.importedMatterId {
                        NavigationLink(value: AppRoute.matter(id: mid)) {
                            HStack {
                                LsResultInfo(result: r, fallbackTitle: s.matterTitle)
                                OChevron()
                            }
                        }
                        .buttonStyle(.plain)
                    } else {
                        LsResultInfo(result: r, fallbackTitle: s.matterTitle)
                    }
                }
            }
        }
    }

    private func syncLine(_ s: LawsuitSearch) -> String {
        let last = s.lastSyncAt.map { "Última coleta: \(BR.dateTime($0, timeZone: tz))." } ?? "Primeira coleta pendente."
        let next = s.nextAttemptAt != nil && !s.isSuspended ? " Próxima tentativa: \(BR.dateTime(s.nextAttemptAt, timeZone: tz))." : ""
        return last + next
    }

    // MARK: Pausada

    @ViewBuilder private func pausedSection(_ s: LawsuitSearch) -> some View {
        VStack(alignment: .leading, spacing: OSpace.md) {
            OBanner("Busca pausada. Os resultados recebidos e os processos já importados foram mantidos.", tone: .warning, icon: .pause)
            Text("\(PubText.count(s.resultCount, "processo encontrado", "processos encontrados")) · \(PubText.count(s.importedCount ?? 0, "importado", "importados"))")
                .font(.oFootnote).foregroundStyle(Color.oText)
            if canCreate, s.canResumeSearch {
                OButton("Retomar busca", icon: .play, size: .small, isLoading: model.operating == .resume) {
                    Task { await operate(.resume) }
                }
            }
        }
        resultsList(s, state: { $0.isImported ? "Importado" : "Pendente" })
    }

    // MARK: Importação automática

    @ViewBuilder private func autoImportSection(_ s: LawsuitSearch) -> some View {
        VStack(alignment: .leading, spacing: OSpace.md) {
            if s.isPending {
                OBanner("Os processos são adicionados automaticamente e monitorados até o limite do plano. Você pode sair desta tela.",
                        tone: .primary, icon: .clock)
            } else if (s.importFailedCount ?? 0) == 0, !["FAILED", "NOT_FOUND", "LINKED"].contains(s.status) {
                OBanner("Os processos elegíveis foram adicionados ao escritório.", tone: .primary)
            }
            if s.status == "FAILED" {
                OBanner(s.errorMessage ?? "A pesquisa foi interrompida.", tone: .danger)
                OButton("Retomar busca", icon: .syncAlt, variant: .outline, size: .small, isLoading: model.operating == .retry) {
                    Task { await operate(.retry) }
                }
                .disabled(!canCreate || model.operating != nil)
            }
            if let failed = s.importFailedCount, failed > 0 {
                OBanner(failed == 1 ? "1 processo não pôde ser adicionado. Os demais já estão no escritório."
                        : "\(failed) processos não puderam ser adicionados. Os demais já estão no escritório.", tone: .warning)
                OButton("Tentar adicionar pendentes", icon: .syncAlt, variant: .outline, size: .small, isLoading: model.retryingAuto) {
                    Task { await retryAutoImport() }
                }
                .disabled(!canCreate)
            }
            Text("\(PubText.count(s.importedCount ?? 0, "processo adicionado", "processos adicionados")) · \(PubText.count(s.resultCount, "encontrado", "encontrados"))")
                .font(.oFootnote).foregroundStyle(Color.oText)
        }
        if s.status == "NOT_FOUND" {
            notFound
        } else {
            resultsList(s, state: { $0.isImported ? "Adicionado" : ($0.importError ?? "Adicionando automaticamente…") })
        }
    }

    private var notFound: some View {
        OEmptyState(icon: .search, title: "Nenhum processo encontrado")
            .frame(minHeight: 220)
    }

    // MARK: Busca comum

    @ViewBuilder private func searchSection(_ s: LawsuitSearch) -> some View {
        if s.isPending {
            VStack(spacing: OSpace.md) {
                ProgressView()
                Text("Busca em andamento").font(.oHeadline)
                Text("Você pode sair desta tela; o resultado fica salvo aqui.").font(.oFootnote).foregroundStyle(Color.oTextMuted)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .oCard()
        } else if s.status == "FAILED" {
            VStack(alignment: .leading, spacing: OSpace.md) {
                OBanner(s.errorMessage ?? "Não foi possível concluir a busca.", tone: .danger)
                OButton("Tentar novamente", icon: .syncAlt, variant: .outline, size: .small, isLoading: model.operating == .retry) {
                    Task { await operate(.retry) }
                }
                .disabled(!canCreate || s.canRetry == false || model.operating != nil)
            }
        } else if s.status == "NOT_FOUND" {
            notFound
        } else {
            importPanel(s)
            foundList(s)
        }
    }

    private func importPanel(_ s: LawsuitSearch) -> some View {
        let canImport = canCreate && model.importable > 0
        return VStack(alignment: .leading, spacing: OSpace.md) {
            Text(PubText.count(s.resultCount, "processo encontrado", "processos encontrados")
                 + (model.importable < s.resultCount ? " · \(model.importable) a importar" : ""))
                .font(.oSubheadlineMedium).foregroundStyle(Color.oText)
            if canImport {
                if s.monitorsOnImport {
                    Text("Os processos importados passam a ser monitorados quando houver vaga.").font(.oFootnote).foregroundStyle(Color.oTextMuted)
                } else {
                    OToggleRow("Monitorar os importados", subtitle: "Usa uma vaga por CNJ distinto.", isOn: $model.monitor,
                               identifier: "lawsuitSearch.monitor")
                }
                OToggleRow("Importar em lote", isOn: $model.selecting)
                    .onChange(of: model.selecting) { _, on in
                        if !on {
                            model.pickAll = false
                            model.pickIds = []
                        }
                    }
                if model.selecting { batchControls }
            }
            if let progress = model.batchProgress {
                HStack(spacing: OSpace.sm) {
                    ProgressView()
                    Text(progress).font(.oFootnote).foregroundStyle(Color.oText)
                }
            }
        }
        .oCard()
    }

    private var batchControls: some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            HStack {
                Text(model.pickedCount == 0 ? "Nenhum selecionado" : PubText.count(model.pickedCount, "selecionado", "selecionados"))
                    .font(.oFootnote).foregroundStyle(Color.oTextMuted)
                Spacer()
                if model.pickAll && model.pickIds.isEmpty {
                    OTextLink("Limpar") {
                        model.pickAll = false
                        model.pickIds = []
                    }
                    .font(.oFootnoteMedium)
                } else {
                    OTextLink("Selecionar todos (\(model.importable))") {
                        model.pickAll = true
                        model.pickIds = []
                    }
                    .font(.oFootnoteMedium)
                }
            }
            if model.pickAll && model.pickIds.isEmpty {
                Text("Todos os \(model.importable) processos a importar estão selecionados, inclusive os ainda não carregados.")
                    .font(.oFootnote).foregroundStyle(Color.oTextMuted)
            }
            OButton("Importar selecionados", icon: .download, size: .small, isLoading: model.batchRunning) {
                confirmBatch = true
            }
            .disabled(model.pickedCount == 0 || model.importBusy)
            .accessibilityIdentifier("lawsuitSearch.importSelected")
        }
    }

    private func foundList(_ s: LawsuitSearch) -> some View {
        let canImport = canCreate && model.importable > 0
        return OSectionCard("Processos encontrados", icon: .folder) {
            VStack(spacing: 0) {
                ForEach(Array(model.results.enumerated()), id: \.element.id) { index, r in
                    if index > 0 { ODivider() }
                    foundRow(r, canImport: canImport)
                }
                loadMoreButton
            }
        }
    }

    private func foundRow(_ r: LawsuitSearchResult, canImport: Bool) -> some View {
        HStack(alignment: .top, spacing: OSpace.sm) {
            if model.selecting, canImport, !r.isImported {
                Button { model.togglePick(r.resultIndex) } label: {
                    PubSelectMark(isOn: model.isPicked(r)).frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(model.isPicked(r) ? "Desmarcar \(r.cnjFormatted ?? "")" : "Selecionar \(r.cnjFormatted ?? "")")
            }
            VStack(alignment: .leading, spacing: OSpace.sm) {
                LsResultInfo(result: r, fallbackTitle: nil)
                if let mid = r.importedMatterId {
                    NavigationLink(value: AppRoute.matter(id: mid)) {
                        HStack(spacing: 4) {
                            OBadge("Importado", tone: .success, icon: .check)
                            Text("Ver processo").font(.oFootnoteMedium).foregroundStyle(Color.oPrimaryText)
                        }
                    }
                    .buttonStyle(.plain)
                } else {
                    OButton("Importar processo", icon: .download, variant: .outline, size: .small, isLoading: model.importing == r.resultIndex) {
                        Task { await importOne(r) }
                    }
                    .disabled(!canCreate || model.importBusy)
                    .accessibilityLabel("Importar processo \(r.cnjFormatted ?? "")")
                    .accessibilityIdentifier("lawsuitSearch.import")
                }
            }
        }
    }

    private func resultsList(_ s: LawsuitSearch, state: @escaping (LawsuitSearchResult) -> String) -> some View {
        OSectionCard("Processos", icon: .folder) {
            VStack(spacing: 0) {
                ForEach(Array(model.results.enumerated()), id: \.element.id) { index, r in
                    if index > 0 { ODivider() }
                    VStack(alignment: .leading, spacing: 4) {
                        LsResultInfo(result: r, fallbackTitle: nil)
                        Text(state(r)).font(.oFootnote).foregroundStyle(r.isImported ? Color.oSuccessText : Color.oTextMuted)
                        if let mid = r.importedMatterId {
                            NavigationLink(value: AppRoute.matter(id: mid)) {
                                Text("Abrir processo").font(.oFootnoteMedium).foregroundStyle(Color.oPrimaryText)
                            }
                            .buttonStyle(.plain)
                            .padding(.bottom, OSpace.sm)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                loadMoreButton
            }
        }
    }

    @ViewBuilder private var loadMoreButton: some View {
        if model.nextCursor != nil {
            OButton("Carregar mais", variant: .ghost, size: .small, isLoading: model.loadingMore) {
                Task {
                    do { try await model.loadMore() } catch { toasts.error(error) }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, OSpace.sm)
            .accessibilityIdentifier("lawsuitSearch.loadMore")
        }
    }

    // MARK: Barra

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if let s = model.search {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if let n = s.cnjFormatted, !n.isEmpty {
                        Button { pubCopy(n, message: "Número do processo copiado.", toasts: toasts) } label: { pubLabel("Copiar número", .copy) }
                    }
                    if !s.isLink {
                        if s.canPauseSearch {
                            Button { Task { await operate(.pause) } } label: { pubLabel("Pausar busca", .pause) }
                                .disabled(!canCreate)
                        }
                        if s.canResumeSearch {
                            Button { Task { await operate(.resume) } } label: { pubLabel("Retomar busca", .play) }
                                .disabled(!canCreate)
                        }
                        if !readOnly, s.canManageSearch {
                            Button(role: .destructive) { confirmRemove = true } label: { pubLabel("Remover busca", .trashAlt) }
                        }
                    }
                } label: {
                    IconView(.ellipsisV, size: 20)
                }
                .disabled(model.operating != nil)
                .accessibilityLabel("Ações da busca")
                .accessibilityIdentifier("lawsuitSearch.detail.actions")
            }
        }
    }

    // MARK: Ações

    private func operate(_ op: LsOperation) async {
        let isLink = model.search?.isLink ?? false
        do {
            try await model.operate(op)
            toasts.success(op.success(isLink: isLink))
            ChangeFeed.shared.bump(.lawsuitSearches)
            if op == .remove { dismiss() }
        } catch {
            toasts.error(error)
        }
    }

    private func retryAutoImport() async {
        do {
            try await model.retryAutoImport()
            toasts.info("Os processos pendentes serão adicionados em segundo plano.")
            ChangeFeed.shared.bump(.lawsuitSearches)
        } catch {
            toasts.error(error)
        }
    }

    private func importOne(_ r: LawsuitSearchResult) async {
        guard !model.importBusy, let s = model.search else { return }
        do {
            let result = try await model.importOne(r)
            if result.movementsPending == true {
                toasts.info(result.monitoring == true
                    ? "Processo importado. Os andamentos serão buscados na próxima sincronização."
                    : "Processo importado com os dados disponíveis, sem monitoramento ativo.")
            } else if result.monitoring == false, model.monitor || s.monitorsOnImport {
                toasts.info("Processo cadastrado sem monitoramento. Confira as vagas do plano e a situação do processo.")
            } else {
                toasts.success(result.created
                    ? "Processo importado com \(PubText.count(result.movements, "andamento", "andamentos"))."
                    : "Processo já cadastrado atualizado com os dados disponíveis.")
            }
            ChangeFeed.shared.bump(.matters)
            ChangeFeed.shared.bump(.lawsuitSearches)
            await model.reloadAll()
            await session.refresh()
        } catch let e as APIError where e.code == "MONITOR_ALREADY_IMPORTED" {
            toasts.info("Este processo já foi importado.")
            await model.reloadAll()
        } catch {
            toasts.error(error)
        }
    }

    private func importBatch() async {
        guard !model.importBusy, model.pickedCount > 0 else { return }
        do {
            let job = try await model.importBatch()
            if let job { report(job) }
            ChangeFeed.shared.bump(.matters)
            ChangeFeed.shared.bump(.lawsuitSearches)
            await model.reloadAll()
            await session.refresh()
        } catch {
            toasts.error(error)
        }
    }

    private func report(_ job: LawsuitImportJob) {
        let r = job.result
        let done = r?.done ?? 0
        if r?.interrupted == true {
            toasts.error(done == 0 ? "Importação interrompida." : done == 1 ? "Importação interrompida. O processo já importado foi preservado."
                : "Importação interrompida. Os \(done) processos já importados foram preservados.")
        } else if job.state == "failed" {
            toasts.error(job.failedReason ?? "A importação não foi concluída.")
        } else if let failed = r?.failed, failed > 0 {
            toasts.error("\(PubText.count(done, "processo importado", "processos importados")); \(failed) com falha.")
        } else if let unmonitored = r?.unmonitored, unmonitored > 0 {
            toasts.info("\(PubText.count(done, "processo importado", "processos importados")); \(unmonitored) sem monitoramento por falta de vagas.")
        } else {
            let pending = r?.pendingMovements ?? 0
            let extra = pending > 0 ? " Os andamentos de \(pending) serão buscados na próxima sincronização." : ""
            toasts.success("\(done) \(done == 1 ? "processo importado" : "processos importados") com sucesso.\(extra)")
        }
    }
}

/// Ação rápida do cabeçalho: círculo branco de 44 pt com contorno fino, ícone 20 e o rótulo embaixo.
private struct LsHeaderActionLabel: View {
    let title: String
    let icon: OIcon

    var body: some View {
        VStack(spacing: 6) {
            IconView(icon, size: 20)
                .foregroundStyle(Color.oText)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Color.oSurface))
                .overlay(Circle().strokeBorder(Color.oBorderSubtle, lineWidth: 1))
            Text(title).font(.oCaption).foregroundStyle(Color.oText).lineLimit(1)
        }
        .frame(minWidth: 56)
        .contentShape(Rectangle())
    }
}

/// Dados de um processo encontrado: título, número, classe, juízo, distribuição e fonte.
private struct LsResultInfo: View {
    let result: LawsuitSearchResult
    let fallbackTitle: String?

    var body: some View {
        let r = result
        VStack(alignment: .leading, spacing: 3) {
            Text(PubText.nameCase(r.title).nilIfBlank ?? fallbackTitle ?? "Processo cadastrado")
                .font(.oHeadline).foregroundStyle(Color.oText)
            if let n = r.cnjFormatted {
                Text(n).font(.oFootnote).monospacedDigit().foregroundStyle(Color.oText).textSelection(.enabled)
            }
            if let a = r.actionType?.nilIfBlank {
                Text(PubText.nameCase(a)).font(.oFootnote).foregroundStyle(Color.oTextMuted)
            }
            if let c = r.courtLabel {
                Text(PubText.nameCase(c)).font(.oFootnote).foregroundStyle(Color.oTextMuted)
            }
            if let d = r.distributedOn {
                Text("Distribuição: \(BR.date(d))").font(.oFootnote).foregroundStyle(Color.oTextMuted)
            }
            if let source = sourceLine {
                Text(source).font(.oFootnote).foregroundStyle(Color.oTextMuted)
            }
            if let e = r.importError?.nilIfBlank, !r.isImported {
                Text(e).font(.oFootnote).foregroundStyle(Color.oDangerText)
            }
        }
        .padding(.vertical, OSpace.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var sourceLine: String? {
        guard let p = result.provenance, let source = p.source else { return nil }
        var line = "Fonte: \(source)"
        if let system = p.system { line += " · \(system)" }
        if p.complete == false { line += " · dados parciais" }
        if (p.enrichment ?? []).contains(where: { $0.provisional == true }) { line += " · complemento DataJud provisório" }
        return line
    }
}
