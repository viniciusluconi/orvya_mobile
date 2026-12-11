package net.orvya.feature.activities

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneId
import kotlinx.coroutines.launch
import net.orvya.core.files.AttachmentPicker
import net.orvya.core.files.PickedFile
import net.orvya.core.files.PickedFilesList
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.LocalNavigator
import net.orvya.core.nav.NavIcon
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.nav.ScreenSearch
import net.orvya.core.nav.SheetStyle
import net.orvya.core.nav.TopBarIconButton
import net.orvya.core.nav.rememberDismiss
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.session.SessionStore
import net.orvya.core.state.rememberActionRunner
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.theme.w
import net.orvya.core.ui.ActionIconButton
import net.orvya.core.ui.BannerView
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.DatePickerDialogView
import net.orvya.core.ui.DialogButton
import net.orvya.core.ui.DialogRole
import net.orvya.core.ui.EmptyStateView
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.FieldBlock
import net.orvya.core.ui.FieldErrorText
import net.orvya.core.ui.FilledTextField
import net.orvya.core.ui.FilledValueLabel
import net.orvya.core.ui.FormDateField
import net.orvya.core.ui.FormMultilineField
import net.orvya.core.ui.FormPicker
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.FormTextField
import net.orvya.core.ui.FormToggle
import net.orvya.core.ui.ListRow
import net.orvya.core.ui.LoadingStateView
import net.orvya.core.ui.MemberPicker
import net.orvya.core.ui.MenuButton
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.OrvyaDialog
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.OrvyaSwitch
import net.orvya.core.ui.OrvyaTextInput
import net.orvya.core.ui.PillButton
import net.orvya.core.ui.PillKind
import net.orvya.core.ui.RefreshBox
import net.orvya.core.ui.SuggestSearchList
import net.orvya.core.ui.TimePickerDialogView
import net.orvya.core.ui.dividedItems
import net.orvya.core.ui.fieldBackground
import net.orvya.core.ui.pressDim
import net.orvya.core.ui.sfIcon
import net.orvya.core.ui.OrvyaIcon
import net.orvya.feature.activities.data.ActivitiesService
import net.orvya.feature.activities.data.ActivityDetail
import net.orvya.feature.activities.data.ActivityInput
import net.orvya.feature.activities.data.ActivityModality
import net.orvya.feature.activities.data.ActivityPriority
import net.orvya.feature.activities.data.ActivityRecurrence
import net.orvya.feature.activities.data.ActivityTitleCatalogItem
import net.orvya.feature.activities.data.ActivityUploadFile
import net.orvya.feature.activities.data.addTitle
import net.orvya.feature.activities.data.article
import net.orvya.feature.activities.data.editTitle
import net.orvya.feature.activities.data.noun
import net.orvya.kit.ActivityType
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.SuggestOption
import net.orvya.kit.SuggestType
import net.orvya.kit.capitalizedFirst
import net.orvya.kit.nilIfBlank
import net.orvya.kit.toLocalDate
import net.orvya.kit.todayIn
import net.orvya.kit.userMessage
import kotlinx.coroutines.CancellationException

/** Formulário de criação e edição de tarefa, evento, prazo e audiência (`ActivityFormModal` do web). */
@Composable
internal fun ActivityFormView(request: ActivityFormRequest, onLock: (Boolean) -> Unit, onClose: () -> Unit) {
    val session = LocalSession.current
    var existing by remember { mutableStateOf<ActivityDetail?>(null) }
    var loadError by remember { mutableStateOf<Throwable?>(null) }
    var reloadToken by remember { mutableStateOf(0) }
    LaunchedEffect(reloadToken) {
        val id = request.editId ?: return@LaunchedEffect
        try {
            existing = ActivitiesService(session.client).detail(id)
            loadError = null
        } catch (e: ApiError.Cancelled) {
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            loadError = e
        }
    }
    val type = existing?.activity?.type ?: request.type
    val title = if (request.editId == null) request.type.addTitle else type.editTitle
    val current = existing
    if (request.editId == null || current != null) {
        key(current?.activity?.version, current?.id) {
            ActivityFormContent(title, type, request.context, current, onLock, onClose) {
                existing = null
                reloadToken++
            }
        }
    } else {
        OrvyaScreen(title = title, navigationIcon = NavIcon.Close("Fechar", onClose)) {
            val e = loadError
            if (e != null) ErrorStateView(e) { reloadToken++ } else LoadingStateView()
        }
    }
}

/** Campos do formulário (o estado do iOS), preenchidos uma vez por registro. */
@Stable
private class ActivityFormState {
    var titleItem by mutableStateOf<ActivityTitleCatalogItem?>(null)
    var dueEnabled by mutableStateOf(false)
    var dueDate by mutableStateOf(LocalDate.now())
    var start by mutableStateOf(Instant.now())
    var end by mutableStateOf(Instant.now())
    var hearingEndEnabled by mutableStateOf(false)
    var allDay by mutableStateOf(false)
    var taskListId by mutableStateOf("")
    var matter by mutableStateOf<SuggestOption?>(null)
    var responsible by mutableStateOf<ResponsibleChoice?>(null)
    var participants by mutableStateOf<Set<String>>(emptySet())
    var priority by mutableStateOf(0)
    var location by mutableStateOf("")
    var modality by mutableStateOf("")
    var courthouse by mutableStateOf("")
    var courtRoom by mutableStateOf("")
    var meetingUrl by mutableStateOf("")
    var alertAmount by mutableStateOf("")
    var alertUnit by mutableStateOf("HOURS")
    var externalEmails by mutableStateOf("")
    var recurrenceRule by mutableStateOf("")
    var recurrenceUntil by mutableStateOf<LocalDate?>(null)
    var description by mutableStateOf("")
    var pendingFiles by mutableStateOf<List<PickedFile>>(emptyList())
    var seededVersion = 0
    var lastGeneratedDescription = ""
    var seededPayload by mutableStateOf<ActivityInput?>(null)

    /** Mantém a duração ao mover o início. */
    fun moveStart(new: Instant) {
        end = end.plus(Duration.between(start, new))
        start = new
    }
}

private fun parseHM(time: String?): List<Int> = (time ?: "").split(":").mapNotNull { it.toIntOrNull() }

