package net.orvya.feature.matters

import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import java.time.LocalDate
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.BottomSecondaryAction
import net.orvya.core.nav.NavIcon
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.TopBarIconButton
import net.orvya.core.nav.rememberDismiss
import net.orvya.core.session.LocalSession
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.FormButton
import net.orvya.core.ui.FormDateField
import net.orvya.core.ui.FormPicker
import net.orvya.core.ui.FormRow
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.FormToggle
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.SegmentedControl
import net.orvya.feature.matters.data.MatterFilters
import net.orvya.feature.matters.data.MatterLabels
import net.orvya.feature.matters.data.MatterPeriodFilter
import net.orvya.kit.LookupService
import net.orvya.kit.MemberLookup
import net.orvya.kit.SuggestOption
import net.orvya.kit.SuggestType

private val periodPresets = listOf(
    Triple("today", "Hoje", 0L), Triple("7", "Últimos 7 dias", 7L), Triple("30", "Últimos 30 dias", 30L),
    Triple("60", "Últimos 60 dias", 60L), Triple("90", "Últimos 90 dias", 90L),
)

/**
 * Filtros da lista de processos (situação, tipo, período, pessoas, vínculo com o tribunal e grau), aplicados ao tocar em
 * Aplicar filtros.
 */
@Composable
internal fun MatterFiltersSheet(initial: MatterFilters, initialLabels: Map<String, String>, onApply: (MatterFilters, Map<String, String>) -> Unit) {
    val session = LocalSession.current
    val dismiss = rememberDismiss()
    val today = session.matterToday()

    var f by remember { mutableStateOf(initial) }
    val labels = remember { initialLabels }
    var personKind by remember {
        mutableStateOf(if (initial.clientIds.isNotEmpty()) "CLIENT" else if (initial.teamId != null) "TEAM" else "RESPONSIBLE")
    }
    var periodKind by remember { mutableStateOf(initial.lastMovement?.kind ?: "LAST_MOVEMENT") }
    var preset by remember { mutableStateOf(if (initial.lastMovement?.from != null || initial.lastMovement?.to != null) "custom" else "") }
    var from by remember { mutableStateOf(initial.lastMovement?.from ?: today) }
    var to by remember { mutableStateOf(initial.lastMovement?.to ?: today) }
    var responsible by remember { mutableStateOf(initial.responsibleIds.firstOrNull()) }
    var client by remember { mutableStateOf(initial.clientIds.firstOrNull()?.let { SuggestOption(id = it, label = initialLabels["client:$it"] ?: "Cliente") }) }
    var team by remember { mutableStateOf(initial.teamId?.let { SuggestOption(id = it, label = initialLabels["team:$it"] ?: "Equipe") }) }
    var members by remember { mutableStateOf<List<MemberLookup>>(emptyList()) }

    LaunchedEffect(Unit) { members = runCatching { LookupService(session.client).members() }.getOrDefault(emptyList()) }

    fun reset() {
        f = MatterFilters.DEFAULT
        personKind = "RESPONSIBLE"
        periodKind = "LAST_MOVEMENT"
        preset = ""
        responsible = null
        client = null
        team = null
    }

    fun memberName(id: String): String {
        if (id == session.me?.user?.id) return session.me?.user?.name ?: ""
        return members.firstOrNull { it.userId == id }?.name ?: labels["user:$id"] ?: ""
    }

    fun apply() {
        var out = f
        out = when (preset) {
            "" -> out.copy(lastMovement = if (periodKind == "NO_MOVEMENT") MatterPeriodFilter(periodKind) else null)
            // "Até o dia" antes de "Do dia": vale o próprio dia inicial.
            "custom" -> out.copy(lastMovement = MatterPeriodFilter(periodKind, from, maxOf(from, to)))
            else -> {
                val days = periodPresets.firstOrNull { it.first == preset }?.third ?: 0L
                out.copy(lastMovement = MatterPeriodFilter(periodKind, today.minusDays(days), today))
            }
        }
        out = out.copy(responsibleIds = emptyList(), clientIds = emptyList(), teamId = null)
        val newLabels = labels.toMutableMap()
        when (personKind) {
            "CLIENT" -> client?.let { c ->
                out = out.copy(clientIds = listOf(c.id))
                newLabels["client:${c.id}"] = c.label
            }
            "TEAM" -> team?.let { t ->
                out = out.copy(teamId = t.id)
                newLabels["team:${t.id}"] = t.label
            }
            else -> responsible?.let { r ->
                out = out.copy(responsibleIds = listOf(r))
                newLabels["user:$r"] = memberName(r)
            }
        }
        onApply(out, newLabels)
        dismiss()
    }

    OrvyaScreen(
        title = "Filtros",
        // Como os formulários do Astrea: voltar no topo e as ações em largura total embaixo.
        navigationIcon = NavIcon.None,
        leading = { TopBarIconButton("chevron.left", "Voltar", Modifier.testTag("matters.filtro.voltar")) { dismiss() } },
        bottomBar = {
            // "Limpar" não apaga dados: botão cinza, sem o vermelho das ações destrutivas.
            BottomSecondaryAction("Limpar", testTag = "matters.filtro.limpar") { reset() }
            BottomAction("Aplicar filtros", testTag = "matters.filtro.aplicar") { apply() }
        },
    ) {
        OrvyaForm {
            FormSection("Situação") {
                FormRow {
                    SegmentedControl(
                        MatterLabels.statuses.map { ChoiceOption(it.first, it.second) },
                        f.status,
                        { f = f.copy(status = it) },
                        Modifier.weight(1f).testTag("matters.filtro.situacao"),
                    )
                }
            }
            FormSection("Tipo") {
                // Tipos marcados: um só filtra; nenhum ou os dois mostram todos.
                FormToggle("Judicial", f.type == "LAWSUIT", { on -> f = f.copy(type = if (on) "LAWSUIT" else if (f.type == "LAWSUIT") "ALL" else f.type) })
                FormToggle("Extrajudicial", f.type == "CASE", { on -> f = f.copy(type = if (on) "CASE" else if (f.type == "CASE") "ALL" else f.type) })
                FormToggle("Processos importantes", f.important == true, { f = f.copy(important = if (it) true else null) })
            }
            FormSection("Período") {
                FormPicker("Tipo de data", MatterLabels.lastMovementKinds.map { ChoiceOption(it.first, it.second) }, periodKind, { periodKind = it })
                FormPicker(
                    "Período",
                    listOf(ChoiceOption("", "Qualquer data")) + periodPresets.map { ChoiceOption(it.first, it.second) } + ChoiceOption("custom", "Definir"),
                    preset,
                    { preset = it },
                )
                if (preset == "custom") {
                    FormDateField("Do dia", from, { it?.let { d -> from = d } })
                    FormDateField("Até o dia", to, { it?.let { d -> to = d } }, range = from..LocalDate.of(2100, 12, 31))
                }
            }
            FormSection("Pessoas") {
                FormPicker(
                    "Filtrar por",
                    listOf(ChoiceOption("RESPONSIBLE", "Responsável"), ChoiceOption("CLIENT", "Cliente"), ChoiceOption("TEAM", "Equipe")),
                    personKind,
                    { personKind = it },
                )
                when (personKind) {
                    "CLIENT" -> MatterSuggestField("Cliente", SuggestType.CONTACT, client, { client = it }, placeholder = "Todos")
                    "TEAM" -> MatterSuggestField("Equipe", SuggestType.TEAM, team, { team = it }, placeholder = "Todas")
                    else -> {
                        MatterMemberField("Responsável", responsible, { responsible = it })
                        if (responsible != null) FormButton("Todos os responsáveis") { responsible = null }
                    }
                }
            }
            FormSection("Vínculo com o tribunal") {
                MatterLabels.monitorStatuses.forEach { (value, label) ->
                    FormToggle(label, value in f.monitorStatus, { on ->
                        val rest = f.monitorStatus - value
                        f = f.copy(monitorStatus = if (on) rest + value else rest)
                    })
                }
            }
            FormSection("Grau do processo") {
                FormPicker(
                    "Grau",
                    MatterLabels.instances.filter { it.first != "OTHER" }.map { ChoiceOption(it.first, it.second) } + ChoiceOption("ALL", "Todos"),
                    f.instances.firstOrNull() ?: "ALL",
                    { f = f.copy(instances = if (it == "ALL") emptyList() else listOf(it)) },
                )
            }
        }
    }
}
