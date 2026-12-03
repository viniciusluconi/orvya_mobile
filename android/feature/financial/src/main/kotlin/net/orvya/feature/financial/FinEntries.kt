package net.orvya.feature.financial

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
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
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import java.math.BigDecimal
import java.time.LocalDate
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.HideTabBar
import net.orvya.core.nav.LocalNavigator
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.PreventSheetDismiss
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.nav.ScreenSearch
import net.orvya.core.nav.TopBarMenuButton
import net.orvya.core.nav.TopBarTextButton
import net.orvya.core.nav.rememberDismiss
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.StatusTone
import net.orvya.core.theme.monospacedDigits
import net.orvya.core.theme.w
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.DialogButton
import net.orvya.core.ui.DialogRole
import net.orvya.core.ui.EmptyStateView
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.FormDateField
import net.orvya.core.ui.FormPicker
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.MenuButton
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.OrvyaDialog
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.OrvyaIcon
import net.orvya.core.ui.PillButton
import net.orvya.core.ui.RefreshBox
import net.orvya.core.ui.RowDivider
import net.orvya.core.ui.SectionHeader
import net.orvya.core.ui.StateMessageView
import net.orvya.core.ui.StatusBadge
import net.orvya.core.ui.sfIcon
import net.orvya.feature.financial.data.FinAccount
import net.orvya.feature.financial.data.FinChargeLabels
import net.orvya.feature.financial.data.FinChargeResult
import net.orvya.feature.financial.data.FinEntriesTotals
import net.orvya.feature.financial.data.FinEntry
import net.orvya.feature.financial.data.FinEntryFilters
import net.orvya.feature.financial.data.FinOption
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.Page

/** Filtros da lista de lançamentos (mês, conta, categoria, centro de custo, tipo e situação). */
internal data class FinEntryListFilters(
    val year: Int,
    val month: Int,
    val q: String = "",
    val accountId: String = "",
    val categoryId: String = "",
    val costCenterId: String = "",
    val direction: String = "",
    val status: String = "",
) {
    val activeCount: Int get() = listOf(accountId, categoryId, costCenterId, direction, status).count { it.isNotEmpty() }

    val api: FinEntryFilters
        get() {
            val (from, to) = FinEntryFilters.month(year, month)
            return FinEntryFilters(
                q = q, from = from, to = to,
                accountIds = if (accountId.isEmpty()) emptyList() else listOf(accountId),
                categoryIds = if (categoryId.isEmpty()) emptyList() else listOf(categoryId),
                costCenterIds = if (costCenterId.isEmpty()) emptyList() else listOf(costCenterId),
                direction = direction.ifEmpty { null }, status = status.ifEmpty { null },
            )
        }

    companion object {
        val statuses = listOf(
            FinOption("", "Todas as situações"), FinOption("pending", "A receber / a pagar"),
            FinOption("overdue", "Vencidas"), FinOption("settled", "Recebidas / pagas"),
        )
    }
}

/** O que o menu "Adicionar" abre. */
internal enum class FinAddKind { INCOME, EXPENSE, TRANSFER, HONORARY, HONORARY_SUCCESS, BILLING_EXPENSE }

private sealed class EntryBulk {
    data class Settle(val date: LocalDate, val accountId: String?) : EntryBulk()
    data object Unsettle : EntryBulk()
    data object Delete : EntryBulk()
}

