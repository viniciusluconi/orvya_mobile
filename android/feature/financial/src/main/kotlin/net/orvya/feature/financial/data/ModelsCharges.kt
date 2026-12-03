@file:UseSerializers(InstantSerializer::class, LocalDateSerializer::class)

package net.orvya.feature.financial.data

import java.time.Instant
import java.time.LocalDate
import kotlinx.serialization.Serializable
import kotlinx.serialization.UseSerializers
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import net.orvya.kit.DecimalStringSerializer
import net.orvya.kit.InstantSerializer
import net.orvya.kit.LocalDateSerializer
import net.orvya.kit.Query
import net.orvya.kit.iso
import net.orvya.kit.jsonObjectOf
import net.orvya.kit.parseLocalDate

// Cobranças do escritório aos seus clientes (Asaas ou Efí), credenciamento do provedor da conta e certificado/extrato
// da Efí. Contrato: backend/app/Modules/{Asaas,Efi,Charges}.

/** O que o provedor da conta oferece; a tela de cobrança se monta a partir disto, não por provedor fixo. */
@Serializable
data class FinChargeCapabilities(
    val customers: Boolean? = null,
    val invoices: Boolean? = null,
    val installments: Boolean? = null,
    val billingTypes: List<String>? = null,
    val installmentBillingTypes: List<String>? = null,
    val webhookAutoSetup: Boolean? = null,
    val editableFields: List<String>? = null,
    val fixedFine: Boolean? = null,
    val postalService: Boolean? = null,
    val feeReporting: Boolean? = null,
    val sandboxOverdue: Boolean? = null,
    val pixOnBoleto: Boolean? = null,
) {
    val types: List<String> get() = billingTypes ?: full.billingTypes ?: emptyList()
    val editable: List<String> get() = editableFields ?: full.editableFields ?: emptyList()
    val allowsInvoices: Boolean get() = invoices ?: true
    val allowsFixedFine: Boolean get() = fixedFine ?: true
    val allowsPostalService: Boolean get() = postalService ?: true

    /** Parcelamento conforme o provedor: no Asaas qualquer forma; na Efí, só o carnê. */
    fun parcelable(billingType: String): Boolean =
        (installments ?: true) && (installmentBillingTypes?.contains(billingType) ?: true)

    companion object {
        /** Padrão do Asaas (`FULL_CAPABILITIES` do web), usado enquanto o provedor não responde. */
        val full = FinChargeCapabilities(
            customers = true, invoices = true, installments = true, billingTypes = listOf("UNDEFINED", "BOLETO", "CREDIT_CARD", "PIX"),
            installmentBillingTypes = null, webhookAutoSetup = true,
            editableFields = listOf("value", "dueDate", "billingType", "description", "fine", "interest", "discount", "postalService"),
            fixedFine = true, postalService = true, feeReporting = true, sandboxOverdue = true, pixOnBoleto = false,
        )
    }
}

@Serializable
data class FinChargeDiscount(val value: FinFlex? = null, val type: String? = null, val dueDateLimitDays: Int? = null) {
    fun toJson(): JsonObject = jsonObjectOf("value" to value?.json, "type" to type, "dueDateLimitDays" to dueDateLimitDays)
}

/** Padrões de emissão da conta (multa, juros, desconto, instruções). */
@Serializable
data class FinChargeSettings(
    val finePct: FinFlex? = FinFlex(2.0),
    val interestPct: FinFlex? = FinFlex(1.0),
    val discount: FinChargeDiscount? = null,
    val instructions: String? = null,
    val notifyPayer: Boolean? = false,
    val registerFees: Boolean? = true,
    val daysToWriteOff: Int? = null,
) {
    /** `discount` e `daysToWriteOff` nulos vão como `null` (o servidor apaga o desconto/usa o padrão do provedor). */
    fun toJson(): JsonObject = jsonObjectOf(
        "finePct" to finePct?.json,
        "interestPct" to interestPct?.json,
        "discount" to (discount?.toJson() ?: JsonNull),
        "instructions" to (instructions ?: JsonNull),
        "notifyPayer" to notifyPayer,
        "registerFees" to registerFees,
        "daysToWriteOff" to (daysToWriteOff ?: JsonNull),
    )
}

