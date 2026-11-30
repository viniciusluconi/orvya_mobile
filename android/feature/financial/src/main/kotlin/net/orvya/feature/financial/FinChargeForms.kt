package net.orvya.feature.financial

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import java.math.BigDecimal
import java.math.RoundingMode
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonElement
import net.orvya.core.nav.AppRoute
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.NavIcon
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.PreventSheetDismiss
import net.orvya.core.nav.OrvyaSearchBar
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.nav.RouteLink
import net.orvya.core.nav.ScreenSearch
import net.orvya.core.nav.TopBarTextButton
import net.orvya.core.nav.rememberDismiss
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.state.LoadState
import net.orvya.core.state.rememberActionRunner
import net.orvya.core.state.rememberLoader
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.ui.AddFieldButton
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.EmptyStateView
import net.orvya.core.ui.EntityPicker
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.FormButton
import net.orvya.core.ui.FormDateField
import net.orvya.core.ui.FormPicker
import net.orvya.core.ui.FormRow
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.FormToggle
import net.orvya.core.ui.InfoRow
import net.orvya.core.ui.LabeledContentRow
import net.orvya.core.ui.ListRow
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.ProgressSpinner
import net.orvya.core.ui.RowDivider
import net.orvya.core.ui.StatusBadge
import net.orvya.core.ui.sfIcon
import net.orvya.feature.financial.data.FinChargeAdjustInput
import net.orvya.feature.financial.data.FinChargeCapabilities
import net.orvya.feature.financial.data.FinChargeContactCandidates
import net.orvya.feature.financial.data.FinChargeContactLinked
import net.orvya.feature.financial.data.FinChargeInput
import net.orvya.feature.financial.data.FinChargeInvoiceInput
import net.orvya.feature.financial.data.FinChargeInvoiceIssued
import net.orvya.feature.financial.data.FinChargeInvoiceTaxes
import net.orvya.feature.financial.data.FinChargeInvoiceView
import net.orvya.feature.financial.data.FinChargeLabels
import net.orvya.feature.financial.data.FinChargeProvider
import net.orvya.feature.financial.data.FinChargeRow
import net.orvya.feature.financial.data.FinEntry
import net.orvya.feature.financial.data.FinEntryFilters
import net.orvya.feature.financial.data.FinMunicipalService
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.Endpoint
import net.orvya.kit.SuggestOption
import net.orvya.kit.SuggestType
import net.orvya.kit.get
import net.orvya.kit.iso
import net.orvya.kit.parseLocalDate
import net.orvya.kit.stringValue

/** Nova cobrança pré-preenchida (Replicar carnê da Efí). */
internal data class FinChargeTemplate(val billingType: String, val value: String, val installmentCount: Int, val description: String?)

/** Faixa da revisão em lote ("2 de 5 — Maria") com "Encerrar revisão". */
@Composable
private fun ReviewSection(reviewLabel: String?, onStopReview: (() -> Unit)?, dismiss: () -> Unit) {
    if (reviewLabel == null) return
    FormSection {
        FinNote(reviewLabel)
        if (onStopReview != null) {
            FormButton("Encerrar revisão", destructive = true) {
                onStopReview()
                dismiss()
            }
        }
    }
}

/**
 * Adicionar/editar cobrança no provedor da conta: dados, juros e multa, desconto, descrição e opções de envio. Os campos e
 * formas de pagamento seguem `capabilities` do provedor (Efí: carnê, sem desconto no carnê, multa só %, sem Correios).
 */
