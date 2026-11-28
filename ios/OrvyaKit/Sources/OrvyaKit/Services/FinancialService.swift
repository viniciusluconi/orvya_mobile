import Foundation

/// Financeiro do escritório: contas, categorias, centros de custo, lançamentos (anexos, baixa, recorrência),
/// transferências, fluxo de caixa, faturas e faturamento (backend/app/Modules/Financial e Office › billing-settings).
/// Todas as rotas exigem `financial.access`; fluxo de caixa, faturas e escrita das configurações exigem o plano `financial`.
public struct FinancialService: Sendable {
    public let client: APIClient

    public init(client: APIClient) { self.client = client }

    // MARK: - Contas

    public func accounts() async throws -> [FinAccount] {
        try await client.send(.get("/financial/accounts"))
    }

    public func account(_ id: String) async throws -> FinAccount {
        try await client.send(.get("/financial/accounts/\(id)"))
    }

    public func createAccount(_ input: FinAccountInput) async throws -> FinAccount {
        try await client.send(.post("/financial/accounts", input))
    }

    public func updateAccount(_ id: String, _ input: FinAccountInput) async throws -> FinAccount {
        try await client.send(.put("/financial/accounts/\(id)", input))
    }

    public func deleteAccount(_ id: String) async throws {
        try await client.execute(.delete("/financial/accounts/\(id)"))
    }

    // MARK: - Categorias e centros de custo

    public func categories() async throws -> FinCategoryList {
        try await client.send(.get("/financial/categories"))
    }

    public func createCategory(_ input: FinCategoryInput) async throws -> FinCategory {
        try await client.send(.post("/financial/categories", input))
    }

    public func updateCategory(_ id: String, _ input: FinCategoryInput) async throws -> FinCategory {
        try await client.send(.put("/financial/categories/\(id)", input))
    }

    public func deleteCategory(_ id: String) async throws {
        try await client.execute(.delete("/financial/categories/\(id)"))
    }

    public func costCenters() async throws -> [FinCostCenter] {
        try await client.send(.get("/financial/cost-centers"))
    }

    public func createCostCenter(_ input: FinCostCenterInput) async throws -> FinCostCenter {
        try await client.send(.post("/financial/cost-centers", input))
    }

    public func updateCostCenter(_ id: String, _ input: FinCostCenterInput) async throws -> FinCostCenter {
        try await client.send(.put("/financial/cost-centers/\(id)", input))
    }

    public func deleteCostCenter(_ id: String) async throws {
        try await client.execute(.delete("/financial/cost-centers/\(id)"))
    }

    // MARK: - Lançamentos

    /// Lista por cursor, ordenada por vencimento; traz os totais do período (sem transferências, salvo filtro por conta).
    public func entries(_ filters: FinEntryFilters = FinEntryFilters(), cursor: String? = nil, limit: Int = 50) async throws -> FinEntriesPage {
        var q = filters.query
        q.add("cursor", cursor)
        q.add("limit", limit)
        return try await client.send(.get("/financial/entries", query: q.items))
    }

    /// Todos os lançamentos do filtro (seleção "todos do filtro"), página a página com `limit=100`.
    public func allEntries(_ filters: FinEntryFilters, max: Int = 2000) async throws -> [FinEntry] {
        var out: [FinEntry] = []
        var cursor: String?
        repeat {
            let page = try await entries(filters, cursor: cursor, limit: 100)
            out += page.items
            cursor = page.nextCursor
        } while cursor != nil && out.count < max
        return out
    }

    public func entriesSummary(_ filters: FinEntryFilters = FinEntryFilters()) async throws -> FinEntrySummary {
        try await client.send(.get("/financial/entries/summary", query: filters.query.items))
    }

    public func entry(_ id: String) async throws -> FinEntry {
        try await client.send(.get("/financial/entries/\(id)"))
    }

    public func createEntry(_ input: FinEntryInput) async throws -> FinEntry {
        try await client.send(.post("/financial/entries", input))
    }

    /// Edição (`scope`: `this` | `following` nas séries mensais).
    public func updateEntry(_ id: String, _ input: FinEntryInput) async throws -> FinEntry {
        var body = input
        body.direction = nil
        body.recurringMonthly = nil
        return try await client.send(.put("/financial/entries/\(id)", body))
    }

    /// Exclui o lançamento (transferência apaga os dois lados); `following` encerra a série mensal.
    public func deleteEntry(_ id: String, scope: String = "this") async throws {
        try await client.execute(Endpoint(.delete, "/financial/entries/\(id)", query: [URLQueryItem(name: "scope", value: scope)]))
    }

