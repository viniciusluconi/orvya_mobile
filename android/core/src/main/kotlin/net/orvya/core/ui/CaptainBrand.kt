package net.orvya.core.ui

import android.provider.Settings
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.LinearGradientShader
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.Shader
import androidx.compose.ui.graphics.ShaderBrush
import androidx.compose.ui.graphics.TileMode
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.graphics.vector.PathParser
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.StatusTone
import net.orvya.core.theme.w
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.sin

/*
 * Marca, nome e emblema do Captain, iguais aos do app web (orvya: frontend/apps/web/src/modules/captain/icons.tsx e
 * src/styles/captain.css; cores de packages/tokens, identity.captain-*): o glifo do Captain (a cabeça com os dois olhos,
 * grade 556 × 556), o nome "Captain" em degradê e o emblema animado da conversa vazia e da resposta em andamento.
 */

/** O glifo do Captain na grade 556 × 556. */
object CaptainGlyph {
    const val GRID = 556f
    internal const val HEAD = "M412.222 109.961C317.808 96.6217 240.845 96.0953 144.309 109.902C119.908 113.392 103.762 115.751 91.4521 119.354C80.0374 122.694 73.5457 126.678 68.1762 132.687C57.0576 145.13 55.592 159.204 54.0765 208.287C52.587 256.526 55.5372 299.759 61.1249 348.403C64.1025 374.324 66.1515 391.817 69.4229 405.117C72.526 417.732 76.2792 424.515 81.4954 429.708C86.7533 434.942 93.4917 438.633 105.859 441.629C118.94 444.797 136.104 446.713 161.613 449.5C244.114 458.514 305.869 458.469 388.677 449.548C414.495 446.767 431.939 444.849 445.216 441.702C457.83 438.712 464.612 435.047 469.797 429.962C474.873 424.985 478.752 418.118 482.116 404.874C485.626 391.056 488.014 372.772 491.47 345.913C497.636 297.99 502.076 255.903 502.248 209.798C502.433 160.503 501.426 146.477 490.181 133.468C484.75 127.185 478.148 123.053 466.473 119.612C453.865 115.897 437.283 113.502 412.222 109.961ZM138.414 68.5711C238.977 54.1882 319.888 54.7514 418.047 68.6199L419.483 68.8227C442.724 72.1054 462.359 74.8786 478.244 79.5601C495.387 84.6124 509.724 92.2821 521.706 106.145C544.308 132.295 544.161 163.321 543.965 204.542C543.956 206.327 543.948 208.131 543.941 209.954C543.758 258.703 539.048 302.844 532.821 351.247L532.656 352.528C529.407 377.787 526.729 398.602 522.522 415.166C518.098 432.584 511.485 447.517 498.968 459.792C486.56 471.959 471.897 478.282 454.819 482.33C438.691 486.153 418.624 488.314 394.436 490.919L393.136 491.059C307.385 500.297 242.618 500.349 157.091 491.004L155.772 490.86C131.921 488.255 112.062 486.086 96.056 482.209C79.0408 478.087 64.4759 471.637 52.1005 459.316C39.6835 446.955 33.1618 432.265 28.94 415.102C24.9582 398.915 22.6435 378.759 19.8561 354.488L19.7052 353.174C13.9746 303.287 10.8315 257.908 12.4035 206.997C12.4606 205.15 12.5151 203.323 12.5691 201.516C13.7911 160.603 14.7077 129.914 37.1055 104.847C48.989 91.5477 63.035 84.1731 79.7563 79.2794C95.2643 74.7408 114.386 72.0068 137.018 68.7707C137.482 68.7044 137.948 68.6379 138.414 68.5711Z"
    internal const val EYE_LEFT = "M150.485 213.282C150.485 200.856 160.559 190.782 172.985 190.782C185.411 190.782 195.485 200.856 195.485 213.282V265.282C195.485 277.709 185.411 287.782 172.985 287.782C160.559 287.782 150.485 277.709 150.485 265.282V213.282Z"
    internal const val EYE_RIGHT = "M222.485 213.282C222.485 200.856 232.559 190.782 244.985 190.782C257.411 190.782 267.485 200.856 267.485 213.282V265.282C267.485 277.709 257.411 287.782 244.985 287.782C232.559 287.782 222.485 277.709 222.485 265.282V213.282Z"

