@file:UseSerializers(InstantSerializer::class, LocalDateSerializer::class)

package net.orvya.feature.publications.data

import java.time.Instant
import java.time.LocalDate
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.UseSerializers
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import net.orvya.kit.InstantSerializer
import net.orvya.kit.LocalDateSerializer
import net.orvya.kit.doubleValue
import net.orvya.kit.jsonObjectOf
import net.orvya.kit.nilIfBlank
import net.orvya.kit.parseLocalDate

// Busca de processos automática e Monitor de buscas (`/lawsuit-monitors`, módulos Monitors e SearchApi do backend).

/** Abas do Monitor de buscas (grupos de resultados). */
enum class LawsuitSearchGroup(val raw: String, val label: String) {
    INDIVIDUAL("INDIVIDUAL", "Consulta processual"),
    BATCH("BATCH", "Consulta por advogado"),
    LINKS("LINKS", "Em monitoramento"),
}

/** Filtro de situação da lista (`LAWSUIT_SEARCH_STATUS_FILTERS`). */
enum class LawsuitSearchStatusFilter(val raw: String, val label: String) {
    PENDING("PENDING", "Em andamento"),
    PAUSED("PAUSED", "Pausadas"),
    FOUND("FOUND", "Com resultados"),
    LINKED("LINKED", "Importadas"),
    NOT_FOUND("NOT_FOUND", "Sem resultados"),
    FAILED("FAILED", "Com falha"),
}

/** Tipos de busca oferecidos (`LAWSUIT_SEARCH_KIND`). */
enum class LawsuitSearchKind(val raw: String, val label: String, val description: String, val modes: List<String>) {
    CNJ(
        "CNJ", "Pelo número CNJ",
        "Identifica o tribunal pelo número e consulta automaticamente as fontes disponíveis: Diário de Justiça Eletrônico Nacional, sistema do tribunal e JUS.BR.",
        listOf("CNJ"),
    ),
    OAB(
        "OAB", "Pela OAB",
        "Encontra os processos com publicações da inscrição no Diário de Justiça Eletrônico Nacional, em todos os tribunais ou somente nos escolhidos.",
        listOf("OAB_BATCH"),
    ),
    SOURCE(
        "SOURCE", "Por tribunal ou fonte",
        "Consulta somente a fonte escolhida: o sistema de um tribunal em uma instância, o JUS.BR ou o STF. Se a fonte não responder, a busca não usa alternativas.",
        listOf("MODALITY", "COURT_SELECTION"),
    );

    /** A importação já pede monitoramento (sem a opção marcada). */
    val monitorsOnImport: Boolean get() = this == CNJ

    val group: LawsuitSearchGroup get() = if (this == OAB) LawsuitSearchGroup.BATCH else LawsuitSearchGroup.INDIVIDUAL

    companion object {
        /** Tipo de uma busca gravada (aceita os nomes antigos). */
        fun of(mode: String?): LawsuitSearchKind? {
            if (mode.isNullOrEmpty()) return null
            entries.firstOrNull { it.raw == mode }?.let { return it }
            return entries.firstOrNull { it.modes.contains(mode) }
        }
    }
}

/** Limites da busca (`MAX_CNJ_PER_SEARCH`, `MAX_COURTS_PER_OAB_SEARCH`) e a modalidade da OAB no catálogo. */
object LawsuitSearchLimits {
    const val MAX_CNJ_PER_SEARCH = 40
    const val MAX_COURTS_PER_OAB_SEARCH = 40
    const val OAB_MODALITY_ID = "djen.oab"
    val pendingStatuses: Set<String> = setOf("QUEUED", "RUNNING")
}

/** Número CNJ: separação da lista e dígito verificador (mod 97), como `splitCnjList`/`isValidCnj` do shared. */
object LawsuitSearchCNJ {
    fun digits(s: String): String = s.filter { it in '0'..'9' }

    /** "a, b; c" (ou uma por linha) → números só com dígitos, sem repetidos, na ordem. */
    fun split(text: String): List<String> {
        val parts = text.split(',', ';', '\n', '\r').map { it.trim() }.filter { it.isNotEmpty() }.map(::digits)
        val seen = mutableSetOf<String>()
        return parts.filter { seen.add(it) }
    }

