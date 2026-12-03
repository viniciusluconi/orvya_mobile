package net.orvya.feature.matters

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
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
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import java.time.LocalDate
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import net.orvya.core.files.FilePreviewOverlay
import net.orvya.core.files.rememberFilePreviewer
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.nav.rememberDismiss
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.state.rememberActionRunner
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.monospacedDigits
import net.orvya.core.theme.w
import net.orvya.core.ui.ActionIconButton
import net.orvya.core.ui.BannerView
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.ConfirmDeleteDialog
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.FormButton
import net.orvya.core.ui.FormDateField
import net.orvya.core.ui.FormMultilineField
import net.orvya.core.ui.FormPicker
import net.orvya.core.ui.FormRow
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.FormToggle
import net.orvya.core.ui.LabeledRow
import net.orvya.core.ui.LoadingStateView
import net.orvya.core.ui.MenuIconButton
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.OrvyaIcon
import net.orvya.core.ui.RefreshBox
import net.orvya.core.ui.RowDivider
import net.orvya.core.ui.SegmentedControl
import net.orvya.core.ui.SelectionMark
import net.orvya.core.theme.StatusTone
import net.orvya.feature.matters.data.MatterBillingLabels
import net.orvya.feature.matters.data.MatterDemand
import net.orvya.feature.matters.data.MatterDemandInput
import net.orvya.feature.matters.data.MatterDemandTypes
import net.orvya.feature.matters.data.MatterDemandsResponse
import net.orvya.feature.matters.data.MatterDetail
import net.orvya.feature.matters.data.MatterEditGroup
import net.orvya.feature.matters.data.MatterExpenseInput
import net.orvya.feature.matters.data.MatterExpenseRow
import net.orvya.feature.matters.data.MatterExpenseUpdate
import net.orvya.feature.matters.data.MatterHonoraryInput
import net.orvya.feature.matters.data.MatterHonoraryRow
import net.orvya.feature.matters.data.MatterHonoraryUpdate
import net.orvya.feature.matters.data.MatterLabels
import net.orvya.feature.matters.data.MatterOverview
import net.orvya.feature.matters.data.MatterParty
import net.orvya.feature.matters.data.MatterPercent
import net.orvya.feature.matters.data.MattersLinkedService
import net.orvya.feature.matters.data.MattersService
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.OfficeAction
import net.orvya.kit.can
import net.orvya.kit.nilIfBlank

/** Financeiro do processo: valores (com os cadastrais no topo) e lançamentos do escritório. */
@Composable
internal fun MatterFinancialTab(overview: MatterOverview, refreshToken: Int, open: (MatterSheet) -> Unit, onChanged: suspend () -> Unit) {
    val session = LocalSession.current
    val m = overview.matter
    var part by remember { mutableStateOf("values") }
    val canBill = (session.member?.can(OfficeAction.HONORARIES_ACCESS) ?: false) && session.me?.feature("billing") == true
    val editRegistered: (() -> Unit)? = if (m.permissions.canEdit && !session.matterReadOnly) ({ open(MatterSheet.Edit(MatterEditGroup.VALUES)) }) else null
    // Os valores cadastrais (causa e condenação) são a primeira seção de "Valores".
    val current = if (canBill) part else "values"
    Column(Modifier.fillMaxSize().background(Orvya.colors.canvas)) {
        if (canBill) {
            SegmentedControl(
                listOf(ChoiceOption("values", "Valores"), ChoiceOption("records", "Lançamentos")),
                part,
                { part = it },
                Modifier.padding(start = 16.dp, end = 16.dp, top = 4.dp, bottom = 2.dp).testTag("matters.financeiro.secao"),
            )
        }
        Box(Modifier.weight(1f).fillMaxWidth()) {
            if (current == "values") {
                MatterValuesContent(
                    matterId = m.id, embedded = true, canEditOverride = m.permissions.canEdit, refreshToken = refreshToken, onChanged = onChanged,
                    registered = if (m.isLawsuit) m else null, onEditRegistered = editRegistered,
                )
            } else {
                MatterBillingRecords(m, refreshToken, open, onChanged)
            }
        }
    }
}

// MARK: - Valores do processo

/** Página própria dos valores (`/app/matters/:id/values`). */
@Composable
internal fun MatterValuesView(matterId: String) {
    OrvyaScreen(title = "Valores do processo") {
        MatterValuesContent(matterId, embedded = false, canEditOverride = null, refreshToken = 0, onChanged = null)
    }
}

