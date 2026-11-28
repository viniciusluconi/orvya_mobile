import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import OrvyaKit

final class AuthIntegrationTests: XCTestCase {
    func testLoginMeAndProfilesOfEachRole() async throws {
        let coordinator = try await IT.login(.coordinator)
        XCTAssertEqual(coordinator.me.sessionKind, "APP")
        XCTAssertNotNil(coordinator.me.tenant)
        XCTAssertEqual(coordinator.me.membership?.profile, .coordinator)
        XCTAssertNotNil(coordinator.store.load().sessionToken)
        XCTAssertNotNil(coordinator.store.load().csrfToken)

        let collaborator = try await IT.login(.collaborator)
        XCTAssertEqual(collaborator.me.membership?.profile, .collaborator)
        XCTAssertEqual(collaborator.me.tenant?.id, coordinator.me.tenant?.id)

        let supervised = try await IT.login(.supervised)
        XCTAssertEqual(supervised.me.membership?.profile, .supervisedLawyer)
    }

    func testWrongPasswordIsRejectedWithoutSessionExpiry() async throws {
        let client = try IT.client()
        await XCTAssertAPIError(try await AuthService(client: client).login(email: IT.Account.coordinator.rawValue, password: "senha-errada-\(UUID())"),
                                status: 401, code: "INVALID_CREDENTIALS")
    }

    func testLogoutRevokesTheSessionOnTheServer() async throws {
        let session = try await IT.login(.autonomous)
        let saved = session.store.load()
        await AuthService(client: session.client).logout()
        XCTAssertNil(session.store.load().sessionToken)
        // O mesmo cookie, reaproveitado depois do logout, não abre mais nada.
        let replay = try IT.client(store: InMemoryCredentialStore(saved))
        await XCTAssertAPIError(try await AuthService(client: replay).me(), status: 401, code: "UNAUTHENTICATED")
    }

    func testMutationWithoutCsrfIsRefused() async throws {
        let session = try await IT.login(.coordinator)
        var creds = session.store.load()
        let base = try IT.requireServer()
        var req = URLRequest(url: base.appendingPathComponent("api/v1/auth/switch-tenant"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("orvya_sid=\(creds.sessionToken ?? "")", forHTTPHeaderField: "Cookie")
        req.httpBody = Data(#"{"tenantId":"x"}"#.utf8)
        let (data, response) = try await URLSessionTransport().send(req)
        XCTAssertEqual(response.statusCode, 403)
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("CSRF_INVALID"))
        creds.csrfToken = nil
        _ = creds
    }

    func testSessionsListMarksCurrent() async throws {
        let session = try await IT.login(.coordinator)
        let sessions = try await AuthService(client: session.client).sessions()
        XCTAssertTrue(sessions.contains { $0.current })
        XCTAssertTrue(sessions.contains { ($0.userAgent ?? "").contains("Orvya-iOS") })
    }

    func testStaleContextIsRejected() async throws {
        let session = try await IT.login(.coordinator)
        await session.client.setContextIdentity(#"["outro","x","APP",null]"#)
        await XCTAssertAPIError(try await session.client.send(.get("/auth/sessions"), as: JSONValue.self), status: 409, code: "SESSION_CONTEXT_CHANGED")
    }

    func testPortalClientGetsPortalSessionAndNoOfficeRoutes() async throws {
        let portal = try await IT.login(.portalClient)
        XCTAssertEqual(portal.me.sessionKind, "PORTAL")
        XCTAssertNil(portal.me.plan, "o cliente não vê o plano do escritório")
        await XCTAssertAPIError(try await portal.client.send(.post("/matters/search", EmptyBody()), as: JSONValue.self), status: 404)
    }
}

final class TenantIsolationIntegrationTests: XCTestCase {
    func testOtherOfficeCannotReadMatterById() async throws {
        let silva = try await IT.login(.coordinator)
        let page: Page<JSONValue> = try await silva.client.send(.post("/matters/search", ["status": "ALL"]))
        guard let id = page.items.first?["id"]?.stringValue else { throw XCTSkip("seed sem processos") }
        let oliveira = try await IT.login(.otherOffice)
        XCTAssertNotEqual(oliveira.me.tenant?.id, silva.me.tenant?.id)
        await XCTAssertAPIError(try await oliveira.client.send(.get("/matters/\(id)"), as: JSONValue.self), status: 404)
        let theirs: Page<JSONValue> = try await oliveira.client.send(.post("/matters/search", ["status": "ALL"]))
        XCTAssertFalse(theirs.items.contains { $0["id"]?.stringValue == id })
    }
}
