import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import OrvyaKit

/// Respostas do Super Admin como `OverviewService`, `TenantsAdminService`, `UsersAdminService`, `InvoicesAdminService`,
/// `DunningService` e `SupportTimelineService` montam.
final class SuperadminDecodingTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try OrvyaJSON.decoder().decode(T.self, from: Data(json.utf8))
    }

    private let audit = #"{"id":"a1","createdAt":"2026-11-28T12:00:00.000Z","actor":{"id":"u0","name":"Super Admin Demo","email":"superadmin@orvya.demo"},"actorName":"Super Admin Demo","actorRole":"SUPER_ADMIN","impersonator":null,"action":"tenant.suspend","actionLabel":"Escritório suspenso","summary":"Super Admin Demo suspendeu o escritório Menezes Advocacia.","entity":"Tenant","entityId":"t5","tenant":{"id":"t5","name":"Menezes Advocacia"},"tenantName":"Menezes Advocacia","ip":"10.0.0.1","reason":"Inadimplência"}"#

    func testAccessRules() {
        let support = SAAccess(role: .support, areas: ["CLIENTS"], isPrimary: false)
        XCTAssertTrue(support.canRead)
        XCTAssertFalse(support.canWrite, "SUPPORT só lê")
        XCTAssertTrue(support.canSupportReply)
        XCTAssertFalse(support.canOpenBilling)
        XCTAssertTrue(support.canOpenSupport(features: ["support": true]))
        XCTAssertFalse(support.canOpenSupport(features: [:]))
        let commercial = SAAccess(role: .superAdmin, areas: ["CLIENTS", "BILLING"], isPrimary: false)
        XCTAssertTrue(commercial.canBillingWrite)
        XCTAssertFalse(commercial.canOpenActivity)
        XCTAssertFalse(commercial.hasFullAccess)
        let primary = SAAccess(role: .superAdmin, areas: [], isPrimary: true)
        XCTAssertTrue(primary.hasFullAccess)
        XCTAssertTrue(primary.canOpenSystem)
        XCTAssertFalse(SAAccess(role: .none, areas: ["CLIENTS"], isPrimary: false).canRead)
    }

    func testFullAndScopedDashboard() throws {
        let full = try decode(SADashboard.self, """
        {"kpis":{"activeTenants":3,"activeTenantsPrev":null,"trialTenants":1,"trialExpiring7d":1,"mrr":"4170.00","mrrPrev":"3900","overdueValue":"219.00","delinquentPct":12.5,"churn30dPct":0,"receivedMonth":"1098.00","receivedPrevMonth":"876.00"},
         "mrrSeries":[{"month":"2026-10","mrr":"4000.00"},{"month":"2026-11","mrr":4170}],"tenantsByStatus":[{"status":"TRIAL","count":1},{"status":"ACTIVE","count":3}],
         "newVsCanceled":[],"revenueByPlan":[],"commercial":{"newThisMonth":1,"canceledThisMonth":0,"revenueByPlan":[]},
         "pending":[{"kind":"jobs","label":"Tarefas em segundo plano com falha","count":2,"link":"/superadmin","action":"retryFailedJobs"}],
         "services":[{"key":"api","label":"Aplicativo e API","status":"ok","detail":"Respondendo","link":null}],
         "integrations":[{"key":"smtp","label":"E-mail","status":"off","detail":"Desligado","link":"/superadmin/integrations/smtp"}],
         "version":{"app":"2.0.6","release":"2.0.6","gitSha":"e47eade","environment":"local"},"maintenance":{"enabled":false,"message":null},
         "recentAudit":[\(audit)],"smtpConfigured":false,"billingMode":"SIMULATED"}
        """)
        XCTAssertFalse(full.scoped)
        XCTAssertEqual(full.kpis?.delinquentPct?.value, "12.5")
        XCTAssertEqual(full.kpis?.activeTenants?.int, 3)
        XCTAssertEqual(full.mrrSeries.last?.mrr.value, "4170")
        XCTAssertEqual(full.pending.first?.count, 2)
        XCTAssertEqual(full.recentAudit.first?.title, "Escritório suspenso")
        XCTAssertEqual(full.version?.gitSha, "e47eade")

        let scoped = try decode(SADashboard.self, #"{"scoped":true,"cards":[{"label":"Escritórios ativos","value":3,"link":"/superadmin/accounts?status=ACTIVE"},{"label":"Pagamentos vencidos","value":"R$ 219,00","link":"/superadmin/billing?status=OVERDUE"}],"version":{"app":"2.0.6","release":null,"gitSha":null,"environment":"production"},"maintenance":{"enabled":true,"message":"Manutenção"}}"#)
        XCTAssertTrue(scoped.scoped)
        XCTAssertEqual(scoped.cards.map(\.value.value), ["3", "R$ 219,00"])
        XCTAssertTrue(scoped.services.isEmpty)
        XCTAssertEqual(scoped.maintenance?.enabled, true)
    }

    func testTenantsListDetailAndMembers() throws {
        let page = try decode(SAPage<SATenant>.self, #"{"data":[{"id":"t5","name":"Menezes Advocacia","slug":"dev-cenario-4","document":null,"owner":{"id":"u0","name":"Super Admin Demo","email":"superadmin@orvya.demo"},"plan":{"code":"ENTERPRISE","name":"Enterprise","cycle":"MONTHLY","isComplimentary":false},"status":"PAST_DUE","suspendedReason":null,"subscriptionStatus":"PAST_DUE","trialEndsAt":null,"currentPeriodEnd":"2026-12-13T12:00:00.000Z","usage":{"users":0,"maxUsers":20,"storageUsedBytes":"0"},"mrr":"1098.00","deletedAt":null,"purgeScheduledAt":null,"createdAt":"2026-07-01T12:00:00.000Z"}],"page":1,"pageSize":30,"total":8}"#)
        XCTAssertEqual(page.total, 8)
        XCTAssertFalse(page.hasMore)
        XCTAssertEqual(page.data.first?.statusLabel, "Inadimplente")
        XCTAssertEqual(page.data.first?.usage?.maxUsers?.int, 20)

        let detail = try decode(SATenantDetail.self, """
        {"id":"t1","name":"Silva & Associados","slug":"silva","document":"11222333000181","status":"TRIAL","suspendedReason":null,"trialEndsAt":"2026-12-05T12:00:00.000Z",
         "createdAt":"2026-10-26T12:00:00.000Z","deletedAt":null,"customLimits":null,"storageUsedBytes":"20480","owner":{"id":"u1","name":"Carla Mendes","email":"coordenador@silva.demo"},
         "billingSummary":{"nextDueAt":"2026-12-01T00:00:00.000Z","overdueDays":0,"overdueValue":"0.00"},
         "subscription":{"id":"s1","status":"TRIAL","cycle":"MONTHLY","isComplimentary":true,"plan":{"code":"INTERNO","name":"Interno"},"currentPeriodEnd":"2026-12-05T12:00:00.000Z"},
         "planLimits":{"maxUsers":30,"monitoredLawsuits":3000,"publicationNames":15},"limits":{"maxUsers":30,"monitoredLawsuits":3000,"publicationNames":15},
         "usage":{"users":6,"monitoredLawsuits":12,"publicationNames":1,"maxUsers":6},"limitSources":{"maxUsers":"PLAN"},"recentAudit":[\(audit)],"activeMembers":6,"lastExport":null,"recentExport":null}
        """)
        XCTAssertTrue(detail.canSuspend)
        XCTAssertTrue(detail.canExtendTrial)
        XCTAssertTrue(detail.canEndTrial)
        XCTAssertFalse(detail.canReactivate)
        XCTAssertTrue(detail.canTransfer)
        XCTAssertEqual(detail.billingSummary?.nextDueAt?.iso, "2026-12-01")
        XCTAssertEqual(detail.subscription?.planCode, "INTERNO")
        XCTAssertEqual(detail.limitRow("maxUsers").used, "6")
        XCTAssertEqual(detail.limitRow("maxUsers").limit, "30")

        let members = try decode(SAPage<SAMember>.self, #"{"data":[{"id":"ms1","userId":"u1","name":"Carla Mendes","email":"coordenador@silva.demo","profile":"COORDINATOR","isAdmin":true,"canAccessFinancial":true,"canAccessHonoraries":true,"status":"ACTIVE","isOwner":true,"lastLoginAt":null,"createdAt":"2026-10-26T12:00:00.000Z"},{"id":"ms2","userId":"u9","name":"Camila Nogueira (silva)","email":"convidado@silva.demo","profile":"SUPERVISED_LAWYER","isAdmin":false,"canAccessFinancial":false,"canAccessHonoraries":false,"status":"INVITED","isOwner":false,"lastLoginAt":null,"createdAt":"2026-10-26T12:00:00.000Z"}],"page":1,"pageSize":100,"total":2}"#)
        XCTAssertEqual(members.data[0].profileLabel, "Coordenador")
        XCTAssertEqual(members.data[1].statusLabel, "Convidado")
    }

    func testUsersAndBulk() throws {
        let users = try decode(SAPage<SAUser>.self, #"{"data":[{"id":"u1","name":"Carla Mendes","email":"coordenador@silva.demo","platformRole":"NONE","isActive":true,"lockedUntil":"2026-11-28T13:00:00.000Z","lastLoginAt":null,"createdAt":"2026-10-26T12:00:00.000Z","tenants":[{"id":"t1","name":"Silva & Associados","status":"ACTIVE"}]}],"page":1,"pageSize":30,"total":1}"#)
        XCTAssertEqual(users.data.first?.statusLabel, "Bloqueado")
        let detail = try decode(SAUserDetail.self, #"{"user":{"id":"u1","name":"Carla Mendes","email":"coordenador@silva.demo","platformRole":"NONE","isPrimary":false,"isActive":true,"lockedUntil":null,"lastLoginAt":"2026-11-28T10:00:00.000Z","createdAt":"2026-10-26T12:00:00.000Z","failedLoginCount":0,"signupSources":null,"signupSourceOther":null,"emailVerifiedAt":null},"memberships":[{"id":"ms1","tenantId":"t1","tenantName":"Silva & Associados","profile":"COORDINATOR","isAdmin":true,"canAccessFinancial":true,"canAccessHonoraries":true,"status":"ACTIVE","isOwner":true,"isCustomerPortal":false}],"sessions":[{"id":"abcdef0123456789","createdAt":"2026-11-28T10:00:00.000Z","lastSeenAt":"2026-11-28T10:05:00.000Z","ip":"127.0.0.1","userAgent":"Orvya-iOS/1.0","tenantName":"Silva & Associados","impersonation":false,"current":false}]}"#)
        XCTAssertEqual(detail.sessions.first?.id, "abcdef0123456789")
        XCTAssertTrue(detail.memberships[0].isOwner)
        let bulk = try decode(SABulkResult.self, #"{"ok":1,"failed":1,"results":[{"id":"t1","name":"Silva","ok":true},{"id":"x","name":null,"ok":false,"error":"Escritório não encontrado."}]}"#)
        XCTAssertEqual(bulk.results[1].error, "Escritório não encontrado.")
        let reset = try decode(SAPasswordReset.self, #"{"link":"http://localhost:8088/reset-password/tok","expiresAt":"2026-11-28T13:00:00.000Z"}"#)
        XCTAssertNil(reset.sent)
        XCTAssertNotNil(reset.link)
    }

    func testInvoicesDunningAndPix() throws {
        let invoice = #"{"id":"i1","tenant":{"id":"t5","name":"Menezes Advocacia"},"tenantId":"t5","subscriptionId":"s5","kind":"SUBSCRIPTION","description":"Mensalidade Enterprise — exemplo fictício","value":"1098.00","netValue":"1094.00","refundedValue":null,"dueDate":"2026-10-30T00:00:00.000Z","status":"OVERDUE","billingType":"PIX","paidAt":null,"asaasPaymentId":"sim_123","invoiceUrl":"https://sandbox.asaas.com/i/123","bankSlipUrl":null,"identificationField":null,"failureReason":null,"viewedAt":null,"canceledAt":null,"createdAt":"2026-10-20T12:00:00.000Z","simulated":true,"issuanceStatus":"ISSUED"}"#
        let page = try decode(SAInvoicePage.self, #"{"data":[\#(invoice)],"page":1,"pageSize":30,"total":1,"totals":{"gross":"1098.00","paid":"0.00","open":"1098.00"},"mode":"SIMULATED"}"#)
        let inv = try XCTUnwrap(page.data.first)
        XCTAssertEqual(inv.dueDate?.iso, "2026-10-30")
        XCTAssertTrue(inv.isOpenRemote)
        XCTAssertTrue(inv.acceptsPix)
        XCTAssertTrue(inv.canSimulate(mode: page.mode))
        XCTAssertFalse(inv.refundable)
        XCTAssertEqual(inv.statusLabel, "Vencida")

        let detail = try decode(SAInvoiceDetail.self, #"{"invoice":\#(invoice),"subscription":{"id":"s5","status":"PAST_DUE","plan":{"id":"p4","code":"ENTERPRISE","name":"Enterprise"},"cycle":"MONTHLY","asaasSubscriptionId":null},"timeline":[{"at":"2026-10-20T12:00:00.000Z","kind":"AUDIT","label":"billing.invoice.resend","actorName":"Sistema","reason":null},{"at":"2026-10-31T12:00:00.000Z","kind":"WEBHOOK","label":"PAYMENT_OVERDUE","status":"PROCESSED","eventId":"w1","provider":"ASAAS"}],"mode":"SIMULATED"}"#)
        XCTAssertEqual(detail.timeline.count, 2)
        XCTAssertEqual(detail.subscription?.plan?.code, "ENTERPRISE")

        let pix = try decode(SAPix.self, #"{"encodedImage":"iVBORw0KGgo=","payload":"00020101021226...","expirationDate":"2026-11-29 23:59:59"}"#)
        XCTAssertNotNil(pix.expirationDate?.date)

        let dunning = try decode(SADunningPage.self, #"{"data":[{"tenant":{"id":"t5","name":"Menezes Advocacia","status":"PAST_DUE"},"plan":{"code":"ENTERPRISE"},"subscriptionId":"s5","overdueValue":"1098.00","oldestDueDate":"2026-10-30T00:00:00.000Z","daysOverdue":29,"stage":2,"stageLabel":"Aviso 2","nextAction":"Suspensão em 0 dia(s)","pausedUntil":null,"lastContactAt":null}],"page":1,"pageSize":30,"total":1,"kpis":{"overdueTotal":"1098.00","pastDueTenants":1,"suspendedDelinquency":0,"recovered30d":"0.00"}}"#)
        XCTAssertEqual(dunning.data.first?.id, "s5")
        XCTAssertEqual(dunning.kpis?.pastDueTenants?.int, 1)
    }

    func testSupportThreadAndMerge() throws {
        let row = #""id":"cv1","channel":"WHATSAPP","assistant":true,"title":"Maria Souza","phone":"+55 11 98765-4321","username":null,"email":null,"preview":"Oi","direction":"IN","lastMessageAt":"2026-11-28T12:00:00.000Z","unread":1,"mode":"HUMAN","waiting":true,"assignee":null,"windowOpen":true,"verified":false,"tenants":["Silva & Associados"],"portal":[],"rating":null,"closed":false,"hasInbound":true"#
        let list = try decode(SAConversationList.self, #"{"conversations":[{\#(row)}],"more":false,"counts":{"waiting":1,"mine":0,"unread":1,"attention":1},"quickReplies":[{"shortcut":"/oi","text":"Olá! Como posso ajudar?"}],"hours":"Seg a sex","channel":{"ready":false,"reason":"Conecte o WhatsApp em Atendimento › WhatsApp."},"assistant":{"active":false},"outreach":{"enabled":false,"active":false}}"#)
        XCTAssertEqual(list.conversations.first?.channelLabel, "WhatsApp")
        XCTAssertEqual(list.quickReplies.first?.shortcut, "/oi")
        XCTAssertEqual(list.channel?.ready, false)

        let thread = try decode(SAThread.self, #"{"conversation":{\#(row),"contact":{"id":"sc1","name":"Maria Souza","nameSource":"MANUAL","saved":"Maria Souza","profileName":null,"number":"5511987654321","phone":"+55 11 98765-4321","bsuid":null,"username":null,"email":null},"user":null,"verifiedUser":null,"windowEndsAt":"2026-11-29T12:00:00.000Z","handoffReason":"Pediu a equipe","handoffAt":"2026-11-28T12:00:00.000Z","openedAt":"2026-11-28T11:00:00.000Z","closedAt":null,"awaitingRating":false,"ratingComment":null,"channelReady":true,"channelReason":null,"replyBlocked":null,"capabilities":{"windowHours":24,"media":{"image":{"label":"Imagem","maxMb":5}},"templates":true},"site":null},"counts":{"waiting":1,"mine":0,"unread":0,"attention":1},"items":[{"key":"m-1","id":"1","seq":"1","at":"2026-11-28T12:00:00.000Z","type":"text","typeLabel":null,"text":"Oi","media":null,"kind":"in","interactive":null,"unsupported":null,"intent":"Pediu a equipe"},{"key":"ev-9","kind":"event","at":"2026-11-28T12:00:01.000Z","seq":"0","action":"support.handoff","text":"Conversa passou para a equipe."},{"key":"m-2","id":"2","seq":"2","at":"2026-11-28T12:01:00.000Z","type":"document","typeLabel":"Documento","text":null,"media":{"type":"document","mime":"application/pdf","name":"boleto.pdf","size":1024,"voice":false,"url":"/superadmin/support/conversations/cv1/files/2","error":null},"kind":"out","author":"TEAM","label":"Carla","template":null,"status":"read","statusLabel":"Lida","error":null,"pricing":null}],"hasMore":false,"since":"2026-11-28T12:00:50.000Z"}"#)
        XCTAssertTrue(thread.conversation.acceptsFiles)
        XCTAssertTrue(thread.conversation.hasTemplates)
        XCTAssertEqual(thread.conversation.contact?.saved, "Maria Souza")
        XCTAssertEqual(thread.lastSeq, "2")
        XCTAssertEqual(thread.items[2].media?.url, "/superadmin/support/conversations/cv1/files/2")
        XCTAssertTrue(thread.items[1].isEvent)

        let newer = try decode([SAThreadItem].self, #"[{"key":"m-3","kind":"in","seq":"3","at":"2026-11-28T12:02:00.000Z","text":"Obrigada"}]"#)
        let changed = try decode([SAThreadItem].self, #"[{"key":"m-2","kind":"out","seq":"2","at":"2026-11-28T12:01:00.000Z","status":"delivered","statusLabel":"Entregue"}]"#)
        let merged = SAThread.merge(thread.items, adding: newer, updates: changed)
        XCTAssertEqual(merged.map(\.key), ["m-1", "ev-9", "m-2", "m-3"])
        XCTAssertEqual(merged[2].statusLabel, "Entregue")

        let agenda = try decode(SAAgenda.self, #"{"contacts":{"5511987654321":{"number":"5511987654321","bsuid":null,"phone":"+55 11 98765-4321","name":"Maria Souza","detail":"Contato salvo","source":"MANUAL","conversationId":"cv1"}},"more":false,"typed":null}"#)
        XCTAssertEqual(agenda.contacts.first?.conversationId, "cv1")
    }

    func testAuditDetailAndQuery() throws {
        let detail = try decode(SAAuditItem.self, #"{"id":42,"createdAt":"2026-11-28T12:00:00.000Z","actor":null,"actorName":"Sistema","actorRole":null,"impersonator":null,"action":"user.update","actionLabel":null,"summary":"Sistema alterou o usuário.","entity":"User","entityId":"u1","tenant":null,"tenantName":null,"ip":null,"reason":null,"before":{"name":"A"},"after":{"name":"B"},"userAgent":"curl","requestId":"dev-audit-1"}"#)
        XCTAssertEqual(detail.id, "42")
        XCTAssertEqual(detail.title, "user.update")
        XCTAssertEqual(detail.after?["name"]?.stringValue, "B")

        var q = SAAuditQuery()
        q.from = LocalDate(iso: "2026-11-01")
        q.platformOnly = true
        let items = q.items(page: 2, pageSize: 30)
        XCTAssertTrue(items.contains(URLQueryItem(name: "from", value: "2026-11-01")))
        XCTAssertTrue(items.contains(URLQueryItem(name: "platformOnly", value: "1")))
        XCTAssertTrue(items.contains(URLQueryItem(name: "page", value: "2")))
    }

    func testIpAllowlistErrorKeepsServerMessage() async throws {
        let transport = MockTransport()
        transport.on("GET", "/superadmin/dashboard") { _ in
            .init(status: 403, body: #"{"error":{"code":"IP_NOT_ALLOWED","message":"Acesso ao painel bloqueado para este endereço IP."}}"#)
        }
        do {
            _ = try await SuperadminService(client: makeClient(transport)).dashboard()
            XCTFail("era esperado o 403")
        } catch let e as APIError {
            XCTAssertEqual(e.code, "IP_NOT_ALLOWED")
            XCTAssertTrue(e.isForbidden)
            XCTAssertEqual(e.userMessage, "Acesso ao painel bloqueado para este endereço IP.")
        }
    }
}
