package net.orvya.feature.contacts

import android.content.Context
import androidx.compose.foundation.layout.Spacer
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
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import net.orvya.core.files.AttachmentPicker
import net.orvya.core.files.FilePreviewer
import net.orvya.core.files.PickedFile
import net.orvya.core.files.PickedFilesList
import net.orvya.core.files.TemporaryFiles
import net.orvya.core.files.openFile
import net.orvya.core.files.openUrl
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.NavIcon
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.rememberDismiss
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.session.ToastCenter
import net.orvya.core.state.LoadState
import net.orvya.core.state.rememberActionRunner
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.EmptyStateView
import net.orvya.core.ui.EntityPicker
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.FieldErrorText
import net.orvya.core.ui.FormMultilineField
import net.orvya.core.ui.FormPicker
import net.orvya.core.ui.FormRow
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.FormTextField
import net.orvya.core.ui.FormToggle
import net.orvya.core.ui.LoadingStateView
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.SegmentedControl
import net.orvya.core.ui.sfIcon
import net.orvya.feature.contacts.data.DocumentGenerateInput
import net.orvya.feature.contacts.data.DocumentLabels
import net.orvya.feature.contacts.data.DocumentLinkInput
import net.orvya.feature.contacts.data.DocumentLinks
import net.orvya.feature.contacts.data.DocumentRecord
import net.orvya.feature.contacts.data.DocumentTemplate
import net.orvya.feature.contacts.data.DocumentUpdate
import net.orvya.feature.contacts.data.DocumentUploadFile
import net.orvya.feature.contacts.data.DocumentsService
import net.orvya.kit.ApiError
import net.orvya.kit.MultipartForm
import net.orvya.kit.SuggestOption
import net.orvya.kit.SuggestType

private val ErrorPadding = Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 4.dp)
private val FieldPadding = Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 8.dp)

/** Contexto de criação (processo/atendimento e pessoa já escolhidos pela tela de origem). */
internal data class DocumentsContext(val link: SuggestOption? = null, val person: SuggestOption? = null) {
    companion object {
        fun matter(id: String, title: String) = SuggestOption(id = id, label = title, kind = "MATTER")
        fun consultation(id: String, subject: String) = SuggestOption(id = id, label = subject, kind = "CONSULTATION")
    }
}

/** Modos do formulário de documento. */
internal sealed class DocumentFormMode {
    data object Upload : DocumentFormMode()
    data object Link : DocumentFormMode()
    data class Edit(val id: String) : DocumentFormMode()
}

/** Abre um documento: link no navegador; arquivo ou documento padrão no visualizador do aparelho (com compartilhar). */
internal object DocumentsOpener {
    suspend fun open(d: DocumentRecord, service: DocumentsService, previewer: FilePreviewer, toasts: ToastCenter, context: Context) {
        if (d.isLink) {
            val url = d.linkURL
            if (url != null) openUrl(context, url) else toasts.error("Link inválido.")
            return
        }
        previewer.open { service.file(d) }
    }
}

