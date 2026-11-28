import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import OrvyaKit

/// Respostas reais do módulo Workflows (`WorkflowsService::list/get/preview/previewDraft`).
final class WorkflowsDecodingTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try OrvyaJSON.decoder().decode(T.self, from: Data(json.utf8))
    }

    func testListAndGetDecode() throws {
        let list = try decode([Workflow].self, #"""
        [{"id":"w1","title":"Contestação — rito comum","description":null,"createdAt":"2026-11-01T10:00:00.000Z","stepCount":2,"steps":[
          {"id":"st1","position":1,"type":"TASK","title":"Minutar contestação","sign":1,"days":5,"businessDays":true,"baseDate":"ACTIVITY_DATE","priority":3,"responsibleMode":"ACTIVITY_RESPONSIBLE","responsibleUserId":null},
          {"id":"st2","position":2,"type":"DEADLINE","title":"Protocolar","sign":-1,"days":1,"businessDays":false,"baseDate":"CREATION_DATE","priority":0,"responsibleMode":"SPECIFIC_USER","responsibleUserId":"u2"}
        ]}]
        """#)
        let w = try XCTUnwrap(list.first)
        XCTAssertEqual(w.activityCount, 2)
        XCTAssertEqual(w.steps[0].ruleText, "Somar 5 dias úteis à data da atividade")
        XCTAssertEqual(w.steps[1].ruleText, "Subtrair 1 dia corrido da data da criação")
        XCTAssertEqual(w.steps[1].responsibleModeValue, .specificUser)
        XCTAssertEqual(w.steps[1].activityType, .deadline)

        let one = try decode(Workflow.self, #"{"id":"w1","tenantId":"t1","title":"X","description":"Quando usar","createdAt":"2026-11-01T10:00:00.000Z","steps":[]}"#)
        XCTAssertNil(one.stepCount)
        XCTAssertEqual(one.activityCount, 0)
        XCTAssertEqual(WorkflowStep(days: 0).ruleText, "Na data da atividade")
        XCTAssertEqual(WorkflowPriority.label(2), "Média")
    }

    func testPreviewsDecode() throws {
        let draft = try decode(WorkflowDraftPreview.self, #"{"baseDate":"2026-12-01","dates":["2026-12-08","2026-11-30"]}"#)
        XCTAssertEqual(draft.localDates.map { $0?.iso }, ["2026-12-08", "2026-11-30"])
        let saved = try decode(WorkflowPreview.self, #"""
        {"baseDate":null,"steps":[{"id":"st1","position":1,"type":"TASK","title":"Minutar","sign":1,"days":5,"businessDays":true,"baseDate":"ACTIVITY_DATE","priority":0,"responsibleMode":"CREATOR","responsibleUserId":null,"date":"2026-12-05"}]}
        """#)
        XCTAssertEqual(saved.steps.first?.date?.iso, "2026-12-05")
        XCTAssertEqual(saved.steps.first?.step.responsibleModeValue, .creator)
    }

    func testInputEncodingAndValidation() throws {
        var specific = WorkflowStep(title: "Protocolar", sign: -1, days: 2, businessDays: false, baseDate: .creationDate, priority: 1, responsibleMode: .specificUser, responsibleUserId: "u2")
        let other = WorkflowStep(id: "st9", title: "Revisar", responsibleUserId: "ignorado")
        let input = WorkflowInput(title: "Recurso", description: "  ", steps: [specific, other])
        let json = try JSONSerialization.jsonObject(with: OrvyaJSON.encoder().encode(input)) as? [String: Any]
        XCTAssertTrue(json?["description"] is NSNull)
        let steps = json?["steps"] as? [[String: Any]]
        XCTAssertEqual(steps?[0]["sign"] as? Int, -1)
        XCTAssertEqual(steps?[0]["responsibleUserId"] as? String, "u2")
        XCTAssertNil(steps?[0]["id"])
        XCTAssertNil(steps?[0]["position"])
        XCTAssertEqual(steps?[1]["id"] as? String, "st9")
        XCTAssertTrue(steps?[1]["responsibleUserId"] is NSNull, "só a pessoa específica leva o responsável")
        XCTAssertTrue(input.validationErrors.isEmpty)

        specific.responsibleUserId = nil
        specific.title = " "
        let bad = WorkflowInput(title: "", description: String(repeating: "x", count: 257), steps: [specific])
        XCTAssertEqual(bad.validationErrors["title"], "Obrigatório")
        XCTAssertEqual(bad.validationErrors["description"], "Máximo de 256 caracteres")
        XCTAssertEqual(bad.validationErrors["steps.0.title"], "Obrigatório")
        XCTAssertEqual(bad.validationErrors["steps.0.responsibleUserId"], "Obrigatório")
    }

    func testPreviewDraftBody() async throws {
        let t = MockTransport()
        t.on("GET", "/auth/csrf") { _ in .init(status: 200, body: #"{"csrfToken":"c1"}"#, headers: ["Set-Cookie": "orvya_csrf=c1; path=/"]) }
        t.on("POST", "/workflows/preview") { req in
            XCTAssertEqual(req.httpBody.map { String(decoding: $0, as: UTF8.self) },
                           #"{"baseDate":"2026-12-01","steps":[{"baseDate":"ACTIVITY_DATE","businessDays":true,"days":5,"sign":1}]}"#)
            return .init(status: 200, body: #"{"baseDate":"2026-12-01","dates":["2026-12-08"]}"#)
        }
        let svc = WorkflowsService(client: makeClient(t, store: InMemoryCredentialStore(.init(sessionToken: "s1", csrfToken: nil))))
        let r = try await svc.previewDraft(baseDate: LocalDate(iso: "2026-12-01"), steps: [WorkflowStep(title: "a", days: 5)])
        XCTAssertEqual(r.dates, ["2026-12-08"])
    }
}
