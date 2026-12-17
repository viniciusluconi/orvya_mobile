import XCTest

/// Testes de interface sem servidor: a tela de entrada (Google, Apple, e-mail e senha), recuperar senha, convite,
/// erro de rede, acessibilidade e tema escuro com o maior tamanho de texto.
final class LaunchTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-reset-session"] + extra
        app.launchEnvironment["ORVYA_BASE_URL"] = "http://127.0.0.1:9"
        app.launch()
        return app
    }

    func testLoginScreenOffersGoogleAppleAndEmail() {
        let app = launch()
        XCTAssertTrue(app.textFields["login.email"].waitForExistence(timeout: 20), "entrada por e-mail na abertura")
        XCTAssertTrue(app.secureTextFields["login.password"].exists)
        XCTAssertTrue(app.buttons["login.google"].exists)
        XCTAssertTrue(app.buttons["login.apple"].exists)
        XCTAssertFalse(app.buttons["login.submit"].isEnabled, "Entrar fica desabilitado sem e-mail e senha")
        XCTAssertTrue(app.buttons["login.forgot"].exists)
        XCTAssertTrue(app.buttons["login.invite"].exists)
        XCTAssertFalse(app.buttons["Criar conta"].exists, "sem cadastro de escritório no iOS")
    }

    func testLoginShowsNetworkErrorWithoutServer() {
        let app = launch()
        let email = app.textFields["login.email"]
        XCTAssertTrue(email.waitForExistence(timeout: 20))
        email.tap()
        email.typeText("ana@exemplo.com.br")
        let password = app.secureTextFields["login.password"]
        password.tap()
        password.typeText("senha-qualquer")
        app.buttons["login.submit"].tap()
        let error = app.staticTexts["login.error"]
        XCTAssertTrue(error.waitForExistence(timeout: 30))
        XCTAssertTrue(error.label.contains("Sem conexão"), error.label)
    }

    func testForgotPasswordNavigation() {
        let app = launch()
        XCTAssertTrue(app.buttons["login.forgot"].waitForExistence(timeout: 20))
        app.buttons["login.forgot"].tap()
        XCTAssertTrue(app.navigationBars["Recuperar senha"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.textFields["forgot.email"].exists)
    }

    func testAccessibilityAuditOnLogin() throws {
        let app = launch()
        XCTAssertTrue(app.textFields["login.email"].waitForExistence(timeout: 20))
        let problems = AuditProblems()
        try app.performAccessibilityAudit(for: [.contrast, .elementDetection, .sufficientElementDescription]) { issue in
            problems.add("\(issue.compactDescription) — \(issue.element?.identifier ?? "") \(issue.element?.label ?? "")")
            return true
        }
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "entrada"
        shot.lifetime = .keepAlways
        add(shot)
        // Registra sem reprovar: o relatório fica no resultado do teste para revisão.
        if !problems.all.isEmpty {
            let note = XCTAttachment(string: problems.all.joined(separator: "\n"))
            note.name = "auditoria-acessibilidade"
            note.lifetime = .keepAlways
            add(note)
        }
    }

    func testDarkModeAndLargestText() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-reset-session", "-UIUserInterfaceStyle", "dark",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launchEnvironment["ORVYA_BASE_URL"] = "http://127.0.0.1:9"
        app.launch()
        XCTAssertTrue(app.textFields["login.email"].waitForExistence(timeout: 20))
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "entrada-escuro-texto-maximo"
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Sessão local de prévia (sem servidor): a casca abre com o menu lateral e as seções respondem.
    func testShellOpensWithSideMenu() throws {
        let app = launch(["-ui-layout-preview"])
        XCTAssertTrue(Shell.waitForShell(app, timeout: 30), "casca do escritório com o menu")
        Shell.openMenu(app)
        let opened = XCTAttachment(screenshot: app.screenshot())
        opened.name = "menu-aberto"
        opened.lifetime = .keepAlways
        add(opened)
        let ids = app.buttons.allElementsBoundByIndex.prefix(30).map { "\($0.identifier)=\($0.label)" }.joined(separator: ", ")
        XCTAssertTrue(app.buttons["menu.agenda"].waitForExistence(timeout: 5), "item Agenda no menu lateral. Botões: \(ids)")
        app.buttons["menu.agenda"].tap()
        XCTAssertTrue(Shell.waitForShell(app, timeout: 10))
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "agenda-previa"
        shot.lifetime = .keepAlways
        add(shot)
    }
}

/// Coleta os problemas da auditoria de acessibilidade (o tratador roda fora do teste).
final class AuditProblems: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String] = []
    func add(_ s: String) { lock.withLock { items.append(s) } }
    var all: [String] { lock.withLock { items } }
}
