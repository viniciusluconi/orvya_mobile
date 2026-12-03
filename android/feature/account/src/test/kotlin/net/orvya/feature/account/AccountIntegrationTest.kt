package net.orvya.feature.account

import java.time.LocalDate
import java.util.Base64
import java.util.UUID
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import net.orvya.feature.account.data.AccountDeletionService
import net.orvya.feature.account.data.AccountProfileService
import net.orvya.feature.account.data.GlobalSearchService
import net.orvya.feature.account.data.GlobalSearchType
import net.orvya.feature.account.data.IntegrationFinancialAccount
import net.orvya.feature.account.data.IntegrationsService
import net.orvya.feature.account.data.MemberInvite
import net.orvya.feature.account.data.MemberStatus
import net.orvya.feature.account.data.MemberUpdate
import net.orvya.feature.account.data.NotificationPreferences
import net.orvya.feature.account.data.OfficeAdminService
import net.orvya.feature.account.data.OfficeUpdate
import net.orvya.feature.account.data.PlanService
import net.orvya.feature.account.data.SupportChatService
import net.orvya.feature.account.data.TitleItemType
import net.orvya.kit.AccessProfile
import net.orvya.kit.ApiError
import net.orvya.kit.AuthService
import net.orvya.kit.Endpoint
import net.orvya.kit.LookupService
import net.orvya.kit.Page
import net.orvya.kit.SaoPaulo
import net.orvya.kit.SuggestType
import net.orvya.kit.get
import net.orvya.kit.iso
import net.orvya.kit.jsonObjectOf
import net.orvya.kit.stringValue
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test

/**
 * Porte de `AccountIntegrationTests.swift`: Meu perfil, Configurações do escritório, Plano de uso, chat de suporte, pesquisa
 * global, integrações e a prévia da exclusão da conta, contra o backend real com o seed sintético. Cada teste cria e desfaz
 * os próprios dados; nenhum troca senha, exclui conta, encerra sessões de outras pessoas ou faz limpezas irreversíveis.
 */
class AccountProfileIntegrationTest {
    companion object {
        /** PNG 1×1 válido (o servidor confere o tipo do arquivo). */
        val tinyPNG: ByteArray = Base64.getDecoder().decode("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==")
    }

    @Test
    fun profileNicknameRoundTrip() = runBlocking<Unit> {
        val s = IT.login(IT.Account.SUPERVISED)
        val svc = AccountProfileService(s.client)
        val before = svc.profile()
        assertEquals(IT.Account.SUPERVISED.email, before.email)
        val nick = "Apelido ${IT.uniqueSuffix()}".take(60)
        try {
            val saved = svc.updateProfile(before.name, nick)
            // O backend padroniza a capitalização de nomes próprios ("android-it" vira "Android-it").
            assertEquals(nick.lowercase(), saved.nickname?.lowercase())
            assertEquals(saved.nickname, AuthService(s.client).me().user.nickname)
        } finally {
            val restored = svc.updateProfile(before.name, before.nickname)
            assertEquals(before.nickname, restored.nickname)
        }
        // Validação do servidor: nome curto demais.
        assertApiError(422, "VALIDATION_ERROR") { svc.updateProfile("A", null) }
    }

    @Test
    fun photoUploadReadAndRemove() = runBlocking<Unit> {
        val s = IT.login(IT.Account.AUTONOMOUS)
        val svc = AccountProfileService(s.client)
        assumeTrue("a conta já tem foto: o teste não mexe nela", !svc.profile().hasPhoto)
        svc.uploadPhoto(tinyPNG, "foto.png", "image/png")
        try {
            assertTrue(svc.profile().hasPhoto)
            assertTrue(svc.photo().data.isNotEmpty())
            // Outro membro do mesmo escritório vê o avatar.
            val colleague = IT.login(IT.Account.COORDINATOR)
            assertTrue(AccountProfileService(colleague.client).userPhoto(s.me.user.id).data.isNotEmpty())
            // E a decodificação usada pelo avatar do app aceita o arquivo baixado.
            assertTrue(AccountImages_isImage(svc.photo().data))
        } finally {
            svc.removePhoto()
        }
        assertFalse(svc.profile().hasPhoto)
        assertApiError(404) { svc.photo() }
        // Arquivo que não é imagem.
        assertApiError(422) { svc.uploadPhoto("texto".toByteArray(), "a.txt", "text/plain") }
    }

