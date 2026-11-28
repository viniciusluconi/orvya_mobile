import Foundation

/// Exclusão da própria conta (`GET/POST /me/account-deletion`).
public struct AccountDeletionPreview: Decodable, Sendable, Equatable {
    public enum Mode: String, Decodable, Sendable {
        /// A conta sai na hora.
        case immediate = "IMMEDIATE"
        /// Titular de escritório: o pedido vai ao suporte, que conclui em até 15 dias.
        case request = "REQUEST"
        /// Precisa de uma providência antes (outro administrador/coordenador) ou é conta da plataforma.
        case blocked = "BLOCKED"
    }

    public struct Reason: Decodable, Sendable, Equatable {
        public let code: String
        public let message: String
        public let tenantId: String?
        public let tenantName: String?
    }

    public struct Office: Decodable, Sendable, Equatable {
        public let id: String
        public let name: String
    }

    public let mode: Mode
    public let reasons: [Reason]
    public let ownedOffices: [Office]
    public let requiresPassword: Bool
}

public struct AccountDeletionResult: Decodable, Sendable, Equatable {
    /// `DELETED` ou `REQUESTED`.
    public let status: String
}

public struct AccountDeletionService: Sendable {
    public let client: APIClient

    public init(client: APIClient) { self.client = client }

    public func preview() async throws -> AccountDeletionPreview {
        try await client.send(.get("/me/account-deletion"))
    }

    public func execute(password: String?, confirmEmail: String?, reason: String?) async throws -> AccountDeletionResult {
        struct Body: Encodable { let password: String?; let confirmEmail: String?; let reason: String? }
        return try await client.send(.post("/me/account-deletion", Body(password: password, confirmEmail: confirmEmail, reason: reason)))
    }
}
