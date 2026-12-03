package net.orvya.feature.activities

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDefaults
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberDatePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneOffset
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import net.orvya.core.files.AttachmentPicker
import net.orvya.core.files.FilePreviewOverlay
import net.orvya.core.files.PickedFile
import net.orvya.core.files.openUrl
import net.orvya.core.files.rememberFilePreviewer
import net.orvya.core.nav.AppRoute
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.BottomSecondaryAction
import net.orvya.core.nav.OrvyaActionSheet
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.RouteLink
import net.orvya.core.nav.SheetAction
import net.orvya.core.nav.TopBarIconButton
import net.orvya.core.nav.rememberDismiss
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.w
import net.orvya.core.ui.ConfirmDeleteDialog
import net.orvya.core.ui.DateChip
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.FieldBlock
import net.orvya.core.ui.FilledTextField
import net.orvya.core.ui.ListRow
import net.orvya.core.ui.LoadingStateView
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.MetaRow
import net.orvya.core.ui.OrvyaDropdown
import net.orvya.core.ui.OrvyaIcon
import net.orvya.core.ui.ProgressSpinner
import net.orvya.core.ui.RefreshBox
import net.orvya.core.ui.RowDivider
import net.orvya.core.ui.SectionHeader
import net.orvya.core.ui.TextLinkButton
import net.orvya.core.ui.TimePickerDialogView
import net.orvya.core.ui.pressDim
import net.orvya.core.ui.sfIcon
import net.orvya.feature.activities.data.ActivitiesService
import net.orvya.feature.activities.data.Activity
import net.orvya.feature.activities.data.ActivityAttachment
import net.orvya.feature.activities.data.ActivityBreadcrumb
import net.orvya.feature.activities.data.ActivityDetail
import net.orvya.feature.activities.data.ActivityModality
import net.orvya.feature.activities.data.ActivityPermissions
import net.orvya.feature.activities.data.ActivityPriority
import net.orvya.feature.activities.data.ActivityQuickPatch
import net.orvya.feature.activities.data.ActivityRecurrence
import net.orvya.feature.activities.data.ActivityReschedulePreset
import net.orvya.feature.activities.data.ActivityUploadFile
import net.orvya.feature.activities.data.noun
import net.orvya.kit.ActivityType
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.nilIfBlank
import net.orvya.kit.toLocalDate
import net.orvya.kit.todayIn

/**
 * Página da atividade (`ActivityOverlay` do web) no padrão do Astrea: no topo, só o título (com a barra na cor do tipo), o
 * selo da data e as linhas de dados; depois as observações, o resultado e os anexos. Concluir e cancelar ficam fixos
 * embaixo, editar fica no topo e as demais ações na folha do "…". Registros mostram só o texto, os anexos, a data e quem
 * registrou.
 */
