import Foundation

/// Processos e casos (`backend/app/Modules/Matters/routes.php`), sugestões de audiência do processo e tarefas em lote.
public struct MattersService: Sendable {
    public let client: APIClient

    public init(client: APIClient) { self.client = client }

    // MARK: - Lista, exportação e lote

    /// `POST /matters/search` (filtros no corpo).
    public func search(_ filters: MatterFilters, sort: MatterSort = .lastMovementDesc, limit: Int = 30, cursor: String? = nil) async throws -> MatterSearchPage {
        struct Body: Encodable {
            let status: String
            let lastMovement: MatterPeriodFilter?
            let responsibleIds: [String]
            let clientIds: [String]
            let teamId: String?
            let type: String
            let important: Bool?
            let monitorStatus: [String]
            let instances: [String]
            let q: String?
            let sort: String
            let limit: Int
            let cursor: String?
        }
        let body = Body(status: filters.status, lastMovement: filters.lastMovement, responsibleIds: filters.responsibleIds, clientIds: filters.clientIds,
                        teamId: filters.teamId, type: filters.type, important: filters.important, monitorStatus: filters.monitorStatus,
                        instances: filters.instances, q: filters.q?.nilIfBlank, sort: sort.rawValue, limit: limit, cursor: cursor)
        return try await client.send(.post("/matters/search", body))
    }

    /// Todos os ids do resultado ("Selecionar todos os resultados"), percorrendo as páginas.
    public func allIds(_ filters: MatterFilters, sort: MatterSort = .lastMovementDesc, max: Int = 5000) async throws -> [String] {
        var ids: [String] = []
        var cursor: String?
        repeat {
            let page = try await search(filters, sort: sort, limit: 200, cursor: cursor)
            ids += page.items.map(\.id)
            cursor = page.nextCursor
        } while cursor != nil && ids.count < max
        return ids
    }

    /// Planilha da lista (`GET /matters/export`, até 5.000 processos).
    public func exportList(_ filters: MatterFilters, sort: MatterSort = .lastMovementDesc) async throws -> DownloadedFile {
        var q = Query()
        q.add("filters", filters.json)
        q.add("sort", sort.rawValue)
        return try await client.download(.get("/matters/export", query: q.items), fallbackName: "processos.xlsx")
    }

    /// PDF da lista (`GET /matters/print?kind=LISTA|FICHA|RESUMO`).
    public func printList(kind: String, _ filters: MatterFilters, sort: MatterSort = .lastMovementDesc) async throws -> DownloadedFile {
        var q = Query()
        q.add("kind", kind)
        q.add("filters", filters.json)
        q.add("sort", sort.rawValue)
        return try await client.download(.get("/matters/print", query: q.items), fallbackName: "processos.pdf")
    }

    /// `POST /matters/bulk` (202): até 500 ids por tarefa.
    public func bulk(_ action: MatterBulkAction, ids: [String], clientId: String? = nil, roleId: String? = nil, responsibleId: String? = nil) async throws -> MatterJobRef {
        struct Params: Encodable { let clientId: String?; let roleId: String?; let responsibleId: String? }
        struct Body: Encodable { let action: MatterBulkAction; let ids: [String]; let params: Params }
        return try await client.send(.post("/matters/bulk", Body(action: action, ids: ids, params: Params(clientId: clientId, roleId: roleId, responsibleId: responsibleId))))
    }

    /// `GET /jobs/{id}` (só o próprio usuário vê a tarefa).
    public func job(_ id: String) async throws -> MatterJobStatus {
        try await client.send(.get("/jobs/\(id)"))
    }

