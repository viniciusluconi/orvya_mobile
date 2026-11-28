import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import OrvyaKit

/// Respostas reais de `ActivitiesService::out`/`detail` (Eloquent `toArray` + campos calculados).
enum ActivityFixtures {
    static let listItem = #"""
    {"id":"cmact0001","tenantId":"t1","type":"HEARING","title":"Audiência de conciliação","titleItemId":"ti1",
     "description":"Levar documentos.","status":"OPEN","priority":2,"startAt":"2026-12-10T17:00:00.000Z","endAt":"2026-12-10T18:30:00.000Z",
     "allDay":false,"dueDate":"2026-12-10","location":null,"modality":"VIRTUAL","courthouse":"Fórum Central","courtRoom":"Sala 4",
     "meetingUrl":"https://meet.example.com/abc","alertAmount":1,"alertUnit":"DAYS","alertAt":"2026-12-09T17:00:00.000Z","alertSentAt":null,
     "externalEmails":[],"responsibleId":null,"responsibleTeamId":"team1","createdById":"u1","taskListId":null,"matterId":"m1",
     "consultationId":null,"parentActivityId":null,"recurrenceRule":null,"recurrenceUntil":null,"recurrenceParentId":null,
     "sourcePublicationId":null,"sourceMovementId":null,"completedAt":null,"completedById":null,"completionResult":null,"version":3,
     "createdAt":"2026-11-20T12:00:00.000Z","updatedAt":"2026-11-21T12:00:00.000Z","deletedAt":null,"commentCount":2,"checklistCount":1,
     "responsibleTeam":{"id":"team1","name":"Trabalhista"},"matter":{"id":"m1","title":"Ana x Banco","type":"LAWSUIT","cnjNumber":"00012345620268260100"},
     "consultation":null,"participantIds":["u2","u3"],"overdue":false}
    """#

    static let detail = #"""
    {"id":"cmact0002","tenantId":"t1","type":"TASK","title":"Revisar minuta do contrato","titleItemId":"ti9","description":null,
     "status":"DONE","priority":0,"startAt":null,"endAt":null,"allDay":false,"dueDate":"2026-11-27","location":null,"modality":null,
     "courthouse":null,"courtRoom":null,"meetingUrl":null,"alertAmount":null,"alertUnit":null,"alertAt":null,"alertSentAt":null,
     "externalEmails":[],"responsibleId":"u1","responsibleTeamId":null,"createdById":"u2","taskListId":"tl1","matterId":"m1",
     "consultationId":null,"parentActivityId":null,"recurrenceRule":null,"recurrenceUntil":null,"recurrenceParentId":null,
     "sourcePublicationId":null,"sourceMovementId":null,"completedAt":"2026-11-27T20:00:00.000Z","completedById":"u1",
     "completionResult":"Minuta enviada ao cliente.","version":5,"createdAt":"2026-11-01T09:00:00.000Z","updatedAt":"2026-11-27T20:00:00.000Z",
     "deletedAt":null,"commentCount":0,"checklistCount":1,"responsibleTeam":null,
     "matter":{"id":"m1","title":"Ana x Banco","type":"LAWSUIT","cnjNumber":null,"parties":[{"contactName":"Ana Souza","roleName":"Autor"},{"contactName":"Banco S.A.","roleName":"Réu"}]},
     "consultation":null,"participantIds":[],"overdue":false,
     "breadcrumbs":[{"id":"m1","title":"Ana x Banco","type":"LAWSUIT"}],
     "attachments":[{"id":"att1","fileName":"minuta.pdf","mimeType":"application/pdf","sizeBytes":20480,"createdAt":"2026-11-27T19:00:00.000Z"}],
     "permissions":{"canEdit":true,"canDelete":false,"canComplete":true},
     "checklists":[{"id":"ck1","tenantId":"t1","activityId":"cmact0002","title":"Documentos","items":[{"id":"i1","text":"RG","done":true},{"id":"i2","text":"CPF","done":false}],"createdAt":"2026-11-02T10:00:00.000Z"}],
     "children":[{"id":"cmact0003","tenantId":"t1","type":"DEADLINE","title":"Réplica","titleItemId":null,"description":null,"status":"OPEN","priority":3,
       "startAt":null,"endAt":null,"allDay":false,"dueDate":"2026-11-20","location":null,"modality":null,"courthouse":null,"courtRoom":null,
       "meetingUrl":null,"alertAmount":2,"alertUnit":"DAYS","alertAt":"2026-11-18T11:00:00.000Z","alertSentAt":"2026-11-18T11:00:00.000Z",
       "externalEmails":[],"responsibleId":"u1","responsibleTeamId":null,"createdById":"u1","taskListId":null,"matterId":"m1",
       "consultationId":null,"parentActivityId":"cmact0002","recurrenceRule":null,"recurrenceUntil":null,"recurrenceParentId":null,
       "sourcePublicationId":null,"sourceMovementId":null,"completedAt":null,"completedById":null,"completionResult":null,"version":1,
       "createdAt":"2026-11-02T10:00:00.000Z","updatedAt":"2026-11-02T10:00:00.000Z","deletedAt":null,"commentCount":0,"checklistCount":0,
       "responsibleTeam":null,"matter":{"id":"m1","title":"Ana x Banco","type":"LAWSUIT","cnjNumber":null},"consultation":null,
       "participantIds":[],"overdue":true,"permissions":{"canEdit":true,"canDelete":true,"canComplete":true}}],
     "seriesId":null}
    """#
}

final class ActivitiesDecodingTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try OrvyaJSON.decoder().decode(T.self, from: Data(json.utf8))
    }

    func testListItemDecodes() throws {
        let a = try decode(Activity.self, ActivityFixtures.listItem)
        XCTAssertEqual(a.type, .hearing)
        XCTAssertEqual(a.dueDate?.iso, "2026-12-10")
        XCTAssertEqual(a.responsibleTeam?.name, "Trabalhista")
        XCTAssertEqual(a.participantIds, ["u2", "u3"])
        XCTAssertEqual(a.matter?.cnjNumber, "00012345620268260100")
        XCTAssertEqual(a.version, 3)
        XCTAssertTrue(a.hasScheduledTime)
        XCTAssertTrue(a.isOpen)
        XCTAssertFalse(a.isRecurring)
        XCTAssertNil(a.permissions)
        XCTAssertEqual(a.scheduleDay(timeZone: .saoPaulo)?.iso, "2026-12-10")
        XCTAssertEqual(a.ref.responsibleTeamId, "team1")
    }

    func testDetailDecodesExtrasAndChildren() throws {
        let d = try decode(ActivityDetail.self, ActivityFixtures.detail)
        XCTAssertEqual(d.id, "cmact0002")
        XCTAssertEqual(d.activity.completionResult, "Minuta enviada ao cliente.")
        XCTAssertTrue(d.activity.isDone)
        XCTAssertEqual(d.matterDetail?.parties?.count, 2)
        XCTAssertEqual(d.breadcrumbs.first?.type, "LAWSUIT")
        XCTAssertEqual(d.attachments.first?.sizeBytes, 20480)
        XCTAssertEqual(d.permissions, ActivityPermissions(canEdit: true, canDelete: false, canComplete: true))
        XCTAssertEqual(d.checklists.first?.doneCount, 1)
        XCTAssertEqual(d.children.first?.permissions?.canDelete, true)
        XCTAssertEqual(d.children.first?.isLate, true)
        XCTAssertNil(d.seriesId)
    }

    func testCalendarPageAndTrash() throws {
        let cal = try decode(ActivityCalendarPage.self, #"{"items":[\#(ActivityFixtures.listItem)],"nextCursor":null,"total":3200,"truncated":true}"#)
        XCTAssertEqual(cal.items.count, 1)
        XCTAssertEqual(cal.truncated, true)
        let trash = try decode(Page<Activity>.self, #"{"items":[\#(ActivityFixtures.listItem.replacingOccurrences(of: #""overdue":false}"#, with: #""overdue":false,"purgeAt":"2026-12-28T10:00:00.000Z"}"#))],"nextCursor":null}"#)
        XCTAssertNotNil(trash.items.first?.purgeAt)
    }

    func testCommentsRecentListsTitlesAndIcal() throws {
        let comments = try decode([ActivityComment].self, #"[{"id":"c1","tenantId":"t1","activityId":"a1","matterId":null,"authorId":null,"kind":"AUTOMATIC","text":"Sistema criou a tarefa.","mentions":[],"createdAt":"2026-11-28T10:00:00.000Z","authorName":"Sistema"}]"#)
        XCTAssertEqual(comments.first?.authorName, "Sistema")
        let recent = try decode([ActivityRecentComment].self, #"[{"id":"c2","tenantId":"t1","activityId":"a1","matterId":null,"authorId":"u2","kind":"MANUAL","text":"@Carla pode revisar?","mentions":["u1"],"createdAt":"2026-11-28T10:00:00.000Z","activity":{"id":"a1","title":"Réplica","type":"DEADLINE"},"authorName":"Rafael Costa","mentioned":true}]"#)
        XCTAssertEqual(recent.first?.activity.type, .deadline)
        XCTAssertTrue(recent.first?.mentioned == true)
        let lists = try decode([ActivityTaskList].self, #"[{"id":"tl1","tenantId":"t1","ownerId":"u1","name":"Lista de tarefas","isDefault":true,"sortOrder":0,"openCount":4}]"#)
        XCTAssertEqual(lists.first?.openCount, 4)
        let items = try decode([ActivityTitleCatalogItem].self, #"[{"id":"ti1","tenantId":"t1","type":"TASK","name":"Revisar minuta","defaultDescription":null,"createdAt":"2026-10-01T00:00:00.000Z","updatedAt":"2026-10-01T00:00:00.000Z"}]"#)
        XCTAssertEqual(items.first?.name, "Revisar minuta")
        let holidays = try decode([ActivityHoliday].self, #"[{"id":"nat-2026-12-25","date":"2026-12-25","name":"Natal","scope":"NACIONAL","uf":null,"city":null,"isNational":true}]"#)
        XCTAssertEqual(holidays.first?.date.iso, "2026-12-25")
        let feed = try decode(ActivityIcalFeed.self, #"{"url":"https://app.orvya.net/api/v1/ical/abc.ics","webcalUrl":"webcal://app.orvya.net/api/v1/ical/abc.ics"}"#)
        XCTAssertTrue(feed.webcalUrl.hasPrefix("webcal://"))
    }

    func testInputEncodesExplicitNullsAndInstants() throws {
        var input = ActivityInput(type: .event, title: "Reunião")
        input.startAt = Date(timeIntervalSince1970: 1_795_885_200)
        input.responsibleId = "u1"
        let data = try OrvyaJSON.encoder().encode(input)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json["type"] as? String, "EVENT")
        XCTAssertEqual(json["startAt"] as? String, "2026-11-28T17:00:00.000Z")
        XCTAssertTrue(json["dueDate"] is NSNull, "a edição limpa campos com null explícito")
        XCTAssertTrue(json["endAt"] is NSNull)
        XCTAssertNil(json["sourceMovementId"], "origem ausente não vai no corpo")
        XCTAssertEqual(json["participantIds"] as? [String], [])
    }

    func testQuickPatchOmitsMissingAndSendsNull() throws {
        let clear = try OrvyaJSON.encoder().encode(ActivityQuickPatch(dueDate: .null))
        XCTAssertEqual(String(decoding: clear, as: UTF8.self), #"{"dueDate":null}"#)
        let move = try OrvyaJSON.encoder().encode(ActivityQuickPatch(priority: 3))
        XCTAssertEqual(String(decoding: move, as: UTF8.self), #"{"priority":3}"#)
    }

    func testListQueryItems() {
        var q = ActivityListQuery()
        q.types = [.task, .deadline]
        q.status = "OPEN"
        q.from = LocalDate(iso: "2026-11-01")
        q.people = ["u1", "u2"]
        q.q = "  réplica "
        let items = q.queryItems
        XCTAssertEqual(items.first { $0.name == "types" }?.value, "TASK,DEADLINE")
        XCTAssertEqual(items.first { $0.name == "people" }?.value, "u1,u2")
        XCTAssertEqual(items.first { $0.name == "q" }?.value, "réplica")
        XCTAssertNil(items.first { $0.name == "roles" })
    }

    func testUpdateSendsIfMatchAndScope() async throws {
        let t = MockTransport()
        t.on("PUT", "/activities/cmact0002") { req in
            XCTAssertEqual(req.value(forHTTPHeaderField: "If-Match"), "5")
            XCTAssertEqual(req.url?.query, "scope=following")
            let json = (try? JSONSerialization.jsonObject(with: req.httpBody ?? Data())) as? [String: Any]
            XCTAssertNil(json?["type"], "o tipo não muda na edição")
            return .init(status: 200, body: ActivityFixtures.detail)
        }
        let client = makeClient(t, store: InMemoryCredentialStore(.init(sessionToken: "s", csrfToken: "c")))
        let d = try await ActivitiesService(client: client).update(id: "cmact0002", ActivityInput(type: .task, title: "x"), version: 5, following: true)
        XCTAssertEqual(d.activity.version, 5)
    }

    func testVersionConflictIsReported() async throws {
        let t = MockTransport()
        t.on("PUT", "/activities/a1") { _ in .init(status: 409, body: #"{"error":{"code":"VERSION_CONFLICT","message":"Esta atividade foi alterada por outra pessoa. Recarregue para ver a versão mais recente.","details":{"version":7}}}"#) }
        let client = makeClient(t, store: InMemoryCredentialStore(.init(sessionToken: "s", csrfToken: "c")))
        do {
            _ = try await ActivitiesService(client: client).updateDescription(id: "a1", description: "x", version: 6)
            XCTFail("deveria falhar")
        } catch let e as APIError {
            XCTAssertEqual(e.status, 409)
            XCTAssertEqual(e.code, "VERSION_CONFLICT")
        }
    }

    func testCompleteWithFilesIsMultipartWithIdempotencyKey() async throws {
        let t = MockTransport()
        t.on("POST", "/activities/a1/complete") { req in
            XCTAssertEqual(req.value(forHTTPHeaderField: "Idempotency-Key"), "8b0f6c1e-2f4a-4d7b-9a7e-1c2d3e4f5a6b")
            XCTAssertTrue(req.value(forHTTPHeaderField: "Content-Type")?.hasPrefix("multipart/form-data") == true)
            let body = String(decoding: req.httpBody ?? Data(), as: UTF8.self)
            XCTAssertTrue(body.contains(#"name="result""#))
            XCTAssertTrue(body.contains(#"name="files"; filename="ata.pdf""#))
            return .init(status: 200, body: ActivityFixtures.detail)
        }
        t.on("POST", "/activities/a2/complete") { req in
            XCTAssertEqual(String(decoding: req.httpBody ?? Data(), as: UTF8.self), "{}")
            return .init(status: 200, body: ActivityFixtures.detail)
        }
        let client = makeClient(t, store: InMemoryCredentialStore(.init(sessionToken: "s", csrfToken: "c")))
        let svc = ActivitiesService(client: client)
        _ = try await svc.complete(id: "a1", result: "Feito", files: [ActivityUploadFile(name: "ata.pdf", data: Data("%PDF-1.4".utf8), mimeType: "application/pdf")],
                                   idempotencyKey: "8b0f6c1e-2f4a-4d7b-9a7e-1c2d3e4f5a6b")
        _ = try await svc.complete(id: "a2", result: "  ")
    }

    func testDeleteUsesScope() async throws {
        let t = MockTransport()
        t.on("DELETE", "/activities/a1") { req in
            XCTAssertEqual(req.url?.query, "scope=this")
            return .init(status: 200, body: #"{"deleted":1}"#)
        }
        let client = makeClient(t, store: InMemoryCredentialStore(.init(sessionToken: "s", csrfToken: "c")))
        let r = try await ActivitiesService(client: client).delete(id: "a1")
        XCTAssertEqual(r.deleted, 1)
    }
}