@Composable
private fun ActivityFormContent(
    screenTitle: String,
    type: ActivityType,
    context: ActivityFormContext,
    existing: ActivityDetail?,
    onLock: (Boolean) -> Unit,
    onClose: () -> Unit,
    reload: () -> Unit,
) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val scope = rememberCoroutineScope()
    val navigator = LocalNavigator.current
    val runner = rememberActionRunner()
    val zone = session.activityZone
    val timed = type == ActivityType.EVENT || type == ActivityType.HEARING
    val legacyTitle = existing?.activity?.takeIf { it.titleItemId == null }?.title
    val st = remember { ActivityFormState().also { seed(it, type, context, existing, session) } }
    val online = ActivityModality.isOnline(st.modality)
    var localErrors by remember { mutableStateOf<Map<String, String>>(emptyMap()) }
    var showRecurrence by remember { mutableStateOf(false) }
    var askScope by remember { mutableStateOf(false) }
    var confirmDiscard by remember { mutableStateOf(false) }
    var conflict by remember { mutableStateOf(false) }
    // Envio dos anexos depois de criar: a folha segue bloqueada, para um segundo toque não criar outra atividade.
    var uploading by remember { mutableStateOf(false) }

    fun error(field: String): String? = localErrors[field] ?: runner.message(field)
    fun payload(): ActivityInput = buildPayload(st, type, context, existing, legacyTitle, zone)
    val dirty = payload() != st.seededPayload || st.pendingFiles.isNotEmpty()
    DiscardGuard(dirty, runner.isRunning || uploading, onLock, onClose, confirmDiscard, { confirmDiscard = it }, "Descartar as alterações?")

    LaunchedEffect(Unit) {
        ActivityDirectory.ensure(session)
        if (type != ActivityType.TASK) return@LaunchedEffect
        try {
            val lists = ActivitiesService(session.client).taskLists()
            if (st.taskListId.isEmpty() || lists.none { it.id == st.taskListId }) {
                if (existing?.activity?.taskListId == null || st.taskListId.isEmpty()) {
                    st.taskListId = lists.firstOrNull { it.isDefault }?.id ?: lists.firstOrNull()?.id ?: ""
                    if (existing == null) st.seededPayload = st.seededPayload?.copy(taskListId = st.taskListId.nilIfBlank)
                }
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: ApiError.Cancelled) {
        } catch (e: Throwable) {
            toasts.error(e)
        }
    }

    /** Ao trocar o título, a observação padrão do item entra se a pessoa ainda não mexeu no texto. */
    fun selectTitle(item: ActivityTitleCatalogItem?) {
        if (existing != null) return
        if (st.description == st.lastGeneratedDescription) {
            val base = context.hearingSuggestion?.excerpt?.let { "Andamento do tribunal:\n$it" } ?: ""
            val next = listOfNotNull(item?.defaultDescription.nilIfBlank, base.nilIfBlank).joinToString("\n\n")
            st.description = next
            st.lastGeneratedDescription = next
        }
    }

    /** Validação local dos obrigatórios (o servidor confere tudo de novo). */
    fun validate(p: ActivityInput): Map<String, String> {
        val e = mutableMapOf<String, String>()
        val keepsLegacy = existing != null && legacyTitle != null && st.titleItem == null
        if (p.titleItemId == null && !keepsLegacy) e["titleItemId"] = "Selecione um título cadastrado."
        if (p.responsibleId == null && p.responsibleTeamId == null) e["responsibleId"] = "Obrigatório"
        if (type == ActivityType.TASK && p.taskListId == null) e["taskListId"] = "Obrigatório"
        if (type == ActivityType.DEADLINE && p.dueDate == null) e["dueDate"] = "Obrigatório"
        if (type == ActivityType.HEARING && p.matterId == null) e["matterId"] = "Obrigatório"
        val s = p.startAt
        val en = p.endAt
        if (s != null && en != null && en < s) e["endAt"] = "O término deve ser após o início"
        if (st.alertAmount.trim().isNotEmpty()) {
            val n = p.alertAmount
            if (n == null || n !in 1..365) e["alertAmount"] = "Informe de 1 a 365"
        }
        p.meetingUrl?.let { url ->
            val l = url.lowercase()
            if (!(l.startsWith("http://") || l.startsWith("https://"))) e["meetingUrl"] = "Informe um link válido, começando com http:// ou https://"
        }
        if ((p.description?.length ?: 0) > 10000) e["description"] = "Máximo de 10000 caracteres"
        p.recurrenceUntil?.let { if (it < todayIn(zone)) e["recurrenceUntil"] = "A data final deve ser futura" }
        return e
    }

    fun save(following: Boolean) {
        val p = payload()
        conflict = false
        scope.launch {
            var saved: ActivityDetail? = null
            val ok = runner.run {
                val svc = ActivitiesService(session.client)
                saved = if (existing != null) svc.update(existing.id, p, st.seededVersion, following) else svc.create(p)
            }
            val s = saved
            if (!ok || s == null) {
                if (runner.error?.code == "VERSION_CONFLICT") conflict = true
                toasts.error(runner.error?.userMessage ?: ApiError.GENERIC_MESSAGE)
                return@launch
            }
            val noun = type.noun.capitalizedFirst
            toasts.success("$noun ${if (existing == null) "adicionad" else "atualizad"}${type.article}.")
            if (existing == null && st.pendingFiles.isNotEmpty()) {
                val files = st.pendingFiles.map { ActivityUploadFile(it.name, it.data, it.mimeType) }
                uploading = true
                try {
                    ActivitiesService(session.client).uploadAttachments(s.id, files)
                    toasts.success(if (files.size > 1) "Anexos enviados." else "Anexo enviado.")
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Throwable) {
                    // A atividade já existe: os anexos podem ser reenviados no detalhe.
                    toasts.error("$noun adicionad${type.article}, mas os anexos não foram enviados: ${e.userMessage}")
                } finally {
                    uploading = false
                }
            }
            ActivityEvents.changed()
            context.onSaved?.invoke(s)
            onClose()
        }
    }

    fun submit() {
        val p = payload()
        localErrors = validate(p)
        if (localErrors.isNotEmpty()) {
            toasts.error(ApiError.VALIDATION_MESSAGE)
            return
        }
        if (existing?.activity?.isRecurring == true) {
            askScope = true
            return
        }
        save(false)
    }

    OrvyaScreen(
        title = screenTitle,
        navigationIcon = NavIcon.Close("Fechar") { if (runner.isRunning || uploading) Unit else if (dirty) confirmDiscard = true else onClose() },
        bottomBar = {
            BottomAction(if (existing == null) type.addTitle else "Salvar", loading = runner.isRunning || uploading, testTag = "activities.salvar") { submit() }
        },
    ) {
        // Como os formulários do Astrea: o título grande no alto, os campos preenchidos com o rótulo em cima e a ação
        // principal fixa embaixo; na barra, só o X de fechar.
        Column(
            Modifier.fillMaxSize().background(Orvya.colors.canvas).verticalScroll(rememberScrollState())
                .padding(start = OrvyaLayout.margin, end = OrvyaLayout.margin, top = 12.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(24.dp),
        ) {
            // Sugestão do tribunal e o aviso de conflito de versão, acima do título.
            context.hearingSuggestion?.let { s ->
                Text("Sugestão do tribunal: ${s.title}", style = Orvya.type.footnote, color = Orvya.colors.graphite)
            }
            if (conflict) {
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    BannerView("Esta atividade foi alterada por outra pessoa. Recarregue para ver a versão mais recente.", StatusTone.WARNING, "exclamationmark.triangle")
                    PillButton("Recarregar", kind = PillKind.SECONDARY, onClick = reload)
                }
            }
            TitleField(type, st.titleItem, legacyTitle, error("titleItemId") ?: error("title")) {
                navigator.push {
                    ActivityTitlePicker(type, st.titleItem, legacyTitle) { item ->
                        st.titleItem = item
                        selectTitle(item)
                    }
                }
            }
            WhenFields(type, st, zone, ::error, onRecurrence = { showRecurrence = true })
            if (type != ActivityType.TASK) AlertField(type, st, ::error)
            if (timed) PlaceFields(type, st, online, ::error)
            LinkFields(type, st, existing, ::error)
            if (type == ActivityType.EVENT) {
                FieldBlock("Enviar resumo a pessoas externas", error = error("externalEmails")) {
                    FilledTextField(
                        "E-mails separados por vírgula", st.externalEmails, { st.externalEmails = it },
                        icon = "envelope", error = error("externalEmails") != null, keyboardType = KeyboardType.Email,
                        capitalization = KeyboardCapitalization.None,
                    )
                }
            }
            FieldBlock("Observações", error = error("description")) {
                FilledTextField(
                    "Digite as observações", st.description, { st.description = it },
                    modifier = Modifier.testTag("activities.observacoes"), multiline = true, error = error("description") != null,
                )
            }
            if (existing == null) {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    FieldBlock("Anexos") {
                        PickedFilesList(st.pendingFiles, { st.pendingFiles = it })
                        AttachmentPicker(st.pendingFiles, { st.pendingFiles = it })
                    }
                    Text("Enviados depois de salvar.", style = Orvya.type.footnote, color = Orvya.colors.graphite)
                }
            }
        }
    }

    OrvyaDialog(
        visible = askScope,
        onDismiss = { askScope = false },
        title = "Editar evento recorrente",
        message = "Aplicar as alterações só a esta ocorrência ou também às próximas?",
        buttons = listOf(
            DialogButton("Somente esta") { save(false) },
            DialogButton("Esta e as próximas", testTag = "activities.escopo.proximas") { save(true) },
            DialogButton("Cancelar", DialogRole.CANCEL),
        ),
    )
    OrvyaSheet(visible = showRecurrence, onDismiss = { showRecurrence = false }) {
        RecurrenceSheet(st.recurrenceRule, st.recurrenceUntil, onClose = { showRecurrence = false }) { rule, until ->
            st.recurrenceRule = rule
            st.recurrenceUntil = until
        }
    }
}