/** Lançamentos: saldo, totais do mês, busca, lista por cursor, baixa, exclusão e ações em lote. */
@Composable
internal fun FinEntriesSection(lookups: FinLookups, chrome: FinChrome) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val access = rememberFinAccess()
    val scope = rememberCoroutineScope()
    val navigator = LocalNavigator.current
    var filters by remember { mutableStateOf(access.today.let { FinEntryListFilters(it.year, it.monthValue) }) }
    val list = remember { FinCursorList<FinEntry, FinEntriesTotals> { it.id } }
    var hasAny by remember { mutableStateOf<Boolean?>(null) }
    var adding by remember { mutableStateOf<FinAddKind?>(null) }
    var editing by remember { mutableStateOf<FinEntry?>(null) }
    var settling by remember { mutableStateOf<FinEntry?>(null) }
    var deleting by remember { mutableStateOf<FinEntry?>(null) }
    var unsettling by remember { mutableStateOf<FinEntry?>(null) }
    var charge by remember { mutableStateOf<FinChargeResult?>(null) }
    var selecting by remember { mutableStateOf(false) }
    var selection by remember { mutableStateOf(emptySet<String>()) }
    var selectingAll by remember { mutableStateOf(false) }
    var allRows by remember { mutableStateOf(emptyList<FinEntry>()) }
    var bulkSettle by remember { mutableStateOf(false) }
    var bulkUnsettle by remember { mutableStateOf(false) }
    var bulkDelete by remember { mutableStateOf(false) }
    var bulkRunning by remember { mutableStateOf(false) }

    suspend fun reload() {
        val svc = session.finService
        val f = filters.api
        list.fetch = { cursor ->
            val p = svc.entries(f, cursor, 50)
            Page(p.items, p.nextCursor, p.total) to p.totals
        }
        if (hasAny != true) {
            // Recalcula enquanto o escritório não tem lançamentos: o primeiro pode ter sido criado em outro mês.
            hasAny = try {
                (svc.entries(limit = 1).total ?: 1) > 0
            } catch (e: CancellationException) {
                throw e
            } catch (_: Throwable) {
                true
            }
        }
        selection = emptySet()
        allRows = emptyList()
        list.reload()
    }

    LaunchedEffect(filters) {
        if (filters.q.isNotEmpty()) delay(300)
        reload()
    }

    fun askDelete(e: FinEntry) {
        if (e.billId != null) {
            toasts.error("Este lançamento foi gerado por uma fatura. Cancele a fatura em Faturas.")
            return
        }
        deleting = e
    }

    suspend fun settle(e: FinEntry, date: LocalDate, accountId: String?): Boolean = try {
        list.replace(session.finService.settleEntry(e.id, date, accountId))
        toasts.success("Baixa registrada.")
        lookups.reloadAccounts(session)
        list.reload()
        true
    } catch (ex: CancellationException) {
        throw ex
    } catch (ex: Throwable) {
        toasts.error(ex)
        false
    }

    suspend fun unsettle(e: FinEntry) {
        try {
            list.replace(session.finService.unsettleEntry(e.id))
            toasts.success("Baixa desfeita.")
            lookups.reloadAccounts(session)
            list.reload()
        } catch (ex: CancellationException) {
            throw ex
        } catch (ex: Throwable) {
            toasts.error(ex)
        }
    }

    suspend fun remove(e: FinEntry, deleteScope: String) {
        try {
            session.finService.deleteEntry(e.id, deleteScope)
            list.remove(e.id)
            toasts.success("O lançamento foi excluído.")
            lookups.reloadAccounts(session)
            list.reload()
        } catch (ex: CancellationException) {
            throw ex
        } catch (ex: Throwable) {
            toasts.error(ex)
        }
    }

    suspend fun selectAll() {
        selectingAll = true
        try {
            allRows = session.finService.allEntries(filters.api)
            selection = allRows.map { it.id }.toSet()
        } catch (ex: CancellationException) {
            throw ex
        } catch (ex: Throwable) {
            toasts.error(ex)
        } finally {
            selectingAll = false
        }
    }

    suspend fun runBulk(action: EntryBulk) {
        val known = (allRows + list.items).associateBy { it.id }
        var rows = selection.mapNotNull { known[it] }
        rows = when (action) {
            is EntryBulk.Settle -> rows.filter { it.status != "settled" && it.billId == null && !it.transfer }
            EntryBulk.Unsettle -> rows.filter { it.status == "settled" && it.billId == null && !it.transfer }
            EntryBulk.Delete -> {
                val seen = HashSet<String>()
                rows.filter { it.billId == null }.filter { seen.add(it.transferId ?: it.id) }
            }
        }
        if (rows.isEmpty()) {
            toasts.error("Nenhum dos lançamentos selecionados aceita esta ação.")
            return
        }
        bulkRunning = true
        val svc = session.finService
        var ok = 0
        val failed = mutableListOf<String>()
        var firstError: Throwable? = null
        try {
            rows.forEachIndexed { i, e ->
                toasts.info("Processando ${i + 1} de ${rows.size}…")
                try {
                    when (action) {
                        is EntryBulk.Settle -> svc.settleEntry(e.id, action.date, action.accountId)
                        EntryBulk.Unsettle -> svc.unsettleEntry(e.id)
                        EntryBulk.Delete -> svc.deleteEntry(e.id, "this")
                    }
                    ok += 1
                } catch (ex: CancellationException) {
                    throw ex
                } catch (ex: Throwable) {
                    failed += e.id
                    if (firstError == null) firstError = ex
                }
            }
        } finally {
            bulkRunning = false
        }
        if (failed.isEmpty()) {
            toasts.success(if (ok == 1) "1 lançamento processado." else "$ok lançamentos processados.")
        } else {
            toasts.error("$ok de ${rows.size} processados. ${(firstError as? ApiError)?.userMessage ?: ""}")
        }
        lookups.reloadAccounts(session)
        reload()
        selection = failed.toSet()
        if (failed.isEmpty()) selecting = false
    }

    fun rowMenu(e: FinEntry): List<MenuItem> = buildList {
        e.charge?.let { c -> add(MenuItem("Ver cobrança", icon = "qrcode") { charge = c }) }
        if (access.canWrite) {
            if (!e.transfer) {
                if (e.settled) {
                    add(MenuItem("Desfazer baixa", icon = OrvyaIcon.reopen) { unsettling = e })
                } else {
                    add(MenuItem(if (e.isIn) "Marcar como recebida" else "Marcar como paga", icon = OrvyaIcon.complete) { settling = e })
                }
                add(MenuItem("Editar", icon = OrvyaIcon.edit) { editing = e })
            }
            add(MenuItem("Excluir", icon = OrvyaIcon.delete, destructive = true) { askDelete(e) })
        }
    }

    fun addItems(selectable: Boolean): List<MenuItem> = buildList {
        if (access.honoraries && access.planBilling) add(MenuItem("Honorário") { adding = FinAddKind.HONORARY })
        add(MenuItem("Outras Entradas") { adding = FinAddKind.INCOME })
        add(MenuItem("Saída") { adding = FinAddKind.EXPENSE })
        add(MenuItem("Transferência") { adding = FinAddKind.TRANSFER })
        if (selectable) {
            add(MenuItem("Selecionar", icon = OrvyaIcon.select, dividerBefore = true, testTag = "financial.selecionar") { selecting = true })
        }
    }

    HideTabBar(selecting)
    val total = list.total ?: list.items.size
    FinPage(
        chrome = chrome,
        actions = {
            if (selecting) {
                TopBarTextButton("OK", Modifier.testTag("financial.selecaoFim")) {
                    selecting = false
                    selection = emptySet()
                    allRows = emptyList()
                }
            } else if (access.canWrite) {
                TopBarMenuButton("plus", "Adicionar", addItems(list.items.isNotEmpty()), Modifier.testTag("financial.novo"))
            }
        },
        search = ScreenSearch(filters.q, { filters = filters.copy(q = it) }, "Buscar lançamentos"),
        bottomBar = if (selecting) {
            {
                val allSelected = selection.isNotEmpty() && selection.size >= total
                FinSelectionBar(
                    selectTitle = if (selectingAll) "Carregando…" else if (allSelected) "Limpar seleção" else "Selecionar todos ($total)",
                    selectEnabled = !selectingAll && !bulkRunning,
                    onSelect = {
                        if (allSelected) {
                            selection = emptySet()
                            allRows = emptyList()
                        } else {
                            scope.launch { selectAll() }
                        }
                    },
                    actionsTitle = "Ações (${selection.size})",
                    actionsEnabled = selection.isNotEmpty() && !bulkRunning,
                    actions = listOf(
                        MenuItem("Registrar baixas", icon = OrvyaIcon.complete) { bulkSettle = true },
                        MenuItem("Desfazer baixas", icon = OrvyaIcon.reopen) { bulkUnsettle = true },
                        MenuItem("Excluir lançamentos", icon = OrvyaIcon.delete, destructive = true) { bulkDelete = true },
                    ),
                    actionsTag = "financial.lote",
                )
            }
        } else {
            null
        },
    ) {
        if (hasAny == false && list.items.isEmpty() && filters.q.isEmpty() && filters.activeCount == 0 && list.loadedOnce && list.error == null) {
            StateMessageView("Organize o financeiro do escritório", "Registre entradas, saídas e transferências e acompanhe o fluxo de caixa.", "banknote") {
                if (access.canWrite) {
                    MenuButton(addItems(false), Modifier.testTag("financial.novo")) { open ->
                        PillButton("Adicionar", icon = "plus", compact = true, onClick = open)
                    }
                }
            }
        } else {
            RefreshBox(onRefresh = {
                lookups.load(session, force = true)
                reload()
            }) {
                LazyColumn(Modifier.fillMaxSize().background(Orvya.colors.canvas).testTag("financial.lista")) {
                    item(key = "month") {
                        FinMonthNav(filters.year, filters.month) { y, m -> filters = filters.copy(year = y, month = m) }
                        if (filters.activeCount > 0) {
                            FinChipsRow {
                                lookups.account(filters.accountId)?.name?.let { FinFilterChip(it) { filters = filters.copy(accountId = "") } }
                                lookups.category(filters.categoryId)?.name?.let { FinFilterChip(it) { filters = filters.copy(categoryId = "") } }
                                lookups.costCenters.firstOrNull { it.id == filters.costCenterId }?.name?.let {
                                    FinFilterChip(it) { filters = filters.copy(costCenterId = "") }
                                }
                                if (filters.direction.isNotEmpty()) {
                                    FinFilterChip(if (filters.direction == "IN") "Entradas" else "Saídas") { filters = filters.copy(direction = "") }
                                }
                                FinEntryListFilters.statuses.firstOrNull { it.value == filters.status && it.value.isNotEmpty() }?.let {
                                    FinFilterChip(it.label) { filters = filters.copy(status = "") }
                                }
                            }
                        }
                    }
                    item(key = "kpis") {
                        val accounts = lookups.activeAccounts.filter { filters.accountId.isEmpty() || it.id == filters.accountId }
                        val balance = accounts.fold(BigDecimal.ZERO) { acc, a -> acc + BR.decimal(a.balance) }
                        val forecast = accounts.fold(BigDecimal.ZERO) { acc, a -> acc + BR.decimal(a.forecastBalance) }
                        val t = list.meta
                        fun count(n: Int?) = FinFormat.count(n ?: 0, "lançamento", "lançamentos")
                        FinKpiGrid(
                            listOf(
                                FinKpiData("Saldo", BR.money(balance), "${BR.money(forecast)} previsto", if (balance < BigDecimal.ZERO) StatusTone.DANGER else StatusTone.INFO),
                                FinKpiData(
                                    "Realizado", BR.money(t?.settledBalance), count(t?.settledCount),
                                    if (FinFormat.isNegative(t?.settledBalance)) StatusTone.DANGER else StatusTone.SUCCESS,
                                ),
                                FinKpiData("A receber", BR.money(t?.inPending), count(t?.inPendingCount), StatusTone.WARNING),
                                FinKpiData("A pagar", BR.money(t?.outPending), count(t?.outPendingCount), StatusTone.WARNING),
                            ),
                            Modifier.testTag("financial.totais"),
                        )
                    }
                    when {
                        !list.loadedOnce && list.loading -> item(key = "loading") { FinLoadingRow() }
                        list.error != null && list.items.isEmpty() -> item(key = "error") { ErrorStateView(list.error!!) { reload() } }
                        list.items.isEmpty() -> item(key = "empty") {
                            EmptyStateView("Nenhum lançamento encontrado", "Ajuste o mês ou a busca.", "line.3.horizontal.decrease")
                        }
                        else -> {
                            item(key = "header") { SectionHeader(FinFormat.count(total, "lançamento", "lançamentos")) }
                            items(list.items, key = { it.id }) { e ->
                                Column {
                                    FinSelectableRow(
                                        selecting = selecting,
                                        selected = e.id in selection,
                                        onToggle = { selection = if (e.id in selection) selection - e.id else selection + e.id },
                                        modifier = Modifier.testTag("financial.lancamento"),
                                        actions = rowMenu(e),
                                        onClick = {
                                            navigator.push { FinEntryDetailScreen(e.id, lookups) { scope.launch { reload() } } }
                                        },
                                    ) {
                                        FinEntryRow(e, showAccount = lookups.accounts.size > 1 && filters.accountId.isEmpty())
                                    }
                                    RowDivider()
                                }
                                LaunchedEffect(e.id) { list.loadMore(e) }
                            }
                            if (list.loadingMore) item(key = "more") { FinLoadingRow() }
                        }
                    }
                }
            }
        }
    }

    OrvyaSheet(item = adding, onDismiss = { adding = null }) { kind -> FinAddSheet(kind, lookups) { scope.launch { reload() } } }
    OrvyaSheet(item = editing, onDismiss = { editing = null }) { e ->
        FinEntryFormScreen(e.direction, e, lookups) { scope.launch { reload() } }
    }
    OrvyaSheet(item = settling, onDismiss = { settling = null }) { e ->
        FinSettleScreen(
            if (e.isIn) "Marcar como recebida" else "Marcar como paga",
            if (e.isIn) "Confirmar recebimento" else "Confirmar pagamento",
            e.accountId, lookups.activeAccounts,
        ) { date, accountId -> settle(e, date, accountId) }
    }
    OrvyaSheet(visible = bulkSettle, onDismiss = { bulkSettle = false }) {
        FinSettleScreen("Registrar baixas", "Registrar baixas", null, lookups.activeAccounts) { date, accountId ->
            scope.launch { runBulk(EntryBulk.Settle(date, accountId)) }
            true
        }
    }
    OrvyaSheet(item = charge, onDismiss = { charge = null }) { FinChargeResultScreen(it) }
    FinEntryDeleteDialog(deleting, onDismiss = { deleting = null }) { e, s -> scope.launch { remove(e, s) } }
    OrvyaDialog(
        visible = unsettling != null,
        onDismiss = { unsettling = null },
        title = "Desfazer baixa deste lançamento?",
        message = "O lançamento voltará a ficar em aberto. O saldo da conta será recalculado; esta ação não estorna um pagamento no provedor.",
        buttons = listOf(
            DialogButton("Desfazer baixa") { unsettling?.let { e -> scope.launch { unsettle(e) } } },
            DialogButton("Cancelar", DialogRole.CANCEL),
        ),
    )
    // Como na baixa desfeita de um lançamento só (e nas faturas): confirma antes de reabrir os selecionados.
    OrvyaDialog(
        visible = bulkUnsettle,
        onDismiss = { bulkUnsettle = false },
        title = "Desfazer as baixas dos lançamentos selecionados?",
        message = "Os lançamentos voltarão a ficar em aberto. O saldo das contas será recalculado; esta ação não estorna pagamentos no provedor.",
        buttons = listOf(
            DialogButton("Desfazer baixas") { scope.launch { runBulk(EntryBulk.Unsettle) } },
            DialogButton("Cancelar", DialogRole.CANCEL),
        ),
    )
    OrvyaDialog(
        visible = bulkDelete,
        onDismiss = { bulkDelete = false },
        title = "Excluir os lançamentos selecionados?",
        message = "Somente as ocorrências selecionadas serão excluídas. Em transferências, os dois lançamentos serão excluídos.",
        buttons = listOf(
            DialogButton("Excluir lançamentos", DialogRole.DESTRUCTIVE, "confirm.delete") { scope.launch { runBulk(EntryBulk.Delete) } },
            DialogButton("Cancelar", DialogRole.CANCEL),
        ),
    )
}

