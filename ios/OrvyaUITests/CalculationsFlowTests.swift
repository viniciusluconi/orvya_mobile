import XCTest

/// Fluxos de Cálculos, Relatórios, Painéis e Análise com IA contra o backend real do CI (seed de demonstração).
final class CalculationsFlowTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// Abre a lista de cálculos de atualização (direto ou pelo cartão, conforme os cálculos previdenciários).
    @MainActor
    private func openDebtList(_ app: XCUIApplication) throws {
        guard CalcUI.openModule(app, "calculations") else { throw XCTSkip("Plano sem Cálculos.") }
        let card = app.buttons["calculations.card.atualizacao"]
        if card.waitForExistence(timeout: 8) { card.tap() }
        XCTAssertTrue(app.buttons["calculations.novo"].waitForExistence(timeout: 15), "botão Novo cálculo")
    }

    @MainActor
    func testCreateCalculateViewMemoryAndDeleteDebtCalculation() throws {
        let app = try CalcUI.launchSignedIn()
        try openDebtList(app)
        app.buttons["calculations.novo"].tap()

        let description = app.textFields["calculations.descricao"]
        XCTAssertTrue(description.waitForExistence(timeout: 10))
        description.tap()
        description.typeText(CalcUI.uniqueName("Cálculo"))

        // Sem correção e sem juros: o motor calcula sem séries de índices.
        CalcUI.choose(app, picker: "calculations.indice", option: "Sem correção")
        CalcUI.choose(app, picker: "calculations.juros", option: "Sem juros")

        let item = app.buttons["calculations.parcela"].firstMatch
        for _ in 0..<6 where !item.isHittable { app.swipeUp() }
        item.tap()
        let date = app.buttons["calculations.parcela.data"]
        XCTAssertTrue(date.waitForExistence(timeout: 5))
        date.tap()
        let value = app.textFields["calculations.parcela.valor"]
        XCTAssertTrue(value.waitForExistence(timeout: 5))
        value.tap()
        value.typeText("1000,00")
        app.buttons["calculations.parcela.ok"].tap()

        app.buttons["calculations.salvar"].tap()
        XCTAssertTrue(CalcUI.waitForToast(app, containing: "Cálculo salvo"), "rascunho salvo")

        let run = app.buttons["calculations.calcular"]
        for _ in 0..<8 where !run.isHittable { app.swipeUp() }
        run.tap()
        XCTAssertTrue(app.collectionViews["calculations.memoria.lista"].waitForExistence(timeout: 30) || app.tables["calculations.memoria.lista"].exists,
                      "memória de cálculo depois de calcular")
        XCTAssertTrue(app.staticTexts["TOTAL GERAL"].waitForExistence(timeout: 10))

        // Volta ao editor e exclui o cálculo de teste.
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let more = app.buttons["calculations.mais"]
        XCTAssertTrue(more.waitForExistence(timeout: 10))
        more.tap()
        app.buttons["Excluir"].firstMatch.tap()
        let confirm = app.sheets.buttons["Excluir"].firstMatch.exists ? app.sheets.buttons["Excluir"].firstMatch : app.buttons["Excluir"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(CalcUI.waitForToast(app, containing: "Cálculo excluído"))
    }

    @MainActor
    func testReportCountsAndOpensThePdf() throws {
        let app = try CalcUI.launchSignedIn()
        guard CalcUI.openModule(app, "reports") else { throw XCTSkip("Plano sem Relatórios.") }
        let activities = app.buttons["reports.activities"]
        XCTAssertTrue(activities.waitForExistence(timeout: 10))
        activities.tap()
        XCTAssertTrue(app.staticTexts["reports.contagem"].waitForExistence(timeout: 20) || app.otherElements["reports.contagem"].waitForExistence(timeout: 5), "quantidade do relatório")
        let pdf = app.buttons["reports.pdf"]
        for _ in 0..<4 where !pdf.isHittable { app.swipeUp() }
        if pdf.isEnabled {
            pdf.tap()
            // Quick Look abre o PDF com o botão de fechar.
            let done = app.buttons["QLOverlayDoneButtonAccessibilityIdentifier"]
            XCTAssertTrue(done.waitForExistence(timeout: 30) || app.navigationBars.buttons["OK"].waitForExistence(timeout: 5), "PDF aberto no Quick Look")
        }
    }

    @MainActor
    func testDashboardsTabsAndActivitiesAnalysis() throws {
        let app = try CalcUI.launchSignedIn()
        XCTAssertTrue(CalcUI.openModule(app, "dashboards"))
        XCTAssertTrue(app.collectionViews["dashboards.visaoGeral"].waitForExistence(timeout: 20) || app.otherElements["dashboards.visaoGeral"].exists)
        app.segmentedControls["dashboards.abas"].buttons["Gestão estratégica"].tap()
        XCTAssertTrue(app.collectionViews["dashboards.estrategica"].waitForExistence(timeout: 20) || app.otherElements["dashboards.estrategica"].exists)
        app.segmentedControls["dashboards.abas"].buttons["Estatísticas pessoais"].tap()
        XCTAssertTrue(app.collectionViews["dashboards.pessoal"].waitForExistence(timeout: 20) || app.otherElements["dashboards.pessoal"].exists)
        app.buttons["dashboards.atividades"].tap()
        XCTAssertTrue(app.collectionViews["dashboards.analise"].waitForExistence(timeout: 20) || app.otherElements["dashboards.analise"].exists)
    }

    @MainActor
    func testTimeSumUtilityRunsOnTheDevice() throws {
        let app = try CalcUI.launchSignedIn()
        guard CalcUI.openModule(app, "calculations") else { throw XCTSkip("Plano sem Cálculos.") }
        let utilities = app.buttons["calculations.card.utilidades"]
        guard utilities.waitForExistence(timeout: 8) else { throw XCTSkip("Cálculos previdenciários desligados para o escritório.") }
        utilities.tap()
        app.buttons["calculations.utilidades.soma"].tap()
        let field = app.textFields["calculations.soma.expressao"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("3a 5m 3d + 10a 0m 4d\n")
        XCTAssertTrue(app.staticTexts["= 13a 5m 7d · 4.837 dias"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testAiAnalysisListsTasksOrExplainsUnavailability() throws {
        let app = try CalcUI.launchSignedIn()
        guard CalcUI.openModule(app, "aiAnalysis") else { throw XCTSkip("Análise com IA não oferecida ao escritório de demonstração.") }
        let list = app.collectionViews["ai.lista"]
        let unavailable = app.otherElements["ai.indisponivel"]
        XCTAssertTrue(list.waitForExistence(timeout: 15) || unavailable.exists)
        if list.exists {
            app.buttons["picker.matter"].firstMatch.tap()
            let first = app.cells.element(boundBy: 0)
            if first.waitForExistence(timeout: 15) {
                first.tap()
                XCTAssertTrue(app.buttons["ai.tarefa.MATTER_SUMMARY"].waitForExistence(timeout: 15))
            }
        }
    }
}
