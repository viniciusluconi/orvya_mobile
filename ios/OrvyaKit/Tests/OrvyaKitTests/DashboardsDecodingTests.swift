import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import OrvyaKit

private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
    try OrvyaJSON.decoder().decode(T.self, from: Data(json.utf8))
}

/// Formatos de `DashboardsService` (backend/app/Modules/Dashboards, DashboardsTest).
final class DashboardsDecodingTests: XCTestCase {
    func testDecodesOverview() throws {
        let o = try decode(DashboardOverview.self, #"""
        {"updatedAt":"2026-11-28T12:00:00.000Z",
         "overdue":{"totals":{"TASK":1,"EVENT":0,"DEADLINE":2,"HEARING":0,"total":3},"byResponsible":[{"userId":"u1","name":"Carla Mendes","TASK":1,"EVENT":0,"DEADLINE":2,"HEARING":0,"total":3},{"userId":"team:t1","name":"Equipe removida","TASK":0,"EVENT":0,"DEADLINE":0,"HEARING":0,"total":0}]},
         "movement":{"periodDays":30,"active":3,"withMovement":1,"withoutMovement":2,"weekly":[{"key":"2026-W47","label":"17/11","count":4}],"monthly":[{"key":"2026-11","label":"nov.","count":4}]},
         "matters":{"months":[{"key":"2026-09","label":"set.","count":2,"variation":0},{"key":"2026-10","label":"out.","count":3,"variation":50},{"key":"2026-11","label":"nov.","count":3,"variation":-12.5}],"current":3,"variation":0,"lawsuits":2,"cases":1}}
        """#)
        XCTAssertEqual(o.overdue.totals.deadline, 2)
        XCTAssertEqual(o.overdue.totals.value(.deadline), 2)
        XCTAssertEqual(o.overdue.byResponsible.first?.totals.total, 3)
        XCTAssertEqual(o.movement.withoutMovement, 2)
        XCTAssertEqual(o.matters.months.map(\.variation), [0, 50, -12.5])
        XCTAssertNotNil(o.updatedAt)
    }

    func testDecodesStrategicPersonalAndActivities() throws {
        let s = try decode(DashboardStrategic.self, #"""
        {"updatedAt":"2026-11-28T12:00:00.000Z","period":{"key":"month","label":"Este mês","from":"2026-11-01T03:00:00.000Z","to":"2026-12-01T03:00:00.000Z"},
         "movementByResponsible":{"insufficient":true,"minimum":3,"items":[{"userId":"u1","name":"Carla","count":5}]},
         "toDoByResponsible":{"totals":{"TASK":1,"EVENT":1,"DEADLINE":0,"HEARING":0,"total":2},"items":[]},
         "activeMattersByResponsible":{"total":3,"items":[{"userId":"u1","name":"Carla","count":2,"pct":66.7},{"userId":"t1","name":"Equipe Cível","count":1,"pct":33.3}]},
         "doneByResponsible":{"totals":{"TASK":0,"EVENT":0,"DEADLINE":1,"HEARING":0,"total":1},"items":[]},
         "mattersCreatedClosed":[{"key":"2026-11","label":"nov.","created":4,"closed":1}]}
        """#)
        XCTAssertTrue(s.movementByResponsible.insufficient)
        XCTAssertEqual(s.period.label, "Este mês")
        XCTAssertEqual(s.activeMattersByResponsible.items.map(\.pct), [66.7, 33.3])
        XCTAssertEqual(s.mattersCreatedClosed.last?.created, 4)

        let p = try decode(DashboardPersonal.self, #"{"updatedAt":"2026-11-28T12:00:00.000Z","months":[{"key":"2026-11","label":"nov.","TASK":3,"EVENT":0,"DEADLINE":0,"HEARING":0,"total":3}],"totals":{"TASK":3,"EVENT":0,"DEADLINE":0,"HEARING":0,"total":3}}"#)
        XCTAssertEqual(p.months.first?.totals.task, 3)
        XCTAssertEqual(p.totals.total, 3)

        let a = try decode(DashboardActivities.self, #"{"updatedAt":"2026-11-28T12:00:00.000Z","period":{"key":"week","label":"Esta semana"},"toDo":{"totals":{"TASK":1,"EVENT":0,"DEADLINE":0,"HEARING":0,"total":1},"byResponsible":[{"userId":"u1","name":"Carla","TASK":1,"EVENT":0,"DEADLINE":0,"HEARING":0,"total":1}]},"done":{"from":"2026-08-28T03:00:00.000Z","totals":{"TASK":4,"EVENT":0,"DEADLINE":0,"HEARING":0,"total":4},"byResponsible":[]}}"#)
        XCTAssertEqual(a.done.totals.total, 4)
        XCTAssertEqual(a.toDo.byResponsible.first?.name, "Carla")
    }

    func testServiceQueries() async throws {
        let t = MockTransport()
        t.on("GET", "/dashboards/strategic") { _ in .init(status: 404, body: #"{"error":{"code":"NOT_FOUND","message":"x"}}"#) }
        let s = DashboardsService(client: makeClient(t))
        _ = try? await s.strategic(period: .last90, responsibleIds: ["u1", "u2"])
        let url = try XCTUnwrap(t.sent.last?.url?.absoluteString)
        XCTAssertTrue(url.contains("period=last90") && url.contains("responsibleIds=u1,u2"), url)
    }
}
