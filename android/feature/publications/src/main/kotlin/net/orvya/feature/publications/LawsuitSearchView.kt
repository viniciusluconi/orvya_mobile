package net.orvya.feature.publications

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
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
import java.time.ZoneId
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import net.orvya.core.nav.AppRoute
import net.orvya.core.nav.HideTabBar
import net.orvya.core.nav.LocalNavigator
import net.orvya.core.nav.LocalRouter
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.ScreenSearch
import net.orvya.core.nav.TopBarIconButton
import net.orvya.core.nav.TopBarTextButton
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.state.PagedLoader
import net.orvya.core.state.rememberPagedLoader
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.monospacedDigits
import net.orvya.core.theme.w
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.DialogButton
import net.orvya.core.ui.DialogRole
import net.orvya.core.ui.EmptyStateView
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.FormPicker
import net.orvya.core.ui.ListRow
import net.orvya.core.ui.MenuButton
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.OrvyaDialog
import net.orvya.core.ui.OrvyaIcon
import net.orvya.core.ui.PillButton
import net.orvya.core.ui.ProgressSpinner
import net.orvya.core.ui.RefreshBox
import net.orvya.core.ui.RowDivider
import net.orvya.core.ui.SegmentedControl
import net.orvya.core.ui.SelectionMark
import net.orvya.core.ui.StateMessageView
import net.orvya.core.ui.StatusBadge
import net.orvya.feature.publications.data.LawsuitSearch
import net.orvya.feature.publications.data.LawsuitSearchGroup
import net.orvya.feature.publications.data.LawsuitSearchKind
import net.orvya.feature.publications.data.LawsuitSearchService
import net.orvya.feature.publications.data.LawsuitSearchStatusFilter
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.OfficeAction
import net.orvya.kit.SaoPaulo
import net.orvya.kit.can
import net.orvya.kit.userMessage

/** Filtros do Monitor de buscas (aba, situação e busca por CNJ/OAB). */
private data class LawsuitSearchFilter(val group: LawsuitSearchGroup, val status: LawsuitSearchStatusFilter?, val query: String)

/** Operações de controle de uma busca (linha, lote e detalhe). */
internal enum class LawsuitSearchOperation(val label: String) {
    RETRY("Tentar novamente"), PAUSE("Pausar busca"), RESUME("Retomar busca"), REMOVE("Remover busca");

    suspend fun run(svc: LawsuitSearchService, id: String) {
        when (this) {
            RETRY -> svc.retry(id)
            PAUSE -> svc.pause(id)
            RESUME -> svc.resume(id)
            REMOVE -> svc.remove(id)
        }
    }

    fun success(isLink: Boolean): String = when (this) {
        RETRY -> if (isLink) "Sincronização agendada. O monitoramento continua em segundo plano." else "Busca reiniciada. Avisaremos quando o resultado estiver pronto."
        PAUSE -> "Busca pausada."
        RESUME -> "Busca retomada."
        REMOVE -> "Busca removida."
    }
}

/** Buscas por página da lista. */
private const val LAWSUIT_PAGE_SIZE = 25

/**
 * Monitor de buscas: buscas por processo, por advogado (OAB) e vínculos em monitoramento, com situação, resultados e
 * controles. Enquanto houver busca pendente, a lista se atualiza a cada 2,5 s.
 */
