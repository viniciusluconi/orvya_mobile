package net.orvya.feature.matters

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.ZoneId
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import net.orvya.core.nav.AppRoute
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.RouteLink
import net.orvya.core.nav.rememberDismiss
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.state.rememberActionRunner
import net.orvya.core.state.rememberPagedLoader
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.ui.AddFieldButton
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.EmptyStateView
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.FormDateField
import net.orvya.core.ui.FormDateTimeField
import net.orvya.core.ui.FormMultilineField
import net.orvya.core.ui.FormPicker
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.FormTextField
import net.orvya.core.ui.FormTimeField
import net.orvya.core.ui.FormToggle
import net.orvya.core.ui.MenuIconButton
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.RefreshBox
import net.orvya.core.ui.RowDivider
import net.orvya.core.ui.StatusBadge
import net.orvya.core.ui.sfIcon
import net.orvya.feature.matters.data.MatterActivityInput
import net.orvya.feature.matters.data.MatterActivityLabels
import net.orvya.feature.matters.data.MatterActivityQuery
import net.orvya.feature.matters.data.MatterActivityRow
import net.orvya.feature.matters.data.MatterActivityTitleItem
import net.orvya.feature.matters.data.MatterDetail
import net.orvya.feature.matters.data.MatterHTML
import net.orvya.feature.matters.data.MatterHearingSuggestion
import net.orvya.feature.matters.data.MatterRecordInput
import net.orvya.feature.matters.data.MatterTaskList
import net.orvya.feature.matters.data.MattersLinkedService
import net.orvya.kit.ActivityType
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.LookupService
import net.orvya.kit.MemberLookup
import net.orvya.kit.SuggestOption
import net.orvya.kit.SuggestType
import net.orvya.kit.canCreateActivity
import net.orvya.kit.nilIfBlank
import net.orvya.kit.parseLocalDate

/**
 * Atividades do processo (inclui os registros): sempre todas, sem filtros nem delimitações, na ordem padrão do servidor e
 * com rolagem contínua.
 */
@Composable
internal fun MatterActivitiesTab(matter: MatterDetail, refreshToken: Int, open: (MatterSheet) -> Unit) {
    val session = LocalSession.current
    val linked = remember(session.client) { MattersLinkedService(session.client) }
    val zone = session.matterZone
    // Sempre todas as atividades: o filtro inicial (ex.: "atrasadas" vindo da visão geral) não se aplica.
    val query = remember { MatterActivityQuery(status = "ALL") }
    var members by remember { mutableStateOf<List<MemberLookup>>(emptyList()) }
    val loader = rememberPagedLoader(matter.id, refreshToken, key = { it.id }) { cursor -> linked.activities(matter.id, query, cursor = cursor) }

    LaunchedEffect(Unit) {
        if (members.isEmpty()) members = runCatching { LookupService(session.client).members() }.getOrDefault(emptyList())
    }

    val createTypes = if (session.matterReadOnly) emptyList() else listOf("TASK", "EVENT", "DEADLINE", "HEARING", "RECORD").filter { t ->
        ActivityType.from(t)?.let { session.member?.canCreateActivity(it) } ?: false
    }

    fun responsibleName(a: MatterActivityRow): String? {
        a.responsibleTeam?.let { return "Equipe ${it.name}" }
        val id = a.responsibleId ?: return null
        if (id == session.me?.user?.id) return session.me?.user?.name
        return members.firstOrNull { it.userId == id }?.name
    }

    val total = loader.total
    RefreshBox({ loader.reload() }) {
        LazyColumn(Modifier.fillMaxSize().background(Orvya.colors.canvas).testTag("matters.atividades")) {
            item(key = "__header") {
                MatterSectionHeader(total?.let { if (it == 1) "1 atividade" else "${BR.integer(it)} atividades" } ?: "Atividades") {
                    if (createTypes.isNotEmpty()) {
                        MenuIconButton(
                            "plus",
                            "Adicionar atividade",
                            createTypes.map { t ->
                                MenuItem(MatterActivityLabels.type(t), icon = MatterActivityIcons.symbol(t)) {
                                    open(if (t == "RECORD") MatterSheet.Record else MatterSheet.Activity(t, null, null))
                                }
                            },
                            Modifier.testTag("matters.atividades.adicionar"),
                        )
                    }
                }
            }
            val err = loader.error
            when {
                loader.isLoading && loader.items.isEmpty() -> item(key = "__loading") { MatterRowSpinner() }
                err != null && loader.items.isEmpty() -> item(key = "__error") { Box(Modifier.fillParentMaxSize()) { ErrorStateView(err) { loader.reload() } } }
                loader.loadedOnce && loader.items.isEmpty() -> item(key = "__empty") { Box(Modifier.fillParentMaxSize()) { EmptyStateView("Nenhuma atividade", icon = "checklist") } }
            }
            itemsIndexed(loader.items, key = { _, a -> a.id }) { _, a ->
                Column {
                    RouteLink(AppRoute.Activity(a.id)) { MatterActivityRowView(a, responsibleName(a), zone) }
                    RowDivider()
                }
                LaunchedEffect(a.id) { loader.loadMoreIfNeeded(a) }
            }
            if (loader.isLoadingMore) item(key = "__more") { MatterRowSpinner() }
        }
    }
}

