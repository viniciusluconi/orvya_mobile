package net.orvya.feature.contacts

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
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
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import net.orvya.core.files.FilePreviewOverlay
import net.orvya.core.files.copyToClipboard
import net.orvya.core.files.openUrl
import net.orvya.core.files.readPickedFile
import net.orvya.core.files.rememberFilePreviewer
import net.orvya.core.nav.AppRoute
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.nav.RouteLink
import net.orvya.core.nav.TopBarMenuButton
import net.orvya.core.nav.TopBarTextButton
import net.orvya.core.nav.rememberDismiss
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.state.LoadState
import net.orvya.core.state.rememberActionRunner
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.theme.w
import net.orvya.core.ui.ActionIconButton
import net.orvya.core.ui.AddFieldButton
import net.orvya.core.ui.ConfirmDeleteDialog
import net.orvya.core.ui.EmptyStateView
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.FieldErrorText
import net.orvya.core.ui.FormButton
import net.orvya.core.ui.FormMultilineField
import net.orvya.core.ui.FormRow
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.FormTextField
import net.orvya.core.ui.InfoRow
import net.orvya.core.ui.ListRow
import net.orvya.core.ui.LoadingStateView
import net.orvya.core.ui.MenuButton
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.OrvyaIcon
import net.orvya.core.ui.ProgressSpinner
import net.orvya.core.ui.RefreshBox
import net.orvya.core.ui.RowDivider
import net.orvya.core.ui.SectionHeader
import net.orvya.core.ui.StatusBadge
import net.orvya.core.ui.dividedItems
import net.orvya.core.ui.sfIcon
import net.orvya.feature.contacts.data.ConsultationHTML
import net.orvya.feature.contacts.data.DocumentDocxVariableGroup
import net.orvya.feature.contacts.data.DocumentRecord
import net.orvya.feature.contacts.data.DocumentTemplate
import net.orvya.feature.contacts.data.DocumentTemplateVariableGroup
import net.orvya.feature.contacts.data.DocumentUpdate
import net.orvya.feature.contacts.data.DocumentUploadFile
import net.orvya.feature.contacts.data.DocumentsService
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.SaoPaulo
import net.orvya.kit.nilIfBlank

/**
 * Detalhe do documento: abrir/visualizar (visualizador do aparelho com compartilhar e salvar), link externo, PDF/DOCX do
 * documento padrão, vínculos, compartilhar com o cliente, editar e excluir.
 */