@Composable
internal fun ActivityDetailScreen(id: String) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val scope = rememberCoroutineScope()
    val dismiss = rememberDismiss()
    val center = rememberActivityActionCenter()
    val previewer = rememberFilePreviewer()
    var detail by remember { mutableStateOf<ActivityDetail?>(null) }
    var loadError by remember { mutableStateOf<Throwable?>(null) }
    var notes by remember { mutableStateOf("") }
    var notesSeed by remember { mutableStateOf("") }
    var savingNotes by remember { mutableStateOf(false) }
    var uploading by remember { mutableStateOf(false) }
    var removingAttachment by remember { mutableStateOf<ActivityAttachment?>(null) }
    var showActions by remember { mutableStateOf(false) }

    fun apply(d: ActivityDetail) {
        if (d.id != id) return
        detail = d
        if (notes == notesSeed || !(d.permissions.canEdit && !session.activityReadOnly)) {
            notes = d.activity.description ?: ""
            notesSeed = notes
        }
    }

    suspend fun load() {
        try {
            apply(ActivitiesService(session.client).detail(id))
            loadError = null
        } catch (e: ApiError.Cancelled) {
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            if (detail == null || (e as? ApiError)?.isNotFound == true) {
                detail = null
                loadError = e
            }
        }
    }

    SideEffect {
        // Só fecha quando a excluída é esta atividade.
        center.onDeleted = { deleted -> if (deleted.id == id) dismiss() }
        center.onUpdated = { d -> apply(d) }
    }
    LaunchedEffect(Unit) { ActivityDirectory.ensure(session) }
    LaunchedEffect(ActivityEvents.revision) { load() }

    fun perms(d: ActivityDetail): ActivityPermissions = if (session.activityReadOnly) ActivityPermissions.none else d.permissions

    fun sheetActions(d: ActivityDetail, p: ActivityPermissions): List<SheetAction> {
        val a = d.activity
        val actions = mutableListOf<SheetAction>()
        // Reagendar e alterar responsável ficam nas próprias linhas do cabeçalho.
        if (p.canEdit && !a.isRecord) actions += SheetAction("Alterar prioridade", OrvyaIcon.priority) { center.priorityTarget = a }
        if (p.canDelete) actions += SheetAction("Excluir", OrvyaIcon.delete, destructive = true, testTag = "activities.excluir") { center.delete(a) }
        return actions
    }

    fun saveNotes(d: ActivityDetail) {
        savingNotes = true
        scope.launch {
            val svc = ActivitiesService(session.client)
            try {
                val saved = svc.updateDescription(d.id, notes.nilIfBlank, d.activity.version)
                notesSeed = saved.activity.description ?: ""
                notes = notesSeed
                detail = saved
                toasts.success("Observações salvas.")
                ActivityEvents.changed()
            } catch (e: CancellationException) {
                throw e
            } catch (e: ApiError) {
                toasts.error(e)
                if (e.code == "VERSION_CONFLICT") {
                    runCatching { svc.detail(d.id) }.getOrNull()?.let { fresh ->
                        // Mantém o texto digitado; a próxima tentativa usa a versão nova.
                        val typed = notes
                        detail = fresh
                        notesSeed = fresh.activity.description ?: ""
                        notes = typed
                    }
                }
            } catch (e: Throwable) {
                toasts.error(e)
            } finally {
                savingNotes = false
            }
        }
    }

    fun upload(d: ActivityDetail, files: List<PickedFile>) {
        if (files.isEmpty()) return
        uploading = true
        scope.launch {
            try {
                ActivitiesService(session.client).uploadAttachments(d.id, files.map { ActivityUploadFile(it.name, it.data, it.mimeType) })
                toasts.success(if (files.size > 1) "Anexos enviados." else "Anexo enviado.")
                load()
                ActivityEvents.changed()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Throwable) {
                toasts.error(e)
            } finally {
                uploading = false
            }
        }
    }

    val d = detail
    val p = d?.let { perms(it) } ?: ActivityPermissions.none
    val a = d?.activity
    val busy = a != null && a.id in center.busyIds
    OrvyaScreen(
        // Carregada, a barra fica só com os botões: o título está no cabeçalho do conteúdo, como no Astrea.
        title = if (d == null) "Atividade" else "",
        actions = {
            if (d != null && a != null) {
                if (p.canEdit) TopBarIconButton(OrvyaIcon.edit, "Editar", Modifier.testTag("activities.editar")) { center.edit(a) }
                // O "…" só aparece quando há ações para a folha.
                if (sheetActions(d, p).isNotEmpty()) TopBarIconButton("ellipsis", "Mais ações", Modifier.testTag("activities.mais")) { showActions = true }
            }
        },
        bottomBar = if (a != null && !a.isRecord && p.canComplete) ({
            // Concluir (ou reabrir) e cancelar ficam fixos embaixo, sempre à mão, como os botões do rodapé do Astrea.
            if (!a.isCanceled) BottomSecondaryAction("Cancelar ${a.type.noun}", enabled = !busy, testTag = "activities.cancelar") { center.cancel(a) }
            BottomAction(
                if (a.isOpen) "Concluir" else "Reabrir", loading = busy,
                testTag = if (a.isOpen) "activities.acoes.concluir" else "activities.acoes.reabrir",
            ) { center.toggleCompletion(a) }
        }) else null,
    ) {
        val err = loadError
        when {
            d == null && err != null -> ErrorStateView(err) { load() }
            d == null || a == null -> LoadingStateView()
            else -> RefreshBox({ load() }) {
                Column(Modifier.fillMaxSize().background(Orvya.colors.canvas).verticalScroll(rememberScrollState()).padding(bottom = 24.dp).testTag("activities.detalhe")) {
                    Header(d, p, center)
                    if (a.isRecord) {
                        SectionHeader("Registro")
                        PlainRow { SelectionContainer { Text(ActivityText.plainText(a.description), style = Orvya.type.body, color = Orvya.colors.ink) } }
                    } else {
                        NotesSection(
                            d, p.canEdit, notes, notesSeed, savingNotes,
                            onChange = { notes = it }, onDiscard = { notes = notesSeed }, onSave = { saveNotes(d) },
                        )
                        val result = a.completionResult.nilIfBlank
                        if (!a.isOpen && result != null) {
                            SectionHeader(if (a.isCanceled) "Motivo do cancelamento" else "Resultado")
                            PlainRow {
                                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                    SelectionContainer { Text(result, style = Orvya.type.body, color = Orvya.colors.ink) }
                                    val sig = ActivityText.signature(a, session.activityZone)
                                    if (sig.isNotEmpty()) Text(sig, style = Orvya.type.footnote, color = Orvya.colors.graphite)
                                }
                            }
                        }
                    }
                    AttachmentsSection(
                        d, p.canEdit, uploading,
                        onOpen = { att -> scope.launch { previewer.open { ActivitiesService(session.client).downloadAttachment(d.id, att) } } },
                        onRemove = { removingAttachment = it },
                        onUpload = { upload(d, it) },
                    )
                }
            }
        }
    }

    if (d != null) {
        OrvyaActionSheet(visible = showActions, onDismiss = { showActions = false }) { sheetActions(d, perms(d)) }
    }
    removingAttachment?.let { att ->
        ConfirmDeleteDialog(visible = true, onDismiss = { removingAttachment = null }, title = "Excluir o anexo?", message = att.fileName) {
            val current = detail ?: return@ConfirmDeleteDialog
            scope.launch {
                try {
                    ActivitiesService(session.client).deleteAttachment(current.id, att.id)
                    toasts.success("Anexo excluído.")
                    load()
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Throwable) {
                    toasts.error(e)
                }
            }
        }
    }
    ActivityActionsHost(center)
    FilePreviewOverlay(previewer)
}

