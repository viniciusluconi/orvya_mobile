import OrvyaKit
import SwiftUI

/// Detalhe de uma busca (ou vínculo): processos encontrados, importação individual e em lote, nova tentativa e controles.
/// Sair da tela não interrompe a busca; enquanto pendente, ela se atualiza a cada 2,5 s.
struct LawsuitSearchDetailView: View {
    let id: String
    let canCreate: Bool

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss

    @State private var search: LawsuitSearch?
    @State private var results: [LawsuitSearchResult] = []
    @State private var nextCursor: String?
    @State private var loadError: Error?
    @State private var loadingMore = false
    @State private var monitor = false
    /// Seleção da importação em lote: com `all`, `ids` guarda as exceções (vale também para os não carregados).
    @State private var pickAll = false
    @State private var pickIds = Set<Int>()
    @State private var selecting = false
    @State private var importing: Int?
    @State private var batchRunning = false
    @State private var batchProgress: String?
    @State private var operating: LawsuitSearchOperation?
    @State private var confirmRemove = false
    @State private var confirmBatch = false

    private var service: LawsuitSearchService { LawsuitSearchService(client: session.client) }
    private var tz: TimeZone { session.me?.timeZone ?? .saoPaulo }
    private var readOnly: Bool { session.me?.isReadOnly == true }
    /// Resultados por página (a primeira e cada "Carregar mais").
    private static let pageSize = 30

    var body: some View {
        Group {
            if let search {
                content(search)
            } else if let loadError {
                ErrorStateView(error: loadError) { await loadFirstPage() }
            } else {
                LoadingStateView()
            }
        }
        .navigationTitle(search?.title ?? "Resultado da busca")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .task {
            await loadFirstPage()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                guard !Task.isCancelled, search?.isPending == true else { continue }
                await poll()
            }
        }
        .confirmationDialog("Remover busca?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remover", role: .destructive) { Task { await operate(.remove) } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text(lawsuitRemoveMessage)
        }
        .confirmationDialog("Importar \(PubText.count(pickedCount, "processo", "processos"))?", isPresented: $confirmBatch, titleVisibility: .visible) {
            Button("Importar processos") { Task { await importBatch() } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("O cadastro é feito em segundo plano, com os andamentos disponíveis. \(monitor || (search?.monitorsOnImport ?? false) ? "O monitoramento depende das vagas do plano." : "Eles não serão monitorados.")")
        }
    }

    // MARK: Conteúdo

