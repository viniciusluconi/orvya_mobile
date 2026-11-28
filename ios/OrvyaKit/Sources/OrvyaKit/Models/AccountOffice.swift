import Foundation

// Configurações do escritório (`backend/app/Modules/Office`, tabelas e feriados de `Activities`, IA de `AiAnalysis`).

public struct OfficeAddress: Codable, Sendable, Equatable, Hashable {
    public var type: String?
    public var zipCode: String?
    public var street: String?
    public var number: String?
    public var district: String?
    public var complement: String?
    public var city: String?
    public var state: String?
    public var country: String?

    public init(type: String? = "BUSINESS", zipCode: String? = nil, street: String? = nil, number: String? = nil, district: String? = nil,
                complement: String? = nil, city: String? = nil, state: String? = nil, country: String? = "Brasil") {
        self.type = type
        self.zipCode = zipCode
        self.street = street
        self.number = number
        self.district = district
        self.complement = complement
        self.city = city
        self.state = state
        self.country = country
    }

    /// "Rua X, 10 - sala 2 · Centro · Cascavel/PR · CEP 85800-000", como o web.
    public var summary: String? {
        guard let street, !street.isEmpty else { return nil }
        var first = street
        if let number, !number.isEmpty { first += ", \(number)" }
        if let complement, !complement.isEmpty { first += " - \(complement)" }
        let place = [city, state].compactMap { $0?.nilIfBlank }.joined(separator: "/")
        return [first, district?.nilIfBlank, place.nilIfBlank, zipCode?.nilIfBlank.map { "CEP \($0)" }].compactMap { $0 }.joined(separator: " · ")
    }
}

/// `GET /office` (dados do `Tenant` + `hasLogo`).
public struct OfficeData: Decodable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let document: String?
    public let oabNumber: String?
    public let ccm: String?
    public let email: String?
    public let phone: String?
    public let website: String?
    public let address: OfficeAddress?
    public let practiceAreas: [String]?
    public let deadlineRecessSuspension: Bool?
    public let hasLogo: Bool?
    public let timezone: String?
    public let status: String?
}

/// `PUT /office`. Campos ausentes viram nulos no servidor (`$input[...] ?? null`).
public struct OfficeUpdate: Encodable, Sendable, Equatable {
    public var name: String
    public var document: String?
    public var oabNumber: String?
    public var ccm: String?
    public var email: String?
    public var phone: String?
    public var website: String?
    public var address: OfficeAddress?
    public var practiceAreas: [String]
    public var deadlineRecessSuspension: Bool?

    public init(name: String, document: String? = nil, oabNumber: String? = nil, ccm: String? = nil, email: String? = nil, phone: String? = nil,
                website: String? = nil, address: OfficeAddress? = nil, practiceAreas: [String] = [], deadlineRecessSuspension: Bool? = nil) {
        self.name = name
        self.document = document
        self.oabNumber = oabNumber
        self.ccm = ccm
        self.email = email
        self.phone = phone
        self.website = website
        self.address = address
        self.practiceAreas = practiceAreas
        self.deadlineRecessSuspension = deadlineRecessSuspension
    }

    /// Os mesmos dados do escritório, para gravar sem perder nada.
    public init(_ o: OfficeData) {
        self.init(name: o.name, document: o.document, oabNumber: o.oabNumber, ccm: o.ccm, email: o.email, phone: o.phone, website: o.website,
                  address: o.address?.street?.nilIfBlank == nil ? nil : o.address, practiceAreas: o.practiceAreas ?? [], deadlineRecessSuspension: o.deadlineRecessSuspension)
    }

    /// Áreas de atuação digitadas separadas por vírgula (até 30).
    public static func areas(from text: String) -> [String] {
        Array(text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.prefix(30))
    }
}

/// Limites do plano (`PlanLimitsService::limits`).
public struct PlanLimitsInfo: Decodable, Sendable, Equatable {
    public let planCode: String?
    public let planName: String?
    public let features: [String: JSONValue]?
    public let maxUsers: Double?
    public let monitoredLawsuits: Double?
    public let publicationNames: Double?
}

/// Uso atual (`PlanLimitsService::usage`).
public struct PlanUsageInfo: Decodable, Sendable, Equatable {
    public let users: Int
    public let monitoredLawsuits: Int
    public let suspendedMonitorings: Int?
    public let publicationNames: Int
}

