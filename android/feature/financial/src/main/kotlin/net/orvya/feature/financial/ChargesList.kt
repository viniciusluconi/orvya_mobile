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
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import java.util.UUID
import kotlin.math.roundToInt
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import net.orvya.core.files.FilePreviewOverlay
import net.orvya.core.files.TemporaryFiles
import net.orvya.core.files.openUrl
import net.orvya.core.files.rememberFilePreviewer
import net.orvya.core.nav.HideTabBar
import net.orvya.core.nav.LocalNavigator
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.nav.ScreenSearch
import net.orvya.core.nav.TopBarIconButton
import net.orvya.core.nav.TopBarMenuButton
import net.orvya.core.nav.TopBarTextButton
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.state.LoadState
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
import net.orvya.core.ui.FormPicker
import net.orvya.core.ui.LoadingStateView
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.OrvyaDialog
import net.orvya.core.ui.OrvyaIcon
import net.orvya.core.ui.PillButton
import net.orvya.core.ui.RefreshBox
import net.orvya.core.ui.RowDivider
import net.orvya.core.ui.SectionHeader
import net.orvya.core.ui.StateMessageView
import net.orvya.core.ui.StatusBadge
import net.orvya.feature.financial.data.FinChargeBulkResult
import net.orvya.feature.financial.data.FinChargeCapabilities
import net.orvya.feature.financial.data.FinChargeFilters
import net.orvya.feature.financial.data.FinChargeLabels
import net.orvya.feature.financial.data.FinChargePeriod
import net.orvya.feature.financial.data.FinChargeProvider
import net.orvya.feature.financial.data.FinChargeRow
import net.orvya.feature.financial.data.FinChargeSync
import net.orvya.kit.BR

/** Item de revisão em lote (editar, nota fiscal, replicar carnê, vincular a lançamento), uma cobrança por vez. */
internal class FinChargeReview(val mode: Mode, val row: FinChargeRow, val label: String) {
    enum class Mode { EDIT, INVOICE, REPLICATE, LINK }

    val id: String = UUID.randomUUID().toString()
}

/** Filtros da listagem de cobranças. */
internal data class FinChargeListFilters(
    val status: String = "",
    val billingType: String = "",
    val period: FinChargePeriod = FinChargePeriod.ALL,
    val source: String = "",
) {
    val activeCount: Int get() = listOf(status, billingType, if (period == FinChargePeriod.ALL) "" else "x", source).count { it.isNotEmpty() }
}

/**
 * Cobranças do escritório aos seus clientes: conta credenciada, situação (recebidas, confirmadas, aguardando, vencidas),
 * listagem paginada com busca, ordenação, ações por cobrança e em lote, emissão e exportação.
 */
