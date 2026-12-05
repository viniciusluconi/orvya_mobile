package net.orvya.core.theme

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.text.selection.LocalTextSelectionColors
import androidx.compose.foundation.text.selection.TextSelectionColors
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp

/**
 * Paleta do Orvya (a mesma do `Theme.swift` do iOS): o azul primário #2781F6 nos botões, nos links e na marca, no tema
 * claro e no escuro (pedido do dono do produto em 05/12/2026, no lugar do Azul Profundo #006ED5), e os neutros do web nas
 * superfícies. Use `Orvya.colors.<token>` nas telas.
 */
@Immutable
data class OrvyaColors(
    val brandPrimary: Color,
    val buttonPrimary: Color,
    val brandNavy: Color,
    val statusSuccess: Color,
    val statusWarning: Color,
    val statusDanger: Color,
    val aiViolet: Color,
    val graphite: Color,
    /** Fundo das telas e das barras: branco (preto no tema escuro). */
    val canvas: Color,
    /** Painéis flutuantes, folhas e toasts. */
    val card: Color,
    /** Superfície suave (o `primary-soft` do web, cinza névoa): campos, cartões de filtro e botões secundários. */
    val soft: Color,
    val blue50: Color,
    /** Dia escolhido na agenda e itens selecionados. */
    val blue100: Color,
    /** Bordas finas. */
    val line: Color,
    /** Divisória de 3 dp entre linhas, itens e seções. */
    val divider: Color,
    /** Texto principal: o cinza escuro `ink` do web (#393939), no lugar do preto. */
    val ink: Color,
    /** Ícones das linhas do menu e dos detalhes. */
    val icon: Color,
    /** Estrela de importante. */
    val gold: Color,
    /** Cinza dos botões desabilitados (o `systemGray5` do iOS). */
    val disabled: Color,
    val disabledText: Color,
    val chatAccent: Color,
    val chatBackground: Color,
    val chatBubbleIn: Color,
    val chatBubbleOut: Color,
    val chatGreen: Color,
    val chatMeta: Color,
    val chatRead: Color,
    val chatSystem: Color,
    val chatSystemText: Color,
    val isDark: Boolean,
)

private fun hex(v: Long) = Color(0xFF000000 or v)

val LightOrvyaColors = OrvyaColors(
    brandPrimary = hex(0x2781F6), buttonPrimary = hex(0x2781F6), brandNavy = hex(0x2B2B2B),
    statusSuccess = hex(0x067D4D), statusWarning = hex(0xA24E00), statusDanger = hex(0xBA3630),
    aiViolet = hex(0x7C3AED), graphite = hex(0x747474),
    canvas = hex(0xFFFFFF), card = hex(0xFFFFFF), soft = hex(0xF3F3F3), blue50 = hex(0xECF4FC), blue100 = hex(0xD9E9F8),
    line = hex(0xE1E1E1), divider = hex(0xF3F3F3), ink = hex(0x393939), icon = hex(0x565656), gold = hex(0xF5B000),
    disabled = hex(0xE5E5EA), disabledText = hex(0x555555),
    chatAccent = hex(0x00A884), chatBackground = hex(0xEFEAE2), chatBubbleIn = hex(0xFFFFFF), chatBubbleOut = hex(0xD9FDD3),
    chatGreen = hex(0x25D366), chatMeta = hex(0x667781), chatRead = hex(0x53BDEB), chatSystem = hex(0xFFF5C4),
    chatSystemText = hex(0x54656F),
    isDark = false,
)

val DarkOrvyaColors = OrvyaColors(
    brandPrimary = hex(0x2781F6), buttonPrimary = hex(0x2781F6), brandNavy = hex(0x2B2B2B),
    statusSuccess = hex(0x4CC38A), statusWarning = hex(0xF0A35E), statusDanger = hex(0xF2827C),
    aiViolet = hex(0xA78BFA), graphite = hex(0xA3A3A3),
    canvas = hex(0x000000), card = hex(0x1C1C1E), soft = hex(0x1C1C1E), blue50 = hex(0x101418), blue100 = hex(0x1E2A37),
    line = hex(0x38383A), divider = hex(0x1C1C1E), ink = hex(0xF3F3F3), icon = hex(0xB4B4B4), gold = hex(0xFFC21A),
    disabled = hex(0x2C2C2E), disabledText = hex(0xAAAAAA),
    chatAccent = hex(0x00A884), chatBackground = hex(0x0B141A), chatBubbleIn = hex(0x1F2C34), chatBubbleOut = hex(0x005C4B),
    chatGreen = hex(0x25D366), chatMeta = hex(0x8696A0), chatRead = hex(0x53BDEB), chatSystem = hex(0x182229),
    chatSystemText = hex(0x8696A0),
    isDark = true,
)

