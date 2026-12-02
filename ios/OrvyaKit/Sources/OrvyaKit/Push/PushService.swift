import Foundation

/// Aparelhos do push do APNs (`docs/modulos/notificacoes-push.md`, rotas `me/devices` do módulo Me).
public struct PushService: Sendable {
    public enum Environment: String, Sendable { case production, sandbox }

    public let client: APIClient

    public init(client: APIClient) { self.client = client }

    /// Token do APNs em hexadecimal minúsculo (o servidor guarda assim).
    public static func hexToken(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }

    /// Cria ou atualiza o aparelho na sessão atual (204). A sessão do portal e a impersonação recebem 404.
    public func register(token: String, environment: Environment, appVersion: String) async throws {
        struct Body: Encodable { let token: String; let environment: String; let platform: String; let appVersion: String }
        try await client.execute(.post("/me/devices", Body(token: token.lowercased(), environment: environment.rawValue, platform: "IOS", appVersion: appVersion)))
    }

    /// Remove o aparelho (204, mesmo que não exista). O logout também remove os aparelhos da sessão no servidor.
    public func unregister(token: String) async throws {
        try await client.execute(.delete("/me/devices/\(token.lowercased())"))
    }
}

/// Conteúdo do push enviado pelo `PushService` do backend.
public struct PushPayload: Sendable, Equatable {
    public let alertId: String?
    public let tenantId: String?
    public let link: String?
    public let movementMatterId: String?
    /// Push de mensagem do Atendimento do Super Admin (`SupportPush` do backend): a conversa que o toque abre.
    public let supportConversationId: String?

    public init(userInfo: [AnyHashable: Any]) {
        alertId = userInfo["alertId"] as? String
        tenantId = userInfo["tenantId"] as? String
        link = userInfo["link"] as? String
        movementMatterId = userInfo["movementMatterId"] as? String
        supportConversationId = userInfo["supportConversationId"] as? String
    }
}
