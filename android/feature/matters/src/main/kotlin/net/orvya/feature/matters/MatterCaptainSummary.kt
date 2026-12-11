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
import net.orvya.core.files.shareText
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.TopBarIconButton
import net.orvya.core.session.LocalSession
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.w
import net.orvya.core.ui.BannerView
import net.orvya.core.ui.ScrollPage
import net.orvya.kit.BR
import net.orvya.kit.CaptainErrors
import net.orvya.kit.CaptainMatterSummary
import net.orvya.kit.CaptainService
import net.orvya.kit.nilIfBlank
import net.orvya.kit.parseLocalDate

/**
 * "Resumir processo" do Captain (`POST /captain/tasks/matters/{id}`): resposta única, sem streaming. Gasta uma resposta do
 * mês, por isso pede o toque em "Resumir" antes; o resultado pode ser compartilhado (WhatsApp, e-mail) pelo sistema.
 */
@Composable
internal fun MatterCaptainSummaryView(matterId: String, title: String) {
    val session = LocalSession.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var summary by remember { mutableStateOf<CaptainMatterSummary?>(null) }
    var running by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }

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
            BottomAction("Resumir processo", loading = running, testTag = "matters.captain.resumir") { run() }
        }) else null,
    ) {
        ScrollPage(Modifier.testTag("matters.captain.resumo")) {
            // O cabeçalho dos cartões do Captain no web: a marca e o nome em degradê.
            net.orvya.core.ui.CaptainLogo(markSize = 18.dp, style = Orvya.type.subheadline)
            Text(title, style = Orvya.type.headline, color = Orvya.colors.ink)
            if (s == null) {
                Text(
                    "O Captain lê o cadastro, os andamentos e as publicações do processo e entrega a situação atual, a linha do tempo, os próximos passos e os pontos de atenção. Usa 1 resposta do Captain do mês.",
                    style = Orvya.type.body,
                    color = Orvya.colors.graphite,
                )
            }
            error?.let { BannerView(it, icon = "exclamationmark") }
            if (s != null) {
                val r = s.result
                r.current.nilIfBlank?.let { Block("Situação atual") { Paragraph(it) } }
                r.summary.nilIfBlank?.let { Block("Resumo") { Paragraph(it) } }
                if (r.timeline.isNotEmpty()) Block("Linha do tempo") {
                    r.timeline.forEach { t -> Paragraph(listOfNotNull(parseLocalDate(t.date)?.let { BR.date(it) }, t.event).joinToString(" · ")) }
                }
                if (r.nextSteps.isNotEmpty()) Block("Próximos passos") { r.nextSteps.forEach { Paragraph("• $it") } }
                if (r.attention.isNotEmpty()) Block("Pontos de atenção") { r.attention.forEach { Paragraph("• $it") } }
                s.notes.forEach { Text(it, style = Orvya.type.footnote, color = Orvya.colors.graphite) }
                Text("Resumo feito pelo Captain. Confira no processo antes de usar.", style = Orvya.type.footnote, color = Orvya.colors.graphite)
            }
        }
    }
}

@Composable
private fun Block(title: String, content: @Composable () -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(title, style = Orvya.type.subheadline.w(FontWeight.SemiBold), color = Orvya.colors.graphite)
        SelectionContainer { Column(verticalArrangement = Arrangement.spacedBy(4.dp)) { content() } }
    }
}

@Composable
private fun Paragraph(text: String) = Text(text, style = Orvya.type.body, color = Orvya.colors.ink)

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
