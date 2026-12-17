import UIKit
import XCTest

/// Apoio dos testes de ponta a ponta contra o backend efêmero do CI (ORVYA_UI_BASE_URL / ORVYA_UI_PASSWORD).
enum E2E {
    static var baseURL: String? { ProcessInfo.processInfo.environment["ORVYA_UI_BASE_URL"].flatMap { $0.isEmpty ? nil : $0 } }
    static var password: String? { ProcessInfo.processInfo.environment["ORVYA_UI_PASSWORD"].flatMap { $0.isEmpty ? nil : $0 } }

    static func requireServer() throws -> (String, String) {
        guard let url = baseURL, let pw = password else { throw XCTSkip("Sem backend de ponta a ponta (ORVYA_UI_BASE_URL).") }
        return (url, pw)
    }

    @MainActor
    static func app(reset: Bool = true, extra: [String] = []) throws -> XCUIApplication {
        let (url, _) = try requireServer()
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing"] + (reset ? ["-reset-session"] : []) + extra
        app.launchEnvironment["ORVYA_BASE_URL"] = url
        return app
    }

    /// E-mail da conta: ORVYA_UI_EMAIL (a conta de revisão, nas capturas contra a produção) ou o coordenador do seed.
    static var email: String { ProcessInfo.processInfo.environment["ORVYA_UI_EMAIL"].flatMap { $0.isEmpty ? nil : $0 } ?? "coordenador@silva.demo" }

    @MainActor
    static func login(_ app: XCUIApplication, email: String? = nil) throws {
        let (_, pw) = try requireServer()
        let field = app.textFields["login.email"]
        XCTAssertTrue(field.waitForExistence(timeout: 30), "tela de entrada")
        field.tap()
        field.typeText(email ?? E2E.email)
        let password = app.secureTextFields["login.password"]
        password.tap()
        password.typeText(pw)
        app.buttons["login.submit"].tap()
    }

    @MainActor
    static func attach(_ test: XCTestCase, _ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        test.add(shot)
    }
}

/// Navegação pelo menu lateral: no iPhone ele abre pelo botão `shell.menu` (ou arrastando da borda); no iPad fica fixo.
/// Cada seção tem o identificador `menu.<seção>` (workspace, agenda, activities, matters, contacts...).
enum Shell {
    static func waitForShell(_ app: XCUIApplication, timeout: TimeInterval = 45) -> Bool {
        let menuButton = app.buttons["shell.menu"]
        let persistent = app.buttons["menu.workspace"]
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if menuButton.exists || persistent.exists { return true }
            _ = menuButton.waitForExistence(timeout: 1)
        }
        return false
    }

    /// Fecha folhas abertas (pesquisa, notificações, formulários).
    static func closeSheets(_ app: XCUIApplication) {
        for _ in 0..<3 {
            let close = app.buttons["sheet.close"].firstMatch
            let cancel = app.buttons["form.cancel"].firstMatch
            if close.exists && close.isHittable { close.tap() } else if cancel.exists && cancel.isHittable { cancel.tap() } else { break }
            sleep(1)
        }
    }

    /// Abre o menu lateral (no iPhone).
    static func openMenu(_ app: XCUIApplication) {
        closeSheets(app)
        if app.buttons["menu.workspace"].exists, app.buttons["menu.workspace"].isHittable { return }
        let button = app.buttons["shell.menu"].firstMatch
        if button.waitForExistence(timeout: 5) { button.tap() }
        if app.buttons["menu.workspace"].waitForExistence(timeout: 3) { return }
        // Arrasto da borda esquerda, o outro jeito de abrir o menu.
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)))
        _ = app.buttons["menu.workspace"].waitForExistence(timeout: 3)
    }

    /// Abre uma seção do menu lateral; `false` se ela não aparece para a conta.
    @discardableResult
    static func open(_ app: XCUIApplication, _ section: String, required: Bool = true, file: StaticString = #filePath, line: UInt = #line) -> Bool {
        openMenu(app)
        let item = app.buttons["menu.\(section)"].firstMatch
        _ = item.waitForExistence(timeout: 5)
        var tries = 0
        while !(item.exists && item.isHittable) && tries < 4 {
            app.swipeUp()
            tries += 1
        }
        guard item.exists else {
            if required { XCTFail("item \(section) do menu", file: file, line: line) }
            // Fecha o menu tocando no conteúdo.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
            return false
        }
        item.tap()
        return true
    }

    /// Abre um caminho do Orvya pelo esquema do app (`orvya:///app/...`), como um link de notificação.
    static func openLink(_ app: XCUIApplication, _ path: String) {
        closeSheets(app)
        guard let url = URL(string: "orvya://" + path) else { return }
        app.open(url)
    }
}
