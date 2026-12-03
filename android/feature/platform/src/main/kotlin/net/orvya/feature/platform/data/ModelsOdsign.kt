@file:UseSerializers(InstantSerializer::class, LocalDateSerializer::class)

package net.orvya.feature.platform.data

import java.time.Instant
import java.time.LocalDate
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationException
import kotlinx.serialization.UseSerializers
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import net.orvya.kit.InstantSerializer
import net.orvya.kit.LocalDateSerializer
import net.orvya.kit.arrayValue
import net.orvya.kit.boolValue
import net.orvya.kit.get
import net.orvya.kit.intValue
import net.orvya.kit.nilIfBlank
import net.orvya.kit.parseLocalDate
import net.orvya.kit.stringValue

// ODSign: assinatura eletrônica pela conta ODSign do escritório (`backend/app/Modules/Odsign`).

/** Opção com valor, rótulo e explicação (tipos de destinatário, formas de autenticação). */
data class OdsignOption(val value: String, val label: String, val hint: String = "")

/** Tipo de campo posicionável, com o tamanho padrão (pontos PDF). */
data class OdsignFieldType(val value: String, val label: String, val width: Double, val height: Double)

/** Download do envelope concluído. */
data class OdsignDownload(val kind: String, val label: String, val hint: String?, val suffix: String)

/** Papel na assinatura (`action`: Aprovar, Homologar e Acusar recebimento ficam sozinhos). */
data class OdsignSignAs(val value: String, val label: String, val action: Boolean)

/** Vocabulário da API do ODSign com os rótulos do app de lá (`OdsignCatalog.php` e `modules/odsign/labels.ts`). */
object OdsignCatalog {
    val statusLabel: Map<String, String> = mapOf(
        "created" to "Rascunho", "sent" to "Em curso", "delivered" to "Em curso", "correct" to "A corrigir",
        "completed" to "Concluído", "declined" to "Recusado", "voided" to "Anulado", "expired" to "Expirado",
    )

    /** Envio ou visualização em andamento (reenviar, assinar). */
    fun inProgress(status: String): Boolean = status == "sent" || status == "delivered"

    /** Em curso ou a corrigir: dá para anular e, para sair do Orvya, precisa ser anulado antes. */
    fun voidable(status: String): Boolean = inProgress(status) || status == "correct"

    /** Filtro de situação da lista (o `folder` da API), sem Todos. */
    val situations: List<Pair<String, String>> = listOf(
        "progress" to "Em curso", "expiring" to "Expiram em breve", "completed" to "Concluídos", "drafts" to "Rascunhos",
        "closed" to "Recusados, anulados ou expirados", "deleted" to "Excluídos",
    )

    val recipientTypes: List<OdsignOption> = listOf(
        OdsignOption("signer", "Assinatura obrigatória", "Recebe o link, lê o documento e assina."),
        OdsignOption("in_person_signer", "Assinatura presencial", "Funciona como a assinatura obrigatória: a pessoa assina pelo próprio link."),
        OdsignOption("viewer", "Apenas visualização", "Recebe o link, abre o documento e clica em Concluir. Não assina."),
        OdsignOption("cc", "Apenas cópia", "Não age no envelope. Recebe o documento concluído quando todos terminarem."),
    )

    fun signs(type: String): Boolean = type == "signer" || type == "in_person_signer"

    val channels: List<OdsignOption> = listOf(OdsignOption("email", "E-mail"), OdsignOption("whatsapp", "WhatsApp"), OdsignOption("sms", "SMS"))

    val authMethods: List<OdsignOption> = listOf(
        OdsignOption("link", "Link pessoal", "A pessoa abre o link que recebeu, clica em Assinar e confirma."),
        OdsignOption("signature", "Assinatura manuscrita", "A pessoa desenha a assinatura na tela."),
        OdsignOption("email", "Token por e-mail", "A pessoa confirma com um código de 6 dígitos enviado por e-mail."),
        OdsignOption("sms", "Token por SMS", "A pessoa confirma com um código de 6 dígitos enviado por SMS."),
        OdsignOption("whatsapp", "Token pelo WhatsApp", "A pessoa confirma com um código de 6 dígitos enviado pelo WhatsApp."),
        OdsignOption("document", "Documento pessoal", "A pessoa fotografa a frente e o verso de um documento oficial com foto (RG, CIN, CNH ou outro)."),
        OdsignOption("selfie", "Selfie com documento", "A pessoa tira uma selfie segurando um documento oficial com foto."),
    )

