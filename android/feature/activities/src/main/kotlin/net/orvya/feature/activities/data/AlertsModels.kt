@file:UseSerializers(InstantSerializer::class, LocalDateSerializer::class)

package net.orvya.feature.activities.data

import java.time.Instant
import java.time.LocalDate
import kotlinx.serialization.Serializable
import kotlinx.serialization.UseSerializers
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import net.orvya.kit.BR
import net.orvya.kit.InstantSerializer
import net.orvya.kit.LocalDateSerializer
import net.orvya.kit.OrvyaInstant
import net.orvya.kit.OrvyaJson
import net.orvya.kit.Query

// Notificações (`backend/app/Modules/Alerts`).

/** Categorias dos avisos (`ALERT_CATEGORIES`), na ordem das abas do web. */
enum class AlertCategory(val raw: String, val label: String) {
    PUBLICATION("PUBLICATION", "Publicações"),
    MOVEMENT("MOVEMENT", "Andamentos"),
    LAWSUIT("LAWSUIT", "Processos"),
    TASK("TASK", "Tarefas"),
    CALENDAR("CALENDAR", "Agenda"),
    FINANCIAL("FINANCIAL", "Financeiro"),
    CUSTOMER_PORTAL("CUSTOMER_PORTAL", "Portal do Cliente"),
    INTEGRATION("INTEGRATION", "Integração"),
    OTHER("OTHER", "Outros");

    companion object {
        fun from(raw: String?): AlertCategory? = entries.firstOrNull { it.raw == raw }
    }
}

/** Sugestão de audiência detectada num andamento (`MovementHearingSuggestion`). */
@Serializable
data class HearingSuggestion(
    val movementId: String,
    /** SCHEDULED, RESCHEDULED ou CANCELED. */
    val event: String = "",
    val title: String = "",
    val date: LocalDate? = null,
    /** "HH:mm". */
    val time: String? = null,
    val previousDate: LocalDate? = null,
    val previousTime: String? = null,
    val modality: String? = null,
    val location: String? = null,
    val courthouse: String? = null,
    val courtRoom: String? = null,
    val meetingUrl: String? = null,
    val rule: String? = null,
    val confidence: Double = 0.0,
    val excerpt: String? = null,
    /** CREATE, RESCHEDULE ou CANCEL. */
    val action: String = "",
    val activities: List<Candidate> = emptyList(),
    val canApply: Boolean = false,
    /** UP, DOWN ou `null`. */
    val feedback: String? = null,
) {
    @Serializable
    data class Candidate(val id: String, val title: String = "", val startAt: Instant? = null, val canApply: Boolean = false)

    val id: String get() = movementId

    /** Abaixo disto (já ajustada pelos votos) a sugestão pede conferência. */
    val isLowConfidence: Boolean get() = confidence < 0.5 && feedback != "UP"

    val actionLabel: String
        get() = when (action) {
            "CREATE" -> "Criar audiência"
            "RESCHEDULE" -> "Redesignar audiência"
            "CANCEL" -> "Cancelar audiência"
            else -> action
        }

    val eventLabel: String
        get() = when (event) {
            "SCHEDULED" -> "Audiência agendada"
            "RESCHEDULED" -> "Audiência redesignada"
            "CANCELED" -> "Audiência cancelada"
            else -> event
        }

    /** "Criar audiência · 10/12/2026 · 14:00 · Virtual". */
    val summary: String
        get() = listOfNotNull(actionLabel, date?.let { BR.date(it) }, time, modality?.let { ActivityModality.label(it) }).joinToString(" · ")
}

@Serializable
data class AlertMatterRef(val id: String, val title: String = "", val cnjNumber: String? = null)

@Serializable
data class AlertItem(
    val id: String,
    /** Texto da categoria (`AlertCategory.from` para os conhecidos). */
    val category: String = AlertCategory.OTHER.raw,
    val important: Boolean = false,
    val title: String = "",
    val body: String? = null,
    /** Rota da web (`/app/matters/{id}`, `/app/workspace?activity=ID`). */
    val link: String? = null,
    val readAt: Instant? = null,
    val createdAt: Instant = Instant.EPOCH,
    val movementMatterId: String? = null,
    val contextLabel: String? = null,
    val matter: AlertMatterRef? = null,
    val hearingSuggestions: List<HearingSuggestion> = emptyList(),
) {
    /**
     * Este aviso com a leitura e a importância devolvidas pelo servidor (as respostas de marcar não trazem o vínculo nem as
     * sugestões decoradas da lista).
     */
    fun applying(server: AlertItem): AlertItem = copy(readAt = server.readAt, important = server.important)

    val isUnread: Boolean get() = readAt == null
    val categoryValue: AlertCategory get() = AlertCategory.from(category) ?: AlertCategory.OTHER

    /** Vínculo exibido abaixo do título: contexto, número CNJ e título do processo, sem repetir (`alertContextLabel`). */
    val contextText: String?
        get() {
            val parts = mutableListOf<String>()
            val candidates = listOf(
                if (contextLabel == matter?.title) null else contextLabel,
                matter?.cnjNumber?.let { BR.cnj(it) },
                matter?.title,
            )
            for (p in candidates) {
                val t = p?.trim()
                if (t.isNullOrEmpty()) continue
                val formatted = formatText(t)
                if (formatted !in parts) parts += formatted
            }
            return if (parts.isEmpty()) null else parts.joinToString(" · ")
        }

    companion object {
        private val cnjRegex = Regex("\\b\\d{20}\\b")

        /** Números CNJ (20 dígitos) embutidos no texto ficam formatados. */
        fun formatText(text: String): String = cnjRegex.replace(text) { BR.cnj(it.value) }
    }
}

@Serializable
data class AlertCounts(val unread: Int = 0, val important: Int = 0, val byCategory: Map<String, Int> = emptyMap())

/** Filtros de `GET /alerts`. */
data class AlertListQuery(
    val category: AlertCategory? = null,
    val importantOnly: Boolean = false,
    val read: ReadFilter = ReadFilter.UNREAD,
    val limit: Int = 30,
    val cursor: String? = null,
) {
    enum class ReadFilter { ALL, UNREAD, READ }

    val queryItems: List<Pair<String, String>>
        get() = Query().apply {
            add("category", category?.raw)
            if (importantOnly) add("important", true)
            when (read) {
                ReadFilter.UNREAD -> add("unread", true)
                ReadFilter.READ -> add("read", true)
                ReadFilter.ALL -> Unit
            }
            add("limit", limit)
            add("cursor", cursor)
        }.items
}

@Serializable
data class AlertBulkResult(val updated: Int = 0)

@Serializable
data class HearingFeedbackResult(val ok: Boolean = false, val vote: String? = null)

/** Sugestões do processo: o serviço devolve um mapa por andamento (objeto) ou lista vazia. */
object AlertsMatterHearingSuggestions {
    fun parse(root: JsonElement): List<HearingSuggestion> {
        val items = (root as? JsonObject)?.get("items") ?: return emptyList()
        return when (items) {
            is JsonArray -> runCatching { OrvyaJson.decodeFromJsonElement(ListSerializer(HearingSuggestion.serializer()), items) }.getOrDefault(emptyList())
            is JsonObject -> items.values.mapNotNull { runCatching { OrvyaJson.decodeFromJsonElement(HearingSuggestion.serializer(), it) }.getOrNull() }
                .sortedByDescending { it.date?.toString() ?: "" }
            else -> emptyList()
        }
    }
}

/** `createdAt` no formato da API (marca como lida). */
internal fun Instant.apiString(): String = OrvyaInstant.format(this)
