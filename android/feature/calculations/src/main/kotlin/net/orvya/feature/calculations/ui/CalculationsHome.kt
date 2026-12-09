package net.orvya.feature.calculations.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import net.orvya.core.files.FilePreviewOverlay
import net.orvya.core.files.TemporaryFiles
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
import net.orvya.core.state.rememberActionRunner
import net.orvya.core.state.rememberPagedLoader
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.theme.monospacedDigits
import net.orvya.core.theme.w
import net.orvya.core.ui.BannerView
import net.orvya.core.ui.ConfirmDeleteDialog
import net.orvya.core.ui.EmptyStateView
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.ListRow
import net.orvya.core.ui.LoadingStateView
import net.orvya.core.ui.MenuButton
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.OrvyaDivider
import net.orvya.core.ui.PagedList
import net.orvya.core.ui.PillButton
import net.orvya.core.ui.PillKind
import net.orvya.core.ui.ProgressSpinner
import net.orvya.core.ui.RefreshBox
import net.orvya.core.ui.RowDivider
import net.orvya.core.ui.SelectionMark
import net.orvya.core.ui.SoftCard
import net.orvya.core.ui.StateMessageView
import net.orvya.core.ui.StatusBadge
import net.orvya.core.ui.sfIcon
import net.orvya.feature.calculations.data.CalcCatalog
import net.orvya.feature.calculations.data.CalcListItem
import net.orvya.feature.calculations.data.CalculationsService
import net.orvya.feature.calculations.data.RgpsCatalogLabels
import net.orvya.feature.calculations.data.RgpsIntegrationStatus
import net.orvya.feature.calculations.data.SavedCalcItem
import net.orvya.feature.calculations.data.nonEmptyOrNull
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.SaoPaulo
import net.orvya.kit.userMessage

/**
 * Cálculos: com os cálculos previdenciários liberados (`features.rgpsCalculations`), as calculadoras em cartões, como a
 * página inicial do web; sem eles, a lista de cálculos de atualização judicial.
 */
@Composable
internal fun CalculationsHomeScreen() {
    val session = LocalSession.current
    val me = session.me
    val rgpsEnabled = me?.flag("rgpsCalculations") == true
    when {
        me?.feature("calculations") == false -> OrvyaScreen(title = "Cálculos") { CalcPlanUnavailable("Seu plano não inclui Cálculos.") }
        !rgpsEnabled -> DebtCalculationsListView()
        else -> CalculatorsHome()
    }
}

@Composable
private fun CalculatorsHome() {
    val session = LocalSession.current
    val navigator = LocalNavigator.current
    val c = Orvya.colors
    var integration by remember { mutableStateOf<RgpsIntegrationStatus?>(null) }
    suspend fun loadStatus() {
        integration = runCatching { CalculationsService(session.client).rgpsStatus() }.getOrNull()
    }
    LaunchedEffect(Unit) { loadStatus() }
    OrvyaScreen(title = "Cálculos", modifier = Modifier.testTag("calculations.home")) {
        RefreshBox(onRefresh = { loadStatus() }) {
            LazyColumn(Modifier.fillMaxSize()) {
                val i = integration
                val message = i?.message
                if (i != null && !i.active && message != null) {
                    item { BannerView(message, StatusTone.WARNING, modifier = Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 8.dp)) }
                }
                item {
                    CalcCard("Atualização judicial", "Correção, juros e honorários de débitos.", "doc.text.magnifyingglass", c.brandNavy, "atualizacao") {
                        navigator.push { DebtCalculationsListView(pushed = true) }
                    }
                    CalcCard("Utilidades", "Tempo, prescrição, simuladores e PDF.", "wrench.and.screwdriver", c.graphite, "utilidades") {
                        navigator.push { RgpsUtilitiesView() }
                    }
                    CalcCard("RGPS Benefícios", "Tempo de contribuição e RMI.", "clock", c.brandPrimary, "beneficios") {
                        navigator.push { RgpsBenefitsView(id = null) }
                    }
                    CalcCard("RGPS Atrasados", "Atrasados e valor da causa.", "dollarsign", c.statusWarning, "atrasados") {
                        navigator.push { RgpsArrearsView(id = null) }
                    }
                    CalcCard("Meus cálculos", "Cálculos salvos do escritório.", "folder", c.statusSuccess, "meus") {
                        navigator.push { SavedCalculationsView() }
                    }
                }
            }
        }
    }
}

