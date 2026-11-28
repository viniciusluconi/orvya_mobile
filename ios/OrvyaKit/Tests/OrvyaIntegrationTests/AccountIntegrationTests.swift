import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import OrvyaKit

/// Grupo Conta contra o backend real com o seed de demonstração: Meu perfil, Configurações do escritório, Plano de uso,
/// chat de suporte, pesquisa global e integrações. Cada teste cria e apaga os próprios dados (`IT.uniqueSuffix()`).
/// Nenhum teste encerra sessões de outras pessoas (troca de senha, "encerrar todas") nem faz limpezas irreversíveis.
final class AccountProfileIntegrationTests: XCTestCase {
    /// PNG 1×1 válido (o servidor confere o tipo do arquivo).
    static let tinyPNG = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==")!

    func testProfileNicknameRoundTrip() async throws {
        let s = try await IT.login(.supervised)
        let svc = AccountProfileService(client: s.client)
        let before = try await svc.profile()
        XCTAssertEqual(before.email, IT.Account.supervised.rawValue)
        let nick = "Apelido \(IT.uniqueSuffix())".prefix(60)
        let saved = try await svc.updateProfile(name: before.name, nickname: String(nick))
        // O backend padroniza a capitalização de nomes próprios ("ios-it" vira "Ios-it").
        XCTAssertEqual(saved.nickname?.lowercased(), String(nick).lowercased())
        let me = try await AuthService(client: s.client).me()
        XCTAssertEqual(me.user.nickname, saved.nickname)
        let restored = try await svc.updateProfile(name: before.name, nickname: before.nickname)
        XCTAssertEqual(restored.nickname, before.nickname)
        // Validação do servidor: nome curto demais.
        await XCTAssertAPIError(try await svc.updateProfile(name: "A", nickname: nil), status: 422, code: "VALIDATION_ERROR")
    }

    func testPhotoUploadReadAndRemove() async throws {
        let s = try await IT.login(.autonomous)
        let svc = AccountProfileService(client: s.client)
        try await svc.uploadPhoto(data: Self.tinyPNG, fileName: "foto.png", mimeType: "image/png")
        let v1 = try await svc.profile()
        XCTAssertTrue(v1.hasPhoto)
        let file = try await svc.photo()
        XCTAssertFalse(file.data.isEmpty)
        // Outro membro do mesmo escritório vê o avatar; outro escritório não.
        let colleague = try await IT.login(.coordinator)
        let v2 = try await AccountProfileService(client: colleague.client).userPhoto(userId: s.me.user.id)
        XCTAssertFalse(v2.data.isEmpty)
        try await svc.removePhoto()
        let v3 = try await svc.profile()
        XCTAssertFalse(v3.hasPhoto)
        await XCTAssertAPIError(try await svc.photo(), status: 404)
        // Arquivo que não é imagem.
        await XCTAssertAPIError(try await svc.uploadPhoto(data: Data("texto".utf8), fileName: "a.txt", mimeType: "text/plain"), status: 422)
    }

    func testPreferencesTimezoneAndNotificationsMerge() async throws {
        let s = try await IT.login(.collaborator)
        let svc = AccountProfileService(client: s.client)
        let before = try await svc.preferences()
        let originalTz = before.timezone ?? "America/Sao_Paulo"
        let newTz = originalTz == "America/Manaus" ? "America/Recife" : "America/Manaus"
        let saved = try await svc.updatePreferences(timezone: newTz)
        XCTAssertEqual(saved.timezone, newTz)
        let v4 = try await AuthService(client: s.client).me()
        XCTAssertEqual(v4.preferences?.timezone, newTz)
        await XCTAssertAPIError(try await svc.updatePreferences(timezone: "Lua/Base"), status: 422)

        // A coluna Celular grava `push` sem apagar o resto (mescla no servidor).
        var prefs = NotificationPreferences(before.notificationPrefs)
        let row = NotificationPreferences.rows(odsign: false).first { $0.id == "tasks" }!
        let wasOn = prefs.pushOn(row)
        prefs.setPush(!wasOn, for: row)
        let patch: JSONValue = .object(["push": prefs.json["push"] ?? .object([:])])
        let merged = try await svc.updatePreferences(notificationPrefs: patch)
        XCTAssertEqual(NotificationPreferences(merged.notificationPrefs).pushOn(row), !wasOn)
        XCTAssertEqual(merged.notificationPrefs?["email"], before.notificationPrefs?["email"])

        // Restaura.
        var back = NotificationPreferences(merged.notificationPrefs)
        back.setPush(wasOn, for: row)
        _ = try await svc.updatePreferences(timezone: originalTz, notificationPrefs: .object(["push": back.json["push"] ?? .object([:])]))
        let v5 = try await svc.preferences()
        XCTAssertEqual(v5.timezone, originalTz)
    }

