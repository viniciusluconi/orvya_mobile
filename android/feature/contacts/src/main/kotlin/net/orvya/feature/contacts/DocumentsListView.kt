package net.orvya.feature.contacts

import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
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
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import java.io.File
import java.time.ZoneId
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import net.orvya.core.files.FilePreviewOverlay
import net.orvya.core.files.TemporaryFiles
import net.orvya.core.files.rememberFilePreviewer
import net.orvya.core.nav.AppRoute
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.BottomSecondaryAction
import net.orvya.core.nav.HideTabBar
import net.orvya.core.nav.LocalNavigator
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.nav.ScreenSearch
import net.orvya.core.nav.TopBarMenuButton
import net.orvya.core.nav.TopBarTextButton
import net.orvya.core.nav.rememberDismiss
import net.orvya.core.nav.rememberRouteOpener
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.state.rememberPagedLoader
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.theme.w
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.ConfirmDeleteDialog
import net.orvya.core.ui.DialogButton
import net.orvya.core.ui.DialogRole
import net.orvya.core.ui.EntityPicker
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.FormButton
import net.orvya.core.ui.FormDateField
import net.orvya.core.ui.FormPicker
import net.orvya.core.ui.FormRow
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.ListRow
import net.orvya.core.ui.LoadingStateView
import net.orvya.core.ui.MenuButton
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.OrvyaDialog
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.OrvyaIcon
import net.orvya.core.ui.PagedList
import net.orvya.core.ui.PillButton
import net.orvya.core.ui.PillKind
import net.orvya.core.ui.SelectionMark
import net.orvya.core.ui.StateMessageView
import net.orvya.core.ui.StatusBadge
import net.orvya.core.ui.TextLinkButton
import net.orvya.core.ui.sfIcon
import net.orvya.feature.contacts.data.DocumentBatchAction
import net.orvya.feature.contacts.data.DocumentFilters
import net.orvya.feature.contacts.data.DocumentLabels
import net.orvya.feature.contacts.data.DocumentRecord
import net.orvya.feature.contacts.data.DocumentSort
import net.orvya.feature.contacts.data.DocumentUpdate
import net.orvya.feature.contacts.data.DocumentsService
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.SaoPaulo
import net.orvya.kit.SuggestOption
import net.orvya.kit.SuggestType

