package net.orvya.feature.activities

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import java.time.Instant
import java.time.LocalTime
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import net.orvya.core.files.AttachmentPicker
import net.orvya.core.files.PickedFile
import net.orvya.core.files.PickedFilesList
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.NavIcon
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.state.rememberActionRunner
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.EntityPicker
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.FieldErrorText
import net.orvya.core.ui.FormDateField
import net.orvya.core.ui.FormMultilineField
import net.orvya.core.ui.FormPicker
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.FormTimeField
import net.orvya.core.ui.FormToggle
import net.orvya.core.ui.LoadingStateView
import net.orvya.core.ui.OrvyaForm
import net.orvya.feature.activities.data.ActivitiesService
import net.orvya.feature.activities.data.ActivityDetail
import net.orvya.feature.activities.data.ActivityRecordInput
import net.orvya.feature.activities.data.ActivityUploadFile
import net.orvya.kit.ApiError
import net.orvya.kit.SuggestOption
import net.orvya.kit.SuggestType
import net.orvya.kit.nilIfBlank
import net.orvya.kit.toLocalDate
import net.orvya.kit.todayIn
import net.orvya.kit.userMessage

/**
 * Registro do processo (`ActivityRecordModal`): processo, texto, responsável, data e hora opcional. No aparelho o texto é
 * simples (parágrafos); registros com formatação rica avisam antes de converter.
 */