    fun authLabel(value: String?): String? = authMethods.firstOrNull { it.value == value }?.label
    fun channelLabel(value: String?): String? = channels.firstOrNull { it.value == value }?.label

    /** Campos posicionáveis pela API, com o tamanho padrão (pontos PDF). */
    val fieldTypes: List<OdsignFieldType> = listOf(
        OdsignFieldType("signature", "Assinatura", 120.0, 40.0), OdsignFieldType("initials", "Iniciais", 60.0, 36.0),
        OdsignFieldType("date_signed", "Data da assinatura", 110.0, 18.0), OdsignFieldType("name", "Nome", 150.0, 18.0),
        OdsignFieldType("email", "E-mail", 170.0, 18.0), OdsignFieldType("company", "Empresa", 150.0, 18.0),
        OdsignFieldType("title", "Cargo", 120.0, 18.0), OdsignFieldType("text", "Texto", 140.0, 20.0),
        OdsignFieldType("number", "Número", 90.0, 20.0), OdsignFieldType("checkbox", "Caixa de seleção", 14.0, 14.0),
        OdsignFieldType("note", "Nota", 160.0, 40.0),
    )

    /** Downloads do envelope concluído. */
    val downloads: List<OdsignDownload> = listOf(
        OdsignDownload("signed", "Documento assinado", null, "-assinado.pdf"),
        OdsignDownload("original", "Documento original", null, "-original.pdf"),
        OdsignDownload("certificate", "Relatório", "Provas de integridade", "-certificado.pdf"),
        OdsignDownload("package", "Trilha completa (.zip)", "Assinado, original, comprovante e carimbo do tempo", "-trilha-completa.zip"),
    )

    val voidReasons = listOf("Uma ou mais partes recusaram os termos", "É necessário atualizar e reenviar o documento")

    val sourceLabel: Map<String, String> = mapOf("web" to "App ou link de assinatura", "api" to "API", "sistema" to "Sistema")

    val signAs: List<OdsignSignAs> = listOf(
        OdsignSignAs("party", "Parte", false), OdsignSignAs("contractor", "Contratante", false), OdsignSignAs("contractee", "Contratada", false),
        OdsignSignAs("witness", "Testemunha", false), OdsignSignAs("surety", "Fiador", false), OdsignSignAs("guarantor", "Avalista", false),
        OdsignSignAs("joint_debtor", "Devedor solidário", false), OdsignSignAs("co_responsible", "Responsável solidário", false),
        OdsignSignAs("lessor", "Locador", false), OdsignSignAs("lessee", "Locatário", false), OdsignSignAs("seller", "Vendedor", false),
        OdsignSignAs("buyer", "Comprador", false), OdsignSignAs("transferor", "Cedente", false), OdsignSignAs("transferee", "Cessionário", false),
        OdsignSignAs("service_provider", "Prestador(a) de serviços", false), OdsignSignAs("employer", "Empregador(a)", false),
        OdsignSignAs("employee", "Empregado(a)", false), OdsignSignAs("legal_representative", "Representante legal", false),
        OdsignSignAs("attorney", "Procurador", false), OdsignSignAs("intervening", "Interveniente", false),
        OdsignSignAs("consenting_intervenor", "Interveniente anuente", false), OdsignSignAs("consenting", "Anuente", false),
        OdsignSignAs("issuer", "Emitente", false), OdsignSignAs("endorser", "Endossante", false), OdsignSignAs("other", "Outro", false),
        OdsignSignAs("approve", "Aprovar", true), OdsignSignAs("ratify", "Homologar", true), OdsignSignAs("receipt", "Acusar recebimento", true),
    )
    const val MAX_SIGN_AS = 3
    val signAsActions: Set<String> = setOf("approve", "ratify", "receipt")

    val attachmentSuggestions = listOf(
        "RG ou CNH (frente e verso)", "CPF", "Comprovante de residência", "Comprovante de renda", "Certidão de casamento ou de nascimento",
        "Carteira de trabalho", "Contrato social ou estatuto", "Cartão do CNPJ", "Procuração",
    )
    const val MAX_ATTACHMENT_REQUESTS = 10
    const val MAX_RECIPIENTS = 50
    val fileExtensions = listOf("pdf", "jpg", "jpeg", "png", "doc", "docx")
    const val MAX_FILES = 10
    const val MAX_FILE_BYTES = 25 * 1024 * 1024

    /** O celular só segue quando é usado: envio por WhatsApp/SMS, token pelo celular ou código para abrir. */
    fun phoneNeeded(type: String, channel: String, authMethod: String?, whatsappAuth: Boolean, smsAuth: Boolean): Boolean =
        channel != "email" || (signs(type) && (authMethod == "sms" || authMethod == "whatsapp" || whatsappAuth || smsAuth))

