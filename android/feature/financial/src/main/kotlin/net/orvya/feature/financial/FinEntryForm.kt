package net.orvya.feature.financial

import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.NavIcon
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.PreventSheetDismiss
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.nav.rememberDismiss
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.state.rememberActionRunner
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.EntityPicker
import net.orvya.core.ui.FieldErrorText
import net.orvya.core.ui.FormButton
import net.orvya.core.ui.FormDateField
import net.orvya.core.ui.FormPicker
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.FormToggle
import net.orvya.core.ui.OrvyaForm
import net.orvya.feature.financial.data.FinChargeResult
import net.orvya.feature.financial.data.FinEntry
import net.orvya.feature.financial.data.FinEntryInput
import net.orvya.feature.financial.data.FinTransferInput
import net.orvya.kit.ApiError
import net.orvya.kit.SuggestOption
import net.orvya.kit.SuggestType

/** Erro de campo do servidor logo abaixo da linha. */
@Composable
internal fun FinFieldError(message: String?) {
    if (message != null) FieldErrorText(message, Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 4.dp))
}

/** Adicionar/editar entrada ou saída (`EntryFormModal` do web), com "Salvar e emitir boleto". */
@Composable
internal fun FinEntryFormScreen(direction: String, editing: FinEntry?, lookups: FinLookups, onSaved: (FinEntry) -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val access = rememberFinAccess()
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    val today = access.today
    val isIn = direction == "IN"
    val kinds = if (isIn) FinEntry.inKinds else FinEntry.outKinds
    val fromBill = editing?.billId != null
    val defaultFor = mapOf("HONORARY" to "HONORARY", "ADVANCE" to "ADVANCE_EXPENSE", "CLIENT_EXPENSE" to "EXPENSE")

    var settled by remember { mutableStateOf(editing?.settled ?: false) }
    var dueDate by remember { mutableStateOf(editing?.dueDate ?: today) }
    var settledAt by remember { mutableStateOf(editing?.settledAt ?: today) }
    var kind by remember { mutableStateOf(editing?.kind ?: "STANDALONE") }
    var counterpart by remember { mutableStateOf(editing?.counterpart?.let { SuggestOption(it.id, it.name) }) }
    var descriptionText by remember { mutableStateOf(editing?.description ?: "") }
    var value by remember { mutableStateOf(FinFormat.input(editing?.value)) }
    var documentNumber by remember { mutableStateOf(editing?.documentNumber ?: "") }
    var categoryId by remember { mutableStateOf(editing?.categoryId ?: "") }
    var costCenterId by remember { mutableStateOf(editing?.costCenterId ?: "") }
    var accountId by remember { mutableStateOf(editing?.accountId ?: "") }
    var matter by remember { mutableStateOf(editing?.matter?.let { SuggestOption(it.id, it.title ?: "Processo") }) }
    var recurring by remember { mutableStateOf(false) }
    var scopeChoice by remember { mutableStateOf("this") }
    var saved by remember { mutableStateOf<FinEntry?>(null) }
    var chargeError by remember { mutableStateOf<ApiError?>(null) }
    var charge by remember { mutableStateOf<FinChargeResult?>(null) }
    var categoryTouched by remember { mutableStateOf(false) }

    fun applyDefaultCategory(k: String) {
        if (editing != null) return
        val df = defaultFor[k] ?: return
        lookups.categories?.flattened?.firstOrNull { it.defaultFor == df }?.let { categoryId = it.id }
    }

    // Nova: conta padrão e categoria padrão do tipo, assim que as listas chegam.
    LaunchedEffect(lookups.accounts, lookups.categories) {
        if (editing == null) {
            if (accountId.isEmpty()) accountId = lookups.defaultAccount?.id ?: ""
            if (!categoryTouched && categoryId.isEmpty()) applyDefaultCategory(kind)
        }
    }

    val account = lookups.account(accountId)
    val title = if (editing != null) (if (isIn) "Editar entrada" else "Editar saída") else (if (isIn) "Adicionar entrada" else "Adicionar saída")
    val saveTitle = if (editing != null) "Salvar" else (if (isIn) "Adicionar entrada" else "Adicionar saída")

    fun input() = FinEntryInput(
        direction = direction, kind = kind, settled = settled, dueDate = dueDate, settledAt = if (settled) settledAt else null,
        counterpartId = counterpart?.id ?: "", description = descriptionText, value = FinFormat.api(value) ?: "",
        documentNumber = documentNumber.trim().ifEmpty { null }, categoryId = categoryId, costCenterId = costCenterId.ifEmpty { null },
        accountId = accountId, matterId = matter?.id, recurringMonthly = if (editing == null) recurring else null,
        scope = if (editing?.recurrenceGroupId != null) scopeChoice else if (editing != null) "this" else null,
    )

    suspend fun emit() {
        val entry = saved ?: return
        var result: FinChargeResult? = null
        val ok = runner.run { result = session.finService.chargeEntry(entry.id, "UNDEFINED") }
        val r = result
        if (ok && r != null) {
            chargeError = null
            toasts.success("Lançamento salvo e cobrança emitida.")
            onSaved(entry)
            charge = r
        } else {
            chargeError = runner.error
            toasts.error("Lançamento salvo, mas o boleto não foi emitido.")
        }
    }

    suspend fun save(withCharge: Boolean) {
        val svc = session.finService
        var result: FinEntry? = null
        val ok = runner.run { result = if (editing != null) svc.updateEntry(editing.id, input()) else svc.createEntry(input()) }
        val entry = result
        if (!ok || entry == null) return
        onSaved(entry)
        lookups.reloadAccounts(session)
        if (!withCharge) {
            toasts.success(if (editing != null) "O lançamento foi alterado." else if (recurring) "Os lançamentos mensais foram criados." else "O lançamento foi salvo.")
            dismiss()
            return
        }
        saved = entry
        emit()
    }

    PreventSheetDismiss(rememberFinDirty(settled, dueDate, settledAt, kind, counterpart?.id, descriptionText, value, documentNumber, if (editing != null) categoryId else categoryTouched, costCenterId, if (editing != null) accountId else null, matter?.id, recurring, scopeChoice) || runner.isRunning || saved != null)
    OrvyaScreen(
        title = title,
        navigationIcon = NavIcon.Close(if (saved != null) "Fechar" else "Cancelar") { if (!runner.isRunning) dismiss() },
        bottomBar = {
            // Ação principal fixa embaixo: salvar o lançamento ou, salvo com a cobrança pendente, tentar emiti-la.
            BottomAction(
                if (saved != null) "Tentar emitir cobrança" else saveTitle,
                enabled = saved != null || editing?.transfer != true,
                loading = runner.isRunning,
                testTag = if (saved != null) "financial.emitir" else "financial.salvar",
            ) {
                scope.launch { if (saved != null) emit() else save(false) }
            }
        },
    ) {
        OrvyaForm {
            val s = saved
            val ce = chargeError
            if (s != null && ce != null) {
                FormSection("Lançamento salvo; cobrança pendente") {
                    FinNote("O lançamento ${s.description} foi salvo. Tentar de novo emite só a cobrança, sem duplicar o lançamento.", Orvya.colors.ink)
                    FinNote(ce.userMessage, Orvya.colors.statusDanger)
                }
            } else {
                if (editing?.transfer == true) {
                    FormSection { FinBanner("Lançamentos de transferência não podem ser editados. Exclua a transferência e crie outra.") }
                }
                if (fromBill) {
                    editing?.bill?.number?.let { n ->
                        FormSection { FinBanner("Lançamento gerado pela fatura nº $n. Valor e contato seguem a fatura.", StatusTone.NEUTRAL, "info") }
                    }
                }
                FinFormError(runner)
                FormSection {
                    FinSegmented(
                        listOf(ChoiceOption("pending", if (isIn) "A receber" else "A pagar"), ChoiceOption("settled", if (isIn) "Recebida" else "Paga")),
                        if (settled) "settled" else "pending",
                    ) { settled = it == "settled" }
                    FormDateField(if (isIn) "A receber em" else "Vencimento", dueDate, { d -> if (d != null) dueDate = d })
                    FinFieldError(runner.message("dueDate"))
                    if (settled) FormDateField(if (isIn) "Recebida em" else "Paga em", settledAt, { d -> if (d != null) settledAt = d })
                    FormPicker("Tipo", kinds.map { ChoiceOption(it.value, it.label) }, kind, {
                        kind = it
                        applyDefaultCategory(it)
                    }, enabled = !fromBill)
                }
                FormSection {
                    EntityPicker(if (isIn) "Recebida de" else "Paga para", SuggestType.CONTACT, counterpart, { counterpart = it }, allowsClear = false, enabled = !fromBill)
                    FinFieldError(runner.message("counterpartId"))
                    FinTextField(
                        if (isIn) "Ex.: Honorários de outubro" else "Ex.: Aluguel do escritório", descriptionText, { descriptionText = it },
                        testTag = "financial.descricao", error = runner.message("description"),
                    )
                    FinMoneyField("Valor", value, { value = it }, runner.message("value"), enabled = !fromBill)
                    FinTextField("Número do documento (NF, recibo ou comprovante)", documentNumber, { documentNumber = it })
                }
                FormSection {
                    val catOptions = listOf(ChoiceOption("", "Selecione")) +
                        (lookups.categories?.entryOptions(categoryId) ?: emptyList()).map { ChoiceOption(it.category.id, if (it.isChild) "   ${it.category.name}" else it.category.name) }
                    FormPicker("Categoria", catOptions, categoryId, {
                        categoryId = it
                        categoryTouched = true
                    })
                    FinFieldError(runner.message("categoryId"))
                    FormPicker(
                        "Centro de custo",
                        listOf(ChoiceOption("", "Nenhum")) + lookups.costCenters.filter { it.isActive || it.id == costCenterId }.map { ChoiceOption(it.id, it.name) },
                        costCenterId, { costCenterId = it },
                    )
                    FormPicker(
                        "Conta",
                        listOf(ChoiceOption("", "Selecione")) + lookups.accounts.filter { it.isActive || it.id == accountId }.map { ChoiceOption(it.id, it.name) },
                        accountId, { accountId = it },
                    )
                    FinFieldError(runner.message("accountId"))
                    EntityPicker("Processo", SuggestType.MATTER, matter, { matter = it }, placeholder = "Opcional")
                }
                if (editing == null) {
                    FormSection(footer = if (recurring) "Serão criadas 12 ocorrências mensais; as próximas são geradas automaticamente." else null) {
                        FormToggle("Repetir lançamento mensalmente", recurring, { recurring = it })
                    }
                } else if (editing.recurrenceGroupId != null) {
                    FormSection("Aplicar alteração a") {
                        FinInlineChoice(
                            listOf(ChoiceOption("this", "Somente este lançamento"), ChoiceOption("following", "Este e os próximos em aberto")),
                            scopeChoice,
                        ) { scopeChoice = it }
                    }
                }
                if (isIn && !settled && editing == null) {
                    FormSection(footer = if (account?.isChargeEnabled != true) "Credencie esta conta para emitir boletos." else null) {
                        FormButton(
                            "Salvar e emitir boleto", Modifier.testTag("financial.salvarBoleto"), icon = "qrcode",
                            enabled = !runner.isRunning && account?.isChargeEnabled == true,
                        ) { scope.launch { save(true) } }
                    }
                }
            }
        }
    }
    OrvyaSheet(item = charge, onDismiss = {
        charge = null
        dismiss()
    }) { FinChargeResultScreen(it) }
}