/** Item do formulário de valor (novo ou existente). */
private data class MatterDemandEdit(val demand: MatterDemand?)

/** Matérias com correção, juros, multa, risco e provisão; "Atualizar valores", inclusão, edição e exclusão (também em lote). */
@Composable
private fun MatterValuesContent(
    matterId: String,
    embedded: Boolean,
    canEditOverride: Boolean?,
    refreshToken: Int,
    onChanged: (suspend () -> Unit)?,
    registered: MatterDetail? = null,
    onEditRegistered: (() -> Unit)? = null,
) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val scope = rememberCoroutineScope()
    val previewer = rememberFilePreviewer()
    val svc = remember(session.client) { MattersService(session.client) }
    var data by remember { mutableStateOf<MatterDemandsResponse?>(null) }
    var types by remember { mutableStateOf<MatterDemandTypes?>(null) }
    var error by remember { mutableStateOf<Throwable?>(null) }
    var loading by remember { mutableStateOf(false) }
    var recalculating by remember { mutableStateOf(false) }
    var missingAfterRecalc by remember { mutableStateOf(false) }
    var editing by remember { mutableStateOf<MatterDemandEdit?>(null) }
    var askDelete by remember { mutableStateOf<List<MatterDemand>>(emptyList()) }
    var selecting by remember { mutableStateOf(false) }
    var selection by remember { mutableStateOf<Set<String>>(emptySet()) }

    val editable = !session.matterReadOnly && (canEditOverride ?: data?.matter?.canEdit ?: false)

    suspend fun load() {
        loading = true
        try {
            data = svc.demands(matterId)
            error = null
        } catch (e: ApiError.Cancelled) {
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            error = e
        } finally {
            loading = false
        }
        if (types == null) types = runCatching { svc.demandTypes() }.getOrNull()
    }

    suspend fun changed() {
        load()
        onChanged?.invoke()
    }

    fun isIndexMissing(d: MatterDemand): Boolean {
        if (d.indexMissing == true) return true
        val code = d.indexCode ?: return false
        return types?.economicIndexes?.any { it.value == code && !it.hasSeries } ?: false
    }

    fun recalc() {
        recalculating = true
        scope.launch {
            try {
                val r = svc.recalculateDemands(matterId)
                missingAfterRecalc = r.indexMissing
                if (r.indexMissing) toasts.info("Valores atualizados, exceto os que dependem de índices sem série histórica.") else toasts.success("Valores atualizados.")
                changed()
            } catch (e: ApiError.Cancelled) {
            } catch (e: ApiError) {
                toasts.error(e)
            } finally {
                recalculating = false
            }
        }
    }

    fun delete(targets: List<MatterDemand>) {
        scope.launch {
            var failed = 0
            var lastError: Throwable? = null
            for (d in targets) {
                try {
                    svc.deleteDemand(matterId, d.id)
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Throwable) {
                    failed += 1
                    lastError = e
                }
            }
            if (failed == 0) {
                toasts.success(if (targets.size == 1) "Valor excluído." else "${targets.size} valores excluídos.")
                selecting = false
                selection = emptySet()
            } else {
                lastError?.let { toasts.error(it) }
            }
            changed()
        }
    }

    LaunchedEffect(refreshToken) { load() }

    val current = data
    val err = error
    when {
        current == null && loading -> LoadingStateView()
        current == null && err != null -> ErrorStateView(err) { load() }
        current != null -> {
            val allCorrected = current.items.all { it.correctedValue != null }
            val showMissing = missingAfterRecalc || current.items.any { isIndexMissing(it) }
            Column(Modifier.fillMaxSize()) {
                Box(Modifier.weight(1f).fillMaxWidth()) {
                    RefreshBox({ load() }) {
                        Column(Modifier.fillMaxSize().background(Orvya.colors.canvas).verticalScroll(rememberScrollState()).padding(bottom = 24.dp).testTag("matters.valores")) {
                            if (registered != null) {
                                FormSection(
                                    "Valores cadastrais",
                                    headerTrailing = onEditRegistered?.let { edit -> { ActionIconButton(OrvyaIcon.edit, "Editar valores cadastrais", onClick = edit) } },
                                ) {
                                    LabeledRow("Valor da causa", registered.claimValue?.let { BR.money(it) } ?: "Não informado")
                                    LabeledRow("Valor da condenação", registered.convictionValue?.let { BR.money(it) } ?: "Não informado")
                                }
                            }
                            FormSection(
                                if (embedded) "Valores do processo" else current.matter.title,
                                footer = current.lastCorrectedAt?.let { "Atualizado em ${BR.dateTime(it, session.matterZone)}." },
                                headerTrailing = {
                                    val more = buildList {
                                        add(MenuItem("Exportar planilha (XLSX)", icon = "tablecells") { scope.launch { previewer.open { svc.exportDemands(matterId) } } })
                                        if (editable && current.items.isNotEmpty()) {
                                            add(MenuItem(if (selecting) "Concluir seleção" else "Selecionar", icon = OrvyaIcon.select) {
                                                selecting = !selecting
                                                selection = emptySet()
                                            })
                                        }
                                    }
                                    MenuIconButton("ellipsis", "Mais ações dos valores", more)
                                    if (editable) {
                                        ActionIconButton("plus", "Adicionar valor", Modifier.testTag("matters.valores.adicionar")) { editing = MatterDemandEdit(null) }
                                    }
                                },
                            ) {
                                if (showMissing) {
                                    Box(Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 8.dp)) {
                                        BannerView("Alguns índices não têm série histórica: os valores marcados não foram corrigidos.", StatusTone.WARNING)
                                    }
                                }
                                LabeledRow("Valor original total", BR.money(current.totals.original))
                                LabeledRow("Valor corrigido total", if (allCorrected && current.items.isNotEmpty()) BR.money(current.totals.corrected) else "Atualização pendente")
                                LabeledRow("Provisão original", BR.money(current.totals.provision))
                                LabeledRow("Provisão corrigida", BR.money(current.totals.correctedProvision))
                                if (editable) {
                                    FormButton(
                                        if (recalculating) "Atualizando valores…" else "Atualizar valores",
                                        Modifier.testTag("matters.valores.atualizar"),
                                        icon = "arrow.clockwise",
                                        enabled = current.items.isNotEmpty() && !recalculating,
                                        loading = recalculating,
                                    ) { recalc() }
                                }
                            }
                            FormSection("Matérias") {
                                if (current.items.isEmpty()) FormRow { Text("Nenhuma matéria cadastrada", style = Orvya.type.body, color = Orvya.colors.graphite) }
                                current.items.forEach { d ->
                                    val actions = if (editable && !selecting) listOf(
                                        MenuItem("Editar valor", icon = OrvyaIcon.edit) { editing = MatterDemandEdit(d) },
                                        MenuItem("Excluir valor", icon = OrvyaIcon.delete, destructive = true) { askDelete = listOf(d) },
                                    ) else emptyList()
                                    MatterLongPressRow(
                                        actions,
                                        onClick = if (selecting) ({ selection = if (d.id in selection) selection - d.id else selection + d.id }) else null,
                                    ) {
                                        Row(Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                                            if (selecting) {
                                                SelectionMark(d.id in selection)
                                                Spacer(Modifier.width(12.dp))
                                            }
                                            MatterDemandRow(d, isIndexMissing(d))
                                        }
                                    }
                                    RowDivider()
                                }
                            }
                        }
                    }
                }
                if (selecting) {
                    MatterSelectionBar(selection.size, "Excluir", enabled = selection.isNotEmpty()) {
                        askDelete = current.items.filter { it.id in selection }
                    }
                }
            }
        }
    }

    OrvyaSheet(item = editing, onDismiss = { editing = null }) { edit ->
        MatterDemandFormView(matterId, edit.demand, types) { scope.launch { changed() } }
    }
    ConfirmDeleteDialog(
        visible = askDelete.isNotEmpty(),
        onDismiss = { askDelete = emptyList() },
        title = if (askDelete.size == 1) "Excluir valor?" else "Excluir ${askDelete.size} valores?",
        message = if (askDelete.size == 1) "A matéria \"${askDelete.firstOrNull()?.subject ?: ""}\" será excluída." else "As matérias selecionadas serão excluídas.",
    ) {
        val targets = askDelete
        delete(targets)
    }
    FilePreviewOverlay(previewer)
}

