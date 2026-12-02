import Foundation

// Super Admin no iPhone: só consulta (Painel, Escritórios, Usuários e Atividades), sem ações nem links para a web. O
// Atendimento é o único módulo completo (`SupportInbox.swift`). A leitura é tolerante: o Painel muda conforme as áreas
// de quem consulta (o painel resumido de quem não tem acesso total) e campos ausentes não derrubam a tela.

private extension KeyedDecodingContainer {
    func sa<T: Decodable>(_ type: T.Type, _ key: Key) -> T? { (try? decodeIfPresent(type, forKey: key)) ?? nil }
}

/// Valor que a API manda ora como número, ora como texto ("1234.50").
public struct SALooseNumber: Decodable, Sendable, Equatable, Hashable {
    public let value: Double?
    public let text: String?

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let d = try? c.decode(Double.self) {
            value = d
            text = nil
        } else if let s = try? c.decode(String.self) {
            value = Double(s)
            text = s
        } else {
            value = nil
            text = nil
        }
    }
}

/// `GET /superadmin/dashboard`: indicadores, pendências, serviços, integrações, versão e atividades recentes.
public struct SADashboard: Decodable, Sendable, Equatable {
    public struct Kpis: Decodable, Sendable, Equatable {
        public let activeTenants: Int?
        public let trialTenants: Int?
        public let trialExpiring7d: Int?
        public let mrr: SALooseNumber?
        public let overdueValue: SALooseNumber?
        public let delinquentPct: SALooseNumber?
        public let churn30dPct: SALooseNumber?
        public let receivedMonth: SALooseNumber?
        public let receivedPrevMonth: SALooseNumber?
    }

    public struct Card: Decodable, Sendable, Equatable, Hashable {
        public let label: String
        public let value: String

        enum K: String, CodingKey { case label, value, count }
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: K.self)
            label = c.sa(String.self, .label) ?? ""
            if let s = c.sa(String.self, .value) { value = s }
            else if let n = c.sa(Int.self, .value) ?? c.sa(Int.self, .count) { value = String(n) }
            else if let d = c.sa(Double.self, .value) { value = String(d) }
            else { value = "—" }
        }
    }

    public struct StatusCount: Decodable, Sendable, Equatable, Hashable {
        public let status: String
        public let count: Int
    }

    public struct Service: Decodable, Sendable, Equatable, Hashable {
        public let key: String?
        public let label: String
        /// `ok`, `warning`, `error` ou `unknown`.
        public let status: String
        public let detail: String?

        enum K: String, CodingKey { case key, label, name, status, detail, message }
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: K.self)
            key = c.sa(String.self, .key)
            label = c.sa(String.self, .label) ?? c.sa(String.self, .name) ?? c.sa(String.self, .key) ?? "Serviço"
            status = c.sa(String.self, .status) ?? "unknown"
            detail = c.sa(String.self, .detail) ?? c.sa(String.self, .message)
        }
    }

    public struct Version: Decodable, Sendable, Equatable {
        public let app: String?
        public let release: String?
        public let gitSha: String?
        public let environment: String?
    }

    public struct Maintenance: Decodable, Sendable, Equatable {
        public let enabled: Bool?
        public let message: String?
    }

    public let scoped: Bool
    public let kpis: Kpis?
    public let cards: [Card]
    public let pending: [Card]
    public let tenantsByStatus: [StatusCount]
    public let services: [Service]
    public let integrations: [Service]
    public let version: Version?
    public let maintenance: Maintenance?
    public let recentAudit: [SAAuditItem]

    enum K: String, CodingKey { case scoped, kpis, cards, pending, tenantsByStatus, services, integrations, version, maintenance, recentAudit }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        scoped = c.sa(Bool.self, .scoped) ?? false
        kpis = c.sa(Kpis.self, .kpis)
        cards = c.sa([Card].self, .cards) ?? []
        pending = c.sa([Card].self, .pending) ?? []
        tenantsByStatus = c.sa([StatusCount].self, .tenantsByStatus) ?? []
        services = c.sa([Service].self, .services) ?? []
        integrations = c.sa([Service].self, .integrations) ?? []
        version = c.sa(Version.self, .version)
        maintenance = c.sa(Maintenance.self, .maintenance)
        recentAudit = c.sa([SAAuditItem].self, .recentAudit) ?? []
    }
}

/// Linha de `GET /superadmin/tenants` (Contas e usuários › Escritórios).
public struct SAOffice: Decodable, Sendable, Equatable, Identifiable, Hashable {
    public struct Owner: Decodable, Sendable, Equatable, Hashable {
        public let id: String?
        public let name: String?
        public let email: String?
    }

    public struct Plan: Decodable, Sendable, Equatable, Hashable {
        public let code: String?
        public let name: String?
        public let cycle: String?
        public let isComplimentary: Bool?
    }

