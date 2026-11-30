@file:UseSerializers(InstantSerializer::class, LocalDateSerializer::class)

package net.orvya.feature.calculations.data

import java.time.Instant
import java.time.LocalDate
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.UseSerializers
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import net.orvya.kit.BR
import net.orvya.kit.InstantSerializer
import net.orvya.kit.LocalDateSerializer
import net.orvya.kit.OrvyaInstant
import net.orvya.kit.boolValue
import net.orvya.kit.get
import net.orvya.kit.intValue
import net.orvya.kit.parseLocalDate
import net.orvya.kit.stringValue

// Análise com IA (`/ai-analyses`): o pedido grava a análise e a fila a processa; a tela consulta a mais recente do item a
// cada 2 s enquanto ela estiver na fila ou em andamento. O resultado depende da tarefa (`kind`).

enum class AIKind(val raw: String, val label: String) {
    PUBLICATION("PUBLICATION", "Análise da publicação"),
    MATTER_SUMMARY("MATTER_SUMMARY", "Resumo do processo"),
    MOVEMENT_CLIENT("MOVEMENT_CLIENT", "Explicação do andamento ao cliente"),
    DOCUMENT("DOCUMENT", "Leitura do documento"),
    DRAFT("DRAFT", "Minuta"),
    DOCUMENT_REVIEW("DOCUMENT_REVIEW", "Revisão de peça"),
    CASE_LAW("CASE_LAW", "Pesquisa de jurisprudência");

    /** Tarefas que são um retrato do pedido (opções próprias), sem "desatualizada". */
    val isSnapshot: Boolean get() = this == DRAFT || this == CASE_LAW

    /** Tipo de item analisado. */
    val subject: AISubjectKind
        get() = when (this) {
            PUBLICATION -> AISubjectKind.PUBLICATION
            MATTER_SUMMARY, DRAFT, CASE_LAW -> AISubjectKind.MATTER
            MOVEMENT_CLIENT -> AISubjectKind.MOVEMENT
            DOCUMENT, DOCUMENT_REVIEW -> AISubjectKind.DOCUMENT
        }

    companion object {
        fun from(raw: String?): AIKind? = entries.firstOrNull { it.raw == raw }
    }
}

enum class AISubjectKind(val raw: String, val label: String) {
    MATTER("matter", "Processo"),
    DOCUMENT("document", "Documento"),
    PUBLICATION("publication", "Publicação"),
    MOVEMENT("movement", "Andamento");

    val kinds: List<AIKind> get() = AIKind.entries.filter { it.subject == this }
}

enum class AIStatus(val raw: String) {
    QUEUED("QUEUED"), RUNNING("RUNNING"), DONE("DONE"), FAILED("FAILED");

    val isPending: Boolean get() = this == QUEUED || this == RUNNING

    companion object {
        fun from(raw: String?): AIStatus = entries.firstOrNull { it.raw == raw } ?: FAILED
    }
}

object AILevel {
    fun label(v: String?): String = when (v) {
        "ALTA" -> "Alta"
        "MEDIA" -> "Média"
        "BAIXA" -> "Baixa"
        else -> v ?: ""
    }
}

/** Tipos de documento da minuta (`AiPrompts::DRAFT_TYPES`). */
object AIDraftTypes {
    val all = listOf(
        "PETICAO_INICIAL" to "Petição inicial",
        "CONTESTACAO" to "Contestação",
        "REPLICA" to "Réplica",
        "MANIFESTACAO" to "Manifestação",
        "RECURSO" to "Recurso",
        "CONTRARRAZOES" to "Contrarrazões",
        "EMBARGOS_DECLARACAO" to "Embargos de declaração",
        "ACORDO" to "Minuta de acordo",
        "NOTIFICACAO" to "Notificação extrajudicial",
        "CONTRATO_HONORARIOS" to "Contrato de honorários",
        "PROCURACAO" to "Procuração",
        "OUTRO" to "Outro documento",
    )
    const val maxDocuments = 5
}