    /** Celular com DDD ou com `+` e o código do país (`Schemas::phoneValid`). */
    fun phoneValid(phone: String): Boolean {
        val trimmed = phone.trim()
        val digits = trimmed.filter { it.isDigit() }
        if (trimmed.startsWith("+")) return digits.length in 8..15
        return digits.length == 10 || digits.length == 11 || (digits.length in 12..13 && digits.startsWith("55"))
    }

    /** Celular devolvido pelo ODSign (dígitos com o código do país) como "+55 11 98765-4321". */
    fun formatPhone(phone: String?): String {
        if (phone.isNullOrEmpty()) return ""
        val d = phone.filter { it.isDigit() }
        if (d.startsWith("55") && (d.length == 12 || d.length == 13)) {
            val local = d.drop(4)
            return "+55 ${d.drop(2).take(2)} ${local.dropLast(4)}-${local.takeLast(4)}"
        }
        return if (phone.startsWith("+")) phone else "+$d"
    }

    private val emailPattern = Regex("^[^\\s@]+@[^\\s@]+\\.[^\\s@]+$")
    fun emailValid(email: String): Boolean = emailPattern.matches(email)
}

/** Uso do mês num item do plano ODSign. */
data class OdsignUsage(val used: Int, val limit: Int?, val remaining: Int?) {
    /** "3 no mês · ilimitado", "Não incluído no plano" ou "3 de 10 no mês". */
    val text: String
        get() = when (limit) {
            null -> "$used no mês · ilimitado"
            0 -> "Não incluído no plano"
            else -> "$used de $limit no mês"
        }
}

/** Disponibilidade de um canal ou forma de autenticação no plano. */
data class OdsignAvailability(val available: Boolean, val reason: String?)

/** Plano da conta ODSign (repassado do `GET /api/v1/account` de lá, sem esquema fixo). */
@Serializable(with = OdsignPlan.Reader::class)
data class OdsignPlan(val raw: JsonElement) {
    private val plan: JsonElement? get() = raw["plan"]
    val name: String? get() = plan["name"].stringValue
    val free: Boolean get() = plan["free"].boolValue ?: false
    val status: String? get() = plan["status"].stringValue
    val statusLabel: String? get() = plan["status_label"].stringValue
    val until: LocalDate? get() = parseLocalDate(plan["until"].stringValue)
    val planLink: String? get() = raw["links"]["plan"].stringValue
    val fileTypes: List<String> get() = raw["capabilities"]["file_types"].arrayValue?.mapNotNull { it.stringValue?.lowercase() } ?: emptyList()
    val maxFiles: Int? get() = raw["capabilities"]["max_files"].intValue
    val maxFileMb: Int? get() = raw["capabilities"]["max_file_mb"].intValue

    fun usage(key: String): OdsignUsage? {
        val u = raw["usage"][key] ?: return null
        val used = u["used"].intValue ?: return null
        return OdsignUsage(used, u["limit"].intValue, u["remaining"].intValue)
    }

    /** Disponibilidade de um canal ou forma de autenticação (`null`: sem a leitura do plano). */
    fun availability(kind: String, key: String): OdsignAvailability? {
        val list = raw["capabilities"][kind].arrayValue ?: return null
        val item = list.firstOrNull { it["key"].stringValue == key } ?: return null
        return OdsignAvailability(item["available"].boolValue ?: true, item["reason"].stringValue)
    }

    /** O que o plano não inclui ("Envio por SMS", "Selfie com documento"). */
    val unavailable: List<String>
        get() {
            val channels = raw["capabilities"]["channels"].arrayValue ?: emptyList()
            val auth = raw["capabilities"]["auth_methods"].arrayValue ?: emptyList()
            return channels.filter { it["available"].boolValue == false }.mapNotNull { c -> c["label"].stringValue?.let { "Envio por $it" } } +
                auth.filter { it["available"].boolValue == false }.mapNotNull { it["label"].stringValue }
        }

    object Reader : LooseObjectSerializer<OdsignPlan>("OdsignPlan") {
        override fun read(o: JsonObject) = OdsignPlan(o)
    }
}

