import Foundation
import XCTest
@testable import OrvyaKit

/// Respostas de `WorkspaceService` (PHP) e dos indicadores do Financeiro e do ODSign usados pela Área de trabalho.
final class WorkspaceDecodingTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try OrvyaJSON.decoder().decode(T.self, from: Data(json.utf8))
    }

    func testSummaryAndCalendar() throws {
        let s = try decode(WorkspaceSummary.self, #"{"commitments":{"today":3,"overdue":5,"next7Days":12},"matters":{"newMovementsToday":2,"withoutMovements30dActive":7,"withoutMovements60dActive":4}}"#)
        XCTAssertEqual(s.commitments.overdue, 5)
        XCTAssertEqual(s.matters.withoutMovements60dActive, 4)
        let cal = try decode(WorkspaceCalendar.self, #"{"days":{"2026-11-28":2,"2026-11-30":1}}"#)
        XCTAssertEqual(cal.count(on: LocalDate(iso: "2026-11-28")!), 2)
        XCTAssertEqual(cal.count(on: LocalDate(iso: "2026-11-29")!), 0)
        let empty = try decode(WorkspaceCalendar.self, #"{"days":[]}"#)
        XCTAssertTrue(empty.days.isEmpty)
    }

    func testWidgets() throws {
        let my = try decode(WorkspaceMyActivities.self, #"{"period":"WEEK","from":"2026-11-22","to":"2026-11-28","concluded":4,"overdue":1,"open":6,"byType":[{"type":"TASK","concluded":2,"overdue":1,"open":3},{"type":"EVENT","concluded":0,"overdue":0,"open":1},{"type":"DEADLINE","concluded":2,"overdue":0,"open":1},{"type":"HEARING","concluded":0,"overdue":0,"open":1}],"updatedAt":"2026-11-28T17:00:00.000Z"}"#)
        XCTAssertEqual(my.byType.count, 4)
        XCTAssertEqual(my.from?.iso, "2026-11-22")
        let stats = try decode(WorkspaceStatistics.self, #"{"activeConsultations":3,"honorariesToBill":null,"expensesToBill":"150.00","documents30d":8,"movements30d":21,"updatedAt":"2026-11-28T17:00:00.000Z"}"#)
        XCTAssertNil(stats.honorariesToBill)
        XCTAssertEqual(stats.expensesToBill, "150.00")
        let rem = try decode(WorkspaceReminders.self, #"{"today":[{"id":"a1","type":"EVENT","title":"Reunião","dueDate":"2026-11-28","startAt":"2026-11-28T13:00:00.000Z","endAt":"2026-11-28T14:00:00.000Z","allDay":false,"responsibleId":"u1","responsibleTeamId":null,"matter":{"id":"m1","title":"Ana x Banco"}}],"tomorrow":[],"future":[]}"#)
        XCTAssertEqual(rem.today.first?.matter?.title, "Ana x Banco")
        let matters = try decode([WorkspaceMatter].self, #"[{"id":"m1","title":"Ana x Banco","type":"LAWSUIT","cnjNumber":"00012345620268260100","isImportant":true,"updatedAt":"2026-11-28T10:00:00.000Z","lastMovementAt":null,"responsibleId":"u1"}]"#)
        XCTAssertEqual(matters.first?.isImportant, true)
    }

    func testFinancialAndOdsignCards() throws {
        let accounts = try decode([WorkspaceFinancialAccount].self, #"[{"id":"fa1","name":"Conta principal","kind":"CHECKING","isDefault":true,"isActive":true,"startDate":null,"openingBalance":"0.00","bankCode":null,"agency":null,"accountNumber":null,"managerContactId":null,"manager":null,"chargeProvider":"ASAAS","chargeEnabled":true,"chargeStatus":"ACTIVE","chargeEnvironment":"PRODUCTION","chargeKeyLast4":"1234","balance":"1520.30","pendingIn":"0.00","pendingOut":"0.00","forecastBalance":"1720.30"}]"#)
        XCTAssertEqual(accounts.first?.balance, "1520.30")
        let page = try decode(WorkspaceEntriesPage.self, #"{"items":[],"nextCursor":null,"total":0,"totals":{"in":"0.00","out":"0.00","balance":"0.00","inSettled":"0.00","outSettled":"0.00","settledBalance":"-30.00","inPending":"500.00","outPending":"120.00","settledCount":2,"inPendingCount":3,"outPendingCount":1}}"#)
        XCTAssertEqual(page.totals?.settledBalance, "-30.00")
        let charges = try decode(WorkspaceChargeSummary.self, #"{"groups":{"RECEIVED":{"count":2,"value":"300.00","netValue":"290.50"},"PENDING":{"count":1,"value":"100.00","netValue":"100.00"}}}"#)
        XCTAssertEqual(charges.groups["RECEIVED"]?.netValue, "290.50")
        let counts = try decode(WorkspaceEnvelopeCounts.self, #"{"all":10,"action":1,"drafts":0,"progress":3,"completed":6,"expiring":0,"closed":0,"deleted":1,"unseen":0}"#)
        XCTAssertEqual(counts.progress, 3)
    }

    func testWeekStartsOnSunday() {
        XCTAssertEqual(WorkspaceService.weekStart(of: LocalDate(iso: "2026-11-28")!).iso, "2026-11-22") // sábado → domingo anterior
        XCTAssertEqual(WorkspaceService.weekStart(of: LocalDate(iso: "2026-11-22")!).iso, "2026-11-22")
    }
}
