package net.orvya.feature.activities

import net.orvya.core.captain.CaptainTopBarButton
import net.orvya.core.nav.isTabRoot
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import java.time.Duration
import java.time.Instant
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import net.orvya.core.nav.AppRoute
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.BottomSecondaryAction
import net.orvya.core.nav.HideTabBar
import net.orvya.core.nav.LocalNavigator
import net.orvya.core.nav.LocalRouter
import net.orvya.core.nav.NavIcon
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.nav.TopBarMenuButton
import net.orvya.core.nav.TopBarTextButton
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.session.SessionStore
import net.orvya.core.session.ToastCenter
import net.orvya.core.state.PagedLoader
import net.orvya.core.state.rememberPagedLoader
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.monospacedDigits
import net.orvya.core.theme.w
import net.orvya.core.ui.AvatarView
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.EmptyStateView
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.FormRow
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.InfoRow
import net.orvya.core.ui.LabeledRow
import net.orvya.core.ui.ListRow
import net.orvya.core.ui.LoadingStateView
import net.orvya.core.ui.MenuButton
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.OrvyaIcon
import net.orvya.core.ui.PillButton
import net.orvya.core.ui.ProgressSpinner
import net.orvya.core.ui.RefreshBox
import net.orvya.core.ui.RowDivider
import net.orvya.core.ui.SectionHeader
import net.orvya.core.ui.SegmentedControl
import net.orvya.core.ui.SelectionMark
import net.orvya.core.ui.StatusBadge
import net.orvya.core.ui.pressDim
import net.orvya.core.ui.sfIcon
import net.orvya.core.theme.StatusTone
import net.orvya.feature.activities.data.ActivitiesService
import net.orvya.feature.activities.data.ActivityModality
import net.orvya.feature.activities.data.ActivityRecentComment
import net.orvya.feature.activities.data.AlertCategory
import net.orvya.feature.activities.data.AlertItem
import net.orvya.feature.activities.data.AlertListQuery
import net.orvya.feature.activities.data.AlertMatterRef
import net.orvya.feature.activities.data.AlertsService
import net.orvya.feature.activities.data.HearingSuggestion
import net.orvya.kit.ActivityType
import net.orvya.kit.ApiClient
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.SuggestOption
import net.orvya.kit.nilIfBlank
import net.orvya.kit.toLocalDate
import net.orvya.kit.todayIn
import net.orvya.kit.userMessage

/**
 * Contador de avisos não lidos da aba Notificações. Consulta `GET /alerts/counts` a cada 30 s enquanto a sessão está aberta;
 * para quando a tarefa que chamou [start] é cancelada (troca de conta ou de escritório). O número do ícone do app fica com as
 * notificações do sistema (o Android não tem a contagem no ícone como o iPhone).
 */
object AlertsBadge {
    var unread by mutableIntStateOf(0)
        private set
    private var client: ApiClient? = null
    private var token = Any()

    suspend fun start(client: ApiClient) {
        val mine = Any()
        token = mine
        this.client = client
        unread = 0
        try {
            while (token === mine) {
                refresh()
                delay(30_000)
            }
        } finally {
            if (token === mine) {
                this.client = null
                unread = 0
            }
        }
    }

    /** Atualização imediata (depois de marcar avisos ou ao abrir a aba). */
    suspend fun refresh() {
        val c = client ?: return
        val mine = token
        val counts = try {
            AlertsService(c).counts()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            return
        }
        if (mine === token) unread = counts.unread
    }
}

private data class SuggestionReview(val alert: AlertItem, val suggestion: HearingSuggestion)

/**
 * Raiz da aba Notificações (`/app/alerts`): Não lidas ou Lidas, marcar uma, várias ou todas, importantes, sugestões de
 * audiência e abertura do destino de cada aviso.
 */
