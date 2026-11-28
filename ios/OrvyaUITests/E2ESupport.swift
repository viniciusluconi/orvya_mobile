import XCTest

/// Apoio dos testes de ponta a ponta contra o backend efêmero do CI (ORVYA_UI_BASE_URL / ORVYA_UI_PASSWORD).
enum E2E {
    static var baseURL: String? { ProcessInfo.processInfo.environment["ORVYA_UI_BASE_URL"].flatMap { $0.isEmpty ? nil : $0 } }
    static var password: String? { ProcessInfo.processInfo.environment["ORVYA_UI_PASSWORD"].flatMap { $0.isEmpty ? nil : $0 } }

    static func requireServer() throws -> (String, String) {
        guard let url = baseURL, let pw = password else { throw XCTSkip("Sem backend de ponta a ponta (ORVYA_UI_BASE_URL).") }
        return (url, pw)
    }

    @MainActor
    static func app(reset: Bool = true, extra: [String] = []) throws -> XCUIApplication {
        let (url, _) = try requireServer()
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing"] + (reset ? ["-reset-session"] : []) + extra
        app.launchEnvironment["ORVYA_BASE_URL"] = url
        return app
    }

    @MainActor
    static func login(_ app: XCUIApplication, email: String = "coordenador@silva.demo") throws {
        let (_, pw) = try requireServer()
        let field = app.textFields["login.email"]
        XCTAssertTrue(field.waitForExistence(timeout: 30), "tela de entrada")
        field.tap()
        field.typeText(email)
        let password = app.secureTextFields["login.password"]
        password.tap()
        password.typeText(pw)
        app.buttons["login.submit"].tap()
    }

    @MainActor
    static func waitForTabs(_ app: XCUIApplication, timeout: TimeInterval = 45) -> Bool {
        app.tabBars.firstMatch.waitForExistence(timeout: timeout)
    }

    @MainActor
    static func attach(_ test: XCTestCase, _ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        test.add(shot)
    }
}