    public struct Usage: Decodable, Sendable, Equatable, Hashable {
        public let users: Int?
        public let maxUsers: SALooseNumber?
        public let storageUsedBytes: SALooseNumber?
    }

    public let id: String
    public let name: String
    public let document: String?
    public let owner: Owner?
    public let plan: Plan?
    public let status: String
    public let suspendedReason: String?
    public let subscriptionStatus: String?
    public let trialEndsAt: Date?
    public let currentPeriodEnd: Date?
    public let usage: Usage?
    public let mrr: SALooseNumber?
    public let deletedAt: Date?
    public let createdAt: Date?

    enum K: String, CodingKey {
        case id, name, document, owner, plan, status, suspendedReason, subscriptionStatus, trialEndsAt, currentPeriodEnd, usage, mrr, deletedAt, createdAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        id = try c.decode(String.self, forKey: .id)
        name = c.sa(String.self, .name) ?? "Escritório"
        document = c.sa(String.self, .document)
        owner = c.sa(Owner.self, .owner)
        plan = c.sa(Plan.self, .plan)
        status = c.sa(String.self, .status) ?? ""
        suspendedReason = c.sa(String.self, .suspendedReason)
        subscriptionStatus = c.sa(String.self, .subscriptionStatus)
        trialEndsAt = c.sa(Date.self, .trialEndsAt)
        currentPeriodEnd = c.sa(Date.self, .currentPeriodEnd)
        usage = c.sa(Usage.self, .usage)
        mrr = c.sa(SALooseNumber.self, .mrr)
        deletedAt = c.sa(Date.self, .deletedAt)
        createdAt = c.sa(Date.self, .createdAt)
    }

    /// Situação do escritório em português.
    public var statusLabel: String { SALabels.tenantStatus(status) }
}

/// Linha de `GET /superadmin/users` (Contas e usuários › Usuários).
public struct SAUser: Decodable, Sendable, Equatable, Identifiable, Hashable {
    public struct Tenant: Decodable, Sendable, Equatable, Hashable {
        public let id: String?
        public let name: String?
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
    public let tenants: [Tenant]

    enum K: String, CodingKey { case id, name, email, platformRole, isActive, lockedUntil, lastLoginAt, createdAt, tenants }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        id = try c.decode(String.self, forKey: .id)
        name = c.sa(String.self, .name) ?? ""
        email = c.sa(String.self, .email) ?? ""
        platformRole = c.sa(String.self, .platformRole) ?? "NONE"
        isActive = c.sa(Bool.self, .isActive) ?? true
        lockedUntil = c.sa(Date.self, .lockedUntil)
        lastLoginAt = c.sa(Date.self, .lastLoginAt)
        createdAt = c.sa(Date.self, .createdAt)
        tenants = c.sa([Tenant].self, .tenants) ?? []
    }

    public var statusLabel: String { !isActive ? "Inativo" : (lockedUntil != nil ? "Bloqueado" : "Ativo") }
    public var roleLabel: String? { SALabels.platformRole(platformRole) }
}

/// Registro da auditoria (`GET /superadmin/audit-logs` e as atividades recentes do Painel).
public struct SAAuditItem: Decodable, Sendable, Equatable, Identifiable, Hashable {
    public let id: String
    public let createdAt: Date?
    public let actorName: String
    public let action: String
    public let actionLabel: String?
    public let summary: String?
    public let tenantName: String?
    public let reason: String?

    enum K: String, CodingKey { case id, createdAt, actorName, action, actionLabel, summary, tenantName, reason }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        id = try c.decode(String.self, forKey: .id)
        createdAt = c.sa(Date.self, .createdAt)
        actorName = c.sa(String.self, .actorName) ?? "Sistema"
        action = c.sa(String.self, .action) ?? ""
        actionLabel = c.sa(String.self, .actionLabel)
        summary = c.sa(String.self, .summary)
        tenantName = c.sa(String.self, .tenantName)
        reason = c.sa(String.self, .reason)
    }

    public var title: String { summary?.isEmpty == false ? summary! : (actionLabel ?? action) }
}

public enum SALabels {
    public static func tenantStatus(_ s: String) -> String {
        switch s {
        case "TRIAL": "Em avaliação"
        case "ACTIVE": "Ativo"
        case "PAST_DUE": "Pagamento atrasado"
        case "SUSPENDED": "Suspenso"
        case "CANCELED": "Cancelado"
        default: s.isEmpty ? "—" : s
        }
    }

    public static func platformRole(_ s: String) -> String? {
        switch s {
        case "SUPER_ADMIN": "Super Admin"
        case "SUPPORT": "Suporte"
        default: nil
        }
    }
}
