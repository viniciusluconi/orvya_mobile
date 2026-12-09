package net.orvya.feature.matters

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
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
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import net.orvya.core.files.AttachmentPicker
import net.orvya.core.files.FilePreviewOverlay
import net.orvya.core.files.PickedFile
import net.orvya.core.files.PickedFilesList
import net.orvya.core.files.addFiles
import net.orvya.core.files.openUrl
import net.orvya.core.files.rememberFilePreviewer
import net.orvya.core.nav.AppRoute
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.TopBarTextButton
import net.orvya.core.nav.rememberDismiss
import net.orvya.core.nav.rememberRouteOpener
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.state.rememberActionRunner
import net.orvya.core.state.rememberPagedLoader
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.ui.ActionIconButton
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.ConfirmDeleteDialog
import net.orvya.core.ui.EmptyStateView
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.FormMultilineField
import net.orvya.core.ui.FormPicker
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.FormTextField
import net.orvya.core.ui.FormToggle
import net.orvya.core.ui.MenuIconButton
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.OrvyaIcon
import net.orvya.core.ui.OrvyaTextInput
import net.orvya.core.ui.RefreshBox
import net.orvya.core.ui.RowDivider
import net.orvya.core.ui.SelectionMark
import net.orvya.core.ui.StatusBadge
import net.orvya.core.ui.sfIcon
import net.orvya.feature.matters.data.MatterDetail
import net.orvya.feature.matters.data.MatterDocumentLabels
import net.orvya.feature.matters.data.MatterDocumentRow
import net.orvya.feature.matters.data.MatterDocumentTemplate
import net.orvya.feature.matters.data.MatterGenerateDocumentInput
import net.orvya.feature.matters.data.MattersLinkedService
import net.orvya.kit.BR
import net.orvya.kit.nilIfBlank
import net.orvya.kit.userMessage

