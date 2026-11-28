import Foundation

/// Opção dos autocompletes (`GET /suggest?type=&q=&limit=`).
public struct SuggestOption: Decodable, Sendable, Identifiable, Hashable {
    public let id: String
    public let label: String
    public let sublabel: String?
    public let kind: String?
    public let isClient: Bool?
    public let oppositeId: String?
    public let code: String?

    public init(id: String, label: String, sublabel: String? = nil, kind: String? = nil) {
        self.id = id
        self.label = label
        self.sublabel = sublabel
        self.kind = kind
        isClient = nil
        oppositeId = nil
        code = nil
    }
}

/// Tipos aceitos por `/suggest` (SuggestService do backend).
public enum SuggestType: String, Sendable {
    case contact, client, matter, lawsuit, consultation
    case matterOrConsultation = "matter-or-consultation"
    case user, responsible, team
    case stakeholderRole = "stakeholder-role"
    case court, folder
    case actionType = "action-type"
}

public struct MemberLookup: Decodable, Sendable, Identifiable, Hashable {
    public let userId: String
    public let name: String
    public let email: String?
    public let profile: AccessProfile?
    public let isAdmin: Bool?
    public let status: String?
    public var id: String { userId }
}

public struct TeamLookup: Decodable, Sendable, Identifiable, Hashable {
    public let id: String
    public let name: String
    public let memberIds: [String]
}

/// Consultas de apoio compartilhadas pelos módulos (módulo Search do backend).
public struct LookupService: Sendable {
    public let client: APIClient

    public init(client: APIClient) { self.client = client }

    public func suggest(_ type: SuggestType, query: String, limit: Int = 10) async throws -> [SuggestOption] {
        var q = Query()
        q.add("type", type.rawValue)
        q.add("q", query)
        q.add("limit", limit)
        return try await client.send(.get("/suggest", query: q.items))
    }

    public func members() async throws -> [MemberLookup] {
        try await client.send(.get("/lookups/members"))
    }

    public func teams() async throws -> [TeamLookup] {
        try await client.send(.get("/lookups/teams"))
    }

    /// Cria um papel de parte (ex. "Assistente técnico") pelo autocomplete.
    public func createStakeholderRole(name: String) async throws -> SuggestOption {
        struct Body: Encodable { let name: String }
        return try await client.send(.post("/stakeholder-roles", Body(name: name)))
    }
}
