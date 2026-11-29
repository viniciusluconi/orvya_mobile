import Foundation

public enum AccessProfile: String, Codable, Sendable, CaseIterable {
    case collaborator = "COLLABORATOR"
    case supervisedLawyer = "SUPERVISED_LAWYER"
    case autonomousLawyer = "AUTONOMOUS_LAWYER"
    case coordinator = "COORDINATOR"

    public var label: String {
        switch self {
        case .collaborator: "Colaborador"
        case .supervisedLawyer: "Advogado supervisionado"
        case .autonomousLawyer: "Advogado com autonomia"
        case .coordinator: "Coordenador"
        }
    }
}

public enum PlatformRole: String, Codable, Sendable {
    case none = "NONE", support = "SUPPORT", superAdmin = "SUPER_ADMIN"
}

/// Vínculo da pessoa com o escritório atual (matriz de permissões do `@orvya/shared`).
public struct MemberContext: Codable, Sendable, Equatable {
    public let userId: String
    public let profile: AccessProfile
    public let isAdmin: Bool
    public let canAccessFinancial: Bool
    public let canAccessHonoraries: Bool
    public let teamIds: [String]?

    public init(userId: String, profile: AccessProfile, isAdmin: Bool, canAccessFinancial: Bool, canAccessHonoraries: Bool, teamIds: [String]?) {
        self.userId = userId
        self.profile = profile
        self.isAdmin = isAdmin
        self.canAccessFinancial = canAccessFinancial
        self.canAccessHonoraries = canAccessHonoraries
        self.teamIds = teamIds
    }
}

public struct Me: Decodable, Sendable, Equatable {
    public struct User: Decodable, Sendable, Equatable {
        public let id: String
        public let name: String
        public let nickname: String?
        public let email: String
        public let welcomeOabPending: Bool?
        public let platformRole: PlatformRole
        public let platformAreas: [String]
        public let isPrimarySuperAdmin: Bool
        public let hasPhoto: Bool
        public let hasPassword: Bool?
        public let phone: String?
        public let phoneVerifiedAt: Date?
        public let google: GoogleLink?
        /// ID Apple ligado (Iniciar sessão com a Apple). O e-mail pode ser o de retransmissão privada da Apple.
        public let apple: GoogleLink?

        public var displayName: String { (nickname?.isEmpty == false ? nickname : nil) ?? name }
    }

    /// Conta externa ligada ao usuário (Google ou ID Apple): e-mail informado pelo provedor e data do vínculo.
    public struct GoogleLink: Decodable, Sendable, Equatable {
        public let email: String?
        public let linkedAt: Date?
    }

    public struct Tenant: Decodable, Sendable, Equatable {
        public let id: String
        public let name: String
        public let status: String?
        public let trialEndsAt: Date?
        public let trialDaysLeft: Int?
        public let readOnly: Bool
        public let subscriptionStatus: String?
    }

    public struct MembershipSummary: Decodable, Sendable, Equatable, Identifiable {
        public let tenantId: String
        public let tenantName: String
        public let tenantStatus: String
        public var id: String { tenantId }
    }

    public struct Impersonation: Decodable, Sendable, Equatable {
        public let by: String
        public let mode: String
        public let endsAt: Date?
        public let reason: String?
    }

    public struct Plan: Decodable, Sendable, Equatable {
        public struct Limits: Decodable, Sendable, Equatable {
            public let planCode: String?
            public let planName: String?
            public let features: [String: Bool]?
            public let maxUsers: Double?
            public let monitoredLawsuits: Double?
            public let publicationNames: Double?
        }

        public struct Usage: Decodable, Sendable, Equatable {
            public let suspendedMonitorings: Int?
            public let users: Int
            public let monitoredLawsuits: Int
            public let publicationNames: Int
        }

        public let limits: Limits
        public let usage: Usage
    }

    public struct Preferences: Decodable, Sendable, Equatable {
        public let timezone: String?
        public let notificationPrefs: JSONValue?
        public let widgetsConfig: [String: Bool]?
        public let icalToken: String?
    }

    public let sessionKind: String
    public let user: User
    public let tenant: Tenant?
    public let membership: MemberContext?
    public let memberships: [MembershipSummary]
    public let impersonation: Impersonation?
    public let plan: Plan?
    public let features: [String: Bool]
    public let appVersion: String?
    public let preferences: Preferences?

    public var isPortal: Bool { sessionKind == "PORTAL" }

    /// A mesma identidade do `identityOf` do web, enviada em `X-Orvya-Context`.
    public var contextIdentity: String {
        let parts: [JSONValue] = [
            .string(user.id),
            tenant.map { .string($0.id) } ?? .null,
            .string(sessionKind),
            impersonation.map { .string($0.mode) } ?? .null,
        ]
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        let data = (try? encoder.encode(parts)) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    /// Como `perms.feature` do web: ausente vale incluída (`!== false`).
    public func feature(_ key: String) -> Bool { features[key] != false }

    /// Chaves que só valem quando o servidor manda `true` (chat de suporte, Atendimento, aceite do WhatsApp).
    public func flag(_ key: String) -> Bool { features[key] == true }

    /// Fuso das preferências (padrão do Orvya: America/Sao_Paulo).
    public var timeZone: TimeZone {
        preferences?.timezone.flatMap(TimeZone.init(identifier:)) ?? .saoPaulo
    }

    /// Escritório em modo somente leitura (teste encerrado, suspenso ou cancelado).
    public var isReadOnly: Bool { tenant?.readOnly == true || impersonation?.mode == "READ_ONLY" }
}
