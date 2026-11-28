import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import OrvyaKit

/// Fluxos de atividades contra o backend do CI (seed de demonstração). Cada teste cria e apaga os próprios dados.
enum ActivityIT {
    static var today: LocalDate { LocalDate(Date(), timeZone: .saoPaulo) }

    /// Instante `hour:minute` de um dia no fuso de São Paulo.
    static func instant(_ day: LocalDate, _ hour: Int, _ minute: Int = 0) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .saoPaulo
        return cal.date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: hour, minute: minute))!
    }

    /// Item de título próprio do teste (o servidor exige um título da tabela do tipo). Quem chama apaga no fim.
    static func titleItem(_ svc: ActivitiesService, _ type: ActivityType, _ suffix: String) async throws -> ActivityTitleCatalogItem {
        try await svc.createTitleItem(type: type, name: "\(type.label) \(suffix)", defaultDescription: "Observação padrão \(suffix)")
    }

    static func defaultList(_ svc: ActivitiesService) async throws -> ActivityTaskList {
        let lists = try await svc.taskLists()
        return try XCTUnwrap(lists.first { $0.isDefault } ?? lists.first, "a lista padrão é criada se faltar")
    }

    static func taskInput(item: ActivityTitleCatalogItem, list: ActivityTaskList, responsibleId: String, due: LocalDate? = today) -> ActivityInput {
        var input = ActivityInput(type: .task, title: item.name)
        input.titleItemId = item.id
        input.taskListId = list.id
        input.responsibleId = responsibleId
        input.dueDate = due
        input.description = "Criada pelos testes de integração do iOS."
        return input
    }

}

final class ActivitiesIntegrationTests: XCTestCase {
    /// Exclui a atividade no fim do teste (vai para a lixeira, que o cron expurga).
    private func cleanUp(_ svc: ActivitiesService, _ id: String) {
        addTeardownBlock { _ = try? await svc.delete(id: id) }
    }