/** `GET odsign/connection`. */
@Serializable(with = OdsignConnection.Reader::class)
data class OdsignConnection(
    val connected: Boolean = false,
    /** ACTIVE, RECONNECT_REQUIRED, ACCOUNT_INACTIVE, REVOKED; `null` sem conexão. */
    val status: String? = null,
    val statusLabel: String? = null,
    val canManage: Boolean = false,
    val oauthAvailable: Boolean = false,
    val appUrl: String? = null,
    val autoArchive: Boolean = true,
    val lastSyncAt: Instant? = null,
    val lastWebhookAt: Instant? = null,
    val account: Account? = null,
    val plan: OdsignPlan? = null,
    val reason: String? = null,
    val connectedAs: ConnectedAs? = null,
    val connectedBy: PlatformRef? = null,
    val connectedAt: Instant? = null,
    val lastWebhookEvent: String? = null,
    val lastCheckedAt: Instant? = null,
    val lastError: String? = null,
    val message: String? = null,
    val revokedOnOdsign: Boolean? = null,
) {
    data class Account(val id: String?, val name: String)
    data class ConnectedAs(val name: String, val email: String?, val role: String?, val roleLabel: String?)

    /** Com o espelho (mesmo com a conexão parada), a lista abre com o aviso. */
    val hasMirror: Boolean get() = connected || status != null

    object Reader : LooseObjectSerializer<OdsignConnection>("OdsignConnection") {
        override fun read(o: JsonObject) = OdsignConnection(
            connected = o.bool("connected") ?: false,
            status = o.str("status"),
            statusLabel = o.str("statusLabel"),
            canManage = o.bool("canManage") ?: false,
            oauthAvailable = o.bool("oauthAvailable") ?: false,
            appUrl = o.str("appUrl"),
            autoArchive = o.bool("autoArchive") ?: true,
            lastSyncAt = o.instant("lastSyncAt"),
            lastWebhookAt = o.instant("lastWebhookAt"),
            account = o.obj("account")?.let { a -> a.str("name")?.let { Account(a.text("id"), it) } },
            plan = o.obj("plan")?.let { OdsignPlan(it) },
            reason = o.str("reason"),
            connectedAs = o.obj("connectedAs")?.let { a -> a.str("name")?.let { ConnectedAs(it, a.str("email"), a.str("role"), a.str("roleLabel")) } },
            connectedBy = o.ref("connectedBy"),
            connectedAt = o.instant("connectedAt"),
            lastWebhookEvent = o.str("lastWebhookEvent"),
            lastCheckedAt = o.instant("lastCheckedAt"),
            lastError = o.str("lastError"),
            message = o.str("message"),
            revokedOnOdsign = o.bool("revokedOnOdsign"),
        )
    }
}

/** Tentativa do "Conectar com ODSign" (`POST odsign/oauth/start` e `GET odsign/oauth/attempts/{id}`). */
@Serializable
data class OdsignOAuthStart(val attemptId: String, val authorizeUrl: String = "", val expiresIn: Int? = null)

@Serializable
data class OdsignOAuthAttempt(
    val id: String,
    /** PENDING, CONFIRM, CONNECTED, CANCELED, FAILED. */
    val status: String = "",
    val mode: String? = null,
    val code: String? = null,
    val message: String? = null,
    val result: JsonElement? = null,
)

/** Envelope na lista (`decorate` do serviço). */
@Serializable(with = OdsignEnvelope.Reader::class)
data class OdsignEnvelope(
    val id: String,
    val odsignId: String = "",
    val subject: String = "",
    val status: String = "created",
    val statusLabel: String? = null,
    val progress: Int = 0,
    /** Nome de quem está na vez, `me` quando é o remetente do ODSign, ou nulo fora de curso. */
    val waitingFor: String? = null,
    val recipientsText: String = "",
    val senderName: String? = null,
    val origin: String? = null,
    val createdBy: PlatformRef? = null,
    val contact: PlatformRef? = null,
    val matter: MatterLink? = null,
    val matterRestricted: Boolean = false,
    val signedDocumentId: String? = null,
    val expiresAt: Instant? = null,
    val completedAt: Instant? = null,
    val updatedAt: Instant? = null,
    val deletedAt: Instant? = null,
    val deletedBy: PlatformRef? = null,
) {
    data class MatterLink(val id: String, val title: String, val cnjNumber: String?)

    val label: String get() = statusLabel?.takeIf { it.isNotEmpty() } ?: OdsignCatalog.statusLabel[status] ?: status
    val isActive: Boolean get() = deletedAt == null
    val inProgress: Boolean get() = OdsignCatalog.inProgress(status)
    val voidable: Boolean get() = OdsignCatalog.voidable(status)

    /** "Aguardando Fulano" (o remetente aparece pelo nome, como no web). */
    val waitingText: String
        get() {
            if (waitingFor == "me") return senderName?.let { "Aguardando $it" } ?: "Aguardando o remetente"
            return waitingFor?.let { "Aguardando $it" } ?: "Aguardando os destinatários"
        }

    object Reader : LooseObjectSerializer<OdsignEnvelope>("OdsignEnvelope") {
        override fun read(o: JsonObject) = OdsignEnvelope(
            id = o.text("id") ?: throw SerializationException("Envelope sem id"),
            odsignId = o.text("odsignId") ?: "",
            subject = o.str("subject") ?: "",
            status = o.str("status") ?: "created",
            statusLabel = o.str("statusLabel"),
            progress = o.textInt("progress") ?: 0,
            waitingFor = o.str("waitingFor"),
            recipientsText = o.str("recipientsText") ?: "",
            senderName = o.str("senderName"),
            origin = o.str("origin"),
            createdBy = o.ref("createdBy"),
            contact = o.ref("contact"),
            matter = o.obj("matter")?.let { m -> m.text("id")?.let { MatterLink(it, m.str("title") ?: "", m.str("cnjNumber")) } },
            matterRestricted = o.bool("matterRestricted") ?: false,
            signedDocumentId = o.str("signedDocumentId"),
            expiresAt = o.instant("expiresAt"),
            completedAt = o.instant("completedAt"),
            updatedAt = o.instant("updatedAt"),
            deletedAt = o.instant("deletedAt"),
            deletedBy = o.ref("deletedBy"),
        )
    }
}

