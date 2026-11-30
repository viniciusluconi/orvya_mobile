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
        // O app abre na Agenda.
        sleep(4)
        E2E.attach(self, app, "01-agenda")

        Shell.open(app, "matters")
        sleep(4)
        E2E.attach(self, app, "02-processos")

        Shell.open(app, "alerts")
        sleep(4)
        E2E.attach(self, app, "03-notificacoes")

        Shell.open(app, "publications", required: false)
        sleep(4)
        E2E.attach(self, app, "04-publicacoes")

        // Demais módulos pelo Menu lateral (identificador `more.<módulo>` em qualquer tipo de elemento).
        for (module, name) in [("financial", "05-financeiro"), ("contacts", "06-contatos"), ("documents", "07-documentos")] {
            guard Shell.open(app, module, required: false) else { continue }
            sleep(5)
            E2E.attach(self, app, name)
        }
    }
}
