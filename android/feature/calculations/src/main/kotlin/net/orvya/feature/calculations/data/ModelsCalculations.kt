@file:UseSerializers(InstantSerializer::class, LocalDateSerializer::class)

package net.orvya.feature.calculations.data

import java.time.Instant
import java.time.LocalDate
import java.util.UUID
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.Transient
import kotlinx.serialization.UseSerializers
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import net.orvya.kit.DecimalStringSerializer
import net.orvya.kit.InstantSerializer
import net.orvya.kit.LocalDateSerializer
import net.orvya.kit.OrvyaInstant
import net.orvya.kit.boolValue
import net.orvya.kit.get
import net.orvya.kit.iso
import net.orvya.kit.jsonObjectOf
import net.orvya.kit.stringValue
import net.orvya.kit.todayIn

// Cálculos do escritório: atualização judicial (motor próprio, `/calculations`) e RGPS pela Fábrica de Cálculos
// (`/rgps-calculations`, `/rgps/...`), mais a biblioteca "Meus cálculos" (`/saved-calculations`).
// Números do motor sempre como texto decimal com ponto ("1234.56"): o servidor recusa número JSON.

// MARK: - Atualização judicial: catálogo

object CalcCatalog {
    /** Índices na ordem do seletor (`INDEX_CODES`). */
    val indexCodes = listOf("IPCA", "IPCA_15", "IPCA_E", "INPC", "IGP_M", "IGP_DI", "IPA_DI", "IPC_DI", "IPC_FIPE", "IPC_IBGE", "CDI_MENSAL", "CDI_DIARIO", "NONE")

    val indexLabels = mapOf(
        "IPCA" to "IPCA (IBGE)",
        "IPCA_15" to "IPCA-15 (IBGE)",
        "IPCA_E" to "IPCA-E (IBGE)",
        "INPC" to "INPC (IBGE)",
        "IGP_M" to "IGP-M (FGV)",
        "IGP_DI" to "IGP-DI (FGV)",
        "IPA_DI" to "IPA-DI (FGV)",
        "IPC_DI" to "IPC-DI / IPC-Brasil (FGV)",
        "IPC_FIPE" to "IPC-FIPE (FIPE)",
        "IPC_IBGE" to "IPC-IBGE (extinto)",
        "CDI_MENSAL" to "CDI mensal (% a.m.)",
        "CDI_DIARIO" to "CDI diário (% a.d.)",
        "NONE" to "Sem correção",
    )

    val rateLabels = mapOf(
        "TAXA_LEGAL" to "Taxa Legal",
        "SELIC_DIARIA" to "SELIC diária",
        "SELIC_META" to "meta SELIC",
        "POUPANCA" to "juros da poupança",
        "JUROS_6_12" to "juros de 6% e 12% a.a.",
    )

    /** Modalidades de juros na ordem do formulário web. */
    val interestKinds = listOf(
        "NONE" to "Sem juros",
        "COUNTING" to "Taxa personalizada",
        "LEGAL_RATE_TEMA1368" to "Taxa Legal — Tema 1368",
        "LEGAL_RATE_12_6" to "6% / 12% / Taxa Legal",
        "SAVINGS" to "Poupança",
        "SELIC_DAILY" to "SELIC diária",
    )

    val periods = listOf("DAY" to "Dia", "MONTH" to "Mês", "YEAR" to "Ano")
    val feeTypes = listOf("PERCENT" to "Percentual", "FIXED" to "Valor fixo")
    val article523 = listOf("NONE" to "Não aplicar", "FINE" to "Multa de 10%", "FINE_AND_FEES" to "Multa e honorários de 10%")
    val itemKinds = listOf("DEBIT" to "Débito / pagamento", "COST" to "Custas")

    val statusLabels = mapOf(
        "DRAFT" to "Rascunho",
        "COMPUTED" to "Calculado",
        "STALE" to "Índices revisados — recalcule",
    )

    /** Limite de parcelas aceito pelo motor. */
    const val maxItems = 480
    val defaultCutover12: LocalDate = LocalDate.of(2003, 2, 12)
    val defaultLegalRateStart: LocalDate = LocalDate.of(2024, 8, 30)

    fun indexLabel(code: String): String = indexLabels[code] ?: code

    fun seriesLabel(code: String): String {
        if (code == "TAXA_LEGAL" || code == "SELIC_DIARIA" || code == "SELIC_META") return rateLabels[code] ?: code
        return indexLabel(code)
    }

