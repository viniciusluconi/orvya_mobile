import XCTest

/// Fluxos principais do grupo Conta contra o backend real: Meu perfil, Configurações (equipes e tabelas), Plano de uso,
/// Suporte e Pesquisa. Os dados criados são apagados no próprio teste.
final class AccountFlowTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testProfileNicknameEditAndRestore() throws {
        let app = try AccountUI.launchSignedIn()
        AccountUI.openMore(app, "profile")
        XCTAssertTrue(app.buttons["profile.identification"].waitForExistence(timeout: 10))
        app.buttons["profile.identification"].tap()

        let nickname = app.textFields["profile.nickname"]
        XCTAssertTrue(nickname.waitForExistence(timeout: 10))
        let original = (nickname.value as? String).flatMap { $0 == "Apelido" ? nil : $0 } ?? ""
        let temporary = "Apelido \(AccountUI.suffix())"
        AccountUI.replaceText(nickname, with: temporary)
        let save = app.buttons["account.salvar"]
        XCTAssertTrue(save.isEnabled)
        save.tap()
        XCTAssertTrue(app.otherElements["toast"].waitForExistence(timeout: 15) || app.staticTexts["Perfil atualizado."].waitForExistence(timeout: 5))

        // Restaura o apelido original.
        AccountUI.replaceText(nickname, with: original)
        if save.isEnabled {
            save.tap()
            XCTAssertTrue(app.staticTexts["Perfil atualizado."].waitForExistence(timeout: 15))
        }
    }

    func testProfileSectionsOpen() throws {
        let app = try AccountUI.launchSignedIn()
        AccountUI.openMore(app, "profile")
        XCTAssertTrue(app.buttons["profile.security"].waitForExistence(timeout: 10))
        app.buttons["profile.security"].tap()
        XCTAssertTrue(app.staticTexts["Sessão atual"].waitForExistence(timeout: 15), "a sessão do próprio aparelho aparece marcada")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        app.buttons["profile.notifications"].tap()
        XCTAssertTrue(app.switches["profile.push.tasks"].waitForExistence(timeout: 15), "coluna Celular das tarefas delegadas")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        app.buttons["profile.privacy"].tap()
        XCTAssertTrue(app.switches["profile.adOptOut"].waitForExistence(timeout: 15))
    }

    func testAdminTeamCreateAndDelete() throws {
        let app = try AccountUI.launchSignedIn()
        AccountUI.openMore(app, "admin")
        XCTAssertTrue(app.buttons["admin.teams"].waitForExistence(timeout: 10))
        app.buttons["admin.teams"].tap()

        let add = app.buttons["account.novo"]
        XCTAssertTrue(add.waitForExistence(timeout: 15))
        add.tap()
        let name = "Equipe \(AccountUI.suffix())"
        let field = app.textFields["admin.team.name"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(name)
        app.buttons["admin.team.members"].tap()
        // Primeira pessoa da lista de membros.
        let firstMember = app.cells.firstMatch
        XCTAssertTrue(firstMember.waitForExistence(timeout: 15))
        firstMember.tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let save = app.buttons["account.salvar"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        save.tap()

        let row = app.descendants(matching: .any)["admin.team.\(name)"]
        XCTAssertTrue(row.waitForExistence(timeout: 15), "a equipe criada aparece na lista")
        row.swipeLeft()
        app.buttons["Excluir"].firstMatch.tap()
        AccountUI.tapDialogButton(app, "Excluir")
        XCTAssertTrue(app.staticTexts["A equipe foi excluída."].waitForExistence(timeout: 15))
        XCTAssertFalse(row.waitForExistence(timeout: 3))
    }

    func testAdminTitleItemCreateAndDelete() throws {
        let app = try AccountUI.launchSignedIn()
        AccountUI.openMore(app, "admin")
        XCTAssertTrue(app.buttons["admin.tables"].waitForExistence(timeout: 10))
        app.buttons["admin.tables"].tap()
        let add = app.buttons["account.novo"]
        XCTAssertTrue(add.waitForExistence(timeout: 15))
        add.tap()
        let name = "Título \(AccountUI.suffix())"
        let field = app.textFields["admin.titleItem.name"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(name)
        app.buttons["account.salvar"].tap()
        let cell = app.staticTexts[name]
        XCTAssertTrue(cell.waitForExistence(timeout: 15))
        cell.swipeLeft()
        app.buttons["Excluir"].firstMatch.tap()
        AccountUI.tapDialogButton(app, "Excluir")
        XCTAssertTrue(app.staticTexts["Item excluído."].waitForExistence(timeout: 15))
    }

    func testAdminAccessListsTheSignedInUser() throws {
        let app = try AccountUI.launchSignedIn()
        AccountUI.openMore(app, "admin")
        XCTAssertTrue(app.buttons["admin.access"].waitForExistence(timeout: 10))
        app.buttons["admin.access"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["admin.member.\(AccountUI.coordinator)"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["account.novo"].exists)
    }

    func testPlanUsageShowsSubscriptionWithoutPurchase() throws {
        let app = try AccountUI.launchSignedIn()
        AccountUI.openMore(app, "plan")
        XCTAssertTrue(app.staticTexts["Usuários"].waitForExistence(timeout: 20), "limites e uso")
        // Nada de compra no iOS (App Review 3.1.1).
        for label in ["Contratar", "Pagar", "Pagar agora", "Fazer upgrade", "Alterar forma de pagamento"] {
            XCTAssertFalse(app.buttons[label].exists, label)
        }
    }

    func testSupportAndGlobalSearch() throws {
        let app = try AccountUI.launchSignedIn()
        AccountUI.openMore(app, "support")
        XCTAssertTrue(app.buttons["support.helpCenter"].waitForExistence(timeout: 15))

        AccountUI.openMore(app, "search")
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("a")
        XCTAssertTrue(app.staticTexts["Digite ao menos 2 caracteres"].waitForExistence(timeout: 5))
        field.typeText("ç")
        let hint = app.staticTexts["Digite ao menos 2 caracteres"]
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: hint)
        waitForExpectations(timeout: 15)
    }
}
