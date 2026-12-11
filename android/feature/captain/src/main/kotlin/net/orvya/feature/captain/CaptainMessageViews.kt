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
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.LinkAnnotation
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLinkStyles
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withLink
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.delay
import net.orvya.core.files.copyToClipboard
import net.orvya.core.files.openUrl
import net.orvya.core.files.shareText
import net.orvya.core.nav.AppRoute
import net.orvya.core.nav.AppRouter
import net.orvya.core.session.LocalSession
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.w
import net.orvya.core.ui.CaptainColors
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

/**
 * Texto com os estilos do Captain (negrito, itálico, código, vermelho, verde e links tocáveis). Como no chat do web desde o
 * 2.6.0, nenhum peso passa do médio (o negrito é médio) e os links ficam no roxo do Captain.
 */
@Composable
internal fun captainAnnotated(text: String, open: (String) -> Unit): AnnotatedString {
    val c = Orvya.colors
    val link = CaptainColors.accent()
    return buildAnnotatedString {
        for (s in CaptainMarkdown.inline(text)) {
            val style = SpanStyle(
                fontWeight = if (s.bold || s.tone != null) FontWeight.Medium else null,
                fontStyle = if (s.italic) FontStyle.Italic else null,
                fontFamily = if (s.code) FontFamily.Monospace else null,
                color = when (s.tone) {
                    CaptainMarkdown.Tone.RED -> c.statusDanger
                    CaptainMarkdown.Tone.GREEN -> c.statusSuccess
                    null -> if (s.link != null) link else Color.Unspecified
                },
                background = if (s.code) c.soft else Color.Unspecified,
            )
            val target = s.link
            if (target != null) {
                withLink(LinkAnnotation.Clickable(target, TextLinkStyles(style)) { open(target) }) { append(s.text) }
            } else {
                withStyle(style) { append(s.text) }
            }
        }
    }
}

/**
 * Títulos das respostas (como no web desde 10/12/2026): com serifa, peso médio e menores, de 22 a 13,5 (níveis 1 a 6), com
 * 1,3 de entrelinha.
 */
private fun headingStyle(level: Int): TextStyle {
    val size = when (level) {
        1 -> 22f
        2 -> 19f
        3 -> 17f
        4 -> 15f
        5 -> 14f
        else -> 13.5f
    }
    return TextStyle(fontFamily = FontFamily.Serif, fontWeight = FontWeight.Medium, fontSize = size.sp, lineHeight = (size * 1.3f).sp)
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
                    is CaptainMarkdown.Block.Heading -> Text(
                        captainAnnotated(b.text, onLink), style = headingStyle(b.level), color = c.ink,
                        modifier = Modifier.padding(top = if (b.level <= 2) 4.dp else 2.dp).semantics { heading() },
                    )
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
                    is CaptainMarkdown.Block.Table -> CompactTable(b, onLink)
                    is CaptainMarkdown.Block.Code -> Text(
                        b.text,
                        style = Orvya.type.caption.copy(fontFamily = FontFamily.Monospace),
                        color = c.ink,
                        modifier = Modifier.fillMaxWidth().background(c.soft, RoundedCornerShape(8.dp)).padding(horizontal = 10.dp, vertical = 8.dp),
                    )
                    is CaptainMarkdown.Block.Cards -> ItemCard(b.cards, onLink)
                    CaptainMarkdown.Block.Rule -> Spacer(Modifier.fillMaxWidth().padding(vertical = 2.dp))
                }
            }
        }
    }
}

/** Largura máxima de uma célula da tabela (texto maior termina em reticências; o texto inteiro vai no Copiar). */
private val TableCellMax = 560.dp

/**
 * Tabela compacta das respostas (como no web desde 10/12/2026): letra 12, células numa linha só, com as colunas alinhadas
 * entre as linhas (a largura da maior célula), o cabeçalho em peso médio num fundo suave e as linhas separadas por um fio,
 * numa moldura cinza suave de cantos 8. Mais larga que a tela, rola de lado; mais estreita, as colunas se esticam.
 */
