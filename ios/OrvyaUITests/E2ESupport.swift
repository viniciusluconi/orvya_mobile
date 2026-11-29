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

    /// E-mail da conta: ORVYA_UI_EMAIL (a conta de revisão, nas capturas contra a produção) ou o coordenador do seed.
    static var email: String { ProcessInfo.processInfo.environment["ORVYA_UI_EMAIL"].flatMap { $0.isEmpty ? nil : $0 } ?? "coordenador@silva.demo" }

    @MainActor
    static func login(_ app: XCUIApplication, email: String? = nil) throws {
        let (_, pw) = try requireServer()
        let account: String
        if let email { account = email } else { account = E2E.email }
        let field = app.textFields["login.email"]
        XCTAssertTrue(field.waitForExistence(timeout: 30), "tela de entrada")
        field.tap()
        field.typeText(account)
        let password = app.secureTextFields["login.password"]
        password.tap()
        password.typeText(pw)
        app.buttons["login.submit"].tap()
    }

    @MainActor
    static func waitForTabs(_ app: XCUIApplication, timeout: TimeInterval = 45) -> Bool {
        app.tabBars.firstMatch.waitForExistence(timeout: timeout)
    }

    /// Rola a lista até o elemento aparecer (as listas não têm mais barra de pesquisa; a pesquisa é a global).
    @discardableResult
    static func scrollTo(_ app: XCUIApplication, _ element: XCUIElement, maxSwipes: Int = 12, timeout: TimeInterval = 20) -> Bool {
        if element.waitForExistence(timeout: timeout), element.isHittable { return true }
        for _ in 0..<maxSwipes {
            if element.exists && element.isHittable { return true }
            app.swipeUp()
        }
        return element.exists
    }

    @MainActor
    static func attach(_ test: XCTestCase, _ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        test.add(shot)
    }
}
