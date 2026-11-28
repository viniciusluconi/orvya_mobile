import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import OrvyaKit

final class DashboardsIntegrationTests: XCTestCase {
    func testEveryDashboardDecodesForEachProfile() async throws {
        for account in [IT.Account.coordinator, .supervised, .collaborator] {
            let s = try await IT.login(account)
            let svc = DashboardsService(client: s.client)
            for days in [30, 60, 90] {
                let o = try await svc.overview(periodDays: days)
                XCTAssertEqual(o.movement.periodDays, days, account.rawValue)
                XCTAssertEqual(o.movement.withMovement + o.movement.withoutMovement, o.movement.active, account.rawValue)
                XCTAssertEqual(o.overdue.totals.total, DashboardActivityType.allCases.reduce(0) { $0 + o.overdue.totals.value($1) }, account.rawValue)
            }
            for period in DashboardPeriod.allCases {
                let st = try await svc.strategic(period: period)
                XCTAssertFalse(st.period.label.isEmpty)
                XCTAssertEqual(st.mattersCreatedClosed.count, 6)
            }
            let p = try await svc.personal()
            XCTAssertEqual(p.months.count, 12)
            XCTAssertEqual(p.months.reduce(0) { $0 + $1.totals.total }, p.totals.total)
            let a = try await svc.activities(period: .week)
            XCTAssertEqual(a.toDo.byResponsible.reduce(0) { $0 + $1.totals.total }, a.toDo.totals.total)
        }
    }

    func testFiltersByPeopleAndClient() async throws {
        let s = try await IT.login(.coordinator)
        let svc = DashboardsService(client: s.client)
        let me = s.me.user.id
        let mine = try await svc.strategic(period: .year, responsibleIds: [me])
        XCTAssertTrue(mine.toDoByResponsible.items.allSatisfy { $0.userId == me || $0.userId.hasPrefix("team:") })
        let clients = try await LookupService(client: s.client).suggest(.client, query: "", limit: 1)
        if let client = clients.first {
            let filtered = try await svc.overview(periodDays: 90, clientId: client.id)
            let all = try await svc.overview(periodDays: 90)
            XCTAssertLessThanOrEqual(filtered.matters.current, all.matters.current)
        }
    }

    func testOtherOfficeSeesNoSilvaNumbers() async throws {
        let silva = try await IT.login(.coordinator)
        let clients = try await LookupService(client: silva.client).suggest(.client, query: "", limit: 1)
        guard let client = clients.first else { throw XCTSkip("seed sem clientes") }
        let oliveira = DashboardsService(client: try await IT.login(.otherOffice).client)
        let o = try await oliveira.overview(periodDays: 90, clientId: client.id)
        XCTAssertEqual(o.matters.current, 0)
        XCTAssertEqual(o.movement.active, 0)
        let st = try await oliveira.strategic(period: .year, responsibleIds: [silva.me.user.id])
        XCTAssertEqual(st.toDoByResponsible.totals.total, 0)
        XCTAssertEqual(st.doneByResponsible.totals.total, 0)
    }
}
