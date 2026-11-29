import XCTest

/// Capturas do layout sem servidor, para conferir o visual no CI: sessão local de demonstração do modo de prévia (só em
/// Debug, `-ui-layout-preview`), com dados fictícios e sem rede, por isso os módulos mostram "Sem conexão". Percorre o
/// menu lateral, a pesquisa, a conta, as telas raiz e o formulário de nova atividade, nos temas claro e escuro.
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
        XCTAssertTrue(Shell.waitForShell(app, timeout: 30), "tela inicial com o botão do menu")
        sleep(2)
        shot(app, "\(prefix)-01-inicio")

        Shell.openMenu(app)
        sleep(1)
        shot(app, "\(prefix)-02-menu")
        guard style == "light" else { return }

        tapIfExists(app, "menu.search")
        sleep(2)
        shot(app, "\(prefix)-03-pesquisa")
        tapIfExists(app, "search.close")
        sleep(1)

        tapIfExists(app, "more.profile")
        sleep(2)
        shot(app, "\(prefix)-04-conta")
        app.swipeUp()
        sleep(1)
        shot(app, "\(prefix)-05-conta-fim")
        tapIfExists(app, "account.close")
        sleep(1)

        app.swipeUp()
        sleep(1)
        shot(app, "\(prefix)-06-menu-fim")
        app.swipeDown()
        sleep(1)

        for (module, name) in [("matters", "07-processos"), ("agenda", "08-agenda"), ("contacts", "09-contatos"), ("financial", "10-financeiro")] {
            if !app.descendants(matching: .any)["more.\(module)"].firstMatch.exists { Shell.openMenu(app); sleep(1) }
            guard tapIfExists(app, "more.\(module)") else { continue }
            sleep(2)
            shot(app, "\(prefix)-\(name)")
        }

        Shell.openMenu(app)
        sleep(1)
        if tapIfExists(app, "menu.novo") {
            sleep(1)
            shot(app, "\(prefix)-11-nova-atividade")
            if tapIfExists(app, "menu.novo.TASK") {
                sleep(2)
                shot(app, "\(prefix)-12-formulario")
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
