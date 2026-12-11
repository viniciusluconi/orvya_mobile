import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Transporte HTTP (URLSession em produção; dublês nos testes de unidade).
public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
    /// Resposta lida em linhas à medida que chega (eventos SSE do chat do Captain). `onLine` recebe cada linha, sem o
    /// `\n`, só nas respostas 2xx; nas demais, o corpo inteiro volta junto da resposta (o envelope de erro da API).
    func streamLines(_ request: URLRequest, onLine: @escaping @Sendable (String) -> Void) async throws -> (HTTPURLResponse, Data)
}

extension HTTPTransport {
    /// Padrão (dublês de teste e Linux): lê a resposta inteira e entrega as linhas de uma vez.
    public func streamLines(_ request: URLRequest, onLine: @escaping @Sendable (String) -> Void) async throws -> (HTTPURLResponse, Data) {
        let (data, response) = try await send(request)
        guard (200..<300).contains(response.statusCode) else { return (response, data) }
        var splitter = LineSplitter()
        for byte in data {
            if let line = splitter.append(byte) { onLine(line) }
        }
        if let rest = splitter.finish() { onLine(rest) }
        return (response, Data())
    }
}

/// Junta os bytes de uma resposta em linhas (UTF-8 inteiro mesmo quando um caractere chega partido entre dois pedaços).
public struct LineSplitter: Sendable {
    private var buffer: [UInt8] = []

    public init() {}

    /// Devolve a linha completa quando o byte é o fim de linha (`\n`; um `\r` antes dele sai).
    public mutating func append(_ byte: UInt8) -> String? {
        guard byte == 0x0A else {
            buffer.append(byte)
            return nil
        }
        if buffer.last == 0x0D { buffer.removeLast() }
        let line = String(decoding: buffer, as: UTF8.self)
        buffer.removeAll(keepingCapacity: true)
        return line
    }

    /// O que sobrou sem fim de linha no fim da resposta.
    public mutating func finish() -> String? {
        guard !buffer.isEmpty else { return nil }
        if buffer.last == 0x0D { buffer.removeLast() }
        let line = String(decoding: buffer, as: UTF8.self)
        buffer.removeAll()
        return line
    }
}

/// URLSession efêmera, sem cache nem armazenamento de cookies: o cookie de sessão é guardado pelo
/// `CredentialStore` (Keychain no iOS) e enviado explicitamente em cada pedido.
public final class URLSessionTransport: HTTPTransport, @unchecked Sendable {
    private let session: URLSession
    /// Sessão das respostas em tempo real (o chat do Captain): o modelo pode ficar um tempo sem mandar nada enquanto
    /// consulta as ferramentas, e a resposta inteira pode passar dos 5 minutos da sessão comum.
    private let streamSession: URLSession

    public init(timeout: TimeInterval = 60) {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = max(timeout, 300)
        #if !os(Linux)
        config.waitsForConnectivity = false
        config.tlsMinimumSupportedProtocolVersion = .TLSv12
        #endif
        session = URLSession(configuration: config)
        let streaming = config.copy() as! URLSessionConfiguration
        streaming.timeoutIntervalForRequest = 180
        streaming.timeoutIntervalForResource = 1800
        streamSession = URLSession(configuration: streaming)
    }

    #if !canImport(FoundationNetworking)
    public func streamLines(_ request: URLRequest, onLine: @escaping @Sendable (String) -> Void) async throws -> (HTTPURLResponse, Data) {
        // `bytes(for:)` cancela o pedido quando a Task é cancelada (o botão Parar e a saída da tela).
        let (bytes, response) = try await streamSession.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        guard (200..<300).contains(http.statusCode) else {
            var body = Data()
            for try await byte in bytes { body.append(byte) }
            return (http, body)
        }
        var splitter = LineSplitter()
        for try await byte in bytes {
            if let line = splitter.append(byte) { onLine(line) }
        }
        if let rest = splitter.finish() { onLine(rest) }
        return (http, Data())
    }
    #endif

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let box = TaskBox()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<(Data, HTTPURLResponse), Error>) in
                let task = session.dataTask(with: request) { data, response, error in
                    if let error {
                        cont.resume(throwing: error)
                    } else if let http = response as? HTTPURLResponse {
                        cont.resume(returning: (data ?? Data(), http))
                    } else {
                        cont.resume(throwing: URLError(.badServerResponse))
                    }
                }
                box.set(task)
                task.resume()
            }
        } onCancel: {
            box.cancel()
        }
    }
}

/// Guarda a tarefa da URLSession para cancelá-la quando a Task do Swift for cancelada.
private final class TaskBox: @unchecked Sendable {
    private let lock = NSLock()
    private var task: URLSessionDataTask?
    private var cancelled = false

    func set(_ t: URLSessionDataTask) {
        lock.lock()
        defer { lock.unlock() }
        task = t
        if cancelled { t.cancel() }
    }

    func cancel() {
        lock.lock()
        defer { lock.unlock() }
        cancelled = true
        task?.cancel()
    }
}
