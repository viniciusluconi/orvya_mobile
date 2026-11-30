package net.orvya.feature.calculations.ui

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonElement
import net.orvya.core.files.FilePreviewOverlay
import net.orvya.core.files.rememberFilePreviewer
import net.orvya.core.nav.AppRoute
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.HideTabBar
import net.orvya.core.nav.LocalNavigator
import net.orvya.core.nav.NavIcon
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.nav.PreventSheetDismiss
import net.orvya.core.nav.TopBarMenuButton
import net.orvya.core.nav.rememberDismiss
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.state.LoadState
import net.orvya.core.state.rememberActionRunner
import net.orvya.core.state.rememberLoader
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.theme.monospacedDigits
import net.orvya.core.theme.w
import net.orvya.core.ui.BannerView
import net.orvya.core.ui.ConfirmDeleteDialog
import net.orvya.core.ui.DialogButton
import net.orvya.core.ui.DialogRole
import net.orvya.core.ui.EntityPicker
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.FormButton
import net.orvya.core.ui.FormMultilineField
import net.orvya.core.ui.FormRow
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.FormStepper
import net.orvya.core.ui.FormTextField
import net.orvya.core.ui.FormToggle
import net.orvya.core.ui.LabeledRow
import net.orvya.core.ui.ListRow
import net.orvya.core.ui.LoadingStateView
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.OrvyaDialog
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.PillButton
import net.orvya.core.ui.PillKind
import net.orvya.core.ui.RefreshBox
import net.orvya.core.ui.RowDivider
import net.orvya.core.ui.StateMessageView
import net.orvya.core.ui.sfIcon
import net.orvya.feature.calculations.data.CalcCatalog
import net.orvya.feature.calculations.data.CalcDates
import net.orvya.feature.calculations.data.CalcDecimal
import net.orvya.feature.calculations.data.CalcDetail
import net.orvya.feature.calculations.data.CalcEnvelope
import net.orvya.feature.calculations.data.CalcFreeField
import net.orvya.feature.calculations.data.CalcIndexInfo
import net.orvya.feature.calculations.data.CalcInput
import net.orvya.feature.calculations.data.CalcInterestRule
import net.orvya.feature.calculations.data.CalcItemInput
import net.orvya.feature.calculations.data.CalcSheetBuilder
import net.orvya.feature.calculations.data.CalculationsService
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.Endpoint
import net.orvya.kit.SuggestOption
import net.orvya.kit.SuggestType
import net.orvya.kit.get
import net.orvya.kit.stringValue
import java.util.UUID

/** Estado salvo do editor, para saber se há alterações pendentes. */
private data class CalcEditorSnapshot(val input: CalcInput, val matterId: String?, val contactId: String?)

private enum class CalcSaving { DRAFT, RUN }

