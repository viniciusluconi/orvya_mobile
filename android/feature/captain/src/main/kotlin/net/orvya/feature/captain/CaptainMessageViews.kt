package net.orvya.feature.captain

import android.content.Context
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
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
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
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
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.withLink
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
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

/** Cantos do balão da pessoa. */
private val BubbleShape = RoundedCornerShape(16.dp)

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

/** Balão da pessoa, à direita: fundo azul suave e texto na cor de tinta, com a habilidade e os itens citados. */
@Composable
internal fun CaptainUserBubble(m: CaptainMessage, skillLabel: String?) {
    val c = Orvya.colors
    BoxWithConstraints(Modifier.fillMaxWidth()) {
        // Até 80% da largura, encostado à direita.
        val widest = maxWidth * 0.8f
        Row(Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}, horizontalArrangement = Arrangement.End) {
            Column(
                Modifier.widthIn(max = widest).background(c.blue100, BubbleShape).padding(horizontal = 12.dp, vertical = 8.dp)
                    .testTag("captain.pergunta"),
                verticalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                skillLabel?.let { Text("/$it", style = Orvya.type.caption.w(FontWeight.SemiBold), color = c.aiViolet) }
                if (m.content.isNotBlank()) SelectionContainer { Text(m.content, style = Orvya.type.body, color = c.ink) }
                if (m.mentions.isNotEmpty()) {
                    Text(m.mentions.joinToString("  ") { "@${it.label}" }, style = Orvya.type.caption, color = c.brandPrimary)
                }
                m.parts.filter { it.type == "attachment" }.forEach {
                    Text("Anexo: ${it.name ?: "arquivo"}", style = Orvya.type.caption, color = c.graphite)
                }
            }
        }
    }
}

/** Consulta às ferramentas (a etapa da resposta), sem os cartões de confirmação, que nunca ficam recolhidos. */
private val CaptainPart.isStep: Boolean get() = type == "tool" && approval == null

/**
 * Resposta do Captain: o cabeçalho (marca, nome e hora), as etapas concluídas numa linha recolhida, o texto em Markdown, os
 * cartões de confirmação, a etapa em andamento, as propostas e as ações (copiar, compartilhar e, na última, gerar de novo).
 * `onRegenerate`: só na última resposta, quando dá para refazer.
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
    // A etapa em andamento: a última parte, uma consulta ainda sem resumo, só enquanto a resposta chega.
    val runningIndex = if (live && m.parts.lastOrNull()?.let { it.isStep && it.summary == null } == true) m.parts.lastIndex else -1
    val done = m.parts.withIndex().filter { (i, p) -> p.isStep && i != runningIndex }.map { it.value }
    Column(Modifier.fillMaxWidth().padding(end = 16.dp).testTag("captain.resposta"), verticalArrangement = Arrangement.spacedBy(8.dp)) {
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
        if (done.isNotEmpty()) DoneSteps(done)
        m.parts.forEach { p ->
            val approval = p.approval
            when {
                p.type == "text" -> p.text?.takeIf { it.isNotBlank() }?.let { CaptainMarkdownView(it) }
                p.type == "tool" && approval != null -> ApprovalCard(approval, canAct && !live, onDecide)
            }
        }
        when {
            runningIndex >= 0 -> RunningStep(m.parts[runningIndex].label ?: "Consultando o Orvya")
            live && m.parts.none { it.type == "text" && !it.text.isNullOrBlank() } -> RunningStep("Pensando")
        }
        m.proposals.forEach { ProposalCard(it, onProposal) }
        when (m.status) {
            "STOPPED" -> Text("Resposta interrompida.", style = Orvya.type.footnote, color = c.graphite)
            "FAILED" -> Text(m.error ?: "O Captain não conseguiu responder.", style = Orvya.type.footnote, color = c.statusDanger)
        }
        if (!live && m.content.isNotBlank()) AnswerActions(m.content, onRegenerate)
    }
}

/** A etapa em andamento: o emblema no ritmo de 2 s (o `CaptainEmblem working` do web) e o rótulo da consulta. */
@Composable
private fun RunningStep(label: String) {
    Row(Modifier.semantics(mergeDescendants = true) {}.testTag("captain.etapa"), verticalAlignment = Alignment.CenterVertically) {
        CaptainEmblem(22.dp, working = true)
        Spacer(Modifier.width(8.dp))
        Text("$label…", style = Orvya.type.footnote, color = Orvya.colors.graphite)
    }
}

