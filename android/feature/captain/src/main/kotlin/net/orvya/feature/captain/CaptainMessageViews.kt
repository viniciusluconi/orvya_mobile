package net.orvya.feature.captain

import android.content.Context
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.LinkAnnotation
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLinkStyles
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withLink
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import net.orvya.core.files.copyToClipboard
import net.orvya.core.files.openUrl
import net.orvya.core.files.shareText
import net.orvya.core.nav.AppRoute
import net.orvya.core.nav.AppRouter
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaRadius
import net.orvya.core.theme.w
import net.orvya.core.ui.PillButton
import net.orvya.core.ui.PillKind
import net.orvya.core.ui.ProgressSpinner
import net.orvya.core.ui.TextLinkButton
import net.orvya.core.ui.sfIcon
import net.orvya.kit.BR
import net.orvya.kit.CaptainApproval
import net.orvya.kit.CaptainMarkdown
import net.orvya.kit.CaptainMentionItem
import net.orvya.kit.CaptainMessage
import net.orvya.kit.CaptainProposal

/** Destino de um link das respostas: as páginas do Orvya abrem as telas do app; endereços da web, o navegador. */
internal fun captainLinkRoute(link: String): AppRoute? {
    val l = link.trim()
    if (l.startsWith("?")) return AppRouter.routeFromPath("/app/agenda", l.removePrefix("?"))
    if (l.startsWith("/")) {
        val path = l.substringBefore("?").substringBefore("#")
        val query = l.substringAfter("?", "").substringBefore("#").ifEmpty { null }
        // "/app/documents/ID/edit" é o editor do web: no app, abre o documento.
        return AppRouter.routeFromPath(path.removeSuffix("/edit"), query)
    }
    return null
}

internal fun openCaptainLink(link: String, context: Context, open: (AppRoute) -> Unit) {
    val route = captainLinkRoute(link)
    when {
        route != null -> open(route)
        link.startsWith("https://") || link.startsWith("http://") -> openUrl(context, link)
    }
}

/** Texto com os estilos do Captain (negrito, itálico, código, vermelho, verde e links tocáveis). */
@Composable
internal fun captainAnnotated(text: String, open: (String) -> Unit): AnnotatedString {
    val c = Orvya.colors
    return buildAnnotatedString {
        for (s in CaptainMarkdown.inline(text)) {
            val style = SpanStyle(
                fontWeight = if (s.bold) FontWeight.SemiBold else null,
                fontStyle = if (s.italic) FontStyle.Italic else null,
                fontFamily = if (s.code) FontFamily.Monospace else null,
                color = when (s.tone) {
                    CaptainMarkdown.Tone.RED -> c.statusDanger
                    CaptainMarkdown.Tone.GREEN -> c.statusSuccess
                    null -> if (s.link != null) c.brandPrimary else Color.Unspecified
                },
                background = if (s.code) c.soft else Color.Unspecified,
            )
            val link = s.link
            if (link != null) {
                withLink(LinkAnnotation.Clickable(link, TextLinkStyles(style)) { open(link) }) { append(s.text) }
            } else {
                withStyle(style) { append(s.text) }
            }
        }
    }
}