/** Cálculo de débitos: dados, juros, multas e honorários, e as parcelas; salva como rascunho ou calcula. */
@Composable
internal fun DebtCalculationEditorView(id: String?, prefillMatterId: String? = null, prefillContactId: String? = null) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val navigator = LocalNavigator.current
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val service = remember(session.client) { CalculationsService(session.client) }
    val runner = rememberActionRunner()
    val readOnly = session.me?.isReadOnly == true

    var currentId by remember { mutableStateOf(id) }
    var detail by remember { mutableStateOf<CalcDetail?>(null) }
    var loadError by remember { mutableStateOf<Throwable?>(null) }
    var loading by remember { mutableStateOf(false) }
    var input by remember { mutableStateOf(CalcInput.defaults(CalcDates.todaySP())) }
    var matter by remember { mutableStateOf<SuggestOption?>(null) }
    var contact by remember { mutableStateOf<SuggestOption?>(null) }
    var indices by remember { mutableStateOf<List<CalcIndexInfo>>(emptyList()) }
    var baseline by remember { mutableStateOf<CalcEditorSnapshot?>(null) }
    var remoteChanged by remember { mutableStateOf(false) }
    var confirmDelete by remember { mutableStateOf(false) }
    var editingItem by remember { mutableStateOf<CalcItemInput?>(null) }
    // Parcela criada por "Adicionar parcela" e ainda não confirmada na folha: sai da lista se a folha for cancelada.
    var addedItemId by remember { mutableStateOf<String?>(null) }
    var generateCount by remember { mutableStateOf(12) }
    var confirmLeave by remember { mutableStateOf(false) }
    var saving by remember { mutableStateOf<CalcSaving?>(null) }

    val editable = !readOnly && (currentId == null || detail?.canManage == true)
    fun snapshot() = CalcEditorSnapshot(input, matter?.id, contact?.id)
    val dirty = baseline?.let { it != snapshot() } ?: false

    fun hydrate(d: CalcDetail) {
        detail = d
        input = if (d.input.items.isEmpty()) d.input.copy(items = listOf(CalcItemInput())) else d.input
        matter = d.matter?.let { SuggestOption(it.id, it.title) }
        contact = d.contact?.let { SuggestOption(it.id, it.name) }
        baseline = snapshot()
        remoteChanged = false
    }

    suspend fun load(force: Boolean = false) {
        val cid = currentId ?: return
        if (loading) return
        if (dirty && !force) return
        loading = true
        try {
            hydrate(service.get(cid))
            loadError = null
        } catch (e: ApiError.Cancelled) {
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            if (detail == null) loadError = e else toasts.error(e)
        } finally {
            loading = false
        }
    }

    /** "Novo cálculo" a partir do processo ou da pessoa. */
    suspend fun prefill() {
        if (prefillMatterId != null && matter == null) {
            runCatching { session.client.send<JsonElement>(Endpoint.get("/matters/$prefillMatterId")) }.getOrNull()?.let {
                matter = SuggestOption(prefillMatterId, it["title"].stringValue ?: "Processo")
            }
        }
        if (prefillContactId != null && contact == null) {
            runCatching { session.client.send<JsonElement>(Endpoint.get("/contacts/$prefillContactId")) }.getOrNull()?.let {
                contact = SuggestOption(prefillContactId, it["name"].stringValue ?: "Pessoa")
            }
        }
        baseline = snapshot()
    }

    LaunchedEffect(Unit) {
        if (indices.isEmpty()) indices = runCatching { service.indices() }.getOrDefault(emptyList())
        if (currentId != null && detail == null) load() else if (currentId == null && baseline == null) prefill()
    }

    fun envelope() = CalcEnvelope(input, matter?.id, contact?.id, if (currentId == null) null else detail?.updatedAt)

    suspend fun save(): String {
        val cur = currentId
        return if (cur != null) service.update(cur, envelope()) else service.create(envelope())
    }

    fun handle(error: ApiError?) {
        if (error == null) return
        if (error.isCalcChanged) remoteChanged = true
        toasts.error(error)
    }

    fun openMemory() {
        val cid = currentId ?: return
        navigator.push { CalculationMemoryView(cid) }
    }

    fun saveDraft() {
        saving = CalcSaving.DRAFT
        scope.launch {
            var savedId: String? = null
            val ok = runner.run { savedId = save() }
            val sid = savedId
            if (!ok || sid == null) {
                handle(runner.error)
            } else {
                currentId = sid
                baseline = snapshot()
                load(force = true)
                toasts.success("Cálculo salvo.")
            }
            saving = null
        }
    }

    fun saveAndRun() {
        saving = CalcSaving.RUN
        scope.launch {
            var savedId: String? = null
            val ok = runner.run {
                val newId = save()
                savedId = newId
                service.run(newId)
            }
            savedId?.let { currentId = it }
            if (!ok) {
                if (savedId != null) {
                    baseline = snapshot()
                    load(force = true)
                }
                handle(runner.error)
            } else {
                baseline = snapshot()
                load(force = true)
                toasts.success("Cálculo salvo e calculado.")
                openMemory()
            }
            saving = null
        }
    }

    fun duplicate() {
        val cid = currentId ?: return
        scope.launch {
            var newId: String? = null
            val ok = runner.run { newId = service.duplicate(cid) }
            val created = newId
            if (!ok || created == null) return@launch handle(runner.error)
            toasts.success("Cálculo duplicado.")
            navigator.push { DebtCalculationEditorView(created) }
        }
    }

    fun remove() {
        val cid = currentId ?: return
        scope.launch {
            val ok = runner.run { service.delete(cid) }
            if (!ok) return@launch handle(runner.error)
            toasts.success("Cálculo excluído.")
            baseline = snapshot()
            dismiss()
        }
    }

    /** "Adicionar parcela" seguido de "Cancelar": a parcela em branco não fica na lista. */
    fun discardCancelledNewItem() {
        val added = addedItemId ?: return
        addedItemId = null
        if (input.items.size > 1) input = input.copy(items = input.items.filter { it.localId != added })
    }

    HideTabBar(true)
    // Com alterações pendentes (ou salvando), a folha não fecha arrastando para baixo nem tocando fora.
    PreventSheetDismiss(locked = (dirty && editable) || runner.isRunning)
    BackHandler(enabled = dirty && editable) { confirmLeave = true }
    OrvyaScreen(
        title = if (currentId == null) "Novo cálculo" else "Cálculo de débitos",
        navigationIcon = if (dirty && editable) NavIcon.Close("Cancelar") { confirmLeave = true } else NavIcon.Auto,
        actions = {
            if (currentId != null) {
                val items = buildList {
                    if (detail?.lastResult != null) add(MenuItem("Ver memória de cálculo", icon = "doc.text.magnifyingglass") { openMemory() })
                    if (!readOnly) add(MenuItem("Duplicar", icon = "plus.square.on.square") { duplicate() })
                    if (editable) add(MenuItem("Excluir", icon = "trash", destructive = true) { confirmDelete = true })
                }
                TopBarMenuButton("ellipsis", "Mais ações", items, Modifier.testTag("calculations.mais"))
            }
        },
        // "Salvar rascunho" e "Salvar e calcular" fixos embaixo, como no rodapé do web; sem permissão, a barra não aparece.
        bottomBar = if (editable && session.me?.feature("calculations") != false && !(currentId != null && detail == null)) {
            {
                PillButton(
                    "Salvar rascunho", Modifier.weight(1f).testTag("calculations.salvar"), kind = PillKind.SECONDARY,
                    enabled = editable && !runner.isRunning, loading = saving == CalcSaving.DRAFT,
                ) { saveDraft() }
                PillButton(
                    "Salvar e calcular", Modifier.weight(1f).testTag("calculations.calcular"),
                    enabled = editable && !runner.isRunning, loading = saving == CalcSaving.RUN,
                ) { saveAndRun() }
            }
        } else null,
    ) {
        when {
            session.me?.feature("calculations") == false -> CalcPlanUnavailable("Seu plano não inclui Cálculos.")
            currentId != null && detail == null -> {
                val err = loadError
                if (err != null) ErrorStateView(err) { load() } else LoadingStateView()
            }
            else -> RefreshBox(onRefresh = { if (currentId != null) load() }) {
                OrvyaForm(Modifier.testTag("calculations.editor").calcDisabled(runner.isRunning)) {
                    if (remoteChanged) EditorBanner("O cálculo mudou em outra sessão. Reabra antes de salvar.", StatusTone.WARNING)
                    if (runner.error != null) CalcErrorsBanner(runner.error)
                    if (detail?.status == "STALE") EditorBanner("Os índices foram revisados. Recalcule para usar as séries atuais.", StatusTone.WARNING)
                    if (detail != null && detail?.canManage == false) EditorBanner("Só quem criou o cálculo ou um coordenador pode alterá-lo.", StatusTone.INFO, "lock")

                    // Dados do cálculo
                    FormSection("Dados do cálculo", modifier = Modifier.calcDisabled(!editable)) {
                        FormMultilineField(
                            "Descrição", input.description, { input = input.copy(description = it.take(400)) },
                            Modifier.testTag("calculations.descricao"), minLines = 1,
                        )
                        EntityPicker("Processo", SuggestType.MATTER, matter, { matter = it }, placeholder = "Vincular processo")
                        EntityPicker("Pessoa", SuggestType.CONTACT, contact, { contact = it }, placeholder = "Vincular pessoa")
                        CalcRequiredDateField("Atualizar até", input.updateDate, { input = input.copy(updateDate = it) }, "calculations.atualizarAte")
                        CalcItemsPicker(
                            "Índice de correção",
                            CalcCatalog.indexCodes.map { code ->
                                val unavailable = indices.firstOrNull { it.code == code }?.available == false
                                CalcPickerItem(code, if (unavailable) "${CalcCatalog.indexLabel(code)} — indisponível" else CalcCatalog.indexLabel(code), !unavailable || code == input.index)
                            },
                            input.index, { input = input.copy(index = it) }, Modifier.testTag("calculations.indice"),
                        )
                        coverageHint(input, indices)?.let {
                            Text(it, style = Orvya.type.footnote, color = Orvya.colors.graphite, modifier = Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 6.dp))
                        }
                        FormToggle("Aplicar deflação", input.deflate, { input = input.copy(deflate = it) })
                    }

                    // Juros
                    FormSection("Juros", modifier = Modifier.calcDisabled(!editable)) {
                        CalcPairPicker(
                            "Modalidade", CalcCatalog.interestKinds, input.interest.kind,
                            { input = input.copy(interest = CalcInterestRule.switching(it)) }, Modifier.testTag("calculations.juros"),
                        )
                        if (input.interest.kind == "COUNTING") {
                            CalcDecimalField("Taxa (%)", input.interest.ratePct, { input = input.copy(interest = input.interest.copy(ratePct = it)) }, money = false, prompt = "1")
                            CalcPairPicker("Período", CalcCatalog.periods, input.interest.period ?: "MONTH", { input = input.copy(interest = input.interest.copy(period = it)) })
                            FormToggle("Juros compostos", input.interest.compound == true, { input = input.copy(interest = input.interest.copy(compound = it)) })
                            FormToggle("Proporcional aos dias", input.interest.proRata == true, { input = input.copy(interest = input.interest.copy(proRata = it)) })
                        }
                        if (input.interest.kind == "LEGAL_RATE_12_6") {
                            CalcRequiredDateField(
                                "Início dos juros de 12%", input.interest.cutover12Date ?: CalcCatalog.defaultCutover12,
                                { input = input.copy(interest = input.interest.copy(cutover12Date = it)) },
                            )
                            CalcRequiredDateField(
                                "Início da Taxa Legal", input.interest.legalRateStartDate ?: CalcCatalog.defaultLegalRateStart,
                                { input = input.copy(interest = input.interest.copy(legalRateStartDate = it)) },
                            )
                        }
                    }

                    // Multas, honorários e ajustes
                    FormSection("Multas, honorários e ajustes", modifier = Modifier.calcDisabled(!editable)) {
                        CalcDecimalField("Multa (%)", input.penalty.percent, { input = input.copy(penalty = input.penalty.copy(percent = it ?: "0")) }, money = false, prompt = "0")
                        FormToggle("Multa sobre juros", input.penalty.onInterest, { input = input.copy(penalty = input.penalty.copy(onInterest = it)) })
                        FormToggle("Multa nas parcelas futuras", input.penalty.onFutureInstallments, { input = input.copy(penalty = input.penalty.copy(onFutureInstallments = it)) })
                        CalcPairPicker("Art. 523", CalcCatalog.article523, input.article523, { input = input.copy(article523 = it) })
                        CalcPairPicker("Honorários", CalcCatalog.feeTypes, input.attorneyFee.type, { input = input.copy(attorneyFee = input.attorneyFee.copy(type = it)) })
                        CalcDecimalField(
                            if (input.attorneyFee.type == "PERCENT") "Honorários (%)" else "Honorários (R$)",
                            input.attorneyFee.value, { input = input.copy(attorneyFee = input.attorneyFee.copy(value = it ?: "0")) },
                            money = input.attorneyFee.type == "FIXED", prompt = "0",
                        )
                        FormToggle("Honorários sobre multa", input.attorneyFee.onPenalty, { input = input.copy(attorneyFee = input.attorneyFee.copy(onPenalty = it)) })
                        FormTextField(
                            "Descrição do ajuste livre", input.freeField?.description ?: "",
                            { input = input.copy(freeField = CalcFreeField(it.take(100), input.freeField?.value ?: "0")) },
                        )
                        CalcDecimalField(
                            "Valor do ajuste livre", input.freeField?.value,
                            { v -> input = input.copy(freeField = v?.let { CalcFreeField(input.freeField?.description ?: "", it) }) },
                            allowNegative = true,
                        )
                    }

                    // Parcelas, pagamentos e custas
                    FormSection(
                        "Parcelas, pagamentos e custas",
                        footer = "${input.items.size} de ${CalcCatalog.maxItems} parcelas. Pagamentos e abatimentos em valor negativo. Custas só têm correção monetária.",
                    ) {
                        input.items.forEachIndexed { index, item ->
                            val actions = buildList {
                                if (editable && index > 0) add(MenuItem("Mover para cima", icon = "arrow.up") { input = input.copy(items = input.items.move(index, index - 1)) })
                                if (editable && index < input.items.size - 1) add(MenuItem("Mover para baixo", icon = "arrow.down") { input = input.copy(items = input.items.move(index, index + 1)) })
                                if (editable && input.items.size < CalcCatalog.maxItems) add(MenuItem("Duplicar", icon = "plus.square.on.square") {
                                    val list = input.items.toMutableList()
                                    list.add(index + 1, item.copy(localId = UUID.randomUUID().toString()))
                                    input = input.copy(items = list)
                                })
                                if (editable && input.items.size > 1) add(MenuItem("Remover", icon = "trash", destructive = true) {
                                    input = input.copy(items = input.items.filter { it.localId != item.localId })
                                })
                            }
                            ListRow(Modifier.testTag("calculations.parcela"), onClick = { editingItem = item }, actions = actions) {
                                CalcItemRow(index + 1, item)
                            }
                            RowDivider()
                        }
                        if (editable) {
                            FormButton(
                                "Adicionar parcela", Modifier.testTag("calculations.parcela.adicionar"), icon = "plus",
                                enabled = input.items.size < CalcCatalog.maxItems,
                            ) {
                                val item = CalcItemInput(seq = input.items.size + 1)
                                input = input.copy(items = input.items + item)
                                addedItemId = item.localId
                                editingItem = item
                            }
                            FormStepper("Quantidade de parcelas: $generateCount", generateCount, { generateCount = it }, 1..CalcCatalog.maxItems)
                            FormButton("Gerar parcelas mensais", enabled = input.items.firstOrNull()?.date != null) {
                                input = input.generatingMonthlyItems(generateCount)
                            }
                        }
                    }

                    if (currentId != null && detail?.lastResult != null) {
                        FormSection {
                            FormButton("Ver memória de cálculo", Modifier.testTag("calculations.memoria"), icon = "doc.text.magnifyingglass") { openMemory() }
                        }
                    }
                }
            }
        }
    }

    ConfirmDeleteDialog(confirmDelete, { confirmDelete = false }, "Excluir cálculo?", "As parcelas e os resultados salvos serão excluídos.") {
        confirmDelete = false
        remove()
    }
    OrvyaDialog(
        confirmLeave, { confirmLeave = false }, "Sair sem salvar?", "As alterações feitas nesta tela não foram salvas.",
        listOf(
            DialogButton("Sair sem salvar", DialogRole.DESTRUCTIVE) {
                confirmLeave = false
                baseline = snapshot()
                dismiss()
            },
            DialogButton("Continuar editando", DialogRole.CANCEL) { confirmLeave = false },
        ),
    )
    OrvyaSheet(item = editingItem, onDismiss = {
        discardCancelledNewItem()
        editingItem = null
    }) { item ->
        CalcItemEditorSheet(item, editable, isNew = item.localId == addedItemId) { updated ->
            if (updated.localId == addedItemId) addedItemId = null
            input = input.copy(items = input.items.map { if (it.localId == updated.localId) updated else it })
            editingItem = null
        }
    }
}