    func testTaskLifecycleWithVersionChecklistCommentsAttachmentsAndTrash() async throws {
        let session = try await IT.login(.coordinator)
        let svc = ActivitiesService(client: session.client)
        let suffix = IT.uniqueSuffix()
        let item = try await ActivityIT.titleItem(svc, .task, suffix)
        addTeardownBlock { try? await svc.deleteTitleItem(type: .task, id: item.id) }

        let list = try await ActivityIT.defaultList(svc)
        let detail = try await svc.create(ActivityIT.taskInput(item: item, list: list, responsibleId: session.me.user.id))
        cleanUp(svc, detail.id)
        XCTAssertEqual(detail.activity.title, item.name, "o título vem do item da tabela")
        XCTAssertEqual(detail.activity.type, .task)
        XCTAssertTrue(detail.activity.isOpen)
        XCTAssertEqual(detail.activity.dueDate, ActivityIT.today)
        XCTAssertEqual(detail.activity.taskListId, list.id)
        XCTAssertTrue(detail.permissions.canEdit && detail.permissions.canDelete && detail.permissions.canComplete)

        // Lista do dia e lista da tarefa.
        var q = ActivityListQuery()
        q.taskListId = list.id
        q.types = [.task]
        q.q = suffix
        let page = try await svc.list(q)
        XCTAssertTrue(page.items.contains { $0.id == detail.id })

        // Edição com If-Match; a versão antiga é recusada.
        var edit = ActivityIT.taskInput(item: item, list: list, responsibleId: session.me.user.id)
        edit.priority = 3
        edit.description = "Observação editada \(suffix)"
        let edited = try await svc.update(id: detail.id, edit, version: detail.activity.version)
        XCTAssertEqual(edited.activity.priority, 3)
        XCTAssertGreaterThan(edited.activity.version, detail.activity.version)
        await XCTAssertAPIError(try await svc.update(id: detail.id, edit, version: detail.activity.version), status: 409, code: "VERSION_CONFLICT")
        let notes = try await svc.updateDescription(id: detail.id, description: "Só as observações", version: edited.activity.version)
        XCTAssertEqual(notes.activity.description, "Só as observações")

        // Ações rápidas e reagendamento.
        let quick = try await svc.quick(id: detail.id, ActivityQuickPatch(priority: 1))
        XCTAssertEqual(quick.activity.priority, 1)
        let tomorrow = try await svc.reschedule(id: detail.id, .tomorrow)
        XCTAssertEqual(tomorrow.activity.dueDate, ActivityIT.today.adding(days: 1))
        let noDate = try await svc.reschedule(id: detail.id, .none)
        XCTAssertNil(noDate.activity.dueDate, "só a tarefa pode ficar sem data")
        let dated = try await svc.reschedule(id: detail.id, to: ActivityIT.today.adding(days: 3), startAt: nil)
        XCTAssertEqual(dated.activity.dueDate, ActivityIT.today.adding(days: 3))

        // Checklist.
        let checklist = try await svc.addChecklist(activityId: detail.id, title: "Documentos", items: [ActivityChecklistItem(text: "RG")])
        XCTAssertEqual(checklist.items.count, 1)
        let withItem = try await svc.updateChecklist(activityId: detail.id, checklistId: checklist.id, title: "Documentos", items: checklist.items + [ActivityChecklistItem(text: "CPF")])
        XCTAssertEqual(withItem.items.count, 2)
        XCTAssertFalse(withItem.items.contains { $0.id.isEmpty }, "o servidor dá id aos itens novos")
        let toggled = try await svc.toggleChecklistItem(activityId: detail.id, checklistId: checklist.id, itemId: withItem.items[0].id, done: true)
        XCTAssertEqual(toggled.doneCount, 1)
        let all = try await svc.checklists(activityId: detail.id)
        XCTAssertEqual(all.count, 1)
        try await svc.deleteChecklist(activityId: detail.id, checklistId: checklist.id)
        let none = try await svc.checklists(activityId: detail.id)
        XCTAssertTrue(none.isEmpty)

        // Comentário com menção e histórico.
        let members = try await LookupService(client: session.client).members()
        let mention = members.first { $0.userId != session.me.user.id && ($0.status == nil || $0.status == "ACTIVE") }
        let comment = try await svc.addComment(activityId: detail.id, text: "Pode revisar? \(suffix)", mentions: mention.map { [$0.userId] } ?? [])
        XCTAssertEqual(comment.kind, "MANUAL")
        let comments = try await svc.comments(activityId: detail.id)
        XCTAssertTrue(comments.contains { $0.id == comment.id })
        let history = try await svc.history(activityId: detail.id)
        XCTAssertFalse(history.isEmpty)
        XCTAssertTrue(history.allSatisfy { $0.kind == "AUTOMATIC" })

        // Anexo: enviar, baixar e excluir.
        let content = Data("Anexo de teste \(suffix)".utf8)
        let attachments = try await svc.uploadAttachments(id: detail.id, files: [ActivityUploadFile(name: "teste-\(suffix).txt", data: content, mimeType: "text/plain")])
        let attachment = try XCTUnwrap(attachments.first { $0.fileName == "teste-\(suffix).txt" })
        XCTAssertEqual(attachment.sizeBytes, content.count)
        let downloaded = try await svc.downloadAttachment(activityId: detail.id, attachment: attachment)
        XCTAssertEqual(downloaded.data, content)
        XCTAssertEqual(downloaded.fileName, attachment.fileName)
        let remaining = try await svc.deleteAttachment(activityId: detail.id, attachmentId: attachment.id)
        XCTAssertFalse(remaining.contains { $0.id == attachment.id })

        // Concluir (com documento e chave de idempotência), reabrir, cancelar.
        let key = UUID().uuidString.lowercased()
        let doc = ActivityUploadFile(name: "resultado-\(suffix).txt", data: Data("ok".utf8), mimeType: "text/plain")
        let done = try await svc.complete(id: detail.id, result: "Concluída pelo teste", files: [doc], idempotencyKey: key)
        XCTAssertTrue(done.activity.isDone)
        XCTAssertEqual(done.activity.completionResult, "Concluída pelo teste")
        XCTAssertEqual(done.activity.completedById, session.me.user.id)
        XCTAssertTrue(done.attachments.contains { $0.fileName == doc.name })
        let reopened = try await svc.reopen(id: detail.id)
        XCTAssertTrue(reopened.activity.isOpen)
        XCTAssertNil(reopened.activity.completedAt)
        let canceled = try await svc.cancel(id: detail.id, reason: "Motivo do teste")
        XCTAssertTrue(canceled.activity.isCanceled)
        XCTAssertEqual(canceled.activity.completionResult, "Motivo do teste")
        _ = try await svc.reopen(id: detail.id)

        // Lixeira: excluir, aparecer na lixeira, restaurar.
        let deleted = try await svc.delete(id: detail.id)
        XCTAssertEqual(deleted.deleted, 1)
        await XCTAssertAPIError(try await svc.detail(id: detail.id), status: 404)
        let trash = try await svc.trash()
        let trashed = try XCTUnwrap(trash.items.first { $0.id == detail.id })
        XCTAssertNotNil(trashed.purgeAt)
        let restored = try await svc.restore(id: detail.id)
        XCTAssertNil(restored.activity.deletedAt)
        let again = try await svc.detail(id: detail.id)
        XCTAssertEqual(again.id, detail.id)
    }