/** Etapas concluídas numa linha só ("Consultou o Orvya · N etapas"), que abre a lista "rótulo · resumo" ao tocar. */
@Composable
private fun DoneSteps(steps: List<CaptainPart>) {
    val c = Orvya.colors
    var open by remember { mutableStateOf(false) }
    val count = steps.size
    Column(Modifier.testTag("captain.etapas")) {
        Row(
            Modifier.heightIn(min = 32.dp)
                .semantics { stateDescription = if (open) "Lista aberta" else "Lista fechada" }
                .pressDim { open = !open },
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Icon(sfIcon("checkmark"), contentDescription = null, tint = c.graphite, modifier = Modifier.size(14.dp))
            Spacer(Modifier.width(6.dp))
            Text("Consultou o Orvya · $count ${if (count == 1) "etapa" else "etapas"}", style = Orvya.type.footnote, color = c.graphite)
            Spacer(Modifier.width(2.dp))
            Icon(sfIcon(if (open) "chevron.up" else "chevron.down"), contentDescription = null, tint = c.graphite, modifier = Modifier.size(18.dp))
        }
        if (open) {
            Column(Modifier.padding(start = 20.dp, bottom = 4.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                steps.forEach { s ->
                    Text(
                        listOfNotNull(s.label ?: "Consulta ao Orvya", s.summary?.takeIf { it.isNotBlank() }).joinToString(" · "),
                        style = Orvya.type.caption,
                        color = c.graphite,
                    )
                }
            }
        }
    }
}

private class AnswerAction(val label: String, val icon: String, val tag: String, val onClick: () -> Unit)

/**
 * Ações embaixo da resposta concluída: "Copiar", "Compartilhar" e, na última, "Gerar de novo", com ícone e texto curto em
 * cinza; sem espaço para tudo numa linha, só os ícones (com o nome para o leitor de tela).
 */
@Composable
private fun AnswerActions(content: String, onRegenerate: (() -> Unit)?) {
    val context = LocalContext.current
    val c = Orvya.colors
    val style = Orvya.type.caption
    val actions = listOfNotNull(
        AnswerAction("Copiar", "doc.on.doc", "captain.copiar") { copyToClipboard(context, CaptainMarkdown.plain(content), "Resposta do Captain") },
        AnswerAction("Compartilhar", "square.and.arrow.up", "captain.compartilhar") {
            shareText(context, CaptainMarkdown.plain(content), "Compartilhar resposta")
        },
        onRegenerate?.let { AnswerAction("Gerar de novo", "arrow.clockwise", "captain.gerarDeNovo", it) },
    )
    val measurer = rememberTextMeasurer()
    val density = LocalDensity.current
    BoxWithConstraints(Modifier.fillMaxWidth()) {
        val textWidth = with(density) { actions.sumOf { measurer.measure(it.label, style).size.width.toDp().value.toDouble() } }
        // Cada ação: ícone de 16 dp, 4 dp até o texto e 16 dp até a próxima.
        val iconsOnly = (textWidth + actions.size * 20.0 + (actions.size - 1) * 16.0) > maxWidth.value
        Row(horizontalArrangement = Arrangement.spacedBy(if (iconsOnly) 4.dp else 16.dp), verticalAlignment = Alignment.CenterVertically) {
            actions.forEach { a ->
                Row(
                    Modifier.heightIn(min = 44.dp)
                        .then(if (iconsOnly) Modifier.widthIn(min = 44.dp).semantics { contentDescription = a.label } else Modifier)
                        .pressDim(onClick = a.onClick)
                        .testTag(a.tag),
                    horizontalArrangement = Arrangement.Center,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Icon(sfIcon(a.icon), contentDescription = null, tint = c.graphite, modifier = Modifier.size(16.dp))
                    if (!iconsOnly) {
                        Spacer(Modifier.width(4.dp))
                        Text(a.label, style = style, color = c.graphite, maxLines = 1)
                    }
                }
            }
        }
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
