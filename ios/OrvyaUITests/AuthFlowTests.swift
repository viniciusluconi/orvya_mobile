import XCTest

/// Entrada, sessão persistida no Keychain e saída, contra o backend real.
final class AuthFlowTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    func testLoginPersistsSessionAcrossRelaunchAndLogout() throws {
        let app = try E2E.app()
        app.launch()
        try E2E.login(app)
        XCTAssertTrue(E2E.waitForTabs(app), "barra de abas do escritório depois do login")
        E2E.attach(self, app, "inicio-depois-do-login")

        // Reabrir sem limpar: a sessão vem do Keychain e o /auth/me confirma no servidor.
        app.terminate()
        let again = try E2E.app(reset: false)
        again.launch()
        XCTAssertTrue(E2E.waitForTabs(again), "sessão mantida ao reabrir")

        Shell.openAccount(again)
        let logout = again.buttons["more.logout"]
        for _ in 0..<4 where !(logout.exists && logout.isHittable) { again.swipeUp() }
        XCTAssertTrue(logout.waitForExistence(timeout: 10))
        logout.tap()
        XCTAssertTrue(again.buttons["welcome.login"].waitForExistence(timeout: 20), "volta para as boas-vindas")
    }

    @MainActor
    func testWrongPasswordShowsServerMessage() throws {
        let (_, _) = try E2E.requireServer()
        let app = try E2E.app()
        app.launch()
        app.openEmailLogin()
        let field = app.textFields["login.email"]
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        field.tap()
        field.typeText("autonomo@silva.demo")
        let password = app.secureTextFields["login.password"]
        password.tap()
        password.typeText("senha-errada-123")
        app.buttons["login.submit"].tap()
        let error = app.staticTexts["login.error"]
        XCTAssertTrue(error.waitForExistence(timeout: 20))
        XCTAssertFalse(error.label.contains("Sem conexão"), error.label)
    }

    @MainActor
    func testPortalClientOpensPortal() throws {
        let app = try E2E.app()
        app.launch()
        try E2E.login(app, email: "cliente@silva.demo")
        XCTAssertTrue(Shell.waitForShell(app, timeout: 45) || app.navigationBars.firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(Shell.tabButton(app, "Meus processos").waitForExistence(timeout: 15), "abas do portal")
        XCTAssertFalse(app.buttons["shell.menu"].exists, "o portal não mostra o menu lateral do escritório")
        XCTAssertFalse(app.buttons["more.matters"].exists || app.buttons["more.agenda"].exists, "o portal não mostra os módulos do escritório")
        E2E.attach(self, app, "portal-do-cliente")
    }
}