@Composable
internal fun FinChargeFormScreen(
    accountId: String,
    provider: FinChargeProvider?,
    editing: FinChargeRow? = null,
    template: FinChargeTemplate? = null,
    reviewLabel: String? = null,
    onStopReview: (() -> Unit)? = null,
    onSaved: (FinChargeRow, Boolean) -> Unit,
) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val access = rememberFinAccess()
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    val caps = provider?.capabilities ?: FinChargeCapabilities.full
    val providerName = FinChargeLabels.provider(provider?.provider)
    val isEditing = editing != null
    val locked = isEditing && !caps.editable.contains("value")
    val settings = provider?.settings

    var client by remember { mutableStateOf<SuggestOption?>(null) }
    var missingDocument by remember { mutableStateOf(false) }
    var billingType by remember {
        mutableStateOf(
            when {
                editing != null -> editing.billingType?.takeIf { it in FinChargeLabels.billingTypeOrder } ?: ""
                template != null -> template.billingType
                else -> ""
            },
        )
    }
    var value by remember { mutableStateOf(FinFormat.input(editing?.value ?: template?.value)) }
    var installments by remember { mutableIntStateOf(template?.installmentCount ?: 1) }
    var dueDate by remember { mutableStateOf(editing?.due ?: access.today) }
    // Nova cobrança: juros, multa e desconto partem das configurações de cobrança da conta.
    var interest by remember {
        mutableStateOf(FinFormat.numberInput(if (editing != null) editing.interestPct ?: 0.0 else settings?.interestPct?.double ?: 0.0))
    }
    var fineType by remember { mutableStateOf(editing?.fine?.type ?: "PERCENTAGE") }
    var fine by remember {
        mutableStateOf(
            if (editing != null) {
                if (fineType == "FIXED") FinFormat.input(editing.fine?.value?.raw) else FinFormat.numberInput(editing.fine?.value?.double ?: 0.0)
            } else {
                FinFormat.numberInput(settings?.finePct?.double ?: 0.0)
            },
        )
    }
    val discountSource = if (editing != null) editing.discount?.let { Triple(it.type, it.value, it.dueDateLimitDays) } else settings?.discount?.let { Triple(it.type, it.value, it.dueDateLimitDays) }
    var discountType by remember { mutableStateOf(discountSource?.first ?: "PERCENTAGE") }
    var discount by remember {
        mutableStateOf(
            discountSource?.let { if (discountType == "FIXED") FinFormat.input(it.second?.raw) else FinFormat.numberInput(it.second?.double ?: 0.0) } ?: "0",
        )
    }
    var discountDays by remember { mutableIntStateOf(discountSource?.third ?: 0) }
    var descriptionText by remember { mutableStateOf(editing?.description ?: template?.description ?: "") }
    var printAfter by remember { mutableStateOf(false) }
    var postal by remember { mutableStateOf(editing?.postalService ?: false) }

    val carnet = billingType == "CARNET"
    val parcelable = caps.parcelable(billingType)
    val printable = billingType in listOf("BOLETO", "UNDEFINED", "CARNET")
    val amount = FinFormat.amount(value)
    val discountDayOptions = listOf(0, 1, 2, 3, 5, 7, 10, 15, 20, 30)

    LaunchedEffect(billingType) { if (!isEditing && !caps.parcelable(billingType)) installments = 1 }

    // Avisa quando o contato escolhido não tem CPF/CNPJ (exigido pelo provedor).
    LaunchedEffect(client?.id) {
        val id = client?.id
        if (id == null) {
            missingDocument = false
            return@LaunchedEffect
        }
        val contact = try {
            session.client.send<JsonElement>(Endpoint.get("/contacts/$id"))
        } catch (e: CancellationException) {
            throw e
        } catch (_: Throwable) {
            null
        }
        val docs = contact["documents"]
        val cpf = docs["cpf"].stringValue ?: ""
        val cnpj = docs["cnpj"].stringValue ?: ""
        missingDocument = contact != null && cpf.isEmpty() && cnpj.isEmpty()
    }

    fun adjustValue(type: String, text: String): Double = if (type == "FIXED") FinFormat.amount(text).toDouble() else FinFormat.number(text)

    suspend fun save() {
        val input = FinChargeInput.of(
            accountId, if (isEditing) null else client?.id ?: "", billingType, FinFormat.api(value) ?: "", dueDate, FinFormat.number(interest),
            FinChargeAdjustInput(fineType, adjustValue(fineType, fine)),
            FinChargeAdjustInput(discountType, if (carnet) 0.0 else adjustValue(discountType, discount), if (carnet) 0 else discountDays),
            descriptionText.trim().ifEmpty { null }, postal, if (isEditing) null else installments,
        )
        var saved: FinChargeRow? = null
        val ok = runner.run { saved = if (editing != null) session.finCharges.update(editing.id, input) else session.finCharges.create(input) }
        val s = saved
        if (!ok || s == null) {
            if (runner.error?.code == "CONTACT_MISSING_DOCUMENT") missingDocument = true
            return
        }
        toasts.success(if (isEditing) "Cobrança atualizada." else if (installments > 1) "Parcelamento em ${installments}x criado." else "Cobrança criada.")
        onSaved(s, printAfter && printable)
        dismiss()
    }

    PreventSheetDismiss(rememberFinDirty(client?.id, billingType, value, installments, dueDate, interest, fineType, fine, discountType, discount, discountDays, descriptionText, printAfter, postal) || runner.isRunning)
    OrvyaScreen(
        title = if (isEditing) "Editar cobrança" else "Adicionar cobrança",
        // Na revisão em lote, "Pular cobrança" continua em texto; fora dela, o X das folhas.
        navigationIcon = if (reviewLabel != null) NavIcon.None else NavIcon.Close("Cancelar") { if (!runner.isRunning) dismiss() },
        leading = if (reviewLabel != null) ({ TopBarTextButton("Pular cobrança", enabled = !runner.isRunning) { dismiss() } }) else null,
        bottomBar = {
            BottomAction(if (isEditing) "Salvar" else "Adicionar cobrança", loading = runner.isRunning, testTag = "financial.salvar") { scope.launch { save() } }
        },
    ) {
        OrvyaForm {
            ReviewSection(reviewLabel, onStopReview, dismiss)
            FinFormError(runner)
            FormSection("Dados da cobrança") {
                if (editing != null) {
                    InfoRow("Cliente", editing.customerName + (editing.installmentNumber?.let { " · parcela ${it.raw}" } ?: ""))
                } else {
                    EntityPicker("Cliente", SuggestType.CONTACT, client, { client = it }, allowsClear = false, placeholder = "Selecione o cliente")
                    FinFieldError(runner.message("contactId"))
                    val c = client
                    if (c != null && missingDocument) {
                        FinNote("O CPF/CNPJ do cliente é obrigatório no $providerName. Complete o cadastro do contato.", Orvya.colors.statusWarning)
                        RouteLink(AppRoute.Contact(c.id)) {
                            Text(
                                "Abrir o contato", style = Orvya.type.body, color = Orvya.colors.brandPrimary,
                                modifier = Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 12.dp),
                            )
                        }
                        RowDivider()
                    }
                }
                if (locked) FinNote("Depois de emitida, só o vencimento pode ser alterado.")
                val types = listOf(ChoiceOption("", "Selecione")) +
                    FinChargeLabels.billingTypeOrder.filter { caps.types.contains(it) || it == billingType }.map { ChoiceOption(it, FinChargeLabels.billingTypes[it] ?: it) }
                FormPicker("Forma de pagamento", types, billingType, { billingType = it }, enabled = !locked)
                FinFieldError(runner.message("billingType"))
                FinMoneyField(if (installments > 1) "Valor total" else "Valor", value, { value = it }, runner.message("value"), enabled = !locked)
                if (!isEditing && parcelable) {
                    val options = (1..12).map { n ->
                        val each = amount.divide(BigDecimal(n), 2, RoundingMode.HALF_EVEN)
                        ChoiceOption(n, if (n == 1 && !carnet) "À vista (${BR.money(amount)})" else "${n}x de ${BR.money(each)}")
                    }
                    FormPicker("Parcelas", options, installments, { installments = it }, enabled = amount > BigDecimal.ZERO)
                    FinFieldError(runner.message("installmentCount"))
                }
                FormDateField(if (installments > 1) "Vencimento da 1ª parcela" else "Vencimento", dueDate, { d -> if (d != null) dueDate = d })
                FinFieldError(
                    runner.message("dueDate")
                        ?: if (dueDate < access.today && (!isEditing || dueDate != editing?.due)) "A data de vencimento deve ser hoje ou futura." else null,
                )
            }
            FormSection("Juros e multa") {
                FinPercentField("Juros ao mês", interest, { interest = it }, runner.message("interestPct"), enabled = !locked)
                val fineTypes = buildList {
                    add(ChoiceOption("PERCENTAGE", "Percentual"))
                    if (caps.allowsFixedFine) add(ChoiceOption("FIXED", "Valor fixo"))
                }
                FormPicker("Multa por atraso", fineTypes, fineType, { fineType = it }, enabled = !locked)
                if (fineType == "FIXED") {
                    FinMoneyField("Valor da multa", fine, { fine = it }, runner.message("fine.value"), enabled = !locked, testTag = "financial.multa")
                } else {
                    FinPercentField("Valor da multa", fine, { fine = it }, runner.message("fine.value"), enabled = !locked)
                }
            }
            FormSection("Desconto", footer = if (carnet) "O carnê não aceita desconto para pagamento antecipado." else null) {
                FormPicker(
                    "Desconto", listOf(ChoiceOption("PERCENTAGE", "Percentual"), ChoiceOption("FIXED", "Valor fixo")),
                    discountType, { discountType = it }, enabled = !locked && !carnet,
                )
                if (discountType == "FIXED") {
                    FinMoneyField("Valor do desconto", discount, { discount = it }, runner.message("discount.value"), enabled = !locked && !carnet, testTag = "financial.desconto")
                } else {
                    FinPercentField("Valor do desconto", discount, { discount = it }, runner.message("discount.value"), enabled = !locked && !carnet)
                }
                FormPicker(
                    "Prazo do desconto",
                    discountDayOptions.map { d -> ChoiceOption(d, if (d == 0) "Até o dia do vencimento" else "Até $d dia${if (d > 1) "s" else ""} antes do vencimento") },
                    discountDays, { discountDays = it }, enabled = !locked && !carnet && FinFormat.number(discount) != 0.0,
                )
            }
            val descFooter = if (caps.allowsPostalService) {
                "Descrição impressa no boleto (até 500 caracteres). Pelos Correios, o $providerName imprime e envia o boleto ao endereço do cliente, mediante tarifa."
            } else {
                "Descrição impressa no boleto (até 500 caracteres)."
            }
            FormSection(footer = descFooter) {
                FinTextField("Descrição", descriptionText, { descriptionText = it }, testTag = "financial.descricao", multiline = true, enabled = !locked, error = runner.message("description"), maxLength = 500)
                if (!isEditing) {
                    FormToggle(
                        if (printable || billingType.isEmpty()) "Imprimir depois de emitir" else "Imprimir depois de emitir (só boleto e carnê)",
                        printAfter, { printAfter = it }, enabled = printable,
                    )
                }
                if (caps.allowsPostalService) FormToggle("Enviar via Correios", postal, { postal = it })
            }
            if (isEditing) FormSection { FinNote("O cliente recebe a cobrança atualizada.") }
        }
    }
}

