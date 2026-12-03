package net.orvya.feature.calculations.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import net.orvya.core.nav.LocalNavigator
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.TopBarIconButton
import net.orvya.core.session.LocalSession
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.monospacedDigits
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.EntityPicker
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.FormPicker
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.LabeledRow
import net.orvya.core.ui.OrvyaDivider
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.ProgressSpinner
import net.orvya.core.ui.RefreshBox
import net.orvya.core.ui.RowDivider
import net.orvya.core.ui.SegmentedControl
import net.orvya.feature.calculations.data.DashboardActivities
import net.orvya.feature.calculations.data.DashboardActivityType
import net.orvya.feature.calculations.data.DashboardByResponsible
import net.orvya.feature.calculations.data.DashboardOverview
import net.orvya.feature.calculations.data.DashboardPeriod
import net.orvya.feature.calculations.data.DashboardPersonal
import net.orvya.feature.calculations.data.DashboardStrategic
import net.orvya.feature.calculations.data.DashboardTotals
import net.orvya.feature.calculations.data.DashboardsService
import net.orvya.feature.calculations.data.RgpsOption
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.LookupService
import net.orvya.kit.MemberLookup
import net.orvya.kit.SaoPaulo
import net.orvya.kit.SuggestOption
import net.orvya.kit.SuggestType
import java.time.Instant
import java.time.ZoneId

private enum class DashboardTab(val label: String) { OVERVIEW("Visão geral"), STRATEGIC("Gestão estratégica"), PERSONAL("Estatísticas pessoais") }

/** Business Intelligence: Visão geral, Gestão estratégica e Estatísticas pessoais, mais a Análise de atividades. */
@Composable
internal fun DashboardsHomeScreen() {
    val navigator = LocalNavigator.current
    var tab by remember { mutableStateOf(DashboardTab.OVERVIEW) }
    OrvyaScreen(
        title = "Business Intelligence",
        actions = { TopBarIconButton("chart.bar.xaxis", "Análise de atividades", Modifier.testTag("dashboards.atividades")) { navigator.push { DashboardActivitiesView() } } },
    ) {
        Column(Modifier.fillMaxSize()) {
            SegmentedControl(
                DashboardTab.entries.map { ChoiceOption(it, it.label) }, tab, { tab = it },
                Modifier.padding(horizontal = 16.dp, vertical = 8.dp).testTag("dashboards.abas"),
            )
            Box(Modifier.weight(1f)) {
                when (tab) {
                    DashboardTab.OVERVIEW -> DashboardOverviewTab()
                    DashboardTab.STRATEGIC -> DashboardStrategicTab()
                    DashboardTab.PERSONAL -> DashboardPersonalTab()
                }
            }
        }
    }
}

// MARK: - Componentes

private object DashboardStyle {
    @Composable
    fun color(t: DashboardActivityType): Color = when (t) {
        DashboardActivityType.DEADLINE -> Orvya.colors.statusDanger
        DashboardActivityType.HEARING -> Orvya.colors.aiViolet
        DashboardActivityType.EVENT -> Orvya.colors.brandPrimary
        DashboardActivityType.TASK -> Orvya.colors.statusSuccess
    }

    val types = DashboardActivityType.entries

    @Composable
    fun series(): List<Color> = listOf(Orvya.colors.brandPrimary, Orvya.colors.statusSuccess, Orvya.colors.statusWarning, Orvya.colors.aiViolet, Orvya.colors.graphite)

    fun updated(d: Instant?, zone: ZoneId): String? = d?.let { "Atualizado em ${BR.dateTime(it, zone)}" }
}

/** Totais por tipo (prazos, audiências, eventos, tarefas). */
@Composable
private fun DashboardTypeKpis(totals: DashboardTotals) {
    Row(Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        DashboardStyle.types.forEach { t ->
            Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Box(Modifier.size(8.dp).background(DashboardStyle.color(t), CircleShape))
                    Spacer(Modifier.width(4.dp))
                    Text(t.plural, style = Orvya.type.caption, color = Orvya.colors.graphite, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
                Text(BR.integer(totals.value(t)), style = Orvya.type.headline.monospacedDigits(), color = Orvya.colors.ink)
            }
        }
    }
}