/** Documentos do processo: busca, tipo, abrir (visualizador do aparelho) ou link, excluir (também em lote) e adicionar. */
@Composable
internal fun MatterDocumentsTab(matter: MatterDetail, refreshToken: Int, open: (MatterSheet) -> Unit, onChanged: suspend () -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val previewer = rememberFilePreviewer()
    val openRoute = rememberRouteOpener()
    val linked = remember(session.client) { MattersLinkedService(session.client) }
    val readOnly = session.matterReadOnly

    var term by remember { mutableStateOf("") }
    var q by remember { mutableStateOf("") }
    var kind by remember { mutableStateOf<String?>(null) }
    var selecting by remember { mutableStateOf(false) }
    var selection by remember { mutableStateOf<Set<String>>(emptySet()) }
    var askDelete by remember { mutableStateOf<List<MatterDocumentRow>>(emptyList()) }
    var deleting by remember { mutableStateOf(false) }

    val loader = rememberPagedLoader(q, kind, refreshToken, key = { it.id }) { cursor -> linked.documents(matter.id, q, kind, cursor = cursor) }

    LaunchedEffect(term) {
        if (term == q) return@LaunchedEffect
        delay(350)
        q = term
    }
    // De volta de "Detalhes e edição" (empilhado nesta folha): a lista mostra o que foi editado ou excluído lá.
    OnReturnToScreen { scope.launch { loader.reload() } }

    fun openDocument(d: MatterDocumentRow) {
        val raw = d.url
        if (d.isLink && raw != null) {
            openUrl(context, if (raw.contains("://")) raw else "https://$raw")
            return
        }
        scope.launch { previewer.open { linked.downloadDocument(d.id, d.fileName ?: d.description) } }
    }

    /** Exclusão individual ou em lote (uma chamada por documento, como o web). */
    fun delete(targets: List<MatterDocumentRow>) {
        scope.launch {
            deleting = true
            val failed = mutableListOf<String>()
            var lastError: Throwable? = null
            for (d in targets) {
                try {
                    linked.deleteDocument(d.id)
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Throwable) {
                    failed += d.id
                    lastError = e
                }
            }
            val done = targets.size - failed.size
            if (failed.isEmpty()) {
                toasts.success(if (done == 1) "O documento foi excluído." else "$done documentos excluídos.")
            } else {
                toasts.error("$done de ${targets.size} documentos excluídos. ${lastError?.userMessage ?: ""}".trim())
            }
            selection = failed.toSet()
            if (failed.isEmpty()) selecting = false
            deleting = false
            loader.reload()
            onChanged()
        }
    }

    fun detail(d: MatterDocumentRow): String {
        val parts = mutableListOf(MatterDocumentLabels.kind(d.kind))
        if (d.isLink) d.url?.let { parts += it }
        d.fileName?.let { parts += it }
        d.sizeBytes?.let { parts += BR.fileSize(it) }
        d.createdAt?.let { parts += BR.date(it, session.matterZone) }
        return parts.joinToString(" · ")
    }

    val total = loader.total
    Column(Modifier.fillMaxSize()) {
        Box(Modifier.weight(1f).fillMaxWidth()) {
            RefreshBox({ loader.reload() }) {
                LazyColumn(Modifier.fillMaxSize().background(Orvya.colors.canvas).testTag("matters.documentos")) {
                    item(key = "__search") {
                        // Campo de busca da própria aba (a pesquisa do topo é comum a todas as abas do processo).
                        Column {
                            Row(
                                Modifier.fillMaxWidth().heightIn(min = 48.dp).padding(start = OrvyaLayout.margin, end = 4.dp, top = 4.dp, bottom = 4.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Icon(sfIcon("magnifyingglass"), contentDescription = null, tint = Orvya.colors.icon, modifier = Modifier.size(20.dp))
                                Spacer(Modifier.width(8.dp))
                                OrvyaTextInput(
                                    term, { term = it }, "Pesquisar documentos",
                                    Modifier.weight(1f).testTag("matters.documentos.busca"),
                                    capitalization = KeyboardCapitalization.None, autoCorrect = false, imeAction = ImeAction.Search,
                                )
                                if (term.isNotEmpty()) ActionIconButton("xmark.circle.fill", "Limpar pesquisa", tint = Orvya.colors.icon) { term = "" }
                            }
                            RowDivider()
                            FormPicker(
                                "Tipo de documento",
                                listOf(ChoiceOption<String?>(null, "Todos os tipos")) + MatterDocumentLabels.kinds.map { ChoiceOption<String?>(it.first, it.second) },
                                kind,
                                { kind = it },
                            )
                        }
                    }
                    item(key = "__header") {
                        MatterSectionHeader(total?.let { if (it == 1) "1 documento" else "${BR.integer(it)} documentos" } ?: "Documentos") {
                            if (!readOnly && loader.items.isNotEmpty()) {
                                TopBarTextButton(if (selecting) "OK" else "Selecionar", Modifier.testTag("matters.documentos.selecionar")) {
                                    selecting = !selecting
                                    selection = emptySet()
                                }
                            }
                            if (!readOnly) {
                                MenuIconButton(
                                    "plus",
                                    "Adicionar documento",
                                    listOf(
                                        MenuItem("Arquivo", icon = "doc.badge.plus") { open(MatterSheet.Upload) },
                                        MenuItem("Gerar documento", icon = "doc.text") { open(MatterSheet.Generate) },
                                        MenuItem("Link", icon = "link") { open(MatterSheet.Link) },
                                    ),
                                    Modifier.testTag("matters.documentos.adicionar"),
                                )
                            }
                        }
                    }
                    val err = loader.error
                    when {
                        loader.isLoading && loader.items.isEmpty() -> item(key = "__loading") { MatterRowSpinner() }
                        err != null && loader.items.isEmpty() -> item(key = "__error") { Box(Modifier.fillParentMaxSize()) { ErrorStateView(err) { loader.reload() } } }
                        loader.loadedOnce && loader.items.isEmpty() -> item(key = "__empty") {
                            Box(Modifier.fillParentMaxSize()) {
                                EmptyStateView(if (q.isEmpty() && kind == null) "Nenhum documento" else "Nenhum documento encontrado", icon = "doc")
                            }
                        }
                    }
                    itemsIndexed(loader.items, key = { _, d -> d.id }) { _, d ->
                        val actions = if (selecting) emptyList() else buildList {
                            add(MenuItem(if (d.isLink) "Abrir link" else "Abrir", icon = "eye") { openDocument(d) })
                            add(MenuItem("Detalhes e edição", icon = OrvyaIcon.details) { openRoute(AppRoute.Document(d.id)) })
                            if (!readOnly && d.canEdit == true) add(MenuItem("Excluir", icon = OrvyaIcon.delete, destructive = true) { askDelete = listOf(d) })
                        }
                        Column {
                            // Fora da seleção, o toque abre o documento; na seleção, só marca a linha.
                            MatterLongPressRow(
                                actions,
                                Modifier.testTag("matters.documento.${d.id}"),
                                onClick = {
                                    if (selecting) selection = if (d.id in selection) selection - d.id else selection + d.id else openDocument(d)
                                },
                            ) {
                                Row(Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                                    if (selecting) {
                                        SelectionMark(d.id in selection)
                                        Spacer(Modifier.width(12.dp))
                                    }
                                    Icon(
                                        sfIcon(if (d.isLink) "link" else if (d.kind == "STANDARD") "doc.text" else "doc"),
                                        contentDescription = null,
                                        tint = Orvya.colors.brandPrimary,
                                        modifier = Modifier.width(24.dp).size(22.dp),
                                    )
                                    Spacer(Modifier.width(10.dp))
                                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                        Text(d.description, style = Orvya.type.body, color = Orvya.colors.ink, maxLines = 2, overflow = TextOverflow.Ellipsis)
                                        Row(verticalAlignment = Alignment.CenterVertically) {
                                            Text(detail(d), style = Orvya.type.caption, color = Orvya.colors.graphite, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false))
                                            if (d.shareWithClient == true) {
                                                Spacer(Modifier.width(6.dp))
                                                StatusBadge("Compartilhado", StatusTone.INFO)
                                            }
                                        }
                                    }
                                }
                            }
                            RowDivider()
                        }
                        LaunchedEffect(d.id) { loader.loadMoreIfNeeded(d) }
                    }
                    if (loader.isLoadingMore) item(key = "__more") { MatterRowSpinner() }
                }
            }
        }
        if (selecting) {
            MatterSelectionBar(selection.size, "Excluir", enabled = selection.isNotEmpty() && !deleting) {
                askDelete = loader.items.filter { it.id in selection && it.canEdit == true }
                if (askDelete.isEmpty()) toasts.info("Você não pode excluir os documentos selecionados.")
            }
        }
    }

    ConfirmDeleteDialog(
        visible = askDelete.isNotEmpty(),
        onDismiss = { askDelete = emptyList() },
        title = if (askDelete.size == 1) "Excluir documento?" else "Excluir ${askDelete.size} documentos?",
        message = if (askDelete.size == 1) "O documento será excluído. Esta ação não pode ser desfeita." else "Os documentos selecionados serão excluídos. Esta ação não pode ser desfeita.",
    ) {
        val targets = askDelete
        delete(targets)
    }
    FilePreviewOverlay(previewer)
}

