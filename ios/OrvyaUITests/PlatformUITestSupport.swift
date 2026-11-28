import XCTest

/// Apoio dos testes de interface do grupo Platform (Portal do Cliente, ODSign e Super Admin) contra o backend real:
/// `ORVYA_UI_BASE_URL` e `ORVYA_UI_PASSWORD` (a senha das contas do seed de desenvolvimento).
enum PlatformUI {
    static let coordinator = "coordenador@silva.demo"
    static let collaborator = "colaborador@silva.demo"
    static let portalClient = "cliente@silva.demo"
    static let superAdmin = "superadmin@orvya.demo"

    /// Abre o app com a sessão limpa e entra com a conta pedida (padrão: a coordenadora do Silva).
    static func launchSignedIn(_ email: String = coordinator, file: StaticString = #filePath, line: UInt = #line) throws -> XCUIApplication {
        let env = ProcessInfo.processInfo.environment
        guard let base = env["ORVYA_UI_BASE_URL"], !base.isEmpty, let password = env["ORVYA_UI_PASSWORD"], !password.isEmpty else {
            throw XCTSkip("Sem ORVYA_UI_BASE_URL/ORVYA_UI_PASSWORD: os fluxos de interface só rodam contra o backend do CI.")
        }
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-reset-session"]
        app.launchEnvironment["ORVYA_BASE_URL"] = base
        app.launch()
        let emailField = app.textFields["login.email"]
        XCTAssertTrue(emailField.waitForExistence(timeout: 20), "tela de entrada", file: file, line: line)
        emailField.tap()
        emailField.typeText(email)
        let passwordField = app.secureTextFields["login.password"]
        passwordField.tap()
        passwordField.typeText(password)
        app.buttons["login.submit"].tap()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 30) || app.navigationBars["Super Admin"].waitForExistence(timeout: 5),
                      "entrou no app", file: file, line: line)
        return app
    }

    /// Aba Mais e um item do menu (rola até ele quando a lista é longa).
    static func openMore(_ app: XCUIApplication, item identifier: String, file: StaticString = #filePath, line: UInt = #line) {
        app.tabBars.buttons["Mais"].tap()
        let element = app.buttons[identifier]
        var attempts = 0
        while !element.exists && attempts < 6 {
            app.swipeUp()
            attempts += 1
        }
        XCTAssertTrue(element.waitForExistence(timeout: 10), "item \(identifier) no menu Mais", file: file, line: line)
        element.tap()
    }

    /// Algum dos elementos aparece (estado vazio, lista ou aviso).
    static func waitForAny(_ elements: [XCUIElement], timeout: TimeInterval = 20) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if elements.contains(where: { $0.exists }) { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }
        return false
    }
}
