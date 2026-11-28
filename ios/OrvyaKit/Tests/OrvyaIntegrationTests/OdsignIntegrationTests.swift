import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import OrvyaKit

/// ODSign na pilha do CI: o plano Interno inclui a função `odsign`, mas nenhum escritório conectou uma conta ODSign
/// (não há o servidor do ODSign). Os testes conferem o contrato sem conexão, as permissões e o isolamento.
final class OdsignIntegrationTests: XCTestCase {
    private func samplePDF() -> Data {
        Data("%PDF-1.4\n1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj\n2 0 obj << /Type /Pages /Kids [] /Count 0 >> endobj\ntrailer << /Root 1 0 R >>\n%%EOF\n".utf8)
    }

    private func draft(subject: String, send: Bool) -> OdsignEnvelopeDraft {
        OdsignEnvelopeDraft(
            subject: subject, message: "Teste de integração do app iOS", signingOrder: false, send: send, documents: ["upload:0"],
            recipients: [OdsignRecipientInput(name: "Destinatário de teste", email: "destinatario@exemplo.com.br", type: "signer", routingOrder: nil,
                                              channel: "email", phone: nil, authMethod: "signature", requireTaxId: true, whatsappAuth: false, smsAuth: false,
                                              signAs: [], signAsLabel: nil, initials: false, attachmentRequests: [], contactId: nil)],
            fields: [], contactId: nil, matterId: nil, autoArchive: true)
    }

    func testConnectionListCountsAndExportWithoutAccount() async throws {
        let session = try await IT.login(.coordinator)
        XCTAssertTrue(session.me.feature("odsign"))
        let odsign = OdsignService(client: session.client)

        let connection = try await odsign.connection()
        XCTAssertTrue(connection.canManage, "a coordenadora é administradora do escritório")
        let refreshed = try await odsign.connection(refresh: true)
        XCTAssertEqual(refreshed.connected, connection.connected)

        let counts = try await odsign.counts()
        var all = OdsignListQuery()
        all.period = "all"
        let page = try await odsign.envelopes(all)
        XCTAssertEqual(page.total, counts.all, "a lista sem período tem o total da situação Todos")

        var filtered = OdsignListQuery()
        filtered.folder = "deleted"
        filtered.q = "ios-it"
        filtered.status = ["sent", "delivered"]
        filtered.sender = "mine"
        filtered.sort = "subject"
        filtered.dir = "asc"
        _ = try await odsign.envelopes(filtered)

        let csv = try await odsign.exportCSV(all)
        XCTAssertTrue(String(decoding: csv.data, as: UTF8.self).contains("Assunto"), "cabeçalho do CSV")
        XCTAssertTrue(csv.fileName.hasSuffix(".csv"))
    }

    func testCreateAndAccountActionsNeedTheConnection() async throws {
        let session = try await IT.login(.coordinator)
        let odsign = OdsignService(client: session.client)
        let connection = try await odsign.connection()
        guard !connection.hasMirror else {
            // Pilha com conta conectada: a criação de verdade fica para o fluxo da interface.
            let counts = try await odsign.counts()
            XCTAssertGreaterThanOrEqual(counts.all, 0)
            return
        }
        let upload = OdsignUpload(fileName: "contrato-\(IT.uniqueSuffix()).pdf", data: samplePDF(), mimeType: "application/pdf")
        await XCTAssertAPIError(try await odsign.create(draft(subject: "Assine: \(IT.uniqueSuffix())", send: true), uploads: [upload]), status: 409, code: "ODSIGN_NOT_CONNECTED")
        await XCTAssertAPIError(try await odsign.create(draft(subject: "Rascunho \(IT.uniqueSuffix())", send: false), uploads: [upload]), status: 409, code: "ODSIGN_NOT_CONNECTED")
        await XCTAssertAPIError(try await odsign.saveConnection(autoArchive: false), status: 409, code: "ODSIGN_NOT_CONNECTED")
        await XCTAssertAPIError(try await odsign.refreshConnection(), status: 409, code: "ODSIGN_NOT_CONNECTED")
        await XCTAssertAPIError(try await odsign.disconnect(), status: 409, code: "ODSIGN_NOT_CONNECTED")
        await XCTAssertAPIError(try await odsign.sync(), status: 409, code: "ODSIGN_NOT_CONNECTED")
    }

