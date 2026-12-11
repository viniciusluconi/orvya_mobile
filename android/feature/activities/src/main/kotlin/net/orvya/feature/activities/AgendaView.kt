package net.orvya.feature.activities

import net.orvya.core.captain.CaptainTopBarButton
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.time.LocalDate
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.flow.distinctUntilChanged
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.BottomSecondaryAction
import net.orvya.core.nav.NavIcon
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.nav.TopBarIconButton
import net.orvya.core.nav.isTabRoot
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.monospacedDigits
import net.orvya.core.theme.w
import net.orvya.core.ui.ActionIconButton
import net.orvya.core.ui.BannerView
import net.orvya.core.ui.BarLogo
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.FloatingPill
import net.orvya.core.ui.FormRow
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.FormToggle
import net.orvya.core.ui.LoadingStateView
import net.orvya.core.ui.OrvyaDivider
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.OrvyaIcon
import net.orvya.core.ui.ProgressSpinner
import net.orvya.core.ui.RefreshBox
import net.orvya.core.ui.RowDivider
import net.orvya.core.ui.SegmentedControl
import net.orvya.core.ui.SessionBanners
import net.orvya.core.ui.StateMessageView
import net.orvya.core.ui.pressDim
import net.orvya.core.ui.sfIcon
import net.orvya.feature.activities.data.ActivitiesService
import net.orvya.feature.activities.data.Activity
import net.orvya.feature.activities.data.ActivityCalendarPage
import net.orvya.feature.activities.data.ActivityListQuery
import net.orvya.feature.activities.data.plural
import net.orvya.kit.ActivityType
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.todayIn

/** Período pedido à agenda (atalhos que abrem a agenda num período ou nas atrasadas). */
internal enum class AgendaMode(val label: String) { LIST("Lista"), MONTH("Mês") }

/** Filtros da agenda (`?filters=` do web): pessoas e atribuições, tipos e situação. */
internal data class AgendaFilters(
    val people: List<String> = emptyList(),
    val roles: Set<String> = ALL_ROLES,
    val types: Set<ActivityType> = ActivityType.scheduled.toSet(),
    /** OPEN (padrão), DONE, CANCELED ou ALL. */
    val status: String = "OPEN",
) {
    val activeCount: Int get() = listOf(people.isNotEmpty(), types.size < ActivityType.scheduled.size, status != "ALL").count { it }

    companion object {
        val ALL_ROLES = setOf("RESPONSIBLE", "PARTICIPANT", "CREATOR")

        fun statusLabel(s: String): String = when (s) {
            "OPEN" -> "A concluir"
            "DONE" -> "Concluídas"
            "CANCELED" -> "Canceladas"
            else -> "Todas"
        }
    }
}

/** Linha da lista da agenda (cabeçalho do dia, cartão, texto de vazio ou a grade do mês). */
private sealed class AgendaEntry(val key: String, val day: LocalDate?) {
    class Header(val group: ActivityDayGroup) : AgendaEntry("dia-${group.id}", group.day)
    class Card(val activity: Activity, day: LocalDate?) : AgendaEntry("card-${activity.id}-${day ?: "x"}", day)
    class Empty(val text: String) : AgendaEntry("vazio", null)
    data object Grid : AgendaEntry("grade", null)
}

/** Pedido de rolagem da lista até um dia (o `token` muda a cada pedido, mesmo que o dia se repita). */
private data class ScrollRequest(val day: LocalDate? = null, val animated: Boolean = false, val token: Int = 0)

/**
 * A agenda no padrão do Astrea e do Calendário do iPhone: o ano na barra, Lista ou Mês, o mês com setas, a faixa da semana
 * (ou a grade do mês) e a lista por dia com os cabeçalhos e os blocos; "Hoje" flutua no canto quando o dia escolhido não é
 * hoje. Os parâmetros abrem a agenda já num período ou nas atrasadas.
 */
