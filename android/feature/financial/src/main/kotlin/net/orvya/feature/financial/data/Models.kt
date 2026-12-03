@file:UseSerializers(InstantSerializer::class, LocalDateSerializer::class)

package net.orvya.feature.financial.data

import java.math.BigDecimal
import java.time.Instant
import java.time.LocalDate
import kotlinx.serialization.KSerializer
import kotlinx.serialization.Serializable
import kotlinx.serialization.UseSerializers
import kotlinx.serialization.descriptors.PrimitiveKind
import kotlinx.serialization.descriptors.PrimitiveSerialDescriptor
import kotlinx.serialization.descriptors.SerialDescriptor
import kotlinx.serialization.encoding.Decoder
import kotlinx.serialization.encoding.Encoder
import kotlinx.serialization.json.JsonDecoder
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonEncoder
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import net.orvya.kit.DecimalStringSerializer
import net.orvya.kit.InstantSerializer
import net.orvya.kit.LocalDateSerializer
import net.orvya.kit.iso
import net.orvya.kit.jsonObjectOf

// Modelos do Financeiro (lançamentos, contas, categorias, centros de custo, transferências, fluxo de caixa, faturas,
// faturamento) e de Honorários/Despesas (módulo billing). Contrato: backend/app/Modules/{Financial,Billing}.

/** Número que a API manda ora como string decimal ("4.65", "100"), ora como número JSON (4.65): guarda o texto. */
@Serializable(with = FinFlexSerializer::class)
data class FinFlex(val raw: String) {
    constructor(value: Double) : this(format(value))

    val double: Double get() = raw.toDoubleOrNull() ?: 0.0
    val decimal: BigDecimal get() = raw.trim().toBigDecimalOrNull() ?: BigDecimal.ZERO
    val int: Int? get() = raw.toIntOrNull() ?: raw.toDoubleOrNull()?.toInt()

    override fun toString(): String = raw

    companion object {
        fun format(d: Double): String =
            if (d == Math.rint(d) && kotlin.math.abs(d) < 1e15) d.toLong().toString() else d.toString()
    }
}

/** Lê texto, inteiro, decimal ou booleano; envia como número JSON quando o texto é numérico (percentuais e retenções). */
object FinFlexSerializer : KSerializer<FinFlex> {
    override val descriptor: SerialDescriptor = PrimitiveSerialDescriptor("FinFlex", PrimitiveKind.STRING)

    override fun deserialize(decoder: Decoder): FinFlex {
        if (decoder is JsonDecoder) {
            val p = decoder.decodeJsonElement() as? JsonPrimitive ?: return FinFlex("0")
            if (p.isString) return FinFlex(p.content)
            p.booleanOrNull?.let { return FinFlex(if (it) "1" else "0") }
            val content = p.content
            content.toLongOrNull()?.let { return FinFlex(it.toString()) }
            content.toDoubleOrNull()?.let { return FinFlex(it) }
            return FinFlex(content)
        }
        return FinFlex(decoder.decodeString())
    }

    override fun serialize(encoder: Encoder, value: FinFlex) {
        if (encoder is JsonEncoder) {
            encoder.encodeJsonElement(value.json)
        } else {
            encoder.encodeString(value.raw)
        }
    }
}

/** Valor JSON do número (inteiro sem ".0", decimal sem zeros à direita). */
val FinFlex.json: JsonElement
    get() {
        val t = raw.trim()
        t.toLongOrNull()?.let { return JsonPrimitive(it) }
        val d = t.toBigDecimalOrNull() ?: return JsonPrimitive(raw)
        val s = d.stripTrailingZeros()
        return if (s.scale() <= 0) JsonPrimitive(s.toBigInteger()) else JsonPrimitive(s)
    }

/** Par valor/rótulo dos seletores. */
data class FinOption(val value: String, val label: String)

// MARK: - Referências

@Serializable
data class FinNamedRef(val id: String, val name: String = "")

/** Vínculo genérico das linhas de faturamento (`client {id,name}`, `matter {id,title,type}`, `consultation {id,subject}`). */
@Serializable
data class FinRef(
    val id: String,
    val name: String? = null,
    val title: String? = null,
    val subject: String? = null,
    val type: String? = null,
) {
    val label: String get() = name ?: title ?: subject ?: ""
}

@Serializable
data class FinAccountRef(
    val id: String,
    val name: String = "",
    val chargeProvider: String? = null,
    val chargeEnabled: Boolean? = null,
)

