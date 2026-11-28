import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import OrvyaKit

/// Respostas montadas a partir de `ConsultationsService.php` (list, get, convert).
final class ConsultationsDecodingTests: XCTestCase {
    static let listJSON = #"""
    {"items":[{"id":"cs1","subject":"Revisão de contrato de aluguel","permissions":{"canEdit":true,"canDelete":false},"status":"ACTIVE",
      "clientIds":["cm1a","cm1b"],"clients":[{"id":"cm1a","name":"Maria Souza"},{"id":"cm1b","name":"—"}],
      "matter":{"id":"m1","title":"Maria Souza x Imobiliária","type":"LAWSUIT"},"responsibleId":"u1","responsibleName":"Carla Mendes",
      "lastNoteAt":"2026-11-20T15:30:00.000Z","notesCount":3,"closedAt":null,"createdAt":"2026-10-01T12:00:00.000Z"}],
     "nextCursor":null,"total":1,"grandTotal":12}
    """#

    static let detailJSON = #"""
    {"clientIds":["cm1a"],"id":"cs1","tenantId":"t1","subject":"Revisão de contrato de aluguel","status":"CLOSED","matterId":null,
     "responsibleId":"u1","createdById":"u2","closedAt":"2026-11-21T10:00:00.000Z","lastNoteAt":"2026-11-20T15:30:00.000Z",
     "createdAt":"2026-10-01T12:00:00.000Z","updatedAt":"2026-11-21T10:00:00.000Z","deletedAt":null,
     "clients":[{"id":"cm1a","name":"Maria Souza"}],"matter":null,"responsibleName":"Carla Mendes","createdByName":"Rafael Costa",
     "notes":[
      {"id":"n2","tenantId":"t1","consultationId":"cs1","contentHtml":"<p>Cliente trouxe o contrato &amp; os recibos.</p><ul><li>Item <strong>um</strong></li><li>Item dois</li></ul>","occurredAt":"2026-11-20T15:30:00.000Z","authorId":"u1","createdAt":"2026-11-20T15:30:00.000Z","authorName":"Carla Mendes","permissions":{"canEdit":true,"canDelete":true}},
      {"id":"n1","tenantId":"t1","consultationId":"cs1","contentHtml":"<p>Primeiro contato.</p><p>Retorno em 5 dias.</p>","occurredAt":"2026-10-01T12:00:00.000Z","authorId":"u2","createdAt":"2026-10-01T12:00:00.000Z","authorName":"Rafael Costa","permissions":{"canEdit":false,"canDelete":false}}
     ],
     "permissions":{"canEdit":true,"canDelete":true}}
    """#

    func testDecodesList() throws {
        let page = try OrvyaJSON.decoder().decode(ConsultationsPage.self, from: Data(Self.listJSON.utf8))
        XCTAssertEqual(page.grandTotal, 12)
        let c = try XCTUnwrap(page.items.first)
        XCTAssertTrue(c.isActive)
        XCTAssertEqual(c.clientNames, "Maria Souza, —")
        XCTAssertEqual(c.matter?.title, "Maria Souza x Imobiliária")
        XCTAssertEqual(c.matterId, "m1", "o id vem do processo quando a lista não traz matterId")
        XCTAssertEqual(c.notesCount, 3)
        XCTAssertTrue(c.permissions.canEdit)
        XCTAssertFalse(c.permissions.canDelete)
        XCTAssertTrue(c.notes.isEmpty)
    }

    func testDecodesDetailWithNotesAndPlainText() throws {
        let c = try OrvyaJSON.decoder().decode(Consultation.self, from: Data(Self.detailJSON.utf8))
        XCTAssertEqual(c.statusLabel, "Encerrado")
        XCTAssertEqual(c.createdByName, "Rafael Costa")
        XCTAssertEqual(c.notes.map(\.id), ["n2", "n1"])
        XCTAssertEqual(c.notes[0].plainText, "Cliente trouxe o contrato & os recibos.\n• Item um\n• Item dois")
        XCTAssertEqual(c.notes[1].plainText, "Primeiro contato.\nRetorno em 5 dias.")
        XCTAssertTrue(ConsultationHTML.hasRichFormatting(c.notes[0].contentHtml))
        XCTAssertFalse(ConsultationHTML.hasRichFormatting(c.notes[1].contentHtml))
        XCTAssertFalse(c.notes[1].permissions.canEdit)
    }

    func testHTMLFromPlainTextEscapes() {
        XCTAssertEqual(ConsultationHTML.html(fromPlainText: "Linha <1> & \"2\"\n\nFim\n"), "<p>Linha &lt;1&gt; &amp; &quot;2&quot;</p><p><br></p><p>Fim</p>")
        XCTAssertEqual(ConsultationHTML.plainText("Caf&#233; &#xE9; &nbsp;ok"), "Café é  ok")
    }

    func testConvertAndFilters() throws {
        let conv = try OrvyaJSON.decoder().decode(ConsultationConversion.self, from: Data(#"{"type":"LAWSUIT","title":"Revisão de contrato","fromConsultationId":"cs1","responsibleId":"u1","clients":[{"id":"cm1a","name":"Maria Souza"}],"notes":"Primeiro contato."}"#.utf8))
        XCTAssertEqual(conv.clients.first?.name, "Maria Souza")
        var f = ConsultationFilters()
        XCTAssertFalse(f.isFiltering)
        XCTAssertEqual(f.query.items.first { $0.name == "status" }?.value, "ACTIVE")
        f.status = .all
        f.from = LocalDate(year: 2026, month: 11, day: 1)
        f.clientId = "cm1a"
        XCTAssertTrue(f.isFiltering)
        XCTAssertEqual(f.query.items.first { $0.name == "from" }?.value, "2026-11-01")
    }

    func testRequestBodies() throws {
        let input = ConsultationInput(clientIds: ["a"], subject: " Assunto ", matterId: nil, noteHtml: "<p>x</p>")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: OrvyaJSON.encoder().encode(input)) as? [String: Any])
        XCTAssertEqual(json["subject"] as? String, "Assunto")
        XCTAssertTrue(json["matterId"] is NSNull, "sem processo desvincula")
        XCTAssertNil(json["responsibleId"], "sem responsável o servidor usa quem cria")
        XCTAssertEqual(json["noteHtml"] as? String, "<p>x</p>")

        var draft = ConsultationMatterDraft()
        draft.parties = [.init(contactId: "cm1a", roleId: "r1", isMainClient: true)]
        draft.responsibleId = "u1"
        draft.fromConsultationId = "cs1"
        draft.cnjNumber = "0001234-56.2026.8.26.0100"
        let m = try XCTUnwrap(JSONSerialization.jsonObject(with: OrvyaJSON.encoder().encode(draft)) as? [String: Any])
        XCTAssertEqual(m["cnjNumber"] as? String, "00012345620268260100")
        XCTAssertEqual((m["parties"] as? [[String: Any]])?.first?["isClient"] as? Bool, true)
        XCTAssertEqual(m["visibility"] as? String, "PUBLIC")
    }

    func testServicePaths() async throws {
        let t = MockTransport()
        t.on("POST", "/consultations/cs1/close") { _ in .init(status: 200, body: Self.detailJSON) }
        t.on("DELETE", "/consultations/cs1/notes/n1") { _ in .init(status: 200, body: Self.detailJSON) }
        t.on("POST", "/consultations/cs1/notes") { req in
            let body = (try? JSONSerialization.jsonObject(with: req.httpBody ?? Data())) as? [String: Any]
            XCTAssertEqual(body?["contentHtml"] as? String, "<p>Novo</p>")
            XCTAssertNil(body?["occurredAt"])
            return .init(status: 201, body: Self.detailJSON)
        }
        t.on("GET", "/consultations/cs1/report") { _ in
            .init(status: 200, body: "%PDF-1.4 teste", headers: ["Content-Type": "application/pdf", "Content-Disposition": "attachment; filename*=UTF-8''atendimento-Revis%C3%A3o.pdf"])
        }
        let svc = ConsultationsService(client: makeClient(t, store: InMemoryCredentialStore(.init(sessionToken: "s", csrfToken: "c"))))
        _ = try await svc.close("cs1")
        _ = try await svc.deleteNote("cs1", noteId: "n1")
        _ = try await svc.addNote("cs1", html: "<p>Novo</p>")
        let pdf = try await svc.report("cs1")
        XCTAssertEqual(pdf.fileName, "atendimento-Revisão.pdf")
        XCTAssertTrue(pdf.isPDF)
    }
}