@Composable
internal fun DocumentDetailScreen(id: String) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val context = LocalContext.current
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val previewer = rememberFilePreviewer()
    val service = remember(session.client) { DocumentsService(session.client) }
    val readOnly = session.contactsReadOnly
    val zone = session.me?.timeZone ?: SaoPaulo
    val members = rememberMembers()

    var state by remember { mutableStateOf<LoadState<DocumentRecord>>(LoadState.Idle) }
    var showEdit by remember { mutableStateOf(false) }
    var confirmDelete by remember { mutableStateOf(false) }
    val doc = (state as? LoadState.Loaded)?.value

    suspend fun load() {
        if (doc == null) state = LoadState.Loading
        try {
            state = LoadState.Loaded(service.get(id))
        } catch (e: ApiError.Cancelled) {
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            if (doc == null || (e as? ApiError)?.isNotFound == true) state = LoadState.Failed(e) else toasts.error(e)
        }
    }
    LaunchedEffect(id) { load() }

    suspend fun setShared(d: DocumentRecord, shared: Boolean) {
        try {
            state = LoadState.Loaded(service.update(d.id, DocumentUpdate(shareWithClient = shared)))
            toasts.success(if (shared) "Documento compartilhado com o cliente." else "Documento ocultado do cliente.")
        } catch (e: Throwable) {
            if (e is kotlinx.coroutines.CancellationException) throw e
            toasts.error(e)
        }
    }

    suspend fun delete() {
        try {
            service.delete(id)
            toasts.success("O documento foi excluído.")
            dismiss()
        } catch (e: Throwable) {
            if (e is kotlinx.coroutines.CancellationException) throw e
            toasts.error(e)
        }
    }

    OrvyaScreen(
        title = "Documento",
        actions = {
            val d = doc
            if (d != null && !readOnly && d.canEdit) {
                TopBarMenuButton(
                    "ellipsis", "Mais ações",
                    listOf(
                        MenuItem("Editar", icon = OrvyaIcon.edit, testTag = "documents.detail.editar") { showEdit = true },
                        MenuItem(
                            if (d.shareWithClient) "Ocultar do cliente" else "Compartilhar com o cliente",
                            icon = if (d.shareWithClient) "eye.slash" else "person.crop.circle.badge.checkmark",
                        ) { scope.launch { setShared(d, !d.shareWithClient) } },
                        MenuItem("Excluir", icon = OrvyaIcon.delete, destructive = true, dividerBefore = true, testTag = "documents.detail.excluir") {
                            confirmDelete = true
                        },
                    ),
                    Modifier.testTag("documents.detail.mais"),
                )
            }
        },
    ) {
        when (val s = state) {
            LoadState.Idle, LoadState.Loading -> LoadingStateView()
            is LoadState.Failed -> ErrorStateView(s.error) { load() }
            is LoadState.Loaded -> RefreshBox({ load() }) {
                val d = s.value
                Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).testTag("documents.detail").padding(bottom = 24.dp)) {
                    Column(
                        Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 16.dp).testTag("documents.detail.header"),
                        verticalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        SelectionContainer { Text(d.description, style = Orvya.type.title3.w(FontWeight.SemiBold), color = Orvya.colors.ink) }
                        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            StatusBadge(d.kindLabel, StatusTone.INFO)
                            if (d.shareWithClient) StatusBadge("Compartilhado com o cliente", StatusTone.SUCCESS)
                        }
                    }
                    // Sem o "Compartilhar link": os botões de encaminhar e enviar saíram do app (decisão do dono do produto).
                    FormSection(footer = if (!d.isLink) "No visualizador, você pode compartilhar, salvar em Arquivos ou imprimir." else null) {
                        if (d.isLink) {
                            FormButton("Abrir link", Modifier.testTag("documents.detail.abrir"), icon = "safari") {
                                d.linkURL?.let { openUrl(context, it) } ?: toasts.error("Link inválido.")
                            }
                        } else {
                            FormButton(if (d.isStandardHTML) "Visualizar PDF" else "Abrir", Modifier.testTag("documents.detail.abrir"), icon = "eye") {
                                scope.launch { DocumentsOpener.open(d, service, previewer, toasts, context) }
                            }
                            if (d.isStandardHTML) {
                                FormButton("Baixar DOCX", icon = "arrow.down.doc") {
                                    scope.launch { previewer.open { service.export(d.id, "docx", d.description) } }
                                }
                            }
                        }
                    }
                    FormSection("Informações") {
                        if (d.isLink) {
                            InfoRow("Link", d.url)
                        } else if (d.fileName != null) {
                            InfoRow("Arquivo", d.fileName)
                            d.sizeBytes?.let { InfoRow("Tamanho", BR.fileSize(it)) }
                        }
                        d.template?.let { InfoRow("Modelo", it.title) }
                        InfoRow("Responsável", members.firstOrNull { it.userId == d.responsibleId }?.name)
                        InfoRow("Criado em", d.createdAt?.let { BR.dateTime(it, zone) })
                        InfoRow("Última edição", d.updatedAt?.let { BR.dateTime(it, zone) })
                    }
                    if (d.matter != null || d.consultation != null || d.contact != null) {
                        FormSection("Vínculos") {
                            d.matter?.let { m -> LinkRow(AppRoute.Matter(m.id), "Processo", m.title) }
                            d.consultation?.let { c -> LinkRow(AppRoute.Consultation(c.id), "Atendimento", c.subject) }
                            d.contact?.let { p -> LinkRow(AppRoute.Contact(p.id), "Pessoa", p.name) }
                        }
                    }
                    val html = d.contentHtml
                    if (d.isStandardHTML && !html.isNullOrEmpty()) {
                        FormSection("Conteúdo") { FormRow { ContactsHTMLText(html) } }
                    }
                }
            }
        }
        FilePreviewOverlay(previewer)
    }

    OrvyaSheet(visible = showEdit, onDismiss = { showEdit = false }) {
        DocumentFormSheet(DocumentFormMode.Edit(id)) { scope.launch { load() } }
    }
    ConfirmDeleteDialog(
        visible = confirmDelete,
        onDismiss = { confirmDelete = false },
        title = "Deseja excluir este documento?",
        message = doc?.description,
    ) { scope.launch { delete() } }
}

