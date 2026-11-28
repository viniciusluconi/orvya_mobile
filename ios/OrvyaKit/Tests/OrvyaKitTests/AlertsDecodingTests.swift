import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import OrvyaKit

/// Respostas de `AlertsInboxService` (Eloquent `toArray` decorado com contexto e sugestões de audiência).
final class AlertsDecodingTests: XCTestCase {
    static let movementAlert = #"""
    {"id":"al1","tenantId":"t1","userId":"u1","category":"MOVEMENT","important":false,"title":"Novo andamento em 00012345620268260100",
     "body":"Audiência de conciliação designada para 10/12/2026 às 14:00.","link":"/app/matters/m1?tab=events&movementId=mv1",
     "readAt":null,"createdAt":"2026-11-28T12:00:00.000Z","movementMatterId":"m1","movementGroupKey":"g1","movementIds":["mv1"],
     "handledMovementIds":[],"matter":{"id":"m1","title":"Ana x Banco","cnjNumber":"00012345620268260100"},"contextLabel":null,
     "hearingSuggestions":[{"event":"SCHEDULED","title":"Audiência de conciliação","date":"2026-12-10","time":"14:00","previousDate":null,
       "previousTime":null,"modality":"VIRTUAL","meetingUrl":"https://meet.example.com/x","location":null,"courthouse":null,"courtRoom":null,
       "rule":"SCHEDULED/AGENDADA_PARA","confidence":0.9,"movementId":"mv1","action":"CREATE","activities":[],"excerpt":"Designo audiência…",
       "canApply":true,"feedback":null}]}
    """#

    func testAlertWithHearingSuggestion() throws {
        let a = try OrvyaJSON.decoder().decode(AlertItem.self, from: Data(Self.movementAlert.utf8))
        XCTAssertTrue(a.isUnread)
        XCTAssertEqual(a.categoryValue, .movement)
        XCTAssertEqual(a.hearingSuggestions.count, 1)
        let s = try XCTUnwrap(a.hearingSuggestions.first)
        XCTAssertEqual(s.summary, "Criar audiência · 10/12/2026 · 14:00 · Virtual")
        XCTAssertFalse(s.isLowConfidence)
        XCTAssertEqual(a.contextText, "0001234-56.2026.8.26.0100 · Ana x Banco")
        XCTAssertEqual(AlertItem.formatText(a.title), "Novo andamento em 0001234-56.2026.8.26.0100")
    }

    func testApplyingKeepsContextAndSuggestions() throws {
        let listed = try OrvyaJSON.decoder().decode(AlertItem.self, from: Data(Self.movementAlert.utf8))
        // A resposta de marcar vem sem a decoração da lista.
        let server = try OrvyaJSON.decoder().decode(AlertItem.self, from: Data(#"{"id":"al1","category":"MOVEMENT","important":true,"title":"Novo andamento","body":null,"link":null,"readAt":"2026-11-28T13:00:00.000Z","createdAt":"2026-11-28T12:00:00.000Z"}"#.utf8))
        let merged = listed.applying(server)
        XCTAssertFalse(merged.isUnread)
        XCTAssertTrue(merged.important)
        XCTAssertEqual(merged.hearingSuggestions.count, 1)
        XCTAssertEqual(merged.matter?.id, "m1")
        XCTAssertEqual(merged.link, listed.link)
    }

    func testPlainAlertPageAndCounts() throws {
        let json = #"{"items":[{"id":"al2","tenantId":"t1","userId":"u1","category":"TASK","important":true,"title":"Você é o responsável por uma tarefa","body":"Revisar minuta","link":"/app/workspace?activity=a1","readAt":"2026-11-28T13:00:00.000Z","createdAt":"2026-11-28T12:00:00.000Z","movementMatterId":null,"movementGroupKey":null,"movementIds":[],"handledMovementIds":[],"contextLabel":"Revisar minuta","matter":null}],"nextCursor":"eyJvIjozMH0","total":31}"#
        let page = try OrvyaJSON.decoder().decode(Page<AlertItem>.self, from: Data(json.utf8))
        XCTAssertEqual(page.total, 31)
        XCTAssertEqual(page.nextCursor, "eyJvIjozMH0")
        XCTAssertEqual(page.items.first?.contextText, "Revisar minuta")
        XCTAssertTrue(page.items.first?.hearingSuggestions.isEmpty == true)
        let counts = try OrvyaJSON.decoder().decode(AlertCounts.self, from: Data(#"{"unread":4,"important":1,"byCategory":{"PUBLICATION":0,"MOVEMENT":3,"TASK":1}}"#.utf8))
        XCTAssertEqual(counts.byCategory["MOVEMENT"], 3)
    }

    func testMatterSuggestionsList() throws {
        let json = #"{"items":[{"event":"CANCELED","title":"Audiência","date":null,"time":null,"previousDate":null,"previousTime":null,"modality":null,"meetingUrl":null,"location":null,"courthouse":null,"courtRoom":null,"rule":"CANCELED/SEM_DATA","confidence":0.42,"movementId":"mv2","action":"CANCEL","activities":[{"id":"a9","title":"Audiência una","startAt":"2026-12-01T13:00:00.000Z","canApply":true}],"excerpt":null,"canApply":true,"feedback":null}]}"#
        let r = try OrvyaJSON.decoder().decode(AlertsMatterHearingSuggestions.self, from: Data(json.utf8))
        XCTAssertEqual(r.items.first?.activities.first?.id, "a9")
        XCTAssertTrue(r.items.first?.isLowConfidence == true)
    }

    func testListQueryAndBulkBodies() async throws {
        var q = AlertListQuery(category: .task, importantOnly: false, read: .read)
        q.cursor = "abc"
        let items = q.queryItems
        XCTAssertEqual(items.first { $0.name == "category" }?.value, "TASK")
        XCTAssertEqual(items.first { $0.name == "read" }?.value, "true")
        XCTAssertNil(items.first { $0.name == "unread" })

        let t = MockTransport()
        t.on("POST", "/alerts/read-all") { req in
            XCTAssertEqual(String(decoding: req.httpBody ?? Data(), as: UTF8.self), #"{"important":true}"#)
            return .init(status: 200, body: #"{"updated":3}"#)
        }
        let client = makeClient(t, store: InMemoryCredentialStore(.init(sessionToken: "s", csrfToken: "c")))
        let r = try await AlertsService(client: client).markAllRead(importantOnly: true)
        XCTAssertEqual(r.updated, 3)
    }
}
