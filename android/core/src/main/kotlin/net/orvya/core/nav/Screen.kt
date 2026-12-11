package net.orvya.core.nav

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.union
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsBottomHeight
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.ui.HeaderCircleButton
import net.orvya.core.ui.OrvyaDivider
import net.orvya.core.ui.OrvyaTextInput
import net.orvya.core.ui.PillButton
import net.orvya.core.ui.PillKind
import net.orvya.core.ui.pressDim
import net.orvya.core.ui.sfIcon

/** Botão de navegação à esquerda do topo. */
sealed class NavIcon {
    /** Voltar na pilha; na raiz de uma folha, o fechar dela (seta nas rotas, X nos formulários). */
    data object Auto : NavIcon()
    data object None : NavIcon()
    /** X à esquerda com o texto de acessibilidade ("Cancelar", "Fechar"). */
    data class Close(val label: String = "Cancelar", val onClick: () -> Unit) : NavIcon()
    data class Back(val onClick: () -> Unit) : NavIcon()
}

/** Controle da barra de abas (as telas em pesquisa e a seleção em lote a escondem). */
@Stable
class ChromeState {
    private var hideRequests by mutableIntStateOf(0)
    val tabBarHidden: Boolean get() = hideRequests > 0
    internal fun hide() { hideRequests++ }
    internal fun show() { hideRequests = (hideRequests - 1).coerceAtLeast(0) }
}

val LocalChrome = staticCompositionLocalOf { ChromeState() }

/** Esconde a barra de abas enquanto `hidden` (o `hidesTabBar` do iOS). */
@Composable
fun HideTabBar(hidden: Boolean) {
    val chrome = LocalChrome.current
    DisposableEffect(hidden) {
        if (hidden) chrome.hide()
        onDispose { if (hidden) chrome.show() }
    }
}

/** Pesquisa da tela (o `.orvyaSearch(text:prompt:)` do iOS): a lupa fica no topo e abre a pesquisa em tela inteira. */
class ScreenSearch(
    val text: String,
    val onTextChange: (String) -> Unit,
    val prompt: String,
    val onSubmit: (() -> Unit)? = null,
)

/**
 * Tela padrão do app (o `navigationTitle` + `toolbar` + `orvyaBottomAction` do iOS): barra do topo opaca e branca com o
 * título centralizado em negrito, os botões do topo em azul (`actions`, à direita; `leading`, à esquerda depois da
 * navegação), a pesquisa em tela inteira pela lupa (`search`) e a barra fixa embaixo (`bottomBar`), que sobe com o teclado.
 */
@Composable
fun OrvyaScreen(
    title: String,
    modifier: Modifier = Modifier,
    navigationIcon: NavIcon = NavIcon.Auto,
    leading: (@Composable RowScope.() -> Unit)? = null,
    actions: (@Composable RowScope.() -> Unit)? = null,
    search: ScreenSearch? = null,
    showTopBar: Boolean = true,
    bottomBar: (@Composable RowScope.() -> Unit)? = null,
    floating: (@Composable BoxScope.() -> Unit)? = null,
    background: Color = Orvya.colors.canvas,
    titleContent: (@Composable () -> Unit)? = null,
    content: @Composable BoxScope.() -> Unit,
) {
    var searchOpen by remember { mutableStateOf(false) }
    val searching = search != null && (searchOpen || search.text.isNotEmpty())
    HideTabBar(searching)
    BackHandler(enabled = searching && LocalLayerActive.current) {
        search?.onTextChange?.invoke("")
        searchOpen = false
    }
    Column(modifier.fillMaxSize().background(background)) {
        if (searching && search != null) {
            OrvyaSearchBar(
                text = search.text,
                onTextChange = search.onTextChange,
                prompt = search.prompt,
                onSubmit = search.onSubmit,
                autoFocus = searchOpen,
                modifier = Modifier.windowInsetsPadding(WindowInsets.statusBars),
            ) {
                search.onTextChange("")
                searchOpen = false
            }
        } else if (showTopBar) {
            OrvyaTopBar(
                title = title,
                navigationIcon = navigationIcon,
                leading = leading,
                titleContent = titleContent,
                actions = {
                    if (search != null) TopBarIconButton("magnifyingglass", "Pesquisar", Modifier.testTag("search.open")) { searchOpen = true }
                    actions?.invoke(this)
                },
            )
        } else {
            Spacer(Modifier.windowInsetsPadding(WindowInsets.statusBars))
        }
        Box(Modifier.weight(1f).fillMaxWidth()) {
            content()
            if (floating != null) floating()
        }
        if (bottomBar != null) BottomActionBar(content = bottomBar)
        Spacer(Modifier.windowInsetsBottomHeight(WindowInsets.ime.union(WindowInsets.navigationBars)))
    }
}