    fun isDailySeries(code: String): Boolean = code == "CDI_DIARIO" || code == "SELIC_DIARIA" || code == "SELIC_META"
}

// MARK: - Atualização judicial: entrada

/** Regra de juros (união por `kind`), com só os campos de cada modalidade no envio. */
@Serializable
data class CalcInterestRule(
    val kind: String = "NONE",
    @Serializable(with = DecimalStringSerializer::class) val ratePct: String? = null,
    val period: String? = null,
    val compound: Boolean? = null,
    val proRata: Boolean? = null,
    val cutover12Date: LocalDate? = null,
    val legalRateStartDate: LocalDate? = null,
) {
    fun toJson(): JsonObject = when (kind) {
        "COUNTING" -> jsonObjectOf(
            "kind" to kind, "ratePct" to (ratePct ?: ""), "period" to (period ?: "MONTH"),
            "compound" to (compound ?: false), "proRata" to (proRata ?: false),
        )
        "LEGAL_RATE_12_6" -> jsonObjectOf("kind" to kind, "cutover12Date" to cutover12Date?.iso, "legalRateStartDate" to legalRateStartDate?.iso)
        else -> jsonObjectOf("kind" to kind)
    }

    companion object {
        /** Padrões ao trocar a modalidade, como `switchInterest` do web. */
        fun switching(kind: String): CalcInterestRule = when (kind) {
            "COUNTING" -> CalcInterestRule(kind, ratePct = "1", period = "MONTH", compound = false, proRata = true)
            "LEGAL_RATE_12_6" -> CalcInterestRule(kind, cutover12Date = CalcCatalog.defaultCutover12, legalRateStartDate = CalcCatalog.defaultLegalRateStart)
            else -> CalcInterestRule(kind)
        }
    }
}

@Serializable
data class CalcPenalty(
    @Serializable(with = DecimalStringSerializer::class) val percent: String = "0",
    val onInterest: Boolean = false,
    val onFutureInstallments: Boolean = false,
) {
    fun toJson(): JsonObject = jsonObjectOf("percent" to percent, "onInterest" to onInterest, "onFutureInstallments" to onFutureInstallments)
}

@Serializable
data class CalcAttorneyFee(
    val type: String = "PERCENT",
    @Serializable(with = DecimalStringSerializer::class) val value: String = "0",
    val onPenalty: Boolean = true,
) {
    fun toJson(): JsonObject = jsonObjectOf("type" to type, "value" to value, "onPenalty" to onPenalty)
}

@Serializable
data class CalcFreeField(
    val description: String = "",
    @Serializable(with = DecimalStringSerializer::class) val value: String = "0",
) {
    fun toJson(): JsonObject = jsonObjectOf("description" to description, "value" to value)
}

/** Parcela da grade (data nula = linha ignorada; valor negativo = pagamento ou abatimento). */
@Serializable
data class CalcItemInput(
    @Serializable(with = FlexIntSerializer::class) val seq: Int = 1,
    val date: LocalDate? = null,
    @Serializable(with = DecimalStringSerializer::class) val value: String? = null,
    val interestFrom: LocalDate? = null,
    val description: String = "",
    val kind: String = "DEBIT",
    /** Identidade local da linha na interface (não vai para a API). */
    @Transient val localId: String = UUID.randomUUID().toString(),
) {
    /** Nulos explícitos, como o web envia. */
    fun toJson(seq: Int = this.seq): JsonObject = jsonObjectOf(
        "seq" to seq,
        "date" to (date?.iso ?: JsonNull),
        "value" to (value?.takeIf { it.isNotEmpty() } ?: JsonNull),
        "interestFrom" to (interestFrom?.iso ?: JsonNull),
        "description" to description,
        "kind" to kind,
    )

    // A identidade local não entra na comparação (alterações pendentes do editor).
    override fun equals(other: Any?): Boolean = other is CalcItemInput && seq == other.seq && date == other.date && value == other.value &&
        interestFrom == other.interestFrom && description == other.description && kind == other.kind

    override fun hashCode(): Int = listOf(seq, date, value, description).hashCode()
}