@Composable
private fun CalcCard(title: String, subtitle: String, icon: String, tint: Color, id: String, onClick: () -> Unit) {
    ListRow(Modifier.testTag("calculations.card.$id"), onClick = onClick) {
        Box(Modifier.size(32.dp).background(tint.copy(alpha = 0.12f), RoundedCornerShape(8.dp)), contentAlignment = Alignment.Center) {
            Icon(sfIcon(icon), contentDescription = null, tint = tint, modifier = Modifier.size(20.dp))
        }
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(title, style = Orvya.type.body, color = Orvya.colors.ink)
            Text(subtitle, style = Orvya.type.footnote, color = Orvya.colors.graphite, maxLines = 2)
        }
        Icon(sfIcon("chevron.right"), contentDescription = null, tint = Orvya.colors.graphite, modifier = Modifier.size(16.dp))
    }
    RowDivider()
}

// MARK: - Lista de atualização judicial

/** Lista de cálculos de atualização: busca, filtro de situação, rolagem infinita, ações por linha e em lote. */
@Composable
internal fun DebtCalculationsListView(matterId: String? = null, contactId: String? = null, pushed: Boolean = false) {
    val isPushed = pushed || matterId != null || contactId != null
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val navigator = LocalNavigator.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val service = remember(session.client) { CalculationsService(session.client) }
    val readOnly = session.me?.isReadOnly == true
    val previewer = rememberFilePreviewer()
    val runner = rememberActionRunner()

    var query by remember { mutableStateOf("") }
    var debounced by remember { mutableStateOf("") }
    var status by remember { mutableStateOf<String?>(null) }
    var grandTotal by remember { mutableStateOf<Int?>(null) }
    var selecting by remember { mutableStateOf(false) }
    var selection by remember { mutableStateOf(setOf<String>()) }
    var confirmDeleteIds by remember { mutableStateOf(listOf<String>()) }
    var confirmBulkDelete by remember { mutableStateOf(false) }
    var shareFilesList by remember { mutableStateOf<List<File>?>(null) }

    LaunchedEffect(query) {
        delay(350)
        debounced = query
    }
    val loader = rememberPagedLoader(debounced, status, key = { it: CalcListItem -> it.id }) { cursor ->
        service.list(CalculationsService.ListFilter(debounced, status, matterId, contactId), offset = cursor?.toIntOrNull() ?: 0, limit = 25).asCursorPage
    }
    suspend fun refreshGrandTotal() {
        grandTotal = runCatching { service.list(CalculationsService.ListFilter(matterId = matterId, contactId = contactId), limit = 1).total }.getOrNull()
    }
    LaunchedEffect(Unit) { refreshGrandTotal() }
    val filtering = query.isNotBlank() || status != null

    fun openEditor(id: String?) = navigator.push { DebtCalculationEditorView(id, prefillMatterId = matterId, prefillContactId = contactId) }

    /** Ação por item com relatório de falhas parciais (como a seleção em lote do web). */
    fun bulk(ids: List<String>, success: String, action: suspend (String) -> Unit) {
        scope.launch {
            val failures = mutableListOf<String>()
            runner.run {
                for (id in ids) {
                    try {
                        action(id)
                    } catch (e: kotlinx.coroutines.CancellationException) {
                        throw e
                    } catch (e: Throwable) {
                        failures += e.userMessage
                    }
                }
            }
            when {
                failures.isEmpty() -> toasts.success(success)
                failures.size == ids.size -> toasts.error(failures[0])
                else -> toasts.error("${ids.size - failures.size} de ${ids.size} concluídos. ${failures[0]}")
            }
            selection = emptySet()
            selecting = false
            loader.reload()
            refreshGrandTotal()
        }
    }

    fun duplicate(id: String) {
        scope.launch {
            var newId: String? = null
            val ok = runner.run { newId = service.duplicate(id) }
            val created = newId
            if (ok && created != null) {
                toasts.success("Cálculo duplicado.")
                loader.reload()
                openEditor(created)
            } else {
                runner.error?.let { toasts.error(it) }
            }
        }
    }

    /** Baixa o PDF de cada cálculo calculado (os rascunhos ficam de fora) e abre o compartilhamento. */
    fun bulkPdfs() {
        val items = loader.items.filter { it.id in selection && it.status != "DRAFT" }
        if (items.isEmpty()) {
            toasts.error("Os rascunhos não têm PDF: calcule antes.")
            return
        }
        scope.launch {
            val files = mutableListOf<File>()
            var failed = 0
            runner.run {
                for (item in items) {
                    try {
                        val f = service.pdf(item.id)
                        files += withContext(Dispatchers.IO) { TemporaryFiles.write(context, f) }
                    } catch (e: kotlinx.coroutines.CancellationException) {
                        throw e
                    } catch (e: Throwable) {
                        failed += 1
                    }
                }
            }
            if (failed > 0) toasts.error(if (failed == 1) "1 PDF não pôde ser gerado. Tente de novo em instantes." else "$failed PDFs não puderam ser gerados. Tente de novo em instantes.")
            if (files.isEmpty()) return@launch
            shareFilesList = files
            selection = emptySet()
            selecting = false
        }
    }

    HideTabBar(selecting)
    OrvyaScreen(
        title = if (isPushed && matterId == null && contactId == null) "Atualização judicial" else "Cálculos",
        search = ScreenSearch(query, { query = it }, "Pesquisar cálculos"),
        actions = {
            if (selecting) {
                TopBarTextButton("OK", Modifier.testTag("calculations.selecionar"), bold = true) {
                    selecting = false
                    selection = emptySet()
                }
            } else {
                val items = buildList {
                    add(MenuItem("Todas as situações", checked = status == null) { status = null })
                    listOf("DRAFT", "COMPUTED", "STALE").forEach { s -> add(MenuItem(CalcCatalog.statusLabels[s] ?: s, checked = status == s) { status = s }) }
                    if (!readOnly) add(MenuItem("Selecionar", icon = "checkmark.circle", enabled = loader.items.isNotEmpty(), dividerBefore = true) { selecting = true })
                }
                TopBarMenuButton("line.3.horizontal.decrease", if (status == null) "Filtrar" else "Filtrar (1)", items, Modifier.testTag("calculations.filtro"))
                if (!readOnly) TopBarIconButton("plus", "Novo cálculo", Modifier.testTag("calculations.novo")) { openEditor(null) }
            }
        },
        bottomBar = if (selecting) {
            {
                val items = loader.items
                val allSelected = items.isNotEmpty() && selection.size >= items.size
                PillButton(
                    if (allSelected) "Limpar seleção" else "Selecionar todos",
                    Modifier.weight(1f).testTag("calculations.selecionarTodos"),
                    kind = PillKind.SECONDARY,
                    enabled = items.isNotEmpty() && !runner.isRunning,
                ) { selection = if (allSelected) emptySet() else items.map { it.id }.toSet() }
                MenuButton(
                    listOf(
                        MenuItem("Baixar PDFs", icon = "arrow.down.doc") { bulkPdfs() },
                        MenuItem("Duplicar cálculos", icon = "plus.square.on.square") { bulk(selection.toList(), "Cálculos duplicados.") { service.duplicate(it) } },
                        MenuItem("Recalcular", icon = "arrow.clockwise") { bulk(selection.toList(), "Cálculos recalculados.") { service.run(it) } },
                        MenuItem("Excluir cálculos", icon = "trash", destructive = true) { confirmBulkDelete = true },
                    ),
                    Modifier.weight(1f),
                ) { open ->
                    PillButton(
                        if (selection.isEmpty()) "Ações" else "Ações (${selection.size})",
                        Modifier.fillMaxWidth().testTag("calculations.lote"),
                        enabled = selection.isNotEmpty() && !runner.isRunning,
                        onClick = open,
                    )
                }
            }
        } else null,
    ) {
        when {
            !loader.loadedOnce && loader.isLoading -> LoadingStateView()
            loader.error != null && loader.items.isEmpty() -> ErrorStateView(loader.error!!) { loader.reload() }
            loader.loadedOnce && loader.items.isEmpty() && !filtering && grandTotal == 0 -> StateMessageView(
                "Faça cálculos de débitos no Orvya", "Corrija valores, aplique juros e gere a memória de cálculo.", "function",
            ) {
                if (!readOnly) PillButton("Adicionar cálculo", Modifier.testTag("calculations.vazio.novo")) { openEditor(null) }
            }
            loader.loadedOnce && loader.items.isEmpty() -> EmptyStateView("Nenhum cálculo encontrado", icon = "line.3.horizontal.decrease")
            !loader.loadedOnce -> LoadingStateView()
            else -> RefreshBox(onRefresh = {
                loader.reload()
                refreshGrandTotal()
            }) {
                LazyColumn(Modifier.fillMaxSize().testTag("calculations.lista")) {
                    val total = loader.total
                    if (filtering && total != null) {
                        item {
                            Text(
                                "$total de ${grandTotal ?: total} cálculos", style = Orvya.type.footnote, color = Orvya.colors.graphite,
                                modifier = Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 8.dp),
                            )
                        }
                    }
                    items(loader.items, key = { it.id }) { item ->
                        LaunchedEffect(item.id) { loader.loadMoreIfNeeded(item) }
                        val actions = buildList {
                            if (!readOnly) add(MenuItem("Duplicar", icon = "plus.square.on.square") { duplicate(item.id) })
                            if (!readOnly && item.canManage) add(MenuItem("Recalcular", icon = "arrow.clockwise") { bulk(listOf(item.id), "Cálculo recalculado.") { service.run(it) } })
                            if (item.status != "DRAFT") add(MenuItem("Baixar PDF", icon = "arrow.down.doc") { scope.launch { previewer.open { service.pdf(item.id) } } })
                            if (!readOnly && item.canManage) add(MenuItem("Excluir", icon = "trash", destructive = true) { confirmDeleteIds = listOf(item.id) })
                        }
                        ListRow(
                            Modifier.testTag("calculations.item"),
                            onClick = {
                                if (selecting) selection = if (item.id in selection) selection - item.id else selection + item.id
                                else openEditor(item.id)
                            },
                            actions = if (selecting) emptyList() else actions,
                        ) {
                            if (selecting) {
                                SelectionMark(item.id in selection)
                                Spacer(Modifier.width(12.dp))
                            }
                            DebtRowContent(item, Modifier.weight(1f))
                        }
                        RowDivider()
                    }
                    if (loader.isLoadingMore) {
                        item { Box(Modifier.fillMaxWidth().padding(16.dp), contentAlignment = Alignment.Center) { ProgressSpinner() } }
                    }
                }
            }
        }
        if (runner.isRunning) {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { SoftCard(padding = 20.dp) { ProgressSpinner() } }
        }
        FilePreviewOverlay(previewer)
    }

    ConfirmDeleteDialog(
        confirmDeleteIds.isNotEmpty(), { confirmDeleteIds = emptyList() }, "Excluir cálculo?", "As parcelas e os resultados salvos serão excluídos.",
    ) {
        val ids = confirmDeleteIds
        confirmDeleteIds = emptyList()
        bulk(ids, "Cálculo excluído.") { service.delete(it) }
    }
    ConfirmDeleteDialog(
        confirmBulkDelete, { confirmBulkDelete = false }, if (selection.size == 1) "Excluir 1 cálculo?" else "Excluir ${selection.size} cálculos?", "As parcelas e os resultados salvos serão excluídos.",
    ) {
        confirmBulkDelete = false
        bulk(selection.toList(), "Cálculos excluídos.") { service.delete(it) }
    }
    OrvyaSheet(item = shareFilesList, onDismiss = { shareFilesList = null }) { files ->
        CalcShareSheetView(files) { shareFilesList = null }
    }
}

