package net.orvya.feature.activities

import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowCircleDown
import androidx.compose.material.icons.filled.ArrowCircleUp
import androidx.compose.material.icons.filled.DragHandle
import androidx.compose.material.icons.filled.ThumbDown
import androidx.compose.material.icons.filled.ThumbUp
import androidx.compose.material.icons.outlined.Power
import androidx.compose.material.icons.outlined.SubdirectoryArrowLeft
import androidx.compose.material.icons.outlined.ThumbDown
import androidx.compose.material.icons.outlined.ThumbUp
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneId
import java.time.ZonedDateTime
import java.time.temporal.ChronoUnit
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import net.orvya.core.session.SessionStore
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.w
import net.orvya.core.ui.TextLinkButton
import net.orvya.core.ui.sfIcon
import net.orvya.feature.activities.data.Activity
import net.orvya.feature.activities.data.ActivityPermissions
import net.orvya.feature.activities.data.ActivityStatus
import net.orvya.feature.activities.data.noun
import net.orvya.kit.ActivityType
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.LookupService
import net.orvya.kit.MemberLookup
import net.orvya.kit.SaoPaulo
import net.orvya.kit.TeamLookup
import net.orvya.kit.canCompleteActivity
import net.orvya.kit.canCreateActivity
import net.orvya.kit.canDeleteActivity
import net.orvya.kit.canEditActivity
import net.orvya.kit.capitalizedFirst
import net.orvya.kit.toLocalDate
import net.orvya.kit.userMessage

// Apoio compartilhado das telas de atividades, agenda e avisos.

/** Avisa as listas abertas que uma atividade mudou (equivale ao `invalidateActivities` do web). */
internal object ActivityEvents {
    var revision by mutableIntStateOf(0)
        private set

    fun changed() { revision += 1 }
}

/** Nomes de membros e equipes do escritório (responsável, envolvidos, quem criou), recarregados por contexto. */
internal object ActivityDirectory {
    var members by mutableStateOf<List<MemberLookup>>(emptyList())
        private set
    var teams by mutableStateOf<List<TeamLookup>>(emptyList())
        private set
    var failed by mutableStateOf(false)
        private set
    private var loadedVersion: Int? = null
    private var loadedAt: Long? = null
    private var loading = false

    val activeMembers: List<MemberLookup> get() = members.filter { it.status == null || it.status == "ACTIVE" }

    /** Equipes com membros (só elas podem responder por atividades). */
    val assignableTeams: List<TeamLookup> get() = teams.filter { it.memberIds.isNotEmpty() }

    suspend fun ensure(session: SessionStore, force: Boolean = false) {
        val fresh = loadedAt?.let { System.currentTimeMillis() - it < 300_000 } ?: false
        if (!(force || loadedVersion != session.contextVersion || !fresh) || loading) return
        loading = true
        try {
            val version = session.contextVersion
            if (loadedVersion != version) {
                members = emptyList()
                teams = emptyList()
            }
            val lookup = LookupService(session.client)
            val (mm, tt) = coroutineScope {
                val m = async { lookup.members() }
                val t = async { lookup.teams() }
                m.await() to t.await()
            }
            if (version != session.contextVersion) return
            members = mm
            teams = tt
            loadedVersion = version
            loadedAt = System.currentTimeMillis()
            failed = false
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            failed = true
        } finally {
            loading = false
        }
    }

    fun name(userId: String?): String {
        if (userId == null) return "—"
        return members.firstOrNull { it.userId == userId }?.name ?: "Usuário"
    }

    fun teamName(teamId: String?): String? {
        if (teamId == null) return null
        return teams.firstOrNull { it.id == teamId }?.name
    }

    /** Nome da equipe (sem o prefixo "Equipe") ou do usuário responsável. */
    fun responsibleName(a: Activity): String {
        a.responsibleTeam?.let { return it.name }
        teamName(a.responsibleTeamId)?.let { return it }
        return name(a.responsibleId)
    }
}

/** Fuso das regras de agenda: o da pessoa (padrão America/Sao_Paulo). */
internal val SessionStore.activityZone: ZoneId get() = me?.timeZone ?: SaoPaulo

/** Escrita bloqueada: escritório em somente leitura ou acesso de suporte só leitura. */
internal val SessionStore.activityReadOnly: Boolean get() = me?.isReadOnly ?: true

