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

/**
 * Créditos do Captain no mês (`credits` do status, desde o web 2.6.0): os do plano (ou o teto do escritório, se for menor),
 * os gastos e o que sobra, com fração. `low` a partir de 20% do total; `blocked` quando zerou (o Captain para até o dia 1º).
 */
@Serializable
data class CaptainCredits(
    val total: Double = 0.0,
    val used: Double = 0.0,
    val left: Double = 0.0,
    val low: Boolean = false,
    val blocked: Boolean = false,
) {
    /** Parte usada, de 0 a 1 (a barra da folha Conversas). */
    val usedFraction: Float get() = if (total > 0) (used / total).toFloat().coerceIn(0f, 1f) else if (blocked) 1f else 0f
}

/**
 * `GET /captain/status`: `available` (plano), `ready` (chave da plataforma), `canUse` (quem usa e com créditos no mês), as
 * funcionalidades e os créditos do mês.
 */
@Serializable
data class CaptainStatus(
    val available: Boolean = false,
    val ready: Boolean = false,
    val canUse: Boolean = false,
    val features: Map<String, Boolean> = emptyMap(),
    val credits: CaptainCredits? = null,
    val reason: String? = null,
) {
    /**
     * O Captain aparece (a aba da barra de baixo e os atalhos dos detalhes): no plano e liberado para a pessoa, ou sem
     * créditos no mês (o servidor manda `canUse = false` com `credits.blocked`): aí ele aparece com o aviso e o campo travado.
     */
    val visible: Boolean get() = available && (canUse || blocked)

    /** Pode usar (perguntar, resumir, analisar): Captain no plano e liberado para a pessoa, com créditos no mês. */
    val usable: Boolean get() = available && canUse

    /** Os créditos do mês acabaram. */
    val blocked: Boolean get() = credits?.blocked == true

    /** Funcionalidade ligada em Configurações › Captain (ausente conta como ligada, como no servidor). */
    fun feature(key: String): Boolean = features[key] != false

    /** Pode pedir agora (pronto, liberado para a pessoa e com a funcionalidade ligada). */
    fun canRun(feature: String): Boolean = usable && ready && feature(feature)
}

/** Créditos para ler, como o `formatCredits` do web. */
object CaptainCreditsFormat {
    /** Inteiro sem casas, fração com uma casa, arredondando para baixo, com a vírgula: "12", "3,5", "1.250". */
    fun number(value: Double): String {
        val floored = runCatching { java.math.BigDecimal(value.toString()).setScale(1, java.math.RoundingMode.FLOOR) }
            .getOrElse { java.math.BigDecimal.ZERO }
        val f = java.text.NumberFormat.getNumberInstance(BR.locale)
        f.minimumFractionDigits = 0
        f.maximumFractionDigits = 1
        f.roundingMode = java.math.RoundingMode.FLOOR
        return f.format(floored)
    }

    /** "1 crédito", "3,5 créditos", "0 créditos". */
    fun credits(value: Double): String {
        val n = number(value)
        return "$n ${if (n == "1") "crédito" else "créditos"}"
    }

    /** O aviso de poucos créditos no chat. */
    fun lowWarning(c: CaptainCredits): String =
        "Restam ${number(c.left)} dos ${number(c.total)} créditos do Captain neste mês. Quando acabarem, ele volta a responder no dia 1º."

    /** "X de Y créditos usados neste mês" (a folha Conversas). */
    fun usage(c: CaptainCredits): String = "${number(c.used)} de ${number(c.total)} créditos usados neste mês"