private fun <T> List<T>.move(from: Int, to: Int): List<T> {
    val list = toMutableList()
    val item = list.removeAt(from)
    list.add(to, item)
    return list
}

private fun coverageHint(input: CalcInput, indices: List<CalcIndexInfo>): String? {
    if (input.index == "NONE") return null
    val info = indices.firstOrNull { it.code == input.index } ?: return null
    if (info.available == false) return info.unavailableReason
    info.coveredThrough?.let { return "Série disponível até ${BR.date(it)}" }
    return "Série ainda sem cobertura."
}

@Composable
internal fun EditorBanner(text: String, tone: StatusTone, icon: String = "exclamationmark") {
    BannerView(text, tone, icon, Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 8.dp))
}

@Composable
private fun androidx.compose.foundation.layout.RowScope.CalcItemRow(n: Int, item: CalcItemInput) {
    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
        val name = item.description.ifEmpty { if (item.kind == "COST") "Custas" else "Parcela" }
        Text("$n. $name", style = Orvya.type.body, color = Orvya.colors.ink)
        Text(
            listOfNotNull(item.date?.let { BR.date(it) } ?: "Sem data", if (item.kind == "COST") "Custas" else null, item.interestFrom?.let { "juros desde ${BR.date(it)}" }).joinToString(" · "),
            style = Orvya.type.caption,
            color = if (item.date == null) Orvya.colors.statusWarning else Orvya.colors.graphite,
        )
    }
    Spacer(Modifier.width(8.dp))
    Text(
        item.value?.let { BR.money(it) } ?: "—",
        style = Orvya.type.subheadline.monospacedDigits(),
        color = if (CalcDecimal.isNegative(item.value ?: "0")) Orvya.colors.statusSuccess else Orvya.colors.ink,
    )
}