    fun checkDigits(n7: String, year: String, j: String, tr: String, origin: String): String {
        val base = n7 + year + j + tr + origin + "00"
        var r = 0
        for (ch in base) if (ch.isDigit()) r = (r * 10 + (ch - '0')) % 97
        return "%02d".format(98 - r)
    }

    fun isValid(value: String): Boolean {
        val d = digits(value)
        if (d.length != 20) return false
        return checkDigits(d.substring(0, 7), d.substring(9, 13), d.substring(13, 14), d.substring(14, 16), d.substring(16, 20)) == d.substring(7, 9)
    }

    /** Inscrição da OAB normalizada (2 a 8 dígitos e a letra opcional), como `oabNumberSchema`. */
    fun normalizeOab(s: String): String =
        s.replace(".", "").replace(" ", "").replace("/", "").replace("-", "").uppercase()

    fun isValidOab(s: String): Boolean = Regex("^\\d{2,8}[A-Z]?$").matches(normalizeOab(s))
}

@Serializable
data class LawsuitSearchCourt(val id: String, val code: String? = null, val name: String? = null)

/** Origem dos dados do resultado (fonte, sistema e se os dados vieram completos). */
@Serializable
data class LawsuitSearchProvenance(
    val source: String? = null,
    val system: String? = null,
    val complete: Boolean? = null,
    val provisional: Boolean? = null,
    val enrichment: List<Enrichment>? = null,
) {
    @Serializable
    data class Enrichment(val source: String? = null, val provisional: Boolean? = null)
}

/** Processo encontrado pela busca (ou cadastro vinculado, nos vínculos de monitoramento). */
@Serializable
data class LawsuitSearchResult(
    val resultIndex: Int,
    val cnjNumber: String? = null,
    val cnjFormatted: String? = null,
    val title: String? = null,
    @Serializable(with = LooseString::class) val actionType: String? = null,
    @Serializable(with = LooseString::class) val courtCode: String? = null,
    @Serializable(with = LooseString::class) val courtBranch: String? = null,
    @Serializable(with = LooseString::class) val courtForum: String? = null,
    /** Data (ou instante) de distribuição, quando a fonte informa. */
    @Serializable(with = LooseString::class) val distributedAt: String? = null,
    @Serializable(with = LooseProvenance::class) val provenance: LawsuitSearchProvenance? = null,
    @Serializable(with = LooseString::class) val importError: String? = null,
    val importedMatterId: String? = null,
    val importedMatterTitle: String? = null,
) {
    val id: Int get() = resultIndex
    val isImported: Boolean get() = !importedMatterId.isNullOrEmpty()
    val distributedOn: LocalDate? get() = parseLocalDate(distributedAt)

    /** Juízo no formato do app (vara · foro). */
    val courtLabel: String?
        get() {
            val parts = listOfNotNull(courtBranch.nilIfBlank, courtForum.nilIfBlank)
            return if (parts.isEmpty()) null else parts.joinToString(" · ")
        }
}