@Composable
internal fun AlertsScreen() {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val router = LocalRouter.current
    val navigator = LocalNavigator.current
    val scope = rememberCoroutineScope()
    val center = rememberActivityActionCenter()
    var unreadOnly by remember { mutableStateOf(true) }
    var editing by remember { mutableStateOf(false) }
    val selection = remember { mutableStateListOf<String>() }
    var busy by remember { mutableStateOf(false) }
    val pendingIds = remember { mutableStateListOf<String>() }
    var review by remember { mutableStateOf<SuggestionReview?>(null) }
    val service = AlertsService(session.client)

    val loader = rememberPagedLoader(unreadOnly, session.contextVersion, key = { it.id }) { cursor ->
        val read = if (unreadOnly) AlertListQuery.ReadFilter.UNREAD else AlertListQuery.ReadFilter.READ
        service.list(AlertListQuery(category = null, importantOnly = false, read = read, limit = 30, cursor = cursor))
    }

    suspend fun reloadAll() {
        loader.reload()
        AlertsBadge.refresh()
    }

    LaunchedEffect(unreadOnly, session.contextVersion) {
        selection.clear()
        AlertsBadge.refresh()
        // Atualiza a cada 60 s, como a página do web (o push cobre o segundo plano).
        while (true) {
            delay(60_000)
            if (!editing) reloadAll()
        }
    }
    HideTabBar(editing)

    suspend fun setRead(a: AlertItem, read: Boolean) {
        if (a.id in pendingIds) return
        pendingIds += a.id
        try {
            val updated = if (read) service.markRead(a.id, a.createdAt) else service.markUnread(a.id)
            // Continua no lugar, na nova situação, até a lista ser recarregada.
            loader.replace(a.applying(updated))
            AlertsBadge.refresh()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            toasts.error(e)
        } finally {
            pendingIds -= a.id
        }
    }

    suspend fun toggleImportant(a: AlertItem) {
        if (a.id in pendingIds) return
        pendingIds += a.id
        try {
            loader.replace(a.applying(service.setImportant(a.id, !a.important)))
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            toasts.error(e)
        } finally {
            pendingIds -= a.id
        }
    }

    /** Com vínculo, marca como lida e abre o destino; sem vínculo, só fica lida. */
    fun open(a: AlertItem) {
        if (a.isUnread) scope.launch { setRead(a, true) }
        a.link?.let { router.open(it) }
    }

    /** Marca todas as notificações (de todas as categorias) como lidas ou não lidas. */
    fun markAll(read: Boolean) {
        busy = true
        scope.launch {
            try {
                if (read) {
                    service.markAllRead(null, false)
                    toasts.success("Notificações marcadas como lidas.")
                } else {
                    service.markAllUnread(null, false)
                    toasts.success("Notificações marcadas como não lidas.")
                }
                reloadAll()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Throwable) {
                toasts.error(e)
            } finally {
                busy = false
            }
        }
    }

    fun bulk(rows: List<AlertItem>, send: suspend (AlertsService, AlertItem) -> AlertItem) {
        if (rows.isEmpty()) {
            toasts.info("Nenhuma das notificações selecionadas precisa desta ação.")
            return
        }
        busy = true
        scope.launch {
            var failed = 0
            for (r in rows) {
                try {
                    send(service, r)
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Throwable) {
                    failed += 1
                }
            }
            if (failed == 0) toasts.success(if (rows.size == 1) "1 notificação atualizada." else "${rows.size} notificações atualizadas.")
            else toasts.error("${rows.size - failed} de ${rows.size} notificações atualizadas.")
            selection.clear()
            editing = false
            busy = false
            reloadAll()
        }
    }

    /** Criar (ou redesignar a única audiência ativa) abre o formulário preenchido; os demais casos passam pela revisão. */
    fun openSuggestion(a: AlertItem, s: HearingSuggestion) {
        val matter = a.matter ?: return
        val candidates = s.activities.filter { it.canApply }
        val direct = s.canApply && !session.activityReadOnly && (s.action == "CREATE" || (s.action == "RESCHEDULE" && candidates.size == 1))
        if (direct) {
            openHearingForm(scope, center, a, matter, s, candidates.firstOrNull()?.id, session, toasts) { scope.launch { reloadAll() } }
        } else {
            review = SuggestionReview(a, s)
        }
    }

    /** Repetir o voto o desfaz; o negativo oculta a sugestão. */
    fun vote(a: AlertItem, s: HearingSuggestion, up: Boolean) {
        if (a.id in pendingIds) return
        pendingIds += a.id
        scope.launch {
            try {
                val value = if (up) "UP" else "DOWN"
                if (s.feedback == value) {
                    service.removeSuggestionVote(a.id, s.movementId)
                } else {
                    service.voteSuggestion(a.id, s.movementId, up)
                    toasts.success(if (up) "Obrigado! A sugestão foi marcada como correta." else "Sugestão marcada como incorreta. Ela não será exibida novamente.")
                }
                loader.reload()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Throwable) {
                toasts.error(e)
            } finally {
                pendingIds -= a.id
            }
        }
    }

    val items = loader.items.toList()
    OrvyaScreen(
        title = "Notificações",
        leading = if (isTabRoot()) ({ CaptainTopBarButton() }) else null,
        actions = {
            if (!editing) {
                // O "…" com marcar todas, selecionar e os comentários recentes.
                TopBarMenuButton(
                    "ellipsis", "Mais",
                    listOf(
                        if (unreadOnly) MenuItem("Marcar todas como lidas", icon = OrvyaIcon.markRead, enabled = !busy, testTag = "alerts.marcarTodasLidas") { markAll(true) }
                        else MenuItem("Marcar todas como não lidas", icon = OrvyaIcon.markUnread, enabled = !busy) { markAll(false) },
                        MenuItem("Selecionar", icon = OrvyaIcon.select, enabled = !busy) { editing = true },
                        MenuItem("Comentários recentes", icon = "text.bubble", enabled = !busy) { navigator.push { RecentCommentsView() } },
                    ),
                    Modifier.testTag("alerts.mais"),
                )
            } else {
                TopBarTextButton("OK") {
                    editing = false
                    selection.clear()
                }
            }
        },
        bottomBar = if (editing) ({
            BottomSecondaryAction(if (selection.size == items.size) "Limpar seleção" else "Selecionar todas") {
                val all = selection.size == items.size
                selection.clear()
                if (!all) selection.addAll(items.map { it.id })
            }
            val chosen = items.filter { it.id in selection }
            Box(Modifier.weight(1f)) {
                MenuButton(
                    listOf(
                        MenuItem("Marcar como lidas", icon = OrvyaIcon.markRead) { bulk(chosen.filter { it.isUnread }) { s, r -> s.markRead(r.id, r.createdAt) } },
                        MenuItem("Marcar como não lidas", icon = OrvyaIcon.markUnread) { bulk(chosen.filter { !it.isUnread }) { s, r -> s.markUnread(r.id) } },
                        MenuItem("Marcar como importantes", icon = OrvyaIcon.important) { bulk(chosen.filter { !it.important }) { s, r -> s.setImportant(r.id, true) } },
                        MenuItem("Remover dos importantes", icon = OrvyaIcon.unimportant) { bulk(chosen.filter { it.important }) { s, r -> s.setImportant(r.id, false) } },
                    ),
                ) { openMenu ->
                    PillButton(
                        if (selection.isEmpty()) "Ações" else "Ações (${selection.size})",
                        enabled = selection.isNotEmpty() && !busy, loading = busy, onClick = openMenu,
                    )
                }
            }
        }) else null,
    ) {
        Column(Modifier.fillMaxSize()) {
            // O único filtro da tela: Não lidas ou Lidas.
            SegmentedControl(
                listOf(ChoiceOption(true, "Não lidas"), ChoiceOption(false, "Lidas")), unreadOnly, { unreadOnly = it },
                Modifier.padding(start = OrvyaLayout.margin, end = OrvyaLayout.margin, top = 4.dp, bottom = 10.dp)
                    .testTag("alerts.leitura").semantics { contentDescription = "Filtrar por leitura" },
            )
            Box(Modifier.weight(1f).fillMaxWidth()) {
                AlertsList(
                    loader, unreadOnly, editing, selection, pendingIds,
                    onReload = { reloadAll() },
                    onTap = { a ->
                        if (editing) {
                            if (a.id in selection) selection.remove(a.id) else selection.add(a.id)
                        } else open(a)
                    },
                    actions = { a ->
                        listOfNotNull(
                            MenuItem(if (a.isUnread) "Marcar como lida" else "Marcar como não lida", icon = if (a.isUnread) OrvyaIcon.markRead else OrvyaIcon.markUnread) {
                                scope.launch { setRead(a, a.isUnread) }
                            },
                            MenuItem(if (a.important) "Remover dos importantes" else "Marcar como importante", icon = if (a.important) OrvyaIcon.unimportant else OrvyaIcon.important) {
                                scope.launch { toggleImportant(a) }
                            },
                            if (a.link != null) MenuItem("Abrir", icon = "arrow.up.forward.app") { open(a) } else null,
                        )
                    },
                    onSuggestion = { a, s -> openSuggestion(a, s) },
                    onVote = { a, s, up -> vote(a, s, up) },
                )
            }
        }
    }

    OrvyaSheet(item = review, onDismiss = { review = null }) { r ->
        HearingSuggestionReviewSheet(r.alert, r.suggestion, center, scope, onClose = { review = null }) { reloadAll() }
    }
    ActivityActionsHost(center)
}

