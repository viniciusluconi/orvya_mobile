package net.orvya.core.nav

import androidx.activity.compose.BackHandler
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.layout
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.dp
import java.util.concurrent.atomic.AtomicLong
import net.orvya.core.theme.Orvya
import net.orvya.core.ui.rowPress
import net.orvya.core.ui.sfIcon

private val ids = AtomicLong(1)

/** Uma tela da pilha: uma rota do app ou uma tela interna do módulo. */
class NavEntry internal constructor(val route: AppRoute?, val content: (@Composable () -> Unit)?) {
    val id: Long = ids.getAndIncrement()
}

/**
 * Pilha de navegação (o `NavigationStack` do iOS): cada aba e cada folha tem a sua. As telas de baixo continuam vivas (o
 * estado e os dados ficam), só a de cima aparece.
 */
@Stable
class NavStack {
    val entries = mutableStateListOf<NavEntry>()
    /** Tela saindo pela animação de voltar (continua desenhada até o fim). */
    internal var leaving by mutableStateOf<NavEntry?>(null)
    internal var lastAction by mutableStateOf(0)

    val canPop: Boolean get() = entries.isNotEmpty()
    val depth: Int get() = entries.size

    fun push(route: AppRoute) {
        entries += NavEntry(route, null)
        lastAction = 1
    }

    fun push(content: @Composable () -> Unit) {
        entries += NavEntry(null, content)
        lastAction = 1
    }

    fun pop() {
        if (entries.isEmpty()) return
        leaving = entries.removeAt(entries.lastIndex)
        lastAction = -1
    }

    fun popToRoot() {
        if (entries.isEmpty()) return
        leaving = null
        entries.clear()
        lastAction = 0
    }

    /** Volta `count` telas. */
    fun pop(count: Int) {
        repeat(count.coerceAtMost(entries.size)) { entries.removeAt(entries.lastIndex) }
        leaving = null
        lastAction = 0
    }
}

/** Navegação da pilha atual: `LocalNavigator.current.push { Tela() }`, `.pop()`. */
val LocalNavigator = staticCompositionLocalOf<NavStack> { NavStack() }

/** Profundidade da tela atual na pilha (0 = raiz da aba ou da folha). */
val LocalStackDepth = compositionLocalOf { 0 }

/** A camada está ativa (aba atual, folha de cima, tela do topo): só ela responde ao voltar do sistema. */
val LocalLayerActive = compositionLocalOf { true }

/**
 * Desenha a pilha: a raiz e as telas empilhadas por cima, com a entrada pela direita e a saída para a direita (como no
 * iPhone). O voltar do sistema volta uma tela.
 */
@Composable
fun NavStackHost(stack: NavStack, modifier: Modifier = Modifier, root: @Composable () -> Unit) {
    val routeContent = LocalRouteContent.current
    BackHandler(enabled = stack.canPop && LocalLayerActive.current) { stack.pop() }
    BoxWithConstraints(modifier.fillMaxSize()) {
        val width = with(LocalDensity.current) { maxWidth.toPx() }
        val entries = stack.entries.toList()
        val leaving = stack.leaving
        val topIndex = entries.size // 0 = raiz
        CompositionLocalProvider(LocalNavigator provides stack) {
            // Raiz: desenhada quando está no topo ou logo abaixo dele (durante a animação de entrada da próxima).
            StackLayer(visible = topIndex <= 1, interactive = topIndex == 0 && leaving == null, depth = 0) {
                root()
            }
            entries.forEachIndexed { index, entry ->
                key(entry.id) {
                    val depth = index + 1
                    val isTop = depth == topIndex
                    val offset = remember { Animatable(if (stack.lastAction == 1 && isTop) width else 0f) }
                    LaunchedEffect(Unit) {
                        if (offset.value != 0f) offset.animateTo(0f, tween(320, easing = FastOutSlowInEasing))
                    }
                    StackLayer(
                        visible = depth >= topIndex - 1,
                        interactive = isTop && leaving == null,
                        depth = depth,
                        modifier = Modifier.graphicsLayer { translationX = offset.value },
                    ) {
                        if (entry.route != null) routeContent(entry.route) else entry.content?.invoke()
                    }
                }
            }
            if (leaving != null) {
                key(leaving.id) {
                    val offset = remember { Animatable(0f) }
                    LaunchedEffect(Unit) {
                        offset.animateTo(width, tween(260, easing = FastOutSlowInEasing))
                        if (stack.leaving === leaving) stack.leaving = null
                    }
                    StackLayer(visible = true, interactive = false, depth = topIndex + 1, modifier = Modifier.graphicsLayer { translationX = offset.value }) {
                        if (leaving.route != null) routeContent(leaving.route) else leaving.content?.invoke()
                    }
                }
            }
        }
    }
}