/** Destinatário nos detalhes do envelope. */
data class OdsignRecipient(
    val recipientId: String? = null,
    val type: String = "signer",
    val typeLabel: String? = null,
    val roleName: String? = null,
    val name: String = "",
    val email: String? = null,
    val phone: String? = null,
    val channel: String? = null,
    val authMethod: String? = null,
    val authLabel: String? = null,
    val requireTaxId: Boolean? = null,
    val taxId: String? = null,
    val hasAccessCode: Boolean = false,
    val whatsappAuth: Boolean = false,
    val smsAuth: Boolean = false,
    val privateMessage: String? = null,
    val routingOrder: Int = 1,
    val status: String? = null,
    val statusLabel: String? = null,
    val current: Boolean = false,
    val sentAt: Instant? = null,
    val deliveredAt: Instant? = null,
    val signedAt: Instant? = null,
    val declinedAt: Instant? = null,
    val declineReason: String? = null,
    val signAs: List<String> = emptyList(),
    val signAsLabel: String? = null,
    val signAsText: String? = null,
    val initials: Boolean = false,
    val attachmentRequests: List<AttachmentRequest> = emptyList(),
    val contact: PlatformRef? = null,
    private val index: Int = 0,
) {
    data class AttachmentRequest(val name: String, val help: String?, val required: Boolean)

    val id: String get() = recipientId ?: "r$index-$name"

    companion object {
        internal fun read(o: JsonObject, index: Int) = OdsignRecipient(
            recipientId = o.text("id"),
            type = o.str("type") ?: "signer",
            typeLabel = o.str("typeLabel"),
            roleName = o.str("roleName"),
            name = o.str("name") ?: "",
            email = o.str("email"),
            phone = o.text("phone"),
            channel = o.str("channel"),
            authMethod = o.str("authMethod"),
            authLabel = o.str("authLabel"),
            requireTaxId = o.bool("requireTaxId"),
            taxId = o.text("taxId"),
            hasAccessCode = o.bool("hasAccessCode") ?: false,
            whatsappAuth = o.bool("whatsappAuth") ?: false,
            smsAuth = o.bool("smsAuth") ?: false,
            privateMessage = o.str("privateMessage"),
            routingOrder = o.textInt("routingOrder") ?: 1,
            status = o.str("status"),
            statusLabel = o.str("statusLabel"),
            current = o.bool("current") ?: false,
            sentAt = o.instant("sentAt"),
            deliveredAt = o.instant("deliveredAt"),
            signedAt = o.instant("signedAt"),
            declinedAt = o.instant("declinedAt"),
            declineReason = o.str("declineReason"),
            signAs = o.loose<List<String>>("signAs") ?: emptyList(),
            signAsLabel = o.str("signAsLabel"),
            signAsText = o.str("signAsText"),
            initials = o.bool("initials") ?: false,
            attachmentRequests = o.array("attachmentRequests")?.let { list ->
                runCatching {
                    list.map { el ->
                        val a = el as JsonObject
                        AttachmentRequest(a.str("name") ?: throw SerializationException("Documento pedido sem nome"), a.str("help"), a.bool("required") ?: throw SerializationException("Documento pedido sem obrigatoriedade"))
                    }
                }.getOrNull()
            } ?: emptyList(),
            contact = o.ref("contact"),
            index = index,
        )
    }
}