@Composable
private fun DebtRowContent(item: CalcListItem, modifier: Modifier = Modifier) {
    Column(modifier, verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Row(verticalAlignment = Alignment.Top) {
            Text(item.title, style = Orvya.type.headline, color = Orvya.colors.ink, maxLines = 2, modifier = Modifier.weight(1f))
            Spacer(Modifier.width(8.dp))
            Text(item.grandTotalDisplay?.let { BR.money(it) } ?: "—", style = Orvya.type.subheadline.monospacedDigits(), color = Orvya.colors.ink)
        }
        if (item.links.isNotEmpty()) Text(item.links, style = Orvya.type.subheadline, color = Orvya.colors.graphite, maxLines = 1)
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            CalcStatusBadge(item.status)
            item.updateDate?.let { Text("Atualização: ${BR.date(it)}", style = Orvya.type.caption, color = Orvya.colors.graphite) }
        }
    }
}

// MARK: - Meus cálculos

/** Meus cálculos: os de atualização judicial e os previdenciários numa lista só, com busca e filtro por calculadora. */
@Composable
internal fun SavedCalculationsView() {
    val session = LocalSession.current
    val navigator = LocalNavigator.current
    val service = remember(session.client) { CalculationsService(session.client) }
    val zone = session.me?.timeZone ?: SaoPaulo
    var query by remember { mutableStateOf("") }
    var debounced by remember { mutableStateOf("") }
    var type by remember { mutableStateOf<String?>(null) }
    var grandTotal by remember { mutableStateOf<Int?>(null) }
    LaunchedEffect(query) {
        delay(350)
        debounced = query
    }
    val loader = rememberPagedLoader(debounced, type, key = { it: SavedCalcItem -> it.id }) { cursor ->
        service.library(CalculationsService.LibraryFilter(debounced, type), offset = cursor?.toIntOrNull() ?: 0, limit = 30).asCursorPage
    }
    LaunchedEffect(Unit) { grandTotal = runCatching { service.library(limit = 1).total }.getOrNull() }
    val filtering = query.isNotBlank() || type != null

    fun open(kind: String, id: String?) {
        navigator.push {
            when (kind) {
                "DEBT" -> DebtCalculationEditorView(id)
                "BENEFICIOS" -> RgpsBenefitsView(id)
                else -> RgpsArrearsView(id)
            }
        }
    }

    OrvyaScreen(
        title = "Meus cálculos",
        search = ScreenSearch(query, { query = it }, "Pesquisar cálculos"),
        actions = {
            val filters = listOf(MenuItem("Todas as calculadoras", checked = type == null) { type = null }) +
                RgpsCatalogLabels.savedTypeLabels.map { (v, l) -> MenuItem(l, checked = type == v) { type = v } }
            TopBarMenuButton("line.3.horizontal.decrease", if (type == null) "Filtrar" else "Filtrar (1)", filters)
            if (session.me?.isReadOnly != true) {
                TopBarMenuButton(
                    "plus", "Novo cálculo",
                    listOf(
                        MenuItem("Atualização judicial", icon = "doc.text.magnifyingglass") { open("DEBT", null) },
                        MenuItem("RGPS Benefícios", icon = "clock") { open("BENEFICIOS", null) },
                        MenuItem("RGPS Atrasados", icon = "dollarsign") { open("ATRASADOS", null) },
                    ),
                    Modifier.testTag("calculations.meus.novo"),
                )
            }
        },
    ) {
        when {
            session.me?.flag("rgpsCalculations") != true -> CalcPlanUnavailable("Os cálculos previdenciários ainda não estão disponíveis para este escritório.")
            loader.loadedOnce && loader.items.isEmpty() && !filtering && grandTotal == 0 ->
                EmptyStateView("Nenhum cálculo salvo", "Escolha uma calculadora em Cálculos para começar.", icon = "folder")
            else -> PagedList(
                loader, key = { it.id }, modifier = Modifier.testTag("calculations.meus.lista"),
                emptyTitle = "Nenhum cálculo encontrado", emptyIcon = "line.3.horizontal.decrease",
            ) { item ->
                ListRow(Modifier.testTag("calculations.meus.item"), onClick = { open(item.type, item.rawId) }) {
                    SavedRowContent(item, zone, Modifier.weight(1f))
                    Spacer(Modifier.width(8.dp))
                    Icon(sfIcon("chevron.right"), contentDescription = null, tint = Orvya.colors.graphite, modifier = Modifier.size(16.dp))
                }
            }
        }
    }
}