@Composable
internal fun ChargesListScreen() {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val access = rememberFinAccess()
    val navigator = LocalNavigator.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val previewer = rememberFilePreviewer()
    val accounts = rememberLoader(session.contextVersion, autoLoad = false) { session.finService.accounts() }
    val lookups = remember(session.contextVersion) { FinLookups() }
    var accountId by remember { mutableStateOf("") }
    var provider by remember { mutableStateOf<FinChargeProvider?>(null) }
    var summaryPeriod by remember { mutableStateOf(FinChargePeriod.THIS_MONTH) }
    var filters by remember { mutableStateOf(FinChargeListFilters()) }
    var q by remember { mutableStateOf("") }
    var sort by remember { mutableStateOf("created") }
    var ascending by remember { mutableStateOf(false) }
    var userSorted by remember { mutableStateOf(false) }
    var rows by remember { mutableStateOf(emptyList<FinChargeRow>()) }
    var page by remember { mutableIntStateOf(1) }
    var total by remember { mutableIntStateOf(0) }
    var totalValue by remember { mutableStateOf("0") }
    var existing by remember { mutableIntStateOf(0) }
    var hasMore by remember { mutableStateOf(false) }
    var loading by remember { mutableStateOf(false) }
    var loadingMore by remember { mutableStateOf(false) }
    var listError by remember { mutableStateOf<Throwable?>(null) }
    var loadedOnce by remember { mutableStateOf(false) }
    var fresh by remember { mutableStateOf(false) }
    var sync by remember { mutableStateOf<FinChargeSync?>(null) }
    var syncing by remember { mutableStateOf(false) }
    var creating by remember { mutableStateOf(false) }
    var template by remember { mutableStateOf<FinChargeTemplate?>(null) }
    var selecting by remember { mutableStateOf(false) }
    var selection by remember { mutableStateOf(emptySet<String>()) }
    var selectedRows by remember { mutableStateOf(emptyMap<String, FinChargeRow>()) }
    var selectingAll by remember { mutableStateOf(false) }
    var removing by remember { mutableStateOf(emptyList<FinChargeRow>()) }
    var bulkAction by remember { mutableStateOf<FinChargeBulkAction?>(null) }
    var reviewQueue by remember { mutableStateOf(emptyList<FinChargeReview>()) }
    var review by remember { mutableStateOf<FinChargeReview?>(null) }
    var files by remember { mutableStateOf<FinFiles?>(null) }

    val credentialed = (accounts.value ?: emptyList()).filter { it.isChargeAccount }
    val account = credentialed.firstOrNull { it.id == accountId }
    val efi = provider?.provider == "EFI" || account?.chargeProvider == "EFI"
    val summary = rememberLoader(accountId, summaryPeriod, autoLoad = false) {
        val r = summaryPeriod.range(access.today)
        session.finCharges.summary(accountId, FinChargeFilters(from = r.first, to = r.second, fresh = fresh))
    }
    val caps = provider?.capabilities ?: summary.value?.capabilities ?: FinChargeCapabilities.full
    val contactLinks = provider?.contactLinks == true

    fun apiFilters(): FinChargeFilters {
        val r = filters.period.range(access.today)
        return FinChargeFilters(
            r.first, r.second, filters.status.ifEmpty { null }, filters.billingType.ifEmpty { null },
            if (efi && filters.source.isNotEmpty()) filters.source else null, q, sort, ascending, fresh,
        )
    }

    suspend fun loadSummary() {
        if (accountId.isEmpty()) return
        summary.load()
    }

    suspend fun reloadList() {
        loading = true
        val f = apiFilters()
        fresh = false
        try {
            val p = session.finCharges.list(accountId, f, 1, 30)
            rows = p.items
            page = 1
            total = p.total
            totalValue = p.totalValue
            existing = p.existing
            hasMore = p.hasMore
            listError = null
            loadedOnce = true
        } catch (e: net.orvya.kit.ApiError.Cancelled) {
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            listError = e
            loadedOnce = true
        } finally {
            loading = false
        }
    }

    suspend fun reloadAll() {
        loadSummary()
        reloadList()
    }

    suspend fun loadMore() {
        if (!hasMore || loadingMore) return
        loadingMore = true
        try {
            val p = session.finCharges.list(accountId, apiFilters().copy(fresh = false), page + 1, 30)
            page += 1
            val known = rows.map { it.id }.toHashSet()
            rows = rows + p.items.filter { it.id !in known }
            hasMore = p.hasMore
        } catch (e: CancellationException) {
            throw e
        } catch (_: Throwable) {
            hasMore = false
        } finally {
            loadingMore = false
        }
    }

    suspend fun loadAccounts() {
        accounts.load()
        val list = (accounts.value ?: emptyList()).filter { it.isChargeAccount }
        if (accountId.isEmpty() || list.none { it.id == accountId }) {
            accountId = (list.firstOrNull { it.isDefault } ?: list.firstOrNull())?.id ?: ""
        }
        lookups.load(session)
    }

    suspend fun accountChanged() {
        if (accountId.isEmpty()) return
        selection = emptySet()
        selecting = false
        provider = try {
            session.finCharges.provider(accountId)
        } catch (e: CancellationException) {
            throw e
        } catch (_: Throwable) {
            null
        }
        if (provider?.listSorts?.contains("created") != true && !userSorted) sort = "dueDate"
        val isEfi = provider?.provider == "EFI" || account?.chargeProvider == "EFI"
        sync = if (isEfi) {
            try {
                session.finCharges.syncStatus(accountId)
            } catch (e: CancellationException) {
                throw e
            } catch (_: Throwable) {
                null
            }
        } else {
            null
        }
    }

    suspend fun selectAll() {
        selectingAll = true
        try {
            val all = session.finCharges.listAll(accountId, apiFilters().copy(fresh = false))
            selectedRows = all.associateBy { it.id }
            selection = all.map { it.id }.toSet()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            toasts.error(e)
        } finally {
            selectingAll = false
        }
    }

    suspend fun remove(items: List<FinChargeRow>) {
        val targets = items.filter { it.isRemovable }
        if (targets.isEmpty()) {
            toasts.error("Somente cobranças aguardando pagamento ou vencidas podem ser removidas.")
            return
        }
        var removed = 0
        val failed = mutableListOf<FinChargeBulkResult.Failure>()
        try {
            if (targets.size == 1) {
                session.finCharges.remove(targets[0].id, accountId)
                removed = 1
            } else {
                var start = 0
                while (start < targets.size) {
                    val batch = targets.subList(start, minOf(start + 50, targets.size)).map { it.id }
                    toasts.info("Removendo ${targets.size} cobranças… $start de ${targets.size}")
                    val r = session.finCharges.removeMany(accountId, batch)
                    removed += r.removed
                    failed += r.failed
                    start += 50
                }
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            toasts.error(e)
            reloadAll()
            return
        }
        if (failed.isEmpty()) {
            toasts.success(if (removed == 1) "Cobrança removida." else "$removed cobranças removidas.")
        } else {
            toasts.error("$removed removida(s); ${failed.size} não puderam ser removidas. ${failed[0].message}")
        }
        selection = failed.map { it.id }.toSet()
        if (failed.isEmpty()) selecting = false
        reloadAll()
    }

    suspend fun boletos(items: List<FinChargeRow>) {
        val printable = items.filter { it.isPrintable }
        if (printable.isEmpty()) {
            toasts.error("Nenhuma das cobranças selecionadas possui boleto em aberto.")
            return
        }
        val ids = printable.map { it.id }
        if (ids.size <= 50) {
            previewer.open { session.finCharges.boletos(accountId, ids) }
            return
        }
        val out = mutableListOf<FinLocalFile>()
        var start = 0
        while (start < ids.size) {
            toasts.info("Baixando os boletos de ${ids.size} cobranças… $start de ${ids.size}")
            val chunk = ids.subList(start, minOf(start + 50, ids.size))
            try {
                val file = session.finCharges.boletos(accountId, chunk)
                val local = withContext(Dispatchers.IO) { TemporaryFiles.write(context, file) }
                out += FinLocalFile(local, file.mimeType)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Throwable) {
                toasts.error(e)
            }
            start += 50
        }
        if (out.isNotEmpty()) files = FinFiles("Boletos", out)
    }

    suspend fun runSync() {
        syncing = true
        try {
            val r = session.finCharges.sync(accountId)
            sync = r
            val w = r.written ?: 0
            toasts.success(if (w > 0) "Sincronizado: $w ${if (w == 1) "cobrança atualizada" else "cobranças atualizadas"}." else "Sincronizado: nenhuma mudança na Efí.")
            reloadAll()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            toasts.error(e)
        } finally {
            syncing = false
        }
    }

    val chosen = selection.mapNotNull { id -> selectedRows[id] ?: rows.firstOrNull { it.id == id } }

    fun linkable(r: FinChargeRow) =
        r.source == "PROVIDER" && r.installment == null && !r.isCarnet && (r.isRemovable || r.group == "RECEIVED" || r.group == "CONFIRMED")

    fun startReview(mode: FinChargeReview.Mode, items: List<FinChargeRow>) {
        if (items.isEmpty()) {
            toasts.error("Nenhuma das cobranças selecionadas aceita esta ação.")
            return
        }
        if (items.size < selection.size && items.size > 1) {
            toasts.info("${selection.size - items.size} cobrança(s) não aceita(m) esta ação e continuará(ão) selecionada(s).")
        }
        val queue = items.mapIndexed { i, r -> FinChargeReview(mode, r, "${i + 1} de ${items.size} — ${r.customerName}") }
        reviewQueue = queue.drop(1)
        review = queue.first()
    }

    fun nextReview() {
        if (reviewQueue.isEmpty()) {
            review = null
            scope.launch { reloadAll() }
            return
        }
        review = reviewQueue.first()
        reviewQueue = reviewQueue.drop(1)
    }

    fun replicate(r: FinChargeRow) {
        template = FinChargeTemplate("CARNET", r.value, r.carnet?.parcels ?: 1, r.description)
        creating = true
    }

    fun rowMenu(r: FinChargeRow): List<MenuItem> = buildList {
        r.paymentLink?.let { link -> add(MenuItem(if (r.isCarnet) "Visualizar carnê" else "Abrir cobrança", icon = "safari") { openUrl(context, link) }) }
        if (r.isPrintable) add(MenuItem(if (r.isCarnet) "Baixar PDF" else "Imprimir boleto", icon = "printer") { scope.launch { boletos(listOf(r)) } })
        if (access.canWrite) {
            if (r.isCarnet) add(MenuItem("Replicar carnê", icon = OrvyaIcon.duplicate) { replicate(r) })
            if (!efi && r.isEditable) add(MenuItem("Editar cobrança", icon = OrvyaIcon.edit) { startReview(FinChargeReview.Mode.EDIT, listOf(r)) })
            if (!efi && caps.allowsInvoices) {
                add(MenuItem(if (r.invoice != null) "Nota fiscal" else "Emitir nota fiscal", icon = "doc.text") { startReview(FinChargeReview.Mode.INVOICE, listOf(r)) })
            }
            if (efi && linkable(r)) add(MenuItem("Vincular a lançamento", icon = "link") { startReview(FinChargeReview.Mode.LINK, listOf(r)) })
            if (r.isRemovable) add(MenuItem(if (r.isCarnet) "Cancelar carnê" else "Remover cobrança", icon = OrvyaIcon.delete, destructive = true) { removing = listOf(r) })
        }
    }

    LaunchedEffect(accounts) { loadAccounts() }
    LaunchedEffect(accountId) { accountChanged() }
    LaunchedEffect(accountId, filters, q, sort, ascending) {
        if (accountId.isEmpty()) return@LaunchedEffect
        if (q.isNotEmpty()) delay(300)
        reloadList()
    }
    LaunchedEffect(summary) { loadSummary() }

    HideTabBar(selecting)
    val accountsError = accounts.error
    val ready = access.financial && accounts.value != null && credentialed.isNotEmpty()
    OrvyaScreen(
        title = "Cobranças",
        search = if (ready) ScreenSearch(q, { q = it }, "Buscar cobranças") else null,
        actions = {
            if (ready) {
                if (selecting) {
                    TopBarTextButton("OK", Modifier.testTag("financial.cobrancas.selecaoFim")) {
                        selecting = false
                        selection = emptySet()
                        selectedRows = emptyMap()
                    }
                } else {
                    // Ordenação, sincronização, exportação e a seleção em lote.
                    val sorts = listOf("created" to "Emissão", "dueDate" to "Vencimento", "name" to "Nome", "value" to "Valor", "description" to "Descrição", "billingType" to "Forma de pagamento")
                    val items = buildList {
                        sorts.forEach { (k, l) ->
                            add(MenuItem(l, checked = sort == k, subtitle = if (k == "created") "Ordenar por" else null) {
                                sort = k
                                userSorted = true
                            })
                        }
                        add(MenuItem("Ordem crescente", checked = ascending, dividerBefore = true) { ascending = !ascending })
                        if (efi) {
                            val at = sync?.syncedAt
                            add(
                                MenuItem(
                                    if (syncing) "Sincronizando…" else "Sincronizar com a Efí", icon = "arrow.triangle.2.circlepath", enabled = !syncing,
                                    dividerBefore = true,
                                    subtitle = if (at != null) "Sincronizado ${BR.relative(at)}" else if (sync?.supported == true) "Ainda não sincronizado" else null,
                                ) { scope.launch { runSync() } },
                            )
                        } else {
                            add(MenuItem("Atualizar com o provedor", icon = "arrow.clockwise", dividerBefore = true) {
                                fresh = true
                                scope.launch { reloadAll() }
                            })
                        }
                        add(MenuItem("Exportar CSV", icon = "square.and.arrow.down") {
                            val f = apiFilters()
                            val id = accountId
                            scope.launch { previewer.open { session.finCharges.exportCSV(id, f) } }
                        })
                        if (access.canWrite && rows.isNotEmpty()) {
                            add(MenuItem("Selecionar", icon = OrvyaIcon.select, dividerBefore = true, testTag = "financial.cobrancas.selecionar") { selecting = true })
                        }
                    }
                    TopBarMenuButton("ellipsis", "Mais", items, Modifier.testTag("financial.cobrancas.mais"))
                    if (access.canWrite) TopBarIconButton("plus", "Adicionar cobrança", Modifier.testTag("financial.novo")) { creating = true }
                }
            }
        },
        bottomBar = if (ready && selecting) {
            {
                val allSelected = selection.isNotEmpty() && selection.size >= total
                FinSelectionBar(
                    selectTitle = if (selectingAll) "Carregando…" else if (allSelected) "Limpar seleção" else "Selecionar todas ($total)",
                    selectEnabled = !selectingAll,
                    onSelect = {
                        if (allSelected) {
                            selection = emptySet()
                            selectedRows = emptyMap()
                        } else {
                            scope.launch { selectAll() }
                        }
                    },
                    actionsTitle = "Ações (${selection.size})",
                    actionsEnabled = selection.isNotEmpty(),
                    actionsTag = "financial.cobrancas.lote",
                    actions = buildList {
                        if (!efi) add(MenuItem("Editar cobranças", icon = OrvyaIcon.edit) { startReview(FinChargeReview.Mode.EDIT, chosen.filter { it.isEditable }) })
                        add(MenuItem("Alterar vencimentos", icon = OrvyaIcon.reschedule) { bulkAction = FinChargeBulkAction.DUE_DATE })
                        if (!efi && caps.allowsInvoices) {
                            add(MenuItem("Emitir ou consultar notas fiscais", icon = "doc.text") { startReview(FinChargeReview.Mode.INVOICE, chosen) })
                        }
                        if (efi) {
                            add(MenuItem("Marcar como pagas", icon = OrvyaIcon.complete) { bulkAction = FinChargeBulkAction.SETTLE })
                            add(MenuItem("Adicionar anotação", icon = OrvyaIcon.addNote) { bulkAction = FinChargeBulkAction.NOTE })
                            add(MenuItem("Enviar por e-mail", icon = "envelope") { bulkAction = FinChargeBulkAction.EMAIL })
                            add(MenuItem("Replicar carnês", icon = OrvyaIcon.duplicate) { startReview(FinChargeReview.Mode.REPLICATE, chosen.filter { it.isCarnet }) })
                            add(MenuItem("Vincular a lançamentos", icon = "link") { startReview(FinChargeReview.Mode.LINK, chosen.filter { linkable(it) }) })
                        }
                        add(MenuItem("Baixar boletos", icon = "arrow.down.doc", dividerBefore = true) { scope.launch { boletos(chosen) } })
                        add(MenuItem("Remover cobranças", icon = OrvyaIcon.delete, destructive = true) { removing = chosen.filter { it.isRemovable } })
                    },
                )
            }
        } else {
            null
        },
    ) {
        when {
            !access.financial -> FinLockedView("Acesso restrito", "Você não tem permissão para acessar as cobranças. Solicite ao administrador do escritório.")
            accountsError != null && accounts.value == null -> ErrorStateView(accountsError) { loadAccounts() }
            accounts.value == null -> LoadingStateView()
            credentialed.isEmpty() -> StateMessageView("Credencie uma conta para emitir cobranças", "Conecte uma conta financeira ao Asaas ou à Efí Bank.", "qrcode") {
                PillButton("Credenciar conta", enabled = !access.readOnly, compact = true) { navigator.push { FinAccountsScreen(lookups) } }
            }
            else -> RefreshBox(onRefresh = {
                fresh = true
                reloadAll()
            }) {
                LazyColumn(Modifier.fillMaxSize().background(Orvya.colors.canvas).testTag("financial.cobrancas.lista")) {
                    item(key = "account") {
                        if (credentialed.size > 1) {
                            FormPicker(
                                "Conta de cobrança",
                                credentialed.map { a -> ChoiceOption(a.id, "${a.name} · ${FinChargeLabels.provider(a.chargeProvider)}") },
                                accountId, { accountId = it },
                            )
                        }
                        val env = account?.chargeEnvironment
                        if (env != null && env != "PRODUCTION") {
                            Box(Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 10.dp)) {
                                StatusBadge("${FinChargeLabels.environment(account.chargeProvider, env)} — cobranças sem valor real", StatusTone.WARNING)
                            }
                            RowDivider()
                        }
                        FormPicker("Período da situação", FinChargePeriod.entries.map { ChoiceOption(it, it.label) }, summaryPeriod, { summaryPeriod = it })
                    }
                    item(key = "summary") {
                        val s = summary.value
                        FinKpiGrid(
                            FinChargeLabels.groups.map { g ->
                                val gs = s?.groups?.get(g)
                                val count = gs?.count ?: 0
                                val share = gs?.share?.let { (it * 100).roundToInt() }
                                val hint = (if (count == 1) "1 cobrança" else "$count cobranças") + (share?.let { " · $it%" } ?: "")
                                FinKpiData(
                                    FinChargeLabels.groupLabels[g] ?: g, if (s == null) "…" else BR.money(gs?.value), hint, FinTone.chargeGroup(g),
                                    enabled = count > 0,
                                ) { filters = FinChargeListFilters(status = g, period = summaryPeriod) }
                            },
                            Modifier.testTag("financial.cobrancas.resumo"),
                        )
                    }
                    // O toque num indicador filtra a lista; sem os filtros no topo, a etiqueta mostra o filtro e o remove.
                    if (filters.activeCount > 0) {
                        item(key = "filters") {
                            val label = listOf(
                                FinChargeLabels.groupLabels[filters.status] ?: "",
                                FinChargeLabels.billingTypes[filters.billingType] ?: "",
                                if (filters.period == FinChargePeriod.ALL) "" else filters.period.label,
                            ).filter { it.isNotEmpty() }.joinToString(" · ").ifEmpty { "Filtros" }
                            FinChipsRow { FinFilterChip(label) { filters = FinChargeListFilters() } }
                        }
                    }
                    val err = listError
                    when {
                        !loadedOnce && loading -> item(key = "loading") { FinLoadingRow() }
                        err != null && rows.isEmpty() -> item(key = "error") { ErrorStateView(err) { reloadList() } }
                        rows.isEmpty() -> item(key = "empty") {
                            if (existing == 0 && q.isEmpty() && filters.status.isEmpty() && filters.billingType.isEmpty() && filters.source.isEmpty()) {
                                StateMessageView("Nenhuma cobrança emitida", null, "qrcode") {
                                    if (access.canWrite) PillButton("Adicionar cobrança", compact = true) { creating = true }
                                }
                            } else {
                                EmptyStateView("Nenhuma cobrança encontrada", icon = "line.3.horizontal.decrease")
                            }
                        }
                        else -> {
                            item(key = "header") { SectionHeader("$total ${if (total == 1) "cobrança" else "cobranças"} · ${BR.money(totalValue)}") }
                            items(rows, key = { it.id }) { r ->
                                FinSelectableRow(
                                    selecting = selecting,
                                    selected = r.id in selection,
                                    onToggle = { selection = if (r.id in selection) selection - r.id else selection + r.id },
                                    actions = rowMenu(r),
                                    onClick = {
                                        val id = accountId
                                        navigator.push { ChargeDetailScreen(ChargeTarget(r.id, id, r, provider)) { scope.launch { reloadAll() } } }
                                    },
                                ) { FinChargeRowView(r, contactLinks) }
                                RowDivider()
                                LaunchedEffect(r.id) { if (r.id == rows.lastOrNull()?.id) loadMore() }
                            }
                            if (loadingMore) item(key = "more") { FinLoadingRow() }
                        }
                    }
                }
            }
        }
        FilePreviewOverlay(previewer)
    }

    OrvyaSheet(item = files, onDismiss = { files = null }) { FinFilesScreen(it) }
    OrvyaSheet(visible = creating, onDismiss = {
        creating = false
        template = null
    }) {
        key(template) {
            FinChargeFormScreen(accountId, provider, template = template) { row, print ->
                scope.launch {
                    reloadAll()
                    if (print) boletos(listOf(row))
                }
            }
        }
    }
    OrvyaSheet(item = bulkAction, onDismiss = { bulkAction = null }) { a ->
        FinChargeActionScreen(accountId, chosen, a) { failed ->
            scope.launch {
                reloadAll()
                selection = failed.toSet()
                if (failed.isEmpty()) selecting = false
            }
        }
    }
    OrvyaSheet(item = review, onDismiss = { nextReview() }) { item ->
        key(item.id) {
            val stop = { reviewQueue = emptyList() }
            when (item.mode) {
                FinChargeReview.Mode.EDIT -> FinChargeFormScreen(accountId, provider, editing = item.row, reviewLabel = item.label, onStopReview = stop) { _, _ ->
                    selection = selection - item.row.id
                }
                FinChargeReview.Mode.REPLICATE -> FinChargeFormScreen(
                    accountId, provider,
                    template = FinChargeTemplate("CARNET", item.row.value, item.row.carnet?.parcels ?: 1, item.row.description),
                    reviewLabel = item.label, onStopReview = stop,
                ) { _, _ -> selection = selection - item.row.id }
                FinChargeReview.Mode.INVOICE -> FinChargeInvoiceScreen(accountId, item.row, item.label, stop) { selection = selection - item.row.id }
                FinChargeReview.Mode.LINK -> FinLinkEntryScreen(accountId, item.row, item.label, stop) { selection = selection - item.row.id }
            }
        }
    }
    val removeTitle = if (removing.size == 1) (if (removing[0].isCarnet) "Cancelar este carnê?" else "Remover esta cobrança?") else "Remover ${removing.size} cobranças?"
    val removeMessage = removing.singleOrNull()?.let { one ->
        if (one.isCarnet) {
            "${one.customerName} — ${BR.money(one.value)}. As parcelas em aberto do carnê serão canceladas no provedor; parcelas pagas não mudam."
        } else {
            "${one.customerName} — ${BR.money(one.value)} com vencimento em ${BR.date(one.due)}. A cobrança será cancelada no provedor" +
                (if (one.installmentNumber != null) " (somente esta parcela)" else "") +
                (if (one.origin != null) " e o lançamento de origem deixará de ter boleto" else "") + "."
        }
    } ?: "As cobranças serão canceladas no provedor."
    OrvyaDialog(
        visible = removing.isNotEmpty(), onDismiss = { removing = emptyList() }, title = removeTitle, message = removeMessage,
        buttons = listOf(
            DialogButton(if (removing.size == 1 && removing[0].isCarnet) "Cancelar carnê" else "Remover", DialogRole.DESTRUCTIVE, "confirm.delete") {
                val items = removing
                scope.launch { remove(items) }
            },
            DialogButton("Voltar", DialogRole.CANCEL),
        ),
    )
}