/** Linha da atividade: tipo, título, data (vermelha se atrasada), situação e responsável. */
@Composable
private fun MatterActivityRowView(activity: MatterActivityRow, responsibleName: String?, zone: ZoneId) {
    val c = Orvya.colors
    val whenText: String? = run {
        val s = activity.startAt
        when {
            s != null && activity.allDay != true && activity.type != "DEADLINE" -> BR.dateTime(s, zone)
            activity.dueDate != null -> BR.date(activity.dueDate)
            s != null -> BR.date(s, zone)
            else -> null
        }
    }
    Row(Modifier.padding(start = OrvyaLayout.margin, top = 12.dp, bottom = 12.dp), verticalAlignment = Alignment.Top) {
        Icon(sfIcon(MatterActivityIcons.symbol(activity.type)), contentDescription = null, tint = c.icon, modifier = Modifier.width(22.dp).size(20.dp))
        Spacer(Modifier.width(10.dp))
        Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text(
                activity.title,
                style = Orvya.type.body.copy(textDecoration = if (activity.status == "CANCELED") TextDecoration.LineThrough else null),
                color = c.ink,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
            if (activity.type == "RECORD") {
                activity.description.nilIfBlank?.let { d ->
                    Text(MatterHTML.plainText(d), style = Orvya.type.footnote, color = c.graphite, maxLines = 3, overflow = TextOverflow.Ellipsis)
                }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(MatterActivityLabels.type(activity.type), style = Orvya.type.footnote, color = c.graphite)
                if (whenText != null) Text(whenText, style = Orvya.type.footnote, color = if (activity.overdue == true) c.statusDanger else c.graphite)
            }
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                if (activity.type != "RECORD") {
                    StatusBadge(
                        if (activity.overdue == true) "Atrasada" else MatterActivityLabels.status(activity.status),
                        when {
                            activity.overdue == true -> StatusTone.DANGER
                            activity.status == "DONE" -> StatusTone.SUCCESS
                            else -> StatusTone.NEUTRAL
                        },
                    )
                }
                val p = activity.priority
                if (p != null && p > 0) {
                    StatusBadge(MatterActivityLabels.priorities.firstOrNull { it.first == p }?.second ?: "", if (p == 3) StatusTone.DANGER else StatusTone.WARNING)
                }
                if (responsibleName != null) Text(responsibleName, style = Orvya.type.caption, color = c.graphite, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
        }
    }
}

/** Instante de um dia e hora civis no fuso informado. */
private fun matterInstant(day: LocalDate, hour: Int, minute: Int, zone: ZoneId): Instant =
    LocalDateTime.of(day, java.time.LocalTime.of(hour.coerceIn(0, 23), minute.coerceIn(0, 59))).atZone(zone).toInstant()

/** Troca o dia de um instante mantendo a hora (o seletor só de data dos eventos de dia inteiro). */
private fun Instant.withDate(day: LocalDate, zone: ZoneId): Instant = atZone(zone).toLocalTime().atDate(day).atZone(zone).toInstant()

/** Prazo, audiência, tarefa ou evento já vinculado ao processo (e ao andamento de origem, quando houver). */
@Composable
internal fun MatterActivityFormView(
    matter: MatterChoice,
    type: String,
    movementId: String?,
    suggestion: MatterHearingSuggestion?,
    onSaved: () -> Unit,
) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    val zone = session.matterZone
    val linked = remember(session.client) { MattersLinkedService(session.client) }
    val typeLabel = MatterActivityLabels.type(type)

    var titleItems by remember { mutableStateOf<List<MatterActivityTitleItem>>(emptyList()) }
    var titleItemId by remember { mutableStateOf("") }
    var newTitle by remember { mutableStateOf("") }
    var creatingTitle by remember { mutableStateOf(false) }
    var taskLists by remember { mutableStateOf<List<MatterTaskList>>(emptyList()) }
    var taskListId by remember { mutableStateOf("") }
    var responsible by remember { mutableStateOf<SuggestOption?>(null) }
    var priority by remember { mutableStateOf(0) }
    var due by remember { mutableStateOf(session.matterToday()) }
    var taskDue by remember { mutableStateOf<LocalDate?>(null) }
    var start by remember { mutableStateOf(Instant.now().let { it.minusSeconds(it.epochSecond % 60) }) }
    var end by remember { mutableStateOf(start.plus(Duration.ofHours(1))) }
    var allDay by remember { mutableStateOf(false) }
    var modality by remember { mutableStateOf("") }
    var location by remember { mutableStateOf("") }
    var courthouse by remember { mutableStateOf("") }
    var courtRoom by remember { mutableStateOf("") }
    var meetingUrl by remember { mutableStateOf("") }
    var description by remember { mutableStateOf("") }
    var loadError by remember { mutableStateOf<Throwable?>(null) }
    var localErrors by remember { mutableStateOf<Map<String, String>>(emptyMap()) }

    /** Formulário preenchido com o que o andamento trouxe (data, hora, modalidade, local, link). */
    fun applySuggestion(s: MatterHearingSuggestion) {
        val item = titleItems.firstOrNull { it.name.equals(s.title, ignoreCase = true) }
        if (item != null) titleItemId = item.id else newTitle = s.title
        parseLocalDate(s.date)?.let { d ->
            val parts = (s.time ?: "09:00").split(":").mapNotNull { it.toIntOrNull() }
            start = matterInstant(d, parts.firstOrNull() ?: 9, parts.getOrNull(1) ?: 0, zone)
        }
        modality = s.modality ?: ""
        location = s.location ?: ""
        courthouse = s.courthouse ?: ""
        courtRoom = s.courtRoom ?: ""
        meetingUrl = s.meetingUrl ?: ""
        if (description.isEmpty()) s.excerpt?.let { description = it }
    }

    suspend fun prepare() {
        val me = session.me
        if (responsible == null && me != null) responsible = SuggestOption(id = me.user.id, label = me.user.name, kind = "USER")
        try {
            titleItems = linked.titleItems(type)
            if (type == "TASK") {
                taskLists = linked.taskLists()
                taskListId = taskLists.firstOrNull { it.isDefault == true }?.id ?: taskLists.firstOrNull()?.id ?: ""
            }
            loadError = null
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            loadError = e
        }
        suggestion?.let { applySuggestion(it) }
    }

    LaunchedEffect(Unit) { prepare() }

    fun selectTitle(id: String) {
        titleItemId = id
        if (description.isEmpty()) titleItems.firstOrNull { it.id == id }?.defaultDescription?.let { description = it }
    }

    fun createTitle() {
        val name = newTitle.trim()
        if (name.isEmpty()) return
        creatingTitle = true
        scope.launch {
            try {
                val item = linked.createTitleItem(type, name)
                titleItems = (titleItems + item).sortedWith(compareBy(String.CASE_INSENSITIVE_ORDER) { it.name })
                selectTitle(item.id)
                newTitle = ""
            } catch (e: ApiError.Cancelled) {
            } catch (e: ApiError) {
                toasts.error(e)
            } finally {
                creatingTitle = false
            }
        }
    }

    fun save() {
        val errs = mutableMapOf<String, String>()
        if (titleItemId.isEmpty()) errs["titleItemId"] = if (newTitle.isEmpty()) "Selecione um título cadastrado." else "Toque em Adicionar para cadastrar o título."
        if (responsible == null) errs["responsibleId"] = "Obrigatório"
        localErrors = errs
        val item = titleItems.firstOrNull { it.id == titleItemId }
        if (errs.isNotEmpty() || item == null) return
        var input = MatterActivityInput(
            type = type, title = item.name, titleItemId = item.id, description = description, priority = priority,
            matterId = matter.id, sourceMovementId = movementId ?: suggestion?.movementId,
        )
        input = if (responsible?.kind == "TEAM") input.copy(responsibleTeamId = responsible?.id) else input.copy(responsibleId = responsible?.id)
        input = when (type) {
            "DEADLINE" -> input.copy(dueDate = due)
            "TASK" -> input.copy(dueDate = taskDue, taskListId = taskListId.ifEmpty { null })
            "EVENT" -> input.copy(allDay = allDay, startAt = start, endAt = maxOf(end, start))
            else -> input.copy(
                startAt = start, modality = modality.ifEmpty { null }, location = location, courthouse = courthouse, courtRoom = courtRoom, meetingUrl = meetingUrl,
            )
        }
        val body = input
        scope.launch {
            if (!runner.run { linked.createActivity(body) }) return@launch
            toasts.success("$typeLabel adicionad${if (type == "TASK" || type == "HEARING") "a" else "o"}.")
            // A Agenda e o processo aberto mostram a atividade nova.
            MatterEvents.activitiesChanged()
            onSaved()
            dismiss()
        }
    }

    OrvyaScreen(
        title = "Adicionar ${typeLabel.lowercase()}",
        bottomBar = {
            // Fixo embaixo, com o mesmo texto do título ("Adicionar prazo", "Adicionar audiência"...).
            BottomAction("Adicionar ${typeLabel.lowercase()}", loading = runner.isRunning, testTag = "matters.atividade.salvar") { save() }
        },
    ) {
        OrvyaForm(enabled = !runner.isRunning) {
            MatterFormError(runner)
            loadError?.let { e -> FormSection { Box(Modifier.padding(vertical = 8.dp)) { ErrorStateView(e) { prepare() } } } }
            FormSection {
                MatterValueRow("Processo", matter.title)
                if (suggestion != null) MatterNote("Sugestão do tribunal: ${suggestion.title}")
            }
            FormSection("Título") {
                FormPicker(
                    "Título",
                    listOf(ChoiceOption("", "Selecione")) + titleItems.map { ChoiceOption(it.id, it.name) },
                    titleItemId,
                    { selectTitle(it) },
                    Modifier.testTag("matters.atividade.titulo"),
                )
                MatterFieldError(localErrors["titleItemId"] ?: runner.fieldMessage("titleItemId") ?: runner.fieldMessage("title"))
                FormTextField("Novo título", newTitle, { newTitle = it }, imeAction = ImeAction.Done, onImeAction = { createTitle() })
                // Campo cinza de adicionar, na linha de baixo do novo título.
                Box(Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 8.dp)) {
                    AddFieldButton("Adicionar", icon = "plus", enabled = newTitle.isNotBlank() && !creatingTitle) { createTitle() }
                }
            }
            FormSection("Data") {
                when (type) {
                    "DEADLINE" -> {
                        FormDateField("Prazo", due, { it?.let { d -> due = d } }, Modifier.testTag("matters.atividade.prazo"))
                        MatterFieldError(runner.fieldMessage("dueDate"))
                    }
                    "TASK" -> MatterOptionalDateField("Data", taskDue, { taskDue = it }, session.matterToday())
                    "EVENT" -> {
                        FormToggle("Dia inteiro", allDay, { allDay = it })
                        if (allDay) {
                            FormDateField("Início", start.atZone(zone).toLocalDate(), { it?.let { d -> start = start.withDate(d, zone) } })
                            FormDateField(
                                "Término", end.atZone(zone).toLocalDate(), { it?.let { d -> end = end.withDate(d, zone) } },
                                range = start.atZone(zone).toLocalDate()..LocalDate.of(2100, 12, 31),
                            )
                        } else {
                            FormDateTimeField("Início", start, { it?.let { v -> start = v } }, zone = zone)
                            FormDateTimeField("Término", end, { it?.let { v -> end = v } }, zone = zone)
                        }
                        MatterFieldError(runner.fieldMessage("startAt") ?: runner.fieldMessage("endAt"))
                    }
                    else -> {
                        FormDateTimeField("Data e hora", start, { it?.let { v -> start = v } }, zone = zone)
                        MatterFieldError(runner.fieldMessage("startAt"))
                    }
                }
            }
            if (type == "HEARING") {
                FormSection("Local") {
                    FormPicker(
                        "Modalidade",
                        listOf(ChoiceOption("", "Não informada")) + MatterActivityLabels.modalities.map { ChoiceOption(it.first, it.second) },
                        modality,
                        { modality = it },
                    )
                    FormTextField("Local", location, { location = it })
                    FormTextField("Fórum", courthouse, { courthouse = it })
                    FormTextField("Sala", courtRoom, { courtRoom = it })
                    FormTextField("Link da sala virtual (https://)", meetingUrl, { meetingUrl = it }, keyboardType = KeyboardType.Uri, capitalization = KeyboardCapitalization.None)
                    MatterFieldError(runner.fieldMessage("meetingUrl"))
                }
            }
            FormSection {
                MatterSuggestField("Responsável", SuggestType.RESPONSIBLE, responsible, { responsible = it }, placeholder = "Usuário ou equipe", testTag = "matters.atividade.responsavel")
                MatterFieldError(localErrors["responsibleId"] ?: runner.fieldMessage("responsibleId"))
                FormPicker("Prioridade", MatterActivityLabels.priorities.map { ChoiceOption(it.first, it.second) }, priority, { priority = it })
                // Tarefa vai para a lista padrão (obrigatória no backend), sem escolha na tela.
                if (type == "TASK") MatterFieldError(runner.fieldMessage("taskListId"))
            }
            FormSection("Descrição") {
                FormMultilineField("Observações", description, { description = it })
            }
        }
    }
}

