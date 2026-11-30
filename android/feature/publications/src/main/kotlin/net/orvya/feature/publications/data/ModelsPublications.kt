@file:UseSerializers(InstantSerializer::class, LocalDateSerializer::class)

package net.orvya.feature.publications.data

import java.time.Instant
import java.time.LocalDate
import kotlinx.serialization.KSerializer
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationException
import kotlinx.serialization.UseSerializers
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.descriptors.SerialDescriptor
import kotlinx.serialization.encoding.Decoder
import kotlinx.serialization.encoding.Encoder
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonDecoder
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonEncoder
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonObject
import net.orvya.kit.ActivityType
import net.orvya.kit.ApiError
import net.orvya.kit.InstantSerializer
import net.orvya.kit.LocalDateSerializer
import net.orvya.kit.OrvyaInstant
import net.orvya.kit.OrvyaJson
import net.orvya.kit.arrayValue
import net.orvya.kit.get
import net.orvya.kit.iso
import net.orvya.kit.jsonObjectOf

// Publicações (módulo Publications do backend): lista, página da publicação, tratamento, importação e pesquisas em diários.

/** Abas da lista: Recebidas → Concluídas | Dispensadas (`EXCLUDED` nunca aparece). */
enum class PublicationStatus(val raw: String, val label: String, val tabLabel: String) {
    RECEIVED("RECEIVED", "Recebida", "Recebidas"),
    ASSIGNED("ASSIGNED", "Concluída", "Concluídas"),
    REJECTED("REJECTED", "Dispensada", "Dispensadas");

    companion object {
        fun from(raw: String?): PublicationStatus? = entries.firstOrNull { it.raw == raw }
    }
}

/** Período da lista (`PUBLICATION_PERIODS`). */
enum class PublicationPeriod(val raw: String, val label: String) {
    ALL("all", "Todo o período"),
    LAST7("7d", "Últimos 7 dias"),
    LAST30("30d", "Últimos 30 dias"),
    LAST90("90d", "Últimos 90 dias"),
    LAST365("365d", "Últimos 12 meses"),
}

/** Processo vinculado ou sugerido pelo CNJ (`{ id, recordNumber, label, sublabel }`). */
@Serializable
data class PublicationMatterRef(
    val id: String,
    val recordNumber: String? = null,
    val label: String = "",
    val sublabel: String? = null,
) {
    /** "Ficha 4525 - 5003147-12.2026.8.24.0060 - M de Cristo x Fabiano Camargo" (`matterTitle` do web). */
    fun fullTitle(processNumber: String? = null): String {
        val parts = mutableListOf<String>()
        if (!recordNumber.isNullOrEmpty()) parts += "Ficha $recordNumber"
        val n = if (!processNumber.isNullOrEmpty()) processNumber else sublabel
        if (!n.isNullOrEmpty()) parts += n
        parts += label
        return parts.joinToString(" - ")
    }
}

/** Pesquisa que capturou a publicação (só na página da publicação). */
@Serializable
data class PublicationSearchRef(
    val id: String,
    val name: String = "",
    val oabNumber: String? = null,
    val oabUf: String? = null,
)

/** Atividade criada a partir da publicação (página da publicação, só as que a pessoa vê). */
@Serializable
data class PublicationActivity(
    val id: String,
    val type: String = "",
    val title: String = "",
    val status: String = "",
    val dueDate: LocalDate? = null,
    val startAt: Instant? = null,
    val allDay: Boolean? = null,
    val responsibleName: String? = null,
) {
    val activityType: ActivityType? get() = ActivityType.from(type)
}

/** Item da lista (`GET /publications`) e, com `search`/`activities`, a página da publicação (`GET /publications/{id}`). */
@Serializable
data class Publication(
    val id: String,
    val searchId: String? = null,
    val source: String = "",
    val publishedAt: Instant = Instant.EPOCH,
    val journal: String? = null,
    val content: String = "",
    val cnjNumber: String? = null,
    val cnjFormatted: String? = null,
    val status: String = "",
    val matterId: String? = null,
    val matter: PublicationMatterRef? = null,
    val matterSuggestion: PublicationMatterRef? = null,
    val treatedById: String? = null,
    val treatedByName: String? = null,
    val treatedAt: Instant? = null,
    val activitiesCount: Int = 0,
    val hasAiAnalysis: Boolean? = null,
    val createdAt: Instant? = null,
    /** Só na página da publicação. */
    val search: PublicationSearchRef? = null,
    /** Só na página da publicação: as atividades que a pessoa vê (`activitiesCount` conta todas). */
    val activities: List<PublicationActivity>? = null,
) {
    val statusValue: PublicationStatus? get() = PublicationStatus.from(status)

    /** O número exibido: o formatado ou os dígitos. */
    val processNumber: String? get() = cnjFormatted?.takeIf { it.isNotEmpty() } ?: cnjNumber?.takeIf { it.isNotEmpty() }

    /** O vinculado ou, sem vínculo, o sugerido pelo mesmo número. */
    val linkedOrSuggested: PublicationMatterRef? get() = matter ?: matterSuggestion

    /** "Captura automática do DJEN" / "Importação manual". */
    val sourceLabel: String
        get() = when (source) {
            "DJEN" -> "Captura automática do DJEN"
            "IMPORT" -> "Importação manual"
            else -> source
        }
}