    /** Assinatura PNG/JPEG/WEBP (o `BitmapFactory` não roda na JVM dos testes). */
    private fun AccountImages_isImage(data: ByteArray): Boolean =
        data.size > 8 && ((data[0] == 0x89.toByte() && data[1] == 'P'.code.toByte()) || (data[0] == 0xFF.toByte() && data[1] == 0xD8.toByte()) ||
            String(data.copyOf(12), Charsets.ISO_8859_1).contains("WEBP"))

    @Test
    fun preferencesTimezoneAndNotificationsMerge() = runBlocking<Unit> {
        val s = IT.login(IT.Account.COLLABORATOR)
        val svc = AccountProfileService(s.client)
        val before = svc.preferences()
        val originalTz = before.timezone ?: "America/Sao_Paulo"
        val newTz = if (originalTz == "America/Manaus") "America/Recife" else "America/Manaus"
        val row = NotificationPreferences.rows(odsign = false).first { it.id == "tasks" }
        val wasOn = NotificationPreferences(before.notificationPrefs).pushOn(row)
        try {
            assertEquals(newTz, svc.updatePreferences(timezone = newTz).timezone)
            assertEquals(newTz, AuthService(s.client).me().preferences?.timezone)
            assertApiError(422) { svc.updatePreferences(timezone = "Lua/Base") }

            // A coluna Celular grava `push` sem apagar o resto (mescla no servidor).
            val prefs = NotificationPreferences(before.notificationPrefs)
            prefs.setPush(!wasOn, row)
            val merged = svc.updatePreferences(notificationPrefs = JsonObject(mapOf("push" to (prefs.raw["push"] ?: JsonObject(emptyMap())))))
            assertEquals(!wasOn, NotificationPreferences(merged.notificationPrefs).pushOn(row))
            assertEquals(before.notificationPrefs["email"], merged.notificationPrefs["email"])
        } finally {
            val back = NotificationPreferences(svc.preferences().notificationPrefs)
            back.setPush(wasOn, row)
            svc.updatePreferences(timezone = originalTz, notificationPrefs = JsonObject(mapOf("push" to (back.raw["push"] ?: JsonObject(emptyMap())))))
        }
        assertEquals(originalTz, svc.preferences().timezone)
    }

    @Test
    fun privacyToggleAndRestore() = runBlocking<Unit> {
        val s = IT.login(IT.Account.AUTONOMOUS)
        val svc = AccountProfileService(s.client)
        val before = svc.privacy()
        try {
            val flipped = svc.updatePrivacy(!before.adMeasurementOptOut)
            assertEquals(!before.adMeasurementOptOut, flipped.adMeasurementOptOut)
            if (flipped.adMeasurementOptOut) assertNotNull(flipped.since)
        } finally {
            assertEquals(before.adMeasurementOptOut, svc.updatePrivacy(before.adMeasurementOptOut).adMeasurementOptOut)
        }
    }

    @Test
    fun phoneAndPasswordValidationWithoutChangingCredentials() = runBlocking<Unit> {
        val s = IT.login(IT.Account.SUPERVISED)
        val auth = AuthService(s.client)
        assertApiError(422) { auth.updatePhone("123") }
        // Senha atual errada: nada muda e as outras sessões continuam.
        assertApiError(422) { auth.changePassword("errada-${UUID.randomUUID()}", "nova-senha-123", "nova-senha-123") }
        auth.me()
        Unit
    }