/** Carimbo do tempo e selo ICP-Brasil do envelope concluído. */
data class OdsignProof(
    val status: String? = null,
    val issued: Boolean = false,
    val issuedAt: Instant? = null,
    val lastError: String? = null,
    val nextAttemptAt: Instant? = null,
    val authority: String? = null,
    val issuerName: String? = null,
    val serial: String? = null,
) {
    companion object {
        internal fun read(o: JsonObject) = OdsignProof(
            status = o.str("status"),
            issued = o.bool("issued") ?: false,
            issuedAt = o.instant("issuedAt"),
            lastError = o.str("lastError"),
            nextAttemptAt = o.instant("nextAttemptAt"),
            authority = o.str("authority"),
            issuerName = o.str("issuerName"),
            serial = o.text("serial"),
        )
    }
}

/** Detalhes do envelope (`GET odsign/envelopes/{id}`): o item da lista e o que o ODSign devolve. */
@Serializable(with = OdsignEnvelopeDetail.Reader::class)
data class OdsignEnvelopeDetail(
    val summary: OdsignEnvelope,
    val message: String? = null,
    val editable: Boolean = false,
    val signingOrder: Boolean = false,
    val currentRoutingOrder: Int = 1,
    val sender: Sender? = null,
    val voidReason: String? = null,
    val remindersEnabled: Boolean = false,
    val reminderDelayDays: String? = null,
    val reminderFrequencyDays: String? = null,
    val expirationEnabled: Boolean = false,
    val expireAfterDays: String? = null,
    val expireWarnDays: String? = null,
    val originalSha256: String? = null,
    val finalSha256: String? = null,
    val hasFinal: Boolean = false,
    val hasCertificate: Boolean = false,
    val timestampProof: OdsignProof? = null,
    val sealProof: OdsignProof? = null,
    val packageProof: Boolean = false,
    val createdAt: Instant? = null,
    val sentAt: Instant? = null,
    val voidedAt: Instant? = null,
    val declinedAt: Instant? = null,
    val documents: List<Document> = emptyList(),
    val recipients: List<OdsignRecipient> = emptyList(),
    val signedDocument: SignedDocument? = null,
    val autoArchive: Boolean = true,
    val autoArchiveOverride: Boolean? = null,
    val actions: Actions? = null,
    val appUrl: String? = null,
    val stale: Boolean = false,
    val staleReason: String? = null,
    val missing: Boolean = false,
    val lastSyncedAt: Instant? = null,
    val notice: String? = null,
) {
    data class Sender(val name: String?, val email: String?)

    data class Document(val docId: String?, val name: String, val pages: Int?, val size: Int?) {
        val id: String get() = docId ?: name
    }

    data class Actions(
        val send: Boolean = false,
        val resend: Boolean = false,
        val void: Boolean = false,
        val download: Boolean = false,
        val archive: Boolean = false,
        val sign: Boolean = false,
        val delete: Boolean = false,
        val restore: Boolean = false,
    )

    data class SignedDocument(val id: String, val description: String, val fileName: String?)

    val id: String get() = summary.id

    object Reader : LooseObjectSerializer<OdsignEnvelopeDetail>("OdsignEnvelopeDetail") {
        override fun read(o: JsonObject): OdsignEnvelopeDetail {
            val reminders = o.obj("reminders")
            val expiration = o.obj("expiration")
            val proofs = o.obj("proofs")
            return OdsignEnvelopeDetail(
                summary = OdsignEnvelope.Reader.read(o),
                message = o.str("message"),
                editable = o.bool("editable") ?: false,
                signingOrder = o.bool("signingOrder") ?: false,
                currentRoutingOrder = o.textInt("currentRoutingOrder") ?: 1,
                sender = o.obj("sender")?.let { Sender(it.str("name"), it.str("email")) },
                voidReason = o.str("voidReason"),
                remindersEnabled = reminders?.bool("enabled") ?: false,
                reminderDelayDays = reminders?.text("delayDays"),
                reminderFrequencyDays = reminders?.text("frequencyDays"),
                expirationEnabled = expiration?.bool("enabled") ?: false,
                expireAfterDays = expiration?.text("afterDays"),
                expireWarnDays = expiration?.text("warnDays"),
                originalSha256 = o.str("originalSha256"),
                finalSha256 = o.str("finalSha256"),
                hasFinal = o.bool("hasFinal") ?: false,
                hasCertificate = o.bool("hasCertificate") ?: false,
                timestampProof = proofs?.obj("timestamp")?.let { OdsignProof.read(it) },
                sealProof = proofs?.obj("seal")?.let { OdsignProof.read(it) },
                packageProof = proofs?.bool("package") ?: false,
                createdAt = o.instant("createdAt"),
                sentAt = o.instant("sentAt"),
                voidedAt = o.instant("voidedAt"),
                declinedAt = o.instant("declinedAt"),
                documents = o.array("documents")?.mapNotNull { el ->
                    (el as? JsonObject)?.let { d -> Document(d.text("id"), d.str("name") ?: "", d.textInt("pages"), d.textInt("size")) }
                } ?: emptyList(),
                recipients = o.array("recipients")?.mapIndexedNotNull { i, el -> (el as? JsonObject)?.let { OdsignRecipient.read(it, i) } } ?: emptyList(),
                signedDocument = o.obj("signedDocument")?.let { s ->
                    s.text("id")?.let { SignedDocument(it, s.str("description") ?: "", s.str("fileName")) }
                },
                autoArchive = o.bool("autoArchive") ?: true,
                autoArchiveOverride = o.bool("autoArchiveOverride"),
                actions = o.obj("actions")?.let { a ->
                    Actions(
                        send = a.bool("send") ?: false, resend = a.bool("resend") ?: false, void = a.bool("void") ?: false,
                        download = a.bool("download") ?: false, archive = a.bool("archive") ?: false, sign = a.bool("sign") ?: false,
                        delete = a.bool("delete") ?: false, restore = a.bool("restore") ?: false,
                    )
                },
                appUrl = o.str("appUrl"),
                stale = o.bool("stale") ?: false,
                staleReason = o.str("staleReason"),
                missing = o.bool("missing") ?: false,
                lastSyncedAt = o.instant("lastSyncedAt"),
                notice = o.str("notice"),
            )
        }
    }
}

