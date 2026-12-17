import XCTest

/// Capturas do layout sem servidor, para conferir o visual: sessão local de demonstração do modo de prévia (só em
/// Debug, `-ui-layout-preview`), sem rede (os módulos mostram "Sem conexão"). Percorre o menu lateral e as seções,
/// o "Adicionar" e os formulários, nos temas claro e escuro.
/// Só roda com ORVYA_LAYOUT_PREVIEW=1 (no Xcode: TEST_RUNNER_ORVYA_LAYOUT_PREVIEW=1 no esquema de testes).
final class LayoutPreviewTests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    private static let sections = ["workspace", "agenda", "activities", "contacts", "consultations", "matters", "financial",
                                   "charges", "calculations", "documents", "publications", "lawsuitSearch", "reports", "settings"]

    @MainActor
    func testLayoutPreviewLight() throws {
        try capture(style: "light", prefix: "claro")
    }

    @MainActor
    func testLayoutPreviewDark() throws {
        try capture(style: "dark", prefix: "escuro")
    }

    /// Telas para as capturas da loja no iPad (prévia, sem servidor).
    @MainActor
    func testStoreScreens() throws {
        guard ProcessInfo.processInfo.environment["ORVYA_STORE_SHOTS"] == "1" else { throw XCTSkip("Só no passo das telas da loja.") }
        let app = launch(style: "light")
        XCTAssertTrue(Shell.waitForShell(app, timeout: 30))
        for (index, section) in ["workspace", "agenda", "matters", "publications"].enumerated() {
            guard Shell.open(app, section, required: false) else { continue }
            sleep(3)
            shot(app, "loja-0\(index + 1)-\(section)")
        }
    }

    @MainActor
    private func launch(style: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-reset-session", "-ui-layout-preview", "-UIUserInterfaceStyle", style]
        app.launchEnvironment["ORVYA_BASE_URL"] = "http://127.0.0.1:9"
        app.launch()
        return app
    }

    @MainActor
    private func capture(style: String, prefix: String) throws {
        guard ProcessInfo.processInfo.environment["ORVYA_LAYOUT_PREVIEW"] == "1" else { throw XCTSkip("Só no passo de capturas do layout.") }
        let app = launch(style: style)
        XCTAssertTrue(Shell.waitForShell(app, timeout: 30), "casca do escritório")
        sleep(2)
        shot(app, "\(prefix)-00-inicio")
        Shell.openMenu(app)
        sleep(1)
        shot(app, "\(prefix)-01-menu")
        for (index, section) in Self.sections.enumerated() {
            guard Shell.open(app, section, required: false) else { continue }
            sleep(2)
            shot(app, "\(prefix)-\(String(format: "%02d", index + 2))-\(section)")
        }
        guard style == "light" else { return }
        let add = app.buttons["shell.add"].firstMatch
        if add.waitForExistence(timeout: 5) {
            add.tap()
            sleep(1)
            shot(app, "\(prefix)-30-adicionar")
            let task = app.buttons["Tarefa"].firstMatch
            if task.waitForExistence(timeout: 3) {
                task.tap()
                sleep(2)
                shot(app, "\(prefix)-31-nova-tarefa")
                Shell.closeSheets(app)
            }
        }
        let bell = app.buttons["shell.alerts"].firstMatch
        if bell.waitForExistence(timeout: 5) {
            bell.tap()
            sleep(2)
            shot(app, "\(prefix)-32-notificacoes")
            Shell.closeSheets(app)
        }
        Shell.openMenu(app)
        let search = app.buttons["shell.search"].firstMatch
        if search.waitForExistence(timeout: 5) {
            search.tap()
            sleep(2)
            shot(app, "\(prefix)-33-pesquisa")
            Shell.closeSheets(app)
        }
    }

    @MainActor
    private func shot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
