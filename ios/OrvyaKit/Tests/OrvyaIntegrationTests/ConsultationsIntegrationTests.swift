import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import OrvyaKit

/// Atendimentos contra o backend real (seed: 10 atendimentos do Silva com 1 a 3 registros cada).
final class ConsultationsIntegrationTests: XCTestCase {
    /// Um cliente do seed para vincular (a criação marca os contatos como clientes; usamos quem já é).
    private func someClientId(_ client: APIClient) async throws -> String {
        var f = ContactFilters()
        f.isClient = .client
        let page = try await ContactsService(client: client).list(f, limit: 1)
        return try XCTUnwrap(page.items.first?.id)
    }

    func testFullFlowNotesCloseReopenConvertReportDelete() async throws {
        let s = try await IT.login(.coordinator)
        let svc = ConsultationsService(client: s.client)
        let clientId = try await someClientId(s.client)
        let subject = "Atendimento \(IT.uniqueSuffix())"

        await XCTAssertAPIError(try await svc.create(ConsultationInput(clientIds: [], subject: subject, noteHtml: "<p>x</p>")), status: 422)
        let created = try await svc.create(ConsultationInput(clientIds: [clientId], subject: subject, noteHtml: ConsultationHTML.html(fromPlainText: "Primeiro registro\nCom duas linhas")))
        XCTAssertEqual(created.subject, subject)
        XCTAssertTrue(created.isActive)
        XCTAssertEqual(created.notes.count, 1)
        XCTAssertTrue(created.notes[0].plainText.hasPrefix("Primeiro registro"), created.notes[0].plainText)
        XCTAssertTrue(created.notes[0].plainText.hasSuffix("Com duas linhas"), created.notes[0].plainText)
        XCTAssertEqual(created.responsibleId, s.me.user.id, "sem responsável, fica quem criou")
        XCTAssertTrue(created.permissions.canEdit && created.permissions.canDelete)
        XCTAssertEqual(created.clients.map(\.id), [clientId])

        var search = ConsultationFilters()
        search.q = subject
        let found = try await svc.list(search)
        XCTAssertEqual(found.items.map(\.id), [created.id])
        XCTAssertGreaterThanOrEqual(found.grandTotal ?? 0, 1)
        var byClient = ConsultationFilters()
        byClient.clientId = clientId
        byClient.status = .all
        let mineByClient = try await svc.all(byClient)
        XCTAssertTrue(mineByClient.contains { $0.id == created.id })

        let occurred = Date().addingTimeInterval(-3600)
        let withNote = try await svc.addNote(created.id, html: "<p>Segundo <strong>registro</strong></p>", occurredAt: occurred)
        XCTAssertEqual(withNote.notes.count, 2)
        let second = try XCTUnwrap(withNote.notes.first { $0.plainText == "Segundo registro" })
        XCTAssertEqual(second.occurredAt?.timeIntervalSince1970 ?? 0, occurred.timeIntervalSince1970, accuracy: 1)
        let edited = try await svc.updateNote(created.id, noteId: second.id, html: "<p>Segundo registro revisado</p>")
        XCTAssertTrue(edited.notes.contains { $0.plainText == "Segundo registro revisado" })
        await XCTAssertAPIError(try await svc.addNote(created.id, html: "<p> </p>"), status: 422)

        let afterDelete = try await svc.deleteNote(created.id, noteId: second.id)
        XCTAssertEqual(afterDelete.notes.count, 1)
        await XCTAssertAPIError(try await svc.deleteNote(created.id, noteId: afterDelete.notes[0].id), status: 422, code: "CONSULTATION_NEEDS_NOTE")

        let renamed = try await svc.update(created.id, ConsultationInput(clientIds: [clientId], subject: subject + " (editado)"))
        XCTAssertEqual(renamed.subject, subject + " (editado)")

        let closed = try await svc.close(created.id)
        XCTAssertEqual(closed.status, "CLOSED")
        XCTAssertNotNil(closed.closedAt)
        var closedFilter = ConsultationFilters()
        closedFilter.q = subject
        let activeOnly = try await svc.list(closedFilter)
        XCTAssertTrue(activeOnly.items.isEmpty, "a lista padrão mostra só os ativos")
        closedFilter.status = .closed
        let closedList = try await svc.list(closedFilter)
        XCTAssertEqual(closedList.items.map(\.id), [created.id])
        let reopened = try await svc.reopen(created.id)
        XCTAssertTrue(reopened.isActive)

        let conversion = try await svc.convert(created.id, type: "LAWSUIT")
        XCTAssertEqual(conversion.fromConsultationId, created.id)
        XCTAssertEqual(conversion.title, subject + " (editado)")
        XCTAssertEqual(conversion.clients.map(\.id), [clientId])
        XCTAssertTrue(conversion.notes?.contains("Primeiro registro") == true, conversion.notes ?? "")

        let report = try await svc.report(created.id)
        XCTAssertTrue(report.isPDF)
        XCTAssertTrue(report.fileName.hasPrefix("atendimento-"), report.fileName)

        try await svc.delete(created.id)
        await XCTAssertAPIError(try await svc.get(created.id), status: 404)
    }

    func testCollaboratorCannotEditOthersConsultationButCanAddNotes() async throws {
        let collaborator = try await IT.login(.collaborator)
        let svc = ConsultationsService(client: collaborator.client)
        var all = ConsultationFilters()
        all.status = .all
        let page = try await svc.list(all, limit: 50)
        let others = try XCTUnwrap(page.items.first { !$0.permissions.canEdit }, "o seed tem atendimentos de outros responsáveis")
        XCTAssertFalse(others.permissions.canDelete)
        let detail = try await svc.get(others.id)
        await XCTAssertAPIError(try await svc.update(others.id, ConsultationInput(clientIds: detail.clientIds, subject: detail.subject)), status: 403)
        await XCTAssertAPIError(try await svc.close(others.id), status: 403)
        await XCTAssertAPIError(try await svc.delete(others.id), status: 403)
        if let foreignNote = detail.notes.first(where: { !$0.permissions.canEdit }) {
            await XCTAssertAPIError(try await svc.updateNote(others.id, noteId: foreignNote.id, html: "<p>x</p>"), status: 403)
        }
        // Quem vê o atendimento registra; o próprio registro pode ser removido depois.
        let withNote = try await svc.addNote(others.id, html: "<p>Registro do colaborador \(IT.uniqueSuffix())</p>")
        let mine = try XCTUnwrap(withNote.notes.first { $0.authorId == collaborator.me.user.id && $0.permissions.canDelete })
        _ = try await svc.deleteNote(others.id, noteId: mine.id)
    }

    func testOtherOfficeCannotReachSilvaConsultation() async throws {
        let silva = try await IT.login(.coordinator)
        var all = ConsultationFilters()
        all.status = .all
        let silvaPage = try await ConsultationsService(client: silva.client).list(all, limit: 1)
        let id = try XCTUnwrap(silvaPage.items.first?.id)
        let svc = ConsultationsService(client: try await IT.login(.otherOffice).client)
        await XCTAssertAPIError(try await svc.get(id), status: 404)
        await XCTAssertAPIError(try await svc.addNote(id, html: "<p>x</p>"), status: 404)
        await XCTAssertAPIError(try await svc.close(id), status: 404)
        await XCTAssertAPIError(try await svc.report(id), status: 404)
        await XCTAssertAPIError(try await svc.delete(id), status: 404)
    }
}