private fun seed(st: ActivityFormState, type: ActivityType, context: ActivityFormContext, existing: ActivityDetail?, session: SessionStore) {
    val zone = session.activityZone
    val me = session.me?.user?.id
    val s = context.hearingSuggestion
    if (existing != null) {
        val a = existing.activity
        st.titleItem = a.titleItemId?.let { ActivityTitleCatalogItem(it, a.type.raw, a.title, null) }
        st.dueEnabled = a.dueDate != null
        st.dueDate = a.dueDate ?: todayIn(zone)
        st.start = a.startAt ?: ActivityClock.nextHalfHour(zone)
        st.end = a.endAt ?: st.start.plusSeconds(1800)
        st.hearingEndEnabled = a.type == ActivityType.HEARING && a.endAt != null
        st.allDay = a.allDay
        st.taskListId = a.taskListId ?: ""
        st.matter = a.matter?.let { SuggestOption(it.id, it.title, kind = "MATTER") }
            ?: a.consultation?.let { SuggestOption(it.id, it.subject, kind = "CONSULTATION") }
        st.responsible = ResponsibleChoice.of(a)
        st.participants = a.participantIds.toSet()
        st.priority = a.priority
        st.location = a.location ?: ""
        st.modality = a.modality ?: ""
        st.courthouse = a.courthouse ?: ""
        st.courtRoom = a.courtRoom ?: ""
        st.meetingUrl = a.meetingUrl ?: ""
        st.alertAmount = a.alertAmount?.toString() ?: ""
        st.alertUnit = a.alertUnit ?: if (a.type == ActivityType.DEADLINE) "DAYS" else "HOURS"
        st.externalEmails = a.externalEmails.joinToString(", ")
        st.recurrenceRule = a.recurrenceRule ?: ""
        st.recurrenceUntil = a.recurrenceUntil
        st.description = a.description ?: ""
        st.seededVersion = a.version
    } else {
        val day = s?.date ?: context.date ?: todayIn(zone)
        st.dueEnabled = type == ActivityType.DEADLINE || context.date != null
        st.dueDate = day
        val sDate = s?.date
        st.start = when {
            s != null && sDate != null -> {
                val parts = parseHM(s.time)
                ActivityClock.instant(sDate, parts.firstOrNull() ?: 9, parts.getOrNull(1) ?: 0, zone)
            }
            context.start != null -> context.start
            context.date != null -> ActivityClock.moving(ActivityClock.nextHalfHour(zone), day, zone)
            else -> ActivityClock.nextHalfHour(zone)
        }
        st.end = st.start.plusSeconds(if (type == ActivityType.HEARING) 3600 else 1800)
        st.taskListId = context.taskListId ?: ""
        st.matter = context.matter
        st.responsible = me?.let { ResponsibleChoice.User(it) }
        st.location = s?.location ?: ""
        st.modality = s?.modality ?: ""
        st.courthouse = s?.courthouse ?: ""
        st.courtRoom = s?.courtRoom ?: ""
        st.meetingUrl = s?.meetingUrl ?: ""
        st.alertUnit = if (type == ActivityType.DEADLINE) "DAYS" else "HOURS"
        st.description = s?.excerpt?.let { "Andamento do tribunal:\n$it" } ?: context.description ?: ""
        st.lastGeneratedDescription = st.description
        context.titleItem?.let { (id, name) -> st.titleItem = ActivityTitleCatalogItem(id, type.raw, name, null) }
    }
    // Remarcação sugerida pelo andamento: data, hora e local detectados no lugar dos atuais.
    if (existing != null && s != null) {
        val date = s.date
        if (date != null) {
            val parts = parseHM(s.time)
            val (h, m) = ActivityClock.hourMinute(st.start, zone)
            st.start = ActivityClock.instant(date, parts.firstOrNull() ?: h, parts.getOrNull(1) ?: (if (parts.isEmpty()) m else 0), zone)
            st.end = st.start.plusSeconds(3600)
        }
        st.hearingEndEnabled = false
        s.location?.let { st.location = it }
        s.modality?.let { st.modality = it }
        s.courthouse?.let { st.courthouse = it }
        s.courtRoom?.let { st.courtRoom = it }
        s.meetingUrl?.let { st.meetingUrl = it }
    }
    st.seededPayload = buildPayload(st, type, context, existing, existing?.activity?.takeIf { it.titleItemId == null }?.title, zone)
}

