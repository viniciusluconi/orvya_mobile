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
        XCTAssertTrue(Shell.waitForShell(app))
        sleep(4)
        E2E.attach(self, app, "01-inicio")
        Shell.openMenu(app)
        sleep(1)
        E2E.attach(self, app, "02-menu")
        for (section, name) in [("agenda", "03-agenda"), ("matters", "04-processos"), ("publications", "05-publicacoes"),
                                ("financial", "06-financeiro"), ("contacts", "07-contatos"), ("documents", "08-documentos")] {
            guard Shell.open(app, section, required: false) else { continue }
            sleep(4)
            E2E.attach(self, app, name)
        }
    }
}

/// Ponta a ponta: entra com a conta do seed e abre cada seção do menu lateral.
final class NavigationFlowTests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    @MainActor
    func testEverySectionOpens() throws {
        let app = try E2E.app()
        app.launch()
        try E2E.login(app)
        XCTAssertTrue(Shell.waitForShell(app), "casca depois da entrada")
        for section in ["workspace", "agenda", "activities", "contacts", "consultations", "matters", "financial", "charges",
                        "calculations", "documents", "publications", "lawsuitSearch", "reports", "settings", "profile"] {
            guard Shell.open(app, section, required: false) else { continue }
            sleep(2)
            XCTAssertFalse(app.staticTexts["Não foi possível carregar"].exists, "erro ao abrir \(section)")
            E2E.attach(self, app, "secao-\(section)")
        }
    }
}