/** Evento da trilha de auditoria do ODSign. */
@Serializable(with = OdsignAuditEvent.Reader::class)
data class OdsignAuditEvent(
    val eventId: String? = null,
    val action: String? = null,
    val actionLabel: String? = null,
    val description: String? = null,
    val actorName: String? = null,
    val actorEmail: String? = null,
    val source: String? = null,
    val ip: String? = null,
    val envelopeStatus: String? = null,
    val documentSha256: String? = null,
    val createdAt: Instant? = null,
) {
    val id: String get() = eventId ?: "${action ?: "evento"}-${createdAt?.toEpochMilli() ?: 0}"

    object Reader : LooseObjectSerializer<OdsignAuditEvent>("OdsignAuditEvent") {
        override fun read(o: JsonObject) = OdsignAuditEvent(
            eventId = o.text("id"),
            action = o.str("action"),
            actionLabel = o.str("actionLabel"),
            description = o.str("description"),
            actorName = o.str("actorName"),
            actorEmail = o.str("actorEmail"),
            source = o.str("source"),
            ip = o.str("ip"),
            envelopeStatus = o.str("envelopeStatus"),
            documentSha256 = o.str("documentSha256"),
            createdAt = o.instant("createdAt"),
        )
    }
}

@Serializable
data class OdsignEventsPage(val items: List<OdsignAuditEvent> = emptyList())

/** Contadores das situações, Excluídos e `unseen` (avisos de envelopes não abertos). */
@Serializable(with = OdsignCounts.Reader::class)
data class OdsignCounts(
    val all: Int = 0,
    val action: Int = 0,
    val drafts: Int = 0,
    val progress: Int = 0,
    val completed: Int = 0,
    val expiring: Int = 0,
    val closed: Int = 0,
    val deleted: Int = 0,
    val unseen: Int = 0,
) {
    fun count(situation: String): Int = when (situation) {
        "progress" -> progress
        "expiring" -> expiring
        "completed" -> completed
        "drafts" -> drafts
        "closed" -> closed
        "deleted" -> deleted
        "action" -> action
        else -> all
    }

    object Reader : LooseObjectSerializer<OdsignCounts>("OdsignCounts") {
        override fun read(o: JsonObject): OdsignCounts {
            fun n(k: String) = o.textInt(k) ?: 0
            return OdsignCounts(n("all"), n("action"), n("drafts"), n("progress"), n("completed"), n("expiring"), n("closed"), n("deleted"), n("unseen"))
        }
    }
}

