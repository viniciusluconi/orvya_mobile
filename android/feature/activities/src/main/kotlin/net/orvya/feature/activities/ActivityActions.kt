package net.orvya.feature.activities

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import java.util.UUID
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
import net.orvya.core.nav.rememberDismiss
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.session.SessionStore
import net.orvya.core.session.ToastCenter
import net.orvya.core.state.rememberActionRunner
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.theme.w
import net.orvya.core.ui.AvatarView
import net.orvya.core.ui.BannerView
import net.orvya.core.ui.DialogButton
import net.orvya.core.ui.DialogRole
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.FormButton
import net.orvya.core.ui.FormDateField
import net.orvya.core.ui.FormMultilineField
import net.orvya.core.ui.FormRow
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.FormTimeField
import net.orvya.core.ui.ListRow
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.OrvyaDialog
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.ProgressSpinner
import net.orvya.core.ui.dividedItems
import net.orvya.core.ui.sectionHeader
import net.orvya.core.ui.sfIcon
import net.orvya.feature.activities.data.ActivitiesService
import net.orvya.feature.activities.data.Activity
import net.orvya.feature.activities.data.ActivityDetail
import net.orvya.feature.activities.data.ActivityPermissions
import net.orvya.feature.activities.data.ActivityPriority
import net.orvya.feature.activities.data.ActivityQuickPatch
import net.orvya.feature.activities.data.ActivityReschedulePreset
import net.orvya.feature.activities.data.ActivityUploadFile
import net.orvya.feature.activities.data.HearingSuggestion
import net.orvya.feature.activities.data.article
import net.orvya.feature.activities.data.noun
import net.orvya.kit.ActivityType
import net.orvya.kit.ApiError
import net.orvya.kit.SuggestOption
import net.orvya.kit.nilIfBlank
import net.orvya.kit.toLocalDate
import net.orvya.kit.todayIn
import net.orvya.core.ui.OrvyaIcon

/** Contexto de criação, como o `quickAdd(kind, context)` do web. */
internal data class ActivityFormContext(
    val date: LocalDate? = null,
    /** Início sugerido (eventos e audiências). */
    val start: Instant? = null,
    val matter: SuggestOption? = null,
    val parentActivityId: String? = null,
    val taskListId: String? = null,
    val publicationId: String? = null,
    val movementId: String? = null,
    val hearingSuggestion: HearingSuggestion? = null,
    /** Título do catálogo já escolhido (propostas do Captain): id e nome. */
    val titleItem: Pair<String, String>? = null,
    /** Descrição inicial (propostas do Captain). */
    val description: String? = null,
    val onSaved: ((ActivityDetail) -> Unit)? = null,
)

internal data class ActivityFormRequest(
    val type: ActivityType,
    val editId: String? = null,
    val context: ActivityFormContext = ActivityFormContext(),
    val id: String = UUID.randomUUID().toString(),
)

internal data class RecordFormRequest(
    val editId: String? = null,
    val matter: SuggestOption? = null,
    val onSaved: ((ActivityDetail) -> Unit)? = null,
    val id: String = UUID.randomUUID().toString(),
)

/**
 * Ações de uma atividade em qualquer lista ou no detalhe: concluir, cancelar, reabrir, excluir, reagendar, trocar
 * responsável e prioridade, editar. Os formulários e diálogos são apresentados por [ActivityActionsHost].
 */
@Stable
internal class ActivityActionCenter {
    sealed class Sheet {
        data class Form(val request: ActivityFormRequest) : Sheet()
        data class Record(val request: RecordFormRequest) : Sheet()
        data class Close(val activity: Activity, val cancel: Boolean) : Sheet()
        data class Reschedule(val activity: Activity) : Sheet()
        data class Responsible(val activity: Activity) : Sheet()
    }