@Serializable
data class FinCategoryRef(val id: String, val name: String = "", val color: String? = null, val parentId: String? = null)

@Serializable
data class FinMatterRef(val id: String, val title: String? = null)

@Serializable
data class FinAttachment(
    /** Hash estável do anexo (sha256 da chave): a exclusão usa este id. */
    val id: String? = null,
    val index: Int = 0,
    val name: String = "",
)

// MARK: - Contas, categorias, centros de custo

@Serializable
data class FinAccount(
    val id: String,
    val name: String = "",
    val kind: String = "CHECKING",
    val isDefault: Boolean = false,
    val isActive: Boolean = true,
    val startDate: LocalDate? = null,
    @Serializable(with = DecimalStringSerializer::class) val openingBalance: String? = null,
    val bankCode: String? = null,
    val agency: String? = null,
    val accountNumber: String? = null,
    val managerContactId: String? = null,
    val manager: FinNamedRef? = null,
    val chargeProvider: String? = null,
    val chargeEnabled: Boolean? = null,
    val chargeStatus: String? = null,
    val chargeEnvironment: String? = null,
    val chargeKeyLast4: String? = null,
    @Serializable(with = DecimalStringSerializer::class) val balance: String? = null,
    @Serializable(with = DecimalStringSerializer::class) val pendingIn: String? = null,
    @Serializable(with = DecimalStringSerializer::class) val pendingOut: String? = null,
    @Serializable(with = DecimalStringSerializer::class) val forecastBalance: String? = null,
) {
    val isChargeEnabled: Boolean get() = chargeEnabled == true
    val kindLabel: String get() = if (kind == "CHECKING") "Conta corrente" else "Outros"

    /** Contas que aparecem em Cobranças: credenciadas e ativas. */
    val isChargeAccount: Boolean get() = isChargeEnabled && isActive
}

data class FinAccountInput(
    val name: String,
    val kind: String = "CHECKING",
    val isDefault: Boolean = false,
    val isActive: Boolean = true,
    val startDate: LocalDate? = null,
    val openingBalance: String = "0",
    val bankCode: String? = null,
    val agency: String? = null,
    val accountNumber: String? = null,
    val managerContactId: String? = null,
) {
    fun toJson(): JsonObject = jsonObjectOf(
        "name" to name,
        "kind" to kind,
        "isDefault" to isDefault,
        "isActive" to isActive,
        "startDate" to startDate?.iso,
        "openingBalance" to openingBalance,
        "bankCode" to bankCode,
        "agency" to agency,
        "accountNumber" to accountNumber,
        "managerContactId" to managerContactId,
    )
}

@Serializable
data class FinCategory(
    val id: String,
    val name: String = "",
    val color: String = "#626E85",
    val parentId: String? = null,
    val allowsEntries: Boolean = true,
    val isSystem: Boolean? = null,
    val defaultFor: String? = null,
    val status: String = "ACTIVE",
    val entriesCount: Int? = null,
    val children: List<FinCategory>? = null,
) {
    val isActive: Boolean get() = status == "ACTIVE"
}

@Serializable
data class FinCategoryList(val count: Int = 0, val items: List<FinCategory> = emptyList()) {
    /** Raízes e filhas numa lista só (filtros e seleção). */
    val flattened: List<FinCategory> get() = items.flatMap { listOf(it) + (it.children ?: emptyList()) }

    /** Opções do seletor de categoria do lançamento: ativas que aceitam lançamento (como `categoryOptions` do web). */
    fun entryOptions(current: String? = null): List<FinCategoryOption> {
        val out = mutableListOf<FinCategoryOption>()
        for (c in items) {
            val visible = c.isActive || c.id == current
            val kids = (c.children ?: emptyList()).filter { it.isActive || it.id == current }
            if (!visible && kids.isEmpty()) continue
            if (c.allowsEntries && visible) out += FinCategoryOption(c, false)
            for (k in kids) if (k.allowsEntries) out += FinCategoryOption(k, true)
        }
        return out
    }
}

data class FinCategoryOption(val category: FinCategory, val isChild: Boolean) {
    val id: String get() = category.id
}

data class FinCategoryInput(
    val name: String,
    val color: String = "#626E85",
    val parentId: String? = null,
    val allowsEntries: Boolean = true,
    val status: String = "ACTIVE",
) {
    fun toJson(): JsonObject = jsonObjectOf(
        "name" to name,
        "color" to color,
        "parentId" to parentId,
        "allowsEntries" to allowsEntries,
        "status" to status,
    )
}

