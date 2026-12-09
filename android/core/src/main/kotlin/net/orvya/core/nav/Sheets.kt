package net.orvya.core.nav

import androidx.activity.compose.BackHandler
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.layout.windowInsetsTopHeight
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.State
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import java.util.concurrent.atomic.AtomicLong
import kotlinx.coroutines.launch
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.OrvyaRadius
import net.orvya.core.ui.HeaderCircleButton
import net.orvya.core.ui.OrvyaDivider
import net.orvya.core.ui.rowPress
import net.orvya.core.ui.sfIcon
import net.orvya.core.ui.testId

/** Estilo de folha. */
enum class SheetStyle {
    /** Registro ou módulo aberto sobre as abas: voltar em seta à esquerda (`sheet.close`). */
    ROUTE,
    /** Formulário de criação/edição ou seletor: fechar em X à esquerda ("Cancelar"). */
    FORM,
    /** Tela inteira (Pesquisa global), sem cantos e sem o espaço do topo. */
    FULL_SCREEN,
}

/** Contexto da folha onde a tela está: estilo e como fechá-la. */
class SheetContext(val style: SheetStyle, val close: () -> Unit) {
    internal var locks by mutableStateOf(0)
    /** Alguma tela da folha pediu para ela não fechar por arraste/toque fora (alterações pendentes). */
    val isLocked: Boolean get() = locks > 0
}

/**
 * Impede que a folha onde a tela está feche arrastando ou tocando fora enquanto `locked` (o `interactiveDismissDisabled` do
 * iOS a partir de uma tela empilhada). O botão de fechar e o voltar continuam com a própria regra da tela.
 */
@Composable
fun PreventSheetDismiss(locked: Boolean) {
    val sheet = LocalSheetContext.current ?: return
    DisposableEffect(sheet, locked) {
        if (locked) sheet.locks++
        onDispose { if (locked) sheet.locks = (sheet.locks - 1).coerceAtLeast(0) }
    }
}

val LocalSheetContext = staticCompositionLocalOf<SheetContext?> { null }

private val sheetIds = AtomicLong(1)

@Stable
internal class SheetEntry(
    val id: Long,
    val style: SheetStyle,
    val dismissEnabled: State<Boolean>,
    val onDismiss: State<() -> Unit>,
    val content: State<@Composable () -> Unit>,
) {
    var visible by mutableStateOf(true)
    val stack = NavStack()
}

@Stable
internal class ActionSheetEntry(
    val id: Long,
    val title: String?,
    val actions: List<SheetAction>,
    val onDismiss: () -> Unit,
) {
    var visible by mutableStateOf(true)
}

/** Uma ação da folha de ações: ícone e texto na mesma linha; a destrutiva fica em vermelho. */
data class SheetAction(
    val title: String,
    val icon: String,
    val destructive: Boolean = false,
    val testTag: String? = null,
    val perform: () -> Unit,
)

/**
 * Hospedeiro das folhas (no topo da árvore, sobre as abas): desenha as folhas abertas na ordem, com o fundo escurecido, a
 * entrada de baixo para cima e o fechar arrastando o topo para baixo ou pelo voltar do sistema.
 */
@Stable
class SheetHost {
    internal val sheets = mutableStateListOf<SheetEntry>()
    internal val actionSheets = mutableStateListOf<ActionSheetEntry>()

    internal fun show(entry: SheetEntry) {
        if (sheets.none { it.id == entry.id }) {
            entry.stack.popToRoot()
            sheets += entry
        } else {
            sheets.first { it.id == entry.id }.visible = true
        }
    }

    internal fun hide(id: Long) {
        sheets.firstOrNull { it.id == id }?.visible = false
    }

    internal fun remove(id: Long) {
        sheets.removeAll { it.id == id }
    }

    val isAnyOpen: Boolean get() = sheets.any { it.visible } || actionSheets.any { it.visible }
}

val LocalSheetHost = staticCompositionLocalOf<SheetHost> { error("SheetHost não fornecido") }

/**
 * Folha sobre a tela (o `.sheet(isPresented:)` do iOS): sobe de baixo com os cantos arredondados, tem a própria pilha de
 * navegação e fecha pelo botão do topo, arrastando para baixo ou pelo voltar do sistema (que chama `onDismiss`).
 *
 * ```
 * OrvyaSheet(visible = showForm, onDismiss = { showForm = false }) {
 *     ContactFormView(onSaved = { ... })
 * }
 * ```
 */