/** Envio de arquivos (até 20, 25 MB cada) vinculados ao processo e ao cliente principal. */
@Composable
internal fun MatterUploadFormView(matter: MatterDetail, onSaved: () -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    var files by remember { mutableStateOf<List<PickedFile>>(emptyList()) }
    var description by remember { mutableStateOf("") }
    var responsibleId by remember { mutableStateOf<String?>(null) }
    var share by remember { mutableStateOf(false) }
    var localError by remember { mutableStateOf<String?>(null) }

    LaunchedEffect(Unit) { if (responsibleId == null) responsibleId = session.me?.user?.id }

    fun save() {
        if (files.isEmpty()) {
            localError = "Escolha ao menos um arquivo."
            return
        }
        val text = description.nilIfBlank ?: (if (files.size == 1) files[0].name else "")
        if (text.isEmpty()) {
            localError = "Informe a descrição."
            return
        }
        localError = null
        val form = MattersLinkedService.uploadForm(text, matter.id, matter.mainClient?.contactId, responsibleId, share).addFiles("files", files)
        val linked = MattersLinkedService(session.client)
        val count = files.size
        scope.launch {
            if (!runner.run { linked.uploadDocuments(form) }) return@launch
            toasts.success(if (count == 1) "Documento enviado." else "$count documentos enviados.")
            onSaved()
            dismiss()
        }
    }

    OrvyaScreen(
        title = "Enviar documento",
        bottomBar = {
            // Fixo embaixo, no plural com vários arquivos.
            BottomAction(if (files.size > 1) "Enviar documentos" else "Enviar documento", loading = runner.isRunning, testTag = "matters.documento.enviar") { save() }
        },
    ) {
        OrvyaForm(enabled = !runner.isRunning) {
            MatterFormError(runner)
            FormSection {
                Column(Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 8.dp)) {
                    AttachmentPicker(files, { files = it })
                    PickedFilesList(files, { files = it })
                }
                MatterFieldError(localError ?: runner.fieldMessage("files"))
            }
            FormSection {
                FormMultilineField("Descrição", description, { description = it }, Modifier.testTag("matters.documento.descricao"), minLines = 1)
                MatterFieldError(runner.fieldMessage("description"))
                MatterValueRow("Processo", matter.title)
                matter.mainClient?.let { MatterValueRow("Cliente", it.contactName) }
                MatterMemberField("Responsável", responsibleId, { responsibleId = it })
                FormToggle("Compartilhar com o cliente no portal", share, { share = it })
            }
        }
    }
}

