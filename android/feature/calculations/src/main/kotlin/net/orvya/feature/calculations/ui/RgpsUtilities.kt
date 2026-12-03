package net.orvya.feature.calculations.ui

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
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
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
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
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.dp
import java.io.File
import java.time.LocalDate
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import net.orvya.core.files.FilePreviewOverlay
import net.orvya.core.files.PickedFile
import net.orvya.core.files.TemporaryFiles
import net.orvya.core.files.copyToClipboard
import net.orvya.core.files.openUrl
import net.orvya.core.files.readPickedFile
import net.orvya.core.files.rememberFilePreviewer
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.LocalNavigator
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.nav.ScreenSearch
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.state.rememberActionRunner
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.theme.monospacedDigits
import net.orvya.core.theme.w
import net.orvya.core.ui.AddFieldButton
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.EmptyStateView
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.FieldErrorText
import net.orvya.core.ui.FormButton
import net.orvya.core.ui.FormMultilineField
import net.orvya.core.ui.FormPicker
import net.orvya.core.ui.FormRow
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.FormTextField
import net.orvya.core.ui.FormToggle
import net.orvya.core.ui.LabeledRow
import net.orvya.core.ui.ListRow
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.ProgressSpinner
import net.orvya.core.ui.RowDivider
import net.orvya.core.ui.SegmentedControl
import net.orvya.core.ui.SectionHeader
import net.orvya.core.ui.StatusBadge
import net.orvya.core.ui.TextLinkButton
import net.orvya.core.ui.pressDim
import net.orvya.core.ui.sfIcon
import net.orvya.feature.calculations.data.CalcDates
import net.orvya.feature.calculations.data.CalcFormat
import net.orvya.feature.calculations.data.CalculationsService
import net.orvya.feature.calculations.data.RgpsCountKind
import net.orvya.feature.calculations.data.RgpsDays360Method
import net.orvya.feature.calculations.data.RgpsIntegrationStatus
import net.orvya.feature.calculations.data.RgpsLabels
import net.orvya.feature.calculations.data.RgpsOutcome
import net.orvya.feature.calculations.data.RgpsPatterns
import net.orvya.feature.calculations.data.RgpsSex
import net.orvya.feature.calculations.data.RgpsSimulators
import net.orvya.feature.calculations.data.RgpsSpecialItem
import net.orvya.feature.calculations.data.RgpsSpecialTimePage
import net.orvya.feature.calculations.data.RgpsTcPeriod
import net.orvya.feature.calculations.data.RgpsTcResult
import net.orvya.feature.calculations.data.RgpsTime
import net.orvya.feature.calculations.data.RgpsTrecho
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.DownloadedFile
import net.orvya.kit.iso

/**
 * Utilidades (RGPS): pesquisa de tempo especial (Fábrica de Cálculos) e ferramentas que rodam no aparelho — soma de
 * tempo, conversor especial, prescrição e intervalo, simuladores de tempo e de renda, segmentador de PDF e extrator.
 */
@Composable
internal fun RgpsUtilitiesView() {
    val session = LocalSession.current
    val navigator = LocalNavigator.current
    OrvyaScreen(title = "Utilidades") {
        if (session.me?.flag("rgpsCalculations") != true) {
            CalcPlanUnavailable("Os cálculos previdenciários ainda não estão disponíveis para este escritório.")
        } else {
            OrvyaForm {
                FormSection(footer = "Pesquisa nos decretos, pela Fábrica de Cálculos.") {
                    Tool("Tempo especial", "book", "tempo-especial") { navigator.push { RgpsSpecialTimeView() } }
                }
                FormSection("Calculadoras") {
                    Tool("Soma de tempo", "plus.forwardslash.minus", "soma") { navigator.push { RgpsTimeSumView() } }
                    Tool("Conversor especial", "arrow.left.arrow.right", "conversor") { navigator.push { RgpsConverterView() } }
                    Tool("Prescrição e intervalo", "calendar.badge.clock", "prescricao") { navigator.push { RgpsPrescriptionView() } }
                }
                FormSection("Simuladores", footer = "Simulação aproximada: não substitui as calculadoras completas.") {
                    Tool("Simulador TC", "clock.arrow.circlepath", "simulador-tc") { navigator.push { RgpsTcSimulatorView() } }
                    Tool("Simulador RMA", "chart.line.uptrend.xyaxis", "simulador-rma") { navigator.push { RgpsRmaSimulatorView() } }
                }
                FormSection {
                    Tool("Segmentador PDF", "square.split.2x1", "segmentador") { navigator.push { RgpsPdfSplitterView() } }
                    Tool("Extrator de padrões", "text.magnifyingglass", "extrator") { navigator.push { RgpsPatternExtractorView() } }
                }
            }
        }
    }
}