@Composable
private fun SavedRowContent(item: SavedCalcItem, zone: java.time.ZoneId, modifier: Modifier = Modifier) {
    Column(modifier, verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Row(verticalAlignment = Alignment.Top) {
            Text(item.title, style = Orvya.type.headline, color = Orvya.colors.ink, maxLines = 2, modifier = Modifier.weight(1f))
            item.summaryValue?.let {
                Spacer(Modifier.width(8.dp))
                Text(BR.money(it), style = Orvya.type.subheadline.monospacedDigits(), color = Orvya.colors.ink)
            }
        }
        listOfNotNull(item.matter?.title, item.contact?.name).nonEmptyOrNull()?.let {
            Text(it.joinToString(" · "), style = Orvya.type.subheadline, color = Orvya.colors.graphite, maxLines = 1)
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            StatusBadge(item.typeName, if (item.isDebt) StatusTone.NEUTRAL else if (item.type == "BENEFICIOS") StatusTone.INFO else StatusTone.WARNING)
            CalcStatusBadge(item.status, rgps = !item.isDebt)
            item.summaryLabel?.let { Text(it, style = Orvya.type.caption, color = Orvya.colors.graphite, maxLines = 1, modifier = Modifier.weight(1f, fill = false)) }
            Spacer(Modifier.weight(1f))
            item.updatedAt?.let { Text(BR.date(it, zone), style = Orvya.type.caption, color = Orvya.colors.graphite) }
        }
    }
}

internal val ApiError.isCalcChanged: Boolean get() = code == "CALCULATION_CHANGED"
