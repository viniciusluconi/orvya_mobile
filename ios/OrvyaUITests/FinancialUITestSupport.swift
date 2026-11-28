import XCTest

/// Apoio dos testes de interface do Financeiro contra o backend real (pilha do CI com o seed de demonstração).
/// Variáveis: ORVYA_UI_BASE_URL e ORVYA_UI_PASSWORD; sem elas os testes são pulados.
enum FinancialUI {
    static func launchSignedIn(_ test: XCTestCase, email: String = "coordenador@silva.demo") throws -> XCUIApplication {
        let env = ProcessInfo.processInfo.environment
        guard let base = env["ORVYA_UI_BASE_URL"], !base.isEmpty, let password = env["ORVYA_UI_PASSWORD"], !password.isEmpty else {
            throw XCTSkip("Sem ORVYA_UI_BASE_URL/ORVYA_UI_PASSWORD: os fluxos do Financeiro rodam só contra a pilha do CI.")
        }
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-reset-session"]
        app.launchEnvironment["ORVYA_BASE_URL"] = base
        app.launch()
        let field = app.textFields["login.email"]
        XCTAssertTrue(field.waitForExistence(timeout: 20), "tela de entrada")
        field.tap()
        field.typeText(email)
        let pass = app.secureTextFields["login.password"]
        pass.tap()
        pass.typeText(password)
        app.buttons["login.submit"].tap()
        XCTAssertTrue(app.tabBars.buttons["Mais"].waitForExistence(timeout: 30), "sessão aberta")
        return app
    }

    /// Mais › Financeiro (ou Cobranças).
    static func openModule(_ app: XCUIApplication, _ id: String) {
        app.tabBars.buttons["Mais"].tap()
        let item = element(app, id)
        if !item.waitForExistence(timeout: 5) { app.swipeUp() }
        XCTAssertTrue(item.waitForExistence(timeout: 10), "item \(id) no menu Mais")
        item.tap()
    }

    /// Qualquer elemento pelo identificador de acessibilidade.
    static func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    /// Botão de um diálogo de confirmação (action sheet no iPhone) ou de um menu.
    static func tapChoice(_ app: XCUIApplication, _ label: String, timeout: TimeInterval = 5) {
        let inSheet = app.sheets.buttons[label]
        if inSheet.waitForExistence(timeout: timeout) {
            inSheet.tap()
            return
        }
        let any = app.buttons[label].firstMatch
        XCTAssertTrue(any.waitForExistence(timeout: timeout), "opção \(label)")
        any.tap()
    }

    static func type(_ app: XCUIApplication, into id: String, _ text: String) {
        let field = element(app, id)
        XCTAssertTrue(field.waitForExistence(timeout: 10), "campo \(id)")
        field.tap()
        field.typeText(text)
    }

    static func waitToast(_ app: XCUIApplication, containing text: String, timeout: TimeInterval = 20) -> Bool {
        app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", text)).firstMatch.waitForExistence(timeout: timeout)
    }

    static func unique(_ prefix: String) -> String {
        "\(prefix) iOS UI \(Int(Date().timeIntervalSince1970) % 1_000_000)"
    }
}