@Composable
internal fun AgendaScreen(
    initialMode: AgendaMode = AgendaMode.LIST,
    initialDate: LocalDate? = null,
    initialRange: ClosedRange<LocalDate>? = null,
    initialOverdue: Boolean = false,
    title: String? = null,
) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val zone = session.activityZone
    val today = todayIn(zone)
    val center = rememberActivityActionCenter()
    val listState = rememberLazyListState()
    var mode by remember { mutableStateOf(initialMode) }
    var anchor by remember { mutableStateOf(initialDate ?: today) }
    var range by remember { mutableStateOf(initialRange) }
    var overdue by remember { mutableStateOf(initialOverdue) }
    var filters by remember { mutableStateOf(AgendaFilters()) }
    var page by remember { mutableStateOf<ActivityCalendarPage?>(null) }
    // Consulta dos itens exibidos: o indicador sobre a lista só aparece quando o período ou os filtros mudaram.
    var shownQuery by remember { mutableStateOf<ActivityListQuery?>(null) }
    var error by remember { mutableStateOf<Throwable?>(null) }
    var loading by remember { mutableStateOf(false) }
    var moduleEmpty by remember { mutableStateOf(false) }
    var showFilters by remember { mutableStateOf(false) }
    // A lista abre no dia escolhido (hoje, por padrão), como no Astrea.
    var scroll by remember { mutableStateOf(ScrollRequest(anchor, false, 1)) }
    // Até quando a rolagem pedida por toque (faixa, setas, "Hoje") manda no dia escolhido, sem a lista corrigi-lo.
    var followLock by remember { mutableLongStateOf(0L) }

    val period: ClosedRange<LocalDate> = range.takeIf { mode == AgendaMode.LIST } ?: when (mode) {
        AgendaMode.LIST -> ActivityClock.startOfMonth(anchor)..ActivityClock.endOfMonth(anchor)
        AgendaMode.MONTH -> ActivityClock.startOfWeek(ActivityClock.startOfMonth(anchor))..ActivityClock.startOfWeek(ActivityClock.endOfMonth(anchor)).plusDays(6)
    }
    val query = ActivityListQuery(
        status = if (overdue) "OVERDUE" else filters.status.takeIf { it != "ALL" },
        from = if (overdue) null else period.start,
        to = if (overdue) null else period.endInclusive,
        types = if (filters.types.size < ActivityType.scheduled.size) ActivityType.scheduled.filter { it in filters.types } else emptyList(),
        people = filters.people,
        roles = if (filters.people.isNotEmpty() && filters.roles.size < 3) listOf("RESPONSIBLE", "PARTICIPANT", "CREATOR").filter { it in filters.roles } else emptyList(),
    )

    fun requestScroll(day: LocalDate, animated: Boolean = true) {
        followLock = System.currentTimeMillis() + 800
        scroll = ScrollRequest(day, animated, scroll.token + 1)
    }

    fun move(dir: Int) {
        range = null
        val next = ActivityClock.addingMonths(anchor, dir)
        // Ao voltar ao mês atual, o dia escolhido é hoje, como no Calendário do iPhone.
        anchor = if (next.year == today.year && next.month == today.month) today else next
        requestScroll(anchor)
    }

    /** Escolhe o dia na faixa da semana ou na grade do mês; na lista, um dia fora do período exibido leva ao mês dele. */
    fun select(day: LocalDate) {
        if (mode == AgendaMode.LIST && !period.contains(day)) range = null
        anchor = day
        requestScroll(day)
    }

    /** "Hoje": volta ao dia de hoje no mês atual, saindo das atrasadas e dos intervalos. */
    fun goToToday() {
        range = null
        overdue = false
        anchor = today
        requestScroll(today)
    }

    suspend fun checkEmpty() {
        try {
            val p = ActivitiesService(session.client).list(ActivityListQuery(limit = 1))
            moduleEmpty = (p.total ?: p.items.size) == 0
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            // Estado inicial do módulo só com a resposta do servidor.
        }
    }

    suspend fun load() {
        val q = query
        loading = true
        try {
            val result = ActivitiesService(session.client).calendar(q)
            page = result
            shownQuery = q
            error = null
            // Criada a primeira atividade do escritório, a agenda sai do estado inicial do módulo.
            if (moduleEmpty) checkEmpty()
        } catch (e: ApiError.Cancelled) {
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            error = e
            if (page != null) toasts.error(e)
        } finally {
            loading = false
        }
    }

    LaunchedEffect(Unit) {
        ActivityDirectory.ensure(session)
        checkEmpty()
    }
    LaunchedEffect(query, ActivityEvents.revision) { load() }

    val items = page?.items ?: emptyList()
    val byDay = remember(items, zone) { items.groupBy { it.scheduleDay(zone) } }

    // Período dos itens exibidos (o da última carga): na troca de mês, a lista não mostra os dias vazios do mês novo.
    val shownPeriod: ClosedRange<LocalDate>? = shownQuery?.let { q ->
        val from = q.from
        val to = q.to
        if (q.status == "OVERDUE" || from == null || to == null || from > to) null else from..to
    }

    /** Dias da lista: todos os do período exibido (os vazios com "Sem atividades"); nas atrasadas, só os dias com atividade. */
    val dayGroups: List<ActivityDayGroup> = remember(items, shownPeriod, zone) {
        val groups = ActivityDayGroup.group(items, zone)
        val p = shownPeriod ?: return@remember groups
        val groupByDay = groups.filter { it.day != null }.associateBy { it.day!! }
        val days = mutableListOf<LocalDate>()
        var d = p.start
        while (d <= p.endInclusive && days.size < 62) {
            days += d
            d = d.plusDays(1)
        }
        val listed = days.toSet()
        val outside = groups.mapNotNull { it.day }.filter { it !in listed }
        (days + outside).sorted().map { groupByDay[it] ?: ActivityDayGroup(it, emptyList()) } + groups.filter { it.day == null }
    }

    val entries: List<AgendaEntry> = when (mode) {
        AgendaMode.LIST -> buildList {
            if (dayGroups.isEmpty()) add(AgendaEntry.Empty(if (overdue) "Nenhuma atividade atrasada." else "Nenhuma atividade no período."))
            dayGroups.forEach { g ->
                add(AgendaEntry.Header(g))
                g.items.forEach { add(AgendaEntry.Card(it, g.day)) }
            }
        }
        AgendaMode.MONTH -> buildList {
            add(AgendaEntry.Grid)
            val dayItems = byDay[anchor] ?: emptyList()
            add(AgendaEntry.Header(ActivityDayGroup(anchor, dayItems)))
            dayItems.forEach { add(AgendaEntry.Card(it, anchor)) }
        }
    }

    // Rola até o dia pedido quando a lista já mostra o período atual (senão, espera a carga dele).
    val currentEntries by rememberUpdatedState(entries)
    LaunchedEffect(scroll.token, shownQuery, page != null) {
        val target = scroll.day ?: return@LaunchedEffect
        if (shownQuery != query || page == null) return@LaunchedEffect
        val animated = scroll.animated
        scroll = scroll.copy(day = null)
        followLock = System.currentTimeMillis() + 800
        if (mode != AgendaMode.LIST) return@LaunchedEffect
        val index = currentEntries.indexOfFirst { it is AgendaEntry.Header && it.day == target }
        if (index < 0) return@LaunchedEffect
        if (animated) listState.animateScrollToItem(index) else listState.scrollToItem(index)
    }

    // Na lista, o dia escolhido (o círculo azul da faixa da semana) acompanha o primeiro dia visível enquanto se rola.
    val currentPeriod by rememberUpdatedState(period)
    LaunchedEffect(listState) {
        snapshotFlow { listState.firstVisibleItemIndex }.distinctUntilChanged().collect { index ->
            if (mode != AgendaMode.LIST || overdue || scroll.day != null || System.currentTimeMillis() < followLock) return@collect
            val first = currentEntries.getOrNull(index)?.day ?: return@collect
            if (first != anchor && currentPeriod.contains(first)) anchor = first
        }
    }

    val periodTitle: String = when {
        overdue -> "Atividades atrasadas"
        mode == AgendaMode.LIST && range != null -> {
            val p = period
            if (p.start == p.endInclusive) {
                if (p.start == today) "Hoje, ${BR.longDate(p.start)}" else BR.longDate(p.start)
            } else "%02d/%02d – %02d/%02d/%d".format(p.start.dayOfMonth, p.start.monthValue, p.endInclusive.dayOfMonth, p.endInclusive.monthValue, p.endInclusive.year)
        }
        else -> BR.monthYear(anchor)
    }
    // Texto do cabeçalho: o mês (o ano fica na barra), o intervalo do atalho ou "Atividades atrasadas".
    val headerTitle = if (overdue || (mode == AgendaMode.LIST && range != null)) periodTitle else AgendaDayText.month(anchor)
    // Título da barra: o do atalho enquanto a agenda mostra o período dele e, nos demais casos, o ano do período.
    val currentRange = range
    val barTitle = when {
        title != null && mode == initialMode && range == initialRange && overdue == initialOverdue -> title
        overdue -> "Agenda"
        mode == AgendaMode.LIST && currentRange != null ->
            if (currentRange.start.year == currentRange.endInclusive.year) currentRange.start.year.toString() else "Agenda"
        else -> anchor.year.toString()
    }
    val showToday = overdue || anchor != today || !period.contains(today)

    // O logotipo do Orvya fica no canto esquerdo da raiz da aba.
    val tabRoot = isTabRoot()
    OrvyaScreen(
        title = barTitle,
        leading = if (tabRoot) ({ BarLogo() }) else null,
        actions = {
            // À direita: o Captain (na raiz da aba), filtros e adicionar.
            if (tabRoot) CaptainTopBarButton()
            TopBarIconButton(
                OrvyaIcon.filter,
                if (filters.activeCount > 0) "Filtros da agenda (${filters.activeCount})" else "Filtros da agenda",
                Modifier.testTag("activities.filtros"),
            ) { showFilters = true }
            AddActivityTopButton(center) { ActivityFormContext(date = if (overdue) today else anchor) }
        },
        floating = {
            if (!moduleEmpty && page != null && showToday) {
                FloatingPill("Hoje", if (!overdue && anchor < today) "arrow.down" else "arrow.up", Modifier.align(Alignment.BottomStart).padding(16.dp).testTag("activities.agenda.hoje")) {
                    goToToday()
                }
            }
        },
    ) {
        Column(Modifier.fillMaxSize()) {
            if (moduleEmpty) {
                StateMessageView(
                    "Gerencie todas as atividades do seu escritório",
                    "Tarefas, eventos, prazos e audiências da equipe em um só lugar.",
                    "calendar",
                ) {
                    AddActivityButton(center, { ActivityFormContext(date = today) }, Modifier.padding(top = 6.dp))
                }
                return@Column
            }
            // Topo fixo em cima da lista: as faixas de contexto, Lista ou Mês, o mês com as setas e a faixa da semana.
            Column(Modifier.fillMaxWidth().background(Orvya.colors.canvas).padding(top = 4.dp)) {
                Column(verticalArrangement = Arrangement.spacedBy(6.dp), modifier = Modifier.padding(bottom = 8.dp)) {
                    SessionBanners()
                    SegmentedControl(
                        AgendaMode.entries.map { ChoiceOption(it, it.label) }, mode,
                        { m ->
                            mode = m
                            range = null
                            overdue = false
                            requestScroll(anchor)
                        },
                        Modifier.padding(horizontal = OrvyaLayout.margin).testTag("activities.agenda.modo").semantics { contentDescription = "Visualização da agenda" },
                    )
                    Row(Modifier.fillMaxWidth().padding(horizontal = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                        PeriodButton("chevron.left", "Período anterior", overdue) { move(-1) }
                        Text(
                            headerTitle,
                            style = Orvya.type.title3.w(FontWeight.Bold),
                            color = Orvya.colors.ink,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            textAlign = androidx.compose.ui.text.style.TextAlign.Center,
                            modifier = Modifier.weight(1f).semantics { contentDescription = periodTitle; heading() },
                        )
                        PeriodButton("chevron.right", "Próximo período", overdue) { move(1) }
                    }
                    if (mode == AgendaMode.LIST && !overdue) {
                        AgendaWeekStrip(
                            anchor, today,
                            count = { byDay[it]?.size ?: 0 },
                            colors = { typeColors(byDay[it] ?: emptyList()) },
                            modifier = Modifier.padding(horizontal = 8.dp),
                        ) { select(it) }
                    }
                    val pg = page
                    if (pg != null && pg.truncated == true) {
                        BannerView(
                            "Exibindo ${pg.items.size} de ${pg.total ?: pg.items.size} atividades. Reduza o período ou aplique filtros para consultar as demais.",
                            modifier = Modifier.padding(horizontal = OrvyaLayout.margin),
                        )
                    }
                }
                OrvyaDivider()
            }
            Box(Modifier.weight(1f).fillMaxWidth()) {
                val err = error
                when {
                    err != null && page == null -> ErrorStateView(err) { load() }
                    page == null -> LoadingStateView()
                    else -> {
                        RefreshBox({ load() }) {
                            LazyColumn(
                                Modifier.fillMaxSize().background(Orvya.colors.canvas).testTag("activities.lista"),
                                state = listState,
                                // Folga no fim para o último cartão passar acima do botão "Hoje".
                                contentPadding = PaddingValues(bottom = 72.dp),
                            ) {
                                items(entries, key = { it.key }) { entry ->
                                    Column {
                                        when (entry) {
                                            is AgendaEntry.Header -> DayHeader(entry.group, today)
                                            is AgendaEntry.Card -> ActivityRow(
                                                entry.activity, center, Modifier.padding(top = 4.dp, bottom = 6.dp),
                                                showsDate = false, bordered = true, showsResponsible = false,
                                            )
                                            is AgendaEntry.Empty -> Text(
                                                entry.text, style = Orvya.type.subheadline, color = Orvya.colors.graphite,
                                                textAlign = androidx.compose.ui.text.style.TextAlign.Center,
                                                modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 32.dp),
                                            )
                                            AgendaEntry.Grid -> AgendaMonthGrid(
                                                anchor, anchor, today,
                                                count = { byDay[it]?.size ?: 0 },
                                                colors = { d -> (byDay[d] ?: emptyList()).map { it.type } },
                                                onSwipe = { move(it) },
                                                modifier = Modifier.padding(start = 8.dp, end = 8.dp, top = 4.dp, bottom = 8.dp),
                                            ) { select(it) }
                                        }
                                        RowDivider()
                                    }
                                }
                            }
                        }
                        if (loading && shownQuery != query) {
                            Box(
                                Modifier.align(Alignment.Center).clip(RoundedCornerShape(10.dp)).background(Orvya.colors.card).padding(16.dp),
                            ) { ProgressSpinner() }
                        }
                    }
                }
            }
        }
    }

    OrvyaSheet(visible = showFilters, onDismiss = { showFilters = false }) {
        AgendaFiltersSheet(filters, onClose = { showFilters = false }) { next ->
            // Mudar tipos ou situação sai da visão "atrasadas"; mudar só as pessoas a mantém.
            if (next.status != filters.status || next.types != filters.types) overdue = false
            filters = next
        }
    }
    ActivityActionsHost(center)
}

