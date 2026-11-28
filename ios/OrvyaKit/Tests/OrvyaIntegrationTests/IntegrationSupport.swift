import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import OrvyaKit

/// Testes contra uma instância real do backend (pilha efêmera do CI com o seed de demonstração).
/// Variáveis: ORVYA_IT_BASE_URL (ex. http://localhost:8088) e ORVYA_IT_PASSWORD (a DEMO_PASSWORD do .env do CI).
enum IT {
    static var baseURL: URL? {
        ProcessInfo.processInfo.environment["ORVYA_IT_BASE_URL"].flatMap(URL.init(string:))
    }

    static var password: String { ProcessInfo.processInfo.environment["ORVYA_IT_PASSWORD"] ?? "" }

    /// Contas sintéticas do seed (README › Contas fictícias).
    enum Account: String {
        case coordinator = "coordenador@silva.demo"
        case autonomous = "autonomo@silva.demo"
        case supervised = "supervisionado@silva.demo"
        case collaborator = "colaborador@silva.demo"
        case otherOffice = "coordenador@oliveira.demo"
        case portalClient = "cliente@silva.demo"
        case superAdmin = "superadmin@orvya.demo"
    }

    static func requireServer() throws -> URL {
        guard let url = baseURL, !password.isEmpty else {
            throw XCTSkip("Sem ORVYA_IT_BASE_URL/ORVYA_IT_PASSWORD: testes de integração só rodam contra a pilha do CI.")
        }
        return url
    }

    static func client(store: CredentialStore = InMemoryCredentialStore()) throws -> APIClient {
        APIClient(configuration: APIConfiguration(baseURL: try requireServer(), userAgent: "Orvya-iOS-IntegrationTests"), store: store)
    }

    /// Sessão aberta e com a identidade aplicada, como o app faz depois do login.
    struct Session {
        let client: APIClient
        let me: Me
        let store: InMemoryCredentialStore
    }

    static func login(_ account: Account) async throws -> Session {
        let store = InMemoryCredentialStore()
        let client = try client(store: store)
        let auth = AuthService(client: client)
        _ = try await auth.login(email: account.rawValue, password: password, remember: true)
        let me = try await auth.me()
        await client.setContextIdentity(me.contextIdentity)
        return Session(client: client, me: me, store: store)
    }

    static func uniqueSuffix() -> String {
        "ios-it-\(Int(Date().timeIntervalSince1970))-\(Int.random(in: 1000...9999))"
    }
}

func XCTAssertAPIError<T>(_ expression: @autoclosure () async throws -> T, status: Int? = nil, code: String? = nil, file: StaticString = #filePath, line: UInt = #line) async {
    do {
        _ = try await expression()
        XCTFail("Era esperado um erro da API", file: file, line: line)
    } catch let e as APIError {
        if let status { XCTAssertEqual(e.status, status, "\(e)", file: file, line: line) }
        if let code { XCTAssertEqual(e.code, code, "\(e)", file: file, line: line) }
    } catch {
        XCTFail("Erro inesperado: \(error)", file: file, line: line)
    }
}
