import Foundation
import XCTest
@testable import OrvyaKit

/// Respostas do Portal do Cliente como `PortalService.php` monta (datas pelo `serializeDate`, valores pelo `DecimalValue`).
final class PortalDecodingTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try OrvyaJSON.decoder().decode(T.self, from: Data(json.utf8))
    }

    func testMeAndMatters() throws {
        let me = try decode(PortalMe.self, #"{"contact":{"id":"c1","name":"Maria Souza","kind":"PERSON"},"office":{"id":"t1","name":"Silva & Associados"},"user":{"name":"Maria Souza","email":"cliente@silva.demo"}}"#)
        XCTAssertEqual(me.office?.name, "Silva & Associados")
        XCTAssertEqual(me.contact.kind, "PERSON")

        let json = #"[{"id":"m1","recordNumber":"0007","title":"Ação de cobrança","type":"LAWSUIT","status":"ACTIVE","cnjNumber":"00012345620268260100","actionType":"Procedimento Comum Cível","courtDivision":"2ª Vara Cível","courtForum":"Foro Central","courtBranch":null,"lastMovementAt":"2026-11-20T13:00:00.000Z","createdAt":"2026-10-01T12:00:00.000Z","cnjFormatted":"0001234-56.2026.8.26.0100","sharedMovements":3},{"id":"m2","recordNumber":"0008","title":"Consultoria","type":"CASE","status":"CLOSED","cnjNumber":null,"actionType":null,"courtDivision":null,"courtForum":null,"courtBranch":null,"lastMovementAt":null,"createdAt":"2026-10-02T12:00:00.000Z","cnjFormatted":null,"sharedMovements":0}]"#
        let matters = try decode([PortalMatter].self, json)
        XCTAssertEqual(matters.count, 2)
        XCTAssertEqual(matters[0].court, "2ª Vara Cível / Foro Central")
        XCTAssertEqual(matters[0].sharedMovements, 3)
        XCTAssertTrue(matters[0].isActive)
        XCTAssertNil(matters[1].lastMovementAt)
        XCTAssertEqual(PortalLabels.matterType(matters[1].type), "Extrajudicial")
        XCTAssertEqual(PortalLabels.court(["Vara", "vara", " ", nil, "Foro"]), "Vara / Foro")
    }

    func testMatterDetailWithMovementsHearingsAndDocuments() throws {
        let json = #"""
        {"id":"m1","recordNumber":"0007","title":"Ação de cobrança","type":"LAWSUIT","status":"ACTIVE","cnjNumber":"00012345620268260100",
         "cnjFormatted":"0001234-56.2026.8.26.0100","actionType":"Procedimento Comum Cível","court":"2ª Vara Cível / Foro Central","subject":null,
         "distributedAt":"2026-09-10T00:00:00.000Z","lastMovementAt":"2026-11-20T13:00:00.000Z","responsibleName":"Carla Mendes",
         "movements":[{"id":"mv1","occurredAt":"2026-11-20T13:00:00.000Z","contentHtml":"<p>Juntada de petição</p>","explanation":null},
                      {"id":"mv2","occurredAt":"2026-11-18T13:00:00.000Z","contentHtml":null,"explanation":{"text":"O juiz marcou a audiência.","publishedAt":"2026-11-19T10:00:00.000Z"}}],
         "hearings":[{"id":"h1","title":"Audiência de conciliação","startAt":"2026-12-03T17:00:00.000Z","endAt":null,"location":null,"modality":"VIRTUAL","courthouse":"Fórum João Mendes","courtRoom":"Sala 3","meetingUrl":"https://meet.example/abc"}],
         "documents":[{"id":"d1","kind":"FILE","description":"Relatório demonstrativo — PDF para download","fileName":"relatorio-demonstrativo.pdf","mimeType":"application/pdf","sizeBytes":1234,"url":null,"createdAt":"2026-11-01T12:00:00.000Z"},
                      {"id":"d2","kind":"LINK","description":"Pasta compartilhada","fileName":null,"mimeType":null,"sizeBytes":null,"url":"https://drive.example/x","createdAt":"2026-11-02T12:00:00.000Z"}]}
        """#
        let d = try decode(PortalMatterDetail.self, json)
        XCTAssertEqual(d.movements.count, 2)
        XCTAssertNil(d.movements[1].contentHtml)
        XCTAssertEqual(d.movements[1].explanation?.text, "O juiz marcou a audiência.")
        XCTAssertEqual(d.hearings.first?.place, "Virtual · Fórum João Mendes · Sala 3")
        XCTAssertEqual(d.documents.first?.sizeBytes, 1234)
        XCTAssertTrue(d.documents[1].isLink)
        XCTAssertEqual(d.responsibleName, "Carla Mendes")
    }

    func testInvoicesWithPaymentOptions() throws {
        let json = #"[{"id":"b1","number":12,"issueDate":"2026-11-01T00:00:00.000Z","dueDate":"2026-11-10T00:00:00.000Z","netValue":"1500.5","grossValue":"1500.5","status":"OPEN","paidAt":null,"boletoUrl":"https://pay.example/b","chargeUrl":null,"pixPayload":"00020126...","identificationField":"23793.38128","overdue":true},{"id":"b2","number":11,"issueDate":"2026-10-01T00:00:00.000Z","dueDate":"2026-10-10T00:00:00.000Z","netValue":"800","grossValue":"800","status":"PAID","paidAt":"2026-10-09T15:00:00.000Z","boletoUrl":null,"chargeUrl":null,"pixPayload":null,"identificationField":null,"overdue":false}]"#
        let list = try decode([PortalInvoice].self, json)
        XCTAssertEqual(list[0].dueDate?.iso, "2026-11-10", "data civil sem recuar um dia")
        XCTAssertEqual(BR.money(list[0].netValue), BR.money("1500.50"))
        XCTAssertTrue(list[0].hasPaymentOptions)
        XCTAssertEqual(list[0].overdue, true)
        XCTAssertTrue(list[1].isPaid)
        XCTAssertFalse(list[1].hasPaymentOptions)
    }

    func testNewsWithoutIdAndProfileRoundTrip() throws {
        let news = try decode([PortalNewsItem].self, #"[{"title":"Recesso forense","body":"O escritório fecha de 20/12 a 06/01.","date":"2026-12-01","link":null},{"id":7,"title":"Novo canal","body":"WhatsApp","date":"2026-11-15T00:00:00.000Z","link":"https://silva.example"}]"#)
        XCTAssertEqual(news[0].id, "Recesso forense|2026-12-01")
        XCTAssertEqual(news[1].newsId, "7")
        XCTAssertEqual(news[1].localDate?.iso, "2026-11-15")

        let profile = try decode(PortalProfile.self, #"{"id":"c1","name":"Maria Souza","kind":"PERSON","phones":[{"type":"MOBILE_PERSONAL","number":"(11) 98765-4321","operator":"Vivo"}],"emails":null,"addresses":[{"type":"PERSONAL","zipCode":"01001-000","street":"Praça da Sé","number":100,"district":"Sé","complement":null,"city":"São Paulo","state":"SP","country":"Brasil"}]}"#)
        XCTAssertEqual(profile.phones.first?.carrier, "Vivo")
        XCTAssertTrue(profile.emails.isEmpty, "nulo vira lista vazia")
        XCTAssertEqual(profile.addresses.first?.number, "100")

        let update = PortalProfileUpdate(phones: profile.phones, emails: [PortalEmail(type: "PERSONAL", address: "maria@exemplo.com.br")], addresses: profile.addresses)
        let body = String(decoding: try OrvyaJSON.encoder().encode(update), as: UTF8.self)
        XCTAssertTrue(body.contains(#""operator":"Vivo""#), body)
        XCTAssertTrue(body.contains(#""address":"maria@exemplo.com.br""#), body)
        XCTAssertFalse(body.contains("carrier"), body)
    }

    func testServiceRoutes() async throws {
        let transport = MockTransport()
        transport.on("GET", "/portal/documents") { _ in .init(status: 200, body: "[]") }
        transport.on("PUT", "/portal/profile") { _ in .init(status: 200, body: #"{"id":"c1","name":"Maria","phones":[],"emails":[],"addresses":[]}"#) }
        transport.on("GET", "/auth/csrf") { _ in .init(status: 200, body: #"{"csrfToken":"tok"}"#) }
        transport.on("GET", "/portal/documents/d1/download") { _ in
            .init(status: 200, body: "%PDF-1.4", headers: ["Content-Type": "application/pdf", "Content-Disposition": "attachment; filename=\"relatorio.pdf\""])
        }
        let service = PortalService(client: makeClient(transport))
        let docs = try await service.documents()
        XCTAssertTrue(docs.isEmpty)
        let saved = try await service.updateProfile(PortalProfileUpdate(phones: [], emails: [], addresses: []))
        XCTAssertEqual(saved.name, "Maria")
        let file = try await service.download(documentId: "d1")
        XCTAssertEqual(file.fileName, "relatorio.pdf")
        XCTAssertTrue(file.isPDF)
        let put = transport.sent.first { $0.httpMethod == "PUT" }
        XCTAssertEqual(put?.value(forHTTPHeaderField: "X-CSRF-Token"), "tok")
    }
}
