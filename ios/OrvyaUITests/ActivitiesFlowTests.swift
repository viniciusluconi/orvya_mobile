import XCTest

/// Fluxos principais de Atividades, Agenda, Menu e Avisos contra o backend do CI (seed de demonstração).
@MainActor
final class ActivitiesFlowTests: XCTestCase {
    /// Cria uma tarefa pela Agenda (com título novo na tabela), abre, conclui, reabre e exclui.
    func testCreateCompleteReopenAndDeleteTaskFromAgenda() throws {
        continueAfterFailure = false
        let app = try ActivitiesUI.launchSignedIn()
        Shell.open(app, "agenda")

        let add = app.buttons["activities.novo"]
        XCTAssertTrue(add.waitForExistence(timeout: 20), "menu Adicionar atividade")
        add.tap()
        ActivitiesUI.tapMenuItem(app, id: "activities.novo.TASK", label: "Tarefa")

        // Título: cadastra um item próprio da tabela (o servidor exige um título cadastrado).
        let title = app.buttons["activities.titulo"]
        XCTAssertTrue(title.waitForExistence(timeout: 10), "formulário da tarefa")
        title.tap()
        let newTitle = app.buttons["activities.tituloNovo"]
        XCTAssertTrue(newTitle.waitForExistence(timeout: 10))
        newTitle.tap()
        let name = ActivitiesUI.uniqueName("Tarefa")
        let field = app.textFields["activities.tituloNovo.nome"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(name)
        app.buttons["activities.tituloNovo.salvar"].tap()
        // O título escolhido aparece no campo de título (um link: o texto fica no rótulo dele).
        let chosen = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
        XCTAssertTrue(chosen.waitForExistence(timeout: 15), "o item cadastrado volta selecionado")

        let save = app.buttons["activities.salvar"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        save.tap()
        XCTAssertTrue(ActivitiesUI.waitGone(save, timeout: 20), "o formulário fecha depois de salvar")

        // A tarefa do dia aparece na lista da agenda (a linha é um botão: o título fica no rótulo dele).
        let row = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
        XCTAssertTrue(E2E.scrollTo(app, row), "a nova tarefa aparece na lista")
        row.tap()

        XCTAssertTrue(app.staticTexts["activities.detalhe.titulo"].waitForExistence(timeout: 15), "detalhe da atividade")
        let complete = app.buttons["activities.acoes.concluir"]
        XCTAssertTrue(complete.waitForExistence(timeout: 10))
        complete.tap()
        let result = app.textFields["activities.conclusao.resultado"]
        if result.waitForExistence(timeout: 5) {
            result.tap()
            result.typeText("Concluída pelo teste de interface.")
        }
        app.buttons["activities.conclusao.confirmar"].tap()
        let reopen = app.buttons["activities.acoes.reabrir"]
        XCTAssertTrue(reopen.waitForExistence(timeout: 20), "concluída, a ação passa a ser Reabrir")
        reopen.tap()
        ActivitiesUI.confirmDialog(app, id: "activities.reabrir.confirmar", label: "Reabrir")
        XCTAssertTrue(app.buttons["activities.acoes.concluir"].waitForExistence(timeout: 20), "reaberta")

        app.buttons["activities.mais"].tap()
        ActivitiesUI.tapMenuItem(app, id: "activities.excluir", label: "Excluir")
        ActivitiesUI.confirmDialog(app, id: "activities.excluir.confirmar", label: "Excluir")
        XCTAssertTrue(ActivitiesUI.waitGone(app.staticTexts["activities.detalhe.titulo"], timeout: 20), "o detalhe fecha depois de excluir")
    }

    /// O app abre na Agenda (o Início saiu), com o botão do menu lateral no topo à esquerda (no lugar do logotipo, que
    /// fica no topo do menu); a cápsula não tem mais o Menu, e o menu lateral traz os demais módulos.
    func testAppOpensOnAgendaWithSideMenu() throws {
        continueAfterFailure = false
        let app = try ActivitiesUI.launchSignedIn()
        XCTAssertTrue(app.segmentedControls["activities.agenda.modo"].waitForExistence(timeout: 20), "a Agenda é a tela de abertura")
        XCTAssertTrue(app.buttons["shell.menu"].firstMatch.exists, "o botão do menu lateral fica no topo da Agenda")
        XCTAssertFalse(Shell.tabButton(app, "Início").exists)
        XCTAssertFalse(Shell.tabButton(app, "Menu").exists, "o Menu saiu da cápsula")
        Shell.openMenu(app)
        XCTAssertTrue(app.descendants(matching: .any)["menu.logo"].firstMatch.waitForExistence(timeout: 5), "o logotipo do Orvya no topo do menu")
        XCTAssertTrue(app.buttons["more.contacts"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["more.workspace"].exists)
        XCTAssertFalse(app.buttons["more.workflows"].exists)
        XCTAssertFalse(app.buttons["more.integrations"].exists)
    }

    /// A agenda alterna entre lista, mês, semana e dia e abre os filtros.
    func testAgendaModesAndFilters() throws {
        continueAfterFailure = false
        let app = try ActivitiesUI.launchSignedIn()
        Shell.open(app, "agenda")
        let modes = app.segmentedControls["activities.agenda.modo"]
        XCTAssertTrue(modes.waitForExistence(timeout: 20))
        XCTAssertFalse(modes.buttons["Semana"].exists, "a agenda tem só Lista e Mês")
        for label in ["Mês", "Lista"] {
            modes.buttons[label].tap()
            XCTAssertTrue(app.collectionViews["activities.lista"].waitForExistence(timeout: 20), "conteúdo da visão \(label)")
        }
        app.buttons["activities.filtros"].tap()
        XCTAssertTrue(app.navigationBars["Filtros da agenda"].waitForExistence(timeout: 10))
        app.buttons["activities.filtros.aplicar"].tap()
        XCTAssertTrue(app.collectionViews["activities.lista"].waitForExistence(timeout: 20))
    }

    /// A aba Notificações mostra todas as notificações (ou o estado vazio), só com o filtro Não lidas e Lidas.
    func testAlertsTabLoadsAndSwitchesReadFilter() throws {
        continueAfterFailure = false
        let app = try ActivitiesUI.launchSignedIn()
        Shell.open(app, "alerts")
        let list = app.collectionViews["alerts.lista"]
        let empty = app.otherElements["state.empty"]
        XCTAssertTrue(list.waitForExistence(timeout: 20) || empty.exists, "lista ou estado vazio")
        let filter = app.segmentedControls["alerts.leitura"]
        XCTAssertTrue(filter.waitForExistence(timeout: 5))
        filter.buttons["Lidas"].tap()
        XCTAssertTrue(list.waitForExistence(timeout: 20) || app.otherElements["state.empty"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["alerts.aba.IMPORTANT"].exists, "sem filtros por categoria: só Não lidas e Lidas")
        XCTAssertTrue(app.navigationBars["Notificações"].exists)
    }
}
