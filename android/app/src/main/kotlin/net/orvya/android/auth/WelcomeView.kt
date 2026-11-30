package net.orvya.android.auth

import android.app.Activity
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.union
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.view.WindowCompat
import net.orvya.core.nav.LocalLayerActive
import net.orvya.core.theme.InterFamily
import net.orvya.core.ui.OrvyaLogo
import net.orvya.core.ui.pressDim
import net.orvya.core.ui.sfIcon
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.sin

/** Cores da tela inicial: o azul primário do Orvya com o desenho do destaque de orvya.net. */
private object Welcome {
    val blueDeep = Color(0xFF00539F)
    val blueMid = Color(0xFF0062BD)
    val blue = Color(0xFF006ED5)
    val glow = Color(0x8C58AAFF) // rgba(88,170,255,.55)
    val shade = Color(0x8C00285C) // rgba(0,40,92,.55)
    val accent = Color(0xFFBFE0FF)
    val ink = Color(0xFF2B2B2B)
    val muted = Color(0xFF6E6E73)
    val dayLabel = Color(0xFF8A8A8E)
    val rowBg = Color(0xFFF4F4F5)
    val chipBg = Color(0xFFE6F1FB)
    val shadow = Color(0xFF001E46)
    val red = Color(0xFFD93025)
    val amber = Color(0xFFF2A100)
    val green = Color(0xFF4CD07D)
}

private fun inter(size: TextUnit, weight: FontWeight = FontWeight.Normal, lineHeight: TextUnit = TextUnit.Unspecified, tracking: TextUnit = TextUnit.Unspecified) =
    TextStyle(fontFamily = InterFamily, fontSize = size, fontWeight = weight, lineHeight = lineHeight, letterSpacing = tracking)

/**
 * Tela inicial do app, antes da entrada (o layout de boas-vindas aprovado em 30/11/2026): logo e título no alto, a agenda
 * do dia com dois avisos no meio e os botões "Começar agora" (cadastro na web) e "Já tenho uma conta" (entrada) embaixo.
 */
@Composable
fun WelcomeView(onStart: () -> Unit, onLogin: () -> Unit) {
    LightSystemBarIcons()
    Box(Modifier.fillMaxSize().welcomeBackground().testTag("welcome")) {
        Column(
            Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.statusBars.union(WindowInsets.navigationBars))
                .padding(horizontal = 20.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Spacer(Modifier.height(40.dp))
            OrvyaLogo(height = 36.dp, tint = Color.White)
            Spacer(Modifier.height(32.dp))
            Text(
                buildAnnotatedString {
                    append("O escritório inteiro\n")
                    withStyle(SpanStyle(color = Welcome.accent)) { append("na palma da mão.") }
                },
                style = inter(36.sp, FontWeight.Bold, lineHeight = 40.sp, tracking = (-1).sp),
                color = Color.White,
                textAlign = TextAlign.Center,
                modifier = Modifier.semantics { heading() },
            )
            Box(Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.Center) { AgendaIllustration() }
            WelcomeButton("Começar agora", primary = true, tag = "welcome.start", onClick = onStart)
            Spacer(Modifier.height(12.dp))
            WelcomeButton("Já tenho uma conta", primary = false, tag = "welcome.login", onClick = onLogin)
            Spacer(Modifier.height(24.dp))
        }
    }
}

/**
 * Fundo azul escuro: os ícones das barras do sistema ficam brancos enquanto a tela inicial é a camada ativa (a pilha da
 * entrada continua desenhando a raiz por baixo da tela seguinte, que tem fundo claro).
 */
@Composable
private fun LightSystemBarIcons() {
    val view = LocalView.current
    val active = LocalLayerActive.current
    if (view.isInEditMode) return
    DisposableEffect(view, active) {
        if (!active) return@DisposableEffect onDispose {}
        val window = (view.context as? Activity)?.window
        val controller = window?.let { WindowCompat.getInsetsController(it, view) }
        val status = controller?.isAppearanceLightStatusBars
        val nav = controller?.isAppearanceLightNavigationBars
        controller?.isAppearanceLightStatusBars = false
        controller?.isAppearanceLightNavigationBars = false
        onDispose {
            if (status != null) controller.isAppearanceLightStatusBars = status
            if (nav != null) controller.isAppearanceLightNavigationBars = nav
        }
    }
}

/**
 * Fundo: degradê linear de 117° no azul do Orvya, brilho azul-claro à direita, sombra no canto inferior esquerdo e as
 * linhas concêntricas do site (uma a cada 29 dp, a partir do canto inferior direito), apagadas por uma máscara diagonal.
 */
