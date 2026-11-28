import XCTest

/// Apoio dos testes de interface do grupo Conta contra o backend real (pilha do CI com o seed de demonstração).
/// Variáveis: ORVYA_UI_BASE_URL e ORVYA_UI_PASSWORD (sem elas, os testes são pulados).
enum AccountUI {
    static let coordinator = "coordenador@silva.demo"

    static func launchSignedIn(email: String = coordinator) throws -> XCUIApplication {
        let env = ProcessInfo.processInfo.environment
        guard let base = env["ORVYA_UI_BASE_URL"], !base.isEmpty, let password = env["ORVYA_UI_PASSWORD"], !password.isEmpty else {
            throw XCTSkip("Sem ORVYA_UI_BASE_URL/ORVYA_UI_PASSWORD: os fluxos do grupo Conta só rodam contra a pilha do CI.")
        }
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-reset-session"]
        app.launchEnvironment["ORVYA_BASE_URL"] = base
        app.launch()
        let field = app.textFields["login.email"]
        XCTAssertTrue(field.waitForExistence(timeout: 20), "tela de entrada")
        field.tap()
        field.typeText(email)
        let secure = app.secureTextFields["login.password"]
        secure.tap()
        secure.typeText(password)
        app.buttons["login.submit"].tap()
        XCTAssertTrue(app.tabBars.buttons["Mais"].waitForExistence(timeout: 30), "o app abre depois do login")
        return app
    }

    /// Abre um item do menu Mais (`more.<módulo>`), rolando a lista se preciso.
    static func openMore(_ app: XCUIApplication, _ module: String) {
        app.tabBars.buttons["Mais"].tap()
        let item = app.buttons["more.\(module)"].exists ? app.buttons["more.\(module)"] : app.cells["more.\(module)"]
        var tries = 0
        while !item.isHittable && tries < 8 {
            app.swipeUp()
            tries += 1
        }
        XCTAssertTrue(item.waitForExistence(timeout: 5), "item more.\(module)")
        item.tap()
    }

    /// Botão de um diálogo de confirmação (folha de ações, alerta ou popover, conforme a versão do iOS).
    static func tapDialogButton(_ app: XCUIApplication, _ label: String) {
        for query in [app.sheets.buttons, app.alerts.buttons] where query[label].waitForExistence(timeout: 2) {
            query[label].tap()
            return
        }
        let matches = app.buttons.matching(NSPredicate(format: "label == %@", label))
        XCTAssertGreaterThan(matches.count, 0, "botão \(label) do diálogo")
        matches.element(boundBy: matches.count - 1).tap()
    }

    /// Substitui o texto de um campo.
    static func replaceText(_ field: XCUIElement, with text: String) {
        field.tap()
        let current = field.value as? String ?? ""
        if !current.isEmpty {
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count + 2))
        }
        field.typeText(text)
    }

    static func suffix() -> String { "ui\(Int(Date().timeIntervalSince1970) % 1_000_000)" }
}
