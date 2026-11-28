import XCTest

/// Capturas para a App Store: telas reais contra o backend efêmero do CI (seed sintético), no tema claro.
/// Roda no iPhone 17 Pro Max (6,9") pelo passo "Capturas da App Store" do workflow; os PNG saem do .xcresult.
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

        app.tabBars.buttons["Avisos"].tap()
        sleep(3)
        E2E.attach(self, app, "05-avisos")

        app.tabBars.buttons["Mais"].tap()
        sleep(2)
        E2E.attach(self, app, "06-mais")
        for (id, name) in [("more.publications", "07-publicacoes"), ("more.contacts", "08-contatos"), ("more.financial", "09-financeiro"), ("more.documents", "10-documentos")] {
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