/** Linha "rótulo — valor" que abre um registro pela rota (vínculos dos detalhes). */
@Composable
internal fun LinkRow(route: AppRoute, label: String, value: String, modifier: Modifier = Modifier) {
    Column(modifier.fillMaxWidth()) {
        RouteLink(route) {
            Row(Modifier.weight(1f).padding(horizontal = OrvyaLayout.margin, vertical = 13.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(label, style = Orvya.type.body, color = Orvya.colors.ink)
                Spacer(Modifier.width(12.dp).weight(1f))
                Text(value, style = Orvya.type.body, color = Orvya.colors.graphite, maxLines = 2, overflow = TextOverflow.Ellipsis)
            }
        }
        RowDivider()
    }
}

// MARK: - Modelos de documento

/**
 * Modelos de documento (`/app/documents/templates`): lista para todos; gestão (Word, renomear, ordem, duplicar, baixar,
 * excluir) só para administradores.
 */
@Composable
internal fun DocumentTemplatesView() {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val scope = rememberCoroutineScope()
    val previewer = rememberFilePreviewer()
    val service = remember(session.client) { DocumentsService(session.client) }
    val isAdmin = session.contactsIsAdmin && !session.contactsReadOnly
    val zone = session.me?.timeZone ?: SaoPaulo

    var state by remember { mutableStateOf<LoadState<List<DocumentTemplate>>>(LoadState.Idle) }
    var ordering by remember { mutableStateOf(false) }
    var docxEditing by remember { mutableStateOf<TemplateRequest?>(null) }
    var htmlEditing by remember { mutableStateOf<TemplateRequest?>(null) }
    var deleting by remember { mutableStateOf<DocumentTemplate?>(null) }
    val list = (state as? LoadState.Loaded)?.value

    suspend fun load() {
        if (list == null) state = LoadState.Loading
        try {
            state = LoadState.Loaded(service.templates())
        } catch (e: ApiError.Cancelled) {
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            if (list == null) state = LoadState.Failed(e) else toasts.error(e)
        }
    }
    LaunchedEffect(Unit) { load() }

    fun download(t: DocumentTemplate) {
        scope.launch { previewer.open { service.downloadTemplate(t.id, "${t.title}.docx") } }
    }

    fun edit(t: DocumentTemplate) {
        if (t.isDocx) docxEditing = TemplateRequest(t) else htmlEditing = TemplateRequest(t)
    }

    suspend fun duplicate(t: DocumentTemplate) {
        try {
            service.duplicateTemplate(t.id)
            toasts.success("Modelo duplicado.")
            load()
        } catch (e: Throwable) {
            if (e is kotlinx.coroutines.CancellationException) throw e
            toasts.error(e)
        }
    }

    suspend fun remove(t: DocumentTemplate) {
        deleting = null
        try {
            service.deleteTemplate(t.id)
            toasts.success("O modelo foi excluído.")
            load()
        } catch (e: Throwable) {
            if (e is kotlinx.coroutines.CancellationException) throw e
            toasts.error(e)
        }
    }

    suspend fun saveOrder(ids: List<String>) {
        list?.let { current ->
            val byId = current.associateBy { it.id }
            state = LoadState.Loaded(ids.mapNotNull { byId[it] })
        }
        try {
            service.reorderTemplates(ids)
        } catch (e: Throwable) {
            if (e is kotlinx.coroutines.CancellationException) throw e
            toasts.error(e)
        }
        load()
    }

    suspend fun move(t: DocumentTemplate, delta: Int) {
        val ids = list?.map { it.id }?.toMutableList() ?: return
        val i = ids.indexOf(t.id)
        val j = i + delta
        if (i < 0 || j < 0 || j >= ids.size) return
        ids[i] = ids[j].also { ids[j] = ids[i] }
        saveOrder(ids)
    }

    OrvyaScreen(
        title = "Modelos",
        actions = {
            if (isAdmin) {
                if ((list?.size ?: 0) > 1) TopBarTextButton(if (ordering) "OK" else "Ordenar") { ordering = !ordering }
                TopBarMenuButton(
                    "plus", "Adicionar modelo",
                    listOf(
                        MenuItem("Modelo Word (.docx)", icon = "doc.badge.plus") { docxEditing = TemplateRequest(null) },
                        MenuItem("Modelo de texto", icon = "text.badge.plus") { htmlEditing = TemplateRequest(null) },
                    ),
                    Modifier.testTag("templates.novo"),
                )
            }
        },
    ) {
        when (val s = state) {
            LoadState.Idle, LoadState.Loading -> LoadingStateView()
            is LoadState.Failed -> ErrorStateView(s.error) { load() }
            is LoadState.Loaded -> if (s.value.isEmpty()) {
                EmptyStateView("Nenhum modelo cadastrado", "Crie modelos com variáveis para gerar documentos.", "doc.badge.gearshape")
            } else {
                RefreshBox({ load() }) {
                    LazyColumn(Modifier.fillMaxSize().testTag("templates.lista")) {
                        dividedItems(s.value, key = { it.id }) { t ->
                            val index = s.value.indexOf(t)
                            ListRow(
                                modifier = Modifier.testTag("templates.row.${t.id}"),
                                onClick = if (ordering) null else ({ if (isAdmin) edit(t) else download(t) }),
                                actions = if (ordering) emptyList() else buildList {
                                    add(MenuItem("Baixar modelo", icon = "square.and.arrow.down") { download(t) })
                                    if (isAdmin) {
                                        add(MenuItem("Editar", icon = OrvyaIcon.edit) { edit(t) })
                                        add(MenuItem("Duplicar", icon = OrvyaIcon.duplicate) { scope.launch { duplicate(t) } })
                                        add(MenuItem("Mover para cima", icon = "arrow.up", enabled = index > 0) { scope.launch { move(t, -1) } })
                                        add(MenuItem("Mover para baixo", icon = "arrow.down", enabled = index < s.value.lastIndex) { scope.launch { move(t, 1) } })
                                        add(MenuItem("Excluir", icon = OrvyaIcon.delete, destructive = true) { deleting = t })
                                    }
                                },
                            ) {
                                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                                    Row(verticalAlignment = Alignment.CenterVertically) {
                                        Text(
                                            t.title, style = Orvya.type.body.w(FontWeight.SemiBold), color = Orvya.colors.ink, maxLines = 2,
                                            overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false),
                                        )
                                        Spacer(Modifier.width(8.dp))
                                        StatusBadge(if (t.isDocx) "Word" else "Texto", StatusTone.NEUTRAL)
                                    }
                                    Text(
                                        listOfNotNull(t.authorName, t.updatedAt?.let { BR.date(it, zone) }).joinToString(" · "),
                                        style = Orvya.type.caption, color = Orvya.colors.graphite,
                                    )
                                }
                                if (ordering) {
                                    ActionIconButton("arrow.up", "Mover para cima", enabled = index > 0) { scope.launch { move(t, -1) } }
                                    ActionIconButton("arrow.down", "Mover para baixo", enabled = index < s.value.lastIndex) { scope.launch { move(t, 1) } }
                                }
                            }
                        }
                    }
                }
            }
        }
        FilePreviewOverlay(previewer)
    }

    OrvyaSheet(item = docxEditing, onDismiss = { docxEditing = null }) { r -> DocxTemplateSheet(r.template) { scope.launch { load() } } }
    OrvyaSheet(item = htmlEditing, onDismiss = { htmlEditing = null }) { r -> HTMLTemplateSheet(r.template) { scope.launch { load() } } }
    ConfirmDeleteDialog(
        visible = deleting != null,
        onDismiss = { deleting = null },
        title = "Excluir o modelo \"${deleting?.title ?: ""}\"?",
        message = "Documentos já gerados não serão afetados.",
    ) { deleting?.let { t -> scope.launch { remove(t) } } }
}