/** Linha sem cartão (cabeçalho e observações), na margem do conteúdo, com a divisória de 3 dp embaixo. */
@Composable
private fun PlainRow(top: Int = 8, bottom: Int = 8, content: @Composable ColumnScope.() -> Unit) {
    Column(Modifier.fillMaxWidth()) {
        Column(Modifier.fillMaxWidth().padding(start = OrvyaLayout.margin, end = OrvyaLayout.margin, top = top.dp, bottom = bottom.dp), content = content)
        RowDivider()
    }
}

/**
 * Cabeçalho do Astrea, sem cartão: só o título (com a barra do tipo), o selo da data e as linhas de dados. Quem pode editar
 * toca na data (abre o calendário, com a hora quando a atividade tem horário), no responsável (menu com usuários e equipes)
 * ou na prioridade para alterar.
 */
@Composable
private fun Header(d: ActivityDetail, p: ActivityPermissions, center: ActivityActionCenter) {
    val session = LocalSession.current
    val zone = session.activityZone
    val a = d.activity
    val whenText = ActivityText.`when`(a, zone).nilIfBlank ?: "Sem data"
    val editable = p.canEdit && !a.isRecord
    PlainRow(top = 4, bottom = 12) { TitleRow(a) }
    PlainRow { DetailDateRow(a, whenText, editable, center) }
    PlainRow { DetailResponsibleRow(a, editable, center) }
    if (!a.isRecord) {
        PlainRow {
            val row = @Composable {
                ActivityMetaRow(activityIcon(priorityIcon(a.priority)), label = "Prioridade") { Text(ActivityPriority.text(a.priority)) }
            }
            if (editable) {
                Box(Modifier.semantics { contentDescription = "Prioridade: ${ActivityPriority.text(a.priority)}. Alterar prioridade" }.pressDim { center.priorityTarget = a }) { row() }
            } else row()
        }
    }
    d.breadcrumbs.forEach { b -> BreadcrumbRow(b) }
    if (a.isRecord) {
        MetaInfo(OrvyaIcon.createdBy, "Registrado por", ActivityDirectory.name(a.createdById))
        MetaInfo("clock", "Registrado em", BR.dateTime(a.createdAt, zone))
    } else {
        DetailRows(a)
    }
}