@Composable
private fun MatterDemandRow(d: MatterDemand, indexMissing: Boolean) {
    val c = Orvya.colors
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(d.subject, style = Orvya.type.body.w(FontWeight.SemiBold), color = c.ink, maxLines = 2, overflow = TextOverflow.Ellipsis)
        if (indexMissing) Text("Índice indisponível", style = Orvya.type.caption, color = c.statusDanger)
        Text(
            listOfNotNull(
                "Data base ${BR.date(d.baseDate)}",
                d.indexCode ?: "Sem correção",
                d.interestPct?.let { "Juros ${MatterPercent.format(it)} a.m." },
                d.penaltyPct?.let { "Multa ${MatterPercent.format(it)}" },
                d.riskLabel?.let { "Risco $it" },
            ).joinToString(" · "),
            style = Orvya.type.caption,
            color = c.graphite,
        )
        Row(Modifier.fillMaxWidth()) {
            Column(Modifier.weight(1f)) {
                Text("Original", style = Orvya.type.caption2, color = c.graphite)
                Text(BR.money(d.originalValue), style = Orvya.type.footnote.monospacedDigits(), color = c.ink)
            }
            Column(Modifier.weight(1f)) {
                Text("Corrigido", style = Orvya.type.caption2, color = c.graphite)
                Text(d.correctedValue?.let { BR.money(it) } ?: "Pendente", style = Orvya.type.footnote.monospacedDigits(), color = c.ink)
            }
            Column(Modifier.weight(1f), horizontalAlignment = Alignment.End) {
                Text("Provisão", style = Orvya.type.caption2, color = c.graphite)
                Text(BR.money(d.provisionValue), style = Orvya.type.footnote.monospacedDigits(), color = c.ink)
                Text(if (d.correctedValue == null) "Pendente" else BR.money(d.correctedProvisionValue), style = Orvya.type.caption2.monospacedDigits(), color = c.graphite)
            }
        }
    }
}