@Composable
private fun Tool(title: String, icon: String, id: String, onClick: () -> Unit) {
    net.orvya.core.ui.FormNavRow(title, Modifier.testTag("calculations.utilidades.$id"), icon = icon, onClick = onClick)
}

// MARK: - Tempo especial

@Composable
private fun RgpsSpecialTimeView() {
    val session = LocalSession.current
    val context = LocalContext.current
    var term by remember { mutableStateOf("") }
    var decrees by remember { mutableStateOf(listOf<String>()) }
    var type by remember { mutableStateOf("") }
    var page by remember { mutableStateOf(1) }
    var result by remember { mutableStateOf<RgpsSpecialTimePage?>(null) }
    var error by remember { mutableStateOf<Throwable?>(null) }
    var loading by remember { mutableStateOf(false) }
    var integration by remember { mutableStateOf<RgpsIntegrationStatus?>(null) }

    suspend fun search() {
        loading = true
        try {
            result = CalculationsService(session.client).specialTime(term, decrees, if (type.isEmpty()) emptyList() else listOf(type), page)
            error = null
        } catch (e: ApiError.Cancelled) {
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            error = e
        } finally {
            loading = false
        }
    }

    LaunchedEffect(Unit) { integration = runCatching { CalculationsService(session.client).rgpsStatus() }.getOrNull() }
    LaunchedEffect(term, decrees, type) { page = 1 }
    LaunchedEffect(term, decrees, type, page, integration?.active == true) {
        if (integration?.active != true) return@LaunchedEffect
        delay(400)
        search()
    }

    OrvyaScreen(
        title = "Tempo especial",
        modifier = Modifier.testTag("calculations.tempoEspecial"),
        search = ScreenSearch(term, { term = it }, "Agente nocivo, atividade ou código"),
    ) {
        val i = integration
        if (i != null && !i.active) {
            EditorBanner(i.message ?: "A pesquisa de tempo especial depende da integração com a Fábrica de Cálculos.", StatusTone.WARNING)
        } else {
            LazyColumn(Modifier.fillMaxSize()) {
                item {
                    FormSection(footer = "O enquadramento depende do caso concreto.") {
                        FormPicker(
                            "Tipo de enquadramento",
                            listOf(ChoiceOption("", "Todos"), ChoiceOption("AGENTE_NOCIVO", "Agentes nocivos"), ChoiceOption("CATEGORIA_PROFISSIONAL", "Categorias profissionais")),
                            type, { type = it },
                        )
                        CalcMultiSelect("Decretos", RgpsLabels.decretosTempoEspecial, decrees) { decrees = it }
                    }
                }
                val e = error
                val r = result
                when {
                    e != null -> item { Box(Modifier.fillMaxWidth().heightIn(min = 240.dp)) { ErrorStateView(e) { search() } } }
                    r != null && r.items.isEmpty() -> item { Box(Modifier.fillMaxWidth().heightIn(min = 240.dp)) { EmptyStateView("Nenhum trecho encontrado", icon = "line.3.horizontal.decrease") } }
                    r != null -> {
                        val items = r.items.mapNotNull { RgpsSpecialItem.from(it) }
                        item {
                            SectionHeader(
                                "${r.page.count} ${if (r.page.count == 1) "trecho" else "trechos"}${items.firstOrNull()?.correctedTerm?.let { " · pesquisado como \"$it\"" } ?: ""}",
                                uppercase = false,
                            )
                        }
                        items.forEach { item ->
                            item(key = item.id) {
                                SpecialRow(item) { url -> openUrl(context, url) }
                                RowDivider()
                            }
                        }
                        if (r.page.last > 1) {
                            item {
                                Row(Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                                    TextLinkButton("Anterior", enabled = page > 1) { page -= 1 }
                                    Spacer(Modifier.weight(1f))
                                    Text("$page de ${r.page.last}", style = Orvya.type.footnote, color = Orvya.colors.graphite)
                                    Spacer(Modifier.weight(1f))
                                    TextLinkButton("Próxima", enabled = page < r.page.last) { page += 1 }
                                }
                            }
                        }
                    }
                    loading -> item { Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { ProgressSpinner() } }
                }
            }
        }
    }
}

