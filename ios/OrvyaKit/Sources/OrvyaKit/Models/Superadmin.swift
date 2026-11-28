import Foundation

// Super Admin (`backend/app/Modules/Superadmin`, `Subscription` › Cobranças e `Support` › Atendimento): as áreas que o
// iPhone cobre. Listas no formato `{ data, page, pageSize, total }` (AdminPage).

/// Papel e áreas de quem usa o painel, com as mesmas regras de `Permissions::PLATFORM_ROLE_PERMISSIONS`.
public struct SAAccess: Sendable, Equatable {
    public let role: PlatformRole
    public let areas: Set<String>
    public let isPrimary: Bool

    public init(role: PlatformRole, areas: [String], isPrimary: Bool) {
        self.role = role
        self.areas = Set(areas)
        self.isPrimary = isPrimary
    }

    public init(user: Me.User) {
        self.init(role: user.platformRole, areas: user.platformAreas, isPrimary: user.isPrimarySuperAdmin)
    }

    public var isStaff: Bool { role != .none }
    public func has(_ area: PlatformArea) -> Bool { isPrimary || areas.contains(area.rawValue) }
    public var hasFullAccess: Bool { PlatformArea.allCases.allSatisfy(has) }

    /// `platform.read`: os dois papéis.
    public var canRead: Bool { isStaff }
    /// `platform.write`: só SUPER_ADMIN (SUPPORT só lê).
    public var canWrite: Bool { role == .superAdmin }
    /// `platform.billing.write` com a área Cobrança.
    public var canBillingWrite: Bool { role == .superAdmin && has(.billing) }
    /// `platform.support.reply` (os dois papéis) com a área Clientes.
    public var canSupportReply: Bool { isStaff && has(.clients) }

    public var canOpenAccounts: Bool { isStaff && has(.clients) }
    public var canOpenBilling: Bool { isStaff && has(.billing) }
    public var canOpenActivity: Bool { isStaff && has(.platform) }
    /// Atendimento: área Clientes e a chave `features.support` ligada.
    public func canOpenSupport(features: [String: Bool]) -> Bool { isStaff && has(.clients) && features["support"] == true }
    public var canOpenSystem: Bool { isStaff && has(.operations) }
}

public enum SALabels {
    public static let tenantStatus: [String: String] = [
        "TRIAL": "Teste grátis", "ACTIVE": "Ativo", "PAST_DUE": "Inadimplente", "SUSPENDED": "Suspenso", "CANCELED": "Cancelado",
    ]
    public static let suspendReasons: [(value: String, label: String)] = [
        ("DELINQUENCY", "Inadimplência"), ("ABUSE", "Abuso/violação de termos"), ("CUSTOMER_REQUEST", "Solicitação do cliente"), ("OTHER", "Outro"),
    ]
    public static func suspendReason(_ v: String?) -> String? {
        guard let v else { return nil }
        return v == "TRIAL_EXPIRED" ? "Trial expirado" : (suspendReasons.first { $0.value == v }?.label ?? v)
    }
    public static let subscriptionStatus: [String: String] = [
        "TRIAL": "Teste grátis", "PENDING_PAYMENT": "Aguardando pagamento", "ACTIVE": "Ativa", "PAST_DUE": "Inadimplente",
        "SUSPENDED": "Suspensa", "CANCELED": "Cancelada",
    ]
    public static let invoiceStatus: [String: String] = [
        "PENDING": "Em aberto", "AWAITING_RISK_ANALYSIS": "Em análise", "CONFIRMED": "Confirmada", "RECEIVED": "Recebida",
        "RECEIVED_IN_CASH": "Recebida em dinheiro", "OVERDUE": "Vencida", "REFUND_REQUESTED": "Estorno solicitado",
        "REFUND_IN_PROGRESS": "Estorno em andamento", "REFUNDED": "Estornada", "CHARGEBACK_REQUESTED": "Chargeback",
        "CHARGEBACK_DISPUTE": "Disputa de chargeback", "AWAITING_CHARGEBACK_REVERSAL": "Aguardando reversão", "CANCELED": "Cancelada",
    ]
    public static let invoiceKind: [String: String] = ["SUBSCRIPTION": "Assinatura", "PRORATION": "Pro-rata", "MANUAL": "Avulsa", "AI_CREDITS": "Créditos de IA"]
    public static let billingType: [String: String] = ["PIX": "PIX", "BOLETO": "Boleto", "CREDIT_CARD": "Cartão de crédito", "UNDEFINED": "A escolher"]
    public static let membershipStatus: [String: String] = ["ACTIVE": "Ativo", "INVITED": "Convidado", "INACTIVE": "Inativo"]
    public static let platformRole: [String: String] = ["NONE": "—", "SUPPORT": "Suporte", "SUPER_ADMIN": "Super Admin"]
    public static let openInvoiceStatuses: Set<String> = ["PENDING", "AWAITING_RISK_ANALYSIS", "OVERDUE"]
    public static let paidInvoiceStatuses: Set<String> = ["CONFIRMED", "RECEIVED", "RECEIVED_IN_CASH"]
    public static let dunningStages = ["Sem pendência", "Aviso 1 (vencida)", "Aviso 2", "Aviso de suspensão", "Suspenso", "Cancelado"]
    public static let supportChannel: [String: String] = ["WHATSAPP": "WhatsApp", "SITE": "Site", "APP": "App"]
}

