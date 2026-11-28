import Foundation

/// Notificações e sugestões de audiência (`backend/app/Modules/Alerts`). Funcionam também no modo somente leitura.
public struct AlertsService: Sendable {
    public let client: APIClient

    public init(client: APIClient) { self.client = client }

    public func list(_ query: AlertListQuery) async throws -> Page<AlertItem> {
        try await client.send(.get("/alerts", query: query.queryItems))
    }

    public func counts() async throws -> AlertCounts {
        try await client.send(.get("/alerts/counts"))
    }

    private struct ReadBody: Encodable { let createdAt: String? }

    /// Marca como lida (o `createdAt` acelera a busca no servidor particionado).
    public func markRead(id: String, createdAt: Date? = nil) async throws -> AlertItem {
        try await client.send(.post("/alerts/\(id)/read", ReadBody(createdAt: createdAt.map(OrvyaJSON.formatInstant))))
    }

    public func markUnread(id: String) async throws -> AlertItem {
        try await client.send(.post("/alerts/\(id)/unread"))
    }

    private struct BulkBody: Encodable { let category: String?; let important: Bool? }

    /// Todas da aba aberta: categoria, só as importantes ou todas.
    @discardableResult
    public func markAllRead(category: AlertCategory? = nil, importantOnly: Bool = false) async throws -> AlertBulkResult {
        try await client.send(.post("/alerts/read-all", BulkBody(category: category?.rawValue, important: importantOnly ? true : nil)))
    }

    @discardableResult
    public func markAllUnread(category: AlertCategory? = nil, importantOnly: Bool = false) async throws -> AlertBulkResult {
        try await client.send(.post("/alerts/unread-all", BulkBody(category: category?.rawValue, important: importantOnly ? true : nil)))
    }

    public func setImportant(id: String, _ important: Bool) async throws -> AlertItem {
        struct Body: Encodable { let important: Bool }
        return try await client.send(.patch("/alerts/\(id)/important", Body(important: important)))
    }

    // MARK: - Sugestões de audiência

    /// A sugestão tratada (audiência criada, remarcada ou cancelada) deixa de aparecer no aviso.
    public func markSuggestionHandled(alertId: String, movementId: String) async throws {
        try await client.execute(.post("/alerts/\(alertId)/hearing-suggestions/\(movementId)/handled"))
    }

    private struct VoteBody: Encodable { let vote: String }

    /// Voto "correta" (UP) ou "incorreta" (DOWN); o negativo oculta a sugestão.
    @discardableResult
    public func voteSuggestion(alertId: String, movementId: String, up: Bool) async throws -> HearingFeedbackResult {
        try await client.send(.post("/alerts/\(alertId)/hearing-suggestions/\(movementId)/feedback", VoteBody(vote: up ? "UP" : "DOWN")))
    }

    public func removeSuggestionVote(alertId: String, movementId: String) async throws {
        try await client.execute(.delete("/alerts/\(alertId)/hearing-suggestions/\(movementId)/feedback"))
    }

    /// Sugestões da lista de andamentos do processo (sem depender do aviso).
    public func matterSuggestions(matterId: String) async throws -> [HearingSuggestion] {
        let r: AlertsMatterHearingSuggestions = try await client.send(.get("/matters/\(matterId)/hearing-suggestions"))
        return r.items
    }

    @discardableResult
    public func voteMatterSuggestion(matterId: String, movementId: String, up: Bool) async throws -> HearingFeedbackResult {
        try await client.send(.post("/matters/\(matterId)/hearing-suggestions/\(movementId)/feedback", VoteBody(vote: up ? "UP" : "DOWN")))
    }

    public func removeMatterSuggestionVote(matterId: String, movementId: String) async throws {
        try await client.execute(.delete("/matters/\(matterId)/hearing-suggestions/\(movementId)/feedback"))
    }
}