    @Test
    fun whatsAppAndPublicSettingsDecode() = runBlocking<Unit> {
        val s = IT.login(IT.Account.COORDINATOR)
        val svc = AccountProfileService(s.client)
        assertNotNull(svc.publicSettings().signupEnabled)
        try {
            val wa = svc.whatsApp()
            assertEquals(s.me.user.phone?.isNotEmpty() == true, wa.hasPhone)
        } catch (e: ApiError) {
            // Mensagens automáticas desligadas no ambiente.
            assertTrue("$e ${e.code}", e.status in listOf(404, 409, 503))
        }
    }

    @Test
    fun sessionsRevokeAnotherOwnSession() = runBlocking<Unit> {
        // As duas sessões são deste teste: só a segunda, aberta aqui, é encerrada.
        val first = IT.login(IT.Account.AUTONOMOUS)
        val second = IT.freshLogin(IT.Account.AUTONOMOUS)
        val current = AuthService(first.client).sessions().first { it.current }
        val secondId = AuthService(second.client).sessions().first { it.current }.id
        assertNotEquals(current.id, secondId)
        AuthService(first.client).revokeSession(secondId)
        assertApiError(401) { AuthService(second.client).me() }
        AuthService(first.client).me()
        Unit
    }

    @Test
    fun switchTenantToForeignOfficeIsNotFound() = runBlocking<Unit> {
        val silva = IT.login(IT.Account.COORDINATOR)
        val oliveira = IT.login(IT.Account.OTHER_OFFICE)
        val foreign = oliveira.me.tenant!!.id
        assertApiError(404) { AuthService(silva.client).switchTenant(foreign) }
        // A troca para o próprio escritório é aceita e mantém a sessão.
        val own = silva.me.tenant!!.id
        AuthService(silva.client).switchTenant(own)
        silva.client.setContextIdentity(null)
        val me = AuthService(silva.client).me()
        // A sessão é compartilhada com os outros testes: reaplica a identidade.
        silva.client.setContextIdentity(me.contextIdentity)
        assertEquals(own, me.tenant?.id)
    }

    @Test
    fun googleUnlinkWithoutLinkIsANoOp() = runBlocking<Unit> {
        val s = IT.login(IT.Account.COLLABORATOR)
        assumeTrue("a conta tem Google conectado", s.me.user.google == null)
        // Sem conta Google conectada o servidor não faz nada (204) e a sessão continua.
        AccountProfileService(s.client).unlinkGoogle(IT.password)
        assertNull(AuthService(s.client).me().user.google)
    }

    @Test
    fun appleUnlinkWithWrongPasswordIsRefused() = runBlocking<Unit> {
        val s = IT.login(IT.Account.COLLABORATOR)
        val e = apiErrorOf { AccountProfileService(s.client).unlinkApple("errada-${UUID.randomUUID()}") }
        // Sem vínculo, o servidor pode responder 204 (nada a fazer); com senha errada e vínculo, recusa o campo.
        if (e != null) assertTrue("${e.status} ${e.code}", e.status in listOf(422, 429))
        AuthService(s.client).me()
        Unit
    }

    @Test
    fun accountDeletionPreviewDecodes() = runBlocking<Unit> {
        // Só a prévia (GET): a conta de demonstração nunca é excluída.
        for (account in listOf(IT.Account.COORDINATOR, IT.Account.COLLABORATOR)) {
            val s = IT.login(account)
            val p = AccountDeletionService(s.client).preview()
            assertTrue(p.mode, p.mode in listOf("IMMEDIATE", "REQUEST", "BLOCKED"))
            if (p.isBlocked) assertTrue("bloqueio sem motivo", p.reasons.isNotEmpty())
            if (p.mode == "REQUEST") assertTrue(p.ownedOffices.isNotEmpty())
        }
        // Confirmação errada não exclui nada.
        val s = IT.login(IT.Account.COLLABORATOR)
        val p = AccountDeletionService(s.client).preview()
        if (!p.isBlocked) {
            assertApiError(422) {
                AccountDeletionService(s.client).execute(
                    password = if (p.requiresPassword) "errada-${UUID.randomUUID()}" else null,
                    confirmEmail = if (p.requiresPassword) null else "outra-${UUID.randomUUID()}@exemplo.com.br",
                    reason = null,
                )
            }
        }
        AuthService(s.client).me()
        Unit
    }
}