/** Análise com IA (`AiAnalysis`); `result` fica como JSON e é lido pelo formato da tarefa. */
@Serializable
data class AIAnalysis(
    val id: String,
    @SerialName("kind") val kindRaw: String = "",
    @SerialName("status") val statusRaw: String = "FAILED",
    @SerialName("result") val rawResult: JsonElement? = null,
    val errorMessage: String? = null,
    val model: String? = null,
    val modelLabel: String? = null,
    val stale: Boolean = false,
    @SerialName("options") val rawOptions: JsonElement? = null,
    val feedback: String? = null,
    @Serializable(with = FlexIntSerializer::class) val creditsCharged: Int = 0,
    val requestedByName: String? = null,
    val createdAt: Instant? = null,
    val finishedAt: Instant? = null,
    val clientText: String? = null,
    val publishedAt: Instant? = null,
    val publishedByName: String? = null,
    val canPublish: Boolean = false,
) {
    val kind: AIKind get() = AIKind.from(kindRaw) ?: AIKind.PUBLICATION
    val status: AIStatus get() = AIStatus.from(statusRaw)
    val result: JsonElement? get() = rawResult?.takeIf { it !is JsonNull }
    val options: JsonElement? get() = rawOptions?.takeIf { it !is JsonNull }
    val isPending: Boolean get() = status.isPending

    // MARK: Leitura do resultado por tarefa

    val publication: AIPublicationResult? get() = if (kind == AIKind.PUBLICATION) result?.let { AIPublicationResult(it) } else null
    val matterSummary: AIMatterSummaryResult? get() = if (kind == AIKind.MATTER_SUMMARY) result?.let { AIMatterSummaryResult(it) } else null
    val movement: AIMovementResult? get() = if (kind == AIKind.MOVEMENT_CLIENT) result?.let { AIMovementResult(it) } else null
    val documentResult: AISectionsResult?
        get() = if (kind == AIKind.DOCUMENT || kind == AIKind.DOCUMENT_REVIEW || kind == AIKind.CASE_LAW) result?.let { AISectionsResult(it) } else null
    val draft: AIDraftResult? get() = if (kind == AIKind.DRAFT) result?.let { AIDraftResult(it) } else null

    /** Pergunta da pesquisa de jurisprudência, quando houver. */
    val question: String? get() = options["question"].stringValue
}

/** `GET /ai-analyses/latest`: a análise mais recente do item e o motivo do bloqueio (segredo de justiça, opt-out). */
@Serializable
data class AILatest(val analysis: AIAnalysis? = null, val blockedReason: String? = null)

data class AICitation(val quote: String, val page: Int?, val endPage: Int?, val url: String?, val title: String?) {
    val label: String
        get() {
            if (url != null) {
                val host = runCatching { java.net.URI(url).host }.getOrNull()
                if (host != null) return if (host.startsWith("www.")) host.drop(4) else host
            }
            if (page != null) return endPage?.let { "p. $page–$it" } ?: "p. $page"
            return "trecho"
        }
}

data class AISection(val title: String, val parts: List<Part>) {
    data class Part(val text: String, val citations: List<AICitation>)
}

data class AICaseLawFlag(val text: String, val kind: String, val court: String?, val searchURL: String?) {
    val kindLabel: String
        get() = when (kind) {
            "SUMULA_VINCULANTE" -> "Súmula vinculante"
            "SUMULA" -> "Súmula"
            "TEMA" -> "Tema"
            "DECISAO" -> "Julgado"
            "PROCESSO" -> "Processo"
            else -> kind
        }
}

private val JsonElement?.array: List<JsonElement> get() = (this as? JsonArray) ?: emptyList()

class AIPublicationResult(v: JsonElement) {
    data class Suggestion(val title: String, val type: String?, val dueDate: LocalDate?, val startAt: Instant?, val reason: String?)

    val summary: String = v["summary"].stringValue ?: ""
    val actLabel: String = v["actLabel"].stringValue ?: ""
    val actDescription: String = v["actDescription"].stringValue ?: ""
    val action: String = v["action"].stringValue ?: ""
    val urgency: String? = v["urgency"].stringValue
    val confidence: String? = v["confidence"].stringValue
    val attention: List<String> = v["attention"].strings
    val notes: List<String> = v["notes"].strings
    val suggestions: List<Suggestion> = v["suggestions"].array.map { s ->
        Suggestion(
            s["title"].stringValue ?: "", s["type"].stringValue, parseLocalDate(s["dueDate"].stringValue),
            s["startAt"].stringValue?.let { OrvyaInstant.parse(it) }, s["reason"].stringValue,
        )
    }
    val deadlineText: String? = v["deadline"].let { d ->
        val days = if (d == null || d is JsonNull) null else d["days"].intValue
        if (days == null) null else {
            val business = if (d["business"].boolValue == true) "úteis" else "corridos"
            val purpose = d["purpose"].stringValue?.let { " — $it" } ?: ""
            "$days dias $business$purpose"
        }
    }
    val hearingText: String? = v["hearing"].let { h ->
        val date = if (h == null || h is JsonNull) null else h["date"].stringValue
        if (date == null) null else {
            val whenText = listOfNotNull(parseLocalDate(date)?.let { BR.date(it) } ?: date, h["time"].stringValue).joinToString(" às ")
            listOfNotNull(h["kind"].stringValue, whenText, h["place"].stringValue).filter { it.isNotEmpty() }.joinToString(" · ")
        }
    }
}