    /** Pivôs da piscada (50% da largura e 60% da altura de cada olho, como no CSS). */
    internal val leftEyePivot = Offset(172.985f, 190.782f + 0.6f * 97f)
    internal val rightEyePivot = Offset(244.985f, 190.782f + 0.6f * 97f)

    internal fun path(d: String): Path = PathParser().parsePathString(d).toPath()

    /** Cabeça (anel, par-ímpar) e olhos num caminho só: os olhos ficam dentro do vão da cabeça, então par-ímpar os preenche. */
    internal fun whole(): Path = Path().apply {
        addPath(path(EYE_LEFT))
        addPath(path(EYE_RIGHT))
        addPath(path(HEAD))
        fillType = PathFillType.EvenOdd
    }
}

/**
 * Cores do Captain (tokens identity.captain-*) e o "roxo do Captain" do chat (o `.captain-chat` do web, desde o 2.6.0:
 * índigo no lugar do azul do app nos botões, links, foco e pílulas), mais o bloco de fundo roxo suave das análises.
 */
object CaptainColors {
    val c50 = Color(0xFFEEF2FF)
    val c100 = Color(0xFFE0E7FF)
    val c200 = Color(0xFFC7D2FE)
    val c300 = Color(0xFFA5B4FC)
    val c400 = Color(0xFF818CF8)
    val c500 = Color(0xFF6366F1)
    val c600 = Color(0xFF4F46E5)
    val c700 = Color(0xFF4338CA)
    val violet = Color(0xFF8B5CF6)
    val violetDark = Color(0xFFA78BFA)

    /** Fundo do bloco do Captain no escuro: o 500 a 16% sobre o cartão (#1C1C1E). */
    private val softDark = Color(0xFF272840)

    /** Borda do bloco do Captain no escuro (o `--captain-line` do web). */
    private val lineDark = Color(0xFF4F5377)

    /**
     * A cor da marca e o roxo do Captain em texto, ícones e links (`.captain-mark`, o `--captain-accent` e o `--primary` do
     * `.captain-chat`): 600 no claro, 300 no escuro.
     */
    @Composable
    @ReadOnlyComposable
    fun accent(): Color = if (Orvya.colors.isDark) c300 else c600

    /** Fundo dos botões no roxo do Captain (enviar, "Conferir e salvar"): 600 no claro, 500 no escuro, com texto branco. */
    @Composable
    @ReadOnlyComposable
    fun button(): Color = if (Orvya.colors.isDark) c500 else c600

    /** Texto das pílulas do Captain (o `--captain-ink`): 700 no claro, 200 no escuro. */
    @Composable
    @ReadOnlyComposable
    fun ink(): Color = if (Orvya.colors.isDark) c200 else c700

    /** Fundo roxo suave do bloco do Captain e das pílulas (o `--captain-soft`): 50 no claro, #272840 no escuro. */
    @Composable
    @ReadOnlyComposable
    fun soft(): Color = if (Orvya.colors.isDark) softDark else c50

    /** Borda do bloco do Captain, do cartão de progresso e das pílulas (o `--captain-line`): 200 no claro, #4F5377 no escuro. */
    @Composable
    @ReadOnlyComposable
    fun line(): Color = if (Orvya.colors.isDark) lineDark else c200

    /** As cores do degradê do emblema (`--captain-grad-from/to`): 600 → violeta no claro, 400 → violeta claro no escuro. */
    @Composable
    @ReadOnlyComposable
    fun gradient(): Pair<Color, Color> = if (Orvya.colors.isDark) c400 to violetDark else c600 to violet
}