class AccountOfficeIntegrationTest {
    @Test
    fun officeDataRoundTripAndUsage() = runBlocking<Unit> {
        val s = IT.login(IT.Account.COORDINATOR)
        val svc = OfficeAdminService(s.client)
        val office = svc.office()
        assertEquals(s.me.tenant?.id, office.id)
        val update = OfficeUpdate.of(office)
        try {
            val site = "https://${IT.uniqueSuffix()}.exemplo.com.br"
            assertEquals(site, svc.updateOffice(update.copy(website = site)).website)
        } finally {
            val restored = svc.updateOffice(update)
            assertEquals(office.website, restored.website)
            assertEquals(office.name, restored.name)
            assertEquals(office.practiceAreas ?: emptyList<String>(), restored.practiceAreas ?: emptyList<String>())
        }
        // Nome obrigatório.
        assertApiError(422, "VALIDATION_ERROR") { svc.updateOffice(update.copy(name = "X")) }

        val usage = svc.usage()
        assertTrue(usage.seats.max > 0)
        assertTrue(usage.usage.users >= 4)
        try {
            val credits = svc.aiCredits()
            if (!credits.active) assertNull(credits.balance)
        } catch (e: ApiError) {
            assertEquals("${e.code}", 403, e.status)
        }
        if (s.me.flag("aiAnalysisSetup")) svc.aiSettings()
        Unit
    }

    @Test
    fun logoUploadAndRemove() = runBlocking<Unit> {
        val s = IT.login(IT.Account.COORDINATOR)
        val svc = OfficeAdminService(s.client)
        assumeTrue("o escritório já tem logotipo: o teste não mexe nele", svc.office().hasLogo != true)
        svc.uploadLogo(AccountProfileIntegrationTest.tinyPNG, "logo.png", "image/png")
        try {
            assertEquals(true, svc.office().hasLogo)
            assertTrue(svc.logo().data.isNotEmpty())
        } finally {
            svc.removeLogo()
        }
        assertEquals(false, svc.office().hasLogo)
    }

    @Test
    fun memberInviteEditResendDeactivateAndDelete() = runBlocking<Unit> {
        val s = IT.login(IT.Account.COORDINATOR)
        val svc = OfficeAdminService(s.client)
        val suffix = IT.uniqueSuffix()
        val email = "$suffix@exemplo.com.br"
        val invited = svc.invite(MemberInvite.of("Convidado $suffix", email, AccessProfile.COLLABORATOR, true, false, true))
        try {
            assertEquals("INVITED", invited.status)
            assertFalse("Colaborador não vira administrador", invited.isAdmin)
            assertTrue(invited.canAccessHonoraries)
            assertEquals(listOf(invited.id), svc.members(suffix).map { it.id })
            assertFalse(svc.members(suffix, activeOnly = true).any { it.id == invited.id })

            // E-mail repetido.
            assertApiError(422) { svc.invite(MemberInvite.of("Outro", email, AccessProfile.COLLABORATOR, false, false, false)) }

            val edited = svc.updateMember(invited.id, MemberUpdate.of(profile = AccessProfile.SUPERVISED_LAWYER, canAccessFinancial = true))
            assertEquals(AccessProfile.SUPERVISED_LAWYER, edited.accessProfile)
            assertTrue(edited.canAccessFinancial)

            // Convite pendente não vira ativo pela edição.
            assertApiError(422, "INVITE_PENDING") { svc.updateMember(invited.id, MemberUpdate.of(status = MemberStatus.ACTIVE)) }
            svc.resendInvite(invited.id)

            val deactivated = svc.updateMember(invited.id, MemberUpdate.of(status = MemberStatus.INACTIVE))
            assertEquals("INACTIVE", deactivated.status)
            assertTrue(deactivated.cancelled)
            assertTrue(deactivated.canResend)
            assertFalse(deactivated.canReactivate)
            assertApiError(422, "INVITE_NOT_ACCEPTED") { svc.updateMember(invited.id, MemberUpdate.of(status = MemberStatus.ACTIVE)) }
        } finally {
            runCatching { svc.removeMember(invited.id) }
        }
        assertTrue(svc.members(suffix).isEmpty())
    }

