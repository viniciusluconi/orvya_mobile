import XCTest

/// Fluxos principais de Atividades, Agenda, Início e Avisos contra o backend do CI (seed de demonstração).
@MainActor
final class ActivitiesFlowTests: XCTestCase {
    /// Cria uma tarefa pela Agenda (com título novo na tabela), abre, conclui, reabre e exclui.
    func testCreateCompleteReopenAndDeleteTaskFromAgenda() throws {
        continueAfterFailure = false
        let app = try ActivitiesUI.launchSignedIn()
        app.tabBars.buttons["Agenda"].tap()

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
        XCTAssertTrue(app.staticTexts[name].waitForExistence(timeout: 15), "o item cadastrado volta selecionado")

        let save = app.buttons["activities.salvar"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        save.tap()
        XCTAssertTrue(ActivitiesUI.waitGone(save, timeout: 20), "o formulário fecha depois de salvar")

        // A tarefa do dia aparece na agenda; a busca encontra pelo título.
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        search.typeText(name)
        let row = app.staticTexts[name].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20), "a nova tarefa aparece na lista")
        row.tap()

        XCTAssertTrue(app.staticTexts["activities.detalhe.titulo"].waitForExistence(timeout: 15), "detalhe da atividade")
        let complete = app.buttons["activities.concluir"]
        XCTAssertTrue(complete.waitForExistence(timeout: 10))
        complete.tap()
        let result = app.textFields["activities.conclusao.resultado"]
        if result.waitForExistence(timeout: 5) {
            result.tap()
            result.typeText("Concluída pelo teste de interface.")
        }
        app.buttons["activities.conclusao.confirmar"].tap()
        let reopen = app.buttons["activities.reabrir"]
        XCTAssertTrue(reopen.waitForExistence(timeout: 20), "concluída, a ação passa a ser Reabrir")
        reopen.tap()
        ActivitiesUI.confirmDialog(app, id: "activities.reabrir.confirmar", label: "Reabrir")
        XCTAssertTrue(app.buttons["activities.concluir"].waitForExistence(timeout: 20), "reaberta")

        app.buttons["activities.mais"].tap()
        ActivitiesUI.tapMenuItem(app, id: "activities.excluir", label: "Excluir")
        ActivitiesUI.confirmDialog(app, id: "activities.excluir.confirmar", label: "Excluir")
        XCTAssertTrue(ActivitiesUI.waitGone(app.staticTexts["activities.detalhe.titulo"], timeout: 20), "o detalhe fecha depois de excluir")
    }

    /// O Início abre com o emblema e os compromissos, sem listas de tarefas no app.
    func testWorkspaceShowsSummary() throws {
        continueAfterFailure = false
        let app = try ActivitiesUI.launchSignedIn()
        app.tabBars.buttons["Início"].tap()
        XCTAssertTrue(app.images["workspace.emblema"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Compromissos"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["workspace.metrica"].firstMatch.waitForExistence(timeout: 20))
        XCTAssertFalse(app.staticTexts["Calendário"].exists)
        app.tabBars.buttons["Mais"].tap()
        XCTAssertTrue(app.buttons["more.contacts"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["more.workspace"].exists)
        XCTAssertFalse(app.buttons["more.workflows"].exists)
        XCTAssertFalse(app.buttons["more.integrations"].exists)
    }

    /// A agenda alterna entre lista, mês, semana e dia e abre os filtros.
    func testAgendaModesAndFilters() throws {
        continueAfterFailure = false
        let app = try ActivitiesUI.launchSignedIn()
        app.tabBars.buttons["Agenda"].tap()
        let modes = app.segmentedControls["activities.agenda.modo"]
        XCTAssertTrue(modes.waitForExistence(timeout: 20))
        for label in ["Mês", "Semana", "Dia", "Lista"] {
            modes.buttons[label].tap()
            XCTAssertTrue(app.collectionViews["activities.lista"].waitForExistence(timeout: 20), "conteúdo da visão \(label)")
        }
        app.buttons["activities.filtros"].tap()
        XCTAssertTrue(app.navigationBars["Filtros da agenda"].waitForExistence(timeout: 10))
        app.buttons["activities.filtros.aplicar"].tap()
        XCTAssertTrue(app.collectionViews["activities.lista"].waitForExistence(timeout: 20))
    }

    /// Os avisos abrem pelo sino do Início, carregam as notificações (ou o estado vazio) e trocam entre Não lidas e Lidas.
    func testAlertsTabLoadsAndSwitchesReadFilter() throws {
        continueAfterFailure = false
        let app = try ActivitiesUI.launchSignedIn()
        app.tabBars.buttons["Início"].tap()
        let bell = app.buttons["workspace.avisos"]
        XCTAssertTrue(bell.waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["workspace.pesquisa"].exists, "pesquisa ao lado do emblema")
        bell.tap()
        let list = app.collectionViews["alerts.lista"]
        let empty = app.otherElements["state.empty"]
        XCTAssertTrue(list.waitForExistence(timeout: 20) || empty.exists, "lista ou estado vazio")
        let filter = app.segmentedControls["alerts.leitura"]
        XCTAssertTrue(filter.waitForExistence(timeout: 5))
        filter.buttons["Lidas"].tap()
        XCTAssertTrue(list.waitForExistence(timeout: 20) || app.otherElements["state.empty"].waitForExistence(timeout: 5))
        app.buttons["alerts.aba.IMPORTANT"].tap()
        XCTAssertTrue(app.navigationBars["Notificações"].exists)
    }
}
