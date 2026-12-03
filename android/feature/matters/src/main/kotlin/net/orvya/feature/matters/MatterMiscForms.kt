package net.orvya.feature.matters

import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.input.ImeAction
import kotlinx.coroutines.launch
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.rememberDismiss
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.state.rememberActionRunner
import net.orvya.core.theme.Orvya
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.FormMultilineField
import net.orvya.core.ui.FormPicker
import net.orvya.core.ui.FormRow
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.FormTextField
import net.orvya.core.ui.FormToggle
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.SegmentedControl
import net.orvya.core.ui.sfIcon
import net.orvya.feature.matters.data.MatterCNJ
import net.orvya.feature.matters.data.MatterConsultationInput
import net.orvya.feature.matters.data.MatterDetail
import net.orvya.feature.matters.data.MatterHTML
import net.orvya.feature.matters.data.MatterInstanceInput
import net.orvya.feature.matters.data.MatterInstanceRow
import net.orvya.feature.matters.data.MatterLabels
import net.orvya.feature.matters.data.MattersLinkedService
import net.orvya.feature.matters.data.MattersService
import net.orvya.kit.SuggestOption
import net.orvya.kit.SuggestType
import net.orvya.kit.nilIfBlank

/** Recurso ou desdobramento: "Buscar no tribunal" ou "Adicionar manualmente", com a opção de monitorar. */
@Composable
internal fun MatterInstanceFormView(matter: MatterDetail, kind: String, onSaved: () -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    var mode by remember { mutableStateOf("AUTO") }
    var parentId by remember { mutableStateOf("ROOT") }
    var instance by remember { mutableStateOf("SECOND") }
    var court by remember { mutableStateOf<SuggestOption?>(null) }
    var searchType by remember { mutableStateOf("") }
    var cnj by remember { mutableStateOf("") }
    var monitor by remember { mutableStateOf(false) }
    var origins by remember { mutableStateOf<List<MatterInstanceRow>>(emptyList()) }
    var rootInstance by remember { mutableStateOf<String?>(null) }
    var localErrors by remember { mutableStateOf<Map<String, String>>(emptyMap()) }

    val title = if (kind == "APPEAL") "Adicionar recurso" else "Adicionar desdobramento"
    val instanceOptions = MatterLabels.instances.filter { if (kind == "APPEAL") it.first != "FIRST" && it.first != "OTHER" else it.first != "OTHER" }
    val noSlots = run {
        val plan = session.me?.plan
        val limit = plan?.limits?.monitoredLawsuits
        plan != null && limit != null && limit.toInt() - plan.usage.monitoredLawsuits < 1
    }

    LaunchedEffect(Unit) {
        runCatching { MattersService(session.client).instances(matter.id) }.getOrNull()?.let { r ->
            origins = r.items
            rootInstance = r.root.instance
        }
    }

    fun save() {
        val errs = mutableMapOf<String, String>()
        if (court == null) errs["courtId"] = "Obrigatório"
        if (mode == "AUTO" && searchType.isEmpty()) errs["searchType"] = "Obrigatório"
        if (mode == "AUTO" && searchType == "CNJ" && MatterCNJ.digits(cnj).length != 20) errs["cnjNumber"] = "Número CNJ inválido"
        localErrors = errs
        val c = court
        if (errs.isNotEmpty() || c == null) return
        val input = MatterInstanceInput(
            kind = kind, mode = mode, parentId = if (kind == "INCIDENT" && parentId != "ROOT") parentId else null, instance = instance,
            courtId = c.id, searchType = searchType.ifEmpty { null }, cnjNumber = cnj.nilIfBlank, monitor = monitor,
        )
        val svc = MattersService(session.client)
        scope.launch {
            var row: MatterInstanceRow? = null
            if (!runner.run { row = svc.addInstance(matter.id, input) }) return@launch
            val r = row ?: return@launch
            when {
                monitor && !r.isMonitored -> toasts.info("Cadastro concluído. O monitoramento ficou desligado porque não há vagas disponíveis.")
                mode == "AUTO" && r.found == false -> toasts.info("Processo não localizado no tribunal. O vínculo foi registrado com falha de conexão.")
                else -> toasts.success(if (kind == "APPEAL") "Recurso adicionado." else "Desdobramento adicionado.")
            }
            session.refresh()
            onSaved()
            dismiss()
        }
    }

    OrvyaScreen(
        title = title,
        // "Adicionar recurso" ou "Adicionar desdobramento", como o título.
        bottomBar = { BottomAction(title, loading = runner.isRunning, testTag = "matters.instancia.salvar") { save() } },
    ) {
        OrvyaForm(enabled = !runner.isRunning) {
            MatterFormError(runner)
            FormSection(footer = "Fica vinculado ao processo principal.") {
                FormRow {
                    SegmentedControl(
                        listOf(ChoiceOption("AUTO", "Buscar no tribunal"), ChoiceOption("MANUAL", "Adicionar manualmente")),
                        mode,
                        { mode = it },
                        Modifier.weight(1f).testTag("matters.instancia.modo"),
                    )
                }
            }
            FormSection {
                if (kind == "INCIDENT") {
                    FormPicker(
                        "Desdobramento de",
                        listOf(ChoiceOption("ROOT", MatterLabels.instance(rootInstance).nilIfBlank ?: "1º Grau")) + origins.map { o ->
                            ChoiceOption(o.id, "${MatterLabels.instanceKind(o.kind)} — ${MatterLabels.instance(o.instance)}${o.court?.let { " (${it.code})" } ?: ""}")
                        },
                        parentId,
                        { parentId = it },
                    )
                }
                FormPicker("Instância", instanceOptions.map { ChoiceOption(it.first, it.second) }, instance, { instance = it })
                MatterFieldError(runner.fieldMessage("instance"))
                MatterSuggestField("Tribunal", SuggestType.COURT, court, { court = it }, placeholder = "Selecione o tribunal", testTag = "matters.instancia.tribunal")
                MatterFieldError(localErrors["courtId"] ?: runner.fieldMessage("courtId"))
            }
            FormSection(
                footer = if (mode == "AUTO") {
                    if (noSlots) "Não há vagas para novos monitoramentos. Você ainda pode consultar e cadastrar."
                    else "A consulta não consome vagas. Monitorar um CNJ ainda não monitorado usa uma vaga."
                } else null,
            ) {
                if (mode == "AUTO") {
                    FormPicker(
                        "Tipo de pesquisa",
                        listOf(ChoiceOption("", "Selecione o tipo de pesquisa")) + MatterLabels.courtSearchTypes.map { ChoiceOption(it.first, it.second) },
                        searchType,
                        { searchType = it },
                    )
                    MatterFieldError(localErrors["searchType"] ?: runner.fieldMessage("searchType"))
                    if (searchType == "CNJ") {
                        MatterCnjField(cnj, { cnj = it })
                        MatterFieldError(localErrors["cnjNumber"] ?: runner.fieldMessage("cnjNumber"))
                    }
                } else {
                    MatterCnjField(cnj, { cnj = it })
                    MatterFieldError(runner.fieldMessage("cnjNumber"))
                }
                FormPicker(
                    "Monitoramento",
                    listOf(ChoiceOption(false, "Somente cadastrar"), ChoiceOption(true, "Monitorar após cadastrar")),
                    monitor,
                    { monitor = it },
                )
            }
        }
    }
}