    private func content(_ s: LawsuitSearch) -> some View {
        List {
            Group {
                Section {
                    HStack {
                        StatusBadge(text: s.situation.label, tone: s.situation.tone.statusTone)
                        Spacer()
                        if s.isPending { ProgressView() }
                    }
                    Text([s.kindLabel, s.sourceLabel].compactMap { $0 }.joined(separator: " · "))
                        .font(.orvya(.footnote)).foregroundStyle(Color.graphite)
                    if let at = s.createdAt {
                        Text("\(s.isLink ? "Monitorado desde" : "Solicitada em") \(BR.dateTime(at, timeZone: tz))")
                            .font(.orvya(.footnote)).foregroundStyle(Color.graphite)
                    }
                    if s.oabRerunFailed {
                        LawsuitNotice(text: s.errorMessage ?? "A última releitura semanal da OAB não foi concluída.", tone: .warning)
                    }
                }
                if s.isLink {
                    linkSections(s)
                } else if s.isPaused {
                    pausedSections(s)
                } else if s.autoImport == true {
                    autoImportSections(s)
                } else {
                    searchSections(s)
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .listStyle(.insetGrouped)
        .refreshable { await loadFirstPage(quiet: true) }
        .accessibilityIdentifier("lawsuit.detalhe")
    }

    // MARK: Vínculo de monitoramento

    @ViewBuilder private func linkSections(_ s: LawsuitSearch) -> some View {
        Section {
            if s.isSuspended {
                LawsuitNotice(text: "O monitoramento está suspenso pela cota. Libere uma vaga para retomar a coleta.", tone: .warning)
            } else if s.isPending {
                LawsuitNotice(text: s.monitoringStatus == "RUNNING" ? "Sincronizando os andamentos…" : "Aguardando a próxima coleta de andamentos.", tone: .info, systemImage: "clock")
            } else if s.status == "FAILED" {
                LawsuitNotice(text: s.errorMessage ?? "Não foi possível sincronizar os andamentos deste processo.", tone: .danger)
                operationButton(.retry, title: "Tentar sincronizar novamente")
                    .disabled(!canCreate || s.canRetry == false || operating != nil)
            }
            Text((s.lastSyncAt.map { "Última coleta: \(BR.dateTime($0, timeZone: tz))." } ?? "Primeira coleta pendente.")
                 + (s.nextAttemptAt != nil && !s.isSuspended ? " Próxima tentativa: \(BR.dateTime(s.nextAttemptAt, timeZone: tz))." : ""))
                .font(.orvya(.footnote)).foregroundStyle(Color.graphite)
        }
        Section("Processos vinculados") {
            ForEach(results) { r in
                if let mid = r.importedMatterId {
                    RouteLink(AppRoute.matter(id: mid)) {
                        resultLabel(r, fallbackTitle: s.matterTitle)
                    }
                } else {
                    resultLabel(r, fallbackTitle: s.matterTitle)
                }
            }
        }
    }

    // MARK: Pausada

    @ViewBuilder private func pausedSections(_ s: LawsuitSearch) -> some View {
        Section {
            LawsuitNotice(text: "Busca pausada. Os resultados recebidos e os processos já importados foram mantidos.", tone: .warning, systemImage: "pause")
            Text("\(PubText.count(s.resultCount, "processo encontrado", "processos encontrados")) · \(PubText.count(s.importedCount ?? 0, "importado", "importados"))").font(.orvya(.footnote))
            if canCreate, s.canResumeSearch {
                operationButton(.resume, title: "Retomar busca")
            }
        }
        resultsSection(s, state: { $0.isImported ? "Importado" : "Pendente" })
    }

    // MARK: Importação automática

    @ViewBuilder private func autoImportSections(_ s: LawsuitSearch) -> some View {
        Section {
            if s.isPending {
                LawsuitNotice(text: "Os processos são adicionados automaticamente e monitorados até o limite do plano. Você pode sair desta tela.", tone: .info, systemImage: "clock")
            } else if (s.importFailedCount ?? 0) == 0, !["FAILED", "NOT_FOUND", "LINKED"].contains(s.status) {
                LawsuitNotice(text: "Os processos elegíveis foram adicionados ao escritório.", tone: .info, systemImage: "info.circle")
            }
            if s.status == "FAILED" {
                LawsuitNotice(text: s.errorMessage ?? "A pesquisa foi interrompida.", tone: .danger)
                operationButton(.retry, title: "Retomar busca").disabled(!canCreate || operating != nil)
            }
            if let failed = s.importFailedCount, failed > 0 {
                LawsuitNotice(text: failed == 1 ? "1 processo não pôde ser adicionado. Os demais já estão no escritório." : "\(failed) processos não puderam ser adicionados. Os demais já estão no escritório.", tone: .warning)
                Button {
                    Task { await retryAutoImport() }
                } label: {
                    HStack { Text("Tentar adicionar pendentes"); if operating == .retry { Spacer(); ProgressView() } }
                }
                .disabled(!canCreate || operating != nil)
            }
            Text("\(PubText.count(s.importedCount ?? 0, "processo adicionado", "processos adicionados")) · \(PubText.count(s.resultCount, "encontrado", "encontrados"))").font(.orvya(.footnote))
        }
        if s.status == "NOT_FOUND" {
            Section { EmptyStateView(title: "Nenhum processo encontrado", systemImage: "magnifyingglass") }
        } else {
            resultsSection(s, state: { $0.isImported ? "Adicionado" : ($0.importError ?? "Adicionando automaticamente…") })
        }
    }

    // MARK: Busca comum

    @ViewBuilder private func searchSections(_ s: LawsuitSearch) -> some View {
        if s.isPending {
            Section {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("Busca em andamento").font(.orvya(.headline))
                    Text("Você pode sair desta tela; o resultado fica salvo aqui.").font(.orvya(.footnote)).foregroundStyle(Color.graphite).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .accessibilityElement(children: .combine)
            }
        } else if s.status == "FAILED" {
            Section {
                LawsuitNotice(text: s.errorMessage ?? "Não foi possível concluir a busca.", tone: .danger)
                operationButton(.retry, title: "Tentar novamente").disabled(!canCreate || operating != nil)
            }
        } else if s.status == "NOT_FOUND" {
            Section { EmptyStateView(title: "Nenhum processo encontrado", systemImage: "magnifyingglass") }
        } else {
            let importable = s.importableCount ?? results.filter { !$0.isImported }.count
            let canImport = canCreate && importable > 0
            Section {
                Text(PubText.count(s.resultCount, "processo encontrado", "processos encontrados") + (importable < s.resultCount ? " · \(importable) a importar" : ""))
                    .font(.orvya(.footnote))
                if canImport {
                    if s.monitorsOnImport {
                        Text("Os processos importados passam a ser monitorados quando houver vaga.").font(.orvya(.footnote)).foregroundStyle(Color.graphite)
                    } else {
                        Toggle(isOn: $monitor) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Monitorar os importados")
                                Text("Usa uma vaga por CNJ distinto.").font(.orvya(.caption)).foregroundStyle(Color.graphite)
                            }
                        }
                        .accessibilityIdentifier("lawsuit.monitorar")
                    }
                    Toggle("Importar em lote", isOn: $selecting)
                        .onChange(of: selecting) { _, on in if !on { pickAll = false; pickIds = [] } }
                    if selecting {
                        HStack {
                            Text(pickedCount == 0 ? "Nenhum selecionado" : PubText.count(pickedCount, "selecionado", "selecionados")).font(.orvya(.footnote))
                            Spacer()
                            if pickAll && pickIds.isEmpty {
                                Button("Limpar") { pickAll = false; pickIds = [] }.buttonStyle(.borderless).font(.orvya(.footnote))
                            } else {
                                Button("Selecionar todos (\(importable))") { pickAll = true; pickIds = [] }.buttonStyle(.borderless).font(.orvya(.footnote))
                            }
                        }
                        if pickAll && pickIds.isEmpty {
                            Text("Todos os \(importable) processos a importar estão selecionados, inclusive os ainda não carregados.").font(.orvya(.caption)).foregroundStyle(Color.graphite)
                        }
                        Button {
                            confirmBatch = true
                        } label: {
                            HStack { Text("Importar selecionados"); if batchRunning { Spacer(); ProgressView() } }
                        }
                        .disabled(pickedCount == 0 || importBusy)
                        .accessibilityIdentifier("lawsuit.importarSelecionados")
                    }
                }
                if let batchProgress {
                    Label(batchProgress, systemImage: "arrow.down").font(.orvya(.footnote))
                }
            }
            Section("Processos encontrados") {
                ForEach(results) { r in
                    foundRow(r, canImport: canImport)
                }
                loadMoreRow
            }
        }
    }

    @ViewBuilder private func foundRow(_ r: LawsuitSearchResult, canImport: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                if selecting, canImport, !r.isImported {
                    Button { togglePick(r.resultIndex) } label: {
                        Image(systemName: isPicked(r) ? "checkmark.circle.fill" : "circle").imageScale(.large)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(isPicked(r) ? "Desmarcar \(r.cnjFormatted ?? "")" : "Selecionar \(r.cnjFormatted ?? "")")
                }
                resultLabel(r, fallbackTitle: nil)
            }
            if let mid = r.importedMatterId {
                Button("Ver processo importado") { router.push(.matter(id: mid)) }
                    .buttonStyle(.borderless)
                    .font(.orvya(.subheadline))
            } else {
                Button {
                    Task { await importOne(r) }
                } label: {
                    HStack(spacing: 6) { Text("Importar processo").fontWeight(.semibold); if importing == r.resultIndex { ProgressView() } }
                }
                .buttonStyle(.borderless)
                .font(.orvya(.subheadline))
                .disabled(!canCreate || importBusy)
                .accessibilityLabel("Importar processo \(r.cnjFormatted ?? "")")
                .accessibilityIdentifier("lawsuit.importar")
            }
        }
    }