/** Cores dos tipos do dia, sem repetir e na ordem em que aparecem (até três pontos na faixa da semana). */
private fun typeColors(items: List<Activity>): List<ActivityType> = items.map { it.type }.distinct().take(3)

@Composable
private fun PeriodButton(icon: String, label: String, hidden: Boolean, onClick: () -> Unit) {
    // Nas atrasadas não há período para avançar ou voltar.
    if (hidden) {
        Spacer(Modifier.size(44.dp))
    } else {
        ActionIconButton(icon, label, tint = Orvya.colors.ink, onClick = onClick)
    }
}

/**
 * Cabeçalho do dia, como na lista do Calendário do iPhone: "Segunda-feira – 7 de dez." em seminegrito (hoje em azul, com
 * "Hoje") e, nos dias vazios, "Sem atividades" à direita.
 */
@Composable
private fun DayHeader(g: ActivityDayGroup, today: LocalDate) {
    val isToday = g.day == today
    val title = g.day?.let { AgendaDayText.dayTitle(it, today) } ?: "Sem data"
    Row(
        Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, top = 14.dp, bottom = 4.dp)
            .semantics(mergeDescendants = true) {
                contentDescription = if (g.items.isEmpty()) "${g.title(today)}, sem atividades" else g.title(today)
                heading()
            },
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            if (isToday) "Hoje · $title" else title,
            style = Orvya.type.subheadline.w(FontWeight.SemiBold),
            color = if (isToday) Orvya.colors.brandPrimary else Orvya.colors.ink,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f, fill = false),
        )
        Spacer(Modifier.weight(1f).width(8.dp))
        if (g.items.isEmpty()) Text("Sem atividades", style = Orvya.type.footnote, color = Orvya.colors.graphite)
    }
}