@Composable
private fun AlertsList(
    loader: PagedLoader<AlertItem>,
    unreadOnly: Boolean,
    editing: Boolean,
    selection: List<String>,
    pendingIds: List<String>,
    onReload: suspend () -> Unit,
    onTap: (AlertItem) -> Unit,
    actions: (AlertItem) -> List<MenuItem>,
    onSuggestion: (AlertItem, HearingSuggestion) -> Unit,
    onVote: (AlertItem, HearingSuggestion, Boolean) -> Unit,
) {
    val session = LocalSession.current
    val zone = session.activityZone
    val err = loader.error
    when {
        !loader.loadedOnce && loader.isLoading -> LoadingStateView()
        err != null && loader.items.isEmpty() -> ErrorStateView(err) { onReload() }
        loader.items.isEmpty() -> RefreshBox({ onReload() }) {
            LazyColumn(Modifier.fillMaxSize()) {
                item { Box(Modifier.fillParentMaxSize()) { EmptyStateView(if (unreadOnly) "Nenhuma notificação não lida" else "Nenhuma notificação lida", icon = "bell.slash") } }
            }
        }
        else -> RefreshBox({ onReload() }) {
            // Grupos seguidos de Hoje, Ontem e Anteriores (no fuso da pessoa).
            val today = todayIn(zone)
            val rows = loader.items.toList()
            LazyColumn(Modifier.fillMaxSize().background(Orvya.colors.canvas).testTag("alerts.lista")) {
                var lastTitle: String? = null
                rows.forEachIndexed { index, a ->
                    val d = a.createdAt.toLocalDate(zone)
                    val title = when (d) {
                        today -> "Hoje"
                        today.minusDays(1) -> "Ontem"
                        else -> "Anteriores"
                    }
                    if (title != lastTitle) {
                        lastTitle = title
                        item(key = "h-$title-$index") { SectionHeader(title) }
                    }
                    item(key = a.id) {
                        Column {
                            ListRow(
                                Modifier.testTag("alerts.item"),
                                onClick = { onTap(a) },
                                actions = if (editing) emptyList() else actions(a),
                                verticalPadding = 14.dp,
                            ) {
                                if (editing) {
                                    SelectionMark(a.id in selection)
                                    Spacer(Modifier.width(12.dp))
                                }
                                AlertRowContent(a, a.id in pendingIds, { onSuggestion(a, it) }, { s, up -> onVote(a, s, up) })
                            }
                            RowDivider()
                        }
                        LaunchedEffect(a.id) { loader.loadMoreIfNeeded(a) }
                    }
                }
                if (loader.isLoadingMore) {
                    item(key = "__more") { Box(Modifier.fillMaxWidth().padding(16.dp), contentAlignment = Alignment.Center) { ProgressSpinner() } }
                }
            }
        }
    }
}

