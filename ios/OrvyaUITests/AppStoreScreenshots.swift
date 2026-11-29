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
        sleep(4)
        E2E.attach(self, app, "02-processos")

        app.tabBars.buttons["Agenda"].tap()
        sleep(4)
        E2E.attach(self, app, "03-agenda")

        app.tabBars.buttons["Publicações"].tap()
        sleep(4)
        E2E.attach(self, app, "04-publicacoes")

        // Itens do Mais pelo identificador em qualquer tipo de elemento (célula, botão ou link da lista).
        for (id, name) in [("more.financial", "05-financeiro"), ("more.contacts", "06-contatos"), ("more.documents", "07-documentos")] {
            app.tabBars.buttons["Mais"].tap()
            sleep(2)
            let item = app.descendants(matching: .any)[id].firstMatch
            guard item.waitForExistence(timeout: 8) else { continue }
            item.tap()
            sleep(5)
            E2E.attach(self, app, name)
            let back = app.navigationBars.buttons.element(boundBy: 0)
            if back.exists { back.tap() }
            sleep(1)
        }
    }
}
