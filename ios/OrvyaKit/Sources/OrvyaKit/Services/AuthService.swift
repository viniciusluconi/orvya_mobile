import Foundation

public struct LoginResult: Decodable, Sendable {
    /// Destino que a web abriria: `/app/workspace`, `/portal` ou `/superadmin`.
    public let redirectTo: String?
}

/// Início do login com Google no app: client ID do cliente iOS e nonce de uso único emitido pelo servidor.
public struct GoogleAppStart: Decodable, Sendable, Equatable {
    public let clientId: String
    public let nonce: String
}

/// Início do Iniciar sessão com a Apple: nonce de uso único emitido pelo servidor (login e vínculo).
public struct AppleAppStart: Decodable, Sendable, Equatable {
    public let nonce: String
    public let clientId: String?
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

    /// Entrar com o Google no app, passo 1: o servidor devolve o client ID iOS e um nonce de uso único.
    public func googleAppStart() async throws -> GoogleAppStart {
        try await client.send(.post("/auth/google/app/start"))
    }

    /// Iniciar sessão com a Apple, passo 1: nonce de uso único para o pedido ao ID Apple.
    public func appleAppStart() async throws -> AppleAppStart {
        try await client.send(.post("/auth/apple/app/start"))
    }

    /// Passo 2: o identity token da Apple de uma conta já ligada vira a sessão (cookies nesta resposta).
    public func appleAppSignIn(identityToken: String) async throws -> LoginResult {
        struct Body: Encodable { let identityToken: String }
        return try await client.send(.post("/auth/apple/app/token", Body(identityToken: identityToken)))
    }

    /// Passo 2: o ID token que o Google emitiu para o cliente iOS vira a sessão (cookies nesta resposta).
    public func googleAppSignIn(idToken: String) async throws -> LoginResult {
        struct Body: Encodable { let idToken: String }
        return try await client.send(.post("/auth/google/app/token", Body(idToken: idToken)))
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