/** Edição de uma parcela (data, valor, juros a partir de, descrição e tipo). */
@Composable
private fun CalcItemEditorSheet(original: CalcItemInput, editable: Boolean, isNew: Boolean, onSave: (CalcItemInput) -> Unit) {
    var item by remember(original.localId) { mutableStateOf(original) }
    PreventSheetDismiss(locked = editable && item != original)
    OrvyaScreen(
        title = "Parcela",
        bottomBar = { BottomAction(if (isNew) "Adicionar parcela" else "Salvar", enabled = editable, testTag = "calculations.parcela.ok") { onSave(item) } },
    ) {
        OrvyaForm(Modifier.calcDisabled(!editable)) {
            FormSection(
                footer = "Valor negativo = pagamento ou abatimento: recebe correção e juros, mas não multa. Preencha “Juros a partir de” só se os juros começarem em data diferente da parcela. Custas recebem só correção monetária.",
            ) {
                CalcDateField("Data", item.date, { item = item.copy(date = it) }, testTag = "calculations.parcela.data")
                CalcDecimalField("Valor", item.value, { item = item.copy(value = it) }, allowNegative = true, testTag = "calculations.parcela.valor")
                CalcDateField("Juros a partir de", item.interestFrom, { item = item.copy(interestFrom = it) })
                FormTextField("Descrição", item.description, { item = item.copy(description = it.take(50)) }, Modifier.testTag("calculations.parcela.descricao"))
                CalcPairPicker("Tipo", CalcCatalog.itemKinds, item.kind, { item = item.copy(kind = it) })
            }
        }
    }
}

