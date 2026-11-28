import Foundation

/// Publicações (`/publications`, `/publication-searches`): exige `publications.access` (todos menos Colaborador) e o plano
/// `publications`. Cada método é um endpoint usado pelas telas do web.
public struct PublicationsService: Sendable {
    public let client: APIClient

    public init(client: APIClient) { self.client = client }

    // MARK: - Lista

    /// `GET /publications/counts`: contadores das abas e quantidade de pesquisas cadastradas.
    public func counts() async throws -> PublicationCounts {
        try await client.send(.get("/publications/counts"))
    }

    /// `GET /publications`: uma aba (situação), período e busca (conteúdo, diário ou CNJ com 4+ dígitos), do mais recente.
    public func list(status: PublicationStatus = .received, query: String? = nil, period: PublicationPeriod = .all,
                     limit: Int = 20, cursor: String? = nil) async throws -> Page<Publication> {
        var q = Query()
        q.add("status", status.rawValue)
        q.add("q", query?.nilIfBlank)
        q.add("period", period.rawValue)
        q.add("limit", limit)
        q.add("cursor", cursor)
        return try await client.send(.get("/publications", query: q.items))
    }

    // MARK: - Página da publicação

    /// `GET /publications/{id}`: o item da lista, a pesquisa que a capturou e as atividades criadas a partir dela.
    public func detail(id: String) async throws -> Publication {
        try await client.send(.get("/publications/\(id)"))
    }

    /// `GET /publications/{id}/neighbors`: anterior e próxima na lista de origem (mesma aba, busca e período).
    public func neighbors(id: String, status: PublicationStatus, query: String? = nil, period: PublicationPeriod = .all) async throws -> PublicationNeighbors {
        var q = Query()
        q.add("status", status.rawValue)
        q.add("q", query?.nilIfBlank)
        q.add("period", period.rawValue)
        return try await client.send(.get("/publications/\(id)/neighbors", query: q.items))
    }

    /// `GET /publications/{id}/suggestions`: prazos, audiências e datas que o texto indica.
    public func suggestions(id: String) async throws -> [PublicationSuggestion] {
        let r: PublicationSuggestionsResponse = try await client.send(.get("/publications/\(id)/suggestions"))
        return r.suggestions
    }

    // MARK: - Tratamento

    /// `POST /publications/{id}/link`: vincula a um processo sem concluir (a publicação continua na mesma aba).
    public func link(id: String, matterId: String) async throws -> Publication {
        struct Body: Encodable { let matterId: String }
        return try await client.send(.post("/publications/\(id)/link", Body(matterId: matterId)))
    }

    /// `POST /publications/{id}/assign`: conclui no processo, cria as atividades revisadas e aplica o workflow escolhido.
    public func assign(id: String, _ input: PublicationAssignInput) async throws -> PublicationAssignResult {
        try await client.send(.post("/publications/\(id)/assign", input))
    }

    /// `POST /publications/{id}/complete`: conclui (registra no processo vinculado, se houver e for visível).
    public func complete(id: String) async throws -> Publication {
        try await client.send(.post("/publications/\(id)/complete"))
    }

    /// `POST /publications/{id}/discard`: vai para Dispensadas (pode ser restaurada).
    public func discard(id: String) async throws -> Publication {
        try await client.send(.post("/publications/\(id)/discard"))
    }

    /// `POST /publications/{id}/restore`: a dispensada volta para Recebidas.
    public func restore(id: String) async throws -> Publication {
        try await client.send(.post("/publications/\(id)/restore"))
    }

    /// `POST /publications/{id}/exclude`: "Não é do escritório" — apaga o conteúdo e a publicação some do app.
    public func exclude(id: String) async throws -> PublicationExcludeResult {
        try await client.send(.post("/publications/\(id)/exclude"))
    }

    // MARK: - Importação

    /// `POST /publications/import` com a lista JSON ou o CSV (até 500 publicações).
    public func importPublications(_ payload: PublicationImportPayload, searchId: String? = nil) async throws -> PublicationImportResult {
        let body: PublicationImportBody
        switch payload {
        case let .items(items): body = PublicationImportBody(items: items, csv: nil, searchId: searchId)
        case let .csv(text): body = PublicationImportBody(items: nil, csv: text, searchId: searchId)
        }
        return try await client.send(.post("/publications/import", body))
    }

    /// Importação de itens já montados (por exemplo, a partir de um formulário).
    public func importItems(_ items: [PublicationImportItem], searchId: String? = nil) async throws -> PublicationImportResult {
        let values = items.map { item -> JSONValue in
            var o: [String: JSONValue] = ["publishedAt": .string(item.publishedAt), "content": .string(item.content)]
            if let j = item.journal { o["journal"] = .string(j) }
            if let c = item.cnjNumber { o["cnjNumber"] = .string(c) }
            return .object(o)
        }
        return try await importPublications(.items(values), searchId: searchId)
    }

    // MARK: - Pesquisas em diários

    /// `GET /publication-searches`: nomes pesquisados, uso do limite do plano e provedor.
    public func searches() async throws -> PublicationSearchList {
        try await client.send(.get("/publication-searches"))
    }

    /// `POST /publication-searches`. Ativar além do limite: `402 PLAN_LIMIT_REACHED`.
    public func createSearch(_ input: PublicationSearchInput) async throws -> PublicationSearch {
        try await client.send(.post("/publication-searches", input))
    }

    /// `PUT /publication-searches/{id}`.
    public func updateSearch(id: String, _ input: PublicationSearchInput) async throws -> PublicationSearch {
        try await client.send(.put("/publication-searches/\(id)", input))
    }

    /// `DELETE /publication-searches/{id}` (204).
    public func deleteSearch(id: String) async throws {
        try await client.execute(.delete("/publication-searches/\(id)"))
    }

    // MARK: - Atividade avulsa a partir da publicação (módulo Activities)

    /// `GET /task-lists`: listas da pessoa; a padrão recebe as tarefas.
    public func taskLists() async throws -> [PublicationTaskList] {
        try await client.send(.get("/task-lists"))
    }

    /// `GET /activity-title-items/{type}`: títulos tabelados do tipo (a atividade avulsa exige um deles).
    public func titleItems(type: ActivityType) async throws -> [ActivityTitleCatalogItem] {
        try await client.send(.get("/activity-title-items/" + type.rawValue))
    }

    /// `POST /activities` com `sourcePublicationId`: a atividade fica ligada à publicação sem concluí-la.
    public func createActivity(_ input: PublicationStandaloneActivityInput) async throws -> PublicationStandaloneActivity {
        try await client.send(.post("/activities", input))
    }
}
