import Foundation

/// Configurações › Integrações: conexão do ODSign e situação do credenciamento de cobranças por conta financeira.
public struct IntegrationsService: Sendable {
    public let client: APIClient

    public init(client: APIClient) { self.client = client }

    // MARK: ODSign

    /// Com `refresh`, o backend relê o plano no ODSign (no máximo a cada 5 min).
    public func odsignConnection(refresh: Bool = false) async throws -> IntegrationOdsignConnection {
        var q = Query()
        if refresh { q.add("atualizar", "1") }
        return try await client.send(.get("/odsign/connection", query: q.items))
    }

    public func setOdsignAutoArchive(_ on: Bool) async throws -> IntegrationOdsignConnection {
        struct Body: Encodable { let autoArchive: Bool }
        return try await client.send(.put("/odsign/connection", Body(autoArchive: on)))
    }

    /// "Atualizar dados": confere a conexão e relê o plano agora.
    public func testOdsign() async throws -> IntegrationOdsignConnection {
        try await client.send(.post("/odsign/connection/test"))
    }

    public func disconnectOdsign() async throws -> IntegrationOdsignConnection {
        try await client.send(.delete("/odsign/connection"))
    }

    public func syncOdsign() async throws -> IntegrationSyncResult {
        try await client.send(.post("/odsign/sync"))
    }

    public enum OdsignConnectMode: String, Sendable { case connect, signup, `switch` }

    /// Começa a conexão: a autorização abre no navegador e o app acompanha a tentativa no servidor.
    public func startOdsignOAuth(mode: OdsignConnectMode) async throws -> IntegrationOdsignStart {
        struct Body: Encodable { let mode: String }
        return try await client.send(.post("/odsign/oauth/start", Body(mode: mode.rawValue)))
    }

    public func odsignAttempt(id: String) async throws -> IntegrationOdsignAttempt {
        try await client.send(.get("/odsign/oauth/attempts/\(id)"))
    }

    public func confirmOdsignAttempt(id: String) async throws -> IntegrationOdsignAttempt {
        try await client.send(.post("/odsign/oauth/attempts/\(id)/confirm"))
    }

    public func cancelOdsignAttempt(id: String) async throws -> IntegrationOdsignAttempt {
        try await client.send(.post("/odsign/oauth/attempts/\(id)/cancel"))
    }

    // MARK: Cobranças (`financial.access`; verificar e descredenciar também exigem administrador)

    public func financialAccounts() async throws -> [IntegrationFinancialAccount] {
        try await client.send(.get("/financial/accounts"))
    }

    public func chargeProvider(accountId: String) async throws -> IntegrationChargeProvider {
        try await client.send(.get("/financial/accounts/\(accountId)/charge-provider"))
    }

    public func verifyChargeWebhook(accountId: String) async throws -> IntegrationWebhookStatus {
        try await client.send(.post("/financial/accounts/\(accountId)/charge-provider/webhook/verify"))
    }

    public func disconnectChargeProvider(accountId: String) async throws {
        try await client.execute(.delete("/financial/accounts/\(accountId)/charge-provider"))
    }
}