@Composable
private fun SpecialRow(item: RgpsSpecialItem, onOpen: (String) -> Unit) {
    Column(Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 10.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            StatusBadge(item.code, StatusTone.INFO)
            item.typeLabel?.let { StatusBadge(it, StatusTone.NEUTRAL) }
        }
        if (item.decree.isNotEmpty()) Text(item.decree, style = Orvya.type.caption, color = Orvya.colors.graphite)
        Trechos(item.names, Orvya.type.subheadline.w(FontWeight.SemiBold))
        Trechos(item.descriptions, Orvya.type.subheadline)
        item.minimumTime?.let { Text("Tempo mínimo: $it", style = Orvya.type.caption, color = Orvya.colors.ink) }
        item.classification?.let { Text("Classificação: $it", style = Orvya.type.caption, color = Orvya.colors.ink) }
        Trechos(item.observations, Orvya.type.caption)
        item.sourceURL?.let { url -> TextLinkButton(item.sourceName ?: "Fonte oficial", style = Orvya.type.caption) { onOpen(url) } }
    }
}

@Composable
private fun Trechos(list: List<RgpsTrecho>, style: androidx.compose.ui.text.TextStyle) {
    list.forEach { t ->
        Column(verticalArrangement = Arrangement.spacedBy(1.dp)) {
            Text(t.texto, style = style.copy(textDecoration = if (t.revogado != null) TextDecoration.LineThrough else null), color = Orvya.colors.ink)
            t.note?.let { Text(it, style = Orvya.type.caption2, color = Orvya.colors.graphite) }
        }
    }
}

// MARK: - Soma de tempo

private data class SumEntry(val expr: String, val result: String, val days: Int)

private val sumKeys = listOf("7", "8", "9", "C", "4", "5", "6", "a", "+", "1", "2", "3", "m", "−", "±", "0", "/", "d", "=")

private fun keyLabel(k: String): String = when (k) {
    "C" -> "Limpar memória"
    "±" -> "Inverter o sinal do último termo"
    "a" -> "anos"
    "m" -> "meses"
    "d" -> "dias"
    "−" -> "menos"
    "+" -> "mais"
    "=" -> "igual"
    "/" -> "barra"
    else -> k
}

@Composable
private fun RgpsTimeSumView() {
    val toasts = LocalToasts.current
    val context = LocalContext.current
    var expression by remember { mutableStateOf("") }
    var history by remember { mutableStateOf(listOf<SumEntry>()) }
    var error by remember { mutableStateOf<String?>(null) }
    val parsed = RgpsTime.parseExpression(expression)
    val live = if (parsed is RgpsTime.Expression.Ok && expression.isNotBlank()) parsed.days else history.firstOrNull()?.days ?: 0

    fun calculate() {
        when (val r = RgpsTime.parseExpression(expression)) {
            is RgpsTime.Expression.Failure -> error = r.message
            is RgpsTime.Expression.Ok -> {
                error = null
                history = (listOf(SumEntry(RgpsTime.describe(r.terms), RgpsTime.formatDuration(r.days), r.days)) + history).take(20)
                expression = ""
            }
        }
    }

    fun press(key: String) {
        when (key) {
            "C" -> {
                expression = ""
                history = emptyList()
                error = null
            }
            "=" -> calculate()
            "±" -> {
                val i = expression.indexOfLast { it == '+' || it == '-' }
                expression = if (i >= 0) {
                    expression.substring(0, i) + (if (expression[i] == '+') "-" else "+") + expression.substring(i + 1)
                } else {
                    "- ${expression.trim()}"
                }
            }
            "+", "−" -> expression = "${expression.trim()} ${if (key == "+") "+" else "-"} "
            "a", "m", "d" -> expression += "$key "
            else -> expression += key
        }
    }

    OrvyaScreen(title = "Soma de tempo") {
        OrvyaForm {
            FormSection(footer = "Ex.: 3a 5m 3d ou 01/03/1990 a 01/04/1990. Ano de 360 dias e mês de 30 (DIAS360).") {
                FormTextField(
                    "3a 5m 3d + 10a 0m 4d", expression, { expression = it }, Modifier.testTag("calculations.soma.expressao"),
                    capitalization = androidx.compose.ui.text.input.KeyboardCapitalization.None,
                    imeAction = androidx.compose.ui.text.input.ImeAction.Done, onImeAction = { calculate() },
                )
                error?.let { FieldErrorText(it, Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 4.dp)) }
                Row(
                    Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 10.dp).testTag("calculations.soma.resultado"),
                    verticalAlignment = Alignment.Bottom,
                ) {
                    Text(RgpsTime.formatDuration(live), style = Orvya.type.title2.w(FontWeight.SemiBold).monospacedDigits(), color = Orvya.colors.ink, modifier = Modifier.weight(1f))
                    Text(RgpsTime.formatDayCount(live), style = Orvya.type.body, color = Orvya.colors.graphite)
                }
                RowDivider()
            }
            FormSection {
                Column(Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    sumKeys.chunked(5).forEach { row ->
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            row.forEach { key ->
                                val tint = when (key) {
                                    "C" -> Orvya.colors.statusDanger
                                    "=", "+", "−" -> Orvya.colors.brandPrimary
                                    else -> Orvya.colors.graphite
                                }
                                KeypadKey(key, keyLabel(key), tint, Modifier.weight(1f)) { press(key) }
                            }
                            repeat(5 - row.size) { Spacer(Modifier.weight(1f)) }
                        }
                    }
                }
            }
            if (history.isNotEmpty()) {
                FormSection("Histórico") {
                    history.forEach { h ->
                        ListRow(actions = listOf(MenuItem("Copiar", icon = "doc.on.doc") {
                            copyToClipboard(context, "${h.result} (${RgpsTime.formatDayCount(h.days)})")
                            toasts.success("Resultado copiado.")
                        })) {
                            Column(Modifier.weight(1f)) {
                                Text(h.expr, style = Orvya.type.caption, color = Orvya.colors.graphite)
                                Text("= ${h.result} · ${RgpsTime.formatDayCount(h.days)}", style = Orvya.type.body.monospacedDigits(), color = Orvya.colors.ink)
                            }
                        }
                        RowDivider()
                    }
                }
            }
        }
    }
}