/** Corpo do pedido, com as mesmas regras de `toPayload` do web. */
private fun buildPayload(
    st: ActivityFormState,
    type: ActivityType,
    context: ActivityFormContext,
    existing: ActivityDetail?,
    legacyTitle: String?,
    zone: ZoneId,
): ActivityInput {
    val timed = type == ActivityType.EVENT || type == ActivityType.HEARING
    val online = ActivityModality.isOnline(st.modality)
    val ex = existing?.activity
    var startAt: Instant? = null
    var endAt: Instant? = null
    if (timed) {
        val startDay = st.start.toLocalDate(zone)
        startAt = if (type == ActivityType.EVENT && st.allDay) ActivityClock.instant(startDay, 0, 0, zone) else st.start
        if (type == ActivityType.EVENT) {
            endAt = if (st.allDay) ActivityClock.instant(st.end.toLocalDate(zone), 0, 0, zone) else st.end
        } else if (st.hearingEndEnabled) {
            val (h, m) = ActivityClock.hourMinute(st.end, zone)
            endAt = ActivityClock.instant(startDay, h, m, zone)
        }
    }
    val dueDate = when (type) {
        ActivityType.TASK -> if (st.dueEnabled) st.dueDate else null
        ActivityType.DEADLINE -> st.dueDate
        else -> null
    }
    val m = st.matter
    val amount = st.alertAmount.trim().toIntOrNull()
    return ActivityInput(
        type = if (existing == null) type else null,
        title = st.titleItem?.name ?: legacyTitle ?: "",
        titleItemId = st.titleItem?.id,
        description = st.description.nilIfBlank,
        priority = if (type == ActivityType.TASK) st.priority else (ex?.priority ?: st.priority),
        startAt = startAt,
        endAt = endAt,
        allDay = if (type == ActivityType.EVENT) st.allDay else false,
        dueDate = dueDate,
        location = if (timed && !online) st.location.nilIfBlank else null,
        modality = if (timed) st.modality.nilIfBlank else null,
        courthouse = if (type == ActivityType.HEARING && !online) st.courthouse.nilIfBlank else null,
        courtRoom = if (type == ActivityType.HEARING && !online) st.courtRoom.nilIfBlank else null,
        meetingUrl = if (timed && online) st.meetingUrl.nilIfBlank else null,
        alertAmount = if (type != ActivityType.TASK) amount else null,
        alertUnit = if (type != ActivityType.TASK && amount != null) (if (type == ActivityType.DEADLINE) "DAYS" else st.alertUnit) else null,
        externalEmails = if (type == ActivityType.EVENT) {
            st.externalEmails.split(',', ';', ' ', '\n').map { it.trim() }.filter { it.isNotEmpty() }
        } else ex?.externalEmails ?: emptyList(),
        responsibleId = (st.responsible as? ResponsibleChoice.User)?.id,
        responsibleTeamId = (st.responsible as? ResponsibleChoice.Team)?.id,
        participantIds = st.participants.sorted(),
        taskListId = if (type == ActivityType.TASK) st.taskListId.nilIfBlank else ex?.taskListId,
        matterId = if (m != null && m.kind != "CONSULTATION") m.id else null,
        consultationId = if (m != null && m.kind == "CONSULTATION") m.id else null,
        parentActivityId = ex?.parentActivityId ?: context.parentActivityId,
        recurrenceRule = if (type == ActivityType.EVENT) st.recurrenceRule.nilIfBlank else ex?.recurrenceRule,
        recurrenceUntil = if (type == ActivityType.EVENT && st.recurrenceRule.isNotEmpty()) st.recurrenceUntil else null,
        sourcePublicationId = if (existing == null) context.publicationId else null,
        sourceMovementId = if (existing == null) context.movementId else null,
    )
}

// MARK: - Campos