    func testCreateValidatesPayloadBeforeCallingOdsign() async throws {
        let session = try await IT.login(.coordinator)
        let odsign = OdsignService(client: session.client)
        var bad = draft(subject: "", send: true)
        bad.recipients[0].email = nil
        let upload = OdsignUpload(fileName: "contrato.pdf", data: samplePDF(), mimeType: "application/pdf")
        await XCTAssertAPIError(try await odsign.create(bad, uploads: [upload]), status: 422)
    }

    func testOAuthStartIsForAdminsAndAttemptsAreOwned() async throws {
        let session = try await IT.login(.coordinator)
        let odsign = OdsignService(client: session.client)
        do {
            let start = try await odsign.oauthStart(mode: "connect")
            XCTAssertTrue(start.authorizeUrl.contains("code_challenge_method=S256"))
            let attempt = try await odsign.oauthAttempt(id: start.attemptId)
            XCTAssertEqual(attempt.status, "PENDING")
            let canceled = try await odsign.oauthCancel(id: start.attemptId)
            XCTAssertEqual(canceled.status, "CANCELED")
            // A tentativa é de quem começou: outra pessoa do escritório não a enxerga.
            let other = try await IT.login(.autonomous)
            await XCTAssertAPIError(try await OdsignService(client: other.client).oauthAttempt(id: start.attemptId), status: 404)
        } catch let e as APIError {
            XCTAssertEqual(e.code, "ODSIGN_OAUTH_UNAVAILABLE", "sem as credenciais do aplicativo Orvya no ODSign")
            XCTAssertEqual(e.status, 422)
        }
        await XCTAssertAPIError(try await odsign.oauthAttempt(id: "tentativa-inexistente"), status: 404)
    }

    func testCollaboratorCannotManageTheConnection() async throws {
        let collaborator = try await IT.login(.collaborator)
        let odsign = OdsignService(client: collaborator.client)
        let connection = try await odsign.connection()
        XCTAssertFalse(connection.canManage)
        XCTAssertNil(connection.connectedBy, "só administradores veem quem conectou")
        await XCTAssertAPIError(try await odsign.saveConnection(autoArchive: true), status: 403)
        await XCTAssertAPIError(try await odsign.oauthStart(mode: "connect"), status: 403)
        await XCTAssertAPIError(try await odsign.disconnect(), status: 403)
        // A lista e os contadores valem para todos os membros.
        _ = try await odsign.counts()
    }

    func testUnknownAndForeignEnvelopesAreNotFound() async throws {
        let silva = try await IT.login(.coordinator)
        let odsign = OdsignService(client: silva.client)
        let missing = "env-inexistente-\(IT.uniqueSuffix())"
        await XCTAssertAPIError(try await odsign.envelope(id: missing), status: 404, code: "ODSIGN_ENVELOPE_NOT_FOUND")
        await XCTAssertAPIError(try await odsign.resend(id: missing), status: 404)
        await XCTAssertAPIError(try await odsign.void(id: missing, reason: "Teste"), status: 404)
        await XCTAssertAPIError(try await odsign.delete(id: missing), status: 404)
        await XCTAssertAPIError(try await odsign.restore(id: missing), status: 404)
        await XCTAssertAPIError(try await odsign.link(id: missing, contactId: PlatformNullable(nil), matterId: nil, autoArchive: nil), status: 404)

        // Envelopes do Silva (se houver) não abrem para o Oliveira.
        var all = OdsignListQuery()
        all.period = "all"
        let oliveira = try await IT.login(.otherOffice)
        let theirs = OdsignService(client: oliveira.client)
        if let silvaEnvelope = try await odsign.envelopes(all).items.first {
            await XCTAssertAPIError(try await theirs.envelope(id: silvaEnvelope.id), status: 404)
        }
        let theirPage = try await theirs.envelopes(all)
        let ours = try await Set(odsign.envelopes(all).items.map(\.id))
        XCTAssertTrue(theirPage.items.allSatisfy { !ours.contains($0.id) })
    }
}