/** Linha da cobrança: cliente, situação, vencimento, forma de pagamento, valor e notas (origem, sem contato). */
@Composable
internal fun RowScope.FinChargeRowView(row: FinChargeRow, contactLinks: Boolean) {
    val c = Orvya.colors
    val meta = buildList {
        add(row.typeLabel)
        val o = row.origin
        if (o != null) add(if (o == "bill") "Gerada por fatura" else "Gerada por lançamento") else if (row.source == "PROVIDER") add("Emitida fora do Orvya")
        if (contactLinks && row.contactId == null) add("Sem contato vinculado")
        row.created?.let { add("Emissão ${BR.date(it)}") }
    }.filter { it.isNotEmpty() }.joinToString(" · ")
    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(row.customerName, style = Orvya.type.body.w(FontWeight.Medium), color = c.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
        row.description?.takeIf { it.isNotEmpty() }?.let { Text(it, style = Orvya.type.caption, color = c.graphite, maxLines = 1, overflow = TextOverflow.Ellipsis) }
        Text(meta, style = Orvya.type.caption, color = c.graphite, maxLines = 2, overflow = TextOverflow.Ellipsis)
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            StatusBadge(row.stateLabel, if (row.isCarnet) FinTone.carnet(row.status ?: "") else FinTone.chargeGroup(row.group))
            row.invoice?.let { StatusBadge("NFS-e: ${FinChargeLabels.invoiceStatuses[it.status] ?: it.status}", StatusTone.INFO) }
        }
    }
    Spacer(Modifier.width(8.dp))
    Column(horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Text(BR.money(row.value), style = Orvya.type.body.w(FontWeight.SemiBold).monospacedDigits(), color = c.ink)
        Text(BR.date(row.due), style = Orvya.type.caption, color = c.graphite)
        row.carnet?.let { Text("${it.paid}/${it.parcels} pagas", style = Orvya.type.caption2, color = c.graphite) }
    }
}
