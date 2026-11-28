import Foundation

public enum HTTPMethod: String, Sendable {
    case get = "GET", post = "POST", put = "PUT", patch = "PATCH", delete = "DELETE"
}

/// Corpo de um pedido.
public enum RequestBody: Sendable {
    case none
    case json(Data)
    case multipart(MultipartForm)

    public static func encode<T: Encodable>(_ value: T) -> RequestBody {
        // Falhar aqui é erro de programação (modelo não codificável); mantém o pedido com objeto vazio.
        .json((try? OrvyaJSON.encoder().encode(value)) ?? Data("{}".utf8))
    }

    public static var emptyObject: RequestBody { .json(Data("{}".utf8)) }
}

/// Um pedido à API `/api/v1`, montado pelos serviços de cada módulo.
public struct Endpoint: Sendable {
    public var method: HTTPMethod
    public var path: String
    public var query: [URLQueryItem]
    public var body: RequestBody
    public var headers: [String: String]
    /// Envia `X-Orvya-Context` (identidade da sessão/escritório). Só os fluxos públicos de autenticação dispensam.
    public var contextual: Bool

    public init(_ method: HTTPMethod, _ path: String, query: [URLQueryItem] = [], body: RequestBody = .none,
                headers: [String: String] = [:], contextual: Bool? = nil) {
        self.method = method
        self.path = path.hasPrefix("/") ? path : "/" + path
        self.query = query
        // Os POST/PUT/PATCH da API sempre levam um objeto JSON (como o `api.post(path, body ?? {})` do web).
        if case .none = body, method != .get, method != .delete { self.body = .emptyObject } else { self.body = body }
        self.headers = headers
        self.contextual = contextual ?? Endpoint.isContextual(self.path)
    }

    public static func get(_ path: String, query: [URLQueryItem] = []) -> Endpoint { Endpoint(.get, path, query: query) }
    public static func delete(_ path: String) -> Endpoint { Endpoint(.delete, path) }
    public static func post<B: Encodable>(_ path: String, _ body: B) -> Endpoint { Endpoint(.post, path, body: .encode(body)) }
    public static func put<B: Encodable>(_ path: String, _ body: B) -> Endpoint { Endpoint(.put, path, body: .encode(body)) }
    public static func patch<B: Encodable>(_ path: String, _ body: B) -> Endpoint { Endpoint(.patch, path, body: .encode(body)) }
    public static func post(_ path: String) -> Endpoint { Endpoint(.post, path) }

    /// Mesma regra do `request` do web (`lib/api.ts`).
    static func isContextual(_ path: String) -> Bool {
        let publicAuth = ["/auth/me", "/auth/csrf", "/auth/login", "/auth/signup", "/auth/forgot-password", "/auth/reset-password",
                          "/auth/invite", "/auth/accept-invite", "/auth/google/identity", "/auth/google/callback",
                          "/auth/google/start", "/auth/google/signup"]
        if publicAuth.contains(where: { path == $0 || path.hasPrefix($0 + "/") }) { return false }
        if path.hasPrefix("/public/") || path.hasPrefix("/install") || path == "/plans" || path == "/version" { return false }
        return true
    }
}

/// Montagem de query string como o `qs` do web: ignora vazios e repete chaves de listas.
public struct Query {
    public private(set) var items: [URLQueryItem] = []

    public init() {}

    public mutating func add(_ name: String, _ value: String?) {
        guard let value, !value.isEmpty else { return }
        items.append(URLQueryItem(name: name, value: value))
    }

    public mutating func add(_ name: String, _ value: Int?) { add(name, value.map(String.init)) }
    public mutating func add(_ name: String, _ value: Bool?) { add(name, value.map { $0 ? "true" : "false" }) }
    public mutating func add(_ name: String, _ value: LocalDate?) { add(name, value?.iso) }
    public mutating func add(_ name: String, _ values: [String]) { values.forEach { add(name, $0) } }
}

/// Página por cursor (`{ items, nextCursor, total? }`), padrão das listas do escritório.
public struct Page<T: Decodable & Sendable>: Decodable, Sendable {
    public let items: [T]
    public let nextCursor: String?
    public let total: Int?

    public init(items: [T], nextCursor: String?, total: Int?) {
        self.items = items
        self.nextCursor = nextCursor
        self.total = total
    }
}

/// Página numerada (`{ data, page, pageSize, total }`), usada no Super Admin e em listas administrativas.
public struct NumberedPage<T: Decodable & Sendable>: Decodable, Sendable {
    public let data: [T]
    public let page: Int
    public let pageSize: Int
    public let total: Int

    public var hasMore: Bool { page * pageSize < total }
}

/// Arquivo baixado da API (PDF, XLSX, DOCX, anexos).
public struct DownloadedFile: Sendable {
    public let data: Data
    public let fileName: String
    public let mimeType: String

    public var isPDF: Bool { data.prefix(1024).range(of: Data("%PDF-".utf8)) != nil }
}