    @Test
    fun selfDeactivationAndSelfDeletionAreRefused() = runBlocking<Unit> {
        val s = IT.login(IT.Account.COORDINATOR)
        val svc = OfficeAdminService(s.client)
        val me = svc.members().first { it.isMe }
        assertFalse(me.canDeactivate)
        assertFalse(me.canDelete)
        assertApiError(422, "SELF_DEACTIVATE") { svc.updateMember(me.id, MemberUpdate.of(status = MemberStatus.INACTIVE)) }
        assertApiError(422, "SELF_DELETE") { svc.removeMember(me.id) }
    }

    @Test
    fun teamCrud() = runBlocking<Unit> {
        val s = IT.login(IT.Account.COORDINATOR)
        val svc = OfficeAdminService(s.client)
        val ids = LookupService(s.client).members().filter { it.status == null || it.status == "ACTIVE" }.take(2).map { it.userId }
        assertTrue(ids.isNotEmpty())
        val name = "Equipe ${IT.uniqueSuffix()}"
        val team = svc.createTeam(name, ids)
        try {
            assertEquals(ids.toSet(), team.members.map { it.userId }.toSet())
            assertApiError(422) { svc.createTeam(name, ids) }
            assertApiError(422) { svc.createTeam("Sem pessoas", emptyList()) }
            val renamed = svc.updateTeam(team.id, "$name B", listOf(ids[0]))
            assertEquals("$name B", renamed.name)
            assertEquals(listOf(ids[0]), renamed.members.map { it.userId })
            assertEquals("$name B", svc.team(team.id).name)
            assertTrue(svc.teams().any { it.id == team.id })
            // Outro escritório não enxerga a equipe.
            val other = IT.login(IT.Account.OTHER_OFFICE)
            assertApiError(404) { OfficeAdminService(other.client).team(team.id) }
        } finally {
            runCatching { svc.deleteTeam(team.id) }
        }
        assertFalse(svc.teams().any { it.id == team.id })
    }

    @Test
    fun titleItemsCrud() = runBlocking<Unit> {
        val s = IT.login(IT.Account.COORDINATOR)
        val svc = OfficeAdminService(s.client)
        val name = "Título ${IT.uniqueSuffix()}"
        val item = svc.createTitleItem(TitleItemType.EVENT, name, "Observação padrão")
        try {
            assertEquals("Observação padrão", item.defaultDescription)
            assertTrue(svc.titleItems(TitleItemType.EVENT).any { it.id == item.id })
            assertFalse(svc.titleItems(TitleItemType.TASK).any { it.id == item.id })
            val edited = svc.updateTitleItem(TitleItemType.EVENT, item.id, "$name B", null)
            assertEquals("$name B", edited.name)
            assertNull(edited.defaultDescription)
            // Colaborador consulta, mas não edita a tabela.
            val collaborator = IT.login(IT.Account.COLLABORATOR)
            val csvc = OfficeAdminService(collaborator.client)
            assertTrue(csvc.titleItems(TitleItemType.EVENT).any { it.id == item.id })
            assertApiError(403) { csvc.updateTitleItem(TitleItemType.EVENT, item.id, "x", null) }
            assertApiError(403) { csvc.deleteTitleItem(TitleItemType.EVENT, item.id) }
        } finally {
            runCatching { svc.deleteTitleItem(TitleItemType.EVENT, item.id) }
        }
        assertFalse(svc.titleItems(TitleItemType.EVENT).any { it.id == item.id })
    }