/** Nota fiscal (NFS-e, Asaas): mostra a nota emitida/agendada ou o formulário de emissão. */
@Composable
internal fun FinChargeInvoiceScreen(
    accountId: String,
    charge: FinChargeRow,
    reviewLabel: String? = null,
    onStopReview: (() -> Unit)? = null,
    onSaved: () -> Unit,
) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val access = rememberFinAccess()
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    val view = rememberLoader(charge.id, autoLoad = false) { session.finCharges.invoice(charge.id, accountId) }
    var service by remember { mutableStateOf<FinMunicipalService?>(null) }
    var pickingService by remember { mutableStateOf(false) }
    var serviceDescription by remember { mutableStateOf("") }
    var value by remember { mutableStateOf("") }
    var deductions by remember { mutableStateOf("") }
    var effectiveDate by remember { mutableStateOf(access.today) }
    var observations by remember { mutableStateOf("") }
    var retainIss by remember { mutableStateOf(false) }
    val taxes = remember { mutableStateMapOf<String, String>() }
    var hydrated by remember { mutableStateOf(false) }
    val taxKeys = listOf("iss", "pis", "cofins", "csll", "inss", "ir")
    val taxLabels = mapOf("iss" to "ISS", "pis" to "PIS", "cofins" to "COFINS", "csll" to "CSLL", "inss" to "INSS", "ir" to "IR")

    suspend fun load() {
        view.load()
        val v = view.value
        if (v != null && !hydrated) {
            hydrated = true
            serviceDescription = v.defaults.serviceDescription
            value = FinFormat.input(v.defaults.value)
            effectiveDate = parseLocalDate(v.defaults.effectiveDate) ?: access.today
        }
    }
    LaunchedEffect(Unit) { load() }

    suspend fun issue() {
        fun n(k: String) = FinFormat.number(taxes[k] ?: "0")
        val t = FinChargeInvoiceTaxes(retainIss, n("iss"), n("pis"), n("cofins"), n("csll"), n("inss"), n("ir"))
        val input = FinChargeInvoiceInput(
            accountId, serviceDescription, observations, FinFormat.api(value) ?: "", FinFormat.api(deductions) ?: "0.00", effectiveDate.iso,
            service?.id?.raw, service?.description ?: "", t,
        )
        var issued: FinChargeInvoiceIssued? = null
        val ok = runner.run { issued = session.finCharges.issueInvoice(charge.id, input) }
        if (!ok) return
        if (issued?.status == "AUTHORIZED") toasts.success("Nota fiscal emitida.") else toasts.info("Nota fiscal agendada no provedor.")
        onSaved()
        dismiss()
    }

    val canIssue = view.value?.canIssue == true
    PreventSheetDismiss(runner.isRunning || service != null || observations.isNotEmpty() || deductions.isNotEmpty() || retainIss || taxes.isNotEmpty())
    OrvyaScreen(
        title = if (canIssue) "Emitir nota fiscal" else "Nota fiscal",
        navigationIcon = if (reviewLabel != null) NavIcon.None else NavIcon.Close("Fechar") { if (!runner.isRunning) dismiss() },
        leading = if (reviewLabel != null) ({ TopBarTextButton("Pular cobrança", enabled = !runner.isRunning) { dismiss() } }) else null,
        // "Emitir nota fiscal" fixo embaixo só no formulário de emissão; a nota já emitida é só leitura.
        bottomBar = if (canIssue) {
            { BottomAction("Emitir nota fiscal", enabled = !runner.isRunning, loading = runner.isRunning, testTag = "financial.salvar") { scope.launch { issue() } } }
        } else {
            null
        },
    ) {
        OrvyaForm {
            ReviewSection(reviewLabel, onStopReview, dismiss)
            when (val s = view.state) {
                is LoadState.Loaded -> {
                    val v = s.value
                    if (v.canIssue) {
                        FinFormError(runner)
                        FormSection(footer = "Deduções alteram apenas a base de cálculo do ISS. Com data futura, a nota fica agendada.") {
                            FinNote("Cobrança de ${charge.customerName} — ${BR.money(charge.value)}")
                            FormRow(onClick = { pickingService = true }) {
                                Text("Serviço municipal", style = Orvya.type.body, color = Orvya.colors.ink)
                                Spacer(Modifier.width(12.dp))
                                Text(
                                    service?.description ?: "Busque pelo código ou nome", style = Orvya.type.body,
                                    color = if (service == null) Orvya.colors.graphite else Orvya.colors.ink, maxLines = 2, overflow = TextOverflow.Ellipsis,
                                    modifier = Modifier.weight(1f), textAlign = androidx.compose.ui.text.style.TextAlign.End,
                                )
                            }
                            FinFieldError(runner.message("municipalServiceName"))
                            FinTextField("Descrição dos serviços", serviceDescription, { serviceDescription = it }, multiline = true, error = runner.message("serviceDescription"))
                            FinMoneyField("Valor da nota", value, { value = it }, runner.message("value"))
                            FinMoneyField("Deduções", deductions, { deductions = it }, runner.message("deductions"), testTag = "financial.deducoes")
                            FormDateField("Data de emissão", effectiveDate, { d -> if (d != null) effectiveDate = d })
                            FinFieldError(runner.message("effectiveDate"))
                        }
                        FormSection("Impostos") {
                            FormToggle("Reter ISS (o tomador recolhe o imposto)", retainIss, { retainIss = it })
                            taxKeys.forEach { k ->
                                FinPercentField(taxLabels[k] ?: k, taxes[k] ?: "0", { taxes[k] = it }, runner.message("taxes.$k"))
                            }
                        }
                        FormSection {
                            FinTextField("Observações", observations, { observations = it }, multiline = true, maxLength = 1000)
                        }
                    } else {
                        InvoiceExisting(v, charge)
                    }
                }
                is LoadState.Failed -> Box(Modifier.fillMaxWidth().heightIn(min = 280.dp)) { ErrorStateView(s.error) { load() } }
                else -> FinLoadingRow()
            }
        }
    }
    OrvyaSheet(visible = pickingService, onDismiss = { pickingService = false }) {
        FinMunicipalServicePicker(accountId) { s ->
            service = s
            s.issTax?.let { taxes["iss"] = FinFormat.numberInput(it) }
        }
    }
}