/** Credenciamento da conta (`GET /financial/accounts/{id}/charge-provider`); `webhook` só volta no `connect`. */
@Serializable
data class FinChargeProvider(
    val accountId: String = "",
    val accountName: String? = null,
    /** `ASAAS` | `EFI` | null (não credenciada). */
    val provider: String? = null,
    val enabled: Boolean = false,
    val environment: String? = null,
    val keyMasked: String? = null,
    val walletId: String? = null,
    /** `ACTIVE` | `WEBHOOK_PENDING` | `ERROR`. */
    val status: String? = null,
    val webhookUrl: String? = null,
    val webhookId: String? = null,
    val lastEventAt: Instant? = null,
    val credentialedAt: Instant? = null,
    val lastCheckAt: Instant? = null,
    val settings: FinChargeSettings? = null,
    val capabilities: FinChargeCapabilities? = null,
    val listSorts: List<String>? = null,
    val contactLinks: Boolean? = null,
    val providers: List<String>? = null,
    val simulatedAvailable: Boolean? = null,
    val platformMode: String? = null,
    val webhook: Webhook? = null,
) {
    @Serializable
    data class Webhook(val status: String? = null, val manualSetup: Manual? = null) {
        @Serializable
        data class Manual(val url: String = "", val token: String = "")
    }

    val isEfi: Boolean get() = provider == "EFI"
}

/** Credenciais para testar/credenciar (Asaas: `apiKey`; Efí: `clientId`/`clientSecret`; simulado: nenhuma). */
data class FinChargeCredentials(
    val provider: String,
    val environment: String,
    val apiKey: String? = null,
    val clientId: String? = null,
    val clientSecret: String? = null,
    val settings: FinChargeSettings? = null,
) {
    fun toJson(): JsonObject = jsonObjectOf(
        "provider" to provider,
        "environment" to environment,
        "apiKey" to apiKey,
        "clientId" to clientId,
        "clientSecret" to clientSecret,
        "settings" to settings?.toJson(),
    )
}

@Serializable
data class FinChargeTestResult(
    val ok: Boolean = false,
    val walletId: String? = null,
    val balance: Double? = null,
    val error: String? = null,
    val code: String? = null,
)

@Serializable
data class FinChargeGroupSummary(
    @Serializable(with = DecimalStringSerializer::class) val value: String = "0",
    @Serializable(with = DecimalStringSerializer::class) val netValue: String? = null,
    val count: Int = 0,
    val customers: Int? = null,
    val share: Double? = null,
)

@Serializable
data class FinChargeSummary(
    val accountId: String = "",
    val provider: String? = null,
    val environment: String? = null,
    val capabilities: FinChargeCapabilities? = null,
    @Serializable(with = DecimalStringSerializer::class) val total: String = "0",
    val groups: Map<String, FinChargeGroupSummary> = emptyMap(),
)

@Serializable
data class FinChargeAdjust(val value: FinFlex? = null, val type: String? = null, val dueDateLimitDays: Int? = null)

@Serializable
data class FinChargeLinks(val view: String? = null, val pdf: String? = null, val cover: String? = null)

@Serializable
data class FinChargeInvoiceRef(val id: String, val status: String = "", val number: FinFlex? = null, val pdfUrl: String? = null)

@Serializable
data class FinCarnetRef(val id: FinFlex = FinFlex("0"), val parcels: Int = 0, val paid: Int = 0, val nextDueDate: String? = null)

