import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct APIConfiguration: Sendable {
    /// Origem do Orvya (ex. https://app.orvya.net). A API fica em `/api/v1`.
    public var baseURL: URL
    public var userAgent: String

    public init(baseURL: URL, userAgent: String = "Orvya-iOS") {
        self.baseURL = baseURL
        self.userAgent = userAgent
    }

    public var apiBase: URL { baseURL.appendingPathComponent("api/v1") }
}

/// Eventos da sessão que a interface precisa tratar.
public enum SessionEvent: Sendable, Equatable {
    /// O servidor recusou a sessão (expirada, revogada em outro aparelho, senha trocada).
    case unauthenticated
    /// A sessão mudou de escritório ou de identidade em outro lugar (`SESSION_CONTEXT_CHANGED`).
    case contextChanged
    case installRequired
    case maintenance(String)
}

/// Cliente da API `/api/v1` do Orvya: cookie de sessão guardado no Keychain, CSRF double-submit e o header de
/// identidade `X-Orvya-Context`, com o mesmo envelope de erro do app web.
public actor APIClient {
    public let configuration: APIConfiguration
    private let transport: HTTPTransport
    private let store: CredentialStore
    private var credentials: SessionCredentials
    private var contextIdentity: String?
    private var generation = 0
    private var csrfTask: Task<Void, Error>?
    private var eventHandler: (@Sendable (SessionEvent) -> Void)?

    public init(configuration: APIConfiguration, transport: HTTPTransport = URLSessionTransport(), store: CredentialStore) {
        self.configuration = configuration
        self.transport = transport
        self.store = store
        credentials = store.load()
    }

    public func setEventHandler(_ handler: (@Sendable (SessionEvent) -> Void)?) {
        eventHandler = handler
    }

    public var hasSession: Bool { credentials.sessionToken?.isEmpty == false }

    /// Identidade aceita pela interface (`[userId, tenantId, kind, impersonationMode]` em JSON).
    public func setContextIdentity(_ identity: String?) {
        if identity != contextIdentity { generation += 1 }
        contextIdentity = identity
    }

    public var currentIdentity: String? { contextIdentity }

    /// Descarta a sessão local (logout, conta trocada). Pedidos em andamento terminam como cancelados.
    public func resetSession() {
        generation += 1
        contextIdentity = nil
        credentials = .empty
        store.clear()
        csrfTask?.cancel()
        csrfTask = nil
    }

    // MARK: - Pedidos

    public func send<T: Decodable>(_ endpoint: Endpoint, as type: T.Type = T.self) async throws -> T {
        let (data, response) = try await perform(endpoint)
        if T.self == NoContent.self { return NoContent() as! T }
        if response.statusCode == 204 || data.isEmpty {
            if let empty = NoContent() as? T { return empty }
            throw APIError.decoding(message: "Resposta vazia")
        }
        do {
            return try OrvyaJSON.decoder().decode(T.self, from: data)
        } catch {
            throw APIError.decoding(message: "\(endpoint.method.rawValue) \(endpoint.path): \(error)")
        }
    }

    /// Pedido cuja resposta não interessa (204 ou JSON ignorado).
    public func execute(_ endpoint: Endpoint) async throws {
        _ = try await perform(endpoint)
    }

    /// Baixa um arquivo (PDF, XLSX, DOCX, anexos), com o nome do `Content-Disposition`.
    public func download(_ endpoint: Endpoint, fallbackName: String = "arquivo") async throws -> DownloadedFile {
        let (data, response) = try await perform(endpoint)
        let cd = response.value(forHTTPHeaderField: "Content-Disposition") ?? ""
        let mime = (response.value(forHTTPHeaderField: "Content-Type") ?? "application/octet-stream")
            .split(separator: ";").first.map { String($0).trimmingCharacters(in: .whitespaces) } ?? "application/octet-stream"
        return DownloadedFile(data: data, fileName: Self.fileName(fromContentDisposition: cd) ?? fallbackName, mimeType: mime)
    }

    static func fileName(fromContentDisposition cd: String) -> String? {
        if let r = cd.range(of: "filename*=UTF-8''") {
            let raw = cd[r.upperBound...].split(separator: ";").first.map(String.init) ?? ""
            if let decoded = raw.removingPercentEncoding, !decoded.isEmpty { return decoded }
        }
        if let r = cd.range(of: "filename=\"") {
            let rest = cd[r.upperBound...]
            if let end = rest.firstIndex(of: "\"") { return String(rest[..<end]) }
        }
        return nil
    }

    /// Resposta em linhas, à medida que chegam (eventos SSE do chat do Captain), com os mesmos cookies, CSRF e
    /// identidade dos demais pedidos. Erro antes de a resposta começar (sem permissão, teto do mês) vem como `APIError`.
    /// Cancelar quem lê encerra a conexão.
    public nonisolated func lines(_ endpoint: Endpoint) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try await self.streamLines(endpoint) { continuation.yield($0) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func streamLines(_ endpoint: Endpoint, csrfRetried: Bool = false, onLine: @escaping @Sendable (String) -> Void) async throws {
        if endpoint.method != .get { try await ensureCsrf() }
        let startedGeneration = generation
        let request = try buildRequest(endpoint)
        let response: HTTPURLResponse
        let body: Data
        do {
            (response, body) = try await transport.streamLines(request, onLine: onLine)
        } catch is CancellationError {
            throw APIError.cancelled
        } catch let error as URLError where error.code == .cancelled {
            throw APIError.cancelled
        } catch {
            throw APIError.network(message: String(describing: error))
        }
        guard startedGeneration == generation else { throw APIError.cancelled }
        let hadSession = hasSession
        absorbCookies(from: response)
        if (200..<300).contains(response.statusCode) { return }
        let error = Self.parseError(status: response.statusCode, data: body, response: response)
        if error.code == "CSRF_INVALID", !csrfRetried {
            credentials.csrfToken = nil
            store.save(credentials)
            return try await streamLines(endpoint, csrfRetried: true, onLine: onLine)
        }
        switch error.code {
        case "SESSION_CONTEXT_CHANGED": eventHandler?(.contextChanged)
        case "INSTALL_REQUIRED": eventHandler?(.installRequired)
        default:
            if error.isUnauthenticated, hadSession {
                credentials.sessionToken = nil
                store.save(credentials)
                eventHandler?(.unauthenticated)
            }
        }
        throw error
    }

    private func perform(_ endpoint: Endpoint, csrfRetried: Bool = false) async throws -> (Data, HTTPURLResponse) {
        if case let .multipart(form) = endpoint.body, form.payloadBytes > MultipartForm.maxTotalBytes {
            throw APIError.server(status: 413, code: "PAYLOAD_TOO_LARGE", message: APIError.uploadTooLargeMessage, fieldErrors: [], requestId: nil)
        }
        if endpoint.method != .get { try await ensureCsrf() }
        let startedGeneration = generation
        let request = try buildRequest(endpoint)
        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await transport.send(request)
        } catch is CancellationError {
            throw APIError.cancelled
        } catch let error as URLError where error.code == .cancelled {
            throw APIError.cancelled
        } catch {
            throw APIError.network(message: String(describing: error))
        }
        // Resposta de um contexto anterior (troca de conta/escritório) não pode repor dados nem encerrar a sessão nova.
        guard startedGeneration == generation else { throw APIError.cancelled }
        let hadSession = hasSession
        absorbCookies(from: response)
        if (200..<300).contains(response.statusCode) { return (data, response) }

        let error = Self.parseError(status: response.statusCode, data: data, response: response)
        if error.code == "CSRF_INVALID", !csrfRetried {
            // O servidor recusou antes de processar: renovar o token e repetir é seguro.
            credentials.csrfToken = nil
            store.save(credentials)
            return try await perform(endpoint, csrfRetried: true)
        }
        switch error.code {
        case "SESSION_CONTEXT_CHANGED": eventHandler?(.contextChanged)
        case "INSTALL_REQUIRED": eventHandler?(.installRequired)
        default:
            if error.isUnauthenticated, hadSession {
                credentials.sessionToken = nil
                store.save(credentials)
                eventHandler?(.unauthenticated)
            }
        }
        throw error
    }

    private func ensureCsrf() async throws {
        if credentials.csrfToken?.isEmpty == false { return }
        if let csrfTask { return try await csrfTask.value }
        // Mutações concorrentes compartilham a inicialização (como `ensureCsrf` do web).
        let task = Task { [weak self] in
            guard let self else { return }
            try await self.fetchCsrf()
        }
        csrfTask = task
        defer { csrfTask = nil }
        try await task.value
        if credentials.csrfToken?.isEmpty != false {
            throw APIError.server(status: 403, code: "CSRF_INVALID", message: "Não foi possível iniciar sua sessão. Tente novamente.", fieldErrors: [], requestId: nil)
        }
    }

    private func fetchCsrf() async throws {
        let request = try buildRequest(Endpoint(.get, "/auth/csrf", contextual: false))
        let (data, response): (Data, HTTPURLResponse)
        do {
            (data, response) = try await transport.send(request)
        } catch {
            throw APIError.network(message: String(describing: error))
        }
        absorbCookies(from: response)
        guard (200..<300).contains(response.statusCode) else {
            throw Self.parseError(status: response.statusCode, data: data, response: response)
        }
        if credentials.csrfToken?.isEmpty != false,
           let body = try? JSONDecoder().decode([String: String].self, from: data), let token = body["csrfToken"] {
            credentials.csrfToken = token
            store.save(credentials)
        }
    }

    private func buildRequest(_ endpoint: Endpoint) throws -> URLRequest {
        var components = URLComponents(url: configuration.apiBase.appendingPathComponent(String(endpoint.path.dropFirst())), resolvingAgainstBaseURL: false)
        if !endpoint.query.isEmpty { components?.queryItems = endpoint.query }
        // `+` em query é espaço para o PHP: codifica explicitamente.
        if let encoded = components?.percentEncodedQuery {
            components?.percentEncodedQuery = encoded.replacingOccurrences(of: "+", with: "%2B")
        }
        guard let url = components?.url else { throw APIError.decoding(message: "URL inválida: \(endpoint.path)") }
        var req = URLRequest(url: url)
        req.httpMethod = endpoint.method.rawValue
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue(configuration.userAgent, forHTTPHeaderField: "User-Agent")
        var cookies: [String] = []
        if let sid = credentials.sessionToken, !sid.isEmpty { cookies.append("orvya_sid=\(sid)") }
        if let csrf = credentials.csrfToken, !csrf.isEmpty {
            cookies.append("orvya_csrf=\(csrf)")
            if endpoint.method != .get { req.setValue(csrf, forHTTPHeaderField: "X-CSRF-Token") }
        }
        if !cookies.isEmpty { req.setValue(cookies.joined(separator: "; "), forHTTPHeaderField: "Cookie") }
        if endpoint.contextual, let contextIdentity { req.setValue(contextIdentity, forHTTPHeaderField: "X-Orvya-Context") }
        switch endpoint.body {
        case .none: break
        case let .json(data):
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = data
        case let .multipart(form):
            req.setValue(form.contentType, forHTTPHeaderField: "Content-Type")
            req.httpBody = form.encoded()
        }
        for (k, v) in endpoint.headers { req.setValue(v, forHTTPHeaderField: k) }
        return req
    }

    private func absorbCookies(from response: HTTPURLResponse) {
        let parsed = Self.parseSetCookies(response)
        guard !parsed.isEmpty else { return }
        var changed = false
        for c in parsed {
            switch c.name {
            case "orvya_sid":
                if c.value.isEmpty || (c.expires.map { $0 < Date() } ?? false) {
                    if credentials.sessionToken != nil { credentials.sessionToken = nil; credentials.sessionExpiresAt = nil; changed = true }
                } else {
                    credentials.sessionToken = c.value
                    credentials.sessionExpiresAt = c.expires
                    changed = true
                }
            case "orvya_csrf":
                credentials.csrfToken = c.value.isEmpty ? nil : c.value
                changed = true
            default: break
            }
        }
        if changed { store.save(credentials) }
    }

    struct ParsedCookie: Equatable {
        let name: String
        let value: String
        let expires: Date?
    }

    /// Lê os `Set-Cookie` da resposta. Vários cookies podem chegar juntos, separados por vírgula, e o `Expires`
    /// também tem vírgula ("Sat, 28 Nov 2026 ..."): o corte só acontece antes de um novo `nome=`.
    static func parseSetCookies(_ response: HTTPURLResponse) -> [ParsedCookie] {
        var raw: [String] = []
        for (key, value) in response.allHeaderFields {
            guard let k = key as? String, k.lowercased() == "set-cookie", let v = value as? String else { continue }
            raw.append(v)
        }
        return raw.flatMap(splitCookieHeader).compactMap(parseCookie)
    }

    static func splitCookieHeader(_ header: String) -> [String] {
        var out: [String] = []
        var current = ""
        let chars = Array(header)
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if ch == "," {
                // Novo cookie se o que segue é `token=` antes de qualquer `;`.
                let rest = String(chars[(i + 1)...]).trimmingCharacters(in: .whitespaces)
                let head = rest.split(separator: ";", maxSplits: 1).first.map(String.init) ?? ""
                if let eq = head.firstIndex(of: "="), !head[..<eq].contains(" ") {
                    out.append(current)
                    current = ""
                    i += 1
                    continue
                }
            }
            current.append(ch)
            i += 1
        }
        if !current.isEmpty { out.append(current) }
        return out.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    static func parseCookie(_ s: String) -> ParsedCookie? {
        let attrs = s.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
        guard let first = attrs.first, let eq = first.firstIndex(of: "=") else { return nil }
        let name = String(first[..<eq])
        let value = String(first[first.index(after: eq)...])
        var expires: Date?
        for a in attrs.dropFirst() {
            let lower = a.lowercased()
            if lower.hasPrefix("max-age="), let secs = Double(a.dropFirst(8)) {
                expires = Date().addingTimeInterval(secs)
            } else if lower.hasPrefix("expires="), expires == nil {
                let f = DateFormatter()
                f.locale = Locale(identifier: "en_US_POSIX")
                f.timeZone = .utc
                for fmt in ["EEE, dd MMM yyyy HH:mm:ss zzz", "EEE, dd-MMM-yyyy HH:mm:ss zzz", "EEEE, dd-MMM-yy HH:mm:ss zzz"] {
                    f.dateFormat = fmt
                    if let d = f.date(from: String(a.dropFirst(8))) { expires = d; break }
                }
            }
        }
        return ParsedCookie(name: name, value: value, expires: expires)
    }

    static func parseError(status: Int, data: Data, response: HTTPURLResponse) -> APIError {
        let envelope = try? JSONDecoder().decode(ErrorEnvelope.self, from: data)
        let tooLarge = status == 413
        let code = envelope?.error?.code ?? (tooLarge ? "PAYLOAD_TOO_LARGE" : "HTTP_ERROR")
        let message = envelope?.error?.message ?? (tooLarge ? APIError.uploadTooLargeMessage : APIError.genericMessage)
        var fields = envelope?.error?.details?.fieldErrors ?? []
        // Erros do motor de cálculos (`details.errors[]` de CALCULATION_INVALID): viram itens `errors.N` da lista de campos.
        for (i, item) in (envelope?.error?.details?.errors?.arrayValue ?? []).enumerated() {
            guard let text = item["message"]?.stringValue, !text.isEmpty else { continue }
            let seq = item["seq"]?.intValue
            let prefixed = seq.map { s in text.hasPrefix("Parcela \(s)") ? text : "Parcela \(s): \(text)" } ?? text
            fields.append(FieldError(path: "errors.\(i)", message: prefixed))
        }
        return .server(status: status, code: code, message: message, fieldErrors: fields,
                       requestId: envelope?.error?.requestId ?? response.value(forHTTPHeaderField: "X-Request-Id"))
    }
}