    @Test
    fun holidaysAddListAndRemove() = runBlocking<Unit> {
        val s = IT.login(IT.Account.COORDINATOR)
        val svc = OfficeAdminService(s.client)
        val year = LocalDate.now(SaoPaulo).year + 1
        val name = "Feriado ${IT.uniqueSuffix()}"
        svc.createHoliday(LocalDate.of(year, 3, 14), name, "MUNICIPAL", "PR", "Cascavel")
        val list = svc.holidays(year)
        val mine = list.firstOrNull { it.name == name }
        try {
            assertTrue("os feriados nacionais vêm calculados", list.any { it.national })
            assertNotNull(mine)
            assertEquals("$year-03-14", mine!!.date?.iso)
            assertEquals("Cascavel/PR", mine.place)
            assertFalse(mine.national)
            // Outro escritório não vê nem remove.
            val osvc = OfficeAdminService(IT.login(IT.Account.OTHER_OFFICE).client)
            assertFalse(osvc.holidays(year).any { it.id == mine.id })
            assertApiError(404) { osvc.deleteHoliday(mine.id) }
            // Colaborador não cadastra.
            val csvc = OfficeAdminService(IT.login(IT.Account.COLLABORATOR).client)
            assertApiError(403) { csvc.createHoliday(LocalDate.of(year, 3, 15), name, "FORENSE", null, null) }
        } finally {
            mine?.let { runCatching { svc.deleteHoliday(it.id) } }
        }
        assertFalse(svc.holidays(year).any { it.name == name })
    }

    @Test
    fun portalClientInviteAndDeactivate() = runBlocking<Unit> {
        val s = IT.login(IT.Account.COORDINATOR)
        val svc = OfficeAdminService(s.client)
        if (!s.me.feature("customerPortal")) {
            assertApiError(403, "FEATURE_DISABLED") { svc.portalClients() }
            return@runBlocking
        }
        val busy = svc.portalClients().filter { it.status != "INACTIVE" }.mapNotNull { it.contactId }.toSet()
        val contact = LookupService(s.client).suggest(SuggestType.CLIENT, "", 50).firstOrNull { it.id !in busy }
        assumeTrue("seed sem cliente disponível para o portal", contact != null)
        svc.contactFirstEmail(contact!!.id)
        val suffix = IT.uniqueSuffix()
        val invited = svc.invitePortalClient(contact.id, "$suffix@exemplo.com.br")
        try {
            assertEquals(contact.id, invited.contactId)
            assertEquals(true, invited.isCustomerPortal)
            assertTrue(svc.portalClients().any { it.id == invited.id })
            // O mesmo contato não recebe um segundo acesso.
            assertApiError(422) { svc.invitePortalClient(contact.id, "outro-$suffix@exemplo.com.br") }
            svc.resendPortalInvite(invited.id)
        } finally {
            // O acesso de teste fica desativado (a API do portal não tem exclusão).
            svc.setPortalClientStatus(invited.id, MemberStatus.INACTIVE)
        }
        assertEquals("INACTIVE", svc.portalClients().firstOrNull { it.id == invited.id }?.status)
    }

    @Test
    fun officeSessionsListsCurrent() = runBlocking<Unit> {
        val s = IT.login(IT.Account.COORDINATOR)
        assertTrue(OfficeAdminService(s.client).officeSessions().any { it.current && it.userId == s.me.user.id })
    }