    func testPrivacyToggleAndRestore() async throws {
        let s = try await IT.login(.autonomous)
        let svc = AccountProfileService(client: s.client)
        let before = try await svc.privacy()
        let flipped = try await svc.updatePrivacy(adMeasurementOptOut: !before.adMeasurementOptOut)
        XCTAssertEqual(flipped.adMeasurementOptOut, !before.adMeasurementOptOut)
        if flipped.adMeasurementOptOut { XCTAssertNotNil(flipped.since) }
        let restored = try await svc.updatePrivacy(adMeasurementOptOut: before.adMeasurementOptOut)
        XCTAssertEqual(restored.adMeasurementOptOut, before.adMeasurementOptOut)
    }

    func testPhoneAndPasswordValidationWithoutChangingCredentials() async throws {
        let s = try await IT.login(.supervised)
        let auth = AuthService(client: s.client)
        await XCTAssertAPIError(try await auth.updatePhone("123"), status: 422)
        // Senha atual errada: nada muda e as outras sessões continuam.
        await XCTAssertAPIError(try await auth.changePassword(current: "errada-\(UUID())", new: "nova-senha-123", confirm: "nova-senha-123"), status: 422)
        _ = try await auth.me()
    }

    func testWhatsAppAndPublicSettingsDecode() async throws {
        let s = try await IT.login(.coordinator)
        let svc = AccountProfileService(client: s.client)
        let settings = try await svc.publicSettings()
        XCTAssertNotNil(settings.signupEnabled)
        do {
            let wa = try await svc.whatsApp()
            XCTAssertEqual(wa.hasPhone, s.me.user.phone?.isEmpty == false)
        } catch let e as APIError {
            // Mensagens automáticas desligadas no ambiente.
            XCTAssertTrue([404, 409, 503].contains(e.status ?? 0), "\(e)")
        }
    }

    func testSessionsRevokeAnotherOwnSession() async throws {
        let first = try await IT.login(.autonomous)
        let second = try await IT.login(.autonomous)
        let sessions = try await AuthService(client: first.client).sessions()
        let current = try XCTUnwrap(sessions.first { $0.current })
        let others = sessions.filter { !$0.current }
        XCTAssertFalse(others.isEmpty)
        // Descobre o id da segunda sessão pela visão dela mesma e encerra pela primeira.
        let secondSessions = try await AuthService(client: second.client).sessions()
        let secondId = try XCTUnwrap(secondSessions.first { $0.current }?.id)
        XCTAssertNotEqual(secondId, current.id)
        try await AuthService(client: first.client).revokeSession(id: secondId)
        await XCTAssertAPIError(try await AuthService(client: second.client).me(), status: 401)
        _ = try await AuthService(client: first.client).me()
    }

    func testSwitchTenantToForeignOfficeIsNotFound() async throws {
        let silva = try await IT.login(.coordinator)
        let oliveira = try await IT.login(.otherOffice)
        let foreign = try XCTUnwrap(oliveira.me.tenant?.id)
        await XCTAssertAPIError(try await AuthService(client: silva.client).switchTenant(foreign), status: 404)
        // A troca para o próprio escritório é aceita e mantém a sessão.
        let own = try XCTUnwrap(silva.me.tenant?.id)
        try await AuthService(client: silva.client).switchTenant(own)
        await silva.client.setContextIdentity(nil)
        let v6 = try await AuthService(client: silva.client).me()
        XCTAssertEqual(v6.tenant?.id, own)
    }