    var sheet by mutableStateOf<Sheet?>(null)
    /** A folha aberta pede para não fechar ao arrastar ou tocar fora (algo preenchido ou salvando). */
    var sheetLocked by mutableStateOf(false)
    var reopenTarget by mutableStateOf<Activity?>(null)
    var deleteTarget by mutableStateOf<Activity?>(null)
    /** Escolha da prioridade (no iPhone, o submenu "Prioridade" do menu de contexto). */
    var priorityTarget by mutableStateOf<Activity?>(null)
    val busyIds = mutableStateListOf<String>()
    /** Chamado depois de excluir (o detalhe fecha) ou concluir pelo detalhe. */
    var onDeleted: ((Activity) -> Unit)? = null
    var onUpdated: ((ActivityDetail) -> Unit)? = null

    fun create(type: ActivityType, context: ActivityFormContext = ActivityFormContext()) {
        sheet = Sheet.Form(ActivityFormRequest(type, null, context))
    }

    fun edit(a: Activity) {
        sheet = if (a.isRecord) Sheet.Record(RecordFormRequest(editId = a.id)) else Sheet.Form(ActivityFormRequest(a.type, a.id))
    }

    /** Concluir abre o diálogo de resultado; encerrada, a ação é reabrir (com confirmação). */
    fun toggleCompletion(a: Activity) {
        if (a.isOpen) sheet = Sheet.Close(a, cancel = false) else reopenTarget = a
    }

    fun cancel(a: Activity) { sheet = Sheet.Close(a, cancel = true) }
    fun reschedule(a: Activity) { sheet = Sheet.Reschedule(a) }
    fun changeResponsible(a: Activity) { sheet = Sheet.Responsible(a) }
    fun delete(a: Activity) { deleteTarget = a }

    fun closeSheet() {
        sheet = null
        sheetLocked = false
    }

    /** Roda a alteração com o indicador da linha; devolve `true` quando o servidor confirmou (as folhas só fecham assim). */
    suspend fun run(
        a: Activity,
        session: SessionStore,
        toasts: ToastCenter,
        success: String = "Atividade atualizada.",
        action: suspend (ActivitiesService) -> ActivityDetail,
    ): Boolean {
        if (a.id in busyIds) return false
        busyIds += a.id
        try {
            val detail = action(ActivitiesService(session.client))
            toasts.success(success)
            ActivityEvents.changed()
            onUpdated?.invoke(detail)
            return true
        } catch (e: ApiError.Cancelled) {
            return false
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            toasts.error(e)
            return false
        } finally {
            busyIds -= a.id
        }
    }

    suspend fun setPriority(a: Activity, value: Int, session: SessionStore, toasts: ToastCenter) {
        run(a, session, toasts) { it.quick(a.id, ActivityQuickPatch(priority = value)) }
    }

    suspend fun performReopen(a: Activity, session: SessionStore, toasts: ToastCenter) {
        run(a, session, toasts, "Atividade reaberta.") { it.reopen(a.id) }
    }

    suspend fun performDelete(a: Activity, session: SessionStore, toasts: ToastCenter) {
        if (a.id in busyIds) return
        busyIds += a.id
        try {
            ActivitiesService(session.client).delete(a.id)
            toasts.success(if (a.type == ActivityType.TASK) "A tarefa foi excluída." else "A atividade foi excluída.")
            ActivityEvents.changed()
            onDeleted?.invoke(a)
        } catch (e: ApiError.Cancelled) {
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            toasts.error(e)
        } finally {
            busyIds -= a.id
        }
    }
}

@Composable
internal fun rememberActivityActionCenter(): ActivityActionCenter = remember { ActivityActionCenter() }