/** O que a pessoa pode fazer na atividade: as permissões do servidor (detalhe) ou a mesma matriz do shared. */
internal fun SessionStore.activityPermissions(a: Activity): ActivityPermissions {
    val m = member
    if (activityReadOnly || m == null) return ActivityPermissions.none
    a.permissions?.let { return it }
    val ref = a.ref
    return ActivityPermissions(m.canEditActivity(ref), m.canDeleteActivity(ref), m.canCompleteActivity(ref))
}

/** Tipos que a pessoa pode criar (prazo e audiência ficam fora para o colaborador). */
internal val SessionStore.creatableActivityTypes: List<ActivityType>
    get() {
        val m = member
        if (activityReadOnly || m == null) return emptyList()
        return ActivityType.scheduled.filter { m.canCreateActivity(it) }
    }

internal object ActivityClock {
    /** Instante de `hour:minute` no dia, no fuso informado. */
    fun instant(day: LocalDate, hour: Int, minute: Int, zone: ZoneId): Instant =
        day.atTime(hour.coerceIn(0, 23), minute.coerceIn(0, 59)).atZone(zone).toInstant()

    fun hourMinute(i: Instant, zone: ZoneId): Pair<Int, Int> {
        val z = i.atZone(zone)
        return z.hour to z.minute
    }

    fun localTime(i: Instant, zone: ZoneId): LocalTime = i.atZone(zone).toLocalTime().truncatedTo(ChronoUnit.MINUTES)

    /** Mesmo horário em outro dia. */
    fun moving(i: Instant, day: LocalDate, zone: ZoneId): Instant {
        val (h, m) = hourMinute(i, zone)
        return instant(day, h, m, zone)
    }

    /** Mesmo dia com outro horário. */
    fun withTime(i: Instant, time: LocalTime, zone: ZoneId): Instant = instant(i.toLocalDate(zone), time.hour, time.minute, zone)

    /** Próxima meia hora (sugestão de início de eventos e audiências). */
    fun nextHalfHour(zone: ZoneId, now: Instant = Instant.now()): Instant {
        val z = now.atZone(zone).truncatedTo(ChronoUnit.MINUTES)
        val base: ZonedDateTime = if (z.minute < 30) z.withMinute(30) else z.withMinute(0).plusHours(1)
        return base.toInstant()
    }

    /** 1 = domingo … 7 = sábado. */
    fun weekday(day: LocalDate): Int = day.dayOfWeek.value % 7 + 1

    fun startOfWeek(day: LocalDate): LocalDate = day.minusDays((weekday(day) - 1).toLong())

    fun startOfMonth(day: LocalDate): LocalDate = day.withDayOfMonth(1)

    fun endOfMonth(day: LocalDate): LocalDate = day.withDayOfMonth(day.lengthOfMonth())

    fun addingMonths(day: LocalDate, n: Int): LocalDate = startOfMonth(day).plusMonths(n.toLong())

    /** "Seg", "Ter"… (cabeçalho do mês e da semana). */
    val weekdaySymbols = listOf("Dom", "Seg", "Ter", "Qua", "Qui", "Sex", "Sáb")
}

/** Ícone do tipo nas listas e menus. */
internal val ActivityType.systemImage: String
    get() = when (this) {
        ActivityType.TASK -> "checklist"
        ActivityType.EVENT -> "calendar"
        ActivityType.DEADLINE -> "hourglass"
        ActivityType.HEARING -> "building.columns"
        ActivityType.RECORD -> "doc.text"
    }

/** Cor do tipo (faixa da agenda), dos tokens do catálogo. */
internal val ActivityType.tint: Color
    @Composable @ReadOnlyComposable
    get() {
        val c = Orvya.colors
        return when (this) {
            ActivityType.TASK -> c.brandPrimary
            ActivityType.EVENT -> c.statusSuccess
            ActivityType.DEADLINE -> c.statusDanger
            ActivityType.HEARING -> c.statusWarning
            ActivityType.RECORD -> c.graphite
        }
    }

/** Tom claro do tipo, para a barra do título no detalhe da atividade (como `lightTint` do iOS). */
internal val ActivityType.lightTint: Color
    @Composable @ReadOnlyComposable
    get() = tint.copy(alpha = 0.45f)

/**
 * Medidas da barra do tipo no detalhe da atividade: fina (2 dp), passando um pouco do título (recuo de 4 dp em cima e
 * embaixo), no tom claro do tipo, como no iOS. A lista e o formulário mostram só o texto, sem a barra.
 */
