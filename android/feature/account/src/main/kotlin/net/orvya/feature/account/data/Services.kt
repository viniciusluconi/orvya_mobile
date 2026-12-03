package net.orvya.feature.account.data

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import net.orvya.kit.ApiClient
import net.orvya.kit.ApiError
import net.orvya.kit.DownloadedFile
import net.orvya.kit.Endpoint
import net.orvya.kit.HttpMethod
import net.orvya.kit.MultipartForm
import net.orvya.kit.arrayValue
import net.orvya.kit.get
import net.orvya.kit.iso
import net.orvya.kit.jsonObjectOf
import net.orvya.kit.nilIfBlank
import net.orvya.kit.query
import net.orvya.kit.stringValue

/**
 * Meu perfil (`/me/...`, `/me/whatsapp`, `/auth/google/link`, `/auth/apple/link`, `/public/settings`). Senha, celular, sessões
 * e troca de escritório ficam no `AuthService` do kit.
 */
class AccountProfileService(private val client: ApiClient) {
    suspend fun profile(): MyProfile = client.send(Endpoint.get("/me/profile"))

    suspend fun updateProfile(name: String, nickname: String?): MyProfile =
        client.send(Endpoint.put("/me/profile", jsonObjectOf("name" to name.trim(), "nickname" to (nickname.nilIfBlank ?: JsonNull))))

    /** Foto do perfil: JPG, PNG ou WEBP de até 5 MB (`POST /me/photo`, multipart `file`). */
    suspend fun uploadPhoto(data: ByteArray, fileName: String, mimeType: String) {
        val form = MultipartForm().addFile("file", data, fileName, mimeType)
        client.execute(Endpoint.multipart(HttpMethod.POST, "/me/photo", form))
    }

    suspend fun removePhoto() = client.execute(Endpoint.delete("/me/photo"))

    /** Imagem da própria foto (404 sem foto). */
    suspend fun photo(): DownloadedFile = client.download(Endpoint.get("/me/photo"), "foto")

    /** Foto de outro membro do escritório (avatares). */
    suspend fun userPhoto(userId: String): DownloadedFile = client.download(Endpoint.get("/users/$userId/photo"), "foto")

    suspend fun preferences(): AccountPreferences = client.send(Endpoint.get("/me/preferences"))

    /** Grava o fuso e/ou as preferências de notificação (o servidor mescla com as gravadas). */
    suspend fun updatePreferences(timezone: String? = null, notificationPrefs: JsonElement? = null): AccountPreferences =
        client.send(Endpoint.put("/me/preferences", jsonObjectOf("timezone" to timezone, "notificationPrefs" to notificationPrefs)))

    suspend fun privacy(): PrivacySettings = client.send(Endpoint.get("/me/privacy"))

    suspend fun updatePrivacy(adMeasurementOptOut: Boolean): PrivacySettings =
        client.send(Endpoint.put("/me/privacy", jsonObjectOf("adMeasurementOptOut" to adMeasurementOptOut)))

    suspend fun whatsApp(): WhatsAppConsent = client.send(Endpoint.get("/me/whatsapp"))

    suspend fun updateWhatsApp(account: Boolean? = null, marketing: Boolean? = null): WhatsAppConsent =
        client.send(Endpoint.put("/me/whatsapp", jsonObjectOf("account" to account, "marketing" to marketing)))

    /** Desconecta o ID Apple (pede a senha atual). Conectar é só no iPhone (Iniciar sessão com a Apple). */
    suspend fun unlinkApple(password: String) = client.execute(Endpoint.delete("/auth/apple/link", jsonObjectOf("password" to password)))

    /** Desconecta a conta Google (pede a senha atual). Conectar depende do navegador com o cookie da sessão. */
    suspend fun unlinkGoogle(password: String) = client.execute(Endpoint.delete("/auth/google/link", jsonObjectOf("password" to password)))

    suspend fun publicSettings(): AccountPublicSettings = client.send(Endpoint.get("/public/settings"))
}

/** Configurações do escritório (`/office/...` com `admin.access`), tabelas de títulos, feriados e o cartão da IA. */
class OfficeAdminService(private val client: ApiClient) {
    // MARK: Escritório

    suspend fun office(): OfficeData = client.send(Endpoint.get("/office"))

