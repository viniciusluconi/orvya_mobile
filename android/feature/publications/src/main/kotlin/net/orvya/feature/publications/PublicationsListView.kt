package net.orvya.feature.publications

import net.orvya.kit.nilIfBlank
import net.orvya.kit.CaptainUrgency
import net.orvya.kit.CaptainTriageSummary
import net.orvya.kit.CaptainService
import net.orvya.core.captain.rememberCaptainStatus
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
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import java.time.ZoneId
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import net.orvya.core.nav.HideTabBar
import net.orvya.core.nav.LocalNavigator
import net.orvya.core.nav.LocalRoutePresentation
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.nav.RoutePresentation
import net.orvya.core.nav.ScreenSearch
import net.orvya.core.nav.TopBarIconButton
import net.orvya.core.nav.TopBarTextButton
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.state.rememberPagedLoader
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.theme.monospacedDigits
import net.orvya.core.theme.w
import net.orvya.core.ui.BannerView
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.DialogButton
import net.orvya.core.ui.DialogRole
import net.orvya.core.ui.EmptyStateView
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.ListRow
import net.orvya.core.ui.LoadingStateView
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.OrvyaDialog
import net.orvya.core.ui.OrvyaDropdown
import net.orvya.core.ui.OrvyaIcon
import net.orvya.core.ui.PillButton
import net.orvya.core.ui.PillKind
import net.orvya.core.ui.ProgressSpinner
import net.orvya.core.ui.RefreshBox
import net.orvya.core.ui.RowDivider
import net.orvya.core.ui.SegmentedControl
import net.orvya.core.ui.SelectionMark
import net.orvya.core.ui.StateMessageView
import net.orvya.core.ui.StatusBadge
import net.orvya.core.ui.TextLinkButton
import net.orvya.core.ui.sfIcon
import net.orvya.feature.publications.data.Publication
import net.orvya.feature.publications.data.PublicationCounts
import net.orvya.feature.publications.data.PublicationPeriod
import net.orvya.feature.publications.data.PublicationStatus
import net.orvya.feature.publications.data.PublicationsService
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.OfficeAction
import net.orvya.kit.SaoPaulo
import net.orvya.kit.can
import net.orvya.kit.userMessage

/** Aba, busca e período da lista de onde a publicação foi aberta (a página navega pela mesma lista). */
internal data class PublicationListContext(val status: PublicationStatus, val query: String, val period: PublicationPeriod)

/** Ações de tratamento em lote (sem endpoint em lote: uma chamada por publicação, cinco por vez). */
internal enum class PublicationBulkAction {
    COMPLETE, DISCARD, RESTORE, EXCLUDE;

    val running: String
        get() = when (this) {
            COMPLETE -> "Concluindo"
            DISCARD -> "Dispensando"
            RESTORE -> "Restaurando"
            EXCLUDE -> "Excluindo do aplicativo"
        }

    fun done(n: Int): String {
        val noun = if (n == 1) "publicação" else "publicações"
        return when (this) {
            COMPLETE -> "$n $noun ${if (n == 1) "concluída" else "concluídas"} com sucesso."
            DISCARD -> "$n $noun ${if (n == 1) "dispensada" else "dispensadas"} com sucesso."
            RESTORE -> "$n $noun ${if (n == 1) "restaurada" else "restauradas"} com sucesso."
            EXCLUDE -> "$n $noun ${if (n == 1) "excluída do aplicativo" else "excluídas do aplicativo"} com sucesso."
        }
    }

    suspend fun run(svc: PublicationsService, id: String) {
        when (this) {
            COMPLETE -> svc.complete(id)
            DISCARD -> svc.discard(id)
            RESTORE -> svc.restore(id)
            EXCLUDE -> svc.exclude(id)
        }
    }
}

/** Fila de "Adicionar atividades" em lote: cada publicação é revisada no formulário de conclusão. */
internal data class PublicationQueue(val ids: List<String>, val token: Long = System.nanoTime())

private data class RowConfirm(val action: PublicationBulkAction, val publication: Publication)

/** Os links da página aberta a partir da lista (processo, atividade) empilham na mesma pilha. */
@Composable
internal fun PushRoutes(content: @Composable () -> Unit) =
    CompositionLocalProvider(LocalRoutePresentation provides RoutePresentation.PUSH, content = content)