/** Só o título grande, com a barra fina no tom claro do tipo à esquerda, como o detalhe do evento no Calendário do iPhone. */
@Composable
private fun TitleRow(a: Activity) {
    Row(Modifier.fillMaxWidth().height(IntrinsicSize.Min)) {
        // Como as listas: barra fina no tom claro do tipo, passando um pouco do texto em cima e embaixo.
        Box(Modifier.width(ActivityTypeBar.width).fillMaxHeight().background(a.type.lightTint, CircleShape))
        Spacer(Modifier.width(14.dp))
        SelectionContainer(Modifier.weight(1f).padding(vertical = ActivityTypeBar.inset)) {
            Text(
                a.title,
                style = Orvya.type.title.w(FontWeight.Bold).copy(textDecoration = if (a.isDone) TextDecoration.LineThrough else null),
                color = Orvya.colors.ink,
                modifier = Modifier.testTag("activities.detalhe.titulo").semantics { stateDescription = a.type.label },
            )
        }
    }
}

/** Demais dados da atividade, cada um numa linha de ícone, rótulo e valor (os vazios não aparecem). */
@Composable
private fun DetailRows(a: Activity) {
    val context = LocalContext.current
    MetaInfo("info.circle", "Situação", ActivityText.statusLabel(a))
    MetaInfo(OrvyaIcon.createdBy, "Criado por", ActivityDirectory.name(a.createdById))
    if (a.participantIds.isNotEmpty()) MetaInfo("person.2", "Envolvidos", a.participantIds.joinToString(", ") { ActivityDirectory.name(it) })
    MetaInfo("mappin.and.ellipse", "Local", listOfNotNull(a.location.nilIfBlank, a.modality?.let { ActivityModality.label(it) }.nilIfBlank).joinToString(" · "))
    MetaInfo("building.columns", "Fórum", listOfNotNull(a.courthouse.nilIfBlank, a.courtRoom.nilIfBlank).joinToString(" — "))
    a.meetingUrl.nilIfBlank?.let { url ->
        PlainRow {
            Box(Modifier.pressDim { openUrl(context, url) }) {
                MetaRow("video", label = "Sala virtual") { Text("Acessar sala virtual", color = Orvya.colors.brandPrimary) }
            }
        }
    }
    MetaInfo("bell", "Aviso", ActivityText.alert(a))
    val rule = a.recurrenceRule
    val until = a.recurrenceUntil
    if (rule != null) {
        MetaInfo("repeat", "Recorrência", ActivityRecurrence.label(rule) + (until?.let { " até ${BR.date(it)}" } ?: ""))
    } else if (until != null) {
        MetaInfo("repeat", "Repete até", BR.date(until))
    }
    if (a.externalEmails.isNotEmpty()) MetaInfo("envelope", "Resumo enviado a", a.externalEmails.joinToString(", "))
}