private fun Modifier.welcomeBackground(): Modifier = this
    .drawBehind {
        drawRect(cssLinearGradient(117f, size, listOf(0.03f to Welcome.blueDeep, 0.60f to Welcome.blueMid, 1f to Welcome.blue)))
        cssRadial(Welcome.glow, Offset(size.width * 0.88f, size.height * 0.45f), 0.54f)
        cssRadial(Welcome.shade, Offset(0f, size.height), 0.50f)
    }
    .graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }
    .drawWithCache {
        // A área das linhas no site (o ::before do destaque), proporcional à tela: começa acima e à esquerda e termina
        // antes da parte de baixo, onde ficam os botões.
        val box = androidx.compose.ui.geometry.Rect(-0.097f * size.width, -0.066f * size.height, 1.75f * size.width, 0.83f * size.height)
        val center = Offset(box.left + box.width * 0.60f, box.top + box.height * 1.24f)
        val period = 29.dp.toPx()
        val first = 18.dp.toPx()
        val far = listOf(box.topLeft, box.topRight, box.bottomLeft, box.bottomRight).maxOf { hypot(it.x - center.x, it.y - center.y) }
        val line = Stroke(1.dp.toPx())
        val maskStops = listOf(0.08f to Color.Transparent, 0.52f to Color.Black.copy(alpha = 0.733f), 1f to Color.Black)
        val mask = cssLinearGradient(115f, box.size, maskStops, box.topLeft)
        onDrawWithContent {
            var r = first
            while (r < far) {
                drawCircle(Color.White.copy(alpha = 0.16f), radius = r, center = center, style = line)
                r += period
            }
            drawRect(mask, topLeft = box.topLeft, size = box.size, blendMode = BlendMode.DstIn)
            drawRect(Color.Transparent, topLeft = Offset(0f, box.bottom), size = Size(size.width, size.height - box.bottom), blendMode = BlendMode.Clear)
            drawContent()
        }
    }

/** `linear-gradient(<angle>deg, …)` do CSS: a linha do degradê passa pelo centro e cobre a caixa inteira no ângulo. */
private fun cssLinearGradient(angleDeg: Float, size: Size, stops: List<Pair<Float, Color>>, origin: Offset = Offset.Zero): Brush {
    val a = angleDeg * PI.toFloat() / 180f
    val dir = Offset(sin(a), -cos(a))
    val half = (abs(size.width * sin(a)) + abs(size.height * cos(a))) / 2f
    val c = origin + Offset(size.width / 2f, size.height / 2f)
    return Brush.linearGradient(*stops.toTypedArray(), start = c - dir * half, end = c + dir * half)
}

/** `radial-gradient(at x y, cor 0, transparente stop)`: some em `stop` da distância até o canto mais distante. */
private fun DrawScope.cssRadial(color: Color, center: Offset, stop: Float) {
    val far = max(
        max(hypot(center.x, center.y), hypot(size.width - center.x, center.y)),
        max(hypot(center.x, size.height - center.y), hypot(size.width - center.x, size.height - center.y)),
    )
    drawRect(Brush.radialGradient(listOf(color, color.copy(alpha = 0f)), center = center, radius = far * stop))
}

/** Botão em pílula: branco com o texto azul (principal) ou com o contorno branco. */
@Composable
private fun WelcomeButton(title: String, primary: Boolean, tag: String, onClick: () -> Unit) {
    val base = Modifier.fillMaxWidth().widthIn(max = 520.dp).height(56.dp)
    Box(
        (if (primary) base.shadow(12.dp, CircleShape, ambientColor = Welcome.shadow, spotColor = Welcome.shadow) else base)
            .clip(CircleShape)
            .then(if (primary) Modifier.background(Color.White) else Modifier.border(1.5.dp, Color.White.copy(alpha = 0.6f), CircleShape))
            .pressDim(true, onClick = onClick).testTag(tag),
        contentAlignment = Alignment.Center,
    ) {
        Text(title, style = inter(17.sp, FontWeight.SemiBold), color = if (primary) Welcome.blue else Color.White)
    }
}