/** Apresenta os formulários e diálogos do [ActivityActionCenter]. */
@Composable
internal fun ActivityActionsHost(center: ActivityActionCenter) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val scope = rememberCoroutineScope()
    OrvyaSheet(item = center.sheet, onDismiss = { center.closeSheet() }, dismissEnabled = !center.sheetLocked) { sheet ->
        val close = { center.closeSheet() }
        when (sheet) {
            is ActivityActionCenter.Sheet.Form -> ActivityFormView(sheet.request, onLock = { center.sheetLocked = it }, onClose = close)
            is ActivityActionCenter.Sheet.Record -> ActivityRecordFormView(sheet.request, onLock = { center.sheetLocked = it }, onClose = close)
            is ActivityActionCenter.Sheet.Close -> ActivityCloseSheet(sheet.activity, sheet.cancel, onLock = { center.sheetLocked = it }, onClose = close) { d ->
                center.onUpdated?.invoke(d)
            }
            is ActivityActionCenter.Sheet.Reschedule -> ActivityRescheduleSheet(sheet.activity, center, onClose = close)
            is ActivityActionCenter.Sheet.Responsible -> ActivityResponsibleSheet(sheet.activity, center, onClose = close)
        }
    }
    center.reopenTarget?.let { a ->
        OrvyaDialog(
            visible = true,
            onDismiss = { center.reopenTarget = null },
            title = "Deseja reabrir ${if (a.type.article == "a") "esta" else "este"} ${a.type.noun}?",
            message = "“${a.title}” voltará para as atividades em aberto.",
            buttons = listOf(
                DialogButton("Reabrir", testTag = "activities.reabrir.confirmar") { scope.launch { center.performReopen(a, session, toasts) } },
                DialogButton("Cancelar", DialogRole.CANCEL),
            ),
        )
    }
    center.deleteTarget?.let { a ->
        OrvyaDialog(
            visible = true,
            onDismiss = { center.deleteTarget = null },
            title = "Deseja excluir esta atividade?",
            message = if (a.isRecurring) "Somente esta ocorrência será excluída. A atividade ficará na lixeira por 30 dias."
            else "A atividade ficará na lixeira por 30 dias e poderá ser restaurada.",
            buttons = listOf(
                DialogButton("Excluir", DialogRole.DESTRUCTIVE, "activities.excluir.confirmar") { scope.launch { center.performDelete(a, session, toasts) } },
                DialogButton("Cancelar", DialogRole.CANCEL),
            ),
        )
    }
    center.priorityTarget?.let { a ->
        OrvyaDialog(
            visible = true,
            onDismiss = { center.priorityTarget = null },
            title = "Prioridade",
            message = "Atual: ${ActivityPriority.text(a.priority)}.",
            buttons = ActivityPriority.levels.filter { it != a.priority }.map { level ->
                DialogButton(ActivityPriority.label(level)) { scope.launch { center.setPriority(a, level, session, toasts) } }
            } + DialogButton("Cancelar", DialogRole.CANCEL),
        )
    }
}

/**
 * Ações de uma linha de atividade no toque longo (no iPhone, o deslizar e o menu de contexto): concluir ou reabrir,
 * cancelar, editar, reagendar, alterar responsável, prioridade e excluir.
 */
internal fun activityRowActions(a: Activity, p: ActivityPermissions, center: ActivityActionCenter): List<MenuItem> {
    val items = mutableListOf<MenuItem>()
    if (p.canComplete && !a.isRecord) {
        items += MenuItem(ActivityText.completionLabel(a), icon = if (a.isOpen) OrvyaIcon.complete else OrvyaIcon.reopen) { center.toggleCompletion(a) }
        if (!a.isCanceled) items += MenuItem("Cancelar ${a.type.noun}", icon = "xmark.circle", destructive = true) { center.cancel(a) }
    }
    if (p.canEdit) {
        items += MenuItem("Editar", icon = OrvyaIcon.edit) { center.edit(a) }
        if (!a.isRecord) {
            items += MenuItem("Reagendar", icon = OrvyaIcon.reschedule) { center.reschedule(a) }
            items += MenuItem("Alterar responsável", icon = OrvyaIcon.responsible) { center.changeResponsible(a) }
            items += MenuItem("Prioridade", icon = OrvyaIcon.priority, subtitle = ActivityPriority.label(a.priority)) { center.priorityTarget = a }
        }
    }
    if (p.canDelete) items += MenuItem("Excluir", icon = OrvyaIcon.delete, destructive = true) { center.delete(a) }
    return items
}