// MARK: - Memória de cálculo

/** Memória do último cálculo salvo (planilha em cartões no celular), com Baixar PDF e Salvar em Documentos. */
@Composable
internal fun CalculationMemoryView(id: String) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val navigator = LocalNavigator.current
    val scope = rememberCoroutineScope()
    val service = remember(session.client) { CalculationsService(session.client) }
    val previewer = rememberFilePreviewer()
    val runner = rememberActionRunner()
    val loader = rememberLoader(id) { service.get(id) }
    var expanded by remember { mutableStateOf(setOf<Int>()) }

    fun saveToDocuments() {
        scope.launch {
            var docId: String? = null
            val ok = runner.run { docId = service.savePdf(id) }
            val saved = docId
            if (ok && saved != null) {
                toasts.success("PDF salvo em Documentos.")
                navigator.push(AppRoute.Document(saved))
            } else {
                runner.error?.let { toasts.error(it) }
            }
        }
    }

    OrvyaScreen(
        title = "Memória de cálculo",
        actions = {
            val items = buildList {
                add(MenuItem("Editar cálculo", icon = "square.and.pencil") { navigator.push { DebtCalculationEditorView(id) } })
                if (loader.value?.lastResult != null) {
                    add(MenuItem("Baixar PDF", icon = "arrow.down.doc") { scope.launch { previewer.open { service.pdf(id) } } })
                    if (session.me?.isReadOnly != true) add(MenuItem("Salvar em Documentos", icon = "folder.badge.plus") { saveToDocuments() })
                }
            }
            TopBarMenuButton("ellipsis", "Ações", items, Modifier.testTag("calculations.memoria.acoes"))
        },
    ) {
        when (val s = loader.state) {
            LoadState.Idle, LoadState.Loading -> LoadingStateView()
            is LoadState.Failed -> ErrorStateView(s.error) { loader.load() }
            is LoadState.Loaded -> RefreshBox(onRefresh = { loader.load() }) {
                val detail = s.value
                val last = detail.lastResult
                if (last == null) {
                    StateMessageView("Este cálculo ainda não foi calculado", "Use “Salvar e calcular” no cálculo para gerar a memória.", "function") {
                        PillButton("Editar cálculo") { navigator.push { DebtCalculationEditorView(id) } }
                    }
                } else {
                    val sheet = remember(last) { CalcSheetBuilder.build(last.input, last.result, last.computedAt) }
                    OrvyaForm(Modifier.testTag("calculations.memoria.lista")) {
                        if (detail.status == "STALE") {
                            EditorBanner("Os índices foram revisados. Para usar as séries atuais, edite o cálculo e use “Salvar e calcular”.", StatusTone.WARNING)
                        }
                        FormSection(sheet.title) {
                            Column(Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                                if (sheet.description.isNotEmpty()) Text(sheet.description, style = Orvya.type.headline, color = Orvya.colors.ink)
                                sheet.headerLines.forEach { Text(it, style = Orvya.type.subheadline, color = Orvya.colors.ink) }
                            }
                            RowDivider()
                        }
                        if (last.result.warnings.isNotEmpty()) {
                            FormSection("Atenção") {
                                last.result.warnings.forEach { w ->
                                    FormRow {
                                        Icon(sfIcon("exclamationmark.triangle"), contentDescription = null, tint = Orvya.colors.statusWarning, modifier = Modifier.size(18.dp))
                                        Spacer(Modifier.width(8.dp))
                                        Text(w.message, style = Orvya.type.footnote, color = Orvya.colors.statusWarning, modifier = Modifier.weight(1f))
                                    }
                                }
                            }
                        }
                        FormSection("Parcelas") {
                            sheet.vertical.forEachIndexed { index, block ->
                                val row = sheet.rows.getOrNull(index)
                                val open = index in expanded
                                FormRow(onClick = { expanded = if (open) expanded - index else expanded + index }, divider = !open) {
                                    Text(block.title, style = Orvya.type.body, color = Orvya.colors.ink, maxLines = 2, modifier = Modifier.weight(1f))
                                    Spacer(Modifier.width(8.dp))
                                    Text(
                                        block.lines.lastOrNull()?.value ?: "", style = Orvya.type.body.monospacedDigits(),
                                        color = if (row?.isPayment == true) Orvya.colors.statusSuccess else Orvya.colors.ink,
                                    )
                                    Spacer(Modifier.width(6.dp))
                                    Icon(sfIcon(if (open) "chevron.up" else "chevron.down"), contentDescription = if (open) "Recolher" else "Expandir", tint = Orvya.colors.brandPrimary, modifier = Modifier.size(16.dp))
                                }
                                AnimatedVisibility(open) {
                                    Column {
                                        block.lines.forEach { line ->
                                            LabeledRow(line.label, "${if (line.sign.isEmpty()) "" else line.sign + " "}${line.value}", divider = false)
                                        }
                                        (row?.memo ?: emptyList()).forEach { memo ->
                                            Text(memo, style = Orvya.type.caption, color = Orvya.colors.graphite, modifier = Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 4.dp))
                                        }
                                        Spacer(Modifier.size(8.dp))
                                        RowDivider()
                                    }
                                }
                            }
                        }
                        FormSection("Totais") {
                            sheet.columns.filter { it.numeric }.forEach { column -> LabeledRow(column.label, sheet.totals[column.key] ?: "—") }
                        }
                        FormSection("Resumo") {
                            sheet.summary.forEach { line ->
                                FormRow {
                                    Text(
                                        line.label, style = if (line.emphasis == "total") Orvya.type.body.w(FontWeight.Bold) else Orvya.type.body,
                                        color = Orvya.colors.ink, modifier = Modifier.weight(1f),
                                    )
                                    Spacer(Modifier.width(8.dp))
                                    Text(
                                        "${if (line.sign.isEmpty()) "" else line.sign + " "}${line.value}",
                                        style = (if (line.emphasis == "normal") Orvya.type.body else Orvya.type.body.w(FontWeight.SemiBold)).monospacedDigits(),
                                        color = Orvya.colors.ink,
                                    )
                                }
                            }
                        }
                        FormSection {
                            Column(Modifier.padding(horizontal = OrvyaLayout.margin), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                                sheet.notes.forEach { Text(it, style = Orvya.type.footnote, color = Orvya.colors.graphite) }
                            }
                        }
                    }
                }
            }
        }
        FilePreviewOverlay(previewer)
    }
}
