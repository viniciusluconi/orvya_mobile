import XCTest

/// Testes de interface sem servidor: boas-vindas, folha Entrar, entrada e cadastro por e-mail, acessibilidade e tema
/// escuro.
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

    func testWelcomeScreenAppearsSignedOut() {
        let app = launch()
        XCTAssertTrue(app.buttons["welcome.login"].waitForExistence(timeout: 15), "Já tenho uma conta")
        XCTAssertFalse(app.buttons["Começar agora"].exists, "no iPhone, as boas-vindas têm só o Já tenho uma conta")
        XCTAssertFalse(app.textFields["login.email"].exists, "a entrada por e-mail fica atrás da folha Entrar")
    }

    func testSignInSheetOffersGoogleAppleAndEmail() {
        let app = launch()
        XCTAssertTrue(app.buttons["welcome.login"].waitForExistence(timeout: 15))
        app.buttons["welcome.login"].tap()
        XCTAssertTrue(app.staticTexts["Entrar"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["login.google"].exists)
        XCTAssertTrue(app.buttons["login.apple"].exists)
        XCTAssertTrue(app.buttons["authSheet.email"].exists)
        app.buttons["authSheet.cancel"].tap()
        XCTAssertTrue(app.buttons["welcome.login"].waitForExistence(timeout: 5), "Cancelar volta às boas-vindas")
    }

    func testFirstStepsSheetOffersSignupWithGoogleAppleAndEmail() {
        let app = launch()
        XCTAssertTrue(app.buttons["welcome.start"].waitForExistence(timeout: 15), "Primeiros passos nas boas-vindas")
        app.buttons["welcome.start"].tap()
        XCTAssertTrue(app.staticTexts["Primeiros passos"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["login.google"].exists)
        XCTAssertTrue(app.buttons["login.apple"].exists)
        XCTAssertTrue(app.buttons["authSheet.signupEmail"].exists)
        app.buttons["authSheet.signupEmail"].tap()
        XCTAssertTrue(app.buttons["signup.close"].waitForExistence(timeout: 5), "o e-mail abre o cadastro")
        app.buttons["signup.close"].tap()
        XCTAssertTrue(app.buttons["welcome.start"].waitForExistence(timeout: 5))
    }

    func testEmailLoginScreen() {
        let app = launch()
        XCTAssertTrue(app.openEmailLogin(timeout: 15))
        XCTAssertTrue(app.secureTextFields["login.password"].exists)
        XCTAssertFalse(app.buttons["login.submit"].isEnabled, "Entrar fica desabilitado sem e-mail e senha")
        XCTAssertTrue(app.buttons["login.forgot"].exists)
        XCTAssertTrue(app.buttons["login.invite"].exists)
        XCTAssertTrue(app.buttons["login.signup"].exists, "Crie uma conta nova no rodapé")
        app.buttons["login.close"].tap()
        XCTAssertTrue(app.buttons["welcome.login"].waitForExistence(timeout: 5), "o X volta às boas-vindas")
    }

    func testSignupByEmailFromTheLoginFooter() {
        let app = launch()
        XCTAssertTrue(app.openEmailLogin(timeout: 15))
        app.buttons["login.signup"].tap()
        let email = app.textFields["signup.email"]
        XCTAssertTrue(email.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["signup.continue"].isEnabled, "Continuar só com um e-mail válido")
        email.tap()
        email.typeText("ana@silva.adv.br")
        XCTAssertTrue(app.buttons["signup.continue"].isEnabled)
        app.buttons["signup.continue"].tap()
        XCTAssertTrue(app.textFields["signup.name"].waitForExistence(timeout: 5), "segunda etapa: nome, celular e senha")
        XCTAssertFalse(app.buttons["signup.submit"].isEnabled)
    }

    func testLoginShowsNetworkErrorWithoutServer() {
        let app = launch()
        XCTAssertTrue(app.openEmailLogin(timeout: 15))
        let email = app.textFields["login.email"]
        email.tap()
        email.typeText("ana@exemplo.com.br")
        let password = app.secureTextFields["login.password"]
        password.tap()
        password.typeText("senha-qualquer")
        app.buttons["login.submit"].tap()
        let error = app.staticTexts["login.error"]
        XCTAssertTrue(error.waitForExistence(timeout: 20))
        XCTAssertTrue(error.label.contains("Sem conexão"), error.label)
    }

    func testForgotPasswordNavigation() {
        let app = launch()
        XCTAssertTrue(app.openEmailLogin(timeout: 15))
        app.buttons["login.forgot"].tap()
        XCTAssertTrue(app.navigationBars["Recuperar senha"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.textFields["forgot.email"].exists)
    }

    func testAccessibilityAuditOnWelcomeAndLogin() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["welcome.login"].waitForExistence(timeout: 15))
        // Boas-vindas sem o Dynamic Type na auditoria: a Agenda de exemplo é uma ilustração em escala fixa, fora do
        // VoiceOver, e o título tem tamanho calculado pela largura da tela. O texto máximo nesta tela é conferido em
        // testDarkModeAndLargestText.
        try audit(app, screen: "boas-vindas", types: [.contrast, .elementDetection, .hitRegion, .sufficientElementDescription])
        XCTAssertTrue(app.openEmailLogin(timeout: 15))
        try audit(app, screen: "entrada por e-mail")
    }

    private func audit(_ app: XCUIApplication, screen: String,
                       types: XCUIAccessibilityAuditType = [.dynamicType, .contrast, .elementDetection, .hitRegion, .sufficientElementDescription]) throws {
        let problems = AuditProblems()
        try app.performAccessibilityAudit(for: types) { issue in
            problems.add("\(issue.compactDescription) — \(issue.element?.identifier ?? "") \(issue.element?.label ?? "")")
            return true
        }
        // Numa linha só: o log do CI mostra só a linha do erro.
        XCTAssertTrue(problems.all.isEmpty, "\(screen): " + problems.all.joined(separator: " ‖ "))
    }

    func testDarkModeAndLargestText() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-reset-session", "-UIUserInterfaceStyle", "dark",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launchEnvironment["ORVYA_BASE_URL"] = "http://127.0.0.1:9"
        app.launch()
        XCTAssertTrue(app.buttons["welcome.login"].waitForExistence(timeout: 15))
        attach(app, "boas-vindas-escuro-texto-maximo")
        let opened = app.openEmailLogin(timeout: 15)
        let buttons = opened ? "" : app.buttons.allElementsBoundByIndex.prefix(25).map { "\($0.identifier)=\($0.label)" }.joined(separator: ", ")
        XCTAssertTrue(opened, "Sem a entrada por e-mail. Botões: \(buttons)")
        attach(app, "entrada-escuro-texto-maximo")
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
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
