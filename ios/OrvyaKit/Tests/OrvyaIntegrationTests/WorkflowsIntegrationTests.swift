import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import OrvyaKit

/// Workflows contra o backend real (plano Interno do escritório Silva inclui `workflows`). Cria e apaga os próprios modelos.
final class WorkflowsIntegrationTests: XCTestCase {
    func testCreateReadUpdatePreviewAndDelete() async throws {
        let s = try await IT.login(.coordinator)
        let svc = WorkflowsService(client: s.client)
        let title = "Workflow \(IT.uniqueSuffix())"
        let steps = [
            WorkflowStep(type: .task, title: "Minutar peça", sign: 1, days: 10, businessDays: false, baseDate: .activityDate, priority: 3),
            WorkflowStep(type: .task, title: "Revisar com o cliente", sign: -1, days: 2, businessDays: true, baseDate: .activityDate,
                         responsibleMode: .specificUser, responsibleUserId: s.me.user.id),
        ]
        let created = try await svc.create(WorkflowInput(title: title, description: "Criado pelo teste do app iOS", steps: steps))
        XCTAssertEqual(created.title, title)
        XCTAssertEqual(created.steps.map(\.title), ["Minutar peça", "Revisar com o cliente"])
        XCTAssertEqual(created.steps.map(\.position), [1, 2])
        XCTAssertEqual(created.steps[1].responsibleUserId, s.me.user.id)
        XCTAssertEqual(created.steps[0].responsibleModeValue, .activityResponsible)

        let list = try await svc.list()
        let row = try XCTUnwrap(list.first { $0.id == created.id })
        XCTAssertEqual(row.stepCount, 2)

        // Datas: 10 dias corridos a partir de 01/12/2026 → 11/12/2026.
        let saved = try await svc.preview(id: created.id, baseDate: LocalDate(iso: "2026-12-01"))
        XCTAssertEqual(saved.steps.first?.date?.iso, "2026-12-11")
        XCTAssertEqual(saved.steps.count, 2)
        let draft = try await svc.previewDraft(baseDate: LocalDate(iso: "2026-12-01"), steps: steps)
        XCTAssertEqual(draft.dates.first, "2026-12-11")
        XCTAssertEqual(draft.dates.count, 2)
        let empty = try await svc.previewDraft(baseDate: nil, steps: [])
        XCTAssertTrue(empty.dates.isEmpty)

        // Salvar: nova ordem, sem a pessoa específica, e uma etapa nova.
        var reordered = Array(created.steps.reversed())
        reordered[0].responsibleMode = WorkflowResponsibleMode.creator.rawValue
        reordered.append(WorkflowStep(type: .task, title: "Protocolar", days: 0))
        let updated = try await svc.update(id: created.id, WorkflowInput(title: title + " (v2)", description: nil, steps: reordered))
        XCTAssertEqual(updated.title, title + " (v2)")
        XCTAssertNil(updated.description)
        XCTAssertEqual(updated.steps.map(\.title), ["Revisar com o cliente", "Minutar peça", "Protocolar"])
        XCTAssertNil(updated.steps[0].responsibleUserId, "fora de \"pessoa específica\" o responsável sai")
        let fetched = try await svc.get(id: created.id)
        XCTAssertEqual(fetched.steps.count, 3)

        try await svc.delete(id: created.id)
        await XCTAssertAPIError(try await svc.get(id: created.id), status: 404)
        await XCTAssertAPIError(try await svc.delete(id: created.id), status: 404)
    }

    func testValidationErrorsByStep() async throws {
        let s = try await IT.login(.coordinator)
        let svc = WorkflowsService(client: s.client)
        let invalid = WorkflowInput(title: "Válido", description: nil, steps: [WorkflowStep(title: "Sem pessoa", responsibleMode: .specificUser, responsibleUserId: nil)])
        do {
            _ = try await svc.create(invalid)
            XCTFail("Era esperada a validação")
        } catch let e as APIError {
            XCTAssertEqual(e.status, 422)
            XCTAssertNotNil(e.fieldMessages["steps.0.responsibleUserId"], "\(e.fieldMessages)")
        }
        await XCTAssertAPIError(try await svc.create(WorkflowInput(title: "", description: nil, steps: [])), status: 422)
        await XCTAssertAPIError(try await svc.create(WorkflowInput(title: "Pessoa de fora", description: nil, steps: [
            WorkflowStep(title: "X", responsibleMode: .specificUser, responsibleUserId: "usuario-inexistente"),
        ])), status: 422)
    }

    func testNonAdminReadsButCannotWrite() async throws {
        let admin = try await IT.login(.coordinator)
        let created = try await WorkflowsService(client: admin.client).create(WorkflowInput(title: "Leitura \(IT.uniqueSuffix())", description: nil, steps: [
            WorkflowStep(title: "Etapa", days: 1),
        ]))

        for account in [IT.Account.autonomous, .collaborator] {
            let s = try await IT.login(account)
            XCTAssertEqual(s.me.membership?.isAdmin, false)
            let svc = WorkflowsService(client: s.client)
            let list = try await svc.list()
            XCTAssertTrue(list.contains { $0.id == created.id }, "\(account) lê os workflows")
            let one = try await svc.get(id: created.id)
            XCTAssertEqual(one.steps.count, 1)
            let preview = try await svc.previewDraft(baseDate: LocalDate(iso: "2026-12-01"), steps: one.steps)
            XCTAssertEqual(preview.dates.count, 1)
            await XCTAssertAPIError(try await svc.create(WorkflowInput(title: "Não pode", description: nil, steps: [])), status: 403)
            await XCTAssertAPIError(try await svc.update(id: created.id, WorkflowInput(title: "Não pode", description: nil, steps: [])), status: 403)
            await XCTAssertAPIError(try await svc.delete(id: created.id), status: 403)
        }
        try await WorkflowsService(client: admin.client).delete(id: created.id)
    }

    func testOtherOfficeCannotReachSilvaWorkflow() async throws {
        let silva = try await IT.login(.coordinator)
        let svc = WorkflowsService(client: silva.client)
        let created = try await svc.create(WorkflowInput(title: "Isolamento \(IT.uniqueSuffix())", description: nil, steps: [WorkflowStep(title: "Etapa")]))
        let other = try await IT.login(.otherOffice)
        let theirs = WorkflowsService(client: other.client)
        await XCTAssertAPIError(try await theirs.get(id: created.id), status: 404)
        await XCTAssertAPIError(try await theirs.preview(id: created.id, baseDate: nil), status: 404)
        await XCTAssertAPIError(try await theirs.update(id: created.id, WorkflowInput(title: "Invasão", description: nil, steps: [])), status: 404)
        await XCTAssertAPIError(try await theirs.delete(id: created.id), status: 404)
        let list = try await theirs.list()
        XCTAssertFalse(list.contains { $0.id == created.id })
        try await svc.delete(id: created.id)
    }
}
