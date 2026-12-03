package net.orvya.feature.financial

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import java.time.LocalDate
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import net.orvya.core.files.FilePreviewOverlay
import net.orvya.core.files.TemporaryFiles
import net.orvya.core.files.rememberFilePreviewer
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.HideTabBar
import net.orvya.core.nav.LocalNavigator
import net.orvya.core.nav.NavIcon
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.PreventSheetDismiss
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.nav.ScreenSearch
import net.orvya.core.nav.TopBarIconButton
import net.orvya.core.nav.TopBarMenuButton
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
import net.orvya.core.theme.monospacedDigits
import net.orvya.core.theme.w
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.DialogButton
import net.orvya.core.ui.DialogRole
import net.orvya.core.ui.EmptyStateView
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.FormButton
import net.orvya.core.ui.FormDateField
import net.orvya.core.ui.FormRow
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.InfoRow
import net.orvya.core.ui.LabeledContentRow
import net.orvya.core.ui.ListRow
import net.orvya.core.ui.LoaderView
import net.orvya.core.ui.LoadingStateView
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.OrvyaDialog
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.OrvyaIcon
import net.orvya.core.ui.RefreshBox
import net.orvya.core.ui.RowDivider
import net.orvya.core.ui.SectionHeader
import net.orvya.core.ui.StatusBadge
import net.orvya.core.ui.TextLinkButton
import net.orvya.core.ui.sfIcon
import net.orvya.feature.financial.data.FinBill
import net.orvya.feature.financial.data.FinChargeLabels
import net.orvya.feature.financial.data.FinChargeResult
import net.orvya.feature.financial.data.FinToBillClient
import net.orvya.kit.ApiError
import net.orvya.kit.BR

/** Linha de lista que empilha outra tela, com a seta à direita. */
@Composable
internal fun FinPushRow(onClick: () -> Unit, modifier: Modifier = Modifier, actions: List<MenuItem> = emptyList(), content: @Composable RowScope.() -> Unit) {
    FinSelectableRow(selecting = false, selected = false, onToggle = {}, modifier = modifier, actions = actions, onClick = onClick, content = content)
}

/** Faturas (Central de cobrança): A faturar | Faturas emitidas. */
@Composable
internal fun FinBillsSection(lookups: FinLookups, chrome: FinChrome) {
    var view by rememberSaveable { mutableStateOf("to-bill") }
    val inner = FinChrome(chrome.title) {
        chrome.header?.invoke()
        FinSegmented(listOf(ChoiceOption("to-bill", "A faturar"), ChoiceOption("issued", "Faturas emitidas")), view, "financial.faturas.visao") { view = it }
    }
    if (view == "to-bill") FinToBillListView(lookups, inner) else FinIssuedBills(lookups, inner)
}

// MARK: - A faturar

@Composable
private fun FinToBillListView(lookups: FinLookups, chrome: FinChrome) {
    val session = LocalSession.current
    val navigator = LocalNavigator.current
    val scope = rememberCoroutineScope()
    var q by remember { mutableStateOf("") }
    val loader = rememberLoader(Unit) { session.finService.toBill() }
    FinPage(chrome, search = ScreenSearch(q, { q = it }, "Buscar faturamentos")) {
        when (val s = loader.state) {
            is LoadState.Loaded -> RefreshBox(onRefresh = { loader.load() }) {
                val data = s.value
                val rows = data.items.filter { q.isEmpty() || it.clientName.contains(q, ignoreCase = true) }
                LazyColumn(Modifier.fillMaxSize().background(Orvya.colors.canvas).testTag("financial.afaturar")) {
                    item(key = "kpis") {
                        FinKpiGrid(listOf(FinKpiData("Honorários", BR.money(data.totals.honoraries)), FinKpiData("Despesas", BR.money(data.totals.expenses))))
                    }
                    if (rows.isEmpty()) {
                        // Com a busca, o vazio é "nenhum cliente encontrado", e não "nada a faturar".
                        item(key = "empty") {
                            EmptyStateView(
                                if (q.isEmpty()) "Nenhum item a faturar" else "Nenhum cliente encontrado",
                                if (q.isEmpty()) "Honorários e despesas ficam aqui até entrarem numa fatura." else "Ajuste a busca.", "doc.text",
                            )
                        }
                    } else {
                        item(key = "header") { SectionHeader("Clientes") }
                        items(rows, key = { it.clientId }) { r ->
                            FinPushRow({
                                navigator.push { FinToBillClientScreen(r.clientId, r.clientName, lookups) { scope.launch { loader.load() } } }
                            }) {
                                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                    Text(r.clientName, style = Orvya.type.body.w(FontWeight.Medium), color = Orvya.colors.ink)
                                    Text(
                                        "${FinFormat.count(r.itemsCount, "item", "itens")} · honorários ${BR.money(r.honoraries)} · despesas ${BR.money(r.expenses)}",
                                        style = Orvya.type.caption, color = Orvya.colors.graphite,
                                    )
                                }
                                Spacer(Modifier.width(8.dp))
                                Text(BR.money(r.total), style = Orvya.type.body.w(FontWeight.SemiBold).monospacedDigits(), color = Orvya.colors.ink)
                            }
                            RowDivider()
                        }
                    }
                }
            }
            is LoadState.Failed -> ErrorStateView(s.error) { loader.load() }
            else -> LoadingStateView()
        }
    }
}