/** Modelo aberto no editor (`null` = novo). */
internal data class TemplateRequest(val template: DocumentTemplate?, val stamp: Long = System.nanoTime())

private const val DOCX_MIME = "application/vnd.openxmlformats-officedocument.wordprocessingml.document"

/**
 * Modelo Word (`DocxTemplateEditor`): título, nome do arquivo gerado (com `${variáveis}`), arquivo .docx conferido no
 * servidor e o título de cada variável própria; lista das variáveis disponíveis para copiar.
 */
@Composable
private fun DocxTemplateSheet(template: DocumentTemplate?, onSaved: () -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val context = LocalContext.current
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    val previewer = rememberFilePreviewer()
    val service = remember(session.client) { DocumentsService(session.client) }

    var title by remember { mutableStateOf(template?.title ?: "") }
    var fileName by remember { mutableStateOf(template?.fileName.nilIfBlank ?: template?.title ?: "") }
    var file by remember { mutableStateOf<DocumentUploadFile?>(null) }
    var variables by remember { mutableStateOf(template?.customVariables ?: emptyList()) }
    var fileError by remember { mutableStateOf<String?>(null) }
    var inspecting by remember { mutableStateOf(false) }
    var groups by remember { mutableStateOf<List<DocumentDocxVariableGroup>>(emptyList()) }

    LaunchedEffect(Unit) { groups = runCatching { service.docxVariables() }.getOrDefault(emptyList()) }

    suspend fun choose(next: DocumentUploadFile) {
        fileError = null
        file = null
        if (!next.fileName.lowercase().endsWith(".docx") || next.data.size > 10 * 1024 * 1024) {
            fileError = "Selecione um arquivo .docx de até 10 MB."
            return
        }
        inspecting = true
        try {
            val result = service.inspectDocx(next)
            file = next
            val previous = variables
            variables = result.custom.map { name -> DocumentTemplate.CustomVariable(name, previous.firstOrNull { it.name == name }?.label ?: "") }
            val base = next.fileName.substringBeforeLast('.')
            if (title.isEmpty()) title = base
            if (fileName.isEmpty()) fileName = base
        } catch (e: ApiError) {
            fileError = e.fieldMessages["file"] ?: e.userMessage
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            fileError = ApiError.GENERIC_MESSAGE
        } finally {
            inspecting = false
        }
    }

    val importer = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) scope.launch {
            val picked = withContext(Dispatchers.IO) { runCatching { readPickedFile(context, uri, "modelo.docx") }.getOrNull() }
            if (picked == null) fileError = "Não foi possível ler o arquivo." else choose(DocumentUploadFile(picked.data, picked.name, picked.mimeType))
        }
    }

    suspend fun save() {
        if (file == null && template?.isDocx != true) {
            fileError = "Selecione um arquivo .docx"
            return
        }
        val upload = file
        if (runner.run { service.saveDocxTemplate(template?.id, title, fileName, variables, upload) }) {
            toasts.success("Modelo salvo.")
            onSaved()
            dismiss()
        } else {
            runner.error?.let { error ->
                error.fieldMessages["file"]?.let { fileError = it }
                toasts.error(error.fieldMessages.values.firstOrNull() ?: error.userMessage)
            }
        }
    }

    OrvyaScreen(
        title = if (template == null) "Adicionar modelo" else "Editar modelo",
        // Fixo embaixo, sempre à mão (sobe com o teclado).
        bottomBar = {
            BottomAction(
                if (template == null) "Adicionar modelo" else "Salvar",
                enabled = !(inspecting || fileError != null || title.isBlank() || fileName.isBlank()),
                loading = runner.isRunning,
                testTag = "templates.salvar",
            ) { scope.launch { save() } }
        },
    ) {
        OrvyaForm(enabled = !runner.isRunning) {
            FormSection {
                FormTextField("Título do modelo", title, { title = it.take(200) }, error = runner.message("title"))
                FormTextField(
                    "Nome do arquivo gerado (ex.: Procuração - \${Nome_pessoa})", fileName, { fileName = it },
                    capitalization = KeyboardCapitalization.None, error = runner.message("fileName"),
                )
            }
            FormSection("Arquivo Word (.docx)", footer = "Até 10 MB. Para um campo próprio, escreva no Word, por exemplo, \${Valor_acordado}.") {
                val f = file
                if (f != null) {
                    FormRow {
                        Icon(sfIcon("doc"), contentDescription = null, tint = Orvya.colors.icon, modifier = Modifier.size(22.dp))
                        Spacer(Modifier.width(16.dp))
                        Text(f.fileName, style = Orvya.type.body, color = Orvya.colors.ink)
                    }
                } else {
                    template?.sourceName?.let { source ->
                        FormButton("Baixar $source", icon = "square.and.arrow.down") {
                            scope.launch { previewer.open { service.downloadTemplate(template.id, source) } }
                        }
                    }
                }
                // Campo cinza de adicionar, como o "Escolher arquivos" dos documentos.
                AddFieldButton(
                    if (f == null && template == null) "Escolher arquivo Word" else "Trocar arquivo Word",
                    icon = "folder",
                    modifier = Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 8.dp),
                    enabled = !(inspecting || runner.isRunning),
                ) {
                    runCatching { importer.launch(arrayOf(DOCX_MIME)) }.onFailure { toasts.error("Seletor de arquivos indisponível.") }
                }
                if (inspecting) {
                    FormRow {
                        ProgressSpinner()
                        Spacer(Modifier.width(12.dp))
                        Text("Conferindo o arquivo…", style = Orvya.type.body, color = Orvya.colors.graphite)
                    }
                }
                FieldErrorText(fileError ?: runner.message("file"), Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 4.dp))
            }
            if (variables.isNotEmpty()) {
                FormSection("Variáveis próprias", footer = "Dê um título a cada variável.") {
                    variables.forEachIndexed { i, v ->
                        FormTextField(
                            "\${${v.name}}", v.label,
                            { text -> variables = variables.toMutableList().also { it[i] = it[i].copy(label = text.take(80)) } },
                            error = runner.message("customVariables.$i.label"),
                        )
                    }
                }
            }
            groups.forEach { g ->
                FormSection(g.title) {
                    g.variables.forEach { v ->
                        FormRow(onClick = {
                            copyToClipboard(context, v.token)
                            toasts.info("Variável copiada.")
                        }) {
                            Text(v.label, style = Orvya.type.body, color = Orvya.colors.ink, modifier = Modifier.weight(1f))
                            Spacer(Modifier.width(12.dp))
                            Text(v.token, style = Orvya.type.caption.copy(fontFamily = FontFamily.Monospace), color = Orvya.colors.graphite)
                        }
                    }
                }
            }
        }
        FilePreviewOverlay(previewer)
    }
}

