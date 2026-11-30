package net.orvya.feature.calculations.ui

import android.content.ClipData
import android.content.Context
import android.content.Intent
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
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import java.io.File
import java.time.LocalDate
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.doubleOrNull
import net.orvya.core.files.TemporaryFiles
import net.orvya.core.nav.LocalNavigator
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.nav.TopBarTextButton
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.theme.w
import net.orvya.core.ui.AddFieldButton
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.FieldErrorText
import net.orvya.core.ui.FormDateField
import net.orvya.core.ui.FormLabeledTextField
import net.orvya.core.ui.FormNavRow
import net.orvya.core.ui.FormPicker
import net.orvya.core.ui.FormRow
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.OrvyaDropdown
import net.orvya.core.ui.StateMessageView
import net.orvya.core.ui.StatusBadge
import net.orvya.core.ui.SuggestSearchList
import net.orvya.core.ui.dividedItems
import net.orvya.core.ui.ListRow
import net.orvya.core.ui.sfIcon
import net.orvya.feature.calculations.data.CalcCatalog
import net.orvya.feature.calculations.data.CalcDecimal
import net.orvya.feature.calculations.data.CalcFormat
import net.orvya.feature.calculations.data.RgpsCatalogLabels
import net.orvya.feature.calculations.data.RgpsOption
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.SuggestType
import net.orvya.kit.parseLocalDate

// Componentes do grupo Cálculos / IA / Relatórios / Painéis (campos de data opcional, número decimal, seleção múltipla,
// porteira do plano e páginas por deslocamento).

/** Bloqueia o toque no conteúdo (o `.disabled(...)` do SwiftUI), com o conteúdo esmaecido. */
internal fun Modifier.calcDisabled(disabled: Boolean): Modifier = if (!disabled) this else this.alpha(0.6f).pointerInput(Unit) {
    awaitPointerEventScope {
        while (true) awaitPointerEvent(PointerEventPass.Initial).changes.forEach { it.consume() }
    }
}

internal fun Modifier.tag(id: String?): Modifier = if (id != null) testTag(id) else this

/** Data opcional: "Definir" quando vazia; seletor do sistema e "limpar" quando preenchida. */
@Composable
internal fun CalcDateField(title: String, date: LocalDate?, onChange: (LocalDate?) -> Unit, allowsClear: Boolean = true, testTag: String? = null) {
    FormDateField(title, date, onChange, Modifier.tag(testTag ?: title), placeholder = "Definir", allowsClear = allowsClear)
}

/** Data obrigatória (sempre preenchida). */
@Composable
internal fun CalcRequiredDateField(title: String, date: LocalDate, onChange: (LocalDate) -> Unit, testTag: String? = null) {
    FormDateField(title, date, { it?.let(onChange) }, Modifier.tag(testTag ?: title))
}

/** Número decimal digitado no formato brasileiro ("1.234,56"), guardado como texto da API ("1234.56"). */
@Composable
internal fun CalcDecimalField(
    title: String,
    value: String?,
    onValueChange: (String?) -> Unit,
    money: Boolean = true,
    allowNegative: Boolean = false,
    prompt: String? = null,
    testTag: String? = null,
) {
    var text by remember { mutableStateOf(CalcDecimal.inputText(value, money)) }
    var invalid by remember { mutableStateOf(false) }
    // Valor trocado por fora (outra parcela, leitura de arquivo): reescreve o texto.
    LaunchedEffect(value) {
        if (!CalcDecimal.same(CalcDecimal.parseInput(text, allowNegative), value)) text = CalcDecimal.inputText(value, money)
    }
    Column(Modifier.fillMaxWidth()) {
        FormLabeledTextField(
            title, text,
            { newText ->
                text = newText
                if (newText.isBlank()) {
                    invalid = false
                    if (value != null) onValueChange(null)
                } else {
                    val parsed = CalcDecimal.parseInput(newText, allowNegative)
                    if (parsed != null) {
                        invalid = false
                        if (!CalcDecimal.same(parsed, value)) onValueChange(parsed)
                    } else {
                        invalid = true
                    }
                }
            },
            Modifier.tag(testTag ?: title),
            placeholder = prompt ?: if (money) "0,00" else "0",
            keyboardType = if (allowNegative) KeyboardType.Text else KeyboardType.Decimal,
            error = if (invalid) (if (allowNegative) "Use números, vírgula e o sinal de menos." else "Use números e vírgula.") else null,
        )
    }
}