@Serializable
data class FinCostCenter(val id: String, val name: String = "", val status: String = "ACTIVE", val entriesCount: Int? = null) {
    val isActive: Boolean get() = status == "ACTIVE"
}

// MARK: - Lançamentos

@Serializable
data class FinBillRef(val id: String, val number: Int = 0, val status: String = "")

@Serializable
data class FinEntry(
    val id: String,
    val direction: String = "IN",
    val kind: String = "STANDALONE",
    val settled: Boolean = false,
    val dueDate: LocalDate? = null,
    val settledAt: LocalDate? = null,
    val counterpartId: String? = null,
    val counterpart: FinNamedRef? = null,
    val description: String = "",
    @Serializable(with = DecimalStringSerializer::class) val value: String = "0",
    val documentNumber: String? = null,
    val attachments: List<FinAttachment>? = null,
    val categoryId: String = "",
    val category: FinCategoryRef? = null,
    val costCenterId: String? = null,
    val costCenter: FinNamedRef? = null,
    val accountId: String = "",
    val account: FinAccountRef? = null,
    val matterId: String? = null,
    val matter: FinMatterRef? = null,
    val recurringMonthly: Boolean? = null,
    val recurrenceGroupId: String? = null,
    val transferId: String? = null,
    val billId: String? = null,
    /** `settled` | `pending` | `overdue`. */
    val status: String = "pending",
    val isTransfer: Boolean? = null,
    val chargeExternalId: String? = null,
    val chargeStatus: String? = null,
    val chargeUrl: String? = null,
    val boletoUrl: String? = null,
    val identificationField: String? = null,
    val pixPayload: String? = null,
    val recurrenceCount: Int? = null,
    val bill: FinBillRef? = null,
    /** Só na criação: ids das ocorrências criadas (12 com "Repetir mensalmente"). */
    val createdIds: List<String>? = null,
) {
    val isIn: Boolean get() = direction == "IN"
    val transfer: Boolean get() = isTransfer == true || transferId != null
    val isRecurringSeries: Boolean get() = recurrenceGroupId != null && recurringMonthly == true

    /** "Recebida", "A pagar", "Vencida" (`ENTRY_STATUS_LABEL` do web). */
    val statusLabel: String get() = statusLabel(status, direction)

    val kindLabel: String
        get() {
            if (transfer) return "Transferência"
            return (if (isIn) inKinds else outKinds).firstOrNull { it.value == kind }?.label ?: kind
        }

    /** Cobrança já emitida para o lançamento (boleto/Pix), no formato da emissão. */
    val charge: FinChargeResult?
        get() = FinChargeResult.fromRecord(chargeStatus, chargeUrl, boletoUrl, identificationField, pixPayload)

    companion object {
        fun statusLabel(status: String, direction: String): String = when (status) {
            "settled" -> if (direction == "IN") "Recebida" else "Paga"
            "overdue" -> "Vencida"
            else -> if (direction == "IN") "A receber" else "A pagar"
        }

        val inKinds = listOf(FinOption("STANDALONE", "Entrada avulsa"), FinOption("ADVANCE", "Adiantamento de despesa"), FinOption("HONORARY", "Honorário"))
        val outKinds = listOf(FinOption("STANDALONE", "Saída avulsa"), FinOption("CLIENT_EXPENSE", "Despesa de cliente"))
    }
}

@Serializable
data class FinEntriesTotals(
    @Serializable(with = DecimalStringSerializer::class) val `in`: String = "0",
    @Serializable(with = DecimalStringSerializer::class) val out: String = "0",
    @Serializable(with = DecimalStringSerializer::class) val balance: String = "0",
    @Serializable(with = DecimalStringSerializer::class) val inSettled: String = "0",
    @Serializable(with = DecimalStringSerializer::class) val outSettled: String = "0",
    @Serializable(with = DecimalStringSerializer::class) val settledBalance: String = "0",
    @Serializable(with = DecimalStringSerializer::class) val inPending: String = "0",
    @Serializable(with = DecimalStringSerializer::class) val outPending: String = "0",
    val settledCount: Int = 0,
    val inPendingCount: Int = 0,
    val outPendingCount: Int = 0,
)

@Serializable
data class FinEntriesPage(
    val items: List<FinEntry> = emptyList(),
    val nextCursor: String? = null,
    val total: Int? = null,
    val totals: FinEntriesTotals? = null,
)