@Composable
fun OrvyaSheet(
    visible: Boolean,
    onDismiss: () -> Unit,
    style: SheetStyle = SheetStyle.FORM,
    dismissEnabled: Boolean = true,
    content: @Composable () -> Unit,
) {
    val host = LocalSheetHost.current
    val id = remember { sheetIds.getAndIncrement() }
    val currentContent = rememberUpdatedState(content)
    val currentDismiss = rememberUpdatedState(onDismiss)
    val currentDismissEnabled = rememberUpdatedState(dismissEnabled)
    val entry = remember { SheetEntry(id, style, currentDismissEnabled, currentDismiss, currentContent) }
    LaunchedEffect(visible) {
        if (visible) {
            entry.visible = true
            host.show(entry)
        } else {
            host.hide(id)
        }
    }
    DisposableEffect(Unit) { onDispose { host.remove(id) } }
}

/** Folha para um item (o `.sheet(item:)` do iOS): aberta enquanto o item não for nulo. */
@Composable
fun <T : Any> OrvyaSheet(
    item: T?,
    onDismiss: () -> Unit,
    style: SheetStyle = SheetStyle.FORM,
    dismissEnabled: Boolean = true,
    content: @Composable (T) -> Unit,
) {
    var last by remember { mutableStateOf(item) }
    if (item != null) last = item
    OrvyaSheet(visible = item != null, onDismiss = onDismiss, style = style, dismissEnabled = dismissEnabled) {
        last?.let { content(it) }
    }
}

/**
 * Folha de ações (o botão "⋮"/"…" do app): sobe de baixo, com o X em círculo à esquerda, a divisória e as ações em lista.
 * Escolhida a ação, a folha fecha e só então a ação roda.
 */
@Composable
fun OrvyaActionSheet(visible: Boolean, onDismiss: () -> Unit, title: String? = null, actions: () -> List<SheetAction>) {
    val host = LocalSheetHost.current
    val currentDismiss = rememberUpdatedState(onDismiss)
    var entry by remember { mutableStateOf<ActionSheetEntry?>(null) }
    LaunchedEffect(visible) {
        if (visible) {
            val e = ActionSheetEntry(sheetIds.getAndIncrement(), title, actions()) { currentDismiss.value() }
            entry = e
            host.actionSheets += e
        } else {
            entry?.visible = false
        }
    }
    DisposableEffect(Unit) { onDispose { entry?.let { e -> host.actionSheets.removeAll { it.id == e.id } } } }
}

/** Desenha as folhas abertas (chamado uma vez, na raiz do app). */
@Composable
fun SheetHostView(host: SheetHost) {
    host.sheets.toList().forEachIndexed { index, entry ->
        key(entry.id) {
            val isTop = index == host.sheets.lastIndex
            SheetLayer(entry, isTop, onRemoved = { host.remove(entry.id) })
        }
    }
    host.actionSheets.toList().forEach { entry ->
        key(entry.id) { ActionSheetLayer(entry, onRemoved = { host.actionSheets.removeAll { it.id == entry.id } }) }
    }
}

@Composable
private fun SheetLayer(entry: SheetEntry, isTop: Boolean, onRemoved: () -> Unit) {
    val scope = rememberCoroutineScope()
    val focus = LocalFocusManager.current
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val height = with(LocalDensity.current) { maxHeight.toPx() }
        val offset = remember { Animatable(height) }
        val scrim = remember { Animatable(0f) }
        val full = entry.style == SheetStyle.FULL_SCREEN
        var contextRef: SheetContext? = null
        fun gestureAllowed() = entry.dismissEnabled.value && contextRef?.isLocked != true
        fun requestDismiss() {
            if (entry.dismissEnabled.value) entry.onDismiss.value()
        }
        LaunchedEffect(entry.visible) {
            if (entry.visible) {
                launch { scrim.animateTo(1f, tween(300)) }
                offset.animateTo(0f, tween(340, easing = FastOutSlowInEasing))
            } else {
                focus.clearFocus()
                launch { scrim.animateTo(0f, tween(250)) }
                offset.animateTo(height, tween(280, easing = FastOutSlowInEasing))
                onRemoved()
            }
        }
        // Voltar do sistema: a pilha da folha volta antes (o BackHandler dela é registrado depois).
        BackHandler(enabled = isTop && entry.visible) { requestDismiss() }
        Box(
            Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.32f * scrim.value))
                .pointerInput(Unit) { detectTapGestures { if (!full && gestureAllowed()) requestDismiss() } },
        )
        val context = remember(entry) { SheetContext(entry.style) { requestDismiss() } }
        contextRef = context
        Column(
            Modifier.fillMaxSize()
                .graphicsLayer { translationY = offset.value }
                .then(if (full) Modifier else Modifier.windowInsetsPadding(WindowInsets.statusBars).padding(top = 10.dp))
                .clip(if (full) RoundedCornerShape(0.dp) else RoundedCornerShape(topStart = OrvyaRadius.page, topEnd = OrvyaRadius.page))
                .background(Orvya.colors.canvas)
                .then(if (full) Modifier else Modifier.consumeWindowInsets(WindowInsets.statusBars))
                .pointerInput(Unit) { detectTapGestures() },
        ) {
            // Arrastar a barra do topo da folha para baixo fecha, como no iPhone (sem a alça visível, igual às folhas do app iOS).
            CompositionLocalProvider(
                LocalSheetContext provides context,
                LocalRoutePresentation provides RoutePresentation.PUSH,
                LocalLayerActive provides isTop,
                LocalTopBarDrag provides if (full) null else TopBarDrag(
                    onDrag = { drag -> scope.launch { offset.snapTo((offset.value + drag).coerceAtLeast(0f)) } },
                    onEnd = {
                        scope.launch {
                            if (offset.value > height * 0.18f && gestureAllowed()) requestDismiss()
                            else offset.animateTo(0f, tween(200))
                        }
                    },
                ),
            ) {
                NavStackHost(entry.stack, Modifier.weight(1f)) { entry.content.value() }
            }
        }
    }
}

