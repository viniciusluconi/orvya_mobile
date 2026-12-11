package net.orvya.core.ui

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CheckboxDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.OrvyaRadius
import net.orvya.core.theme.w

// MARK: - Divisória e toques

/**
 * Divisória única do app: 3 dp em cinza claro (`divider`), entre as linhas das listas, os itens do Menu, as seções e acima
 * das barras fixas. `vertical` para separar lado a lado.
 */
@Composable
fun OrvyaDivider(modifier: Modifier = Modifier, vertical: Boolean = false) {
    if (vertical) Box(modifier.width(DividerThickness).fillMaxHeight().background(Orvya.colors.divider))
    else Box(modifier.fillMaxWidth().height(DividerThickness).background(Orvya.colors.divider))
}

val DividerThickness = 3.dp

/** Divisória entre as margens do app (entre as linhas de uma lista). */
@Composable
fun RowDivider(modifier: Modifier = Modifier) = OrvyaDivider(modifier.padding(horizontal = OrvyaLayout.margin))

/**
 * Linha tocável sem a seta do sistema: o fundo fica cinza névoa enquanto o dedo está nela (o `RowPressStyle` do iOS).
 * `onLongClick` abre as ações da linha (no iPhone, o deslizar e o menu de contexto).
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun Modifier.rowPress(enabled: Boolean = true, onLongClick: (() -> Unit)? = null, onClick: () -> Unit): Modifier {
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    val bg = if (pressed) Orvya.colors.soft else Color.Transparent
    return this.background(bg).combinedClickable(
        interactionSource = interaction,
        indication = null,
        enabled = enabled,
        role = Role.Button,
        onLongClick = onLongClick,
        onClick = onClick,
    )
}

/** Toque com leve esmaecimento (cartões, segmentos e botões flutuantes). */
@Composable
fun Modifier.pressDim(enabled: Boolean = true, role: Role = Role.Button, onClick: () -> Unit): Modifier {
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    return this.alpha(if (pressed) 0.7f else 1f)
        .clickable(interactionSource = interaction, indication = null, enabled = enabled, role = role, onClick = onClick)
}

// MARK: - Botões em pílula

/** `CAPTAIN`: o principal no roxo do Captain (os botões dos cartões do chat do Captain). */
enum class PillKind { PRIMARY, SECONDARY, DANGER, CAPTAIN }

/**
 * Botão em pílula em largura total (`.orvyaPrimary`, `.orvyaSecondary`, `.orvyaDanger` do iOS): principal em Azul Profundo e
 * destrutivo em vermelho, com texto branco em seminegrito; secundário no cinza névoa com texto azul. Desabilitado: cinza.
 * Com `compact`, a pílula tem 44 dp e a largura do texto (as barras fixas de baixo).
 */
@Composable
fun PillButton(
    title: String,
    modifier: Modifier = Modifier,
    kind: PillKind = PillKind.PRIMARY,
    enabled: Boolean = true,
    loading: Boolean = false,
    compact: Boolean = false,
    icon: String? = null,
    textColor: Color? = null,
    onClick: () -> Unit,
) {
    PillButton(modifier, kind, enabled, loading, compact, onClick) {
        if (icon != null) {
            Icon(sfIcon(icon), contentDescription = null, modifier = Modifier.size(20.dp))
            Spacer(Modifier.width(8.dp))
        }
        Text(
            title,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            color = textColor ?: androidx.compose.material3.LocalContentColor.current,
        )
    }
}

