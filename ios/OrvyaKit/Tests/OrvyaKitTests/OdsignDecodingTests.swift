import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import OrvyaKit

/// Respostas do módulo ODSign como `OdsignConnectionService::status` e `OdsignEnvelopesService::view` montam,
/// com o plano repassado do `account-starter.json` dos testes do backend.
final class OdsignDecodingTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try OrvyaJSON.decoder().decode(T.self, from: Data(json.utf8))
    }

    func testConnectionWithPlanAndEmptyPhpArrays() throws {
        let json = #"""
        {"connected":true,"status":"ACTIVE","statusLabel":"Conectada","canManage":true,"oauthAvailable":true,"appUrl":"https://app.odsign.com.br",
         "autoArchive":true,"lastSyncAt":"2026-11-28T12:00:00.000Z","lastWebhookAt":null,"account":{"id":"2","name":"Frutuoso e Luconi Advogados"},
         "plan":{"fetchedAt":"2026-11-28T12:00:00+00:00","plan":{"id":9,"name":"Starter","cycle":"monthly","free":true,"status":"free","status_label":"Gratuito","until":"2026-12-15"},
                 "usage":{"envelopes":{"used":2,"limit":5,"remaining":3},"whatsapp":{"used":0,"limit":null,"remaining":null},"sms":{"used":0,"limit":0,"remaining":0}},
                 "capabilities":{"channels":[{"key":"email","label":"E-mail","available":true,"reason":null},{"key":"sms","label":"SMS","available":false,"reason":"Fora do plano"}],
                                 "auth_methods":[{"key":"selfie","label":"Selfie com documento","available":false,"reason":"Plano Starter"}],"file_types":["PDF","JPG"],"max_files":5,"max_file_mb":10},
                 "features":[],"links":{"plan":"https://app.odsign.com.br/plano"}},
         "reason":null,"connectedAs":{"name":"Vinicius Luconi","email":"v@frutuoso.test","role":"admin","roleLabel":"Administrador"},
         "connectedBy":{"id":"u1","name":"Carla Mendes"},"connectedAt":"2026-11-16T10:00:00.000Z","lastWebhookEvent":null,"lastCheckedAt":null,
         "lastError":null,"scopes":[],"updatedAt":"2026-11-28T12:00:00.000Z"}
        """#
        let c = try decode(OdsignConnection.self, json)
        XCTAssertTrue(c.connected)
        XCTAssertTrue(c.hasMirror)
        XCTAssertEqual(c.account?.name, "Frutuoso e Luconi Advogados")
        XCTAssertEqual(c.plan?.name, "Starter")
        XCTAssertEqual(c.plan?.usage("envelopes")?.text, "2 de 5 no mês")
        XCTAssertEqual(c.plan?.usage("whatsapp")?.text, "0 no mês · ilimitado")
        XCTAssertEqual(c.plan?.usage("sms")?.text, "Não incluído no plano")
        XCTAssertEqual(c.plan?.unavailable, ["Envio por SMS", "Selfie com documento"])
        XCTAssertEqual(c.plan?.fileTypes, ["pdf", "jpg"])
        XCTAssertEqual(c.plan?.availability("channels", "sms")?.available, false)
        XCTAssertEqual(c.plan?.until?.iso, "2026-12-15")
        XCTAssertEqual(c.connectedAs?.roleLabel, "Administrador")

        let none = try decode(OdsignConnection.self, #"{"connected":false,"status":null,"statusLabel":null,"canManage":false,"oauthAvailable":false,"appUrl":"https://app.odsign.com.br","autoArchive":true,"lastSyncAt":null,"lastWebhookAt":null,"account":null,"plan":null,"reason":null}"#)
        XCTAssertFalse(none.hasMirror)
        XCTAssertNil(none.plan)
    }

    func testEnvelopePageAndCounts() throws {
        let json = #"{"items":[{"id":"e1","odsignId":"9f1c2a7e-0000-4000-8000-000000000001","subject":"Contrato de honorários","status":"sent","statusLabel":"Em curso","progress":50,"waitingFor":"me","recipientsText":"Maria Souza, Carla Mendes","senderName":"Carla Mendes","origin":"ORVYA","createdBy":{"id":"u1","name":"Carla Mendes"},"contact":{"id":"c1","name":"Maria Souza"},"matter":{"id":"m1","title":"Ação de cobrança","cnjNumber":null},"matterRestricted":false,"signedDocumentId":null,"expiresAt":"2026-12-05T12:00:00.000Z","completedAt":null,"updatedAt":"2026-11-28T11:00:00.000Z","deletedAt":null,"deletedBy":null}],"nextCursor":"30","total":31}"#
        let page = try decode(Page<OdsignEnvelope>.self, json)
        XCTAssertEqual(page.total, 31)
        XCTAssertEqual(page.nextCursor, "30")
        let e = try XCTUnwrap(page.items.first)
        XCTAssertTrue(e.inProgress)
        XCTAssertTrue(e.voidable)
        XCTAssertEqual(e.waitingText, "Aguardando Carla Mendes")
        XCTAssertEqual(e.label, "Em curso")
        XCTAssertNotNil(e.expiresAt)

        let counts = try decode(OdsignCounts.self, #"{"all":31,"action":1,"drafts":2,"progress":10,"completed":15,"expiring":1,"closed":3,"deleted":4,"unseen":2}"#)
        XCTAssertEqual(counts.count(for: "deleted"), 4)
        XCTAssertEqual(counts.count(for: ""), 31)
    }

    func testEnvelopeDetailFromOdsignPassthrough() throws {
        let json = #"""
        {"id":"e1","odsignId":"abc","subject":"Contrato","status":"completed","statusLabel":"Concluído","progress":100,"waitingFor":null,
         "recipientsText":"Maria","senderName":"Carla","origin":"ODSIGN","createdBy":null,"contact":null,"matter":null,"matterRestricted":true,
         "signedDocumentId":"d9","expiresAt":null,"completedAt":"2026-11-27T10:00:00.000Z","updatedAt":"2026-11-27T10:00:00.000Z","deletedAt":null,"deletedBy":null,
         "message":"Olá!","editable":false,"signingOrder":true,"currentRoutingOrder":2,"sender":{"name":"Carla","email":"carla@silva.demo"},"folder":"completed",
         "voidReason":null,"reminders":{"enabled":true,"delayDays":"2","frequencyDays":3},"expiration":{"enabled":false,"afterDays":null,"warnDays":null},
         "originalSha256":"aa","finalSha256":"bb","hasFinal":true,"hasCertificate":true,
         "proofs":{"timestamp":{"status":"issued","issued":true,"issuedAt":"2026-11-27T10:01:00-03:00","lastError":null,"nextAttemptAt":null,"authority":"ACT","issuerName":null,"serial":12345},"seal":null,"package":true},
         "createdAt":"2026-11-20T10:00:00.000Z","sentAt":"2026-11-20T10:05:00.000Z","voidedAt":null,"declinedAt":null,
         "documents":[{"id":11,"name":"contrato.pdf","order":1,"pages":"3","size":20480}],
         "recipients":[{"id":101,"type":"signer","typeLabel":"Assinatura obrigatória","roleName":null,"name":"Maria Souza","email":"maria@exemplo.com.br","phone":"5511987654321",
                        "channel":"whatsapp","authMethod":"sms","authLabel":"Token por SMS","requireTaxId":true,"taxId":"123.456.789-00","hasAccessCode":false,"whatsappAuth":false,
                        "smsAuth":true,"privateMessage":null,"colorIndex":0,"routingOrder":1,"status":"signed","statusLabel":"Assinado","current":false,
                        "sentAt":"2026-11-20 10:05:00","deliveredAt":null,"signedAt":"2026-11-21T09:00:00Z","declinedAt":null,"declineReason":null,
                        "signAs":["contractor"],"signAsLabel":null,"signAsText":"Contratante","initials":true,"initialedAt":null,
                        "attachmentRequests":[{"name":"CPF","help":null,"required":true}],"contact":{"id":"c1","name":"Maria Souza"}},
                       {"id":null,"type":"cc","name":"Cópia","routingOrder":"2","status":"completed"}],
         "fields":[],"signedDocument":{"id":"d9","description":"Assinado: Contrato","fileName":"contrato-assinado.pdf"},"autoArchive":true,"autoArchiveOverride":null,
         "actions":{"send":false,"resend":false,"void":false,"download":true,"archive":true,"sign":false,"delete":true,"restore":false},
         "appUrl":"https://app.odsign.com.br/envelopes/abc","stale":false,"staleReason":null,"missing":false,"lastSyncedAt":"2026-11-27T10:00:00.000Z"}
        """#
        let d = try decode(OdsignEnvelopeDetail.self, json)
        XCTAssertEqual(d.summary.status, "completed")
        XCTAssertEqual(d.currentRoutingOrder, 2)
        XCTAssertEqual(d.reminderDelayDays, "2")
        XCTAssertEqual(d.reminderFrequencyDays, "3")
        XCTAssertEqual(d.timestampProof?.serial, "12345")
        XCTAssertNotNil(d.timestampProof?.issuedAt, "ISO com fuso -03:00")
        XCTAssertTrue(d.packageProof)
        XCTAssertEqual(d.documents.first?.pages, 3)
        XCTAssertEqual(d.recipients.count, 2)
        let r = d.recipients[0]
        XCTAssertEqual(r.id, "101")
        XCTAssertNotNil(r.sentAt, "data do ODSign sem o T")
        XCTAssertEqual(OdsignCatalog.formatPhone(r.phone), "+55 11 98765-4321")
        XCTAssertEqual(r.attachmentRequests.first?.name, "CPF")
        XCTAssertEqual(d.recipients[1].routingOrder, 2)
        XCTAssertNotEqual(d.recipients[1].id, d.recipients[0].id)
        XCTAssertEqual(d.actions?.archive, true)
        XCTAssertEqual(d.signedDocument?.fileName, "contrato-assinado.pdf")
    }

    func testCatalogRules() {
        XCTAssertTrue(OdsignCatalog.phoneValid("(11) 98765-4321"))
        XCTAssertTrue(OdsignCatalog.phoneValid("+351 912 345 678"))
        XCTAssertFalse(OdsignCatalog.phoneValid("1234"))
        XCTAssertTrue(OdsignCatalog.phoneNeeded(type: "viewer", channel: "sms", authMethod: nil, whatsappAuth: false, smsAuth: false))
        XCTAssertFalse(OdsignCatalog.phoneNeeded(type: "viewer", channel: "email", authMethod: "sms", whatsappAuth: false, smsAuth: false))
        XCTAssertTrue(OdsignCatalog.phoneNeeded(type: "signer", channel: "email", authMethod: "whatsapp", whatsappAuth: false, smsAuth: false))
        XCTAssertTrue(OdsignCatalog.emailValid("ana@exemplo.com.br"))
        XCTAssertFalse(OdsignCatalog.emailValid("ana@"))
    }

    func testCreateSendsMultipartPayloadAndFiles() async throws {
        let transport = MockTransport()
        transport.on("GET", "/auth/csrf") { _ in .init(status: 200, body: #"{"csrfToken":"tok"}"#) }
        transport.on("POST", "/odsign/envelopes") { _ in
            .init(status: 409, body: #"{"error":{"code":"ODSIGN_NOT_CONNECTED","message":"O escritório ainda não conectou uma conta ODSign."}}"#)
        }
        transport.on("DELETE", "/odsign/envelopes/e1") { _ in .init(status: 200, body: #"{"ok":true,"voided":true,"notice":null}"#) }
        transport.on("PATCH", "/odsign/envelopes/e1") { _ in .init(status: 422, body: #"{"error":{"code":"VALIDATION","message":"x"}}"#) }
        let service = OdsignService(client: makeClient(transport))
        let draft = OdsignEnvelopeDraft(
            subject: "Assine: contrato.pdf", message: nil, signingOrder: false, send: true, documents: ["upload:0", "document:d1"],
            recipients: [OdsignRecipientInput(name: "Maria", email: "maria@exemplo.com.br", type: "signer", routingOrder: nil, channel: "email", phone: nil,
                                              authMethod: "signature", requireTaxId: true, whatsappAuth: false, smsAuth: false, signAs: [], signAsLabel: nil,
                                              initials: false, attachmentRequests: [], contactId: nil)],
            fields: [], contactId: nil, matterId: nil, autoArchive: true)
        do {
            _ = try await service.create(draft, uploads: [OdsignUpload(fileName: "contrato.pdf", data: Data("%PDF-1.4".utf8), mimeType: "application/pdf")])
            XCTFail("era esperado o 409")
        } catch let e as APIError {
            XCTAssertEqual(e.code, "ODSIGN_NOT_CONNECTED")
        }
        let post = try XCTUnwrap(transport.sent.first { $0.httpMethod == "POST" })
        let body = String(decoding: post.httpBody ?? Data(), as: UTF8.self)
        XCTAssertTrue(body.contains(#"name="payload""#))
        XCTAssertTrue(body.contains(#"name="files[]"; filename="contrato.pdf""#), body)
        XCTAssertTrue(body.contains(#""documents":["upload:0","document:d1"]"#), body)
        XCTAssertTrue(body.contains(#""send":true"#))

        let removed = try await service.delete(id: "e1", reason: "Uma ou mais partes recusaram os termos")
        XCTAssertTrue(removed.voided)
        let del = try XCTUnwrap(transport.sent.first { $0.httpMethod == "DELETE" })
        XCTAssertTrue(String(decoding: del.httpBody ?? Data(), as: UTF8.self).contains("recusaram"))

        _ = try? await service.link(id: "e1", contactId: PlatformNullable(nil), matterId: nil, autoArchive: false)
        let patch = try XCTUnwrap(transport.sent.first { $0.httpMethod == "PATCH" })
        let patchBody = String(decoding: patch.httpBody ?? Data(), as: UTF8.self)
        XCTAssertEqual(patchBody, #"{"autoArchive":false,"contactId":null}"#, "ausente mantém o vínculo; null desvincula")
    }

    func testListQueryItems() {
        var q = OdsignListQuery()
        q.folder = "deleted"
        q.q = "  "
        q.status = ["sent", "delivered"]
        let items = q.items(cursor: "30")
        XCTAssertTrue(items.contains(URLQueryItem(name: "status", value: "sent,delivered")))
        XCTAssertFalse(items.contains { $0.name == "q" }, "busca em branco não vai")
        XCTAssertTrue(items.contains(URLQueryItem(name: "cursor", value: "30")))
    }
}