// MARK: - Semana

/**
 * Faixa da semana (domingo a sábado), no jeito do Calendário do iPhone: o dia da semana em caixa alta, o dia escolhido no
 * círculo azul cheio com o número em branco, hoje em azul e, embaixo, até três pontos nas cores dos tipos de atividade do
 * dia. Deslizar troca a semana.
 */
@Composable
private fun AgendaWeekStrip(
    selected: LocalDate,
    today: LocalDate,
    count: (LocalDate) -> Int,
    colors: (LocalDate) -> List<ActivityType>,
    modifier: Modifier = Modifier,
    onSelect: (LocalDate) -> Unit,
) {
    val first = ActivityClock.startOfWeek(selected)
    val currentSelected by rememberUpdatedState(selected)
    val currentOnSelect by rememberUpdatedState(onSelect)
    Row(
        modifier.fillMaxWidth().pointerInput(Unit) {
            var dx = 0f
            detectHorizontalDragGestures(
                onDragStart = { dx = 0f },
                onDragEnd = {
                    val threshold = 50.dp.toPx()
                    if (kotlin.math.abs(dx) > threshold) currentOnSelect(currentSelected.plusDays(if (dx < 0) 7 else -7))
                },
            ) { _, amount -> dx += amount }
        },
    ) {
        for (i in 0 until 7) {
            val day = first.plusDays(i.toLong())
            WeekCell(day, day == selected, day == today, count(day), colors(day), Modifier.weight(1f)) { onSelect(day) }
        }
    }
}