@Composable
fun PillButton(
    modifier: Modifier = Modifier,
    kind: PillKind = PillKind.PRIMARY,
    enabled: Boolean = true,
    loading: Boolean = false,
    compact: Boolean = false,
    onClick: () -> Unit,
    content: @Composable RowScope.() -> Unit,
) {
    val c = Orvya.colors
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    val active = enabled && !loading
    val bg = when (kind) {
        PillKind.SECONDARY -> c.soft
        PillKind.PRIMARY -> if (enabled) c.buttonPrimary else c.disabled
        PillKind.DANGER -> if (enabled) c.statusDanger else c.disabled
        PillKind.CAPTAIN -> if (enabled) CaptainColors.button() else c.disabled
    }
    val fg = when (kind) {
        PillKind.SECONDARY -> if (enabled) c.brandPrimary else c.graphite
        else -> if (enabled) Color.White else c.disabledText
    }
    val pressedAlpha = if (pressed) (if (kind == PillKind.SECONDARY) 0.6f else 0.8f) else 1f
    val style = Orvya.type.body.w(if (kind == PillKind.SECONDARY) FontWeight.Medium else FontWeight.SemiBold)
    Row(
        modifier
            .then(if (compact) Modifier.heightIn(min = 44.dp).widthIn(min = 44.dp) else Modifier.fillMaxWidth().heightIn(min = 52.dp))
            .clip(CircleShape)
            .background(bg.copy(alpha = bg.alpha * pressedAlpha))
            .clickable(interactionSource = interaction, indication = null, enabled = active, role = Role.Button, onClick = onClick)
            .padding(horizontal = 20.dp),
        horizontalArrangement = Arrangement.Center,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        androidx.compose.runtime.CompositionLocalProvider(
            androidx.compose.material3.LocalContentColor provides fg,
            androidx.compose.material3.LocalTextStyle provides style,
        ) {
            if (loading) ProgressSpinner(color = fg, size = 20.dp) else content()
        }
    }
}