/** Barra do topo: título centralizado em negrito, navegação à esquerda e botões azuis dos dois lados. */
@Composable
fun OrvyaTopBar(
    title: String,
    navigationIcon: NavIcon = NavIcon.Auto,
    leading: (@Composable RowScope.() -> Unit)? = null,
    actions: (@Composable RowScope.() -> Unit)? = null,
    titleContent: (@Composable () -> Unit)? = null,
) {
    val stack = LocalNavigator.current
    val depth = LocalStackDepth.current
    val sheet = LocalSheetContext.current
    val drag = LocalTopBarDrag.current
    val nav: (@Composable () -> Unit)? = when (navigationIcon) {
        NavIcon.None -> null
        is NavIcon.Close -> { { TopBarIconButton("xmark", navigationIcon.label, Modifier.testTag("sheet.cancel"), onClick = navigationIcon.onClick) } }
        is NavIcon.Back -> { { TopBarIconButton("chevron.left", "Voltar", Modifier.testTag("nav.back"), onClick = navigationIcon.onClick) } }
        NavIcon.Auto -> when {
            depth > 0 && stack.canPop -> { { TopBarIconButton("chevron.left", "Voltar", Modifier.testTag("nav.back")) { stack.pop() } } }
            sheet != null && sheet.style == SheetStyle.ROUTE -> { { TopBarIconButton("chevron.left", "Voltar", Modifier.testTag("sheet.close")) { sheet.close() } } }
            sheet != null && sheet.style == SheetStyle.FORM -> { { TopBarIconButton("xmark", "Cancelar", Modifier.testTag("sheet.cancel")) { sheet.close() } } }
            else -> null
        }
    }
    Box(
        Modifier.fillMaxWidth().background(Orvya.colors.canvas)
            .windowInsetsPadding(WindowInsets.statusBars)
            .height(52.dp)
            .then(
                if (drag != null && depth == 0) Modifier.pointerInput(drag) {
                    detectVerticalDragGestures(onDragEnd = drag.onEnd, onDragCancel = drag.onEnd) { _, amount -> drag.onDrag(amount) }
                } else Modifier,
            ),
    ) {
        // `titleContent`: título desenhado (o logotipo do Captain), no lugar do texto.
        if (titleContent != null) {
            Box(Modifier.align(Alignment.Center).padding(horizontal = 104.dp).semantics { heading() }) { titleContent() }
        } else {
            Text(
                title,
                style = Orvya.type.barTitle,
                color = Orvya.colors.ink,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                textAlign = TextAlign.Center,
                modifier = Modifier.align(Alignment.Center).padding(horizontal = 104.dp).semantics { heading() },
            )
        }
        Row(Modifier.align(Alignment.CenterStart).padding(start = 4.dp), verticalAlignment = Alignment.CenterVertically) {
            nav?.invoke()
            leading?.invoke(this)
        }
        Row(Modifier.align(Alignment.CenterEnd).padding(end = 4.dp), verticalAlignment = Alignment.CenterVertically) {
            actions?.invoke(this)
        }
    }
}