/** Registro do processo (texto, responsável, data e hora), que só existe na aba Atividades. */
@Composable
internal fun MatterRecordFormView(matter: MatterChoice, onSaved: () -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    var text by remember { mutableStateOf("") }
    var responsibleId by remember { mutableStateOf<String?>(null) }
    var day by remember { mutableStateOf(session.matterToday()) }
    var hasTime by remember { mutableStateOf(false) }
    var time by remember { mutableStateOf(java.time.LocalTime.now(session.matterZone).withSecond(0).withNano(0)) }
    var emptyError by remember { mutableStateOf<String?>(null) }

    LaunchedEffect(Unit) { if (responsibleId == null) responsibleId = session.me?.user?.id }

    fun save() {
        if (text.isBlank()) {
            emptyError = "Obrigatório"
            return
        }
        emptyError = null
        val input = MatterRecordInput(MatterHTML.fromPlainText(text), matter.id, responsibleId, day, if (hasTime) matterTimeString(time.hour, time.minute) else null)
        val linked = MattersLinkedService(session.client)
        scope.launch {
            if (!runner.run { linked.createRecord(input) }) return@launch
            toasts.success("Registro adicionado.")
            MatterEvents.activitiesChanged()
            onSaved()
            dismiss()
        }
    }

    OrvyaScreen(
        title = "Adicionar registro",
        bottomBar = { BottomAction("Adicionar registro", loading = runner.isRunning, testTag = "matters.registro.salvar") { save() } },
    ) {
        OrvyaForm(enabled = !runner.isRunning) {
            MatterFormError(runner)
            FormSection { MatterValueRow("Processo", matter.title) }
            FormSection("Registro") {
                FormMultilineField("Texto do registro", text, { text = it }, Modifier.testTag("matters.registro.texto"), minLines = 4)
                MatterFieldError(emptyError ?: runner.fieldMessage("contentHtml"))
            }
            FormSection {
                MatterMemberField("Responsável", responsibleId, { responsibleId = it })
                FormDateField("Data", day, { it?.let { d -> day = d } })
                FormToggle("Informar hora", hasTime, { hasTime = it })
                if (hasTime) FormTimeField("Hora", time, { time = it })
            }
        }
    }
}