/** Título no padrão do Astrea (rótulo, texto grande e a linha embaixo), escolhido na tabela de títulos do tipo. */
@Composable
private fun TitleField(type: ActivityType, item: ActivityTitleCatalogItem?, legacyTitle: String?, message: String?, onClick: () -> Unit) {
    val c = Orvya.colors
    val text = item?.name ?: legacyTitle?.let { "$it (título atual)" }
    val label = "Título d${type.article} ${type.noun}*"
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(
            Modifier.fillMaxWidth().testTag("activities.titulo")
                .semantics { contentDescription = "$label ${text ?: "Selecione um título"}" }
                .pressDim(onClick = onClick),
        ) {
            // Só o texto, sem a barra do tipo à esquerda (como nas listas).
            Column(Modifier.weight(1f).padding(vertical = ActivityTypeBar.inset), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text(label, style = Orvya.type.subheadline, color = c.graphite)
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        text ?: "Selecione um título",
                        style = Orvya.type.title.w(FontWeight.SemiBold),
                        color = if (text == null) c.graphite else c.ink,
                        maxLines = 4,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f),
                    )
                    Spacer(Modifier.width(8.dp))
                    Icon(sfIcon("chevron.right"), contentDescription = null, tint = c.icon, modifier = Modifier.size(18.dp))
                }
                Box(Modifier.fillMaxWidth().height(2.dp).background(if (message == null) c.line else c.statusDanger))
            }
        }
        FieldErrorText(message)
    }
}

@Composable
private fun WhenFields(type: ActivityType, st: ActivityFormState, zone: ZoneId, error: (String) -> String?, onRecurrence: () -> Unit) {
    when (type) {
        ActivityType.TASK -> FieldBlock("Data", error = error("dueDate")) {
            var picking by remember { mutableStateOf(false) }
            Row(Modifier.fillMaxWidth().fieldBackground(), verticalAlignment = Alignment.CenterVertically) {
                Icon(sfIcon("calendar"), contentDescription = null, tint = Orvya.colors.icon, modifier = Modifier.size(22.dp))
                Spacer(Modifier.width(12.dp))
                if (st.dueEnabled) {
                    DateTimeChip(BR.date(st.dueDate), "Data") { picking = true }
                } else {
                    Text("Sem data", style = Orvya.type.body, color = Orvya.colors.graphite)
                }
                Spacer(Modifier.weight(1f).width(8.dp))
                OrvyaSwitch(st.dueEnabled, { st.dueEnabled = it }, Modifier.semantics { contentDescription = "Com data" })
            }
            if (picking) DatePickerDialogView(st.dueDate, onDismiss = { picking = false }) { st.dueDate = it; picking = false }
        }
        ActivityType.DEADLINE -> FieldBlock("Data limite", required = true, error = error("dueDate")) {
            DateTimeField(
                date = st.dueDate, time = null, zone = zone, testTag = "activities.dataLimite",
                onDate = { st.dueDate = it },
            )
        }
        ActivityType.EVENT -> Column(verticalArrangement = Arrangement.spacedBy(24.dp)) {
            ToggleField("Dia inteiro", "sun.max", st.allDay) { st.allDay = it }
            FieldBlock("De", required = true, error = error("startAt")) {
                DateTimeField(
                    date = st.start.toLocalDate(zone), time = if (st.allDay) null else ActivityClock.localTime(st.start, zone), zone = zone,
                    onDate = { st.moveStart(ActivityClock.moving(st.start, it, zone)) },
                    onTime = { st.moveStart(ActivityClock.withTime(st.start, it, zone)) },
                )
            }
            FieldBlock("Até", required = true, error = error("endAt")) {
                val startDay = st.start.toLocalDate(zone)
                DateTimeField(
                    date = st.end.toLocalDate(zone), time = if (st.allDay) null else ActivityClock.localTime(st.end, zone), zone = zone,
                    range = startDay..startDay.plusYears(50),
                    onDate = { d -> st.end = maxOf(st.start, ActivityClock.moving(st.end, d, zone)) },
                    onTime = { t -> st.end = maxOf(st.start, ActivityClock.withTime(st.end, t, zone)) },
                )
            }
            FieldBlock("Recorrência", error = error("recurrenceRule") ?: error("recurrenceUntil")) {
                val summary = if (st.recurrenceRule.isEmpty()) null
                else ActivityRecurrence.label(st.recurrenceRule) + (st.recurrenceUntil?.let { " até ${BR.date(it)}" } ?: "")
                FilledValueLabel(summary, "Não se repete", icon = "repeat", onClick = onRecurrence)
                if (st.recurrenceRule.isNotEmpty()) {
                    Row(
                        Modifier.heightIn(min = 44.dp).pressDim {
                            st.recurrenceRule = ""
                            st.recurrenceUntil = null
                        },
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Icon(sfIcon("xmark"), contentDescription = null, tint = Orvya.colors.statusDanger, modifier = Modifier.size(16.dp))
                        Spacer(Modifier.width(6.dp))
                        Text("Remover recorrência", style = Orvya.type.subheadline, color = Orvya.colors.statusDanger)
                    }
                }
            }
        }
        ActivityType.HEARING -> Column(verticalArrangement = Arrangement.spacedBy(24.dp)) {
            // Na audiência sem término informado, um erro do término aparece junto do início.
            val startError = error("startAt") ?: if (st.hearingEndEnabled) null else error("endAt")
            FieldBlock("Data e hora de início", required = true, error = startError) {
                DateTimeField(
                    date = st.start.toLocalDate(zone), time = ActivityClock.localTime(st.start, zone), zone = zone,
                    onDate = { st.start = ActivityClock.moving(st.start, it, zone) },
                    onTime = { st.start = ActivityClock.withTime(st.start, it, zone) },
                )
            }
            ToggleField("Informar término", "clock", st.hearingEndEnabled) { st.hearingEndEnabled = it }
            if (st.hearingEndEnabled) {
                FieldBlock("Até", error = error("endAt")) {
                    DateTimeField(
                        date = null, time = ActivityClock.localTime(st.end, zone), zone = zone, icon = "clock",
                        onTime = { st.end = ActivityClock.withTime(st.end, it, zone) },
                    )
                }
            }
        }
        ActivityType.RECORD -> Unit
    }
}