/** Resposta em Markdown, bloco a bloco. */
@Composable
internal fun CaptainMarkdownView(markdown: String, modifier: Modifier = Modifier) {
    val context = LocalContext.current
    val open = rememberCaptainOpener()
    val onLink: (String) -> Unit = { openCaptainLink(it, context, open) }
    val c = Orvya.colors
    SelectionContainer(modifier) {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            for (b in CaptainMarkdown.parse(markdown)) {
                when (b) {
                    is CaptainMarkdown.Block.Heading -> Text(captainAnnotated(b.text, onLink), style = Orvya.type.headline, color = c.ink)
                    is CaptainMarkdown.Block.Paragraph -> Text(captainAnnotated(b.text, onLink), style = Orvya.type.body, color = c.ink)
                    is CaptainMarkdown.Block.Bullets -> Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        b.items.forEach { item ->
                            Row {
                                Text("•", style = Orvya.type.body, color = c.graphite, modifier = Modifier.width(16.dp))
                                Text(captainAnnotated(item, onLink), style = Orvya.type.body, color = c.ink)
                            }
                        }
                    }
                    is CaptainMarkdown.Block.Numbered -> Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        b.items.forEachIndexed { i, item ->
                            Row {
                                Text("${b.start + i}.", style = Orvya.type.body, color = c.graphite, modifier = Modifier.width(24.dp))
                                Text(captainAnnotated(item, onLink), style = Orvya.type.body, color = c.ink)
                            }
                        }
                    }
                    is CaptainMarkdown.Block.Table -> Column(
                        Modifier.horizontalScroll(rememberScrollState()).border(1.dp, c.line, RoundedCornerShape(8.dp)),
                    ) {
                        (listOf(b.header) + b.rows).forEachIndexed { r, row ->
                            Row(Modifier.background(if (r == 0) c.soft else Color.Transparent)) {
                                row.forEach { cell ->
                                    Text(
                                        captainAnnotated(cell, onLink),
                                        style = if (r == 0) Orvya.type.subheadline.w(FontWeight.SemiBold) else Orvya.type.subheadline,
                                        color = c.ink,
                                        modifier = Modifier.widthIn(min = 72.dp, max = 220.dp).padding(horizontal = 10.dp, vertical = 6.dp),
                                    )
                                }
                            }
                        }
                    }
                    is CaptainMarkdown.Block.Code -> Text(
                        b.text,
                        style = Orvya.type.footnote.copy(fontFamily = FontFamily.Monospace),
                        color = c.ink,
                        modifier = Modifier.fillMaxWidth().background(c.soft, RoundedCornerShape(8.dp)).padding(10.dp),
                    )
                    is CaptainMarkdown.Block.Cards -> Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        b.cards.forEach { card ->
                            Column(
                                Modifier.fillMaxWidth().border(1.dp, c.line, RoundedCornerShape(OrvyaRadius.card))
                                    .padding(horizontal = 12.dp, vertical = 10.dp),
                                verticalArrangement = Arrangement.spacedBy(4.dp),
                            ) {
                                Text(captainAnnotated(card.title, onLink), style = Orvya.type.subheadline.w(FontWeight.SemiBold), color = c.ink)
                                card.rows.forEach { (label, value) ->
                                    Row {
                                        if (label.isNotEmpty()) {
                                            Text("$label: ", style = Orvya.type.subheadline, color = c.graphite)
                                        }
                                        Text(captainAnnotated(value, onLink), style = Orvya.type.subheadline, color = c.ink)
                                    }
                                }
                            }
                        }
                    }
                    CaptainMarkdown.Block.Rule -> Spacer(Modifier.fillMaxWidth().padding(vertical = 2.dp))
                }
            }
        }
    }
}

/** Balão da pessoa: o texto, a habilidade e os itens citados. */
@Composable
internal fun CaptainUserBubble(m: CaptainMessage, skillLabel: String?) {
    val c = Orvya.colors
    Row(Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}, horizontalArrangement = Arrangement.End) {
        Spacer(Modifier.width(40.dp))
        Column(
            Modifier.weight(1f, fill = false).background(c.buttonPrimary, RoundedCornerShape(OrvyaRadius.card)).padding(horizontal = 12.dp, vertical = 8.dp),
            verticalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            skillLabel?.let { Text("/ $it", style = Orvya.type.caption.w(FontWeight.SemiBold), color = Color.White.copy(alpha = 0.85f)) }
            if (m.content.isNotBlank()) SelectionContainer { Text(m.content, style = Orvya.type.body, color = Color.White) }
            m.mentions.forEach { Text("@ ${mentionText(it)}", style = Orvya.type.caption, color = Color.White.copy(alpha = 0.85f)) }
            m.parts.filter { it.type == "attachment" }.forEach { Text("Anexo: ${it.name ?: "arquivo"}", style = Orvya.type.caption, color = Color.White.copy(alpha = 0.85f)) }
        }
    }
}

internal fun mentionText(m: CaptainMentionItem): String = "${CaptainMentionItem.TYPE_LABELS[m.type] ?: "Item"}: ${m.label}"