/// Página numerada do painel com campos extras opcionais.
public struct SAPage<T: Decodable & Sendable>: Decodable, Sendable {
    public let data: [T]
    public let page: Int
    public let pageSize: Int
    public let total: Int

    public var hasMore: Bool { page * pageSize < total }
}

// MARK: - Painel

public struct SADashboard: Decodable, Sendable {
    public struct Card: Decodable, Sendable, Hashable {
        public let label: String
        public let value: PlatformText
        public let link: String?
    }

    public struct Status: Decodable, Sendable, Hashable, Identifiable {
        public let key: String
        public let label: String
        /// ok, warning, error, off.
        public let status: String
        public let detail: String?
        public let link: String?
        public var id: String { key }
    }

    public struct Pending: Decodable, Sendable, Hashable, Identifiable {
        public let kind: String
        public let label: String
        public let count: Int
        public let link: String?
        public var id: String { kind }
    }

    public struct Version: Decodable, Sendable, Hashable {
        public let app: String?
        public let release: String?
        public let gitSha: String?
        public let environment: String?
    }

    public struct Maintenance: Decodable, Sendable, Hashable {
        public let enabled: Bool
        public let message: String?
    }

    public struct StatusCount: Decodable, Sendable, Hashable {
        public let status: String
        public let count: Int
    }

    public struct MonthValue: Decodable, Sendable, Hashable, Identifiable {
        public let month: String
        public let mrr: PlatformText
        public var id: String { month }
    }

    public struct Kpis: Decodable, Sendable, Hashable {
        public let activeTenants: PlatformText?
        public let activeTenantsPrev: PlatformText?
        public let trialTenants: PlatformText?
        public let trialExpiring7d: PlatformText?
        public let mrr: PlatformText?
        public let mrrPrev: PlatformText?
        public let overdueValue: PlatformText?
        public let delinquentPct: PlatformText?
        public let churn30dPct: PlatformText?
        public let receivedMonth: PlatformText?
        public let receivedPrevMonth: PlatformText?
    }

    public let scoped: Bool
    public let cards: [Card]
    public let kpis: Kpis?
    public let pending: [Pending]
    public let services: [Status]
    public let integrations: [Status]
    public let version: Version?
    public let maintenance: Maintenance?
    public let tenantsByStatus: [StatusCount]
    public let mrrSeries: [MonthValue]
    public let recentAudit: [SAAuditItem]
    public let smtpConfigured: Bool?
    public let billingMode: String?

    enum CodingKeys: String, CodingKey {
        case scoped, cards, kpis, pending, services, integrations, version, maintenance, tenantsByStatus, mrrSeries, recentAudit, smtpConfigured, billingMode
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        scoped = c.platformLoose(Bool.self, .scoped) ?? false
        cards = c.platformLoose([Card].self, .cards) ?? []
        kpis = c.platformLoose(Kpis.self, .kpis)
        pending = c.platformLoose([Pending].self, .pending) ?? []
        services = c.platformLoose([Status].self, .services) ?? []
        integrations = c.platformLoose([Status].self, .integrations) ?? []
        version = c.platformLoose(Version.self, .version)
        maintenance = c.platformLoose(Maintenance.self, .maintenance)
        tenantsByStatus = c.platformLoose([StatusCount].self, .tenantsByStatus) ?? []
        mrrSeries = c.platformLoose([MonthValue].self, .mrrSeries) ?? []
        recentAudit = c.platformLoose([SAAuditItem].self, .recentAudit) ?? []
        smtpConfigured = c.platformLoose(Bool.self, .smtpConfigured)
        billingMode = c.platformLoose(String.self, .billingMode)
    }
}

