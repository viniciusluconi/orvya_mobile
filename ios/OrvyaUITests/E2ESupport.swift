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
        let account: String
        if let email { account = email } else { account = E2E.email }
        app.openEmailLogin()
        let field = app.textFields["login.email"]
        XCTAssertTrue(field.waitForExistence(timeout: 30), "tela de entrada")
        field.tap()
        field.typeText(account)
        let password = app.secureTextFields["login.password"]
        password.tap()
        password.typeText(pw)
        app.buttons["login.submit"].tap()
    }

    /// Sessão aberta: a barra de abas aparece.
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

    /// Campo da pesquisa aberta pela lupa do cabeçalho (`search.open`), que substituiu a barra fixa das listas (sem
    /// isolamento de ator, como os auxiliares do `Shell`, para os testes de cada grupo chamarem direto).
    @discardableResult
    static func openHeaderSearch(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let open = app.buttons["search.open"].firstMatch
        if open.waitForExistence(timeout: 10) { open.tap() }
        let field = app.textFields["search.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), "campo da pesquisa do cabeçalho", file: file, line: line)
        return field
    }

    @MainActor
    static func attach(_ test: XCTestCase, _ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        test.add(shot)
    }
}

/// Navegação pela barra de abas: Agenda (a de abertura), Processos e Publicações são abas, e o Assistente fica na cápsula
/// (abre o chat em tela inteira). O Menu saiu da barra em 18/12/2026 e virou o menu lateral, aberto pelo botão de dois
/// traços no topo à esquerda das abas (`shell.menu`) ou arrastando da borda esquerda; fecha pela faixa escurecida
/// (`shell.menu.fechar`). Os demais módulos ficam no menu lateral (`more.<módulo>`, as Notificações em `more.alerts`) e
/// abrem em folha, que fecha pelo botão `sheet.close`. A conta abre pela pessoa no pé do menu (`more.profile`). No Portal
/// do Cliente, as abas são Meus processos, Pagamentos, Novidades e Meu perfil.
enum Shell {
    /// Módulos que saíram da navegação do app (29/11/2026) e só abrem por link (`orvya:///app/...`), como pelas
    /// notificações.
    static let linkOnly: [String: String] = [
        "consultations": "/app/consultations", "calculations": "/app/calculations", "reports": "/app/reports",
        "dashboards": "/app/dashboards", "plan": "/app/plan", "support": "/app/support",
    ]

    /// Rótulo da aba de cada módulo ou identificador (as abas do sistema são encontradas pelo rótulo). O Início saiu do
    /// app: a Agenda é a aba de abertura.
    static let tabs: [String: String] = [
        "agenda": "Agenda", "matters": "Processos", "publications": "Publicações",
        "portal.tab.processos": "Meus processos", "portal.tab.pagamentos": "Pagamentos",
        "portal.tab.novidades": "Novidades", "portal.tab.perfil": "Meu perfil",
    ]

    /// No iPad (iPadOS 18 em diante), as abas ficam na barra flutuante do topo, que o XCUITest não expõe como `TabBar`:
    /// os botões das abas ficam num grupo comum, antes do conteúdo da tela.
    static var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    /// A barra de abas: a `TabBar` no iPhone; no iPad, o primeiro botão de aba do escritório ou do portal.
    static func tabBar(_ app: XCUIApplication) -> XCUIElement {
        guard isPad else { return app.tabBars.firstMatch }
        return app.buttons.matching(NSPredicate(format: "label IN %@", ["Agenda", "Meus processos"])).firstMatch
    }

    /// O botão de uma aba pelo rótulo.
    static func tabButton(_ app: XCUIApplication, _ label: String) -> XCUIElement {
        isPad ? app.buttons[label].firstMatch : app.tabBars.buttons[label]
    }

    static func waitForShell(_ app: XCUIApplication, timeout: TimeInterval = 45) -> Bool {
        tabBar(app).waitForExistence(timeout: timeout)
    }

    /// Fecha o menu lateral, se estiver aberto (toque na faixa escurecida da tela atual).
    static func closeMenu(_ app: XCUIApplication) {
        let close = app.descendants(matching: .any)["shell.menu.fechar"].firstMatch
        guard close.exists, close.isHittable else { return }
        close.tap()
        _ = app.buttons["shell.menu"].firstMatch.waitForExistence(timeout: 2)
        sleep(1)
    }

