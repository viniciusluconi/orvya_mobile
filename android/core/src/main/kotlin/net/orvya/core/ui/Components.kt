package net.orvya.core.ui

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.launch
import net.orvya.core.R
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaRadius
import net.orvya.core.theme.StatusTone
import net.orvya.core.theme.w
import net.orvya.kit.ApiError
import net.orvya.kit.initials

/** Proporção do desenho da logo horizontal (viewport do `orvya_logo.xml`). */
private const val ORVYA_LOGO_ASPECT = 777.982544f / 226.514992f

/**
 * Logo horizontal oficial (vetorial, com a versão branca no tema escuro), na altura pedida. A largura acompanha a altura
 * pela proporção do desenho: só com a altura, o `Image` ficaria preso à largura natural do vetor (82 dp) e não cresceria.
 */
@Composable
fun OrvyaLogo(height: Dp = 32.dp, modifier: Modifier = Modifier, tint: androidx.compose.ui.graphics.Color? = null) {
    Image(
        painter = painterResource(R.drawable.orvya_logo),
        contentDescription = "Orvya",
        modifier = modifier.height(height).aspectRatio(ORVYA_LOGO_ASPECT),
        // Sobre fundo escuro fixo (a tela inicial), a logo vai em branco nos dois temas.
        colorFilter = tint?.let { androidx.compose.ui.graphics.ColorFilter.tint(it) },
    )
}

/** Símbolo do Orvya (o "O" com o ponto), usado na abertura. */
@Composable
fun OrvyaSymbol(size: Dp = 64.dp, modifier: Modifier = Modifier) {
    Image(painter = painterResource(R.drawable.orvya_symbol), contentDescription = null, modifier = modifier.size(size))
}

/** Selo de status (contorno no tom, como os badges do app web). */
@Composable
fun StatusBadge(text: String, tone: StatusTone = StatusTone.NEUTRAL, filled: Boolean = false, modifier: Modifier = Modifier) {
    val color = tone.color()
    val shape = RoundedCornerShape(4.dp)
    Text(
        text,
        style = Orvya.type.caption2.w(FontWeight.SemiBold),
        color = if (filled) Color.White else color,
        maxLines = 1,
        overflow = TextOverflow.Ellipsis,
        modifier = modifier
            .then(if (filled) Modifier.background(color, shape) else Modifier.border(1.dp, color.copy(alpha = 0.6f), shape))
            .padding(horizontal = 6.dp, vertical = 2.dp),
    )
}

/** Avatar com iniciais no azul do botão primário. */
@Composable
fun AvatarView(name: String, size: Dp = 32.dp, modifier: Modifier = Modifier) {
    Box(
        modifier.size(size).background(Orvya.colors.buttonPrimary, CircleShape),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            name.initials,
            color = Color.White,
            fontSize = (size.value * 0.4f).sp,
            fontWeight = FontWeight.SemiBold,
            maxLines = 1,
        )
    }
}