/** Itens a faturar de um cliente: seleção de honorários e despesas e "Gerar fatura". */
@Composable
private fun FinToBillClientScreen(clientId: String, clientName: String, lookups: FinLookups, onIssued: () -> Unit) {
    val session = LocalSession.current
    val access = rememberFinAccess()
    val navigator = LocalNavigator.current
    val scope = rememberCoroutineScope()
    val loader = rememberLoader(clientId, autoLoad = false) { session.finService.toBillClient(clientId) }
    var honoraries by remember { mutableStateOf(emptySet<String>()) }
    var expenses by remember { mutableStateOf(emptySet<String>()) }
    var generating by remember { mutableStateOf(false) }

    suspend fun load() {
        loader.load()
        loader.value?.let { d ->
            val today = access.today
            honoraries = d.honoraries.filter { h -> h.dueDate?.let { it <= today } ?: true }.map { it.id }.toSet()
            expenses = d.expenses.map { it.id }.toSet()
        }
    }
    LaunchedEffect(Unit) { if (loader.value == null) load() }

    val d = loader.value
    val honorarySum = d?.honoraries?.filter { it.id in honoraries }?.fold(java.math.BigDecimal.ZERO) { acc, h -> acc + BR.decimal(h.value) } ?: java.math.BigDecimal.ZERO
    val expenseSum = d?.expenses?.filter { it.id in expenses }?.fold(java.math.BigDecimal.ZERO) { acc, e -> acc + BR.decimal(e.value) } ?: java.math.BigDecimal.ZERO
    val sum = honorarySum + expenseSum
    val count = honoraries.size + expenses.size

    OrvyaScreen(
        title = clientName,
        bottomBar = if (d != null) {
            {
                // O total escolhido e "Gerar fatura" fixos embaixo.
                Column(Modifier.weight(1f)) {
                    Text(FinFormat.count(count, "item", "itens"), style = Orvya.type.caption, color = Orvya.colors.graphite)
                    Text("${BR.money(sum)} bruto", style = Orvya.type.headline.monospacedDigits(), color = Orvya.colors.ink)
                }
                BottomAction("Gerar fatura", enabled = count > 0 && access.canWrite, testTag = "financial.gerarFatura") { generating = true }
            }
        } else {
            null
        },
    ) {
        LoaderView(loader) { data -> ToBillClientContent(data, honoraries, expenses, { honoraries = it }, { expenses = it }) }
    }
    OrvyaSheet(visible = generating, onDismiss = { generating = false }) {
        FinGenerateBillScreen(clientId, clientName, honoraries.toList(), expenses.toList()) { bill ->
            onIssued()
            scope.launch { load() }
            navigator.push { FinBillDetailScreen(bill.id, lookups) { onIssued() } }
        }
    }
}

