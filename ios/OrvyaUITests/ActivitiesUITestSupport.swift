import XCTest

/// Apoio dos testes de interface do grupo Atividades contra o backend real (pilha de integração do CI).
/// Variáveis: ORVYA_UI_BASE_URL e ORVYA_UI_PASSWORD (a senha das contas do seed de demonstração).
enum ActivitiesUI {
    static let account = "coordenador@silva.demo"

    /// Abre o app com a sessão limpa e entra como coordenador; pula o teste sem servidor configurado.
    @MainActor
    static func launchSignedIn(file: StaticString = #filePath, line: UInt = #line) throws -> XCUIApplication {
        let env = ProcessInfo.processInfo.environment
        guard let base = env["ORVYA_UI_BASE_URL"], !base.isEmpty, let password = env["ORVYA_UI_PASSWORD"], !password.isEmpty else {
            throw XCTSkip("Sem ORVYA_UI_BASE_URL/ORVYA_UI_PASSWORD: os fluxos contra o backend só rodam no CI.")
        }
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-reset-session"]
        app.launchEnvironment["ORVYA_BASE_URL"] = base
        app.launch()
        app.openEmailLogin()
        let email = app.textFields["login.email"]
        XCTAssertTrue(email.waitForExistence(timeout: 20), "tela de entrada", file: file, line: line)
        email.tap()
        email.typeText(account)
        let secret = app.secureTextFields["login.password"]
        secret.tap()
        secret.typeText(password)
        app.buttons["login.submit"].tap()
        XCTAssertTrue(Shell.waitForShell(app, timeout: 30), "a sessão abre com a barra de abas", file: file, line: line)
        return app
    }

    static func uniqueName(_ prefix: String) -> String {
        "\(prefix) iOS UI \(Int(Date().timeIntervalSince1970)) \(Int.random(in: 100...999))"
    }

    /// Botão de menu pelo identificador ou, se o sistema não o repassar ao item, pelo rótulo.
    @MainActor
    static func tapMenuItem(_ app: XCUIApplication, id: String, label: String, timeout: TimeInterval = 5) {
        let byId = app.buttons[id]
        if byId.waitForExistence(timeout: timeout) { byId.tap(); return }
        app.buttons[label].firstMatch.tap()
    }

    /// Botão de confirmação de um diálogo (folha de ações) pelo identificador ou pelo rótulo.
    @MainActor
    static func confirmDialog(_ app: XCUIApplication, id: String, label: String) {
        let byId = app.buttons[id]
        if byId.waitForExistence(timeout: 3) { byId.tap(); return }
        let sheetButton = app.sheets.buttons[label]
        if sheetButton.waitForExistence(timeout: 3) { sheetButton.tap(); return }
        app.buttons[label].firstMatch.tap()
    }

    @MainActor
    static func waitGone(_ element: XCUIElement, timeout: TimeInterval = 15) -> Bool {
        let predicate = NSPredicate(format: "exists == false")
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }
}
