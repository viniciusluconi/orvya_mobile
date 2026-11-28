import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import OrvyaKit

/// Respostas reais do módulo Publications (formatos de `PublicationsService::decorate/detail/assign` e `listSearches`).
final class PublicationsDecodingTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try OrvyaJSON.decoder().decode(T.self, from: Data(json.utf8))
    }

    static let listItem = #"""
    {"id":"cmpub1","tenantId":"t1","searchId":"cmsrch1","source":"IMPORT","publishedAt":"2026-11-20T15:00:00.000Z",
     "journal":"DJE-SP","content":"Intimação: fica a parte autora intimada para, no prazo de 15 (quinze) dias, apresentar réplica à contestação. Processo 1000123-64.2026.8.26.0100.",
     "cnjNumber":"10001236420268260100","status":"RECEIVED","matterId":null,"treatedById":null,"treatedAt":null,"createdAt":"2026-11-20T15:00:01.123Z",
     "cnjFormatted":"1000123-64.2026.8.26.0100","matter":null,
     "matterSuggestion":{"id":"cmm1","recordNumber":"4.525","label":"M de Cristo x Fabiano Camargo","sublabel":"1000123-64.2026.8.26.0100"},
     "treatedByName":null,"activitiesCount":0,"hasAiAnalysis":false}
    """#

    func testListPageDecodes() throws {
        let page = try decode(Page<Publication>.self, #"{"items":[\#(Self.listItem)],"nextCursor":"MjA=","total":42}"#)
        XCTAssertEqual(page.total, 42)
        XCTAssertEqual(page.nextCursor, "MjA=")
        let p = try XCTUnwrap(page.items.first)
        XCTAssertEqual(p.statusValue, .received)
        XCTAssertEqual(p.processNumber, "1000123-64.2026.8.26.0100")
        XCTAssertNil(p.matter)
        XCTAssertEqual(p.linkedOrSuggested?.id, "cmm1")
        XCTAssertEqual(p.linkedOrSuggested?.fullTitle(processNumber: p.processNumber), "Ficha 4.525 - 1000123-64.2026.8.26.0100 - M de Cristo x Fabiano Camargo")
        XCTAssertEqual(p.sourceLabel, "Importação manual")
        XCTAssertNil(p.activities)
        XCTAssertEqual(p.publishedAt.timeIntervalSince1970, 1_795_186_800, accuracy: 0.5)
    }

    func testDetailWithSearchAndActivities() throws {
        let json = #"""
        {"id":"cmpub2","tenantId":"t1","searchId":"cmsrch1","source":"DJEN","publishedAt":"2026-11-21T12:00:00.000Z","journal":null,
         "content":"<p>Designo audiência</p>","cnjNumber":null,"status":"ASSIGNED","matterId":"cmm1","treatedById":"u1","treatedAt":"2026-11-22T10:00:00.000Z",
         "createdAt":"2026-11-21T12:00:00.000Z","cnjFormatted":null,
         "matter":{"id":"cmm1","recordNumber":"12","label":"Ana x Banco","sublabel":null},"matterSuggestion":null,"treatedByName":"Carla Mendes",
         "activitiesCount":3,"hasAiAnalysis":true,
         "search":{"id":"cmsrch1","name":"Carla Mendes","oabNumber":"100000","oabUf":"SP"},
         "activities":[
          {"id":"a1","type":"DEADLINE","title":"Réplica","status":"OPEN","dueDate":"2026-12-11T00:00:00.000Z","startAt":null,"allDay":false,"responsibleName":"Carla Mendes"},
          {"id":"a2","type":"HEARING","title":"Audiência de conciliação","status":"DONE","dueDate":"2026-12-18T00:00:00.000Z","startAt":"2026-12-18T17:30:00.000Z","allDay":false,"responsibleName":"Equipe Cível"}
         ]}
        """#
        let p = try decode(Publication.self, json)
        XCTAssertEqual(p.statusValue, .assigned)
        XCTAssertEqual(p.search?.oabUf, "SP")
        XCTAssertEqual(p.activities?.count, 2)
        XCTAssertEqual(p.activities?.first?.dueDate?.iso, "2026-12-11")
        XCTAssertEqual(p.activities?.last?.activityType, .hearing)
        XCTAssertEqual(p.matter?.fullTitle(), "Ficha 12 - Ana x Banco")
        XCTAssertEqual(p.sourceLabel, "Captura automática do DJEN")
        XCTAssertEqual(p.treatedByName, "Carla Mendes")
    }

    func testAssignResultCarriesCreatedActivities() throws {
        let json = String(Self.listItem.dropLast()) + #","createdActivities":[{"id":"a9","type":"DEADLINE","title":"Réplica","dueDate":"2026-12-11T00:00:00.000Z","startAt":null,"responsibleId":"u1"}]}"#
        let r = try decode(PublicationAssignResult.self, json)
        XCTAssertEqual(r.publication.id, "cmpub1")
        XCTAssertEqual(r.createdActivities.map(\.id), ["a9"])
        XCTAssertEqual(r.createdActivities.first?.dueDate?.iso, "2026-12-11")
    }

    func testCountsNeighborsSuggestions() throws {
        let c = try decode(PublicationCounts.self, #"{"RECEIVED":9,"ASSIGNED":4,"REJECTED":2,"searches":2}"#)
        XCTAssertEqual(c.count(for: .received), 9)
        XCTAssertEqual(c.count(for: .rejected), 2)
        XCTAssertFalse(c.isEmpty)
        let n = try decode(PublicationNeighbors.self, #"{"previousId":null,"nextId":"cmpub3","position":1,"total":9}"#)
        XCTAssertNil(n.previousId)
        XCTAssertEqual(n.position, 1)
        let s = try decode(PublicationSuggestionsResponse.self, #"""
        {"suggestions":[
         {"type":"DEADLINE","title":"Prazo: apresentar réplica","dueDate":"2026-12-11","reason":"Prazo de 15 dias úteis a partir de 21/11/2026."},
         {"type":"HEARING","title":"Audiência de conciliação","startAt":"2026-12-18T17:30:00.000Z","reason":"Data de audiência encontrada no texto (18/12/2026)."},
         {"type":"TASK","title":"Verificar compromisso de 20/12/2026","dueDate":"2026-12-20","reason":"Data futura mencionada na publicação."}
        ]}
        """#)
        XCTAssertEqual(s.suggestions.count, 3)
        XCTAssertEqual(s.suggestions[0].dueDate?.iso, "2026-12-11")
        XCTAssertNotNil(s.suggestions[1].startAt)
        XCTAssertEqual(s.suggestions[2].activityType, .task)
    }

    func testImportResultAndExclude() throws {
        let r = try decode(PublicationImportResult.self, #"{"imported":1,"rejected":1,"errors":[{"line":2,"message":"content: Conteúdo muito curto"}],"rejectedItems":[{"publishedAt":"20/10/2026","journal":null,"content":"curto","cnjNumber":null}]}"#)
        XCTAssertEqual(r.imported, 1)
        XCTAssertEqual(r.errors.first?.line, 2)
        XCTAssertEqual(r.rejectedItems.first?["content"]?.stringValue, "curto")
        let e = try decode(PublicationExcludeResult.self, #"{"id":"cmpub1","excluded":true}"#)
        XCTAssertTrue(e.excluded)
    }

    func testImportPayloadParsingAndLineErrors() throws {
        guard case let .items(list) = try PublicationImportPayload.parse(#"  {"items":[{"publishedAt":"2026-11-20","content":"x"}]}"#) else { return XCTFail("JSON") }
        XCTAssertEqual(list.count, 1)
        guard case let .items(array) = try PublicationImportPayload.parse(#"[{"a":1},{"b":2}]"#) else { return XCTFail("lista") }
        XCTAssertEqual(array.count, 2)
        guard case let .csv(text) = try PublicationImportPayload.parse("data;diario;conteudo;cnj\n20/10/2026;DJE;texto;\n") else { return XCTFail("CSV") }
        XCTAssertTrue(text.hasPrefix("data;"))
        XCTAssertThrowsError(try PublicationImportPayload.parse("   ")) { XCTAssertEqual($0 as? PublicationImportPayload.ParseError, .empty) }
        XCTAssertThrowsError(try PublicationImportPayload.parse("{nope")) { XCTAssertEqual($0 as? PublicationImportPayload.ParseError, .invalidJSON) }

        let error = APIError.server(status: 422, code: "VALIDATION_ERROR", message: "Revise os campos indicados", fieldErrors: [
            FieldError(path: "items.1.content", message: "Conteúdo muito curto"),
            FieldError(path: "items.1.publishedAt", message: "Data inválida"),
            FieldError(path: "items.0", message: "Obrigatório"),
            FieldError(path: "csv", message: "Informe o arquivo"),
        ], requestId: nil)
        let lines = PublicationImportPayload.lineErrors(from: error)
        XCTAssertEqual(lines, [
            PublicationImportLineError(line: 1, message: "linha: Obrigatório"),
            PublicationImportLineError(line: 2, message: "content: Conteúdo muito curto; publishedAt: Data inválida"),
        ])
    }

    func testSearchListAndSituation() throws {
        let json = #"""
        {"items":[
          {"id":"s1","tenantId":"t1","kind":"DIARIO","personKind":"PF","name":"Carla Mendes","homonymRisk":false,"oabNumber":"100000","oabUf":"SP","cpf":null,
           "scope":"ALL","states":[],"recipientIds":["u1","u2"],"isActive":true,"activeFrom":"2026-10-28T12:00:00.000Z","createdAt":"2026-10-28T12:00:00.000Z",
           "lastSyncAt":"2026-11-28T06:00:00.000Z","lastError":null,"lastErrorAt":null},
          {"id":"s2","tenantId":"t1","kind":"DIARIO","personKind":"PJ","name":"Silva & Associados","homonymRisk":true,"oabNumber":null,"oabUf":null,"cpf":null,
           "scope":"MANY_STATES","states":["SP","RJ"],"recipientIds":["u1"],"isActive":true,"activeFrom":"2026-11-18T12:00:00.000Z","createdAt":"2026-11-18T12:00:00.000Z",
           "lastSyncAt":null,"lastError":"O diário não respondeu.","lastErrorAt":"2026-11-28T06:00:00.000Z"},
          {"id":"s3","tenantId":"t1","kind":"DIARIO","personKind":"PF","name":"Rafael Costa","homonymRisk":false,"oabNumber":"5555","oabUf":"PR","cpf":"52998224725",
           "scope":"ONE_STATE","states":["PR"],"recipientIds":["u2"],"isActive":false,"activeFrom":"2030-01-01T00:00:00.000Z","createdAt":"2026-11-18T12:00:00.000Z"}
        ],"limit":15,"used":2,"provider":{"name":"DJEN","automatic":true}}
        """#
        let list = try decode(PublicationSearchList.self, json)
        XCTAssertEqual(list.items.count, 3)
        XCTAssertEqual(list.limitCount, 15)
        XCTAssertFalse(list.isFull)
        XCTAssertTrue(list.provider.automatic)
        XCTAssertEqual(list.captureFailures, 1)
        let now = OrvyaJSON.parseInstant("2026-11-28T12:00:00.000Z")!
        XCTAssertEqual(list.items[0].situation(now: now), .active)
        XCTAssertEqual(list.items[1].situation(now: now), .failed("O diário não respondeu."))
        XCTAssertEqual(list.items[2].situation(now: now), .inactive)
        XCTAssertEqual(list.items[1].scopeValue, .manyStates)
        let zero = try decode(PublicationSearchList.self, #"{"items":[],"limit":0,"used":0,"provider":{"name":"manual","automatic":false}}"#)
        XCTAssertTrue(zero.isFull)
    }

    func testAssignAndSearchBodiesEncodeLikeTheWeb() throws {
        let input = PublicationAssignInput(matterId: "cmm1", createActivities: [
            PublicationActivityInput(type: .deadline, title: "Réplica", dueDate: LocalDate(iso: "2026-12-11"), startAt: nil, responsibleId: "u1"),
            PublicationActivityInput(type: .hearing, title: "Audiência", dueDate: nil, startAt: OrvyaJSON.parseInstant("2026-12-18T17:30:00.000Z"), responsibleId: "u1"),
        ])
        let data = try OrvyaJSON.encoder().encode(input)
        XCTAssertEqual(String(decoding: data, as: UTF8.self),
                       #"{"createActivities":[{"dueDate":"2026-12-11","responsibleId":"u1","startAt":null,"title":"Réplica","type":"DEADLINE"},{"dueDate":null,"responsibleId":"u1","startAt":"2026-12-18T17:30:00.000Z","title":"Audiência","type":"HEARING"}],"matterId":"cmm1","workflowId":null}"#)

        let search = PublicationSearchInput(name: "Ana", homonymRisk: true, oabNumber: "123", oabUf: "SP", cpf: nil, scope: .oneState, states: ["SP"], recipientIds: ["u1"])
        let s = try JSONSerialization.jsonObject(with: OrvyaJSON.encoder().encode(search)) as? [String: Any]
        XCTAssertEqual(s?["kind"] as? String, "DIARIO")
        XCTAssertEqual(s?["personKind"] as? String, "PF")
        XCTAssertEqual(s?["scope"] as? String, "ONE_STATE")
        XCTAssertEqual(s?["isActive"] as? Bool, true)
        XCTAssertNil(s?["cpf"])
    }

    func testServiceSendsQueryAndTreatmentPaths() async throws {
        let t = MockTransport()
        t.on("GET", "/auth/csrf") { _ in .init(status: 200, body: #"{"csrfToken":"c1"}"#, headers: ["Set-Cookie": "orvya_csrf=c1; path=/"]) }
        t.on("GET", "/publications") { req in
            XCTAssertEqual(req.url?.query, "status=REJECTED&q=r%C3%A9plica&period=30d&limit=20")
            return .init(status: 200, body: #"{"items":[\#(Self.listItem)],"nextCursor":null,"total":1}"#)
        }
        t.on("POST", "/publications/cmpub1/discard") { req in
            XCTAssertEqual(req.value(forHTTPHeaderField: "X-CSRF-Token"), "c1")
            XCTAssertEqual(req.httpBody.map { String(decoding: $0, as: UTF8.self) }, "{}")
            return .init(status: 200, body: Self.listItem.replacingOccurrences(of: #""status":"RECEIVED""#, with: #""status":"REJECTED""#))
        }
        t.on("POST", "/publications/import") { req in
            let body = try? JSONSerialization.jsonObject(with: req.httpBody ?? Data()) as? [String: Any]
            XCTAssertEqual(body?["csv"] as? String, "data;diario;conteudo;cnj\n20/10/2026;DJE;Texto longo o bastante;")
            XCTAssertNil(body?["items"])
            return .init(status: 201, body: #"{"imported":1,"rejected":0,"errors":[],"rejectedItems":[]}"#)
        }
        let svc = PublicationsService(client: makeClient(t, store: InMemoryCredentialStore(.init(sessionToken: "s1", csrfToken: nil))))
        let page = try await svc.list(status: .rejected, query: " réplica ", period: .last30)
        XCTAssertEqual(page.items.count, 1)
        let discarded = try await svc.discard(id: "cmpub1")
        XCTAssertEqual(discarded.statusValue, .rejected)
        let imported = try await svc.importPublications(try PublicationImportPayload.parse("data;diario;conteudo;cnj\n20/10/2026;DJE;Texto longo o bastante;"))
        XCTAssertEqual(imported.imported, 1)
    }
}