    @Test
    fun collaboratorIsDeniedEverywhereInAdmin() = runBlocking<Unit> {
        val s = IT.login(IT.Account.COLLABORATOR)
        val svc = OfficeAdminService(s.client)
        assertApiError(403) { svc.office() }
        assertApiError(403) { svc.members() }
        assertApiError(403) { svc.teams() }
        assertApiError(403) { svc.usage() }
        assertApiError(403) { svc.officeSessions() }
        assertApiError(403) { svc.logoutAll() }
        assertApiError(403) { svc.cleanupFinancial() }
        assertApiError(403) { svc.invite(MemberInvite.of("Nunca", "${IT.uniqueSuffix()}@exemplo.com.br", AccessProfile.COLLABORATOR, false, false, false)) }
        // Nem um advogado com autonomia (sem administrador).
        assertApiError(403) { OfficeAdminService(IT.login(IT.Account.AUTONOMOUS).client).office() }
    }

    @Test
    fun otherOfficeCannotTouchSilvaMembers() = runBlocking<Unit> {
        val silva = IT.login(IT.Account.COORDINATOR)
        val target = OfficeAdminService(silva.client).members().first { !it.isMe }
        val osvc = OfficeAdminService(IT.login(IT.Account.OTHER_OFFICE).client)
        assertFalse(osvc.members().any { it.id == target.id })
        assertApiError(404) { osvc.updateMember(target.id, MemberUpdate.of(canAccessFinancial = false)) }
        assertApiError(404) { osvc.resendInvite(target.id) }
    }
}

class AccountPlanIntegrationTest {
    @Test
    fun overviewAndInvoicesForAdmin() = runBlocking<Unit> {
        val s = IT.login(IT.Account.COORDINATOR)
        val plan = PlanService(s.client)
        val overview = plan.overview()
        assertEquals(s.me.tenant?.id, overview.tenant.id)
        assertNotNull(overview.subscription)
        assertTrue(overview.usage.users >= 1)
        val invoices = plan.invoices()
        invoices.firstOrNull()?.let { first -> assertEquals(first, plan.invoice(first.id)) }
        assertApiError(404) { plan.invoice("inexistente-${UUID.randomUUID()}") }
    }

    @Test
    fun nonAdminIsDenied() = runBlocking<Unit> {
        for (account in listOf(IT.Account.COLLABORATOR, IT.Account.AUTONOMOUS)) {
            val plan = PlanService(IT.login(account).client)
            assertApiError(403) { plan.overview() }
            assertApiError(403) { plan.invoices() }
            assertApiError(403) { plan.cancel("Preço", null) }
        }
    }

    @Test
    fun officesSeeOnlyTheirOwnInvoices() = runBlocking<Unit> {
        val silva = IT.login(IT.Account.COORDINATOR)
        val other = IT.login(IT.Account.OTHER_OFFICE)
        val mine = PlanService(silva.client).invoices().map { it.id }.toSet()
        val theirs = PlanService(other.client).invoices().map { it.id }.toSet()
        assertTrue(mine.intersect(theirs).isEmpty())
        assertNotEquals(silva.me.tenant?.id, PlanService(other.client).overview().tenant.id)
    }
}

class AccountSupportSearchIntegrationTest {
    @Test
    fun supportChatStatusAndPollingWithoutConversation() = runBlocking<Unit> {
        val s = IT.login(IT.Account.COORDINATOR)
        val chat = SupportChatService(s.client)
        val status = chat.status()
        assertFalse(status.preview)
        try {
            val thread = chat.messages(0)
            assertTrue(status.enabled)
            assertNotNull(thread.status)
        } catch (e: ApiError) {
            assertEquals(e.userMessage, if (status.enabled) "CHAT_NOT_FOUND" else "CHAT_DISABLED", e.code)
        }
        // Mensagem vazia é recusada antes de abrir o atendimento.
        val e = apiErrorOf { chat.start("45999991234", "") }
        assertNotNull("Era esperado um erro", e)
        assertTrue("${e?.status} ${e?.code}", e?.status in listOf(422, 503))
    }

