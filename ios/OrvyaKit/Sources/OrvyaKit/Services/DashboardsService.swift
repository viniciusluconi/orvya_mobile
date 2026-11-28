import Foundation

/// Business Intelligence: visão geral, gestão estratégica, estatísticas pessoais e análise de atividades.
public struct DashboardsService: Sendable {
    public let client: APIClient

    public init(client: APIClient) { self.client = client }

    /// `period` em dias (30, 60 ou 90) para a movimentação; `clientId` filtra os processos do cliente.
    public func overview(periodDays: Int = 30, clientId: String? = nil) async throws -> DashboardOverview {
        var q = Query()
        q.add("clientId", clientId)
        q.add("period", periodDays)
        return try await client.send(.get("/dashboards/overview", query: q.items))
    }

    public func strategic(period: DashboardPeriod = .month, responsibleIds: [String] = []) async throws -> DashboardStrategic {
        var q = Query()
        q.add("period", period.rawValue)
        q.add("responsibleIds", responsibleIds.isEmpty ? nil : responsibleIds.joined(separator: ","))
        return try await client.send(.get("/dashboards/strategic", query: q.items))
    }

    public func personal() async throws -> DashboardPersonal {
        try await client.send(.get("/dashboards/personal"))
    }

    public func activities(period: DashboardPeriod = .week, responsibleIds: [String] = []) async throws -> DashboardActivities {
        var q = Query()
        q.add("period", period.rawValue)
        q.add("responsibleIds", responsibleIds.isEmpty ? nil : responsibleIds.joined(separator: ","))
        return try await client.send(.get("/dashboards/activities", query: q.items))
    }
}
