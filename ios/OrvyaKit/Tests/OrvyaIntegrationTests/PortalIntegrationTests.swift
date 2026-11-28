import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import OrvyaKit

/// Portal do Cliente contra o seed de desenvolvimento: `cliente@silva.demo` é o cliente principal de um processo do
/// Silva, com os andamentos desse processo compartilhados e o "Relatório demonstrativo" (PDF) compartilhado.
final class PortalIntegrationTests: XCTestCase {
    func testPortalReadsMattersDocumentsInvoicesAndNews() async throws {
        let session = try await IT.login(.portalClient)
        XCTAssertEqual(session.me.sessionKind, "PORTAL")
        let portal = PortalService(client: session.client)

        let me = try await portal.me()
        XCTAssertEqual(me.office?.id, session.me.tenant?.id)
        XCTAssertFalse(me.contact.name.isEmpty)

        let matters = try await portal.matters()
        XCTAssertFalse(matters.isEmpty, "o cliente principal tem ao menos um processo")
        var sharedPDF: PortalDocument?
        for m in matters {
            let detail = try await portal.matter(id: m.id)
            XCTAssertEqual(detail.id, m.id)
            XCTAssertEqual(detail.title, m.title)
            // Andamentos: só os compartilhados (com texto) ou os explicados (sem o texto do andamento).
            for mv in detail.movements { XCTAssertTrue(mv.contentHtml != nil || mv.explanation != nil) }
            if sharedPDF == nil { sharedPDF = detail.documents.first { $0.description.hasPrefix("Relatório demonstrativo") } }
        }
        let others = try await portal.documents()
        if sharedPDF == nil { sharedPDF = others.first { $0.description.hasPrefix("Relatório demonstrativo") } }
        let doc = try XCTUnwrap(sharedPDF, "o seed compartilha o relatório demonstrativo com o cliente")
        let file = try await portal.download(documentId: doc.id, fallbackName: "relatorio.pdf")
        XCTAssertTrue(file.isPDF)
        XCTAssertFalse(file.data.isEmpty)

        let invoices = try await portal.invoices()
        XCTAssertFalse(invoices.contains { $0.status == "CANCELED" }, "faturas canceladas não aparecem")
        _ = try await portal.news()
    }

    func testProfileUpdateRoundTrip() async throws {
        let session = try await IT.login(.portalClient)
        let portal = PortalService(client: session.client)
        let original = try await portal.profile()
        let suffix = String(IT.uniqueSuffix().suffix(4))
        let extra = PortalPhone(type: "WHATSAPP", number: "(11) 9\(suffix)-0000", carrier: nil)
        let changed = try await portal.updateProfile(PortalProfileUpdate(phones: original.phones + [extra], emails: original.emails, addresses: original.addresses))
        XCTAssertTrue(changed.phones.contains { $0.number == extra.number })

        // Validação do servidor: e-mail inválido volta com o caminho do campo.
        await XCTAssertAPIError(try await portal.updateProfile(PortalProfileUpdate(phones: original.phones, emails: [PortalEmail(type: "PERSONAL", address: "invalido")], addresses: original.addresses)), status: 422)

        let restored = try await portal.updateProfile(PortalProfileUpdate(phones: original.phones, emails: original.emails, addresses: original.addresses))
        XCTAssertEqual(restored.phones.map(\.number), original.phones.map(\.number))
        XCTAssertEqual(restored.emails.map { $0.address.lowercased() }, original.emails.map { $0.address.lowercased() })
        XCTAssertEqual(restored.addresses.count, original.addresses.count)
    }

    func testPortalAndOfficeWorldsAreSeparated() async throws {
        let portal = try await IT.login(.portalClient)
        // Rotas do escritório e da plataforma: 404 para a sessão do portal.
        await XCTAssertAPIError(try await OdsignService(client: portal.client).connection(), status: 404)
        await XCTAssertAPIError(try await portal.client.send(.get("/superadmin/dashboard"), as: JSONValue.self), status: 404)

        // Rotas do portal: 404 para a sessão do app (equipe), de qualquer perfil.
        let coordinator = try await IT.login(.coordinator)
        await XCTAssertAPIError(try await PortalService(client: coordinator.client).matters(), status: 404)
        let collaborator = try await IT.login(.collaborator)
        await XCTAssertAPIError(try await PortalService(client: collaborator.client).me(), status: 404)
    }

    func testOtherOfficeMatterAndUnknownDocumentAreNotFound() async throws {
        let oliveira = try await IT.login(.otherOffice)
        let theirs: Page<JSONValue> = try await oliveira.client.send(.post("/matters/search", ["status": "ALL"]))
        let foreignId = try XCTUnwrap(theirs.items.first?["id"]?.stringValue, "o escritório Oliveira tem processos no seed")
        let portal = try await IT.login(.portalClient)
        let service = PortalService(client: portal.client)
        await XCTAssertAPIError(try await service.matter(id: foreignId), status: 404)
        await XCTAssertAPIError(try await service.download(documentId: "doc-inexistente-\(IT.uniqueSuffix())"), status: 404)
        // Processo do próprio escritório em que o contato não é cliente também é 404.
        let silva = try await IT.login(.coordinator)
        let ours: Page<JSONValue> = try await silva.client.send(.post("/matters/search", ["status": "ALL"]))
        let mine = try await Set(service.matters().map(\.id))
        if let notMine = ours.items.compactMap({ $0["id"]?.stringValue }).first(where: { !mine.contains($0) }) {
            await XCTAssertAPIError(try await service.matter(id: notMine), status: 404)
        }
    }
}
