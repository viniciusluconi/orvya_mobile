import XCTest

/// Fluxos principais do Financeiro e das Cobranças contra o backend do CI (coordenadora do escritório Silva).
final class FinancialFlowTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testCreateSettleAndDeleteIncomeEntry() throws {
        let app = try FinancialUI.launchSignedIn(self)
        FinancialUI.openModule(app, "more.financial")
        XCTAssertTrue(FinancialUI.element(app, "financial.lista").waitForExistence(timeout: 20), "lista de lançamentos")

        let name = FinancialUI.unique("Entrada")
        FinancialUI.element(app, "financial.novo").tap()
        FinancialUI.tapChoice(app, "Outras Entradas")

        let contact = FinancialUI.element(app, "picker.contact")
        XCTAssertTrue(contact.waitForExistence(timeout: 10))
        contact.tap()
        XCTAssertTrue(app.navigationBars["Recebida de"].waitForExistence(timeout: 10), "busca de contatos")
        let lists = app.collectionViews
        let firstContact = lists.element(boundBy: max(0, lists.count - 1)).buttons.firstMatch
        XCTAssertTrue(firstContact.waitForExistence(timeout: 15), "contatos do seed")
        firstContact.tap()

        FinancialUI.type(app, into: "financial.descricao", name)
        FinancialUI.type(app, into: "financial.valor", "12,34")
        let category = app.buttons.containing(NSPredicate(format: "label BEGINSWITH %@", "Categoria")).firstMatch
        XCTAssertTrue(category.waitForExistence(timeout: 5))
        category.tap()
        FinancialUI.tapChoice(app, "Honorários")
        FinancialUI.element(app, "financial.salvar").tap()
        XCTAssertTrue(FinancialUI.waitToast(app, containing: "lançamento foi salvo"), "confirmação do servidor")

        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        search.typeText(name)
        let row = app.cells.containing(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20), "lançamento criado na lista")

        row.swipeRight()
        FinancialUI.tapChoice(app, "Recebida")
        let confirm = FinancialUI.element(app, "financial.baixa.confirmar")
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        confirm.tap()
        XCTAssertTrue(FinancialUI.waitToast(app, containing: "Baixa registrada"))

        let settledRow = app.cells.containing(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
        XCTAssertTrue(settledRow.waitForExistence(timeout: 15))
        settledRow.swipeLeft()
        FinancialUI.tapChoice(app, "Excluir")
        FinancialUI.tapChoice(app, "Excluir")
        XCTAssertTrue(FinancialUI.waitToast(app, containing: "foi excluído"))
    }

    func testEntryDetailShowsAttachmentsAndActions() throws {
        let app = try FinancialUI.launchSignedIn(self)
        FinancialUI.openModule(app, "more.financial")
        let list = FinancialUI.element(app, "financial.lista")
        XCTAssertTrue(list.waitForExistence(timeout: 20))
        let firstRow = FinancialUI.element(app, "financial.lancamento")
        guard firstRow.waitForExistence(timeout: 20) else { throw XCTSkip("mês sem lançamentos") }
        firstRow.tap()
        XCTAssertTrue(FinancialUI.element(app, "financial.detalhe").waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Anexos do lançamento"].waitForExistence(timeout: 5))
    }

    func testTabsCashFlowBillsAndSettings() throws {
        let app = try FinancialUI.launchSignedIn(self)
        FinancialUI.openModule(app, "more.financial")
        XCTAssertTrue(FinancialUI.element(app, "financial.lista").waitForExistence(timeout: 20))

        FinancialUI.element(app, "financial.aba.cashFlow").tap()
        XCTAssertTrue(FinancialUI.element(app, "financial.fluxo").waitForExistence(timeout: 20), "fluxo de caixa")
        XCTAssertTrue(FinancialUI.element(app, "financial.exportar").waitForExistence(timeout: 10))

        FinancialUI.element(app, "financial.aba.bills").tap()
        XCTAssertTrue(FinancialUI.element(app, "financial.faturas.visao").waitForExistence(timeout: 10))
        XCTAssertTrue(FinancialUI.element(app, "financial.afaturar").waitForExistence(timeout: 20))
        app.buttons["Faturas emitidas"].tap()
        XCTAssertTrue(FinancialUI.element(app, "financial.faturas").waitForExistence(timeout: 20))

        FinancialUI.element(app, "financial.aba.honoraries").tap()
        XCTAssertTrue(FinancialUI.element(app, "financial.honorarios.aba").waitForExistence(timeout: 20))

        FinancialUI.element(app, "financial.aba.settings").tap()
        FinancialUI.element(app, "financial.config.contas").tap()
        XCTAssertTrue(FinancialUI.element(app, "financial.contas").waitForExistence(timeout: 20))
    }

    func testCreateAndDeleteCostCenter() throws {
        let app = try FinancialUI.launchSignedIn(self)
        FinancialUI.openModule(app, "more.financial")
        XCTAssertTrue(FinancialUI.element(app, "financial.lista").waitForExistence(timeout: 20))
        FinancialUI.element(app, "financial.aba.settings").tap()
        FinancialUI.element(app, "financial.config.centros").tap()
        XCTAssertTrue(FinancialUI.element(app, "financial.centros").waitForExistence(timeout: 20))

        let name = FinancialUI.unique("Centro")
        FinancialUI.element(app, "financial.novo").tap()
        FinancialUI.type(app, into: "financial.nome", name)
        FinancialUI.element(app, "financial.salvar").tap()
        XCTAssertTrue(FinancialUI.waitToast(app, containing: "centro de custo foi adicionado"))

        let row = app.cells.containing(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15))
        row.swipeLeft()
        FinancialUI.tapChoice(app, "Excluir")
        FinancialUI.tapChoice(app, "Excluir")
        XCTAssertTrue(FinancialUI.waitToast(app, containing: "centro de custo foi excluído"))
    }

    func testChargesOpensListOrCredentialingHint() throws {
        let app = try FinancialUI.launchSignedIn(self)
        FinancialUI.openModule(app, "more.charges")
        let list = FinancialUI.element(app, "financial.cobrancas.lista")
        let hint = app.staticTexts["Credencie uma conta para emitir cobranças"]
        let deadline = Date().addingTimeInterval(30)
        while Date() < deadline && !list.exists && !hint.exists { _ = list.waitForExistence(timeout: 1) }
        XCTAssertTrue(list.exists || hint.exists, "Cobranças mostra a lista ou o convite para credenciar uma conta")
        if list.exists {
            XCTAssertTrue(FinancialUI.element(app, "financial.cobrancas.resumo").waitForExistence(timeout: 20))
        }
    }

    func testCollaboratorDoesNotSeeFinancial() throws {
        let app = try FinancialUI.launchSignedIn(self, email: "colaborador@silva.demo")
        app.tabBars.buttons["Mais"].tap()
        XCTAssertTrue(FinancialUI.element(app, "more.profile").waitForExistence(timeout: 10))
        XCTAssertFalse(FinancialUI.element(app, "more.financial").exists, "sem acesso ao financeiro, o item não aparece")
        XCTAssertFalse(FinancialUI.element(app, "more.charges").exists)
    }
}
