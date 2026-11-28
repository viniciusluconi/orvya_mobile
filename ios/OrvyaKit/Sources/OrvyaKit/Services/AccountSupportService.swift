import Foundation

/// Chat de suporte no app (`/support/chat/*`, sem escritório e também com o escritório em modo leitura).
public struct SupportChatService: Sendable {
    public let client: APIClient

    public init(client: APIClient) { self.client = client }

    public func status() async throws -> SupportChatStatus {
        try await client.send(.get("/support/chat/status"))
    }

    /// Começa ou reabre o atendimento. Erros de campo: `phone` e `message`; `503 CHAT_DISABLED`.
    public func start(phone: String, message: String, page: String = "ios-app") async throws -> SupportChatThread {
        struct Body: Encodable { let phone: String; let message: String; let page: String }
        return try await client.send(.post("/support/chat", Body(phone: phone, message: message, page: String(page.prefix(300)))))
    }

    /// Mensagens depois de `after` (`seq`). `404 CHAT_NOT_FOUND`: sem atendimento, volta para a conversa guiada.
    public func messages(after: Int) async throws -> SupportChatThread {
        var q = Query()
        q.add("after", after)
        return try await client.send(.get("/support/chat/messages", query: q.items))
    }

    public func send(text: String) async throws -> SupportChatMessage {
        struct Body: Encodable { let text: String }
        let r: SupportChatSent = try await client.send(.post("/support/chat/messages", Body(text: text)))
        return r.message
    }
}

/// Pesquisa global (`GET /search`).
public struct GlobalSearchService: Sendable {
    public let client: APIClient

    public init(client: APIClient) { self.client = client }

    public func search(_ q: String, type: GlobalSearchType = .all, limit: Int = 20) async throws -> [GlobalSearchResult] {
        var query = Query()
        query.add("q", q.trimmingCharacters(in: .whitespacesAndNewlines))
        query.add("type", type.rawValue)
        query.add("limit", min(20, max(1, limit)))
        return try await client.send(.get("/search", query: query.items))
    }
}
