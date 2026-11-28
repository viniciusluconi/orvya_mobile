import XCTest

/// Fluxos principais do Portal do Cliente e das Assinaturas eletrônicas (ODSign) contra o backend real.
final class PlatformFlowTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testOdsignOpensFromMoreForCoordinator() throws {
        let app = try PlatformUI.launchSignedIn(PlatformUI.coordinator)
        PlatformUI.openMore(app, item: "more.odsign")
        XCTAssertTrue(app.navigationBars["Assinaturas eletrônicas"].waitForExistence(timeout: 15))
        // Sem conta ODSign conectada (CI): o administrador vê o convite para conectar pelo navegador; com conta, a lista.
        let state = PlatformUI.waitForAny([app.otherElements["odsign.naoConectado"], app.buttons["odsign.conectarWeb"],
                                           app.collectionViews["platform.lista"], app.tables["platform.lista"]])
        XCTAssertTrue(state, "a tela mostra a conexão ou a lista de envelopes")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "odsign-inicio"
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// O Super Admin não existe no app: nem para quem é da plataforma (o superadmin do seed também coordena o Silva).
    func testNoSuperAdminEntryEvenForPlatformStaff() throws {
        let app = try PlatformUI.launchSignedIn(PlatformUI.superAdmin)
        app.tabBars.buttons["Mais"].tap()
        XCTAssertTrue(app.buttons["more.logout"].waitForExistence(timeout: 10) || app.navigationBars["Mais"].exists)
        for _ in 0..<4 { app.swipeUp() }
        XCTAssertFalse(app.buttons["more.superadmin"].exists, "o Super Admin não faz parte do app do iPhone")
    }

    func testPortalClientBrowsesMattersPaymentsAndProfile() throws {
        let app = try PlatformUI.launchSignedIn(PlatformUI.portalClient)
        XCTAssertTrue(app.tabBars.buttons["Processos"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.navigationBars["Meus processos"].waitForExistence(timeout: 15))
        XCTAssertTrue(PlatformUI.waitForAny([app.collectionViews["platform.lista"], app.tables["platform.lista"], app.otherElements["state.empty"]]))

        app.tabBars.buttons["Pagamentos"].tap()
        XCTAssertTrue(app.navigationBars["Pagamentos"].waitForExistence(timeout: 15))

        app.tabBars.buttons["Novidades"].tap()
        XCTAssertTrue(app.navigationBars["Novidades"].waitForExistence(timeout: 15))

        app.tabBars.buttons["Perfil"].tap()
        XCTAssertTrue(app.navigationBars["Meu perfil"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["portal.editarPerfil"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["portal.deleteAccount"].exists)

        app.buttons["portal.editarPerfil"].tap()
        XCTAssertTrue(app.navigationBars["Meus dados"].waitForExistence(timeout: 10))
        app.buttons["Cancelar"].tap()

        app.buttons["portal.sair"].tap()
        app.sheets.buttons["Sair"].firstMatch.tap()
        XCTAssertTrue(app.textFields["login.email"].waitForExistence(timeout: 20), "voltou à tela de entrada")
    }
}