@Composable
private fun KeypadKey(key: String, label: String, tint: Color, modifier: Modifier, onClick: () -> Unit) {
    Box(
        modifier.heightIn(min = 44.dp).background(tint.copy(alpha = 0.12f), RoundedCornerShape(10.dp))
            .semantics { contentDescription = label }.pressDim(onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Text(key, style = Orvya.type.title3, color = tint)
    }
}

// MARK: - Conversor especial

@Composable
private fun RgpsConverterView() {
    val toasts = LocalToasts.current
    val context = LocalContext.current
    var from by remember { mutableStateOf(RgpsCountKind.COMUM) }
    var to by remember { mutableStateOf(RgpsCountKind.ESPECIAL_25) }
    var sex by remember { mutableStateOf(RgpsSex.MALE) }
    var years by remember { mutableStateOf<Int?>(null) }
    var months by remember { mutableStateOf<Int?>(null) }
    var days by remember { mutableStateOf<Int?>(null) }
    val total = (years ?: 0) * 360 + (months ?: 0) * 30 + (days ?: 0)
    val factor = RgpsTime.specialFactorCents(from, to, sex)
    val converted = RgpsTime.convertDays(total, factor)
    val kinds = RgpsCountKind.entries.map { ChoiceOption(it, it.label) }
    OrvyaScreen(title = "Conversor especial") {
        OrvyaForm {
            FormSection {
                FormPicker("Origem", kinds, from, { from = it })
                FormPicker("Destino", kinds, to, { to = it })
                FormPicker("Sexo", RgpsSex.entries.map { ChoiceOption(it, it.label) }, sex, { sex = it })
            }
            FormSection {
                CalcIntegerField("Anos", years, { years = it })
                CalcIntegerField("Meses", months, { months = it })
                CalcIntegerField("Dias", days, { days = it })
            }
            FormSection(footer = "Fator com duas casas; dias convertidos truncados.") {
                LabeledRow("Original", "${RgpsTime.formatDuration(total, full = true)} · ${RgpsTime.formatDayCount(total)}")
                LabeledRow("Fator", RgpsTime.factorText(factor))
                LabeledRow("Convertido", "${RgpsTime.formatDuration(converted, full = true)} · ${RgpsTime.formatDayCount(converted)}", Modifier.testTag("calculations.conversor.resultado"))
                FormButton("Copiar resultado", icon = "doc.on.doc") {
                    copyToClipboard(context, "${RgpsTime.formatDuration(converted, full = true)} (${RgpsTime.formatDayCount(converted)})")
                    toasts.success("Resultado copiado.")
                }
            }
        }
    }
}

// MARK: - Prescrição e intervalo

@Composable
private fun RgpsPrescriptionView() {
    val toasts = LocalToasts.current
    val context = LocalContext.current
    var mode by remember { mutableStateOf(0) }
    var start by remember { mutableStateOf<LocalDate?>(null) }
    var end by remember { mutableStateOf<LocalDate?>(null) }
    var method by remember { mutableStateOf(RgpsDays360Method.EXCEL) }
    var months by remember { mutableStateOf<Int?>(60) }
    var firstDue by remember { mutableStateOf<LocalDate?>(null) }
    var lastDue by remember { mutableStateOf<LocalDate?>(null) }
    var filing by remember { mutableStateOf<LocalDate?>(null) }
    var interruption by remember { mutableStateOf<LocalDate?>(null) }
    var half by remember { mutableStateOf(false) }
    var suspensionStart by remember { mutableStateOf<LocalDate?>(null) }
    var suspensionEnd by remember { mutableStateOf<LocalDate?>(null) }

    OrvyaScreen(title = "Prescrição e intervalo") {
        OrvyaForm {
            FormSection(footer = "Não calcula valores, decadência nem prescrição do fundo de direito.") {
                SegmentedControl(listOf(ChoiceOption(0, "Intervalo"), ChoiceOption(1, "Prescrição")), mode, { mode = it }, Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 8.dp))
            }
            if (mode == 0) {
                FormSection {
                    CalcDateField("Data inicial", start, { start = it })
                    CalcDateField("Data final", end, { end = it })
                    FormPicker("Método", RgpsDays360Method.entries.map { ChoiceOption(it, it.label) }, method, { method = it })
                }
                FormSection("Intervalo") {
                    val s = start
                    val e = end
                    if (s != null && e != null) {
                        val d = RgpsTime.days360(s, e, method)
                        Text(
                            "${RgpsTime.formatDuration(d, full = true)} · ${RgpsTime.formatDayCount(d)}",
                            style = Orvya.type.title3.w(FontWeight.SemiBold).monospacedDigits(), color = Orvya.colors.ink,
                            modifier = Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 10.dp).testTag("calculations.intervalo.resultado"),
                        )
                    } else {
                        CalcNote("Informe as duas datas do intervalo.", style = Orvya.type.body)
                    }
                }
            } else {
                FormSection {
                    CalcIntegerField("Prazo em meses", months, { months = it })
                    CalcDateField("Vencimento da primeira parcela", firstDue, { firstDue = it })
                    CalcDateField("Vencimento da última parcela", lastDue, { lastDue = it })
                    CalcDateField("Ajuizamento ou data prevista", filing, { filing = it })
                }
                FormSection(
                    footer = if (interruption != null) {
                        if (half) "Recomeça pela metade dos meses (arredondada para baixo), sem reduzir o prazo original." else "Recomeça pelo mesmo número de meses do prazo."
                    } else null,
                ) {
                    CalcDateField("Marco interruptivo anterior", interruption, { interruption = it })
                    if (interruption != null) {
                        FormPicker("Efeito da interrupção", listOf(ChoiceOption(false, "Reinício integral"), ChoiceOption(true, "Reinício pela metade")), half, { half = it })
                    }
                }
                FormSection(footer = if (suspensionStart != null) "Fim em branco: suspensão até o ajuizamento." else null) {
                    CalcDateField("Início da suspensão", suspensionStart, { suspensionStart = it })
                    if (suspensionStart != null) CalcDateField("Fim da suspensão", suspensionEnd, { suspensionEnd = it })
                }
                FormSection("Resultado") {
                    val f = firstDue
                    val l = lastDue
                    val fi = filing
                    if (f != null && l != null && fi != null) {
                        val outcome = RgpsTime.prescription(
                            RgpsTime.PrescriptionInput(
                                months ?: 0, f, l, fi, interruption, half, suspensionStart, if (suspensionStart == null) null else suspensionEnd,
                            ),
                        )
                        when (outcome) {
                            is RgpsOutcome.Failure -> CalcNote(outcome.message, Orvya.colors.statusDanger, Orvya.type.body)
                            is RgpsOutcome.Ok -> {
                                val r = outcome.value
                                Row(
                                    Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 8.dp).testTag("calculations.prescricao.resultado"),
                                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp),
                                ) {
                                    StatusBadge(
                                        r.status.label,
                                        when (r.status) {
                                            RgpsTime.PrescriptionStatus.NONE -> StatusTone.SUCCESS
                                            RgpsTime.PrescriptionStatus.TOTAL -> StatusTone.DANGER
                                            else -> StatusTone.WARNING
                                        },
                                    )
                                    if (r.status != RgpsTime.PrescriptionStatus.NONE) Text("Corte na dívida: ${RgpsTime.formatDateBR(r.cutoff)}", style = Orvya.type.subheadline, color = Orvya.colors.ink)
                                }
                                r.memory.forEach { CalcNote("• $it", Orvya.colors.ink) }
                                FormButton("Copiar memória", icon = "doc.on.doc") {
                                    copyToClipboard(context, r.memory.joinToString("\n"))
                                    toasts.success("Memória copiada.")
                                }
                            }
                        }
                    } else {
                        CalcNote("Informe a primeira parcela, a última parcela e o ajuizamento.", style = Orvya.type.body)
                    }
                }
            }
        }
    }
}