    suspend fun updateOffice(input: OfficeUpdate): OfficeData = client.send(Endpoint.put("/office", input))

    suspend fun logo(): DownloadedFile = client.download(Endpoint.get("/office/logo"), "logotipo")

    /** PNG, JPG ou GIF de até 1 MB. */
    suspend fun uploadLogo(data: ByteArray, fileName: String, mimeType: String) {
        val form = MultipartForm().addFile("file", data, fileName, mimeType)
        client.execute(Endpoint.multipart(HttpMethod.POST, "/office/logo", form))
    }

    suspend fun removeLogo() = client.execute(Endpoint.delete("/office/logo"))

    suspend fun usage(): OfficeUsage = client.send(Endpoint.get("/office/usage"))

    // MARK: Usuários

    suspend fun members(query: String? = null, activeOnly: Boolean = false): List<OfficeMember> =
        client.send(Endpoint.get("/office/members", query { add("q", query.nilIfBlank); if (activeOnly) add("activeOnly", true) }))

    suspend fun invite(input: MemberInvite): OfficeMember = client.send(Endpoint.post("/office/members", input))

    suspend fun updateMember(id: String, input: MemberUpdate): OfficeMember = client.send(Endpoint.patch("/office/members/$id", input))

    /** Remove o vínculo; os registros ficam e as responsabilidades vão para um administrador. */
    suspend fun removeMember(id: String) = client.execute(Endpoint.delete("/office/members/$id"))

    suspend fun resendInvite(memberId: String) = client.execute(Endpoint.post("/office/members/$memberId/resend-invite"))

    // MARK: Clientes do portal (plano `customerPortal`)

    suspend fun portalClients(query: String? = null): List<OfficeMember> =
        client.send(Endpoint.get("/office/portal-clients", query { add("q", query.nilIfBlank) }))

    suspend fun invitePortalClient(contactId: String, email: String): OfficeMember =
        client.send(Endpoint.post("/office/portal-clients", jsonObjectOf("contactId" to contactId, "email" to email.trim())))

    suspend fun setPortalClientStatus(id: String, status: MemberStatus) =
        client.execute(Endpoint.patch("/office/portal-clients/$id", jsonObjectOf("status" to status.raw)))

    suspend fun resendPortalInvite(id: String) = client.execute(Endpoint.post("/office/portal-clients/$id/resend-invite"))

    /** Primeiro e-mail do contato, para preencher o convite do portal (`GET /contacts/{id}`). */
    suspend fun contactFirstEmail(contactId: String): String? {
        val contact: JsonElement = client.send(Endpoint.get("/contacts/$contactId"))
        return contact["emails"].arrayValue?.firstOrNull()["address"].stringValue
    }

    // MARK: Equipes

    suspend fun teams(): List<OfficeTeam> = client.send(Endpoint.get("/office/teams"))

    suspend fun team(id: String): OfficeTeam = client.send(Endpoint.get("/office/teams/$id"))

    suspend fun createTeam(name: String, memberIds: List<String>): OfficeTeam =
        client.send(Endpoint.post("/office/teams", jsonObjectOf("name" to name.trim(), "memberIds" to memberIds)))

    suspend fun updateTeam(id: String, name: String, memberIds: List<String>): OfficeTeam =
        client.send(Endpoint.put("/office/teams/$id", jsonObjectOf("name" to name.trim(), "memberIds" to memberIds)))

    suspend fun deleteTeam(id: String) = client.execute(Endpoint.delete("/office/teams/$id"))

    // MARK: Segurança

    suspend fun officeSessions(): List<OfficeSession> = client.send(Endpoint.get("/office/security/sessions"))

    @Serializable
    private data class Revoked(val revoked: Int = 0)

    /** Encerra as sessões de todos os membros, menos a atual. */
    suspend fun logoutAll(): Int = client.send<Revoked>(Endpoint.post("/office/security/logout-all")).revoked

    // MARK: Zona de perigo

    /** Exclui lançamentos, transferências e faturas (`confirm: "LIMPAR"`). */
    suspend fun cleanupFinancial() =
        client.execute(Endpoint.post("/office/maintenance/cleanup-financial", jsonObjectOf("confirm" to "LIMPAR")))