@Composable
private fun CompactTable(b: CaptainMarkdown.Block.Table, onLink: (String) -> Unit) {
    val c = Orvya.colors
    val rows = listOf(b.header) + b.rows
    val cols = rows.maxOf { it.size }.coerceAtLeast(1)
    val cell = Orvya.type.caption.copy(fontSize = 12.sp, lineHeight = 16.sp)
    // A moldura no cinza suave e a tabela no fundo da tela (branco; preto no escuro), com o cabeçalho num cinza mais leve.
    BoxWithConstraints(Modifier.fillMaxWidth().background(c.soft, RoundedCornerShape(8.dp)).padding(5.dp).testTag("captain.tabela")) {
        val minWidth = constraints.maxWidth
        Box(Modifier.clip(RoundedCornerShape(6.dp)).background(c.canvas).horizontalScroll(rememberScrollState())) {
            Layout(
                content = {
                    // Os fundos primeiro (cabeçalho e fios), medidos depois das células.
                    Box(Modifier.background(c.soft.copy(alpha = 0.6f)))
                    repeat(rows.size - 1) { Box(Modifier.background(c.line)) }
                    rows.forEachIndexed { r, row ->
                        for (i in 0 until cols) {
                            Text(
                                captainAnnotated(row.getOrElse(i) { "" }, onLink),
                                style = if (r == 0) cell.copy(fontWeight = FontWeight.Medium) else cell,
                                color = c.ink,
                                maxLines = 1,
                                softWrap = false,
                                overflow = TextOverflow.Ellipsis,
                                modifier = Modifier.padding(horizontal = 8.dp, vertical = 4.dp),
                            )
                        }
                    }
                },
            ) { measurables, _ ->
                val backgrounds = rows.size
                val cellMax = TableCellMax.roundToPx()
                val cells = measurables.drop(backgrounds).map { it.measure(Constraints(maxWidth = cellMax)) }
                val widths = IntArray(cols) { col -> rows.indices.maxOf { r -> cells[r * cols + col].width } }
                val natural = widths.sum()
                // Mais estreita que a moldura: a sobra vai igual para as colunas.
                if (natural < minWidth) {
                    val extra = minWidth - natural
                    for (col in 0 until cols) widths[col] += extra / cols + if (col < extra % cols) 1 else 0
                }
                val width = widths.sum()
                val heights = IntArray(rows.size) { r -> (0 until cols).maxOf { col -> cells[r * cols + col].height } }
                val line = 1.dp.roundToPx().coerceAtLeast(1)
                val height = heights.sum() + line * (rows.size - 1)
                val header = measurables[0].measure(Constraints.fixed(width, heights[0]))
                val rules = (1 until rows.size).map { measurables[it].measure(Constraints.fixed(width, line)) }
                layout(width, height) {
                    header.place(0, 0)
                    var y = 0
                    for (r in rows.indices) {
                        if (r > 0) {
                            rules[r - 1].place(0, y)
                            y += line
                        }
                        var x = 0
                        for (col in 0 until cols) {
                            val p = cells[r * cols + col]
                            p.place(x, y + (heights[r] - p.height) / 2)
                            x += widths[col]
                        }
                        y += heights[r]
                    }
                }
            }
        }
    }
}

/** Sem acento e em minúsculas, para reconhecer o tipo do item. */
private fun fold(text: String): String =
    java.text.Normalizer.normalize(text, java.text.Normalizer.Form.NFD).replace(Regex("\\p{Mn}+"), "").lowercase().trim()

/** Ícone de cada tipo de item do bloco ```orvya (o `KIND_ICON` do web), com os ícones do app. */
private val ItemKindIcons: List<Pair<Regex, String>> = listOf(
    Regex("^(audiencia|sessao|pericia|julgamento)") to "building.columns",
    Regex("^prazo") to "hourglass",
    Regex("^tarefa") to "checklist",
    Regex("^(evento|reuniao|compromisso|atendimento)") to "calendar",
    Regex("^(atividade|agenda)") to "calendar",
    Regex("^(processo|caso|acao|recurso|execucao|inventario)") to "folder",
    Regex("^(contato|cliente|pessoa|empresa|parte|advogad)") to "person.2",
    Regex("^(assinatura|envelope)") to "signature",
    Regex("^(documento|minuta|contrato|peticao|procuracao|modelo|arquivo)") to "doc.on.doc",
    Regex("^(publicacao|intimacao|citacao|diario)") to "doc.text",
    Regex("^calculo") to "function",
    Regex("^(cobranca|fatura|boleto|parcela)") to "qrcode",
    Regex("^(lancamento|financeiro|pagamento|receita|despesa|honorario)") to "dollarsign",
)