@Composable
private fun InvoiceExisting(v: FinChargeInvoiceView, charge: FinChargeRow) {
    FormSection {
        InfoRow("Cliente", charge.customerName)
        val inv = v.invoice
        if (inv != null) {
            LabeledContentRow("Situação") {
                StatusBadge(
                    FinChargeLabels.invoiceStatuses[inv.status] ?: inv.status,
                    when (inv.status) {
                        "AUTHORIZED" -> StatusTone.SUCCESS
                        "ERROR" -> StatusTone.DANGER
                        else -> StatusTone.INFO
                    },
                )
            }
            InfoRow("Número", inv.number?.raw ?: "—")
            InfoRow("Data de emissão", parseLocalDate(inv.effectiveDate)?.let { BR.date(it) } ?: "—")
            InfoRow("Valor", inv.value?.let { BR.money(it) } ?: "—")
            InfoRow("Observação do provedor", inv.statusDescription)
            inv.pdfUrl?.let { FinLinkRow("Baixar PDF", "arrow.down.doc", it) }
            inv.xmlUrl?.let { FinLinkRow("Baixar XML", "chevron.left.forwardslash.chevron.right", it) }
            if (inv.status == "SCHEDULED") FinNote("Cancelamentos e alterações são feitos no painel do provedor.")
        } else {
            FinNote("Esta cobrança não possui nota fiscal e não está disponível para emissão.", Orvya.colors.ink)
        }
    }
}