@Serializable
data class FinEntrySummary(val groups: Map<String, Group> = emptyMap()) {
    @Serializable
    data class Group(val count: Int = 0, @Serializable(with = DecimalStringSerializer::class) val value: String = "0")
}

/** Filtros da lista de lançamentos (`GET /financial/entries`). */
data class FinEntryFilters(
    val q: String? = null,
    val from: LocalDate? = null,
    val to: LocalDate? = null,
    val accountIds: List<String> = emptyList(),
    val categoryIds: List<String> = emptyList(),
    val costCenterIds: List<String> = emptyList(),
    /** `IN` | `OUT`. */
    val direction: String? = null,
    /** `settled` | `pending` | `overdue`. */
    val status: String? = null,
    val counterpartId: String? = null,
    val matterId: String? = null,
) {
    fun query(): net.orvya.kit.Query = net.orvya.kit.Query().apply {
        add("q", q?.trim()?.takeIf { it.isNotEmpty() })
        add("from", from)
        add("to", to)
        if (accountIds.isNotEmpty()) add("accountId", accountIds.joinToString(","))
        if (categoryIds.isNotEmpty()) add("categoryId", categoryIds.joinToString(","))
        if (costCenterIds.isNotEmpty()) add("costCenterId", costCenterIds.joinToString(","))
        add("direction", direction)
        add("status", status)
        add("counterpartId", counterpartId)
        add("matterId", matterId)
    }

    companion object {
        /** Primeiro e último dia do mês, como `monthBounds` do web. */
        fun month(year: Int, month: Int): Pair<LocalDate, LocalDate> {
            val first = LocalDate.of(year, month, 1)
            return first to first.plusMonths(1).minusDays(1)
        }
    }
}

/** Corpo da criação (`POST /financial/entries`) e da edição (`PUT`, sem `direction`/`recurringMonthly`, com `scope`). */
data class FinEntryInput(
    val direction: String?,
    val kind: String,
    val settled: Boolean,
    val dueDate: LocalDate,
    val settledAt: LocalDate?,
    val counterpartId: String,
    val description: String,
    val value: String,
    val documentNumber: String?,
    val categoryId: String,
    val costCenterId: String?,
    val accountId: String,
    val matterId: String?,
    val recurringMonthly: Boolean? = null,
    val scope: String? = null,
) {
    /** Opcionais vazios vão como `null` (o backend limpa o campo), e não omitidos. */
    fun toJson(): JsonObject = jsonObjectOf(
        "direction" to direction,
        "kind" to kind,
        "settled" to settled,
        "dueDate" to dueDate.iso,
        "settledAt" to (settledAt?.iso ?: JsonNull),
        "counterpartId" to counterpartId,
        "description" to description,
        "value" to value,
        "documentNumber" to (documentNumber ?: JsonNull),
        "categoryId" to categoryId,
        "costCenterId" to (costCenterId ?: JsonNull),
        "accountId" to accountId,
        "matterId" to (matterId ?: JsonNull),
        "recurringMonthly" to recurringMonthly,
        "scope" to scope,
    )
}

@Serializable
data class FinTransfer(
    val id: String,
    val fromAccountId: String = "",
    val toAccountId: String = "",
    val date: LocalDate? = null,
    @Serializable(with = DecimalStringSerializer::class) val value: String = "0",
    val documentNumber: String? = null,
    val description: String = "",
    val responsibleId: String? = null,
    val entries: List<FinEntry>? = null,
)

data class FinTransferInput(
    val fromAccountId: String,
    val toAccountId: String,
    val date: LocalDate,
    val value: String,
    val documentNumber: String?,
    val description: String,
    val responsibleId: String,
) {
    fun toJson(): JsonObject = jsonObjectOf(
        "fromAccountId" to fromAccountId,
        "toAccountId" to toAccountId,
        "date" to date.iso,
        "value" to value,
        "documentNumber" to documentNumber,
        "description" to description,
        "responsibleId" to responsibleId,
    )
}

// MARK: - Fluxo de caixa

@Serializable
data class FinCashCell(
    @Serializable(with = DecimalStringSerializer::class) val realized: String = "0",
    @Serializable(with = DecimalStringSerializer::class) val forecast: String = "0",
) {
    fun value(useForecast: Boolean): String = if (useForecast) forecast else realized
}

@Serializable
data class FinCashMonth(
    val index: Int = 0,
    val label: String = "",
    /** `past` | `current` | `future`. */
    val kind: String = "past",
)

@Serializable
data class FinCashRow(
    val categoryId: String = "",
    val name: String = "",
    val color: String? = null,
    val parentName: String? = null,
    val values: List<FinCashCell> = emptyList(),
)