/** Documento por link (URL externa) vinculado ao processo. */
@Composable
internal fun MatterLinkFormView(matter: MatterDetail, onSaved: () -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    var url by remember { mutableStateOf("") }
    var description by remember { mutableStateOf("") }
    var responsibleId by remember { mutableStateOf<String?>(null) }
    var share by remember { mutableStateOf(false) }

    LaunchedEffect(Unit) { if (responsibleId == null) responsibleId = session.me?.user?.id }

    fun save() {
        val linked = MattersLinkedService(session.client)
        val u = url.trim()
        val d = description.trim()
        val r = responsibleId
        val s = share
        scope.launch {
            if (!runner.run { linked.createLink(u, d, matter.id, r, s) }) return@launch
            toasts.success("Link adicionado.")
            onSaved()
            dismiss()
        }
    }

    OrvyaScreen(
        title = "Adicionar link",
        bottomBar = {
            BottomAction("Adicionar link", enabled = url.isNotBlank() && description.isNotBlank(), loading = runner.isRunning, testTag = "matters.link.salvar") { save() }
        },
    ) {
        OrvyaForm(enabled = !runner.isRunning) {
            MatterFormError(runner)
            FormSection {
                FormTextField(
                    "Link (https://)", url, { url = it }, Modifier.testTag("matters.link.url"),
                    keyboardType = KeyboardType.Uri, capitalization = KeyboardCapitalization.None,
                )
                MatterFieldError(runner.fieldMessage("url"))
                FormMultilineField("Descrição", description, { description = it }, minLines = 1)
                MatterFieldError(runner.fieldMessage("description"))
            }
            FormSection {
                MatterMemberField("Responsável", responsibleId, { responsibleId = it })
                FormToggle("Compartilhar com o cliente no portal", share, { share = it })
            }
        }
    }
}