/** Busca de serviço municipal (cadastro fiscal do provedor). */
@Composable
private fun FinMunicipalServicePicker(accountId: String, onSelect: (FinMunicipalService) -> Unit) {
    val session = LocalSession.current
    val dismiss = rememberDismiss()
    var q by remember { mutableStateOf("") }
    var results by remember { mutableStateOf(emptyList<FinMunicipalService>()) }
    var error by remember { mutableStateOf<Throwable?>(null) }
    var loading by remember { mutableStateOf(false) }
    var attempt by remember { mutableIntStateOf(0) }
    LaunchedEffect(q, attempt) {
        delay(300)
        loading = true
        try {
            results = session.finCharges.municipalServices(accountId, q)
            error = null
        } catch (e: ApiError.Cancelled) {
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            results = emptyList()
            error = e
        } finally {
            loading = false
        }
    }
    OrvyaScreen(title = "Serviço municipal") {
        Column(Modifier.fillMaxSize()) {
            OrvyaSearchBar(q, { q = it }, "Código ou nome do serviço", autoFocus = true, onClose = { q = "" })
            Box(Modifier.weight(1f).fillMaxWidth()) {
                val err = error
                when {
                    err != null -> ErrorStateView(err) { attempt++ }
                    results.isEmpty() && loading -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { ProgressSpinner() }
                    results.isEmpty() -> EmptyStateView(if (q.isEmpty()) "Digite para buscar" else "Nenhum serviço encontrado", icon = "magnifyingglass")
                    else -> LazyColumn(Modifier.fillMaxSize().background(Orvya.colors.canvas)) {
                        items(results, key = { it.id.raw + it.description }) { s ->
                            ListRow(onClick = {
                                onSelect(s)
                                dismiss()
                            }) {
                                Column(Modifier.weight(1f)) {
                                    Text(s.description, style = Orvya.type.body, color = Orvya.colors.ink)
                                    s.issTax?.let { Text("ISS ${FinFormat.numberInput(it)}%", style = Orvya.type.caption, color = Orvya.colors.graphite) }
                                }
                            }
                            RowDivider()
                        }
                    }
                }
            }
        }
    }
}