/// `GET /office/usage`.
public struct OfficeUsage: Decodable, Sendable, Equatable {
    public struct Seats: Decodable, Sendable, Equatable {
        public let max: Double
        public let used: Int
        public let available: Double

        public var hasAvailable: Bool { available > 0 }
    }

    public let limits: PlanLimitsInfo
    public let usage: PlanUsageInfo
    public let seats: Seats
}

public enum MemberStatus: String, Sendable, CaseIterable {
    case active = "ACTIVE", invited = "INVITED", inactive = "INACTIVE"

    public var label: String {
        switch self {
        case .active: "Ativo"
        case .invited: "Convite enviado"
        case .inactive: "Inativo"
        }
    }
}

/// Usuário do escritório ou cliente do portal (`MembersService::view`).
public struct OfficeMember: Decodable, Sendable, Equatable, Identifiable, Hashable {
    public let id: String
    public let userId: String
    public let name: String
    public let email: String
    public let profile: String
    public let isAdmin: Bool
    public let canAccessFinancial: Bool
    public let canAccessHonoraries: Bool
    public let status: String
    public let isCustomerPortal: Bool?
    public let contactId: String?
    public let inviteExpiresAt: Date?
    public let inviteCancelled: Bool?
    public let lastLoginAt: Date?
    public let createdAt: Date?
    public let isMe: Bool
    public let contactName: String?

    public var accessProfile: AccessProfile? { AccessProfile(rawValue: profile) }
    public var memberStatus: MemberStatus? { MemberStatus(rawValue: status) }
    public var cancelled: Bool { inviteCancelled == true }
    public var displayName: String { contactName ?? name }

    /// Admin · Financeiro · Honorários (o financeiro inclui os honorários).
    public var extraAccess: String {
        [isAdmin ? "Admin" : nil, canAccessFinancial ? "Financeiro" : nil, (canAccessHonoraries || canAccessFinancial) ? "Honorários" : nil]
            .compactMap { $0 }.joined(separator: " · ")
    }

    // Ações disponíveis, como os botões da tabela do web.
    public var canResend: Bool { status == "INVITED" || cancelled }
    public var canDeactivate: Bool { !isMe && status != "INACTIVE" }
    public var canReactivate: Bool { status == "INACTIVE" && !cancelled }
    public var canDelete: Bool { !isMe }

    public func inviteExpired(now: Date = Date()) -> Bool { inviteExpiresAt.map { $0 < now } ?? false }
}

/// `POST /office/members`.
public struct MemberInvite: Encodable, Sendable, Equatable {
    public var name: String
    public var email: String
    public var profile: String
    public var isAdmin: Bool
    public var canAccessFinancial: Bool
    public var canAccessHonoraries: Bool

    public init(name: String, email: String, profile: AccessProfile, isAdmin: Bool, canAccessFinancial: Bool, canAccessHonoraries: Bool) {
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.email = email.trimmingCharacters(in: .whitespacesAndNewlines)
        self.profile = profile.rawValue
        // O perfil Colaborador não pode ser administrador.
        self.isAdmin = profile == .collaborator ? false : isAdmin
        self.canAccessFinancial = canAccessFinancial
        self.canAccessHonoraries = canAccessHonoraries
    }
}

/// `PATCH /office/members/{id}` (e o `status` de `/office/portal-clients/{id}`).
public struct MemberUpdate: Encodable, Sendable, Equatable {
    public var profile: String?
    public var isAdmin: Bool?
    public var canAccessFinancial: Bool?
    public var canAccessHonoraries: Bool?
    public var status: String?

    public init(profile: AccessProfile? = nil, isAdmin: Bool? = nil, canAccessFinancial: Bool? = nil, canAccessHonoraries: Bool? = nil, status: MemberStatus? = nil) {
        self.profile = profile?.rawValue
        self.isAdmin = profile == .collaborator ? false : isAdmin
        self.canAccessFinancial = canAccessFinancial
        self.canAccessHonoraries = canAccessHonoraries
        self.status = status?.rawValue
    }
}

