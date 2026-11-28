import Foundation

/// Super Admin: Painel, Contas e usuários, Atividades e busca (`backend/app/Modules/Superadmin/routes.php`).
/// Toda rota passa pelo papel, pela área e pela allowlist de IP do painel (`403 IP_NOT_ALLOWED`).
public struct SuperadminService: Sendable {
    public let client: APIClient

    public init(client: APIClient) { self.client = client }

    private func tenantPath(_ id: String, _ suffix: String = "") -> String { "/superadmin/tenants/\(PlatformPath.segment(id))\(suffix)" }
    private func userPath(_ id: String, _ suffix: String = "") -> String { "/superadmin/users/\(PlatformPath.segment(id))\(suffix)" }

    // MARK: - Painel

    public func dashboard() async throws -> SADashboard {
        try await client.send(.get("/superadmin/dashboard"))
    }

    /// Sistema (área Operação; em produção, só de IP da allowlist).
    public func system() async throws -> SASystemPanel {
        try await client.send(.get("/superadmin/system"))
    }

    public func search(_ term: String) async throws -> SASearchResult {
        try await client.send(.get("/superadmin/search", query: [URLQueryItem(name: "q", value: term)]))
    }

    public func tenantOptions(_ term: String) async throws -> [SAOption] {
        let r: SAOptions = try await client.send(.get("/superadmin/options/tenants", query: [URLQueryItem(name: "q", value: term)]))
        return r.data
    }

    public func userOptions(_ term: String) async throws -> [SAOption] {
        let r: SAOptions = try await client.send(.get("/superadmin/options/users", query: [URLQueryItem(name: "q", value: term)]))
        return r.data
    }

    // MARK: - Escritórios

    public func accountStats() async throws -> SAAccountStats {
        try await client.send(.get("/superadmin/accounts/stats"))
    }

    public func tenants(_ query: SATenantQuery, page: Int = 1, pageSize: Int = 30) async throws -> SAPage<SATenant> {
        try await client.send(.get("/superadmin/tenants", query: query.items(page: page, pageSize: pageSize)))
    }

    public func tenantsCSV(_ query: SATenantQuery) async throws -> DownloadedFile {
        try await client.download(.get("/superadmin/tenants/export.csv", query: query.items()), fallbackName: "orvya-escritorios.csv")
    }

    public func tenant(id: String) async throws -> SATenantDetail {
        try await client.send(.get(tenantPath(id)))
    }

    /// Suspende (`reason`: DELINQUENCY, ABUSE, CUSTOMER_REQUEST, OTHER).
    public func suspend(tenantId: String, reason: String, detail: String?, notify: Bool) async throws -> SATenantDetail {
        struct Body: Encodable { let reason: String; let detail: String?; let notify: Bool }
        return try await client.send(.post(tenantPath(tenantId, "/suspend"), Body(reason: reason, detail: detail?.nilIfBlank, notify: notify)))
    }

    /// Reativa (Cobrança): opcionalmente com dias de carência.
    public func reactivate(tenantId: String, graceDays: Int? = nil) async throws -> SATenantDetail {
        struct Body: Encodable { let graceDays: Int? }
        return try await client.send(.post(tenantPath(tenantId, "/reactivate"), Body(graceDays: graceDays)))
    }

    public func endTrial(tenantId: String, reason: String?) async throws -> SATenantDetail {
        struct Body: Encodable { let reason: String? }
        return try await client.send(.post(tenantPath(tenantId, "/trial-end"), Body(reason: reason?.nilIfBlank)))
    }

    /// Estende (em andamento) ou renova (encerrado) o teste grátis: 1 a 90 dias.
    public func extendTrial(tenantId: String, days: Int, reason: String?) async throws -> SATenantDetail {
        struct Body: Encodable { let days: Int; let reason: String? }
        return try await client.send(.post(tenantPath(tenantId, "/trial-extension"), Body(days: days, reason: reason?.nilIfBlank)))
    }

    public func transferOwnership(tenantId: String, newOwnerUserId: String) async throws -> SATenantDetail {
        struct Body: Encodable { let newOwnerUserId: String }
        return try await client.send(.post(tenantPath(tenantId, "/transfer-ownership"), Body(newOwnerUserId: newOwnerUserId)))
    }

    public func revokeTenantSessions(tenantId: String) async throws -> SARevokeResult {
        try await client.send(.post(tenantPath(tenantId, "/sessions/revoke")))
    }

    /// Lote: suspend, reactivate, trial-extension, revoke-sessions (até 100).
    public func tenantsBulk(action: String, ids: [String], reason: String? = nil, detail: String? = nil, notify: Bool? = nil, days: Int? = nil) async throws -> SABulkResult {
        struct Body: Encodable { let action: String; let ids: [String]; let reason: String?; let detail: String?; let notify: Bool?; let days: Int? }
        return try await client.send(.post("/superadmin/tenants/bulk", Body(action: action, ids: ids, reason: reason, detail: detail, notify: notify, days: days)))
    }