/** Documentos (`/app/documents`): busca, ordenação, filtros, abrir/baixar, editar, excluir e ações em lote. */
@Composable
internal fun DocumentsListScreen() {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val context = LocalContext.current
    val navigator = LocalNavigator.current
    val openRoute = rememberRouteOpener()
    val scope = rememberCoroutineScope()
    val previewer = rememberFilePreviewer()
    val service = remember(session.client) { DocumentsService(session.client) }
    val readOnly = session.contactsReadOnly
    val zone = session.me?.timeZone ?: SaoPaulo
    val members = rememberMembers()

    var filters by remember { mutableStateOf(DocumentFilters()) }
    var clientFilter by remember { mutableStateOf<SuggestOption?>(null) }
    var linkFilter by remember { mutableStateOf<SuggestOption?>(null) }
    var selecting by remember { mutableStateOf(false) }
    var selection by remember { mutableStateOf(setOf<String>()) }
    var showFilters by remember { mutableStateOf(false) }
    var formMode by remember { mutableStateOf<DocumentFormMode?>(null) }
    var showGenerate by remember { mutableStateOf(false) }
    var deleting by remember { mutableStateOf<DocumentRecord?>(null) }
    var confirmBatchDelete by remember { mutableStateOf(false) }
    var showResponsible by remember { mutableStateOf(false) }
    var batchRunning by remember { mutableStateOf(false) }
    var selectingAll by remember { mutableStateOf(false) }
    var shareFiles by remember { mutableStateOf<List<File>?>(null) }

    val loader = rememberPagedLoader<DocumentRecord>(autoLoad = false, key = { it.id }) { cursor -> service.list(filters, cursor) }
    LaunchedEffect(filters) {
        if (loader.loadedOnce) delay(350)
        selection = emptySet()
        loader.reload()
    }
    OnReturn { if (loader.loadedOnce) loader.reload() }
    HideTabBar(selecting)

    fun memberName(id: String?): String? = id?.let { m -> members.firstOrNull { it.userId == m }?.name }

    fun open(d: DocumentRecord) {
        scope.launch { DocumentsOpener.open(d, service, previewer, toasts, context) }
    }

    suspend fun delete(d: DocumentRecord) {
        deleting = null
        try {
            service.delete(d.id)
            loader.remove(d.id)
            toasts.success("O documento foi excluído.")
        } catch (e: Throwable) {
            if (e is kotlinx.coroutines.CancellationException) throw e
            toasts.error(e)
        }
    }

    suspend fun setShared(d: DocumentRecord, shared: Boolean) {
        try {
            loader.replace(service.update(d.id, DocumentUpdate(shareWithClient = shared)))
            toasts.success(if (shared) "Documento compartilhado com o cliente." else "Documento ocultado do cliente.")
        } catch (e: Throwable) {
            if (e is kotlinx.coroutines.CancellationException) throw e
            toasts.error(e)
        }
    }

    suspend fun selectAll() {
        selectingAll = true
        try {
            selection = service.all(filters).map { it.id }.toSet()
        } catch (e: Throwable) {
            if (e is kotlinx.coroutines.CancellationException) throw e
            toasts.error(e)
        } finally {
            selectingAll = false
        }
    }

    suspend fun runBatch(action: DocumentBatchAction, responsibleId: String? = null) {
        if (selection.isEmpty() || batchRunning) return
        batchRunning = true
        val ids = selection.toList()
        try {
            val r = service.batchAll(ids, action, responsibleId)
            selection = r.failed.toSet()
            if (selection.isEmpty()) selecting = false
            loader.reload()
            val done = when (action) {
                DocumentBatchAction.DELETE -> BatchWords("excluído", "excluídos", "excluído")
                DocumentBatchAction.RESPONSIBLE -> BatchWords("atualizado", "atualizados", "alterado")
                DocumentBatchAction.SHARE -> BatchWords("compartilhado", "compartilhados", "alterado")
                DocumentBatchAction.UNSHARE -> BatchWords("ocultado", "ocultados", "alterado")
            }
            ContactsBatchMessage.show(
                r.updated.size, r.failed.size, ids.size, ContactsPlural::documents, done,
                if (r.failed.isEmpty()) null else "Verifique suas permissões. Os que falharam permanecem selecionados.", toasts,
            )
        } catch (e: Throwable) {
            if (e is kotlinx.coroutines.CancellationException) throw e
            toasts.error(e)
        } finally {
            batchRunning = false
        }
    }

    /** "Baixar arquivos": baixa um a um (links são ignorados) e oferece compartilhar ou salvar. */
    suspend fun downloadSelected() {
        if (batchRunning) return
        batchRunning = true
        try {
            val known = loader.items.associateBy { it.id }
            val files = mutableListOf<File>()
            var links = 0
            var failed = 0
            var firstError: String? = null
            for (id in selection.toList()) {
                try {
                    val d = known[id] ?: service.get(id)
                    if (d.isLink) {
                        links++
                        continue
                    }
                    val file = service.file(d)
                    files += withContext(Dispatchers.IO) { TemporaryFiles.write(context, file) }
                } catch (e: kotlinx.coroutines.CancellationException) {
                    throw e
                } catch (e: Throwable) {
                    failed++
                    if (firstError == null) firstError = (e as? ApiError)?.userMessage ?: ApiError.GENERIC_MESSAGE
                }
            }
            val linksNote = if (links > 0) " $links link(s) ignorado(s). Abra os links em seus registros." else ""
            if (files.isEmpty()) {
                if (failed > 0) {
                    toasts.error((if (failed == 1) "Não foi possível baixar o arquivo." else "Não foi possível baixar os $failed arquivos.") + " " + (firstError ?: ""))
                } else {
                    toasts.info("Nenhum arquivo para baixar.$linksNote")
                }
                return
            }
            if (failed > 0) {
                toasts.error("${files.size} de ${files.size + failed} arquivos baixados. $failed não ${if (failed == 1) "pôde ser baixado" else "puderam ser baixados"}.")
            } else {
                toasts.success("${files.size} ${if (files.size == 1) "arquivo baixado" else "arquivos baixados"} com sucesso.$linksNote")
            }
            shareFiles = files
        } finally {
            batchRunning = false
        }
    }

    fun rowActions(d: DocumentRecord): List<MenuItem> = buildList {
        add(MenuItem(if (d.isLink) "Abrir link" else "Abrir", icon = if (d.isLink) "safari" else "eye") { open(d) })
        if (d.isStandardHTML) {
            add(MenuItem("Baixar DOCX", icon = "arrow.down.doc") { scope.launch { previewer.open { service.export(d.id, "docx", d.description) } } })
        }
        if (!readOnly && d.canEdit) {
            add(MenuItem("Editar", icon = OrvyaIcon.edit) { formMode = DocumentFormMode.Edit(d.id) })
            add(
                MenuItem(
                    if (d.shareWithClient) "Ocultar do cliente" else "Compartilhar com o cliente",
                    icon = if (d.shareWithClient) "eye.slash" else "person.crop.circle.badge.checkmark",
                ) { scope.launch { setShared(d, !d.shareWithClient) } },
            )
            add(MenuItem("Excluir", icon = OrvyaIcon.delete, destructive = true) { deleting = d })
        }
    }

    val countText = if (selecting) {
        if (selection.isEmpty()) "Toque para selecionar"
        else "${ContactsPlural.documents(selection.size)} ${if (selection.size == 1) "selecionado" else "selecionados"}"
    } else {
        ContactsPlural.documents(loader.total ?: loader.items.size)
    }

    OrvyaScreen(
        title = "Documentos",
        search = ScreenSearch(filters.q, { filters = filters.copy(q = it) }, "Buscar documentos"),
        actions = {
            if (selecting) {
                TopBarTextButton("OK") {
                    selecting = false
                    selection = emptySet()
                }
            } else {
                TopBarMenuButton(
                    OrvyaIcon.more, "Opções",
                    DocumentSort.entries.map { s -> MenuItem(s.label, checked = filters.sort == s) { filters = filters.copy(sort = s) } } + listOf(
                        MenuItem("Filtros", icon = OrvyaIcon.filter, dividerBefore = true, testTag = "documents.filtros") { showFilters = true },
                        MenuItem("Modelos", icon = "square.grid.2x2", testTag = "documents.modelos") { navigator.push { DocumentTemplatesView() } },
                    ),
                    Modifier.testTag("documents.opcoes"),
                )
                TopBarMenuButton(
                    "plus", "Novo documento",
                    buildList {
                        if (!readOnly) {
                            add(MenuItem("Enviar documento", icon = "doc.badge.plus", testTag = "documents.enviar") { formMode = DocumentFormMode.Upload })
                            add(MenuItem("Adicionar link", icon = "link.badge.plus", testTag = "documents.link") { formMode = DocumentFormMode.Link })
                            add(MenuItem("Gerar documento", icon = "doc.text", testTag = "documents.gerarMenu") { showGenerate = true })
                        }
                        if (loader.items.isNotEmpty()) {
                            add(MenuItem("Selecionar", icon = OrvyaIcon.select, dividerBefore = true) { selecting = true })
                        }
                    },
                    Modifier.testTag("documents.novo"),
                )
            }
        },
        bottomBar = if (selecting) ({
            BottomSecondaryAction(if (selectingAll) "Selecionando…" else "Todos os resultados", enabled = !(selectingAll || batchRunning)) {
                scope.launch { selectAll() }
            }
            MenuButton(
                buildList {
                    add(MenuItem("Baixar arquivos", icon = "square.and.arrow.down") { scope.launch { downloadSelected() } })
                    if (!readOnly) {
                        add(MenuItem("Alterar responsável", icon = OrvyaIcon.responsible) { showResponsible = true })
                        add(MenuItem("Compartilhar com clientes", icon = "person.crop.circle.badge.checkmark") { scope.launch { runBatch(DocumentBatchAction.SHARE) } })
                        add(MenuItem("Ocultar dos clientes", icon = "eye.slash") { scope.launch { runBatch(DocumentBatchAction.UNSHARE) } })
                        add(MenuItem("Excluir", icon = OrvyaIcon.delete, destructive = true, dividerBefore = true) { confirmBatchDelete = true })
                    }
                },
                Modifier.weight(1f).testTag("documents.acoesLote"),
            ) { openMenu ->
                PillButton(if (batchRunning) "Processando…" else "Ações (${selection.size})", enabled = selection.isNotEmpty() && !batchRunning, onClick = openMenu)
            }
        }) else null,
    ) {
        when {
            !loader.loadedOnce && loader.isLoading -> LoadingStateView()
            loader.error != null && loader.items.isEmpty() -> ErrorStateView(loader.error!!) { loader.reload() }
            loader.loadedOnce && loader.items.isEmpty() && !filters.isFiltering -> StateMessageView(
                "Crie, padronize e gerencie seus documentos",
                "Envie arquivos e gere documentos a partir de modelos.",
                "doc.on.doc",
                Modifier.testTag("state.empty"),
            ) {
                if (!readOnly) {
                    Column(Modifier.widthIn(max = 280.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        PillButton("Enviar documento") { formMode = DocumentFormMode.Upload }
                        PillButton("Gerar documento", kind = PillKind.SECONDARY) { showGenerate = true }
                    }
                }
            }
            else -> PagedList(
                loader,
                key = { it.id },
                modifier = Modifier.testTag("documents.lista"),
                emptyTitle = "Nenhum documento encontrado",
                emptyIcon = "magnifyingglass",
                header = {
                    if (filters.isFiltering || selecting) {
                        item(key = "count") {
                            Row(Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                                Text(countText, style = Orvya.type.footnote, color = Orvya.colors.graphite, modifier = Modifier.weight(1f))
                                if (filters.isFiltering) {
                                    TextLinkButton("Limpar filtros", style = Orvya.type.footnote) {
                                        filters = DocumentFilters(sort = filters.sort)
                                        clientFilter = null
                                        linkFilter = null
                                    }
                                }
                            }
                        }
                    }
                },
            ) { d ->
                val selected = d.id in selection
                ListRow(
                    modifier = Modifier.testTag("documents.row.${d.id}"),
                    onClick = {
                        if (selecting) selection = if (selected) selection - d.id else selection + d.id
                        else openRoute(AppRoute.Document(d.id))
                    },
                    actions = if (selecting) emptyList() else rowActions(d),
                ) {
                    if (selecting) {
                        SelectionMark(selected)
                        Spacer(Modifier.width(12.dp))
                    }
                    DocumentRow(d, memberName(d.responsibleId), zone, Modifier.weight(1f))
                }
            }
        }
        FilePreviewOverlay(previewer)
    }

    OrvyaSheet(visible = showFilters, onDismiss = { showFilters = false }) {
        DocumentsFiltersSheet(filters, clientFilter, linkFilter) { f, c, l ->
            filters = f
            clientFilter = c
            linkFilter = l
        }
    }
    OrvyaSheet(item = formMode, onDismiss = { formMode = null }) { mode ->
        DocumentFormSheet(mode) { scope.launch { loader.reload() } }
    }
    OrvyaSheet(visible = showGenerate, onDismiss = { showGenerate = false }) {
        DocumentGenerateSheet { scope.launch { loader.reload() } }
    }
    OrvyaSheet(visible = showResponsible, onDismiss = { showResponsible = false }) {
        DocumentsResponsibleSheet(selection.size) { responsibleId -> scope.launch { runBatch(DocumentBatchAction.RESPONSIBLE, responsibleId) } }
    }
    OrvyaSheet(item = shareFiles, onDismiss = { shareFiles = null }) { files ->
        DocumentsShareSheet(files)
    }
    ConfirmDeleteDialog(
        visible = deleting != null,
        onDismiss = { deleting = null },
        title = "Deseja excluir este documento?",
        message = deleting?.description,
    ) { deleting?.let { d -> scope.launch { delete(d) } } }
    OrvyaDialog(
        visible = confirmBatchDelete,
        onDismiss = { confirmBatchDelete = false },
        title = "Excluir ${ContactsPlural.documents(selection.size)}?",
        message = "Os documentos selecionados serão excluídos. Esta ação não pode ser desfeita.",
        buttons = listOf(
            DialogButton("Excluir", DialogRole.DESTRUCTIVE) { scope.launch { runBatch(DocumentBatchAction.DELETE) } },
            DialogButton("Cancelar", DialogRole.CANCEL),
        ),
    )
}

/** Compartilha vários arquivos pela folha do sistema (salvar, enviar por outro app). */
private fun shareFiles(context: Context, files: List<File>) {
    if (files.isEmpty()) return
    val uris = ArrayList<Uri>(files.map { TemporaryFiles.uri(context, it) })
    val send = if (uris.size == 1) {
        Intent(Intent.ACTION_SEND).putExtra(Intent.EXTRA_STREAM, uris[0])
    } else {
        Intent(Intent.ACTION_SEND_MULTIPLE).putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
    }
    send.type = "*/*"
    send.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    val clip = ClipData.newRawUri(files[0].name, uris[0])
    uris.drop(1).forEach { clip.addItem(ClipData.Item(it)) }
    send.clipData = clip
    context.startActivity(Intent.createChooser(send, "Compartilhar").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
}

/** Arquivos baixados em lote: compartilhar, salvar ou enviar por outro app. */
@Composable
private fun DocumentsShareSheet(files: List<File>) {
    val context = LocalContext.current
    val dismiss = rememberDismiss()
    OrvyaScreen(title = "Arquivos baixados", actions = { TopBarTextButton("OK", bold = true) { dismiss() } }) {
        OrvyaForm {
            FormSection {
                FormButton(
                    "Compartilhar ou salvar ${if (files.size == 1) "o arquivo" else "os ${files.size} arquivos"}",
                    icon = "square.and.arrow.up",
                ) { shareFiles(context, files) }
            }
            FormSection("Arquivos") {
                files.forEach { f ->
                    FormRow {
                        Icon(sfIcon("doc"), contentDescription = null, tint = Orvya.colors.icon, modifier = Modifier.size(22.dp))
                        Spacer(Modifier.width(16.dp))
                        Text(f.name, style = Orvya.type.body, color = Orvya.colors.ink, maxLines = 1, overflow = TextOverflow.MiddleEllipsis)
                    }
                }
            }
        }
    }
}

/** "Alterar responsável" do lote. */
@Composable
private fun DocumentsResponsibleSheet(count: Int, onApply: (String) -> Unit) {
    val dismiss = rememberDismiss()
    var responsibleId by remember { mutableStateOf<String?>(null) }
    OrvyaScreen(
        title = "Alterar responsável",
        bottomBar = {
            BottomAction("Alterar responsável", enabled = responsibleId != null, testTag = "documents.responsavel.aplicar") {
                responsibleId?.let(onApply)
                dismiss()
            }
        },
    ) {
        OrvyaForm {
            FormSection(footer = "${ContactsPlural.documents(count)} ${if (count == 1) "selecionado" else "selecionados"}.") {
                ContactsMemberSelect("Novo responsável", responsibleId, { responsibleId = it }, noneLabel = "Escolha o responsável")
            }
        }
    }
}

/** Linha da lista: tipo, descrição, arquivo/link/modelo, vínculos, responsável e última edição. */
@Composable
internal fun DocumentRow(document: DocumentRecord, responsible: String?, zone: ZoneId, modifier: Modifier = Modifier) {
    val d = document
    val icon = when {
        d.isLink -> "link"
        d.isStandardHTML -> "doc.text"
        d.isPDF -> "doc.richtext"
        d.mimeType?.startsWith("image/") == true -> "photo"
        else -> "doc"
    }
    Row(modifier.fillMaxWidth(), verticalAlignment = Alignment.Top) {
        Icon(
            sfIcon(icon), contentDescription = null, tint = Orvya.colors.brandPrimary,
            modifier = Modifier.width(28.dp).size(22.dp).semantics { contentDescription = d.kindLabel },
        )
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text(d.description, style = Orvya.type.body.w(FontWeight.SemiBold), color = Orvya.colors.ink, maxLines = 2, overflow = TextOverflow.Ellipsis)
            if (d.subtitle.isNotEmpty()) Text(d.subtitle, style = Orvya.type.caption, color = Orvya.colors.graphite, maxLines = 1, overflow = TextOverflow.Ellipsis)
            val link = d.matter?.title ?: d.consultation?.subject
            if (link != null || d.contact != null) {
                Text(
                    listOfNotNull(link, d.contact?.name).joinToString(" · "),
                    style = Orvya.type.caption, color = Orvya.colors.graphite, maxLines = 1, overflow = TextOverflow.Ellipsis,
                )
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    listOfNotNull(responsible, d.updatedAt?.let { BR.date(it, zone) }).joinToString(" · "),
                    style = Orvya.type.caption, color = Orvya.colors.graphite,
                )
                if (d.shareWithClient) {
                    Spacer(Modifier.width(6.dp))
                    StatusBadge("Compartilhado", StatusTone.INFO)
                }
            }
        }
    }
}

