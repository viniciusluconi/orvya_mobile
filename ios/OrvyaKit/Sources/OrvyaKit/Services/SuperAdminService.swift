import Foundation

/// Consultas do Super Admin no iPhone (só leitura): Painel, Escritórios, Usuários e Atividades.
public struct SuperAdminService: Sendable {
    public let client: APIClient

    public init(client: APIClient) { self.client = client }

    public func dashboard() async throws -> SADashboard {
        try await client.send(.get("/superadmin/dashboard"))
    }

    public func offices(query: String? = nil, page: Int = 1) async throws -> NumberedPage<SAOffice> {
        var q = Query()
        q.add("q", query?.trimmingCharacters(in: .whitespacesAndNewlines))
        q.add("page", page)
        q.add("pageSize", 30)
        return try await client.send(.get("/superadmin/tenants", query: q.items))
    }

    public func users(query: String? = nil, page: Int = 1) async throws -> NumberedPage<SAUser> {
        var q = Query()
        q.add("q", query?.trimmingCharacters(in: .whitespacesAndNewlines))
        q.add("page", page)
        q.add("pageSize", 30)
        return try await client.send(.get("/superadmin/users", query: q.items))
    }

    /// Últimos 7 dias da auditoria (o padrão do servidor sem `from` e `to`).
    public func activity(page: Int = 1) async throws -> NumberedPage<SAAuditItem> {
        var q = Query()
        q.add("page", page)
        q.add("pageSize", 30)
        return try await client.send(.get("/superadmin/audit-logs", query: q.items))
    }
}
