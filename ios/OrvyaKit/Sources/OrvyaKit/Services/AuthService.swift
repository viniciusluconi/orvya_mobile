import Foundation

public struct LoginResult: Decodable, Sendable {
    /// Destino que a web abriria: `/app/workspace`, `/portal` ou `/superadmin`.
    public let redirectTo: String?
}

public struct ResetChallenge: Decodable, Sendable, Equatable {
    public let token: String
    public let expiresAt: Date?
    public let resendAt: Date?
}

public struct SignupChallenge: Decodable, Sendable, Equatable {
    public let token: String
    public let email: String?
    public let phone: String?
    public let expiresAt: Date?
    public let resendAt: Date?
}

public struct InviteInfo: Decodable, Sendable, Equatable {
    public let email: String
    public let name: String?
    public let tenantName: String
    public let hasPassword: Bool
    public let requiresGoogle: Bool
    public let portal: Bool
}

public struct SessionInfo: Decodable, Sendable, Identifiable, Equatable {
    public let id: String
    public let ip: String?
    public let userAgent: String?
    public let createdAt: Date?
    public let lastSeenAt: Date?
    public let current: Bool
}

public struct SignupRequest: Encodable, Sendable {
    public struct Attribution: Encodable, Sendable {
        public var sources: [String]
        public var other: String
        public init(sources: [String], other: String = "") {
            self.sources = sources
            self.other = other
        }
    }

    public var officeName: String?
    public var name: String
    public var email: String
    public var phone: String
    public var password: String
    public var attribution: Attribution?
    /// Origem do acesso: o app identifica o canal do cadastro.
    public var origin: [String: String]?

    public init(officeName: String?, name: String, email: String, phone: String, password: String, attribution: Attribution?) {
        self.officeName = officeName
        self.name = name
        self.email = email
        self.phone = phone
        self.password = password
        self.attribution = attribution
        origin = ["utm_source": "ios-app"]
    }

    /// Opções de "Como conheceu o Orvya" (SIGNUP_SOURCE_LABELS).
    public static let sources: [(code: String, label: String)] = [
        ("GOOGLE", "Pesquisa no Google"), ("INSTAGRAM", "Instagram"), ("FACEBOOK", "Facebook"), ("YOUTUBE", "YouTube"),
        ("LINKEDIN", "LinkedIn"), ("REFERRAL", "Indicação de amigos ou colegas"), ("WHATSAPP", "WhatsApp"),
        ("ADS", "Anúncios na internet"), ("EVENTS", "Eventos jurídicos"), ("OTHER", "Outros"),
    ]
}

/// Autenticação e sessão (`backend/app/Modules/Auth`).
public struct AuthService: Sendable {
    public let client: APIClient

    public init(client: APIClient) { self.client = client }

    public func me() async throws -> Me {
        try await client.send(.get("/auth/me"))
    }

    public func login(email: String, password: String, remember: Bool = true) async throws -> LoginResult {
        struct Body: Encodable { let email: String; let password: String; let remember: Bool }
        return try await client.send(.post("/auth/login", Body(email: email.trimmingCharacters(in: .whitespaces), password: password, remember: remember)))
    }

    /// Encerra a sessão no servidor (revoga e remove os aparelhos de push dela) e limpa o Keychain.
    public func logout() async {
        try? await client.execute(.post("/auth/logout"))
        await client.resetSession()
    }

    public func forgotPassword(email: String) async throws -> ResetChallenge {
        struct Body: Encodable { let email: String }
        return try await client.send(.post("/auth/forgot-password", Body(email: email.trimmingCharacters(in: .whitespaces))))
    }

    public func resetPassword(token: String, code: String, password: String) async throws {
        struct Body: Encodable { let token: String; let code: String; let password: String }
        try await client.execute(.post("/auth/reset-password/code", Body(token: token, code: code, password: password)))
    }

    /// Redefinição pelo link do e-mail (token longo).
    public func resetPassword(linkToken: String, password: String) async throws {
        struct Body: Encodable { let token: String; let password: String }
        try await client.execute(.post("/auth/reset-password", Body(token: linkToken, password: password)))
    }

    public func signup(_ request: SignupRequest) async throws -> SignupChallenge {
        try await client.send(.post("/auth/signup", request))
    }

    public func verifySignup(token: String, code: String) async throws -> LoginResult {
        struct Body: Encodable { let token: String; let code: String }
        return try await client.send(.post("/auth/signup/verify", Body(token: token, code: code)))
    }

    public func resendSignup(token: String, email: String? = nil, phone: String? = nil) async throws -> SignupChallenge {
        struct Body: Encodable { let token: String; let email: String?; let phone: String? }
        return try await client.send(.post("/auth/signup/resend", Body(token: token, email: email, phone: phone)))
    }

    public func inviteInfo(token: String) async throws -> InviteInfo {
        let escaped = token.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? token
        return try await client.send(.get("/auth/invite/\(escaped)"))
    }

    public func acceptInvite(token: String, name: String, password: String) async throws -> LoginResult {
        struct Body: Encodable { let token: String; let name: String; let password: String }
        return try await client.send(.post("/auth/accept-invite", Body(token: token, name: name, password: password)))
    }

    public func changePassword(current: String, new: String, confirm: String) async throws {
        struct Body: Encodable { let currentPassword: String; let newPassword: String; let confirm: String }
        try await client.execute(.put("/auth/password", Body(currentPassword: current, newPassword: new, confirm: confirm)))
    }

    public func updatePhone(_ phone: String) async throws {
        struct Body: Encodable { let phone: String }
        try await client.execute(.put("/auth/phone", Body(phone: phone)))
    }

    public func switchTenant(_ tenantId: String) async throws {
        struct Body: Encodable { let tenantId: String }
        try await client.execute(.post("/auth/switch-tenant", Body(tenantId: tenantId)))
    }

    public func sessions() async throws -> [SessionInfo] {
        try await client.send(.get("/auth/sessions"))
    }

    public func revokeSession(id: String) async throws {
        try await client.execute(.delete("/auth/sessions/\(id)"))
    }
}