/** Atendimento já vinculado ao processo: clientes, assunto, primeiro registro e responsável. */
@Composable
internal fun MatterConsultationFormView(matter: MatterDetail, onSaved: () -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    var clientIds by remember { mutableStateOf(setOfNotNull(matter.mainClient?.contactId)) }
    var extra by remember { mutableStateOf<List<SuggestOption>>(emptyList()) }
    var subject by remember { mutableStateOf("") }
    var note by remember { mutableStateOf("") }
    var responsibleId by remember { mutableStateOf<String?>(null) }
    var localErrors by remember { mutableStateOf<Map<String, String>>(emptyMap()) }

    LaunchedEffect(Unit) { if (responsibleId == null) responsibleId = session.me?.user?.id }

    fun toggle(id: String, on: Boolean) {
        clientIds = if (on) clientIds + id else clientIds - id
    }

    fun save() {
        val errs = mutableMapOf<String, String>()
        if (clientIds.isEmpty()) errs["clientIds"] = "Selecione ao menos um cliente"
        if (subject.isBlank()) errs["subject"] = "Obrigatório"
        if (note.isBlank()) errs["noteHtml"] = "Obrigatório"
        localErrors = errs
        if (errs.isNotEmpty()) return
        val input = MatterConsultationInput(clientIds.toList(), subject.trim(), matter.id, responsibleId, MatterHTML.fromPlainText(note))
        val linked = MattersLinkedService(session.client)
        scope.launch {
            if (!runner.run { linked.createConsultation(input) }) return@launch
            toasts.success("Atendimento adicionado.")
            onSaved()
            dismiss()
        }
    }

    OrvyaScreen(
        title = "Adicionar atendimento",
        bottomBar = { BottomAction("Adicionar atendimento", loading = runner.isRunning, testTag = "matters.atendimento.salvar") { save() } },
    ) {
        OrvyaForm(enabled = !runner.isRunning) {
            MatterFormError(runner)
            FormSection("Clientes") {
                matter.parties.filter { it.isClient }.forEach { p ->
                    FormToggle(p.contactName, p.contactId in clientIds, { toggle(p.contactId, it) })
                }
                extra.forEach { o -> FormToggle(o.label, o.id in clientIds, { toggle(o.id, it) }) }
                // Campo cinza de adicionar, como o "Adicionar cliente" do atendimento criado pelo contato.
                MatterSuggestField("Adicionar cliente", SuggestType.CONTACT, null, { option ->
                    if (option != null) {
                        if (extra.none { it.id == option.id } && matter.parties.none { it.contactId == option.id }) extra = extra + option
                        clientIds = clientIds + option.id
                    }
                }, addField = true)
                MatterFieldError(localErrors["clientIds"] ?: runner.fieldMessage("clientIds"))
            }
            FormSection {
                FormTextField("Assunto", subject, { subject = it }, Modifier.testTag("matters.atendimento.assunto"), imeAction = ImeAction.Next)
                MatterFieldError(localErrors["subject"] ?: runner.fieldMessage("subject"))
                MatterValueRow("Processo", matter.title)
                MatterMemberField("Responsável", responsibleId, { responsibleId = it })
            }
            FormSection("Primeiro registro") {
                FormMultilineField("Registro do atendimento", note, { note = it }, minLines = 4)
                MatterFieldError(localErrors["noteHtml"] ?: runner.fieldMessage("noteHtml"))
            }
        }
    }
}