/** Barras horizontais empilhadas por responsável e tipo de atividade, com a tabela dos números. */
@Composable
private fun ColumnScope.DashboardByResponsibleChart(rows: List<DashboardByResponsible>) {
    val colors = DashboardStyle.types.map { DashboardStyle.color(it) }
    HorizontalBars(
        rows.map { r -> r.name to DashboardStyle.types.map { r.totals.value(it) } }, colors, showValues = false,
        modifier = Modifier.semantics { contentDescription = "Atividades por responsável e tipo" },
    )
    CalcDisclosure("Ver números") {
        rows.forEach { r ->
            Column(Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 6.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Row {
                    Text(r.name, style = Orvya.type.body, color = Orvya.colors.ink, modifier = Modifier.weight(1f))
                    Text(BR.integer(r.totals.total), style = Orvya.type.body.monospacedDigits(), color = Orvya.colors.ink)
                }
                Text(DashboardStyle.types.joinToString(" · ") { "${it.plural}: ${r.totals.value(it)}" }, style = Orvya.type.caption, color = Orvya.colors.graphite)
            }
        }
    }
}

/** Estado padrão de um cartão de gráfico: vazio ou o conteúdo. */
@Composable
private fun DashboardCard(
    title: String,
    description: String? = null,
    empty: Boolean = false,
    emptyText: String = "Nada no período",
    content: @Composable ColumnScope.() -> Unit,
) {
    Column(Modifier.fillMaxWidth()) {
        Column(Modifier.fillMaxWidth().padding(start = OrvyaLayout.margin, end = OrvyaLayout.margin, top = 20.dp, bottom = 6.dp)) {
            Text(title.uppercase(BR.locale), style = Orvya.type.footnote, color = Orvya.colors.graphite)
            if (description != null) Text(description, style = Orvya.type.caption, color = Orvya.colors.graphite)
        }
        if (empty) CalcNote(emptyText, style = Orvya.type.body) else content()
        RowDivider()
    }
}

/** Filtros de período e responsáveis (gestão estratégica e análise de atividades). */
@Composable
private fun DashboardPeopleFilter(period: DashboardPeriod, onPeriod: (DashboardPeriod) -> Unit, people: List<String>, onPeople: (List<String>) -> Unit, members: List<MemberLookup>) {
    FormSection {
        FormPicker("Período", DashboardPeriod.entries.map { ChoiceOption(it, it.label) }, period, onPeriod, Modifier.testTag("dashboards.periodo"))
        CalcMultiSelect("Responsáveis", members.filter { it.status == null || it.status == "ACTIVE" }.map { RgpsOption(it.userId, it.name) }, people, onPeople)
    }
}

@Composable
private fun LoadingRow() {
    Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { ProgressSpinner() }
}

@Composable
private fun Legend(items: List<Pair<String, Color>>) {
    FlowRow(Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 4.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        items.forEach { (label, color) ->
            Row(verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.size(8.dp).background(color, CircleShape))
                Spacer(Modifier.width(4.dp))
                Text(label, style = Orvya.type.caption, color = Orvya.colors.graphite)
            }
        }
    }
}

// MARK: - Gráficos (Canvas, no formato dos gráficos do iOS)