    /** Exclui processos, contatos, atividades, documentos e financeiro (`confirm`: o nome do escritório). */
    suspend fun cleanupAccount(officeName: String) =
        client.execute(Endpoint.post("/office/maintenance/cleanup-account", jsonObjectOf("confirm" to officeName)))

    // MARK: Tabelas de títulos

    suspend fun titleItems(type: TitleItemType): List<OfficeTitleItem> = client.send(Endpoint.get("/activity-title-items/${type.raw}"))

    suspend fun createTitleItem(type: TitleItemType, name: String, defaultDescription: String?): OfficeTitleItem =
        client.send(Endpoint.post("/activity-title-items/${type.raw}", titleItemBody(name, defaultDescription)))

    suspend fun updateTitleItem(type: TitleItemType, id: String, name: String, defaultDescription: String?): OfficeTitleItem =
        client.send(Endpoint.put("/activity-title-items/${type.raw}/$id", titleItemBody(name, defaultDescription)))

    suspend fun deleteTitleItem(type: TitleItemType, id: String) = client.execute(Endpoint.delete("/activity-title-items/${type.raw}/$id"))

    private fun titleItemBody(name: String, defaultDescription: String?) =
        jsonObjectOf("name" to name.trim(), "defaultDescription" to (defaultDescription.nilIfBlank ?: JsonNull))

    // MARK: Feriados

    suspend fun holidays(year: Int): List<OfficeHoliday> = client.send(Endpoint.get("/holidays", query { add("year", year) }))

    /** `POST /holidays` com `uf` e `city` nulos quando vazios. */
    suspend fun createHoliday(date: java.time.LocalDate, name: String, scope: String, uf: String?, city: String?) =
        client.execute(Endpoint.post("/holidays", holidayBody(date, name, scope, uf, city)))

    suspend fun deleteHoliday(id: String) = client.execute(Endpoint.delete("/holidays/$id"))

    // MARK: Análise com IA

    suspend fun aiSettings(): OfficeAiSettings = client.send(Endpoint.get("/office/ai-analysis"))

    suspend fun aiCredits(): OfficeAiCredits = client.send(Endpoint.get("/office/ai-credits"))

    companion object {
        fun holidayBody(date: java.time.LocalDate, name: String, scope: String, uf: String?, city: String?) = jsonObjectOf(
            "date" to date.iso,
            "name" to name.trim(),
            "scope" to scope,
            "uf" to (uf.nilIfBlank ?: JsonNull),
            "city" to (city.nilIfBlank ?: JsonNull),
        )
    }
}

/**
 * Plano de uso (`/subscription`, `plan.manage`). Só consulta, cancelamento e o desfazer de uma mudança agendada: contratação,
 * troca de plano, reativação e pagamento não entram no app (regra das lojas).
 */
class PlanService(private val client: ApiClient) {
    suspend fun overview(): SubscriptionOverview = client.send(Endpoint.get("/subscription"))

    /** Até 200 faturas, da mais nova para a mais antiga (sem paginação). */
    suspend fun invoices(): List<SubscriptionInvoice> = client.send(Endpoint.get("/subscription/invoices"))

    /** A API não tem leitura individual: a fatura sai da lista. */
    suspend fun invoice(id: String): SubscriptionInvoice =
        invoices().firstOrNull { it.id == id } ?: throw ApiError.Server(404, "NOT_FOUND", "Fatura não encontrada.")

    /** O cancelamento vale no fim do período pago. */
    suspend fun cancel(reason: String, detail: String?): SubscriptionCancelResult =
        client.send(Endpoint.post("/subscription/cancel", jsonObjectOf("reason" to reason, "detail" to detail.nilIfBlank)))

    /** Desfaz a troca de plano ou de ciclo agendada para a renovação. */
    suspend fun cancelScheduledChange() = client.execute(Endpoint.delete("/subscription/scheduled-change"))
}

/** Configurações › Integrações: conexão do ODSign e situação do credenciamento de cobranças por conta financeira. */
class IntegrationsService(private val client: ApiClient) {
    /** Com `refresh`, o backend relê o plano no ODSign (no máximo a cada 5 min). */
    suspend fun odsignConnection(refresh: Boolean = false): IntegrationOdsignConnection =
        client.send(Endpoint.get("/odsign/connection", query { if (refresh) add("atualizar", "1") }))