/** Vincular a um lançamento de entrada em aberto, da mesma conta e com o mesmo valor (cobrança emitida fora do Orvya). */
@Composable
internal fun FinLinkEntryScreen(
    accountId: String,
    charge: FinChargeRow,
    reviewLabel: String? = null,
    onStopReview: (() -> Unit)? = null,
    onSaved: () -> Unit,
) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    var q by remember { mutableStateOf("") }
    var entryId by remember { mutableStateOf<String?>(null) }
    val entries = rememberLoader(accountId, autoLoad = false) {
        session.finService.entries(FinEntryFilters(q = q, accountIds = listOf(accountId), direction = "IN"), limit = 200).items
    }
    LaunchedEffect(q) {
        if (q.isNotEmpty()) delay(300)
        entries.load()
    }

    fun compatible(e: FinEntry): Boolean {
        val inactive = listOf("CANCELED", "DELETED", "REFUNDED")
        return !e.settled && e.billId == null && (e.chargeExternalId == null || (e.chargeStatus ?: "") in inactive) &&
            BR.decimal(e.value).compareTo(BR.decimal(charge.value)) == 0
    }

    suspend fun link() {
        val id = entryId ?: return
        val ok = runner.run { session.finCharges.linkEntry(charge.id, accountId, id) }
        if (!ok) return
        toasts.success("Cobrança vinculada ao lançamento.")
        onSaved()
        dismiss()
    }

    PreventSheetDismiss(entryId != null || runner.isRunning)
    OrvyaScreen(
        title = "Vincular a lançamento",
        navigationIcon = if (reviewLabel != null) NavIcon.None else NavIcon.Close("Cancelar") { if (!runner.isRunning) dismiss() },
        leading = if (reviewLabel != null) ({ TopBarTextButton("Pular cobrança", enabled = !runner.isRunning) { dismiss() } }) else null,
        search = ScreenSearch(q, { q = it }, "Buscar lançamento"),
        bottomBar = {
            BottomAction("Vincular ao lançamento", enabled = entryId != null, loading = runner.isRunning, testTag = "financial.salvar") { scope.launch { link() } }
        },
    ) {
        OrvyaForm {
            ReviewSection(reviewLabel, onStopReview, dismiss)
            FormSection(footer = "O lançamento vinculado recebe a baixa quando o pagamento for confirmado.") {
                Column(Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 10.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(charge.customerName, style = Orvya.type.body, color = Orvya.colors.ink)
                    Text("${BR.money(charge.value)} · vencimento ${BR.date(charge.due)} · Nº ${charge.id}", style = Orvya.type.caption, color = Orvya.colors.graphite)
                }
                RowDivider()
            }
            runner.error?.let { FormSection { FinNote(it.userMessage, Orvya.colors.statusDanger) } }
            FormSection("Lançamentos em aberto") {
                when (val s = entries.state) {
                    is LoadState.Loaded -> {
                        val options = s.value.filter { compatible(it) }
                        if (options.isEmpty()) FinNote("Nenhum lançamento compatível. Crie uma entrada em aberto nesta conta, de ${BR.money(charge.value)}.")
                        options.forEach { e ->
                            FormRow(onClick = { entryId = e.id }) {
                                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                    Text(e.description, style = Orvya.type.body, color = Orvya.colors.ink)
                                    Text(
                                        "${e.counterpart?.name ?: "Sem cliente"} · vence ${BR.date(e.dueDate)} · ${BR.money(e.value)}",
                                        style = Orvya.type.caption, color = Orvya.colors.graphite,
                                    )
                                }
                                if (entryId == e.id) Icon(sfIcon("checkmark"), contentDescription = "Selecionado", tint = Orvya.colors.brandPrimary)
                            }
                        }
                    }
                    is LoadState.Failed -> Box(Modifier.fillMaxWidth().heightIn(min = 240.dp)) { ErrorStateView(s.error) { entries.load() } }
                    else -> FinLoadingRow()
                }
            }
        }
    }
}

