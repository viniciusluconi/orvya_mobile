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
        let account: String
        if let email { account = email } else { account = E2E.email }
        let field = app.textFields["login.email"]
        XCTAssertTrue(field.waitForExistence(timeout: 30), "tela de entrada")
        field.tap()
        field.typeText(account)
        let password = app.secureTextFields["login.password"]
        password.tap()
        password.typeText(pw)
        app.buttons["login.submit"].tap()
    }

    /// Sessão aberta: o botão do menu lateral aparece na barra da tela inicial.
    @MainActor
    static func waitForTabs(_ app: XCUIApplication, timeout: TimeInterval = 45) -> Bool {
        Shell.waitForShell(app, timeout: timeout)
    }

    /// Rola a lista até o elemento aparecer (as listas não têm mais barra de pesquisa; a pesquisa é a global).
    @discardableResult
    static func scrollTo(_ app: XCUIApplication, _ element: XCUIElement, maxSwipes: Int = 12, timeout: TimeInterval = 20) -> Bool {
        if element.waitForExistence(timeout: timeout), element.isHittable { return true }
        for _ in 0..<maxSwipes {
            if element.exists && element.isHittable { return true }
            app.swipeUp()
        }
        return element.exists
    }

    @MainActor
    static func attach(_ test: XCTestCase, _ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        test.add(shot)
    }
}

/// Navegação pelo menu lateral (no padrão do app do Claude), no lugar da barra de abas: o botão `shell.menu` fica à
/// esquerda da barra das telas raiz; os destinos usam `more.<módulo>`; o avatar (`more.profile`) abre a conta.
enum Shell {
    @MainActor
    static func waitForShell(_ app: XCUIApplication, timeout: TimeInterval = 45) -> Bool {
        app.buttons["shell.menu"].waitForExistence(timeout: timeout)
    }

    @MainActor
    static func openMenu(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let menu = app.buttons["shell.menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 15), "botão do menu lateral", file: file, line: line)
        menu.tap()
    }

    /// Abre o menu e toca no item (rola o menu até ele quando a lista é longa); `false` se o item não existir.
    @MainActor
    @discardableResult
    static func tap(_ app: XCUIApplication, id: String, required: Bool = true, file: StaticString = #filePath, line: UInt = #line) -> Bool {
        openMenu(app, file: file, line: line)
        let item = app.descendants(matching: .any)[id].firstMatch
        _ = item.waitForExistence(timeout: 5)
        var tries = 0
        while !(item.exists && item.isHittable) && tries < 6 {
            app.swipeUp()
            tries += 1
        }
        guard item.waitForExistence(timeout: 3) else {
            if required { XCTFail("item \(id) do menu lateral", file: file, line: line) }
            return false
        }
        item.tap()
        return true
    }

    /// Destino do escritório (`home`, `matters`, `agenda`, `publications`, `contacts`, `financial`...).
    @MainActor
    @discardableResult
    static func open(_ app: XCUIApplication, _ module: String, required: Bool = true, file: StaticString = #filePath, line: UInt = #line) -> Bool {
        tap(app, id: "more.\(module)", required: required, file: file, line: line)
    }

    /// Conta (avatar do rodapé do menu) e, se informado, um item dela (rola até ele).
    @MainActor
    static func openAccount(_ app: XCUIApplication, item: String? = nil, file: StaticString = #filePath, line: UInt = #line) {
        tap(app, id: "more.profile", file: file, line: line)
        guard let item else { return }
        let element = app.descendants(matching: .any)[item].firstMatch
        var tries = 0
        while !(element.exists && element.isHittable) && tries < 6 {
            app.swipeUp()
            tries += 1
        }
        XCTAssertTrue(element.waitForExistence(timeout: 10), "item \(item) da conta", file: file, line: line)
        element.tap()
    }
}
