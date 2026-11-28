import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import OrvyaKit

/// Transporte de teste: responde por rota e registra os pedidos enviados.
final class MockTransport: HTTPTransport, @unchecked Sendable {
    struct Reply {
        var status: Int
        var body: String
        var headers: [String: String] = [:]
    }

    private let lock = NSLock()
    private var handlers: [(URLRequest) -> Reply?] = []
    private(set) var requests: [URLRequest] = []

    func on(_ method: String, _ path: String, _ reply: @escaping (URLRequest) -> Reply) {
        lock.lock()
        defer { lock.unlock() }
        handlers.append { req in
            guard req.httpMethod == method, req.url?.path == "/api/v1" + path else { return nil }
            return reply(req)
        }
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let hs: [(URLRequest) -> Reply?] = lock.withLock {
            requests.append(request)
            return handlers
        }
        for h in hs.reversed() {
            if let r = h(request) {
                let resp = HTTPURLResponse(url: request.url!, statusCode: r.status, httpVersion: "HTTP/1.1", headerFields: r.headers)!
                return (Data(r.body.utf8), resp)
            }
        }
        let resp = HTTPURLResponse(url: request.url!, statusCode: 404, httpVersion: "HTTP/1.1", headerFields: [:])!
        return (Data(#"{"error":{"code":"NOT_FOUND","message":"Registro não encontrado."}}"#.utf8), resp)
    }

    var sent: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return requests
    }
}

func makeClient(_ transport: MockTransport, store: CredentialStore = InMemoryCredentialStore()) -> APIClient {
    APIClient(configuration: APIConfiguration(baseURL: URL(string: "https://orvya.test")!), transport: transport, store: store)
}
