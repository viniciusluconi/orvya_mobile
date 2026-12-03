package net.orvya.core.theme

import androidx.compose.material3.Typography
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp

/**
 * Tipografia do Orvya no Android: a fonte do sistema (no iPhone, a SF Pro) nos tamanhos dos estilos de texto do iOS
 * (tamanho padrão do Dynamic Type), em `sp` para acompanhar o tamanho de fonte do aparelho. É o ponto único da tipografia:
 * as telas pedem o estilo (`Orvya.type.body`) e o peso (`.w(FontWeight.SemiBold)`).
 */
class OrvyaTypography internal constructor() {
    private fun style(size: Int, line: Int, weight: FontWeight = FontWeight.Normal, tracking: Double = 0.0) = TextStyle(
        fontFamily = FontFamily.Default,
        fontSize = size.sp,
        lineHeight = line.sp,
        fontWeight = weight,
        letterSpacing = tracking.em,
    )

    val largeTitle = style(34, 41)
    val title = style(28, 34)
    val title2 = style(22, 28)
    val title3 = style(20, 25)
    val headline = style(17, 22, FontWeight.SemiBold)
    val body = style(17, 22)
    val callout = style(16, 21)
    val subheadline = style(15, 20)
    val footnote = style(13, 18)
    val caption = style(12, 16)
    val caption2 = style(11, 13)

    /** Título das barras do topo (centralizado e em negrito, como o `OrvyaChrome` do iOS). */
    val barTitle = style(18, 22, FontWeight.Bold)

    internal val material = Typography(
        displayLarge = largeTitle, displayMedium = title, displaySmall = title2,
        headlineLarge = title, headlineMedium = title2, headlineSmall = title3,
        titleLarge = title3, titleMedium = headline, titleSmall = subheadline.w(FontWeight.Medium),
        bodyLarge = body, bodyMedium = subheadline, bodySmall = footnote,
        labelLarge = subheadline.w(FontWeight.Medium), labelMedium = footnote, labelSmall = caption,
    )
}

val OrvyaType = OrvyaTypography()

/** O estilo em outro peso: `Orvya.type.body.w(FontWeight.SemiBold)`. */
fun TextStyle.w(weight: FontWeight): TextStyle = copy(fontWeight = weight)

/** Algarismos de largura fixa (contadores, horários). */
fun TextStyle.monospacedDigits(): TextStyle = copy(fontFeatureSettings = "tnum")