class AIMatterSummaryResult(v: JsonElement) {
    data class Event(val date: LocalDate?, val event: String)

    val summary: String = v["summary"].stringValue ?: ""
    val current: String = v["current"].stringValue ?: ""
    val timeline: List<Event> = v["timeline"].array.map { Event(parseLocalDate(it["date"].stringValue), it["event"].stringValue ?: "") }
    val nextSteps: List<String> = v["nextSteps"].strings
    val attention: List<String> = v["attention"].strings
    val notes: List<String> = v["notes"].strings
}

class AIMovementResult(v: JsonElement) {
    val text: String = v["texto"].stringValue ?: ""
    val internalNote: String = v["internalNote"].stringValue ?: ""
    val notes: List<String> = v["notes"].strings
}

/** Fonte oficial consultada na pesquisa de jurisprudência. */
data class AISource(val url: String, val title: String)

/** Leitura, revisão de peça e jurisprudência: seções com citações. */
class AISectionsResult(v: JsonElement) {
    val sections: List<AISection> = v["sections"].array.map { s ->
        AISection(s["title"].stringValue ?: "", s["parts"].array.map { p ->
            AISection.Part(p["text"].stringValue ?: "", p["citations"].array.map { c ->
                AICitation(
                    c["quote"].stringValue ?: "", c["page"].intValue, c["endPage"].intValue,
                    c["url"].stringValue?.takeIf { it.startsWith("https://") || it.startsWith("http://") }, c["title"].stringValue,
                )
            })
        })
    }
    val citedParts: Int = v["citedParts"].intValue ?: 0
    val flags: List<AICaseLawFlag> = flags(v["flags"])
    val sources: List<AISource> = v["sources"].array.mapNotNull { s ->
        val url = s["url"].stringValue?.takeIf { it.startsWith("http") } ?: return@mapNotNull null
        AISource(url, s["title"].stringValue ?: url)
    }
    val notes: List<String> = v["notes"].strings

    companion object {
        fun flags(v: JsonElement?): List<AICaseLawFlag> = v.array.map { f ->
            AICaseLawFlag(
                f["text"].stringValue ?: "", f["kind"].stringValue ?: "", f["court"].stringValue,
                f["searchUrl"].stringValue?.takeIf { it.startsWith("http") },
            )
        }
    }
}

class AIDraftResult(v: JsonElement) {
    val title: String = v["title"].stringValue ?: ""
    val html: String = v["html"].stringValue ?: ""
    val pending: List<String> = v["pending"].strings
    val flags: List<AICaseLawFlag> = AISectionsResult.flags(v["flags"])
    val remarks: String = v["remarks"].stringValue ?: ""
    val typeLabel: String = v["typeLabel"].stringValue ?: ""
    val savedDocumentId: String? = v["savedDocumentId"].stringValue
    val notes: List<String> = v["notes"].strings
}

/** Minuta salva como documento (`POST /ai-analyses/{id}/document`). */
@Serializable
data class AIDraftSaved(val analysis: AIAnalysis, val document: Doc = Doc("")) {
    @Serializable
    data class Doc(val id: String, val description: String? = null)
}

/** Quem recebe os dados (`GET /office/ai-analysis`). */
@Serializable
data class AIOfficeSettings(val offered: Boolean = false, val providers: List<String> = emptyList()) {
    /** "o provedor de IA contratado pelo Orvya (Anthropic)" ou a lista de provedores. */
    val providerText: String
        get() {
            val list = providers.ifEmpty { listOf("Anthropic") }
            if (list.size == 1) return "o provedor de IA contratado pelo Orvya (${list[0]})"
            return "os provedores de IA contratados pelo Orvya (${list.dropLast(1).joinToString(", ")} e ${list.last()})"
        }
}

// MARK: - Créditos (somente leitura: o app não vende créditos)

@Serializable
data class AICreditCost(
    val kind: String = "",
    @SerialName("label") val rawLabel: String? = null,
    @Serializable(with = FlexIntSerializer::class) val base: Int = 0,
    @Serializable(with = FlexIntSerializer::class) val perStep: Int = 0,
    @Serializable(with = FlexIntSerializer::class) val pageStep: Int = 0,
    @Serializable(with = FlexIntSerializer::class) val includedPages: Int = 0,
) {
    val label: String get() = rawLabel ?: kind

    /** "2 créditos" ou "2 créditos até 10 páginas, +2 a cada 10 páginas". */
    val text: String
        get() {
            if (perStep <= 0) return AICredits.text(base)
            val extra = "+$perStep a cada ${if (pageStep == 1) "página" else "$pageStep páginas"}"
            if (includedPages > 0) return "${AICredits.text(base)} até ${if (includedPages == 1) "1 página" else "$includedPages páginas"}, $extra"
            return "${AICredits.text(base)}, $extra"
        }
}