val LocalOrvyaColors = staticCompositionLocalOf { LightOrvyaColors }

/** Acesso aos tokens do tema: `Orvya.colors.ink`, `Orvya.type.body`. */
object Orvya {
    val colors: OrvyaColors
        @Composable @ReadOnlyComposable get() = LocalOrvyaColors.current
    val type: OrvyaTypography
        get() = OrvyaType
}

/** Raios do layout no padrão do Astrea. */
object OrvyaRadius {
    /** Campos preenchidos, botões e selos de data. */
    val control = 10.dp
    /** Cartões de filtro, cartões da agenda e painéis. */
    val card = 16.dp
    /** Cantos de cima das folhas de ações. */
    val sheet = 28.dp
    /** Cantos de cima das folhas de página (registros e formulários). */
    val page = 12.dp
}

/** Margem lateral única do app: o conteúdo de toda tela, folha e lista começa a 16 dp das bordas. */
object OrvyaLayout {
    val margin = 16.dp
    /** Altura mínima de toque. */
    val touch = 44.dp
}

/** Tons de status das listas (em dia, atenção, atrasado) e neutros. */
enum class StatusTone {
    SUCCESS, WARNING, DANGER, INFO, NEUTRAL, AI;

    @Composable
    @ReadOnlyComposable
    fun color(): Color {
        val c = Orvya.colors
        return when (this) {
            SUCCESS -> c.statusSuccess
            WARNING -> c.statusWarning
            DANGER -> c.statusDanger
            INFO -> c.brandPrimary
            NEUTRAL -> c.graphite
            AI -> c.aiViolet
        }
    }
}

/** Tema do app: paleta do Orvya (claro e escuro), tipografia do sistema com os tamanhos do iOS. */
@Composable
fun OrvyaTheme(dark: Boolean = isSystemInDarkTheme(), content: @Composable () -> Unit) {
    val colors = if (dark) DarkOrvyaColors else LightOrvyaColors
    val scheme = if (dark) {
        darkColorScheme(
            primary = colors.brandPrimary, onPrimary = Color.White, secondary = colors.brandPrimary,
            background = colors.canvas, onBackground = colors.ink, surface = colors.canvas, onSurface = colors.ink,
            surfaceVariant = colors.soft, onSurfaceVariant = colors.graphite, surfaceContainer = colors.card,
            surfaceContainerHigh = colors.card, surfaceContainerHighest = colors.soft, surfaceContainerLow = colors.card,
            error = colors.statusDanger, outline = colors.line, outlineVariant = colors.divider,
        )
    } else {
        lightColorScheme(
            primary = colors.brandPrimary, onPrimary = Color.White, secondary = colors.brandPrimary,
            background = colors.canvas, onBackground = colors.ink, surface = colors.canvas, onSurface = colors.ink,
            surfaceVariant = colors.soft, onSurfaceVariant = colors.graphite, surfaceContainer = colors.card,
            surfaceContainerHigh = colors.card, surfaceContainerHighest = colors.soft, surfaceContainerLow = colors.card,
            error = colors.statusDanger, outline = colors.line, outlineVariant = colors.divider,
        )
    }
    MaterialTheme(colorScheme = scheme, typography = OrvyaType.material) {
        CompositionLocalProvider(
            LocalOrvyaColors provides colors,
            LocalContentColor provides colors.ink,
            LocalTextSelectionColors provides TextSelectionColors(colors.brandPrimary, colors.brandPrimary.copy(alpha = 0.3f)),
            content = content,
        )
    }
}