    private func resultLabel(_ r: LawsuitSearchResult, fallbackTitle: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(lawsuitNameCase(r.title).nilIfBlank ?? fallbackTitle ?? "Processo cadastrado").font(.orvya(.subheadline, weight: .semibold))
            if let n = r.cnjFormatted { Text(n).font(.orvya(.footnote).monospacedDigit()) }
            if let a = r.actionType?.nilIfBlank { Text(lawsuitNameCase(a)).font(.orvya(.caption)).foregroundStyle(Color.graphite) }
            if let c = r.courtLabel { Text(lawsuitNameCase(c)).font(.orvya(.caption)).foregroundStyle(Color.graphite) }
            if let d = r.distributedOn { Text("Distribuição: \(BR.date(d))").font(.orvya(.caption)).foregroundStyle(Color.graphite) }
            if let p = r.provenance, let source = p.source {
                Text("Fonte: \(source)" + (p.system.map { " · \($0)" } ?? "") + (p.complete == false ? " · dados parciais" : "")
                     + ((p.enrichment ?? []).contains { $0.provisional == true } ? " · complemento DataJud provisório" : ""))
                    .font(.orvya(.caption2)).foregroundStyle(Color.graphite)
            }
            if let e = r.importError?.nilIfBlank, !r.isImported { Text(e).font(.orvya(.caption)).foregroundStyle(Color.statusDanger) }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func resultsSection(_ s: LawsuitSearch, state: @escaping (LawsuitSearchResult) -> String) -> some View {
        Section("Processos") {
            ForEach(results) { r in
                VStack(alignment: .leading, spacing: 4) {
                    resultLabel(r, fallbackTitle: nil)
                    Text(state(r)).font(.orvya(.caption)).foregroundStyle(r.isImported ? Color.statusSuccess : Color.graphite)
                    if let mid = r.importedMatterId {
                        Button("Abrir processo") { router.push(.matter(id: mid)) }.buttonStyle(.borderless).font(.orvya(.subheadline))
                    }
                }
            }
            loadMoreRow
        }
    }

    @ViewBuilder private var loadMoreRow: some View {
        if nextCursor != nil {
            Button {
                Task { await loadMore() }
            } label: {
                HStack { Spacer(); if loadingMore { ProgressView() } else { Text("Carregar mais") }; Spacer() }
            }
            .disabled(loadingMore)
            .accessibilityIdentifier("lawsuit.carregarMais")
        }
    }

    private func operationButton(_ op: LawsuitSearchOperation, title: String) -> some View {
        Button {
            Task { await operate(op) }
        } label: {
            HStack { Text(title); if operating == op { Spacer(); ProgressView() } }
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if let s = search, !s.isLink {
            ToolbarItem(placement: .topBarTrailing) { Group {
                Menu {
                    if s.canPauseSearch {
                        Button { Task { await operate(.pause) } } label: { Label("Pausar busca", systemImage: "pause") }
                            .disabled(!canCreate || readOnly)
                    }
                    if s.canResumeSearch {
                        Button { Task { await operate(.resume) } } label: { Label("Retomar busca", systemImage: "play") }
                            .disabled(!canCreate || readOnly)
                    }
                    Button(role: .destructive) { confirmRemove = true } label: { DestructiveLabel("Remover busca", systemImage: OrvyaIcon.delete) }
                        .disabled(readOnly || !s.canManageSearch)
                } label: {
                    Label("Ações da busca", systemImage: "ellipsis")
                }
                .disabled(operating != nil)
                .accessibilityIdentifier("lawsuit.detalhe.acoes")
            }.orvyaHeaderTint() }
        }
    }

    // MARK: Seleção

    private var importBusy: Bool { batchRunning || importing != nil }

    private func isPicked(_ r: LawsuitSearchResult) -> Bool {
        !r.isImported && (pickAll ? !pickIds.contains(r.resultIndex) : pickIds.contains(r.resultIndex))
    }

    private func togglePick(_ index: Int) {
        if pickIds.contains(index) { pickIds.remove(index) } else { pickIds.insert(index) }
    }

    private var pickedCount: Int {
        let importedNow = Set(results.filter(\.isImported).map(\.resultIndex))
        let importable = search?.importableCount ?? results.filter { !$0.isImported }.count
        return pickAll ? max(0, importable - pickIds.count) : pickIds.subtracting(importedNow).count
    }

    // MARK: Dados

    private func loadFirstPage(quiet: Bool = false) async {
        do {
            let s = try await service.detail(id: id, limit: Self.pageSize)
            search = s
            results = s.result
            nextCursor = s.resultNextCursor
            loadError = nil
        } catch APIError.cancelled {
        } catch is CancellationError {
        } catch {
            if search == nil { loadError = error } else if !quiet { toasts.error(error) }
        }
    }

    /// Atualização periódica enquanto pendente. Com mais de uma página carregada ("Carregar mais"), a primeira página
    /// atualiza as linhas no lugar e as demais ficam: recarregar só a primeira encolhia a lista e a rolagem pulava.
    private func poll() async {
        guard results.count > Self.pageSize else {
            await loadFirstPage(quiet: true)
            return
        }
        guard let s = try? await service.detail(id: id, limit: Self.pageSize) else { return }
        search = s
        var fresh: [Int: LawsuitSearchResult] = [:]
        for r in s.result { fresh[r.resultIndex] = r }
        results = results.map { fresh[$0.resultIndex] ?? $0 }
    }

    private func loadMore() async {
        guard let cursor = nextCursor, !loadingMore else { return }
        loadingMore = true
        defer { loadingMore = false }
        do {
            let s = try await service.detail(id: id, cursor: cursor, limit: Self.pageSize)
            let known = Set(results.map(\.resultIndex))
            results += s.result.filter { !known.contains($0.resultIndex) }
            nextCursor = s.resultNextCursor
        } catch {
            toasts.error(error)
        }
    }

    /// Recarrega todas as páginas já vistas (depois de importar, os itens mudam de situação).
    private func reloadAll() async {
        let pages = max(1, Int((Double(results.count) / Double(Self.pageSize)).rounded(.up)))
        await loadFirstPage(quiet: true)
        var n = 1
        while n < pages, nextCursor != nil {
            await loadMore()
            n += 1
        }
    }

    private func operate(_ op: LawsuitSearchOperation) async {
        guard operating == nil, let s = search else { return }
        operating = op
        defer { operating = nil }
        do {
            try await op.run(service, id: s.id)
            toasts.success(op.success(isLink: s.isLink))
            if op == .remove {
                dismiss()
                return
            }
            await loadFirstPage(quiet: true)
        } catch {
            toasts.error(error)
        }
    }

    private func retryAutoImport() async {
        guard operating == nil, let s = search else { return }
        operating = .retry
        defer { operating = nil }
        do {
            try await service.retryAutoImport(id: s.id)
            toasts.info("Os processos pendentes serão adicionados em segundo plano.")
            await loadFirstPage(quiet: true)
        } catch {
            toasts.error(error)
        }
    }

    private func importOne(_ r: LawsuitSearchResult) async {
        guard !importBusy, let s = search else { return }
        importing = r.resultIndex
        defer { importing = nil }
        do {
            let result = try await service.importResult(id: s.id, resultIndex: r.resultIndex, monitor: monitor)
            if result.movementsPending == true {
                toasts.info(result.monitoring == true ? "Processo importado. Os andamentos serão buscados na próxima sincronização." : "Processo importado com os dados disponíveis, sem monitoramento ativo.")
            } else if result.monitoring == false, monitor || s.monitorsOnImport {
                toasts.info("Processo cadastrado sem monitoramento. Confira as vagas do plano e a situação do processo.")
            } else {
                toasts.success(result.created ? "Processo importado com \(PubText.count(result.movements, "andamento", "andamentos"))." : "Processo já cadastrado atualizado com os dados disponíveis.")
            }
            await reloadAll()
            await session.refresh()
        } catch let e as APIError where e.code == "MONITOR_ALREADY_IMPORTED" {
            toasts.info("Este processo já foi importado.")
            await reloadAll()
        } catch {
            toasts.error(error)
        }
    }

    private func importBatch() async {
        guard !importBusy, let s = search, pickedCount > 0 else { return }
        batchRunning = true
        defer { batchRunning = false }
        let importedNow = Set(results.filter(\.isImported).map(\.resultIndex))
        do {
            let started = try await service.importBatch(id: s.id, all: pickAll, resultIndexes: pickAll ? [] : Array(pickIds.subtracting(importedNow)).sorted(),
                                                        exclude: pickAll ? Array(pickIds).sorted() : [], monitor: monitor)
            batchProgress = "Importando \(started.total) \(started.total == 1 ? "processo" : "processos")…"
            var job: LawsuitImportJob?
            var attempts = 0
            // Acompanha o job a cada 1,2 s até concluir (o aviso segue no sino quando terminar fora da tela).
            while !Task.isCancelled, attempts < 600 {
                attempts += 1
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                guard let current = try? await service.job(id: started.jobId) else { continue }
                job = current
                if let done = current.result?.done, current.state != "completed" {
                    batchProgress = "Importando \(started.total) \(started.total == 1 ? "processo" : "processos")… \(done) de \(started.total)"
                }
                if current.isFinished { break }
            }
            batchProgress = nil
            pickAll = false
            pickIds = []
            selecting = false
            if let job { report(job) }
            await reloadAll()
            await session.refresh()
        } catch {
            batchProgress = nil
            toasts.error(error)
        }
    }

    private func report(_ job: LawsuitImportJob) {
        let r = job.result
        if r?.interrupted == true {
            let done = r?.done ?? 0
            toasts.error(done == 0 ? "Importação interrompida." : done == 1 ? "Importação interrompida. O processo já importado foi preservado."
                : "Importação interrompida. Os \(done) processos já importados foram preservados.")
        } else if job.state == "failed" {
            toasts.error(job.failedReason ?? "A importação não foi concluída.")
        } else if let failed = r?.failed, failed > 0 {
            toasts.error("\(PubText.count(r?.done ?? 0, "processo importado", "processos importados")); \(failed) com falha.")
        } else if let unmonitored = r?.unmonitored, unmonitored > 0 {
            toasts.info("\(PubText.count(r?.done ?? 0, "processo importado", "processos importados")); \(unmonitored) sem monitoramento por falta de vagas.")
        } else {
            let done = r?.done ?? 0
            let extra = (r?.pendingMovements ?? 0) > 0 ? " Os andamentos de \(r?.pendingMovements ?? 0) serão buscados na próxima sincronização." : ""
            toasts.success("\(done) \(done == 1 ? "processo importado" : "processos importados") com sucesso.\(extra)")
        }
    }
}

/// Aviso dentro de uma linha da lista (a faixa colorida do BannerView ficava como uma caixa dentro do cartão).
struct LawsuitNotice: View {
    let text: String
    var tone: StatusTone = .warning
    var systemImage = "exclamationmark.triangle"

    var body: some View {
        Label(text, systemImage: systemImage)
            .font(.orvya(.footnote))
            .foregroundStyle(tone == .neutral ? Color.graphite : tone.color)
    }
}

/// "MARIA DA SILVA x BANCO" → "Maria da Silva x Banco" (`formatNameCase` do shared, simplificado: preposições em minúsculas).
func lawsuitNameCase(_ value: String?) -> String {
    guard let value, !value.isEmpty else { return "" }
    let letters = value.filter(\.isLetter)
    guard !letters.isEmpty, letters == letters.uppercased() else { return value }
    let small: Set<String> = ["da", "de", "do", "das", "dos", "e", "x", "em", "na", "no", "a", "o"]
    return value.lowercased().split(separator: " ", omittingEmptySubsequences: false).enumerated().map { (i, word) -> String in
        let w = String(word)
        if i > 0, small.contains(w) { return w }
        if w.count <= 3, w.contains("."), w == w.lowercased() { return w.uppercased() }
        return w.prefix(1).uppercased() + w.dropFirst()
    }.joined(separator: " ")
}