/** Pedido de descarte quando algo foi preenchido (o X, o voltar do sistema) e trava do arrastar enquanto houver. */
@Composable
internal fun DiscardGuard(dirty: Boolean, busy: Boolean, onLock: (Boolean) -> Unit, onConfirm: () -> Unit, show: Boolean, onShowChange: (Boolean) -> Unit, title: String, keepTitle: String = "Continuar editando") {
    val navigator = LocalNavigator.current
    SideEffect { onLock(busy || dirty) }
    BackHandler(enabled = (dirty || busy) && !navigator.canPop) { if (!busy) onShowChange(true) }
    OrvyaDialog(
        visible = show,
        onDismiss = { onShowChange(false) },
        title = title,
        buttons = listOf(
            DialogButton("Descartar", DialogRole.DESTRUCTIVE, onClick = onConfirm),
            DialogButton(keepTitle, DialogRole.CANCEL),
        ),
    )
}

// MARK: - Concluir ou cancelar

private const val MAX_RESULT = 5000

/** Resultado (ou motivo) opcional e documentos, enviados no mesmo pedido com a chave de idempotência. */
@Composable
internal fun ActivityCloseSheet(
    activity: Activity,
    canceling: Boolean,
    onLock: (Boolean) -> Unit,
    onClose: () -> Unit,
    onDone: (ActivityDetail) -> Unit,
) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    var result by remember { mutableStateOf("") }
    var files by remember { mutableStateOf<List<PickedFile>>(emptyList()) }
    var confirmDiscard by remember { mutableStateOf(false) }
    val dirty = result.isNotEmpty() || files.isNotEmpty()
    DiscardGuard(dirty, runner.isRunning, onLock, onClose, confirmDiscard, { confirmDiscard = it }, "Descartar o que foi preenchido?")

    fun submit() {
        val uploads = files.map { ActivityUploadFile(it.name, it.data, it.mimeType) }
        scope.launch {
            var saved: ActivityDetail? = null
            val ok = runner.run { key ->
                val svc = ActivitiesService(session.client)
                val k = if (uploads.isEmpty()) null else key
                saved = if (canceling) svc.cancel(activity.id, result, files = uploads, idempotencyKey = k)
                else svc.complete(activity.id, result, uploads, k)
            }
            val s = saved
            if (!ok || s == null) return@launch
            toasts.success(if (canceling) "Atividade cancelada." else "Atividade concluída.")
            ActivityEvents.changed()
            onDone(s)
            onClose()
        }
    }

    OrvyaScreen(
        title = "${if (canceling) "Cancelar" else "Concluir"} ${activity.type.noun}",
        // O X das demais folhas; "Voltar" fica como rótulo (um "Cancelar" se confundiria com "Cancelar tarefa").
        navigationIcon = NavIcon.Close("Voltar") { if (runner.isRunning) Unit else if (dirty) confirmDiscard = true else onClose() },
        bottomBar = {
            BottomAction(
                if (canceling) "Cancelar ${activity.type.noun}" else "Concluir",
                enabled = result.length <= MAX_RESULT,
                loading = runner.isRunning,
                destructive = canceling,
                testTag = "activities.conclusao.confirmar",
            ) { submit() }
        },
    ) {
        OrvyaForm(enabled = !runner.isRunning) {
            FormSection {
                FormRow { Text(activity.title, style = Orvya.type.headline, color = Orvya.colors.ink) }
            }
            runner.error?.let { error ->
                Spacer(Modifier.padding(top = 12.dp))
                BannerView(
                    "${error.userMessage} ${if (canceling) "O motivo" else "O resultado"} e os documentos foram mantidos. Se a conexão caiu, confira a atividade antes de tentar de novo.",
                    tone = StatusTone.DANGER, icon = "exclamationmark.triangle",
                    modifier = Modifier.padding(horizontal = OrvyaLayout.margin),
                )
            }
            FormSection(if (canceling) "Motivo" else "Resultado") {
                FormMultilineField(
                    if (canceling) "Descreva o motivo do cancelamento" else "Descreva o resultado da atividade",
                    result, { result = it },
                    modifier = Modifier.testTag("activities.conclusao.resultado"),
                    minLines = 4,
                )
                Row(Modifier.fillMaxWidth().padding(start = OrvyaLayout.margin, end = OrvyaLayout.margin, top = 8.dp)) {
                    Text("Opcional.", style = Orvya.type.footnote, color = Orvya.colors.graphite)
                    Spacer(Modifier.weight(1f))
                    Text(
                        "${result.length} / $MAX_RESULT",
                        style = Orvya.type.footnote,
                        color = if (result.length > MAX_RESULT) Orvya.colors.statusDanger else Orvya.colors.graphite,
                    )
                }
            }
            FormSection("Documentos") {
                Column(Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 8.dp)) {
                    PickedFilesList(files, { files = it })
                    AttachmentPicker(files, { files = it }, label = "Adicionar documentos")
                }
            }
        }
    }
}