/** Busca gravada ou vínculo de monitoramento (`mode: LINK`, id `monitoring:<id>`). */
@Serializable
data class LawsuitSearch(
    val id: String,
    val mode: String = "",
    val status: String = "",
    val pausedAt: Instant? = null,
    val canManage: Boolean? = null,
    val canPause: Boolean? = null,
    val canResume: Boolean? = null,
    val canRetry: Boolean? = null,
    val monitoringStatus: String? = null,
    val sourceLabel: String? = null,
    val autoImport: Boolean? = null,
    val autoImportPending: Boolean? = null,
    val importedCount: Int? = null,
    val importFailedCount: Int? = null,
    val importableCount: Int? = null,
    val resultCount: Int = 0,
    val resultNextCursor: String? = null,
    val cnjNumber: String? = null,
    val cnjFormatted: String? = null,
    val oabNumber: String? = null,
    val oabUf: String? = null,
    val court: LawsuitSearchCourt? = null,
    val matterId: String? = null,
    val matterTitle: String? = null,
    val errorMessage: String? = null,
    val errorCode: String? = null,
    val lastSyncAt: Instant? = null,
    val nextAttemptAt: Instant? = null,
    val createdAt: Instant? = null,
    val finishedAt: Instant? = null,
    /** Só no detalhe (e nos vínculos): a página atual dos resultados. */
    val result: List<LawsuitSearchResult> = emptyList(),
) {
    enum class Tone { SUCCESS, WARNING, DANGER, INFO, NEUTRAL }

    // Regras da tela (lawsuitSearch/api.ts)

    val isLink: Boolean get() = mode == "LINK"
    val isSuspended: Boolean get() = monitoringStatus == "SUSPENDED"
    val isPaused: Boolean get() = status == "PAUSED" || pausedAt != null
    val canManageSearch: Boolean get() = !isLink && canManage != false
    val canPauseSearch: Boolean get() = canManageSearch && !isPaused && (canPause ?: isPending)
    val canResumeSearch: Boolean get() = canManageSearch && isPaused
    val kind: LawsuitSearchKind? get() = LawsuitSearchKind.of(mode)
    val monitorsOnImport: Boolean get() = kind?.monitorsOnImport ?: false

    /** A busca (ou a coleta do vínculo, ou a importação automática) ainda está em execução no servidor. */
    val isPending: Boolean
        get() = !isSuspended && !isPaused &&
            (autoImportPending == true || LawsuitSearchLimits.pendingStatuses.contains(status) || monitoringStatus == "PENDING")

    /** Nome da busca: o número, a inscrição ou o processo vinculado. */
    val title: String
        get() {
            if (!cnjFormatted.isNullOrEmpty()) return cnjFormatted
            if (!oabNumber.isNullOrEmpty()) return "OAB $oabNumber/${oabUf ?: ""}"
            return matterTitle ?: "Busca de processos"
        }

    val kindLabel: String get() = kind?.label ?: "Monitoramento"

    /** Situação apresentada na lista e no detalhe. */
    val situation: Pair<String, Tone>
        get() {
            if (isLink) {
                return when (monitoringStatus ?: "PENDING") {
                    "SUSPENDED" -> "Suspenso pela cota" to Tone.WARNING
                    "QUEUED" -> "Sincronização agendada" to Tone.WARNING
                    "RUNNING" -> "Sincronizando" to Tone.WARNING
                    "FAILED" -> "Falha na sincronização" to Tone.DANGER
                    "LINKED" -> "Monitorando" to Tone.SUCCESS
                    else -> "Aguardando primeira coleta" to Tone.WARNING
                }
            }
            if (isPaused) return "Pausada" to Tone.WARNING
            if (autoImport == true && status == "LINKED") return "Adicionados ao escritório" to Tone.SUCCESS
            val label = statusLabel(status)
            if (status == "FAILED") return label to Tone.DANGER
            if (isPending) return label to Tone.WARNING
            return when (status) {
                "LINKED" -> label to Tone.SUCCESS
                "FOUND" -> label to Tone.INFO
                else -> label to Tone.NEUTRAL
            }
        }

    /** Resumo da coluna Resultados. */
    val resultSummary: String
        get() {
            if (isLink) return "$resultCount vínculo(s)"
            if (autoImport == true) return "${importedCount ?: 0} adicionado(s) · $resultCount encontrado(s)"
            if (isPending) return "—"
            val imported = resultCount - (importableCount ?: resultCount)
            return "$resultCount processo(s)" + if (imported > 0) " · $imported importado(s)" else ""
        }

    /** Releitura semanal por OAB interrompida: aviso no detalhe sem mudar a busca concluída. */
    val oabRerunFailed: Boolean get() = errorCode == "OAB_RERUN_FAILED" && status != "FAILED" && !isPaused

    companion object {
        fun statusLabel(status: String): String = when (status) {
            "QUEUED" -> "Na fila"
            "RUNNING" -> "Buscando"
            "PAUSED" -> "Pausada"
            "FAILED" -> "Falhou"
            "FOUND" -> "Encontrado"
            "NOT_FOUND" -> "Não encontrado"
            "LINKED" -> "Vinculado"
            else -> status
        }
    }
}