/** "Adicionar valor" / "Editar valor". */
@Composable
private fun MatterDemandFormView(matterId: String, demand: MatterDemand?, types: MatterDemandTypes?, onSaved: () -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    var subject by remember { mutableStateOf(demand?.subject ?: "") }
    var original by remember { mutableStateOf(matterMoneyText(demand?.originalValue)) }
    var baseDate by remember { mutableStateOf(demand?.baseDate ?: session.matterToday()) }
    var indexCode by remember { mutableStateOf(demand?.indexCode ?: "") }
    var interestPct by remember { mutableStateOf(MatterPercent.editable(demand?.interestPct)) }
    var interestType by remember { mutableStateOf(demand?.interestType ?: 1) }
    var penaltyPct by remember { mutableStateOf(MatterPercent.editable(demand?.penaltyPct)) }
    var penaltyType by remember { mutableStateOf(demand?.penaltyType ?: 1) }
    var risk by remember { mutableStateOf(demand?.risk) }
    var provisionPct by remember { mutableStateOf(MatterPercent.editable(demand?.provisionPct)) }
    var localErrors by remember { mutableStateOf<Map<String, String>>(emptyMap()) }
    val chargeOptions = MatterLabels.chargeTypes.map { ChoiceOption(it.first, "Sobre o valor ${it.second.lowercase()}") }

    fun save() {
        val errs = mutableMapOf<String, String>()
        if (subject.isBlank()) errs["subject"] = "Obrigatório"
        if (original.isBlank()) errs["originalValue"] = "Obrigatório"
        localErrors = errs
        if (errs.isNotEmpty()) return
        val input = MatterDemandInput(
            subject = subject, originalValue = BR.parseMoney(original), baseDate = baseDate, indexCode = indexCode, interestType = interestType,
            interestPct = interestPct, penaltyType = penaltyType, penaltyPct = penaltyPct, risk = risk, provisionPct = provisionPct,
        )
        val svc = MattersService(session.client)
        val existing = demand?.id
        scope.launch {
            val ok = runner.run { if (existing != null) svc.updateDemand(matterId, existing, input) else svc.createDemand(matterId, input) }
            if (!ok) return@launch
            toasts.success(if (existing == null) "Valor adicionado." else "Valor atualizado.")
            onSaved()
            dismiss()
        }
    }

    OrvyaScreen(
        title = if (demand == null) "Adicionar valor" else "Editar valor",
        bottomBar = { BottomAction(if (demand == null) "Adicionar valor" else "Salvar", loading = runner.isRunning, testTag = "matters.valor.salvar") { save() } },
    ) {
        OrvyaForm(enabled = !runner.isRunning) {
            MatterFormError(runner)
            FormSection {
                net.orvya.core.ui.FormTextField("Matéria (ex.: Danos morais)", subject, { subject = it }, Modifier.testTag("matters.valor.materia"))
                MatterFieldError(localErrors["subject"] ?: runner.fieldMessage("subject"))
                MatterMoneyField("Valor original", original, { original = it }, testTag = "matters.valor.original")
                MatterFieldError(localErrors["originalValue"] ?: runner.fieldMessage("originalValue"))
                FormDateField("Data base", baseDate, { it?.let { d -> baseDate = d } })
            }
            FormSection {
                FormPicker(
                    "Índice de correção",
                    listOf(ChoiceOption("", "Sem correção")) + (types?.economicIndexes ?: emptyList()).map { ChoiceOption(it.value, it.display) },
                    indexCode,
                    { indexCode = it },
                )
                if (indexCode.isNotEmpty() && types?.economicIndexes?.firstOrNull { it.value == indexCode }?.hasSeries == false) {
                    MatterNote("Índice sem série histórica: o valor original será mantido.")
                }
                MatterFieldError(runner.fieldMessage("indexCode"))
                MatterPercentField("Juros (% ao mês)", interestPct, { interestPct = it }, runner.fieldMessage("interestPct"))
                FormPicker("Juros incidem", chargeOptions, interestType, { interestType = it })
                MatterPercentField("Multa (%)", penaltyPct, { penaltyPct = it }, runner.fieldMessage("penaltyPct"))
                FormPicker("Multa incide", chargeOptions, penaltyType, { penaltyType = it })
            }
            FormSection {
                FormPicker(
                    "Risco",
                    listOf(ChoiceOption<Int?>(null, "Não informado")) + (types?.riskTypes ?: emptyList()).map { ChoiceOption<Int?>(it.value, it.label) },
                    risk,
                    { risk = it },
                )
                MatterPercentField("Provisão (%)", provisionPct, { provisionPct = it }, runner.fieldMessage("provisionPct"))
            }
        }
    }
}