@Serializable
data class FinCashFlow(
    val year: Int = 0,
    val currentMonth: Int? = null,
    val months: List<FinCashMonth> = emptyList(),
    val openingBalance: List<FinCashCell> = emptyList(),
    val inflows: List<FinCashRow> = emptyList(),
    val inflowTotal: List<FinCashCell> = emptyList(),
    val outflows: List<FinCashRow> = emptyList(),
    val outflowTotal: List<FinCashCell> = emptyList(),
    val transfers: List<FinCashCell>? = null,
    val periodBalance: List<FinCashCell> = emptyList(),
    val closingBalance: List<FinCashCell> = emptyList(),
)

// MARK: - Faturas

@Serializable
data class FinTaxItem(
    val name: String = "",
    val pct: FinFlex = FinFlex("0"),
    val base: FinFlex? = null,
    val value: FinFlex = FinFlex("0"),
    val applied: Boolean = false,
)

@Serializable
data class FinBillTaxes(
    val taxableBase: FinFlex? = null,
    val expensesTotal: FinFlex? = null,
    val totalRetained: FinFlex? = null,
    val simplesNacional: Boolean? = null,
    val items: List<FinTaxItem>? = null,
)

@Serializable
data class FinBillEntry(
    val id: String,
    val settled: Boolean? = null,
    val settledAt: LocalDate? = null,
    val accountId: String? = null,
    val account: FinAccountRef? = null,
)

@Serializable
data class FinBill(
    val id: String,
    val number: Int = 0,
    val clientId: String = "",
    val client: FinNamedRef? = null,
    val issueDate: LocalDate? = null,
    val dueDate: LocalDate? = null,
    @Serializable(with = DecimalStringSerializer::class) val grossValue: String = "0",
    @Serializable(with = DecimalStringSerializer::class) val netValue: String = "0",
    val taxes: FinBillTaxes? = null,
    /** `OPEN` | `OVERDUE` | `PAID` | `CANCELED`. */
    val status: String = "OPEN",
    val statusLabel: String? = null,
    val paidAt: LocalDate? = null,
    val entryId: String? = null,
    val notes: String? = null,
    val chargeExternalId: String? = null,
    val chargeStatus: String? = null,
    val chargeUrl: String? = null,
    val boletoUrl: String? = null,
    val identificationField: String? = null,
    val pixPayload: String? = null,
    val entry: FinBillEntry? = null,
    /** Só no detalhe (`GET /financial/bills/{id}`). */
    val honoraries: List<FinHonorary>? = null,
    val expenses: List<FinExpense>? = null,
) {
    val isOpen: Boolean get() = status == "OPEN" || status == "OVERDUE"
    val label: String get() = statusLabel ?: statusLabels[status] ?: status

    val charge: FinChargeResult?
        get() = FinChargeResult.fromRecord(chargeStatus, chargeUrl, boletoUrl, identificationField, pixPayload)

    companion object {
        val statusLabels = mapOf("OPEN" to "Em aberto", "OVERDUE" to "Vencida", "PAID" to "Paga", "CANCELED" to "Cancelada")
    }
}

@Serializable
data class FinBillList(val items: List<FinBill> = emptyList(), val count: Int = 0, val totals: Totals = Totals()) {
    @Serializable
    data class Totals(
        @Serializable(with = DecimalStringSerializer::class) val gross: String = "0",
        @Serializable(with = DecimalStringSerializer::class) val net: String = "0",
        @Serializable(with = DecimalStringSerializer::class) val paid: String = "0",
    )
}

@Serializable
data class FinToBillRow(
    val clientId: String,
    val clientName: String = "",
    @Serializable(with = DecimalStringSerializer::class) val expenses: String = "0",
    @Serializable(with = DecimalStringSerializer::class) val honoraries: String = "0",
    @Serializable(with = DecimalStringSerializer::class) val total: String = "0",
    val itemsCount: Int = 0,
)

@Serializable
data class FinToBillList(val items: List<FinToBillRow> = emptyList(), val totals: Totals = Totals()) {
    @Serializable
    data class Totals(
        @Serializable(with = DecimalStringSerializer::class) val expenses: String = "0",
        @Serializable(with = DecimalStringSerializer::class) val honoraries: String = "0",
        @Serializable(with = DecimalStringSerializer::class) val total: String = "0",
    )
}