/** Contadores das abas (`GET /publications/counts`). */
@Serializable
data class PublicationCounts(
    @SerialName("RECEIVED") val received: Int = 0,
    @SerialName("ASSIGNED") val assigned: Int = 0,
    @SerialName("REJECTED") val rejected: Int = 0,
    val searches: Int = 0,
) {
    fun count(status: PublicationStatus): Int = when (status) {
        PublicationStatus.RECEIVED -> received
        PublicationStatus.ASSIGNED -> assigned
        PublicationStatus.REJECTED -> rejected
    }

    val isEmpty: Boolean get() = received + assigned + rejected == 0
}

/** Anterior e próxima na lista de origem; `position` é nula quando a publicação já saiu dela. */
@Serializable
data class PublicationNeighbors(
    val previousId: String? = null,
    val nextId: String? = null,
    val position: Int? = null,
    val total: Int = 0,
)

/** Atividade sugerida pelas regras do texto (`PublicationRules::suggestFromText`). */
@Serializable
data class PublicationSuggestion(
    val type: String = "",
    val title: String = "",
    val dueDate: LocalDate? = null,
    val startAt: Instant? = null,
    val reason: String? = null,
) {
    val activityType: ActivityType? get() = ActivityType.from(type)
}

@Serializable
internal data class PublicationSuggestionsResponse(val suggestions: List<PublicationSuggestion> = emptyList())

/** Atividade a criar na conclusão (`createActivities[]` de `POST /publications/{id}/assign`). */
data class PublicationActivityInput(
    val type: ActivityType,
    val title: String,
    /** Prazo e tarefa: `AAAA-MM-DD`. */
    val dueDate: LocalDate?,
    /** Audiência e evento: instante com fuso. */
    val startAt: Instant?,
    val responsibleId: String,
) {
    /** Como o iOS: `dueDate` e `startAt` vão sempre, com `null` explícito quando vazios. */
    fun toJson(): JsonObject = jsonObjectOf(
        "type" to type.raw,
        "title" to title,
        "dueDate" to (dueDate?.iso ?: JsonNull),
        "startAt" to (startAt?.let { OrvyaInstant.format(it) } ?: JsonNull),
        "responsibleId" to responsibleId,
    )
}

/** Corpo de `POST /publications/{id}/assign`. */
data class PublicationAssignInput(
    val matterId: String,
    val createActivities: List<PublicationActivityInput> = emptyList(),
    val workflowId: String? = null,
) {
    fun toJson(): JsonObject = jsonObjectOf(
        "matterId" to matterId,
        "createActivities" to JsonArray(createActivities.map { it.toJson() }),
        "workflowId" to (workflowId ?: JsonNull),
    )
}

/** Atividade criada pela conclusão (`createdActivities[]`). */
@Serializable
data class PublicationCreatedActivity(
    val id: String,
    val type: String = "",
    val title: String = "",
    val dueDate: LocalDate? = null,
    val startAt: Instant? = null,
    val responsibleId: String? = null,
)

/** Resposta da conclusão no processo: a publicação (no mesmo objeto) e as atividades criadas. */
@Serializable(with = PublicationAssignResultSerializer::class)
data class PublicationAssignResult(
    val publication: Publication,
    val createdActivities: List<PublicationCreatedActivity> = emptyList(),
)

internal object PublicationAssignResultSerializer : KSerializer<PublicationAssignResult> {
    override val descriptor: SerialDescriptor = Publication.serializer().descriptor