/** Entrada do cálculo de débitos (`CalculationInput`). */
@Serializable
data class CalcInput(
    val description: String = "",
    val updateDate: LocalDate = todayIn(),
    val index: String = "NONE",
    val deflate: Boolean = false,
    val interest: CalcInterestRule = CalcInterestRule("NONE"),
    val penalty: CalcPenalty = CalcPenalty(),
    val attorneyFee: CalcAttorneyFee = CalcAttorneyFee(),
    val article523: String = "NONE",
    val freeField: CalcFreeField? = null,
    val items: List<CalcItemInput> = emptyList(),
) {
    /** Corpo para a API: a posição na grade define a parcela (o validador renumera do mesmo jeito). */
    fun toJson(): JsonObject = jsonObjectOf(
        "description" to description,
        "updateDate" to updateDate.iso,
        "index" to index,
        "deflate" to deflate,
        "interest" to interest.toJson(),
        "penalty" to penalty.toJson(),
        "attorneyFee" to attorneyFee.toJson(),
        "article523" to article523,
        "freeField" to (freeField?.toJson() ?: JsonNull),
        "items" to items.mapIndexed { i, item -> item.toJson(i + 1) },
    )

    /** Gera `count` parcelas mensais a partir da primeira (mesmo valor, descrição e tipo), como "Gerar parcelas mensais". */
    fun generatingMonthlyItems(count: Int): CalcInput {
        val first = items.firstOrNull() ?: return this
        val start = first.date ?: return this
        if (count < 1 || count > CalcCatalog.maxItems) return this
        return copy(items = (0 until count).map { i ->
            first.copy(seq = i + 1, date = CalcDates.plusMonthsClamped(start, i), localId = UUID.randomUUID().toString())
        })
    }

    companion object {
        /** Estado inicial do formulário (`defaultInput`): IPCA-15, Taxa Legal do Tema 1368 e uma parcela vazia. */
        fun defaults(today: LocalDate): CalcInput = CalcInput(
            description = "", updateDate = today, index = "IPCA_15", deflate = false, interest = CalcInterestRule("LEGAL_RATE_TEMA1368"),
            penalty = CalcPenalty(), attorneyFee = CalcAttorneyFee(), article523 = "NONE", freeField = null, items = listOf(CalcItemInput()),
        )
    }
}

/** Envelope de criação/edição (`{input, matterId, contactId, expectedUpdatedAt}`). */
data class CalcEnvelope(
    val input: CalcInput,
    val matterId: String?,
    val contactId: String?,
    val expectedUpdatedAt: String? = null,
) {
    fun toJson(): JsonObject = jsonObjectOf(
        "input" to input.toJson(),
        "matterId" to (matterId ?: JsonNull),
        "contactId" to (contactId ?: JsonNull),
        "expectedUpdatedAt" to expectedUpdatedAt,
    )
}

// MARK: - Atualização judicial: respostas

/** Linha da lista `GET /calculations`. */
@Serializable
data class CalcListItem(
    val id: String,
    val description: String = "",
    val updateDate: LocalDate? = null,
    val status: String = "DRAFT",
    val createdById: String? = null,
    val updatedAt: Instant? = null,
    val matter: CalcMatterRef? = null,
    val contact: CalcContactRef? = null,
    @Serializable(with = DecimalStringSerializer::class) val grandTotalDisplay: String? = null,
    val canManage: Boolean = false,
) {
    val title: String get() = description.ifEmpty { "Cálculo sem descrição" }
    val statusLabel: String get() = CalcCatalog.statusLabels[status] ?: status
    val links: String get() = listOfNotNull(matter?.title, contact?.name).joinToString(" · ")
}

/** Índice com a cobertura da série (`GET /calculations/indices`). */
@Serializable
data class CalcIndexInfo(
    val code: String,
    val label: String? = null,
    val firstDate: LocalDate? = null,
    val coveredThrough: LocalDate? = null,
    val available: Boolean? = null,
    val unavailableReason: String? = null,
)

@Serializable
data class CalcIndexList(val items: List<CalcIndexInfo> = emptyList())

@Serializable
data class CalcSeriesCoverage(val code: String = "", val firstDate: LocalDate? = null, val coveredThrough: LocalDate? = null)

