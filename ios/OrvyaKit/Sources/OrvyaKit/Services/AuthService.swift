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

/// Cadastro pendente: o código de seis dígitos foi enviado ao e-mail e vale até `expiresAt`.
public struct SignupChallenge: Decodable, Sendable, Equatable, Hashable {
    public let token: String
    public let email: String?
    public let phone: String?
    public let expiresAt: Date?
    public let resendAt: Date?
}

/// Cadastro do escritório pelo app (`POST /auth/signup`): nome, e-mail, celular (opcional) e senha. A origem marca o
/// canal, para o cadastro feito no iPhone aparecer como tal nos relatórios de aquisição.
public struct SignupRequest: Encodable, Sendable, Equatable {
    public let name: String
    public let email: String
    /// Só os dígitos; `nil` sem celular, e então a chave não vai no corpo (`phone` vazio ou nulo o servidor recusa).
    public let phone: String?
    public let password: String
    public let officeName: String?
    public let origin: [String: String]

    public init(name: String, email: String, phone: String, password: String, officeName: String? = nil) {
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.email = Self.normalizedEmail(email)
        self.phone = Self.optionalPhone(phone)
        self.password = password
        let office = officeName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.officeName = office.isEmpty ? nil : office
        origin = ["utm_source": "ios-app"]
    }

    /// Senha mínima do servidor (`Password::PASSWORD_MIN_LENGTH`).
    public static let minimumPasswordLength = 6

    /// Celular opcional no cadastro (12/2026): os dígitos digitados, ou `nil` quando não há nenhum.
    public static func optionalPhone(_ value: String) -> String? {
        let digits = ProfileRules.mobileDigits(value)
        return digits.isEmpty ? nil : digits
    }

    /// O celular só segura o envio quando foi preenchido: vazio passa; preenchido, pede ao menos os 10 dígitos de antes
    /// (o formato completo, com DDD e nono dígito, o servidor confere e responde no campo `phone`).
    public static func isAcceptablePhone(_ value: String) -> Bool {
        guard let digits = optionalPhone(value) else { return true }
        return digits.count >= 10
    }

    public static func normalizedEmail(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// E-mail com cara de e-mail (algo@dominio.tld, sem espaços), para liberar o "Continuar". A validação de verdade é a
    /// do servidor, que responde no campo `email`.
    public static func isPlausibleEmail(_ value: String) -> Bool {
        let email = normalizedEmail(value)
        guard !email.contains(where: \.isWhitespace) else { return false }
        let parts = email.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty else { return false }
        let domain = parts[1].split(separator: ".", omittingEmptySubsequences: false)
        return domain.count >= 2 && domain.allSatisfy { !$0.isEmpty }
    }

}

/// Provedor do cadastro e do login social no app.
public enum SignupProvider: String, Sendable, Hashable {
    case google, apple
}

/// "Continuar com o Google/Apple" no app (`POST /auth/{google,apple}/app/signup/start`): a conta já ligada entra (sessão
/// aberta nesta resposta, com `redirectTo`); sem conta, `signup` traz a identidade cifrada para a última etapa.
public struct ProviderSignupStart: Decodable, Sendable, Equatable {
    public struct Pending: Decodable, Sendable, Equatable, Hashable {
        /// Identidade verificada e cifrada pelo servidor (vale 30 minutos), devolvida na última etapa.
        public let token: String
        public let email: String
        public let name: String
    }

    public let redirectTo: String?
    public let signup: Pending?
}

/// Última etapa do cadastro com o Google ou a Apple no app: nome e celular (opcional), com a identidade de
/// `ProviderSignupStart`.
public struct ProviderSignupRequest: Encodable, Sendable, Equatable {
    public let signupToken: String
    public let name: String
    /// Só os dígitos; `nil` sem celular, e então a chave não vai no corpo.
    public let phone: String?
    public let origin: [String: String]

    public init(signupToken: String, name: String, phone: String) {
        self.signupToken = signupToken
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.phone = SignupRequest.optionalPhone(phone)
        origin = ["utm_source": "ios-app"]
    }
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

    /// Cadastro, passo 1: cria o cadastro pendente e envia o código de seis dígitos ao e-mail.
    public func signup(_ request: SignupRequest) async throws -> SignupChallenge {
        try await client.send(.post("/auth/signup", request))
    }

    /// Cadastro, passo 2: o código confirma o e-mail, cria o escritório e abre a sessão (cookies nesta resposta). O app
    /// pede a sessão longa (`remember`), como no login.
    public func verifySignup(token: String, code: String) async throws -> LoginResult {
        struct Body: Encodable { let token: String; let code: String; let remember: Bool }
        return try await client.send(.post("/auth/signup/verify", Body(token: token, code: code.filter(\.isNumber), remember: true)))
    }

    /// "Continuar com o Google": o ID token do cliente iOS entra na conta ligada ou começa o cadastro.
    public func googleAppSignupStart(idToken: String) async throws -> ProviderSignupStart {
        struct Body: Encodable { let idToken: String }
        return try await client.send(.post("/auth/google/app/signup/start", Body(idToken: idToken)))
    }

    /// "Continuar com a Apple": o identity token entra na conta ligada ou começa o cadastro. `name`: o nome que a Apple
    /// entrega só na primeira autorização.
    public func appleAppSignupStart(identityToken: String, name: String?) async throws -> ProviderSignupStart {
        struct Body: Encodable { let identityToken: String; let name: String? }
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        return try await client.send(.post("/auth/apple/app/signup/start", Body(identityToken: identityToken, name: trimmed?.isEmpty == false ? trimmed : nil)))
    }

    /// Última etapa do cadastro com o Google ou a Apple: cria o escritório e abre a sessão longa (cookies nesta resposta).
    public func completeProviderSignup(_ provider: SignupProvider, _ request: ProviderSignupRequest) async throws -> LoginResult {
        try await client.send(.post("/auth/\(provider.rawValue)/app/signup", request))
    }

    /// Reenvia o código (o servidor controla a espera em `resendAt`).
    public func resendSignup(token: String) async throws -> SignupChallenge {
        struct Body: Encodable { let token: String }
        return try await client.send(.post("/auth/signup/resend", Body(token: token)))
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