@Composable
private fun WeekCell(day: LocalDate, isSelected: Boolean, isToday: Boolean, n: Int, dots: List<ActivityType>, modifier: Modifier, onClick: () -> Unit) {
    val c = Orvya.colors
    val label = buildList {
        if (isToday) add("Hoje")
        add(BR.longDate(day))
        if (n > 0) add(ActivityText.plural(n))
    }.joinToString(", ")
    Column(
        modifier.padding(vertical = 2.dp).semantics(mergeDescendants = true) {
            contentDescription = label
            selected = isSelected
        }.pressDim(onClick = onClick),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        Text(AgendaDayText.weekday(day), style = Orvya.type.caption.w(FontWeight.Medium), color = if (isSelected) c.brandPrimary else c.ink, maxLines = 1)
        Box(
            Modifier.size(40.dp).then(if (isSelected) Modifier.background(c.brandPrimary, CircleShape) else Modifier),
            contentAlignment = Alignment.Center,
        ) {
            Text(
                day.dayOfMonth.toString(),
                style = Orvya.type.title3.w(if (isSelected || isToday) FontWeight.SemiBold else FontWeight.Normal).monospacedDigits(),
                color = when {
                    isSelected -> Color.White
                    isToday -> c.brandPrimary
                    else -> c.ink
                },
                maxLines = 1,
            )
        }
        Row(Modifier.height(6.dp), horizontalArrangement = Arrangement.spacedBy(3.dp), verticalAlignment = Alignment.CenterVertically) {
            if (dots.isEmpty()) {
                Box(Modifier.size(5.dp).background(if (n > 0) c.brandPrimary else Color.Transparent, CircleShape))
            } else {
                dots.forEach { t -> Box(Modifier.size(5.dp).background(t.tint, CircleShape)) }
            }
        }
    }
}

