package net.orvya.feature.contacts

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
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
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.rememberDismiss
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.state.rememberActionRunner
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.EntityPicker
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.FieldErrorText
import net.orvya.core.ui.FormMultilineField
import net.orvya.core.ui.FormPicker
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.FormTextField
import net.orvya.core.ui.InfoRow
import net.orvya.core.ui.LoadingStateView
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.SegmentedControl
import net.orvya.core.ui.sfIcon
import net.orvya.feature.contacts.data.Consultation
import net.orvya.feature.contacts.data.ConsultationHTML
import net.orvya.feature.contacts.data.ConsultationInput
import net.orvya.feature.contacts.data.ConsultationMatterDraft
import net.orvya.feature.contacts.data.ConsultationsService
import net.orvya.kit.ApiError
import net.orvya.kit.SuggestOption
import net.orvya.kit.SuggestType

private val ErrorPadding = Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 4.dp)

/** "Adicionar/Editar atendimento" (`ConsultationFormModal`): clientes, assunto, processo e primeiro registro. */
@Composable
internal fun ConsultationFormSheet(
    editId: String? = null,
    clients: List<SuggestOption> = emptyList(),
    matter: SuggestOption? = null,
    onSaved: (Consultation) -> Unit,
) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    val service = remember(session.client) { ConsultationsService(session.client) }

    var selectedClients by remember { mutableStateOf(clients) }
    var selectedMatter by remember { mutableStateOf(matter) }
    var subject by remember { mutableStateOf("") }
    var note by remember { mutableStateOf("") }
    var loading by remember { mutableStateOf(editId != null) }
    var loadError by remember { mutableStateOf<Throwable?>(null) }
    var localErrors by remember { mutableStateOf(mapOf<String, String>()) }

    fun err(path: String): String? = localErrors[path] ?: runner.message(path)

    suspend fun load() {
        val id = editId ?: return
        if (!loading && loadError == null) return
        loading = true
        try {
            val c = service.get(id)
            selectedClients = c.clients.map { SuggestOption(id = it.id, label = it.name) }
            subject = c.subject
            selectedMatter = c.matter?.let { SuggestOption(id = it.id, label = it.title, kind = "MATTER") }
            loadError = null
        } catch (e: Throwable) {
            if (e is kotlinx.coroutines.CancellationException) throw e
            loadError = e
        } finally {
            loading = false
        }
    }
    LaunchedEffect(Unit) { load() }

    suspend fun save() {
        val e = LinkedHashMap<String, String>()
        if (selectedClients.isEmpty()) e["clientIds"] = "Informe ao menos um cliente"
        if (subject.isBlank()) e["subject"] = "Obrigatório"
        if (editId == null && note.isBlank()) e["noteHtml"] = "Obrigatório"
        localErrors = e
        if (e.isNotEmpty()) {
            toasts.error(ApiError.VALIDATION_MESSAGE)
            return
        }
        val input = ConsultationInput(
            clientIds = selectedClients.map { it.id },
            subject = subject,
            matterId = selectedMatter?.id,
            noteHtml = if (editId == null) ConsultationHTML.htmlFromPlainText(note) else null,
        )
        var saved: Consultation? = null
        val ok = runner.run { saved = if (editId != null) service.update(editId, input) else service.create(input) }
        val result = saved
        if (ok && result != null) {
            toasts.success(if (editId == null) "O atendimento foi adicionado." else "O atendimento foi atualizado.")
            onSaved(result)
            dismiss()
        } else {
            runner.error?.let { toasts.error(if (it.fieldMessages.isEmpty()) it.userMessage else ApiError.VALIDATION_MESSAGE) }
        }
    }

    OrvyaScreen(
        title = if (editId == null) "Adicionar atendimento" else "Editar atendimento",
        // Ação principal fixa embaixo, só com o formulário na tela (não no carregando nem no erro).
        bottomBar = if (!loading && loadError == null) ({
            BottomAction(
                if (editId == null) "Adicionar atendimento" else "Salvar",
                enabled = !session.contactsReadOnly,
                loading = runner.isRunning,
                testTag = "consultations.salvar",
            ) { scope.launch { save() } }
        }) else null,
    ) {
        when {
            loading -> LoadingStateView()
            loadError != null -> ErrorStateView(loadError!!) { load() }
            else -> OrvyaForm(enabled = !runner.isRunning) {
                FormSection("Clientes") {
                    ContactsMultiContactPicker("Clientes", selectedClients, { selectedClients = it })
                    FieldErrorText(err("clientIds"), ErrorPadding)
                }
                FormSection {
                    FormMultilineField(
                        "Digite o assunto do atendimento", subject, { subject = it.take(300) },
                        Modifier.testTag("consultations.form.subject"), minLines = 1, error = err("subject"),
                    )
                    EntityPicker("Processo", SuggestType.MATTER, selectedMatter, { selectedMatter = it }, placeholder = "Nenhum")
                    FieldErrorText(err("matterId"), ErrorPadding)
                }
                if (editId == null) {
                    FormSection("Primeiro registro") {
                        FormMultilineField(
                            "Registre a conversa ou reunião com o cliente", note, { note = it },
                            Modifier.testTag("consultations.form.note"), minLines = 4, error = err("noteHtml"),
                        )
                    }
                }
            }
        }
    }
}

/** Cliente do processo criado a partir de clientes. */
internal data class MatterClient(val id: String, val name: String)