// MARK: - Lançamentos do escritório (honorários e despesas)

@Composable
private fun MatterBillingRecords(matter: MatterDetail, refreshToken: Int, open: (MatterSheet) -> Unit, onChanged: suspend () -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val scope = rememberCoroutineScope()
    val linked = remember(session.client) { MattersLinkedService(session.client) }
    val canAdd = !session.matterReadOnly
    var kind by remember { mutableStateOf("honoraries") }
    var honoraries by remember { mutableStateOf<List<MatterHonoraryRow>>(emptyList()) }
    var expenses by remember { mutableStateOf<List<MatterExpenseRow>>(emptyList()) }
    var loading by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<Throwable?>(null) }
    var askHonorary by remember { mutableStateOf<MatterHonoraryRow?>(null) }
    var askExpense by remember { mutableStateOf<MatterExpenseRow?>(null) }

    suspend fun load() {
        loading = true
        try {
            if (kind == "honoraries") honoraries = linked.honoraries(matter.id, limit = 100).items else expenses = linked.expenses(matter.id, limit = 100).items
            error = null
        } catch (e: ApiError.Cancelled) {
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            error = e
        } finally {
            loading = false
        }
    }

    LaunchedEffect(kind, refreshToken) { load() }

    val empty = if (kind == "honoraries") honoraries.isEmpty() else expenses.isEmpty()
    RefreshBox({ load() }) {
        Column(Modifier.fillMaxSize().background(Orvya.colors.canvas).verticalScroll(rememberScrollState()).padding(bottom = 24.dp).testTag("matters.lancamentos")) {
            SegmentedControl(
                listOf(ChoiceOption("honoraries", "Honorários"), ChoiceOption("expenses", "Despesas")),
                kind,
                { kind = it },
                Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 8.dp).testTag("matters.lancamentos.tipo"),
            )
            FormSection(
                "Lançamentos do escritório",
                headerTrailing = if (canAdd) ({
                    ActionIconButton(
                        "plus",
                        if (kind == "honoraries") "Adicionar honorário" else "Adicionar despesa",
                        Modifier.testTag("matters.lancamentos.adicionar"),
                    ) { open(if (kind == "honoraries") MatterSheet.Honorary(null) else MatterSheet.Expense(null)) }
                }) else null,
            ) {
                val err = error
                when {
                    // Indicador também ao trocar de Honorários para Despesas (cada lista carrega na primeira vez que aparece).
                    loading && empty -> MatterRowSpinner()
                    err != null && empty -> Box(Modifier.padding(vertical = 8.dp)) { ErrorStateView(err) { load() } }
                    kind == "honoraries" -> {
                        if (honoraries.isEmpty() && !loading) FormRow { Text("Nenhum honorário lançado", style = Orvya.type.body, color = Orvya.colors.graphite) }
                        honoraries.forEach { h ->
                            val editable = canAdd && h.isEditable
                            MatterBillingRow(
                                title = h.description ?: "Honorário",
                                subtitle = listOfNotNull(MatterBillingLabels.honoraryStatus(h.status), h.dueDate?.let { BR.date(it) }).joinToString(" · "),
                                value = if (h.kind == "SUCCESS_PERCENTAGE") (h.successPct?.let { MatterPercent.format(it) + " no êxito" } ?: "—") else (h.value?.let { BR.money(it) } ?: "—"),
                                editable = editable,
                                onEdit = { open(MatterSheet.Honorary(h)) },
                                onDelete = { askHonorary = h },
                            )
                        }
                    }
                    else -> {
                        if (expenses.isEmpty() && !loading) FormRow { Text("Nenhuma despesa lançada", style = Orvya.type.body, color = Orvya.colors.graphite) }
                        expenses.forEach { e ->
                            val editable = canAdd && e.isEditable
                            MatterBillingRow(
                                title = e.description,
                                subtitle = listOfNotNull(MatterBillingLabels.expenseStatus(e.status), e.date?.let { BR.date(it) }).joinToString(" · "),
                                value = BR.money(e.value),
                                editable = editable,
                                onEdit = { open(MatterSheet.Expense(e)) },
                                onDelete = { askExpense = e },
                            )
                        }
                    }
                }
            }
        }
    }

    ConfirmDeleteDialog(askHonorary != null, { askHonorary = null }, "Excluir honorário?") {
        val h = askHonorary ?: return@ConfirmDeleteDialog
        scope.launch {
            if (matterPerform(toasts, "Honorário excluído.") { linked.deleteHonorary(h.id) }) {
                load()
                onChanged()
            }
        }
    }
    ConfirmDeleteDialog(askExpense != null, { askExpense = null }, "Excluir despesa?") {
        val e = askExpense ?: return@ConfirmDeleteDialog
        scope.launch {
            if (matterPerform(toasts, "Despesa excluída.") { linked.deleteExpense(e.id) }) {
                load()
                onChanged()
            }
        }
    }
}