/** Linha da listagem de cobranças (espelho do provedor). Na Efí, um carnê vira uma linha (`id = carnet:<id>`). */
@Serializable
data class FinChargeRow(
    val id: String,
    val customerId: String? = null,
    val customerName: String = "",
    val customerEmail: String? = null,
    val contactId: String? = null,
    @Serializable(with = DecimalStringSerializer::class) val value: String = "0",
    @Serializable(with = DecimalStringSerializer::class) val netValue: String? = null,
    val description: String? = null,
    val billingType: String? = null,
    val billingTypeLabel: String? = null,
    val status: String? = null,
    val statusLabel: String? = null,
    /** `RECEIVED` | `CONFIRMED` | `PENDING` | `OVERDUE` | null (estornos e outras). */
    val group: String? = null,
    /** "AAAA-MM-DD" do provedor. */
    val dueDate: String? = null,
    val paymentDate: String? = null,
    val dateCreated: String? = null,
    val invoiceUrl: String? = null,
    val bankSlipUrl: String? = null,
    val installment: FinFlex? = null,
    val installmentNumber: FinFlex? = null,
    val postalService: Boolean? = null,
    val fine: FinChargeAdjust? = null,
    val interestPct: Double? = null,
    val discount: FinChargeAdjust? = null,
    /** `entry` | `bill` | null: cobrança gerada por lançamento/fatura (gerida pelo registro de origem). */
    val origin: String? = null,
    /** `ORVYA` | `PROVIDER`. */
    val source: String? = null,
    val editable: Boolean? = null,
    val removable: Boolean? = null,
    val printable: Boolean? = null,
    val invoice: FinChargeInvoiceRef? = null,
    /** `CHARGE` | `CARNET`. */
    val kind: String? = null,
    val carnet: FinCarnetRef? = null,
    /** Aba Cobranças do contato: conta de origem da linha. */
    val accountId: String? = null,
    val accountName: String? = null,
    /** Parcelas do carnê: links e cancelamento. */
    val links: FinChargeLinks? = null,
    val canceled: Boolean? = null,
) {
    val isCarnet: Boolean get() = kind == "CARNET" && carnet != null
    val isEditable: Boolean get() = editable == true
    val isRemovable: Boolean get() = removable == true
    val isPrintable: Boolean get() = printable == true
    val isOpen: Boolean get() = status == "PENDING" || status == "OVERDUE"
    val due: LocalDate? get() = parseLocalDate(dueDate)
    val created: LocalDate? get() = parseLocalDate(dateCreated)
    val paid: LocalDate? get() = parseLocalDate(paymentDate)
    val typeLabel: String get() = billingTypeLabel ?: billingType?.let { FinChargeLabels.billingTypes[it] } ?: ""
    val stateLabel: String get() = if (canceled == true) "Cancelada" else (statusLabel ?: status?.let { FinChargeLabels.status(it) } ?: "")

    /** Link para o cliente pagar (fatura do provedor ou PDF do boleto). */
    val paymentLink: String? get() = invoiceUrl ?: bankSlipUrl ?: links?.view ?: links?.pdf
}

@Serializable
data class FinChargesPage(
    val items: List<FinChargeRow> = emptyList(),
    val total: Int = 0,
    @Serializable(with = DecimalStringSerializer::class) val totalValue: String = "0",
    val existing: Int = 0,
    val page: Int = 1,
    val pageSize: Int = 30,
) {
    val hasMore: Boolean get() = page * pageSize < total
}

/** Filtros e ordenação de `GET /financial/charges` (e do resumo/exportação). */
data class FinChargeFilters(
    val from: LocalDate? = null,
    val to: LocalDate? = null,
    /** Grupo (`RECEIVED`, `CONFIRMED`, `PENDING`, `OVERDUE`) ou `OTHER`. */
    val status: String? = null,
    val billingType: String? = null,
    /** Efí: `ORVYA` | `PROVIDER`. */
    val source: String? = null,
    val q: String? = null,
    /** `name`, `value`, `description`, `billingType`, `dueDate`, `created`. */
    val sort: String = "dueDate",
    val ascending: Boolean = false,
    val fresh: Boolean = false,
) {
    fun query(accountId: String, list: Boolean): Query = Query().apply {
        add("accountId", accountId)
        add("from", from)
        add("to", to)
        add("billingType", billingType)
        add("source", source)
        if (fresh) add("fresh", "true")
        if (list) {
            add("status", status)
            add("q", q?.trim()?.takeIf { it.isNotEmpty() })
            add("sort", sort)
            add("dir", if (ascending) "asc" else "desc")
        }
    }
}

/** Períodos do filtro por vencimento (`PERIOD_LABEL` do web). */
enum class FinChargePeriod(val raw: String, val label: String) {
    THIS_MONTH("this-month", "Este mês"),
    LAST_MONTH("last-month", "Mês passado"),
    NEXT_MONTH("next-month", "Próximo mês"),
    LAST_30("last-30", "Últimos 30 dias"),
    THIS_YEAR("this-year", "Este ano"),
    ALL("all", "Todo o período");