/** Vincular ao cadastro de contatos: pagador × contatos com o mesmo CPF/CNPJ, duplicidade e cadastro do pagador. */
@Composable
internal fun FinLinkContactScreen(accountId: String, charge: FinChargeRow, onSaved: () -> Unit = {}) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    val otherTag = "__other"
    val state = rememberLoader(charge.id, autoLoad = false) { session.finCharges.contactCandidates(charge.id, accountId) }
    var choice by remember { mutableStateOf("") }
    var other by remember { mutableStateOf<SuggestOption?>(null) }

    suspend fun load() {
        state.load()
        state.value?.let { d ->
            val l = d.linked?.id
            choice = when {
                l != null && d.candidates.any { it.id == l } -> l
                d.candidates.size == 1 -> d.candidates[0].id
                d.candidates.isEmpty() -> otherTag
                else -> choice
            }
        }
    }
    LaunchedEffect(Unit) { load() }

    val contactId = if (choice == otherTag) other?.id ?: "" else choice

    fun done(r: FinChargeContactLinked) {
        toasts.success(
            if (r.created == true) {
                "${r.contact.name} cadastrado nos contatos e vinculado à cobrança."
            } else {
                "Cobrança vinculada a ${r.contact.name}." + if (r.linked > 1) " ${r.linked} cobranças do mesmo pagador ficaram com o contato." else ""
            },
        )
        onSaved()
        dismiss()
    }

    suspend fun link() {
        val id = contactId
        var result: FinChargeContactLinked? = null
        val ok = runner.run { result = session.finCharges.linkContact(charge.id, accountId, id) }
        val r = result
        if (ok && r != null) done(r)
    }

    suspend fun create() {
        var result: FinChargeContactLinked? = null
        val ok = runner.run { result = session.finCharges.createContactFromPayer(charge.id, accountId) }
        val r = result
        if (ok && r != null) done(r)
    }

    PreventSheetDismiss(other != null || runner.isRunning)
    OrvyaScreen(
        title = "Vincular contato",
        navigationIcon = NavIcon.Close("Cancelar") { if (!runner.isRunning) dismiss() },
        bottomBar = {
            BottomAction(
                "Vincular contato", enabled = contactId.isNotEmpty() && contactId != state.value?.linked?.id,
                loading = runner.isRunning, testTag = "financial.salvar",
            ) { scope.launch { link() } }
        },
    ) {
        OrvyaForm {
            FinFormError(runner)
            when (val s = state.state) {
                is LoadState.Loaded -> LinkContactContent(s.value, charge, choice, { choice = it }, other, { other = it }, otherTag, runner.isRunning) { scope.launch { create() } }
                is LoadState.Failed -> Box(Modifier.fillMaxWidth().heightIn(min = 280.dp)) { ErrorStateView(s.error) { load() } }
                else -> FinLoadingRow("Procurando contatos com o mesmo CPF/CNPJ…")
            }
        }
    }
}

@Composable
private fun LinkContactContent(
    d: FinChargeContactCandidates,
    charge: FinChargeRow,
    choice: String,
    onChoice: (String) -> Unit,
    other: SuggestOption?,
    onOther: (SuggestOption?) -> Unit,
    otherTag: String,
    running: Boolean,
    onCreate: () -> Unit,
) {
    val document = d.payer.document
    val docLabel = document?.let { if (it.length == 14) "CNPJ" else "CPF" } ?: "CPF/CNPJ"
    FormSection("Pagador na cobrança") {
        FinNote(
            listOfNotNull(d.payer.name ?: charge.customerName, document?.let { "$docLabel ${BR.document(it)}" }, d.payer.email).joinToString(" · "),
            Orvya.colors.ink,
        )
    }
    d.linked?.let { linked ->
        FormSection {
            FinRouteRow("Vinculada a", linked.name, AppRoute.Contact(linked.id))
            FinNote("Escolha outro contato para trocar o vínculo.")
        }
    }
    if (d.duplicate) {
        FormSection {
            FinBanner(
                "${d.candidates.size} contatos com este $docLabel. Com cadastros duplicados, as cobranças não são vinculadas sozinhas. Mescle os contatos " +
                    "na web ou escolha abaixo o desta cobrança: a escolha também vale para as próximas cobranças deste pagador.",
            )
        }
    }
    if (d.candidates.isEmpty()) {
        FormSection {
            FinNote(if (document != null) "Nenhum contato com o $docLabel ${BR.document(document)}" else "A cobrança não traz o CPF/CNPJ do pagador", Orvya.colors.ink)
            val name = d.payer.name
            if (document != null && name != null) {
                Box(Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 8.dp)) {
                    AddFieldButton("Cadastrar $name nos contatos", icon = "plus", enabled = !running, onClick = onCreate)
                }
            }
        }
    }
    FormSection("Contato") {
        val options = d.candidates.map { c -> ChoiceOption(c.id, c.name + (c.email?.let { " · $it" } ?: "")) } +
            ChoiceOption(otherTag, if (d.candidates.isEmpty()) "Procurar um contato" else "Outro contato")
        FinInlineChoice(options, choice, onChoice)
        if (choice == otherTag) {
            EntityPicker("Procurar contato", SuggestType.CONTACT, other, onOther, placeholder = "Nome, CPF ou CNPJ")
        }
    }
}

/** Ações simples de uma ou várias cobranças: novo vencimento, e-mail, anotação e baixa manual. */
internal enum class FinChargeBulkAction(val title: String) {
    DUE_DATE("Alterar vencimentos"),
    EMAIL("Enviar por e-mail"),
    NOTE("Adicionar anotação"),
    SETTLE("Marcar como pagas"),
}