/**
 * Camada de uma pilha (telas, abas, folhas): fica composta (estado preservado) e só é desenhada quando visível; só a de
 * cima recebe toques e aparece para o leitor de tela.
 */
@Composable
fun StackLayer(visible: Boolean, interactive: Boolean, depth: Int, modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    Box(
        (if (visible) modifier else Modifier.layout { measurable, constraints ->
            val placeable = measurable.measure(constraints)
            layout(placeable.width, placeable.height) {}
        }).fillMaxSize()
            .background(Orvya.colors.canvas)
            .then(if (interactive) Modifier.pointerInput(Unit) { detectTapGestures() } else Modifier.clearAndSetSemantics { }.pointerInput(Unit) { blockAll() }),
    ) {
        CompositionLocalProvider(LocalStackDepth provides depth, LocalLayerActive provides (LocalLayerActive.current && interactive)) { content() }
    }
}

/** Consome todos os toques (camada que não está no topo). */
internal suspend fun androidx.compose.ui.input.pointer.PointerInputScope.blockAll() {
    awaitPointerEventScope {
        while (true) {
            val event = awaitPointerEvent(androidx.compose.ui.input.pointer.PointerEventPass.Initial)
            event.changes.forEach { it.consume() }
        }
    }
}

/**
 * Fecha a tela atual (o `dismiss` do iOS): volta uma tela na pilha ou, na raiz de uma folha, fecha a folha.
 */
@Composable
fun rememberDismiss(): () -> Unit {
    val stack = LocalNavigator.current
    val depth = LocalStackDepth.current
    val sheet = LocalSheetContext.current
    return remember(stack, depth, sheet) {
        {
            if (depth > 0 && stack.canPop) stack.pop() else sheet?.close?.invoke()
        }
    }
}

/**
 * Link para uma tela interna do módulo (o `NavigationLink { Tela() } label: { }` do iOS): empilha na pilha atual. Mostra a
 * seta à direita quando `chevron` (como nas listas do iOS).
 */
@Composable
fun NavLink(
    modifier: Modifier = Modifier,
    chevron: Boolean = true,
    enabled: Boolean = true,
    onLongClick: (() -> Unit)? = null,
    destination: @Composable () -> Unit,
    label: @Composable RowScope.() -> Unit,
) {
    val stack = LocalNavigator.current
    LinkRow(modifier, chevron, enabled, onLongClick, onClick = { stack.push(destination) }, label = label)
}

/**
 * Link para um registro (o `RouteLink` do iOS): nas raízes das abas abre a rota em folha sobre as abas; dentro de uma
 * folha, empilha nela (com a seta). Use nas linhas das listas e nos detalhes.
 */
@Composable
fun RouteLink(
    route: AppRoute,
    modifier: Modifier = Modifier,
    chevron: Boolean? = null,
    enabled: Boolean = true,
    onLongClick: (() -> Unit)? = null,
    label: @Composable RowScope.() -> Unit,
) {
    val open = rememberRouteOpener()
    val presentation = LocalRoutePresentation.current
    LinkRow(modifier, chevron ?: (presentation == RoutePresentation.PUSH), enabled, onLongClick, onClick = { open(route) }, label = label)
}

/** Abre uma rota pelo mesmo critério do `RouteLink` (folha nas abas, pilha nas folhas). */
@Composable
fun rememberRouteOpener(): (AppRoute) -> Unit {
    val presentation = LocalRoutePresentation.current
    val router = LocalRouter.current
    val stack = LocalNavigator.current
    return remember(presentation, router, stack) {
        { route ->
            if (presentation == RoutePresentation.SHEET) router.present(route) else stack.push(route)
        }
    }
}

@Composable
private fun LinkRow(
    modifier: Modifier,
    chevron: Boolean,
    enabled: Boolean,
    onLongClick: (() -> Unit)?,
    onClick: () -> Unit,
    label: @Composable RowScope.() -> Unit,
) {
    Row(
        modifier.fillMaxWidth().rowPress(enabled, onLongClick, onClick),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Row(Modifier.weight(1f), verticalAlignment = Alignment.CenterVertically, content = label)
        if (chevron) {
            Spacer(Modifier.width(8.dp))
            Icon(
                sfIcon("chevron.right"),
                contentDescription = null,
                tint = Orvya.colors.graphite.copy(alpha = 0.6f),
                modifier = Modifier.size(18.dp),
            )
            Spacer(Modifier.width(16.dp))
        }
    }
}
