import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Contatos (`backend/app/Modules/Contacts/routes.php`): lista, CRUD, lote, mesclagem, importação, exportação, resumo,
/// abas relacionadas e notificações por e-mail.
public struct ContactsService: Sendable {
    public let client: APIClient

    public init(client: APIClient) { self.client = client }

    // MARK: Lista

    /// `GET /contacts` (ordem por nome; `limit` 1–200, padrão 25).
    public func list(_ filters: ContactFilters = ContactFilters(), cursor: String? = nil, limit: Int = 25) async throws -> ContactsPage {
        var q = filters.query
        q.add("limit", limit)
        q.add("cursor", cursor)
        return try await client.send(.get("/contacts", query: q.items))
    }

    /// Todos os ids dos resultados ("selecionar todos os resultados" do web, em páginas de 50).
    public func allIds(_ filters: ContactFilters, max: Int = 5000) async throws -> [String] {
        var ids: [String] = []
        var cursor: String?
        repeat {
            let page = try await list(filters, cursor: cursor, limit: 50)
            ids += page.items.map(\.id)
            cursor = page.nextCursor
        } while cursor != nil && ids.count < max
        return ids
    }

    /// `GET /contacts/export` — planilha XLSX com os filtros da lista (até 20.000; acima, 422 `EXPORT_LIMIT_EXCEEDED`).
    public func export(_ filters: ContactFilters = ContactFilters()) async throws -> DownloadedFile {
        try await client.download(.get("/contacts/export", query: filters.query.items), fallbackName: "contatos.xlsx")
    }

    /// `POST /contacts/import` — CSV (≤ 5 MB) no campo `file`.
    public func importCSV(_ data: Data, fileName: String = "contatos.csv") async throws -> ContactImportResult {
        var form = MultipartForm()
        form.addFile("file", data: data, fileName: fileName, mimeType: "text/csv")
        return try await client.send(Endpoint(.post, "/contacts/import", body: .multipart(form)))
    }

    // MARK: CRUD

    public func get(_ id: String) async throws -> Contact {
        try await client.send(.get("/contacts/\(id)"))
    }

    /// `POST /contacts` com `Idempotency-Key` (repetir com a mesma chave não duplica o contato).
    public func create(_ input: ContactInput, idempotencyKey: String) async throws -> Contact {
        try await client.send(Endpoint(.post, "/contacts", body: .encode(input), headers: ["Idempotency-Key": idempotencyKey]))
    }

    /// `PUT /contacts/{id}` — devolve o registro sem `canEdit`/`createdByName` (releia o detalhe para as permissões).
    public func update(_ id: String, _ input: ContactInput) async throws -> Contact {
        try await client.send(.put("/contacts/\(id)", input))
    }

    /// `DELETE /contacts/{id}` — 409 `CONTACT_HAS_MATTERS` com processo ativo.
    public func delete(_ id: String) async throws {
        try await client.execute(.delete("/contacts/\(id)"))
    }

    /// `POST /contacts/batch` — até 100 ids por chamada; falhas por item não abortam.
    public func batch(ids: [String], action: ContactBatchAction) async throws -> ContactBatchResult {
        struct Body: Encodable { let ids: [String]; let action: ContactBatchAction }
        return try await client.send(.post("/contacts/batch", Body(ids: ids, action: action)))
    }

    /// Lote em partes de 100, somando os resultados (como `runIdBatches` do web).
    public func batchAll(ids: [String], action: ContactBatchAction, progress: (@Sendable (Int, Int) -> Void)? = nil) async throws -> ContactBatchResult {
        var updated: [String] = []
        var failed: [ContactBatchResult.Failure] = []
        var done = 0
        for start in stride(from: 0, to: ids.count, by: 100) {
            let chunk = Array(ids[start..<min(start + 100, ids.count)])
            let r = try await batch(ids: chunk, action: action)
            updated += r.updated
            failed += r.failed
            done += chunk.count
            progress?(done, ids.count)
        }
        return ContactBatchResult(updated: updated, failed: failed)
    }

    /// `POST /contacts/merge` — `fieldChoices`: campo → id do contato cujo valor fica.
    public func merge(keepId: String, mergeIds: [String], fieldChoices: [String: String]) async throws -> ContactMergeResult {
        struct Body: Encodable { let keepId: String; let mergeIds: [String]; let fieldChoices: [String: String] }
        return try await client.send(.post("/contacts/merge", Body(keepId: keepId, mergeIds: mergeIds, fieldChoices: fieldChoices)))
    }

    // MARK: Abas do detalhe

    public func summary(_ id: String) async throws -> ContactSummary {
        try await client.send(.get("/contacts/\(id)/summary"))
    }

    public func relatedMatters(_ id: String) async throws -> [ContactMatterRow] {
        try await client.send(.get("/contacts/\(id)/related/matters"))
    }

    public func relatedConsultations(_ id: String) async throws -> [ContactConsultationRow] {
        try await client.send(.get("/contacts/\(id)/related/consultations"))
    }

    public func relatedDocuments(_ id: String) async throws -> [ContactDocumentRow] {
        try await client.send(.get("/contacts/\(id)/related/documents"))
    }

    /// Plano `billing` e `honoraries.access` (senão 403).
    public func relatedExpenses(_ id: String) async throws -> [ContactExpenseRow] {
        try await client.send(.get("/contacts/\(id)/related/expenses"))
    }

    public func relatedHonoraries(_ id: String) async throws -> [ContactHonoraryRow] {
        try await client.send(.get("/contacts/\(id)/related/honoraries"))
    }

    // MARK: Notificações ao cliente

    public func notifications(_ id: String) async throws -> [ContactNotification] {
        try await client.send(.get("/contacts/\(id)/notifications"))
    }

    /// `POST /contacts/{id}/notifications` — 422 `email` quando já existe o mesmo tipo para o e-mail.
    public func addNotification(_ id: String, type: String, email: String) async throws -> ContactNotification {
        struct Body: Encodable { let type: String; let email: String }
        return try await client.send(.post("/contacts/\(id)/notifications", Body(type: type, email: email.trimmingCharacters(in: .whitespaces).lowercased())))
    }

    public func removeNotification(_ id: String, notificationId: String) async throws {
        try await client.execute(.delete("/contacts/\(id)/notifications/\(notificationId)"))
    }
}

/// Consulta de CEP no ViaCEP (API pública, chamada direto do aparelho como o web faz no navegador; só o CEP sai do app).
public struct ContactsCEPLookup: Sendable {
    let transport: HTTPTransport
    let base: URL

    public init(transport: HTTPTransport = URLSessionTransport(timeout: 10), base: URL = URL(string: "https://viacep.com.br/ws/")!) {
        self.transport = transport
        self.base = base
    }

    /// Endereço do CEP, ou `nil` (CEP incompleto, inexistente ou falha de rede — falha silenciosa, como no web).
    public func lookup(_ cep: String) async -> ContactCEPResult? {
        let digits = cep.filter(\.isNumber)
        guard digits.count == 8 else { return nil }
        var request = URLRequest(url: base.appendingPathComponent(digits).appendingPathComponent("json"))
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await transport.send(request), (200..<300).contains(response.statusCode),
              let body = try? JSONDecoder().decode(ViaCEPBody.self, from: data), body.erro == nil else { return nil }
        return ContactCEPResult(street: body.logradouro ?? "", district: body.bairro ?? "", city: body.localidade ?? "", state: body.uf ?? "")
    }

    struct ViaCEPBody: Decodable {
        let logradouro: String?
        let bairro: String?
        let localidade: String?
        let uf: String?
        let erro: JSONValue?
    }
}