/** Parcela de débito ou pagamento no resultado. */
@Serializable
data class CalcItemResult(
    @Serializable(with = FlexIntSerializer::class) val seq: Int = 0,
    val date: LocalDate = LocalDate.of(1970, 1, 1),
    val description: String = "",
    @Serializable(with = DecimalStringSerializer::class) val value: String = "0",
    val isPayment: Boolean = false,
    val isFuture: Boolean = false,
    @Serializable(with = DecimalStringSerializer::class) val correctionFactor: String = "1",
    @Serializable(with = DecimalStringSerializer::class) val updatedValue: String = "0",
    val competenceFrom: String? = null,
    val competenceTo: String? = null,
    val interestFrom: LocalDate? = null,
    val interestTo: LocalDate? = null,
    @Serializable(with = FlexIntSerializer::class) val interestDays: Int = 0,
    @Serializable(with = FlexIntSerializer::class) val interestMonths: Int = 0,
    @Serializable(with = DecimalStringSerializer::class) val interestFactor: String = "1",
    @Serializable(with = DecimalStringSerializer::class) val interest: String = "0",
    @Serializable(with = DecimalStringSerializer::class) val penalty: String = "0",
    @Serializable(with = DecimalStringSerializer::class) val penaltyDisplay: String = "0",
    @Serializable(with = DecimalStringSerializer::class) val total: String = "0",
    @Serializable(with = DecimalStringSerializer::class) val totalDisplay: String = "0",
)

/** Custas e despesas (só correção). */
@Serializable
data class CalcCostResult(
    @Serializable(with = FlexIntSerializer::class) val seq: Int = 0,
    val date: LocalDate = LocalDate.of(1970, 1, 1),
    val description: String = "",
    @Serializable(with = DecimalStringSerializer::class) val value: String = "0",
    val competenceFrom: String? = null,
    val competenceTo: String? = null,
    @Serializable(with = DecimalStringSerializer::class) val correctionFactor: String = "1",
    @Serializable(with = DecimalStringSerializer::class) val updatedValue: String = "0",
)

@Serializable
data class CalcColumnTotals(
    @Serializable(with = DecimalStringSerializer::class) val value: String = "0",
    @Serializable(with = DecimalStringSerializer::class) val updatedValue: String = "0",
    @Serializable(with = DecimalStringSerializer::class) val interest: String = "0",
    @Serializable(with = DecimalStringSerializer::class) val penalty: String = "0",
    @Serializable(with = DecimalStringSerializer::class) val penaltyDisplay: String = "0",
    @Serializable(with = DecimalStringSerializer::class) val total: String = "0",
    @Serializable(with = DecimalStringSerializer::class) val totalDisplay: String = "0",
)

@Serializable
data class CalcSummary(
    @Serializable(with = DecimalStringSerializer::class) val subtotal: String = "0",
    @Serializable(with = DecimalStringSerializer::class) val subtotalDisplay: String = "0",
    @Serializable(with = DecimalStringSerializer::class) val attorneyFee: String = "0",
    @Serializable(with = DecimalStringSerializer::class) val subtotalAfterFees: String = "0",
    @Serializable(with = DecimalStringSerializer::class) val subtotalAfterFeesDisplay: String = "0",
    @Serializable(with = DecimalStringSerializer::class) val art523Fine: String = "0",
    @Serializable(with = DecimalStringSerializer::class) val art523Fees: String = "0",
    @Serializable(with = DecimalStringSerializer::class) val subtotalAfter523: String = "0",
    @Serializable(with = DecimalStringSerializer::class) val subtotalAfter523Display: String = "0",
    @Serializable(with = DecimalStringSerializer::class) val costsTotal: String = "0",
    val freeField: CalcFreeField? = null,
    @Serializable(with = DecimalStringSerializer::class) val grandTotal: String = "0",
    @Serializable(with = DecimalStringSerializer::class) val grandTotalDisplay: String = "0",
)

@Serializable
data class CalcWarning(
    val code: String = "",
    @Serializable(with = FlexIntSerializer::class) val seq: Int? = null,
) {
    /** Texto exato de cada aviso (`warningMessage`). */
    val message: String
        get() = when (code) {
            "ROW_WITHOUT_DATE_IGNORED" -> "Parcela ${seq ?: 0} tem valor, mas não tem data, e foi ignorada."
            "INTEREST_FROM_AFTER_UPDATE" -> "Parcela ${seq ?: 0}: os juros começam na data de atualização ou depois dela e ficaram zerados."
            "FUTURE_ITEMS" -> "Há parcelas com vencimento posterior à data de atualização (marcadas com *)."
            "SELIC_WITH_CORRECTION" -> "A SELIC já inclui atualização monetária; verifique se a correção pelo índice deve ser mantida."
            else -> code
        }
}