@Composable
internal fun LawsuitSearchScreen() {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val router = LocalRouter.current
    val navigator = LocalNavigator.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val service = remember(session.client) { LawsuitSearchService(session.client) }

    var group by remember { mutableStateOf(LawsuitSearchGroup.INDIVIDUAL) }
    var status by remember { mutableStateOf<LawsuitSearchStatusFilter?>(null) }
    var searchText by remember { mutableStateOf("") }
    var query by remember { mutableStateOf("") }
    var selection by remember { mutableStateOf(setOf<String>()) }
    var selecting by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var toRemove by remember { mutableStateOf<LawsuitSearch?>(null) }
    var confirmBulkRemove by remember { mutableStateOf(false) }
    val wasPending = remember { mutableStateMapOf<String, Boolean>() }

    val enabled = session.me?.feature("lawsuitSearch") != false
    val readOnly = session.me?.isReadOnly == true
    val canCreate = enabled && !readOnly && session.member?.can(OfficeAction.RECORDS_CREATE) == true
    val filter = LawsuitSearchFilter(group, if (group == LawsuitSearchGroup.LINKS) null else status, query)
    val zone: ZoneId = session.me?.timeZone ?: SaoPaulo

    val loader: PagedLoader<LawsuitSearch> = rememberPagedLoader(autoLoad = false, key = { it.id }) { cursor ->
        service.list(filter.group, filter.status, filter.query, LAWSUIT_PAGE_SIZE, cursor)
    }

    /** Avisa quando uma busca acompanhada nesta tela sai de "em andamento". */
    fun track(items: List<LawsuitSearch>) {
        for (s in items) {
            val before = wasPending[s.id]
            val pending = s.isPending
            wasPending[s.id] = pending
            if (before != true || pending || s.isPaused || s.isSuspended) continue
            if (s.isLink) {
                if (s.status == "FAILED") toasts.error("Não foi possível sincronizar ${s.title}: ${s.errorMessage ?: "tente novamente."}")
                else toasts.success("Monitoramento de ${s.title} sincronizado.")
            } else if (s.status == "FAILED") {
                toasts.error("Busca ${s.title} não concluída: ${s.errorMessage ?: "tente novamente."}")
            } else {
                val found = if (s.status == "NOT_FOUND") "nenhum processo encontrado" else PubText.count(s.resultCount, "processo encontrado", "processos encontrados")
                toasts.success("Busca ${s.title} concluída: $found.")
            }
        }
    }

    LaunchedEffect(filter, session.contextVersion) {
        if (!enabled) return@LaunchedEffect
        selection = emptySet()
        wasPending.clear()
        loader.reload()
        track(loader.items.toList())
        // Polling enquanto houver busca, importação automática ou coleta pendente (não há SSE para o Monitor).
        while (isActive) {
            delay(2500)
            if (loader.items.none { it.isPending }) continue
            if (loader.items.size > LAWSUIT_PAGE_SIZE) {
                // A pessoa rolou e carregou mais páginas: atualiza no lugar as linhas da primeira página.
                val page = runCatching { service.list(filter.group, filter.status, filter.query, LAWSUIT_PAGE_SIZE, null) }.getOrNull()
                page?.items?.forEach { loader.replace(it) }
            } else {
                loader.reload()
            }
            track(loader.items.toList())
        }
    }
    LaunchedEffect(searchText) {
        delay(350)
        val trimmed = searchText.trim().take(40)
        if (trimmed != query) query = trimmed
    }
    HideTabBar(selecting)

    val selectedRows = loader.items.filter { it.id in selection }
    val removableRows = if (readOnly) emptyList() else selectedRows.filter { it.canManageSearch }

    /** Ações individuais ou em lote (uma chamada por busca); as que falham continuam selecionadas. */
    suspend fun operate(op: LawsuitSearchOperation, rows: List<LawsuitSearch>) {
        if (rows.isEmpty() || busy) return
        busy = true
        val failed = mutableListOf<String>()
        var message: String? = null
        for (s in rows) {
            try {
                op.run(service, s.id)
            } catch (e: kotlinx.coroutines.CancellationException) {
                throw e
            } catch (e: Throwable) {
                failed += s.id
                if (message == null) message = e.userMessage
            }
        }
        busy = false
        if (failed.isEmpty()) {
            toasts.success(if (rows.size == 1) op.success(rows[0].isLink) else "${rows.size} buscas atualizadas.")
            if (selecting) selecting = false
        } else {
            toasts.error((if (rows.size > 1) "${rows.size - failed.size} de ${rows.size} buscas atualizadas. " else "") + (message ?: ApiError.GENERIC_MESSAGE))
        }
        selection = failed.toSet()
        toRemove = null
        loader.reload()
        track(loader.items.toList())
    }

    fun openNew() {
        navigator.push {
            LawsuitNewSearchView(if (group == LawsuitSearchGroup.BATCH) LawsuitSearchKind.OAB else LawsuitSearchKind.CNJ) { created ->
                group = created
                status = null
                scope.launch { loader.reload() }
            }
        }
    }

    fun rowActions(s: LawsuitSearch): List<MenuItem> = buildList {
        val n = s.cnjFormatted
        if (!n.isNullOrEmpty()) add(MenuItem("Copiar número", icon = OrvyaIcon.copy) { pubCopy(context, n, "Número do processo copiado.", toasts) })
        s.matterId?.let { m -> add(MenuItem("Abrir processo", icon = "briefcase") { router.push(AppRoute.Matter(m)) }) }
        if (canCreate && s.status == "FAILED" && s.canRetry != false) {
            add(MenuItem(if (s.isLink) "Tentar sincronizar novamente" else "Tentar novamente", icon = "arrow.clockwise") { scope.launch { operate(LawsuitSearchOperation.RETRY, listOf(s)) } })
        }
        if (canCreate && s.canPauseSearch) add(MenuItem("Pausar busca", icon = "pause") { scope.launch { operate(LawsuitSearchOperation.PAUSE, listOf(s)) } })
        if (canCreate && s.canResumeSearch) add(MenuItem("Retomar busca", icon = "play") { scope.launch { operate(LawsuitSearchOperation.RESUME, listOf(s)) } })
        if (!readOnly && s.canManageSearch) add(MenuItem("Remover busca", icon = OrvyaIcon.delete, destructive = true) { toRemove = s })
    }

    OrvyaScreen(
        title = "Monitor de buscas",
        search = if (enabled) ScreenSearch(
            searchText,
            { searchText = it },
            if (group == LawsuitSearchGroup.LINKS) "Número CNJ" else "Número CNJ ou OAB",
            onSubmit = { query = searchText.trim().take(40) },
        ) else null,
        actions = {
            if (enabled) {
                // Sem buscas na aba, não há o que selecionar.
                if (!readOnly && (selecting || loader.items.isNotEmpty())) {
                    TopBarTextButton(if (selecting) "OK" else "Selecionar", Modifier.testTag("lawsuit.selecionar")) {
                        selecting = !selecting
                        if (!selecting) selection = emptySet()
                    }
                }
                TopBarIconButton("plus", "Buscar processos", Modifier.testTag("lawsuit.novo"), enabled = canCreate) { openNew() }
            }
        },
        bottomBar = if (enabled && selecting) ({
            // Como na agenda e na lixeira: selecionar todas à esquerda e o menu das ações (com os ícones da linha) à direita.
            val items = loader.items
            val all = items.isNotEmpty() && selection.size == items.size
            TopBarTextButton(if (all) "Limpar seleção" else "Selecionar todas", enabled = items.isNotEmpty() && !busy) {
                selection = if (selection.size == items.size) emptySet() else items.map { it.id }.toSet()
            }
            Spacer(Modifier.weight(1f))
            val retry = selectedRows.filter { canCreate && it.status == "FAILED" && it.canRetry != false }
            val pause = selectedRows.filter { canCreate && it.canPauseSearch }
            val resume = selectedRows.filter { canCreate && it.canResumeSearch }
            MenuButton(
                listOf(
                    MenuItem("Tentar novamente (${retry.size})", icon = "arrow.clockwise", enabled = retry.isNotEmpty()) { scope.launch { operate(LawsuitSearchOperation.RETRY, retry) } },
                    MenuItem("Pausar buscas (${pause.size})", icon = "pause", enabled = pause.isNotEmpty()) { scope.launch { operate(LawsuitSearchOperation.PAUSE, pause) } },
                    MenuItem("Retomar buscas (${resume.size})", icon = "play", enabled = resume.isNotEmpty()) { scope.launch { operate(LawsuitSearchOperation.RESUME, resume) } },
                    MenuItem("Remover buscas (${removableRows.size})", icon = OrvyaIcon.delete, destructive = true, enabled = removableRows.isNotEmpty()) { confirmBulkRemove = true },
                ),
                Modifier.testTag("lawsuit.lote"),
            ) { open ->
                TopBarTextButton("Ações (${selectedRows.size})", enabled = selectedRows.isNotEmpty() && !busy, onClick = open)
            }
        }) else null,
    ) {
        if (!enabled) {
            PubLockedView("Busca automática indisponível", "A busca automática de processos está desativada para o seu escritório.")
        } else {
            Box(Modifier.fillMaxSize()) {
                RefreshBox({ loader.reload(); track(loader.items.toList()) }) {
                    LazyColumn(Modifier.fillMaxSize().testTag("lawsuit.lista")) {
                        item(key = "__tabs") {
                            SegmentedControl(
                                LawsuitSearchGroup.entries.map { ChoiceOption(it, shortLabel(it)) },
                                group,
                                { group = it },
                                Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 8.dp).testTag("lawsuit.abas"),
                            )
                        }
                        item(key = "__status") {
                            if (group != LawsuitSearchGroup.LINKS) {
                                FormPicker(
                                    "Situação",
                                    listOf(ChoiceOption<LawsuitSearchStatusFilter?>(null, "Todas as situações")) +
                                        LawsuitSearchStatusFilter.entries.map { ChoiceOption<LawsuitSearchStatusFilter?>(it, it.label) },
                                    status,
                                    { status = it },
                                    Modifier.testTag("lawsuit.situacao"),
                                )
                            } else {
                                loader.total?.let { total ->
                                    Text(
                                        "${PubText.count(total, "processo", "processos")} em monitoramento",
                                        style = Orvya.type.footnote,
                                        color = Orvya.colors.graphite,
                                        modifier = Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 10.dp),
                                    )
                                    RowDivider()
                                }
                            }
                        }
                        when {
                            !loader.loadedOnce && loader.isLoading -> item(key = "__loading") {
                                Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { ProgressSpinner() }
                            }
                            loader.error != null && loader.items.isEmpty() -> item(key = "__error") {
                                Box(Modifier.fillParentMaxHeight(0.7f)) { ErrorStateView(loader.error!!) { loader.reload() } }
                            }
                            loader.items.isEmpty() && loader.loadedOnce -> item(key = "__empty") {
                                Box(Modifier.fillParentMaxHeight(0.7f)) {
                                    when {
                                        query.isNotEmpty() || (group != LawsuitSearchGroup.LINKS && status != null) ->
                                            EmptyStateView("Nenhum registro encontrado", icon = "magnifyingglass")
                                        group == LawsuitSearchGroup.LINKS -> EmptyStateView(
                                            "Nenhum processo em monitoramento",
                                            "Vincule um processo ao tribunal para acompanhá-lo aqui.",
                                            "dot.radiowaves.left.and.right",
                                        )
                                        else -> StateMessageView("Nenhuma consulta feita", null, "magnifyingglass") {
                                            PillButton("Buscar processos", Modifier.widthIn(max = 260.dp), enabled = canCreate) { openNew() }
                                        }
                                    }
                                }
                            }
                            else -> {
                                itemsIndexed(loader.items, key = { _, s -> s.id }) { _, s ->
                                    Column {
                                        ListRow(
                                            Modifier.testTag("lawsuit.item"),
                                            onClick = {
                                                if (selecting) {
                                                    selection = if (s.id in selection) selection - s.id else selection + s.id
                                                } else {
                                                    navigator.push { PushRoutes { LawsuitSearchDetailView(s.id, canCreate) } }
                                                }
                                            },
                                            actions = if (selecting) emptyList() else rowActions(s),
                                        ) {
                                            if (selecting) {
                                                SelectionMark(s.id in selection)
                                                Spacer(Modifier.width(12.dp))
                                            }
                                            LawsuitSearchRow(s, zone, Modifier.weight(1f))
                                        }
                                        RowDivider()
                                    }
                                    LaunchedEffect(s.id) { loader.loadMoreIfNeeded(s) }
                                }
                                if (loader.isLoadingMore) {
                                    item(key = "__more") {
                                        Box(Modifier.fillMaxWidth().padding(16.dp), contentAlignment = Alignment.Center) { ProgressSpinner() }
                                    }
                                }
                            }
                        }
                    }
                }
                if (busy) PubBusyOverlay()
            }
        }
    }

    val single = toRemove
    OrvyaDialog(
        single != null, { toRemove = null }, "Remover busca?", LAWSUIT_REMOVE_MESSAGE,
        listOf(
            DialogButton("Remover", DialogRole.DESTRUCTIVE) { single?.let { s -> scope.launch { operate(LawsuitSearchOperation.REMOVE, listOf(s)) } } },
            DialogButton("Cancelar", DialogRole.CANCEL),
        ),
    )
    // Só as que a pessoa pode remover, como no item "Remover buscas (n)" do menu.
    OrvyaDialog(
        confirmBulkRemove, { confirmBulkRemove = false }, "Remover ${PubText.count(removableRows.size, "busca", "buscas")}?", LAWSUIT_REMOVE_MESSAGE,
        listOf(
            DialogButton("Remover buscas", DialogRole.DESTRUCTIVE) { scope.launch { operate(LawsuitSearchOperation.REMOVE, removableRows) } },
            DialogButton("Cancelar", DialogRole.CANCEL),
        ),
    )
}