/** Barras horizontais (empilhadas quando há mais de uma série), uma por linha, com o rótulo à esquerda. */
@Composable
private fun HorizontalBars(rows: List<Pair<String, List<Int>>>, colors: List<Color>, showValues: Boolean, modifier: Modifier = Modifier) {
    val max = (rows.maxOfOrNull { it.second.sum() } ?: 0).coerceAtLeast(1)
    val track = Orvya.colors.soft
    Column(modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        rows.forEach { (name, values) ->
            Row(Modifier.fillMaxWidth().height(28.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(name, style = Orvya.type.caption, color = Orvya.colors.ink, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.width(110.dp))
                Spacer(Modifier.width(8.dp))
                Canvas(Modifier.weight(1f).height(18.dp)) {
                    drawRoundRect(track, size = size, cornerRadius = CornerRadius(4.dp.toPx()))
                    var x = 0f
                    values.forEachIndexed { i, v ->
                        if (v <= 0) return@forEachIndexed
                        val w = size.width * v / max
                        drawRect(colors[i % colors.size], topLeft = Offset(x, 0f), size = Size(w, size.height))
                        x += w
                    }
                }
                if (showValues) {
                    Spacer(Modifier.width(6.dp))
                    Text(BR.integer(values.sum()), style = Orvya.type.caption2.monospacedDigits(), color = Orvya.colors.ink, modifier = Modifier.width(36.dp))
                }
            }
        }
    }
}

/**
 * Barras verticais por período: uma série, séries lado a lado (`grouped`) ou empilhadas, com a escala à esquerda e os
 * rótulos embaixo.
 */
@Composable
private fun VerticalBars(labels: List<String>, series: List<List<Int>>, colors: List<Color>, grouped: Boolean = false, height: Int = 180, description: String) {
    val measurer = rememberTextMeasurer()
    val grid = Orvya.colors.line
    val axis = Orvya.colors.graphite
    val totals = labels.indices.map { i -> if (grouped) series.maxOf { it.getOrElse(i) { 0 } } else series.sumOf { it.getOrElse(i) { 0 } } }
    val max = niceMax(totals.maxOrNull() ?: 0)
    val axisStyle = TextStyle(fontSize = 10.sp, color = axis)
    Column(Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 8.dp).semantics { contentDescription = description }) {
        Canvas(Modifier.fillMaxWidth().height(height.dp)) {
            val left = 28.dp.toPx()
            val bottom = 16.dp.toPx()
            val chartW = size.width - left
            val chartH = size.height - bottom
            // Escala: 0, metade e máximo.
            listOf(0, max / 2, max).distinct().forEach { tick ->
                val y = chartH - chartH * tick / max
                drawLine(grid, Offset(left, y), Offset(size.width, y), strokeWidth = 1f)
                val text = measurer.measure(BR.integer(tick), axisStyle)
                drawText(text, topLeft = Offset(left - text.size.width - 4.dp.toPx(), y - text.size.height / 2))
            }
            if (labels.isEmpty()) return@Canvas
            val slot = chartW / labels.size
            val barW = (slot * 0.6f).coerceAtMost(36.dp.toPx())
            labels.forEachIndexed { i, label ->
                val cx = left + slot * i + slot / 2
                if (grouped) {
                    val each = barW / series.size
                    series.forEachIndexed { s, values ->
                        val v = values.getOrElse(i) { 0 }
                        val h = chartH * v / max
                        drawRect(colors[s % colors.size], topLeft = Offset(cx - barW / 2 + each * s, chartH - h), size = Size(each - 1f, h))
                    }
                } else {
                    var top = chartH
                    series.forEachIndexed { s, values ->
                        val v = values.getOrElse(i) { 0 }
                        if (v <= 0) return@forEachIndexed
                        val h = chartH * v / max
                        top -= h
                        drawRect(colors[s % colors.size], topLeft = Offset(cx - barW / 2, top), size = Size(barW, h))
                    }
                }
                val text = measurer.measure(label, axisStyle.copy(textAlign = TextAlign.Center), maxLines = 1)
                drawText(text, topLeft = Offset(cx - text.size.width / 2, chartH + 2.dp.toPx()))
            }
        }
    }
}

private fun niceMax(v: Int): Int {
    if (v <= 2) return 2
    val step = when {
        v <= 10 -> 2
        v <= 50 -> 10
        v <= 100 -> 20
        v <= 500 -> 100
        else -> Math.pow(10.0, Math.floor(Math.log10(v.toDouble()))).toInt()
    }
    return ((v + step - 1) / step) * step
}

/** Rosca (o `SectorMark` do iOS), com um respiro entre as fatias. */
@Composable
private fun Donut(values: List<Int>, colors: List<Color>, description: String) {
    val total = values.sum().coerceAtLeast(1)
    Box(Modifier.fillMaxWidth().height(200.dp).semantics { contentDescription = description }, contentAlignment = Alignment.Center) {
        Canvas(Modifier.size(180.dp)) {
            val stroke = size.minDimension * 0.45f / 2
            val inset = stroke / 2
            val gap = if (values.count { it > 0 } > 1) 1.5f else 0f
            var start = -90f
            values.forEachIndexed { i, v ->
                if (v <= 0) return@forEachIndexed
                val sweep = 360f * v / total
                drawArc(
                    colors[i % colors.size], start + gap / 2, (sweep - gap).coerceAtLeast(0.5f), useCenter = false,
                    topLeft = Offset(inset, inset), size = Size(size.width - stroke, size.height - stroke), style = Stroke(width = stroke),
                )
                start += sweep
            }
        }
    }
}