/** Ilustração: o cartão da agenda do dia, girado, com os avisos "Publicação nova" e "Prazo cumprido" nos cantos. */
@Composable
private fun AgendaIllustration() {
    Box(Modifier.fillMaxWidth().height(396.dp), contentAlignment = Alignment.Center) {
        AgendaCard(Modifier.width(300.dp).rotate(-3f))
        FloatingNote(
            "Publicação nova", "DJEN · Processo 0012345", icon = "doc.text", iconTint = Color.White,
            iconBg = Color.White.copy(alpha = 0.22f), modifier = Modifier.align(Alignment.TopStart).offset(y = 8.dp),
        )
        FloatingNote(
            "Prazo cumprido", "Recurso protocolado", icon = "checkmark", iconTint = Welcome.green,
            iconBg = Color(0x4034C759), modifier = Modifier.align(Alignment.BottomEnd).offset(y = (-10).dp),
        )
    }
}

@Composable
private fun AgendaCard(modifier: Modifier) {
    val shape = RoundedCornerShape(24.dp)
    Column(
        modifier.shadow(30.dp, shape, ambientColor = Welcome.shadow, spotColor = Welcome.shadow)
            .clip(shape).background(Color.White).padding(start = 16.dp, end = 16.dp, top = 16.dp, bottom = 14.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("Hoje", style = inter(20.sp, FontWeight.Bold), color = Welcome.ink)
            Spacer(Modifier.weight(1f))
            Text(
                "3 atividades", style = inter(12.sp, FontWeight.SemiBold), color = Welcome.blue,
                modifier = Modifier.background(Welcome.chipBg, CircleShape).padding(horizontal = 10.dp, vertical = 4.dp),
            )
        }
        Row(Modifier.fillMaxWidth().padding(vertical = 12.dp), horizontalArrangement = Arrangement.SpaceBetween) {
            listOf("DOM" to "29", "SEG" to "30", "TER" to "1", "QUA" to "2", "QUI" to "3", "SEX" to "4", "SÁB" to "5").forEach { (d, n) ->
                val today = n == "30"
                Column(Modifier.width(34.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                    Text(d, style = inter(11.sp, FontWeight.SemiBold), color = if (today) Welcome.blue else Welcome.dayLabel)
                    Spacer(Modifier.height(4.dp))
                    Box(
                        Modifier.size(30.dp).then(if (today) Modifier.background(Welcome.blue, CircleShape) else Modifier),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text(
                            n, style = inter(15.sp, if (today) FontWeight.Bold else FontWeight.Medium),
                            color = if (today) Color.White else Welcome.ink,
                        )
                    }
                }
            }
        }
        AgendaRow(Welcome.red, "Prazo · Contestação", "Vence hoje às 23h59")
        AgendaRow(Welcome.amber, "Audiência de conciliação", "14h30 · 2ª Vara Cível")
        AgendaRow(Welcome.blue, "Reunião com cliente", "17h00 · Escritório")
    }
}

@Composable
private fun AgendaRow(bar: Color, title: String, detail: String) {
    Row(Modifier.fillMaxWidth().padding(top = 8.dp).height(IntrinsicSize.Min)) {
        Box(Modifier.width(4.dp).fillMaxHeight().background(bar, RoundedCornerShape(4.dp)))
        Spacer(Modifier.width(10.dp))
        Column(Modifier.weight(1f).background(Welcome.rowBg, RoundedCornerShape(12.dp)).padding(horizontal = 12.dp, vertical = 9.dp)) {
            Text(title, style = inter(14.sp, FontWeight.SemiBold), color = Welcome.ink, maxLines = 1)
            Spacer(Modifier.height(2.dp))
            Text(detail, style = inter(12.sp), color = Welcome.muted, maxLines = 1)
        }
    }
}

/** Aviso em vidro claro sobre o azul, com o ícone num círculo. */
@Composable
private fun FloatingNote(title: String, detail: String, icon: String, iconTint: Color, iconBg: Color, modifier: Modifier) {
    val shape = RoundedCornerShape(18.dp)
    Row(
        modifier.shadow(16.dp, shape, ambientColor = Welcome.shadow, spotColor = Welcome.shadow)
            .clip(shape).background(Color(0xFF2F86DA)).background(Color.White.copy(alpha = 0.16f))
            .border(1.dp, Color.White.copy(alpha = 0.28f), shape)
            .padding(start = 10.dp, end = 14.dp, top = 10.dp, bottom = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.size(30.dp).background(iconBg, CircleShape), contentAlignment = Alignment.Center) {
            Icon(sfIcon(icon), contentDescription = null, tint = iconTint, modifier = Modifier.size(18.dp))
        }
        Spacer(Modifier.width(10.dp))
        Column {
            Text(title, style = inter(13.sp, FontWeight.SemiBold), color = Color.White, maxLines = 1)
            Text(detail, style = inter(11.sp), color = Color.White.copy(alpha = 0.8f), maxLines = 1)
        }
    }
}