    func testRecurringEventEditFollowingAndDeleteFollowing() async throws {
        let session = try await IT.login(.coordinator)
        let svc = ActivitiesService(client: session.client)
        let suffix = IT.uniqueSuffix()
        let item = try await ActivityIT.titleItem(svc, .event, suffix)
        addTeardownBlock { try? await svc.deleteTitleItem(type: .event, id: item.id) }

        let first = ActivityIT.today.adding(days: 1)
        var input = ActivityInput(type: .event, title: item.name)
        input.titleItemId = item.id
        input.startAt = ActivityIT.instant(first, 10)
        input.endAt = ActivityIT.instant(first, 11)
        input.responsibleId = session.me.user.id
        input.modality = "PRESENCIAL"
        input.location = "Escritório"
        input.recurrenceRule = "WEEKLY"
        input.recurrenceUntil = first.adding(days: 21)
        input.alertAmount = 2
        input.alertUnit = "HOURS"
        let root = try await svc.create(input)
        cleanUp(svc, root.id)
        XCTAssertEqual(root.activity.recurrenceRule, "WEEKLY")
        XCTAssertEqual(root.seriesId, root.id)
        XCTAssertEqual(root.activity.dueDate, first, "o servidor deriva o dia do início em São Paulo")

        var q = ActivityListQuery()
        q.from = ActivityIT.today
        q.to = first.adding(days: 30)
        q.q = suffix
        q.types = [.event]
        let calendar = try await svc.calendar(q)
        let series = calendar.items.filter { $0.id == root.id || $0.recurrenceParentId == root.id }.sorted { ($0.startAt ?? .distantPast) < ($1.startAt ?? .distantPast) }
        for o in series where o.id != root.id { cleanUp(svc, o.id) }
        XCTAssertEqual(series.count, 4, "semanal por 21 dias: a raiz e mais 3 ocorrências")
        XCTAssertEqual(calendar.truncated, false)

        // "Esta e as próximas": a 2ª ocorrência e as seguintes mudam; a raiz não.
        let second = try await svc.detail(id: series[1].id)
        var change = ActivityInput(editing: second.activity)
        change.location = "Sala \(suffix)"
        _ = try await svc.update(id: second.id, change, version: second.activity.version, following: true)
        let third = try await svc.detail(id: series[2].id)
        XCTAssertEqual(third.activity.location, "Sala \(suffix)")
        let rootAfter = try await svc.detail(id: root.id)
        XCTAssertEqual(rootAfter.activity.location, "Escritório")

        // Excluir a 3ª e as próximas encerra a série.
        let removed = try await svc.delete(id: series[2].id, following: true)
        XCTAssertEqual(removed.deleted, 2)
        await XCTAssertAPIError(try await svc.detail(id: series[3].id), status: 404)
        _ = try await svc.detail(id: series[1].id)
    }