    /** Intervalo a partir de "hoje" (fuso do escritório), como `periodRange` do web. */
    fun range(today: LocalDate): Pair<LocalDate?, LocalDate?> {
        fun month(offset: Long): Pair<LocalDate?, LocalDate?> {
            val first = today.withDayOfMonth(1).plusMonths(offset)
            val b = FinEntryFilters.month(first.year, first.monthValue)
            return b.first to b.second
        }
        return when (this) {
            THIS_MONTH -> month(0)
            LAST_MONTH -> month(-1)
            NEXT_MONTH -> month(1)
            LAST_30 -> today.minusDays(29) to today
            THIS_YEAR -> LocalDate.of(today.year, 1, 1) to LocalDate.of(today.year, 12, 31)
            ALL -> null to null
        }
    }
}

@Serializable
data class FinChargeAdjustInput(val type: String = "PERCENTAGE", val value: Double = 0.0, val dueDateLimitDays: Int? = null)

/** Nova cobrança (`POST /financial/charges`) ou edição (`PUT`, sem `contactId`/`installmentCount`). */
@Serializable
data class FinChargeInput(
    val accountId: String,
    val contactId: String? = null,
    val billingType: String,
    val value: String,
    val dueDate: String,
    val interestPct: Double,
    val fine: FinChargeAdjustInput,
    val discount: FinChargeAdjustInput,
    val description: String? = null,
    val postalService: Boolean = false,
    val installmentCount: Int? = null,
) {
    companion object {
        fun of(
            accountId: String, contactId: String?, billingType: String, value: String, dueDate: LocalDate, interestPct: Double,
            fine: FinChargeAdjustInput, discount: FinChargeAdjustInput, description: String?, postalService: Boolean, installmentCount: Int?,
        ) = FinChargeInput(accountId, contactId, billingType, value, dueDate.iso, interestPct, fine, discount, description, postalService, installmentCount)
    }
}

@Serializable
data class FinChargeCustomer(
    val name: String? = null,
    val document: String? = null,
    val email: String? = null,
    val phone: String? = null,
    val address: String? = null,
)

@Serializable
data class FinChargeHistory(val at: String = "", val message: String = "")

@Serializable
data class FinChargeItem(val name: String = "", val value: FinFlex = FinFlex("0"), val amount: FinFlex = FinFlex("1"))

/** Detalhe de cobrança/parcela da Efí (`GET /financial/charges/{id}/detail`). */
@Serializable
data class FinChargeDetail(
    val provider: String? = null,
    val charge: FinChargeRow = FinChargeRow(""),
    val customer: FinChargeCustomer? = null,
    val history: List<FinChargeHistory>? = null,
    val items: List<FinChargeItem>? = null,
    val links: FinChargeLinks? = null,
    val carnet: Carnet? = null,
    val createdAt: String? = null,
) {
    @Serializable
    data class Carnet(val id: FinFlex = FinFlex("0"), val parcel: Int? = null, val parcels: Int? = null)
}

/** Carnê da Efí (`GET /financial/charges/carnets/{id}`). */
@Serializable
data class FinCarnetDetail(
    val provider: String? = null,
    val id: FinFlex = FinFlex("0"),
    /** `UP_TO_DATE` | `OVERDUE` | `PAID` | `CANCELED`. */
    val status: String = "",
    val statusLabel: String = "",
    @Serializable(with = DecimalStringSerializer::class) val value: String = "0",
    val createdAt: String? = null,
    val parcelsCount: Int = 0,
    val paid: Int = 0,
    val nextDueDate: String? = null,
    val customer: FinChargeCustomer? = null,
    val history: List<FinChargeHistory>? = null,
    val items: List<FinChargeItem>? = null,
    val links: FinChargeLinks? = null,
    val parcels: List<FinChargeRow> = emptyList(),
)

@Serializable
data class FinChargeContactCandidates(
    val payer: Payer = Payer(),
    val linked: FinNamedRef? = null,
    val candidates: List<Candidate> = emptyList(),
    val duplicate: Boolean = false,
) {
    @Serializable
    data class Payer(val name: String? = null, val document: String? = null, val email: String? = null)

    @Serializable
    data class Candidate(val id: String, val name: String = "", val kind: String? = null, val email: String? = null)
}

@Serializable
data class FinChargeContactLinked(val contact: FinNamedRef = FinNamedRef(""), val linked: Int = 0, val created: Boolean? = null)

@Serializable
data class FinContactCharges(val items: List<FinChargeRow> = emptyList(), val accounts: List<Account> = emptyList()) {
    @Serializable
    data class Account(val id: String, val name: String = "", val provider: String? = null, val error: String? = null)
}