/** Formulário aberto pelo menu "Adicionar" (lançamentos e honorários). */
@Composable
internal fun FinAddSheet(kind: FinAddKind, lookups: FinLookups?, onSaved: () -> Unit) {
    when (kind) {
        FinAddKind.INCOME -> lookups?.let { FinEntryFormScreen("IN", null, it) { onSaved() } }
        FinAddKind.EXPENSE -> lookups?.let { FinEntryFormScreen("OUT", null, it) { onSaved() } }
        FinAddKind.TRANSFER -> lookups?.let { FinTransferFormScreen(it, onSaved) }
        FinAddKind.HONORARY -> FinHonoraryFormScreen("FIXED", null, onSaved)
        FinAddKind.HONORARY_SUCCESS -> FinHonoraryFormScreen("SUCCESS_PERCENTAGE", null, onSaved)
        FinAddKind.BILLING_EXPENSE -> FinExpenseFormScreen(null, onSaved)
    }
}

/** Linha do lançamento: vencimento, descrição, contato, categoria, valor e situação. */
@Composable
internal fun RowScope.FinEntryRow(entry: FinEntry, showAccount: Boolean = false) {
    val c = Orvya.colors
    val meta = buildList {
        entry.counterpart?.name?.let { add(it) }
        add(if (entry.transfer) "Transferência" else (entry.category?.name ?: ""))
        entry.bill?.let { add("Fatura nº ${it.number}") }
        entry.documentNumber?.takeIf { it.isNotEmpty() }?.let { add("Doc. $it") }
        entry.costCenter?.name?.let { add(it) }
        if (showAccount) entry.account?.name?.let { add(it) }
    }.filter { it.isNotEmpty() }.joinToString(" · ")
    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            if (entry.transfer) {
                Icon(sfIcon("arrow.left.arrow.right"), contentDescription = "Transferência", tint = c.ink, modifier = Modifier.size(14.dp))
                Spacer(Modifier.width(6.dp))
            }
            if (entry.recurrenceGroupId != null) {
                Icon(sfIcon("repeat"), contentDescription = "Lançamento mensal", tint = c.ink, modifier = Modifier.size(14.dp))
                Spacer(Modifier.width(6.dp))
            }
            Text(entry.description, style = Orvya.type.body.w(FontWeight.Medium), color = c.ink, maxLines = 2, overflow = TextOverflow.Ellipsis)
        }
        Text(meta, style = Orvya.type.caption, color = c.graphite, maxLines = 2, overflow = TextOverflow.Ellipsis)
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            StatusBadge(entry.statusLabel, FinTone.entry(entry.status))
            entry.chargeStatus?.let { StatusBadge("Boleto: ${FinChargeLabels.status(it)}", StatusTone.INFO) }
        }
    }
    Spacer(Modifier.width(8.dp))
    Column(horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(
            FinFormat.signedMoney(entry.value, entry.direction),
            style = Orvya.type.body.w(FontWeight.SemiBold).monospacedDigits(),
            color = if (entry.isIn) c.statusSuccess else c.statusDanger,
        )
        Text(BR.date(entry.dueDate), style = Orvya.type.caption, color = c.graphite)
        val s = entry.settledAt
        if (entry.settled && s != null && s != entry.dueDate) {
            Text("${if (entry.isIn) "Recebida" else "Paga"} em ${BR.date(s)}", style = Orvya.type.caption2, color = c.graphite)
        }
    }
}

