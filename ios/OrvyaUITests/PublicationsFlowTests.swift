import XCTest

/// Fluxos de Publicações, Monitor de buscas e Workflows contra o backend real (seed de demonstração, escritório Silva).
/// Os registros criados aqui levam um sufixo único e são retirados no fim do próprio teste.
final class PublicationsFlowTests: XCTestCase {
    private typealias UI = PublicationsUITest

    /// Rola a tela até o elemento ficar tocável (listas longas: as ações ficam no fim da página).
    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication, attempts: Int = 6) {
        var n = 0
        while (!element.exists || !element.isHittable) && n < attempts {
            app.swipeUp()
            n += 1
        }
    }

    @MainActor
    func testPublicationsListOpensDetailAndSettings() throws {
        continueAfterFailure = false
        let app = try UI.launchSignedIn()
        UI.openMore(app, module: "publications")
        XCTAssertTrue(UI.element(app, "publications.lista").waitForExistence(timeout: 20), "lista de publicações")
        XCTAssertTrue(UI.element(app, "publications.abas").exists, "abas Recebidas/Concluídas/Dispensadas")

        let first = UI.element(app, "publications.item")
        XCTAssertTrue(first.waitForExistence(timeout: 20), "o seed tem publicações recebidas")
        first.tap()
        XCTAssertTrue(UI.element(app, "publications.detalhe").waitForExistence(timeout: 20), "página da publicação")
        XCTAssertTrue(UI.element(app, "publications.texto").waitForExistence(timeout: 10) || app.staticTexts["Conteúdo da publicação não informado."].exists)
        app.navigationBars.buttons.element(boundBy: 0).tap()

        let menu = UI.element(app, "publications.menu")
        XCTAssertTrue(menu.waitForExistence(timeout: 10))
        menu.tap()
        app.buttons["Configurar publicações"].firstMatch.tap()
        XCTAssertTrue(UI.element(app, "publications.pesquisas.lista").waitForExistence(timeout: 20), "configurações de publicações")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "nomes do plano em uso")).firstMatch.waitForExistence(timeout: 10))
    }

    @MainActor
    func testImportedPublicationIsDiscardedRestoredAndExcluded() throws {
        continueAfterFailure = false
        let app = try UI.launchSignedIn()
        UI.openMore(app, module: "publications")
        XCTAssertTrue(UI.element(app, "publications.lista").waitForExistence(timeout: 20))

        // Importar uma publicação colando o CSV.
        let suffix = UI.suffix()
        UI.element(app, "publications.menu").tap()
        app.buttons["Importar publicações"].firstMatch.tap()
        let segment = app.segmentedControls.buttons["Colar conteúdo"]
        XCTAssertTrue(segment.waitForExistence(timeout: 10))
        segment.tap()
        let field = UI.element(app, "publications.importar.texto")
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("data;diario;conteudo;cnj\n\(UI.todayBR());DJE-UI;Intimação \(suffix): manifeste-se no prazo de 5 dias.;")
        UI.element(app, "publications.importar.enviar").tap()
        XCTAssertTrue(UI.element(app, "publications.lista").waitForExistence(timeout: 20), "a folha fecha depois de importar")

        // Encontrar pela busca e abrir.
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        search.typeText(suffix)
        // Espera a linha da própria importada (as do seed continuam na tela até a busca responder).
        let item = UI.containing(app, suffix)
        XCTAssertTrue(item.waitForExistence(timeout: 30), "a importada aparece em Recebidas")
        item.tap()
        XCTAssertTrue(UI.element(app, "publications.detalhe").waitForExistence(timeout: 20))
        XCTAssertTrue(UI.containing(app, suffix).waitForExistence(timeout: 10), "a página aberta é a da importada")

        // Dispensar → Restaurar → Não é do escritório.
        let discard = UI.element(app, "publications.dispensar")
        reveal(discard, in: app)
        discard.tap()
        UI.confirm(app, "Dispensar")
        let restore = UI.element(app, "publications.restaurar")
        XCTAssertTrue(restore.waitForExistence(timeout: 20), "dispensada pode ser restaurada")
        reveal(restore, in: app)
        restore.tap()
        let exclude = UI.element(app, "publications.naoEDoEscritorio")
        XCTAssertTrue(UI.element(app, "publications.concluir").waitForExistence(timeout: 20), "voltou para Recebidas")
        reveal(exclude, in: app)
        exclude.tap()
        UI.confirm(app, "Excluir do aplicativo")
        XCTAssertTrue(UI.element(app, "toast").waitForExistence(timeout: 20), "aviso de exclusão")
    }

    @MainActor
    func testLawsuitMonitorOpensNewSearchFormWithQuota() throws {
        continueAfterFailure = false
        let app = try UI.launchSignedIn()
        UI.openMore(app, module: "lawsuitSearch")
        XCTAssertTrue(UI.element(app, "lawsuit.lista").waitForExistence(timeout: 20), "Monitor de buscas")
        let batch = app.segmentedControls.buttons["Advogado"]
        XCTAssertTrue(batch.waitForExistence(timeout: 10))
        batch.tap()
        XCTAssertTrue(UI.element(app, "lawsuit.item").waitForExistence(timeout: 20), "o seed tem uma busca pela OAB")
        UI.element(app, "lawsuit.item").tap()
        XCTAssertTrue(UI.element(app, "lawsuit.detalhe").waitForExistence(timeout: 20), "detalhe da busca")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        UI.element(app, "lawsuit.novo").tap()
        XCTAssertTrue(UI.element(app, "lawsuit.nova.formulario").waitForExistence(timeout: 20), "formulário de nova busca")
        XCTAssertTrue(UI.element(app, "lawsuit.nova.oab").waitForExistence(timeout: 10), "aberto pela aba Advogado, começa pela OAB")
        let quota = UI.element(app, "lawsuit.vagas")
        reveal(quota, in: app)
        XCTAssertTrue(quota.exists, "vagas de monitoramento")
    }

    @MainActor
    func testWorkflowIsCreatedWithAStepAndDeleted() throws {
        continueAfterFailure = false
        let app = try UI.launchSignedIn()
        UI.openMore(app, module: "workflows")
        let create = UI.element(app, "workflows.novo")
        let createEmpty = UI.element(app, "workflows.novo.vazio")
        XCTAssertTrue(create.waitForExistence(timeout: 20) || createEmpty.exists, "a coordenadora cria workflows")
        (create.exists ? create : createEmpty).tap()

        let title = "Workflow \(UI.suffix())"
        let titleField = UI.element(app, "workflows.titulo")
        XCTAssertTrue(titleField.waitForExistence(timeout: 20))
        titleField.tap()
        titleField.typeText(title)
        UI.element(app, "workflows.adicionarEtapa").tap()
        let stepTitle = UI.element(app, "workflows.etapa.titulo")
        XCTAssertTrue(stepTitle.waitForExistence(timeout: 10))
        stepTitle.tap()
        stepTitle.typeText("Minutar peça")
        UI.element(app, "workflows.etapa.salvar").tap()
        XCTAssertTrue(UI.element(app, "workflows.etapa").waitForExistence(timeout: 10), "a etapa entra na lista")
        UI.element(app, "workflows.salvar").tap()

        let row = UI.containing(app, title)
        XCTAssertTrue(row.waitForExistence(timeout: 20), "o workflow aparece na lista")
        row.swipeLeft()
        app.buttons["Excluir"].firstMatch.tap()
        UI.confirm(app, "Excluir mesmo assim")
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: row)
        waitForExpectations(timeout: 20)
    }
}