/**
 * Cria um processo a partir de clientes: "Transformar em processo" do atendimento (`/convert` + `POST /matters` com
 * `fromConsultationId`) e "Adicionar processo" do contato. Campos essenciais; o restante se completa no processo.
 */
@Composable
internal fun ContactsMatterSheet(clients: List<MatterClient>, fromConsultationId: String? = null, onCreated: (String) -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    val service = remember(session.client) { ConsultationsService(session.client) }

    var list by remember { mutableStateOf(clients) }
    var roles by remember { mutableStateOf(mapOf<String, SuggestOption>()) }
    var type by remember { mutableStateOf("LAWSUIT") }
    var cnj by remember { mutableStateOf("") }
    var responsibleId by remember { mutableStateOf(session.me?.user?.id) }
    var visibility by remember { mutableStateOf("PUBLIC") }
    var notes by remember { mutableStateOf("") }
    var title by remember { mutableStateOf<String?>(null) }
    var loading by remember { mutableStateOf(fromConsultationId != null) }
    var loadError by remember { mutableStateOf<Throwable?>(null) }

    suspend fun load() {
        val id = fromConsultationId ?: return
        if (!loading && loadError == null) return
        loading = true
        try {
            val c = service.convert(id, type)
            list = c.clients.map { MatterClient(it.id, it.name) }
            title = c.title
            notes = c.notes ?: ""
            c.responsibleId?.let { responsibleId = it }
            loadError = null
        } catch (e: Throwable) {
            if (e is kotlinx.coroutines.CancellationException) throw e
            loadError = e
        } finally {
            loading = false
        }
    }
    LaunchedEffect(Unit) { load() }

    suspend fun save() {
        if (list.any { roles[it.id] == null }) {
            toasts.error("Informe a qualificação de cada cliente.")
            return
        }
        val draft = ConsultationMatterDraft(
            type = type,
            parties = list.mapIndexed { i, c -> ConsultationMatterDraft.Party(contactId = c.id, roleId = roles[c.id]?.id, isMainClient = i == 0) },
            cnjNumber = if (type == "LAWSUIT") cnj else null,
            responsibleId = responsibleId,
            visibility = visibility,
            notes = notes,
            fromConsultationId = fromConsultationId,
        )
        var createdId: String? = null
        val ok = runner.run { createdId = service.createMatter(draft).id }
        val created = createdId
        if (ok && created != null) {
            toasts.success("Processo criado.")
            dismiss()
            onCreated(created)
        } else {
            runner.error?.let { toasts.error(it.fieldMessages.values.firstOrNull() ?: it.userMessage) }
        }
    }

    OrvyaScreen(
        title = "Adicionar processo",
        // Ação principal fixa embaixo, só com o formulário na tela (não no carregando nem no erro).
        bottomBar = if (!loading && loadError == null) ({
            BottomAction(
                "Adicionar processo",
                enabled = list.isNotEmpty() && !session.contactsReadOnly,
                loading = runner.isRunning,
                testTag = "matterFromClients.salvar",
            ) { scope.launch { save() } }
        }) else null,
    ) {
        when {
            loading -> LoadingStateView()
            loadError != null -> ErrorStateView(loadError!!) { load() }
            else -> OrvyaForm(enabled = !runner.isRunning) {
                title?.let { t ->
                    FormSection { InfoRow("Origem", t, icon = "bubble.left.and.text.bubble.right") }
                }
                FormSection {
                    SegmentedControl(
                        listOf(ChoiceOption("LAWSUIT", "Judicial"), ChoiceOption("CASE", "Extrajudicial")),
                        type, { type = it },
                        Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 8.dp),
                    )
                    if (type == "LAWSUIT") {
                        FormTextField("0000000-00.0000.0.00.0000", cnj, { cnj = ContactsMasks.cnj(it) }, keyboardType = KeyboardType.Number)
                        FieldErrorText(runner.message("cnjNumber"), ErrorPadding)
                    }
                }
                FormSection("Clientes", footer = "Cada cliente precisa de uma qualificação (ex.: Autor, Requerente).") {
                    list.forEach { c ->
                        Column(Modifier.fillMaxWidth()) {
                            Row(Modifier.fillMaxWidth().padding(start = OrvyaLayout.margin, end = OrvyaLayout.margin, top = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                                Icon(sfIcon("person"), contentDescription = null, tint = Orvya.colors.icon, modifier = Modifier.size(22.dp))
                                Spacer(Modifier.width(16.dp))
                                Text(c.name, style = Orvya.type.body, color = Orvya.colors.ink)
                            }
                            EntityPicker(
                                "Qualificação", SuggestType.STAKEHOLDER_ROLE, roles[c.id],
                                { option -> roles = if (option == null) roles - c.id else roles + (c.id to option) },
                                placeholder = "Selecione",
                            )
                        }
                    }
                    FieldErrorText(runner.message("parties"), ErrorPadding)
                }
                FormSection {
                    ContactsMemberSelect("Responsável", responsibleId, { responsibleId = it }, allowsNone = false)
                    FieldErrorText(runner.message("responsibleId"), ErrorPadding)
                    FormPicker(
                        "Visibilidade",
                        listOf(ChoiceOption("PUBLIC", "Público"), ChoiceOption("PRIVATE", "Privado")),
                        visibility, { visibility = it },
                    )
                }
                FormSection("Observações") {
                    FormMultilineField("Observações", notes, { notes = it })
                }
            }
        }
    }
}