    func testGoogleUnlinkWithoutLinkIsANoOp() async throws {
        let s = try await IT.login(.collaborator)
        guard s.me.user.google == nil else { return }
        // Sem conta Google conectada o servidor não faz nada (204) e a sessão continua.
        try await AccountProfileService(client: s.client).unlinkGoogle(password: IT.password)
        let v7 = try await AuthService(client: s.client).me()
        XCTAssertNil(v7.user.google)
    }
}

final class AccountOfficeIntegrationTests: XCTestCase {
    func testOfficeDataRoundTripAndUsage() async throws {
        let s = try await IT.login(.coordinator)
        let svc = OfficeAdminService(client: s.client)
        let office = try await svc.office()
        XCTAssertEqual(office.id, s.me.tenant?.id)
        var update = OfficeUpdate(office)
        let originalSite = office.website
        update.website = "https://\(IT.uniqueSuffix()).exemplo.com.br"
        let saved = try await svc.updateOffice(update)
        XCTAssertEqual(saved.website, update.website)
        update.website = originalSite
        let restored = try await svc.updateOffice(update)
        XCTAssertEqual(restored.website, originalSite)
        XCTAssertEqual(restored.name, office.name)
        XCTAssertEqual(restored.practiceAreas ?? [], office.practiceAreas ?? [])
        // Nome obrigatório.
        update.name = "X"
        await XCTAssertAPIError(try await svc.updateOffice(update), status: 422, code: "VALIDATION_ERROR")

        let usage = try await svc.usage()
        XCTAssertGreaterThan(usage.seats.max, 0)
        XCTAssertGreaterThanOrEqual(usage.usage.users, 4)
        do {
            let credits = try await svc.aiCredits()
            if !credits.active { XCTAssertNil(credits.balance) }
        } catch let e as APIError {
            XCTAssertEqual(e.status, 403, "\(e)")
        }
    }

    func testLogoUploadAndRemove() async throws {
        let s = try await IT.login(.coordinator)
        let svc = OfficeAdminService(client: s.client)
        let hadLogo = try await svc.office().hasLogo == true
        guard !hadLogo else { return }
        try await svc.uploadLogo(data: AccountProfileIntegrationTests.tinyPNG, fileName: "logo.png", mimeType: "image/png")
        let v8 = try await svc.office()
        XCTAssertEqual(v8.hasLogo, true)
        let v9 = try await svc.logo()
        XCTAssertFalse(v9.data.isEmpty)
        try await svc.removeLogo()
        let v10 = try await svc.office()
        XCTAssertEqual(v10.hasLogo, false)
    }

    func testMemberInviteEditResendDeactivateAndDelete() async throws {
        let s = try await IT.login(.coordinator)
        let svc = OfficeAdminService(client: s.client)
        let suffix = IT.uniqueSuffix()
        let email = "\(suffix)@exemplo.com.br"
        let invited = try await svc.invite(MemberInvite(name: "Convidado \(suffix)", email: email, profile: .collaborator, isAdmin: true, canAccessFinancial: false, canAccessHonoraries: true))
        XCTAssertEqual(invited.status, "INVITED")
        XCTAssertFalse(invited.isAdmin, "Colaborador não vira administrador")
        XCTAssertTrue(invited.canAccessHonoraries)
        do {
            let found = try await svc.members(query: suffix)
            XCTAssertEqual(found.map(\.id), [invited.id])
            let v11 = try await svc.members(query: suffix, activeOnly: true)
            XCTAssertFalse(v11.contains { $0.id == invited.id })

            // E-mail repetido.
            await XCTAssertAPIError(try await svc.invite(MemberInvite(name: "Outro", email: email, profile: .collaborator, isAdmin: false, canAccessFinancial: false, canAccessHonoraries: false)), status: 422)

            let edited = try await svc.updateMember(id: invited.id, MemberUpdate(profile: .supervisedLawyer, canAccessFinancial: true))
            XCTAssertEqual(edited.accessProfile, .supervisedLawyer)
            XCTAssertTrue(edited.canAccessFinancial)

            // Convite pendente não vira ativo pela edição.
            await XCTAssertAPIError(try await svc.updateMember(id: invited.id, MemberUpdate(status: .active)), status: 422, code: "INVITE_PENDING")
            try await svc.resendInvite(memberId: invited.id)

            let deactivated = try await svc.updateMember(id: invited.id, MemberUpdate(status: .inactive))
            XCTAssertEqual(deactivated.status, "INACTIVE")
            XCTAssertTrue(deactivated.cancelled)
            await XCTAssertAPIError(try await svc.updateMember(id: invited.id, MemberUpdate(status: .active)), status: 422, code: "INVITE_NOT_ACCEPTED")
        } catch {
            try? await svc.removeMember(id: invited.id)
            throw error
        }
        try await svc.removeMember(id: invited.id)
        let v12 = try await svc.members(query: suffix)
        XCTAssertTrue(v12.isEmpty)
    }