/** Linha de dado só de leitura; some quando o valor está vazio (como o `InfoRow`). */
@Composable
private fun MetaInfo(icon: String, label: String, value: String?) {
    if (value.isNullOrEmpty()) return
    PlainRow { MetaRow(icon, label = label) { SelectionContainer { Text(value) } } }
}

/** Vínculo (processo, atendimento ou atividade principal): abre o registro em folha nas raízes ou empilhado aqui. */
@Composable
private fun BreadcrumbRow(b: ActivityBreadcrumb) {
    val (route, icon, label) = when (b.type) {
        "LAWSUIT", "CASE" -> Triple(AppRoute.Matter(b.id), "briefcase", "Processo")
        "CONSULTATION" -> Triple(AppRoute.Consultation(b.id), "bubble.left.and.text.bubble.right", "Atendimento")
        else -> Triple(AppRoute.Activity(b.id), "arrow.turn.left.up", "${ActivityType.from(b.type)?.label ?: "Atividade"} principal")
    }
    Column(Modifier.fillMaxWidth()) {
        RouteLink(route) {
            Box(Modifier.weight(1f).padding(start = OrvyaLayout.margin, end = OrvyaLayout.margin, top = 8.dp, bottom = 8.dp)) {
                ActivityMetaRow(activityIcon(icon), label = label) { Text(b.title, color = Orvya.colors.brandPrimary) }
            }
        }
        RowDivider()
    }
}

/** Ícone da prioridade na linha do cabeçalho (seta para cima na alta, para baixo na baixa). */
private fun priorityIcon(value: Int): String = when (value) {
    3 -> "arrow.up.circle.fill"
    2 -> "equal.circle.fill"
    1 -> "arrow.down.circle.fill"
    else -> "minus.circle"
}

/**
 * Data do cabeçalho: com permissão, o toque abre o calendário do sistema e, quando a atividade tem horário, o relógio em
 * seguida. A alteração vale só se a data (ou a hora) mudou. Embaixo do calendário, tarefas com prazo têm "Remover a data" e
 * tarefas sem data têm "Definir para hoje".
 */
@Composable
private fun DetailDateRow(a: Activity, whenText: String, editable: Boolean, center: ActivityActionCenter) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val scope = rememberCoroutineScope()
    val zone = session.activityZone
    var pickingDate by remember { mutableStateOf(false) }
    var pickedDay by remember { mutableStateOf<LocalDate?>(null) }
    val busy = a.id in center.busyIds
    val initialInstant = remember(a) { if (a.hasScheduledTime) a.startAt ?: ActivityClock.nextHalfHour(zone) else null }
    val initialDay = remember(a) { initialInstant?.toLocalDate(zone) ?: a.scheduleDay(zone) ?: todayIn(zone) }

    fun reschedule(target: LocalDate, start: Instant?) {
        scope.launch { center.run(a, session, toasts, "Atividade reagendada.") { it.reschedule(a.id, target, start) } }
    }

    val chip = @Composable {
        MetaRow("calendar") { DateChip(whenText, late = a.isLate) }
    }
    Box(
        Modifier.testTag("activities.detalhe.data")
            .semantics { contentDescription = "Data: $whenText" + if (editable) (if (a.hasScheduledTime) ". Alterar data e hora" else ". Alterar data") else "" }
            .then(if (editable) Modifier.pressDim(enabled = !busy) { pickingDate = true } else Modifier),
    ) { chip() }

    if (pickingDate) {
        val footer: Pair<String, () -> Unit>? = if (a.type == ActivityType.TASK) {
            if (a.dueDate != null) "Remover a data" to {
                pickingDate = false
                scope.launch { center.run(a, session, toasts, "Data removida.") { it.reschedule(a.id, ActivityReschedulePreset.None) } }
                Unit
            } else "Definir para hoje" to {
                // "Definir para hoje" sempre salva.
                pickingDate = false
                reschedule(todayIn(zone), null)
            }
        } else null
        DateDialogWithFooter(initialDay, footer, onDismiss = { pickingDate = false }) { day ->
            pickingDate = false
            if (a.hasScheduledTime) {
                pickedDay = day
            } else if (day != initialDay) {
                reschedule(day, null)
            }
        }
    }
    pickedDay?.let { day ->
        val start = initialInstant ?: ActivityClock.nextHalfHour(zone)
        // Depois do dia, a hora (o calendário do iPhone mostra os dois juntos); cancelar a hora desiste da alteração.
        TimePickerDialogView(ActivityClock.localTime(start, zone), onDismiss = { pickedDay = null }) { time: LocalTime ->
            pickedDay = null
            val target = ActivityClock.instant(day, time.hour, time.minute, zone)
            if (target != start) reschedule(day, target)
        }
    }
}