@Composable
private fun ToBillClientContent(
    d: FinToBillClient,
    honoraries: Set<String>,
    expenses: Set<String>,
    onHonoraries: (Set<String>) -> Unit,
    onExpenses: (Set<String>) -> Unit,
) {
    OrvyaForm {
        if (d.honoraries.isEmpty() && d.expenses.isEmpty()) {
            EmptyStateView("Nenhum item a faturar para este cliente", icon = "doc.text")
        }
        if (d.honoraries.isNotEmpty()) {
            val all = honoraries.size == d.honoraries.size
            FormSection("Honorários", headerTrailing = {
                TextLinkButton(if (all) "Limpar" else "Todos", style = Orvya.type.caption) { onHonoraries(if (all) emptySet() else d.honoraries.map { it.id }.toSet()) }
            }) {
                d.honoraries.forEach { h ->
                    SelectableItem(
                        h.id in honoraries, h.description, listOf(BR.date(h.dueDate), h.matter?.label ?: h.consultation?.label ?: ""), h.value,
                    ) { onHonoraries(if (h.id in honoraries) honoraries - h.id else honoraries + h.id) }
                }
            }
        }
        if (d.expenses.isNotEmpty()) {
            val all = expenses.size == d.expenses.size
            FormSection("Despesas (reembolso)", headerTrailing = {
                TextLinkButton(if (all) "Limpar" else "Todas", style = Orvya.type.caption) { onExpenses(if (all) emptySet() else d.expenses.map { it.id }.toSet()) }
            }) {
                d.expenses.forEach { e ->
                    SelectableItem(
                        e.id in expenses, e.description, listOf(BR.date(e.date), e.matter?.label ?: e.consultation?.label ?: ""), e.value,
                    ) { onExpenses(if (e.id in expenses) expenses - e.id else expenses + e.id) }
                }
            }
        }
    }
}

@Composable
private fun SelectableItem(selected: Boolean, title: String, sub: List<String>, value: String?, onClick: () -> Unit) {
    FormRow(Modifier.semantics { this.selected = selected }, onClick = onClick) {
        Icon(
            sfIcon(if (selected) "checkmark.circle.fill" else "circle"), contentDescription = null,
            tint = if (selected) Orvya.colors.brandPrimary else Orvya.colors.graphite, modifier = Modifier.size(24.dp),
        )
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(title, style = Orvya.type.body, color = Orvya.colors.ink)
            Text(sub.filter { it.isNotEmpty() }.joinToString(" · "), style = Orvya.type.caption, color = Orvya.colors.graphite)
        }
        Spacer(Modifier.width(8.dp))
        Text(BR.money(value), style = Orvya.type.body.monospacedDigits(), color = Orvya.colors.ink)
    }
}

/** "Gerar fatura": vencimento, observações e prévia das retenções. */
@Composable
private fun FinGenerateBillScreen(clientId: String, clientName: String, honoraryIds: List<String>, expenseIds: List<String>, onIssued: (FinBill) -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val access = rememberFinAccess()
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    var dueDate by remember { mutableStateOf(access.today.plusDays(10)) }
    var notes by remember { mutableStateOf("") }
    val preview = rememberLoader(clientId, honoraryIds, expenseIds) { session.finService.previewBill(clientId, honoraryIds, expenseIds) }

    suspend fun create() {
        var bill: FinBill? = null
        val ok = runner.run { bill = session.finService.createBill(clientId, honoraryIds, expenseIds, dueDate, notes) }
        val b = bill
        if (!ok || b == null) return
        toasts.success("Fatura nº ${b.number} gerada.")
        dismiss()
        onIssued(b)
    }

    PreventSheetDismiss(rememberFinDirty(dueDate, notes) || runner.isRunning)
    OrvyaScreen(
        title = "Gerar fatura",
        navigationIcon = NavIcon.Close("Cancelar") { if (!runner.isRunning) dismiss() },
        bottomBar = {
            BottomAction("Gerar fatura", enabled = preview.value != null, loading = runner.isRunning, testTag = "financial.salvar") { scope.launch { create() } }
        },
    ) {
        OrvyaForm {
            FinFormError(runner)
            FormSection("Cliente: $clientName") {
                FormDateField("Vencimento", dueDate, { d -> if (d != null) dueDate = d })
                FinTextField("Aparecem na fatura impressa", notes, { notes = it }, multiline = true)
            }
            FormSection("Resumo da fatura", footer = "Gera um lançamento \"A receber\" na conta padrão.") {
                when (val s = preview.state) {
                    is LoadState.Loaded -> {
                        val p = s.value
                        FinTotalRow("Honorários", p.honoraries)
                        FinTotalRow("Despesas (sem retenção)", p.expenses)
                        FinTotalRow("Valor bruto", p.gross, bold = true)
                        (p.taxes.items ?: emptyList()).forEach { t ->
                            FinTotalRow(
                                "Retenção ${t.name} (${FinFormat.pct(t.pct.raw)}%)${if (t.applied) "" else " — não aplicada"}",
                                if (t.applied) t.value.raw else "0", negative = t.applied,
                            )
                        }
                        if (p.taxes.simplesNacional == true) FinNote("Isento de retenções (Simples Nacional)")
                        FinTotalRow("Valor líquido", p.net, bold = true)
                    }
                    is LoadState.Failed -> Box(Modifier.fillMaxWidth().heightIn(min = 240.dp)) { ErrorStateView(s.error) { preview.load() } }
                    else -> FinLoadingRow()
                }
            }
        }
    }
}