/// Painel do sistema (área Operação), só em leitura no iPhone.
public struct SASystemPanel: Decodable, Sendable {
    public let raw: JSONValue

    public init(from decoder: Decoder) throws { raw = try JSONValue(from: decoder) }

    public var currentVersion: String? { raw["version"]?["current"]?.stringValue }
    public var gitSha: String? { raw["version"]?["gitSha"]?.stringValue }
    public var deployAgent: Bool? { raw["deployAgent"]?.boolValue }
    public var hostAgent: Bool? { raw["hostAgent"]?.boolValue }
    /// Últimos erros (mensagem e quando), no formato que vier.
    public var errors: [JSONValue] { raw["errors"]?.arrayValue ?? raw["errors"]?["items"]?.arrayValue ?? [] }
    public var releases: [JSONValue] { raw["releases"]?.arrayValue ?? [] }
}

// MARK: - Auditoria

/// Item de auditoria (`SuperadminUtil::auditItems`), com os campos do detalhe quando vierem.
public struct SAAuditItem: Decodable, Sendable, Identifiable, Hashable {
    public struct Actor: Decodable, Sendable, Hashable {
        public let id: String
        public let name: String?
        public let email: String?
    }

    public let auditId: String
    public let createdAt: Date?
    public let actor: Actor?
    public let actorName: String?
    public let actorRole: String?
    public let impersonator: PlatformRef?
    public let action: String
    public let actionLabel: String?
    public let summary: String?
    public let entity: String?
    public let entityId: String?
    public let tenant: PlatformRef?
    public let tenantName: String?
    public let ip: String?
    public let reason: String?
    public let before: JSONValue?
    public let after: JSONValue?
    public let userAgent: String?
    public let requestId: String?

    enum CodingKeys: String, CodingKey {
        case auditId = "id", createdAt, actor, actorName, actorRole, impersonator, action, actionLabel, summary, entity, entityId, tenant
        case tenantName, ip, reason, before, after, userAgent, requestId
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        auditId = try c.decode(PlatformText.self, forKey: .auditId).value
        createdAt = c.platformLoose(PlatformInstant.self, .createdAt)?.date
        actor = c.platformLoose(Actor.self, .actor)
        actorName = c.platformLoose(String.self, .actorName)
        actorRole = c.platformLoose(String.self, .actorRole)
        impersonator = c.platformLoose(PlatformRef.self, .impersonator)
        action = c.platformLoose(String.self, .action) ?? ""
        actionLabel = c.platformLoose(String.self, .actionLabel)
        summary = c.platformLoose(String.self, .summary)
        entity = c.platformLoose(String.self, .entity)
        entityId = c.platformLoose(PlatformText.self, .entityId)?.value
        tenant = c.platformLoose(PlatformRef.self, .tenant)
        tenantName = c.platformLoose(String.self, .tenantName)
        ip = c.platformLoose(String.self, .ip)
        reason = c.platformLoose(String.self, .reason)
        before = c.platformLoose(JSONValue.self, .before)
        after = c.platformLoose(JSONValue.self, .after)
        userAgent = c.platformLoose(String.self, .userAgent)
        requestId = c.platformLoose(String.self, .requestId)
    }

    public var id: String { auditId }
    public var title: String { actionLabel?.nilIfBlank ?? action }
}

public struct SAAuditStats: Decodable, Sendable, Equatable {
    public let today: Int
    public let last7d: Int
    public let people30d: Int
    public let deletions7d: Int
    public let impersonations30d: Int
}

/// Filtros de Atividades (`OverviewService::auditWhere`; período máximo de 366 dias).
public struct SAAuditQuery: Sendable, Equatable {
    public var from: LocalDate?
    public var to: LocalDate?
    public var action: String?
    public var tenantId: String?
    public var actorId: String?
    public var entity: String?
    public var platformOnly = false
    public var impersonationOnly = false

    public init() {}

    public func items(page: Int? = nil, pageSize: Int? = nil) -> [URLQueryItem] {
        var q = Query()
        q.add("from", from)
        q.add("to", to)
        q.add("action", action?.nilIfBlank)
        q.add("tenantId", tenantId)
        q.add("actorId", actorId)
        q.add("entity", entity?.nilIfBlank)
        if platformOnly { q.add("platformOnly", "1") }
        if impersonationOnly { q.add("impersonationOnly", "1") }
        q.add("page", page)
        q.add("pageSize", pageSize)
        return q.items
    }
}

// MARK: - Contas e usuários