    /// Baixa: data e, opcionalmente, outra conta.
    public func settleEntry(_ id: String, date: LocalDate, accountId: String? = nil) async throws -> FinEntry {
        struct Body: Encodable { let date: String; let accountId: String? }
        return try await client.send(.post("/financial/entries/\(id)/settle", Body(date: date.iso, accountId: accountId)))
    }

    public func unsettleEntry(_ id: String) async throws -> FinEntry {
        try await client.send(.post("/financial/entries/\(id)/unsettle"))
    }

    /// Anexos do lançamento (até 20 arquivos, 25 MB cada); devolve o lançamento com `attachments`.
    public func addEntryAttachments(_ id: String, files: [FinUpload]) async throws -> FinEntry {
        var form = MultipartForm()
        for f in files { form.addFile("files", data: f.data, fileName: f.name, mimeType: f.mimeType) }
        return try await client.send(Endpoint(.post, "/financial/entries/\(id)/attachments", body: .multipart(form)))
    }

    public func downloadEntryAttachment(_ id: String, index: Int, name: String) async throws -> DownloadedFile {
        try await client.download(.get("/financial/entries/\(id)/attachments/\(index)"), fallbackName: name)
    }

    /// Remove pelo `id` (hash) do anexo; 409 `ATTACHMENTS_CHANGED` se a lista mudou.
    public func deleteEntryAttachment(_ id: String, attachmentId: String) async throws -> FinEntry {
        try await client.send(.delete("/financial/entries/\(id)/attachments/\(attachmentId)"))
    }

    // MARK: - Transferências

    public func createTransfer(_ input: FinTransferInput) async throws -> FinTransfer {
        try await client.send(.post("/financial/transfers", input))
    }

    public func transfer(_ id: String) async throws -> FinTransfer {
        try await client.send(.get("/financial/transfers/\(id)"))
    }

    public func deleteTransfer(_ id: String) async throws {
        try await client.execute(.delete("/financial/transfers/\(id)"))
    }

    // MARK: - Fluxo de caixa

    private func cashFlowQuery(year: Int?, accountIds: [String], costCenterIds: [String]) -> Query {
        var q = Query()
        q.add("year", year)
        if !accountIds.isEmpty { q.add("accountIds", accountIds.joined(separator: ",")) }
        if !costCenterIds.isEmpty { q.add("costCenterIds", costCenterIds.joined(separator: ",")) }
        return q
    }

    public func cashFlow(year: Int? = nil, accountIds: [String] = [], costCenterIds: [String] = []) async throws -> FinCashFlow {
        try await client.send(.get("/financial/cash-flow", query: cashFlowQuery(year: year, accountIds: accountIds, costCenterIds: costCenterIds).items))
    }

    /// Planilha XLSX do fluxo de caixa.
    public func exportCashFlow(year: Int? = nil, accountIds: [String] = [], costCenterIds: [String] = []) async throws -> DownloadedFile {
        try await client.download(.get("/financial/cash-flow/export", query: cashFlowQuery(year: year, accountIds: accountIds, costCenterIds: costCenterIds).items),
                                  fallbackName: "fluxo-de-caixa-\(year.map(String.init) ?? "").xlsx")
    }

    // MARK: - Faturas

    public func toBill(q: String? = nil) async throws -> FinToBillList {
        var query = Query()
        query.add("q", q?.nilIfBlank)
        return try await client.send(.get("/financial/to-bill", query: query.items))
    }

    public func toBillClient(_ clientId: String) async throws -> FinToBillClient {
        try await client.send(.get("/financial/to-bill/\(clientId)"))
    }

    private struct BillItems: Encodable {
        let clientId: String
        let honoraryIds: [String]
        let expenseIds: [String]
        var dueDate: String?
        var notes: String?
    }

    public func previewBill(clientId: String, honoraryIds: [String], expenseIds: [String]) async throws -> FinBillPreview {
        try await client.send(.post("/financial/bills/preview", BillItems(clientId: clientId, honoraryIds: honoraryIds, expenseIds: expenseIds)))
    }

    public func createBill(clientId: String, honoraryIds: [String], expenseIds: [String], dueDate: LocalDate, notes: String?) async throws -> FinBill {
        try await client.send(.post("/financial/bills", BillItems(clientId: clientId, honoraryIds: honoraryIds, expenseIds: expenseIds, dueDate: dueDate.iso, notes: notes?.nilIfBlank)))
    }