@Serializable
data class FinToBillClient(
    val client: Client = Client(""),
    val honoraries: List<FinHonorary> = emptyList(),
    val expenses: List<FinExpense> = emptyList(),
    val simplesNacional: Boolean? = null,
) {
    @Serializable
    data class Client(val id: String, val name: String = "", val kind: String? = null, val simplesNacional: Boolean? = null)
}

@Serializable
data class FinBillPreview(
    @Serializable(with = DecimalStringSerializer::class) val honoraries: String = "0",
    @Serializable(with = DecimalStringSerializer::class) val expenses: String = "0",
    @Serializable(with = DecimalStringSerializer::class) val gross: String = "0",
    @Serializable(with = DecimalStringSerializer::class) val net: String = "0",
    val taxes: FinBillTaxes = FinBillTaxes(),
)

@Serializable
data class FinBillingTaxRule(val name: String = "", val pct: FinFlex = FinFlex("0"), val minRetention: FinFlex = FinFlex("0"))

/** Faturamento do escritório (`/office/billing-settings`, só administrador e plano `financial`). */
@Serializable
data class FinBillingSettings(
    val nextInvoiceNumber: Int = 1,
    val serviceType: String? = null,
    val notes: String? = null,
    val taxes: List<FinBillingTaxRule> = emptyList(),
    val simplesNacional: Boolean = false,
)

// MARK: - Emissão de boleto/Pix a partir de lançamento ou fatura

@Serializable
data class FinChargeResult(
    val entryId: String? = null,
    val billId: String? = null,
    val accountId: String? = null,
    val chargeExternalId: String? = null,
    val status: String? = null,
    val billingType: String? = null,
    @Serializable(with = DecimalStringSerializer::class) val value: String? = null,
    val dueDate: LocalDate? = null,
    val invoiceUrl: String? = null,
    val bankSlipUrl: String? = null,
    val identificationField: String? = null,
    val pix: Pix? = null,
    val simulated: Boolean? = null,
    val environment: String? = null,
) {
    @Serializable
    data class Pix(val payload: String = "", val expiresAt: Instant? = null)

    val statusLabel: String? get() = status?.let { FinChargeLabels.status(it) }
    val key: String get() = chargeExternalId ?: ((identificationField ?: "") + (invoiceUrl ?: "") + (pix?.payload ?: ""))

    companion object {
        /** Campos de cobrança gravados no lançamento/fatura (`chargeFromRecord` do web). */
        fun fromRecord(status: String?, url: String?, boletoUrl: String?, identificationField: String?, pixPayload: String?): FinChargeResult? {
            if (status == null && url == null && identificationField == null && pixPayload == null) return null
            return FinChargeResult(
                status = status, invoiceUrl = url, bankSlipUrl = boletoUrl, identificationField = identificationField,
                pix = pixPayload?.let { Pix(it, null) },
            )
        }
    }
}

/** Rótulos das cobranças (`CHARGE_*_LABEL` do backend). */
object FinChargeLabels {
    val statuses = mapOf(
        "PENDING" to "Aguardando pagamento", "AWAITING_RISK_ANALYSIS" to "Pagamento em análise", "RECEIVED" to "Recebida",
        "RECEIVED_IN_CASH" to "Recebida em dinheiro", "CONFIRMED" to "Confirmada", "OVERDUE" to "Vencida", "REFUNDED" to "Estornada",
        "REFUND_REQUESTED" to "Estorno solicitado", "REFUND_IN_PROGRESS" to "Estorno em processamento", "CHARGEBACK_REQUESTED" to "Chargeback recebido",
        "CHARGEBACK_DISPUTE" to "Em disputa de chargeback", "AWAITING_CHARGEBACK_REVERSAL" to "Aguardando repasse da disputa",
        "DUNNING_REQUESTED" to "Em negativação", "DUNNING_RECEIVED" to "Recuperada", "CANCELED" to "Cancelada", "DELETED" to "Removida",
    )

    fun status(code: String): String = statuses[code] ?: code

    val billingTypes = mapOf(
        "UNDEFINED" to "Pergunte ao cliente", "BOLETO" to "Boleto Bancário", "CREDIT_CARD" to "Cartão de crédito", "PIX" to "Pix", "CARNET" to "Carnê",
        "DEBIT_CARD" to "Cartão de débito", "TRANSFER" to "Transferência", "DEPOSIT" to "Depósito",
    )
    val billingTypeOrder = listOf("UNDEFINED", "BOLETO", "CREDIT_CARD", "PIX", "CARNET")

