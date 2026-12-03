package net.orvya.feature.matters

import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import java.time.LocalTime
import kotlinx.coroutines.launch
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.rememberDismiss
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.state.rememberActionRunner
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.FormDateField
import net.orvya.core.ui.FormMultilineField
import net.orvya.core.ui.FormPicker
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.FormTimeField
import net.orvya.core.ui.FormToggle
import net.orvya.core.ui.OrvyaForm
import net.orvya.feature.matters.data.MatterHTML
import net.orvya.feature.matters.data.MatterInstanceRow
import net.orvya.feature.matters.data.MatterMovement
import net.orvya.feature.matters.data.MatterMovementInput
import net.orvya.feature.matters.data.MattersService
import net.orvya.kit.SaoPaulo
import net.orvya.kit.SuggestOption
import net.orvya.kit.SuggestType

/** "Adicionar andamento" / "Editar andamento": texto, responsável, data e hora, e o compartilhamento no portal do cliente. */
@Composable
internal fun MatterMovementFormView(
    matter: MatterChoice?,
    movement: MatterMovement?,
    instances: List<MatterInstanceRow>,
    onSaved: (MatterMovement) -> Unit,
) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()

    // Data e hora civis do andamento (o servidor grava em America/Sao_Paulo).
    val occurred = remember { movement?.occurredAt?.atZone(SaoPaulo) }
    var picked by remember { mutableStateOf<SuggestOption?>(null) }
    var text by remember { mutableStateOf(movement?.let { MatterHTML.toEditableText(it.contentHtml) } ?: "") }
    var responsibleId by remember { mutableStateOf(movement?.responsibleId) }
    var day by remember { mutableStateOf(occurred?.toLocalDate() ?: session.matterToday()) }
    var hasTime by remember { mutableStateOf(occurred != null && !(occurred.hour == 0 && occurred.minute == 0)) }
    var time by remember { mutableStateOf(occurred?.toLocalTime()?.withSecond(0)?.withNano(0) ?: LocalTime.now(session.matterZone).withSecond(0).withNano(0)) }
    var instanceId by remember { mutableStateOf(movement?.instanceId ?: "") }
    var share by remember { mutableStateOf(movement?.shareWithClient ?: false) }
    var localErrors by remember { mutableStateOf<Map<String, String>>(emptyMap()) }

    val matterId = matter?.id ?: picked?.id

    LaunchedEffect(Unit) { if (responsibleId == null) responsibleId = session.me?.user?.id }

    fun save() {
        val errs = mutableMapOf<String, String>()
        if (matterId == null) errs["matter"] = "Obrigatório"
        if (text.isBlank()) errs["contentHtml"] = "Obrigatório"
        localErrors = errs
        if (errs.isNotEmpty() || matterId == null) return
        val input = MatterMovementInput(
            contentHtml = MatterHTML.fromPlainText(text),
            responsibleId = responsibleId,
            date = day,
            time = if (hasTime) matterTimeString(time.hour, time.minute) else null,
            instanceId = instanceId.ifEmpty { null },
            shareWithClient = share,
        )
        val svc = MattersService(session.client)
        val editing = movement
        scope.launch {
            var saved: MatterMovement? = null
            val ok = runner.run {
                saved = if (editing != null) svc.updateMovement(matterId, editing.id, input) else svc.createMovement(matterId, input)
            }
            val result = saved
            if (!ok || result == null) return@launch
            toasts.success(if (editing == null) "O andamento foi adicionado." else "O andamento foi atualizado.")
            onSaved(result)
            dismiss()
        }
    }

    OrvyaScreen(
        title = if (movement == null) "Adicionar andamento" else "Editar andamento",
        bottomBar = {
            BottomAction(if (movement == null) "Adicionar andamento" else "Salvar", loading = runner.isRunning, testTag = "matters.andamento.salvar") { save() }
        },
    ) {
        OrvyaForm(enabled = !runner.isRunning) {
            MatterFormError(runner)
            FormSection {
                if (matter == null) {
                    MatterSuggestField("Processo", SuggestType.MATTER, picked, { picked = it }, placeholder = "Selecionar")
                    MatterFieldError(localErrors["matter"])
                } else {
                    MatterValueRow("Processo", matter.title)
                }
            }
            FormSection("Andamento") {
                FormMultilineField("Texto do andamento", text, { text = it }, Modifier.testTag("matters.andamento.texto"), minLines = 4)
                MatterFieldError(localErrors["contentHtml"] ?: runner.fieldMessage("contentHtml"))
                val html = movement?.contentHtml
                if (html != null && (html.contains("<strong") || html.contains("<em") || html.contains("<ul"))) {
                    MatterNote("A formatação (negrito, listas) é substituída por texto simples ao salvar pelo app.")
                }
            }
            FormSection {
                MatterMemberField("Responsável", responsibleId, { responsibleId = it }, testTag = "matters.andamento.responsavel")
                MatterFieldError(runner.fieldMessage("responsibleId"))
                FormDateField("Data", day, { it?.let { d -> day = d } })
                FormToggle("Informar hora", hasTime, { hasTime = it })
                if (hasTime) FormTimeField("Hora", time, { time = it })
                MatterFieldError(runner.fieldMessage("date") ?: runner.fieldMessage("time"))
                if (instances.isNotEmpty()) {
                    FormPicker(
                        "Instância",
                        listOf(ChoiceOption("", "Processo principal")) + instances.map { ChoiceOption(it.id, it.label) },
                        instanceId,
                        { instanceId = it },
                    )
                }
            }
            FormSection {
                FormToggle("Compartilhar com o cliente no portal", share, { share = it }, Modifier.testTag("matters.andamento.compartilhar"))
                MatterFieldError(runner.fieldMessage("shareWithClient"))
            }
        }
    }
}