/** Número inteiro opcional (dependentes, prazo em meses, ano). */
@Composable
internal fun CalcIntegerField(title: String, value: Int?, onValueChange: (Int?) -> Unit, prompt: String = "0", testTag: String? = null) {
    var text by remember { mutableStateOf(value?.toString() ?: "") }
    LaunchedEffect(value) { if (text.toIntOrNull() != value) text = value?.toString() ?: "" }
    FormLabeledTextField(
        title, text,
        { t ->
            val digits = t.filter { it.isDigit() }.take(9)
            text = digits
            val v = digits.toIntOrNull()
            if (v != value) onValueChange(v)
        },
        Modifier.tag(testTag ?: title),
        placeholder = prompt,
        keyboardType = KeyboardType.Number,
    )
}

/** Seletor de opções da Fábrica (`RgpsOption`). */
@Composable
internal fun CalcOptionPicker(title: String, options: List<RgpsOption>, selection: String, onSelect: (String) -> Unit, enabled: Boolean = true) {
    FormPicker(title, options.map { ChoiceOption(it.value, it.label) }, selection, onSelect, enabled = enabled)
}

/** Seletor de pares (valor, rótulo) do catálogo. */
@Composable
internal fun CalcPairPicker(title: String, options: List<Pair<String, String>>, selection: String, onSelect: (String) -> Unit, modifier: Modifier = Modifier, enabled: Boolean = true) {
    FormPicker(title, options.map { ChoiceOption(it.first, it.second) }, selection, onSelect, modifier, enabled = enabled)
}

/** Opção de um seletor com valor opcional ("Padrão da Fábrica", "Todos"). */
@Composable
internal fun CalcOptionalPicker(title: String, options: List<RgpsOption>, selection: String?, onSelect: (String?) -> Unit, noneLabel: String = "Padrão da Fábrica") {
    val choices = listOf(ChoiceOption<String?>(null, noneLabel)) + options.map { ChoiceOption<String?>(it.value, it.label) }
    FormPicker(title, choices, selection, onSelect)
}

/** Item de seletor com opção desabilitada (índice indisponível). */
internal data class CalcPickerItem(val value: String, val title: String, val enabled: Boolean = true)

@Composable
internal fun CalcItemsPicker(title: String, items: List<CalcPickerItem>, selection: String, onSelect: (String) -> Unit, modifier: Modifier = Modifier) {
    var open by remember { mutableStateOf(false) }
    val current = items.firstOrNull { it.value == selection }?.title ?: selection
    Box(modifier.fillMaxWidth()) {
        FormRow(onClick = { open = true }) {
            Text(title, style = Orvya.type.body, color = Orvya.colors.ink, modifier = Modifier.weight(1f))
            Spacer(Modifier.width(12.dp))
            Text(current, style = Orvya.type.body, color = Orvya.colors.graphite, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false))
            Spacer(Modifier.width(4.dp))
            Icon(sfIcon("chevron.up.chevron.down"), contentDescription = null, tint = Orvya.colors.graphite, modifier = Modifier.size(16.dp))
        }
        Box(Modifier.align(Alignment.TopEnd).padding(end = OrvyaLayout.margin)) {
            OrvyaDropdown(open, { open = false }, items.map { o -> MenuItem(o.title, checked = o.value == selection, enabled = o.enabled) { onSelect(o.value) } })
        }
    }
}