/// Painel explicativo dos perfis de acesso (`admin/profiles.ts`).
public struct AccessProfileInfo: Sendable {
    public let level: String
    public let usage: String
    public let can: [String]
    public let cannot: [String]

    public static func of(_ p: AccessProfile) -> AccessProfileInfo {
        switch p {
        case .collaborator:
            AccessProfileInfo(level: "Básico", usage: "Indicado para estagiários, secretários, administrativo/financeiro ou advogados com prazos e audiências sob total supervisão.",
                              can: ["Concluir tarefas e eventos dos quais é responsável", "Adicionar e editar tarefas e eventos criados por ele"],
                              cannot: ["Editar ou excluir informações, tarefas e eventos de outros usuários", "Ver e tratar publicações", "Adicionar ou editar prazos e audiências", "Ser administrador do sistema"])
        case .supervisedLawyer:
            AccessProfileInfo(level: "Intermediário", usage: "Indicado para escritórios com controle centralizado de prazos e audiências.",
                              can: ["Concluir tarefas e eventos em que é responsável ou envolvido", "Adicionar e editar tarefas e eventos criados por ele", "Adicionar, editar e concluir prazos e audiências criados por ele", "Ver e tratar publicações"],
                              cannot: ["Editar ou excluir informações, tarefas e eventos de outros usuários", "Concluir, editar e excluir prazos e audiências delegados a ele"])
        case .autonomousLawyer:
            AccessProfileInfo(level: "Avançado", usage: "Indicado para advogados com autonomia sobre seus prazos e audiências.",
                              can: ["Concluir tarefas e eventos em que é responsável ou envolvido", "Adicionar, editar e concluir tarefas e eventos criados por ele ou dos quais é responsável", "Adicionar prazos e audiências", "Concluir e editar prazos e audiências de que é responsável", "Ver e tratar publicações"],
                              cannot: ["Editar ou excluir informações, tarefas e eventos de outros usuários"])
        case .coordinator:
            AccessProfileInfo(level: "Total", usage: "Indicado para coordenadores de equipe, sócios e advogados com total autonomia.",
                              can: ["Adicionar, editar, excluir e concluir qualquer tarefa, evento, prazo e audiência", "Editar e excluir informações de outros usuários", "Ver e tratar publicações"],
                              cannot: [])
        }
    }
}

/// `GET /office/teams`.
public struct OfficeTeam: Decodable, Sendable, Equatable, Identifiable, Hashable {
    public struct Member: Decodable, Sendable, Equatable, Hashable {
        public let userId: String
        public let name: String
    }

    public let id: String
    public let name: String
    public let createdAt: Date?
    public let members: [Member]
}

/// `GET /office/security/sessions`: sessões de todos os membros.
public struct OfficeSession: Decodable, Sendable, Equatable, Identifiable {
    public let id: String
    public let userId: String
    public let userName: String?
    public let email: String?
    public let ip: String?
    public let userAgent: String?
    public let createdAt: Date?
    public let lastSeenAt: Date?
    public let current: Bool
}

/// Tipos das tabelas de títulos de atividade.
public enum TitleItemType: String, Sendable, CaseIterable, Identifiable {
    case task = "TASK", event = "EVENT", deadline = "DEADLINE", hearing = "HEARING"

    public var id: String { rawValue }

    /// Rótulo da tabela (plural).
    public var tableLabel: String {
        switch self {
        case .task: "Tarefas"
        case .event: "Eventos"
        case .deadline: "Prazos"
        case .hearing: "Audiências"
        }
    }

    public var singular: String {
        switch self {
        case .task: "Tarefa"
        case .event: "Evento"
        case .deadline: "Prazo"
        case .hearing: "Audiência"
        }
    }
}

/// Título de atividade (`ActivityTitleItem`).
public struct OfficeTitleItem: Decodable, Sendable, Equatable, Identifiable, Hashable {
    public let id: String
    public let type: String?
    public let name: String
    public let defaultDescription: String?
}

/// Feriado (`HolidaysService::list`). Os nacionais são calculados e não podem ser removidos.
public struct OfficeHoliday: Decodable, Sendable, Equatable, Identifiable, Hashable {
    public let id: String
    public let date: LocalDate
    public let name: String
    public let scope: String
    public let uf: String?
    public let city: String?
    public let isNational: Bool?

