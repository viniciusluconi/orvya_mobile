package net.orvya.core.ui

import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDefaults
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TimePicker
import androidx.compose.material3.TimePickerDefaults
import androidx.compose.material3.rememberDatePickerState
import androidx.compose.material3.rememberTimePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import net.orvya.core.nav.blockAll
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.LocalTime
import java.time.ZoneId
import java.time.ZoneOffset
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.OrvyaRadius
import net.orvya.core.theme.w
import net.orvya.kit.BR
import net.orvya.kit.SaoPaulo

/*
 * Formulários no padrão das `Form`/`List` agrupadas do app iOS com o layout do Orvya: fundo branco, linhas na margem única
 * (16 dp), divisória de 3 dp embaixo de cada linha, cabeçalhos e rodapés das seções em grafite.
 *
 * ```
 * OrvyaForm {
 *     FormSection("Dados") {
 *         FormTextField("Nome", name, { name = it })
 *         FormToggle("Ativo", active, { active = it })
 *     }
 * }
 * ```
 */

/** Conteúdo rolável de formulário (o `Form { ... }.orvyaCanvas()` do iOS). */
@Composable
fun OrvyaForm(
    modifier: Modifier = Modifier,
    scrollState: ScrollState = rememberScrollState(),
    enabled: Boolean = true,
    content: @Composable ColumnScope.() -> Unit,
) {
    Column(
        modifier.fillMaxSize().background(Orvya.colors.canvas).verticalScroll(scrollState).padding(bottom = 24.dp)
            .alpha(if (enabled) 1f else 0.6f)
            // Enviando: o formulário não aceita toques nem digitação (o `.disabled(runner.isRunning)` do iOS).
            .then(if (enabled) Modifier else Modifier.pointerInput(Unit) { blockAll() }),
        content = content,
    )
}

/** Seção de formulário: cabeçalho (em caixa alta, grafite), as linhas e o rodapé. */
@Composable
fun FormSection(
    header: String? = null,
    footer: String? = null,
    modifier: Modifier = Modifier,
    headerTrailing: (@Composable RowScope.() -> Unit)? = null,
    content: @Composable ColumnScope.() -> Unit,
) {
    Column(modifier.fillMaxWidth()) {
        if (header != null || headerTrailing != null) SectionHeader(header ?: "", trailing = headerTrailing)
        else Spacer(Modifier.height(16.dp))
        content()
        if (!footer.isNullOrEmpty()) {
            Text(
                footer,
                style = Orvya.type.footnote,
                color = Orvya.colors.graphite,
                modifier = Modifier.padding(start = OrvyaLayout.margin, end = OrvyaLayout.margin, top = 8.dp),
            )
        }
    }
}

/** Cabeçalho de seção de lista ou formulário (estilo padrão do iOS: nota de rodapé em caixa alta, grafite). */
@Composable
fun SectionHeader(title: String, modifier: Modifier = Modifier, uppercase: Boolean = true, trailing: (@Composable RowScope.() -> Unit)? = null) {
    Row(
        modifier.fillMaxWidth().padding(start = OrvyaLayout.margin, end = if (trailing != null) 4.dp else OrvyaLayout.margin, top = 22.dp, bottom = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            if (uppercase) title.uppercase(BR.locale) else title,
            style = Orvya.type.footnote,
            color = Orvya.colors.graphite,
            modifier = Modifier.weight(1f).a11yHeading(),
        )
        if (trailing != null) trailing()
    }
}

/** Linha genérica de formulário/lista: 48 dp de altura mínima, margem única e a divisória embaixo. */
@Composable
fun FormRow(
    modifier: Modifier = Modifier,
    onClick: (() -> Unit)? = null,
    onLongClick: (() -> Unit)? = null,
    enabled: Boolean = true,
    divider: Boolean = true,
    verticalPadding: androidx.compose.ui.unit.Dp = 11.dp,
    background: Color = Color.Transparent,
    content: @Composable RowScope.() -> Unit,
) {
    Column(modifier.fillMaxWidth().background(background)) {
        Row(
            Modifier.fillMaxWidth()
                .then(if (onClick != null) Modifier.rowPress(enabled, onLongClick, onClick) else Modifier)
                .heightIn(min = 48.dp)
                .padding(horizontal = OrvyaLayout.margin, vertical = verticalPadding),
            verticalAlignment = Alignment.CenterVertically,
            content = content,
        )
        if (divider) RowDivider()
    }
}