    /** Motivo quando os créditos acabaram (o `reason` do servidor, na falta dele). */
    const val BLOCKED = "Os créditos do Captain deste mês acabaram. Eles voltam no dia 1º do próximo mês."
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

/**
 * Consumo do mês (`GET /captain/account`, só administradores), em créditos desde o web 2.6.0: os do plano, o total do mês
 * (com o teto do escritório), os usados, o que sobra e as respostas. Campos ausentes (servidor antigo) ficam no padrão.
 */
@Serializable
data class CaptainUsage(
    val month: String = "",
    val actions: Int = 0,
    val planCredits: Double = 0.0,
    val total: Double = 0.0,
    val used: Double = 0.0,
    val left: Double = 0.0,
    val low: Boolean = false,
    val blocked: Boolean = false,
) {
    val credits: CaptainCredits get() = CaptainCredits(total, used, left, low, blocked)
}

@Serializable
data class CaptainAccountView(
    val available: Boolean = false,
    val ready: Boolean = false,
    /** Teto do próprio escritório, em créditos por mês (`null`: só os do plano). */
    val monthlyCreditLimit: Double? = null,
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

/** Mensagens claras para os erros do Captain (créditos do mês, funcionalidade desligada, plano). */
object CaptainErrors {
    fun message(code: String?, fallback: String?): String = when (code) {
        // Créditos do mês acabados: só o motivo (a 2.6.0 não vende créditos extras; eles voltam no dia 1º).
        "PLAN_LIMIT_REACHED" -> fallback?.takeIf { it.isNotBlank() } ?: CaptainCreditsFormat.BLOCKED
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

    /** A conversa com o título que o Captain deu a ela (chega depois do `done` da primeira resposta). */
    data class Chat(val chat: CaptainChat) : CaptainEvent()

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
                "chat" -> Chat(obj("chat", CaptainChat.serializer()) ?: return null)
                else -> null
            }
        }
    }
}

/**
 * Mensagem nova do chat (`POST /captain/chat/messages`). `deep`: Análise profunda (a resposta vai para a rota mais cuidadosa);
 * só vai no corpo quando ligada.
 */
@Serializable
data class CaptainSend(
    val chatId: String? = null,
    val content: String? = null,
    val mentions: List<CaptainMentionRef>? = null,
    val skill: String? = null,
    val regenerate: Boolean? = null,
    val deep: Boolean? = null,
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

    /** Triagem guardada das publicações da lista (lida sem gastar créditos); publicação sem triagem fica de fora. */
    suspend fun triageList(ids: List<String>): Map<String, CaptainTriageSummary> {
        if (ids.isEmpty()) return emptyMap()
        return client.send<CaptainTriageList>(Endpoint.get("/captain/publications/triage", listOf("ids" to ids.distinct().take(200).joinToString(",")))).items
    }

    /** Triagem guardada de uma publicação (`null` enquanto não houver), sem gastar créditos. */
    suspend fun triage(publicationId: String): CaptainPublicationTriage? =
        client.send<CaptainStoredTriage>(Endpoint.get("/captain/publications/$publicationId/triage")).triage

    /** "Resumir e sugerir prazo": usa créditos do Captain do mês e guarda a análise. */
    suspend fun analyzePublication(publicationId: String): CaptainPublicationTriage =
        client.send(Endpoint.post("/captain/tasks/publications/$publicationId"))

    /** "Resumir processo": usa créditos do Captain do mês. */
    suspend fun summarizeMatter(matterId: String): CaptainMatterSummary = client.send(Endpoint.post("/captain/tasks/matters/$matterId"))

    /** Consumo do mês em créditos (só administradores). */
    suspend fun account(): CaptainAccountView = client.send(Endpoint.get("/captain/account"))

    /** Envia a mensagem (ou refaz a última resposta) e devolve a resposta em eventos. */
    fun send(body: CaptainSend): Flow<CaptainEvent> =
        client.events(Endpoint.post("/captain/chat/messages", body)).mapNotNull { CaptainEvent.parse(it) }

    /** Responde aos cartões de confirmação de uma resposta; a mesma resposta continua em eventos. */
    fun decide(messageId: String, decisions: List<CaptainDecision>): Flow<CaptainEvent> =
        client.events(Endpoint.post("/captain/chat/messages/$messageId/decide", mapOf("decisions" to decisions))).mapNotNull { CaptainEvent.parse(it) }
}