/**
 * Resposta do Captain: as etapas (consultas com o resumo), o texto em Markdown, os cartões de confirmação e as propostas.
 * `pendingDecisions`: escolhas da pessoa nos cartões ainda não enviados.
 */
@Composable
internal fun CaptainAssistantMessage(
    m: CaptainMessage,
    live: Boolean,
    canAct: Boolean,
    onDecide: (CaptainApproval, Boolean) -> Unit,
    onProposal: (CaptainProposal) -> Unit,
) {
    val c = Orvya.colors
    val context = LocalContext.current
    Column(Modifier.fillMaxWidth().padding(end = 16.dp).testTag("captain.resposta"), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        // A marca e o horário em cima da resposta, como no web (MessageView).
        Row(verticalAlignment = Alignment.CenterVertically) {
            net.orvya.core.ui.CaptainMark(14.dp)
            Spacer(Modifier.width(6.dp))
            Text("Captain", style = Orvya.type.caption.w(FontWeight.Medium), color = c.ink)
            m.createdAt?.let {
                Spacer(Modifier.width(6.dp))
                Text(BR.time(it, net.orvya.core.session.LocalSession.current.me?.timeZone ?: net.orvya.kit.SaoPaulo), style = Orvya.type.caption, color = c.graphite)
            }
        }
        m.parts.forEachIndexed { i, p ->
            when (p.type) {
                "text" -> p.text?.takeIf { it.isNotBlank() }?.let { CaptainMarkdownView(it) }
                "tool" -> {
                    val a = p.approval
                    if (a != null) ApprovalCard(a, canAct && !live, onDecide)
                    else ToolStep(p.label ?: "Consultando o Orvya", p.summary, running = live && p.summary == null && i == m.parts.lastIndex)
                }
            }
        }
        if (live && m.parts.isEmpty()) ToolStep("Pensando", null, running = true)
        m.proposals.forEach { ProposalCard(it, onProposal) }
        when (m.status) {
            "STOPPED" -> Text("Resposta interrompida.", style = Orvya.type.footnote, color = c.graphite)
            "FAILED" -> Text(m.error ?: "O Captain não conseguiu responder.", style = Orvya.type.footnote, color = c.statusDanger)
        }
        if (!live && m.content.isNotBlank()) {
            Row(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                TextLinkButton("Copiar", style = Orvya.type.caption) { copyToClipboard(context, CaptainMarkdown.plain(m.content), "Resposta do Captain") }
                TextLinkButton("Compartilhar", style = Orvya.type.caption) { shareText(context, CaptainMarkdown.plain(m.content), "Compartilhar resposta") }
            }
        }
    }
}

@Composable
private fun ToolStep(label: String, summary: String?, running: Boolean) {
    val c = Orvya.colors
    Row(verticalAlignment = Alignment.CenterVertically) {
        // Enquanto o Captain responde, o emblema animado no ritmo de 2 s (o `CaptainEmblem working` do web).
        if (running) net.orvya.core.ui.CaptainEmblem(22.dp, working = true)
        else Icon(sfIcon("checkmark"), contentDescription = null, tint = c.graphite, modifier = Modifier.size(14.dp))
        Spacer(Modifier.width(8.dp))
        Text(
            if (summary != null && !running) "$label · $summary" else "$label…",
            style = Orvya.type.footnote,
            color = c.graphite,
        )
    }
}

