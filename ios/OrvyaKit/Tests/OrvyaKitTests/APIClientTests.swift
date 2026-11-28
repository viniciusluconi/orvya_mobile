import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import OrvyaKit

final class APIClientTests: XCTestCase {
    func testLoginStoresSessionCookieAndSendsCsrf() async throws {
        let t = MockTransport()
        t.on("GET", "/auth/csrf") { _ in .init(status: 200, body: #"{"csrfToken":"tok123"}"#, headers: ["Set-Cookie": "orvya_csrf=tok123; path=/; samesite=strict"]) }
        t.on("POST", "/auth/login") { req in
            XCTAssertEqual(req.value(forHTTPHeaderField: "X-CSRF-Token"), "tok123")
            XCTAssertEqual(req.value(forHTTPHeaderField: "Cookie"), "orvya_csrf=tok123")
            XCTAssertNil(req.value(forHTTPHeaderField: "X-Orvya-Context"))
            return .init(status: 200, body: #"{"redirectTo":"/app/workspace"}"#,
                         headers: ["Set-Cookie": "orvya_sid=abcdef; expires=Mon, 28 Dec 2026 17:00:00 GMT; Max-Age=2592000; path=/; httponly; samesite=lax"])
        }
        let store = InMemoryCredentialStore()
        let client = makeClient(t, store: store)
        let result = try await AuthService(client: client).login(email: " ana@x.com ", password: "segredo")
        XCTAssertEqual(result.redirectTo, "/app/workspace")
        XCTAssertEqual(store.load().sessionToken, "abcdef")
        XCTAssertEqual(store.load().csrfToken, "tok123")
        XCTAssertNotNil(store.load().sessionExpiresAt)
        let body = try XCTUnwrap(t.sent.last?.httpBody)
        let json = try JSONSerialization.jsonObject(with: body) as? [String: Any]
        XCTAssertEqual(json?["email"] as? String, "ana@x.com")
        XCTAssertEqual(json?["remember"] as? Bool, true)
    }

    func testContextHeaderAndCookiesOnAuthenticatedRequests() async throws {
        let t = MockTransport()
        t.on("GET", "/matters") { req in
            XCTAssertEqual(req.value(forHTTPHeaderField: "X-Orvya-Context"), #"["u1","t1","APP",null]"#)
            XCTAssertEqual(req.value(forHTTPHeaderField: "Cookie"), "orvya_sid=s1; orvya_csrf=c1")
            XCTAssertNil(req.value(forHTTPHeaderField: "X-CSRF-Token"))
            XCTAssertEqual(req.url?.query, "q=a%2Bb&status=ACTIVE&status=CLOSED")
            return .init(status: 200, body: #"{"items":[],"nextCursor":null}"#)
        }
        let client = makeClient(t, store: InMemoryCredentialStore(.init(sessionToken: "s1", csrfToken: "c1")))
        await client.setContextIdentity(#"["u1","t1","APP",null]"#)
        var q = Query()
        q.add("q", "a+b")
        q.add("status", ["ACTIVE", "CLOSED"])
        q.add("empty", "")
        let page: Page<JSONValue> = try await client.send(.get("/matters", query: q.items))
        XCTAssertEqual(page.items.count, 0)
    }

    func testUnauthenticatedClearsSessionAndNotifies() async throws {
        let t = MockTransport()
        t.on("GET", "/activities") { _ in .init(status: 401, body: #"{"error":{"code":"UNAUTHENTICATED","message":"Sua sessão expirou. Entre novamente."}}"#,
                                                headers: ["Set-Cookie": "orvya_sid=; expires=Thu, 01 Jan 1970 00:00:01 GMT; path=/"]) }
        let store = InMemoryCredentialStore(.init(sessionToken: "s1", csrfToken: "c1"))
        let client = makeClient(t, store: store)
        let events = EventBox()
        await client.setEventHandler { events.append($0) }
        do {
            let _: JSONValue = try await client.send(.get("/activities"))
            XCTFail("deveria falhar")
        } catch let e as APIError {
            XCTAssertTrue(e.isUnauthenticated)
            XCTAssertEqual(e.userMessage, "Sua sessão expirou. Entre novamente.")
        }
        XCTAssertNil(store.load().sessionToken)
        XCTAssertEqual(events.values, [.unauthenticated])
    }

    func testInvalidCredentialsIsNotSessionExpiry() async throws {
        let t = MockTransport()
        t.on("POST", "/auth/login") { _ in .init(status: 401, body: #"{"error":{"code":"INVALID_CREDENTIALS","message":"E-mail ou senha inválidos."}}"#) }
        let client = makeClient(t, store: InMemoryCredentialStore(.init(csrfToken: "c1")))
        do {
            _ = try await AuthService(client: client).login(email: "a@b.c", password: "x")
            XCTFail("deveria falhar")
        } catch let e as APIError {
            XCTAssertFalse(e.isUnauthenticated)
            XCTAssertEqual(e.code, "INVALID_CREDENTIALS")
        }
    }

    func testCsrfInvalidRefreshesOnceAndRetries() async throws {
        let t = MockTransport()
        let counter = EventBox()
        t.on("GET", "/auth/csrf") { _ in .init(status: 200, body: #"{"csrfToken":"novo"}"#, headers: ["Set-Cookie": "orvya_csrf=novo; path=/"]) }
        t.on("POST", "/activities") { req in
            counter.append(.installRequired)
            if req.value(forHTTPHeaderField: "X-CSRF-Token") == "velho" {
                return .init(status: 403, body: #"{"error":{"code":"CSRF_INVALID","message":"Sessão inválida. Recarregue a página."}}"#)
            }
            return .init(status: 201, body: #"{"id":"a1"}"#)
        }
        let client = makeClient(t, store: InMemoryCredentialStore(.init(sessionToken: "s", csrfToken: "velho")))
        let out: [String: String] = try await client.send(.post("/activities", ["title": "x"]))
        XCTAssertEqual(out["id"], "a1")
        XCTAssertEqual(counter.values.count, 2)
    }

    func testValidationErrorsAreMappedByPath() async throws {
        let t = MockTransport()
        t.on("POST", "/contacts") { _ in .init(status: 422, body: #"{"error":{"code":"VALIDATION_ERROR","message":"Revise os campos indicados","details":{"fieldErrors":[{"path":"name","message":"Informe o nome."},{"path":"name","message":"segunda"}]},"requestId":"r1"}}"#) }
        let client = makeClient(t, store: InMemoryCredentialStore(.init(sessionToken: "s", csrfToken: "c")))
        do {
            try await client.execute(.post("/contacts", ["name": ""]))
            XCTFail("deveria falhar")
        } catch let e as APIError {
            XCTAssertEqual(e.fieldMessages["name"], "Informe o nome.")
            XCTAssertEqual(e.status, 422)
        }
    }

    func testNetworkAndGatewayMessages() {
        XCTAssertEqual(APIError.network(message: "x").userMessage, APIError.networkMessage)
        XCTAssertEqual(APIError.server(status: 502, code: "HTTP_ERROR", message: "", fieldErrors: [], requestId: nil).userMessage, APIError.unavailableMessage)
    }

    func testStaleResponseAfterContextSwitchIsDiscarded() async throws {
        let t = SlowTransport()
        let client = APIClient(configuration: .init(baseURL: URL(string: "https://orvya.test")!), transport: t, store: InMemoryCredentialStore(.init(sessionToken: "s", csrfToken: "c")))
        await client.setContextIdentity("A")
        let task = Task { () -> Result<JSONValue, Error> in
            do { return .success(try await client.send(.get("/matters"))) } catch { return .failure(error) }
        }
        try await Task.sleep(nanoseconds: 50_000_000)
        await client.setContextIdentity("B")
        t.release()
        let result = await task.value
        guard case let .failure(e as APIError) = result else { return XCTFail("deveria descartar") }
        XCTAssertEqual(e, .cancelled)
    }

    func testPayloadTooLargeIsRejectedLocally() async {
        let client = makeClient(MockTransport(), store: InMemoryCredentialStore(.init(sessionToken: "s", csrfToken: "c")))
        var form = MultipartForm()
        form.addFile("files", data: Data(count: MultipartForm.maxTotalBytes + 1), fileName: "a.pdf", mimeType: "application/pdf")
        do {
            try await client.execute(Endpoint(.post, "/documents", body: .multipart(form)))
            XCTFail("deveria falhar")
        } catch let e as APIError {
            XCTAssertEqual(e.code, "PAYLOAD_TOO_LARGE")
        } catch { XCTFail("\(error)") }
    }

    func testDownloadFileName() {
        XCTAssertEqual(APIClient.fileName(fromContentDisposition: "attachment; filename=\"a.pdf\"; filename*=UTF-8''Relat%C3%B3rio%20final.pdf"), "Relatório final.pdf")
        XCTAssertEqual(APIClient.fileName(fromContentDisposition: "inline; filename=\"b.xlsx\""), "b.xlsx")
        XCTAssertNil(APIClient.fileName(fromContentDisposition: ""))
    }
}

final class EventBox: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [SessionEvent] = []
    func append(_ e: SessionEvent) { lock.lock(); items.append(e); lock.unlock() }
    var values: [SessionEvent] { lock.lock(); defer { lock.unlock() }; return items }
}

final class SlowTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var released = false

    func release() {
        let w: [CheckedContinuation<Void, Never>] = lock.withLock {
            released = true
            defer { waiters = [] }
            return waiters
        }
        w.forEach { $0.resume() }
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            let resumeNow: Bool = lock.withLock {
                if released { return true }
                waiters.append(c)
                return false
            }
            if resumeNow { c.resume() }
        }
        return (Data(#"{"items":[]}"#.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: [:])!)
    }
}