private fun shortLabel(g: LawsuitSearchGroup): String = when (g) {
    LawsuitSearchGroup.INDIVIDUAL -> "Processual"
    LawsuitSearchGroup.BATCH -> "Advogado"
    LawsuitSearchGroup.LINKS -> "Monitorados"
}

/** Linha do Monitor: data, busca (número, OAB ou processo), tipo/fonte, situação e resultados. */
@Composable
private fun LawsuitSearchRow(s: LawsuitSearch, zone: ZoneId, modifier: Modifier = Modifier) {
    val c = Orvya.colors
    val (label, tone) = s.situation
    Column(modifier, verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Row(verticalAlignment = Alignment.Top) {
            Text(
                s.title,
                style = Orvya.type.subheadline.w(FontWeight.SemiBold).monospacedDigits(),
                color = c.ink,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f),
            )
            Spacer(Modifier.width(8.dp))
            StatusBadge(label, tone.statusTone)
        }
        Text(
            if (s.isLink) (s.matterTitle ?: "Processo cadastrado") else s.kindLabel,
            style = Orvya.type.footnote,
            color = c.graphite,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis,
        )
        val meta = listOfNotNull(s.sourceLabel, s.createdAt?.let { "${if (s.isLink) "desde " else ""}${BR.dateTime(it, zone)}" })
        if (meta.isNotEmpty()) {
            Text(meta.joinToString(" · "), style = Orvya.type.caption, color = c.graphite, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(s.resultSummary, style = Orvya.type.caption, color = c.ink)
            if (s.isPending) {
                Spacer(Modifier.width(6.dp))
                ProgressSpinner(size = 12.dp)
            }
        }
    }
}
