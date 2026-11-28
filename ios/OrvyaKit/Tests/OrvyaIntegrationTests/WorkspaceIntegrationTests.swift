import Foundation
import XCTest
@testable import OrvyaKit

final class WorkspaceIntegrationTests: XCTestCase {
    func testSummaryCalendarAndWidgetsForCoordinator() async throws {
        let session = try await IT.login(.coordinator)
        let svc = WorkspaceService(client: session.client)
        let summary = try await svc.summary()
        XCTAssertGreaterThanOrEqual(summary.commitments.next7Days, 0)
        XCTAssertGreaterThanOrEqual(summary.matters.withoutMovements30dActive, summary.matters.withoutMovements60dActive,
                                    "quem está parado há 60 dias também está há 30")
        let today = ActivityIT.today
        let calendar = try await svc.calendar(year: today.year, month: today.month)
        XCTAssertTrue(calendar.days.keys.allSatisfy { $0.hasPrefix(String(format: "%04d-%02d", today.year, today.month)) })
        XCTAssertTrue(calendar.days.values.allSatisfy { $0 > 0 })

        let mine = try await svc.myActivities(period: .month)
        XCTAssertEqual(mine.byType.count, 4)
        XCTAssertEqual(mine.open, mine.byType.reduce(0) { $0 + $1.open })
        let all = try await svc.myActivities(period: .week, allPeople: true)
        XCTAssertGreaterThanOrEqual(all.open + all.concluded + all.overdue, 0)
        let stats = try await svc.statistics()
        XCTAssertNotNil(stats.honorariesToBill, "o coordenador do seed acessa honorários")
        let reminders = try await svc.reminders()
        XCTAssertLessThanOrEqual(reminders.future.count, 5)
        let matters = try await svc.matters()
        XCTAssertLessThanOrEqual(matters.count, 5)

        // Card Financeiro do coordenador (com `financial.access`).
        let accounts = try await svc.financialAccounts()
        let first = LocalDate(year: today.year, month: today.month, day: 1)
        _ = try await svc.entriesTotals(from: first, to: first.adding(days: 27))
        if let account = accounts.first(where: { $0.isActive && $0.chargeEnabled == true }) {
            _ = try await svc.chargeSummary(accountId: account.id, from: first, to: today)
        }
    }

    func testCollaboratorSeesNoMoneyAndNoFinancialCard() async throws {
        let session = try await IT.login(.collaborator)
        let svc = WorkspaceService(client: session.client)
        let stats = try await svc.statistics()
        XCTAssertNil(stats.honorariesToBill)
        XCTAssertNil(stats.expensesToBill)
        let today = ActivityIT.today
        await XCTAssertAPIError(try await svc.entriesTotals(from: today, to: today), status: 403)
        _ = try await svc.summary()
    }

    func testSummaryCountsANewTaskForToday() async throws {
        let session = try await IT.login(.coordinator)
        let acts = ActivitiesService(client: session.client)
        let svc = WorkspaceService(client: session.client)
        let suffix = IT.uniqueSuffix()
        let item = try await ActivityIT.titleItem(acts, .task, suffix)
        addTeardownBlock { try? await acts.deleteTitleItem(type: .task, id: item.id) }
        let before = try await svc.summary(responsibleIds: [session.me.user.id])
        let task = try await acts.create(ActivityIT.taskInput(item: item, list: try await ActivityIT.defaultList(acts), responsibleId: session.me.user.id))
        addTeardownBlock { _ = try? await acts.delete(id: task.id) }
        let after = try await svc.summary(responsibleIds: [session.me.user.id])
        XCTAssertEqual(after.commitments.today, before.commitments.today + 1)
        let today = ActivityIT.today
        let calendar = try await svc.calendar(year: today.year, month: today.month)
        XCTAssertGreaterThanOrEqual(calendar.count(on: today), 1)
    }
}