/** Filtros: período (criados/atualizados entre), responsável, cliente, processo ou atendimento e origem. */
@Composable
private fun DocumentsFiltersSheet(
    filters: DocumentFilters,
    client: SuggestOption?,
    link: SuggestOption?,
    onApply: (DocumentFilters, SuggestOption?, SuggestOption?) -> Unit,
) {
    val dismiss = rememberDismiss()
    val members = rememberMembers()
    var draft by remember { mutableStateOf(filters) }
    var draftClient by remember { mutableStateOf(client) }
    var draftLink by remember { mutableStateOf(link) }
    // "De" depois de "Até": o "Aplicar filtros" fica desabilitado e o aviso explica por quê.
    val invalidRange = draft.from != null && draft.to != null && draft.from!! > draft.to!!

    OrvyaScreen(
        title = "Filtros dos documentos",
        // "Limpar" e "Aplicar filtros" fixos embaixo, lado a lado.
        bottomBar = {
            BottomSecondaryAction("Limpar", testTag = "documents.filtros.limpar") {
                draft = DocumentFilters()
                draftClient = null
                draftLink = null
            }
            BottomAction("Aplicar filtros", enabled = !invalidRange, testTag = "documents.filtros.aplicar") {
                val l = draftLink
                val next = draft.copy(
                    q = filters.q,
                    sort = filters.sort,
                    contactId = draftClient?.id,
                    matterId = if (l?.kind == "CONSULTATION") null else l?.id,
                    consultationId = if (l?.kind == "CONSULTATION") l.id else null,
                )
                onApply(next, draftClient, draftLink)
                dismiss()
            }
        },
    ) {
        OrvyaForm {
            FormSection("Período", footer = if (invalidRange) "A data inicial precisa ser anterior à final." else null) {
                FormPicker(
                    "Tipo de período",
                    listOf(ChoiceOption(DocumentFilters.Period.CREATED, "Criados entre"), ChoiceOption(DocumentFilters.Period.UPDATED, "Atualizados entre")),
                    draft.period, { draft = draft.copy(period = it) },
                )
                FormDateField("De", draft.from, { draft = draft.copy(from = it) }, placeholder = "Adicionar", allowsClear = true)
                FormDateField("Até", draft.to, { draft = draft.copy(to = it) }, placeholder = "Adicionar", allowsClear = true)
            }
            FormSection {
                FormPicker(
                    "Responsável",
                    listOf(ChoiceOption("", "Todos os responsáveis")) + members.map { ChoiceOption(it.userId, it.name) },
                    draft.responsibleId, { draft = draft.copy(responsibleId = it) },
                )
                EntityPicker("Cliente", SuggestType.CONTACT, draftClient, { draftClient = it }, placeholder = "Todos os clientes")
                EntityPicker("Processo ou atendimento", SuggestType.MATTER_OR_CONSULTATION, draftLink, { draftLink = it }, placeholder = "Todos")
                FormPicker(
                    "Origem",
                    listOf(ChoiceOption("", "Todas as origens")) + options(DocumentLabels.kinds),
                    draft.kind, { draft = draft.copy(kind = it) },
                )
            }
        }
    }
}
