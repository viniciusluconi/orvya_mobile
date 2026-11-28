import Foundation

/// Plano de uso (`/subscription`, `plan.manage`). Só consulta, cancelamento e o desfazer de uma mudança agendada:
/// contratação, troca de plano, reativação e pagamento (PIX, boleto, cartão) não entram no iOS (App Review 3.1.1).
public struct PlanService: Sendable {
    public let client: APIClient

    public init(client: APIClient) { self.client = client }

    public func overview() async throws -> SubscriptionOverview {
        try await client.send(.get("/subscription"))
    }

    /// Até 200 faturas, da mais nova para a mais antiga (sem paginação).
    public func invoices() async throws -> [SubscriptionInvoice] {
        try await client.send(.get("/subscription/invoices"))
    }

    /// A API não tem leitura individual: a fatura sai da lista.
    public func invoice(id: String) async throws -> SubscriptionInvoice {
        guard let invoice = try await invoices().first(where: { $0.id == id }) else {
            throw APIError.server(status: 404, code: "NOT_FOUND", message: "Fatura não encontrada.", fieldErrors: [], requestId: nil)
        }
        return invoice
    }

    /// O cancelamento vale no fim do período pago.
    public func cancel(reason: String, detail: String?) async throws -> SubscriptionCancelResult {
        struct Body: Encodable { let reason: String; let detail: String? }
        return try await client.send(.post("/subscription/cancel", Body(reason: reason, detail: detail?.nilIfBlank)))
    }

    /// Desfaz a troca de plano ou de ciclo agendada para a renovação.
    public func cancelScheduledChange() async throws {
        try await client.execute(.delete("/subscription/scheduled-change"))
    }
}