    override fun deserialize(decoder: Decoder): PublicationAssignResult {
        val json = decoder as? JsonDecoder ?: throw SerializationException("Somente JSON")
        val element = json.decodeJsonElement()
        val publication = OrvyaJson.decodeFromJsonElement(Publication.serializer(), element)
        val created = element["createdActivities"]?.takeIf { it !is JsonNull }?.let {
            OrvyaJson.decodeFromJsonElement(ListSerializer(PublicationCreatedActivity.serializer()), it)
        } ?: emptyList()
        return PublicationAssignResult(publication, created)
    }

    override fun serialize(encoder: Encoder, value: PublicationAssignResult) {
        val json = encoder as? JsonEncoder ?: throw SerializationException("Somente JSON")
        val base = OrvyaJson.encodeToJsonElement(Publication.serializer(), value.publication).jsonObject
        val list = OrvyaJson.encodeToJsonElement(ListSerializer(PublicationCreatedActivity.serializer()), value.createdActivities)
        json.encodeJsonElement(JsonObject(base + ("createdActivities" to list)))
    }
}

/** "Não é do escritório": `{ id, excluded: true }`. */
@Serializable
data class PublicationExcludeResult(val id: String, val excluded: Boolean = false)

/** Linha recusada na importação. */
@Serializable
data class PublicationImportLineError(val line: Int = 0, val message: String = "")

/** Resultado da importação: as válidas são gravadas; as recusadas voltam para correção. */
@Serializable
data class PublicationImportResult(
    val imported: Int = 0,
    val rejected: Int = 0,
    val errors: List<PublicationImportLineError> = emptyList(),
    val rejectedItems: List<JsonElement> = emptyList(),
)

/** Conteúdo a importar: lista JSON (`[...]` ou `{ items }`) ou CSV com cabeçalho `data;diario;conteudo;cnj`. */
sealed class PublicationImportPayload {
    data class Items(val items: List<JsonElement>) : PublicationImportPayload()
    data class Csv(val text: String) : PublicationImportPayload()

    class ParseError(val kind: Kind) : Exception(kind.name) {
        enum class Kind { EMPTY, INVALID_JSON }
    }

    fun toJson(searchId: String? = null): JsonObject = when (this) {
        is Items -> jsonObjectOf("items" to JsonArray(items), "searchId" to searchId)
        is Csv -> jsonObjectOf("csv" to text, "searchId" to searchId)
    }

    companion object {
        /** Como o modal do web: começa com `[` ou `{` é JSON; senão, CSV. */
        fun parse(raw: String): PublicationImportPayload {
            val trimmed = raw.trim()
            if (trimmed.isEmpty()) throw ParseError(ParseError.Kind.EMPTY)
            if (trimmed.startsWith("[") || trimmed.startsWith("{")) {
                val value = runCatching { kotlinx.serialization.json.Json.parseToJsonElement(trimmed) }.getOrNull()
                    ?: throw ParseError(ParseError.Kind.INVALID_JSON)
                value.arrayValue?.let { return Items(it) }
                return Items(value["items"].arrayValue ?: emptyList())
            }
            return Csv(trimmed)
        }

        /** Erros por linha de uma recusa da lista JSON (`fieldErrors` em `items.<índice>.<campo>`), como `importLineErrors` do web. */
        fun lineErrors(error: ApiError): List<PublicationImportLineError> {
            val server = error as? ApiError.Server ?: return emptyList()
            val byLine = sortedMapOf<Int, MutableList<String>>()
            for (f in server.fieldErrors) {
                val parts = f.path.split(".", limit = 3)
                if (parts.size < 2 || parts[0] != "items") continue
                val index = parts[1].toIntOrNull() ?: continue
                val field = if (parts.size > 2) parts[2] else "linha"
                byLine.getOrPut(index + 1) { mutableListOf() } += "$field: ${f.message}"
            }
            return byLine.map { (line, messages) -> PublicationImportLineError(line, messages.joinToString("; ")) }
        }
    }
}

// MARK: - Pesquisas em diários

/** Abrangência da pesquisa (`PUBLICATION_SCOPE_LABEL`). */
enum class PublicationSearchScope(val raw: String, val label: String) {
    ALL("ALL", "Todos os diários"),
    ONE_STATE("ONE_STATE", "Um estado"),
    MANY_STATES("MANY_STATES", "Diferentes estados");

    companion object {
        fun from(raw: String?): PublicationSearchScope? = entries.firstOrNull { it.raw == raw }
    }
}