    /// Fecha o menu lateral e as folhas abertas (registros e módulos do menu) até a barra de abas voltar a responder.
    static func closeSheets(_ app: XCUIApplication) {
        closeMenu(app)
        // As pesquisas abrem em tela inteira (sem o topo e sem a barra de abas): "Cancelar" da pesquisa das listas, ou
        // o da Pesquisa global e o voltar dela, trazem as abas de volta.
        var tries = 0
        while !tabBar(app).exists && tries < 3 {
            let search = app.buttons["search.cancel"].firstMatch
            let close = app.buttons["sheet.close"].firstMatch
            let cancel = app.buttons["Cancelar"].firstMatch
            if search.exists && search.isHittable {
                search.tap()
            } else if close.exists && close.isHittable {
                close.tap()
            } else if cancel.exists && cancel.isHittable {
                cancel.tap()
            } else {
                break
            }
            tries += 1
            _ = tabBar(app).waitForExistence(timeout: 2)
        }
        tries = 0
        while tabBar(app).exists && !tabBar(app).isHittable && tries < 6 {
            let search = app.buttons["search.cancel"].firstMatch
            let close = app.buttons["sheet.close"].firstMatch
            if search.exists && search.isHittable {
                search.tap()
            } else if close.exists && close.isHittable {
                close.tap()
            } else if let back = app.navigationBars.buttons.allElementsBoundByIndex.first(where: { $0.isHittable }) {
                back.tap()
            }
            tries += 1
            _ = tabBar(app).waitForExistence(timeout: 1)
        }
    }

    static func openTab(_ app: XCUIApplication, _ label: String, file: StaticString = #filePath, line: UInt = #line) {
        closeSheets(app)
        let tab = tabButton(app, label)
        XCTAssertTrue(tab.waitForExistence(timeout: 15), "aba \(label)", file: file, line: line)
        tab.tap()
    }

    /// Abre o menu lateral pelo botão do topo (na raiz da aba; numa tela empilhada, volta antes pela aba Agenda) ou,
    /// se ele não abrir, arrastando da borda esquerda.
    static func openMenu(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let profile = app.descendants(matching: .any)["more.profile"].firstMatch
        if profile.exists, profile.isHittable { return }
        closeSheets(app)
        var button = app.buttons["shell.menu"].firstMatch
        if !(button.waitForExistence(timeout: 5) && button.isHittable) {
            let agenda = tabButton(app, "Agenda")
            if agenda.exists { agenda.tap() }
            button = app.buttons["shell.menu"].firstMatch
            _ = button.waitForExistence(timeout: 5)
        }
        if button.exists, button.isHittable { button.tap() }
        if profile.waitForExistence(timeout: 3), profile.isHittable { return }
        // Arrasto da borda esquerda, o outro jeito de abrir o menu.
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)))
        XCTAssertTrue(profile.waitForExistence(timeout: 5), "menu lateral aberto", file: file, line: line)
    }

    /// Abre a aba do identificador, o menu lateral (`menu`) ou, para os demais, abre o menu lateral e toca no item (rola
    /// até ele quando a lista é longa); `false` se o item não existir.
    @discardableResult
    static func tap(_ app: XCUIApplication, id: String, required: Bool = true, file: StaticString = #filePath, line: UInt = #line) -> Bool {
        if let label = tabs[id] {
            openTab(app, label, file: file, line: line)
            return true
        }
        if id == "menu" {
            openMenu(app, file: file, line: line)
            return true
        }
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

    /// Módulo do escritório (`agenda`, `matters`, `alerts`, `publications`, `contacts`, `financial`...) ou o próprio menu
    /// lateral (`menu`); os que saíram do menu abrem por link.
    @discardableResult
    static func open(_ app: XCUIApplication, _ module: String, required: Bool = true, file: StaticString = #filePath, line: UInt = #line) -> Bool {
        if let label = tabs[module] {
            openTab(app, label, file: file, line: line)
            return true
        }
        if module == "menu" {
            openMenu(app, file: file, line: line)
            return true
        }
        if let path = linkOnly[module] {
            openLink(app, path)
            return true
        }
        return tap(app, id: "more.\(module)", required: required, file: file, line: line)
    }

    /// Abre um caminho do Orvya pelo esquema do app (`orvya:///app/...`), como um link de notificação.
    static func openLink(_ app: XCUIApplication, _ path: String) {
        closeSheets(app)
        guard let url = URL(string: "orvya://" + path) else { return }
        app.open(url)
    }

    /// Conta (a pessoa no pé do menu lateral) e, se informado, um item dela (rola até ele).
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

extension XCUIApplication {
    /// Das boas-vindas até a entrada por e-mail e senha: "Já tenho uma conta" › folha Entrar › "Usar e-mail e senha".
    /// Já na entrada por e-mail (ou sem as boas-vindas na tela), não faz nada.
    @discardableResult
    func openEmailLogin(timeout: TimeInterval = 30) -> Bool {
        if textFields["login.email"].exists { return true }
        let welcome = buttons["welcome.login"]
        guard welcome.waitForExistence(timeout: timeout) else { return textFields["login.email"].exists }
        welcome.tap()
        let email = buttons["authSheet.email"]
        guard email.waitForExistence(timeout: 10) else { return false }
        email.tap()
        return textFields["login.email"].waitForExistence(timeout: 10)
    }
}