/** Contador vermelho dos cartões de filtro e das abas (até 99+). */
@Composable
fun CountBadge(count: Int, modifier: Modifier = Modifier) {
    Box(
        modifier.sizeIn(minWidth = 20.dp, minHeight = 20.dp).background(Orvya.colors.statusDanger, CircleShape)
            .padding(horizontal = 5.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(if (count > 99) "99+" else "$count", style = Orvya.type.caption2.w(FontWeight.SemiBold), color = Color.White)
    }
}

/** Carregando (tela inteira). */
@Composable
fun LoadingStateView(message: String = "Carregando…", modifier: Modifier = Modifier) {
    Column(
        modifier.fillMaxSize().background(Orvya.colors.canvas).testTag("state.loading"),
        verticalArrangement = Arrangement.Center,
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        CircularProgressIndicator(color = Orvya.colors.graphite, strokeWidth = 2.5.dp, modifier = Modifier.size(28.dp))
        Spacer(Modifier.height(12.dp))
        Text(message, style = Orvya.type.subheadline, color = Orvya.colors.graphite)
    }
}

/** Indicador pequeno (dentro de botões e linhas). */
@Composable
fun ProgressSpinner(modifier: Modifier = Modifier, size: Dp = 20.dp, color: Color = Orvya.colors.graphite) {
    CircularProgressIndicator(color = color, strokeWidth = 2.dp, modifier = modifier.size(size))
}

/** Erro com nova tentativa; diferencia falta de conexão, acesso negado e plano. */
@Composable
fun ErrorStateView(error: Throwable, modifier: Modifier = Modifier, retry: (suspend () -> Unit)? = null) {
    val api = error as? ApiError
    val title = when {
        api == null -> "Algo deu errado"
        api.isNetwork -> "Sem conexão"
        api.isPlanLimit -> "Indisponível no seu plano"
        api.isForbidden -> "Acesso negado"
        api.isNotFound -> "Não encontrado"
        else -> "Algo deu errado"
    }
    val icon = when {
        api == null -> "exclamationmark.triangle"
        api.isNetwork -> "wifi.slash"
        api.isForbidden || api.isPlanLimit -> "lock"
        api.isNotFound -> "questionmark.folder"
        else -> "exclamationmark.triangle"
    }
    val message = when {
        api == null -> ApiError.GENERIC_MESSAGE
        api.isNotFound -> "O registro não existe ou você não tem acesso a ele."
        else -> api.userMessage
    }
    val scope = androidx.compose.runtime.rememberCoroutineScope()
    // Nova tentativa em curso: o botão mostra o indicador e não aceita outro toque.
    var retrying by remember { mutableStateOf(false) }
    StateMessageView(title, message, icon, modifier.testTag("state.error")) {
        if (retry != null && api?.isForbidden != true && api?.isNotFound != true) {
            PillButton(
                "Tentar novamente",
                kind = PillKind.SECONDARY,
                loading = retrying,
                modifier = Modifier.widthIn(max = 260.dp).padding(top = 6.dp).testTag("state.retry"),
            ) {
                if (!retrying) {
                    retrying = true
                    scope.launch {
                        try { retry() } finally { retrying = false }
                    }
                }
            }
        }
    }
}

/** Lista vazia. */
@Composable
fun EmptyStateView(title: String, message: String? = null, icon: String = "tray", modifier: Modifier = Modifier) {
    StateMessageView(title, message, icon, modifier.testTag("state.empty"))
}

/** Estado de tela (vazio, erro): ícone num círculo cinza névoa, título em seminegrito e texto em grafite, centralizados. */
@Composable
fun StateMessageView(
    title: String,
    message: String?,
    icon: String,
    modifier: Modifier = Modifier,
    actions: @Composable ColumnScope.() -> Unit = {},
) {
    StateMessageView(title, message, sfIcon(icon), modifier, actions)
}

@Composable
fun StateMessageView(
    title: String,
    message: String?,
    icon: ImageVector,
    modifier: Modifier = Modifier,
    actions: @Composable ColumnScope.() -> Unit = {},
) {
    Column(
        modifier.fillMaxSize().padding(horizontal = 32.dp, vertical = 40.dp),
        verticalArrangement = Arrangement.Center,
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Box(Modifier.size(64.dp).background(Orvya.colors.soft, CircleShape), contentAlignment = Alignment.Center) {
            Icon(icon, contentDescription = null, tint = Orvya.colors.icon, modifier = Modifier.size(28.dp))
        }
        Spacer(Modifier.height(16.dp))
        Text(
            title,
            style = Orvya.type.title3.w(FontWeight.SemiBold),
            color = Orvya.colors.ink,
            textAlign = TextAlign.Center,
            modifier = Modifier.semantics { heading() },
        )
        if (!message.isNullOrEmpty()) {
            Spacer(Modifier.height(12.dp))
            Text(message, style = Orvya.type.subheadline, color = Orvya.colors.graphite, textAlign = TextAlign.Center)
        }
        Spacer(Modifier.height(12.dp))
        actions()
    }
}

/** Faixa de aviso (somente leitura, impersonação, teste grátis). */
@Composable
fun BannerView(text: String, tone: StatusTone = StatusTone.WARNING, icon: String = "exclamationmark", modifier: Modifier = Modifier) {
    val color = tone.color()
    Row(
        modifier.fillMaxWidth().background(color.copy(alpha = 0.1f), RoundedCornerShape(OrvyaRadius.control)).padding(12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(sfIcon(icon), contentDescription = null, tint = color, modifier = Modifier.size(18.dp))
        Spacer(Modifier.width(8.dp))
        Text(text, style = Orvya.type.footnote, color = color)
    }
}

/** Mensagem de erro de campo (validação do servidor). */
@Composable
fun FieldErrorText(message: String?, modifier: Modifier = Modifier) {
    if (message != null) Text(message, style = Orvya.type.footnote, color = Orvya.colors.statusDanger, modifier = modifier)
}

/** Linha "rótulo: valor" dos detalhes (o `InfoRow` do iOS); some quando o valor está vazio. */
@Composable
fun InfoRow(label: String, value: String?, icon: String? = null, modifier: Modifier = Modifier) {
    if (value.isNullOrEmpty()) return
    LabeledRow(label, value, icon = icon, modifier = modifier)
}

/** Rótulo das linhas de configuração e de conta: ícone regular em cinza escuro e o texto. */
@Composable
fun SettingsLabel(title: String, icon: String, modifier: Modifier = Modifier, tint: Color = Orvya.colors.icon) {
    Row(modifier, verticalAlignment = Alignment.CenterVertically) {
        Icon(sfIcon(icon), contentDescription = null, tint = tint, modifier = Modifier.size(22.dp))
        Spacer(Modifier.width(16.dp))
        Text(title, style = Orvya.type.body, color = Orvya.colors.ink)
    }
}

/** Ícone num círculo cinza névoa (cabeçalho de cartões e linhas). */
@Composable
fun IconCircle(icon: String, size: Dp = 36.dp, tint: Color = Orvya.colors.icon, background: Color = Orvya.colors.soft) {
    Box(Modifier.size(size).background(background, CircleShape), contentAlignment = Alignment.Center) {
        Icon(sfIcon(icon), contentDescription = null, tint = tint, modifier = Modifier.size(size * 0.5f))
    }
}

/** Caixa com contorno fino e cantos de cartão. */
@Composable
fun OutlinedCard(modifier: Modifier = Modifier, content: @Composable ColumnScope.() -> Unit) {
    Column(
        modifier.fillMaxWidth()
            .border(BorderStroke(1.dp, Orvya.colors.line), RoundedCornerShape(OrvyaRadius.card))
            .padding(16.dp),
        content = content,
    )
}

/** Cartão preenchido em cinza névoa (resumos, indicadores). */
@Composable
fun SoftCard(modifier: Modifier = Modifier, padding: Dp = 16.dp, content: @Composable ColumnScope.() -> Unit) {
    Column(
        modifier.fillMaxWidth().background(Orvya.colors.soft, RoundedCornerShape(OrvyaRadius.card)).padding(padding),
        content = content,
    )
}

/** Cabeçalho de acessibilidade para um texto. */
fun Modifier.a11yHeading(): Modifier = semantics { heading() }

/** Descrição de acessibilidade. */
fun Modifier.a11yLabel(label: String): Modifier = semantics { contentDescription = label }