/** Nome pesquisado nos diários oficiais (`GET /publication-searches`). */
@Serializable
data class PublicationSearch(
    val id: String,
    val kind: String? = null,
    val personKind: String = "PF",
    val name: String = "",
    val homonymRisk: Boolean = false,
    val oabNumber: String? = null,
    val oabUf: String? = null,
    val cpf: String? = null,
    val scope: String = "ALL",
    val states: List<String> = emptyList(),
    val recipientIds: List<String> = emptyList(),
    val isActive: Boolean = true,
    val activeFrom: Instant? = null,
    val createdAt: Instant? = null,
    val lastSyncAt: Instant? = null,
    val lastError: String? = null,
    val lastErrorAt: Instant? = null,
) {
    val scopeValue: PublicationSearchScope? get() = PublicationSearchScope.from(scope)
    val isPerson: Boolean get() = personKind == "PF"

    /** "Inativa", "Ativa a partir de…", "Falha na captura" ou "Ativa" (coluna Situação do web). */
    fun situation(now: Instant = Instant.now()): Situation {
        if (!isActive) return Situation.Inactive
        val from = activeFrom
        if (from != null && from > now) return Situation.Scheduled(from)
        if (!lastError.isNullOrEmpty()) return Situation.Failed(lastError)
        return Situation.Active
    }

    sealed class Situation {
        data object Inactive : Situation()
        data class Scheduled(val from: Instant) : Situation()
        data class Failed(val message: String) : Situation()
        data object Active : Situation()
    }
}

/** Lista de pesquisas com o uso do limite do plano e o provedor de captura. */
@Serializable
data class PublicationSearchList(
    val items: List<PublicationSearch> = emptyList(),
    val limit: Double? = null,
    val used: Int = 0,
    val provider: Provider = Provider(),
) {
    @Serializable
    data class Provider(val name: String? = null, val automatic: Boolean = false)

    val limitCount: Int get() = limit?.let { if (it.isFinite()) it.toInt() else Int.MAX_VALUE } ?: 0

    /** Sem vagas para um novo nome ativo. */
    val isFull: Boolean get() = used >= limitCount

    /** Nomes ativos com a última captura em falha. */
    val captureFailures: Int get() = items.count { it.isActive && !it.lastError.isNullOrEmpty() }
}

/** Corpo de criação/edição da pesquisa (`publicationSearch`). */
@Serializable
data class PublicationSearchInput(
    val kind: String = "DIARIO",
    val personKind: String = "PF",
    val name: String = "",
    val homonymRisk: Boolean = false,
    val oabNumber: String? = null,
    val oabUf: String? = null,
    val cpf: String? = null,
    val scope: String = PublicationSearchScope.ALL.raw,
    val states: List<String> = emptyList(),
    val recipientIds: List<String> = emptyList(),
    val isActive: Boolean = true,
)

/** Unidades da federação (`UFS` do shared), na ordem das listas do web. */
object PublicationUF {
    val all: List<String> = listOf(
        "AC", "AL", "AP", "AM", "BA", "CE", "DF", "ES", "GO", "MA", "MT", "MS", "MG", "PA", "PB", "PR", "PE", "PI", "RJ", "RN",
        "RS", "RO", "RR", "SC", "SP", "SE", "TO",
    )
}

// MARK: - Atividade avulsa a partir da publicação

/** Lista de tarefas da pessoa (`GET /task-lists`): a padrão recebe as tarefas criadas aqui. */
@Serializable
data class PublicationTaskList(val id: String, val name: String = "", val isDefault: Boolean? = null)

/** Item da tabela de títulos do tipo (`/activity-title-items/{type}`). */
@Serializable
data class PubTitleItem(
    val id: String,
    val type: String = "",
    val name: String = "",
    val defaultDescription: String? = null,
)

/** Atividade ligada à publicação sem concluí-la (`POST /activities` com `sourcePublicationId`). */
@Serializable
data class PublicationStandaloneActivityInput(
    val type: String,
    val title: String,
    /** Item da tabela de títulos do tipo: o servidor exige e usa o nome dele. */
    val titleItemId: String,
    val description: String? = null,
    val dueDate: LocalDate? = null,
    val startAt: Instant? = null,
    val endAt: Instant? = null,
    val responsibleId: String,
    val taskListId: String? = null,
    val matterId: String? = null,
    val sourcePublicationId: String,
)

/** Atividade criada (o servidor devolve o registro completo; aqui interessa o id). */
@Serializable
data class PublicationStandaloneActivity(val id: String, val type: String? = null, val title: String? = null)

