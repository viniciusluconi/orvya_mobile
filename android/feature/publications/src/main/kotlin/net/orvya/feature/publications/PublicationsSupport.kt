package net.orvya.feature.publications

import android.content.Context
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.dp
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import net.orvya.core.files.copyToClipboard
import net.orvya.core.nav.LocalNavigator
import net.orvya.core.nav.LocalStackDepth
import net.orvya.core.session.ToastCenter
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.ui.ProgressSpinner
import net.orvya.core.ui.RowDivider
import net.orvya.core.ui.SoftCard
import net.orvya.core.ui.StateMessageView
import net.orvya.core.ui.rowPress
import net.orvya.core.ui.sfIcon
import net.orvya.feature.publications.data.LawsuitSearch
import net.orvya.feature.publications.data.PublicationStatus
import net.orvya.kit.ActivityType
import net.orvya.kit.BR

/** Texto, destaques, datas e rótulos compartilhados pelas telas de Publicações e Monitor de buscas. */
internal object PubText {
    private val htmlTag = Regex("</?(?:p|div|span|br|table|td|tr|ul|ol|li|h[1-6]|script|style)\\b", RegexOption.IGNORE_CASE)

    /** Conteúdo importado em texto puro, sem linhas vazias acumuladas (`publicationText` do web). */
    fun plain(value: String): String {
        var text = value
        if (htmlTag.containsMatchIn(text)) {
            text = text.replace(Regex("<(script|style)[^>]*>[\\s\\S]*?</\\1>", RegexOption.IGNORE_CASE), "")
            text = text.replace(Regex("<br\\s*/?>", RegexOption.IGNORE_CASE), "\n")
            text = text.replace(Regex("</(?:p|div|tr|li|h[1-6])\\s*>", RegexOption.IGNORE_CASE), "\n")
            text = text.replace(Regex("<[^>]+>"), "")
            for ((entity, char) in listOf("&nbsp;" to " ", "&lt;" to "<", "&gt;" to ">", "&quot;" to "\"", "&#39;" to "'", "&amp;" to "&")) {
                text = text.replace(entity, char)
            }
        }
        text = text.replace("\r\n", "\n").replace("\r", "\n")
        text = text.replace(Regex("[ \\t]+\\n"), "\n")
        text = text.replace(Regex("\\n(?:[ \\t]*\\n)+"), "\n\n")
        return text.trim()
    }

    /** Trecho da lista (420 caracteres). */
    fun excerpt(value: String): String {
        val t = plain(value)
        return if (t.length > 420) t.take(420) + "…" else t
    }

    /** Contagem com a palavra no singular ou no plural ("1 processo encontrado", "3 processos encontrados"). */
    fun count(n: Int, singular: String, plural: String): String = if (n == 1) "1 $singular" else "$n $plural"

    enum class Mark { MATCH, DEADLINE, DATE }

    data class Found(val range: IntRange, val mark: Mark)

    private const val DEADLINE =
        "prazo\\s+(?:legal\\s+|comum\\s+|sucessivo\\s+)?de\\s+(?:\\d{1,3}|[a-zà-ü]+)\\s*(?:\\([a-zà-ü\\s]+\\)\\s*)?dias?(?:\\s+(?:úteis|uteis|corridos))?"
    private const val DATE = "\\b\\d{2}/\\d{2}/\\d{4}(?:,?\\s+(?:às|as)\\s+\\d{1,2}\\s*(?:h|:)\\s*\\d{0,2}(?:min)?)?"
    private const val LONG_DATE =
        "\\b\\d{1,2}\\s+de\\s+(?:janeiro|fevereiro|março|marco|abril|maio|junho|julho|agosto|setembro|outubro|novembro|dezembro)\\s+de\\s+\\d{4}"

    /** Trechos destacados: o termo pesquisado e, com `rules`, os prazos e as datas que as regras de sugestão leem. */
    fun marks(text: String, query: String?, rules: Boolean): List<Found> {
        data class Hit(val start: Int, val end: Int, val mark: Mark, val rank: Int)
        val found = mutableListOf<Hit>()
        fun collect(pattern: String, mark: Mark, rank: Int) {
            val re = Regex(pattern, setOf(RegexOption.IGNORE_CASE))
            for (m in re.findAll(text)) if (m.range.last >= m.range.first) found += Hit(m.range.first, m.range.last + 1, mark, rank)
        }
        val term = (query ?: "").trim()
        if (term.length >= 2) collect(Regex.escape(term), Mark.MATCH, 0)
        if (rules) {
            collect(DEADLINE, Mark.DEADLINE, 1)
            collect(DATE, Mark.DATE, 2)
            collect(LONG_DATE, Mark.DATE, 2)
        }
        found.sortWith(compareBy<Hit> { it.start }.thenBy { it.rank }.thenByDescending { it.end })
        val out = mutableListOf<Found>()
        var at = 0
        for (f in found) {
            if (f.start >= at) {
                out += Found(f.start until f.end, f.mark)
                at = f.end
            }
        }
        return out
    }

