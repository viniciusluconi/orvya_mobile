package net.orvya.feature.activities

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import java.time.LocalDate
import java.time.ZoneId
import net.orvya.core.nav.RouteLink
import net.orvya.core.nav.AppRoute
import net.orvya.core.nav.TopBarMenuButton
import net.orvya.core.session.LocalSession
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.theme.monospacedDigits
import net.orvya.core.theme.w
import net.orvya.core.ui.MenuButton
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.OrvyaDropdown
import net.orvya.core.ui.PillButton
import net.orvya.core.ui.StatusBadge
import net.orvya.core.ui.TypeCaption
import net.orvya.core.ui.sfIcon
import net.orvya.feature.activities.data.Activity
import net.orvya.kit.BR
import net.orvya.kit.capitalizedFirst
import net.orvya.kit.nilIfBlank

/**
 * Linha de atividade das listas, no padrão do Astrea: a legenda do tipo na cor dele, o título em seminegrito e, em grafite,
 * o vínculo, a data (ou o horário) e, fora da agenda, o responsável, com os selos de situação e o resultado. Na lista por
 * dia da agenda (`bordered`) vira o bloco do Calendário do iPhone: a barra na cor do tipo à esquerda, só o título numa
 * linha, as partes (ou o assunto do atendimento) embaixo e o horário (início e fim) à direita. O toque longo abre as ações
 * (no iPhone, o deslizar e o menu de contexto).
 */
@Composable
internal fun ActivityRow(
    activity: Activity,
    center: ActivityActionCenter,
    modifier: Modifier = Modifier,
    showsDate: Boolean = true,
    bordered: Boolean = false,
    showsResponsible: Boolean = true,
) {
    val session = LocalSession.current
    val zone = session.activityZone
    var menu by remember { mutableStateOf(false) }
    val actions = activityRowActions(activity, session.activityPermissions(activity), center)
    Box(modifier.fillMaxWidth().testTag("activities.linha")) {
        RouteLink(
            AppRoute.Activity(activity.id),
            onLongClick = if (actions.isNotEmpty()) ({ menu = true }) else null,
        ) {
            Box(Modifier.weight(1f).padding(horizontal = OrvyaLayout.margin)) {
                if (bordered) BlockLabel(activity, zone) else Details(activity, zone, showsDate, bordered, showsResponsible)
            }
        }
        if (actions.isNotEmpty()) {
            Box(Modifier.align(Alignment.TopEnd)) { OrvyaDropdown(menu, { menu = false }, actions) }
        }
    }
}