// MARK: - Faturas emitidas

private sealed class BillBulk {
    data class Paid(val date: LocalDate, val accountId: String?) : BillBulk()
    data object Reopen : BillBulk()
    data object Cancel : BillBulk()
}

@Composable
private fun FinIssuedBills(lookups: FinLookups, chrome: FinChrome) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val access = rememberFinAccess()
    val navigator = LocalNavigator.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val previewer = rememberFilePreviewer()
    var year by remember { mutableIntStateOf(access.today.year) }
    var month by remember { mutableIntStateOf(access.today.monthValue) }
    val status by remember { mutableStateOf("") }
    var q by remember { mutableStateOf("") }
    var selecting by remember { mutableStateOf(false) }
    var selection by remember { mutableStateOf(emptySet<String>()) }
    var bulkPaying by remember { mutableStateOf(false) }
    var confirmReopen by remember { mutableStateOf(false) }
    var confirmCancel by remember { mutableStateOf(false) }
    var paying by remember { mutableStateOf<FinBill?>(null) }
    var files by remember { mutableStateOf<FinFiles?>(null) }
    var running by remember { mutableStateOf(false) }
    val loader = rememberLoader(year, month, status, autoLoad = false) {
        session.finService.bills(month = String.format(java.util.Locale.ROOT, "%04d-%02d", year, month), status = if (status.isEmpty()) emptyList() else listOf(status))
    }

    suspend fun load() {
        loader.load()
        selection = emptySet()
    }
    LaunchedEffect(loader) { load() }

    // Faturas do mês que passam pela busca (cliente ou número).
    val visibleBills = (loader.value?.items ?: emptyList()).filter {
        q.isEmpty() || (it.client?.name ?: "").contains(q, ignoreCase = true) || it.number.toString() == q.trim()
    }
    // Faturas marcadas e visíveis: as ações em lote não alcançam as que a busca esconde.
    val selectedBills = visibleBills.filter { it.id in selection }

    suspend fun markPaid(b: FinBill, date: LocalDate, accountId: String?): Boolean = try {
        session.finService.markBillPaid(b.id, date, accountId)
        toasts.success("Fatura marcada como paga.")
        load()
        true
    } catch (e: CancellationException) {
        throw e
    } catch (e: Throwable) {
        toasts.error(e)
        false
    }

    suspend fun downloadPDFs(layout: String) {
        running = true
        val out = mutableListOf<FinLocalFile>()
        try {
            for (b in selectedBills) {
                try {
                    val file = session.finService.billPDF(b.id, layout, b.number)
                    val local = withContext(Dispatchers.IO) { TemporaryFiles.write(context, file) }
                    out += FinLocalFile(local, file.mimeType)
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Throwable) {
                    toasts.error(e)
                }
            }
        } finally {
            running = false
        }
        if (out.isNotEmpty()) files = FinFiles("Faturas", out)
    }

    suspend fun bulk(action: BillBulk) {
        val rows = when (action) {
            is BillBulk.Paid -> selectedBills.filter { it.isOpen && it.chargeExternalId == null }
            BillBulk.Reopen -> selectedBills.filter { it.status == "PAID" }
            BillBulk.Cancel -> selectedBills.filter { it.isOpen }
        }
        if (rows.isEmpty()) {
            toasts.error("Nenhuma das faturas selecionadas aceita esta ação.")
            return
        }
        running = true
        var ok = 0
        var firstError: Throwable? = null
        try {
            for (b in rows) {
                try {
                    when (action) {
                        is BillBulk.Paid -> session.finService.markBillPaid(b.id, action.date, action.accountId)
                        BillBulk.Reopen -> session.finService.reopenBill(b.id)
                        BillBulk.Cancel -> session.finService.cancelBill(b.id)
                    }
                    ok += 1
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Throwable) {
                    if (firstError == null) firstError = e
                }
            }
        } finally {
            running = false
        }
        if (ok == rows.size) {
            toasts.success(if (ok == 1) "1 fatura processada." else "$ok faturas processadas.")
        } else {
            toasts.error("$ok de ${rows.size} faturas processadas. ${(firstError as? ApiError)?.userMessage ?: ""}")
        }
        selecting = false
        load()
    }

    fun rowMenu(b: FinBill): List<MenuItem> = buildList {
        add(MenuItem("Imprimir agrupada", icon = "printer") { scope.launch { previewer.open { session.finService.billPDF(b.id, "grouped", b.number) } } })
        add(MenuItem("Imprimir separada", icon = "printer") { scope.launch { previewer.open { session.finService.billPDF(b.id, "separated", b.number) } } })
        if (access.canWrite && b.isOpen && b.chargeExternalId == null) {
            add(MenuItem("Marcar como paga", icon = OrvyaIcon.complete) { paying = b })
        }
    }

    HideTabBar(selecting)
    FinPage(
        chrome,
        actions = {
            if (selecting) {
                TopBarTextButton("OK", Modifier.testTag("financial.faturas.selecaoFim")) {
                    selecting = false
                    selection = emptySet()
                }
            } else if (visibleBills.isNotEmpty()) {
                TopBarIconButton(OrvyaIcon.select, "Selecionar", Modifier.testTag("financial.faturas.selecionar")) { selecting = true }
            }
        },
        search = ScreenSearch(q, { q = it }, "Buscar faturas"),
        bottomBar = if (selecting) {
            {
                // "Selecionar todas" pega só as faturas visíveis: com a busca, as escondidas não entram nas ações em lote.
                val visible = visibleBills.map { it.id }.toSet()
                val allSelected = visible.isNotEmpty() && selection.containsAll(visible)
                FinSelectionBar(
                    selectTitle = if (allSelected) "Limpar seleção" else "Selecionar todas",
                    selectEnabled = visible.isNotEmpty(),
                    onSelect = { selection = if (allSelected) emptySet() else visible },
                    actionsTitle = "Ações (${selectedBills.size})",
                    actionsEnabled = selectedBills.isNotEmpty() && !running,
                    actions = buildList {
                        add(MenuItem("Baixar faturas agrupadas", icon = "arrow.down.doc") { scope.launch { downloadPDFs("grouped") } })
                        add(MenuItem("Baixar faturas separadas", icon = "arrow.down.doc") { scope.launch { downloadPDFs("separated") } })
                        if (access.canWrite) {
                            add(MenuItem("Marcar como pagas", icon = OrvyaIcon.complete) { bulkPaying = true })
                            add(MenuItem("Desfazer pagamentos", icon = OrvyaIcon.reopen) { confirmReopen = true })
                            add(MenuItem("Cancelar faturas", icon = "xmark", destructive = true) { confirmCancel = true })
                        }
                    },
                )
            }
        } else {
            null
        },
    ) {
        RefreshBox(onRefresh = { load() }) {
            LazyColumn(Modifier.fillMaxSize().background(Orvya.colors.canvas).testTag("financial.faturas")) {
                item(key = "month") {
                    FinMonthNav(year, month) { y, m ->
                        year = y
                        month = m
                    }
                    loader.value?.let { t ->
                        Text(
                            "${FinFormat.count(t.count, "fatura", "faturas")} · ${BR.money(t.totals.net)} líquido · ${BR.money(t.totals.paid)} pago",
                            style = Orvya.type.footnote, color = Orvya.colors.graphite,
                            modifier = Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 6.dp),
                        )
                    }
                    RowDivider()
                }
                when (val s = loader.state) {
                    is LoadState.Loaded -> {
                        if (visibleBills.isEmpty()) {
                            // Com a busca ou a situação, o vazio é "nenhuma encontrada", e não "nenhuma emitida no mês".
                            val filtered = q.isNotEmpty() || status.isNotEmpty()
                            item(key = "empty") {
                                EmptyStateView(
                                    if (filtered) "Nenhuma fatura encontrada" else "Nenhuma fatura emitida neste mês",
                                    if (filtered) "Ajuste a busca ou a situação." else "Gere faturas a partir da aba A faturar.", "doc.text",
                                )
                            }
                        }
                        items(visibleBills, key = { it.id }) { b ->
                            FinSelectableRow(
                                selecting = selecting,
                                selected = b.id in selection,
                                onToggle = { selection = if (b.id in selection) selection - b.id else selection + b.id },
                                actions = rowMenu(b),
                                onClick = { navigator.push { FinBillDetailScreen(b.id, lookups) { scope.launch { load() } } } },
                            ) { FinBillRow(b) }
                            RowDivider()
                        }
                    }
                    is LoadState.Failed -> item(key = "error") { ErrorStateView(s.error) { load() } }
                    else -> item(key = "loading") { FinLoadingRow() }
                }
            }
        }
        FilePreviewOverlay(previewer)
    }

    OrvyaSheet(item = files, onDismiss = { files = null }) { FinFilesScreen(it) }
    OrvyaSheet(item = paying, onDismiss = { paying = null }) { b ->
        FinSettleScreen("Marcar como paga", "Confirmar pagamento", b.entry?.accountId, lookups.activeAccounts) { date, accountId -> markPaid(b, date, accountId) }
    }
    OrvyaSheet(visible = bulkPaying, onDismiss = { bulkPaying = false }) {
        FinSettleScreen("Marcar como pagas", "Confirmar pagamentos", null, lookups.activeAccounts) { date, accountId ->
            scope.launch { bulk(BillBulk.Paid(date, accountId)) }
            true
        }
    }
    OrvyaDialog(
        visible = confirmReopen, onDismiss = { confirmReopen = false }, title = "Desfazer pagamentos?",
        message = "As faturas voltarão a ficar em aberto. Pagamentos no provedor precisam ser tratados no fluxo de estorno.",
        buttons = listOf(DialogButton("Desfazer pagamentos") { scope.launch { bulk(BillBulk.Reopen) } }, DialogButton("Cancelar", DialogRole.CANCEL)),
    )
    OrvyaDialog(
        visible = confirmCancel, onDismiss = { confirmCancel = false }, title = "Cancelar faturas?",
        message = "Os itens voltarão para A faturar e os lançamentos a receber serão excluídos. Os números das faturas não serão reutilizados.",
        buttons = listOf(
            DialogButton("Cancelar faturas", DialogRole.DESTRUCTIVE) { scope.launch { bulk(BillBulk.Cancel) } },
            DialogButton("Voltar", DialogRole.CANCEL),
        ),
    )
}