/** Calendário do sistema com uma ação embaixo ("Remover a data", "Definir para hoje"). */
@Composable
private fun DateDialogWithFooter(initial: LocalDate, footer: Pair<String, () -> Unit>?, onDismiss: () -> Unit, onPick: (LocalDate) -> Unit) {
    val c = Orvya.colors
    val state = rememberDatePickerState(initialSelectedDateMillis = initial.atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli())
    DatePickerDialog(
        onDismissRequest = onDismiss,
        confirmButton = {
            TextButton(onClick = {
                state.selectedDateMillis?.let { onPick(Instant.ofEpochMilli(it).atZone(ZoneOffset.UTC).toLocalDate()) } ?: onDismiss()
            }) { Text("OK", color = c.brandPrimary, style = Orvya.type.body.w(FontWeight.SemiBold)) }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text("Cancelar", color = c.brandPrimary, style = Orvya.type.body) } },
        colors = DatePickerDefaults.colors(containerColor = c.card),
    ) {
        DatePicker(
            state = state,
            showModeToggle = false,
            modifier = Modifier.testTag("activities.detalhe.data.seletor"),
            colors = DatePickerDefaults.colors(
                containerColor = c.card,
                selectedDayContainerColor = c.brandPrimary,
                todayDateBorderColor = c.brandPrimary,
                todayContentColor = c.brandPrimary,
                selectedYearContainerColor = c.brandPrimary,
            ),
        )
        if (footer != null) {
            val (title, action) = footer
            val remove = title == "Remover a data"
            TextLinkButton(
                title,
                Modifier.fillMaxWidth().testTag(if (remove) "activities.detalhe.data.remover" else "activities.detalhe.data.hoje"),
                color = if (remove) c.statusDanger else c.brandPrimary,
                onClick = action,
            )
        }
    }
}

/** Responsável do cabeçalho: com permissão, o toque abre o menu com os usuários ativos e as equipes com membros. */
@Composable
private fun DetailResponsibleRow(a: Activity, editable: Boolean, center: ActivityActionCenter) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val scope = rememberCoroutineScope()
    var menu by remember { mutableStateOf(false) }
    val current = ResponsibleChoice.of(a)
    val busy = a.id in center.busyIds

    fun select(value: ResponsibleChoice) {
        if (value == current) return
        val patch = when (value) {
            is ResponsibleChoice.User -> ActivityQuickPatch(responsibleId = value.id)
            is ResponsibleChoice.Team -> ActivityQuickPatch(responsibleTeamId = value.id)
        }
        scope.launch { center.run(a, session, toasts, "Responsável alterado.") { it.quick(a.id, patch) } }
    }

    val me = session.me?.user?.id
    val items = buildList {
        if (ActivityDirectory.members.isEmpty()) {
            add(MenuItem(if (ActivityDirectory.failed) "Não foi possível carregar os usuários." else "Carregando…", enabled = false) {})
        } else {
            add(MenuItem("Usuários", enabled = false) {})
            ActivityDirectory.activeMembers.forEach { m ->
                val v = ResponsibleChoice.User(m.userId)
                add(MenuItem(if (m.userId == me) "${m.name} (eu)" else m.name, checked = current == v) { select(v) })
            }
            val teams = ActivityDirectory.assignableTeams
            if (teams.isNotEmpty()) {
                add(MenuItem("Equipes", enabled = false, dividerBefore = true) {})
                teams.forEach { t ->
                    val v = ResponsibleChoice.Team(t.id)
                    add(MenuItem(t.name, checked = current == v) { select(v) })
                }
            }
        }
    }
    Box(
        Modifier.testTag("activities.detalhe.responsavel")
            .then(if (editable) Modifier.pressDim(enabled = !busy) { menu = true } else Modifier),
    ) {
        MetaRow("person", label = "Responsável") { Text(ActivityDirectory.responsibleName(a)) }
        if (editable) OrvyaDropdown(menu, { menu = false }, items)
    }
}