/** Seleção múltipla em lista própria (tipos, perfis, pessoas, contas). */
@Composable
internal fun CalcMultiSelect(title: String, options: List<RgpsOption>, selection: List<String>, onChange: (List<String>) -> Unit) {
    val navigator = LocalNavigator.current
    val summary = when {
        selection.isEmpty() -> "Todos"
        selection.size == 1 -> options.firstOrNull { it.value == selection[0] }?.label ?: "1 selecionado"
        else -> "${selection.size} selecionados"
    }
    FormNavRow(title, value = summary) {
        navigator.push { CalcMultiSelectScreen(title, options, selection, onChange) }
    }
}

@Composable
private fun CalcMultiSelectScreen(title: String, options: List<RgpsOption>, initial: List<String>, onChange: (List<String>) -> Unit) {
    var selection by remember { mutableStateOf(initial) }
    fun update(v: List<String>) {
        selection = v
        onChange(v)
    }
    OrvyaScreen(title = title, actions = { if (selection.isNotEmpty()) TopBarTextButton("Limpar") { update(emptyList()) } }) {
        LazyColumn(Modifier.fillMaxSize()) {
            dividedItems(options, key = { it.value }) { o ->
                ListRow(onClick = { update(if (o.value in selection) selection - o.value else selection + o.value) }) {
                    Text(o.label, style = Orvya.type.body, color = Orvya.colors.ink, modifier = Modifier.weight(1f))
                    if (o.value in selection) Icon(sfIcon("checkmark"), contentDescription = "Selecionado", tint = Orvya.colors.brandPrimary, modifier = Modifier.size(20.dp))
                }
            }
        }
    }
}

/** Seleção múltipla com busca no servidor (`/suggest`), guardando os rótulos escolhidos. */
@Composable
internal fun CalcMultiEntityPicker(
    title: String,
    type: SuggestType,
    ids: List<String>,
    labels: Map<String, String>,
    onChange: (List<String>, Map<String, String>) -> Unit,
) {
    var adding by remember { mutableStateOf(false) }
    FormSection(title) {
        ids.forEach { id ->
            ListRow(actions = listOf(MenuItem("Remover", icon = "trash", destructive = true) { onChange(ids - id, labels) })) {
                Text(labels["${type.raw}:$id"] ?: "Selecionado", style = Orvya.type.body, color = Orvya.colors.ink, modifier = Modifier.weight(1f))
            }
        }
        AddFieldButton(if (ids.isEmpty()) "Adicionar" else "Adicionar outro", icon = "plus") { adding = true }
    }
    OrvyaSheet(visible = adding, onDismiss = { adding = false }) {
        SuggestSearchList(type, title, excludeIds = ids.toSet()) { option ->
            val newLabels = labels + ("${type.raw}:${option.id}" to option.label)
            onChange(if (option.id in ids) ids else ids + option.id, newLabels)
            adding = false
        }
    }
}

/** Plano sem a função: o mesmo estado do 403 `FEATURE_DISABLED`. */
@Composable
internal fun CalcPlanUnavailable(message: String = "Esta função não está incluída no plano do escritório.") {
    StateMessageView("Indisponível no seu plano", message, "lock", Modifier.testTag("state.plan"))
}

/** Selo de situação dos cálculos. */
@Composable
internal fun CalcStatusBadge(status: String, rgps: Boolean = false) {
    val text = if (rgps) RgpsCatalogLabels.statusLabels[status] ?: status else CalcCatalog.statusLabels[status] ?: status
    val tone = when (status) {
        "COMPUTED" -> StatusTone.SUCCESS
        "STALE" -> StatusTone.WARNING
        "QUEUED", "RUNNING" -> StatusTone.INFO
        "FAILED" -> StatusTone.DANGER
        else -> StatusTone.NEUTRAL
    }
    StatusBadge(text, tone)
}