/** Publicações: Recebidas → Concluídas | Dispensadas, com contadores, período, busca, seleção e tratamento em lote. */
@Composable
internal fun PublicationsListScreen() {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val context = LocalContext.current
    val navigator = LocalNavigator.current
    val scope = rememberCoroutineScope()
    val service = remember(session.client) { PublicationsService(session.client) }

    var status by remember { mutableStateOf(PublicationStatus.RECEIVED) }
    var searchText by remember { mutableStateOf("") }
    var query by remember { mutableStateOf("") }
    var period by remember { mutableStateOf(PublicationPeriod.ALL) }
    var counts by remember { mutableStateOf<PublicationCounts?>(null) }
    var countsError by remember { mutableStateOf<Throwable?>(null) }
    var selection by remember { mutableStateOf(setOf<String>()) }
    var selecting by remember { mutableStateOf(false) }
    var showImport by remember { mutableStateOf(false) }
    var importLocked by remember { mutableStateOf(false) }
    var bulkBusy by remember { mutableStateOf(false) }
    var selectingAll by remember { mutableStateOf(false) }
    var pendingConfirm by remember { mutableStateOf<PublicationBulkAction?>(null) }
    var rowConfirm by remember { mutableStateOf<RowConfirm?>(null) }
    var activitiesQueue by remember { mutableStateOf<PublicationQueue?>(null) }
    var flowLocked by remember { mutableStateOf(false) }

    val me = session.me
    val readOnly = me?.isReadOnly == true
    val featureOff = me?.feature("publications") == false
    val canAccess = session.member?.can(OfficeAction.PUBLICATIONS_ACCESS) == true
    val allowed = canAccess && !featureOff
    val selectable = status != PublicationStatus.ASSIGNED && !readOnly
    val noPlan = (me?.plan?.limits?.publicationNames ?: 0.0) == 0.0
    val listContext = PublicationListContext(status, query, period)
    val zone: ZoneId = me?.timeZone ?: SaoPaulo

    val loader = rememberPagedLoader(listContext, session.contextVersion, autoLoad = allowed, key = { it.id }) { cursor ->
        service.list(status = listContext.status, query = listContext.query, period = listContext.period, limit = 20, cursor = cursor)
    }

    suspend fun loadCounts() {
        try {
            counts = service.counts().also { PublicationsBadge.update(it) }
            countsError = null
        } catch (e: ApiError.Cancelled) {
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            countsError = e
        }
    }

    suspend fun refreshAll() {
        loadCounts()
        loader.reload()
    }

    LaunchedEffect(session.contextVersion, allowed) { if (allowed) loadCounts() }
    LaunchedEffect(listContext) { selection = emptySet() }
    // A busca vale ao parar de digitar (350 ms), como nas demais listagens.
    LaunchedEffect(searchText) {
        delay(350)
        val trimmed = searchText.trim()
        if (trimmed != query) query = trimmed
    }
    // Concluídas não têm seleção: sai do modo de seleção.
    LaunchedEffect(status) { if (!selectable && selecting) selecting = false }
    HideTabBar(selecting)

    // Triagem guardada do Captain (urgência e resumo), lida sem gastar créditos para as publicações carregadas (também sem
    // créditos no mês); falha ou Captain indisponível deixam a lista como sempre.
    val captain = rememberCaptainStatus()
    var triages by remember(session.contextVersion) { mutableStateOf<Map<String, CaptainTriageSummary>>(emptyMap()) }
    var triageAsked by remember(session.contextVersion) { mutableStateOf<Set<String>>(emptySet()) }
    val loadedIds = loader.items.map { it.id }
    LaunchedEffect(loadedIds, captain?.visible) {
        if (captain?.visible != true) return@LaunchedEffect
        val missing = loadedIds.filter { it !in triageAsked }
        if (missing.isEmpty()) return@LaunchedEffect
        triageAsked = triageAsked + missing
        try {
            triages = triages + CaptainService(session.client).triageList(missing)
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (_: Throwable) {
        }
    }

    fun orderedSelection(): List<String> {
        val ids = loader.items.map { it.id }
        val inList = ids.filter { it in selection }
        return inList + selection.filter { it !in ids }.sorted()
    }

    suspend fun runSingle(action: PublicationBulkAction, p: Publication) {
        try {
            action.run(service, p.id)
            toasts.success(
                when (action) {
                    PublicationBulkAction.COMPLETE -> "A publicação foi concluída."
                    PublicationBulkAction.DISCARD -> "A publicação foi dispensada."
                    PublicationBulkAction.RESTORE -> "A publicação voltou para Recebidas."
                    PublicationBulkAction.EXCLUDE -> "A publicação foi excluída do aplicativo."
                },
            )
            loader.remove(p.id)
            loadCounts()
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            toasts.error(e)
        }
    }

    /** Cinco por vez; as que falham continuam selecionadas. */
    suspend fun runBulk(action: PublicationBulkAction) {
        if (bulkBusy || readOnly) return
        val ids = orderedSelection()
        if (ids.isEmpty()) return
        bulkBusy = true
        val failed = mutableListOf<String>()
        var firstError: String? = null
        for (chunk in ids.chunked(5)) {
            val results = coroutineScope {
                chunk.map { id ->
                    async {
                        try {
                            action.run(service, id)
                            id to null
                        } catch (e: kotlinx.coroutines.CancellationException) {
                            throw e
                        } catch (e: Throwable) {
                            id to e.userMessage
                        }
                    }
                }.awaitAll()
            }
            for ((id, message) in results) if (message != null) {
                failed += id
                if (firstError == null) firstError = message
            }
        }
        bulkBusy = false
        val ok = ids.size - failed.size
        when {
            failed.isEmpty() -> toasts.success(action.done(ok))
            ok > 0 -> toasts.error(
                "$ok de ${ids.size} publicações alteradas. ${failed.size} não ${if (failed.size == 1) "pôde ser alterada" else "puderam ser alteradas"}: ${firstError ?: ""}. As que falharam permanecem selecionadas.",
            )
            else -> toasts.error(
                if (failed.size == 1) "A publicação não foi alterada. ${firstError ?: ""}" else "Nenhuma das ${failed.size} publicações foi alterada. ${firstError ?: ""}",
            )
        }
        selection = failed.toSet()
        if (failed.isEmpty()) selecting = false
        refreshAll()
    }

    /** "Selecionar todos os resultados": percorre as páginas da lista atual (100 por vez). */
    suspend fun selectAll() {
        selectingAll = true
        val ctx = listContext
        var cursor: String? = null
        val ids = mutableSetOf<String>()
        try {
            do {
                val page = service.list(status = ctx.status, query = ctx.query, period = ctx.period, limit = 100, cursor = cursor)
                ids += page.items.map { it.id }
                cursor = page.nextCursor
            } while (cursor != null)
            selection = ids
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            toasts.error(e)
        } finally {
            selectingAll = false
        }
    }

    fun openSettings() = navigator.push { PublicationSettingsView() }

    fun tabTitle(s: PublicationStatus): String {
        val c = counts?.count(s) ?: return s.tabLabel
        return "${s.tabLabel} ($c)"
    }

    fun rowActions(p: Publication): List<MenuItem> = buildList {
        p.processNumber?.let { n ->
            add(MenuItem("Copiar número do processo", icon = OrvyaIcon.copy) { pubCopy(context, n, "Número do processo copiado.", toasts) })
        }
        if (!readOnly) {
            if (p.statusValue == PublicationStatus.RECEIVED) {
                add(MenuItem("Concluir", icon = OrvyaIcon.complete) { scope.launch { runSingle(PublicationBulkAction.COMPLETE, p) } })
                add(MenuItem("Dispensar", icon = "archivebox") { rowConfirm = RowConfirm(PublicationBulkAction.DISCARD, p) })
            }
            if (p.statusValue == PublicationStatus.REJECTED) {
                add(MenuItem("Restaurar", icon = "arrow.uturn.backward") { scope.launch { runSingle(PublicationBulkAction.RESTORE, p) } })
            }
            if (p.statusValue != PublicationStatus.ASSIGNED) {
                add(MenuItem("Não é do escritório (excluir)", icon = OrvyaIcon.delete, destructive = true) {
                    rowConfirm = RowConfirm(PublicationBulkAction.EXCLUDE, p)
                })
            }
        }
    }

    OrvyaScreen(
        title = "Publicações",
        search = if (allowed && counts?.isEmpty == false) ScreenSearch(searchText, { searchText = it }, "Buscar publicações", onSubmit = { query = searchText.trim() }) else null,
        actions = {
            if (allowed) {
                // Como nas demais listas: "Selecionar" fica no menu (com o ícone da seleção) e, na seleção, só o "OK".
                if (selecting) {
                    TopBarTextButton("OK", Modifier.testTag("publications.selecaoFim"), enabled = !bulkBusy) {
                        selecting = false
                        selection = emptySet()
                    }
                } else {
                    var menu by remember { mutableStateOf(false) }
                    Box {
                        TopBarIconButton("ellipsis", "Mais opções", Modifier.testTag("publications.menu")) { menu = true }
                        OrvyaDropdown(
                            menu,
                            { menu = false },
                            buildList {
                                PublicationPeriod.entries.forEach { p ->
                                    add(MenuItem(p.label, checked = period == p) { period = p })
                                }
                                add(MenuItem("Importar publicações", icon = "square.and.arrow.down", enabled = !readOnly, dividerBefore = true, testTag = "publications.importar") { showImport = true })
                                add(MenuItem("Configurar publicações", icon = "gearshape", testTag = "publications.configurar") { openSettings() })
                                if (selectable && loader.items.isNotEmpty()) {
                                    add(MenuItem("Selecionar", icon = OrvyaIcon.select, dividerBefore = true, testTag = "publications.selecionar") { selecting = true })
                                }
                            },
                        )
                    }
                }
            }
        },
        bottomBar = if (allowed && selecting && selectable) ({
            val disabled = selection.isEmpty() || bulkBusy
            if (status == PublicationStatus.RECEIVED) {
                TopBarTextButton("Atividades", Modifier.testTag("publications.lote.atividades"), enabled = !disabled) {
                    activitiesQueue = PublicationQueue(orderedSelection())
                }
                Spacer(Modifier.weight(1f))
                TopBarTextButton("Concluir", Modifier.testTag("publications.lote.concluir"), enabled = !disabled) {
                    scope.launch { runBulk(PublicationBulkAction.COMPLETE) }
                }
                Spacer(Modifier.weight(1f))
                TopBarTextButton("Dispensar", enabled = !disabled) { pendingConfirm = PublicationBulkAction.DISCARD }
            } else {
                TopBarTextButton("Restaurar", enabled = !disabled) { scope.launch { runBulk(PublicationBulkAction.RESTORE) } }
            }
            Spacer(Modifier.weight(1f))
            TopBarTextButton("Excluir", enabled = !disabled, color = Orvya.colors.statusDanger) { pendingConfirm = PublicationBulkAction.EXCLUDE }
        }) else null,
    ) {
        when {
            featureOff -> PubLockedView("Indisponível no seu plano", "As publicações não estão incluídas no plano do escritório.")
            !canAccess -> PubLockedView("Você não tem acesso às publicações", "Seu perfil não permite ver publicações. Fale com o administrador do escritório.")
            counts == null && countsError == null -> LoadingStateView()
            counts == null && countsError != null -> ErrorStateView(countsError!!) { refreshAll() }
            counts?.isEmpty == true -> RefreshBox({ refreshAll() }) {
                Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState())) {
                    StateMessageView(
                        "Receba e trate as publicações do seu escritório",
                        "Cadastre os nomes a acompanhar nos diários oficiais.",
                        "newspaper",
                    ) {
                        // Botões do design system (principal e secundário), na largura dos estados de erro.
                        PillButton("Configurar publicações", Modifier.widthIn(max = 260.dp).testTag("publications.configurar.vazio")) { openSettings() }
                        if (!readOnly) {
                            Spacer(Modifier.size(10.dp))
                            PillButton("Importar publicações", Modifier.widthIn(max = 260.dp), kind = PillKind.SECONDARY) { showImport = true }
                        }
                    }
                }
            }
            else -> Box(Modifier.fillMaxSize()) {
                RefreshBox({ refreshAll() }) {
                    LazyColumn(Modifier.fillMaxSize().testTag("publications.lista")) {
                        item(key = "__tabs") {
                            SegmentedControl(
                                PublicationStatus.entries.map { ChoiceOption(it, tabTitle(it)) },
                                status,
                                { status = it },
                                Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 8.dp).testTag("publications.abas"),
                            )
                        }
                        if (noPlan) {
                            item(key = "__noplan") {
                                BannerView(
                                    "A captura automática é dos planos pagos. A importação continua disponível.",
                                    tone = StatusTone.INFO,
                                    icon = "info.circle",
                                    modifier = Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 4.dp),
                                )
                            }
                        }
                        if (period != PublicationPeriod.ALL) {
                            item(key = "__period") {
                                Row(
                                    Modifier.fillMaxWidth().padding(start = OrvyaLayout.margin, end = 4.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    Icon(sfIcon("calendar"), contentDescription = null, tint = Orvya.colors.icon, modifier = Modifier.size(16.dp))
                                    Spacer(Modifier.width(6.dp))
                                    Text(period.label, style = Orvya.type.footnote, color = Orvya.colors.ink, modifier = Modifier.weight(1f))
                                    TextLinkButton("Limpar", Modifier.padding(horizontal = 12.dp), style = Orvya.type.footnote) { period = PublicationPeriod.ALL }
                                }
                            }
                        }
                        val total = loader.total
                        if (selecting && selectable && total != null && total > 0) {
                            item(key = "__selection") {
                                Row(
                                    Modifier.fillMaxWidth().heightIn(min = 44.dp).padding(start = OrvyaLayout.margin, end = 4.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    Text(
                                        if (selection.isEmpty()) "Nenhuma selecionada" else PubText.count(selection.size, "selecionada", "selecionadas"),
                                        style = Orvya.type.footnote,
                                        color = Orvya.colors.graphite,
                                        modifier = Modifier.weight(1f),
                                    )
                                    when {
                                        selectingAll -> ProgressSpinner(Modifier.padding(horizontal = 12.dp))
                                        selection.size < total -> TextLinkButton(
                                            "Selecionar todas ($total)",
                                            Modifier.padding(horizontal = 12.dp).testTag("publications.selecionarTodas"),
                                            style = Orvya.type.footnote,
                                        ) { scope.launch { selectAll() } }
                                        else -> TextLinkButton("Limpar seleção", Modifier.padding(horizontal = 12.dp), style = Orvya.type.footnote) { selection = emptySet() }
                                    }
                                }
                                RowDivider()
                            }
                        }
                        when {
                            !loader.loadedOnce && loader.isLoading -> item(key = "__loading") {
                                Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { ProgressSpinner() }
                            }
                            loader.error != null && loader.items.isEmpty() -> item(key = "__error") {
                                Box(Modifier.fillParentMaxHeight(0.7f)) { ErrorStateView(loader.error!!) { loader.reload() } }
                            }
                            loader.items.isEmpty() -> item(key = "__empty") {
                                Box(Modifier.fillParentMaxHeight(0.7f)) {
                                    when {
                                        query.isNotEmpty() || period != PublicationPeriod.ALL ->
                                            EmptyStateView("Nenhuma publicação encontrada", icon = "magnifyingglass")
                                        status == PublicationStatus.RECEIVED ->
                                            EmptyStateView("Tudo tratado por aqui!", "Não há publicações aguardando tratamento.", "checkmark.seal")
                                        else -> EmptyStateView(
                                            if (status == PublicationStatus.ASSIGNED) "Nenhuma publicação concluída" else "Nenhuma publicação dispensada",
                                            icon = "newspaper",
                                        )
                                    }
                                }
                            }
                            else -> {
                                itemsIndexed(loader.items, key = { _, p -> p.id }) { _, p ->
                                    Column {
                                        ListRow(
                                            Modifier.testTag("publications.item"),
                                            onClick = {
                                                if (selecting && selectable) {
                                                    selection = if (p.id in selection) selection - p.id else selection + p.id
                                                } else {
                                                    val ctx = listContext
                                                    navigator.push { PushRoutes { PublicationDetailScreen(p.id, ctx) } }
                                                }
                                            },
                                            actions = if (selecting) emptyList() else rowActions(p),
                                        ) {
                                            if (selecting && selectable) {
                                                SelectionMark(p.id in selection)
                                                Spacer(Modifier.width(12.dp))
                                            }
                                            PublicationRow(p, zone, Modifier.weight(1f), triages[p.id])
                                        }
                                        RowDivider()
                                    }
                                    LaunchedEffect(p.id) { loader.loadMoreIfNeeded(p) }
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
                if (bulkBusy) PubBusyOverlay("Atualizando publicações…")
            }
        }
    }

    OrvyaSheet(visible = showImport, onDismiss = { showImport = false }, dismissEnabled = !importLocked) {
        PublicationImportSheet(onLockChange = { importLocked = it }, onClose = { showImport = false; importLocked = false }) {
            status = PublicationStatus.RECEIVED
            scope.launch { refreshAll() }
        }
    }
    OrvyaSheet(item = activitiesQueue, onDismiss = { activitiesQueue = null }, dismissEnabled = !flowLocked) { queue ->
        PublicationBulkActivitiesFlow(queue, onLockChange = { flowLocked = it }, onClose = { activitiesQueue = null; flowLocked = false }) { id ->
            selection = selection - id
            scope.launch { refreshAll() }
        }
    }

    val confirm = pendingConfirm
    OrvyaDialog(
        visible = confirm != null,
        onDismiss = { pendingConfirm = null },
        title = confirmTitle(confirm, selection.size),
        message = confirm?.let { confirmMessage(it, selection.size) },
        buttons = listOf(
            DialogButton(
                if (confirm == PublicationBulkAction.EXCLUDE) "Excluir do aplicativo" else "Dispensar",
                if (confirm == PublicationBulkAction.EXCLUDE) DialogRole.DESTRUCTIVE else DialogRole.DEFAULT,
            ) { confirm?.let { a -> scope.launch { runBulk(a) } } },
            DialogButton("Cancelar", DialogRole.CANCEL),
        ),
    )
    val single = rowConfirm
    OrvyaDialog(
        visible = single != null,
        onDismiss = { rowConfirm = null },
        title = confirmTitle(single?.action, 1),
        message = single?.let { confirmMessage(it.action, 1) },
        buttons = listOf(
            DialogButton(
                if (single?.action == PublicationBulkAction.EXCLUDE) "Excluir do aplicativo" else "Dispensar",
                if (single?.action == PublicationBulkAction.EXCLUDE) DialogRole.DESTRUCTIVE else DialogRole.DEFAULT,
            ) { single?.let { item -> scope.launch { runSingle(item.action, item.publication) } } },
            DialogButton("Cancelar", DialogRole.CANCEL),
        ),
    )
}

private fun confirmTitle(action: PublicationBulkAction?, count: Int): String = when (action) {
    PublicationBulkAction.EXCLUDE -> if (count > 1) "Estas $count publicações não são do escritório?" else "Esta publicação não é do escritório?"
    else -> if (count > 1) "Dispensar $count publicações?" else "Dispensar publicação?"
}

private fun confirmMessage(action: PublicationBulkAction, count: Int): String {
    if (action == PublicationBulkAction.EXCLUDE) {
        return "Use quando ${if (count > 1) "elas chegaram" else "ela chegou"} por engano (homônimo ou outro advogado). " +
            "${if (count > 1) "As publicações serão excluídas" else "A publicação será excluída"} do aplicativo e não voltará nas próximas capturas. " +
            "Esta ação não pode ser desfeita."
    }
    return if (count > 1) "Elas ficarão na aba Dispensadas e poderão ser restauradas." else "Ela ficará na aba Dispensadas e poderá ser restaurada."
}

/**
 * Resumo da triagem do Captain na linha da lista, numa caixinha roxa suave (cantos 8, respiro 8): a marca, o ato em peso
 * médio, " · prazo sugerido até dd/mm" no roxo do Captain e o resumo em cinza (até 2 linhas).
 */
@Composable
private fun CaptainTriageBox(t: CaptainTriageSummary) {
    val c = Orvya.colors
    val act = t.actLabel.nilIfBlank
    val due = t.deadline?.date
    val summary = t.summary.nilIfBlank
    if (act == null && due == null && summary == null) return
    val purple = net.orvya.core.ui.CaptainColors.accent()
    val spoken = listOfNotNull(act, due?.let { "prazo sugerido até ${BR.date(it)}" }, summary).joinToString(". ")
    val shape = androidx.compose.foundation.shape.RoundedCornerShape(8.dp)
    Row(
        Modifier.fillMaxWidth().background(net.orvya.core.ui.CaptainColors.soft(), shape).padding(8.dp)
            .clearAndSetSemantics { contentDescription = "Captain: $spoken" }.testTag("publications.item.captain"),
        verticalAlignment = Alignment.Top,
    ) {
        net.orvya.core.ui.CaptainMark(14.dp, Modifier.padding(top = 2.dp))
        Spacer(Modifier.width(6.dp))
        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
            if (act != null || due != null) {
                Text(
                    buildAnnotatedString {
                        act?.let { withStyle(SpanStyle(fontWeight = FontWeight.Medium, color = c.ink)) { append(it) } }
                        due?.let {
                            withStyle(SpanStyle(color = purple)) {
                                append((if (act != null) " · prazo sugerido até " else "Prazo sugerido até ") + BR.format(it, "dd/MM"))
                            }
                        }
                    },
                    style = Orvya.type.footnote,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            summary?.let { Text(it, style = Orvya.type.footnote, color = c.graphite, maxLines = 2, overflow = TextOverflow.Ellipsis) }
        }
    }
}

/** Linha da lista: data, diário, processo (vinculado ou sugerido), situação, trecho e atividades criadas. */
@Composable
internal fun PublicationRow(p: Publication, zone: ZoneId, modifier: Modifier = Modifier, triage: CaptainTriageSummary? = null) {
    val c = Orvya.colors
    Column(modifier, verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(BR.date(p.publishedAt, zone), style = Orvya.type.subheadline.w(FontWeight.SemiBold), color = c.ink)
            if (!p.journal.isNullOrEmpty()) {
                Spacer(Modifier.width(8.dp))
                Text(p.journal, style = Orvya.type.subheadline, color = c.graphite, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false))
            }
            Spacer(Modifier.weight(1f))
            val s = p.statusValue
            if (triage != null && (s == null || s == PublicationStatus.RECEIVED)) {
                Spacer(Modifier.width(8.dp))
                StatusBadge(CaptainUrgency.label(triage.urgency), captainUrgencyTone(triage.urgency), filled = triage.urgency == "ALTA", modifier = Modifier.testTag("publications.item.urgencia"))
            }
            if (s != null && s != PublicationStatus.RECEIVED) {
                Spacer(Modifier.width(8.dp))
                StatusBadge(s.label, s.tone)
            }
        }
        val number = p.processNumber
        val m = p.matter
        if (number != null) {
            Text(
                if (m != null) m.fullTitle(number) else number,
                style = Orvya.type.footnote.monospacedDigits(),
                color = if (m != null) c.brandPrimary else c.ink,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
        } else if (m != null) {
            Text(m.fullTitle(), style = Orvya.type.footnote, color = c.brandPrimary, maxLines = 2, overflow = TextOverflow.Ellipsis)
        }
        triage?.let { t -> CaptainTriageBox(t) }
        val excerpt = PubText.excerpt(p.content)
        Text(
            excerpt.ifEmpty { "Conteúdo da publicação não informado." },
            style = Orvya.type.subheadline,
            color = if (excerpt.isEmpty()) c.graphite else c.ink,
            maxLines = 3,
            overflow = TextOverflow.Ellipsis,
        )
        val notes = buildList {
            if (p.matter != null) {
                if (p.activitiesCount > 0) add(if (p.activitiesCount == 1) "1 atividade criada" else "${p.activitiesCount} atividades criadas")
            } else if (p.statusValue == PublicationStatus.RECEIVED && p.cnjNumber != null) {
                add(if (p.matterSuggestion != null) "Processo com o mesmo número encontrado." else "Nenhum processo cadastrado com este número.")
            }
            val who = p.treatedByName
            val at = p.treatedAt
            if (who != null && at != null && p.statusValue != PublicationStatus.RECEIVED) {
                add("${if (p.statusValue == PublicationStatus.ASSIGNED) "Concluída" else "Dispensada"} por $who em ${BR.dateTime(at, zone)}")
            }
        }
        if (notes.isNotEmpty()) {
            Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                notes.forEach { Text(it, style = Orvya.type.caption, color = c.graphite) }
            }
        }
    }
}
