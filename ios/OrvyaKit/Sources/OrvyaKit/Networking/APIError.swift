import Foundation

/// Erro de campo do envelope da API (`details.fieldErrors`).
public struct FieldError: Codable, Sendable, Equatable {
    public let path: String
    public let message: String
}

/// Erros do app, a partir do envelope único da API (`{ "error": { code, message, details, requestId } }`).
public enum APIError: Error, Sendable, Equatable {
    /// Resposta de erro do servidor com o envelope da API (ou o 413 do nginx, sem envelope).
    case server(status: Int, code: String, message: String, fieldErrors: [FieldError], requestId: String?)
    /// Sem conexão ou falha de transporte (DNS, TLS, tempo esgotado).
    case network(message: String)
    /// Resposta inesperada (JSON que não decodifica).
    case decoding(message: String)
    /// Operação cancelada (troca de conta ou de escritório no meio do pedido).
    case cancelled

    public static let genericMessage = "Não foi possível concluir a operação. Tente novamente."
    public static let networkMessage = "Sem conexão com o servidor. Verifique sua internet e tente novamente."
    public static let unavailableMessage = "O servidor está indisponível no momento. Tente novamente em instantes."
    public static let validationMessage = "Revise os campos indicados"
    public static let uploadTooLargeMessage = "O envio ultrapassa o limite de 29 MB. Envie menos arquivos por vez ou reduza o tamanho deles."

    public var status: Int? {
        if case let .server(status, _, _, _, _) = self { return status }
        return nil
    }

    public var code: String? {
        if case let .server(_, code, _, _, _) = self { return code }
        return nil
    }

    /// Mensagem amigável, como `errorMessage` do app web.
    public var userMessage: String {
        switch self {
        case let .server(status, code, message, _, _):
            if code == "HTTP_ERROR", (502...504).contains(status) { return Self.unavailableMessage }
            return message.isEmpty ? Self.genericMessage : message
        case .network:
            return Self.networkMessage
        case .decoding:
            return Self.genericMessage
        case .cancelled:
            return "Operação cancelada."
        }
    }

    /// Erros de campo por caminho (`path` do Zod/PHP, ex. `email` ou `parties.0.name`).
    public var fieldMessages: [String: String] {
        guard case let .server(_, _, _, fields, _) = self else { return [:] }
        var out: [String: String] = [:]
        for f in fields where out[f.path] == nil { out[f.path] = f.message }
        return out
    }

    public var isUnauthenticated: Bool { code == "UNAUTHENTICATED" || (status == 401 && code != "INVALID_CREDENTIALS") }
    public var isForbidden: Bool { status == 403 && code != "CSRF_INVALID" }
    public var isNotFound: Bool { status == 404 }
    public var isNetwork: Bool { if case .network = self { return true }; return false }
    public var isReadOnly: Bool { code == "TENANT_READ_ONLY" || code == "IMPERSONATION_READ_ONLY" }
    public var isPlanLimit: Bool { code == "PLAN_LIMIT_REACHED" || code == "FEATURE_DISABLED" }
}

extension APIError: LocalizedError {
    public var errorDescription: String? { userMessage }
}

struct ErrorEnvelope: Decodable {
    struct Body: Decodable {
        let code: String?
        let message: String?
        let details: Details?
        let requestId: String?
    }

    struct Details: Decodable {
        let fieldErrors: [FieldError]?
        /// Lista de erros sem esquema fixo (motor de cálculos).
        let errors: JSONValue?
    }

    let error: Body?
}