    /// Envia o lote em blocos de 500 e acompanha cada tarefa até o fim. Devolve o resultado somado e os ids que falharam.
    public func runBulk(_ action: MatterBulkAction, ids: [String], clientId: String? = nil, roleId: String? = nil, responsibleId: String? = nil,
                        pollInterval: UInt64 = 1_200_000_000, maxWait: TimeInterval = 600,
                        onProgress: (@Sendable (Double) -> Void)? = nil) async throws -> (done: Int, failed: [String], errors: [MatterBulkResult.Failure]) {
        let deadline = Date().addingTimeInterval(maxWait)
        var jobs: [(id: String, size: Int)] = []
        var unsent: [String] = []
        var firstError: Error?
        var start = 0
        while start < ids.count {
            let batch = Array(ids[start..<min(start + 500, ids.count)])
            do {
                let ref = try await bulk(action, ids: batch, clientId: clientId, roleId: roleId, responsibleId: responsibleId)
                jobs.append((ref.jobId, batch.count))
            } catch {
                unsent += batch
                firstError = firstError ?? error
            }
            start += 500
        }
        if jobs.isEmpty, let firstError { throw firstError }
        var done = 0
        var failed = unsent
        var errors: [MatterBulkResult.Failure] = []
        var finished = 0
        for job in jobs {
            while true {
                try Task.checkCancellation()
                let st = try await self.job(job.id)
                let partial = (Double(finished) + st.progressPercent / 100 * Double(job.size)) / Double(max(1, ids.count))
                onProgress?(min(1, partial))
                if st.state == "completed" {
                    done += st.result?.done ?? job.size
                    let errs = st.result?.errors ?? []
                    errors += errs
                    failed += errs.map(\.id)
                    break
                }
                if st.state == "failed" {
                    throw APIError.server(status: 500, code: "JOB_FAILED", message: st.failedReason ?? APIError.genericMessage, fieldErrors: [], requestId: nil)
                }
                if Date() > deadline {
                    throw APIError.server(status: 504, code: "JOB_TIMEOUT", message: "A ação continua em andamento no servidor. Atualize a lista em instantes.", fieldErrors: [], requestId: nil)
                }
                try await Task.sleep(nanoseconds: pollInterval)
            }
            finished += job.size
        }
        onProgress?(1)
        return (done, failed, errors)
    }

    // MARK: - Cadastro e detalhe

    public func create(_ input: MatterInput) async throws -> MatterDetail {
        try await client.send(.post("/matters", input.normalized()))
    }

    /// `POST /matters/lookup`: capa do processo no tribunal, sem gravar (plano `lawsuitSearch`).
    public func lookup(cnjNumber: String, courtId: String?) async throws -> MatterLookupResult {
        struct Body: Encodable { let cnjNumber: String; let courtId: String? }
        return try await client.send(.post("/matters/lookup", Body(cnjNumber: MatterCNJ.digits(cnjNumber), courtId: courtId)))
    }

    public func get(_ id: String) async throws -> MatterDetail {
        try await client.send(.get("/matters/\(id)"))
    }

    /// `PUT /matters/{id}` completo com `If-Match: <version>` (409 `VERSION_CONFLICT` se mudou).
    public func update(_ id: String, _ input: MatterInput, version: Int?) async throws -> MatterDetail {
        var headers: [String: String] = [:]
        if let version { headers["If-Match"] = String(version) }
        return try await client.send(Endpoint(.put, "/matters/\(id)", body: .encode(input), headers: headers))
    }

    public func delete(_ id: String) async throws {
        try await client.execute(.delete("/matters/\(id)"))
    }

    public func close(_ id: String) async throws -> MatterDetail {
        try await client.send(.post("/matters/\(id)/close"))
    }

    public func reopen(_ id: String) async throws -> MatterDetail {
        try await client.send(.post("/matters/\(id)/reopen"))
    }

    public func setImportant(_ id: String, _ important: Bool) async throws {
        struct Body: Encodable { let important: Bool }
        try await client.execute(.patch("/matters/\(id)/important", Body(important: important)))
    }

    /// Dispensa (ou volta a mostrar) a sugestão de cadastrar honorário.
    public func setHonoraryBanner(_ id: String, dismissed: Bool = true) async throws {
        struct Body: Encodable { let dismissed: Bool }
        try await client.execute(.patch("/matters/\(id)/honorary-banner", Body(dismissed: dismissed)))
    }

    /// Carga única do detalhe (`GET /matters/{id}/overview`).
    public func overview(_ id: String) async throws -> MatterOverview {
        try await client.send(.get("/matters/\(id)/overview"))
    }

    /// Relatório PDF do processo.
    public func report(_ id: String) async throws -> DownloadedFile {
        try await client.download(.get("/matters/\(id)/report"), fallbackName: "processo.pdf")
    }