internal fun itemKindIcon(kind: String): String {
    val k = fold(kind)
    return ItemKindIcons.firstOrNull { (re, _) -> re.containsMatchIn(k) }?.second ?: "doc.on.doc"
}

/**
 * Bloco ```orvya como cartão compacto (o `ItemCard` do web): cada item com o ícone do tipo no roxo do Captain, "Tipo · nome"
 * numa linha (o tipo some quando o nome já começa por ele; o nome em peso médio, com o link roxo) e as linhas "Rótulo  valor"
 * em duas colunas (o rótulo em cinza, na largura do maior), letra footnote. Vários itens no mesmo cartão, com um fio entre eles.
 */
@Composable
private fun ItemCard(cards: List<CaptainMarkdown.Card>, onLink: (String) -> Unit) {
    val c = Orvya.colors
    Column(
        Modifier.fillMaxWidth().background(c.card, CaptainCardShape).border(1.dp, c.line, CaptainCardShape).padding(horizontal = 12.dp)
            .testTag("captain.itens"),
    ) {
        cards.forEachIndexed { i, card ->
            if (i > 0) Box(Modifier.fillMaxWidth().height(1.dp).background(c.line))
            ItemSection(card, onLink)
        }
    }
}

@Composable
private fun ItemSection(card: CaptainMarkdown.Card, onLink: (String) -> Unit) {
    val c = Orvya.colors
    val style = Orvya.type.footnote
    val name = card.name
    val plainName = CaptainMarkdown.inline(name).joinToString("") { it.text }
    val showKind = card.kind.isNotEmpty() && !fold(plainName).startsWith(fold(card.kind))
    val nameText = captainAnnotated(name, onLink)
    // Os rótulos numa coluna da largura do maior (até 40% do cartão), como a grade do web.
    val measurer = rememberTextMeasurer()
    val labels = card.rows.map { it.first }.filter { it.isNotEmpty() }
    val density = LocalDensity.current
    val labelWidth = remember(labels, style, density) {
        with(density) { labels.maxOfOrNull { measurer.measure(it, style, maxLines = 1).size.width }?.toDp() } ?: 0.dp
    }
    BoxWithConstraints(Modifier.fillMaxWidth()) {
        val labelColumn = minOf(labelWidth, maxWidth * 0.4f)
        Column(
            Modifier.fillMaxWidth().padding(vertical = 9.dp),
            verticalArrangement = Arrangement.spacedBy(5.dp),
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(sfIcon(itemKindIcon(card.kind)), contentDescription = null, tint = CaptainColors.accent(), modifier = Modifier.size(15.dp))
                Spacer(Modifier.width(6.dp))
                Text(
                    buildAnnotatedString {
                        if (showKind) withStyle(SpanStyle(color = c.graphite)) { append("${card.kind} · ") }
                        withStyle(SpanStyle(fontWeight = FontWeight.Medium)) { append(nameText) }
                    },
                    style = style,
                    color = c.ink,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            card.rows.forEach { (label, value) ->
                if (label.isEmpty()) {
                    Text(captainAnnotated(value, onLink), style = style, color = c.graphite)
                } else {
                    Row {
                        Text(label, style = style, color = c.graphite, maxLines = 2, overflow = TextOverflow.Ellipsis, modifier = Modifier.width(labelColumn))
                        Spacer(Modifier.width(10.dp))
                        Text(captainAnnotated(value, onLink), style = style, color = c.ink, modifier = Modifier.weight(1f))
                    }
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
                        val purple = CaptainColors.accent()
                        skillLabel?.let { MessageChip("/$it", purple) }
                        m.mentions.forEach { MessageChip("@${it.label}", purple) }
                        attachments.forEach { MessageChip(it.name ?: "Arquivo", c.graphite, icon = "paperclip") }
                    }
                }
                if (m.content.isNotBlank()) SelectionContainer { Text(m.content, style = Orvya.type.body, color = c.ink) }
            }
        }
    }
}

/** Pílula dentro do balão da pessoa: a habilidade ou um item citado (no roxo do Captain) ou um anexo. */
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
 * cartões de confirmação e as propostas. Enquanto responde, o cartão de progresso no fim (com a pausa que para, `onStop`);
 * concluída, as ações só com ícones (copiar, compartilhar e, na última, gerar de novo). `onRegenerate`: só na última
 * resposta, quando dá para refazer.
 */