@Composable
private fun NotesSection(
    d: ActivityDetail,
    canEdit: Boolean,
    notes: String,
    notesSeed: String,
    saving: Boolean,
    onChange: (String) -> Unit,
    onDiscard: () -> Unit,
    onSave: () -> Unit,
) {
    PlainRow(top = 16) {
        FieldBlock("Observações") {
            if (canEdit) {
                FilledTextField("Digite as observações", notes, onChange, Modifier.testTag("activities.detalhe.observacoes"), multiline = true)
                if (notes != notesSeed) {
                    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                        TextLinkButton("Descartar", color = Orvya.colors.graphite, enabled = !saving, onClick = onDiscard)
                        Spacer(Modifier.weight(1f))
                        if (saving) ProgressSpinner() else TextLinkButton(
                            "Salvar", Modifier.testTag("activities.detalhe.salvarObservacoes"),
                            style = Orvya.type.body.w(FontWeight.SemiBold), onClick = onSave,
                        )
                    }
                }
            } else {
                val text = d.activity.description.nilIfBlank
                if (text != null) SelectionContainer { Text(text, style = Orvya.type.body, color = Orvya.colors.ink) }
                else Text("Sem observações", style = Orvya.type.body, color = Orvya.colors.graphite)
            }
        }
    }
}

@Composable
private fun AttachmentsSection(
    d: ActivityDetail,
    canEdit: Boolean,
    uploading: Boolean,
    onOpen: (ActivityAttachment) -> Unit,
    onRemove: (ActivityAttachment) -> Unit,
    onUpload: (List<PickedFile>) -> Unit,
) {
    val session = LocalSession.current
    val zone = session.activityZone
    SectionHeader("Anexos")
    if (d.attachments.isEmpty()) PlainRow { Text("Nenhum anexo", style = Orvya.type.body, color = Orvya.colors.graphite) }
    d.attachments.forEach { att ->
        Column {
            ListRow(
                onClick = { onOpen(att) },
                actions = if (canEdit) listOf(MenuItem("Excluir", icon = OrvyaIcon.delete, destructive = true) { onRemove(att) }) else emptyList(),
            ) {
                Icon(sfIcon(if (att.mimeType == "application/pdf") "doc.richtext" else "doc"), contentDescription = null, tint = Orvya.colors.icon, modifier = Modifier.size(22.dp))
                Spacer(Modifier.width(12.dp))
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(att.fileName, style = Orvya.type.body, color = Orvya.colors.ink, maxLines = 2, overflow = TextOverflow.Ellipsis)
                    val meta = listOfNotNull(att.sizeBytes?.let { BR.fileSize(it) }, att.createdAt?.let { BR.dateTime(it, zone) }).joinToString(" · ")
                    if (meta.isNotEmpty()) Text(meta, style = Orvya.type.caption, color = Orvya.colors.graphite)
                }
            }
            RowDivider()
        }
    }
    if (canEdit) {
        Box(Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 8.dp)) {
            if (uploading) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    ProgressSpinner()
                    Spacer(Modifier.width(8.dp))
                    Text("Enviando…", style = Orvya.type.body, color = Orvya.colors.graphite)
                }
            } else {
                AttachmentPicker(emptyList(), onUpload, label = "Adicionar anexos")
            }
        }
    }
}
