import Foundation
import XCTest
@testable import OrvyaKit

final class AlertsIntegrationTests: XCTestCase {
    /// Uma tarefa atribuída ao colaborador gera o aviso; ele marca como lida, não lida e importante.
    func testAssignedTaskCreatesAlertAndMarks() async throws {
        let coordinator = try await IT.login(.coordinator)
        let collaborator = try await IT.login(.collaborator)
        let acts = ActivitiesService(client: coordinator.client)
        let suffix = IT.uniqueSuffix()
        let item = try await ActivityIT.titleItem(acts, .task, suffix)
        addTeardownBlock { try? await acts.deleteTitleItem(type: .task, id: item.id) }
        let list = try await ActivityIT.defaultList(acts)
        let task = try await acts.create(ActivityIT.taskInput(item: item, list: list, responsibleId: collaborator.me.user.id))
        addTeardownBlock { _ = try? await acts.delete(id: task.id) }

        let alerts = AlertsService(client: collaborator.client)
        let before = try await alerts.counts()
        let page = try await alerts.list(AlertListQuery(category: .task, read: .unread, limit: 100))
        let alert = try XCTUnwrap(page.items.first { $0.link?.contains(task.id) == true }, "o responsável recebe o aviso da tarefa")
        XCTAssertEqual(alert.categoryValue, .task)
        XCTAssertTrue(alert.isUnread)
        XCTAssertEqual(alert.link, "/app/workspace?activity=\(task.id)")
        XCTAssertGreaterThanOrEqual(before.unread, 1)
        XCTAssertGreaterThanOrEqual(before.byCategory["TASK"] ?? 0, 1)

        let read = try await alerts.markRead(id: alert.id, createdAt: alert.createdAt)
        XCTAssertNotNil(read.readAt)
        let afterRead = try await alerts.counts()
        XCTAssertEqual(afterRead.unread, before.unread - 1)
        let readPage = try await alerts.list(AlertListQuery(category: .task, read: .read, limit: 100))
        XCTAssertTrue(readPage.items.contains { $0.id == alert.id })
        let unread = try await alerts.markUnread(id: alert.id)
        XCTAssertNil(unread.readAt)

        let important = try await alerts.setImportant(id: alert.id, true)
        XCTAssertTrue(important.important)
        let importantPage = try await alerts.list(AlertListQuery(importantOnly: true, read: .all, limit: 100))
        XCTAssertTrue(importantPage.items.contains { $0.id == alert.id })
        _ = try await alerts.setImportant(id: alert.id, false)

        // Marcar todas como lidas vale para a aba (categoria) aberta.
        let all = try await alerts.markAllRead(category: .task)
        XCTAssertGreaterThanOrEqual(all.updated, 1)
        let none = try await alerts.list(AlertListQuery(category: .task, read: .unread))
        XCTAssertTrue(none.items.isEmpty)
        _ = try await alerts.markAllUnread(category: .task)
        let back = try await alerts.list(AlertListQuery(category: .task, read: .unread, limit: 100))
        XCTAssertTrue(back.items.contains { $0.id == alert.id })
        _ = try await alerts.markRead(id: alert.id)

        // O aviso é só do destinatário: outra pessoa (e outro escritório) recebe 404.
        await XCTAssertAPIError(try await AlertsService(client: coordinator.client).markRead(id: alert.id), status: 404)
        let other = try await IT.login(.otherOffice)
        await XCTAssertAPIError(try await AlertsService(client: other.client).setImportant(id: alert.id, true), status: 404)
    }

    func testPaginationAndCountsShape() async throws {
        let session = try await IT.login(.coordinator)
        let alerts = AlertsService(client: session.client)
        let counts = try await alerts.counts()
        XCTAssertEqual(Set(counts.byCategory.keys), Set(AlertCategory.allCases.map(\.rawValue)))
        XCTAssertEqual(counts.unread, counts.byCategory.values.reduce(0, +))
        let first = try await alerts.list(AlertListQuery(read: .all, limit: 1))
        if let cursor = first.nextCursor {
            let second = try await alerts.list(AlertListQuery(read: .all, limit: 1, cursor: cursor))
            XCTAssertNotEqual(second.items.first?.id, first.items.first?.id)
        }
    }

    func testMatterHearingSuggestionsAreScopedToVisibleMatters() async throws {
        let silva = try await IT.login(.coordinator)
        let matters: Page<JSONValue> = try await silva.client.send(.post("/matters/search", ["status": "ALL"]))
        guard let matterId = matters.items.first?["id"]?.stringValue else { throw XCTSkip("seed sem processos") }
        _ = try await AlertsService(client: silva.client).matterSuggestions(matterId: matterId)
        let other = try await IT.login(.otherOffice)
        await XCTAssertAPIError(try await AlertsService(client: other.client).matterSuggestions(matterId: matterId), status: 404)
    }
}