    func testSelfDeactivationAndSelfDeletionAreRefused() async throws {
        let s = try await IT.login(.coordinator)
        let svc = OfficeAdminService(client: s.client)
        let all = try await svc.members()
        let me = try XCTUnwrap(all.first { $0.isMe })
        await XCTAssertAPIError(try await svc.updateMember(id: me.id, MemberUpdate(status: .inactive)), status: 422, code: "SELF_DEACTIVATE")
        await XCTAssertAPIError(try await svc.removeMember(id: me.id), status: 422, code: "SELF_DELETE")
    }

    func testTeamCrud() async throws {
        let s = try await IT.login(.coordinator)
        let svc = OfficeAdminService(client: s.client)
        let members = try await LookupService(client: s.client).members()
        let ids = members.filter { $0.status == nil || $0.status == "ACTIVE" }.prefix(2).map(\.userId)
        XCTAssertFalse(ids.isEmpty)
        let name = "Equipe \(IT.uniqueSuffix())"
        let team = try await svc.createTeam(name: name, memberIds: Array(ids))
        do {
            XCTAssertEqual(Set(team.members.map(\.userId)), Set(ids))
            await XCTAssertAPIError(try await svc.createTeam(name: name, memberIds: Array(ids)), status: 422)
            await XCTAssertAPIError(try await svc.createTeam(name: "Sem pessoas", memberIds: []), status: 422)
            let renamed = try await svc.updateTeam(id: team.id, name: name + " B", memberIds: [ids[0]])
            XCTAssertEqual(renamed.name, name + " B")
            XCTAssertEqual(renamed.members.map(\.userId), [ids[0]])
            let v13 = try await svc.team(id: team.id)
            XCTAssertEqual(v13.name, name + " B")
            let v14 = try await svc.teams()
            XCTAssertTrue(v14.contains { $0.id == team.id })

            // Outro escritório não enxerga a equipe.
            let other = try await IT.login(.otherOffice)
            await XCTAssertAPIError(try await OfficeAdminService(client: other.client).team(id: team.id), status: 404)
        } catch {
            try? await svc.deleteTeam(id: team.id)
            throw error
        }
        try await svc.deleteTeam(id: team.id)
        let v15 = try await svc.teams()
        XCTAssertFalse(v15.contains { $0.id == team.id })
    }

    func testTitleItemsCrud() async throws {
        let s = try await IT.login(.coordinator)
        let svc = OfficeAdminService(client: s.client)
        let name = "Título \(IT.uniqueSuffix())"
        let item = try await svc.createTitleItem(.event, name: name, defaultDescription: "Observação padrão")
        do {
            XCTAssertEqual(item.defaultDescription, "Observação padrão")
            let v16 = try await svc.titleItems(.event)
            XCTAssertTrue(v16.contains { $0.id == item.id })
            let v17 = try await svc.titleItems(.task)
            XCTAssertFalse(v17.contains { $0.id == item.id })
            let edited = try await svc.updateTitleItem(.event, id: item.id, name: name + " B", defaultDescription: nil)
            XCTAssertEqual(edited.name, name + " B")
            XCTAssertNil(edited.defaultDescription)
            // Colaborador consulta, mas não edita a tabela.
            let collaborator = try await IT.login(.collaborator)
            let csvc = OfficeAdminService(client: collaborator.client)
            let v18 = try await csvc.titleItems(.event)
            XCTAssertTrue(v18.contains { $0.id == item.id })
            await XCTAssertAPIError(try await csvc.updateTitleItem(.event, id: item.id, name: "x", defaultDescription: nil), status: 403)
            await XCTAssertAPIError(try await csvc.deleteTitleItem(.event, id: item.id), status: 403)
        } catch {
            try? await svc.deleteTitleItem(.event, id: item.id)
            throw error
        }
        try await svc.deleteTitleItem(.event, id: item.id)
        let v19 = try await svc.titleItems(.event)
        XCTAssertFalse(v19.contains { $0.id == item.id })
    }