/** "Avisar com antecedência": o número num campo curto e a unidade em opções de rádio, como no Astrea. */
@Composable
private fun AlertField(type: ActivityType, st: ActivityFormState, error: (String) -> String?) {
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        FieldBlock("Avisar com antecedência", error = error("alertAmount") ?: error("alertUnit")) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                Box(Modifier.width(64.dp).fieldBackground(error("alertAmount") != null), contentAlignment = Alignment.Center) {
                    OrvyaTextInput(
                        st.alertAmount, { v -> st.alertAmount = v.filter { it.isDigit() }.take(3) }, "",
                        Modifier.fillMaxWidth().semantics { contentDescription = "Antecedência do aviso" },
                        style = Orvya.type.body.copy(textAlign = TextAlign.Center),
                        keyboardType = KeyboardType.Number,
                    )
                }
                val one = st.alertAmount == "1"
                if (type == ActivityType.DEADLINE) {
                    Text(if (one) "dia antes" else "dias antes", style = Orvya.type.body, color = Orvya.colors.ink)
                } else {
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                        RadioOption(if (one) "hora antes" else "horas antes", st.alertUnit == "HOURS") { st.alertUnit = "HOURS" }
                        RadioOption(if (one) "dia antes" else "dias antes", st.alertUnit == "DAYS") { st.alertUnit = "DAYS" }
                    }
                }
            }
        }
        Text("Em branco, sem aviso antecipado.", style = Orvya.type.footnote, color = Orvya.colors.graphite)
    }
}

/** Modalidade e, conforme ela, o link da sala virtual ou o endereço (e fórum e sala, na audiência). */
@Composable
private fun PlaceFields(type: ActivityType, st: ActivityFormState, online: Boolean, error: (String) -> String?) {
    Column(verticalArrangement = Arrangement.spacedBy(24.dp)) {
        FieldBlock("Modalidade") {
            val items = listOf(MenuItem("Selecione", checked = st.modality.isEmpty()) { st.modality = "" }) +
                ActivityModality.all.map { m -> MenuItem(ActivityModality.label(m), checked = st.modality == m) { st.modality = m } }
            MenuButton(items) { open ->
                FilledValueLabel(
                    if (st.modality.isEmpty()) null else ActivityModality.label(st.modality), "Selecione",
                    Modifier.semantics { contentDescription = "Modalidade" }, icon = "rectangle.on.rectangle", onClick = open,
                )
            }
        }
        if (online) {
            FieldBlock("Link", error = error("meetingUrl")) {
                FilledTextField(
                    "https://", st.meetingUrl, { st.meetingUrl = it }, icon = "link", error = error("meetingUrl") != null,
                    keyboardType = KeyboardType.Uri, capitalization = KeyboardCapitalization.None,
                )
            }
        } else {
            FieldBlock("Endereço ou local", error = error("location")) {
                FilledTextField("Digite o endereço ou local", st.location, { st.location = it }, icon = "mappin.and.ellipse", error = error("location") != null)
            }
            if (type == ActivityType.HEARING) {
                FieldBlock("Fórum", error = error("courthouse")) {
                    FilledTextField("Digite o fórum", st.courthouse, { st.courthouse = it }, icon = "building.columns", error = error("courthouse") != null)
                }
                FieldBlock("Sala do fórum", error = error("courtRoom")) {
                    FilledTextField("Digite a sala", st.courtRoom, { st.courtRoom = it }, icon = "door.left.hand.closed", error = error("courtRoom") != null)
                }
            }
        }
    }
}

/** Processo, responsável, envolvidos e, na tarefa, a prioridade. */
@Composable
private fun LinkFields(type: ActivityType, st: ActivityFormState, existing: ActivityDetail?, error: (String) -> String?) {
    val navigator = LocalNavigator.current
    val matterError = error("matterId") ?: error("consultationId")
    val taskOrEvent = type == ActivityType.TASK || type == ActivityType.EVENT
    // Rótulos do web: "Processo ou atendimento" na tarefa e no evento; "Processo" (obrigatório na audiência) nos demais.
    val matterLabel = if (taskOrEvent) "Processo ou atendimento" else "Processo"
    val matterPlaceholder = if (taskOrEvent) "Encontre um processo ou atendimento" else "Encontre um processo"
    val matterSearch = if (taskOrEvent) SuggestType.MATTER_OR_CONSULTATION else SuggestType.MATTER
    Column(verticalArrangement = Arrangement.spacedBy(24.dp)) {
        // Tarefa vai sempre para a lista padrão da pessoa (o backend exige uma lista; o app não mostra listas).
        if (type == ActivityType.TASK) error("taskListId")?.let { FieldErrorText(it) }
        FieldBlock(matterLabel, required = type == ActivityType.HEARING, error = matterError) {
            MatterField(matterLabel, matterSearch, matterPlaceholder, st.matter, matterError != null) { st.matter = it }
        }
        FieldBlock("Responsável", required = true, error = error("responsibleId") ?: error("responsibleTeamId")) {
            val label = when (val r = st.responsible) {
                is ResponsibleChoice.User -> ActivityDirectory.name(r.id)
                is ResponsibleChoice.Team -> ActivityDirectory.teamName(r.id) ?: existing?.activity?.responsibleTeam?.name ?: "Equipe"
                null -> null
            }
            FilledValueLabel(label, "Selecione", Modifier.testTag("activities.responsavel"), icon = "person") {
                navigator.push { ResponsibleListScreen("Responsável", st.responsible, popsOnSelect = true) { st.responsible = it } }
            }
        }
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            FieldBlock("Envolvidos", error = error("participantIds")) {
                val names = if (st.participants.isEmpty()) null else st.participants.map { ActivityDirectory.name(it) }.sorted().joinToString(", ")
                FilledValueLabel(names, "Ninguém", icon = "person.badge.plus") {
                    navigator.push { MemberPicker("Envolver mais pessoas", st.participants, { st.participants = it }) }
                }
            }
            Text("Os envolvidos veem a atividade e recebem notificações.", style = Orvya.type.footnote, color = Orvya.colors.graphite)
        }
        if (type == ActivityType.TASK) {
            // Menu suspenso no formato de campo, como a Modalidade: o campo mostra a prioridade escolhida e o menu marca a atual.
            FieldBlock("Prioridade") {
                val items = ActivityPriority.levels.map { level ->
                    MenuItem(ActivityPriority.label(level), checked = st.priority == level) { st.priority = level }
                }
                MenuButton(items) { open ->
                    FilledValueLabel(
                        ActivityPriority.label(st.priority), ActivityPriority.label(0),
                        Modifier.semantics { contentDescription = "Prioridade" }, icon = OrvyaIcon.priority, onClick = open,
                    )
                }
            }
        }
    }
}

// MARK: - Controles do formulário

