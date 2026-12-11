package net.orvya.feature.captain

import android.content.Context
import android.os.SystemClock
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.LinkAnnotation
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLinkStyles
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withLink
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.delay
import net.orvya.core.files.copyToClipboard
import net.orvya.core.files.openUrl
import net.orvya.core.files.shareText
import net.orvya.core.nav.AppRoute
import net.orvya.core.nav.AppRouter
import net.orvya.core.session.LocalSession
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.w
import net.orvya.core.ui.CaptainEmblem
import net.orvya.core.ui.CaptainMark
import net.orvya.core.ui.PillButton
import net.orvya.core.ui.PillKind
import net.orvya.core.ui.ProgressSpinner
import net.orvya.core.ui.ShimmerText
import net.orvya.core.ui.TextLinkButton
import net.orvya.core.ui.pressDim
import net.orvya.core.ui.sfIcon
import net.orvya.kit.BR
import net.orvya.kit.CaptainApproval
import net.orvya.kit.CaptainMarkdown
import net.orvya.kit.CaptainMessage
import net.orvya.kit.CaptainPart
import net.orvya.kit.CaptainProposal
import net.orvya.kit.SaoPaulo

/** Cantos dos cartões do chat (propostas, confirmações, itens do Orvya e sugestões), como no iPhone. */
internal val CaptainCardShape = RoundedCornerShape(12.dp)

/** Cantos do balão da pessoa (o `Message` "user" do AI Elements, no chat do web). */
private val BubbleShape = RoundedCornerShape(18.dp)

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
                                Modifier.fillMaxWidth().background(c.card, CaptainCardShape).border(1.dp, c.line, CaptainCardShape)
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

/**
 * Mensagem da pessoa (o `Message` "user" do chat do web): balão cinza suave à direita, até 80% da largura, com a habilidade e
 * os itens citados como pílulas dentro dele, em cima do texto.
 */
@Composable
internal fun CaptainUserBubble(m: CaptainMessage, skillLabel: String?) {
    val c = Orvya.colors
    BoxWithConstraints(Modifier.fillMaxWidth()) {
        val widest = maxWidth * 0.8f
        Row(Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}, horizontalArrangement = Arrangement.End) {
            Column(
                Modifier.widthIn(max = widest).background(c.soft, BubbleShape).padding(horizontal = 14.dp, vertical = 10.dp)
                    .testTag("captain.pergunta"),
                verticalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                val attachments = m.parts.filter { it.type == "attachment" }
                if (skillLabel != null || m.mentions.isNotEmpty() || attachments.isNotEmpty()) {
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        skillLabel?.let { MessageChip("/$it", c.aiViolet) }
                        m.mentions.forEach { MessageChip("@${it.label}", c.brandPrimary) }
                        attachments.forEach { MessageChip(it.name ?: "Arquivo", c.graphite, icon = "paperclip") }
                    }
                }
                if (m.content.isNotBlank()) SelectionContainer { Text(m.content, style = Orvya.type.body, color = c.ink) }
            }
        }
    }
}