// MARK: - Simulador TC

@Composable
private fun RgpsTcSimulatorView() {
    var sex by remember { mutableStateOf<RgpsSex?>(null) }
    var birth by remember { mutableStateOf<LocalDate?>(null) }
    var target by remember { mutableStateOf(RgpsCountKind.COMUM) }
    var until by remember { mutableStateOf<LocalDate?>(null) }
    var periods by remember { mutableStateOf(listOf(RgpsTcPeriod())) }
    val filled = periods.filter { it.start != null || it.end != null }
    val s = sex
    val b = birth
    val result: RgpsOutcome<RgpsTcResult>? =
        if (s != null && b != null && filled.isNotEmpty()) RgpsSimulators.simulateTc(s, b, target, until, filled, CalcDates.todaySP()) else null
    val kinds = RgpsCountKind.entries.map { ChoiceOption(it, it.label) }

    fun update(id: String, transform: (RgpsTcPeriod) -> RgpsTcPeriod) {
        periods = periods.map { if (it.id == id) transform(it) else it }
    }

    OrvyaScreen(title = "Simulador TC") {
        OrvyaForm {
            FormSection(footer = "Tempo e carência. Para benefícios e RMI, use RGPS Benefícios. Limite em branco: hoje.") {
                FormPicker("Sexo", listOf(ChoiceOption<RgpsSex?>(null, "Escolha")) + RgpsSex.entries.map { ChoiceOption<RgpsSex?>(it, it.label) }, sex, { sex = it })
                CalcDateField("Nascimento", birth, { birth = it })
                FormPicker("Contagem", kinds, target, { target = it })
                CalcDateField("Limitar até", until, { until = it })
            }
            FormSection("Períodos") {
                periods.forEach { p ->
                    val ok = result as? RgpsOutcome.Ok
                    val idx = filled.indexOfFirst { it.id == p.id }
                    val row = ok?.value?.rows?.firstOrNull { it.index == idx }
                    CalcDisclosure(
                        p.description.ifEmpty { "Período" },
                        subtitle = row?.let { "${RgpsTime.formatDuration(it.simple, full = true)}${if (it.concurrent) " *" else ""}" },
                        actions = listOf(MenuItem("Remover", icon = "trash", destructive = true) {
                            periods = periods.filter { it.id != p.id }.ifEmpty { listOf(RgpsTcPeriod()) }
                        }),
                    ) {
                        CalcDateField("Início", p.start, { v -> update(p.id) { it.copy(start = v) } })
                        CalcDateField("Término", p.end, { v -> update(p.id) { it.copy(end = v) } })
                        FormTextField("Descrição", p.description, { v -> update(p.id) { it.copy(description = v) } })
                        FormPicker("Enquadramento", kinds, p.kind, { v -> update(p.id) { it.copy(kind = v) } })
                        FormToggle("Contar carência", p.countsForGrace, { v -> update(p.id) { it.copy(countsForGrace = v) } })
                        FormToggle("Prioritário", p.priority, { v -> update(p.id) { it.copy(priority = v) } })
                    }
                }
                AddFieldButton("Incluir período") { periods = periods + RgpsTcPeriod() }
            }
            FormSection("Resultado") {
                when (result) {
                    null -> CalcNote("Informe sexo, nascimento e períodos.", style = Orvya.type.body)
                    is RgpsOutcome.Failure -> CalcNote(result.message, Orvya.colors.statusDanger, Orvya.type.body)
                    is RgpsOutcome.Ok -> {
                        val r = result.value
                        LabeledRow("Tempo simples", "${RgpsTime.formatDuration(r.simple, full = true)} · ${RgpsTime.formatDayCount(r.simple)}")
                        LabeledRow(
                            "Tempo para a contagem ${target.label.lowercase()}", "${RgpsTime.formatDuration(r.converted, full = true)} · ${RgpsTime.formatDayCount(r.converted)}",
                            Modifier.testTag("calculations.tc.convertido"),
                        )
                        LabeledRow("Carência", "${r.grace} ${if (r.grace == 1) "mês" else "meses"}")
                        LabeledRow("Idade em ${RgpsTime.formatDateBR(r.until)}", "${r.age.years}a ${r.age.months}m ${r.age.days}d")
                        r.notes.forEach { CalcNote(it, style = Orvya.type.caption) }
                        if (r.rows.any { it.concurrent }) CalcNote("* Período com concomitância.", style = Orvya.type.caption)
                    }
                }
            }
        }
    }
}

