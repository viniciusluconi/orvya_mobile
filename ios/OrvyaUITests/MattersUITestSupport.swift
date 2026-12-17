import XCTest

/// Apoio dos testes de interface de Processos contra o backend real (pilha do CI com o seed de demonstração).
/// Variáveis: ORVYA_UI_BASE_URL (ex. http://localhost:8088) e ORVYA_UI_PASSWORD (senha das contas do seed).
/// Métodos de `XCTestCase` (mesma isolação dos testes, como `launch` em `LaunchTests`).
extension XCTestCase {
    var mattersAccount: String { "coordenador@silva.demo" }

    func mattersLaunchSignedIn(file: StaticString = #filePath, line: UInt = #line) throws -> XCUIApplication {
        let env = ProcessInfo.processInfo.environment
        guard let base = env["ORVYA_UI_BASE_URL"], !base.isEmpty, let password = env["ORVYA_UI_PASSWORD"], !password.isEmpty else {
            throw XCTSkip("Sem ORVYA_UI_BASE_URL/ORVYA_UI_PASSWORD: os fluxos de Processos só rodam contra a pilha do CI.")
        }
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-reset-session"]
        app.launchEnvironment["ORVYA_BASE_URL"] = base
        app.launch()

        app.openEmailLogin()
        let email = app.textFields["login.email"]
        XCTAssertTrue(email.waitForExistence(timeout: 20), "tela de entrada", file: file, line: line)
        email.tap()
        email.typeText(mattersAccount)
        let secret = app.secureTextFields["login.password"]
        secret.tap()
        secret.typeText(password)
        app.buttons["login.submit"].tap()
        XCTAssertTrue(Shell.waitForShell(app, timeout: 30), "barra de abas do escritório", file: file, line: line)
        return app
    }

    /// Abre a aba Processos e espera a lista (ou o estado vazio do módulo).
    func mattersOpenList(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        Shell.open(app, "matters")
        let list = app.descendants(matching: .any)["matters.lista"]
        let empty = app.buttons["matters.empty.add"]
        let deadline = Date().addingTimeInterval(30)
        while Date() < deadline && !list.exists && !empty.exists {
            _ = list.waitForExistence(timeout: 1)
        }
        XCTAssertTrue(list.exists || empty.exists, "lista de processos", file: file, line: line)
    }

    /// Escolhe uma opção no seletor com busca (`MatterSuggestField`): digita e toca no primeiro resultado com o texto.
    func mattersPick(_ app: XCUIApplication, field identifier: String, typing text: String, choose label: String? = nil,
                     file: StaticString = #filePath, line: UInt = #line) {
        let field = app.buttons[identifier].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "campo \(identifier)", file: file, line: line)
        field.tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10), "busca do seletor", file: file, line: line)
        search.tap()
        search.typeText(text)
        // A lista da folha é a última apresentada (o formulário continua por baixo).
        let lists = app.collectionViews
        let sheet = lists.element(boundBy: max(0, lists.count - 1))
        let option: XCUIElement
        if let label {
            option = sheet.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", label)).firstMatch
        } else {
            // Primeiro resultado da busca (depois do eventual "Adicionar …").
            option = sheet.buttons.matching(NSPredicate(format: "NOT (label BEGINSWITH %@)", "Adicionar")).firstMatch
        }
        XCTAssertTrue(option.waitForExistence(timeout: 15), "resultado da busca \(text)", file: file, line: line)
        option.tap()
    }

    func mattersUniqueTag() -> String { "ui-\(Int(Date().timeIntervalSince1970))" }
}