/** Cartão de confirmação: o que muda (antes → depois), o aviso e Confirmar/Recusar enquanto espera a pessoa. */
@Composable
private fun ApprovalCard(a: CaptainApproval, canAct: Boolean, onDecide: (CaptainApproval, Boolean) -> Unit) {
    val c = Orvya.colors
    val context = LocalContext.current
    val open = rememberCaptainOpener()
    Column(
        Modifier.fillMaxWidth().border(1.dp, if (a.danger) c.statusDanger else c.line, RoundedCornerShape(OrvyaRadius.card))
            .padding(12.dp).testTag("captain.confirmacao"),
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Text(a.title, style = Orvya.type.subheadline.w(FontWeight.SemiBold), color = if (a.danger) c.statusDanger else c.ink)
        a.item?.let { Text(it, style = Orvya.type.subheadline, color = c.ink) }
        a.changes.forEach { ch ->
            Row {
                Text("${ch.label}: ", style = Orvya.type.footnote, color = c.graphite)
                Text(
                    buildAnnotatedString {
                        ch.before?.takeIf { it.isNotEmpty() }?.let {
                            withStyle(SpanStyle(color = c.graphite)) { append(it) }
                            append(" → ")
                        }
                        append(ch.after ?: "—")
                    },
                    style = Orvya.type.footnote,
                    color = c.ink,
                )
            }
        }
        a.warning?.let { Text(it, style = Orvya.type.footnote, color = c.statusWarning) }
        when (a.state) {
            "requested" -> if (a.pending && canAct) {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    PillButton(if (a.danger) "Confirmar exclusão" else "Confirmar", compact = true, kind = if (a.danger) PillKind.DANGER else PillKind.PRIMARY) { onDecide(a, true) }
                    PillButton("Recusar", compact = true, kind = PillKind.SECONDARY) { onDecide(a, false) }
                }
            } else {
                Text("Aguardando a sua confirmação", style = Orvya.type.footnote, color = c.graphite)
            }
            "done" -> Row(verticalAlignment = Alignment.CenterVertically) {
                Text("Feito", style = Orvya.type.footnote.w(FontWeight.SemiBold), color = c.statusSuccess)
                a.result?.href?.let { href ->
                    Spacer(Modifier.width(12.dp))
                    TextLinkButton("Abrir", style = Orvya.type.footnote) { openCaptainLink(href, context, open) }
                }
            }
            "failed" -> Text("Não deu certo" + (a.error?.let { ": $it" } ?: "."), style = Orvya.type.footnote, color = c.statusDanger)
            "denied" -> Text("Você recusou. Nada foi gravado.", style = Orvya.type.footnote, color = c.graphite)
            else -> Text("Ficou sem confirmação. Nada foi gravado.", style = Orvya.type.footnote, color = c.graphite)
        }
    }
}

/** Proposta: atividade (abre o formulário já preenchido) ou minuta (copiar e compartilhar). Nada é salvo sozinho. */
@Composable
private fun ProposalCard(p: CaptainProposal, onProposal: (CaptainProposal) -> Unit) {
    val c = Orvya.colors
    val context = LocalContext.current
    Column(
        Modifier.fillMaxWidth().border(1.dp, c.line, RoundedCornerShape(OrvyaRadius.card)).padding(12.dp).testTag("captain.proposta"),
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        val kind = when (p.type) {
            "DEADLINE" -> "Prazo"
            "HEARING" -> "Audiência"
            "EVENT" -> "Evento"
            "TASK" -> "Tarefa"
            "DOCUMENT" -> "Minuta"
            else -> "Proposta"
        }
        Text(kind.uppercase(BR.locale), style = Orvya.type.caption2.w(FontWeight.SemiBold), color = c.aiViolet)
        Text(p.title, style = Orvya.type.subheadline.w(FontWeight.SemiBold), color = c.ink)
        if (p.isDocument) {
            p.content?.let { Text(it.take(600) + if (it.length > 600) "…" else "", style = Orvya.type.footnote, color = c.ink) }
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                PillButton("Copiar", compact = true, kind = PillKind.SECONDARY) { copyToClipboard(context, p.content ?: "", p.title) }
                PillButton("Compartilhar", compact = true, kind = PillKind.SECONDARY) { shareText(context, p.content ?: "", p.title) }
            }
        } else {
            val whenText = listOfNotNull(p.dueDate?.let { BR.date(it) }, p.time).joinToString(" às ")
            if (whenText.isNotEmpty()) Text(whenText, style = Orvya.type.footnote, color = c.ink)
            p.matterTitle?.let { Text("Processo: $it", style = Orvya.type.footnote, color = c.graphite) }
            p.description?.let { Text(it, style = Orvya.type.footnote, color = c.graphite, maxLines = 4) }
            PillButton("Conferir e salvar", compact = true, icon = "square.and.pencil") { onProposal(p) }
        }
    }
}