public struct SAAccountStats: Decodable, Sendable, Equatable {
    public struct Offices: Decodable, Sendable, Equatable {
        public let total: Int
        public let active: Int
        public let trial: Int
        public let trialExpiring7d: Int
        public let pendingPayment: Int
        public let delinquent: Int
        public let suspended: Int
        public let canceled: Int
        public let deleted: Int
        public let new30d: Int
    }

    public struct Users: Decodable, Sendable, Equatable {
        public let total: Int
        public let active: Int
        public let locked: Int
        public let inactive: Int
        public let neverLoggedIn: Int
        public let active7d: Int
    }

    public let offices: Offices
    public let users: Users
}

/// Escritório na lista (`TenantsAdminService::listItems`).
public struct SATenant: Decodable, Sendable, Identifiable, Hashable {
    public struct Owner: Decodable, Sendable, Hashable {
        public let id: String
        public let name: String
        public let email: String?
    }

    public struct Plan: Decodable, Sendable, Hashable {
        public let code: String
        public let name: String?
        public let cycle: String?
        public let isComplimentary: Bool?
    }

    public struct Usage: Decodable, Sendable, Hashable {
        public let users: PlatformText?
        public let maxUsers: PlatformText?
        public let storageUsedBytes: PlatformText?
    }

    public let id: String
    public let name: String
    public let slug: String?
    public let document: String?
    public let owner: Owner?
    public let plan: Plan?
    public let status: String
    public let suspendedReason: String?
    public let subscriptionStatus: String?
    public let trialEndsAt: Date?
    public let currentPeriodEnd: Date?
    public let usage: Usage?
    public let mrr: PlatformText?
    public let deletedAt: Date?
    public let purgeScheduledAt: Date?
    public let createdAt: Date?

    public var statusLabel: String { deletedAt != nil ? "Excluído" : (SALabels.tenantStatus[status] ?? status) }
}

/// Filtros da lista de escritórios (`applyWhere`).
public struct SATenantQuery: Sendable, Equatable {
    public var q: String?
    /// TRIAL, ACTIVE, PAST_DUE, SUSPENDED, CANCELED, PENDING_PAYMENT.
    public var status: [String] = []
    public var trialExpiring = false
    public var delinquent = false
    public var deletedOnly = false
    public var sort = "createdAt:desc"

    public init() {}

    public func items(page: Int? = nil, pageSize: Int? = nil) -> [URLQueryItem] {
        var q = Query()
        q.add("q", self.q?.nilIfBlank)
        q.add("status", status.isEmpty ? nil : status.joined(separator: ","))
        if trialExpiring { q.add("trialExpiring", "1") }
        if delinquent { q.add("delinquent", "1") }
        if deletedOnly { q.add("deleted", "only") }
        q.add("sort", sort)
        q.add("page", page)
        q.add("pageSize", pageSize)
        return q.items
    }
}

/// Detalhe do escritório (`TenantsAdminService::detail`): o registro e os resumos.
public struct SATenantDetail: Decodable, Sendable, Identifiable {
    public struct BillingSummary: Decodable, Sendable, Hashable {
        public let nextDueAt: LocalDate?
        public let overdueDays: Int?
        public let overdueValue: String?
    }

    public struct Subscription: Decodable, Sendable, Hashable {
        public let status: String?
        public let cycle: String?
        public let planCode: String?
        public let planName: String?
        public let isComplimentary: Bool
        public let currentPeriodEnd: Date?
        public let cancelAt: Date?
        public let billingType: String?