@Composable
private fun RowScope.FinBillRow(bill: FinBill) {
    val c = Orvya.colors
    val dates = "Vencimento " + BR.date(bill.dueDate) + (bill.paidAt?.let { " · pago em " + BR.date(it) } ?: "")
    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text("Nº ${bill.number} · ${bill.client?.name ?: ""}", style = Orvya.type.body.w(FontWeight.Medium), color = c.ink, maxLines = 2, overflow = TextOverflow.Ellipsis)
        Text(dates, style = Orvya.type.caption, color = c.graphite)
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            StatusBadge(bill.label, FinTone.bill(bill.status))
            bill.chargeStatus?.let { StatusBadge("Cobrança: ${FinChargeLabels.status(it)}", StatusTone.INFO) }
        }
    }
    Spacer(Modifier.width(8.dp))
    Column(horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Text(BR.money(bill.netValue), style = Orvya.type.body.w(FontWeight.SemiBold).monospacedDigits(), color = c.ink)
        if (BR.decimal(bill.netValue).compareTo(BR.decimal(bill.grossValue)) != 0) {
            Text("bruto ${BR.money(bill.grossValue)}", style = Orvya.type.caption2, color = c.graphite)
        }
    }
}

/** Linha de item da fatura (honorário ou despesa). */
internal data class FinBillItemRow(val id: String, val type: String, val date: String, val description: String, val matter: String, val value: String?) {
    companion object {
        fun rows(b: FinBill): List<FinBillItemRow> =
            (b.honoraries ?: emptyList()).map { FinBillItemRow(it.id, "Honorário", BR.date(it.dueDate), it.description, it.matter?.label ?: "", it.value) } +
                (b.expenses ?: emptyList()).map { FinBillItemRow(it.id, "Despesa", BR.date(it.date), it.description, it.matter?.label ?: "", it.value) }
    }
}

