package net.orvya.feature.matters

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import net.orvya.core.captain.CaptainAccess
import net.orvya.core.captain.rememberCaptainStatus
import net.orvya.core.files.shareText
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.TopBarIconButton
import net.orvya.core.session.LocalSession
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.StatusTone
import net.orvya.core.theme.w
import net.orvya.core.ui.BannerView
import net.orvya.core.ui.CaptainBlock
import net.orvya.core.ui.ScrollPage
import net.orvya.kit.BR
import net.orvya.kit.CaptainCreditsFormat
import net.orvya.kit.CaptainErrors
import net.orvya.kit.CaptainMatterSummary
import net.orvya.kit.CaptainService
import net.orvya.kit.nilIfBlank
import net.orvya.kit.parseLocalDate

/**
 * "Resumir processo" do Captain (`POST /captain/tasks/matters/{id}`): resposta única, sem streaming. Usa créditos do
 * Captain do mês, por isso pede o toque em "Resumir" antes; o resultado pode ser compartilhado (WhatsApp, e-mail) pelo
 * sistema. Cada parte do resumo fica num bloco roxo suave do Captain (Situação atual, Resumo, Linha do tempo, Próximos
 * passos, Pontos de atenção), com o cabeçalho do Captain no primeiro. Sem créditos no mês, o motivo e o botão travado.
 */
@Composable
internal fun MatterCaptainSummaryView(matterId: String, title: String) {
    val session = LocalSession.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val status = rememberCaptainStatus()
    var summary by remember { mutableStateOf<CaptainMatterSummary?>(null) }
    var running by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    // Sem a situação lida, o pedido segue (o servidor diz o motivo, se recusar).
    val canRun = status?.canRun("matters") != false

    fun run() {
        scope.launch {
            running = true
            error = null
            try {
                summary = CaptainService(session.client).summarizeMatter(matterId)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Throwable) {
                error = CaptainErrors.message(e)
            } finally {
                running = false
                // Os créditos do mês mudaram (ou acabaram).
                CaptainAccess.refresh(session)
            }
        }
    }

    val s = summary
    OrvyaScreen(
        title = "Resumo do processo",
        actions = {
            if (s != null) TopBarIconButton("square.and.arrow.up", "Compartilhar resumo") { shareText(context, s.asText(title), "Compartilhar resumo") }
        },
        bottomBar = if (s == null) ({
            BottomAction("Resumir processo", enabled = canRun, loading = running, testTag = "matters.captain.resumir") { run() }
        }) else null,
    ) {
        ScrollPage(Modifier.testTag("matters.captain.resumo"), spacing = 12.dp) {
            Text(title, style = Orvya.type.headline, color = Orvya.colors.ink)
            if (s == null) {
                CaptainBlock {
                    Text(
                        "O Captain lê o cadastro, os andamentos e as publicações do processo e entrega a situação atual, a linha do tempo, os próximos passos e os pontos de atenção. Usa créditos do Captain do mês.",
                        style = Orvya.type.subheadline,
                        color = Orvya.colors.ink,
                    )
                }
                if (!canRun) {
                    BannerView(
                        status?.reason ?: if (status?.blocked == true) CaptainCreditsFormat.BLOCKED else "O Captain está indisponível no momento. Tente mais tarde.",
                        tone = if (status?.blocked == true) StatusTone.DANGER else StatusTone.WARNING,
                        icon = if (status?.blocked == true) "bolt" else "exclamationmark",
                    )
                }
            }
            error?.let { BannerView(it, icon = "exclamationmark") }
            if (s != null) {
                val r = s.result
                // As partes do resumo, cada uma com as suas linhas.
                val parts = buildList {
                    r.current.nilIfBlank?.let { add("Situação atual" to listOf(it)) }
                    r.summary.nilIfBlank?.let { add("Resumo" to listOf(it)) }
                    if (r.timeline.isNotEmpty()) {
                        add("Linha do tempo" to r.timeline.map { t -> listOfNotNull(parseLocalDate(t.date)?.let { BR.date(it) }, t.event).joinToString(" · ") })
                    }
                    if (r.nextSteps.isNotEmpty()) add("Próximos passos" to r.nextSteps.map { "• $it" })
                    if (r.attention.isNotEmpty()) add("Pontos de atenção" to r.attention.map { "• $it" })
                }
                parts.forEachIndexed { i, (name, lines) -> Block(name, header = i == 0) { lines.forEach { Paragraph(it) } } }
                s.notes.forEach { Text(it, style = Orvya.type.footnote, color = Orvya.colors.graphite) }
                Text("Resumo feito pelo Captain. Confira no processo antes de usar.", style = Orvya.type.footnote, color = Orvya.colors.graphite)
            }
        }
    }
}

/** Uma parte do resumo num bloco roxo suave do Captain: o nome da parte em cinza e o texto (selecionável). */
@Composable
private fun Block(title: String, header: Boolean, content: @Composable () -> Unit) {
    CaptainBlock(header = header, spacing = 8.dp) {
        Text(title, style = Orvya.type.footnote.w(FontWeight.Medium), color = Orvya.colors.graphite)
        SelectionContainer { Column(verticalArrangement = Arrangement.spacedBy(4.dp)) { content() } }
    }
}

@Composable
private fun Paragraph(text: String) = Text(text, style = Orvya.type.subheadline, color = Orvya.colors.ink)

/** Texto para compartilhar (sem markdown, pronto para o WhatsApp ou e-mail). */
internal fun CaptainMatterSummary.asText(title: String): String = buildString {
    appendLine(title)
    val r = result
    r.current.nilIfBlank?.let { appendLine(); appendLine("Situação atual: $it") }
    r.summary.nilIfBlank?.let { appendLine(); appendLine(it) }
    if (r.timeline.isNotEmpty()) {
        appendLine(); appendLine("Linha do tempo:")
        r.timeline.forEach { t -> appendLine("- " + listOfNotNull(parseLocalDate(t.date)?.let { BR.date(it) }, t.event).joinToString(": ")) }
    }
    if (r.nextSteps.isNotEmpty()) { appendLine(); appendLine("Próximos passos:"); r.nextSteps.forEach { appendLine("- $it") } }
    if (r.attention.isNotEmpty()) { appendLine(); appendLine("Pontos de atenção:"); r.attention.forEach { appendLine("- $it") } }
}.trim()