@Composable
internal fun FinChargeActionScreen(
    accountId: String,
    rows: List<FinChargeRow>,
    action: FinChargeBulkAction,
    initialEmail: String? = null,
    onDone: (failedIds: List<String>) -> Unit,
) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val access = rememberFinAccess()
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    var dueDate by remember { mutableStateOf(access.today.plusDays(1)) }
    var email by remember { mutableStateOf(initialEmail ?: if (rows.size == 1) rows[0].customerEmail ?: "" else "") }
    var note by remember { mutableStateOf("") }
    var running by remember { mutableStateOf(false) }
    var progress by remember { mutableStateOf("") }
    val one = rows.size == 1

    val invalid = when (action) {
        FinChargeBulkAction.DUE_DATE -> dueDate <= access.today
        FinChargeBulkAction.NOTE -> note.trim().isEmpty()
        FinChargeBulkAction.EMAIL -> one && !email.contains("@")
        else -> false
    }
    // Texto do botão de baixo: o verbo e o objeto da ação, no singular com uma cobrança só.
    val confirmTitle = when (action) {
        FinChargeBulkAction.DUE_DATE -> if (one) "Alterar vencimento" else "Alterar vencimentos"
        FinChargeBulkAction.EMAIL -> "Enviar por e-mail"
        FinChargeBulkAction.NOTE -> "Adicionar anotação"
        FinChargeBulkAction.SETTLE -> if (one) "Marcar como paga" else "Marcar como pagas"
    }

    suspend fun run() {
        running = true
        val svc = session.finCharges
        var ok = 0
        val failed = mutableListOf<String>()
        var firstError: String? = null
        try {
            rows.forEachIndexed { i, r ->
                progress = "${i + 1} de ${rows.size}"
                val carnetId = if (r.isCarnet) r.carnet?.id?.raw else null
                try {
                    if (action != FinChargeBulkAction.NOTE && !r.isRemovable) {
                        throw ApiError.Server(409, "CHARGE_NOT_EDITABLE", "Somente cobranças em aberto aceitam esta ação.")
                    }
                    when (action) {
                        FinChargeBulkAction.DUE_DATE -> {
                            if (carnetId != null) throw ApiError.Server(422, "CARNET", "Selecione as parcelas para alterar o vencimento.")
                            svc.changeDueDate(r.id, accountId, dueDate)
                        }
                        FinChargeBulkAction.SETTLE -> {
                            if (carnetId != null) throw ApiError.Server(422, "CARNET", "Selecione as parcelas para registrar a baixa.")
                            svc.settle(r.id, accountId)
                        }
                        FinChargeBulkAction.NOTE -> if (carnetId != null) svc.addCarnetNote(carnetId, accountId, note) else svc.addNote(r.id, accountId, note)
                        FinChargeBulkAction.EMAIL -> {
                            val to = email.trim().ifEmpty { r.customerEmail ?: "" }
                            if (!to.contains("@")) throw ApiError.Server(422, "EMAIL", "${r.customerName}: informe um e-mail válido.")
                            if (carnetId != null) svc.resendCarnet(carnetId, accountId, to) else svc.resend(r.id, accountId, to)
                        }
                    }
                    ok += 1
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Throwable) {
                    failed += r.id
                    if (firstError == null) firstError = (e as? ApiError)?.userMessage ?: ApiError.GENERIC_MESSAGE
                }
            }
        } finally {
            running = false
        }
        when {
            failed.isEmpty() -> toasts.success(
                if (action == FinChargeBulkAction.EMAIL) (if (ok == 1) "E-mail enviado." else "$ok e-mails enviados.")
                else (if (ok == 1) "1 cobrança processada." else "$ok cobranças processadas."),
            )
            ok > 0 -> toasts.error("$ok de ${rows.size} cobranças processadas. ${firstError ?: ""}")
            else -> toasts.error(if (one) (firstError ?: ApiError.GENERIC_MESSAGE) else "Nenhuma das ${rows.size} cobranças pôde ser processada. ${firstError ?: ""}")
        }
        onDone(failed)
        dismiss()
    }

    PreventSheetDismiss(rememberFinDirty(dueDate, email, note) || running)
    OrvyaScreen(
        title = action.title,
        navigationIcon = NavIcon.Close("Cancelar") { if (!running) dismiss() },
        bottomBar = { BottomAction(confirmTitle, enabled = !invalid && !running, loading = running, testTag = "financial.salvar") { scope.launch { run() } } },
    ) {
        OrvyaForm {
            FormSection { FinNote(if (one) rows[0].customerName + " — " + BR.money(rows[0].value) else "${rows.size} cobrança(s) selecionada(s).", Orvya.colors.ink) }
            when (action) {
                FinChargeBulkAction.DUE_DATE -> FormSection(footer = "Posterior a hoje. Carnês são alterados por parcela.") {
                    FormDateField("Novo vencimento", dueDate, { d -> if (d != null) dueDate = d })
                    if (one) rows[0].due?.let { FinNote("Vencimento atual: ${BR.date(it)}.") }
                }
                FinChargeBulkAction.EMAIL -> FormSection(footer = if (rows.size > 1) "Em branco, usa o e-mail do cliente de cada cobrança." else null) {
                    FinTextField("E-mail de destino", email, { email = it }, keyboardType = KeyboardType.Email, autoCorrect = false)
                }
                FinChargeBulkAction.NOTE -> FormSection(footer = "Fica registrada no histórico da cobrança na Efí.") {
                    FinTextField("Anotação", note, { note = it }, multiline = true, maxLength = 255)
                }
                FinChargeBulkAction.SETTLE -> FormSection {
                    FinNote("A baixa manual fica registrada na Efí, sem movimentar valores na conta. Carnês recebem a baixa por parcela.", Orvya.colors.ink)
                }
            }
            if (running && progress.isNotEmpty()) FormSection { FinLoadingRow(progress) }
        }
    }
}