    /** Texto com os destaques como fundo colorido (prazos no vermelho dos prazos, datas no azul das tarefas). */
    fun highlighted(text: String, query: String?, rules: Boolean, danger: Color, brand: Color): AnnotatedString = buildAnnotatedString {
        var at = 0
        for (item in marks(text, query, rules)) {
            if (item.range.first > at) append(text.substring(at, item.range.first))
            val style = when (item.mark) {
                Mark.MATCH -> SpanStyle(background = Color.Yellow.copy(alpha = 0.35f))
                Mark.DEADLINE -> SpanStyle(background = danger.copy(alpha = 0.16f), textDecoration = TextDecoration.Underline)
                Mark.DATE -> SpanStyle(background = brand.copy(alpha = 0.14f))
            }
            pushStyle(style)
            append(text.substring(item.range.first, item.range.last + 1))
            pop()
            at = item.range.last + 1
        }
        if (at < text.length) append(text.substring(at))
    }
}

/** Datas civis e instantes no fuso da pessoa (padrão America/Sao_Paulo), para os seletores de data. */
internal object PubDates {
    /** Meio-dia no fuso, para o seletor mostrar o mesmo dia sem recuar. */
    fun noon(local: LocalDate, zone: ZoneId): Instant = local.atTime(12, 0).atZone(zone).toInstant()

    fun local(instant: Instant, zone: ZoneId): LocalDate = instant.atZone(zone).toLocalDate()

    /** Dia no fuso às 9h (horário padrão das audiências e eventos sugeridos). */
    fun nineAM(local: LocalDate, zone: ZoneId): Instant = local.atTime(9, 0).atZone(zone).toInstant()

    /** "Vence em 11/12/2026", "Até 11/12/2026" ou "18/12/2026 às 14:30" (quando da atividade nas listas). */
    fun whenText(type: String, dueDate: LocalDate?, startAt: Instant?, allDay: Boolean?, zone: ZoneId): String {
        if ((type == ActivityType.HEARING.raw || type == ActivityType.EVENT.raw) && startAt != null) {
            return if (allDay == true) BR.date(startAt, zone) else BR.dateTime(startAt, zone)
        }
        if (dueDate != null) return if (type == ActivityType.DEADLINE.raw) "Vence em ${BR.date(dueDate)}" else "Até ${BR.date(dueDate)}"
        return "Sem data"
    }
}

/** Símbolo do tipo nas listas do grupo: o mesmo das atividades, para o tipo ter um só desenho no app. */
internal val ActivityType.pubSymbol: String
    get() = when (this) {
        ActivityType.TASK -> "checklist"
        ActivityType.EVENT -> "calendar"
        ActivityType.DEADLINE -> "hourglass"
        ActivityType.HEARING -> "building.columns"
        ActivityType.RECORD -> "doc.text"
    }

internal val ActivityType.pubTone: StatusTone
    get() = when (this) {
        ActivityType.DEADLINE -> StatusTone.DANGER
        ActivityType.HEARING -> StatusTone.WARNING
        ActivityType.TASK -> StatusTone.INFO
        ActivityType.EVENT -> StatusTone.SUCCESS
        ActivityType.RECORD -> StatusTone.NEUTRAL
    }

/** Ícone redondo do tipo de atividade. */
@Composable
internal fun PubActivityTypeIcon(type: ActivityType?) {
    val t = type ?: ActivityType.TASK
    val color = t.pubTone.color()
    Box(Modifier.size(28.dp).background(color.copy(alpha = 0.12f), CircleShape), contentAlignment = Alignment.Center) {
        Icon(sfIcon(t.pubSymbol), contentDescription = null, tint = color, modifier = Modifier.size(15.dp))
    }
}

internal val PublicationStatus.tone: StatusTone
    get() = when (this) {
        PublicationStatus.RECEIVED -> StatusTone.INFO
        PublicationStatus.ASSIGNED -> StatusTone.SUCCESS
        PublicationStatus.REJECTED -> StatusTone.NEUTRAL
    }

internal val LawsuitSearch.Tone.statusTone: StatusTone
    get() = when (this) {
        LawsuitSearch.Tone.SUCCESS -> StatusTone.SUCCESS
        LawsuitSearch.Tone.WARNING -> StatusTone.WARNING
        LawsuitSearch.Tone.DANGER -> StatusTone.DANGER
        LawsuitSearch.Tone.INFO -> StatusTone.INFO
        LawsuitSearch.Tone.NEUTRAL -> StatusTone.NEUTRAL
    }

/** Copia para a área de transferência com retorno visual. */
internal fun pubCopy(context: Context, text: String, message: String, toasts: ToastCenter) {
    copyToClipboard(context, text)
    toasts.success(message)
}

/** Conteúdo para módulo fora do plano ou sem permissão (o servidor também recusa). */
@Composable
internal fun PubLockedView(title: String, message: String) {
    StateMessageView(title, message, "lock", Modifier.testTag("state.locked"))
}

