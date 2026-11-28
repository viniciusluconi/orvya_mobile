import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import OrvyaKit

/// Super Admin na pilha do CI: `superadmin@orvya.demo` é o Super Admin principal (todas as áreas, sem allowlist de IP
/// fora da produção). O seed de desenvolvimento cria os escritórios `dev-cenario-1..6` (ativos, teste, inadimplente,
/// suspenso e cancelado), com 6 faturas cada (sem registro no provedor), auditoria e os usuários convidado/inativo.
final class SuperadminIntegrationTests: XCTestCase {
    /// O identificador (slug) vem do nome no seed (`Silva & Associados` → `silva-associados`); os cenários usam `dev-cenario-N`.
    private func tenant(_ service: SuperadminService, slug: String) async throws -> SATenant {
        var q = SATenantQuery()
        q.q = slug
        let page = try await service.tenants(q)
        return try XCTUnwrap(page.data.first { $0.slug == slug }, "o seed cria o escritório \(slug)")
    }

    private func tenant(_ service: SuperadminService, named name: String) async throws -> SATenant {
        var q = SATenantQuery()
        q.q = name
        let page = try await service.tenants(q)
        return try XCTUnwrap(page.data.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }, "o seed cria o escritório \(name)")
    }

    private func user(_ service: SuperadminService, email: String) async throws -> SAUser {
        var q = SAUserQuery()
        q.q = email
        let page = try await service.users(q)
        return try XCTUnwrap(page.data.first { $0.email == email }, "o seed cria \(email)")
    }

    func testDashboardStatsSearchAndSystem() async throws {
        let session = try await IT.login(.superAdmin)
        let access = SAAccess(user: session.me.user)
        XCTAssertTrue(access.hasFullAccess)
        let sa = SuperadminService(client: session.client)

        let dashboard = try await sa.dashboard()
        XCTAssertFalse(dashboard.scoped, "acesso total vê o painel completo")
        XCTAssertFalse(dashboard.services.isEmpty)
        XCTAssertNotNil(dashboard.kpis)

        let stats = try await sa.accountStats()
        XCTAssertGreaterThanOrEqual(stats.offices.total, 8)
        XCTAssertGreaterThanOrEqual(stats.users.total, 10)

        let found = try await sa.search("Silva")
        XCTAssertTrue(found.tenants.contains { $0.name == "Silva & Associados" })
        let options = try await sa.tenantOptions("Oliveira")
        XCTAssertTrue(options.contains { $0.name == "Oliveira Advocacia" })
        _ = try await sa.userOptions("demo")

        let system = try await sa.system()
        XCTAssertNotNil(system.raw["version"])
    }

    func testTenantsListDetailMembersAuditAndInvoices() async throws {
        let session = try await IT.login(.superAdmin)
        let sa = SuperadminService(client: session.client)
        var q = SATenantQuery()
        q.status = ["PAST_DUE"]
        q.sort = "name:asc"
        let pastDue = try await sa.tenants(q)
        XCTAssertTrue(pastDue.data.allSatisfy { $0.status == "PAST_DUE" })
        XCTAssertFalse(pastDue.data.isEmpty)

        let silva = try await tenant(sa, named: "Silva & Associados")
        let detail = try await sa.tenant(id: silva.id)
        XCTAssertEqual(detail.name, "Silva & Associados")
        XCTAssertGreaterThanOrEqual(detail.activeMembers, 4)

        let members = try await sa.members(tenantId: silva.id)
        XCTAssertTrue(members.data.contains { $0.email == IT.Account.coordinator.rawValue && $0.isOwner })
        let invited = try XCTUnwrap(members.data.first { $0.status == "INVITED" }, "o seed tem um convidado em cada escritório")
        try await sa.resendInvite(tenantId: silva.id, membershipId: invited.id)
        if let active = members.data.first(where: { $0.status == "ACTIVE" && !$0.isOwner }) {
            await XCTAssertAPIError(try await sa.resendInvite(tenantId: silva.id, membershipId: active.id), status: 409, code: "NOT_INVITED")
        }

        let audit = try await sa.tenantAudit(tenantId: silva.id)
        if let first = audit.data.first {
            let item = try await sa.tenantAuditDetail(tenantId: silva.id, auditId: first.id)
            XCTAssertEqual(item.id, first.id)
        }
        _ = try await sa.tenantInvoices(tenantId: silva.id)

        let csv = try await sa.tenantsCSV(SATenantQuery())
        XCTAssertTrue(String(decoding: csv.data, as: UTF8.self).contains("Escritório"))
        await XCTAssertAPIError(try await sa.tenant(id: "escritorio-inexistente"), status: 404)
    }

    func testSuspendReactivateTrialAndSessions() async throws {
        let session = try await IT.login(.superAdmin)
        let sa = SuperadminService(client: session.client)

        // Escritório ativo: suspende (sem avisar) e reativa, voltando ao estado do seed.
        let active = try await tenant(sa, slug: "dev-cenario-2")
        XCTAssertEqual(active.status, "ACTIVE")
        let suspended = try await sa.suspend(tenantId: active.id, reason: "OTHER", detail: "Teste de integração do app iOS \(IT.uniqueSuffix())", notify: false)
        XCTAssertEqual(suspended.status, "SUSPENDED")
        XCTAssertTrue(suspended.canReactivate)
        await XCTAssertAPIError(try await sa.suspend(tenantId: active.id, reason: "OTHER", detail: nil, notify: false), status: 409, code: "INVALID_TENANT_STATE")
        let reactivated = try await sa.reactivate(tenantId: active.id)
        XCTAssertEqual(reactivated.status, "ACTIVE")

        let revoked = try await sa.revokeTenantSessions(tenantId: active.id)
        XCTAssertGreaterThanOrEqual(revoked.revoked, 0)

        // Teste grátis: mais 1 dia soma ao fim atual.
        let trial = try await tenant(sa, slug: "dev-cenario-3")
        let before = try await sa.tenant(id: trial.id)
        XCTAssertTrue(before.canExtendTrial)
        let extended = try await sa.extendTrial(tenantId: trial.id, days: 1, reason: "Teste de integração do app iOS")
        let delta = (extended.trialEndsAt?.timeIntervalSince1970 ?? 0) - (before.trialEndsAt?.timeIntervalSince1970 ?? 0)
        XCTAssertEqual(delta, 86_400, accuracy: 5)
        await XCTAssertAPIError(try await sa.extendTrial(tenantId: trial.id, days: 91, reason: nil), status: 422)
        await XCTAssertAPIError(try await sa.endTrial(tenantId: active.id, reason: nil), status: 409, code: "INVALID_TENANT_STATE")

        // Lote: o escritório inexistente volta como falha, sem derrubar os demais.
        let bulk = try await sa.tenantsBulk(action: "revoke-sessions", ids: [active.id, "escritorio-inexistente"])
        XCTAssertEqual(bulk.ok, 1)
        XCTAssertEqual(bulk.failed, 1)
    }

    func testUsersDetailResetUnlockSessionsAndBulk() async throws {
        let session = try await IT.login(.superAdmin)
        let sa = SuperadminService(client: session.client)
        var q = SAUserQuery()
        q.status = "ACTIVE"
        q.sort = "name:asc"
        let page = try await sa.users(q)
        XCTAssertTrue(page.data.allSatisfy(\.isActive))

        let target = try await user(sa, email: "inativo@oliveira.demo")
        let detail = try await sa.user(id: target.id)
        XCTAssertEqual(detail.user.email, "inativo@oliveira.demo")
        XCTAssertTrue(detail.memberships.contains { $0.status == "INACTIVE" })
        _ = try await sa.userAudit(userId: target.id)

        let unlocked = try await sa.unlock(userId: target.id)
        XCTAssertNil(unlocked.user.lockedUntil)
        let revoked = try await sa.revokeUserSessions(userId: target.id)
        XCTAssertGreaterThanOrEqual(revoked.revoked, 0)

        let off = try await sa.setUserActive(userId: target.id, active: false)
        XCTAssertFalse(off.user.isActive)
        await XCTAssertAPIError(try await sa.passwordReset(userId: target.id, delivery: "LINK"), status: 422, code: "RESET_UNAVAILABLE")
        let on = try await sa.setUserActive(userId: target.id, active: true)
        XCTAssertTrue(on.user.isActive)

        let invited = try await user(sa, email: "convidado@oliveira.demo")
        let link = try await sa.passwordReset(userId: invited.id, delivery: "LINK")
        XCTAssertTrue(link.link?.contains("/reset-password/") == true)
        let mail = try await sa.passwordReset(userId: invited.id, delivery: "EMAIL")
        XCTAssertEqual(mail.sent, true)

        let bulk = try await sa.usersBulk(action: "unlock", ids: [target.id, "usuario-inexistente"])
        XCTAssertEqual(bulk.ok, 1)
        XCTAssertEqual(bulk.failed, 1)
        _ = try await sa.usersCSV(SAUserQuery())
    }

    func testActivityLogStatsDetailAndPeriodLimit() async throws {
        let session = try await IT.login(.superAdmin)
        let sa = SuperadminService(client: session.client)
        let stats = try await sa.auditStats()
        XCTAssertGreaterThanOrEqual(stats.last7d, stats.today)

        var q = SAAuditQuery()
        q.from = LocalDate.today.adding(days: -30)
        q.to = LocalDate.today
        let page = try await sa.auditLogs(q)
        XCTAssertGreaterThan(page.total, 0, "o seed grava 30 registros de auditoria")
        let first = try XCTUnwrap(page.data.first)
        let detail = try await sa.auditLog(id: first.id)
        XCTAssertEqual(detail.action, first.action)

        var platform = SAAuditQuery()
        platform.platformOnly = true
        platform.action = "user."
        let onlyPlatform = try await sa.auditLogs(platform)
        XCTAssertTrue(onlyPlatform.data.allSatisfy { $0.tenant == nil && $0.action.hasPrefix("user.") })

        var tooLong = SAAuditQuery()
        tooLong.from = LocalDate.today.adding(days: -400)
        tooLong.to = LocalDate.today
        await XCTAssertAPIError(try await sa.auditLogs(tooLong), status: 422, code: "PERIOD_TOO_LONG")
        _ = try await sa.auditCSV(q)
    }

    func testInvoicesDunningAndBillingRules() async throws {
        let session = try await IT.login(.superAdmin)
        let billing = SuperadminBillingService(client: session.client)
        _ = try await billing.summary()

        var q = SAInvoiceQuery()
        q.status = ["OPEN"]
        let open = try await billing.invoices(q)
        XCTAssertGreaterThan(open.total, 0, "o seed deixa faturas em aberto nos cenários não ativos")
        XCTAssertTrue(open.data.allSatisfy(\.isOpen))
        let invoice = try XCTUnwrap(open.data.first)
        let detail = try await billing.invoice(id: invoice.id)
        XCTAssertEqual(detail.invoice.id, invoice.id)
        let preview = try await billing.resendPreview(invoiceId: invoice.id)
        XCTAssertNotNil(preview.environment)

        // Sem registro no provedor (asaasPaymentId vazio), as ações de cobrança param com o motivo.
        if invoice.asaasPaymentId == nil {
            await XCTAssertAPIError(try await billing.pix(invoiceId: invoice.id), status: 409)
            await XCTAssertAPIError(try await billing.resend(invoiceId: invoice.id, to: []), status: 409, code: "ISSUANCE_VERIFYING")
            await XCTAssertAPIError(try await billing.receiveInCash(invoiceId: invoice.id, paymentDate: LocalDate(Date(), timeZone: .saoPaulo), value: invoice.value, notifyCustomer: false), status: 409, code: "INVOICE_NOT_REMOTE")
            await XCTAssertAPIError(try await billing.changeDueDate(invoiceId: invoice.id, dueDate: LocalDate(Date(), timeZone: .saoPaulo).adding(days: 3)), status: 409, code: "INVOICE_NOT_REMOTE")
            await XCTAssertAPIError(try await billing.cancel(invoiceId: invoice.id, reason: "Teste"), status: 409, code: "ISSUANCE_VERIFYING")
        }
        await XCTAssertAPIError(try await billing.changeDueDate(invoiceId: invoice.id, dueDate: LocalDate(Date(), timeZone: .saoPaulo).adding(days: -3)), status: 422)

        var paid = SAInvoiceQuery()
        paid.status = ["PAID"]
        if let received = try await billing.invoices(paid).data.first {
            await XCTAssertAPIError(try await billing.undoReceiveInCash(invoiceId: received.id), status: 409, code: "NOT_RECEIVED_IN_CASH")
        }
        _ = try await billing.invoicesCSV(q)

        let dunning = try await billing.dunning()
        let row = try XCTUnwrap(dunning.data.first, "o cenário inadimplente tem fatura vencida")
        XCTAssertGreaterThan(row.daysOverdue, 0)
        let paused = try await billing.pauseDunning(tenantId: row.tenant.id, days: 1, reason: "Teste de integração do app iOS")
        XCTAssertNotNil(paused.dunningPausedUntil)
        await XCTAssertAPIError(try await billing.pauseDunning(tenantId: row.tenant.id, days: 61, reason: "x"), status: 422)
        await XCTAssertAPIError(try await billing.invoice(id: "fatura-inexistente"), status: 404)
    }

    func testSupportConversationsCountsContactsAndQuickReplies() async throws {
        let session = try await IT.login(.superAdmin)
        let support = SuperadminSupportService(client: session.client)
        let list = try await support.conversations(limit: 40)
        let counts = try await support.counts()
        XCTAssertEqual(list.counts?.waiting, counts.waiting)
        _ = try await support.contacts(search: "silva")
        _ = try await support.quickReplies()
        if let first = list.conversations.first {
            let thread = try await support.thread(id: first.id)
            XCTAssertEqual(thread.conversation.row.id, first.id)
            if let last = thread.lastSeq {
                let update = try await support.thread(id: first.id, after: last, since: thread.since)
                XCTAssertTrue(update.items.allSatisfy { $0.isEvent || $0.seqNumber > Int64(last) ?? 0 })
            }
        }
        await XCTAssertAPIError(try await support.thread(id: "conversa-inexistente"), status: 404)
        await XCTAssertAPIError(try await support.send(conversationId: "conversa-inexistente", text: " "), status: 422)
    }

    func testOfficeMembersHaveNoPlatformAccess() async throws {
        // Papel NONE: 404 em toda rota de plataforma (a área nem aparece), inclusive para o administrador do escritório.
        for account in [IT.Account.coordinator, .collaborator, .otherOffice] {
            let s = try await IT.login(account)
            XCTAssertFalse(SAAccess(user: s.me.user).canRead)
            await XCTAssertAPIError(try await SuperadminService(client: s.client).dashboard(), status: 404)
            await XCTAssertAPIError(try await SuperadminService(client: s.client).tenants(SATenantQuery()), status: 404)
            await XCTAssertAPIError(try await SuperadminBillingService(client: s.client).invoices(SAInvoiceQuery()), status: 404)
            await XCTAssertAPIError(try await SuperadminSupportService(client: s.client).counts(), status: 404)
        }
    }
}