/** Bloco da agenda: sem fundo, a barra fina no tom claro do tipo à esquerda, quase da altura do bloco, e o horário à direita. */
@Composable
private fun BlockLabel(a: Activity, zone: ZoneId) {
    val c = Orvya.colors
    val status = listOfNotNull(
        a.type.label,
        if (a.isDone) "Concluída" else null,
        if (a.isCanceled) "Cancelada" else null,
        if (a.isLate) "Atrasada" else null,
        if (a.isRecurring) "Recorrente" else null,
    ).joinToString(", ")
    // Como o iOS: a barra fina no tom claro do tipo, quase da altura do bloco (recuo de 4 dp), e o texto a 14 dp dela.
    Box(Modifier.fillMaxWidth().height(IntrinsicSize.Min)) {
        Box(
            Modifier.align(Alignment.CenterStart).padding(vertical = ActivityTypeBar.inset).width(ActivityTypeBar.width)
                .fillMaxHeight().background(a.type.lightTint, CircleShape),
        )
        Row(Modifier.fillMaxWidth().padding(top = 8.dp, bottom = 8.dp, start = 14.dp)) {
            Column(Modifier.weight(1f).semantics { stateDescription = status }, verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(
                    a.title,
                    style = Orvya.type.body.w(FontWeight.SemiBold).copy(textDecoration = if (a.isOpen) null else TextDecoration.LineThrough),
                    color = if (a.isOpen) c.ink else c.graphite,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                (a.matter?.title ?: a.consultation?.subject)?.let { parties ->
                    Text(parties, style = Orvya.type.subheadline, color = c.graphite, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
            Spacer(Modifier.width(12.dp))
            TimeColumn(a, zone)
        }
    }
}

/** Horário à direita do bloco: o início em cima e o fim embaixo, em grafite; sem hora marcada, "dia inteiro". */
@Composable
private fun TimeColumn(a: Activity, zone: ZoneId) {
    val c = Orvya.colors
    val start = a.startAt
    if (a.hasScheduledTime && start != null) {
        Column(horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(BR.time(start, zone), style = Orvya.type.subheadline.w(FontWeight.SemiBold).monospacedDigits(), color = c.ink, maxLines = 1)
            a.endAt?.let { Text(BR.time(it, zone), style = Orvya.type.footnote.monospacedDigits(), color = c.graphite, maxLines = 1) }
        }
    } else if (!a.isRecord) {
        Text("dia inteiro", style = Orvya.type.footnote, color = c.graphite, maxLines = 1)
    }
}

@Composable
private fun Details(a: Activity, zone: ZoneId, showsDate: Boolean, bordered: Boolean, showsResponsible: Boolean) {
    val c = Orvya.colors
    // No bloco da agenda, o horário fica na coluna da direita.
    val whenText = if (bordered && !showsDate) null else whenText(a, zone, showsDate)
    Column(Modifier.fillMaxWidth().padding(vertical = 14.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            TypeCaption(a.type.label, tint = a.type.tint, icon = a.type.systemImage)
            Spacer(Modifier.width(6.dp))
            PriorityMark(a.priority)
            Spacer(Modifier.weight(1f))
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                if (a.isDone) StatusBadge("Concluída", StatusTone.SUCCESS, filled = true)
                if (a.isCanceled) StatusBadge("Cancelada", StatusTone.DANGER, filled = true)
                if (a.isLate) StatusBadge("Atrasada", StatusTone.DANGER)
                if (a.isRecurring) {
                    Icon(sfIcon("repeat"), contentDescription = "Recorrente", tint = c.graphite, modifier = Modifier.size(14.dp))
                }
            }
        }
        Text(
            a.title,
            style = Orvya.type.body.w(FontWeight.SemiBold).copy(textDecoration = if (a.isOpen) null else TextDecoration.LineThrough),
            color = if (a.isOpen) c.ink else c.graphite,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis,
        )
        val link = a.matter?.title ?: a.consultation?.subject
        if (link != null) Text(link, style = Orvya.type.subheadline, color = c.graphite, maxLines = 2, overflow = TextOverflow.Ellipsis)
        if (a.isRecord) {
            Text(
                "Registrado por ${ActivityDirectory.name(a.createdById)} em ${BR.dateTime(a.createdAt, zone)}",
                style = Orvya.type.footnote, color = c.graphite,
            )
        }
        if (whenText != null || showsResponsible) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                if (whenText != null) {
                    Text(whenText, style = Orvya.type.subheadline, color = if (showsDate && a.isLate) c.statusDanger else c.graphite)
                }
                Spacer(Modifier.weight(1f).width(4.dp))
                if (showsResponsible) {
                    Text(ActivityDirectory.responsibleName(a), style = Orvya.type.subheadline, color = c.graphite, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
        }
        val result = a.completionResult.nilIfBlank
        if (!a.isOpen && result != null) {
            Text(
                "${if (a.isCanceled) "Motivo do cancelamento" else "Resultado"}: $result ${ActivityText.signature(a, zone)}",
                style = Orvya.type.footnote, color = c.graphite, maxLines = 3, overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

/** Data e hora (ou "Sem data"); nas listas já agrupadas por dia, só o horário ou "Dia todo". */
private fun whenText(a: Activity, zone: ZoneId, showsDate: Boolean): String? {
    if (showsDate) return ActivityText.`when`(a, zone).nilIfBlank ?: "Sem data"
    ActivityText.timeOnly(a, zone)?.let { return it }
    return if (a.isRecord) null else "Dia todo"
}

/** Itens agrupados por dia ("Sem data" por último), como a lista da agenda. */
internal data class ActivityDayGroup(val day: LocalDate?, val items: List<Activity>) {
    val id: String get() = day?.toString() ?: "sem-data"

    fun title(today: LocalDate): String {
        val d = day ?: return "Sem data"
        val base = BR.weekdayShort(d).capitalizedFirst
        if (d == today) return "Hoje, $base"
        if (d == today.plusDays(1)) return "Amanhã, $base"
        if (d == today.minusDays(1)) return "Ontem, $base"
        return base + if (d.year != today.year) " de ${d.year}" else ""
    }

    companion object {
        fun group(items: List<Activity>, zone: ZoneId): List<ActivityDayGroup> {
            val map = LinkedHashMap<String, MutableList<Activity>>()
            val days = HashMap<String, LocalDate>()
            for (a in items) {
                val d = a.scheduleDay(zone)
                val key = d?.toString() ?: "~"
                map.getOrPut(key) { mutableListOf() } += a
                if (d != null) days[key] = d
            }
            return map.keys.sorted().map { ActivityDayGroup(days[it], map[it].orEmpty()) }
        }
    }
}

/** Itens do menu "Adicionar atividade" com os tipos permitidos ao perfil. */
@Composable
internal fun addActivityItems(center: ActivityActionCenter, context: () -> ActivityFormContext): List<MenuItem> {
    val session = LocalSession.current
    return session.creatableActivityTypes.map { type ->
        MenuItem(type.label, icon = type.systemImage, testTag = "activities.novo.${type.raw}") { center.create(type, context()) }
    }
}

/** "+" do topo com os tipos que a pessoa pode criar. */
@Composable
internal fun AddActivityTopButton(center: ActivityActionCenter, context: () -> ActivityFormContext) {
    val items = addActivityItems(center, context)
    if (items.isNotEmpty()) TopBarMenuButton("plus", "Adicionar atividade", items, Modifier.testTag("activities.novo"))
}

/** Botão "Adicionar atividade" (estado inicial do módulo) com o menu dos tipos. */
@Composable
internal fun AddActivityButton(center: ActivityActionCenter, context: () -> ActivityFormContext, modifier: Modifier = Modifier) {
    val items = addActivityItems(center, context)
    if (items.isEmpty()) return
    MenuButton(items, modifier.testTag("activities.novo")) { open ->
        PillButton("Adicionar atividade", icon = "plus", compact = true, onClick = open)
    }
}
