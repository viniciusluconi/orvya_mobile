import XCTest

/// Apoio dos fluxos de Contatos, Atendimentos e Documentos contra o backend real (ORVYA_UI_BASE_URL / ORVYA_UI_PASSWORD).
enum ContactsUITest {
    static var baseURL: String? { ProcessInfo.processInfo.environment["ORVYA_UI_BASE_URL"].flatMap { $0.isEmpty ? nil : $0 } }
    static var password: String? { ProcessInfo.processInfo.environment["ORVYA_UI_PASSWORD"].flatMap { $0.isEmpty ? nil : $0 } }

    @MainActor
    static func launchSignedIn(email: String = "coordenador@silva.demo") throws -> XCUIApplication {
        guard let url = baseURL, let pw = password else {
            throw XCTSkip("Sem backend de ponta a ponta (ORVYA_UI_BASE_URL/ORVYA_UI_PASSWORD).")
        }
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-reset-session"]
        app.launchEnvironment["ORVYA_BASE_URL"] = url
        app.launch()
        let field = app.textFields["login.email"]
        XCTAssertTrue(field.waitForExistence(timeout: 30), "tela de entrada")
        field.tap()
        field.typeText(email)
        let secure = app.secureTextFields["login.password"]
        secure.tap()
        secure.typeText(pw)
        app.buttons["login.submit"].tap()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 45), "abas do escritório depois do login")
        return app
    }

    /// Abre um módulo pelo menu Mais (`more.<módulo>`).
    @MainActor
    static func openModule(_ app: XCUIApplication, _ module: String) {
        app.tabBars.buttons["Mais"].tap()
        let item = element(app, "more.\(module)")
        XCTAssertTrue(item.waitForExistence(timeout: 10), "item \(module) no menu Mais")
        item.tap()
    }

    /// Elemento por identificador, de qualquer tipo (campos de várias linhas são text views).
    @MainActor
    static func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    /// Elemento cujo rótulo contém o texto (linhas da lista combinam os textos num só rótulo).
    @MainActor
    static func containing(_ app: XCUIApplication, _ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
    }

    @MainActor
    static func type(_ app: XCUIApplication, _ id: String, _ text: String) {
        let field = element(app, id)
        XCTAssertTrue(field.waitForExistence(timeout: 10), "campo \(id)")
        field.tap()
        field.typeText(text)
    }

    /// Toca um item de menu ou de diálogo pelo rótulo.
    @MainActor
    static func tapLabel(_ app: XCUIApplication, _ label: String, timeout: TimeInterval = 10) {
        let inSheet = app.sheets.buttons[label]
        if inSheet.waitForExistence(timeout: 2) { inSheet.tap(); return }
        let button = app.buttons[label].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: timeout), "botão \(label)")
        button.tap()
    }

    @MainActor
    static func attach(_ test: XCTestCase, _ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        test.add(shot)
    }

    static func unique(_ prefix: String) -> String { "\(prefix) UI \(Int(Date().timeIntervalSince1970) % 1_000_000)" }
}