/** Resultado do motor (`CalculationResult`). */
@Serializable
data class CalcResult(
    val engineVersion: String? = null,
    val updateDate: LocalDate = LocalDate.of(1970, 1, 1),
    @SerialName("correctionBaseDate") val rawCorrectionBaseDate: LocalDate? = null,
    val index: String = "NONE",
    val interestKind: String = "NONE",
    val seriesCoverage: List<CalcSeriesCoverage> = emptyList(),
    val items: List<CalcItemResult> = emptyList(),
    val costs: List<CalcCostResult> = emptyList(),
    val columnTotals: CalcColumnTotals = CalcColumnTotals(),
    val summary: CalcSummary = CalcSummary(),
    val warnings: List<CalcWarning> = emptyList(),
) {
    val correctionBaseDate: LocalDate get() = rawCorrectionBaseDate ?: updateDate
}

/** Resposta de `POST /calculations/{id}/run` e `lastResult` do detalhe. */
@Serializable
data class CalcComputeResponse(
    val input: CalcInput = CalcInput(),
    val result: CalcResult = CalcResult(),
    val computedAt: String = "",
    val resultId: String? = null,
) {
    val computedDate: Instant? get() = OrvyaInstant.parse(computedAt)
}

/** Detalhe `GET /calculations/{id}`. */
@Serializable
data class CalcDetail(
    val id: String,
    val status: String = "DRAFT",
    /** Texto exato do servidor: volta em `expectedUpdatedAt` (concorrência otimista). */
    val updatedAt: String = "",
    val input: CalcInput = CalcInput(),
    val matter: CalcMatterRef? = null,
    val contact: CalcContactRef? = null,
    val canManage: Boolean = false,
    val lastResult: CalcComputeResponse? = null,
) {
    val statusLabel: String get() = CalcCatalog.statusLabels[status] ?: status
}

// MARK: - RGPS (Fábrica de Cálculos)

object RgpsCatalogLabels {
    val kindLabels = mapOf(
        "BENEFICIOS" to "RGPS Benefícios",
        "ATRASADOS" to "RGPS Atrasados",
        "VALOR_CAUSA" to "Valor da causa (RGPS)",
    )

    val statusLabels = mapOf(
        "DRAFT" to "Rascunho",
        "QUEUED" to "Na fila da Fábrica",
        "RUNNING" to "Calculando na Fábrica",
        "COMPUTED" to "Calculado",
        "FAILED" to "Falhou",
    )

    /** Tipos da biblioteca "Meus cálculos" (`DEBT` + RGPS). */
    val savedTypeLabels = listOf(
        "DEBT" to "Atualização judicial",
        "BENEFICIOS" to "RGPS Benefícios",
        "ATRASADOS" to "RGPS Atrasados",
        "VALOR_CAUSA" to "Valor da causa (RGPS)",
    )

    fun isRunning(status: String?): Boolean = status == "QUEUED" || status == "RUNNING"
}

/** Situação da integração (`GET /rgps/status`). */
@Serializable
data class RgpsIntegrationStatus(val active: Boolean = false, val tables: Boolean = false, val message: String? = null)

/** Linha de `GET /rgps-calculations`. */
@Serializable
data class RgpsListItem(
    val id: String,
    val kind: String = "BENEFICIOS",
    val kindLabel: String? = null,
    val description: String = "",
    val status: String = "DRAFT",
    val summaryLabel: String? = null,
    @Serializable(with = DecimalStringSerializer::class) val summaryValue: String? = null,
    val matter: CalcMatterRef? = null,
    val contact: CalcContactRef? = null,
    val updatedAt: Instant? = null,
    val computedAt: Instant? = null,
    val canManage: Boolean = false,
)

/** Linha de "Meus cálculos" (`GET /saved-calculations`). */
@Serializable
data class SavedCalcItem(
    @SerialName("id") val rawId: String,
    val type: String = "DEBT",
    val typeLabel: String? = null,
    val description: String = "",
    val status: String = "DRAFT",
    val summaryLabel: String? = null,
    @Serializable(with = DecimalStringSerializer::class) val summaryValue: String? = null,
    val matter: CalcMatterRef? = null,
    val contact: CalcContactRef? = null,
    val updatedAt: Instant? = null,
    val canManage: Boolean = false,
) {
    /** Um cálculo de atualização e um RGPS podem ter o mesmo id: a chave da lista inclui o tipo. */
    val id: String get() = "$type-$rawId"
    val isDebt: Boolean get() = type == "DEBT"
    val title: String get() = description.ifEmpty { "Cálculo sem descrição" }
    val typeName: String get() = RgpsCatalogLabels.savedTypeLabels.firstOrNull { it.first == type }?.second ?: typeLabel ?: type
    val statusLabel: String
        get() = if (isDebt) CalcCatalog.statusLabels[status] ?: status else RgpsCatalogLabels.statusLabels[status] ?: status
}

