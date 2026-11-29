import XCTest

/// Capturas para a App Store: telas reais, no tema claro, contra o backend efêmero do CI (seed sintético) ou, no workflow
/// "iOS – Capturas da App Store" do Codemagic, contra a produção com a conta do Escritório de Avaliação (dados fictícios).
/// Roda no iPhone 17 Pro Max (6,9"); os PNG saem do .xcresult, na ordem do prefixo numérico.
final class AppStoreScreenshots: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    @MainActor
    func testCaptureMainScreens() throws {
        guard ProcessInfo.processInfo.environment["ORVYA_SCREENSHOTS"] == "1" else { throw XCTSkip("Só no passo de capturas.") }
        let app = try E2E.app(extra: ["-UIUserInterfaceStyle", "light"])
        app.launch()
        try E2E.login(app)
        XCTAssertTrue(E2E.waitForTabs(app))
        sleep(3)
        E2E.attach(self, app, "01-inicio")

        app.tabBars.buttons["Processos"].tap()
        sleep(3)
        E2E.attach(self, app, "02-processos")
        let firstMatter = app.collectionViews.cells.firstMatch
        if firstMatter.waitForExistence(timeout: 10) {
            firstMatter.tap()
            sleep(3)
            E2E.attach(self, app, "03-processo-detalhe")
            app.navigationBars.buttons.element(boundBy: 0).tap()
        }

        app.tabBars.buttons["Agenda"].tap()
        sleep(3)
        E2E.attach(self, app, "04-agenda")

        app.tabBars.buttons["Publicações"].tap()
        sleep(3)
        E2E.attach(self, app, "05-publicacoes")

        app.tabBars.buttons["Mais"].tap()
        sleep(2)
        for (id, name) in [("more.financial", "06-financeiro"), ("more.contacts", "07-contatos")] {
            let item = app.buttons[id]
            guard item.waitForExistence(timeout: 5) else { continue }
            item.tap()
            sleep(3)
            E2E.attach(self, app, name)
            app.navigationBars.buttons.element(boundBy: 0).tap()
            sleep(1)
        }
    }
}