        enum CodingKeys: String, CodingKey { case status, cycle, plan, isComplimentary, currentPeriodEnd, cancelAt, billingType }
        enum PlanKeys: String, CodingKey { case code, name }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            status = c.platformLoose(String.self, .status)
            cycle = c.platformLoose(String.self, .cycle)
            let plan = try? c.nestedContainer(keyedBy: PlanKeys.self, forKey: .plan)
            planCode = plan?.platformLoose(String.self, .code)
            planName = plan?.platformLoose(String.self, .name)
            isComplimentary = c.platformLoose(Bool.self, .isComplimentary) ?? false
            currentPeriodEnd = c.platformLoose(PlatformInstant.self, .currentPeriodEnd)?.date
            cancelAt = c.platformLoose(PlatformInstant.self, .cancelAt)?.date
            billingType = c.platformLoose(String.self, .billingType)
        }
    }

    public let id: String
    public let name: String
    public let slug: String?
    public let document: String?
    public let status: String
    public let suspendedReason: String?
    public let trialEndsAt: Date?
    public let suspendedAt: Date?
    public let canceledAt: Date?
    public let createdAt: Date?
    public let deletedAt: Date?
    public let purgeScheduledAt: Date?
    public let purgedAt: Date?
    public let email: String?
    public let phone: String?
    public let internalNotes: String?
    public let storageUsedBytes: PlatformText?
    public let owner: SATenant.Owner?
    public let billingSummary: BillingSummary?
    public let subscription: Subscription?
    public let limits: JSONValue?
    public let usage: JSONValue?
    public let recentAudit: [SAAuditItem]
    public let activeMembers: Int

    enum CodingKeys: String, CodingKey {
        case id, name, slug, document, status, suspendedReason, trialEndsAt, suspendedAt, canceledAt, createdAt, deletedAt, purgeScheduledAt
        case purgedAt, email, phone, internalNotes, storageUsedBytes, owner, billingSummary, subscription, limits, usage, recentAudit, activeMembers
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = c.platformLoose(String.self, .name) ?? ""
        slug = c.platformLoose(String.self, .slug)
        document = c.platformLoose(String.self, .document)
        status = c.platformLoose(String.self, .status) ?? ""
        suspendedReason = c.platformLoose(String.self, .suspendedReason)
        trialEndsAt = c.platformLoose(PlatformInstant.self, .trialEndsAt)?.date
        suspendedAt = c.platformLoose(PlatformInstant.self, .suspendedAt)?.date
        canceledAt = c.platformLoose(PlatformInstant.self, .canceledAt)?.date
        createdAt = c.platformLoose(PlatformInstant.self, .createdAt)?.date
        deletedAt = c.platformLoose(PlatformInstant.self, .deletedAt)?.date
        purgeScheduledAt = c.platformLoose(PlatformInstant.self, .purgeScheduledAt)?.date
        purgedAt = c.platformLoose(PlatformInstant.self, .purgedAt)?.date
        email = c.platformLoose(String.self, .email)
        phone = c.platformLoose(String.self, .phone)
        internalNotes = c.platformLoose(String.self, .internalNotes)
        storageUsedBytes = c.platformLoose(PlatformText.self, .storageUsedBytes)
        owner = c.platformLoose(SATenant.Owner.self, .owner)
        billingSummary = c.platformLoose(BillingSummary.self, .billingSummary)
        subscription = c.platformLoose(Subscription.self, .subscription)
        limits = c.platformLoose(JSONValue.self, .limits)
        usage = c.platformLoose(JSONValue.self, .usage)
        recentAudit = c.platformLoose([SAAuditItem].self, .recentAudit) ?? []
        activeMembers = c.platformLoose(PlatformText.self, .activeMembers)?.int ?? 0
    }

    public var isAlive: Bool { deletedAt == nil }
    public var statusLabel: String { deletedAt != nil ? "Excluído" : (SALabels.tenantStatus[status] ?? status) }

    /// Mesma disponibilidade de `getTenantActions` do web (a API confere de novo).
    public var canSuspend: Bool { isAlive && ["TRIAL", "ACTIVE", "PAST_DUE"].contains(status) }
    public var canReactivate: Bool { isAlive && ["SUSPENDED", "CANCELED"].contains(status) }
    public var canExtendTrial: Bool { isAlive && (status == "TRIAL" || (status == "SUSPENDED" && suspendedReason == "TRIAL_EXPIRED")) }
    public var canEndTrial: Bool { isAlive && status == "TRIAL" }
    public var canTransfer: Bool { isAlive && activeMembers >= 2 }

    /// Limite e uso de cada item (usuários, processos monitorados, nomes de publicação).
    public func limitRow(_ key: String) -> (used: String?, limit: String?) {
        let used = usage?[key].flatMap { $0.intValue.map(String.init) ?? $0.stringValue }
        let limit = limits?[key].flatMap { $0.intValue.map(String.init) ?? $0.stringValue }
        return (used, limit)
    }
}

/// Vínculo de pessoa com o escritório (`members`).
public struct SAMember: Decodable, Sendable, Identifiable, Hashable {
    public let id: String
    public let userId: String
    public let name: String
    public let email: String
    public let profile: String
    public let isAdmin: Bool
    public let canAccessFinancial: Bool
    public let canAccessHonoraries: Bool
    public let status: String
    public let isOwner: Bool
    public let lastLoginAt: Date?
    public let createdAt: Date?

    public var profileLabel: String { AccessProfile(rawValue: profile)?.label ?? profile }
    public var statusLabel: String { SALabels.membershipStatus[status] ?? status }
}

/// Pessoa na lista de usuários.
public struct SAUser: Decodable, Sendable, Identifiable, Hashable {
    public struct TenantLink: Decodable, Sendable, Hashable {
        public let id: String
        public let name: String
        public let status: String?
    }