// MARK: - Mês

/**
 * Grade do mês (domingo a sábado), no jeito do Calendário do iPhone: o dia escolhido no círculo azul cheio, hoje em azul,
 * sábado e domingo em grafite e, embaixo do número, uma barra por atividade na cor do tipo (até duas, com "+N" para as
 * demais). Deslizar para os lados troca o mês.
 */
@Composable
private fun AgendaMonthGrid(
    month: LocalDate,
    selected: LocalDate?,
    today: LocalDate,
    count: (LocalDate) -> Int,
    colors: (LocalDate) -> List<ActivityType>,
    onSwipe: (Int) -> Unit,
    modifier: Modifier = Modifier,
    onSelect: (LocalDate) -> Unit,
) {
    val c = Orvya.colors
    val first = ActivityClock.startOfWeek(ActivityClock.startOfMonth(month))
    val last = ActivityClock.startOfWeek(ActivityClock.endOfMonth(month)).plusDays(6)
    val days = generateSequence(first) { it.plusDays(1) }.takeWhile { it <= last }.toList()
    val currentOnSwipe by rememberUpdatedState(onSwipe)
    Column(
        modifier.fillMaxWidth().pointerInput(Unit) {
            var dx = 0f
            detectHorizontalDragGestures(
                onDragStart = { dx = 0f },
                onDragEnd = { if (kotlin.math.abs(dx) > 60.dp.toPx()) currentOnSwipe(if (dx < 0) 1 else -1) },
            ) { _, amount -> dx += amount }
        },
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        Row(Modifier.fillMaxWidth().padding(bottom = 4.dp)) {
            ActivityClock.weekdaySymbols.forEach { s ->
                Text(
                    s.uppercase(BR.locale), style = Orvya.type.caption.w(FontWeight.Medium), color = c.ink, maxLines = 1,
                    textAlign = androidx.compose.ui.text.style.TextAlign.Center, modifier = Modifier.weight(1f),
                )
            }
        }
        days.chunked(7).forEach { week ->
            Row(Modifier.fillMaxWidth()) {
                week.forEach { day ->
                    MonthCell(day, day.month == month.month, day == selected, day == today, count(day), colors(day), Modifier.weight(1f)) { onSelect(day) }
                }
            }
        }
    }
}

