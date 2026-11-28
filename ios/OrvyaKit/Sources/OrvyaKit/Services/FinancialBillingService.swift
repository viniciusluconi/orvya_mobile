import Foundation

/// Honorários e despesas/adiantamentos (backend/app/Modules/Billing): `honoraries.access` e plano `billing`.
/// Quem não tem `canAccessFinancial` vê só os itens dos processos/atendimentos visíveis.
public struct FinancialBillingService: Sendable {
    public let client: APIClient

    public init(client: APIClient) { self.client = client }

    // MARK: - Honorários

    public func honoraries(_ filters: FinBillingFilters = FinBillingFilters(), cursor: String? = nil, limit: Int = 50) async throws -> Page<FinHonorary> {
        var q = filters.query
        q.add("cursor", cursor)
        q.add("limit", limit)
        return try await client.send(.get("/honoraries", query: q.items))
    }

    public func honorary(_ id: String) async throws -> FinHonorary {
        try await client.send(.get("/honoraries/\(id)"))
    }

    /// Cria as linhas (fixo: até 60, "Repetir mensalmente" gera 12) ou o honorário de êxito; devolve a lista criada.
    public func createHonoraries(_ input: FinHonoraryCreateInput) async throws -> [FinHonorary] {
        try await client.send(.post("/honoraries", input))
    }

    public func updateHonorary(_ id: String, _ input: FinHonoraryUpdateInput) async throws -> FinHonorary {
        try await client.send(.put("/honoraries/\(id)", input))
    }

    /// 409 `HONORARY_BILLED` quando já faturado.
    public func deleteHonorary(_ id: String) async throws {
        try await client.execute(.delete("/honoraries/\(id)"))
    }

    // MARK: - Despesas e adiantamentos

    public func expenses(_ filters: FinBillingFilters = FinBillingFilters(), cursor: String? = nil, limit: Int = 50) async throws -> Page<FinExpense> {
        var q = filters.query
        q.add("cursor", cursor)
        q.add("limit", limit)
        return try await client.send(.get("/expenses", query: q.items))
    }

    public func expense(_ id: String) async throws -> FinExpense {
        try await client.send(.get("/expenses/\(id)"))
    }

    /// Cria as linhas; com arquivos, envia multipart (`data` com o JSON e `files.<linha>` com os anexos de cada linha).
    public func createExpenses(_ input: FinExpenseCreateInput, filesByRow: [Int: [FinUpload]] = [:]) async throws -> [FinExpense] {
        let hasFiles = filesByRow.values.contains { !$0.isEmpty }
        guard hasFiles else { return try await client.send(.post("/expenses", input)) }
        var form = MultipartForm()
        let json = (try? OrvyaJSON.encoder().encode(input)) ?? Data("{}".utf8)
        form.add("data", String(decoding: json, as: UTF8.self))
        for row in filesByRow.keys.sorted() {
            for f in filesByRow[row] ?? [] { form.addFile("files.\(row)", data: f.data, fileName: f.name, mimeType: f.mimeType) }
        }
        return try await client.send(Endpoint(.post, "/expenses", body: .multipart(form)))
    }

    public func updateExpense(_ id: String, _ input: FinExpenseUpdateInput) async throws -> FinExpense {
        try await client.send(.put("/expenses/\(id)", input))
    }

    /// 409 `EXPENSE_BILLED` quando já faturada.
    public func deleteExpense(_ id: String) async throws {
        try await client.execute(.delete("/expenses/\(id)"))
    }

    public func addExpenseAttachments(_ id: String, files: [FinUpload]) async throws -> FinExpense {
        var form = MultipartForm()
        for f in files { form.addFile("files", data: f.data, fileName: f.name, mimeType: f.mimeType) }
        return try await client.send(Endpoint(.post, "/expenses/\(id)/attachments", body: .multipart(form)))
    }

    public func downloadExpenseAttachment(_ id: String, index: Int, name: String) async throws -> DownloadedFile {
        try await client.download(.get("/expenses/\(id)/attachments/\(index)"), fallbackName: name)
    }

    /// Remove pela posição, conferindo o `id` (hash) visto pela pessoa (409 `ATTACHMENTS_CHANGED` se a lista mudou).
    public func deleteExpenseAttachment(_ id: String, index: Int, attachmentId: String?) async throws -> FinExpense {
        var q = Query()
        q.add("id", attachmentId)
        return try await client.send(Endpoint(.delete, "/expenses/\(id)/attachments/\(index)", query: q.items))
    }

    // MARK: - Resumo

    public func summary(clientId: String? = nil, matterId: String? = nil, consultationId: String? = nil) async throws -> FinBillingSummary {
        var q = Query()
        q.add("clientId", clientId)
        q.add("matterId", matterId)
        q.add("consultationId", consultationId)
        return try await client.send(.get("/billing/summary", query: q.items))
    }
}