// MARK: - Simulador RMA

@Composable
private fun RgpsRmaSimulatorView() {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val scope = rememberCoroutineScope()
    var dib by remember { mutableStateOf<LocalDate?>(null) }
    var rmi by remember { mutableStateOf<String?>(null) }
    var until by remember { mutableStateOf(CalcDates.todaySP().iso.take(7)) }
    var floor by remember { mutableStateOf(true) }
    var ceiling by remember { mutableStateOf(true) }
    var loading by remember { mutableStateOf(false) }
    var result by remember { mutableStateOf<RgpsOutcome<RgpsSimulators.RmaResult>?>(null) }
    var integration by remember { mutableStateOf<RgpsIntegrationStatus?>(null) }
    LaunchedEffect(Unit) { integration = runCatching { CalculationsService(session.client).rgpsStatus() }.getOrNull() }

    fun project() {
        val d = dib
        val r = rmi
        if (d == null || r == null) {
            result = RgpsOutcome.Failure("Informe a DIB e a renda mensal inicial.")
            return
        }
        scope.launch {
            loading = true
            try {
                val svc = CalculationsService(session.client)
                val from = d.iso.take(7)
                val to = until
                val (readjust, limits) = coroutineScope {
                    val a = async { svc.table("reajuste", from, to) }
                    val b = async { svc.table("limites", from, to) }
                    a.await() to b.await()
                }
                result = RgpsSimulators.projectRma(
                    d, r, to, floor, ceiling,
                    readjust.mapNotNull { RgpsSimulators.ReadjustmentRow.from(it) }, limits.mapNotNull { RgpsSimulators.LimitRow.from(it) },
                )
            } catch (e: kotlinx.coroutines.CancellationException) {
                throw e
            } catch (e: Throwable) {
                toasts.error(e)
            } finally {
                loading = false
            }
        }
    }

    OrvyaScreen(
        title = "Simulador RMA",
        // A projeção fica fixa embaixo; o resultado aparece logo abaixo dos dados.
        bottomBar = { BottomAction("Projetar renda", enabled = integration?.tables != false, loading = loading, testTag = "calculations.rma.projetar") { project() } },
    ) {
        OrvyaForm {
            if (integration?.tables == false) EditorBanner("Tabelas de reajuste indisponíveis: a integração com a Fábrica de Cálculos está desligada.", StatusTone.WARNING)
            FormSection(footer = "Reajustes anuais (o primeiro proporcional), com piso e teto. Sem IRT e revisões.") {
                CalcDateField("DIB", dib, { dib = it })
                CalcDecimalField("Renda mensal inicial", rmi, { rmi = it })
                RgpsMonthField("Limitar até", until) { until = it }
                FormToggle("Não ficar abaixo do mínimo", floor, { floor = it })
                FormToggle("Limitar ao teto", ceiling, { ceiling = it })
            }
            when (val r = result) {
                is RgpsOutcome.Failure -> FormSection { CalcNote(r.message, Orvya.colors.statusDanger, Orvya.type.body) }
                is RgpsOutcome.Ok -> FormSection("Renda em ${CalcFormat.month(r.value.until)}") {
                    Text(
                        BR.money(r.value.rma), style = Orvya.type.title3.w(FontWeight.SemiBold).monospacedDigits(), color = Orvya.colors.ink,
                        modifier = Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 8.dp),
                    )
                    RowDivider()
                    r.value.rows.forEach { row ->
                        Column(Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Text(CalcFormat.month(row.competencia), style = Orvya.type.subheadline.monospacedDigits(), color = Orvya.colors.ink)
                                Spacer(Modifier.width(8.dp))
                                Text("${row.rate}%", style = Orvya.type.subheadline, color = Orvya.colors.graphite, modifier = Modifier.weight(1f))
                                Text("${BR.money(row.before)} → ${BR.money(row.after)}", style = Orvya.type.subheadline.monospacedDigits(), color = Orvya.colors.ink)
                            }
                            listOfNotNull(row.note, row.source).ifEmpty { null }?.let {
                                Text(it.joinToString(" · "), style = Orvya.type.caption, color = Orvya.colors.graphite)
                            }
                        }
                        RowDivider()
                    }
                }
                null -> Unit
            }
        }
    }
}