    // MARK: - Partes

    public func exportParties(_ id: String) async throws -> DownloadedFile {
        try await client.download(.get("/matters/\(id)/parties/export"), fallbackName: "partes.xlsx")
    }

    public func parties(_ id: String) async throws -> [MatterParty] {
        try await client.send(.get("/matters/\(id)/parties"))
    }

    public func addParty(_ id: String, _ party: MatterPartyInput) async throws -> [MatterParty] {
        try await client.send(.post("/matters/\(id)/parties", party))
    }

    public func updateParty(_ id: String, partyId: String, _ party: MatterPartyInput) async throws -> [MatterParty] {
        try await client.send(.put("/matters/\(id)/parties/\(partyId)", party))
    }

    /// `422 MATTER_NEEDS_CLIENT` ao remover o último cliente.
    public func removeParty(_ id: String, partyId: String) async throws -> [MatterParty] {
        try await client.send(Endpoint(.delete, "/matters/\(id)/parties/\(partyId)"))
    }

    // MARK: - Instâncias e tribunal

    public func instances(_ id: String) async throws -> MatterInstancesResponse {
        try await client.send(.get("/matters/\(id)/instances"))
    }

    /// Recurso ou desdobramento (manual ou buscando no tribunal).
    public func addInstance(_ id: String, _ input: MatterInstanceInput) async throws -> MatterInstanceRow {
        try await client.send(.post("/matters/\(id)/instances", input))
    }

    public func setInstanceMonitoring(_ id: String, instanceId: String, enabled: Bool) async throws -> MatterInstanceRow {
        let path = "/matters/\(id)/instances/\(instanceId)/monitor"
        return try await client.send(enabled ? .post(path) : Endpoint(.delete, path))
    }

    public func setCurrentInstance(_ id: String, _ instance: String) async throws -> MatterDetail {
        struct Body: Encodable { let instance: String }
        return try await client.send(.patch("/matters/\(id)/current-instance", Body(instance: instance)))
    }

    /// Vincula ao tribunal: `monitorStatus` pode voltar `SUSPENDED` (sem vaga) ou `FAILED`. `402 PLAN_LIMIT_REACHED` sem vagas.
    public func linkCourt(_ id: String) async throws -> MatterDetail {
        try await client.send(.post("/matters/\(id)/monitor"))
    }

    public func unlinkCourt(_ id: String) async throws -> MatterDetail {
        try await client.send(Endpoint(.delete, "/matters/\(id)/monitor"))
    }

    /// Vagas de monitoramento do escritório (`GET /lawsuit-monitors/quota`, plano `lawsuitSearch`).
    public func monitoringQuota() async throws -> MatterMonitoringQuota {
        try await client.send(.get("/lawsuit-monitors/quota"))
    }

    // MARK: - Apensos

    /// Apensa `childId` a este processo. Devolve este processo.
    public func attach(_ id: String, childId: String) async throws -> MatterDetail {
        struct Body: Encodable { let childId: String }
        return try await client.send(.post("/matters/\(id)/attach", Body(childId: childId)))
    }

    /// Apensa este processo a `parentId`. Devolve este processo.
    public func attachTo(_ id: String, parentId: String) async throws -> MatterDetail {
        struct Body: Encodable { let parentId: String }
        return try await client.send(.post("/matters/\(id)/attach-to", Body(parentId: parentId)))
    }

    public func detach(_ id: String) async throws -> MatterDetail {
        try await client.send(Endpoint(.delete, "/matters/\(id)/attach"))
    }

    // MARK: - Andamentos

    public static func movementsQuery(limit: Int, cursor: String?, q: String?, source: String?, instanceId: String?, matterId: String? = nil) -> [URLQueryItem] {
        var query = Query()
        query.add("limit", limit)
        query.add("cursor", cursor)
        query.add("q", q?.nilIfBlank)
        query.add("source", source == "ALL" ? nil : source)
        query.add("instanceId", instanceId)
        query.add("matterId", matterId)
        return query.items
    }