/** Vagas de monitoramento (`GET /lawsuit-monitors/quota`). */
@Serializable
data class LawsuitMonitorQuota(
    val limit: Double = 0.0,
    val active: Double = 0.0,
    val suspended: Double = 0.0,
    val available: Double = 0.0,
    val used: Double? = null,
    val remaining: Double? = null,
    val provider: String? = null,
    val sandbox: Boolean? = null,
) {
    val limitCount: Int get() = int(limit)
    val activeCount: Int get() = int(active)
    val suspendedCount: Int get() = int(suspended)
    val remainingCount: Int get() = int(remaining ?: available)

    /** Fração em uso (0…1); sem limite, cheia. */
    val usage: Double get() = if (limit > 0) minOf(1.0, active / limit) else 1.0
    val isDemo: Boolean get() = provider == "mock" || sandbox == true

    private fun int(v: Double): Int = if (v.isFinite()) v.toInt() else Int.MAX_VALUE
}

// MARK: - Catálogo das fontes (busca por tribunal ou fonte)

@Serializable
data class SearchModalityOption(val value: String = "", val label: String = "")

/** Campo dinâmico da modalidade: `cnj`, `text` (com regex) ou `select`. */
@Serializable
data class SearchModalityField(
    val name: String,
    @SerialName("label") val rawLabel: String? = null,
    val hint: String? = null,
    val type: String = "text",
    val required: Boolean = false,
    val pattern: String? = null,
    val patternMessage: String? = null,
    val maxLength: Int? = null,
    val inputMode: String? = null,
    val placeholder: String? = null,
    val uppercase: Boolean? = null,
    val options: List<SearchModalityOption>? = null,
    @SerialName("default") val defaultValue: String? = null,
    val acceptsMessage: String? = null,
) {
    val id: String get() = name
    val label: String get() = rawLabel ?: name

    /** Conferência local (obrigatório e número CNJ), como `modalityErrors` do web; o resto vem da API. */
    fun validationMessage(raw: String?): String? {
        val value = (raw ?: "").trim()
        if (value.isEmpty()) return if (required && !(type == "select" && defaultValue != null)) "Obrigatório" else null
        if (type == "cnj" && !LawsuitSearchCNJ.isValid(value)) return "Número CNJ inválido"
        return null
    }
}

@Serializable
data class SearchModalityNotice(val code: String = "", val text: String = "", val tone: String? = null)

@Serializable
data class SearchModalityAvailability(val state: String = "", val message: String? = null)

/** Modalidade do catálogo (tribunal + instância + sistema, JUS.BR, STF ou OAB). */
@Serializable
data class SearchModality(
    val id: String,
    val version: String? = null,
    val group: String = "",
    val groupLabel: String? = null,
    val segment: String? = null,
    val label: String = "",
    val source: String = "COURT",
    val court: String? = null,
    val grade: String? = null,
    val systems: List<String> = emptyList(),
    val fields: List<SearchModalityField> = emptyList(),
    val notices: List<SearchModalityNotice> = emptyList(),
    @SerialName("available") val availableRaw: Boolean? = null,
    val availability: SearchModalityAvailability? = null,
) {
    val available: Boolean get() = availableRaw ?: (availability?.state != "disabled")
    val isDisabled: Boolean get() = availability?.state == "disabled"

    /** Os valores iniciais: o padrão de cada `select`. */
    val initialParameters: Map<String, String>
        get() = fields.filter { it.type == "select" && it.defaultValue != null }.associate { it.name to it.defaultValue!! }
}