internal object ActivityTypeBar {
    val width = 2.dp
    val inset = 4.dp
}

internal object ActivityText {
    /** Data e hora de exibição (dd/mm/aaaa [HH:mm – HH:mm]), como `whenLabel` do web. */
    fun `when`(a: Activity, zone: ZoneId): String {
        val start = a.startAt
        if (a.type == ActivityType.RECORD && start != null) {
            return if (a.allDay) BR.date(start, zone) else BR.dateTime(start, zone)
        }
        if (a.hasScheduledTime && start != null) {
            val end = a.endAt?.let { " – " + BR.time(it, zone) } ?: ""
            return "${BR.date(start, zone)} ${BR.time(start, zone)}$end"
        }
        a.dueDate?.let { return BR.date(it) }
        if (start != null) return BR.date(start, zone)
        return ""
    }

    /** Horário para as linhas já agrupadas por dia ("14:30" ou "14:30 – 15:30"). */
    fun timeOnly(a: Activity, zone: ZoneId): String? {
        val start = a.startAt
        if (!a.hasScheduledTime || start == null) return null
        val end = a.endAt?.let { " – " + BR.time(it, zone) } ?: ""
        return BR.time(start, zone) + end
    }

    fun statusLabel(a: Activity): String = if (a.isLate) "Atrasada" else ActivityStatus.label(a.status)

    /** "1 dia antes", "2 horas antes". */
    fun alert(a: Activity): String? {
        val n = a.alertAmount ?: return null
        if (n <= 0) return null
        val unit = if (a.alertUnit == "HOURS") (if (n == 1) "hora" else "horas") else (if (n == 1) "dia" else "dias")
        return "$n $unit antes"
    }

    fun completionLabel(a: Activity): String {
        if (a.isOpen) return "Concluir ${a.type.noun}"
        return if (a.type == ActivityType.TASK && a.isDone) "Marcar como não concluída" else "Reabrir ${a.type.noun}"
    }

    fun plural(n: Int): String = if (n == 1) "1 atividade" else "$n atividades"

    /** Assinatura do resultado: "(Nome às dd/mm/aaaa hh:mm)". */
    fun signature(a: Activity, zone: ZoneId): String {
        val parts = mutableListOf<String>()
        a.completedById?.let { parts += ActivityDirectory.name(it) }
        a.completedAt?.let { parts += BR.dateTime(it, zone).replace(" às ", " ") }
        return if (parts.isEmpty()) "" else "(" + parts.joinToString(" às ") + ")"
    }

    /** Texto plano de um HTML simples (registros), sem marcação. */
    fun plainText(html: String?): String {
        if (html.isNullOrEmpty()) return ""
        var s = html.replace(Regex("<br\\s*/?>"), "\n")
        s = s.replace(Regex("</(p|div|li|h[1-6]|blockquote|tr)>", RegexOption.IGNORE_CASE), "\n")
        s = s.replace(Regex("<li[^>]*>", RegexOption.IGNORE_CASE), "• ")
        s = s.replace(Regex("<[^>]+>"), "")
        val entities = listOf("&nbsp;" to " ", "&lt;" to "<", "&gt;" to ">", "&quot;" to "\"", "&#39;" to "'", "&amp;" to "&")
        for ((k, v) in entities) s = s.replace(k, v)
        return s.replace(Regex("\n{3,}"), "\n\n").trim()
    }

    /** Texto simples → HTML de parágrafos (registros escritos no aparelho). */
    fun html(plain: String): String {
        fun escape(s: String) = s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
        return plain.trim().split("\n\n").joinToString("") { "<p>" + escape(it).replace("\n", "<br>") + "</p>" }
    }

    /** O HTML tem marcação além de parágrafos e quebras (negrito, listas…)? */
    fun hasRichFormatting(html: String?): Boolean {
        if (html == null) return false
        val stripped = html.replace(Regex("</?(p|br)\\s*/?>", RegexOption.IGNORE_CASE), "")
        return Regex("<[a-zA-Z]").containsMatchIn(stripped)
    }
}

/** Datas da agenda: dia da semana e mês curto, como no Astrea. */
internal object AgendaDayText {
    private val months = listOf("janeiro", "fevereiro", "março", "abril", "maio", "junho", "julho", "agosto", "setembro", "outubro", "novembro", "dezembro")
    private val shortMonths = listOf("jan.", "fev.", "mar.", "abr.", "mai.", "jun.", "jul.", "ago.", "set.", "out.", "nov.", "dez.")
    private val weekdays = listOf("domingo", "segunda-feira", "terça-feira", "quarta-feira", "quinta-feira", "sexta-feira", "sábado")