/** Botão de texto azul (links das telas públicas, "Reenviar código", "Ver todos"). */
@Composable
fun TextLinkButton(
    title: String,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    color: Color = Orvya.colors.brandPrimary,
    style: TextStyle = Orvya.type.body,
    onClick: () -> Unit,
) {
    Box(
        modifier.heightIn(min = 44.dp).pressDim(enabled, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Text(title, style = style, color = if (enabled) color else Orvya.colors.graphite)
    }
}

/**
 * Ícone dos botões de ação dentro das páginas (+, editar, "…", copiar, setas, remover, limpar...): o tamanho dos ícones do
 * cabeçalho, com 44 dp de toque (o `orvyaActionIcon` do iOS).
 */
@Composable
fun ActionIconButton(
    icon: String,
    contentDescription: String,
    modifier: Modifier = Modifier,
    tint: Color = Orvya.colors.brandPrimary,
    enabled: Boolean = true,
    onClick: () -> Unit,
) {
    ActionIconButton(sfIcon(icon), contentDescription, modifier, tint, enabled, onClick)
}

@Composable
fun ActionIconButton(
    icon: ImageVector,
    contentDescription: String,
    modifier: Modifier = Modifier,
    tint: Color = Orvya.colors.brandPrimary,
    enabled: Boolean = true,
    onClick: () -> Unit,
) {
    Box(
        modifier.size(44.dp).semantics { this.contentDescription = contentDescription }
            .pressDim(enabled, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Icon(icon, contentDescription = null, tint = if (enabled) tint else Orvya.colors.graphite, modifier = Modifier.size(24.dp))
    }
}

/** Botão redondo de cabeçalho fora da barra (o X da folha de ações, o fechar da pesquisa): círculo cinza de 36 dp. */
@Composable
fun HeaderCircleButton(icon: String, contentDescription: String, modifier: Modifier = Modifier, onClick: () -> Unit) {
    Box(
        modifier.size(44.dp).semantics { this.contentDescription = contentDescription }.pressDim(onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Box(Modifier.size(36.dp).background(Orvya.colors.soft, CircleShape), contentAlignment = Alignment.Center) {
            Icon(sfIcon(icon), contentDescription = null, tint = Orvya.colors.ink, modifier = Modifier.size(18.dp))
        }
    }
}

/**
 * Campo de adicionar (anexos, itens, pessoas, telefones, partes...): desenhado como os campos preenchidos, em cinza névoa,
 * com o ícone em cinza e o texto em cinza escuro, sem o azul de link (o `orvyaAddField` do iOS).
 */
@Composable
fun AddFieldButton(title: String, icon: String = "plus", modifier: Modifier = Modifier, enabled: Boolean = true, onClick: () -> Unit) {
    Row(
        modifier.fillMaxWidth().alpha(if (enabled) 1f else 0.5f).fieldBackground().pressDim(enabled, onClick = onClick),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(sfIcon(icon), contentDescription = null, tint = Orvya.colors.icon, modifier = Modifier.width(24.dp).size(22.dp))
        Spacer(Modifier.width(12.dp))
        Text(title, style = Orvya.type.body, color = Orvya.colors.ink, maxLines = 2)
    }
}

// MARK: - Campos

/**
 * Campo preenchido do Astrea: fundo cinza névoa, sem borda, cantos de 10 dp e 52 dp de altura mínima. Com `pill` (campos de
 * uma linha das telas públicas), os cantos têm metade da altura.
 */
@Composable
fun Modifier.fieldBackground(error: Boolean = false, pill: Boolean = false): Modifier {
    val shape = if (pill) RoundedCornerShape(26.dp) else RoundedCornerShape(OrvyaRadius.control)
    val c = Orvya.colors
    return this.heightIn(min = 52.dp)
        .clip(shape)
        .background(c.soft)
        .then(if (error) Modifier.border(1.dp, c.statusDanger, shape) else Modifier)
        .padding(horizontal = if (pill) 20.dp else 16.dp)
}

/**
 * Campo de texto básico do app (sem moldura), com o texto de exemplo em grafite. Base dos campos preenchidos e das linhas
 * de formulário.
 */
@Composable
fun OrvyaTextInput(
    value: String,
    onValueChange: (String) -> Unit,
    placeholder: String,
    modifier: Modifier = Modifier,
    style: TextStyle = Orvya.type.body,
    singleLine: Boolean = true,
    minLines: Int = 1,
    maxLines: Int = if (singleLine) 1 else Int.MAX_VALUE,
    keyboardType: KeyboardType = KeyboardType.Text,
    capitalization: KeyboardCapitalization = KeyboardCapitalization.Sentences,
    imeAction: ImeAction = ImeAction.Default,
    onImeAction: (() -> Unit)? = null,
    secure: Boolean = false,
    enabled: Boolean = true,
    autoCorrect: Boolean = !secure && keyboardType != KeyboardType.Email,
    visualTransformation: VisualTransformation = VisualTransformation.None,
    textColor: Color = Orvya.colors.ink,
    cursorColor: Color = Orvya.colors.brandPrimary,
    placeholderMaxLines: Int? = null,
) {
    val c = Orvya.colors
    BasicTextField(
        value = value,
        onValueChange = onValueChange,
        modifier = modifier,
        enabled = enabled,
        singleLine = singleLine,
        minLines = minLines,
        maxLines = maxLines,
        textStyle = style.copy(color = if (enabled) textColor else c.graphite),
        cursorBrush = SolidColor(cursorColor),
        visualTransformation = if (secure) PasswordVisualTransformation() else visualTransformation,
        keyboardOptions = KeyboardOptions(
            capitalization = if (keyboardType == KeyboardType.Email || secure) KeyboardCapitalization.None else capitalization,
            autoCorrectEnabled = autoCorrect,
            keyboardType = if (secure) KeyboardType.Password else keyboardType,
            imeAction = imeAction,
        ),
        // Sem ação própria, a tecla segue o padrão do sistema (Próximo move o foco, Concluído fecha o teclado).
        keyboardActions = KeyboardActions(onAny = { onImeAction?.invoke() ?: defaultKeyboardAction(imeAction) }),
        decorationBox = { inner ->
            Box(contentAlignment = Alignment.CenterStart) {
                if (value.isEmpty()) {
                    Text(
                        placeholder, style = style, color = c.graphite, maxLines = placeholderMaxLines ?: if (singleLine) 1 else 3,
                        overflow = if (placeholderMaxLines != null) TextOverflow.Ellipsis else TextOverflow.Clip,
                    )
                }
                inner()
            }
        },
    )
}

/** Bloco de campo do Astrea: rótulo em grafite em cima (com * quando obrigatório), o controle e o erro do servidor. */
@Composable
fun FieldBlock(
    label: String,
    modifier: Modifier = Modifier,
    required: Boolean = false,
    error: String? = null,
    content: @Composable () -> Unit,
) {
    Column(modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(if (required) "$label*" else label, style = Orvya.type.subheadline, color = Orvya.colors.graphite)
        content()
        FieldErrorText(error)
    }
}

/** Campo de texto preenchido (cinza névoa, sem borda), com ícone opcional à esquerda. */
@Composable
fun FilledTextField(
    placeholder: String,
    value: String,
    onValueChange: (String) -> Unit,
    modifier: Modifier = Modifier,
    icon: String? = null,
    multiline: Boolean = false,
    error: Boolean = false,
    pill: Boolean = false,
    keyboardType: KeyboardType = KeyboardType.Text,
    capitalization: KeyboardCapitalization = KeyboardCapitalization.Sentences,
    imeAction: ImeAction = ImeAction.Default,
    onImeAction: (() -> Unit)? = null,
    secure: Boolean = false,
    enabled: Boolean = true,
    inputTag: String? = null,
    trailing: (@Composable () -> Unit)? = null,
    visualTransformation: androidx.compose.ui.text.input.VisualTransformation = androidx.compose.ui.text.input.VisualTransformation.None,
) {
    Row(modifier.fillMaxWidth().fieldBackground(error, pill), verticalAlignment = Alignment.CenterVertically) {
        if (icon != null) {
            Icon(sfIcon(icon), contentDescription = null, tint = Orvya.colors.icon, modifier = Modifier.size(22.dp))
            Spacer(Modifier.width(12.dp))
        }
        OrvyaTextInput(
            value, onValueChange, placeholder,
            modifier = Modifier.weight(1f).padding(vertical = if (multiline) 14.dp else 0.dp)
                .then(if (inputTag != null) Modifier.testTag(inputTag) else Modifier),
            singleLine = !multiline,
            minLines = if (multiline) 3 else 1,
            keyboardType = keyboardType,
            capitalization = capitalization,
            imeAction = imeAction,
            onImeAction = onImeAction,
            secure = secure,
            enabled = enabled,
            visualTransformation = visualTransformation,
        )
        if (trailing != null) trailing()
    }
}

/** Valor de seleção preenchido (abre um seletor): ícone, texto (ou o texto de exemplo em grafite) e a seta para a direita. */
@Composable
fun FilledValueLabel(
    text: String?,
    placeholder: String,
    modifier: Modifier = Modifier,
    icon: String? = null,
    showsDisclosure: Boolean = true,
    enabled: Boolean = true,
    onClick: (() -> Unit)? = null,
) {
    val c = Orvya.colors
    Row(
        modifier.fillMaxWidth().fieldBackground()
            .then(if (onClick != null) Modifier.pressDim(enabled, onClick = onClick) else Modifier),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (icon != null) {
            Icon(sfIcon(icon), contentDescription = null, tint = c.icon, modifier = Modifier.size(22.dp))
            Spacer(Modifier.width(12.dp))
        }
        Text(
            if (text.isNullOrEmpty()) placeholder else text,
            style = Orvya.type.body,
            color = if (text.isNullOrEmpty()) c.graphite else c.ink,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f),
        )
        if (showsDisclosure) {
            Spacer(Modifier.width(8.dp))
            Icon(sfIcon("chevron.right"), contentDescription = null, tint = c.icon, modifier = Modifier.size(18.dp))
        }
    }
}

/** Campo de título do Astrea ("Descrição da tarefa*", "Nome*"): rótulo em cima, texto grande e a linha embaixo. */
@Composable
fun TitleField(
    label: String,
    placeholder: String,
    value: String,
    onValueChange: (String) -> Unit,
    modifier: Modifier = Modifier,
    required: Boolean = true,
    error: String? = null,
) {
    val c = Orvya.colors
    Column(modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Text(if (required) "$label*" else label, style = Orvya.type.subheadline, color = c.graphite)
        OrvyaTextInput(
            value, onValueChange, placeholder,
            style = Orvya.type.title.w(FontWeight.SemiBold),
            singleLine = false,
            maxLines = 4,
            modifier = Modifier.fillMaxWidth().semantics { contentDescription = label },
        )
        Box(Modifier.fillMaxWidth().height(2.dp).background(if (error == null) c.line else c.statusDanger))
        FieldErrorText(error)
    }
}

/** Opção da escolha segmentada. */
data class ChoiceOption<T>(val value: T, val title: String, val icon: String? = null)

/** Escolha segmentada do Astrea: segmentos colados em cinza, o escolhido em azul. */
@Composable
fun <T> SegmentedChoice(options: List<ChoiceOption<T>>, selection: T, onSelect: (T) -> Unit, modifier: Modifier = Modifier) {
    val c = Orvya.colors
    Row(
        modifier.fillMaxWidth().clip(RoundedCornerShape(OrvyaRadius.control)),
        horizontalArrangement = Arrangement.spacedBy(2.dp),
    ) {
        options.forEach { option ->
            val selected = option.value == selection
            Row(
                Modifier.weight(1f).heightIn(min = 48.dp).background(if (selected) c.buttonPrimary else c.soft)
                    .semantics { this.selected = selected }
                    .pressDim(role = Role.Tab) { onSelect(option.value) },
                horizontalArrangement = Arrangement.Center,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                val fg = if (selected) Color.White else c.ink
                if (option.icon != null) {
                    Icon(sfIcon(option.icon), contentDescription = null, tint = fg, modifier = Modifier.size(18.dp))
                    Spacer(Modifier.width(6.dp))
                }
                Text(option.title, style = Orvya.type.subheadline.w(FontWeight.Medium), color = fg, maxLines = 1)
            }
        }
    }
}

/**
 * Controle segmentado no padrão do sistema (o `Picker(...).pickerStyle(.segmented)` do iOS): trilho cinza e o escolhido em
 * branco com sombra leve.
 */
@Composable
fun <T> SegmentedControl(options: List<ChoiceOption<T>>, selection: T, onSelect: (T) -> Unit, modifier: Modifier = Modifier) {
    val c = Orvya.colors
    Row(
        modifier.fillMaxWidth().height(36.dp).clip(RoundedCornerShape(9.dp)).background(c.soft).padding(2.dp),
        horizontalArrangement = Arrangement.spacedBy(2.dp),
    ) {
        options.forEach { option ->
            val selected = option.value == selection
            Box(
                Modifier.weight(1f).fillMaxHeight()
                    .then(
                        if (selected) Modifier.shadow(1.dp, RoundedCornerShape(7.dp)).background(if (c.isDark) c.line else Color.White, RoundedCornerShape(7.dp))
                        else Modifier,
                    )
                    .semantics { this.selected = selected }
                    .pressDim(role = Role.Tab) { onSelect(option.value) },
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    option.title,
                    style = Orvya.type.footnote.w(if (selected) FontWeight.SemiBold else FontWeight.Normal),
                    color = c.ink,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.padding(horizontal = 4.dp),
                )
            }
        }
    }
}

/** Botão flutuante em cápsula branca com sombra (o "Hoje" da agenda). */
@Composable
fun FloatingPill(title: String, icon: String, modifier: Modifier = Modifier, onClick: () -> Unit) {
    val c = Orvya.colors
    Row(
        modifier.heightIn(min = 44.dp).shadow(10.dp, CircleShape, ambientColor = Color.Black.copy(alpha = 0.14f))
            .background(c.card, CircleShape).clip(CircleShape).pressDim(onClick = onClick).padding(horizontal = 18.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(sfIcon(icon), contentDescription = null, tint = c.brandPrimary, modifier = Modifier.size(20.dp))
        Spacer(Modifier.width(8.dp))
        Text(title, style = Orvya.type.body.w(FontWeight.Medium), color = c.brandPrimary)
    }
}

/** Cartão de filtro do Astrea: ícone em cima, rótulo embaixo e o contador no canto do ícone; o escolhido em azul. */
@Composable
fun FilterCard(title: String, icon: String, selected: Boolean, badge: Int = 0, modifier: Modifier = Modifier, onClick: () -> Unit) {
    val c = Orvya.colors
    val fg = if (selected) Color.White else c.ink
    Column(
        modifier.width(116.dp).heightIn(min = 92.dp)
            .clip(RoundedCornerShape(OrvyaRadius.card))
            .background(if (selected) c.buttonPrimary else c.soft)
            .semantics { this.selected = selected; contentDescription = if (badge > 0) "$title, $badge" else title }
            .pressDim(onClick = onClick)
            .padding(14.dp),
        verticalArrangement = Arrangement.SpaceBetween,
    ) {
        Box {
            Icon(sfIcon(icon), contentDescription = null, tint = fg, modifier = Modifier.size(24.dp))
            if (badge > 0) CountBadge(badge, Modifier.offset(x = 16.dp, y = (-8).dp))
        }
        Spacer(Modifier.height(10.dp))
        Text(title, style = Orvya.type.subheadline.w(FontWeight.Medium), color = fg, maxLines = 2)
    }
}

/** Faixa rolável de cartões de filtro, com a margem das telas. */
@Composable
fun FilterCardBar(modifier: Modifier = Modifier, content: @Composable RowScope.() -> Unit) {
    Row(
        modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).height(IntrinsicSize.Max)
            .padding(horizontal = 16.dp, vertical = 4.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        content = content,
    )
}

/** Legenda do tipo em caixa alta e espaçada ("TAREFA"), na cor do tipo. */
@Composable
fun TypeCaption(text: String, tint: Color = Orvya.colors.brandPrimary, icon: String? = null, modifier: Modifier = Modifier) {
    Row(modifier, verticalAlignment = Alignment.CenterVertically) {
        if (icon != null) {
            Icon(sfIcon(icon), contentDescription = null, tint = tint, modifier = Modifier.size(12.dp))
            Spacer(Modifier.width(4.dp))
        }
        Text(
            text.uppercase(net.orvya.kit.BR.locale),
            style = Orvya.type.caption.w(FontWeight.SemiBold).copy(letterSpacing = androidx.compose.ui.unit.TextUnit(0.07f, androidx.compose.ui.unit.TextUnitType.Em)),
            color = tint,
        )
    }
}

/** Linha de detalhe do Astrea: ícone cinza à esquerda e, ao lado, o rótulo em grafite sobre o valor. */
@Composable
fun MetaRow(
    icon: String,
    modifier: Modifier = Modifier,
    label: String? = null,
    tint: Color = Orvya.colors.icon,
    value: @Composable () -> Unit,
) {
    Row(modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Icon(sfIcon(icon), contentDescription = null, tint = tint, modifier = Modifier.width(28.dp).size(24.dp))
        Spacer(Modifier.width(16.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            if (label != null) Text(label, style = Orvya.type.subheadline, color = Orvya.colors.graphite)
            androidx.compose.runtime.CompositionLocalProvider(
                androidx.compose.material3.LocalTextStyle provides Orvya.type.body,
                androidx.compose.material3.LocalContentColor provides Orvya.colors.ink,
            ) { value() }
        }
    }
}

/** Selo de data preenchido do Astrea ("Quarta, 25 de nov"), em vermelho quando atrasado. */
@Composable
fun DateChip(text: String, late: Boolean = false, modifier: Modifier = Modifier, onClick: (() -> Unit)? = null) {
    val c = Orvya.colors
    Box(
        modifier.heightIn(min = 48.dp).clip(RoundedCornerShape(OrvyaRadius.control)).background(c.soft)
            .then(if (onClick != null) Modifier.pressDim(onClick = onClick) else Modifier)
            .padding(horizontal = 16.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(text, style = Orvya.type.body, color = if (late) c.statusDanger else c.ink)
    }
}

/** Interruptor no azul da marca (o `Toggle` do iOS com o tom do app). */
@Composable
fun OrvyaSwitch(checked: Boolean, onCheckedChange: ((Boolean) -> Unit)?, modifier: Modifier = Modifier, enabled: Boolean = true) {
    val c = Orvya.colors
    Switch(
        checked = checked,
        onCheckedChange = onCheckedChange,
        modifier = modifier,
        enabled = enabled,
        colors = SwitchDefaults.colors(
            checkedThumbColor = Color.White,
            checkedTrackColor = c.brandPrimary,
            checkedBorderColor = c.brandPrimary,
            uncheckedThumbColor = Color.White,
            uncheckedTrackColor = c.line,
            uncheckedBorderColor = c.line,
        ),
        thumbContent = null,
    )
}

/** Caixa de seleção no azul da marca (seleção em lote, listas de marcar). */
@Composable
fun OrvyaCheckbox(checked: Boolean, onCheckedChange: ((Boolean) -> Unit)?, modifier: Modifier = Modifier, enabled: Boolean = true) {
    val c = Orvya.colors
    Checkbox(
        checked = checked,
        onCheckedChange = onCheckedChange,
        modifier = modifier,
        enabled = enabled,
        colors = CheckboxDefaults.colors(checkedColor = c.brandPrimary, uncheckedColor = c.graphite, checkmarkColor = Color.White),
    )
}

/** Marca de seleção circular (a seleção em lote do iOS): círculo vazio ou o círculo azul com o visto. */
@Composable
fun SelectionMark(selected: Boolean, modifier: Modifier = Modifier) {
    val c = Orvya.colors
    Icon(
        if (selected) sfIcon("checkmark.circle.fill") else sfIcon("circle"),
        contentDescription = if (selected) "Selecionado" else "Não selecionado",
        tint = if (selected) c.brandPrimary else c.graphite,
        modifier = modifier.size(24.dp),
    )
}

/** Espaçamento padrão de conteúdo com a margem do app. */
val ContentPadding = PaddingValues(horizontal = OrvyaLayout.margin, vertical = 16.dp)

/** Altura de toque mínima. */
fun Modifier.touchTarget(min: Dp = 44.dp): Modifier = this.heightIn(min = min)

/** Identificador dos testes de interface (o `accessibilityIdentifier` do iOS). */
fun Modifier.testId(id: String): Modifier = this.testTag(id)