/** "Gerar documento" pelo modelo do escritório (DOCX ou PDF), com as variáveis próprias do modelo. */
@Composable
internal fun MatterGenerateDocumentView(matter: MatterDetail, onSaved: () -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    val previewer = rememberFilePreviewer()
    val linked = remember(session.client) { MattersLinkedService(session.client) }
    var templates by remember { mutableStateOf<List<MatterDocumentTemplate>>(emptyList()) }
    var templateId by remember { mutableStateOf("") }
    var title by remember { mutableStateOf("") }
    var format by remember { mutableStateOf("DOCX") }
    var pdfAvailable by remember { mutableStateOf(false) }
    var values by remember { mutableStateOf<Map<String, String>>(emptyMap()) }
    var responsibleId by remember { mutableStateOf<String?>(null) }
    var loadError by remember { mutableStateOf<Throwable?>(null) }
    val template = templates.firstOrNull { it.id == templateId }

    suspend fun load() {
        if (responsibleId == null) responsibleId = session.me?.user?.id
        try {
            templates = linked.templates()
            pdfAvailable = runCatching { linked.templateCapabilities().pdfAvailable }.getOrDefault(false)
            loadError = null
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            loadError = e
        }
    }

    LaunchedEffect(Unit) { load() }

    fun save() {
        val r = responsibleId ?: return
        val t = template ?: return
        val input = MatterGenerateDocumentInput(t.id, title.nilIfBlank ?: t.title, matter.id, matter.mainClient?.contactId, r, format, values)
        scope.launch {
            var created: net.orvya.feature.matters.data.MatterDocumentRow? = null
            if (!runner.run { created = linked.generateDocument(input) }) return@launch
            val doc = created ?: return@launch
            toasts.success("Documento gerado.")
            onSaved()
            // Abre o arquivo gerado para conferir, compartilhar ou salvar.
            previewer.open { linked.downloadDocument(doc.id, doc.fileName ?: doc.description) }
            dismiss()
        }
    }

    OrvyaScreen(
        title = "Gerar documento",
        bottomBar = {
            BottomAction("Gerar documento", enabled = templateId.isNotEmpty() && responsibleId != null, loading = runner.isRunning, testTag = "matters.gerar.salvar") { save() }
        },
    ) {
        OrvyaForm(enabled = !runner.isRunning) {
            MatterFormError(runner)
            loadError?.let { e -> FormSection { Box(Modifier.padding(vertical = 8.dp)) { ErrorStateView(e) { load() } } } }
            FormSection {
                FormPicker(
                    "Modelo",
                    listOf(ChoiceOption("", "Selecione")) + templates.map { ChoiceOption(it.id, it.title) },
                    templateId,
                    { id ->
                        templateId = id
                        templates.firstOrNull { it.id == id }?.let { t -> title = t.fileName.nilIfBlank ?: t.title }
                    },
                    Modifier.testTag("matters.gerar.modelo"),
                )
                MatterFieldError(runner.fieldMessage("templateId"))
                FormMultilineField("Título", title, { title = it }, minLines = 1)
                MatterFieldError(runner.fieldMessage("title"))
                if (pdfAvailable) {
                    FormPicker("Formato", listOf(ChoiceOption("DOCX", "Word (DOCX)"), ChoiceOption("PDF", "PDF")), format, { format = it })
                } else {
                    MatterValueRow("Formato", "Word (DOCX)")
                }
                MatterValueRow("Processo", matter.title)
                matter.mainClient?.let { MatterValueRow("Pessoa", it.contactName) }
                MatterMemberField("Responsável", responsibleId, { responsibleId = it })
                MatterFieldError(runner.fieldMessage("responsibleId"))
            }
            val vars = template?.customVariables
            if (!vars.isNullOrEmpty()) {
                FormSection("Variáveis do modelo") {
                    vars.forEach { v ->
                        FormMultilineField(v.label, values[v.name] ?: "", { values = values + (v.name to it) }, minLines = 1)
                    }
                }
            }
        }
    }
    FilePreviewOverlay(previewer)
}