    /** "SEG", "SÁB". */
    fun weekday(day: LocalDate): String = ActivityClock.weekdaySymbols[ActivityClock.weekday(day) - 1].uppercase(BR.locale)

    /** "Novembro" (só a inicial maiúscula). */
    fun month(day: LocalDate): String = months[day.monthValue - 1].capitalizedFirst

    /** "Segunda-feira – 7 de dez." (em outro ano, "– 7 de dez. de 2027"), como a lista do Calendário do iPhone. */
    fun dayTitle(day: LocalDate, today: LocalDate): String {
        val name = weekdays[ActivityClock.weekday(day) - 1].capitalizedFirst
        val month = shortMonths[day.monthValue - 1]
        val year = if (day.year == today.year) "" else " de ${day.year}"
        return "$name – ${day.dayOfMonth} de $month$year"
    }
}

/** Selo de prioridade (ponto de exclamação na cor do nível). */
@Composable
internal fun PriorityMark(value: Int) {
    if (value <= 0) return
    val c = Orvya.colors
    val color = when (value) {
        3 -> c.statusDanger
        2 -> c.statusWarning
        else -> c.brandPrimary
    }
    Text(
        "!",
        style = Orvya.type.caption.w(FontWeight.Bold),
        color = color,
        modifier = Modifier.semantics { contentDescription = net.orvya.feature.activities.data.ActivityPriority.text(value) },
    )
}

/** Erro compacto dentro de uma seção de lista (o estado de tela inteira fica grande demais numa linha). */
@Composable
internal fun InlineRetryRow(error: Throwable, modifier: Modifier = Modifier, retry: suspend () -> Unit) {
    val scope = rememberCoroutineScope()
    Row(modifier, verticalAlignment = Alignment.CenterVertically) {
        Icon(sfIcon("exclamationmark.triangle"), contentDescription = null, tint = Orvya.colors.statusDanger, modifier = Modifier.size(16.dp))
        Spacer(Modifier.width(6.dp))
        Text(
            (error as? ApiError)?.userMessage ?: error.userMessage,
            style = Orvya.type.footnote,
            color = Orvya.colors.statusDanger,
            modifier = Modifier.weight(1f),
        )
        Spacer(Modifier.width(8.dp))
        TextLinkButton("Tentar novamente", style = Orvya.type.footnote) { scope.launch { retry() } }
    }
}

/** SF Symbols do grupo que o mapa do core não tem (votos, integração, prioridade, atividade principal). */
internal fun activityIcon(name: String): ImageVector = when (name) {
    "hand.thumbsup" -> Icons.Outlined.ThumbUp
    "hand.thumbsup.fill" -> Icons.Filled.ThumbUp
    "hand.thumbsdown" -> Icons.Outlined.ThumbDown
    "hand.thumbsdown.fill" -> Icons.Filled.ThumbDown
    "powerplug" -> Icons.Outlined.Power
    "arrow.turn.left.up" -> Icons.Outlined.SubdirectoryArrowLeft
    "equal.circle.fill" -> Icons.Filled.DragHandle
    "arrow.up.circle.fill" -> Icons.Filled.ArrowCircleUp
    "arrow.down.circle.fill" -> Icons.Filled.ArrowCircleDown
    else -> sfIcon(name)
}

/** Linha de detalhe do Astrea (o `MetaRow` do core) com um desenho qualquer no lugar do nome do SF Symbol. */
@Composable
internal fun ActivityMetaRow(icon: ImageVector, modifier: Modifier = Modifier, label: String? = null, value: @Composable () -> Unit) {
    Row(modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Icon(icon, contentDescription = null, tint = Orvya.colors.icon, modifier = Modifier.width(28.dp).size(24.dp))
        Spacer(Modifier.width(16.dp))
        androidx.compose.foundation.layout.Column(Modifier.weight(1f), verticalArrangement = androidx.compose.foundation.layout.Arrangement.spacedBy(2.dp)) {
            if (label != null) Text(label, style = Orvya.type.subheadline, color = Orvya.colors.graphite)
            androidx.compose.runtime.CompositionLocalProvider(
                androidx.compose.material3.LocalTextStyle provides Orvya.type.body,
                androidx.compose.material3.LocalContentColor provides Orvya.colors.ink,
            ) { value() }
        }
    }
}