// MARK: - Visão geral

@Composable
private fun DashboardOverviewTab() {
    val session = LocalSession.current
    val zone = session.me?.timeZone ?: SaoPaulo
    var data by remember { mutableStateOf<DashboardOverview?>(null) }
    var error by remember { mutableStateOf<Throwable?>(null) }
    var client by remember { mutableStateOf<SuggestOption?>(null) }
    var periodDays by remember { mutableStateOf(30) }
    var weekly by remember { mutableStateOf(true) }

    suspend fun load() {
        try {
            data = DashboardsService(session.client).overview(periodDays, client?.id)
            error = null
        } catch (e: ApiError.Cancelled) {
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            error = e
        }
    }
    LaunchedEffect(client?.id, periodDays) { load() }

    RefreshBox(onRefresh = { load() }) {
        OrvyaForm(Modifier.testTag("dashboards.visaoGeral")) {
            FormSection(footer = DashboardStyle.updated(data?.updatedAt, zone)) {
                EntityPicker("Cliente", SuggestType.CLIENT, client, { client = it }, placeholder = "Todos os clientes")
            }
            val e = error
            val d = data
            when {
                e != null && d == null -> Box(Modifier.fillMaxWidth().heightIn(min = 280.dp)) { ErrorStateView(e) { load() } }
                d != null -> {
                    DashboardCard("Atividades atrasadas do escritório", empty = d.overdue.totals.total == 0, emptyText = "Nenhuma atividade atrasada.") {
                        DashboardTypeKpis(d.overdue.totals)
                        DashboardByResponsibleChart(d.overdue.byResponsible)
                    }
                    DashboardCard("Movimentação de processos do escritório", empty = d.movement.active == 0, emptyText = "Nenhum processo ativo") {
                        FormPicker("Período", listOf(ChoiceOption(30, "Últimos 30 dias"), ChoiceOption(60, "Últimos 60 dias"), ChoiceOption(90, "Últimos 90 dias")), periodDays, { periodDays = it })
                        SegmentedControl(
                            listOf(ChoiceOption(true, "Por semana"), ChoiceOption(false, "Por mês")), weekly, { weekly = it },
                            Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 8.dp),
                        )
                        Row(Modifier.fillMaxWidth().height(androidx.compose.foundation.layout.IntrinsicSize.Min), verticalAlignment = Alignment.CenterVertically) {
                            Box(Modifier.weight(1f)) { LabeledRow("Com movimentação", BR.integer(d.movement.withMovement), divider = false) }
                            OrvyaDivider(vertical = true)
                            Box(Modifier.weight(1f)) { LabeledRow("Sem movimentação", BR.integer(d.movement.withoutMovement), divider = false) }
                        }
                        val buckets = if (weekly) d.movement.weekly else d.movement.monthly
                        VerticalBars(
                            buckets.map { it.label }, listOf(buckets.map { it.count }), listOf(Orvya.colors.brandPrimary),
                            description = "Andamentos por ${if (weekly) "semana" else "mês"}",
                        )
                    }
                    DashboardCard("Processos do escritório", "Ativos ao fim de cada mês.") {
                        d.matters.months.forEach { m ->
                            Row(Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                                Text(m.label, style = Orvya.type.body, color = Orvya.colors.ink, modifier = Modifier.weight(1f))
                                Text(BR.integer(m.count), style = Orvya.type.headline.monospacedDigits(), color = Orvya.colors.ink)
                                Spacer(Modifier.width(8.dp))
                                val v = m.variation
                                Text(
                                    "${if (v > 0) "+" else ""}${CalcMoney.number(v, if (Math.rint(v) == v) 0 else 1)}%",
                                    style = Orvya.type.caption.monospacedDigits(),
                                    color = if (v > 0) Orvya.colors.statusSuccess else if (v < 0) Orvya.colors.statusDanger else Orvya.colors.graphite,
                                    modifier = Modifier.semantics { contentDescription = "${CalcMoney.number(v, 1)}% comparado ao mês anterior" },
                                )
                            }
                        }
                        CalcNote(
                            "Hoje: ${d.matters.lawsuits} ${if (d.matters.lawsuits == 1) "processo judicial" else "processos judiciais"} e ${d.matters.cases} ${if (d.matters.cases == 1) "extrajudicial" else "extrajudiciais"} ativos.",
                        )
                    }
                }
                else -> LoadingRow()
            }
        }
    }
}