@Composable
internal fun CaptainAssistantMessage(
    m: CaptainMessage,
    live: Boolean,
    canAct: Boolean,
    onDecide: (CaptainApproval, Boolean) -> Unit,
    onProposal: (CaptainProposal) -> Unit,
    onRegenerate: (() -> Unit)? = null,
    onStop: (() -> Unit)? = null,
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
        if (live) ProgressCard(progressLabel(m), startedAt, onStop)
        when (m.status) {
            "STOPPED" -> Text("Resposta interrompida.", style = Orvya.type.footnote, color = c.graphite)
            "FAILED" -> Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    m.error ?: "O Captain não conseguiu responder.", style = Orvya.type.footnote, color = c.statusDanger,
                    modifier = Modifier.weight(1f, fill = false),
                )
                if (onRegenerate != null) {
                    Spacer(Modifier.width(12.dp))
                    TextLinkButton(
                        "Tentar de novo", Modifier.testTag("captain.tentarDeNovo"), color = CaptainColors.accent(),
                        style = Orvya.type.footnote.w(FontWeight.Medium),
                    ) { onRegenerate() }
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
            Box(Modifier.padding(top = 5.dp).size(7.dp).clip(CircleShape).background(if (running) CaptainColors.accent() else c.graphite.copy(alpha = 0.6f)))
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
 * Cartão de progresso enquanto o Captain responde: borda na linha roxa clara do Captain, o emblema no ritmo de 2 s (o
 * `CaptainEmblem working` do web), a etapa atual com o brilho ("Pensando…", "Lendo o processo…"), o tempo total e, à
 * direita, só o ícone de pausa (sem fundo) que para a resposta (como no web 2.6.0; o parar também fica no botão do campo).
 */
@Composable
private fun ProgressCard(label: String, startedAt: Long, onStop: (() -> Unit)?) {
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
        Modifier.fillMaxWidth().background(c.card, CaptainCardShape).border(1.dp, CaptainColors.line(), CaptainCardShape)
            .padding(start = 12.dp, end = if (onStop != null) 2.dp else 12.dp, top = 6.dp, bottom = 6.dp).heightIn(min = 32.dp)
            .testTag("captain.progresso"),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Row(Modifier.weight(1f).semantics(mergeDescendants = true) {}, verticalAlignment = Alignment.CenterVertically) {
            CaptainEmblem(22.dp, working = true)
            Spacer(Modifier.width(10.dp))
            ShimmerText(label, Modifier.weight(1f), style = Orvya.type.footnote)
            Spacer(Modifier.width(8.dp))
            Text(elapsedText(seconds), style = Orvya.type.caption.copy(fontFeatureSettings = "tnum"), color = c.graphite)
        }
        if (onStop != null) {
            Box(
                Modifier.size(40.dp).semantics { contentDescription = "Parar" }.pressDim(onClick = onStop).testTag("captain.progresso.parar"),
                contentAlignment = Alignment.Center,
            ) {
                Icon(sfIcon("pause"), contentDescription = null, tint = c.graphite, modifier = Modifier.size(18.dp))
            }
        }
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
        Text(a.title, style = Orvya.type.subheadline.w(FontWeight.Medium), color = if (a.danger) c.statusDanger else c.ink)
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
                // Confirmar no roxo do Captain; vermelho quando exclui.
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    PillButton(
                        "Recusar", Modifier.testTag("captain.recusar"), compact = true, kind = PillKind.SECONDARY, textColor = CaptainColors.accent(),
                    ) { onDecide(a, false) }
                    PillButton(
                        "Confirmar", Modifier.testTag("captain.confirmar"), compact = true,
                        kind = if (a.danger) PillKind.DANGER else PillKind.CAPTAIN,
                    ) { onDecide(a, true) }
                }
            } else {
                Text("Aguardando a sua confirmação", style = Orvya.type.footnote, color = c.graphite)
            }
            "done" -> Row(verticalAlignment = Alignment.CenterVertically) {
                Text("Feito", style = Orvya.type.footnote.w(FontWeight.Medium), color = c.statusSuccess)
                a.result?.href?.let { href ->
                    Spacer(Modifier.width(12.dp))
                    TextLinkButton("Abrir", color = CaptainColors.accent(), style = Orvya.type.footnote) { openCaptainLink(href, context, open) }
                }
            }
            "failed" -> Text("Não deu certo" + (a.error?.let { ": $it" } ?: "."), style = Orvya.type.footnote, color = c.statusDanger)
            "denied" -> Text("Você recusou. Nada foi gravado.", style = Orvya.type.footnote, color = c.graphite)
            else -> Text("Ficou sem confirmação. Nada foi gravado.", style = Orvya.type.footnote, color = c.graphite)
        }
    }
}