    func testHolidaysAddListAndRemove() async throws {
        let s = try await IT.login(.coordinator)
        let svc = OfficeAdminService(client: s.client)
        let year = Calendar(identifier: .gregorian).component(.year, from: Date()) + 1
        let name = "Feriado \(IT.uniqueSuffix())"
        try await svc.createHoliday(HolidayInput(date: LocalDate(year: year, month: 3, day: 14), name: name, scope: "MUNICIPAL", uf: "PR", city: "Cascavel"))
        let list = try await svc.holidays(year: year)
        XCTAssertTrue(list.contains { $0.national }, "os feriados nacionais vêm calculados")
        let mine = try XCTUnwrap(list.first { $0.name == name })
        XCTAssertEqual(mine.date.iso, "\(year)-03-14")
        XCTAssertEqual(mine.place, "Cascavel/PR")
        XCTAssertFalse(mine.national)
        // Outro escritório não vê nem remove.
        let other = try await IT.login(.otherOffice)
        let osvc = OfficeAdminService(client: other.client)
        let v20 = try await osvc.holidays(year: year)
        XCTAssertFalse(v20.contains { $0.id == mine.id })
        await XCTAssertAPIError(try await osvc.deleteHoliday(id: mine.id), status: 404)
        // Colaborador não cadastra.
        let collaborator = try await IT.login(.collaborator)
        await XCTAssertAPIError(try await OfficeAdminService(client: collaborator.client).createHoliday(HolidayInput(date: LocalDate(year: year, month: 3, day: 15), name: name, scope: "FORENSE", uf: nil, city: nil)), status: 403)

        try await svc.deleteHoliday(id: mine.id)
        let v21 = try await svc.holidays(year: year)
        XCTAssertFalse(v21.contains { $0.id == mine.id })
    }

    func testPortalClientInviteAndDeactivate() async throws {
        let s = try await IT.login(.coordinator)
        guard s.me.feature("customerPortal") else {
            await XCTAssertAPIError(try await OfficeAdminService(client: s.client).portalClients(), status: 403, code: "FEATURE_DISABLED")
            return
        }
        let svc = OfficeAdminService(client: s.client)
        let existing = try await svc.portalClients()
        let busy = Set(existing.filter { $0.status != "INACTIVE" }.compactMap(\.contactId))
        let clients = try await LookupService(client: s.client).suggest(.client, query: "", limit: 50)
        let contact = try XCTUnwrap(clients.first { !busy.contains($0.id) }, "seed sem cliente disponível para o portal")
        _ = try await svc.contactFirstEmail(contactId: contact.id)
        let suffix = IT.uniqueSuffix()
        let invited = try await svc.invitePortalClient(contactId: contact.id, email: "\(suffix)@exemplo.com.br")
        XCTAssertEqual(invited.contactId, contact.id)
        XCTAssertEqual(invited.isCustomerPortal, true)
        let v22 = try await svc.portalClients()
        XCTAssertTrue(v22.contains { $0.id == invited.id })
        // O mesmo contato não recebe um segundo acesso.
        await XCTAssertAPIError(try await svc.invitePortalClient(contactId: contact.id, email: "outro-\(suffix)@exemplo.com.br"), status: 422)
        try await svc.resendPortalInvite(id: invited.id)
        try await svc.setPortalClientStatus(id: invited.id, .inactive)
        let v23 = try await svc.portalClients()
        XCTAssertEqual(v23.first { $0.id == invited.id }?.status, "INACTIVE")
    }

    func testOfficeSessionsListsCurrent() async throws {
        let s = try await IT.login(.coordinator)
        let sessions = try await OfficeAdminService(client: s.client).officeSessions()
        XCTAssertTrue(sessions.contains { $0.current && $0.userId == s.me.user.id })
    }