/** Erros de campo/motor como lista (faixa do topo dos editores). */
@Composable
internal fun CalcErrorsBanner(error: ApiError?, modifier: Modifier = Modifier) {
    if (error == null) return
    val lines = error.fieldMessages.entries.sortedBy { it.key }.map { it.value }
    val danger = Orvya.colors.statusDanger
    Column(
        modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 8.dp)
            .background(danger.copy(alpha = 0.1f), RoundedCornerShape(10.dp)).padding(12.dp).testTag("calculations.erros"),
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Icon(sfIcon("exclamationmark.triangle"), contentDescription = null, tint = danger, modifier = Modifier.size(18.dp))
            Spacer(Modifier.width(6.dp))
            Text(if (lines.isEmpty()) error.userMessage else "Confira os dados do cálculo", style = Orvya.type.subheadline.w(FontWeight.SemiBold), color = danger)
        }
        lines.take(12).forEach { Text("• $it", style = Orvya.type.footnote, color = danger) }
    }
}

/** Mensagem de erro de campo logo abaixo da linha. */
@Composable
internal fun CalcFieldError(message: String?) {
    if (message != null) FieldErrorText(message, Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 4.dp))
}

/** Valores de número JSON da Fábrica (que usa números, não texto). */
internal object CalcMoney {
    fun brl(v: Double?): String = if (v == null) "—" else BR.money(CalcDecimal.big(CalcDecimal.fromDouble(v)))

    fun brl(v: JsonElement?): String {
        val p = v as? JsonPrimitive ?: return "—"
        if (p.isString) return BR.money(p.content)
        return p.doubleOrNull?.let { brl(it) } ?: "—"
    }

    fun number(v: Double?, digits: Int = 2): String {
        if (v == null || !v.isFinite()) return "—"
        val f = java.text.NumberFormat.getNumberInstance(BR.locale)
        f.minimumFractionDigits = digits
        f.maximumFractionDigits = digits
        return f.format(v)
    }

    fun ym(s: String?): String = if (s == null || s.length < 7) "—" else CalcFormat.month(s.take(7))

    fun date(s: String?): String = parseLocalDate(s)?.let { CalcFormat.date(it) } ?: "—"
}

/** Compartilha vários arquivos baixados pela folha do sistema (PDFs em lote, segmentos). */
internal fun shareFiles(context: Context, files: List<File>, title: String = "Compartilhar") {
    if (files.isEmpty()) return
    val uris = ArrayList(files.map { TemporaryFiles.uri(context, it) })
    val send = if (uris.size == 1) {
        Intent(Intent.ACTION_SEND).setType("*/*").putExtra(Intent.EXTRA_STREAM, uris[0])
    } else {
        Intent(Intent.ACTION_SEND_MULTIPLE).setType("*/*").putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
    }
    send.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    val clip = ClipData.newRawUri(files[0].name, uris[0])
    uris.drop(1).forEach { clip.addItem(ClipData.Item(it)) }
    send.clipData = clip
    context.startActivity(Intent.createChooser(send, title).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
}

/** Folha com os arquivos baixados (o `CalcShareSheet` do iOS): cada arquivo compartilha sozinho; "Compartilhar todos" no topo. */
@Composable
internal fun CalcShareSheetView(files: List<File>, onDone: () -> Unit) {
    val context = LocalContext.current
    OrvyaScreen(
        title = if (files.size == 1) "Arquivo pronto" else "${files.size} arquivos",
        leading = {
            if (files.size > 1) net.orvya.core.nav.TopBarIconButton("square.and.arrow.up", "Compartilhar todos") { shareFiles(context, files) }
        },
        actions = { TopBarTextButton("OK", bold = true) { onDone() } },
    ) {
        LazyColumn(Modifier.fillMaxSize()) {
            dividedItems(files, key = { it.absolutePath }) { f ->
                ListRow(onClick = { shareFiles(context, listOf(f)) }) {
                    Icon(sfIcon("doc.richtext"), contentDescription = null, tint = Orvya.colors.brandPrimary, modifier = Modifier.size(22.dp))
                    Spacer(Modifier.width(12.dp))
                    Text(f.name, style = Orvya.type.body, color = Orvya.colors.ink, modifier = Modifier.weight(1f))
                }
            }
        }
    }
}