    val groups = listOf("RECEIVED", "CONFIRMED", "PENDING", "OVERDUE")
    val groupLabels = mapOf("RECEIVED" to "Recebidas", "CONFIRMED" to "Confirmadas", "PENDING" to "Aguardando pagamento", "OVERDUE" to "Vencidas")
    val invoiceStatuses = mapOf(
        "SCHEDULED" to "Agendada", "AUTHORIZED" to "Emitida", "PROCESSING_CANCELLATION" to "Cancelamento em processamento",
        "CANCELED" to "Cancelada", "CANCELLATION_DENIED" to "Cancelamento negado", "ERROR" to "Erro na emissão",
    )
    val providers = mapOf("ASAAS" to "Asaas", "EFI" to "Efí Bank")

    fun provider(code: String?): String = code?.let { providers[it] } ?: "Asaas"

    /** Ambiente para exibição (na Efí, o sandbox se chama homologação). */
    fun environment(provider: String?, env: String?): String {
        if (env == null) return ""
        if (provider == "EFI" && env == "SANDBOX") return "Homologação"
        return mapOf("SANDBOX" to "Sandbox", "PRODUCTION" to "Produção", "SIMULATED" to "Simulado")[env] ?: env
    }
}

// MARK: - Honorários e despesas (módulo billing)

@Serializable
data class FinHonorary(
    val id: String,
    /** `FIXED` | `SUCCESS_PERCENTAGE`. */
    val kind: String = "FIXED",
    val description: String = "",
    val dueDate: LocalDate? = null,
    @Serializable(with = DecimalStringSerializer::class) val value: String? = null,
    @Serializable(with = DecimalStringSerializer::class) val successPct: String? = null,
    val alertOnClose: Boolean? = null,
    val recurringMonthly: Boolean? = null,
    /** `TO_BILL` | `BILLED` | `RECEIVED` | `PENDING_SUCCESS`. */
    val status: String = "TO_BILL",
    @Serializable(with = DecimalStringSerializer::class) val receivedValue: String? = null,
    val matterId: String? = null,
    val consultationId: String? = null,
    val clientId: String = "",
    val responsibleId: String = "",
    val billId: String? = null,
    val client: FinRef? = null,
    val matter: FinRef? = null,
    val consultation: FinRef? = null,
) {
    val isSuccess: Boolean get() = kind == "SUCCESS_PERCENTAGE"
    val isEditable: Boolean get() = status == "TO_BILL" || status == "PENDING_SUCCESS"
    val statusLabel: String get() = statusLabels[status] ?: status

    companion object {
        val statusLabels = mapOf("TO_BILL" to "A faturar", "BILLED" to "Faturado", "RECEIVED" to "Recebido", "PENDING_SUCCESS" to "Aguardando êxito")
    }
}

@Serializable
data class FinExpense(
    val id: String,
    /** `CLIENT_EXPENSE` | `ADVANCE`. */
    val kind: String = "CLIENT_EXPENSE",
    val date: LocalDate? = null,
    @Serializable(with = DecimalStringSerializer::class) val value: String = "0",
    val description: String = "",
    /** `TO_REIMBURSE` | `BILLED` | `REIMBURSED` | `ADVANCED`. */
    val status: String = "TO_REIMBURSE",
    val attachments: List<FinAttachment>? = null,
    val matterId: String? = null,
    val consultationId: String? = null,
    val clientId: String = "",
    val responsibleId: String = "",
    val billId: String? = null,
    val client: FinRef? = null,
    val matter: FinRef? = null,
    val consultation: FinRef? = null,
) {
    val isAdvance: Boolean get() = kind == "ADVANCE"
    val isEditable: Boolean get() = status == "TO_REIMBURSE" || status == "ADVANCED"
    val statusLabel: String get() = statusLabels[status] ?: status

    companion object {
        val statusLabels = mapOf("TO_REIMBURSE" to "A reembolsar", "BILLED" to "Faturada", "REIMBURSED" to "Reembolsada", "ADVANCED" to "Adiantado")
    }
}