/** Data e/ou hora num campo preenchido: ícone à esquerda e os seletores do sistema ao tocar. */
@Composable
internal fun DateTimeField(
    date: LocalDate?,
    time: LocalTime?,
    zone: ZoneId,
    modifier: Modifier = Modifier,
    icon: String = "calendar",
    testTag: String? = null,
    range: ClosedRange<LocalDate>? = null,
    onDate: (LocalDate) -> Unit = {},
    onTime: (LocalTime) -> Unit = {},
) {
    var pickingDate by remember { mutableStateOf(false) }
    var pickingTime by remember { mutableStateOf(false) }
    Row(
        modifier.fillMaxWidth().fieldBackground().then(if (testTag != null) Modifier.testTag(testTag) else Modifier),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(sfIcon(icon), contentDescription = null, tint = Orvya.colors.icon, modifier = Modifier.size(22.dp))
        Spacer(Modifier.width(12.dp))
        if (date != null) DateTimeChip(BR.date(date), "Data") { pickingDate = true }
        if (date != null && time != null) Spacer(Modifier.width(8.dp))
        if (time != null) DateTimeChip("%02d:%02d".format(time.hour, time.minute), "Hora") { pickingTime = true }
        Spacer(Modifier.weight(1f))
    }
    if (pickingDate && date != null) {
        DatePickerDialogView(date, range, onDismiss = { pickingDate = false }) { onDate(it); pickingDate = false }
    }
    if (pickingTime && time != null) {
        TimePickerDialogView(time, onDismiss = { pickingTime = false }) { onTime(it); pickingTime = false }
    }
}

/** Valor tocável dentro do campo (o seletor compacto do iOS). */
@Composable
private fun DateTimeChip(text: String, label: String, onClick: () -> Unit) {
    Box(
        Modifier.heightIn(min = 36.dp).clip(RoundedCornerShape(8.dp)).background(Orvya.colors.canvas)
            .semantics { contentDescription = "$label: $text" }.pressDim(onClick = onClick).padding(horizontal = 12.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(text, style = Orvya.type.body, color = Orvya.colors.ink, maxLines = 1)
    }
}

/** Chave ("Dia inteiro", "Informar término") num campo preenchido, com o ícone à esquerda. */
@Composable
private fun ToggleField(title: String, icon: String, checked: Boolean, onChange: (Boolean) -> Unit) {
    Row(Modifier.fillMaxWidth().fieldBackground().pressDim { onChange(!checked) }, verticalAlignment = Alignment.CenterVertically) {
        Icon(sfIcon(icon), contentDescription = null, tint = Orvya.colors.icon, modifier = Modifier.size(22.dp))
        Spacer(Modifier.width(12.dp))
        Text(title, style = Orvya.type.body, color = Orvya.colors.ink, modifier = Modifier.weight(1f))
        OrvyaSwitch(checked, onChange)
    }
}

/** Opção de rádio do Astrea ("horas antes", "dias antes"): o círculo preenchido em azul quando escolhida. */
@Composable
private fun RadioOption(title: String, selected: Boolean, onClick: () -> Unit) {
    Row(
        Modifier.heightIn(min = 44.dp).semantics { contentDescription = title + if (selected) ", selecionado" else "" }.pressDim(onClick = onClick),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(
            sfIcon(if (selected) "largecircle.fill.circle" else "circle"), contentDescription = null,
            tint = if (selected) Orvya.colors.buttonPrimary else Orvya.colors.icon, modifier = Modifier.size(24.dp),
        )
        Spacer(Modifier.width(8.dp))
        Text(title, style = Orvya.type.body, color = Orvya.colors.ink, maxLines = 1)
    }
}

/** Processo ou atendimento num campo preenchido, com a busca do `/suggest` em folha e o X para limpar a escolha. */
@Composable
internal fun MatterField(
    title: String,
    type: SuggestType,
    placeholder: String,
    selection: SuggestOption?,
    error: Boolean,
    onSelect: (SuggestOption?) -> Unit,
) {
    var presented by remember { mutableStateOf(false) }
    val c = Orvya.colors
    Box(Modifier.fillMaxWidth()) {
        Row(
            Modifier.fillMaxWidth().fieldBackground(error).testTag("picker.${type.raw}")
                .semantics { contentDescription = "$title: ${selection?.label ?: placeholder}" }
                .pressDim { presented = true },
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Icon(sfIcon("folder"), contentDescription = null, tint = c.icon, modifier = Modifier.size(22.dp))
            Spacer(Modifier.width(12.dp))
            Text(
                selection?.label ?: placeholder, style = Orvya.type.body, color = if (selection == null) c.graphite else c.ink,
                maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f),
            )
            Spacer(Modifier.width(8.dp))
            if (selection == null) Icon(sfIcon("chevron.right"), contentDescription = null, tint = c.icon, modifier = Modifier.size(18.dp))
            else Spacer(Modifier.width(28.dp))
        }
        if (selection != null) {
            ActionIconButton(
                "xmark.circle.fill", "Limpar ${title.lowercase()}", Modifier.align(Alignment.CenterEnd).padding(end = 4.dp), tint = c.icon,
            ) { onSelect(null) }
        }
    }
    OrvyaSheet(visible = presented, onDismiss = { presented = false }, style = SheetStyle.FORM) {
        SuggestSearchList(type, title, onClear = if (selection != null) ({ onSelect(null); presented = false }) else null) {
            onSelect(it)
            presented = false
        }
    }
}

// MARK: - Título da tabela