@Serializable
data class FinChargeInvoiceView(val invoice: Invoice? = null, val canIssue: Boolean = false, val defaults: Defaults = Defaults()) {
    @Serializable
    data class Invoice(
        val id: String,
        val status: String = "",
        val statusDescription: String? = null,
        val number: FinFlex? = null,
        val pdfUrl: String? = null,
        val xmlUrl: String? = null,
        val effectiveDate: String? = null,
        val value: Double? = null,
    )

    @Serializable
    data class Defaults(
        val serviceDescription: String = "",
        @Serializable(with = DecimalStringSerializer::class) val value: String = "0",
        val effectiveDate: String = "",
        val customerName: String? = null,
    )
}

@Serializable
data class FinMunicipalService(val id: FinFlex = FinFlex(""), val description: String = "", val issTax: Double? = null)

@Serializable
data class FinChargeInvoiceTaxes(
    val retainIss: Boolean = false,
    val iss: Double = 0.0,
    val pis: Double = 0.0,
    val cofins: Double = 0.0,
    val csll: Double = 0.0,
    val inss: Double = 0.0,
    val ir: Double = 0.0,
)

@Serializable
data class FinChargeInvoiceInput(
    val accountId: String,
    val serviceDescription: String,
    val observations: String,
    val value: String,
    val deductions: String,
    val effectiveDate: String,
    val municipalServiceId: String? = null,
    val municipalServiceName: String,
    val taxes: FinChargeInvoiceTaxes,
)

@Serializable
data class FinChargeInvoiceIssued(val id: String, val status: String? = null, val number: FinFlex? = null, val pdfUrl: String? = null)

@Serializable
data class FinChargeSync(
    val supported: Boolean = false,
    val syncedAt: Instant? = null,
    val from: String? = null,
    val external: Int? = null,
    val listed: Int? = null,
    val written: Int? = null,
)

@Serializable
data class FinChargeBulkResult(val removed: Int = 0, val failed: List<Failure> = emptyList()) {
    @Serializable
    data class Failure(val id: String, val message: String = "")
}

// MARK: - Efí: certificado, saldo e extrato

@Serializable
data class FinEfiProbe(val scope: String = "", val label: String = "", val ok: Boolean = false, val message: String? = null)

@Serializable
data class FinEfiCertificate(
    val accountId: String = "",
    val environment: String? = null,
    val required: Boolean? = null,
    val present: Boolean = false,
    val fingerprint: String? = null,
    val expiresAt: Instant? = null,
    val expiringSoon: Boolean? = null,
    val expired: Boolean? = null,
    val available: Boolean? = null,
    val statementSyncedAt: Instant? = null,
    val probes: List<FinEfiProbe>? = null,
)

@Serializable
data class FinEfiBalance(
    @Serializable(with = DecimalStringSerializer::class) val available: String = "0",
    @Serializable(with = DecimalStringSerializer::class) val blocked: String? = null,
    val at: Instant? = null,
    val simulated: Boolean? = null,
)

@Serializable
data class FinEfiStatementLine(
    val id: String,
    val source: String? = null,
    val sourceLabel: String? = null,
    /** `IN` | `OUT`. */
    val direction: String = "IN",
    @Serializable(with = DecimalStringSerializer::class) val amount: String = "0",
    val occurredAt: Instant? = null,
    val date: String? = null,
    val dateOnly: Boolean? = null,
    val status: String? = null,
    val statusLabel: String? = null,
    val counted: Boolean? = null,
    val counterpartName: String? = null,
    val counterpartDoc: String? = null,
    val counterpartBank: String? = null,
    val description: String? = null,
    val txid: String? = null,
    val endToEndId: String? = null,
    val chargeId: String? = null,
)

@Serializable
data class FinEfiStatement(
    val from: String? = null,
    val to: String? = null,
    val items: List<FinEfiStatementLine> = emptyList(),
    val total: Int = 0,
    val page: Int = 1,
    val pageSize: Int = 50,
    val totals: Totals? = null,
    val syncedAt: Instant? = null,
) {
    @Serializable
    data class Totals(
        @Serializable(with = DecimalStringSerializer::class) val `in`: String = "0",
        @Serializable(with = DecimalStringSerializer::class) val out: String = "0",
        @Serializable(with = DecimalStringSerializer::class) val net: String = "0",
    )

    val hasMore: Boolean get() = page * pageSize < total
}