    public let id: String
    public let name: String
    public let email: String
    public let platformRole: String
    public let isActive: Bool
    public let lockedUntil: Date?
    public let lastLoginAt: Date?
    public let createdAt: Date?
    public let tenants: [TenantLink]

    public var statusLabel: String { isActive ? (lockedUntil != nil ? "Bloqueado" : "Ativo") : "Inativo" }
}

public struct SAUserQuery: Sendable, Equatable {
    public var q: String?
    /// ACTIVE, INACTIVE, LOCKED.
    public var status: String?
    public var role: String?
    public var tenantId: String?
    public var neverLoggedIn = false
    public var sort = "createdAt:desc"

    public init() {}

    public func items(page: Int? = nil, pageSize: Int? = nil) -> [URLQueryItem] {
        var q = Query()
        q.add("q", self.q?.nilIfBlank)
        q.add("status", status)
        q.add("role", role)
        q.add("tenantId", tenantId)
        if neverLoggedIn { q.add("neverLoggedIn", "1") }
        q.add("sort", sort)
        q.add("page", page)
        q.add("pageSize", pageSize)
        return q.items
    }
}

/// Detalhe da pessoa: dados, vínculos e sessões abertas.
public struct SAUserDetail: Decodable, Sendable {
    public struct User: Decodable, Sendable, Hashable {
        public let id: String
        public let name: String
        public let email: String
        public let platformRole: String
        public let isPrimary: Bool
        public let isActive: Bool
        public let lockedUntil: Date?
        public let lastLoginAt: Date?
        public let createdAt: Date?
        public let failedLoginCount: Int?
        public let emailVerifiedAt: Date?
    }

    public struct Membership: Decodable, Sendable, Hashable, Identifiable {
        public let id: String
        public let tenantId: String
        public let tenantName: String
        public let profile: String
        public let isAdmin: Bool
        public let status: String
        public let isOwner: Bool
        public let isCustomerPortal: Bool
    }

    public struct SessionRow: Decodable, Sendable, Hashable, Identifiable {
        public let id: String
        public let createdAt: Date?
        public let lastSeenAt: Date?
        public let ip: String?
        public let userAgent: String?
        public let tenantName: String?
        public let impersonation: Bool
        public let current: Bool
    }

    public let user: User
    public let memberships: [Membership]
    public let sessions: [SessionRow]
}

public struct SAPasswordReset: Decodable, Sendable, Equatable {
    public let sent: Bool?
    public let link: String?
    public let expiresAt: Date?
}

public struct SARevokeResult: Decodable, Sendable, Equatable {
    public let revoked: Int
}

public struct SABulkResult: Decodable, Sendable, Equatable, Identifiable {
    public struct Item: Decodable, Sendable, Equatable, Identifiable {
        public let id: String
        public let name: String?
        public let ok: Bool
        public let error: String?
    }

    public let ok: Int
    public let failed: Int
    public let results: [Item]

    public var id: String { results.map(\.id).joined(separator: ",") + "|\(ok)|\(failed)" }
}

public struct SAOption: Decodable, Sendable, Identifiable, Hashable {
    public let id: String
    public let name: String
    public let slug: String?
    public let email: String?
}

public struct SAOptions: Decodable, Sendable {
    public let data: [SAOption]
}

/// Busca do cabeçalho (exige as 4 áreas).
public struct SASearchResult: Decodable, Sendable {
    public struct Tenant: Decodable, Sendable, Identifiable, Hashable {
        public let id: String
        public let name: String
        public let slug: String?
        public let status: String?
    }

    public struct User: Decodable, Sendable, Identifiable, Hashable {
        public let id: String
        public let name: String
        public let email: String
    }

    public struct Invoice: Decodable, Sendable, Identifiable, Hashable {
        public let id: String
        public let asaasPaymentId: String?
        public let tenantName: String?
        public let value: String?
        public let status: String?
    }

    public let tenants: [Tenant]
    public let users: [User]
    public let invoices: [Invoice]
}

// MARK: - Cobranças

/// Fatura da plataforma (`SubscriptionService::invoiceView`).
public struct SAInvoice: Decodable, Sendable, Identifiable, Hashable {
    public let id: String
    public let tenant: PlatformRef?
    public let tenantId: String?
    public let subscriptionId: String?
    public let kind: String?
    public let description: String?
    public let value: String
    public let netValue: String?
    public let refundedValue: String?
    public let dueDate: LocalDate?
    public let status: String
    public let billingType: String?
    public let paidAt: Date?
    public let asaasPaymentId: String?
    public let invoiceUrl: String?
    public let bankSlipUrl: String?
    public let identificationField: String?
    public let failureReason: String?
    public let canceledAt: Date?
    public let createdAt: Date?
    public let simulated: Bool
    public let issuanceStatus: String?