/**
 * Uma notificação no padrão do Astrea: círculo na cor da categoria com o ícone branco (a estrela dourada nas importantes),
 * a categoria em grafite, o título em seminegrito, o vínculo, o texto, a hora, o ponto azul das não lidas e as sugestões de
 * audiência.
 */
@Composable
private fun androidx.compose.foundation.layout.RowScope.AlertRowContent(
    a: AlertItem,
    busy: Boolean,
    onSuggestion: (HearingSuggestion) -> Unit,
    onVote: (HearingSuggestion, Boolean) -> Unit,
) {
    val session = LocalSession.current
    val c = Orvya.colors
    val category = a.categoryValue
    Row(Modifier.weight(1f).alpha(if (busy) 0.6f else 1f), verticalAlignment = Alignment.Top) {
        Box(
            Modifier.size(44.dp).background(if (a.important) c.gold else categoryTint(category), CircleShape),
            contentAlignment = Alignment.Center,
        ) {
            Icon(activityIcon(if (a.important) "star.fill" else categoryIcon(category)), contentDescription = null, tint = Color.White, modifier = Modifier.size(22.dp))
        }
        Spacer(Modifier.width(14.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    if (a.important) "${category.label} • Importante" else category.label,
                    style = Orvya.type.subheadline, color = c.graphite, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f),
                )
                if (a.isUnread) {
                    Box(Modifier.size(9.dp).background(c.brandPrimary, CircleShape).semantics { contentDescription = "Não lida" })
                }
            }
            Text(AlertItem.formatText(a.title), style = Orvya.type.body.w(FontWeight.SemiBold), color = c.ink, maxLines = 2, overflow = TextOverflow.Ellipsis)
            a.contextText?.let { Text(it, style = Orvya.type.subheadline, color = c.ink, maxLines = 2, overflow = TextOverflow.Ellipsis) }
            a.body.nilIfBlank?.let { Text(AlertItem.formatText(it), style = Orvya.type.subheadline, color = c.graphite, maxLines = 3, overflow = TextOverflow.Ellipsis) }
            Text(timeLabel(a.createdAt, session), style = Orvya.type.subheadline.monospacedDigits(), color = c.graphite)
            if (a.matter != null && a.hearingSuggestions.isNotEmpty()) {
                Column(Modifier.padding(top = 4.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    a.hearingSuggestions.forEach { s -> SuggestionRow(s, busy, onSuggestion, onVote) }
                }
            }
        }
    }
}