    public var national: Bool { isNational ?? false }
    public var place: String { [city, uf].compactMap { $0?.nilIfBlank }.joined(separator: "/") }

    public var scopeLabel: String { Self.scopeLabels[scope] ?? scope }

    public static let scopeLabels: [String: String] = ["NACIONAL": "Nacional", "FORENSE": "Forense", "MUNICIPAL": "Municipal", "ESTADUAL": "Estadual"]
    /// Abrangências que o escritório cadastra.
    public static let scopes: [(value: String, label: String)] = [("FORENSE", "Forense (tribunal ou comarca)"), ("MUNICIPAL", "Municipal"), ("ESTADUAL", "Estadual")]
}

/// `POST /holidays`.
public struct HolidayInput: Encodable, Sendable, Equatable {
    public var date: String
    public var name: String
    public var scope: String
    public var uf: String?
    public var city: String?

    public init(date: LocalDate, name: String, scope: String, uf: String?, city: String?) {
        self.date = date.iso
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.scope = scope
        self.uf = uf?.nilIfBlank
        self.city = city?.nilIfBlank
    }

    public func encode(to encoder: Encoder) throws {
        enum K: String, CodingKey { case date, name, scope, uf, city }
        var c = encoder.container(keyedBy: K.self)
        try c.encode(date, forKey: .date)
        try c.encode(name, forKey: .name)
        try c.encode(scope, forKey: .scope)
        try c.encode(uf, forKey: .uf)
        try c.encode(city, forKey: .city)
    }
}

/// `GET /office/ai-analysis`.
public struct OfficeAiSettings: Decodable, Sendable, Equatable {
    public let offered: Bool
    public let providers: [String]?

    /// "o provedor de IA contratado pelo Orvya (Anthropic)" ou a lista com "e".
    public var providerText: String {
        let list = (providers?.isEmpty == false ? providers : nil) ?? ["Anthropic"]
        if list.count == 1 { return "o provedor de IA contratado pelo Orvya (\(list[0]))" }
        return "os provedores de IA contratados pelo Orvya (\(list.dropLast().joined(separator: ", ")) e \(list[list.count - 1]))"
    }
}

/// `GET /office/ai-credits` (saldo, franquia, custos e extrato). A compra de pacotes não entra no iOS (App Review 3.1.1).
public struct OfficeAiCredits: Decodable, Sendable, Equatable {
    public struct Bucket: Decodable, Sendable, Equatable, Identifiable {
        public let id: String
        public let source: String
        public let sourceLabel: String
        public let amount: Int
        public let remaining: Int
        public let expiresAt: Date?
        public let note: String?
    }

    public struct Cost: Decodable, Sendable, Equatable, Identifiable {
        public let kind: String
        public let label: String
        public let base: Int
        public let perStep: Int?
        public let pageStep: Int?
        public let includedPages: Int?
        public var id: String { kind }

        /// "2 créditos" ou "2 créditos + 2 a cada 10 páginas além de 10".
        public var text: String {
            var s = OfficeAiCredits.credits(base)
            if let perStep, perStep > 0, let pageStep, pageStep > 0 {
                s += " + \(perStep) a cada \(pageStep) páginas"
                if let includedPages, includedPages > 0 { s += " além de \(includedPages)" }
            }
            return s
        }
    }

    public struct Movement: Decodable, Sendable, Equatable, Identifiable {
        public let id: String
        public let kind: String
        public let amount: Int
        public let balanceAfter: Int?
        public let source: String?
        public let analysisKind: String?
        public let taskLabel: String?
        public let note: String?
        public let userName: String?
        public let createdAt: Date

        public var kindLabel: String {
            ["GRANT": "Crédito", "DEBIT": "Uso", "REFUND": "Devolução", "EXPIRE": "Vencimento", "REVOKE": "Estorno"][kind] ?? kind
        }
    }

    public let active: Bool
    public let balance: Int?
    public let buckets: [Bucket]?
    public let monthly: Int?
    public let planName: String?
    public let renewsAt: Date?
    public let usedThisMonth: Int?
    public let costs: [Cost]?
    public let movements: [Movement]?

    public static func credits(_ n: Int) -> String { n == 1 ? "1 crédito" : "\(BR.integer(n)) créditos" }
}