    enum CodingKeys: String, CodingKey {
        case id, tenant, tenantId, subscriptionId, kind, description, value, netValue, refundedValue, dueDate, status, billingType, paidAt
        case asaasPaymentId, invoiceUrl, bankSlipUrl, identificationField, failureReason, canceledAt, createdAt, simulated, issuanceStatus
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        tenant = c.platformLoose(PlatformRef.self, .tenant)
        tenantId = c.platformLoose(String.self, .tenantId)
        subscriptionId = c.platformLoose(String.self, .subscriptionId)
        kind = c.platformLoose(String.self, .kind)
        description = c.platformLoose(String.self, .description)
        value = c.platformLoose(PlatformText.self, .value)?.value ?? "0"
        netValue = c.platformLoose(PlatformText.self, .netValue)?.value
        refundedValue = c.platformLoose(PlatformText.self, .refundedValue)?.value
        dueDate = c.platformLoose(LocalDate.self, .dueDate)
        status = c.platformLoose(String.self, .status) ?? ""
        billingType = c.platformLoose(String.self, .billingType)
        paidAt = c.platformLoose(PlatformInstant.self, .paidAt)?.date
        asaasPaymentId = c.platformLoose(String.self, .asaasPaymentId)
        invoiceUrl = c.platformLoose(String.self, .invoiceUrl)
        bankSlipUrl = c.platformLoose(String.self, .bankSlipUrl)
        identificationField = c.platformLoose(String.self, .identificationField)
        failureReason = c.platformLoose(String.self, .failureReason)
        canceledAt = c.platformLoose(PlatformInstant.self, .canceledAt)?.date
        createdAt = c.platformLoose(PlatformInstant.self, .createdAt)?.date
        simulated = c.platformLoose(Bool.self, .simulated) ?? false
        issuanceStatus = c.platformLoose(String.self, .issuanceStatus)
    }

    public var statusLabel: String { SALabels.invoiceStatus[status] ?? status }
    public var isOpen: Bool { SALabels.openInvoiceStatuses.contains(status) }
    public var isPaid: Bool { SALabels.paidInvoiceStatuses.contains(status) }
    /// Em aberto e registrada no provedor (as ações de cobrança dependem disso).
    public var isOpenRemote: Bool { isOpen && asaasPaymentId?.isEmpty == false }
    public var acceptsPix: Bool { isOpenRemote && (billingType == nil || billingType == "PIX" || billingType == "UNDEFINED") }
    public var refundable: Bool { status == "RECEIVED" || status == "CONFIRMED" }
    public var refundSupported: Bool { billingType != "BOLETO" }

    /// Simular só no modo de testes do Orvya (fatura `sim_`) ou no Sandbox do Asaas (`canSimulate` do web).
    public func canSimulate(mode: String?) -> Bool { (simulated && mode == "SIMULATED") || (!simulated && mode == "SANDBOX") }
    public func canSimulateRefund(mode: String?) -> Bool { simulated && mode == "SIMULATED" }
}

public struct SAInvoicePage: Decodable, Sendable {
    public struct Totals: Decodable, Sendable, Hashable {
        public let gross: PlatformText?
        public let paid: PlatformText?
        public let open: PlatformText?
    }

    public let data: [SAInvoice]
    public let page: Int
    public let pageSize: Int
    public let total: Int
    public let totals: Totals?
    public let mode: String?

    public var hasMore: Bool { page * pageSize < total }
}

public struct SAInvoiceQuery: Sendable, Equatable {
    public var q: String?
    /// OPEN e PAID expandem para os grupos; os demais valem como estão.
    public var status: [String] = []
    public var tenantId: String?
    public var billingType: [String] = []
    public var kind: [String] = []
    public var dueFrom: LocalDate?
    public var dueTo: LocalDate?
    public var sort = "dueDate:desc"

    public init() {}

    public func items(page: Int? = nil, pageSize: Int? = nil) -> [URLQueryItem] {
        var q = Query()
        q.add("q", self.q?.nilIfBlank)
        q.add("status", status.isEmpty ? nil : status.joined(separator: ","))
        q.add("tenantId", tenantId)
        q.add("billingType", billingType.isEmpty ? nil : billingType.joined(separator: ","))
        q.add("kind", kind.isEmpty ? nil : kind.joined(separator: ","))
        q.add("dueFrom", dueFrom)
        q.add("dueTo", dueTo)
        q.add("sort", sort)
        q.add("page", page)
        q.add("pageSize", pageSize)
        return q.items
    }
}