@Composable
internal fun ActivityRecordFormView(request: RecordFormRequest, onLock: (Boolean) -> Unit, onClose: () -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    val zone = session.activityZone
    var existing by remember { mutableStateOf<ActivityDetail?>(null) }
    var loadError by remember { mutableStateOf<Throwable?>(null) }
    var matter by remember { mutableStateOf<SuggestOption?>(null) }
    var text by remember { mutableStateOf("") }
    var responsibleId by remember { mutableStateOf("") }
    var day by remember { mutableStateOf(todayIn(zone)) }
    var hasTime by remember { mutableStateOf(false) }
    var time by remember { mutableStateOf(LocalTime.now(zone).withSecond(0).withNano(0)) }
    var pendingFiles by remember { mutableStateOf<List<PickedFile>>(emptyList()) }
    var errors by remember { mutableStateOf<Map<String, String>>(emptyMap()) }
    var seedSnapshot by remember { mutableStateOf<String?>(null) }
    var confirmDiscard by remember { mutableStateOf(false) }
    var attempt by remember { mutableStateOf(0) }
    // Envio dos anexos depois de criar: a folha segue bloqueada, para um segundo toque não criar outro registro.
    var uploading by remember { mutableStateOf(false) }

    /** O que foi preenchido desde a abertura (texto, processo, responsável, data, hora e anexos). */
    val snapshot = listOf(matter?.id ?: "", text, responsibleId, day.toString(), if (hasTime) time.toString() else "-1", "${pendingFiles.size}").joinToString("|")
    val dirty = seedSnapshot != null && snapshot != seedSnapshot
    DiscardGuard(dirty, runner.isRunning || uploading, onLock, onClose, confirmDiscard, { confirmDiscard = it }, "Descartar as alterações?")

    LaunchedEffect(attempt) {
        // O registro novo se preenche antes de esperar a lista de pessoas (que só dá os nomes do seletor).
        if (request.editId == null && seedSnapshot == null) {
            matter = request.matter
            responsibleId = session.me?.user?.id ?: ""
            day = todayIn(zone)
            seedSnapshot = listOf(matter?.id ?: "", text, responsibleId, day.toString(), "-1", "0").joinToString("|")
        }
        ActivityDirectory.ensure(session)
        val id = request.editId ?: return@LaunchedEffect
        if (existing != null) return@LaunchedEffect
        try {
            val d = ActivitiesService(session.client).detail(id)
            val a = d.activity
            a.matter?.let { matter = SuggestOption(it.id, it.title, kind = "MATTER") }
            text = ActivityText.plainText(a.description)
            responsibleId = a.responsibleId ?: session.me?.user?.id ?: ""
            val start: Instant = a.startAt ?: Instant.now()
            day = start.toLocalDate(zone)
            hasTime = !a.allDay
            time = ActivityClock.localTime(start, zone)
            existing = d
            loadError = null
            seedSnapshot = listOf(matter?.id ?: "", text, responsibleId, day.toString(), if (hasTime) time.toString() else "-1", "0").joinToString("|")
        } catch (e: ApiError.Cancelled) {
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            loadError = e
        }
    }

    fun save() {
        val e = mutableMapOf<String, String>()
        val matterId = existing?.activity?.matterId ?: matter?.id
        if (matterId == null) e["matterId"] = "Obrigatório"
        if (text.nilIfBlank == null) e["contentHtml"] = "Obrigatório"
        errors = e
        if (e.isNotEmpty() || matterId == null) {
            toasts.error(ApiError.VALIDATION_MESSAGE)
            return
        }
        val input = ActivityRecordInput(
            ActivityText.html(text), matterId, responsibleId.nilIfBlank, day,
            if (hasTime) "%02d:%02d".format(time.hour, time.minute) else null,
        )
        scope.launch {
            var saved: ActivityDetail? = null
            val ok = runner.run {
                val svc = ActivitiesService(session.client)
                val d = existing
                saved = if (d != null) svc.updateRecord(d.id, input) else svc.createRecord(input)
            }
            val s = saved
            if (!ok || s == null) {
                toasts.error(runner.error?.userMessage ?: ApiError.GENERIC_MESSAGE)
                return@launch
            }
            toasts.success(if (existing == null) "O registro foi adicionado." else "O registro foi atualizado.")
            if (existing == null && pendingFiles.isNotEmpty()) {
                uploading = true
                try {
                    ActivitiesService(session.client).uploadAttachments(s.id, pendingFiles.map { ActivityUploadFile(it.name, it.data, it.mimeType) })
                    toasts.success(if (pendingFiles.size > 1) "Anexos enviados." else "Anexo enviado.")
                } catch (ex: CancellationException) {
                    throw ex
                } catch (ex: Throwable) {
                    toasts.error("O registro foi adicionado, mas os anexos não foram enviados: ${ex.userMessage}")
                } finally {
                    uploading = false
                }
            }
            ActivityEvents.changed()
            request.onSaved?.invoke(s)
            onClose()
        }
    }

    val loadingExisting = request.editId != null && existing == null
    OrvyaScreen(
        title = if (request.editId == null) "Adicionar registro" else "Editar registro",
        navigationIcon = NavIcon.Close("Cancelar") { if (runner.isRunning || uploading) Unit else if (dirty) confirmDiscard = true else onClose() },
        // A ação principal fixa embaixo, só com o formulário na tela (carregando ou com erro, fica só o fechar).
        bottomBar = if (loadingExisting) null else ({
            BottomAction(if (request.editId == null) "Adicionar registro" else "Salvar", loading = runner.isRunning || uploading, testTag = "activities.salvar") { save() }
        }),
    ) {
        if (loadingExisting) {
            val err = loadError
            if (err != null) ErrorStateView(err) { attempt++ } else LoadingStateView()
            return@OrvyaScreen
        }
        OrvyaForm(enabled = !runner.isRunning && !uploading) {
            if (existing?.activity?.matterId == null && request.matter == null) {
                FormSection {
                    EntityPicker("Processo", SuggestType.MATTER, matter, { matter = it })
                    FieldErrorText(errors["matterId"] ?: runner.message("matterId"), Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 6.dp))
                }
            }
            FormSection(
                "Registro",
                footer = if (ActivityText.hasRichFormatting(existing?.activity?.description))
                    "Este registro tem formatação feita no computador; ao salvar no aparelho, ela vira texto simples." else null,
            ) {
                FormMultilineField(
                    "Texto do registro", text, { text = it }, Modifier.testTag("activities.registro.texto"), minLines = 5,
                    error = errors["contentHtml"] ?: runner.message("contentHtml"),
                )
            }
            FormSection {
                val members = ActivityDirectory.members.filter { it.status == null || it.status == "ACTIVE" || it.userId == responsibleId }
                if (members.isNotEmpty()) {
                    FormPicker("Responsável", members.map { ChoiceOption(it.userId, it.name) }, responsibleId, { responsibleId = it })
                }
                FormDateField("Data", day, { d -> if (d != null) day = d })
                FormToggle("Informar hora", hasTime, { hasTime = it })
                if (hasTime) FormTimeField("Hora", time, { time = it })
                FieldErrorText(
                    errors["date"] ?: runner.message("date") ?: runner.message("time"),
                    Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 6.dp),
                )
            }
            if (existing == null) {
                FormSection("Anexos") {
                    Column(Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 8.dp)) {
                        PickedFilesList(pendingFiles, { pendingFiles = it })
                        AttachmentPicker(pendingFiles, { pendingFiles = it })
                    }
                }
            }
        }
    }
}