// MARK: - Gestão estratégica

@Composable
private fun DashboardStrategicTab() {
    val session = LocalSession.current
    var data by remember { mutableStateOf<DashboardStrategic?>(null) }
    var error by remember { mutableStateOf<Throwable?>(null) }
    var period by remember { mutableStateOf(DashboardPeriod.MONTH) }
    var people by remember { mutableStateOf(listOf<String>()) }
    var members by remember { mutableStateOf(listOf<MemberLookup>()) }

    suspend fun load() {
        try {
            data = DashboardsService(session.client).strategic(period, people)
            error = null
        } catch (e: ApiError.Cancelled) {
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            error = e
        }
    }
    LaunchedEffect(Unit) { members = runCatching { LookupService(session.client).members() }.getOrDefault(emptyList()) }
    LaunchedEffect(period, people) { load() }

    RefreshBox(onRefresh = { load() }) {
        OrvyaForm(Modifier.testTag("dashboards.estrategica")) {
            DashboardPeopleFilter(period, { period = it }, people, { people = it }, members)
            val e = error
            val d = data
            when {
                e != null && d == null -> Box(Modifier.fillMaxWidth().heightIn(min = 280.dp)) { ErrorStateView(e) { load() } }
                d != null -> {
                    val periodText = "${d.period.label}."
                    val mv = d.movementByResponsible
                    DashboardCard(
                        "Movimentação por responsável", periodText, empty = mv.insufficient || mv.items.isEmpty(),
                        emptyText = if (mv.insufficient) "São necessários ao menos 3 responsáveis com processos ativos." else "Nenhuma movimentação no período",
                    ) {
                        HorizontalBars(mv.items.map { it.name to listOf(it.count) }, listOf(Orvya.colors.brandPrimary), showValues = true)
                    }
                    DashboardCard("Atividades a concluir por responsável", periodText, empty = d.toDoByResponsible.totals.total == 0, emptyText = "Nenhuma atividade a concluir no período") {
                        DashboardTypeKpis(d.toDoByResponsible.totals)
                        DashboardByResponsibleChart(d.toDoByResponsible.items)
                    }
                    val am = d.activeMattersByResponsible
                    DashboardCard(
                        "Distribuição de processos ativos por responsável", "${BR.integer(am.total)} processos ativos, independentemente do período.",
                        empty = am.total == 0, emptyText = "Nenhum processo ativo",
                    ) {
                        val series = DashboardStyle.series()
                        val items = am.items
                        val withChart = items.size <= series.size
                        if (withChart) {
                            Donut(items.map { it.count }, series, items.joinToString("; ") { "${it.name}: ${it.count} processos (${CalcMoney.number(it.pct ?: 0.0, 1)}%)" })
                        }
                        items.forEachIndexed { i, item ->
                            Row(Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                                if (withChart) {
                                    Box(Modifier.size(10.dp).background(series[i % series.size], CircleShape))
                                    Spacer(Modifier.width(8.dp))
                                }
                                Text(item.name, style = Orvya.type.subheadline, color = Orvya.colors.ink, modifier = Modifier.weight(1f))
                                Text("${BR.integer(item.count)} · ${CalcMoney.number(item.pct ?: 0.0, 1)}%", style = Orvya.type.subheadline.monospacedDigits(), color = Orvya.colors.graphite)
                            }
                        }
                    }
                    DashboardCard("Atividades concluídas por responsável", periodText, empty = d.doneByResponsible.totals.total == 0, emptyText = "Nenhuma atividade concluída no período") {
                        DashboardTypeKpis(d.doneByResponsible.totals)
                        DashboardByResponsibleChart(d.doneByResponsible.items)
                    }
                    val cc = d.mattersCreatedClosed
                    DashboardCard("Processos cadastrados e encerrados", "Últimos 6 meses.", empty = cc.all { it.created == 0 && it.closed == 0 }) {
                        val colors = listOf(Orvya.colors.brandPrimary, Orvya.colors.statusWarning)
                        VerticalBars(cc.map { it.label }, listOf(cc.map { it.created }, cc.map { it.closed }), colors, grouped = true, height = 200, description = "Processos cadastrados e encerrados por mês")
                        Legend(listOf("Cadastrados" to colors[0], "Encerrados" to colors[1]))
                        CalcDisclosure("Ver números") {
                            cc.forEach { m -> LabeledRow(m.label, "${m.created} cadastrados · ${m.closed} encerrados") }
                        }
                    }
                }
                else -> LoadingRow()
            }
        }
    }
}

