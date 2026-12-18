import XCTest

/// Capturas do layout sem servidor, para conferir o visual: sessão local de demonstração do modo de prévia (só em
/// Debug, `-ui-layout-preview`), com dados fictícios e sem rede, por isso os módulos mostram "Sem conexão" (menos o
/// Assistente e as Publicações, que têm dados de prévia). Percorre as abas, o menu lateral, o Assistente, as Publicações,
/// a pesquisa, a conta, módulos abertos em folha e o formulário de nova atividade, nos temas claro e escuro.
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
        // O app abre na Agenda, com o botão do menu lateral no topo à esquerda.
        shot(app, "\(prefix)-01-agenda")

        for (module, name) in [("matters", "02-processos"), ("alerts", "03-notificacoes"), ("menu", "04-menu")] {
            Shell.open(app, module)
            sleep(2)
            shot(app, "\(prefix)-\(name)")
        }
        // Publicações (dados fictícios da prévia): a linha com a triagem do Assistente na caixa azul e, na página da
        // publicação, o bloco azul do Assistente com a atividade sugerida.
        if Shell.open(app, "publications", required: false) {
            sleep(2)
            shot(app, "\(prefix)-12-publicacoes")
            let first = app.descendants(matching: .any)["publications.item"].firstMatch
            if first.waitForExistence(timeout: 5) {
                first.tap()
                sleep(3)
                shot(app, "\(prefix)-13-publicacao")
                app.swipeUp()
                sleep(1)
                shot(app, "\(prefix)-14-publicacao-captain")
                let back = app.navigationBars.buttons.element(boundBy: 0)
                if back.exists { back.tap() }
                sleep(1)
            }
            Shell.closeSheets(app)
            Shell.open(app, "menu")
            sleep(1)
        }

        guard style == "light" else { return }

        // Assistente (dados fictícios do modo de prévia): o item da cápsula abre direto uma conversa nova, em tela inteira,
        // com uma barra só no topo; "Conversas" abre a folha das guardadas, e tocar numa delas a abre no chat.
        // O item da cápsula é a marca com o nome "Assistente" embaixo; se não achar pelo nome, é o último item.
        Shell.closeSheets(app)
        var captain = Shell.tabButton(app, "Assistente")
        if !captain.waitForExistence(timeout: 5), !Shell.isPad {
            let buttons = app.tabBars.buttons
            if buttons.count >= 1 { captain = buttons.element(boundBy: buttons.count - 1) }
        }
        if captain.exists {
            captain.tap()
            sleep(3)
            shot(app, "\(prefix)-20-captain-nova")
            if tapIfExists(app, "captain.historico") {
                sleep(2)
                shot(app, "\(prefix)-21-captain-conversas")
                let first = app.buttons["captain.conversa"].firstMatch
                if first.waitForExistence(timeout: 5) {
                    first.tap()
                    sleep(3)
                    shot(app, "\(prefix)-22-captain-conversa")
                    if tapIfExists(app, "captain.etapas") {
                        sleep(1)
                        shot(app, "\(prefix)-23-captain-etapas")
                    }
                }
            }
            if tapIfExists(app, "captain.mais") {
                sleep(1)
                shot(app, "\(prefix)-24-captain-mais")
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap()
                sleep(1)
            }
            // O Assistente abre em tela inteira (sem a barra de abas): sai pelo voltar do topo.
            let back = app.buttons["sheet.close"].firstMatch
            if back.waitForExistence(timeout: 5) {
                back.tap()
                sleep(1)
            }
        }

        Shell.open(app, "menu")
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

        // A conta fica no pé do menu lateral: abre o menu de novo e volta ao topo da lista.
        Shell.open(app, "menu")
        app.swipeDown()
        app.swipeDown()
        sleep(1)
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

    /// Telas das capturas da App Store (as mesmas do iPhone, para o iPad), com os dados fictícios da prévia: o Assistente
    /// (conversa nova e uma conversa), Processos, Publicações, a Agenda, o envelope do ODSign e a nova audiência com o
    /// aviso antecipado. Os PNG saem do .xcresult com o prefixo `loja-`; a montagem com o título fica em
    /// `ios/store/compose`. Só roda com ORVYA_STORE_SHOTS=1.
    @MainActor
    func testStoreScreens() throws {
        guard ProcessInfo.processInfo.environment["ORVYA_STORE_SHOTS"] == "1" else { throw XCTSkip("Só no passo de capturas da loja.") }
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-reset-session", "-ui-layout-preview", "-UIUserInterfaceStyle", "light"]
        app.launchEnvironment["ORVYA_BASE_URL"] = "http://127.0.0.1:9"
        app.launch()
        XCTAssertTrue(Shell.waitForShell(app, timeout: 30), "tela inicial com a barra de abas")
        sleep(2)

        // Assistente: a conversa nova e a conversa guardada "Prazos da semana".
        let captain = Shell.tabButton(app, "Assistente")
        if captain.waitForExistence(timeout: 5) {
            captain.tap()
            sleep(3)
            shot(app, "loja-01-captain-nova")
            if tapIfExists(app, "captain.historico") {
                sleep(2)
                let first = app.buttons["captain.conversa"].firstMatch
                if first.waitForExistence(timeout: 5) {
                    first.tap()
                    sleep(3)
                    shot(app, "loja-01-captain-conversa")
                }
            }
            let back = app.buttons["sheet.close"].firstMatch
            if back.waitForExistence(timeout: 5) { back.tap() }
            sleep(1)
        }

        Shell.open(app, "matters")
        sleep(3)
        shot(app, "loja-02-processos")

        Shell.open(app, "publications")
        sleep(3)
        shot(app, "loja-03-publicacoes")

        Shell.open(app, "agenda")
        sleep(3)
        shot(app, "loja-04-agenda")

        // Assinaturas eletrônicas › Novo: "Configurar envelope".
        if Shell.open(app, "odsign", required: false) {
            sleep(3)
            if tapIfExists(app, "platform.novo") {
                sleep(3)
                shot(app, "loja-06-envelope")
            }
            Shell.closeSheets(app)
            sleep(1)
        }

        // Nova audiência com o título, a modalidade e o aviso 2 horas antes (por último: fechar pede para
        // descartar as alterações). O app abre de novo, direto na Agenda, sem folhas abertas.
        app.terminate()
        app.launch()
        XCTAssertTrue(Shell.waitForShell(app, timeout: 30), "Agenda depois de abrir de novo")
        sleep(3)
        guard tapIfExists(app, "activities.novo") else {
            shot(app, "debug-agenda-sem-novo")
            XCTFail("botão Adicionar atividade")
            return
        }
        sleep(1)
        var hearing = app.descendants(matching: .any)["activities.novo.HEARING"].firstMatch
        if !hearing.waitForExistence(timeout: 5) { hearing = app.buttons["Audiência"].firstMatch }
        guard hearing.waitForExistence(timeout: 3) else {
            shot(app, "debug-menu-novo")
            XCTFail("item Audiência do menu")
            return
        }
        hearing.tap()
        sleep(2)
        if tapIfExists(app, "activities.titulo") {
            sleep(2)
            let item = app.descendants(matching: .any)["activities.tituloItem"].firstMatch
            if item.waitForExistence(timeout: 5) { item.tap() }
            sleep(1)
        }
        let modality = app.buttons["Modalidade"].firstMatch
        if modality.waitForExistence(timeout: 3) {
            modality.tap()
            let presencial = app.buttons["Presencial"].firstMatch
            if presencial.waitForExistence(timeout: 3) { presencial.tap() }
            sleep(1)
        }
        // Captura sem o aviso antes de digitar: se o campo não receber o texto, ainda fica uma tela da audiência.
        sleep(1)
        shot(app, "loja-05-audiencia-sem-aviso")
        // No iPad a folha é pequena: o campo do aviso precisa estar à vista para receber o toque.
        let amount = app.textFields["Antecedência do aviso"].firstMatch
        guard amount.waitForExistence(timeout: 3) else { return }
        if !amount.isHittable { app.swipeUp() }
        amount.tap()
        sleep(1)
        amount.typeText("2")
        // Fecha o teclado tocando no título da folha.
        app.navigationBars.firstMatch.tap()
        sleep(2)
        shot(app, "loja-05-audiencia")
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
