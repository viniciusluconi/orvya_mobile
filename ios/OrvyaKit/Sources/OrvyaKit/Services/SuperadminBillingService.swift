import Foundation

/// Super Admin › Cobranças: faturas e inadimplência (`backend/app/Modules/Subscription/routes.php`, área BILLING).
public struct SuperadminBillingService: Sendable {
    public let client: APIClient

    public init(client: APIClient) { self.client = client }

    private func invoicePath(_ id: String, _ suffix: String = "") -> String { "/superadmin/invoices/\(PlatformPath.segment(id))\(suffix)" }

    public func summary() async throws -> SABillingSummary {
        try await client.send(.get("/superadmin/billing/summary"))
    }

    public func invoices(_ query: SAInvoiceQuery, page: Int = 1, pageSize: Int = 30) async throws -> SAInvoicePage {
        try await client.send(.get("/superadmin/invoices", query: query.items(page: page, pageSize: pageSize)))
    }

    public func invoicesCSV(_ query: SAInvoiceQuery) async throws -> DownloadedFile {
        try await client.download(.get("/superadmin/invoices/export.csv", query: query.items()), fallbackName: "orvya-faturas.csv")
    }

    public func invoice(id: String) async throws -> SAInvoiceDetail {
        try await client.send(.get(invoicePath(id)))
    }

    public func pix(invoiceId: String) async throws -> SAPix {
        try await client.send(.get(invoicePath(invoiceId, "/pix")))
    }

    public func resendPreview(invoiceId: String) async throws -> SAResendPreview {
        try await client.send(.get(invoicePath(invoiceId, "/resend-preview")))
    }

    /// Reenvia o link por e-mail; `to` vazio usa os destinatários padrão.
    public func resend(invoiceId: String, to: [String]) async throws {
        struct Body: Encodable { let to: [String]? }
        try await client.execute(.post(invoicePath(invoiceId, "/resend"), Body(to: to.isEmpty ? nil : to)))
    }

    public func cancel(invoiceId: String, reason: String) async throws -> SAInvoice {
        struct Body: Encodable { let reason: String }
        return try await client.send(.post(invoicePath(invoiceId, "/cancel"), Body(reason: reason)))
    }

    /// `value`: string decimal ("219.00"); `paymentDate`: hoje ou antes.
    public func receiveInCash(invoiceId: String, paymentDate: LocalDate, value: String, notifyCustomer: Bool) async throws -> SAInvoice {
        struct Body: Encodable { let paymentDate: LocalDate; let value: String; let notifyCustomer: Bool }
        return try await client.send(.post(invoicePath(invoiceId, "/receive-in-cash"), Body(paymentDate: paymentDate, value: value, notifyCustomer: notifyCustomer)))
    }

    public func undoReceiveInCash(invoiceId: String) async throws -> SAInvoice {
        try await client.send(.post(invoicePath(invoiceId, "/undo-receive-in-cash")))
    }

    /// Estorno (PIX ou cartão); `value` nulo estorna o restante.
    public func refund(invoiceId: String, value: String?, reason: String) async throws -> SAInvoice {
        struct Body: Encodable { let value: String?; let reason: String }
        return try await client.send(.post(invoicePath(invoiceId, "/refund"), Body(value: value, reason: reason)))
    }

    public func changeDueDate(invoiceId: String, dueDate: LocalDate) async throws -> SAInvoice {
        struct Body: Encodable { let dueDate: LocalDate }
        return try await client.send(.post(invoicePath(invoiceId, "/due-date"), Body(dueDate: dueDate)))
    }

    /// Verifica a emissão e atualiza a situação no provedor.
    public func sync(invoiceId: String) async throws -> SAInvoice {
        try await client.send(.post(invoicePath(invoiceId, "/sync")))
    }

    /// Modo de testes: PAYMENT_RECEIVED, PAYMENT_OVERDUE, PAYMENT_REFUNDED.
    public func simulate(invoiceId: String, event: String) async throws {
        struct Body: Encodable { let event: String }
        try await client.execute(.post(invoicePath(invoiceId, "/simulate"), Body(event: event)))
    }

    // MARK: - Inadimplência

    public func dunning(stage: Int? = nil, plan: String? = nil, overdueRange: String? = nil, page: Int = 1, pageSize: Int = 30) async throws -> SADunningPage {
        var q = Query()
        q.add("stage", stage)
        q.add("plan", plan)
        q.add("overdueRange", overdueRange)
        q.add("page", page)
        q.add("pageSize", pageSize)
        return try await client.send(.get("/superadmin/dunning", query: q.items))
    }

    /// Pausa a régua de cobrança do escritório por 1 a 60 dias.
    public func pauseDunning(tenantId: String, days: Int, reason: String) async throws -> SADunningPause {
        struct Body: Encodable { let days: Int; let reason: String }
        return try await client.send(.post("/superadmin/dunning/\(PlatformPath.segment(tenantId))/pause", Body(days: days, reason: reason)))
    }
}