/** Arrastar a barra do topo de uma folha para fechá-la. */
class TopBarDrag(val onDrag: (Float) -> Unit, val onEnd: () -> Unit)

val LocalTopBarDrag = staticCompositionLocalOf<TopBarDrag?> { null }

@Composable
private fun ActionSheetLayer(entry: ActionSheetEntry, onRemoved: () -> Unit) {
    var pending by remember { mutableStateOf<SheetAction?>(null) }
    var panelHeight by remember { mutableStateOf(2000f) }
    val offset = remember { Animatable(2000f) }
    val scrim = remember { Animatable(0f) }
    val c = Orvya.colors
    LaunchedEffect(entry.visible, panelHeight) {
        if (entry.visible) {
            launch { scrim.animateTo(1f, tween(250)) }
            if (offset.value > panelHeight) offset.snapTo(panelHeight)
            offset.animateTo(0f, tween(300, easing = FastOutSlowInEasing))
        }
    }
    LaunchedEffect(entry.visible) {
        if (!entry.visible) {
            launch { scrim.animateTo(0f, tween(220)) }
            offset.animateTo(panelHeight, tween(240, easing = FastOutSlowInEasing))
            onRemoved()
            pending?.perform?.invoke()
        }
    }
    fun close(action: SheetAction?) {
        // Já fechando: um segundo toque (na mesma ação ou em outra) durante a saída não troca nem repete a ação.
        if (!entry.visible) return
        pending = action
        entry.visible = false
        entry.onDismiss()
    }
    BackHandler(enabled = entry.visible) { close(null) }
    Box(Modifier.fillMaxSize()) {
        Box(
            Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.32f * scrim.value))
                .pointerInput(Unit) { detectTapGestures { close(null) } },
        )
        Column(
            Modifier.align(Alignment.BottomCenter).fillMaxWidth()
                .onSizeChanged { panelHeight = it.height.toFloat() }
                .graphicsLayer { translationY = offset.value }
                .clip(RoundedCornerShape(topStart = OrvyaRadius.sheet, topEnd = OrvyaRadius.sheet))
                .background(c.card)
                .pointerInput(Unit) { detectTapGestures() }
                .windowInsetsPadding(WindowInsets.navigationBars),
        ) {
            Row(
                Modifier.fillMaxWidth().height(64.dp).padding(horizontal = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                HeaderCircleButton("xmark", "Fechar", Modifier.testId("actionSheet.close")) { close(null) }
                if (entry.title != null) {
                    Spacer(Modifier.width(4.dp))
                    Text(entry.title, style = Orvya.type.headline, color = c.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
            OrvyaDivider()
            Column(Modifier.heightIn(max = 520.dp).verticalScroll(rememberScrollState()).padding(vertical = 8.dp)) {
                entry.actions.forEach { action ->
                    Row(
                        Modifier.fillMaxWidth().height(56.dp).testId(action.testTag ?: "actionSheet.action")
                            .rowPress { close(action) }.padding(horizontal = OrvyaLayout.margin),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        val color = if (action.destructive) c.statusDanger else c.ink
                        Icon(sfIcon(action.icon), contentDescription = null, tint = color, modifier = Modifier.width(28.dp).size(24.dp))
                        Spacer(Modifier.width(20.dp))
                        Text(action.title, style = Orvya.type.body, color = color, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                }
            }
            Spacer(Modifier.height(4.dp))
        }
    }
}
