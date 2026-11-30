import XCTest

/// Capturas do layout sem servidor, para conferir o visual: sessão local de demonstração do modo de prévia (só em
/// Debug, `-ui-layout-preview`), com dados fictícios e sem rede, por isso os módulos mostram "Sem conexão". Percorre as
/// abas, o Menu, a pesquisa, a conta, módulos abertos em folha e o formulário de nova atividade, nos temas claro e escuro.
/// Só roda com ORVYA_LAYOUT_PREVIEW=1 (no Xcode: TEST_RUNNER_ORVYA_LAYOUT_PREVIEW=1 no esquema de testes).
final class LayoutPreviewTests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    @MainActor
    func testLayoutPreviewLight() throws {
        try capture(style: "light", prefix: "claro")
    }

    @MainActor
    func testLayoutPreviewDark() throws {
        try capture(style: "dark", prefix: "escuro")
    }

    @MainActor
    private func capture(style: String, prefix: String) throws {
        guard ProcessInfo.processInfo.environment["ORVYA_LAYOUT_PREVIEW"] == "1" else { throw XCTSkip("Só no passo de capturas do layout.") }
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-reset-session", "-ui-layout-preview", "-UIUserInterfaceStyle", style]
        app.launchEnvironment["ORVYA_BASE_URL"] = "http://127.0.0.1:9"
        app.launch()
        XCTAssertTrue(Shell.waitForShell(app, timeout: 30), "tela inicial com a barra de abas")
        sleep(2)
        // O app abre na Agenda; o Menu é lateral, pelo botão do topo à esquerda.
        shot(app, "\(prefix)-01-agenda")

        for (module, name) in [("matters", "02-processos"), ("alerts", "03-notificacoes")] {
            Shell.open(app, module)
            sleep(2)
            shot(app, "\(prefix)-\(name)")
        }
        Shell.openMenu(app)
        sleep(1)
        shot(app, "\(prefix)-04-menu")
        guard style == "light" else { return }

        app.swipeUp()
        sleep(1)
        shot(app, "\(prefix)-05-menu-fim")
        app.swipeDown()
        sleep(1)

        if tapIfExists(app, "menu.search") {
            sleep(2)
            shot(app, "\(prefix)-06-pesquisa")
            Shell.closeSheets(app)
        }

        Shell.openAccount(app)
        sleep(2)
        shot(app, "\(prefix)-07-conta")
        Shell.closeSheets(app)

        for (module, name) in [("contacts", "08-contatos"), ("financial", "09-financeiro")] {
            guard Shell.open(app, module, required: false) else { continue }
            sleep(2)
            shot(app, "\(prefix)-\(name)")
            Shell.closeSheets(app)
        }

        Shell.open(app, "agenda")
        sleep(1)
        if tapIfExists(app, "activities.novo") {
            sleep(1)
            shot(app, "\(prefix)-10-nova-atividade")
            if tapIfExists(app, "activities.novo.TASK") {
                sleep(2)
                shot(app, "\(prefix)-11-formulario")
            }
        }
    }

    @MainActor
    @discardableResult
    private func tapIfExists(_ app: XCUIApplication, _ id: String) -> Bool {
        let element = app.descendants(matching: .any)[id].firstMatch
        guard element.waitForExistence(timeout: 5) else { return false }
        element.tap()
        return true
    }

    @MainActor
    private func shot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