/** Lançamento editável abre o formulário ao toque; os demais são só leitura, sem realce de toque. */
@Composable
private fun MatterBillingRow(title: String, subtitle: String, value: String, editable: Boolean, onEdit: () -> Unit, onDelete: () -> Unit) {
    MatterLongPressRow(
        if (editable) listOf(MenuItem("Excluir", icon = OrvyaIcon.delete, destructive = true, onClick = onDelete)) else emptyList(),
        onClick = if (editable) onEdit else null,
    ) {
        Row(Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 12.dp), verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(title, style = Orvya.type.body, color = Orvya.colors.ink, maxLines = 2, overflow = TextOverflow.Ellipsis)
                if (subtitle.isNotEmpty()) Text(subtitle, style = Orvya.type.footnote, color = Orvya.colors.graphite, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
            Spacer(Modifier.width(8.dp))
            Text(value, style = Orvya.type.body.monospacedDigits(), color = Orvya.colors.ink)
        }
    }
    RowDivider()
}

/** Clientes do processo para os lançamentos (o principal primeiro). */
private fun matterClients(m: MatterDetail): List<MatterParty> = m.parties.filter { it.isClient }.sortedByDescending { it.isMainClient }

/** Honorário do processo: valor fixo (com vencimento e repetição mensal) ou percentual no êxito. */
@Composable
internal fun MatterHonoraryFormView(matter: MatterDetail, honorary: MatterHonoraryRow?, onSaved: () -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    var kind by remember { mutableStateOf(honorary?.kind ?: "FIXED") }
    var due by remember { mutableStateOf(honorary?.dueDate ?: session.matterToday()) }
    var value by remember { mutableStateOf(matterMoneyText(honorary?.value)) }
    var description by remember { mutableStateOf(honorary?.description ?: "") }
    var monthly by remember { mutableStateOf(false) }
    var pct by remember { mutableStateOf(MatterPercent.editable(honorary?.successPct)) }
    var alertOnClose by remember { mutableStateOf(true) }
    var clientId by remember { mutableStateOf(honorary?.clientId ?: matterClients(matter).firstOrNull()?.contactId ?: "") }
    var responsibleId by remember { mutableStateOf(honorary?.responsibleId) }
    var localError by remember { mutableStateOf<String?>(null) }
    var localErrors by remember { mutableStateOf<Map<String, String>>(emptyMap()) }

    LaunchedEffect(Unit) { if (responsibleId == null) responsibleId = session.me?.user?.id }

    fun save() {
        val text = description.trim()
        if (text.isEmpty()) {
            localError = "Obrigatório"
            return
        }
        localError = null
        val linked = MattersLinkedService(session.client)
        val pctValue = pct.replace(",", ".").nilIfBlank
        if (honorary != null) {
            val update = MatterHonoraryUpdate(
                dueDate = if (kind == "FIXED") due else null, value = if (kind == "FIXED") matterMoneyApi(value) else null,
                description = text, successPct = if (kind == "FIXED") null else pctValue,
            )
            scope.launch {
                if (!runner.run { linked.updateHonorary(honorary.id, update) }) return@launch
                toasts.success("Honorário atualizado.")
                onSaved()
                dismiss()
            }
        } else {
            val errs = mutableMapOf<String, String>()
            if (clientId.isEmpty()) errs["clientId"] = "Inclua um cliente nas partes do processo para lançar honorários."
            if (responsibleId == null) errs["responsibleId"] = "Selecione o responsável."
            localErrors = errs
            val r = responsibleId
            if (errs.isNotEmpty() || r == null) return
            val rows = if (kind == "FIXED") listOf(MatterHonoraryInput.Row(due, BR.parseMoney(value), text, monthly)) else emptyList()
            val input = MatterHonoraryInput(
                kind = kind, items = rows, successPct = if (kind == "FIXED") null else pctValue, alertOnClose = if (kind == "FIXED") false else alertOnClose,
                description = if (kind == "FIXED") null else text, matterId = matter.id, clientId = clientId, responsibleId = r,
            )
            scope.launch {
                if (!runner.run { linked.createHonorary(input) }) return@launch
                toasts.success("Honorário adicionado.")
                onSaved()
                dismiss()
            }
        }
    }

    OrvyaScreen(
        title = if (honorary == null) "Adicionar honorário" else "Editar honorário",
        bottomBar = { BottomAction(if (honorary == null) "Adicionar honorário" else "Salvar", loading = runner.isRunning, testTag = "matters.honorario.salvar") { save() } },
    ) {
        OrvyaForm(enabled = !runner.isRunning) {
            MatterFormError(runner)
            if (honorary == null) {
                FormSection {
                    FormPicker(
                        "Tipo",
                        listOf(ChoiceOption("FIXED", "Honorário"), ChoiceOption("SUCCESS_PERCENTAGE", "Honorário com % no êxito")),
                        kind,
                        { kind = it },
                    )
                }
            }
            FormSection {
                if (kind == "FIXED") {
                    FormDateField("Vencimento", due, { it?.let { d -> due = d } })
                    MatterMoneyField("Valor", value, { value = it }, testTag = "matters.honorario.valor")
                    MatterFieldError(runner.fieldMessage("items[0].value") ?: runner.fieldMessage("value"))
                    if (honorary == null) FormToggle("Repetir mensalmente (12 meses)", monthly, { monthly = it })
                } else {
                    MatterPercentField("Percentual no êxito", pct, { pct = it })
                    MatterFieldError(runner.fieldMessage("successPct"))
                    if (honorary == null) FormToggle("Avisar o responsável ao encerrar o processo", alertOnClose, { alertOnClose = it })
                }
                FormMultilineField("Descrição", description, { description = it }, Modifier.testTag("matters.honorario.descricao"), minLines = 1)
                MatterFieldError(localError ?: runner.fieldMessage("items[0].description") ?: runner.fieldMessage("description"))
            }
            if (honorary == null) {
                FormSection {
                    FormPicker("Cliente", matterClients(matter).map { ChoiceOption(it.contactId, it.contactName) }, clientId, { clientId = it })
                    MatterFieldError(localErrors["clientId"] ?: runner.fieldMessage("clientId"))
                    MatterMemberField("Responsável", responsibleId, { responsibleId = it })
                    MatterFieldError(localErrors["responsibleId"] ?: runner.fieldMessage("responsibleId"))
                }
            }
        }
    }
}