@Serializable(with = OdsignSyncResult.Reader::class)
data class OdsignSyncResult(val imported: Int = 0, val updated: Int = 0) {
    object Reader : LooseObjectSerializer<OdsignSyncResult>("OdsignSyncResult") {
        override fun read(o: JsonObject) = OdsignSyncResult(o.textInt("imported") ?: 0, o.textInt("updated") ?: 0)
    }
}

@Serializable
data class OdsignDeleteResult(val ok: Boolean = false, val voided: Boolean = false, val notice: String? = null)

@Serializable
data class OdsignArchiveResult(val document: Doc, val envelope: OdsignEnvelopeDetail) {
    @Serializable
    data class Doc(val id: String, val description: String = "", val fileName: String? = null)
}

/** Filtros da lista (`Schemas::listQuery`). */
data class OdsignListQuery(
    val folder: String = "all",
    val q: String? = null,
    val status: List<String> = emptyList(),
    val period: String = "all",
    val sender: String = "all",
    val contactId: String? = null,
    val matterId: String? = null,
    val sort: String = "updated",
    val dir: String = "desc",
    val limit: Int = 30,
) {
    fun items(cursor: String? = null): List<Pair<String, String>> = net.orvya.kit.query {
        add("folder", folder)
        add("q", q.nilIfBlank)
        add("status", if (status.isEmpty()) null else status.joinToString(","))
        add("period", period)
        add("sender", sender)
        add("contactId", contactId)
        add("matterId", matterId)
        add("sort", sort)
        add("dir", dir)
        add("limit", limit)
        add("cursor", cursor)
    }
}

/** Destinatário montado no Configurar envelope (o formato que `Schemas::envelope` valida). */
@Serializable
data class OdsignRecipientInput(
    val name: String,
    val email: String? = null,
    val type: String = "signer",
    val routingOrder: Int? = null,
    val channel: String = "email",
    val phone: String? = null,
    val authMethod: String? = null,
    val requireTaxId: Boolean = false,
    val whatsappAuth: Boolean = false,
    val smsAuth: Boolean = false,
    val signAs: List<String> = emptyList(),
    val signAsLabel: String? = null,
    val initials: Boolean = false,
    val attachmentRequests: List<AttachmentRequest> = emptyList(),
    val contactId: String? = null,
) {
    @Serializable
    data class AttachmentRequest(val name: String, val help: String? = null, val required: Boolean = true)
}

/** Campo posicionado no documento (pontos PDF a partir do canto superior esquerdo). */
@Serializable
data class OdsignFieldInput(
    val recipientIndex: Int,
    val documentIndex: Int = 0,
    val type: String = "signature",
    val page: Int = 1,
    val x: Double = 0.0,
    val y: Double = 0.0,
    val width: Double? = null,
    val height: Double? = null,
    val required: Boolean = true,
)

/** `payload` do `POST odsign/envelopes`. `documents`: `upload:<n>`, `document:<id>` ou `odsign:<id>` na ordem do envelope. */
@Serializable
data class OdsignEnvelopeDraft(
    val subject: String,
    val message: String? = null,
    val signingOrder: Boolean = false,
    val send: Boolean = false,
    val documents: List<String> = emptyList(),
    val recipients: List<OdsignRecipientInput> = emptyList(),
    val fields: List<OdsignFieldInput> = emptyList(),
    val contactId: String? = null,
    val matterId: String? = null,
    val autoArchive: Boolean? = null,
)

/** Arquivo novo do envelope (multipart `files[]`). */
class OdsignUpload(val fileName: String, val data: ByteArray, val mimeType: String)

/** Documento já guardado no Orvya para incluir no envelope (`GET /documents`; links não entram). */
@Serializable(with = OdsignOrvyaDocument.Reader::class)
data class OdsignOrvyaDocument(
    val id: String,
    val description: String = "",
    val fileName: String? = null,
    val sizeBytes: Int? = null,
    val kind: String? = null,
) {
    /** Nome no envelope: o arquivo, ou o documento padrão em PDF. */
    val name: String get() = fileName ?: "$description.pdf"
    val fileExtension: String get() = name.substringAfterLast('.', "").lowercase()

    object Reader : LooseObjectSerializer<OdsignOrvyaDocument>("OdsignOrvyaDocument") {
        override fun read(o: JsonObject) = OdsignOrvyaDocument(
            id = o.text("id") ?: throw SerializationException("Documento sem id"),
            description = o.str("description") ?: "",
            fileName = o.str("fileName"),
            sizeBytes = o.textInt("sizeBytes"),
            kind = o.str("kind"),
        )
    }
}

/** Dados do contato para preencher um destinatário. */
data class OdsignContactPrefill(val id: String, val name: String, val email: String?, val phone: String?)
