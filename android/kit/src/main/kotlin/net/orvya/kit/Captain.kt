@file:UseSerializers(InstantSerializer::class, LocalDateSerializer::class)

package net.orvya.kit

import java.time.Instant
import java.time.LocalDate
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.mapNotNull
import kotlinx.serialization.Serializable
import kotlinx.serialization.UseSerializers
import kotlinx.serialization.json.JsonObject

// Captain no app do escritório (`backend/app/Modules/Captain/Office`): situação, triagem guardada das publicações, tarefas
// de resposta única (publicação e processo) e o chat, com a resposta em eventos (SSE).

/** `GET /captain/status`: `available` (plano), `ready` (chave da plataforma), `canUse` (quem usa) e as funcionalidades. */
@Serializable
data class CaptainStatus(
    val available: Boolean = false,
    val ready: Boolean = false,
    val canUse: Boolean = false,
    val features: Map<String, Boolean> = emptyMap(),
    val reason: String? = null,
) {
    /** O chat e os botões aparecem: Captain no plano e a pessoa pode usar (indisponível mostra o motivo no chat). */
    val usable: Boolean get() = available && canUse

    /** Funcionalidade ligada em Configurações › Captain (ausente conta como ligada, como no servidor). */
    fun feature(key: String): Boolean = features[key] != false

    /** Pode pedir agora (pronto, liberado para a pessoa e com a funcionalidade ligada). */
    fun canRun(feature: String): Boolean = usable && ready && feature(feature)
}

/** Habilidade do `/` (`chat/config`). `mention`: o tipo de item que ela pede com @. */
@Serializable
data class CaptainSkill(
    val id: String,
    val label: String = "",
    val group: String = "",
    val description: String = "",
    val mention: String? = null,
    val placeholder: String = "",
)

/** `GET /captain/chat/config`. */
@Serializable
data class CaptainChatConfig(
    val status: CaptainStatus = CaptainStatus(),
    val skills: List<CaptainSkill> = emptyList(),
    val mentionTypes: List<String> = emptyList(),
)

/** Item citável com @ (`chat/mentions`) e item citado numa mensagem (`mentions` da mensagem). */
@Serializable
data class CaptainMentionItem(val type: String, val id: String, val label: String = "", val sublabel: String? = null) {
    companion object {
        val TYPE_LABELS = mapOf(
            "matter" to "Processo", "contact" to "Contato", "activity" to "Atividade", "document" to "Documento", "publication" to "Publicação",
        )
        val TYPE_ICONS = mapOf(
            "matter" to "folder", "contact" to "person", "activity" to "calendar", "document" to "doc.on.doc", "publication" to "doc.text",
        )
    }
}

/** Conversa do chat. */
@Serializable
data class CaptainChat(
    val id: String,
    val title: String = "",
    val pinned: Boolean = false,
    val lastMessageAt: Instant? = null,
    val createdAt: Instant? = null,
)

/** Linha "o que muda" de um cartão de confirmação (`before` → `after`). */
@Serializable
data class CaptainChange(val label: String = "", val before: String? = null, val after: String? = null)

/** Resultado de uma alteração confirmada (`href` do item gravado). */
@Serializable
data class CaptainApprovalResult(val href: String? = null, val label: String? = null)

/**
 * Cartão de confirmação de uma alteração pedida pelo Captain. `state`: requested (esperando a pessoa), done, failed, denied,
 * skipped ou expired. `callId` é o que vai na decisão.
 */
@Serializable
data class CaptainApproval(
    val state: String = "requested",
    val title: String = "",
    val item: String? = null,
    val changes: List<CaptainChange> = emptyList(),
    val warning: String? = null,
    val danger: Boolean = false,
    val runId: String? = null,
    val callId: String? = null,
    val error: String? = null,
    val result: CaptainApprovalResult? = null,
) {
    val pending: Boolean get() = state == "requested" && callId != null
}

/** Parte de uma mensagem: `text`, `tool` (consulta, com o resumo e, nas alterações, o cartão) ou `attachment` (anexo). */
@Serializable
data class CaptainPart(
    val type: String = "text",
    val text: String? = null,
    val name: String? = null,
    val label: String? = null,
    val summary: String? = null,
    val approval: CaptainApproval? = null,
    val mime: String? = null,
    val size: Long? = null,
)