/** Marca do Captain, parada, numa cor só (`CaptainMark` do web). */
@Composable
fun CaptainMark(size: Dp = 14.dp, modifier: Modifier = Modifier, color: Color = CaptainColors.accent()) {
    val glyph = remember { CaptainGlyph.whole() }
    Canvas(modifier.size(size).clearAndSetSemantics {}) {
        scale(this.size.minDimension / CaptainGlyph.GRID, pivot = Offset.Zero) { drawPath(glyph, color) }
    }
}

/**
 * Emblema do Captain parado: o glifo no degradê do emblema (600 → violeta no claro; 400 → violeta claro no escuro), sem
 * animação. É o botão do Captain na barra de baixo, sempre roxo (não muda com a aba escolhida).
 */
@Composable
fun CaptainEmblemMark(size: Dp = 26.dp, modifier: Modifier = Modifier) {
    val (from, to) = CaptainColors.gradient()
    val glyph = remember { CaptainGlyph.whole() }
    Canvas(modifier.size(size).clearAndSetSemantics {}) {
        val fill = Brush.linearGradient(listOf(from, to), start = Offset.Zero, end = Offset(CaptainGlyph.GRID, CaptainGlyph.GRID))
        scale(this.size.minDimension / CaptainGlyph.GRID, pivot = Offset.Zero) { drawPath(glyph, fill) }
    }
}

/** Cantos e respiro do bloco do Captain. */
private val CaptainBlockShape = RoundedCornerShape(14.dp)

/**
 * Bloco do Captain com fundo roxo suave (análises da publicação, resumo do processo): fundo `CaptainColors.soft()`, borda
 * `CaptainColors.line()`, cantos de 14 dp e 14 dp de respiro. Com `header`, em cima a marca e o nome "Captain" em degradê
 * e, à direita, `caption` (a data, "Triagem automática") em cinza.
 */
@Composable
fun CaptainBlock(
    modifier: Modifier = Modifier,
    header: Boolean = true,
    caption: String? = null,
    spacing: Dp = 10.dp,
    content: @Composable ColumnScope.() -> Unit,
) {
    Column(
        modifier.fillMaxWidth().clip(CaptainBlockShape).background(CaptainColors.soft(), CaptainBlockShape)
            .border(1.dp, CaptainColors.line(), CaptainBlockShape).padding(14.dp),
        verticalArrangement = Arrangement.spacedBy(spacing),
    ) {
        if (header) CaptainBlockHeader(caption)
        content()
    }
}