@Serializable
data class SearchCatalog(
    val version: String? = null,
    @Serializable(with = LooseInstant::class) val checkedAt: Instant? = null,
    val items: List<SearchModality> = emptyList(),
) {
    /** Grupo da busca por fonte (sem a OAB, que tem tipo próprio), como `SourceSearchForm`. */
    data class Group(val value: String, val label: String, val items: List<SearchModality>) {
        val id: String get() = value
        val isDisabled: Boolean get() = items.all { !it.available }
    }

    val sourceGroups: List<Group>
        get() {
            val modalities = items.filter { it.source != "OAB" }
            val byGroup = LinkedHashMap<String, MutableList<SearchModality>>()
            for (m in modalities) byGroup.getOrPut(m.group) { mutableListOf() } += m
            return byGroup.map { (value, list) ->
                val base = if (value == "NACIONAL") {
                    val systems = mutableListOf<String>()
                    for (s in list.flatMap { it.systems }) if (s !in systems) systems += s
                    "Fontes nacionais — " + systems.joinToString(", ")
                } else {
                    list.firstOrNull()?.groupLabel ?: value
                }
                val off = list.all { !it.available }
                Group(value, if (off) "$base (desativado)" else base, list)
            }
        }

    val oabModality: SearchModality? get() = items.firstOrNull { it.id == LawsuitSearchLimits.OAB_MODALITY_ID }
}

// MARK: - Criação e importação

/** Corpo de `POST /lawsuit-monitors` por tipo de busca. */
sealed class LawsuitSearchCreateInput {
    data class Cnj(val numbers: List<String>) : LawsuitSearchCreateInput()
    data class Oab(val number: String, val uf: String, val courtIds: List<String>) : LawsuitSearchCreateInput()
    data class Modality(val id: String, val parameters: Map<String, String>) : LawsuitSearchCreateInput()

    fun toJson(): JsonObject = when (this) {
        is Cnj -> jsonObjectOf("mode" to "CNJ", "cnjNumbers" to JsonArray(numbers.map { JsonPrimitive(it) }))
        is Oab -> jsonObjectOf(
            "mode" to "OAB_BATCH",
            "oabNumber" to LawsuitSearchCNJ.normalizeOab(number),
            "oabUf" to uf,
            "courtIds" to JsonArray(courtIds.map { JsonPrimitive(it) }),
        )
        is Modality -> jsonObjectOf(
            "mode" to "MODALITY",
            "modalityId" to id,
            "parameters" to JsonObject(parameters.mapValues { JsonPrimitive(it.value) }),
        )
    }

    val kind: LawsuitSearchKind
        get() = when (this) {
            is Cnj -> LawsuitSearchKind.CNJ
            is Oab -> LawsuitSearchKind.OAB
            is Modality -> LawsuitSearchKind.SOURCE
        }
}

/** Busca criada (o registro gravado: `id`, `mode`, `status`). */
@Serializable
data class LawsuitSearchCreated(val id: String, val mode: String = "", val status: String = "")

@Serializable
data class LawsuitSearchCreateResult(
    val items: List<LawsuitSearchCreated> = emptyList(),
    val creditsUsed: Int? = null,
    val credits: LawsuitMonitorQuota? = null,
) {
    /** Aba dos resultados para onde a tela leva depois de aceitar. */
    val resultsGroup: LawsuitSearchGroup get() = (LawsuitSearchKind.of(items.firstOrNull()?.mode) ?: LawsuitSearchKind.CNJ).group
}

/** Resultado da importação de um processo encontrado. */
@Serializable
data class LawsuitSearchImportResult(
    /** Id do processo cadastrado (ou já existente). */
    val id: String,
    val created: Boolean = false,
    val movements: Int = 0,
    val movementsPending: Boolean? = null,
    val monitoring: Boolean? = null,
)

/** Importação em lote enfileirada (`{ jobId, total }`). */
@Serializable
data class LawsuitSearchBatchImport(val jobId: String = "", val total: Int = 0)

/** Tarefa em segundo plano (`GET /jobs/{id}`), para acompanhar a importação em lote. */
@Serializable
data class LawsuitImportJob(
    val id: String,
    val state: String = "waiting",
    val progress: JsonElement? = null,
    @Serializable(with = LooseJobResult::class) val result: Result? = null,
    val failedReason: String? = null,
) {
    @Serializable
    data class Result(
        val total: Int? = null,
        val done: Int? = null,
        val failed: Int? = null,
        val pendingMovements: Int? = null,
        val unmonitored: Int? = null,
        val interrupted: Boolean? = null,
    )

    val isFinished: Boolean get() = state == "completed" || state == "failed"

    /** Percentual (0…100) quando o servidor informa um número. */
    val percent: Double? get() = progress.doubleValue
}