/** Ícone do tipo da proposta (os mesmos da agenda). */
private fun proposalIcon(type: String): String = when (type) {
    "DEADLINE" -> "hourglass"
    "HEARING" -> "building.columns"
    "EVENT" -> "calendar"
    "TASK" -> "checklist"
    "DOCUMENT" -> "doc.text"
    else -> "calendar"
}

/**
 * Proposta, compacta como no web 2.6.0: o ícone do tipo num quadrado de 32 dp (borda roxa clara, ícone roxo), o TIPO miúdo em
 * cinza e maiúsculas, o título em peso médio e a data e o processo em legenda. Atividade: "Conferir e salvar" (compacto, no
 * roxo do Captain) abre o formulário já preenchido; minuta: a prévia, "Copiar" e "Compartilhar". Nada é salvo sozinho.
 */
@Composable
private fun ProposalCard(p: CaptainProposal, onProposal: (CaptainProposal) -> Unit) {
    val c = Orvya.colors
    val context = LocalContext.current
    val purple = CaptainColors.accent()
    Column(
        Modifier.fillMaxWidth().background(c.card, CaptainCardShape).border(1.dp, if (p.isDocument) CaptainColors.line() else c.line, CaptainCardShape)
            .padding(12.dp).testTag("captain.proposta"),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        val kind = when (p.type) {
            "DEADLINE" -> "Prazo"
            "HEARING" -> "Audiência"
            "EVENT" -> "Evento"
            "TASK" -> "Tarefa"
            "DOCUMENT" -> "Minuta para revisar"
            else -> "Proposta"
        }
        Row(Modifier.semantics(mergeDescendants = true) {}, verticalAlignment = Alignment.CenterVertically) {
            Box(
                Modifier.size(32.dp).background(c.card, RoundedCornerShape(8.dp)).border(1.dp, CaptainColors.line(), RoundedCornerShape(8.dp)),
                contentAlignment = Alignment.Center,
            ) {
                Icon(sfIcon(proposalIcon(p.type)), contentDescription = null, tint = purple, modifier = Modifier.size(17.dp))
            }
            Spacer(Modifier.width(10.dp))
            Column(Modifier.weight(1f)) {
                Text(
                    kind.uppercase(BR.locale), style = Orvya.type.caption2.w(FontWeight.Medium).copy(letterSpacing = 0.4.sp),
                    color = c.graphite, maxLines = 1,
                )
                Text(p.title, style = Orvya.type.subheadline.w(FontWeight.Medium), color = c.ink, maxLines = 2, overflow = TextOverflow.Ellipsis)
                if (!p.isDocument) {
                    val whenText = listOfNotNull(p.dueDate?.let { BR.date(it) }, p.time).joinToString(" às ")
                    val line = listOfNotNull(whenText.ifEmpty { null }, p.matterTitle?.ifBlank { null }).joinToString(" · ")
                    if (line.isNotEmpty()) Text(line, style = Orvya.type.caption, color = c.graphite, maxLines = 1, overflow = TextOverflow.Ellipsis)
                } else {
                    (p.matterTitle ?: p.contactName)?.ifBlank { null }?.let {
                        Text(it, style = Orvya.type.caption, color = c.graphite, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                }
            }
        }
        if (p.isDocument) {
            p.content?.let { Text(it.take(600) + if (it.length > 600) "…" else "", style = Orvya.type.footnote, color = c.ink) }
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                PillButton("Copiar", compact = true, kind = PillKind.SECONDARY, textColor = purple) { copyToClipboard(context, p.content ?: "", p.title) }
                PillButton("Compartilhar", compact = true, kind = PillKind.SECONDARY, textColor = purple) { shareText(context, p.content ?: "", p.title) }
            }
        } else {
            PillButton("Conferir e salvar", Modifier.testTag("captain.proposta.abrir"), compact = true, kind = PillKind.CAPTAIN) { onProposal(p) }
        }
    }
}