/** Campo de texto numa linha de formulário (o `TextField` dentro de `Form`). */
@Composable
fun FormTextField(
    placeholder: String,
    value: String,
    onValueChange: (String) -> Unit,
    modifier: Modifier = Modifier,
    keyboardType: KeyboardType = KeyboardType.Text,
    capitalization: KeyboardCapitalization = KeyboardCapitalization.Sentences,
    imeAction: ImeAction = ImeAction.Default,
    onImeAction: (() -> Unit)? = null,
    secure: Boolean = false,
    enabled: Boolean = true,
    error: String? = null,
    divider: Boolean = true,
) {
    Column(modifier.fillMaxWidth()) {
        Row(
            Modifier.fillMaxWidth().heightIn(min = 48.dp).padding(horizontal = OrvyaLayout.margin, vertical = 11.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            OrvyaTextInput(
                value, onValueChange, placeholder, Modifier.weight(1f),
                keyboardType = keyboardType, capitalization = capitalization, imeAction = imeAction,
                onImeAction = onImeAction, secure = secure, enabled = enabled,
            )
        }
        if (error != null) FieldErrorText(error, Modifier.padding(horizontal = OrvyaLayout.margin).padding(bottom = 8.dp))
        if (divider) RowDivider()
    }
}

/** Campo com o rótulo à esquerda e o texto à direita (o `LabeledContent { TextField }` do iOS). */
@Composable
fun FormLabeledTextField(
    label: String,
    value: String,
    onValueChange: (String) -> Unit,
    modifier: Modifier = Modifier,
    placeholder: String = "",
    keyboardType: KeyboardType = KeyboardType.Text,
    capitalization: KeyboardCapitalization = KeyboardCapitalization.Sentences,
    enabled: Boolean = true,
    error: String? = null,
    divider: Boolean = true,
) {
    Column(modifier.fillMaxWidth()) {
        Row(
            Modifier.fillMaxWidth().heightIn(min = 48.dp).padding(horizontal = OrvyaLayout.margin, vertical = 11.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(label, style = Orvya.type.body, color = Orvya.colors.ink)
            Spacer(Modifier.width(12.dp))
            OrvyaTextInput(
                value, onValueChange, placeholder, Modifier.weight(1f),
                style = Orvya.type.body.copy(textAlign = TextAlign.End),
                keyboardType = keyboardType, capitalization = capitalization, enabled = enabled,
            )
        }
        if (error != null) FieldErrorText(error, Modifier.padding(horizontal = OrvyaLayout.margin).padding(bottom = 8.dp))
        if (divider) RowDivider()
    }
}

/** Texto longo numa linha de formulário (o `TextField(axis: .vertical)`/`TextEditor` do iOS). */
@Composable
fun FormMultilineField(
    placeholder: String,
    value: String,
    onValueChange: (String) -> Unit,
    modifier: Modifier = Modifier,
    minLines: Int = 3,
    enabled: Boolean = true,
    error: String? = null,
    divider: Boolean = true,
) {
    Column(modifier.fillMaxWidth()) {
        OrvyaTextInput(
            value, onValueChange, placeholder,
            Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 12.dp),
            singleLine = false, minLines = minLines, enabled = enabled,
        )
        if (error != null) FieldErrorText(error, Modifier.padding(horizontal = OrvyaLayout.margin).padding(bottom = 8.dp))
        if (divider) RowDivider()
    }
}

/** Interruptor com rótulo (o `Toggle` dentro de `Form`). */
@Composable
fun FormToggle(
    title: String,
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit,
    modifier: Modifier = Modifier,
    subtitle: String? = null,
    icon: String? = null,
    enabled: Boolean = true,
    divider: Boolean = true,
) {
    FormRow(modifier, onClick = { if (enabled) onCheckedChange(!checked) }, enabled = enabled, divider = divider, verticalPadding = 8.dp) {
        if (icon != null) {
            Icon(sfIcon(icon), contentDescription = null, tint = Orvya.colors.icon, modifier = Modifier.size(22.dp))
            Spacer(Modifier.width(16.dp))
        }
        Column(Modifier.weight(1f)) {
            Text(title, style = Orvya.type.body, color = Orvya.colors.ink)
            if (!subtitle.isNullOrEmpty()) Text(subtitle, style = Orvya.type.footnote, color = Orvya.colors.graphite)
        }
        Spacer(Modifier.width(12.dp))
        OrvyaSwitch(checked, { onCheckedChange(it) }, enabled = enabled)
    }
}

/** Linha "rótulo — valor" (o `LabeledContent` do iOS): valor em grafite à direita, selecionável. */
@Composable
fun LabeledRow(
    label: String,
    value: String?,
    modifier: Modifier = Modifier,
    icon: String? = null,
    valueColor: Color = Orvya.colors.graphite,
    onClick: (() -> Unit)? = null,
    divider: Boolean = true,
    multilineValue: Boolean = true,
) {
    FormRow(modifier, onClick = onClick, divider = divider) {
        if (icon != null) {
            Icon(sfIcon(icon), contentDescription = null, tint = Orvya.colors.icon, modifier = Modifier.size(20.dp))
            Spacer(Modifier.width(12.dp))
        }
        Text(label, style = Orvya.type.body, color = Orvya.colors.ink, modifier = Modifier.weight(1f, fill = false))
        Spacer(Modifier.width(12.dp).weight(0.0001f, fill = true))
        SelectionContainer(Modifier.weight(1f, fill = false)) {
            Text(
                value ?: "",
                style = Orvya.type.body,
                color = valueColor,
                textAlign = TextAlign.End,
                maxLines = if (multilineValue) 6 else 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

/** Linha com conteúdo à direita (o `LabeledContent("Rótulo") { ... }` do iOS). */
@Composable
fun LabeledContentRow(
    label: String,
    modifier: Modifier = Modifier,
    onClick: (() -> Unit)? = null,
    divider: Boolean = true,
    content: @Composable RowScope.() -> Unit,
) {
    FormRow(modifier, onClick = onClick, divider = divider) {
        Text(label, style = Orvya.type.body, color = Orvya.colors.ink)
        Spacer(Modifier.weight(1f).width(12.dp))
        content()
    }
}

/** Linha que abre outra tela (o `NavigationLink` dentro de `Form`): ícone opcional, título, valor e a seta. */
@Composable
fun FormNavRow(
    title: String,
    modifier: Modifier = Modifier,
    value: String? = null,
    icon: String? = null,
    subtitle: String? = null,
    titleColor: Color = Orvya.colors.ink,
    enabled: Boolean = true,
    divider: Boolean = true,
    onClick: () -> Unit,
) {
    FormRow(modifier, onClick = onClick, enabled = enabled, divider = divider) {
        if (icon != null) {
            Icon(sfIcon(icon), contentDescription = null, tint = Orvya.colors.icon, modifier = Modifier.size(22.dp))
            Spacer(Modifier.width(16.dp))
        }
        Column(Modifier.weight(1f)) {
            Text(title, style = Orvya.type.body, color = if (enabled) titleColor else Orvya.colors.graphite)
            if (!subtitle.isNullOrEmpty()) Text(subtitle, style = Orvya.type.footnote, color = Orvya.colors.graphite)
        }
        if (!value.isNullOrEmpty()) {
            Spacer(Modifier.width(8.dp))
            Text(value, style = Orvya.type.body, color = Orvya.colors.graphite, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        Spacer(Modifier.width(6.dp))
        Icon(sfIcon("chevron.right"), contentDescription = null, tint = Orvya.colors.graphite.copy(alpha = 0.6f), modifier = Modifier.size(18.dp))
    }
}

/** Botão numa linha de formulário (o `Button` dentro de `Form`): texto azul, ou vermelho quando destrutivo. */
@Composable
fun FormButton(
    title: String,
    modifier: Modifier = Modifier,
    destructive: Boolean = false,
    icon: String? = null,
    enabled: Boolean = true,
    loading: Boolean = false,
    divider: Boolean = true,
    alignment: Alignment.Horizontal = Alignment.Start,
    onClick: () -> Unit,
) {
    val c = Orvya.colors
    val color = when {
        !enabled -> c.graphite
        destructive -> c.statusDanger
        else -> c.brandPrimary
    }
    FormRow(modifier, onClick = if (loading) null else onClick, enabled = enabled, divider = divider) {
        Row(
            Modifier.weight(1f),
            horizontalArrangement = if (alignment == Alignment.CenterHorizontally) Arrangement.Center else Arrangement.Start,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            if (loading) {
                ProgressSpinner(size = 18.dp)
                Spacer(Modifier.width(10.dp))
            } else if (icon != null) {
                Icon(sfIcon(icon), contentDescription = null, tint = color, modifier = Modifier.size(22.dp))
                Spacer(Modifier.width(16.dp))
            }
            Text(title, style = Orvya.type.body, color = color)
        }
    }
}

/**
 * Escolha numa linha (o `Picker` de menu dentro de `Form`): o rótulo à esquerda e o valor escolhido em grafite à direita;
 * o toque abre o menu suspenso com as opções.
 */
@Composable
fun <T> FormPicker(
    label: String,
    options: List<ChoiceOption<T>>,
    selection: T,
    onSelect: (T) -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    divider: Boolean = true,
    icon: String? = null,
) {
    var open by remember { mutableStateOf(false) }
    val current = options.firstOrNull { it.value == selection }?.title ?: ""
    Box(modifier.fillMaxWidth()) {
        FormRow(onClick = { open = true }, enabled = enabled, divider = divider) {
            if (icon != null) {
                Icon(sfIcon(icon), contentDescription = null, tint = Orvya.colors.icon, modifier = Modifier.size(22.dp))
                Spacer(Modifier.width(16.dp))
            }
            Text(label, style = Orvya.type.body, color = Orvya.colors.ink, modifier = Modifier.weight(1f))
            Spacer(Modifier.width(12.dp))
            Text(current, style = Orvya.type.body, color = Orvya.colors.graphite, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Spacer(Modifier.width(4.dp))
            Icon(sfIcon("chevron.up.chevron.down"), contentDescription = null, tint = Orvya.colors.graphite, modifier = Modifier.size(16.dp))
        }
        Box(Modifier.align(Alignment.TopEnd).padding(end = OrvyaLayout.margin)) {
            OrvyaDropdown(
                expanded = open,
                onDismiss = { open = false },
                items = options.map { o -> MenuItem(o.title, icon = o.icon, checked = o.value == selection) { onSelect(o.value) } },
            )
        }
    }
}

/** Escolha preenchida no padrão do Astrea (campo cinza com a seta), abrindo o menu suspenso. */
@Composable
fun <T> FilledPicker(
    options: List<ChoiceOption<T>>,
    selection: T,
    onSelect: (T) -> Unit,
    placeholder: String,
    modifier: Modifier = Modifier,
    icon: String? = null,
) {
    var open by remember { mutableStateOf(false) }
    Box(modifier.fillMaxWidth()) {
        FilledValueLabel(options.firstOrNull { it.value == selection }?.title, placeholder, icon = icon) { open = true }
        OrvyaDropdown(open, { open = false }, options.map { o -> MenuItem(o.title, icon = o.icon, checked = o.value == selection) { onSelect(o.value) } })
    }
}

/** Contador com − e + (o `Stepper` do iOS). */
@Composable
fun FormStepper(label: String, value: Int, onValueChange: (Int) -> Unit, range: IntRange = 0..99, modifier: Modifier = Modifier, divider: Boolean = true) {
    FormRow(modifier, divider = divider, verticalPadding = 6.dp) {
        Text(label, style = Orvya.type.body, color = Orvya.colors.ink, modifier = Modifier.weight(1f))
        Row(
            Modifier.clip(RoundedCornerShape(8.dp)).background(Orvya.colors.soft),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            ActionIconButton("minus", "Diminuir", tint = Orvya.colors.ink, enabled = value > range.first) { onValueChange(value - 1) }
            Box(Modifier.width(1.dp).height(20.dp).background(Orvya.colors.line))
            ActionIconButton("plus", "Aumentar", tint = Orvya.colors.ink, enabled = value < range.last) { onValueChange(value + 1) }
        }
    }
}

/** Selo cinza de data/hora dos seletores compactos do iOS. */
@Composable
fun PickerChip(text: String, modifier: Modifier = Modifier, placeholder: Boolean = false, onClick: () -> Unit) {
    Box(
        modifier.clip(RoundedCornerShape(8.dp)).background(Orvya.colors.soft).pressDim(onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 7.dp),
    ) {
        Text(text, style = Orvya.type.body, color = if (placeholder) Orvya.colors.graphite else Orvya.colors.ink)
    }
}

/** Data numa linha (o `DatePicker(displayedComponents: .date)` do iOS): o selo abre o calendário do sistema. */
@Composable
fun FormDateField(
    label: String,
    date: LocalDate?,
    onDateChange: (LocalDate?) -> Unit,
    modifier: Modifier = Modifier,
    placeholder: String = "Escolher",
    allowsClear: Boolean = false,
    range: ClosedRange<LocalDate>? = null,
    divider: Boolean = true,
    icon: String? = null,
) {
    var open by remember { mutableStateOf(false) }
    FormRow(modifier, divider = divider, verticalPadding = 6.dp) {
        if (icon != null) {
            Icon(sfIcon(icon), contentDescription = null, tint = Orvya.colors.icon, modifier = Modifier.size(22.dp))
            Spacer(Modifier.width(16.dp))
        }
        Text(label, style = Orvya.type.body, color = Orvya.colors.ink, modifier = Modifier.weight(1f))
        if (allowsClear && date != null) {
            ActionIconButton("xmark.circle.fill", "Limpar $label", tint = Orvya.colors.graphite) { onDateChange(null) }
        }
        PickerChip(date?.let { BR.date(it) } ?: placeholder, placeholder = date == null) { open = true }
    }
    if (open) DatePickerDialogView(date ?: LocalDate.now(SaoPaulo), range, onDismiss = { open = false }) { onDateChange(it); open = false }
}

/** Data e hora numa linha (o `DatePicker` com data e hora): dois selos, no fuso informado. */
@Composable
fun FormDateTimeField(
    label: String,
    value: Instant?,
    onValueChange: (Instant?) -> Unit,
    modifier: Modifier = Modifier,
    zone: ZoneId = SaoPaulo,
    allowsClear: Boolean = false,
    divider: Boolean = true,
) {
    var openDate by remember { mutableStateOf(false) }
    var openTime by remember { mutableStateOf(false) }
    val local = value?.atZone(zone)?.toLocalDateTime()
    FormRow(modifier, divider = divider, verticalPadding = 6.dp) {
        Text(label, style = Orvya.type.body, color = Orvya.colors.ink, modifier = Modifier.weight(1f))
        if (allowsClear && value != null) {
            ActionIconButton("xmark.circle.fill", "Limpar $label", tint = Orvya.colors.graphite) { onValueChange(null) }
        }
        PickerChip(local?.let { BR.date(it.toLocalDate()) } ?: "Data", placeholder = local == null) { openDate = true }
        Spacer(Modifier.width(6.dp))
        PickerChip(local?.let { "%02d:%02d".format(it.hour, it.minute) } ?: "Hora", placeholder = local == null) { openTime = true }
    }
    val base = local ?: LocalDateTime.now(zone).withSecond(0).withNano(0)
    if (openDate) DatePickerDialogView(base.toLocalDate(), null, onDismiss = { openDate = false }) {
        onValueChange(LocalDateTime.of(it, base.toLocalTime()).atZone(zone).toInstant()); openDate = false
    }
    if (openTime) TimePickerDialogView(base.toLocalTime(), onDismiss = { openTime = false }) {
        onValueChange(LocalDateTime.of(base.toLocalDate(), it).atZone(zone).toInstant()); openTime = false
    }
}

/** Hora numa linha. */
@Composable
fun FormTimeField(label: String, time: LocalTime?, onTimeChange: (LocalTime) -> Unit, modifier: Modifier = Modifier, divider: Boolean = true) {
    var open by remember { mutableStateOf(false) }
    FormRow(modifier, divider = divider, verticalPadding = 6.dp) {
        Text(label, style = Orvya.type.body, color = Orvya.colors.ink, modifier = Modifier.weight(1f))
        PickerChip(time?.let { "%02d:%02d".format(it.hour, it.minute) } ?: "Hora", placeholder = time == null) { open = true }
    }
    if (open) TimePickerDialogView(time ?: LocalTime.of(9, 0), onDismiss = { open = false }) { onTimeChange(it); open = false }
}

/** Calendário do sistema num diálogo (equivalente Android do seletor de data do iOS). */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun DatePickerDialogView(initial: LocalDate, range: ClosedRange<LocalDate>? = null, onDismiss: () -> Unit, onPick: (LocalDate) -> Unit) {
    val c = Orvya.colors
    val state = rememberDatePickerState(
        initialSelectedDateMillis = initial.atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli(),
        selectableDates = object : androidx.compose.material3.SelectableDates {
            override fun isSelectableDate(utcTimeMillis: Long): Boolean {
                if (range == null) return true
                val d = Instant.ofEpochMilli(utcTimeMillis).atZone(ZoneOffset.UTC).toLocalDate()
                return d >= range.start && d <= range.endInclusive
            }
        },
    )
    DatePickerDialog(
        onDismissRequest = onDismiss,
        confirmButton = {
            TextButton(onClick = {
                state.selectedDateMillis?.let { onPick(Instant.ofEpochMilli(it).atZone(ZoneOffset.UTC).toLocalDate()) } ?: onDismiss()
            }) { Text("OK", color = c.brandPrimary, style = Orvya.type.body.w(FontWeight.SemiBold)) }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text("Cancelar", color = c.brandPrimary, style = Orvya.type.body) } },
        colors = DatePickerDefaults.colors(containerColor = c.card),
    ) {
        DatePicker(
            state = state,
            showModeToggle = false,
            colors = DatePickerDefaults.colors(
                containerColor = c.card,
                selectedDayContainerColor = c.brandPrimary,
                todayDateBorderColor = c.brandPrimary,
                todayContentColor = c.brandPrimary,
                selectedYearContainerColor = c.brandPrimary,
            ),
        )
    }
}

/** Relógio do sistema num diálogo. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun TimePickerDialogView(initial: LocalTime, onDismiss: () -> Unit, onPick: (LocalTime) -> Unit) {
    val c = Orvya.colors
    val state = rememberTimePickerState(initialHour = initial.hour, initialMinute = initial.minute, is24Hour = true)
    androidx.compose.material3.AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = c.card,
        confirmButton = {
            TextButton(onClick = { onPick(LocalTime.of(state.hour, state.minute)) }) {
                Text("OK", color = c.brandPrimary, style = Orvya.type.body.w(FontWeight.SemiBold))
            }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text("Cancelar", color = c.brandPrimary, style = Orvya.type.body) } },
        text = {
            TimePicker(
                state = state,
                colors = TimePickerDefaults.colors(
                    selectorColor = c.brandPrimary,
                    timeSelectorSelectedContainerColor = c.blue100,
                    clockDialColor = c.soft,
                ),
            )
        },
    )
}

/** Texto de apoio em grafite sob um campo. */
@Composable
fun HelpText(text: String, modifier: Modifier = Modifier) {
    Text(text, style = Orvya.type.footnote, color = Orvya.colors.graphite, modifier = modifier)
}

/** Espaço entre blocos dos formulários no padrão do Astrea (`FieldBlock`s). */
@Composable
fun FieldStack(modifier: Modifier = Modifier, content: @Composable ColumnScope.() -> Unit) {
    Column(
        modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 16.dp),
        verticalArrangement = Arrangement.spacedBy(20.dp),
        content = content,
    )
}

/** Retângulo arredondado padrão dos campos e botões. */
val ControlShape = RoundedCornerShape(OrvyaRadius.control)