// MARK: - Reagendar

@Composable
internal fun ActivityRescheduleSheet(activity: Activity, center: ActivityActionCenter, onClose: () -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val scope = rememberCoroutineScope()
    val zone = session.activityZone
    var day by remember { mutableStateOf(activity.scheduleDay(zone) ?: todayIn(zone)) }
    var time by remember { mutableStateOf(ActivityClock.localTime(activity.startAt ?: ActivityClock.nextHalfHour(zone), zone)) }
    var saving by remember { mutableStateOf(false) }
    SideEffect { center.sheetLocked = saving }

    /** Com erro, a folha continua aberta com a data escolhida (o aviso sai no toast) para tentar de novo. */
    fun apply(preset: ActivityReschedulePreset) {
        saving = true
        scope.launch {
            val ok = center.run(activity, session, toasts, "Atividade reagendada.") { it.reschedule(activity.id, preset) }
            saving = false
            if (ok) onClose()
        }
    }

    fun applyPicked() {
        val start: Instant? = if (activity.hasScheduledTime) ActivityClock.instant(day, time.hour, time.minute, zone) else null
        saving = true
        scope.launch {
            val ok = center.run(activity, session, toasts, "Atividade reagendada.") { it.reschedule(activity.id, day, start) }
            saving = false
            if (ok) onClose()
        }
    }

    OrvyaScreen(
        title = "Reagendar",
        // A data escolhida nos seletores vale pelo botão fixo embaixo; os atalhos aplicam com um toque.
        bottomBar = { BottomAction("Reagendar", loading = saving, testTag = "activities.reagendar.aplicar") { applyPicked() } },
    ) {
        OrvyaForm(enabled = !saving) {
            FormSection {
                FormRow {
                    Column {
                        Text(activity.title, style = Orvya.type.headline, color = Orvya.colors.ink)
                        Text(ActivityText.`when`(activity, zone).nilIfBlank ?: "Sem data", style = Orvya.type.body, color = Orvya.colors.graphite)
                    }
                }
            }
            FormSection("Atalhos") {
                FormButton("Amanhã", enabled = !saving) { apply(ActivityReschedulePreset.Tomorrow) }
                FormButton("Próxima segunda", enabled = !saving) { apply(ActivityReschedulePreset.NextMonday) }
                if (activity.type == ActivityType.TASK && activity.dueDate != null) {
                    FormButton("Remover a data", destructive = true, enabled = !saving) { apply(ActivityReschedulePreset.None) }
                }
            }
            FormSection(if (activity.hasScheduledTime) "Nova data e hora" else "Nova data") {
                FormDateField("Data", day, { d -> if (d != null) day = d })
                if (activity.hasScheduledTime) FormTimeField("Hora de início", time, { time = it })
            }
        }
    }
}

// MARK: - Responsável

/** Escolha de um usuário ativo ou de uma equipe com membros. */
internal sealed class ResponsibleChoice {
    data class User(val id: String) : ResponsibleChoice()
    data class Team(val id: String) : ResponsibleChoice()

    companion object {
        fun of(a: Activity): ResponsibleChoice? = a.responsibleTeamId?.let { Team(it) } ?: a.responsibleId?.let { User(it) }
    }
}