/** Cabeçalho do bloco do Captain: a marca, "Captain" em degradê e, à direita, a legenda em cinza. */
@Composable
fun CaptainBlockHeader(caption: String? = null, modifier: Modifier = Modifier) {
    Row(modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        CaptainMark(16.dp)
        Spacer(Modifier.width(6.dp))
        CaptainWordmark("Captain", Orvya.type.subheadline)
        if (caption != null) {
            Spacer(Modifier.weight(1f))
            Spacer(Modifier.width(8.dp))
            Text(caption, style = Orvya.type.caption, color = Orvya.colors.graphite, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
    }
}

/**
 * Pílula compacta do Captain dentro do bloco roxo ("Perguntar ao Captain", "Explicar ao cliente", "Adicionar prazo"): fundo
 * do cartão (branco no claro), borda roxa clara e texto no roxo do Captain, com 36 dp de altura (44 de toque na linha).
 */
@Composable
fun CaptainPillButton(
    title: String,
    modifier: Modifier = Modifier,
    icon: String? = null,
    enabled: Boolean = true,
    onClick: () -> Unit,
) {
    val c = Orvya.colors
    val tint = if (enabled) CaptainColors.accent() else c.graphite
    Row(
        modifier.heightIn(min = 36.dp).clip(CircleShape).background(c.card, CircleShape).border(1.dp, CaptainColors.line(), CircleShape)
            .pressDim(enabled, onClick = onClick).padding(horizontal = 14.dp),
        horizontalArrangement = Arrangement.Center,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (icon != null) {
            androidx.compose.material3.Icon(sfIcon(icon), contentDescription = null, tint = tint, modifier = Modifier.size(16.dp))
            Spacer(Modifier.width(6.dp))
        }
        Text(title, style = Orvya.type.subheadline.w(FontWeight.Medium), color = tint, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

/** Degradê linear com o ângulo do CSS (0° para cima, sentido horário), com a linha do degradê do tamanho que o CSS usa. */
private class CssLinearGradient(private val degrees: Float, private val colors: List<Color>, private val stops: List<Float>) : ShaderBrush() {
    override fun createShader(size: Size): Shader {
        val a = Math.toRadians(degrees.toDouble())
        val dx = sin(a).toFloat()
        val dy = (-cos(a)).toFloat()
        val half = (abs(size.width * dx) + abs(size.height * dy)) / 2f
        val c = Offset(size.width / 2f, size.height / 2f)
        return LinearGradientShader(c - Offset(dx * half, dy * half), c + Offset(dx * half, dy * half), colors, stops)
    }

    override fun equals(other: Any?) = other is CssLinearGradient && other.degrees == degrees && other.colors == colors && other.stops == stops
    override fun hashCode() = (degrees.hashCode() * 31 + colors.hashCode()) * 31 + stops.hashCode()
}

/** O degradê do nome "Captain" (`.captain-text`): 100°, 700 → 500 (60%) → 400; no escuro, 200 → 300 (60%) → 400. */
@Composable
@ReadOnlyComposable
fun captainTextBrush(): Brush = if (Orvya.colors.isDark) {
    CssLinearGradient(100f, listOf(CaptainColors.c200, CaptainColors.c300, CaptainColors.c400), listOf(0f, 0.6f, 1f))
} else {
    CssLinearGradient(100f, listOf(CaptainColors.c700, CaptainColors.c500, CaptainColors.c400), listOf(0f, 0.6f, 1f))
}

/** O nome "Captain" em degradê, seminegrito (`.captain-text`). */
@Composable
fun CaptainWordmark(text: String = "Captain", style: TextStyle = Orvya.type.body, modifier: Modifier = Modifier) {
    Text(text, modifier = modifier, style = style.merge(TextStyle(brush = captainTextBrush(), fontWeight = FontWeight.SemiBold)), maxLines = 1)
}

/** Logotipo do Captain: a marca, o nome em degradê e, no título do chat, o selo "Beta" (como no cabeçalho da página do web). */
@Composable
fun CaptainLogo(
    modifier: Modifier = Modifier,
    markSize: Dp = 18.dp,
    style: TextStyle = Orvya.type.body,
    text: String = "Captain",
    beta: Boolean = false,
) {
    Row(modifier, verticalAlignment = Alignment.CenterVertically) {
        CaptainMark(markSize)
        Spacer(Modifier.width(8.dp))
        CaptainWordmark(text, style)
        if (beta) {
            Spacer(Modifier.width(8.dp))
            StatusBadge("Beta", StatusTone.INFO)
        }
    }
}

private val CssEase = CubicBezierEasing(0.42f, 0f, 0.58f, 1f)

/** Valor de uma animação por quadros-chave do CSS (posições de 0 a 1), com ease-in-out entre um quadro e o seguinte. */
private fun keyframes(p: Float, frames: List<Pair<Float, Float>>, ease: Boolean = true): Float {
    if (p <= frames.first().first) return frames.first().second
    for (i in 1 until frames.size) {
        val (t1, v1) = frames[i]
        val (t0, v0) = frames[i - 1]
        if (p <= t1) {
            val f = if (t1 == t0) 1f else (p - t0) / (t1 - t0)
            return v0 + (v1 - v0) * (if (ease) CssEase.transform(f) else f)
        }
    }
    return frames.last().second
}

private val Pulse = listOf(0f to 1f, 0.10f to 1.07f, 0.36f to 1.07f, 0.50f to 1f, 1f to 1f)
private val TraceOpacity = listOf(0f to 0f, 0.02f to 1f, 0.40f to 1f, 0.44f to 0f, 1f to 0f)
private const val CLOSED = 0.12f
private val Blink = listOf(
    0f to 1f, 0.20667f to 1f, 0.21133f to CLOSED, 0.214f to CLOSED, 0.22067f to 1f,
    0.54667f to 1f, 0.55133f to CLOSED, 0.554f to CLOSED, 0.56067f to 1f,
    0.57f to 1f, 0.57467f to CLOSED, 0.57733f to CLOSED, 0.584f to 1f,
    0.90667f to 1f, 0.91133f to CLOSED, 0.914f to CLOSED, 0.92067f to 1f, 1f to 1f,
)

/** Animações do sistema desligadas (Opções do desenvolvedor ou "Remover animações" da acessibilidade). */
@Composable
fun rememberAnimationsOff(): Boolean {
    val context = LocalContext.current
    return remember(context) {
        runCatching { Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f }.getOrDefault(false)
    }
}

/**
 * Texto com o brilho passando (o `Shimmer` do AI Elements no chat do web): a cor do texto e uma faixa clara que corre da
 * esquerda para a direita a cada 1,4 s ("Pensando…", a consulta em andamento). Com as animações do sistema desligadas, só a
 * cor, parada.
 */
@Composable
fun ShimmerText(
    text: String,
    modifier: Modifier = Modifier,
    style: TextStyle = Orvya.type.footnote,
    color: Color = Orvya.colors.graphite,
) {
    if (rememberAnimationsOff()) {
        Text(text, modifier, style = style, color = color, maxLines = 1, overflow = TextOverflow.Ellipsis)
        return
    }
    val highlight = lerp(color, Orvya.colors.canvas, 0.75f)
    val x by rememberInfiniteTransition(label = "shimmer").animateFloat(
        initialValue = 0f,
        targetValue = 1f,
        animationSpec = infiniteRepeatable(tween(1_400, easing = LinearEasing), RepeatMode.Restart),
        label = "shimmer-x",
    )
    var width by remember { mutableIntStateOf(0) }
    val w = width.toFloat().coerceAtLeast(1f)
    val band = (w * 0.5f).coerceAtLeast(24f)
    val from = -band + (w + band) * x
    val brush = Brush.linearGradient(
        0f to color, 0.5f to highlight, 1f to color,
        start = Offset(from, 0f),
        end = Offset(from + band, 0f),
        tileMode = TileMode.Clamp,
    )
    Text(
        text,
        modifier.onSizeChanged { width = it.width },
        style = style.merge(TextStyle(brush = brush)),
        maxLines = 1,
        overflow = TextOverflow.Ellipsis,
    )
}

/**
 * Emblema do Captain (`CaptainEmblem` do web): a marca em degradê azul → roxo e, a cada 5 s, o efeito do Captain, tudo
 * começando junto: o rastro dá duas voltas por fora da cabeça (0–44%), o emblema pulsa (cresce 7% e volta até 50%) e uma
 * faixa de luz atravessa a marca (28–46%); os olhos piscam num ciclo de 15 s. `working` (enquanto o Captain responde): o
 * efeito se repete a cada 2 s. Com as animações do sistema desligadas, só o degradê, parado.
 */
@Composable
fun CaptainEmblem(size: Dp = 56.dp, modifier: Modifier = Modifier, working: Boolean = false) {
    val (from, to) = CaptainColors.gradient()
    val glyph = remember { CaptainGlyph.whole() }
    val head = remember { CaptainGlyph.path(CaptainGlyph.HEAD).apply { fillType = PathFillType.EvenOdd } }
    val eyeLeft = remember { CaptainGlyph.path(CaptainGlyph.EYE_LEFT) }
    val eyeRight = remember { CaptainGlyph.path(CaptainGlyph.EYE_RIGHT) }
    val still = rememberAnimationsOff()
    // Um relógio só para tudo ficar em sincronia: 30 s é múltiplo do efeito (5 s ou 2 s) e da piscada (15 s).
    val clock = if (still) {
        null
    } else {
        rememberInfiniteTransition(label = "captain-emblem").animateFloat(
            initialValue = 0f,
            targetValue = 30_000f,
            animationSpec = infiniteRepeatable(tween(30_000, easing = LinearEasing), RepeatMode.Restart),
            label = "captain-emblem-clock",
        )
    }
    Canvas(modifier.size(size).clearAndSetSemantics {}) {
        val ms = clock?.value ?: 0f
        val period = if (working) 2_000f else 5_000f
        val p = if (still) 1f else (ms % period) / period
        val blink = if (still) 0f else (ms % 15_000f) / 15_000f
        val fill = Brush.linearGradient(listOf(from, to), start = Offset.Zero, end = Offset(CaptainGlyph.GRID, CaptainGlyph.GRID))
        val unit = this.size.minDimension / CaptainGlyph.GRID
        if (!still) drawTrace(p, ms, from, to)
        val pulse = if (still) 1f else keyframes(p, Pulse)
        withTransform({ scale(pulse, pulse, center); scale(unit, unit, Offset.Zero) }) {
            drawPath(head, fill)
            val eye = keyframes(blink, Blink)
            withTransform({ scale(1f, eye, CaptainGlyph.leftEyePivot) }) { drawPath(eyeLeft, fill) }
            withTransform({ scale(1f, eye, CaptainGlyph.rightEyePivot) }) { drawPath(eyeRight, fill) }
            if (!still && p in 0.28f..0.46f) {
                val left = -CaptainGlyph.GRID + (p - 0.28f) / 0.18f * 2f * CaptainGlyph.GRID
                val white = Color.White
                val band = Brush.linearGradient(
                    0f to white.copy(alpha = 0f), 0.3f to white.copy(alpha = 0f), 0.5f to white.copy(alpha = 0.5f),
                    0.7f to white.copy(alpha = 0f), 1f to white.copy(alpha = 0f),
                    start = Offset(left, 0f), end = Offset(left + CaptainGlyph.GRID, 0.35f * CaptainGlyph.GRID),
                )
                clipPath(glyph) { drawRect(band, topLeft = Offset(left, 0f), size = Size(CaptainGlyph.GRID, CaptainGlyph.GRID)) }
            }
        }
    }
}

/**
 * O rastro em volta da cabeça (o `::after` do emblema): anel de 1,5 dp com 3 dp de folga, cantos de 30% × 34%, num
 * degradê cônico que gira 720° entre 0 e 44% do efeito.
 */
private fun DrawScope.drawTrace(p: Float, ms: Float, from: Color, to: Color) {
    val alpha = keyframes(p, TraceOpacity, ease = false)
    if (alpha <= 0f) return
    val s = size.minDimension
    val gap = 3.dp.toPx()
    val ring = 1.5.dp.toPx()
    val left = 0.022f * s - gap
    val top = 0.099f * s - gap
    val right = s - (0.022f * s - gap)
    val bottom = s - (0.104f * s - gap)
    val w = right - left
    val h = bottom - top
    val angle = 720f * (p.coerceAtMost(0.44f) / 0.44f)
    val c = Offset(left + w / 2f, top + h / 2f)
    val shader = android.graphics.SweepGradient(
        c.x, c.y,
        intArrayOf(from.copy(alpha = 0f).toArgb(), from.copy(alpha = 0f).toArgb(), from.toArgb(), to.toArgb(), to.copy(alpha = 0f).toArgb()),
        floatArrayOf(0f, 0.62f, 0.8f, 0.97f, 1f),
    ).apply {
        // O cônico do CSS começa no alto (0°) e gira no sentido horário; o do Android começa à direita.
        setLocalMatrix(android.graphics.Matrix().apply { setRotate(angle - 90f, c.x, c.y) })
    }
    drawRoundRect(
        brush = ShaderBrush(shader),
        topLeft = Offset(left + ring / 2f, top + ring / 2f),
        size = Size(w - ring, h - ring),
        cornerRadius = CornerRadius(0.30f * w, 0.34f * h),
        style = Stroke(ring),
        alpha = alpha,
    )
}