// MARK: - Segmentador de PDF

@Composable
private fun RgpsPdfSplitterView() {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    val previewer = rememberFilePreviewer()
    var file by remember { mutableStateOf<PickedFile?>(null) }
    var ranges by remember { mutableStateOf("") }
    var output by remember { mutableStateOf<List<File>?>(null) }
    val launcher = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri == null) return@rememberLauncherForActivityResult
        val picked = readPickedFile(context, uri)
        if (picked == null) toasts.error("Não foi possível abrir o arquivo.") else file = picked.copy(mimeType = "application/pdf")
    }

    fun run() {
        val f = file ?: return toasts.error("Selecione o PDF.")
        if (ranges.isBlank()) return toasts.error("Informe os intervalos de páginas.")
        scope.launch {
            var downloaded: DownloadedFile? = null
            val text = ranges
            val ok = runner.run { downloaded = CalculationsService(session.client).splitPdf(f.name, f.data, text) }
            val d = downloaded
            if (!ok || d == null) {
                runner.error?.let { toasts.error(it) }
                return@launch
            }
            toasts.success("Segmentos gerados.")
            if (d.isPDF) {
                previewer.open { d }
            } else {
                val local = runCatching { withContext(Dispatchers.IO) { TemporaryFiles.write(context, d) } }.getOrNull()
                if (local != null) output = listOf(local)
            }
        }
    }

    OrvyaScreen(
        title = "Segmentador PDF",
        bottomBar = { BottomAction("Gerar segmentos", loading = runner.isRunning, testTag = "calculations.segmentador.gerar") { run() } },
    ) {
        OrvyaForm {
            FormSection("Intervalos de páginas", footer = "Um intervalo gera um PDF; vários, um ZIP. O arquivo não é enviado à Fábrica.") {
                AddFieldButton(if (file == null) "Selecionar PDF" else "Trocar PDF", icon = "doc.badge.plus", modifier = Modifier.testTag("calculations.segmentador.arquivo")) {
                    launcher.launch(arrayOf("application/pdf"))
                }
                file?.let { CalcNote("${it.name} · ${BR.fileSize(it.size)}") }
                FormTextField("1-3, 4, 5-12", ranges, { ranges = it }, Modifier.testTag("calculations.segmentador.intervalos"), keyboardType = KeyboardType.Text)
            }
        }
        FilePreviewOverlay(previewer)
    }
    OrvyaSheet(item = output, onDismiss = { output = null }) { files -> CalcShareSheetView(files) { output = null } }
}