/**
 * Proposta mostrada como cartão: atividade (`type` DEADLINE, TASK, HEARING, EVENT, com `date` e `time`) para conferir e
 * salvar no formulário, ou minuta (`type` DOCUMENT, com `content`).
 */
@Serializable
data class CaptainProposal(
    val type: String = "",
    val title: String = "",
    val titleItemId: String? = null,
    val date: String? = null,
    val time: String? = null,
    val matterId: String? = null,
    val matterTitle: String? = null,
    val description: String? = null,
    val content: String? = null,
    val contactId: String? = null,
    val contactName: String? = null,
) {
    val isDocument: Boolean get() = type == "DOCUMENT"
    val dueDate: LocalDate? get() = parseLocalDate(date)
}

/** Mensagem da conversa. `role`: USER ou ASSISTANT; `status` da resposta: OK, STOPPED ou FAILED. */
@Serializable
data class CaptainMessage(
    val id: String,
    val role: String = "USER",
    val content: String = "",
    val parts: List<CaptainPart> = emptyList(),
    val mentions: List<CaptainMentionItem> = emptyList(),
    val skill: String? = null,
    val proposals: List<CaptainProposal> = emptyList(),
    val status: String? = null,
    val error: String? = null,
    val createdAt: Instant? = null,
) {
    val isUser: Boolean get() = role == "USER"
}

/** `GET /captain/chats/{id}`. */
@Serializable
data class CaptainChatDetail(val chat: CaptainChat, val messages: List<CaptainMessage> = emptyList())

/** Prazo sugerido na lista (`dueDate` no formato da API). */
@Serializable
data class CaptainTriageDeadline(val title: String = "", val dueDate: String? = null) {
    val date: LocalDate? get() = parseLocalDate(dueDate)
}

/** Resumo da triagem guardada de uma publicação na lista (`GET /captain/publications/triage?ids=`). */
@Serializable
data class CaptainTriageSummary(
    val urgency: String = "MEDIA",
    val actLabel: String = "",
    val actDescription: String = "",
    val summary: String = "",
    val deadline: CaptainTriageDeadline? = null,
    val automatic: Boolean = false,
)

@Serializable
data class CaptainTriageList(val items: Map<String, CaptainTriageSummary> = emptyMap())

/** Atividade sugerida pela análise da publicação (DEADLINE com `dueDate`, HEARING/EVENT com `startAt`, TASK). */
@Serializable
data class CaptainSuggestion(
    val type: String = "",
    val title: String = "",
    val dueDate: String? = null,
    val startAt: Instant? = null,
    val reason: String? = null,
) {
    val date: LocalDate? get() = parseLocalDate(dueDate)
}

@Serializable
data class CaptainDeadlineInfo(val days: Int = 0, val business: Boolean = true, val purpose: String = "", val basis: String = "")

@Serializable
data class CaptainHearing(val date: String? = null, val time: String? = null, val kind: String = "", val place: String = "")

/** Análise da publicação: resumo, ato, providência, prazo, audiência, urgência, pontos de atenção e as sugestões. */
@Serializable
data class CaptainPublicationResult(
    val summary: String = "",
    val act: String = "",
    val actLabel: String = "",
    val actDescription: String = "",
    val action: String = "",
    val deadline: CaptainDeadlineInfo? = null,
    val hearing: CaptainHearing? = null,
    val urgency: String = "MEDIA",
    val attention: List<String> = emptyList(),
    val confidence: String = "BAIXA",
    val suggestions: List<CaptainSuggestion> = emptyList(),
)

/** Triagem guardada (`GET /captain/publications/{id}/triage`) ou pedida agora (`POST /captain/tasks/publications/{id}`). */
@Serializable
data class CaptainPublicationTriage(
    val result: CaptainPublicationResult = CaptainPublicationResult(),
    val notes: List<String> = emptyList(),
    val model: String? = null,
    val automatic: Boolean = false,
    val at: Instant? = null,
)

@Serializable
data class CaptainStoredTriage(val triage: CaptainPublicationTriage? = null)

@Serializable
data class CaptainTimelineItem(val date: String? = null, val event: String = "")

