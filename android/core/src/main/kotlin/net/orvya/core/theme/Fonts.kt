package net.orvya.core.theme

import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import net.orvya.core.R

/**
 * Inter, a fonte do site do Orvya (orvya.net), embutida no app (licença SIL OFL 1.1, em `assets/licenses/inter-OFL.txt`).
 * Usada na tela inicial; o restante do app segue com a fonte do sistema nos tamanhos dos estilos do iOS.
 */
val InterFamily = FontFamily(
    Font(R.font.inter_regular, FontWeight.Normal),
    Font(R.font.inter_medium, FontWeight.Medium),
    Font(R.font.inter_semibold, FontWeight.SemiBold),
    Font(R.font.inter_bold, FontWeight.Bold),
)