/** Botão de ícone do topo, em azul (o `ToolbarItem` com SF Symbol). */
@Composable
fun TopBarIconButton(
    icon: String,
    contentDescription: String,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    tint: Color = Orvya.colors.brandPrimary,
    onClick: () -> Unit,
) {
    Box(
        modifier.size(44.dp).semantics { this.contentDescription = contentDescription }.pressDim(enabled, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Icon(sfIcon(icon), contentDescription = null, tint = if (enabled) tint else Orvya.colors.graphite, modifier = Modifier.size(24.dp))
    }
}

/** Botão de texto do topo, em azul ("Concluído", "Limpar", "Selecionar todos"). */
@Composable
fun TopBarTextButton(
    title: String,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    bold: Boolean = false,
    color: Color = Orvya.colors.brandPrimary,
    onClick: () -> Unit,
) {
    Box(modifier.heightIn(min = 44.dp).pressDim(enabled, onClick = onClick).padding(horizontal = 10.dp), contentAlignment = Alignment.Center) {
        Text(
            title,
            style = if (bold) Orvya.type.headline else Orvya.type.body,
            color = if (enabled) color else Orvya.colors.graphite,
            maxLines = 1,
        )
    }
}

/** Botão do topo que abre um menu suspenso (o "…" e os filtros do topo). */
@Composable
fun TopBarMenuButton(icon: String, contentDescription: String, items: List<net.orvya.core.ui.MenuItem>, modifier: Modifier = Modifier) {
    var open by remember { mutableStateOf(false) }
    Box(modifier) {
        TopBarIconButton(icon, contentDescription) { open = true }
        net.orvya.core.ui.OrvyaDropdown(open, { open = false }, items)
    }
}

/**
 * Barra fixa embaixo da tela ou da folha com os botões em pílula (o `orvyaBottomBar` do iOS): divisória de 3 dp por cima e
 * as pílulas em largura total. Fica sempre à mão: sobe junto com o teclado.
 */
@Composable
fun BottomActionBar(modifier: Modifier = Modifier, content: @Composable RowScope.() -> Unit) {
    Column(modifier.fillMaxWidth().background(Orvya.colors.canvas)) {
        OrvyaDivider()
        Row(
            Modifier.fillMaxWidth().padding(start = OrvyaLayout.margin, end = OrvyaLayout.margin, top = 10.dp, bottom = 8.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalAlignment = Alignment.CenterVertically,
            content = content,
        )
    }
}

/**
 * Ação principal da folha (Salvar, Adicionar contato, Enviar envelope...) fixa embaixo, em azul e largura total (o
 * `orvyaBottomAction` do iOS). Use dentro de `bottomBar = { BottomAction(...) }`. Com `destructive`, o botão fica vermelho.
 */
@Composable
fun RowScope.BottomAction(
    title: String,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    loading: Boolean = false,
    destructive: Boolean = false,
    testTag: String? = null,
    onClick: () -> Unit,
) {
    PillButton(
        title,
        modifier = modifier.weight(1f).then(if (testTag != null) Modifier.testTag(testTag) else Modifier),
        kind = if (destructive) PillKind.DANGER else PillKind.PRIMARY,
        enabled = enabled,
        loading = loading,
        onClick = onClick,
    )
}

/** Botão secundário na barra fixa (ex.: "Cancelar tarefa" ao lado de "Concluir"). */
@Composable
fun RowScope.BottomSecondaryAction(title: String, modifier: Modifier = Modifier, enabled: Boolean = true, testTag: String? = null, onClick: () -> Unit) {
    PillButton(
        title,
        modifier = modifier.weight(1f).then(if (testTag != null) Modifier.testTag(testTag) else Modifier),
        kind = PillKind.SECONDARY,
        enabled = enabled,
        onClick = onClick,
    )
}

/**
 * Campo da pesquisa em tela inteira, como a pesquisa do Calendário do iPhone: o campo preenchido com a lupa e o X de limpar
 * e, à direita, o fechar em círculo (no lugar do "Cancelar").
 */
@Composable
fun OrvyaSearchBar(
    text: String,
    onTextChange: (String) -> Unit,
    prompt: String,
    modifier: Modifier = Modifier,
    onSubmit: (() -> Unit)? = null,
    autoFocus: Boolean = true,
    onClose: () -> Unit,
) {
    val focus = remember { FocusRequester() }
    val focusManager = LocalFocusManager.current
    LaunchedEffect(Unit) { if (autoFocus) runCatching { focus.requestFocus() } }
    Row(
        modifier.fillMaxWidth().background(Orvya.colors.canvas).padding(horizontal = OrvyaLayout.margin, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Row(
            Modifier.weight(1f).heightIn(min = 44.dp).clip(CircleShape).background(Orvya.colors.soft).padding(start = 12.dp, end = 4.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Icon(sfIcon("magnifyingglass"), contentDescription = null, tint = Orvya.colors.icon, modifier = Modifier.size(20.dp))
            Spacer(Modifier.width(8.dp))
            OrvyaTextInput(
                text, onTextChange, prompt,
                Modifier.weight(1f).focusRequester(focus).testTag("search.field"),
                capitalization = KeyboardCapitalization.None,
                autoCorrect = false,
                imeAction = ImeAction.Search,
                onImeAction = {
                    focusManager.clearFocus()
                    onSubmit?.invoke()
                },
            )
            if (text.isNotEmpty()) {
                Box(
                    Modifier.size(44.dp).semantics { contentDescription = "Limpar pesquisa" }.pressDim { onTextChange("") },
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(sfIcon("xmark.circle.fill"), contentDescription = null, tint = Orvya.colors.icon, modifier = Modifier.size(20.dp))
                }
            }
        }
        Spacer(Modifier.width(10.dp))
        HeaderCircleButton("xmark", "Fechar a pesquisa", Modifier.testTag("search.cancel")) {
            focusManager.clearFocus()
            onClose()
        }
    }
}

/** Conteúdo com a largura máxima confortável (telas públicas). */
@Composable
fun ReadableWidth(content: @Composable () -> Unit) {
    Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.TopCenter) {
        Box(Modifier.widthIn(max = 520.dp).fillMaxWidth()) { content() }
    }
}

/** Área do topo coberta pela barra de status (fundo das telas sem barra própria). */
@Composable
fun StatusBarSpacer() = Spacer(Modifier.windowInsetsPadding(WindowInsets.statusBars))

/** Usado pelas telas para saber se estão na raiz de uma aba (sem folha). */
@Composable
fun isTabRoot(): Boolean = LocalSheetContext.current == null && LocalStackDepth.current == 0

internal val ScreenLocalsProvided = staticCompositionLocalOf { false }

@Composable
internal fun ProvideScreenLocals(content: @Composable () -> Unit) =
    CompositionLocalProvider(ScreenLocalsProvided provides true, content = content)
