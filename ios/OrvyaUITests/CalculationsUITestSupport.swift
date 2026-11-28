import XCTest

/// Apoio dos testes de interface do grupo Cálculos, IA, Relatórios e Painéis contra o backend real (CI).
/// Variáveis: ORVYA_UI_BASE_URL (pilha de integração) e ORVYA_UI_PASSWORD (senha das contas do seed).
@MainActor
enum CalcUI {
    nonisolated static let coordinator = "coordenador@silva.demo"

    static func launchSignedIn(email: String = coordinator) throws -> XCUIApplication {
        let env = ProcessInfo.processInfo.environment
        guard let base = env["ORVYA_UI_BASE_URL"], !base.isEmpty, let password = env["ORVYA_UI_PASSWORD"], !password.isEmpty else {
            throw XCTSkip("Sem ORVYA_UI_BASE_URL/ORVYA_UI_PASSWORD: os fluxos contra o backend só rodam no CI.")
        }
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-reset-session"]
        app.launchEnvironment["ORVYA_BASE_URL"] = base
        app.launch()
        let emailField = app.textFields["login.email"]
        XCTAssertTrue(emailField.waitForExistence(timeout: 20), "tela de entrada")
        emailField.tap()
        emailField.typeText(email)
        let passwordField = app.secureTextFields["login.password"]
        passwordField.tap()
        passwordField.typeText(password)
        app.buttons["login.submit"].tap()
        XCTAssertTrue(app.tabBars.buttons["Mais"].waitForExistence(timeout: 30), "abas do escritório depois do login")
        return app
    }

    /// Abre um módulo pelo menu Mais (`more.<módulo>`); `false` quando o plano ou o perfil não mostra o item.
    @discardableResult
    static func openModule(_ app: XCUIApplication, _ module: String) -> Bool {
        app.tabBars.buttons["Mais"].tap()
        let cell = app.buttons["more.\(module)"]
        for _ in 0..<6 where !cell.exists {
            app.swipeUp()
        }
        guard cell.waitForExistence(timeout: 5) else { return false }
        cell.tap()
        return true
    }

    /// Escolhe uma opção de um seletor em menu (`Picker` num `Form`).
    static func choose(_ app: XCUIApplication, picker identifier: String, option: String) {
        let picker = app.buttons[identifier]
        XCTAssertTrue(picker.waitForExistence(timeout: 10), identifier)
        picker.tap()
        let item = app.buttons[option]
        XCTAssertTrue(item.waitForExistence(timeout: 5), option)
        item.tap()
    }

    static func waitForToast(_ app: XCUIApplication, containing text: String, timeout: TimeInterval = 30) -> Bool {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch.waitForExistence(timeout: timeout)
    }

    static func uniqueName(_ prefix: String) -> String {
        "\(prefix) UI \(Int(Date().timeIntervalSince1970))"
    }
}
