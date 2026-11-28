import XCTest

/// Fluxos principais do Portal do Cliente, das Assinaturas eletrônicas (ODSign) e do Super Admin contra o backend real.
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

    func testSuperAdminPanelAccountsAndTenantDetail() throws {
        let app = try PlatformUI.launchSignedIn(PlatformUI.superAdmin)
        // O Super Admin do seed também coordena o Silva: o painel abre pelo menu Mais.
        PlatformUI.openMore(app, item: "more.superadmin")
        XCTAssertTrue(app.navigationBars["Super Admin"].waitForExistence(timeout: 15))

        app.buttons["superadmin.painel"].tap()
        XCTAssertTrue(app.navigationBars["Painel"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Situação dos serviços"].waitForExistence(timeout: 20) || app.staticTexts["Indicadores"].exists)
        app.navigationBars["Painel"].buttons.firstMatch.tap()

        app.buttons["superadmin.contas"].tap()
        XCTAssertTrue(app.navigationBars["Contas e usuários"].waitForExistence(timeout: 15))
        let silva = app.buttons["superadmin.escritorio.silva-associados"]
        var attempts = 0
        while !silva.exists && attempts < 8 {
            app.swipeUp()
            attempts += 1
        }
        XCTAssertTrue(silva.waitForExistence(timeout: 20), "o escritório Silva aparece na lista")
        silva.tap()
        XCTAssertTrue(app.navigationBars["Silva & Associados"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Plano e cobrança"].waitForExistence(timeout: 15) || app.staticTexts["Uso e limites"].exists)
    }

    func testCollaboratorHasNoSuperAdminEntry() throws {
        let app = try PlatformUI.launchSignedIn(PlatformUI.collaborator)
        app.tabBars.buttons["Mais"].tap()
        XCTAssertTrue(app.buttons["more.logout"].waitForExistence(timeout: 10) || app.navigationBars["Mais"].exists)
        for _ in 0..<4 { app.swipeUp() }
        XCTAssertFalse(app.buttons["more.superadmin"].exists, "sem papel de plataforma, o Super Admin não aparece")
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
