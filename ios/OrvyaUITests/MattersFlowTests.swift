import XCTest

/// Fluxos principais de Processos contra o backend real: lista, busca, filtros, cadastro, detalhe, andamento e exclusão.
final class MattersFlowTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testListSearchAndFilters() throws {
        let app = try mattersLaunchSignedIn()
        mattersOpenList(app)

        // Busca: um texto que não existe mostra o estado vazio da busca.
        let search = E2E.openHeaderSearch(app)
        search.tap()
        search.typeText("zzz-\(mattersUniqueTag())")
        XCTAssertTrue(app.staticTexts["Nenhum processo encontrado"].waitForExistence(timeout: 15))
        // A pesquisa em tela inteira fecha pelo X em círculo à direita do campo (não há mais "Cancelar").
        app.buttons["search.cancel"].firstMatch.tap()

        // Filtros: encerrados aparecem como etiqueta e podem ser removidos.
        app.buttons["matters.filtros"].tap()
        let status = app.segmentedControls["matters.filtro.situacao"]
        XCTAssertTrue(status.waitForExistence(timeout: 10))
        status.buttons["Encerrados"].tap()
        app.buttons["matters.filtro.aplicar"].tap()
        let chip = app.buttons["Remover filtro Situação: Encerrados"]
        XCTAssertTrue(chip.waitForExistence(timeout: 15))
        chip.tap()
        XCTAssertFalse(chip.waitForExistence(timeout: 2))
    }

    func testCreateOpenAddMovementAndDeleteMatter() throws {
        let app = try mattersLaunchSignedIn()
        mattersOpenList(app)
        let tag = mattersUniqueTag()

        // Cadastro: cliente do seed no polo ativo, qualificação Autor, assunto único.
        app.buttons["matters.novo"].tap()
        app.buttons["matters.novo.processo"].tap()
        XCTAssertTrue(app.buttons["matters.salvar"].waitForExistence(timeout: 10))
        app.segmentedControls["matters.form.tipo"].buttons["Extrajudicial"].tap()
        mattersPick(app, field: "matters.form.parte.nome", typing: "a")
        mattersPick(app, field: "matters.form.parte.qualificacao", typing: "Autor", choose: "Autor")
        let client = app.switches["matters.form.parte.cliente"].firstMatch
        XCTAssertTrue(client.waitForExistence(timeout: 5))
        if (client.value as? String) != "1" { client.tap() }
        let subject = app.descendants(matching: .any)["matters.form.assunto"].firstMatch
        if !subject.exists { app.swipeUp() }
        XCTAssertTrue(subject.waitForExistence(timeout: 5))
        subject.tap()
        subject.typeText("Assunto \(tag)")
        app.buttons["matters.salvar"].tap()

        // Detalhe aberto com a visão geral.
        XCTAssertTrue(app.descendants(matching: .any)["matters.visaoGeral"].waitForExistence(timeout: 20))
        // O título fica na barra de navegação; a visão geral traz só atividades, dados processuais e partes.
        XCTAssertTrue(app.staticTexts["Dados processuais"].exists || app.staticTexts["DADOS PROCESSUAIS"].exists)

        // Andamento manual pela aba Andamentos.
        app.buttons["matters.aba.events"].tap()
        let add = app.buttons["matters.andamentos.adicionar"]
        XCTAssertTrue(add.waitForExistence(timeout: 15))
        add.tap()
        let text = app.descendants(matching: .any)["matters.andamento.texto"].firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 10))
        text.tap()
        text.typeText("Andamento \(tag)")
        app.buttons["matters.andamento.salvar"].tap()
        XCTAssertTrue(app.staticTexts["Andamento \(tag)"].waitForExistence(timeout: 15))

        // Exclusão do processo (com confirmação).
        app.buttons["matters.detalhe.mais"].tap()
        app.buttons["matters.detalhe.excluir"].tap()
        let confirm = app.buttons["Excluir processo"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(app.descendants(matching: .any)["matters.lista"].waitForExistence(timeout: 20))
    }

    func testOpenExistingMatterTabs() throws {
        let app = try mattersLaunchSignedIn()
        mattersOpenList(app)
        let first = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "matters.row.")).firstMatch
        guard first.waitForExistence(timeout: 20) else { throw XCTSkip("seed sem processos visíveis") }
        first.tap()
        XCTAssertTrue(app.descendants(matching: .any)["matters.visaoGeral"].waitForExistence(timeout: 20))
        for (tab, content) in [("events", "matters.andamentos"), ("activities", "matters.atividades"), ("documents", "matters.documentos")] {
            app.buttons["matters.aba.\(tab)"].tap()
            XCTAssertTrue(app.descendants(matching: .any)[content].waitForExistence(timeout: 20), tab)
        }
        app.buttons["matters.aba.financial"].tap()
        XCTAssertTrue(app.segmentedControls["matters.financeiro.secao"].waitForExistence(timeout: 20))
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "processo-financeiro"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
