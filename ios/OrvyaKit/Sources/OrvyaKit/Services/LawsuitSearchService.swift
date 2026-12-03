import Foundation

/// Busca de processos automática e Monitor de buscas (`/lawsuit-monitors`). Escritas exigem `records.create` e o plano
/// `lawsuitSearch`; gerenciar (pausar, retomar, remover, repetir) é do criador ou do coordenador.
public struct LawsuitSearchService: Sendable {
    public let client: APIClient

    public init(client: APIClient) { self.client = client }

    /// `GET /lawsuit-monitors`: uma aba do Monitor (individuais, por OAB ou vínculos), com situação e busca por CNJ/OAB.
    public func list(group: LawsuitSearchGroup, status: LawsuitSearchStatusFilter? = nil, query: String? = nil,
                     limit: Int = 25, cursor: String? = nil) async throws -> Page<LawsuitSearch> {
        var q = Query()
        q.add("mode", group.rawValue)
        if group != .links { q.add("status", status?.rawValue) }
        q.add("q", query.map { String($0.trimmingCharacters(in: .whitespaces).prefix(40)) })
        q.add("limit", limit)
        q.add("cursor", cursor)
        return try await client.send(.get("/lawsuit-monitors", query: q.items))
    }

    /// `GET /lawsuit-monitors/{id}`: a busca com uma página dos resultados (30, 60 ou 100 por página).
    public func detail(id: String, cursor: String? = nil, limit: Int = 30) async throws -> LawsuitSearch {
        var q = Query()
        q.add("cursor", cursor)
        q.add("limit", limit)
        return try await client.send(.get("/lawsuit-monitors/\(id)", query: q.items))
    }

    /// `GET /lawsuit-monitors/quota`: vagas de monitoramento (CNJs distintos acompanhados).
    public func quota() async throws -> LawsuitMonitorQuota {
        try await client.send(.get("/lawsuit-monitors/quota"))
    }

    /// `GET /lawsuit-monitors/catalog`: fontes da busca por tribunal ou fonte, com a disponibilidade de agora.
    public func catalog() async throws -> SearchCatalog {
        try await client.send(.get("/lawsuit-monitors/catalog"))
    }

    /// `POST /lawsuit-monitors` (202). A mesma chave de idempotência devolve as mesmas buscas (rede ruim, toque repetido).
    public func create(_ input: LawsuitSearchCreateInput, idempotencyKey: String? = nil) async throws -> LawsuitSearchCreateResult {
        var headers: [String: String] = [:]
        if let idempotencyKey { headers["Idempotency-Key"] = idempotencyKey }
        return try await client.send(Endpoint(.post, "/lawsuit-monitors", body: .encode(input), headers: headers))
    }

    /// `POST /lawsuit-monitors/{id}/import`: cadastra um processo encontrado (CNJ já monitora; OAB/fonte só com `monitor`).
    public func importResult(id: String, resultIndex: Int, monitor: Bool) async throws -> LawsuitSearchImportResult {
        struct Body: Encodable { let resultIndex: Int; let monitor: Bool }
        return try await client.send(.post("/lawsuit-monitors/\(id)/import", Body(resultIndex: resultIndex, monitor: monitor)))
    }

    /// `POST /lawsuit-monitors/{id}/import-batch` (202): todos (menos `exclude`) ou os índices escolhidos, em segundo plano.
    public func importBatch(id: String, all: Bool, resultIndexes: [Int], exclude: [Int], monitor: Bool) async throws -> LawsuitSearchBatchImport {
        struct Body: Encodable { let all: Bool; let monitor: Bool; let resultIndexes: [Int]; let exclude: [Int] }
        return try await client.send(.post("/lawsuit-monitors/\(id)/import-batch", Body(all: all, monitor: monitor, resultIndexes: resultIndexes, exclude: exclude)))
    }

    /// `GET /jobs/{id}`: andamento da importação em lote.
    public func job(id: String) async throws -> LawsuitImportJob {
        try await client.send(.get("/jobs/\(id)"))
    }

    /// `POST /lawsuit-monitors/{id}/retry` (202): repete a busca com falha ou reagenda a coleta do vínculo.
    public func retry(id: String) async throws -> LawsuitSearch {
        try await client.send(.post("/lawsuit-monitors/\(id)/retry"))
    }

    /// `POST /lawsuit-monitors/{id}/retry-auto-import` (202): reenvia os processos pendentes da importação automática.
    public func retryAutoImport(id: String) async throws {
        try await client.execute(.post("/lawsuit-monitors/\(id)/retry-auto-import"))
    }

    /// `GET /lawsuit-monitors/welcome-oab`: a busca das boas-vindas pela OAB (nil antes de começar).
    public func welcomeOabStatus() async throws -> WelcomeOabProgress? {
        struct R: Decodable { let search: WelcomeOabProgress? }
        let r: R = try await client.send(.get("/lawsuit-monitors/welcome-oab"))
        return r.search
    }

    /// `POST /lawsuit-monitors/welcome-oab` (202): começa a busca dos processos da OAB, com importação e monitoramento
    /// automáticos; o servidor encerra as boas-vindas (`welcomeOabPending` falso).
    public func startWelcomeOab(number: String, uf: String) async throws {
        struct Body: Encodable { let oabNumber: String; let oabUf: String }
        try await client.execute(.post("/lawsuit-monitors/welcome-oab", Body(oabNumber: number, oabUf: uf)))
    }

    /// `DELETE /lawsuit-monitors/welcome-oab` (204): "Não tenho OAB", as boas-vindas não voltam em nenhum aparelho.
    public func declineWelcomeOab() async throws {
        try await client.execute(.delete("/lawsuit-monitors/welcome-oab"))
    }

    /// `POST /lawsuit-monitors/{id}/pause`.
    public func pause(id: String) async throws -> LawsuitSearch {
        try await client.send(.post("/lawsuit-monitors/\(id)/pause"))
    }

    /// `POST /lawsuit-monitors/{id}/resume` (202).
    public func resume(id: String) async throws -> LawsuitSearch {
        try await client.send(.post("/lawsuit-monitors/\(id)/resume"))
    }

    /// `DELETE /lawsuit-monitors/{id}` (204). Vínculos de monitoramento: `422 MONITORING_SEPARATE`.
    public func remove(id: String) async throws {
        try await client.execute(.delete("/lawsuit-monitors/\(id)"))
    }
}