/**
 * Modelo de texto (HTML com `{{grupo.campo}}`): no celular o conteúdo é escrito como texto simples, com as variáveis
 * inseridas pelo menu; modelos com formatação rica mantêm o conteúdo e só têm o título alterado aqui.
 */
@Composable
private fun HTMLTemplateSheet(template: DocumentTemplate?, onSaved: () -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    val service = remember(session.client) { DocumentsService(session.client) }
    val keepsRichContent = template?.let { ConsultationHTML.hasRichFormatting(it.contentHtml ?: "") } ?: false

    var title by remember { mutableStateOf(template?.title ?: "") }
    var text by remember { mutableStateOf(template?.let { ConsultationHTML.plainText(it.contentHtml ?: "") } ?: "") }
    var groups by remember { mutableStateOf<List<DocumentTemplateVariableGroup>>(emptyList()) }
    LaunchedEffect(Unit) { groups = runCatching { service.templateVariables() }.getOrDefault(emptyList()) }

    suspend fun save() {
        val html = if (keepsRichContent) template?.contentHtml ?: "" else ConsultationHTML.htmlFromPlainText(text)
        if (runner.run { service.saveHTMLTemplate(template?.id, title, html) }) {
            toasts.success(if (template == null) "O modelo foi adicionado." else "O modelo foi alterado.")
            onSaved()
            dismiss()
        } else {
            runner.error?.let { toasts.error(it.fieldMessages.values.firstOrNull() ?: it.userMessage) }
        }
    }

    OrvyaScreen(
        title = if (template == null) "Adicionar modelo" else "Editar modelo",
        // Fixo embaixo, sempre à mão (sobe com o teclado).
        bottomBar = {
            BottomAction(
                if (template == null) "Adicionar modelo" else "Salvar",
                enabled = !(title.isBlank() || (!keepsRichContent && text.isBlank())),
                loading = runner.isRunning,
                testTag = "templates.salvar",
            ) { scope.launch { save() } }
        },
    ) {
        OrvyaForm(enabled = !runner.isRunning) {
            FormSection {
                FormTextField("Ex.: Procuração PF", title, { title = it.take(200) }, error = runner.message("title"))
            }
            val html = template?.contentHtml
            if (keepsRichContent && html != null) {
                FormSection(
                    "Conteúdo",
                    footer = "Este modelo tem formatação (negrito, listas, tabelas). O conteúdo é mantido; edite o texto no Orvya para computador.",
                ) { FormRow { ContactsHTMLText(html) } }
            } else {
                FormSection("Conteúdo", footer = "A variável entra no fim do texto; cada linha vira um parágrafo.") {
                    FormMultilineField("Escreva o modelo e insira as variáveis", text, { text = it }, minLines = 8, error = runner.message("contentHtml"))
                    // Campo cinza de adicionar (o menu das variáveis), sem o texto azul.
                    MenuButton(
                        groups.flatMap { g ->
                            g.items.mapIndexed { i, v ->
                                MenuItem(v.label, subtitle = g.group, dividerBefore = i == 0) {
                                    val sep = if (text.isEmpty() || text.endsWith(" ") || text.endsWith("\n")) "" else " "
                                    text += sep + "{{${v.key}}}"
                                }
                            }
                        },
                        Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 8.dp),
                    ) { open -> AddFieldButton("Inserir variável", icon = "curlybraces", enabled = groups.isNotEmpty(), onClick = open) }
                }
            }
        }
    }
}