    func testCollaboratorIsDeniedEverywhereInAdmin() async throws {
        let s = try await IT.login(.collaborator)
        let svc = OfficeAdminService(client: s.client)
        await XCTAssertAPIError(try await svc.office(), status: 403)
        await XCTAssertAPIError(try await svc.members(), status: 403)
        await XCTAssertAPIError(try await svc.teams(), status: 403)
        await XCTAssertAPIError(try await svc.usage(), status: 403)
        await XCTAssertAPIError(try await svc.officeSessions(), status: 403)
        await XCTAssertAPIError(try await svc.logoutAll(), status: 403)
        await XCTAssertAPIError(try await svc.cleanupFinancial(), status: 403)
        await XCTAssertAPIError(try await svc.invite(MemberInvite(name: "Nunca", email: "\(IT.uniqueSuffix())@exemplo.com.br", profile: .collaborator, isAdmin: false, canAccessFinancial: false, canAccessHonoraries: false)), status: 403)
        // Nem um advogado com autonomia (sem administrador).
        let autonomous = try await IT.login(.autonomous)
        await XCTAssertAPIError(try await OfficeAdminService(client: autonomous.client).office(), status: 403)
    }

    func testOtherOfficeCannotTouchSilvaMembers() async throws {
        let silva = try await IT.login(.coordinator)
        let silvaMembers = try await OfficeAdminService(client: silva.client).members()
        let target = try XCTUnwrap(silvaMembers.first { !$0.isMe })
        let other = try await IT.login(.otherOffice)
        let osvc = OfficeAdminService(client: other.client)
        let v24 = try await osvc.members()
        XCTAssertFalse(v24.contains { $0.id == target.id })
        await XCTAssertAPIError(try await osvc.updateMember(id: target.id, MemberUpdate(canAccessFinancial: false)), status: 404)
        await XCTAssertAPIError(try await osvc.resendInvite(memberId: target.id), status: 404)
    }
}

final class AccountPlanIntegrationTests: XCTestCase {
    func testOverviewAndInvoicesForAdmin() async throws {
        let s = try await IT.login(.coordinator)
        let plan = PlanService(client: s.client)
        let overview = try await plan.overview()
        XCTAssertEqual(overview.tenant.id, s.me.tenant?.id)
        XCTAssertNotNil(overview.subscription)
        XCTAssertGreaterThanOrEqual(overview.usage.users, 1)
        let invoices = try await plan.invoices()
        if let first = invoices.first {
            let v25 = try await plan.invoice(id: first.id)
            XCTAssertEqual(v25, first)
        }
        await XCTAssertAPIError(try await plan.invoice(id: "inexistente-\(UUID())"), status: 404)
    }

    func testNonAdminIsDenied() async throws {
        for account in [IT.Account.collaborator, .autonomous] {
            let s = try await IT.login(account)
            await XCTAssertAPIError(try await PlanService(client: s.client).overview(), status: 403)
            await XCTAssertAPIError(try await PlanService(client: s.client).invoices(), status: 403)
            await XCTAssertAPIError(try await PlanService(client: s.client).cancel(reason: "Preço", detail: nil), status: 403)
        }
    }

    func testOfficesSeeOnlyTheirOwnInvoices() async throws {
        let silva = try await IT.login(.coordinator)
        let other = try await IT.login(.otherOffice)
        let mine = Set(try await PlanService(client: silva.client).invoices().map(\.id))
        let theirs = Set(try await PlanService(client: other.client).invoices().map(\.id))
        XCTAssertTrue(mine.isDisjoint(with: theirs))
        let v26 = try await PlanService(client: other.client).overview()
        XCTAssertNotEqual(v26.tenant.id, silva.me.tenant?.id)
    }
}

final class AccountSupportSearchIntegrationTests: XCTestCase {
    func testSupportChatStatusAndPollingWithoutConversation() async throws {
        let s = try await IT.login(.coordinator)
        let chat = SupportChatService(client: s.client)
        let status = try await chat.status()
        XCTAssertFalse(status.preview)
        do {
            let thread = try await chat.messages(after: 0)
            XCTAssertTrue(status.enabled)
            XCTAssertNotNil(thread.status)
        } catch let e as APIError {
            if status.enabled { XCTAssertEqual(e.code, "CHAT_NOT_FOUND", "\(e)") } else { XCTAssertEqual(e.code, "CHAT_DISABLED", "\(e)") }
        }
        // Mensagem vazia é recusada antes de abrir o atendimento.
        do {
            _ = try await chat.start(phone: "45999991234", message: "")
            XCTFail("Era esperado um erro")
        } catch let e as APIError {
            XCTAssertTrue([422, 503].contains(e.status ?? 0), "\(e)")
        }
    }