@Composable
private fun SuggestionRow(s: HearingSuggestion, busy: Boolean, onSuggestion: (HearingSuggestion) -> Unit, onVote: (HearingSuggestion, Boolean) -> Unit) {
    val c = Orvya.colors
    val border = c.brandPrimary.copy(alpha = 0.6f)
    FlowRow(verticalArrangement = Arrangement.Center, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Box(
            Modifier.heightIn(min = 44.dp)
                .semantics {
                    contentDescription = s.summary + if (s.isLowConfidence) ". Sugestão com baixa confiança: confira a data no andamento." else ""
                }
                .pressDim { onSuggestion(s) },
            contentAlignment = Alignment.Center,
        ) {
            Row(
                Modifier.drawBehind {
                    val stroke = Stroke(width = 1.dp.toPx(), pathEffect = if (s.isLowConfidence) PathEffect.dashPathEffect(floatArrayOf(4.dp.toPx(), 3.dp.toPx())) else null)
                    drawRoundRect(border, cornerRadius = CornerRadius(size.height / 2), style = stroke)
                }.padding(horizontal = 10.dp, vertical = 6.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Icon(sfIcon("calendar.badge.checkmark"), contentDescription = null, tint = c.brandPrimary, modifier = Modifier.size(16.dp))
                Spacer(Modifier.width(6.dp))
                Text(s.summary, style = Orvya.type.footnote, color = c.brandPrimary)
            }
        }
        VoteButton(if (s.feedback == "UP") "hand.thumbsup.fill" else "hand.thumbsup", "Sugestão correta", s.feedback == "UP", !busy) { onVote(s, true) }
        VoteButton(if (s.feedback == "DOWN") "hand.thumbsdown.fill" else "hand.thumbsdown", "Sugestão incorreta", s.feedback == "DOWN", !busy) { onVote(s, false) }
    }
}

@Composable
private fun VoteButton(icon: String, label: String, isSelected: Boolean, enabled: Boolean, onClick: () -> Unit) {
    Box(
        Modifier.size(44.dp).semantics { contentDescription = label; selected = isSelected }.pressDim(enabled, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Icon(activityIcon(icon), contentDescription = null, tint = if (enabled) Orvya.colors.brandPrimary else Orvya.colors.graphite, modifier = Modifier.size(24.dp))
    }
}

/** "agora", "12 min", a hora de hoje e de ontem, e a data das anteriores. */
private fun timeLabel(d: Instant, session: SessionStore): String {
    val zone = session.activityZone
    val minutes = Duration.between(d, Instant.now()).toMinutes()
    if (minutes < 1) return "agora"
    if (minutes < 60) return "$minutes min"
    val today = todayIn(zone)
    val day = d.toLocalDate(zone)
    if (day == today || day == today.minusDays(1)) return BR.time(d, zone)
    return if (day.year == today.year) "%02d/%02d".format(day.dayOfMonth, day.monthValue) else BR.date(day)
}

/** Ícone de cada categoria (os mesmos do web), em branco no círculo. */
private fun categoryIcon(c: AlertCategory): String = when (c) {
    AlertCategory.PUBLICATION -> "doc.text"
    AlertCategory.MOVEMENT -> "chart.line.uptrend.xyaxis"
    AlertCategory.LAWSUIT -> "folder"
    AlertCategory.TASK -> "checklist"
    AlertCategory.CALENDAR -> "calendar"
    AlertCategory.FINANCIAL -> "dollarsign"
    AlertCategory.CUSTOMER_PORTAL -> "person.2"
    AlertCategory.INTEGRATION -> "powerplug"
    AlertCategory.OTHER -> "bell"
}

/** Cor do círculo de cada categoria, na paleta do Orvya. */
@Composable
private fun categoryTint(c: AlertCategory): Color = when (c) {
    AlertCategory.PUBLICATION, AlertCategory.MOVEMENT, AlertCategory.LAWSUIT -> Orvya.colors.brandPrimary
    AlertCategory.TASK -> ActivityType.TASK.tint
    AlertCategory.CALENDAR -> ActivityType.EVENT.tint
    AlertCategory.FINANCIAL -> Orvya.colors.statusSuccess
    AlertCategory.CUSTOMER_PORTAL, AlertCategory.INTEGRATION, AlertCategory.OTHER -> Orvya.colors.graphite
}

// MARK: - Sugestões de audiência

/** Formulário da audiência já preenchido com o que o andamento trouxe; ao salvar, a sugestão sai do aviso. */
private fun openHearingForm(
    scope: kotlinx.coroutines.CoroutineScope,
    center: ActivityActionCenter,
    alert: AlertItem,
    matter: AlertMatterRef,
    suggestion: HearingSuggestion,
    activityId: String?,
    session: SessionStore,
    toasts: ToastCenter,
    onDone: () -> Unit,
) {
    val client = session.client
    val context = ActivityFormContext(
        matter = SuggestOption(matter.id, matter.title, kind = "MATTER"),
        movementId = suggestion.movementId,
        hearingSuggestion = suggestion,
        onSaved = {
            scope.launch {
                try {
                    AlertsService(client).markSuggestionHandled(alert.id, suggestion.movementId)
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Throwable) {
                    toasts.error(e)
                }
                onDone()
            }
        },
    )
    center.sheet = ActivityActionCenter.Sheet.Form(
        ActivityFormRequest(ActivityType.HEARING, if (suggestion.action == "RESCHEDULE") activityId else null, context),
    )
}

/** Revisão: cancelar, escolher entre várias audiências ou só consultar. */
@Composable
private fun HearingSuggestionReviewSheet(
    alert: AlertItem,
    suggestion: HearingSuggestion,
    center: ActivityActionCenter,
    parentScope: kotlinx.coroutines.CoroutineScope,
    onClose: () -> Unit,
    onDone: suspend () -> Unit,
) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val scope = rememberCoroutineScope()
    val zone = session.activityZone
    val s = suggestion
    val candidates = s.activities.filter { it.canApply }
    var activityId by remember { mutableStateOf(if (candidates.size == 1) candidates[0].id else "") }
    var saving by remember { mutableStateOf(false) }
    val canApply = s.canApply && !session.activityReadOnly && (s.action == "CREATE" || activityId.isNotEmpty())

    fun apply() {
        if (s.action != "CANCEL") {
            val matter = alert.matter ?: return
            val chosen = activityId.nilIfBlank
            onClose()
            // O formulário abre depois que a revisão termina de fechar (uma folha por vez).
            parentScope.launch {
                delay(600)
                openHearingForm(parentScope, center, alert, matter, s, chosen, session, toasts) { parentScope.launch { onDone() } }
            }
            return
        }
        saving = true
        scope.launch {
            var canceled = false
            try {
                ActivitiesService(session.client).cancel(activityId, null, s.movementId)
                canceled = true
                AlertsService(session.client).markSuggestionHandled(alert.id, s.movementId)
                ActivityEvents.changed()
                toasts.success("Audiência cancelada.")
                onDone()
                onClose()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Throwable) {
                if (canceled) {
                    ActivityEvents.changed()
                    toasts.error("Audiência cancelada, mas a sugestão continua na notificação. ${(e as? ApiError)?.userMessage ?: ""}")
                    onDone()
                    onClose()
                } else {
                    toasts.error(e)
                }
            } finally {
                saving = false
            }
        }
    }

    OrvyaScreen(
        title = "Sugestão de audiência",
        navigationIcon = NavIcon.Close("Fechar") { if (!saving) onClose() },
        // Cancelar a audiência ou revisar a atividade no formulário (como o web), fixo embaixo; sem permissão, fica
        // desabilitado, com o aviso na lista.
        bottomBar = {
            BottomAction(
                if (s.action == "CANCEL") "Cancelar audiência" else "Revisar atividade",
                enabled = canApply, loading = saving, destructive = s.action == "CANCEL", testTag = "alerts.sugestao.confirmar",
            ) { apply() }
        },
    ) {
        OrvyaForm(enabled = !saving) {
            FormSection {
                FormRow {
                    Column {
                        Text(s.eventLabel, style = Orvya.type.headline, color = Orvya.colors.ink)
                        alert.matter?.let { Text(it.title, style = Orvya.type.body, color = Orvya.colors.graphite) }
                    }
                }
            }
            FormSection {
                LabeledRow("Tipo", s.title)
                LabeledRow("Data", s.date?.let { BR.date(it) } ?: "Não identificada")
                LabeledRow("Horário", s.time ?: "Não identificado")
                s.modality?.let { LabeledRow("Modalidade", ActivityModality.label(it)) }
                InfoRow("Local", s.location)
                InfoRow("Fórum", s.courthouse)
                InfoRow("Sala", s.courtRoom)
                InfoRow("Link", s.meetingUrl)
            }
            s.excerpt.nilIfBlank?.let { excerpt ->
                FormSection("Andamento") {
                    FormRow { SelectionContainer { Text(excerpt, style = Orvya.type.footnote, color = Orvya.colors.ink) } }
                }
            }
            if (s.event == "RESCHEDULED" && s.action == "CREATE") {
                FormSection { FormRow { Text("Não há audiência ativa neste processo: a sugestão é criar uma nova.", style = Orvya.type.body, color = Orvya.colors.ink) } }
            }
            if (s.action != "CREATE") {
                FormSection("Audiência ativa") {
                    ReviewCheckRow("Selecione a audiência", activityId.isEmpty()) { activityId = "" }
                    candidates.forEach { cand ->
                        ReviewCheckRow(cand.title + (cand.startAt?.let { " · " + BR.dateTime(it, zone) } ?: ""), activityId == cand.id) { activityId = cand.id }
                    }
                }
            }
            if (!s.canApply || session.activityReadOnly) {
                FormSection { FormRow { Text("Seu acesso permite consultar esta sugestão.", style = Orvya.type.body, color = Orvya.colors.graphite) } }
            }
        }
    }
}

@Composable
private fun ReviewCheckRow(title: String, selected: Boolean, onClick: () -> Unit) {
    FormRow(Modifier.semantics { this.selected = selected }, onClick = onClick) {
        Text(title, style = Orvya.type.body, color = Orvya.colors.ink, modifier = Modifier.weight(1f))
        if (selected) Icon(sfIcon("checkmark"), contentDescription = "Selecionado", tint = Orvya.colors.brandPrimary)
    }
}

// MARK: - Comentários recentes

/** Comentários e menções recentes nas atividades em que a pessoa está envolvida (painel do cabeçalho do web). */
@Composable
internal fun RecentCommentsView() {
    val session = LocalSession.current
    val navigator = LocalNavigator.current
    var rows by remember { mutableStateOf<List<ActivityRecentComment>>(emptyList()) }
    var error by remember { mutableStateOf<Throwable?>(null) }
    var loaded by remember { mutableStateOf(false) }

    suspend fun load() {
        try {
            rows = ActivitiesService(session.client).recentComments()
            error = null
        } catch (e: ApiError.Cancelled) {
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            error = e
        }
        loaded = true
    }
    // Atualiza a cada 60 s enquanto a tela está aberta, como o painel do web.
    LaunchedEffect(Unit) {
        while (true) {
            load()
            delay(60_000)
        }
    }

    OrvyaScreen(title = "Comentários") {
        val err = error
        when {
            err != null && rows.isEmpty() -> ErrorStateView(err) { load() }
            !loaded -> LoadingStateView()
            rows.isEmpty() -> RefreshBox({ load() }) {
                LazyColumn(Modifier.fillMaxSize()) { item { Box(Modifier.fillParentMaxSize()) { EmptyStateView("Nenhum comentário recente", icon = "text.bubble") } } }
            }
            else -> RefreshBox({ load() }) {
                LazyColumn(Modifier.fillMaxSize().background(Orvya.colors.canvas)) {
                    itemsIndexed(rows, key = { _, c -> c.id }) { _, c ->
                        Column {
                            ListRow(onClick = { navigator.push(AppRoute.Activity(c.activity.id)) }) {
                                Row(Modifier.weight(1f), verticalAlignment = Alignment.Top) {
                                    AvatarView(c.authorName ?: "Usuário", size = 32.dp)
                                    Spacer(Modifier.width(10.dp))
                                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                                        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.Center) {
                                            Text(c.authorName ?: "Usuário", style = Orvya.type.subheadline.w(FontWeight.SemiBold), color = Orvya.colors.ink)
                                            Text(BR.relative(c.createdAt), style = Orvya.type.caption, color = Orvya.colors.graphite, modifier = Modifier.align(Alignment.CenterVertically))
                                            if (c.mentioned) StatusBadge("Mencionou você", StatusTone.INFO, modifier = Modifier.align(Alignment.CenterVertically))
                                        }
                                        Text(c.activity.title, style = Orvya.type.footnote, color = Orvya.colors.graphite, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                        Text(
                                            if (c.text.length > 160) c.text.take(160) + "…" else c.text,
                                            style = Orvya.type.subheadline, color = Orvya.colors.ink, maxLines = 4, overflow = TextOverflow.Ellipsis,
                                        )
                                    }
                                }
                                Spacer(Modifier.width(8.dp))
                                Icon(sfIcon("chevron.right"), contentDescription = null, tint = Orvya.colors.graphite.copy(alpha = 0.6f), modifier = Modifier.size(18.dp))
                            }
                            RowDivider()
                        }
                    }
                }
            }
        }
    }
}