    func testDeadlineAndHearingValidationAndRecord() async throws {
        let session = try await IT.login(.coordinator)
        let svc = ActivitiesService(client: session.client)
        let suffix = IT.uniqueSuffix()
        let item = try await ActivityIT.titleItem(svc, .deadline, suffix)
        addTeardownBlock { try? await svc.deleteTitleItem(type: .deadline, id: item.id) }

        // Prazo sem data: 422 com o campo.
        var input = ActivityInput(type: .deadline, title: item.name)
        input.titleItemId = item.id
        input.responsibleId = session.me.user.id
        do {
            _ = try await svc.create(input)
            XCTFail("prazo sem data limite deveria ser recusado")
        } catch let e as APIError {
            XCTAssertEqual(e.status, 422)
            XCTAssertNotNil(e.fieldMessages["dueDate"])
        }
        // Sem título da tabela.
        var noTitle = input
        noTitle.titleItemId = nil
        noTitle.dueDate = ActivityIT.today.adding(days: 5)
        await XCTAssertAPIError(try await svc.create(noTitle), status: 422)

        input.dueDate = ActivityIT.today.adding(days: 5)
        input.alertAmount = 2
        input.alertUnit = "DAYS"
        let deadline = try await svc.create(input)
        cleanUp(svc, deadline.id)
        XCTAssertEqual(deadline.activity.dueDate, ActivityIT.today.adding(days: 5))
        XCTAssertNotNil(deadline.activity.alertAt)
        await XCTAssertAPIError(try await svc.reschedule(id: deadline.id, .none), status: 422, code: "DATE_REQUIRED")

        // Registro do processo (texto rico, data e hora).
        let matters: Page<JSONValue> = try await session.client.send(.post("/matters/search", ["status": "ALL"]))
        guard let matterId = matters.items.first?["id"]?.stringValue else { throw XCTSkip("seed sem processos") }
        let record = try await svc.createRecord(ActivityRecordInput(contentHtml: "<p>Registro \(suffix)</p>", matterId: matterId, responsibleId: session.me.user.id,
                                                                    date: ActivityIT.today, time: "09:30"))
        cleanUp(svc, record.id)
        XCTAssertEqual(record.activity.type, .record)
        XCTAssertEqual(record.activity.title, "Registro \(suffix)")
        let updated = try await svc.updateRecord(id: record.id, ActivityRecordInput(contentHtml: "<p>Registro editado \(suffix)</p>", matterId: matterId,
                                                                                   responsibleId: session.me.user.id, date: ActivityIT.today, time: nil))
        XCTAssertTrue(updated.activity.allDay, "registro sem hora fica como dia inteiro")
        await XCTAssertAPIError(try await svc.complete(id: record.id, result: nil), status: 403, code: "FORBIDDEN")
        await XCTAssertAPIError(try await svc.reschedule(id: record.id, .tomorrow), status: 422, code: "RECORD_READONLY")
        var recQuery = ActivityListQuery()
        recQuery.matterId = matterId
        recQuery.types = [.record]
        let records = try await svc.list(recQuery)
        XCTAssertTrue(records.items.contains { $0.id == record.id })
    }

    func testTaskListsCrudAndReorder() async throws {
        let session = try await IT.login(.autonomous)
        let svc = ActivitiesService(client: session.client)
        let suffix = IT.uniqueSuffix()
        let a = try await svc.createTaskList(name: "Lista A \(suffix.suffix(12))")
        let b = try await svc.createTaskList(name: "Lista B \(suffix.suffix(12))")
        addTeardownBlock { try? await svc.deleteTaskList(id: a.id); try? await svc.deleteTaskList(id: b.id) }
        XCTAssertFalse(a.isDefault)
        let renamed = try await svc.renameTaskList(id: a.id, name: "Renomeada \(suffix.suffix(12))")
        XCTAssertEqual(renamed.name, "Renomeada \(suffix.suffix(12))")
        let custom = try await svc.taskLists().filter { !$0.isDefault }.map(\.id)
        let reordered = try await svc.reorderTaskLists(ids: [b.id, a.id] + custom.filter { $0 != a.id && $0 != b.id })
        let order = reordered.filter { !$0.isDefault }.map(\.id)
        XCTAssertLessThan(order.firstIndex(of: b.id)!, order.firstIndex(of: a.id)!)
        let def = try await ActivityIT.defaultList(svc)
        await XCTAssertAPIError(try await svc.deleteTaskList(id: def.id), status: 422, code: "DEFAULT_LIST")
        try await svc.deleteTaskList(id: a.id)
        let after = try await svc.taskLists()
        XCTAssertFalse(after.contains { $0.id == a.id })
        // A lista é só de quem a criou.
        let other = try await IT.login(.coordinator)
        await XCTAssertAPIError(try await ActivitiesService(client: other.client).renameTaskList(id: b.id, name: "x"), status: 404)
    }