data class RgpsOptions(val calcularRmi: Boolean? = null, val porGrupos: Boolean? = null) {
    fun toJson(): JsonObject = jsonObjectOf("calcularRmi" to calcularRmi, "porGrupos" to porGrupos)

    companion object {
        fun from(el: JsonElement?): RgpsOptions = RgpsOptions(el["calcularRmi"].boolValue, el["porGrupos"].boolValue)
    }
}

@Serializable
data class RgpsPdf(
    val part: String,
    @SerialName("label") val rawLabel: String? = null,
    @SerialName("name") val rawName: String? = null,
    @Serializable(with = FlexIntSerializer::class) val pages: Int? = null,
    @Serializable(with = FlexIntSerializer::class) val size: Int? = null,
) {
    val label: String get() = rawLabel ?: part
    val name: String get() = rawName ?: "$part.pdf"
}

@Serializable
data class RgpsError(val code: String? = null, val message: String = "")

@Serializable
data class RgpsSummary(
    val label: String = "",
    @Serializable(with = DecimalStringSerializer::class) val value: String? = null,
)

/** Detalhe `GET /rgps-calculations/{id}`: a entrada segue o contrato da Fábrica (objeto livre). */
@Serializable
data class RgpsDetail(
    val id: String,
    val kind: String = "BENEFICIOS",
    val kindLabel: String? = null,
    val description: String = "",
    val status: String = "DRAFT",
    // `{}` vazio do PHP pode chegar como `[]`: os objetos livres ficam como JSON e são lidos abaixo.
    @SerialName("input") val rawInput: JsonElement? = null,
    @SerialName("options") val rawOptions: JsonElement? = null,
    @SerialName("result") val rawResult: JsonElement? = null,
    @SerialName("messages") val rawMessages: JsonElement? = null,
    val error: RgpsError? = null,
    @SerialName("permalinks") val rawPermalinks: JsonElement? = null,
    val pdfs: List<RgpsPdf> = emptyList(),
    val summary: RgpsSummary? = null,
    val matter: CalcMatterRef? = null,
    val contact: CalcContactRef? = null,
    val canManage: Boolean = false,
    val createdAt: Instant? = null,
    /** Texto exato do servidor (concorrência otimista). */
    val updatedAt: String = "",
    val queuedAt: Instant? = null,
    val computedAt: Instant? = null,
) {
    val input: Map<String, JsonElement> get() = rawInput.objectOrEmpty
    val options: RgpsOptions get() = RgpsOptions.from(rawOptions)
    val result: JsonElement? get() = rawResult?.takeIf { it !is JsonNull }
    val messages: List<String> get() = rawMessages.strings

    /** Links "https://" para reabrir na Fábrica (`tempo`, `rmi`, `atrasados`). */
    val permalinks: Map<String, String>
        get() = rawPermalinks.objectOrEmpty.mapNotNull { (k, v) -> v.stringValue?.takeIf { it.startsWith("https://") }?.let { k to it } }.toMap()

    val isRunning: Boolean get() = RgpsCatalogLabels.isRunning(status)
    val statusLabel: String get() = RgpsCatalogLabels.statusLabels[status] ?: status
}

/** Corpo de `POST/PUT /rgps-calculations`. */
data class RgpsSaveBody(
    val kind: String,
    val description: String,
    val input: Map<String, JsonElement>,
    val options: RgpsOptions,
    val matterId: String?,
    val contactId: String?,
    val expectedUpdatedAt: String? = null,
) {
    fun toJson(): JsonObject = jsonObjectOf(
        "kind" to kind,
        "description" to description,
        "input" to JsonObject(input),
        "options" to options.toJson(),
        "matterId" to (matterId ?: JsonNull),
        "contactId" to (contactId ?: JsonNull),
        "expectedUpdatedAt" to expectedUpdatedAt,
    )
}