/** Sentido do apenso. */
internal enum class MatterAttachMode { CHILD, PARENT }

/** "Apensar outro processo a este" / "Apensar este processo a outro". */
@Composable
internal fun MatterAttachSheet(matter: MatterDetail, mode: MatterAttachMode, onSaved: (MatterDetail) -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    var target by remember { mutableStateOf<SuggestOption?>(null) }
    val child = mode == MatterAttachMode.CHILD
    val title = if (child) "Apensar processo" else "Apensar a outro processo"

    fun save() {
        val t = target ?: return
        val svc = MattersService(session.client)
        scope.launch {
            var saved: MatterDetail? = null
            if (!runner.run { saved = if (child) svc.attach(matter.id, t.id) else svc.attachTo(matter.id, t.id) }) return@launch
            val result = saved ?: return@launch
            toasts.success("Apenso registrado.")
            onSaved(result)
            dismiss()
        }
    }

    OrvyaScreen(
        title = title,
        bottomBar = { BottomAction(title, enabled = target != null, loading = runner.isRunning, testTag = "matters.apenso.salvar") { save() } },
    ) {
        OrvyaForm(enabled = !runner.isRunning) {
            runner.error?.let { e -> MatterFieldError(e.fieldMessages["childId"] ?: e.fieldMessages["parentId"] ?: e.userMessage) }
            FormSection(footer = if (child) "O processo escolhido fica apensado a “${matter.title}”." else "“${matter.title}” fica apensado ao processo escolhido.") {
                MatterSuggestField(
                    if (child) "Processo apensado" else "Processo principal", SuggestType.MATTER, target, { target = it },
                    placeholder = "Selecionar", exclude = setOf(matter.id), testTag = "matters.apenso.processo",
                )
            }
        }
    }
}

/** "Alterar instância atual". */
@Composable
internal fun MatterCurrentInstanceSheet(matter: MatterDetail, onSaved: (MatterDetail) -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    var instance by remember { mutableStateOf(matter.instance ?: "FIRST") }

    fun save() {
        val svc = MattersService(session.client)
        val value = instance
        scope.launch {
            var saved: MatterDetail? = null
            if (!runner.run { saved = svc.setCurrentInstance(matter.id, value) }) return@launch
            val result = saved ?: return@launch
            toasts.success("Instância atual alterada.")
            onSaved(result)
            dismiss()
        }
    }

    OrvyaScreen(
        title = "Alterar instância atual",
        bottomBar = { BottomAction("Salvar", loading = runner.isRunning, testTag = "matters.instanciaAtual.salvar") { save() } },
    ) {
        OrvyaForm(enabled = !runner.isRunning) {
            runner.error?.let { MatterFieldError(it.userMessage) }
            FormSection {
                // Lista de opções com a marca na escolhida (o `Picker` em linha do iOS).
                MatterLabels.instances.forEach { (value, label) ->
                    FormRow(onClick = { instance = value }) {
                        Text(label, style = Orvya.type.body, color = Orvya.colors.ink, modifier = Modifier.weight(1f))
                        if (instance == value) Icon(sfIcon("checkmark"), contentDescription = "Selecionado", tint = Orvya.colors.brandPrimary)
                    }
                }
            }
        }
    }
}