public struct SAInvoiceDetail: Decodable, Sendable {
    public struct Subscription: Decodable, Sendable, Hashable {
        public struct Plan: Decodable, Sendable, Hashable {
            public let id: String
            public let code: String
            public let name: String?
        }

        public let id: String
        public let status: String?
        public let plan: Plan?
        public let cycle: String?
        public let asaasSubscriptionId: String?
    }

    public struct TimelineItem: Decodable, Sendable, Hashable, Identifiable {
        public let at: Date?
        /// WEBHOOK ou AUDIT.
        public let kind: String
        public let label: String
        public let status: String?
        public let actorName: String?
        public let reason: String?
        public let provider: String?
        public let eventId: String?

        enum CodingKeys: String, CodingKey { case at, kind, label, status, actorName, reason, provider, eventId }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            at = c.platformLoose(PlatformInstant.self, .at)?.date
            kind = c.platformLoose(String.self, .kind) ?? ""
            label = c.platformLoose(String.self, .label) ?? ""
            status = c.platformLoose(String.self, .status)
            actorName = c.platformLoose(String.self, .actorName)
            reason = c.platformLoose(String.self, .reason)
            provider = c.platformLoose(String.self, .provider)
            eventId = c.platformLoose(PlatformText.self, .eventId)?.value
        }

        public var id: String { "\(kind)-\(label)-\(at?.timeIntervalSince1970 ?? 0)-\(eventId ?? "")" }
    }

    public let invoice: SAInvoice
    public let subscription: Subscription?
    public let timeline: [TimelineItem]
    public let mode: String?
}

/// PIX copia e cola (`GET superadmin/invoices/{id}/pix`).
public struct SAPix: Decodable, Sendable, Equatable {
    public let payload: String?
    /// PNG em base64 do QR Code.
    public let encodedImage: String?
    public let expirationDate: PlatformInstant?
}

public struct SAResendPreview: Decodable, Sendable, Equatable {
    public let recipients: [String]
    public let environment: String?
}

/// Linha da Inadimplência (`DunningService::list`).
public struct SADunningRow: Decodable, Sendable, Identifiable, Hashable {
    public struct Tenant: Decodable, Sendable, Hashable {
        public let id: String
        public let name: String
        public let status: String?
    }

    public struct Plan: Decodable, Sendable, Hashable {
        public let code: String
    }

    public let tenant: Tenant
    public let plan: Plan?
    public let subscriptionId: String
    public let overdueValue: String?
    public let oldestDueDate: LocalDate?
    public let daysOverdue: Int
    public let stage: Int
    public let stageLabel: String?
    public let nextAction: String?
    public let pausedUntil: Date?
    public let lastContactAt: Date?

    public var id: String { subscriptionId }
}

public struct SADunningPage: Decodable, Sendable {
    public struct Kpis: Decodable, Sendable, Hashable {
        public let overdueTotal: PlatformText?
        public let pastDueTenants: PlatformText?
        public let suspendedDelinquency: PlatformText?
        public let recovered30d: PlatformText?
    }

    public let data: [SADunningRow]
    public let page: Int
    public let pageSize: Int
    public let total: Int
    public let kpis: Kpis?

    public var hasMore: Bool { page * pageSize < total }
}

public struct SADunningPause: Decodable, Sendable, Equatable {
    public let dunningPausedUntil: Date?
}

/// Indicadores do topo de Cobranças.
public struct SABillingSummary: Decodable, Sendable, Equatable {
    public let mode: String?
    public let mrr: PlatformText?
    public let payingSubscriptions: PlatformText?
    public let complimentary: PlatformText?
    public let receivedMonth: PlatformText?
    public let receivedCount: PlatformText?
    public let openValue: PlatformText?
    public let openCount: PlatformText?
    public let overdueValue: PlatformText?
    public let overdueCount: PlatformText?
    public let delinquentTenants: PlatformText?
    public let reconciliationOpen: PlatformText?
    public let webhookFailed: PlatformText?
}

/// Faturas do escritório no detalhe da conta (com o histórico de planos).
public struct SATenantInvoices: Decodable, Sendable {
    public let data: [SAInvoice]
    public let page: Int
    public let pageSize: Int
    public let total: Int
    public let planHistory: [SAAuditItem]?
}