    suspend fun setOdsignAutoArchive(on: Boolean): IntegrationOdsignConnection =
        client.send(Endpoint.put("/odsign/connection", jsonObjectOf("autoArchive" to on)))

    /** "Atualizar dados": confere a conexão e relê o plano agora. */
    suspend fun testOdsign(): IntegrationOdsignConnection = client.send(Endpoint.post("/odsign/connection/test"))

    suspend fun disconnectOdsign(): IntegrationOdsignConnection = client.send(Endpoint.delete("/odsign/connection"))

    suspend fun syncOdsign(): IntegrationSyncResult = client.send(Endpoint.post("/odsign/sync"))

    enum class OdsignConnectMode(val raw: String) { CONNECT("connect"), SIGNUP("signup"), SWITCH("switch") }

    /** Começa a conexão: a autorização abre no navegador e o app acompanha a tentativa no servidor. */
    suspend fun startOdsignOAuth(mode: OdsignConnectMode): IntegrationOdsignStart =
        client.send(Endpoint.post("/odsign/oauth/start", jsonObjectOf("mode" to mode.raw)))

    suspend fun odsignAttempt(id: String): IntegrationOdsignAttempt = client.send(Endpoint.get("/odsign/oauth/attempts/$id"))

    suspend fun confirmOdsignAttempt(id: String): IntegrationOdsignAttempt = client.send(Endpoint.post("/odsign/oauth/attempts/$id/confirm"))

    suspend fun cancelOdsignAttempt(id: String): IntegrationOdsignAttempt = client.send(Endpoint.post("/odsign/oauth/attempts/$id/cancel"))

    // MARK: Cobranças (`financial.access`; verificar e descredenciar também exigem administrador)

    suspend fun financialAccounts(): List<IntegrationFinancialAccount> = client.send(Endpoint.get("/financial/accounts"))

    suspend fun chargeProvider(accountId: String): IntegrationChargeProvider =
        client.send(Endpoint.get("/financial/accounts/$accountId/charge-provider"))

    suspend fun verifyChargeWebhook(accountId: String): IntegrationWebhookStatus =
        client.send(Endpoint.post("/financial/accounts/$accountId/charge-provider/webhook/verify"))

    suspend fun disconnectChargeProvider(accountId: String) = client.execute(Endpoint.delete("/financial/accounts/$accountId/charge-provider"))
}

/** Chat de suporte no app (`/support/chat/...`, sem escritório e também com o escritório em modo leitura). */
class SupportChatService(private val client: ApiClient) {
    suspend fun status(): SupportChatStatus = client.send(Endpoint.get("/support/chat/status"))

    /** Começa ou reabre o atendimento. Erros de campo: `phone` e `message`; `503 CHAT_DISABLED`. */
    suspend fun start(phone: String, message: String, page: String = "android-app"): SupportChatThread =
        client.send(Endpoint.post("/support/chat", jsonObjectOf("phone" to phone, "message" to message, "page" to page.take(300))))

    /** Mensagens depois de `after` (`seq`). `404 CHAT_NOT_FOUND`: sem atendimento, volta para a conversa guiada. */
    suspend fun messages(after: Int): SupportChatThread = client.send(Endpoint.get("/support/chat/messages", query { add("after", after) }))

    suspend fun send(text: String): SupportChatMessage =
        client.send<SupportChatSent>(Endpoint.post("/support/chat/messages", jsonObjectOf("text" to text))).message
}

/** Pesquisa global (`GET /search`). */
class GlobalSearchService(private val client: ApiClient) {
    suspend fun search(q: String, type: GlobalSearchType = GlobalSearchType.ALL, limit: Int = 20): List<GlobalSearchResult> =
        client.send(Endpoint.get("/search", query { add("q", q.trim()); add("type", type.raw); add("limit", limit.coerceIn(1, 20)) }))
}

/** Exclusão da própria conta (`GET/POST /me/account-deletion`). */
class AccountDeletionService(private val client: ApiClient) {
    suspend fun preview(): AccountDeletionPreview = client.send(Endpoint.get("/me/account-deletion"))

    suspend fun execute(password: String?, confirmEmail: String?, reason: String?): AccountDeletionResult =
        client.send(Endpoint.post("/me/account-deletion", jsonObjectOf("password" to password, "confirmEmail" to confirmEmail, "reason" to reason)))
}