/** Baixa (data + conta), como `SettleDialog` do web. */
@Composable
internal fun FinSettleScreen(
    title: String,
    confirmLabel: String,
    defaultAccountId: String?,
    accounts: List<FinAccount>,
    onConfirm: suspend (LocalDate, String?) -> Boolean,
) {
    val access = rememberFinAccess()
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    var date by remember { mutableStateOf(access.today) }
    var accountId by remember { mutableStateOf(defaultAccountId ?: "") }
    var running by remember { mutableStateOf(false) }
    PreventSheetDismiss(running)
    OrvyaScreen(
        title = title,
        bottomBar = {
            BottomAction(confirmLabel, loading = running, testTag = "financial.baixa.confirmar") {
                running = true
                scope.launch {
                    val ok = onConfirm(date, accountId.ifEmpty { null })
                    running = false
                    if (ok) dismiss()
                }
            }
        },
    ) {
        OrvyaForm {
            FormSection {
                FormDateField("Data", date, { d -> if (d != null) date = d }, Modifier.testTag("financial.baixa.data"))
                FormPicker(
                    "Conta",
                    listOf(ChoiceOption("", "Manter a conta do lançamento")) + accounts.map { ChoiceOption(it.id, it.name) },
                    accountId,
                    { accountId = it },
                )
            }
        }
    }
}