/** Resumo do processo (`POST /captain/tasks/matters/{id}`). */
@Serializable
data class CaptainMatterResult(
    val summary: String = "",
    val current: String = "",
    val timeline: List<CaptainTimelineItem> = emptyList(),
    val nextSteps: List<String> = emptyList(),
    val attention: List<String> = emptyList(),
)

@Serializable
data class CaptainMatterSummary(val result: CaptainMatterResult = CaptainMatterResult(), val notes: List<String> = emptyList(), val model: String? = null)

/** Consumo do mês (`GET /captain/account`, só administradores). */
@Serializable
data class CaptainUsage(
    val month: String = "",
    val actions: Int = 0,
    val includedActions: Int = 0,
    val extraActions: Int = 0,
    val extraActionCents: Int = 0,
)

@Serializable
data class CaptainAccountView(
    val available: Boolean = false,
    val ready: Boolean = false,
    val monthlyActionLimit: Int? = null,
    val usage: CaptainUsage? = null,
)

/** Urgência da triagem em português. */
object CaptainUrgency {
    fun label(u: String): String = when (u) {
        "ALTA" -> "Urgente"
        "BAIXA" -> "Baixa"
        else -> "Média"
    }
}

/** Mensagens claras para os erros do Captain (franquia, funcionalidade desligada, plano). */
object CaptainErrors {
    fun message(code: String?, fallback: String?): String = when (code) {
        "PLAN_LIMIT_REACHED" -> (fallback?.takeIf { it.isNotBlank() } ?: "O escritório usou as respostas do Captain deste mês.") +
            " As respostas extras se contratam no Orvya pelo computador."
        "CAPTAIN_FEATURE_OFF" -> fallback ?: "Esta funcionalidade do Captain está desligada em Configurações › Captain."
        "CAPTAIN_UNAVAILABLE" -> fallback ?: "O Captain não está disponível no plano do escritório."
        "CAPTAIN_NOT_READY" -> "O Captain está indisponível no momento. Tente mais tarde."
        "CAPTAIN_SECRECY" -> fallback ?: "O Captain não lê processos em segredo de justiça."
        else -> fallback?.takeIf { it.isNotBlank() } ?: "O Captain não conseguiu responder agora. Tente de novo."
    }

    fun message(error: Throwable): String = when (error) {
        is ApiError.Server -> message(error.code, error.message)
        is ApiError -> error.userMessage
        else -> ApiError.GENERIC_MESSAGE
    }
}

/** Eventos da resposta do chat (`chat/messages` e `decide`). */
sealed class CaptainEvent {
    /** A mensagem da pessoa guardada e a conversa (nova ou a mesma). */
    data class Start(val chat: CaptainChat?, val message: CaptainMessage?) : CaptainEvent()
    data class Text(val text: String) : CaptainEvent()
    data class Tool(val index: Int, val name: String, val label: String) : CaptainEvent()
    data class ToolDone(val index: Int, val summary: String?) : CaptainEvent()
    data class Proposal(val proposal: CaptainProposal) : CaptainEvent()
    data class Approval(val index: Int, val summary: String?, val approval: CaptainApproval) : CaptainEvent()
    data class Done(val message: CaptainMessage?, val chat: CaptainChat?) : CaptainEvent()
    data class Error(val message: String, val code: String?, val assistant: CaptainMessage?) : CaptainEvent()

    companion object {
        /** Converte um evento SSE; evento desconhecido ou dados inválidos ficam de fora (`null`). */
        fun parse(e: ServerSentEvent): CaptainEvent? {
            val json = runCatching { OrvyaJson.parseToJsonElement(e.data) as? JsonObject }.getOrNull() ?: return null
            fun <T> obj(key: String, s: kotlinx.serialization.KSerializer<T>): T? =
                json[key]?.takeIf { it is JsonObject }?.let { runCatching { OrvyaJson.decodeFromJsonElement(s, it) }.getOrNull() }
            return when (e.event) {
                "start" -> Start(obj("chat", CaptainChat.serializer()), obj("message", CaptainMessage.serializer()))
                "text" -> Text(json["text"].textValue ?: return null)
                "tool" -> Tool(json["index"].intValue ?: -1, json["name"].textValue ?: "", json["label"].textValue ?: "Consultando o Orvya")
                "tool_done" -> ToolDone(json["index"].intValue ?: -1, json["summary"].textValue)
                "proposal" -> Proposal(obj("proposal", CaptainProposal.serializer()) ?: return null)
                "approval" -> Approval(json["index"].intValue ?: -1, json["summary"].textValue, obj("approval", CaptainApproval.serializer()) ?: return null)
                "done" -> Done(obj("message", CaptainMessage.serializer()), obj("chat", CaptainChat.serializer()))
                "error" -> Error(
                    CaptainErrors.message(json["code"].textValue, json["message"].textValue),
                    json["code"].textValue,
                    obj("assistant", CaptainMessage.serializer()),
                )
                else -> null
            }
        }
    }
}