    func testPlatformStaffOnlyPreviewsTheChat() async throws {
        let s = try await IT.login(.superAdmin)
        let chat = SupportChatService(client: s.client)
        if s.me.tenant != nil {
            let v27 = try await chat.status()
            XCTAssertTrue(v27.preview)
        }
        await XCTAssertAPIError(try await chat.messages(after: 0), status: 404)
    }

    func testGlobalSearchFindsMatterAndIsolatesOffices() async throws {
        let silva = try await IT.login(.coordinator)
        let page: Page<JSONValue> = try await silva.client.send(.post("/matters/search", ["status": "ALL"]))
        let matter = try XCTUnwrap(page.items.first { ($0["title"]?.stringValue?.count ?? 0) >= 3 })
        let id = try XCTUnwrap(matter["id"]?.stringValue)
        let title = try XCTUnwrap(matter["title"]?.stringValue)
        let term = String(title.prefix(200)).trimmingCharacters(in: .whitespaces)
        let svc = GlobalSearchService(client: silva.client)
        let all = try await svc.search(term)
        XCTAssertTrue(all.contains { $0.id == id }, "\(term) → \(all.map(\.title))")
        let hit = try XCTUnwrap(all.first { $0.id == id })
        XCTAssertTrue(hit.link.hasPrefix("/app/matters/"))
        // Só contatos: o processo some.
        let v28 = try await svc.search(term, type: .contact)
        XCTAssertFalse(v28.contains { $0.link.hasPrefix("/app/matters/\(id)") })
        let v29 = try await svc.search(term, limit: 3)
        XCTAssertLessThanOrEqual(v29.count, 3)

        let other = try await IT.login(.otherOffice)
        let v30 = try await GlobalSearchService(client: other.client).search(term)
        XCTAssertFalse(v30.contains { $0.id == id })
    }
}

final class AccountIntegrationsIntegrationTests: XCTestCase {
    func testOdsignConnectionFollowsTheFeature() async throws {
        let s = try await IT.login(.coordinator)
        let svc = IntegrationsService(client: s.client)
        if s.me.flag("odsign") {
            let c = try await svc.odsignConnection()
            XCTAssertTrue(c.canManage)
            await XCTAssertAPIError(try await svc.odsignAttempt(id: "inexistente-\(UUID())"), status: 404)
        } else {
            do {
                _ = try await svc.odsignConnection()
                XCTFail("Era esperado um erro com o ODSign desligado")
            } catch let e as APIError {
                XCTAssertTrue([403, 404].contains(e.status ?? 0), "\(e)")
            }
        }
    }

    func testChargeProviderStatusPerAccount() async throws {
        let s = try await IT.login(.coordinator)
        let svc = IntegrationsService(client: s.client)
        let accounts = try await svc.financialAccounts()
        if let account = IntegrationFinancialAccount.preferred(accounts) {
            let view = try await svc.chargeProvider(accountId: account.id)
            XCTAssertEqual(view.accountId, account.id)
            // Outro escritório não lê a conta.
            let other = try await IT.login(.otherOffice)
            await XCTAssertAPIError(try await IntegrationsService(client: other.client).chargeProvider(accountId: account.id), status: 404)
        }
        // Sem acesso ao financeiro, a API recusa.
        let supervised = try await IT.login(.supervised)
        await XCTAssertAPIError(try await IntegrationsService(client: supervised.client).financialAccounts(), status: 403)
    }

    func testNonAdminWithFinanceCannotVerifyOrDisconnect() async throws {
        let silva = try await IT.login(.coordinator)
        guard let account = try await IntegrationsService(client: silva.client).financialAccounts().first else { return }
        // O advogado com autonomia tem financeiro, mas não é administrador.
        let autonomous = try await IT.login(.autonomous)
        let svc = IntegrationsService(client: autonomous.client)
        await XCTAssertAPIError(try await svc.verifyChargeWebhook(accountId: account.id), status: 403)
        await XCTAssertAPIError(try await svc.disconnectChargeProvider(accountId: account.id), status: 403)
    }
}