    @Test
    fun platformStaffOnlyPreviewsTheChat() = runBlocking<Unit> {
        val s = IT.loginIfSeeded(IT.Account.SUPER_ADMIN)
        val chat = SupportChatService(s.client)
        if (s.me.tenant != null) assertTrue(chat.status().preview)
        assertApiError(404) { chat.messages(0) }
    }

    @Test
    fun globalSearchFindsMatterAndIsolatesOffices() = runBlocking<Unit> {
        val silva = IT.login(IT.Account.COORDINATOR)
        val page = silva.client.send<Page<JsonElement>>(Endpoint.post("/matters/search", jsonObjectOf("status" to "ALL")))
        val matter = page.items.firstOrNull { (it["title"].stringValue?.length ?: 0) >= 3 }
        assumeTrue("seed sem processos com título", matter != null)
        val id = matter!!["id"].stringValue!!
        val term = matter["title"].stringValue!!.take(200).trim()
        val svc = GlobalSearchService(silva.client)
        val all = svc.search(term)
        assertTrue("$term → ${all.map { it.title }}", all.any { it.id == id })
        val hit = all.first { it.id == id }
        assertTrue(hit.link.startsWith("/app/matters/"))
        assertNotNull(hit.searchType)
        // Só contatos: o processo some.
        assertFalse(svc.search(term, GlobalSearchType.CONTACT).any { it.link.startsWith("/app/matters/$id") })
        assertTrue(svc.search(term, limit = 3).size <= 3)

        val other = IT.login(IT.Account.OTHER_OFFICE)
        assertFalse(GlobalSearchService(other.client).search(term).any { it.id == id })
    }
}

class AccountIntegrationsIntegrationTest {
    @Test
    fun odsignConnectionFollowsTheFeature() = runBlocking<Unit> {
        val s = IT.login(IT.Account.COORDINATOR)
        val svc = IntegrationsService(s.client)
        if (s.me.flag("odsign")) {
            assertTrue(svc.odsignConnection().canManage)
            assertApiError(404) { svc.odsignAttempt("inexistente-${UUID.randomUUID()}") }
        } else {
            val e = apiErrorOf { svc.odsignConnection() }
            assertNotNull("Era esperado um erro com o ODSign desligado", e)
            assertTrue("${e?.status} ${e?.code}", e?.status in listOf(403, 404))
        }
    }

    @Test
    fun chargeProviderStatusPerAccount() = runBlocking<Unit> {
        val s = IT.login(IT.Account.COORDINATOR)
        val svc = IntegrationsService(s.client)
        IntegrationFinancialAccount.preferred(svc.financialAccounts())?.let { account ->
            assertEquals(account.id, svc.chargeProvider(account.id).accountId)
            // Outro escritório não lê a conta.
            assertApiError(404) { IntegrationsService(IT.login(IT.Account.OTHER_OFFICE).client).chargeProvider(account.id) }
        }
        // Sem acesso ao financeiro, a API recusa.
        assertApiError(403) { IntegrationsService(IT.login(IT.Account.SUPERVISED).client).financialAccounts() }
    }

    @Test
    fun nonAdminWithFinanceCannotVerifyOrDisconnect() = runBlocking<Unit> {
        val silva = IT.login(IT.Account.COORDINATOR)
        val account = IntegrationsService(silva.client).financialAccounts().firstOrNull()
        assumeTrue("seed sem contas financeiras", account != null)
        // O advogado com autonomia tem financeiro, mas não é administrador.
        val svc = IntegrationsService(IT.login(IT.Account.AUTONOMOUS).client)
        assertApiError(403) { svc.verifyChargeWebhook(account!!.id) }
        assertApiError(403) { svc.disconnectChargeProvider(account!!.id) }
    }
}