/** Transferência entre contas (`TransferForm` do web). */
@Composable
internal fun FinTransferFormScreen(lookups: FinLookups, onSaved: () -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val access = rememberFinAccess()
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    var fromAccountId by remember { mutableStateOf("") }
    var toAccountId by remember { mutableStateOf("") }
    var date by remember { mutableStateOf(access.today) }
    var value by remember { mutableStateOf("") }
    var descriptionText by remember { mutableStateOf("") }
    var documentNumber by remember { mutableStateOf("") }
    var responsibleId by remember { mutableStateOf(access.userId) }

    suspend fun save(another: Boolean) {
        val input = FinTransferInput(
            fromAccountId, toAccountId, date, FinFormat.api(value) ?: "", documentNumber.trim().ifEmpty { null }, descriptionText, responsibleId,
        )
        val ok = runner.run { session.finService.createTransfer(input) }
        if (!ok) return
        toasts.success("A transferência foi registrada.")
        onSaved()
        lookups.reloadAccounts(session)
        if (another) {
            value = ""
            descriptionText = ""
            documentNumber = ""
            date = access.today
        } else {
            dismiss()
        }
    }

    PreventSheetDismiss(rememberFinDirty(fromAccountId, toAccountId, date, value, descriptionText, documentNumber, responsibleId) || runner.isRunning)
    OrvyaScreen(
        title = "Adicionar transferência",
        navigationIcon = NavIcon.Close("Cancelar") { if (!runner.isRunning) dismiss() },
        bottomBar = {
            BottomAction("Adicionar transferência", loading = runner.isRunning, testTag = "financial.salvar") { scope.launch { save(false) } }
        },
    ) {
        OrvyaForm {
            FinFormError(runner)
            val accounts = listOf(ChoiceOption("", "Selecione")) + lookups.activeAccounts.map { ChoiceOption(it.id, it.name) }
            FormSection {
                FormPicker("Conta de origem", accounts, fromAccountId, { fromAccountId = it })
                FinFieldError(runner.message("fromAccountId"))
                FormPicker("Conta de destino", accounts, toAccountId, { toAccountId = it })
                FinFieldError(runner.message("toAccountId"))
            }
            FormSection {
                FormDateField("Data", date, { d -> if (d != null) date = d })
                FinMoneyField("Valor", value, { value = it }, runner.message("value"))
                FinTextField("Ex.: Reforço de caixa", descriptionText, { descriptionText = it }, testTag = "financial.descricao", error = runner.message("description"))
                FinTextField("Número do documento", documentNumber, { documentNumber = it })
                FinMemberPicker("Responsável", lookups.members, responsibleId, access.userName) { responsibleId = it }
                FinFieldError(runner.message("responsibleId"))
            }
            FormSection {
                FormButton("Salvar e adicionar outra", enabled = !runner.isRunning) { scope.launch { save(true) } }
            }
        }
    }
}