@Composable
private fun MonthCell(day: LocalDate, inMonth: Boolean, isSelected: Boolean, isToday: Boolean, n: Int, bars: List<ActivityType>, modifier: Modifier, onClick: () -> Unit) {
    val c = Orvya.colors
    val weekend = ActivityClock.weekday(day) == 1 || ActivityClock.weekday(day) == 7
    val circle = 36.dp
    Column(
        modifier.padding(vertical = 2.dp).semantics(mergeDescendants = true) {
            contentDescription = "${if (isToday) "Hoje, " else ""}${BR.longDate(day)}, ${if (n == 0) "sem atividades" else if (n == 1) "1 atividade" else "$n atividades"}"
            selected = isSelected
        }.pressDim(onClick = onClick),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(3.dp),
    ) {
        Box(Modifier.size(circle).then(if (isSelected) Modifier.background(c.brandPrimary, CircleShape) else Modifier), contentAlignment = Alignment.Center) {
            Text(
                day.dayOfMonth.toString(),
                style = Orvya.type.body.w(if (isSelected || isToday) FontWeight.SemiBold else FontWeight.Normal).monospacedDigits(),
                color = when {
                    isSelected -> Color.White
                    isToday -> c.brandPrimary
                    !inMonth -> c.graphite.copy(alpha = 0.6f)
                    weekend -> c.graphite
                    else -> c.ink
                },
                maxLines = 1,
            )
        }
        Column(Modifier.height(20.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(2.dp)) {
            if (bars.isEmpty()) {
                if (n > 0) Box(Modifier.width(circle * 0.8f).height(3.dp).background(c.brandPrimary, CircleShape))
            } else {
                bars.take(2).forEach { t ->
                    Box(Modifier.width(circle * 0.8f).height(3.dp).background(t.tint.copy(alpha = if (inMonth) 1f else 0.5f), CircleShape))
                }
                if (n > 2) Text("+${n - 2}", fontSize = 9.sp, fontWeight = FontWeight.Medium, color = c.graphite, maxLines = 1)
            }
        }
    }
}

// MARK: - Filtros

@Composable
private fun AgendaFiltersSheet(filters: AgendaFilters, onClose: () -> Unit, onApply: (AgendaFilters) -> Unit) {
    val session = LocalSession.current
    val me = session.me?.user?.id ?: ""
    var draft by remember { mutableStateOf(filters) }
    LaunchedEffect(Unit) { ActivityDirectory.ensure(session) }
    OrvyaScreen(
        title = "Filtros da agenda",
        navigationIcon = NavIcon.Close("Cancelar", onClose),
        // Limpar e aplicar fixos embaixo, lado a lado; o fechar continua no topo.
        bottomBar = {
            BottomSecondaryAction("Limpar filtros", testTag = "activities.filtros.limpar") { draft = AgendaFilters(status = "ALL") }
            BottomAction("Aplicar filtros", testTag = "activities.filtros.aplicar") {
                var next = draft
                if (next.roles.isEmpty()) next = next.copy(roles = AgendaFilters.ALL_ROLES)
                if (next.types.isEmpty()) next = next.copy(types = ActivityType.scheduled.toSet())
                onApply(next)
                onClose()
            }
        },
    ) {
        OrvyaForm {
            FormSection("Pessoas") {
                CheckRow("Todas as pessoas", draft.people.isEmpty()) { draft = draft.copy(people = emptyList()) }
                CheckRow("Somente eu", draft.people == listOf(me)) { draft = draft.copy(people = listOf(me)) }
                ActivityDirectory.activeMembers.forEach { m ->
                    CheckRow(if (m.userId == me) "${m.name} (eu)" else m.name, m.userId in draft.people) {
                        draft = draft.copy(people = if (m.userId in draft.people) draft.people - m.userId else draft.people + m.userId)
                    }
                }
            }
            FormSection("Atribuição", footer = "Vale para as pessoas escolhidas acima.") {
                listOf("Responsáveis" to "RESPONSIBLE", "Envolvidos" to "PARTICIPANT", "Quem criou" to "CREATOR").forEach { (title, role) ->
                    FormToggle(title, role in draft.roles, { on -> draft = draft.copy(roles = if (on) draft.roles + role else draft.roles - role) }, enabled = draft.people.isNotEmpty())
                }
            }
            FormSection("Exibir") {
                ActivityType.scheduled.forEach { t ->
                    FormToggle(t.plural, t in draft.types, { on -> draft = draft.copy(types = if (on) draft.types + t else draft.types - t) })
                }
            }
            FormSection("Situação") {
                listOf("OPEN", "DONE", "CANCELED", "ALL").forEach { s ->
                    CheckRow(AgendaFilters.statusLabel(s), draft.status == s) { draft = draft.copy(status = s) }
                }
            }
        }
    }
}

@Composable
private fun CheckRow(title: String, selected: Boolean, onClick: () -> Unit) {
    FormRow(Modifier.semantics { this.selected = selected }, onClick = onClick) {
        Text(title, style = Orvya.type.body, color = Orvya.colors.ink, modifier = Modifier.weight(1f))
        if (selected) Icon(sfIcon("checkmark"), contentDescription = "Selecionado", tint = Orvya.colors.brandPrimary)
    }
}