@Serializable
data class AICreditBucket(
    val id: String,
    val source: String = "",
    @SerialName("sourceLabel") val rawSourceLabel: String? = null,
    @Serializable(with = FlexIntSerializer::class) val amount: Int = 0,
    @Serializable(with = FlexIntSerializer::class) val remaining: Int = 0,
    val expiresAt: Instant? = null,
    val note: String? = null,
) {
    val sourceLabel: String get() = rawSourceLabel ?: source
}

@Serializable
data class AICreditMovement(
    val id: String,
    val kind: String = "",
    @Serializable(with = FlexIntSerializer::class) val amount: Int = 0,
    @Serializable(with = FlexIntSerializer::class) val balanceAfter: Int = 0,
    val taskLabel: String? = null,
    val note: String? = null,
    val userName: String? = null,
    val createdAt: Instant? = null,
) {
    val kindLabel: String
        get() = when (kind) {
            "GRANT" -> "Crédito"
            "DEBIT" -> "Uso"
            "REFUND" -> "Devolução"
            "EXPIRE" -> "Vencimento"
            "REVOKE" -> "Estorno"
            else -> kind
        }
}

/** Saldo, origem, custos e extrato (`GET /office/ai-credits`). Pacotes, compra e pedidos em aberto não são lidos. */
@Serializable
data class AICreditsSummary(
    val active: Boolean = false,
    @Serializable(with = FlexIntSerializer::class) val balance: Int = 0,
    val buckets: List<AICreditBucket> = emptyList(),
    @Serializable(with = FlexIntSerializer::class) val monthly: Int = 0,
    val planName: String? = null,
    val renewsAt: Instant? = null,
    @Serializable(with = FlexIntSerializer::class) val usedThisMonth: Int = 0,
    val costs: List<AICreditCost> = emptyList(),
    val movements: List<AICreditMovement> = emptyList(),
) {
    fun cost(kind: AIKind): AICreditCost? = costs.firstOrNull { it.kind == kind.raw }
}

object AICredits {
    fun text(n: Int): String = if (n == 1) "1 crédito" else "${BR.integer(n)} créditos"
}

// MARK: - Itens que podem ser analisados (busca)

/** Item escolhido para a análise (processo, documento, publicação ou andamento). */
data class AISubjectItem(
    val id: String,
    val kind: AISubjectKind,
    val title: String,
    val subtitle: String? = null,
    /** Documento: a IA lê PDF, Word, texto ou documento do Orvya (o servidor confere de novo). */
    val readable: Boolean = true,
) {
    companion object {
        /** Mesmo critério de `aiReadable` do web. */
        fun isReadable(kind: String?, fileName: String?, mimeType: String?): Boolean {
            if (kind == "LINK") return false
            if (kind == "STANDARD" && fileName.isNullOrEmpty()) return true
            val mime = (mimeType ?: "").split(";").firstOrNull()?.trim()?.lowercase() ?: ""
            val name = fileName ?: ""
            val ext = if (name.contains(".")) name.substringAfterLast('.').lowercase() else ""
            val docx = "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
            val textTypes = listOf("text/plain", "text/markdown", "text/csv", "text/html", "application/rtf")
            return mime == "application/pdf" || ext == "pdf" || mime == docx || ext == "docx" || mime in textTypes ||
                ext in listOf("txt", "md", "csv", "html", "htm")
        }
    }
}

object AIText {
    /** Texto simples a partir do HTML sanitizado do servidor (andamentos e minutas). */
    fun plain(html: String): String {
        var s = html
        for (tag in listOf("</p>", "<br>", "<br/>", "<br />", "</li>", "</h1>", "</h2>", "</h3>", "</h4>", "</div>")) {
            s = s.replace(tag, "\n", ignoreCase = true)
        }
        s = s.replace("<li>", "• ", ignoreCase = true)
        s = s.replace(Regex("<[^>]+>"), "")
        val entities = mapOf("&nbsp;" to " ", "&amp;" to "&", "&lt;" to "<", "&gt;" to ">", "&quot;" to "\"", "&#39;" to "'", "&ordm;" to "º", "&ordf;" to "ª", "&sect;" to "§")
        for ((k, v) in entities) s = s.replace(k, v)
        while (s.contains("\n\n\n")) s = s.replace("\n\n\n", "\n\n")
        return s.trim()
    }
}