/** Escolha do título no catálogo do tipo, com cadastro de item novo (`ActivityTitleSelect` + `TitleItemModal`). */
@Composable
internal fun ActivityTitlePicker(
    type: ActivityType,
    initialSelection: ActivityTitleCatalogItem?,
    legacyTitle: String?,
    onSelect: (ActivityTitleCatalogItem?) -> Unit,
) {
    val session = LocalSession.current
    val dismiss = rememberDismiss()
    var selection by remember { mutableStateOf(initialSelection) }
    var items by remember { mutableStateOf<List<ActivityTitleCatalogItem>>(emptyList()) }
    var error by remember { mutableStateOf<Throwable?>(null) }
    var loading by remember { mutableStateOf(true) }
    var query by remember { mutableStateOf("") }
    var creating by remember { mutableStateOf(false) }
    var attempt by remember { mutableStateOf(0) }

    suspend fun load() {
        loading = true
        try {
            items = ActivitiesService(session.client).titleItems(type)
            error = null
            // O item provisório da edição vira o item completo (com a observação padrão).
            selection?.let { s -> items.firstOrNull { it.id == s.id }?.let { full -> selection = full } }
        } catch (e: ApiError.Cancelled) {
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            error = e
        } finally {
            loading = false
        }
    }
    LaunchedEffect(attempt) { load() }

    val q = query.trim().lowercase()
    val shown = items.filter { q.isEmpty() || it.name.lowercase().contains(q) }
    OrvyaScreen(
        title = "Título",
        search = ScreenSearch(query, { query = it }, "Buscar título"),
        actions = { TopBarIconButton("plus", "Cadastrar título", Modifier.testTag("activities.tituloNovo")) { creating = true } },
    ) {
        val e = error
        when {
            e != null && items.isEmpty() -> ErrorStateView(e) { attempt++ }
            loading && items.isEmpty() -> LoadingStateView("Carregando títulos…")
            items.isEmpty() -> EmptyStateView("Nenhum título cadastrado", "Toque em + para cadastrar o primeiro.", "text.badge.plus")
            else -> RefreshBox({ load() }) {
                androidx.compose.foundation.lazy.LazyColumn(Modifier.fillMaxSize().background(Orvya.colors.canvas)) {
                    if (legacyTitle != null) {
                        item(key = "legacy") {
                            Column {
                                ListRow { Text("$legacyTitle (título atual)", style = Orvya.type.body, color = Orvya.colors.graphite) }
                                net.orvya.core.ui.RowDivider()
                            }
                        }
                    }
                    if (shown.isEmpty()) {
                        item(key = "none") {
                            EmptyStateView("Nenhum resultado", "Nenhum título com “$query”.", "magnifyingglass")
                        }
                    }
                    dividedItems(shown, key = { it.id }) { item ->
                        ListRow(
                            Modifier.testTag("activities.tituloItem"),
                            onClick = {
                                selection = item
                                onSelect(item)
                                dismiss()
                            },
                        ) {
                            Column(Modifier.weight(1f)) {
                                Text(item.name, style = Orvya.type.body, color = Orvya.colors.ink)
                                item.defaultDescription.nilIfBlank?.let {
                                    Text(it, style = Orvya.type.caption, color = Orvya.colors.graphite, maxLines = 2, overflow = TextOverflow.Ellipsis)
                                }
                            }
                            if (selection?.id == item.id) Icon(sfIcon("checkmark"), contentDescription = "Selecionado", tint = Orvya.colors.brandPrimary)
                        }
                    }
                }
            }
        }
    }
    OrvyaSheet(visible = creating, onDismiss = { creating = false }) {
        TitleItemFormSheet(type, query, onClose = { creating = false }) { item ->
            items = (items.filter { it.id != item.id } + item).sortedWith(compareBy(java.text.Collator.getInstance(BR.locale)) { it.name })
            selection = item
            onSelect(item)
            dismiss()
        }
    }
}

/** Cadastro de item da tabela de títulos (nome e observação padrão). */
@Composable
private fun TitleItemFormSheet(type: ActivityType, initialName: String, onClose: () -> Unit, onSaved: (ActivityTitleCatalogItem) -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    var name by remember { mutableStateOf(initialName) }
    var defaultDescription by remember { mutableStateOf("") }
    var nameError by remember { mutableStateOf<String?>(null) }

    fun save() {
        val n = name.nilIfBlank
        if (n == null) { nameError = "Obrigatório"; return }
        if (n.length > 500) { nameError = "Máximo de 500 caracteres"; return }
        nameError = null
        scope.launch {
            var saved: ActivityTitleCatalogItem? = null
            val ok = runner.run { saved = ActivitiesService(session.client).createTitleItem(type, n, defaultDescription) }
            val s = saved
            if (!ok || s == null) {
                runner.error?.let { toasts.error(it.userMessage) }
                return@launch
            }
            toasts.success("Item cadastrado.")
            onSaved(s)
            onClose()
        }
    }

    OrvyaScreen(
        title = "Novo título",
        navigationIcon = NavIcon.Close("Cancelar", onClose),
        bottomBar = { BottomAction("Cadastrar título", loading = runner.isRunning, testTag = "activities.tituloNovo.salvar") { save() } },
    ) {
        OrvyaForm(enabled = !runner.isRunning) {
            FormSection("Título") {
                FormTextField("Título", name, { name = it }, Modifier.testTag("activities.tituloNovo.nome"), error = nameError ?: runner.message("name"))
            }
            FormSection("Observação padrão", footer = "Preenchida nas novas atividades deste título.") {
                FormMultilineField("Observação padrão", defaultDescription, { defaultDescription = it }, error = runner.message("defaultDescription"))
            }
        }
    }
}

// MARK: - Recorrência

@Composable
private fun RecurrenceSheet(rule: String, until: LocalDate?, onClose: () -> Unit, onSave: (String, LocalDate?) -> Unit) {
    val session = LocalSession.current
    val zone = session.activityZone
    var selected by remember { mutableStateOf(rule.ifEmpty { "WEEKLY" }) }
    var hasEnd by remember { mutableStateOf(until != null) }
    var endDate by remember { mutableStateOf(until ?: todayIn(zone).plusDays(30)) }
    var error by remember { mutableStateOf<String?>(null) }
    OrvyaScreen(
        title = "Recorrência do evento",
        navigationIcon = NavIcon.Close("Cancelar", onClose),
        bottomBar = {
            BottomAction("Salvar", testTag = "activities.recorrencia.salvar") {
                val day = if (hasEnd) endDate else null
                if (day != null && day < todayIn(zone)) {
                    error = "A data final deve ser futura"
                    return@BottomAction
                }
                onSave(selected, day)
                onClose()
            }
        },
    ) {
        OrvyaForm {
            FormSection {
                FormPicker(
                    "Repete",
                    ActivityRecurrence.all.map { ChoiceOption(it, "Repetir ${ActivityRecurrence.label(it).lowercase()}") },
                    selected, { selected = it },
                )
            }
            FormSection(footer = "Sem data, a repetição não tem fim.") {
                FormToggle("Termina em uma data", hasEnd, { hasEnd = it })
                if (hasEnd) FormDateField("Termina", endDate, { d -> if (d != null) endDate = d })
                error?.let { FieldErrorText(it, Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 6.dp)) }
            }
        }
    }
}