@Serializable
data class FinBillingSummary(
    val honoraries: Honoraries = Honoraries(),
    val expenses: Expenses = Expenses(),
    val advances: Advances = Advances(),
) {
    @Serializable
    data class Honoraries(
        val count: Int = 0,
        @Serializable(with = DecimalStringSerializer::class) val gross: String = "0",
        @Serializable(with = DecimalStringSerializer::class) val billedReceivedNet: String = "0",
        @Serializable(with = DecimalStringSerializer::class) val toBillNet: String = "0",
        @Serializable(with = DecimalStringSerializer::class) val toBillGross: String = "0",
    )

    @Serializable
    data class Expenses(
        val count: Int = 0,
        @Serializable(with = DecimalStringSerializer::class) val reimbursed: String = "0",
        @Serializable(with = DecimalStringSerializer::class) val toReimburse: String = "0",
    )

    @Serializable
    data class Advances(
        val count: Int = 0,
        @Serializable(with = DecimalStringSerializer::class) val advanced: String = "0",
        @Serializable(with = DecimalStringSerializer::class) val used: String = "0",
        @Serializable(with = DecimalStringSerializer::class) val balance: String = "0",
    )

    val isEmpty: Boolean get() = honoraries.count + expenses.count + advances.count == 0
}

/** Filtros de `GET /honoraries` e `GET /expenses`. */
data class FinBillingFilters(
    val q: String? = null,
    val status: List<String> = emptyList(),
    val kind: String? = null,
    val clientId: String? = null,
    val matterId: String? = null,
    val consultationId: String? = null,
    val responsibleId: String? = null,
    val from: LocalDate? = null,
    val to: LocalDate? = null,
) {
    fun query(): net.orvya.kit.Query = net.orvya.kit.Query().apply {
        add("q", q?.trim()?.takeIf { it.isNotEmpty() })
        if (status.isNotEmpty()) add("status", status.joinToString(","))
        add("kind", kind)
        add("clientId", clientId)
        add("matterId", matterId)
        add("consultationId", consultationId)
        add("responsibleId", responsibleId)
        add("from", from)
        add("to", to)
    }
}

/** Vínculos comuns (processo **ou** atendimento, cliente e responsável). Vazios vão como `null`. */
data class FinBillingLinks(val matterId: String?, val consultationId: String?, val clientId: String, val responsibleId: String) {
    val pairs: Array<Pair<String, Any?>>
        get() = arrayOf(
            "matterId" to (matterId ?: JsonNull),
            "consultationId" to (consultationId ?: JsonNull),
            "clientId" to clientId,
            "responsibleId" to responsibleId,
        )
}

data class FinHonoraryRowInput(val dueDate: LocalDate, val value: String, val description: String, val recurringMonthly: Boolean = false) {
    fun toJson(): JsonObject = jsonObjectOf(
        "dueDate" to dueDate.iso, "value" to value, "description" to description, "recurringMonthly" to recurringMonthly,
    )
}

data class FinHonoraryCreateInput(
    val kind: String,
    val items: List<FinHonoraryRowInput> = emptyList(),
    val successPct: Double? = null,
    val alertOnClose: Boolean = false,
    val description: String? = null,
    val links: FinBillingLinks,
) {
    fun toJson(): JsonObject = jsonObjectOf(
        "kind" to kind,
        "items" to items.map { it.toJson() },
        "successPct" to successPct,
        "alertOnClose" to alertOnClose,
        "description" to description,
        *links.pairs,
    )
}

/** Edição de honorário: só os campos do tipo (fixo: vencimento, valor; êxito: percentual, alerta) e os vínculos. */
data class FinHonoraryUpdateInput(
    val dueDate: LocalDate? = null,
    val value: String? = null,
    val description: String,
    val successPct: Double? = null,
    val alertOnClose: Boolean? = null,
    val links: FinBillingLinks,
) {
    fun toJson(): JsonObject = jsonObjectOf(
        "dueDate" to dueDate?.iso,
        "value" to value,
        "description" to description,
        "successPct" to successPct,
        "alertOnClose" to alertOnClose,
        *links.pairs,
    )
}

data class FinExpenseRowInput(val date: LocalDate, val value: String, val description: String) {
    fun toJson(): JsonObject = jsonObjectOf("date" to date.iso, "value" to value, "description" to description)
}

data class FinExpenseCreateInput(val kind: String, val items: List<FinExpenseRowInput>, val links: FinBillingLinks) {
    fun toJson(): JsonObject = jsonObjectOf("kind" to kind, "items" to items.map { it.toJson() }, *links.pairs)
}

data class FinExpenseUpdateInput(val kind: String, val date: LocalDate, val value: String, val description: String, val links: FinBillingLinks) {
    fun toJson(): JsonObject = jsonObjectOf("kind" to kind, "date" to date.iso, "value" to value, "description" to description, *links.pairs)
}

/** Arquivo para envio (multipart), sem depender da interface. */
class FinUpload(val name: String, val data: ByteArray, val mimeType: String)