/** Indicador sobre a tela durante uma operação longa (o `ProgressView` em cartão do iOS). */
@Composable
internal fun PubBusyOverlay(message: String? = null) {
    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        SoftCard(Modifier.padding(horizontal = 48.dp), padding = 20.dp) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                ProgressSpinner()
                if (message != null) {
                    Spacer(Modifier.width(12.dp))
                    Text(message, style = Orvya.type.subheadline, color = Orvya.colors.ink)
                }
            }
        }
    }
}

/** Texto de apoio numa linha de formulário, com a divisória embaixo (os `Text` de nota dentro das seções do iOS). */
@Composable
internal fun PubNoteRow(text: String, color: Color = Orvya.colors.graphite, icon: String? = null, divider: Boolean = true, modifier: Modifier = Modifier) {
    Column(modifier.fillMaxWidth()) {
        Row(
            Modifier.fillMaxWidth().heightIn(min = 44.dp).padding(horizontal = OrvyaLayout.margin, vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            if (icon != null) {
                Icon(sfIcon(icon), contentDescription = null, tint = color, modifier = Modifier.size(18.dp))
                Spacer(Modifier.width(10.dp))
            }
            Text(text, style = Orvya.type.footnote, color = color, modifier = Modifier.weight(1f))
        }
        if (divider) RowDivider()
    }
}

/** Aviso dentro de uma linha da lista (o `LawsuitNotice` do iOS). */
@Composable
internal fun LawsuitNotice(text: String, tone: StatusTone = StatusTone.WARNING, icon: String = "exclamationmark.triangle", divider: Boolean = true) {
    PubNoteRow(text, color = if (tone == StatusTone.NEUTRAL) Orvya.colors.graphite else tone.color(), icon = icon, divider = divider)
}

/** Seção recolhível (o `DisclosureGroup` do iOS): título com a seta e o conteúdo embaixo. */
@Composable
internal fun PubDisclosure(
    title: String,
    expanded: Boolean,
    onToggle: () -> Unit,
    modifier: Modifier = Modifier,
    content: @Composable ColumnScope.() -> Unit,
) {
    Column(modifier.fillMaxWidth()) {
        Row(
            Modifier.fillMaxWidth().rowPress { onToggle() }.heightIn(min = 48.dp).padding(horizontal = OrvyaLayout.margin, vertical = 11.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(title, style = Orvya.type.body, color = Orvya.colors.ink, modifier = Modifier.weight(1f))
            Icon(
                sfIcon("chevron.right"),
                contentDescription = if (expanded) "Recolher" else "Expandir",
                tint = Orvya.colors.brandPrimary,
                modifier = Modifier.size(18.dp).rotate(if (expanded) 90f else 0f),
            )
        }
        if (expanded) {
            Column(Modifier.fillMaxWidth().padding(start = OrvyaLayout.margin, end = OrvyaLayout.margin, bottom = 12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                content()
            }
        }
        RowDivider()
    }
}

/** Barra de progresso fina (o `ProgressView(value:)` do iOS). */
@Composable
internal fun PubProgressBar(fraction: Double, color: Color, modifier: Modifier = Modifier) {
    val shape = RoundedCornerShape(3.dp)
    Box(modifier.fillMaxWidth().heightIn(min = 6.dp).background(Orvya.colors.soft, shape)) {
        Box(Modifier.fillMaxWidth(fraction.toFloat().coerceIn(0f, 1f)).heightIn(min = 6.dp).background(color, shape))
    }
}

/**
 * Executa `action` quando a tela volta a ficar no topo da pilha (o `onAppear` do iOS ao voltar de uma tela empilhada por
 * cima, como uma atividade aberta a partir da publicação).
 */
@Composable
internal fun OnReturnToTop(action: suspend () -> Unit) {
    val nav = LocalNavigator.current
    val myDepth = LocalStackDepth.current
    val current by rememberUpdatedState(action)
    var covered by remember { mutableStateOf(false) }
    val depth = nav.depth
    LaunchedEffect(depth) {
        if (depth > myDepth) {
            covered = true
        } else if (covered && depth == myDepth) {
            covered = false
            current()
        }
    }
}

/** "MARIA DA SILVA x BANCO" → "Maria da Silva x Banco" (`formatNameCase` do shared, simplificado: preposições em minúsculas). */
internal fun lawsuitNameCase(value: String?): String {
    if (value.isNullOrEmpty()) return ""
    val letters = value.filter { it.isLetter() }
    if (letters.isEmpty() || letters != letters.uppercase(BR.locale)) return value
    val small = setOf("da", "de", "do", "das", "dos", "e", "x", "em", "na", "no", "a", "o")
    return value.lowercase(BR.locale).split(" ").mapIndexed { i, w ->
        when {
            i > 0 && w in small -> w
            w.length <= 3 && w.contains(".") && w == w.lowercase(BR.locale) -> w.uppercase(BR.locale)
            else -> w.take(1).uppercase(BR.locale) + w.drop(1)
        }
    }.joinToString(" ")
}

/** Aviso usado pelas operações do Monitor ao remover uma busca. */
internal const val LAWSUIT_REMOVE_MESSAGE =
    "A busca será interrompida e seu histórico será removido. Processos já importados continuam cadastrados e monitorados."
