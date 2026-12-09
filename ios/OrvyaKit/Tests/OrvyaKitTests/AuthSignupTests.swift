import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import OrvyaKit

/// Cadastro do escritório pelo app (e-mail, celular opcional e senha, com o código enviado ao e-mail).
final class AuthSignupTests: XCTestCase {
    private func transportWithCsrf() -> MockTransport {
        let t = MockTransport()
        t.on("GET", "/auth/csrf") { _ in .init(status: 200, body: #"{"csrfToken":"tok"}"#, headers: ["Set-Cookie": "orvya_csrf=tok; path=/; samesite=strict"]) }
        return t
    }

    private func json(_ request: URLRequest?) throws -> [String: Any] {
        let body = try XCTUnwrap(request?.httpBody)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
    }

    func testSignupSendsNormalizedFieldsAndIosOrigin() async throws {
        let t = transportWithCsrf()
        t.on("POST", "/auth/signup") { _ in
            .init(status: 201, body: #"{"token":"abc","email":"ana@silva.adv.br","phone":"45999991234","expiresAt":"2026-11-30T20:15:00.000Z","resendAt":"2026-11-30T20:01:00.000Z"}"#)
        }
        let request = SignupRequest(name: "  Ana Silva ", email: " Ana@Silva.ADV.br ", phone: "(45) 99999-1234", password: "segredo1")
        let challenge = try await AuthService(client: makeClient(t)).signup(request)
        XCTAssertEqual(challenge.token, "abc")
        XCTAssertEqual(challenge.email, "ana@silva.adv.br")
        XCTAssertNotNil(challenge.expiresAt)
        XCTAssertNotNil(challenge.resendAt)

        let body = try json(t.sent.last)
        XCTAssertEqual(body["name"] as? String, "Ana Silva")
        XCTAssertEqual(body["email"] as? String, "ana@silva.adv.br")
        XCTAssertEqual(body["phone"] as? String, "45999991234")
        XCTAssertEqual(body["password"] as? String, "segredo1")
        XCTAssertEqual((body["origin"] as? [String: String])?["utm_source"], "ios-app")
        XCTAssertNil(body["officeName"], "sem escritório informado, o campo não vai")
    }

    /// Celular opcional (12/2026): sem dígitos, a chave `phone` não vai no corpo (vazia ou nula o servidor recusa).
    func testSignupWithoutPhoneOmitsTheKey() async throws {
        let t = transportWithCsrf()
        t.on("POST", "/auth/signup") { _ in
            .init(status: 201, body: #"{"token":"abc","email":"ana@silva.adv.br","phone":null,"expiresAt":"2026-12-09T20:15:00.000Z","resendAt":"2026-12-09T20:01:00.000Z"}"#)
        }
        for typed in ["", "   ", "()-"] {
            let request = SignupRequest(name: "Ana Silva", email: "ana@silva.adv.br", phone: typed, password: "segredo1")
            XCTAssertNil(request.phone)
            let challenge = try await AuthService(client: makeClient(t)).signup(request)
            XCTAssertNil(challenge.phone)
            let body = try json(t.sent.last)
            XCTAssertFalse(body.keys.contains("phone"), "sem celular, a chave não vai (digitado: \"\(typed)\")")
            XCTAssertEqual(Set(body.keys), ["name", "email", "password", "origin"])
        }
    }

    func testPhoneGateOnlyAppliesWhenFilled() {
        XCTAssertTrue(SignupRequest.isAcceptablePhone(""))
        XCTAssertTrue(SignupRequest.isAcceptablePhone("  "))
        XCTAssertTrue(SignupRequest.isAcceptablePhone("(45) 99999-1234"))
        XCTAssertTrue(SignupRequest.isAcceptablePhone("4533334444"), "10 dígitos passam, como antes; o servidor confere o formato")
        XCTAssertFalse(SignupRequest.isAcceptablePhone("(45) 9999"))
        XCTAssertEqual(SignupRequest.optionalPhone("+55 (45) 99999-1234"), "45999991234")
        XCTAssertNil(SignupRequest.optionalPhone(" "))
    }

    func testSignupFieldErrorComesBackOnTheField() async throws {
        let t = transportWithCsrf()
        t.on("POST", "/auth/signup") { _ in
            .init(status: 422, body: #"{"error":{"code":"VALIDATION_ERROR","message":"Revise os campos indicados","details":{"fieldErrors":[{"path":"email","message":"Este e-mail já possui cadastro."}]},"requestId":"r1"}}"#)
        }
        do {
            _ = try await AuthService(client: makeClient(t)).signup(SignupRequest(name: "Ana", email: "ana@x.com", phone: "45999991234", password: "segredo1"))
            XCTFail("o cadastro deveria falhar")
        } catch let error as APIError {
            XCTAssertEqual(error.fieldMessages["email"], "Este e-mail já possui cadastro.")
        }
    }

    func testVerifySendsOnlyDigitsAndResendSendsToken() async throws {
        let t = transportWithCsrf()
        t.on("POST", "/auth/signup/verify") { _ in .init(status: 200, body: #"{"redirectTo":"/app/workspace"}"#) }
        t.on("POST", "/auth/signup/resend") { _ in .init(status: 200, body: #"{"token":"def","email":"ana@x.com","resendAt":"2026-11-30T20:02:00.000Z"}"#) }
        let auth = AuthService(client: makeClient(t))

        let result = try await auth.verifySignup(token: "abc", code: "123 456")
        XCTAssertEqual(result.redirectTo, "/app/workspace")
        let verify = try json(t.sent.last)
        XCTAssertEqual(verify["token"] as? String, "abc")
        XCTAssertEqual(verify["code"] as? String, "123456")
        XCTAssertEqual(verify["remember"] as? Bool, true, "o app pede a sessão longa, como no login")

        let again = try await auth.resendSignup(token: "abc")
        XCTAssertEqual(again.token, "def")
        let resend = try json(t.sent.last)
        XCTAssertEqual(resend["token"] as? String, "abc")
        XCTAssertNil(resend["email"])
        XCTAssertNil(resend["phone"])
    }

    func testProviderSignupStartLogsInOrReturnsPendingIdentity() async throws {
        let t = transportWithCsrf()
        t.on("POST", "/auth/google/app/signup/start") { _ in .init(status: 200, body: #"{"redirectTo":"/app/workspace"}"#) }
        t.on("POST", "/auth/apple/app/signup/start") { _ in
            .init(status: 200, body: #"{"signup":{"token":"cifrado","email":"abc@privaterelay.appleid.com","name":"Ana Silva"}}"#)
        }
        let auth = AuthService(client: makeClient(t))

        let google = try await auth.googleAppSignupStart(idToken: "id-token")
        XCTAssertEqual(google.redirectTo, "/app/workspace")
        XCTAssertNil(google.signup)
        XCTAssertEqual(try json(t.sent.last)["idToken"] as? String, "id-token")

        let apple = try await auth.appleAppSignupStart(identityToken: "identity", name: "  Ana Silva ")
        XCTAssertNil(apple.redirectTo)
        XCTAssertEqual(apple.signup, ProviderSignupStart.Pending(token: "cifrado", email: "abc@privaterelay.appleid.com", name: "Ana Silva"))
        let body = try json(t.sent.last)
        XCTAssertEqual(body["identityToken"] as? String, "identity")
        XCTAssertEqual(body["name"] as? String, "Ana Silva")

        _ = try await auth.appleAppSignupStart(identityToken: "identity", name: "   ")
        XCTAssertNil(try json(t.sent.last)["name"], "sem nome da Apple, o campo não vai")
    }

    func testCompleteProviderSignupSendsTokenNameAndPhone() async throws {
        let t = transportWithCsrf()
        t.on("POST", "/auth/google/app/signup") { _ in .init(status: 201, body: #"{"redirectTo":"/app/workspace"}"#) }
        t.on("POST", "/auth/apple/app/signup") { _ in .init(status: 201, body: #"{"redirectTo":"/app/workspace"}"#) }
        let auth = AuthService(client: makeClient(t))

        let request = ProviderSignupRequest(signupToken: "cifrado", name: " Ana Silva ", phone: "+55 (45) 99999-1234")
        _ = try await auth.completeProviderSignup(.google, request)
        XCTAssertEqual(t.sent.last?.url?.path, "/api/v1/auth/google/app/signup")
        let body = try json(t.sent.last)
        XCTAssertEqual(body["signupToken"] as? String, "cifrado")
        XCTAssertEqual(body["name"] as? String, "Ana Silva")
        XCTAssertEqual(body["phone"] as? String, "45999991234")
        XCTAssertEqual((body["origin"] as? [String: String])?["utm_source"], "ios-app")

        _ = try await auth.completeProviderSignup(.apple, request)
        XCTAssertEqual(t.sent.last?.url?.path, "/api/v1/auth/apple/app/signup")
    }

    func testCompleteProviderSignupWithoutPhoneOmitsTheKey() async throws {
        let t = transportWithCsrf()
        t.on("POST", "/auth/google/app/signup") { _ in .init(status: 201, body: #"{"redirectTo":"/app/workspace"}"#) }
        t.on("POST", "/auth/apple/app/signup") { _ in .init(status: 201, body: #"{"redirectTo":"/app/workspace"}"#) }
        let auth = AuthService(client: makeClient(t))

        let request = ProviderSignupRequest(signupToken: "cifrado", name: "Ana Silva", phone: "")
        XCTAssertNil(request.phone)
        for provider in [SignupProvider.google, .apple] {
            _ = try await auth.completeProviderSignup(provider, request)
            let body = try json(t.sent.last)
            XCTAssertFalse(body.keys.contains("phone"), "sem celular, a chave não vai (\(provider.rawValue))")
            XCTAssertEqual(Set(body.keys), ["signupToken", "name", "origin"])
        }
    }

    func testPlausibleEmail() {
        XCTAssertTrue(SignupRequest.isPlausibleEmail("ana@silva.adv.br"))
        XCTAssertTrue(SignupRequest.isPlausibleEmail("  Ana@Silva.com "))
        XCTAssertFalse(SignupRequest.isPlausibleEmail("ana@silva"))
        XCTAssertFalse(SignupRequest.isPlausibleEmail("ana silva@x.com"))
        XCTAssertFalse(SignupRequest.isPlausibleEmail("@x.com"))
        XCTAssertFalse(SignupRequest.isPlausibleEmail("ana@x..com"))
        XCTAssertFalse(SignupRequest.isPlausibleEmail("ana@@x.com"))

    }
}