/** Mensagem nova do chat (`POST /captain/chat/messages`). */
@Serializable
data class CaptainSend(
    val chatId: String? = null,
    val content: String? = null,
    val mentions: List<CaptainMentionRef>? = null,
    val skill: String? = null,
    val regenerate: Boolean? = null,
)

@Serializable
data class CaptainMentionRef(val type: String, val id: String)

@Serializable
data class CaptainDecision(val callId: String, val approved: Boolean)

/** Serviço do Captain no app do escritório. */
class CaptainService(private val client: ApiClient) {
    suspend fun status(): CaptainStatus = client.send(Endpoint.get("/captain/status"))

    suspend fun chatConfig(): CaptainChatConfig = client.send(Endpoint.get("/captain/chat/config"))

    suspend fun mentions(q: String?, type: String?): List<CaptainMentionItem> =
        client.send(Endpoint.get("/captain/chat/mentions", Query().add("q", q?.trim()).add("type", type)))

    suspend fun chats(q: String? = null): List<CaptainChat> = client.send(Endpoint.get("/captain/chats", Query().add("q", q?.trim())))

    suspend fun chat(id: String): CaptainChatDetail = client.send(Endpoint.get("/captain/chats/$id"))

    suspend fun rename(id: String, title: String): CaptainChat = client.send(Endpoint.patch("/captain/chats/$id", jsonObjectOf("title" to title.trim())))

    suspend fun pin(id: String, pinned: Boolean): CaptainChat = client.send(Endpoint.patch("/captain/chats/$id", jsonObjectOf("pinned" to pinned)))

    suspend fun remove(id: String) = client.execute(Endpoint.delete("/captain/chats/$id"))

    /** Triagem guardada das publicações da lista (lida sem gastar resposta); publicação sem triagem fica de fora. */
    suspend fun triageList(ids: List<String>): Map<String, CaptainTriageSummary> {
        if (ids.isEmpty()) return emptyMap()
        return client.send<CaptainTriageList>(Endpoint.get("/captain/publications/triage", listOf("ids" to ids.distinct().take(200).joinToString(",")))).items
    }

    /** Triagem guardada de uma publicação (`null` enquanto não houver), sem gastar resposta. */
    suspend fun triage(publicationId: String): CaptainPublicationTriage? =
        client.send<CaptainStoredTriage>(Endpoint.get("/captain/publications/$publicationId/triage")).triage

    /** "Resumir e sugerir prazo": gasta uma resposta do Captain e guarda a análise. */
    suspend fun analyzePublication(publicationId: String): CaptainPublicationTriage =
        client.send(Endpoint.post("/captain/tasks/publications/$publicationId"))

    /** "Resumir processo": gasta uma resposta do Captain. */
    suspend fun summarizeMatter(matterId: String): CaptainMatterSummary = client.send(Endpoint.post("/captain/tasks/matters/$matterId"))

    /** Consumo do mês (só administradores). */
    suspend fun account(): CaptainAccountView = client.send(Endpoint.get("/captain/account"))

    /** Envia a mensagem (ou refaz a última resposta) e devolve a resposta em eventos. */
    fun send(body: CaptainSend): Flow<CaptainEvent> =
        client.events(Endpoint.post("/captain/chat/messages", body)).mapNotNull { CaptainEvent.parse(it) }

    /** Responde aos cartões de confirmação de uma resposta; a mesma resposta continua em eventos. */
    fun decide(messageId: String, decisions: List<CaptainDecision>): Flow<CaptainEvent> =
        client.events(Endpoint.post("/captain/chat/messages/$messageId/decide", mapOf("decisions" to decisions))).mapNotNull { CaptainEvent.parse(it) }
}