    public func members(tenantId: String, page: Int = 1, pageSize: Int = 100) async throws -> SAPage<SAMember> {
        var q = Query()
        q.add("page", page)
        q.add("pageSize", pageSize)
        return try await client.send(.get(tenantPath(tenantId, "/members"), query: q.items))
    }

    /// Ativa ou desativa o vínculo (o titular é protegido).
    public func setMemberStatus(tenantId: String, membershipId: String, status: String) async throws {
        struct Body: Encodable { let status: String }
        try await client.execute(.patch(tenantPath(tenantId, "/members/\(PlatformPath.segment(membershipId))"), Body(status: status)))
    }

    public func resendInvite(tenantId: String, membershipId: String) async throws {
        try await client.execute(.post(tenantPath(tenantId, "/members/\(PlatformPath.segment(membershipId))/resend-invite")))
    }

    public func tenantAudit(tenantId: String, area: String? = nil, page: Int = 1, pageSize: Int = 30) async throws -> SAPage<SAAuditItem> {
        var q = Query()
        q.add("area", area)
        q.add("page", page)
        q.add("pageSize", pageSize)
        return try await client.send(.get(tenantPath(tenantId, "/audit"), query: q.items))
    }

    public func tenantAuditDetail(tenantId: String, auditId: String) async throws -> SAAuditItem {
        try await client.send(.get(tenantPath(tenantId, "/audit/\(PlatformPath.segment(auditId))")))
    }

    public func tenantInvoices(tenantId: String, page: Int = 1, pageSize: Int = 30) async throws -> SATenantInvoices {
        var q = Query()
        q.add("page", page)
        q.add("pageSize", pageSize)
        return try await client.send(.get(tenantPath(tenantId, "/invoices"), query: q.items))
    }

    // MARK: - Usuários

    public func users(_ query: SAUserQuery, page: Int = 1, pageSize: Int = 30) async throws -> SAPage<SAUser> {
        try await client.send(.get("/superadmin/users", query: query.items(page: page, pageSize: pageSize)))
    }

    public func usersCSV(_ query: SAUserQuery) async throws -> DownloadedFile {
        try await client.download(.get("/superadmin/users/export.csv", query: query.items()), fallbackName: "orvya-usuarios.csv")
    }

    public func user(id: String) async throws -> SAUserDetail {
        try await client.send(.get(userPath(id)))
    }

    public func userAudit(userId: String, page: Int = 1, pageSize: Int = 30) async throws -> SAPage<SAAuditItem> {
        var q = Query()
        q.add("page", page)
        q.add("pageSize", pageSize)
        return try await client.send(.get(userPath(userId, "/audit"), query: q.items))
    }

    /// Ativa ou desativa a conta (desativar encerra as sessões).
    public func setUserActive(userId: String, active: Bool) async throws -> SAUserDetail {
        struct Body: Encodable { let isActive: Bool }
        return try await client.send(.patch(userPath(userId), Body(isActive: active)))
    }

    /// `EMAIL` envia o link; `LINK` devolve o link para repassar (válido por 1 hora).
    public func passwordReset(userId: String, delivery: String) async throws -> SAPasswordReset {
        struct Body: Encodable { let delivery: String }
        return try await client.send(.post(userPath(userId, "/password-reset"), Body(delivery: delivery)))
    }

    /// Encerra todas as sessões ou uma (`sessionId`: o prefixo mostrado no detalhe).
    public func revokeUserSessions(userId: String, sessionId: String? = nil) async throws -> SARevokeResult {
        struct Body: Encodable { let sessionId: String? }
        return try await client.send(.post(userPath(userId, "/sessions/revoke"), Body(sessionId: sessionId)))
    }

    public func unlock(userId: String) async throws -> SAUserDetail {
        try await client.send(.post(userPath(userId, "/unlock")))
    }

    /// Lote: revoke-sessions, unlock, password-reset (até 100).
    public func usersBulk(action: String, ids: [String]) async throws -> SABulkResult {
        struct Body: Encodable { let action: String; let ids: [String] }
        return try await client.send(.post("/superadmin/users/bulk", Body(action: action, ids: ids)))
    }

    // MARK: - Atividades

    public func auditLogs(_ query: SAAuditQuery, page: Int = 1, pageSize: Int = 30) async throws -> SAPage<SAAuditItem> {
        try await client.send(.get("/superadmin/audit-logs", query: query.items(page: page, pageSize: pageSize)))
    }

    public func auditStats() async throws -> SAAuditStats {
        try await client.send(.get("/superadmin/audit-logs/stats"))
    }

    public func auditLog(id: String) async throws -> SAAuditItem {
        try await client.send(.get("/superadmin/audit-logs/\(PlatformPath.segment(id))"))
    }

    public func auditCSV(_ query: SAAuditQuery) async throws -> DownloadedFile {
        try await client.download(.get("/superadmin/audit-logs/export.csv", query: query.items()), fallbackName: "orvya-auditoria.csv")
    }
}