    /// Faturas do mês de emissão ("AAAA-MM"); sem paginação.
    public func bills(month: String? = nil, status: [String] = [], clientId: String? = nil, q: String? = nil) async throws -> FinBillList {
        var query = Query()
        query.add("month", month)
        if !status.isEmpty { query.add("status", status.joined(separator: ",")) }
        query.add("clientId", clientId)
        query.add("q", q?.nilIfBlank)
        return try await client.send(.get("/financial/bills", query: query.items))
    }

    public func bill(_ id: String) async throws -> FinBill {
        try await client.send(.get("/financial/bills/\(id)"))
    }

    public func markBillPaid(_ id: String, date: LocalDate, accountId: String? = nil) async throws -> FinBill {
        struct Body: Encodable { let date: String; let accountId: String? }
        return try await client.send(.post("/financial/bills/\(id)/mark-paid", Body(date: date.iso, accountId: accountId)))
    }

    public func reopenBill(_ id: String) async throws -> FinBill {
        try await client.send(.post("/financial/bills/\(id)/reopen"))
    }

    public func cancelBill(_ id: String) async throws -> FinBill {
        try await client.send(.post("/financial/bills/\(id)/cancel"))
    }

    /// PDF da fatura (`grouped` ou `separated`).
    public func billPDF(_ id: String, layout: String = "grouped", number: Int? = nil) async throws -> DownloadedFile {
        try await client.download(.get("/financial/bills/\(id)/pdf", query: [URLQueryItem(name: "layout", value: layout)]),
                                  fallbackName: "fatura-\(number.map(String.init) ?? id).pdf")
    }

    // MARK: - Faturamento (administrador)

    public func billingSettings() async throws -> FinBillingSettings {
        try await client.send(.get("/office/billing-settings"))
    }

    /// Só número, retenções e Simples Nacional (como o formulário do web); tipo de serviço e observações ficam como estão.
    public func updateBillingSettings(nextInvoiceNumber: Int, taxes: [FinBillingTaxRule], simplesNacional: Bool) async throws -> FinBillingSettings {
        struct Body: Encodable { let nextInvoiceNumber: Int; let taxes: [FinBillingTaxRule]; let simplesNacional: Bool }
        return try await client.send(.put("/office/billing-settings", Body(nextInvoiceNumber: nextInvoiceNumber, taxes: taxes, simplesNacional: simplesNacional)))
    }

    // MARK: - Boleto/Pix de lançamento e fatura (provedor credenciado na conta)

    private struct ChargeBody: Encodable {
        let billingType: String
        let dueDate: String?
        let notifyClient: Bool?
    }

    /// Emite a cobrança do lançamento de entrada (`billingType`: `BOLETO`, `PIX` ou `UNDEFINED`).
    public func chargeEntry(_ id: String, billingType: String = "UNDEFINED", dueDate: LocalDate? = nil, notifyClient: Bool? = nil) async throws -> FinChargeResult {
        try await client.send(.post("/financial/entries/\(id)/charge", ChargeBody(billingType: billingType, dueDate: dueDate?.iso, notifyClient: notifyClient)))
    }

    public func entryCharge(_ id: String) async throws -> FinChargeResult {
        try await client.send(.get("/financial/entries/\(id)/charge"))
    }

    public func cancelEntryCharge(_ id: String) async throws {
        try await client.execute(.delete("/financial/entries/\(id)/charge"))
    }

    /// Só no ambiente simulado/sandbox (409 `NOT_SANDBOX` em produção).
    public func simulateEntryPayment(_ id: String, event: String = "PAYMENT_RECEIVED") async throws {
        struct Body: Encodable { let event: String }
        try await client.execute(.post("/financial/entries/\(id)/charge/simulate-payment", Body(event: event)))
    }

    public func chargeBill(_ id: String, billingType: String = "UNDEFINED", dueDate: LocalDate? = nil, notifyClient: Bool? = nil) async throws -> FinChargeResult {
        try await client.send(.post("/financial/bills/\(id)/charge", ChargeBody(billingType: billingType, dueDate: dueDate?.iso, notifyClient: notifyClient)))
    }

    public func billCharge(_ id: String) async throws -> FinChargeResult {
        try await client.send(.get("/financial/bills/\(id)/charge"))
    }

    public func cancelBillCharge(_ id: String) async throws {
        try await client.execute(.delete("/financial/bills/\(id)/charge"))
    }

    public func simulateBillPayment(_ id: String, event: String = "PAYMENT_RECEIVED") async throws {
        struct Body: Encodable { let event: String }
        try await client.execute(.post("/financial/bills/\(id)/charge/simulate-payment", Body(event: event)))
    }
}