    /// Andamentos do processo, do mais recente ao mais antigo. `instanceId = "ROOT"` = processo principal.
    public func movements(_ id: String, limit: Int = 30, cursor: String? = nil, q: String? = nil, source: String? = nil, instanceId: String? = nil) async throws -> Page<MatterMovement> {
        try await client.send(.get("/matters/\(id)/movements", query: Self.movementsQuery(limit: limit, cursor: cursor, q: q, source: source, instanceId: instanceId)))
    }

    /// Índice (0-based) do andamento na mesma ordem e filtros da lista, para abrir a página certa.
    public func movementPosition(_ id: String, movementId: String, q: String? = nil, source: String? = nil, instanceId: String? = nil) async throws -> Int {
        struct Position: Decodable { let position: Int }
        var query = Query()
        query.add("q", q?.nilIfBlank)
        query.add("source", source == "ALL" ? nil : source)
        query.add("instanceId", instanceId)
        let r: Position = try await client.send(.get("/matters/\(id)/movements/\(movementId)/position", query: query.items))
        return r.position
    }

    /// Andamentos globais (`GET /movements`): todos os processos visíveis.
    public func allMovements(limit: Int = 30, cursor: String? = nil, q: String? = nil, source: String? = nil, matterId: String? = nil) async throws -> Page<MatterMovement> {
        try await client.send(.get("/movements", query: Self.movementsQuery(limit: limit, cursor: cursor, q: q, source: source, instanceId: nil, matterId: matterId)))
    }

    public func createMovement(_ matterId: String, _ input: MatterMovementInput) async throws -> MatterMovement {
        try await client.send(.post("/matters/\(matterId)/movements", input))
    }

    /// Só andamentos manuais (`422 MOVEMENT_AUTOMATIC`).
    public func updateMovement(_ matterId: String, movementId: String, _ input: MatterMovementInput) async throws -> MatterMovement {
        try await client.send(.put("/matters/\(matterId)/movements/\(movementId)", input))
    }

    public func deleteMovement(_ matterId: String, movementId: String) async throws {
        try await client.execute(.delete("/matters/\(matterId)/movements/\(movementId)"))
    }

    // MARK: - Sugestões de audiência (módulo Alerts, por processo)

    public func hearingSuggestions(_ matterId: String) async throws -> [MatterHearingSuggestion] {
        let r: MatterHearingSuggestions = try await client.send(.get("/matters/\(matterId)/hearing-suggestions"))
        return r.items
    }

    /// Voto `UP`/`DOWN` (liberado em somente leitura).
    public func voteHearingSuggestion(_ matterId: String, movementId: String, vote: String) async throws {
        struct Body: Encodable { let vote: String }
        try await client.execute(.post("/matters/\(matterId)/hearing-suggestions/\(movementId)/feedback", Body(vote: vote)))
    }

    public func removeHearingVote(_ matterId: String, movementId: String) async throws {
        try await client.execute(.delete("/matters/\(matterId)/hearing-suggestions/\(movementId)/feedback"))
    }

    // MARK: - Valores do processo (demandas)

    public func demands(_ id: String) async throws -> MatterDemandsResponse {
        try await client.send(.get("/matters/\(id)/demands"))
    }

    public func demandTypes() async throws -> MatterDemandTypes {
        try await client.send(.get("/reference/demand-types"))
    }

    public func createDemand(_ id: String, _ input: MatterDemandInput) async throws -> MatterDemand {
        try await client.send(.post("/matters/\(id)/demands", input))
    }

    public func updateDemand(_ id: String, demandId: String, _ input: MatterDemandInput) async throws -> MatterDemand {
        try await client.send(.put("/matters/\(id)/demands/\(demandId)", input))
    }

    public func deleteDemand(_ id: String, demandId: String) async throws {
        try await client.execute(.delete("/matters/\(id)/demands/\(demandId)"))
    }

    /// "Atualizar valores": recalcula e grava o valor corrigido de todas as matérias.
    public func recalculateDemands(_ id: String) async throws -> MatterDemandRecalc {
        try await client.send(.post("/matters/\(id)/demands/recalculate"))
    }

    public func exportDemands(_ id: String) async throws -> DownloadedFile {
        try await client.download(.get("/matters/\(id)/demands/export"), fallbackName: "valores.xlsx")
    }
}