/** Tipos de leitura de documento pela Fábrica. */
enum class RgpsReadingType(val raw: String) {
    CNIS("cnis"), CARTA("carta"), RDCTC("rdctc"), PAP("pap"), PREVJUD("prevjud"),
    CALC_TEMPO("calc-tempo"), CALC_RMI("calc-rmi"), CALC_ATRASADOS("calc-atrasados"),
}

@Serializable
data class RgpsReadingStarted(val id: String = "")

/** Andamento da leitura (`{state: running|done|failed}`). */
@Serializable
data class RgpsReading(
    val state: String = "running",
    val result: JsonElement? = null,
    @SerialName("messages") val rawMessages: JsonElement? = null,
    val error: String? = null,
) {
    val messages: List<String> get() = rawMessages.strings
}

/** Pesquisa de tempo especial (`GET /rgps/special-time`). */
@Serializable
data class RgpsSpecialTimePage(val items: List<JsonElement> = emptyList(), val page: PageInfo = PageInfo()) {
    @Serializable
    data class PageInfo(
        @Serializable(with = FlexIntSerializer::class) val current: Int = 1,
        @Serializable(with = FlexIntSerializer::class) val last: Int = 1,
        @Serializable(with = FlexIntSerializer::class) val count: Int = 0,
    )
}

/** Trecho normativo (texto com introdução/revogação). */
data class RgpsTrecho(
    val texto: String,
    val introduzido: String? = null,
    val revogado: String? = null,
    val observacao: String? = null,
    val notaEditorial: String? = null,
) {
    val note: String?
        get() {
            val parts = listOfNotNull(introduzido?.let { "Introduzido: $it" }, revogado?.let { "Revogado: $it" }, observacao, notaEditorial).filter { it.isNotEmpty() }
            return if (parts.isEmpty()) null else parts.joinToString(" · ")
        }

    companion object {
        fun list(v: JsonElement?): List<RgpsTrecho> = (v as? kotlinx.serialization.json.JsonArray ?: emptyList()).mapNotNull { t ->
            val texto = t["texto"].stringValue ?: return@mapNotNull null
            RgpsTrecho(texto, t["introduzido"].stringValue, t["revogado"].stringValue, t["observacao"].stringValue, t["notaEditorial"].stringValue)
        }
    }
}

/** Item da pesquisa de tempo especial, lido do JSON da Fábrica. */
data class RgpsSpecialItem(
    val id: String,
    val code: String,
    val decree: String,
    val typeLabel: String?,
    val names: List<RgpsTrecho>,
    val descriptions: List<RgpsTrecho>,
    val minimumTime: String?,
    val classification: String?,
    val observations: List<RgpsTrecho>,
    val sourceName: String?,
    val sourceURL: String?,
    val correctedTerm: String?,
) {
    companion object {
        fun from(v: JsonElement): RgpsSpecialItem? {
            val e = v["entrada"] ?: return null
            val id = e["id"].stringValue ?: return null
            val item = e["item"]
            val minimum = RgpsTrecho.list(item["tempoMinimo"]).map { it.texto }
            val cls = RgpsTrecho.list(item["classificacao"]).map { it.texto }
            val url = e["decreto"]["fonte"]["url"].stringValue
            return RgpsSpecialItem(
                id = id,
                code = item["codigo"].stringValue ?: e["secao"]["codigo"].stringValue ?: "—",
                decree = listOfNotNull(e["decreto"]["titulo"].stringValue, e["decreto"]["anexo"].stringValue).joinToString(" · "),
                typeLabel = when (val t = e["decreto"]["tipo"].stringValue) {
                    null -> null
                    "AGENTE_NOCIVO" -> "Agente nocivo"
                    else -> t.let { "Categoria profissional" }
                },
                names = RgpsTrecho.list(item["nome"]),
                descriptions = RgpsTrecho.list(item["descricao"]),
                minimumTime = minimum.ifEmpty { null }?.joinToString(", "),
                classification = cls.ifEmpty { null }?.joinToString(", "),
                observations = RgpsTrecho.list(item["observacoes"]),
                sourceName = e["decreto"]["fonte"]["nome"].stringValue,
                sourceURL = url?.takeIf { it.startsWith("https://") },
                correctedTerm = v["termoCorrigido"].stringValue,
            )
        }
    }
}

/** Tabelas da Fábrica (`GET /rgps/tables/{limites|reajuste}`). */
@Serializable
data class RgpsTableResponse(val items: List<JsonElement> = emptyList())

internal fun jsonString(s: String): JsonPrimitive = JsonPrimitive(s)