/** Pílula dentro do balão da pessoa: a habilidade (violeta), um item citado (azul) ou um anexo. */
@Composable
private fun MessageChip(text: String, tint: Color, icon: String? = null) {
    Row(
        Modifier.clip(CircleShape).background(tint.copy(alpha = 0.12f)).padding(horizontal = 8.dp, vertical = 3.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (icon != null) {
            Icon(sfIcon(icon), contentDescription = null, tint = tint, modifier = Modifier.size(12.dp))
            Spacer(Modifier.width(4.dp))
        }
        Text(text, style = Orvya.type.caption.w(FontWeight.Medium), color = tint, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

/** Consulta às ferramentas (uma etapa da resposta), sem os cartões de confirmação. */
private val CaptainPart.isStep: Boolean get() = type == "tool" && approval == null

/** Trecho da resposta, na ordem em que chegou: texto, cartão de confirmação ou uma sequência de consultas. */
private sealed interface AnswerPiece {
    data class TextPiece(val text: String) : AnswerPiece
    data class ApprovalPiece(val approval: CaptainApproval) : AnswerPiece
    data class StepsPiece(val steps: List<CaptainPart>, val running: Boolean) : AnswerPiece
}

/** Agrupa as partes da resposta: as consultas seguidas viram um bloco só, no ponto em que aconteceram. */
private fun answerPieces(parts: List<CaptainPart>, live: Boolean): List<AnswerPiece> {
    val out = mutableListOf<AnswerPiece>()
    var steps = mutableListOf<CaptainPart>()
    fun flush(running: Boolean) {
        if (steps.isNotEmpty()) {
            out += AnswerPiece.StepsPiece(steps, running)
            steps = mutableListOf()
        }
    }
    for (p in parts) {
        val approval = p.approval
        val text = p.text
        when {
            p.isStep -> steps += p
            p.type == "tool" && approval != null -> {
                flush(false)
                out += AnswerPiece.ApprovalPiece(approval)
            }
            p.type == "text" && !text.isNullOrBlank() -> {
                flush(false)
                out += AnswerPiece.TextPiece(text)
            }
        }
    }
    // A última sequência está em andamento enquanto a resposta chega e a última consulta ainda não tem resumo.
    val last = parts.lastOrNull()
    flush(live && last != null && last.isStep && last.summary == null)
    return out
}

/** O que o Captain está fazendo agora, para o cartão de progresso. */
private fun progressLabel(m: CaptainMessage): String {
    val last = m.parts.lastOrNull()
    return when {
        last != null && last.isStep && last.summary == null -> (last.label ?: "Consultando o Orvya") + "…"
        m.parts.none { it.type == "text" && !it.text.isNullOrBlank() } -> "Pensando…"
        else -> "Escrevendo a resposta…"
    }
}

/**
 * Resposta do Captain (o `Message` "assistant" do chat do web): sem balão, na largura toda; em cima, a marca, o nome e a hora;
 * as consultas (`ChainOfThought`) no ponto em que aconteceram, o texto em Markdown com o cursor "▍" enquanto chega, os
 * cartões de confirmação e as propostas. Enquanto responde, o cartão de progresso no fim; concluída, as ações só com ícones
 * (copiar, compartilhar e, na última, gerar de novo). `onRegenerate`: só na última resposta, quando dá para refazer.
 */
@Composable
internal fun CaptainAssistantMessage(
    m: CaptainMessage,
    live: Boolean,
    canAct: Boolean,
    onDecide: (CaptainApproval, Boolean) -> Unit,
    onProposal: (CaptainProposal) -> Unit,
    onRegenerate: (() -> Unit)? = null,
) {
    val c = Orvya.colors
    val zone = LocalSession.current.me?.timeZone ?: SaoPaulo
    val pieces = answerPieces(m.parts, live)
    // O texto ainda chegando: a última parte é texto.
    val typing = live && m.parts.lastOrNull()?.type == "text"
    val startedAt = remember(m.id, live) { SystemClock.elapsedRealtime() }
    Column(Modifier.fillMaxWidth().testTag("captain.resposta"), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        // A marca, o nome e a hora em cima da resposta, como no web (MessageView).
        Row(verticalAlignment = Alignment.CenterVertically) {
            CaptainMark(14.dp)
            Spacer(Modifier.width(6.dp))
            Text("Captain", style = Orvya.type.caption.w(FontWeight.Medium), color = c.ink)
            m.createdAt?.let {
                Spacer(Modifier.width(6.dp))
                Text(BR.time(it, zone), style = Orvya.type.caption, color = c.graphite)
            }
        }
        pieces.forEachIndexed { i, piece ->
            when (piece) {
                is AnswerPiece.TextPiece -> CaptainMarkdownView(if (typing && i == pieces.lastIndex) piece.text + "▍" else piece.text)
                is AnswerPiece.ApprovalPiece -> ApprovalCard(piece.approval, canAct && !live, onDecide)
                is AnswerPiece.StepsPiece -> ChainOfThought(piece.steps, piece.running)
            }
        }
        // Resposta guardada só com o texto (sem as partes): o texto inteiro.
        if (pieces.none { it is AnswerPiece.TextPiece } && m.content.isNotBlank()) CaptainMarkdownView(m.content)
        m.proposals.forEach { ProposalCard(it, onProposal) }
        if (live) ProgressCard(progressLabel(m), startedAt)
        when (m.status) {
            "STOPPED" -> Text("Resposta interrompida.", style = Orvya.type.footnote, color = c.graphite)
            "FAILED" -> Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    m.error ?: "O Captain não conseguiu responder.", style = Orvya.type.footnote, color = c.statusDanger,
                    modifier = Modifier.weight(1f, fill = false),
                )
                if (onRegenerate != null) {
                    Spacer(Modifier.width(12.dp))
                    TextLinkButton("Tentar de novo", Modifier.testTag("captain.tentarDeNovo"), style = Orvya.type.footnote.w(FontWeight.SemiBold)) { onRegenerate() }
                }
            }
        }
        if (!live && m.content.isNotBlank()) AnswerActions(m.content, onRegenerate)
    }
}

/**
 * Bloco de consultas (o `ChainOfThought` do chat do web), no ponto da resposta em que aconteceram. Rodando: o indicador de
 * progresso e a consulta atual com o brilho. Concluídas: o check e "Lendo o processo" (uma) ou "N consultas ao Orvya".
 * Tocar abre os passos, cada um com o resumo, ligados por uma linha vertical fina.
 */
@Composable
private fun ChainOfThought(steps: List<CaptainPart>, running: Boolean) {
    val c = Orvya.colors
    var open by remember { mutableStateOf(false) }
    val current = steps.last()
    Column(Modifier.fillMaxWidth().testTag("captain.etapas")) {
        Row(
            Modifier.heightIn(min = 32.dp)
                .semantics { stateDescription = if (open) "Passos abertos" else "Passos fechados" }
                .pressDim { open = !open },
            verticalAlignment = Alignment.CenterVertically,
        ) {
            if (running) {
                ProgressSpinner(size = 14.dp, color = c.graphite)
                Spacer(Modifier.width(8.dp))
                ShimmerText((current.label ?: "Consultando o Orvya") + "…", Modifier.weight(1f, fill = false), style = Orvya.type.footnote)
            } else {
                Icon(sfIcon("checkmark.circle"), contentDescription = null, tint = c.graphite, modifier = Modifier.size(16.dp))
                Spacer(Modifier.width(8.dp))
                Text(
                    if (steps.size == 1) current.label ?: "Consulta ao Orvya" else "${steps.size} consultas ao Orvya",
                    style = Orvya.type.footnote, color = c.graphite, maxLines = 1, overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false),
                )
            }
            Spacer(Modifier.width(4.dp))
            Icon(sfIcon(if (open) "chevron.up" else "chevron.down"), contentDescription = null, tint = c.graphite, modifier = Modifier.size(16.dp))
        }
        if (open) {
            Column(Modifier.padding(start = 1.dp, top = 6.dp)) {
                steps.forEachIndexed { i, s -> ChainStep(s, last = i == steps.lastIndex, running = running && i == steps.lastIndex) }
            }
        }
    }
}

/** Um passo do bloco de consultas: o marcador, a linha que liga ao próximo, o nome (negrito leve) e o resumo. */
@Composable
private fun ChainStep(s: CaptainPart, last: Boolean, running: Boolean) {
    val c = Orvya.colors
    Row(Modifier.fillMaxWidth().height(IntrinsicSize.Min)) {
        Column(Modifier.width(14.dp).fillMaxHeight(), horizontalAlignment = Alignment.CenterHorizontally) {
            Box(Modifier.padding(top = 5.dp).size(7.dp).clip(CircleShape).background(if (running) c.brandPrimary else c.graphite.copy(alpha = 0.6f)))
            if (!last) Box(Modifier.padding(top = 3.dp).width(1.dp).weight(1f).background(c.line))
        }
        Spacer(Modifier.width(10.dp))
        Column(Modifier.weight(1f).padding(bottom = if (last) 0.dp else 10.dp)) {
            Text(s.label ?: "Consulta ao Orvya", style = Orvya.type.footnote.w(FontWeight.Medium), color = c.ink)
            s.summary?.takeIf { it.isNotBlank() }?.let { Text(it, style = Orvya.type.caption, color = c.graphite) }
        }
    }
}

/** Tempo da resposta em andamento ("12 s", "1 min 5 s"). */
private fun elapsedText(seconds: Long): String = if (seconds < 60) "$seconds s" else "${seconds / 60} min ${seconds % 60} s"

/**
 * Cartão de progresso enquanto o Captain responde: o emblema no ritmo de 2 s (o `CaptainEmblem working` do web), a etapa
 * atual com o brilho ("Pensando…", "Lendo o processo…") e o tempo total à direita. O parar fica no botão do campo.
 */
@Composable
private fun ProgressCard(label: String, startedAt: Long) {
    val c = Orvya.colors
    var now by remember { mutableLongStateOf(SystemClock.elapsedRealtime()) }
    LaunchedEffect(startedAt) {
        while (true) {
            now = SystemClock.elapsedRealtime()
            delay(1_000)
        }
    }
    val seconds = ((now - startedAt) / 1_000).coerceAtLeast(0)
    Row(
        Modifier.fillMaxWidth().background(c.card, CaptainCardShape).border(1.dp, c.line, CaptainCardShape)
            .padding(horizontal = 12.dp, vertical = 10.dp).semantics(mergeDescendants = true) {}.testTag("captain.progresso"),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        CaptainEmblem(22.dp, working = true)
        Spacer(Modifier.width(10.dp))
        ShimmerText(label, Modifier.weight(1f), style = Orvya.type.footnote)
        Spacer(Modifier.width(8.dp))
        Text(elapsedText(seconds), style = Orvya.type.caption.copy(fontFeatureSettings = "tnum"), color = c.graphite)
    }
}

/**
 * Ações da resposta concluída (o `MessageActions` do web), só ícones, discretos e com 36 dp de toque: copiar (vira um check
 * por 2 s), compartilhar e, na última resposta, gerar de novo.
 */
@Composable
private fun AnswerActions(content: String, onRegenerate: (() -> Unit)?) {
    val context = LocalContext.current
    var copied by remember { mutableStateOf(false) }
    LaunchedEffect(copied) {
        if (copied) {
            delay(2_000)
            copied = false
        }
    }
    Row(verticalAlignment = Alignment.CenterVertically) {
        AnswerIcon(if (copied) "checkmark" else "doc.on.doc", if (copied) "Resposta copiada" else "Copiar resposta", "captain.copiar") {
            copyToClipboard(context, CaptainMarkdown.plain(content), "Resposta do Captain")
            copied = true
        }
        AnswerIcon("square.and.arrow.up", "Compartilhar resposta", "captain.compartilhar") {
            shareText(context, CaptainMarkdown.plain(content), "Compartilhar resposta")
        }
        if (onRegenerate != null) AnswerIcon("arrow.clockwise", "Gerar a resposta de novo", "captain.gerarDeNovo", onRegenerate)
    }
}

@Composable
private fun AnswerIcon(icon: String, label: String, tag: String, onClick: () -> Unit) {
    Box(
        Modifier.size(36.dp).semantics { contentDescription = label }.pressDim(onClick = onClick).testTag(tag),
        contentAlignment = Alignment.Center,
    ) {
        Icon(sfIcon(icon), contentDescription = null, tint = Orvya.colors.graphite, modifier = Modifier.size(18.dp))
    }
}

/**
 * Cartão de confirmação: o que muda (antes → depois), o aviso, a situação e, enquanto espera a pessoa, [Recusar] e
 * [Confirmar] (em vermelho quando exclui), nesta ordem nos dois apps.
 */
@Composable
private fun ApprovalCard(a: CaptainApproval, canAct: Boolean, onDecide: (CaptainApproval, Boolean) -> Unit) {
    val c = Orvya.colors
    val context = LocalContext.current
    val open = rememberCaptainOpener()
    Column(
        Modifier.fillMaxWidth().background(c.card, CaptainCardShape)
            .border(1.dp, if (a.danger) c.statusDanger.copy(alpha = 0.5f) else c.line, CaptainCardShape)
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
                    PillButton("Recusar", Modifier.testTag("captain.recusar"), compact = true, kind = PillKind.SECONDARY) { onDecide(a, false) }
                    PillButton(
                        "Confirmar", Modifier.testTag("captain.confirmar"), compact = true,
                        kind = if (a.danger) PillKind.DANGER else PillKind.PRIMARY,
                    ) { onDecide(a, true) }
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

/**
 * Proposta: o tipo em versalete violeta, o título, a data (vermelha no prazo), o processo e a descrição. Atividade: "Conferir e
 * salvar" abre o formulário já preenchido; minuta: "Copiar" e "Compartilhar". Nada é salvo sozinho.
 */
@Composable
private fun ProposalCard(p: CaptainProposal, onProposal: (CaptainProposal) -> Unit) {
    val c = Orvya.colors
    val context = LocalContext.current
    Column(
        Modifier.fillMaxWidth().background(c.card, CaptainCardShape).border(1.dp, c.line, CaptainCardShape).padding(12.dp)
            .testTag("captain.proposta"),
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
            if (whenText.isNotEmpty()) {
                Text(
                    whenText,
                    style = Orvya.type.footnote.w(FontWeight.SemiBold),
                    color = if (p.type == "DEADLINE") c.statusDanger else c.ink,
                )
            }
            p.matterTitle?.let { Text("Processo: $it", style = Orvya.type.footnote, color = c.graphite) }
            p.description?.let { Text(it, style = Orvya.type.footnote, color = c.graphite, maxLines = 4) }
            PillButton("Conferir e salvar", Modifier.testTag("captain.proposta.abrir"), compact = true) { onProposal(p) }
        }
    }
}