// MARK: - Extrator de padrões

@Composable
private fun RgpsPatternExtractorView() {
    val toasts = LocalToasts.current
    val context = LocalContext.current
    var pattern by remember { mutableStateOf("nb") }
    var custom by remember { mutableStateOf("") }
    var text by remember { mutableStateOf("") }
    var unique by remember { mutableStateOf(true) }
    val regex = if (pattern == "custom") custom else RgpsPatterns.all.firstOrNull { it.key == pattern }?.regex ?: ""
    val matches: List<String>? = if (regex.isEmpty() || text.isEmpty()) emptyList() else RgpsPatterns.matches(regex, text, unique)

    OrvyaScreen(title = "Extrator de padrões") {
        OrvyaForm {
            FormSection {
                FormPicker(
                    "Padrão",
                    RgpsPatterns.all.map { ChoiceOption(it.key, it.label) } + ChoiceOption("custom", "Expressão regular personalizada"),
                    pattern, { pattern = it },
                )
                if (pattern == "custom") {
                    FormTextField("\\d{2}/\\d{4}", custom, { custom = it }, capitalization = androidx.compose.ui.text.input.KeyboardCapitalization.None)
                    if (matches == null) FieldErrorText("Expressão regular inválida.", Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 4.dp))
                }
            }
            FormSection("Texto") {
                FormMultilineField("Cole aqui o texto do CNIS, da carta de concessão ou do processo.", text, { text = it }, Modifier.testTag("calculations.extrator.texto"), minLines = 6)
                FormToggle("Sem repetições", unique, { unique = it })
            }
            if (!matches.isNullOrEmpty()) {
                FormSection(
                    "${matches.size} ${if (matches.size == 1) "ocorrência" else "ocorrências"}",
                    headerTrailing = {
                        TextLinkButton("Copiar", style = Orvya.type.footnote) {
                            copyToClipboard(context, matches.joinToString("\n"))
                            toasts.success(if (matches.size == 1) "Ocorrência copiada." else "Ocorrências copiadas.")
                        }
                    },
                ) {
                    SelectionContainer {
                        Column {
                            matches.forEachIndexed { i, m ->
                                FormRow { Text("${i + 1}. $m", style = Orvya.type.body.monospacedDigits(), color = Orvya.colors.ink) }
                            }
                        }
                    }
                }
            }
        }
    }
}