// MARK: - Estatísticas pessoais

@Composable
private fun DashboardPersonalTab() {
    val session = LocalSession.current
    val zone = session.me?.timeZone ?: SaoPaulo
    var data by remember { mutableStateOf<DashboardPersonal?>(null) }
    var error by remember { mutableStateOf<Throwable?>(null) }

    suspend fun load() {
        try {
            data = DashboardsService(session.client).personal()
            error = null
        } catch (e: ApiError.Cancelled) {
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            error = e
        }
    }
    LaunchedEffect(Unit) { load() }

    RefreshBox(onRefresh = { load() }) {
        OrvyaForm(Modifier.testTag("dashboards.pessoal")) {
            val e = error
            val d = data
            when {
                e != null && d == null -> Box(Modifier.fillMaxWidth().heightIn(min = 280.dp)) { ErrorStateView(e) { load() } }
                d != null -> {
                    DashboardCard(
                        "Atividades concluídas de sua responsabilidade", "Últimos 12 meses.", empty = d.totals.total == 0,
                        emptyText = "Você ainda não concluiu atividades nos últimos 12 meses",
                    ) {
                        DashboardTypeKpis(d.totals)
                        val colors = DashboardStyle.types.map { DashboardStyle.color(it) }
                        VerticalBars(
                            d.months.map { it.label }, DashboardStyle.types.map { t -> d.months.map { it.totals.value(t) } }, colors,
                            height = 220, description = "Atividades concluídas por mês e tipo",
                        )
                        Legend(DashboardStyle.types.map { it.plural }.zip(colors))
                        CalcDisclosure("Ver números") { d.months.forEach { m -> LabeledRow(m.label, "${m.totals.total}") } }
                    }
                    DashboardStyle.updated(d.updatedAt, zone)?.let { CalcNote(it) }
                }
                else -> LoadingRow()
            }
        }
    }
}

// MARK: - Análise de atividades

@Composable
private fun DashboardActivitiesView() {
    val session = LocalSession.current
    var data by remember { mutableStateOf<DashboardActivities?>(null) }
    var error by remember { mutableStateOf<Throwable?>(null) }
    var period by remember { mutableStateOf(DashboardPeriod.WEEK) }
    var people by remember { mutableStateOf(listOf<String>()) }
    var members by remember { mutableStateOf(listOf<MemberLookup>()) }

    suspend fun load() {
        try {
            data = DashboardsService(session.client).activities(period, people)
            error = null
        } catch (e: ApiError.Cancelled) {
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            error = e
        }
    }
    LaunchedEffect(Unit) { members = runCatching { LookupService(session.client).members() }.getOrDefault(emptyList()) }
    LaunchedEffect(period, people) { load() }

    OrvyaScreen(title = "Análise de atividades", modifier = Modifier.testTag("dashboards.analise")) {
        RefreshBox(onRefresh = { load() }) {
            OrvyaForm {
                DashboardPeopleFilter(period, { period = it }, people, { people = it }, members)
                val e = error
                val d = data
                when {
                    e != null && d == null -> Box(Modifier.fillMaxWidth().heightIn(min = 280.dp)) { ErrorStateView(e) { load() } }
                    d != null -> {
                        DashboardCard("Atividades a concluir", "${d.period.label}.", empty = d.toDo.totals.total == 0, emptyText = "Nenhuma atividade a concluir no período") {
                            DashboardTypeKpis(d.toDo.totals)
                            DashboardByResponsibleChart(d.toDo.byResponsible)
                        }
                        DashboardCard("Atividades concluídas", "Últimos 3 meses.", empty = d.done.totals.total == 0, emptyText = "Nenhuma atividade concluída nos últimos 3 meses") {
                            DashboardTypeKpis(d.done.totals)
                            DashboardByResponsibleChart(d.done.byResponsible)
                        }
                    }
                    else -> LoadingRow()
                }
            }
        }
    }
}