    func testCollaboratorPermissions() async throws {
        let coordinator = try await IT.login(.coordinator)
        let svc = ActivitiesService(client: coordinator.client)
        let suffix = IT.uniqueSuffix()
        let item = try await ActivityIT.titleItem(svc, .task, suffix)
        addTeardownBlock { try? await svc.deleteTitleItem(type: .task, id: item.id) }
        let task = try await svc.create(ActivityIT.taskInput(item: item, list: try await ActivityIT.defaultList(svc), responsibleId: coordinator.me.user.id))
        cleanUp(svc, task.id)

        let collaborator = try await IT.login(.collaborator)
        let csvc = ActivitiesService(client: collaborator.client)
        // Vê (sem processo), mas não edita, não exclui nem conclui a tarefa de outra pessoa.
        let seen = try await csvc.detail(id: task.id)
        XCTAssertEqual(seen.permissions, ActivityPermissions(canEdit: false, canDelete: false, canComplete: false))
        let member = try XCTUnwrap(collaborator.me.membership)
        XCTAssertFalse(member.canEditActivity(seen.activity.ref))
        XCTAssertFalse(member.canCompleteActivity(seen.activity.ref))
        await XCTAssertAPIError(try await csvc.update(id: task.id, ActivityIT.taskInput(item: item, list: try await ActivityIT.defaultList(svc), responsibleId: coordinator.me.user.id), version: seen.activity.version), status: 403)
        await XCTAssertAPIError(try await csvc.complete(id: task.id, result: nil), status: 403)
        await XCTAssertAPIError(try await csvc.delete(id: task.id), status: 403)
        await XCTAssertAPIError(try await csvc.quick(id: task.id, ActivityQuickPatch(priority: 2)), status: 403)
        // Comentar é permitido a quem vê.
        _ = try await csvc.addComment(activityId: task.id, text: "Comentário do colaborador \(suffix)", mentions: [])
        // Prazo e audiência: o perfil não cria.
        var deadline = ActivityInput(type: .deadline, title: "Prazo")
        deadline.titleItemId = item.id
        deadline.responsibleId = collaborator.me.user.id
        deadline.dueDate = ActivityIT.today
        await XCTAssertAPIError(try await csvc.create(deadline), status: 403)
        XCTAssertFalse(member.canCreateActivity(.deadline))
        await XCTAssertAPIError(try await csvc.createTitleItem(type: .hearing, name: "Audiência \(suffix)", defaultDescription: nil), status: 403)
    }

    func testOtherOfficeCannotSeeSilvaActivity() async throws {
        let silva = try await IT.login(.coordinator)
        let svc = ActivitiesService(client: silva.client)
        var q = ActivityListQuery()
        q.limit = 1
        let page = try await svc.list(q)
        guard let id = page.items.first?.id else { throw XCTSkip("seed sem atividades") }
        let oliveira = try await IT.login(.otherOffice)
        let other = ActivitiesService(client: oliveira.client)
        await XCTAssertAPIError(try await other.detail(id: id), status: 404)
        await XCTAssertAPIError(try await other.comments(activityId: id), status: 404)
        await XCTAssertAPIError(try await other.reopen(id: id), status: 404)
        await XCTAssertAPIError(try await other.restore(id: id), status: 404)
        let theirs = try await other.list(ActivityListQuery())
        XCTAssertFalse(theirs.items.contains { $0.id == id })
    }

    func testCalendarRecentCommentsExportAndIcal() async throws {
        let session = try await IT.login(.coordinator)
        let svc = ActivitiesService(client: session.client)
        let today = ActivityIT.today
        var q = ActivityListQuery()
        q.from = LocalDate(year: today.year, month: today.month, day: 1)
        q.to = q.from!.adding(days: 40)
        q.status = "ALL"
        let cal = try await svc.calendar(q)
        XCTAssertFalse(cal.items.isEmpty, "o seed distribui atividades no mês corrente")
        XCTAssertTrue(cal.items.allSatisfy { $0.type != .record }, "sem processo, os registros ficam de fora")
        var overdue = ActivityListQuery()
        overdue.status = "OVERDUE"
        let late = try await svc.calendar(overdue)
        XCTAssertTrue(late.items.allSatisfy { $0.isOpen && $0.overdue })

        _ = try await svc.recentComments()
        let sheet = try await svc.exportSpreadsheet(q)
        XCTAssertTrue(sheet.fileName.hasSuffix(".xlsx"))
        XCTAssertEqual(sheet.data.prefix(2), Data("PK".utf8))

        let feed = try await svc.icalFeed()
        XCTAssertTrue(feed.webcalUrl.hasPrefix("webcal://"))
        let base = try IT.requireServer()
        func publicFeed(_ url: String) async throws -> (Int, String) {
            let path = try XCTUnwrap(url.range(of: "/api/v1/").map { String(url[$0.lowerBound...]) })
            let req = URLRequest(url: URL(string: base.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + path)!)
            let (data, response) = try await URLSessionTransport().send(req)
            return (response.statusCode, String(decoding: data, as: UTF8.self))
        }
        let (status, body) = try await publicFeed(feed.url)
        XCTAssertEqual(status, 200)
        XCTAssertTrue(body.contains("BEGIN:VCALENDAR"))
        let rotated = try await svc.rotateIcalFeed()
        XCTAssertNotEqual(rotated.url, feed.url)
        let (oldStatus, _) = try await publicFeed(feed.url)
        XCTAssertEqual(oldStatus, 404, "o link anterior deixa de funcionar")
    }
}