/** Despesa ou adiantamento do processo. */
@Composable
internal fun MatterExpenseFormView(matter: MatterDetail, expense: MatterExpenseRow?, onSaved: () -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    var kind by remember { mutableStateOf(expense?.kind ?: "CLIENT_EXPENSE") }
    var date by remember { mutableStateOf<LocalDate>(expense?.date ?: session.matterToday()) }
    var value by remember { mutableStateOf(matterMoneyText(expense?.value)) }
    var description by remember { mutableStateOf(expense?.description ?: "") }
    var clientId by remember { mutableStateOf(expense?.clientId ?: matterClients(matter).firstOrNull()?.contactId ?: "") }
    var responsibleId by remember { mutableStateOf(expense?.responsibleId) }
    var localError by remember { mutableStateOf<String?>(null) }
    var localErrors by remember { mutableStateOf<Map<String, String>>(emptyMap()) }

    LaunchedEffect(Unit) { if (responsibleId == null) responsibleId = session.me?.user?.id }

    fun save() {
        val text = description.trim()
        if (text.isEmpty()) {
            localError = "Obrigatório"
            return
        }
        localError = null
        val linked = MattersLinkedService(session.client)
        val amount = BR.parseMoney(value)
        if (expense != null) {
            val update = MatterExpenseUpdate(kind, date, amount, text)
            scope.launch {
                if (!runner.run { linked.updateExpense(expense.id, update) }) return@launch
                toasts.success("Despesa atualizada.")
                onSaved()
                dismiss()
            }
        } else {
            val errs = mutableMapOf<String, String>()
            if (clientId.isEmpty()) errs["clientId"] = "Inclua um cliente nas partes do processo para lançar despesas."
            if (responsibleId == null) errs["responsibleId"] = "Selecione o responsável."
            localErrors = errs
            val r = responsibleId
            if (errs.isNotEmpty() || r == null) return
            val input = MatterExpenseInput(kind, listOf(MatterExpenseInput.Row(date, amount, text)), matter.id, clientId, r)
            val advance = kind == "ADVANCE"
            scope.launch {
                if (!runner.run { linked.createExpense(input) }) return@launch
                toasts.success(if (advance) "Adiantamento adicionado." else "Despesa adicionada.")
                onSaved()
                dismiss()
            }
        }
    }

    OrvyaScreen(
        title = if (expense == null) "Adicionar despesa" else "Editar despesa",
        bottomBar = { BottomAction(if (expense == null) "Adicionar despesa" else "Salvar", loading = runner.isRunning, testTag = "matters.despesa.salvar") { save() } },
    ) {
        OrvyaForm(enabled = !runner.isRunning) {
            MatterFormError(runner)
            FormSection {
                FormPicker("Tipo", MatterBillingLabels.expenseKinds.map { ChoiceOption(it.first, it.second) }, kind, { kind = it })
                FormDateField("Data", date, { it?.let { d -> date = d } })
                MatterMoneyField("Valor", value, { value = it }, testTag = "matters.despesa.valor")
                MatterFieldError(runner.fieldMessage("items[0].value") ?: runner.fieldMessage("value"))
                FormMultilineField("Descrição", description, { description = it }, minLines = 1)
                MatterFieldError(localError ?: runner.fieldMessage("items[0].description") ?: runner.fieldMessage("description"))
            }
            if (expense == null) {
                FormSection {
                    FormPicker("Cliente", matterClients(matter).map { ChoiceOption(it.contactId, it.contactName) }, clientId, { clientId = it })
                    MatterFieldError(localErrors["clientId"] ?: runner.fieldMessage("clientId"))
                    MatterMemberField("Responsável", responsibleId, { responsibleId = it })
                    MatterFieldError(localErrors["responsibleId"] ?: runner.fieldMessage("responsibleId"))
                }
            }
        }
    }
}