/** Enviar documento (arquivos), adicionar link ou editar documento (`DocumentFormModal`). */
@Composable
internal fun DocumentFormSheet(mode: DocumentFormMode, context: DocumentsContext = DocumentsContext(), onSaved: () -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    val service = remember(session.client) { DocumentsService(session.client) }
    val editId = (mode as? DocumentFormMode.Edit)?.id

    var files by remember { mutableStateOf<List<PickedFile>>(emptyList()) }
    var description by remember { mutableStateOf("") }
    var url by remember { mutableStateOf("") }
    var link by remember { mutableStateOf(context.link) }
    var person by remember { mutableStateOf(context.person) }
    var responsibleId by remember { mutableStateOf(if (editId == null) session.me?.user?.id else null) }
    var shareWithClient by remember { mutableStateOf(false) }
    var existing by remember { mutableStateOf<DocumentRecord?>(null) }
    var loading by remember { mutableStateOf(editId != null) }
    var loadError by remember { mutableStateOf<Throwable?>(null) }
    var localErrors by remember { mutableStateOf(mapOf<String, String>()) }

    val isLinkKind = mode == DocumentFormMode.Link || existing?.kind == "LINK"
    val isStandardHTML = existing?.isStandardHTML == true
    val title = when (mode) {
        DocumentFormMode.Upload -> "Enviar documento"
        DocumentFormMode.Link -> "Adicionar link"
        is DocumentFormMode.Edit -> if (isLinkKind) "Editar link" else if (isStandardHTML) "Editar documento padrão" else "Editar documento"
    }
    // Ação principal, fixa embaixo: o verbo e o objeto do título na criação (no plural com vários arquivos) e "Salvar" na edição.
    val actionTitle = when (mode) {
        DocumentFormMode.Upload -> if (files.size > 1) "Enviar documentos" else "Enviar documento"
        DocumentFormMode.Link -> "Adicionar link"
        is DocumentFormMode.Edit -> "Salvar"
    }

    fun err(path: String): String? = localErrors[path] ?: runner.message(path)

    fun links() = DocumentLinks(
        matterId = if (link?.kind == "CONSULTATION") null else link?.id,
        consultationId = if (link?.kind == "CONSULTATION") link?.id else null,
        contactId = person?.id,
        responsibleId = responsibleId,
        shareWithClient = if (editId == null) shareWithClient else null,
    )

    suspend fun load() {
        val id = editId ?: return
        if (!loading && loadError == null) return
        loading = true
        try {
            val d = service.get(id)
            existing = d
            description = d.description
            url = d.url ?: ""
            link = d.matter?.let { DocumentsContext.matter(it.id, it.title) } ?: d.consultation?.let { DocumentsContext.consultation(it.id, it.subject) }
            person = d.contact?.let { SuggestOption(id = it.id, label = it.name) }
            responsibleId = d.responsibleId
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
        if (description.isBlank()) e["description"] = "Obrigatório"
        if (mode == DocumentFormMode.Upload && files.isEmpty()) e["files"] = "Selecione ao menos um arquivo"
        if (isLinkKind && url.isBlank()) e["url"] = "Obrigatório"
        localErrors = e
        if (e.isNotEmpty()) {
            toasts.error(ApiError.VALIDATION_MESSAGE)
            return
        }
        val l = links()
        val text = description.trim()
        val uploads = files.map { DocumentUploadFile(it.data, it.name, it.mimeType) }
        val address = url.trim()
        var message = ""
        val ok = runner.run {
            when (mode) {
                DocumentFormMode.Upload -> {
                    val created = service.upload(uploads, text, l)
                    message = if (created.size > 1) "${created.size} documentos foram adicionados." else "O documento foi adicionado."
                }
                DocumentFormMode.Link -> {
                    service.createLink(DocumentLinkInput(address, text, l))
                    message = "O link foi adicionado."
                }
                is DocumentFormMode.Edit -> {
                    val patch = DocumentUpdate.withLinks(text, l, if (isLinkKind) address else null)
                    val file = uploads.firstOrNull()
                    if (file != null) service.replaceFile(mode.id, file, patch) else service.update(mode.id, patch)
                    message = if (isLinkKind) "O link foi alterado." else "O documento foi alterado."
                }
            }
        }
        if (ok) {
            toasts.success(message)
            onSaved()
            dismiss()
        } else {
            runner.error?.let { toasts.error(if (it.fieldMessages.isEmpty()) it.userMessage else ApiError.VALIDATION_MESSAGE) }
        }
    }

    OrvyaScreen(
        title = title,
        // Ação principal fixa embaixo, só com o formulário na tela (não no carregando nem no erro).
        bottomBar = if (!loading && loadError == null) ({
            BottomAction(actionTitle, enabled = !session.contactsReadOnly, loading = runner.isRunning, testTag = "documents.salvar") {
                scope.launch { save() }
            }
        }) else null,
    ) {
        when {
            loading -> LoadingStateView()
            loadError != null -> ErrorStateView(loadError!!) { load() }
            else -> OrvyaForm(enabled = !runner.isRunning) {
                if (mode == DocumentFormMode.Upload) {
                    FormSection("Arquivos", footer = "Até ${MultipartForm.MAX_FILES} arquivos de até 25 MB cada (29 MB por envio).") {
                        PickedFilesList(files, { files = it }, FieldPadding)
                        AttachmentPicker(files, { files = it }, FieldPadding, label = if (files.isEmpty()) "Escolher arquivos" else "Adicionar mais arquivos")
                        FieldErrorText(err("files"), ErrorPadding)
                    }
                } else if (editId != null && !isLinkKind && !isStandardHTML) {
                    FormSection("Arquivo") {
                        existing?.fileName?.let { name ->
                            FormRow {
                                Icon(sfIcon("doc"), contentDescription = null, tint = Orvya.colors.icon, modifier = Modifier.size(22.dp))
                                Spacer(Modifier.width(16.dp))
                                Text(name, style = Orvya.type.body, color = Orvya.colors.ink, modifier = Modifier.weight(1f))
                            }
                        }
                        PickedFilesList(files, { files = it }, FieldPadding)
                        if (files.isEmpty()) {
                            AttachmentPicker(files, { files = it }, FieldPadding, maxFiles = 1, label = "Substituir arquivo", allowsMultiple = false)
                        }
                    }
                }
                if (isLinkKind) {
                    FormSection("Link") {
                        FormTextField(
                            "https://", url, { url = it }, Modifier.testTag("documents.form.url"),
                            keyboardType = KeyboardType.Uri, capitalization = KeyboardCapitalization.None, error = err("url"),
                        )
                    }
                }
                FormSection(if (isStandardHTML) "Título" else "Descrição", footer = "${description.length}/${DocumentLabels.DESCRIPTION_MAX}") {
                    FormMultilineField(
                        "Ex.: Contrato de honorários assinado", description, { description = it.take(DocumentLabels.DESCRIPTION_MAX) },
                        Modifier.testTag("documents.form.description"), minLines = 1, error = err("description") ?: err("title"),
                    )
                }
                FormSection("Vínculos") {
                    EntityPicker("Processo ou atendimento", SuggestType.MATTER_OR_CONSULTATION, link, { link = it }, placeholder = "Nenhum")
                    FieldErrorText(err("matterId") ?: err("consultationId"), ErrorPadding)
                    EntityPicker("Pessoa", SuggestType.CONTACT, person, { person = it }, placeholder = "Nenhuma")
                    FieldErrorText(err("contactId"), ErrorPadding)
                    ContactsMemberSelect("Responsável", responsibleId, { responsibleId = it }, allowsNone = false)
                    FieldErrorText(err("responsibleId"), ErrorPadding)
                }
                if (editId == null) {
                    FormSection(footer = "Publica o documento no portal do cliente.") {
                        FormToggle("Compartilhar com o cliente", shareWithClient, { shareWithClient = it })
                    }
                }
                val html = existing?.contentHtml
                if (isStandardHTML && !html.isNullOrEmpty()) {
                    FormSection("Conteúdo", footer = "O texto é editado no Orvya para computador. Aqui você altera o título e os vínculos.") {
                        FormRow { ContactsHTMLText(html) }
                    }
                }
            }
        }
    }
}

/**
 * Gerar documento a partir de modelo (`GeneratedDocumentForm`): modelo, vínculos, responsável, título e formato; depois as
 * variáveis próprias do modelo Word. Gera, salva e abre o arquivo.
 */
@Composable
internal fun DocumentGenerateSheet(context: DocumentsContext = DocumentsContext(), onGenerated: (DocumentRecord) -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val androidContext = LocalContext.current
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    val service = remember(session.client) { DocumentsService(session.client) }

    var templates by remember { mutableStateOf<LoadState<List<DocumentTemplate>>>(LoadState.Idle) }
    var pdfAvailable by remember { mutableStateOf(false) }
    var templateId by remember { mutableStateOf("") }
    var link by remember { mutableStateOf(context.link) }
    var person by remember { mutableStateOf(context.person) }
    var responsibleId by remember { mutableStateOf(session.me?.user?.id) }
    var customTitle by remember { mutableStateOf<String?>(null) }
    var previewTitle by remember { mutableStateOf<String?>(null) }
    var format by remember { mutableStateOf(DocumentGenerateInput.Format.DOCX) }
    var askingVariables by remember { mutableStateOf(false) }
    var customValues by remember { mutableStateOf(mapOf<String, String>()) }
    var opening by remember { mutableStateOf(false) }

    val list = (templates as? LoadState.Loaded)?.value
    val template = list?.firstOrNull { it.id == templateId }
    val effectiveTitle = customTitle ?: previewTitle ?: template?.baseTitle ?: ""
    val pdfEnabled = (template?.let { !it.isDocx } ?: true) || pdfAvailable
    // Modelo, responsável e título escolhidos (e o PDF só quando disponível).
    val canGenerate = !(templateId.isEmpty() || responsibleId == null || effectiveTitle.isEmpty() ||
        (format == DocumentGenerateInput.Format.PDF && !pdfEnabled) || session.contactsReadOnly)

    fun input(): DocumentGenerateInput? {
        val r = responsibleId ?: return null
        if (templateId.isEmpty()) return null
        return DocumentGenerateInput(
            templateId = templateId,
            title = customTitle ?: template?.baseTitle ?: "",
            matterId = if (link?.kind == "CONSULTATION") null else link?.id,
            consultationId = if (link?.kind == "CONSULTATION") link?.id else null,
            contactId = person?.id,
            responsibleId = r,
            format = format,
            customValues = customValues,
        )
    }

    suspend fun loadTemplates() {
        if (list == null) templates = LoadState.Loading
        try {
            coroutineScope {
                val caps = async { runCatching { service.capabilities().pdfAvailable }.getOrDefault(false) }
                templates = LoadState.Loaded(service.templates())
                pdfAvailable = caps.await()
            }
        } catch (e: ApiError.Cancelled) {
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            templates = LoadState.Failed(e)
        }
    }
    LaunchedEffect(Unit) { loadTemplates() }

    // Título calculado com as variáveis do nome do arquivo do modelo (`/generated-title`), enquanto não for editado.
    LaunchedEffect(templateId, link?.id, person?.id, responsibleId) {
        val t = template ?: return@LaunchedEffect
        if (customTitle != null || !t.hasTitleVariables) return@LaunchedEffect
        val body = input()?.copy(title = t.baseTitle) ?: return@LaunchedEffect
        delay(250)
        previewTitle = runCatching { service.previewTitle(body) }.getOrNull()
    }

    suspend fun generate(complete: Boolean) {
        val body = input()?.copy(title = effectiveTitle) ?: return
        if (!complete) {
            // O modelo pode ter mudado: relê para saber das variáveis próprias.
            try {
                val current = service.templates()
                templates = LoadState.Loaded(current)
                val chosen = current.firstOrNull { it.id == templateId }
                if (chosen == null) {
                    templateId = ""
                    toasts.error("Este modelo foi excluído. Escolha outro modelo.")
                    return
                }
                if (chosen.customVariables.isNotEmpty()) {
                    askingVariables = true
                    return
                }
            } catch (e: Throwable) {
                if (e is kotlinx.coroutines.CancellationException) throw e
                toasts.error(e)
                return
            }
        }
        var generated: DocumentRecord? = null
        val ok = runner.run { generated = service.generate(body) }
        val doc = generated
        if (!ok || doc == null) {
            runner.error?.let { toasts.error(it.fieldMessages.values.firstOrNull() ?: it.userMessage) }
            return
        }
        onGenerated(doc)
        opening = true
        val opened = try {
            val file = service.file(doc)
            val local = withContext(Dispatchers.IO) { TemporaryFiles.write(androidContext, file) }
            openFile(androidContext, local, file.mimeType)
            true
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            false
        } finally {
            opening = false
        }
        if (opened) toasts.success("Documento gerado e salvo.")
        else toasts.info("O documento foi salvo, mas o download não foi concluído. Use Abrir na lista para tentar novamente.")
        askingVariables = false
    }

    val busy = runner.isRunning || opening
    OrvyaScreen(
        title = if (askingVariables) "Completar o documento" else "Gerar documento",
        // Na etapa das variáveis, a seta volta ao formulário; senão, o X fecha a folha.
        navigationIcon = if (askingVariables) NavIcon.Back { if (!busy) askingVariables = false } else NavIcon.Auto,
        // Fixo embaixo nas duas etapas (com variáveis próprias, a próxima pede os valores antes de gerar).
        bottomBar = if (list != null && list.isNotEmpty()) ({
            BottomAction("Gerar documento", enabled = canGenerate, loading = busy, testTag = "documents.gerar") {
                scope.launch { generate(askingVariables) }
            }
        }) else null,
    ) {
        when (val s = templates) {
            LoadState.Idle, LoadState.Loading -> LoadingStateView()
            is LoadState.Failed -> ErrorStateView(s.error) { loadTemplates() }
            is LoadState.Loaded -> when {
                s.value.isEmpty() -> EmptyStateView("Nenhum modelo cadastrado", "Cadastre modelos em Documentos › Modelos.", "doc.badge.gearshape")
                askingVariables && template != null -> OrvyaForm(enabled = !busy) {
                    FormSection(footer = "Campos vazios ficam em branco no documento.") {
                        template.customVariables.forEach { v ->
                            FormMultilineField(v.label, customValues[v.name] ?: "", { customValues = customValues + (v.name to it.take(2000)) }, minLines = 1)
                        }
                    }
                }
                else -> OrvyaForm(enabled = !busy) {
                    FormSection {
                        FormPicker(
                            "Modelo",
                            listOf(ChoiceOption("", "Escolha o modelo")) + s.value.map { ChoiceOption(it.id, it.title) },
                            templateId,
                            {
                                if (it != templateId) {
                                    templateId = it
                                    customTitle = null
                                    previewTitle = null
                                    customValues = emptyMap()
                                    format = DocumentGenerateInput.Format.DOCX
                                }
                            },
                            Modifier.testTag("documents.gerar.modelo"),
                        )
                        FieldErrorText(runner.message("templateId"), ErrorPadding)
                    }
                    FormSection("Vínculos") {
                        EntityPicker("Processo ou atendimento", SuggestType.MATTER_OR_CONSULTATION, link, { link = it }, placeholder = "Nenhum")
                        EntityPicker("Pessoa", SuggestType.CONTACT, person, { person = it }, placeholder = "Nenhuma")
                        ContactsMemberSelect("Responsável", responsibleId, { responsibleId = it }, allowsNone = false)
                        FieldErrorText(runner.message("responsibleId"), ErrorPadding)
                    }
                    FormSection("Documento", footer = if (!pdfEnabled) "PDF indisponível no momento." else null) {
                        FormMultilineField(
                            "Título", effectiveTitle, { customTitle = it.take(500) }, Modifier.testTag("documents.gerar.titulo"),
                            minLines = 1, error = runner.message("title"),
                        )
                        SegmentedControl(
                            listOf(ChoiceOption(DocumentGenerateInput.Format.DOCX, "Word (.docx)"), ChoiceOption(DocumentGenerateInput.Format.PDF, "PDF")),
                            format, { format = it },
                            FieldPadding,
                        )
                    }
                }
            }
        }
    }
}
