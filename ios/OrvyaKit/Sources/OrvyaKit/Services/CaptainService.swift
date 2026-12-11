import Foundation

/// Captain no app do escritório (`/captain/...`): situação, triagem guardada das publicações (sem gastar resposta),
/// tarefas de resposta única, conversas e o chat com a resposta em tempo real (SSE).
public struct CaptainService: Sendable {
    public let client: APIClient

    public init(client: APIClient) { self.client = client }

    // MARK: - Situação e consumo

    /// `GET /captain/status`.
    public func status() async throws -> CaptainStatus {
        try await client.send(.get("/captain/status"))
    }

    /// `GET /captain/account` (administradores): franquia e consumo do mês.
    public func account() async throws -> CaptainAccountView {
        try await client.send(.get("/captain/account"))
    }

    /// `GET /captain/usage` (administradores): respostas do mês por funcionalidade.
    public func usage(month: String? = nil) async throws -> CaptainUsage {
        var q = Query()
        q.add("month", month)
        return try await client.send(.get("/captain/usage", query: q.items))
    }

    // MARK: - Triagem e tarefas

    /// `GET /captain/publications/triage?ids=`: a triagem guardada das publicações da lista (as sem triagem ficam de fora).
    public func triageList(ids: [String]) async throws -> [String: CaptainTriageSummary] {
        var seen = Set<String>()
        let unique = Array(ids.filter { seen.insert($0).inserted }.prefix(200))
        guard !unique.isEmpty else { return [:] }
        let r: CaptainTriageListResponse = try await client.send(.get("/captain/publications/triage", query: [URLQueryItem(name: "ids", value: unique.joined(separator: ","))]))
        return r.items
    }

    /// `GET /captain/publications/{id}/triage`: a triagem guardada (`nil` enquanto não houver). Não gasta resposta.
    public func triage(publicationId: String) async throws -> CaptainPublicationTriage? {
        let r: CaptainTriageResponse = try await client.send(.get("/captain/publications/\(publicationId)/triage"))
        return r.triage
    }

    /// `POST /captain/tasks/publications/{id}`: "Resumir e sugerir prazo" (gasta uma resposta do Captain).
    public func analyzePublication(id: String) async throws -> CaptainPublicationTriage {
        try await client.send(.post("/captain/tasks/publications/\(id)"))
    }

    /// `POST /captain/tasks/matters/{id}`: "Resumir processo" (gasta uma resposta do Captain).
    public func summarizeMatter(id: String) async throws -> CaptainMatterSummary {
        try await client.send(.post("/captain/tasks/matters/\(id)"))
    }

    // MARK: - Chat

    /// `GET /captain/chat/config`: habilidades do `/` e tipos de @ liberados para a pessoa.
    public func chatConfig() async throws -> CaptainChatConfig {
        try await client.send(.get("/captain/chat/config"))
    }

    /// `GET /captain/chat/mentions`: itens para citar com @.
    public func mentions(query: String?, type: String? = nil) async throws -> [CaptainMention] {
        var q = Query()
        q.add("q", query?.trimmingCharacters(in: .whitespacesAndNewlines))
        q.add("type", type)
        return try await client.send(.get("/captain/chat/mentions", query: q.items))
    }

    /// `GET /captain/chats`: conversas da pessoa (fixadas primeiro); `query` busca no título e nas mensagens.
    public func chats(query: String? = nil) async throws -> [CaptainChat] {
        var q = Query()
        q.add("q", query?.trimmingCharacters(in: .whitespacesAndNewlines))
        return try await client.send(.get("/captain/chats", query: q.items))
    }

    /// `GET /captain/chats/{id}`.
    public func chat(id: String) async throws -> CaptainChatDetail {
        try await client.send(.get("/captain/chats/\(id)"))
    }

    /// `PATCH /captain/chats/{id}`: renomear ou fixar.
    public func updateChat(id: String, title: String? = nil, pinned: Bool? = nil) async throws -> CaptainChat {
        struct Body: Encodable { let title: String?; let pinned: Bool? }
        return try await client.send(.patch("/captain/chats/\(id)", Body(title: title, pinned: pinned)))
    }

    /// `DELETE /captain/chats/{id}`.
    public func removeChat(id: String) async throws {
        try await client.execute(.delete("/captain/chats/\(id)"))
    }

    /// `POST /captain/chat/messages`: mensagem nova (ou "Gerar de novo"), com a resposta em eventos. Cancelar quem lê
    /// encerra a conexão; o servidor guarda a resposta até ali como interrompida.
    public func send(_ input: CaptainChatInput) -> AsyncThrowingStream<CaptainStreamEvent, Error> {
        Self.events(client.lines(.post("/captain/chat/messages", input)))
    }

    /// `POST /captain/chat/messages/{id}/decide`: resposta aos cartões de confirmação; a mesma resposta continua em eventos.
    public func decide(messageId: String, decisions: [CaptainDecision]) -> AsyncThrowingStream<CaptainStreamEvent, Error> {
        struct Body: Encodable { let decisions: [CaptainDecision] }
        return Self.events(client.lines(.post("/captain/chat/messages/\(messageId)/decide", Body(decisions: decisions))))
    }

    /// Converte as linhas da resposta em eventos do Captain (os desconhecidos são ignorados).
    static func events(_ lines: AsyncThrowingStream<String, Error>) -> AsyncThrowingStream<CaptainStreamEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                var parser = SSEParser()
                do {
                    for try await line in lines {
                        if let sse = parser.feed(line), let event = try CaptainStreamEvent(sse) {
                            continuation.yield(event)
                        }
                    }
                    if let sse = parser.finish(), let event = try CaptainStreamEvent(sse) {
                        continuation.yield(event)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