final class ContactsFlowTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// Contato → atendimento do contato → registro → excluir atendimento → excluir contato.
    @MainActor
    func testCreateContactWithConsultationAndCleanUp() throws {
        let app = try ContactsUITest.launchSignedIn()
        ContactsUITest.openModule(app, "contacts")
        XCTAssertTrue(ContactsUITest.element(app, "contacts.menu").waitForExistence(timeout: 20))
        XCTAssertTrue(ContactsUITest.element(app, "contacts.lista").waitForExistence(timeout: 20), "lista de contatos do seed")

        let name = ContactsUITest.unique("Contato")
        ContactsUITest.element(app, "contacts.menu").tap()
        ContactsUITest.tapLabel(app, "Adicionar contato")
        ContactsUITest.type(app, "contacts.form.name", name)
        ContactsUITest.element(app, "contacts.salvar").tap()

        let header = ContactsUITest.element(app, "contacts.detail.header")
        XCTAssertTrue(header.waitForExistence(timeout: 20), "detalhe do contato criado")
        XCTAssertTrue(ContactsUITest.containing(app, name).waitForExistence(timeout: 5))
        ContactsUITest.attach(self, app, "contato-detalhe")

        // Atendimento a partir do contato (cliente já preenchido).
        ContactsUITest.element(app, "contacts.tab.consultations").tap()
        let addConsultation = ContactsUITest.element(app, "contacts.consultations.add")
        XCTAssertTrue(addConsultation.waitForExistence(timeout: 10))
        addConsultation.tap()
        let subject = ContactsUITest.unique("Atendimento")
        ContactsUITest.type(app, "consultations.form.subject", subject)
        ContactsUITest.type(app, "consultations.form.note", "Primeiro registro pelo teste de interface")
        ContactsUITest.element(app, "consultations.salvar").tap()

        let row = ContactsUITest.containing(app, subject)
        XCTAssertTrue(row.waitForExistence(timeout: 20), "atendimento na aba do contato")
        row.tap()
        XCTAssertTrue(ContactsUITest.element(app, "consultations.detail.header").waitForExistence(timeout: 20))
        ContactsUITest.type(app, "consultations.note.text", "Segundo registro")
        ContactsUITest.element(app, "consultations.note.add").tap()
        XCTAssertTrue(ContactsUITest.containing(app, "Segundo registro").waitForExistence(timeout: 15), "registro adicionado aparece na linha do tempo")
        ContactsUITest.attach(self, app, "atendimento-detalhe")

        ContactsUITest.element(app, "consultations.detail.mais").tap()
        ContactsUITest.tapLabel(app, "Excluir")
        ContactsUITest.tapLabel(app, "Excluir")
        XCTAssertTrue(header.waitForExistence(timeout: 20), "volta ao contato depois de excluir o atendimento")

        ContactsUITest.element(app, "contacts.detail.mais").tap()
        ContactsUITest.tapLabel(app, "Excluir contato")
        ContactsUITest.tapLabel(app, "Excluir")
        XCTAssertTrue(ContactsUITest.element(app, "contacts.menu").waitForExistence(timeout: 20), "volta à lista depois de excluir")
        XCTAssertFalse(ContactsUITest.containing(app, name).waitForExistence(timeout: 5))
    }

    /// Filtros e busca da lista de contatos.
    @MainActor
    func testContactsFiltersAndSearch() throws {
        let app = try ContactsUITest.launchSignedIn()
        ContactsUITest.openModule(app, "contacts")
        XCTAssertTrue(ContactsUITest.element(app, "contacts.lista").waitForExistence(timeout: 20))
        ContactsUITest.element(app, "contacts.filtros").tap()
        XCTAssertTrue(app.navigationBars["Filtros dos contatos"].waitForExistence(timeout: 5))
        ContactsUITest.element(app, "contacts.filtros.aplicar").tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("zzzz-nenhum-contato")
        XCTAssertTrue(ContactsUITest.containing(app, "Nenhum contato encontrado").waitForExistence(timeout: 15))
        ContactsUITest.attach(self, app, "contatos-busca-vazia")
    }

    /// Documento link: criar pelo módulo Documentos, abrir o detalhe e excluir.
    @MainActor
    func testDocumentLinkCreateOpenDetailAndDelete() throws {
        let app = try ContactsUITest.launchSignedIn()
        ContactsUITest.openModule(app, "documents")
        let menu = ContactsUITest.element(app, "documents.novo")
        XCTAssertTrue(menu.waitForExistence(timeout: 20))
        menu.tap()
        ContactsUITest.tapLabel(app, "Adicionar link")
        let description = ContactsUITest.unique("Link")
        ContactsUITest.type(app, "documents.form.url", "exemplo.com.br/teste-ui")
        ContactsUITest.type(app, "documents.form.description", description)
        ContactsUITest.element(app, "documents.salvar").tap()

        let row = ContactsUITest.containing(app, description)
        XCTAssertTrue(row.waitForExistence(timeout: 20), "link novo na lista")
        row.tap()
        XCTAssertTrue(ContactsUITest.element(app, "documents.detail.header").waitForExistence(timeout: 15))
        XCTAssertTrue(ContactsUITest.containing(app, "https://exemplo.com.br/teste-ui").waitForExistence(timeout: 10), "o servidor completa o https://")
        ContactsUITest.attach(self, app, "documento-link")

        ContactsUITest.element(app, "documents.detail.mais").tap()
        ContactsUITest.tapLabel(app, "Excluir")
        ContactsUITest.tapLabel(app, "Excluir")
        XCTAssertTrue(menu.waitForExistence(timeout: 20), "volta à lista")
        XCTAssertFalse(ContactsUITest.containing(app, description).waitForExistence(timeout: 5))
    }

    /// Atendimentos e modelos abrem com o seed (listas, filtros e navegação).
    @MainActor
    func testConsultationsAndTemplatesOpen() throws {
        let app = try ContactsUITest.launchSignedIn()
        ContactsUITest.openModule(app, "consultations")
        XCTAssertTrue(ContactsUITest.element(app, "consultations.lista").waitForExistence(timeout: 20), "atendimentos do seed")
        ContactsUITest.element(app, "consultations.filtros").tap()
        XCTAssertTrue(app.navigationBars["Filtros dos atendimentos"].waitForExistence(timeout: 5))
        ContactsUITest.tapLabel(app, "Cancelar")

        app.navigationBars.buttons.element(boundBy: 0).tap()
        let documents = ContactsUITest.element(app, "more.documents")
        XCTAssertTrue(documents.waitForExistence(timeout: 10))
        documents.tap()
        ContactsUITest.element(app, "documents.opcoes").tap()
        ContactsUITest.tapLabel(app, "Modelos")
        XCTAssertTrue(ContactsUITest.element(app, "templates.lista").waitForExistence(timeout: 20), "modelos do seed")
        ContactsUITest.attach(self, app, "modelos")
    }
}
