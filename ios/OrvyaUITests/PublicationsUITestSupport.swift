import XCTest

/// Apoio dos testes de interface de Publicações, Monitor de buscas e Workflows contra o backend real (pilha do CI).
/// Variáveis: ORVYA_UI_BASE_URL (origem do Orvya) e ORVYA_UI_PASSWORD (senha das contas do seed).
enum PublicationsUITest {
    static let coordinator = "coordenador@silva.demo"

    /// Abre o app sem sessão e entra como a coordenadora do escritório Silva.
    @MainActor
    static func launchSignedIn() throws -> XCUIApplication {
        let env = ProcessInfo.processInfo.environment
        guard let base = env["ORVYA_UI_BASE_URL"], !base.isEmpty, let password = env["ORVYA_UI_PASSWORD"], !password.isEmpty else {
            throw XCTSkip("Sem ORVYA_UI_BASE_URL/ORVYA_UI_PASSWORD: os fluxos de Publicações só rodam contra a pilha do CI.")
        }
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-reset-session"]
        app.launchEnvironment["ORVYA_BASE_URL"] = base
        app.launch()
        let email = app.textFields["login.email"]
        XCTAssertTrue(email.waitForExistence(timeout: 20), "tela de entrada")
        email.tap()
        email.typeText(coordinator)
        let field = app.secureTextFields["login.password"]
        field.tap()
        field.typeText(password)
        app.buttons["login.submit"].tap()
        XCTAssertTrue(app.tabBars.buttons["Mais"].waitForExistence(timeout: 30), "a sessão abre nas abas do escritório")
        return app
    }

    /// Abre um item do menu Mais (`more.<módulo>`).
    @MainActor
    static func openMore(_ app: XCUIApplication, module: String) {
        app.tabBars.buttons["Mais"].tap()
        let item = element(app, "more.\(module)")
        if !item.waitForExistence(timeout: 5) {
            app.swipeUp()
        }
        XCTAssertTrue(item.waitForExistence(timeout: 10), "item \(module) no menu Mais")
        item.tap()
    }

    /// Qualquer elemento com o identificador (listas são tabelas ou coleções, conforme a versão do iOS).
    @MainActor
    static func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// Toca no botão de um diálogo de confirmação (folha de ações ou alerta).
    @MainActor
    static func confirm(_ app: XCUIApplication, _ label: String) {
        let sheetButton = app.sheets.buttons[label]
        if sheetButton.waitForExistence(timeout: 5) {
            sheetButton.tap()
            return
        }
        let any = app.buttons[label].firstMatch
        XCTAssertTrue(any.waitForExistence(timeout: 5), "botão \(label) da confirmação")
        any.tap()
    }

    /// Sufixo único para os registros criados pelo teste.
    static func suffix() -> String { "ios-ui-\(Int(Date().timeIntervalSince1970))-\(Int.random(in: 100...999))" }

    /// Data de hoje no formato aceito pela importação (DD/MM/AAAA, fuso de Brasília).
    static func todayBR() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "pt_BR")
        f.timeZone = TimeZone(identifier: "America/Sao_Paulo")
        f.dateFormat = "dd/MM/yyyy"
        return f.string(from: Date())
    }
}