/** Usuários ativos e equipes com membros, com a pesquisa no topo (o `ResponsibleList` do iOS). */
@Composable
internal fun ResponsibleListScreen(
    title: String,
    current: ResponsibleChoice?,
    popsOnSelect: Boolean = false,
    busy: Boolean = false,
    navigationIcon: NavIcon = NavIcon.Auto,
    onSelect: (ResponsibleChoice) -> Unit,
) {
    val session = LocalSession.current
    val dismiss = rememberDismiss()
    var query by remember { mutableStateOf("") }
    LaunchedEffect(Unit) { ActivityDirectory.ensure(session) }
    val me = session.me?.user?.id
    val q = query.trim().lowercase()
    val users = ActivityDirectory.activeMembers.filter { q.isEmpty() || it.name.lowercase().contains(q) }
    val teams = ActivityDirectory.assignableTeams.filter { q.isEmpty() || it.name.lowercase().contains(q) }

    fun pick(choice: ResponsibleChoice) {
        if (busy) return
        onSelect(choice)
        if (popsOnSelect) dismiss()
    }

    OrvyaScreen(
        title = title,
        navigationIcon = navigationIcon,
        search = ScreenSearch(query, { query = it }, "Buscar pessoa ou equipe"),
        actions = { if (busy) Box(Modifier.padding(horizontal = 12.dp)) { ProgressSpinner() } },
    ) {
        if (ActivityDirectory.failed && ActivityDirectory.members.isEmpty()) {
            ErrorStateView(ApiError.Network("")) { ActivityDirectory.ensure(session, force = true) }
            return@OrvyaScreen
        }
        LazyColumn(Modifier.fillMaxSize().background(Orvya.colors.canvas)) {
            if (ActivityDirectory.members.isEmpty()) {
                // Primeira carga dos membros e equipes: sem isto, a seção ficava vazia, como se não houvesse ninguém.
                item(key = "loading") { Box(Modifier.fillMaxWidth().padding(16.dp), contentAlignment = Alignment.Center) { ProgressSpinner() } }
            }
            sectionHeader("Usuários")
            dividedItems(users, key = { "u-" + it.userId }) { m ->
                ResponsibleRow(if (m.userId == me) "${m.name} (eu)" else m.name, m.email, current == ResponsibleChoice.User(m.userId), busy) {
                    pick(ResponsibleChoice.User(m.userId))
                }
            }
            if (teams.isNotEmpty()) {
                sectionHeader("Equipes")
                dividedItems(teams, key = { "t-" + it.id }) { t ->
                    ResponsibleRow(t.name, if (t.memberIds.size == 1) "1 membro" else "${t.memberIds.size} membros", current == ResponsibleChoice.Team(t.id), busy) {
                        pick(ResponsibleChoice.Team(t.id))
                    }
                }
            }
        }
    }
}

@Composable
private fun ResponsibleRow(title: String, subtitle: String?, selected: Boolean, busy: Boolean, onClick: () -> Unit) {
    ListRow(onClick = if (busy) null else onClick) {
        AvatarView(title, size = 28.dp)
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            Text(title, style = Orvya.type.body, color = Orvya.colors.ink, maxLines = 1)
            if (!subtitle.isNullOrEmpty()) Text(subtitle, style = Orvya.type.caption, color = Orvya.colors.graphite, maxLines = 1)
        }
        if (selected) Icon(sfIcon("checkmark"), contentDescription = "Selecionado", tint = Orvya.colors.brandPrimary)
    }
}

@Composable
internal fun ActivityResponsibleSheet(activity: Activity, center: ActivityActionCenter, onClose: () -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val scope = rememberCoroutineScope()
    // Enquanto o servidor confirma, a lista fica travada e o indicador aparece; com erro, a folha continua aberta.
    val busy = activity.id in center.busyIds
    SideEffect { center.sheetLocked = busy }
    ResponsibleListScreen(
        "Alterar responsável",
        ResponsibleChoice.of(activity),
        busy = busy,
        navigationIcon = NavIcon.Close("Cancelar") { if (!busy) onClose() },
    ) { choice ->
        val patch = when (choice) {
            is ResponsibleChoice.User -> ActivityQuickPatch(responsibleId = choice.id)
            is ResponsibleChoice.Team -> ActivityQuickPatch(responsibleTeamId = choice.id)
        }
        scope.launch {
            val ok = center.run(activity, session, toasts, "Responsável alterado.") { it.quick(activity.id, patch) }
            if (ok) onClose()
        }
    }
}
