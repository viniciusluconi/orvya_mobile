import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import OrvyaKit

/// Respostas montadas a partir de `ContactsService.php` (list, get, summary, related, merge, import) e de ContactsTest.php.
final class ContactsDecodingTests: XCTestCase {
    static let listJSON = #"""
    {"items":[
      {"id":"cm1a","kind":"PERSON","isClient":true,"name":"Maria Souza","nickname":"Mari",
       "phones":[{"type":"MOBILE_BUSINESS","number":"(11) 98888-7777","operator":null}],
       "emails":[{"type":"BUSINESS","address":"maria@exemplo.com.br"}],
       "documents":{"cpf":"12345678909"},"createdAt":"2026-10-26T13:00:00.000Z","notificationsCount":1,"canEdit":true,"canDelete":false},
      {"id":"cm1b","kind":"COMPANY","isClient":false,"name":"Construtora Horizonte S.A.","nickname":"Horizonte",
       "phones":[],"emails":[],"documents":[],"createdAt":"2026-10-26T13:00:00.000Z","notificationsCount":0,"canEdit":false,"canDelete":false}
    ],"nextCursor":"eyJvIjoyNX0","total":41,"totalAll":80}
    """#

    static let detailJSON = #"""
    {"id":"cm1a","tenantId":"t1","kind":"PERSON","isClient":true,"aiOptOut":false,"name":"Maria Souza","nickname":null,"code":"C-01",
     "photoKey":null,"origin":"Site","treatment":"SRA","birthDate":"1985-03-10T00:00:00.000Z","deathDate":null,"isDeceased":false,
     "gender":"F","maritalStatus":"MARRIED","profession":"Engenheiro(a)","company":null,"economicActivity":null,"fatherName":"José",
     "motherName":"Ana","birthplaceCity":"Campinas","birthplaceCountry":"Brasil","nationality":"brasileira","contactPerson":null,
     "contactRole":null,"simplesNacional":false,"comments":"Cliente desde 2020.",
     "phones":[{"type":"WHATSAPP","number":"(11) 98888-7777","operator":"Vivo"}],
     "emails":[{"type":"PERSONAL","address":"maria@exemplo.com.br"}],
     "websites":[{"url":"www.exemplo.com.br"}],
     "addresses":[{"type":"BUSINESS","zipCode":"01310-100","street":"Av. Paulista","number":"1000","district":"Bela Vista","complement":"cj. 12","city":"São Paulo","state":"SP","country":"Brasil"}],
     "documents":{"cpf":"12345678909","rg":{"number":"12.345.678-9","issuer":"SSP/SP","issuedAt":"2005-01-02"},"cnh":{"number":"123","category":"AB","expiresAt":"2030-05-01"}},
     "bankAccount":{"type":"CHECKING","bank":"341","agency":"0001","account":"12345-6","pix":null},
     "createdById":"u1","createdAt":"2026-10-26T13:00:00.000Z","updatedAt":"2026-11-20T10:00:00.000Z","deletedAt":null,
     "createdByName":"Carla Mendes","canEdit":true,"canDelete":true}
    """#

    func testDecodesListWithEmptyDocumentsAsPHPArray() throws {
        let page = try OrvyaJSON.decoder().decode(ContactsPage.self, from: Data(Self.listJSON.utf8))
        XCTAssertEqual(page.items.count, 2)
        XCTAssertEqual(page.total, 41)
        XCTAssertEqual(page.totalAll, 80)
        XCTAssertEqual(page.nextCursor, "eyJvIjoyNX0")
        let maria = page.items[0]
        XCTAssertEqual(maria.documents.mainDocumentLabel, "123.456.789-09")
        XCTAssertEqual(maria.phones.first?.label, "(11) 98888-7777 · Celular comercial")
        XCTAssertEqual(maria.canEdit, true)
        XCTAssertEqual(maria.canDelete, false)
        XCTAssertEqual(maria.notificationsCount, 1)
        XCTAssertTrue(maria.isPerson)
        let company = page.items[1]
        XCTAssertFalse(company.isPerson)
        XCTAssertEqual(company.kindLabel, "Pessoa jurídica")
        XCTAssertEqual(company.documents.mainDocumentLabel, "")
    }

    func testDecodesDetailAllSections() throws {
        let c = try OrvyaJSON.decoder().decode(Contact.self, from: Data(Self.detailJSON.utf8))
        XCTAssertEqual(c.birthDate?.iso, "1985-03-10", "data civil sem recuar um dia")
        XCTAssertEqual(c.treatment, "SRA")
        XCTAssertEqual(ContactLabels.label(ContactLabels.maritalStatuses, c.maritalStatus), "Casado(a)")
        XCTAssertEqual(c.phones.first?.carrier, "Vivo")
        XCTAssertEqual(c.websites.first?.openableURL?.absoluteString, "https://www.exemplo.com.br")
        XCTAssertEqual(c.addresses.first?.label, "Av. Paulista, 1000 - cj. 12 · Bela Vista · São Paulo/SP · CEP 01310-100")
        XCTAssertEqual(c.documents.rg?.issuer, "SSP/SP")
        XCTAssertEqual(c.documents.cnh?.category, "AB")
        XCTAssertEqual(c.bankAccount?.typeLabel, "Conta corrente")
        XCTAssertEqual(c.createdByName, "Carla Mendes")
        XCTAssertEqual(c.mergeDisplay("bankAccount"), "341 · 0001 · 12345-6")
        XCTAssertEqual(c.mergeDisplay("birthDate"), "10/03/1985")
    }

    func testInputEncodesEveryKeyWithNullsAndDigitsOnlyDocuments() throws {
        let c = try OrvyaJSON.decoder().decode(Contact.self, from: Data(Self.detailJSON.utf8))
        var input = ContactInput(c)
        input.documents.cpf = "123.456.789-09"
        input.emails = [ContactEmail(type: "BUSINESS", address: " Maria@Exemplo.com.BR ")]
        input.nickname = "  "
        let data = try OrvyaJSON.encoder().encode(input)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertTrue(json["nickname"] is NSNull, "texto vazio vai como null")
        XCTAssertTrue(json["deathDate"] is NSNull)
        XCTAssertEqual(json["birthDate"] as? String, "1985-03-10")
        XCTAssertEqual((json["emails"] as? [[String: Any]])?.first?["address"] as? String, "maria@exemplo.com.br")
        let docs = try XCTUnwrap(json["documents"] as? [String: Any])
        XCTAssertEqual(docs["cpf"] as? String, "12345678909")
        XCTAssertTrue(docs["ctps"] is NSNull, "bloco de documento vazio vai como null")
        XCTAssertEqual((docs["rg"] as? [String: Any])?["issuer"] as? String, "SSP/SP")
        XCTAssertEqual((json["phones"] as? [[String: Any]])?.first?["operator"] as? String, "Vivo")
        XCTAssertEqual((json["bankAccount"] as? [String: Any])?["bank"] as? String, "341")
        XCTAssertEqual(json["aiOptOut"] as? Bool, false)

        var empty = ContactInput()
        empty.name = "Novo"
        let emptyJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: OrvyaJSON.encoder().encode(empty)) as? [String: Any])
        XCTAssertTrue(emptyJSON["bankAccount"] is NSNull)
        XCTAssertNil(emptyJSON["aiOptOut"], "ausente mantém a escolha anterior")
        XCTAssertEqual(emptyJSON["kind"] as? String, "PERSON")
    }

    func testSummaryWithAndWithoutBilling() throws {
        let withMoney = #"{"counts":{"documents":3,"consultations":1,"matters":2,"activeMatters":1,"expenses":4,"honoraries":2,"notifications":0},"expenses":{"advanced":"1500.00","used":"320.50","balance":"1179.50"},"honoraries":{"gross":"5000.00","billedReceived":"2500.00","toBill":"2500.00"}}"#
        let s = try OrvyaJSON.decoder().decode(ContactSummary.self, from: Data(withMoney.utf8))
        XCTAssertEqual(s.counts.expenses, 4)
        XCTAssertEqual(s.expenses?.balance, "1179.50")
        XCTAssertEqual(s.honoraries?.toBill, "2500.00")
        let without = #"{"counts":{"documents":0,"consultations":0,"matters":0,"activeMatters":0,"expenses":null,"honoraries":null,"notifications":2},"expenses":null,"honoraries":null}"#
        let n = try OrvyaJSON.decoder().decode(ContactSummary.self, from: Data(without.utf8))
        XCTAssertNil(n.counts.honoraries)
        XCTAssertNil(n.expenses)
    }

    func testRelatedTabs() throws {
        let d = OrvyaJSON.decoder()
        let matters = try d.decode([ContactMatterRow].self, from: Data(#"[{"id":"m1","title":"Maria Souza x INSS","type":"LAWSUIT","status":"ACTIVE","cnjNumber":"00012345620268260100","responsibleId":"u1","responsibleTeamId":null,"lastMovementAt":"2026-11-10T12:00:00.000Z","actionType":null,"courtForum":null,"isClient":true,"responsibleName":"Carla Mendes"}]"#.utf8))
        XCTAssertEqual(matters.first?.typeLabel, "Processo")
        XCTAssertTrue(matters.first?.isClient == true)
        let consultations = try d.decode([ContactConsultationRow].self, from: Data(#"[{"id":"c1","subject":"Revisão de contrato","status":"CLOSED","responsibleId":"u2","lastNoteAt":null,"createdAt":"2026-09-01T12:00:00.000Z","matterId":null,"responsibleName":null}]"#.utf8))
        XCTAssertEqual(consultations.first?.status, "CLOSED")
        let docs = try d.decode([ContactDocumentRow].self, from: Data(#"[{"id":"d1","kind":"LINK","description":"Pasta no Drive","fileName":null,"url":"https://drive.example/x","mimeType":null,"sizeBytes":null,"createdAt":"2026-11-01T12:00:00.000Z","responsibleId":"u1","responsibleName":"Carla Mendes"},{"id":"d2","kind":"FILE","description":"RG","fileName":"rg.pdf","url":null,"mimeType":"application/pdf","sizeBytes":"20480","createdAt":"2026-11-01T12:00:00.000Z","responsibleId":"u1","responsibleName":null}]"#.utf8))
        XCTAssertEqual(docs.map(\.typeLabel), ["Link", "Arquivo"])
        XCTAssertEqual(docs[1].sizeBytes, 20480)
        let expenses = try d.decode([ContactExpenseRow].self, from: Data(#"[{"id":"e1","kind":"ADVANCE","date":"2026-11-02T00:00:00.000000Z","description":"Adiantamento","status":"OPEN","value":"500.00","billNumber":null,"matterTitle":null,"clientBalance":"500.00"},{"id":"e2","kind":"CLIENT_EXPENSE","date":"2026-11-03","description":"Custas","status":"TO_REIMBURSE","value":120.5,"billNumber":12,"matterTitle":"Maria x INSS","clientBalance":"379.50"}]"#.utf8))
        XCTAssertEqual(expenses[0].date?.iso, "2026-11-02")
        XCTAssertTrue(expenses[0].isAdvance)
        XCTAssertEqual(expenses[1].value, "120.50")
        XCTAssertEqual(expenses[1].billNumber, 12)
        let honoraries = try d.decode([ContactHonoraryRow].self, from: Data(#"[{"id":"h1","kind":"FIXED","status":"TO_BILL","dueDate":"2026-12-10T00:00:00.000Z","description":"Honorários iniciais","value":"2500.00","receivedValue":null,"matterTitle":null,"responsibleName":"Rafael Costa"}]"#.utf8))
        XCTAssertEqual(honoraries.first?.dueDate?.iso, "2026-12-10")
        XCTAssertEqual(ContactLabels.billingStatuses[honoraries[0].status], "A faturar")
    }

    func testNotificationsMergeImportAndBatch() throws {
        let d = OrvyaJSON.decoder()
        let n = try d.decode([ContactNotification].self, from: Data(#"[{"id":"n1","tenantId":"t1","contactId":"cm1a","type":"BILLS","email":"cobranca@teste.local","isActive":true,"lastSentAt":null,"createdAt":"2026-11-01T12:00:00.000Z"}]"#.utf8))
        XCTAssertEqual(n.first?.typeLabel, "Faturas emitidas")
        let merge = try d.decode(ContactMergeResult.self, from: Data(("{\"contact\":\(Self.detailJSON),\"moved\":{\"matterParties\":2,\"documents\":1,\"consultations\":0}}").utf8))
        XCTAssertEqual(merge.contact.id, "cm1a")
        XCTAssertEqual(merge.moved?["matterParties"], 2)
        let imp = try d.decode(ContactImportResult.self, from: Data(#"{"created":1,"errors":[{"line":3,"message":"CPF/CNPJ inválido"},{"line":4,"message":"Nome obrigatório"}],"rejectedCsv":"nome,cpf_cnpj\nBeltrano,123\n,\n"}"#.utf8))
        XCTAssertEqual(imp.created, 1)
        XCTAssertEqual(imp.errors.map(\.line), [3, 4])
        XCTAssertTrue(imp.rejectedCsv.contains("Beltrano"))
        let batch = try d.decode(ContactBatchResult.self, from: Data(#"{"updated":["a"],"failed":[{"id":"b","message":"Este contato está vinculado a 1 processo ativo."}]}"#.utf8))
        XCTAssertEqual(batch.failed.first?.id, "b")
    }

    func testFiltersBuildQueryLikeTheWeb() {
        var f = ContactFilters()
        f.q = " maria "
        f.isClient = .client
        f.notifications = .with
        f.notificationType = "BILLS"
        f.ids = ["a", "b"]
        let items = f.query.items
        XCTAssertEqual(items.first { $0.name == "q" }?.value, "maria")
        XCTAssertEqual(items.first { $0.name == "isClient" }?.value, "true")
        XCTAssertEqual(items.filter { $0.name == "ids" }.map(\.value), ["a", "b"])
        XCTAssertTrue(f.isFiltering)
        XCTAssertTrue(ContactFilters().query.items.isEmpty)
    }

    func testCreateSendsIdempotencyKeyAndBatchChunks() async throws {
        let t = MockTransport()
        t.on("POST", "/contacts") { req in
            XCTAssertEqual(req.value(forHTTPHeaderField: "Idempotency-Key"), "11111111-2222-4333-8444-555555555555")
            return .init(status: 201, body: Self.detailJSON)
        }
        t.on("POST", "/contacts/batch") { req in
            let body = (try? JSONSerialization.jsonObject(with: req.httpBody ?? Data())) as? [String: Any]
            let ids = body?["ids"] as? [String] ?? []
            XCTAssertLessThanOrEqual(ids.count, 100)
            XCTAssertEqual(body?["action"] as? String, "SET_CLIENT")
            return .init(status: 200, body: "{\"updated\":\(String(decoding: try! JSONSerialization.data(withJSONObject: ids), as: UTF8.self)),\"failed\":[]}")
        }
        let client = makeClient(t, store: InMemoryCredentialStore(.init(sessionToken: "s", csrfToken: "c")))
        let svc = ContactsService(client: client)
        var input = ContactInput()
        input.name = "Maria Souza"
        let created = try await svc.create(input, idempotencyKey: "11111111-2222-4333-8444-555555555555")
        XCTAssertEqual(created.id, "cm1a")
        let ids = (1...230).map { "id\($0)" }
        let result = try await svc.batchAll(ids: ids, action: .setClient)
        XCTAssertEqual(result.updated.count, 230)
        XCTAssertEqual(t.sent.filter { $0.url?.path == "/api/v1/contacts/batch" }.count, 3)
    }

    func testImportSendsCSVInFileField() async throws {
        let t = MockTransport()
        t.on("POST", "/contacts/import") { req in
            let body = String(decoding: req.httpBody ?? Data(), as: UTF8.self)
            XCTAssertTrue(body.contains("name=\"file\"; filename=\"contatos.csv\""))
            XCTAssertTrue(body.contains("Content-Type: text/csv"))
            return .init(status: 200, body: #"{"created":2,"errors":[],"rejectedCsv":""}"#)
        }
        let svc = ContactsService(client: makeClient(t, store: InMemoryCredentialStore(.init(sessionToken: "s", csrfToken: "c"))))
        let r = try await svc.importCSV(Data(ContactImportResult.templateCSV.utf8))
        XCTAssertEqual(r.created, 2)
    }

    func testCEPLookupParsesViaCEPAndFailsSilently() async {
        let t = MockTransportAnyHost()
        t.reply = { req in
            if req.url?.path == "/ws/01310100/json" {
                return (200, #"{"cep":"01310-100","logradouro":"Avenida Paulista","bairro":"Bela Vista","localidade":"São Paulo","uf":"SP"}"#)
            }
            return (200, #"{"erro":"true"}"#)
        }
        let lookup = ContactsCEPLookup(transport: t, base: URL(string: "https://viacep.test/ws/")!)
        let found = await lookup.lookup("01310-100")
        XCTAssertEqual(found?.street, "Avenida Paulista")
        XCTAssertEqual(found?.state, "SP")
        let missing = await lookup.lookup("99999-999")
        XCTAssertNil(missing)
        let short = await lookup.lookup("123")
        XCTAssertNil(short)
    }
}

/// Transporte que responde a qualquer host (ViaCEP).
final class MockTransportAnyHost: HTTPTransport, @unchecked Sendable {
    var reply: (URLRequest) -> (Int, String) = { _ in (404, "") }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (status, body) = reply(request)
        return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: [:])!)
    }
}