/** Exclusão de lançamento: confirmação simples ou escolha do escopo na série mensal (`DeleteScopeDialog`). */
@Composable
internal fun FinEntryDeleteDialog(entry: FinEntry?, onDismiss: () -> Unit, perform: (FinEntry, String) -> Unit) {
    val e = entry ?: return
    val series = e.isRecurringSeries
    val title = when {
        series -> "Excluir lançamento recorrente"
        e.transfer -> "Deseja excluir esta transferência?"
        else -> "Deseja excluir este lançamento?"
    }
    val message = when {
        series -> "Este lançamento faz parte de uma série mensal. O que deseja excluir?"
        e.transfer -> "Os dois lançamentos da transferência (saída e entrada) serão excluídos."
        else -> e.description
    }
    val buttons = if (series) {
        listOf(
            DialogButton("Somente este lançamento", DialogRole.DESTRUCTIVE, "confirm.delete") { perform(e, "this") },
            DialogButton("Este e os próximos em aberto (encerra a série)", DialogRole.DESTRUCTIVE) { perform(e, "following") },
            DialogButton("Cancelar", DialogRole.CANCEL),
        )
    } else {
        listOf(
            DialogButton("Excluir", DialogRole.DESTRUCTIVE, "confirm.delete") { perform(e, "this") },
            DialogButton("Cancelar", DialogRole.CANCEL),
        )
    }
    OrvyaDialog(true, onDismiss, title, message, buttons)
}