/** Detalhe da fatura: itens, retenções, cobrança e ações (pagar, desfazer, cancelar, emitir boleto/Pix, PDF). */
@Composable
internal fun FinBillDetailScreen(billId: String, lookups: FinLookups, onChange: () -> Unit = {}) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val access = rememberFinAccess()
    val scope = rememberCoroutineScope()
    val previewer = rememberFilePreviewer()
    val loader = rememberLoader(billId) { session.finService.bill(billId) }
    var paying by remember { mutableStateOf(false) }
    var confirmCancel by remember { mutableStateOf(false) }
    var confirmReopen by remember { mutableStateOf(false) }
    var emitted by remember { mutableStateOf<FinChargeResult?>(null) }
    var running by remember { mutableStateOf(false) }

    fun printPDF(layout: String) {
        val number = loader.value?.number
        scope.launch { previewer.open { session.finService.billPDF(billId, layout, number) } }
    }

    suspend fun act(path: String, call: suspend () -> FinBill): Boolean {
        running = true
        return try {
            loader.set(call())
            toasts.success(
                when (path) {
                    "mark-paid" -> "Fatura marcada como paga."
                    "cancel" -> "Fatura cancelada. Os itens voltaram para \"A faturar\"."
                    else -> "Pagamento desfeito."
                },
            )
            onChange()
            true
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            toasts.error(e)
            false
        } finally {
            running = false
        }
    }

    suspend fun emit() {
        running = true
        try {
            emitted = session.finService.chargeBill(billId, "UNDEFINED")
            toasts.success("Cobrança emitida.")
            loader.load()
            onChange()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            toasts.error(e)
        } finally {
            running = false
        }
    }

    val bill = loader.value
    OrvyaScreen(
        title = bill?.let { "Fatura nº ${it.number}" } ?: "Fatura",
        actions = {
            if (bill != null) {
                TopBarMenuButton(
                    "printer", "Imprimir",
                    listOf(MenuItem("Agrupada") { printPDF("grouped") }, MenuItem("Separada") { printPDF("separated") }),
                    Modifier.testTag("financial.imprimir"),
                )
            }
        },
    ) {
        LoaderView(loader, Modifier.testTag("financial.fatura.detalhe")) { b ->
            OrvyaForm {
                FormSection {
                    LabeledContentRow("Situação") { StatusBadge(b.label, FinTone.bill(b.status)) }
                    InfoRow("Cliente", b.client?.name)
                    InfoRow("Emissão", BR.date(b.issueDate))
                    InfoRow("Vencimento", BR.date(b.dueDate))
                    InfoRow("Pagamento", b.paidAt?.let { BR.date(it) } ?: "—")
                    InfoRow("Conta", b.entry?.account?.name ?: lookups.account(b.entry?.accountId)?.name ?: "—")
                }
                FormSection("Itens da fatura") {
                    val items = FinBillItemRow.rows(b)
                    if (items.isEmpty()) FinNote("Os itens desta fatura foram devolvidos para A faturar")
                    items.forEach { it ->
                        FormRow {
                            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                Text(it.description, style = Orvya.type.body, color = Orvya.colors.ink)
                                Text(listOf(it.type, it.date, it.matter).filter { s -> s.isNotEmpty() }.joinToString(" · "), style = Orvya.type.caption, color = Orvya.colors.graphite)
                            }
                            Spacer(Modifier.width(8.dp))
                            Text(BR.money(it.value), style = Orvya.type.body.monospacedDigits(), color = Orvya.colors.ink)
                        }
                    }
                }
                FormSection("Totais") {
                    FinTotalRow("Valor bruto", b.grossValue, bold = true)
                    (b.taxes?.items ?: emptyList()).filter { it.applied }.forEach { t ->
                        FinTotalRow("Retenção ${t.name} (${FinFormat.pct(t.pct.raw)}%)", t.value.raw, negative = true)
                    }
                    if (b.taxes?.simplesNacional == true) FinNote("Sem retenções (Simples Nacional)")
                    FinTotalRow("Valor líquido", b.netValue, bold = true)
                }
                b.notes?.takeIf { it.isNotEmpty() }?.let { FormSection("Observações") { FinNote(it, Orvya.colors.ink) } }
                b.charge?.let { FinChargeInfoSection(it) }
                val acc = b.entry?.account
                if (b.isOpen && b.charge == null && acc != null && acc.chargeEnabled != true) {
                    FormSection { FinNote("Credencie a conta \"${acc.name}\" em Configurações › Contas para emitir boleto/Pix.") }
                }
                if (access.canWrite) {
                    FormSection {
                        if (b.isOpen) {
                            FormButton("Marcar como paga", Modifier.testTag("financial.fatura.pagar"), icon = OrvyaIcon.complete) { paying = true }
                            if (b.charge == null) {
                                FormButton("Emitir boleto/Pix", Modifier.testTag("financial.fatura.boleto"), icon = "qrcode", enabled = !running) { scope.launch { emit() } }
                            }
                        }
                        if (b.status == "PAID") FormButton("Desfazer pagamento", icon = OrvyaIcon.reopen) { confirmReopen = true }
                        if (b.isOpen) {
                            FormButton("Cancelar fatura", Modifier.testTag("financial.fatura.cancelar"), destructive = true, icon = "xmark") { confirmCancel = true }
                        }
                    }
                }
            }
        }
        FilePreviewOverlay(previewer)
    }

    OrvyaSheet(visible = paying && bill != null, onDismiss = { paying = false }) {
        bill?.let { b ->
            FinSettleScreen("Marcar como paga", "Confirmar pagamento", b.entry?.accountId, lookups.activeAccounts) { date, accountId ->
                act("mark-paid") { session.finService.markBillPaid(billId, date, accountId) }
            }
        }
    }
    OrvyaSheet(item = emitted, onDismiss = { emitted = null }) { FinChargeResultScreen(it) }
    OrvyaDialog(
        visible = confirmCancel, onDismiss = { confirmCancel = false },
        title = bill?.let { "Cancelar a fatura nº ${it.number}?" } ?: "Cancelar a fatura?",
        message = "Os itens voltam para \"A faturar\" e o lançamento a receber é excluído. O número não será reutilizado.",
        buttons = listOf(
            DialogButton("Cancelar fatura", DialogRole.DESTRUCTIVE) { scope.launch { act("cancel") { session.finService.cancelBill(billId) } } },
            DialogButton("Voltar", DialogRole.CANCEL),
        ),
    )
    OrvyaDialog(
        visible = confirmReopen, onDismiss = { confirmReopen = false },
        title = bill?.let { "Desfazer pagamento da fatura nº ${it.number}?" } ?: "Desfazer pagamento?",
        message = "A fatura voltará a ficar em aberto. Pagamentos no provedor precisam ser tratados no fluxo de estorno.",
        buttons = listOf(
            DialogButton("Desfazer pagamento") { scope.launch { act("reopen") { session.finService.reopenBill(billId) } } },
            DialogButton("Cancelar", DialogRole.CANCEL),
        ),
    )
}
