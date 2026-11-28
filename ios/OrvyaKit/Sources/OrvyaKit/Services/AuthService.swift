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

    /// Entrar com o Google no app: troca o código de uso único do retorno (`orvya://auth/google?code=`) pela sessão,
    /// provando o verificador PKCE do próprio app. Os cookies da sessão chegam nesta resposta.
    public func googleAppExchange(code: String, verifier: String) async throws -> LoginResult {
        struct Body: Encodable { let code: String; let verifier: String }
        return try await client.send(.post("/auth/google/app/exchange", Body(code: code, verifier: verifier)))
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
