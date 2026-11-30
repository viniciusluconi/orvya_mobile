package net.orvya.feature.contacts

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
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
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch
import net.orvya.core.files.FilePreviewOverlay
import net.orvya.core.files.copyToClipboard
import net.orvya.core.files.rememberFilePreviewer
import net.orvya.core.nav.AppRoute
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.LocalRouter
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.nav.TopBarIconButton
import net.orvya.core.nav.TopBarMenuButton
import net.orvya.core.nav.rememberDismiss
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.state.LoadState
import net.orvya.core.state.rememberActionRunner
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.theme.w
import net.orvya.core.ui.AddFieldButton
import net.orvya.core.ui.ConfirmDeleteDialog
import net.orvya.core.ui.DialogButton
import net.orvya.core.ui.DialogRole
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.FieldErrorText
import net.orvya.core.ui.FormMultilineField
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.InfoRow
import net.orvya.core.ui.ListRow
import net.orvya.core.ui.LoadingStateView
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.OrvyaDialog
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.OrvyaIcon
import net.orvya.core.ui.ProgressSpinner
import net.orvya.core.ui.RefreshBox
import net.orvya.core.ui.RowDivider
import net.orvya.core.ui.SelectionMark
import net.orvya.core.ui.StatusBadge
import net.orvya.core.ui.dividedItems
import net.orvya.feature.contacts.data.Consultation
import net.orvya.feature.contacts.data.ConsultationHTML
import net.orvya.feature.contacts.data.ConsultationNote
import net.orvya.feature.contacts.data.ConsultationsService
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.SaoPaulo
import net.orvya.kit.SuggestOption

private enum class ConsultationSheet { EDIT, MATTER, DOCUMENT, DELETE_NOTES }

/**
 * Detalhe do atendimento (`/app/consultations/:id`): cabeçalho, registros em texto rico, novo registro, edição e exclusão
 * de registros, encerrar/reabrir, transformar em processo, relatório em PDF e excluir.
 */
@Composable
internal fun ConsultationDetailScreen(id: String) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val router = LocalRouter.current
    val context = LocalContext.current
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val previewer = rememberFilePreviewer()
    val service = remember(session.client) { ConsultationsService(session.client) }
    val readOnly = session.contactsReadOnly
    val zone = session.me?.timeZone ?: SaoPaulo

    var state by remember { mutableStateOf<LoadState<Consultation>>(LoadState.Idle) }
    var newNote by remember { mutableStateOf("") }
    var noteError by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    var sheet by remember { mutableStateOf<ConsultationSheet?>(null) }
    var editingNote by remember { mutableStateOf<ConsultationNote?>(null) }
    var deletingNote by remember { mutableStateOf<ConsultationNote?>(null) }
    var confirmDelete by remember { mutableStateOf(false) }
    var confirmConvert by remember { mutableStateOf(false) }
    val consultation = (state as? LoadState.Loaded)?.value

    suspend fun load() {
        if (consultation == null) state = LoadState.Loading
        try {
            state = LoadState.Loaded(service.get(id))
        } catch (e: ApiError.Cancelled) {
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            if (consultation == null || (e as? ApiError)?.isNotFound == true) state = LoadState.Failed(e) else toasts.error(e)
        }
    }
    LaunchedEffect(id) { load() }

    suspend fun addNote() {
        if (newNote.isBlank()) {
            noteError = "Obrigatório"
            toasts.error(ApiError.VALIDATION_MESSAGE)
            return
        }
        busy = true
        try {
            state = LoadState.Loaded(service.addNote(id, ConsultationHTML.htmlFromPlainText(newNote)))
            newNote = ""
            toasts.success("Registro adicionado.")
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            noteError = (e as? ApiError)?.fieldMessages?.get("contentHtml")
            toasts.error(e)
        } finally {
            busy = false
        }
    }

    suspend fun deleteNote(n: ConsultationNote) {
        deletingNote = null
        try {
            state = LoadState.Loaded(service.deleteNote(id, n.id))
            toasts.success("Registro excluído.")
        } catch (e: Throwable) {
            if (e is kotlinx.coroutines.CancellationException) throw e
            toasts.error(e)
        }
    }

    suspend fun toggleStatus(c: Consultation) {
        try {
            val updated = if (c.isActive) service.close(id) else service.reopen(id)
            state = LoadState.Loaded(updated)
            toasts.success(if (updated.isActive) "O atendimento foi reaberto." else "O atendimento foi encerrado.")
        } catch (e: Throwable) {
            if (e is kotlinx.coroutines.CancellationException) throw e
            toasts.error(e)
        }
    }

    suspend fun deleteConsultation() {
        try {
            service.delete(id)
            toasts.success("O atendimento foi excluído.")
            dismiss()
        } catch (e: Throwable) {
            if (e is kotlinx.coroutines.CancellationException) throw e
            toasts.error(e)
        }
    }

    OrvyaScreen(
        title = "Atendimento",
        actions = {
            val c = consultation ?: return@OrvyaScreen
            if (!readOnly) {
                // Só há o documento para adicionar: o "+" abre direto o envio, sem um menu de uma opção.
                TopBarIconButton("plus", "Adicionar documento ao atendimento", Modifier.testTag("consultations.detail.adicionar")) {
                    sheet = ConsultationSheet.DOCUMENT
                }
            }
            TopBarMenuButton(
                "ellipsis", "Mais ações",
                buildList {
                    if (!readOnly && c.permissions.canEdit) {
                        add(MenuItem("Editar", icon = OrvyaIcon.edit, testTag = "consultations.detail.editar") { sheet = ConsultationSheet.EDIT })
                        add(
                            MenuItem(
                                if (c.isActive) "Encerrar" else "Reabrir",
                                icon = if (c.isActive) OrvyaIcon.complete else OrvyaIcon.reopen,
                                testTag = "consultations.detail.status",
                            ) { scope.launch { toggleStatus(c) } },
                        )
                    }
                    if (!readOnly && c.matter == null) add(MenuItem("Transformar em processo", icon = "briefcase") { confirmConvert = true })
                    add(MenuItem("Relatório em PDF", icon = "doc.richtext") { scope.launch { previewer.open { service.report(c.id) } } })
                    if (!readOnly && c.notes.any { it.permissions.canDelete } && c.notes.size > 1) {
                        add(MenuItem("Excluir registros…", icon = OrvyaIcon.delete, destructive = true) { sheet = ConsultationSheet.DELETE_NOTES })
                    }
                    if (!readOnly && c.permissions.canDelete) {
                        add(MenuItem("Excluir", icon = OrvyaIcon.delete, destructive = true, dividerBefore = true, testTag = "consultations.detail.excluir") {
                            confirmDelete = true
                        })
                    }
                },
                Modifier.testTag("consultations.detail.mais"),
            )
        },
    ) {
        when (val s = state) {
            LoadState.Idle, LoadState.Loading -> LoadingStateView()
            is LoadState.Failed -> ErrorStateView(s.error) { load() }
            is LoadState.Loaded -> RefreshBox({ load() }) {
                val c = s.value
                Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).testTag("consultations.detail").padding(bottom = 24.dp)) {
                    Row(
                        Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 16.dp).testTag("consultations.detail.header"),
                        verticalAlignment = Alignment.Top,
                    ) {
                        Text(c.subject, style = Orvya.type.title3.w(FontWeight.SemiBold), color = Orvya.colors.ink, modifier = Modifier.weight(1f))
                        Spacer(Modifier.width(8.dp))
                        StatusBadge(c.statusLabel, if (c.isActive) StatusTone.SUCCESS else StatusTone.NEUTRAL)
                    }
                    c.clients.forEach { client -> LinkRow(AppRoute.Contact(client.id), "Cliente", client.name) }
                    c.matter?.let { m -> LinkRow(AppRoute.Matter(m.id), "Processo", m.title) }
                    InfoRow("Responsável", c.responsibleName ?: "—")
                    InfoRow("Criado por", c.createdByName)
                    InfoRow("Criado em", c.createdAt?.let { BR.date(it, zone) })
                    if (!c.isActive) InfoRow("Encerrado em", c.closedAt?.let { BR.date(it, zone) })

                    if (!readOnly) {
                        FormSection("Novo registro") {
                            FormMultilineField(
                                "Registre a conversa ou reunião com o cliente", newNote,
                                { newNote = it; noteError = null },
                                Modifier.testTag("consultations.note.text"), minLines = 3, error = noteError,
                            )
                            // Campo cinza de adicionar (sem o texto azul de link), com o indicador ao lado enquanto envia.
                            Row(Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                                AddFieldButton("Adicionar registro", "plus", Modifier.weight(1f).testTag("consultations.note.add"), enabled = !busy) {
                                    scope.launch { addNote() }
                                }
                                if (busy) {
                                    Spacer(Modifier.width(12.dp))
                                    ProgressSpinner()
                                }
                            }
                        }
                    }
                    FormSection(
                        "Registros do atendimento",
                        footer = if (c.notes.size <= 1) "O atendimento precisa manter ao menos um registro." else null,
                    ) {
                        c.notes.forEach { n ->
                            ListRow(
                                modifier = Modifier.testTag("consultations.note.${n.id}"),
                                actions = buildList {
                                    if (!readOnly && n.permissions.canEdit) add(MenuItem("Editar registro", icon = OrvyaIcon.edit) { editingNote = n })
                                    add(MenuItem("Copiar texto", icon = OrvyaIcon.copy) {
                                        copyToClipboard(context, n.plainText)
                                    })
                                    if (!readOnly && n.permissions.canDelete && c.notes.size > 1) {
                                        add(MenuItem("Excluir registro", icon = OrvyaIcon.delete, destructive = true) { deletingNote = n })
                                    }
                                },
                            ) {
                                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                                    Row(verticalAlignment = Alignment.CenterVertically) {
                                        Text(
                                            n.occurredAt?.let { BR.dateTime(it, zone) } ?: "",
                                            style = Orvya.type.subheadline.w(FontWeight.SemiBold), color = Orvya.colors.ink, modifier = Modifier.weight(1f),
                                        )
                                        n.authorName?.let { Text("Por $it", style = Orvya.type.caption, color = Orvya.colors.graphite, maxLines = 1, overflow = TextOverflow.Ellipsis) }
                                    }
                                    ContactsHTMLText(n.contentHtml)
                                }
                            }
                            RowDivider()
                        }
                    }
                }
            }
        }
        FilePreviewOverlay(previewer)
    }

    consultation?.let { c ->
        OrvyaSheet(visible = sheet == ConsultationSheet.EDIT, onDismiss = { sheet = null }) {
            ConsultationFormSheet(editId = c.id) { updated -> state = LoadState.Loaded(updated) }
        }
        OrvyaSheet(visible = sheet == ConsultationSheet.MATTER, onDismiss = { sheet = null }) {
            ContactsMatterSheet(c.clients.map { MatterClient(it.id, it.name) }, fromConsultationId = c.id) { matterId ->
                scope.launch { load() }
                router.push(AppRoute.Matter(matterId))
            }
        }
        OrvyaSheet(visible = sheet == ConsultationSheet.DOCUMENT, onDismiss = { sheet = null }) {
            DocumentFormSheet(
                DocumentFormMode.Upload,
                DocumentsContext(
                    link = DocumentsContext.consultation(c.id, c.subject),
                    person = c.clients.firstOrNull()?.let { SuggestOption(id = it.id, label = it.name) },
                ),
            ) {}
        }
        OrvyaSheet(visible = sheet == ConsultationSheet.DELETE_NOTES, onDismiss = { sheet = null }) {
            ConsultationNotesBatchDelete(c) { updated -> state = LoadState.Loaded(updated) }
        }
    }
    OrvyaSheet(item = editingNote, onDismiss = { editingNote = null }) { note ->
        ConsultationNoteEditor(id, note) { updated -> state = LoadState.Loaded(updated) }
    }
    ConfirmDeleteDialog(
        visible = confirmDelete,
        onDismiss = { confirmDelete = false },
        title = "Excluir atendimento?",
        message = consultation?.let { "O atendimento \"${it.subject}\" e seus registros serão excluídos." },
    ) { scope.launch { deleteConsultation() } }
    ConfirmDeleteDialog(
        visible = deletingNote != null,
        onDismiss = { deletingNote = null },
        title = "Excluir registro?",
        message = "Esta ação não poderá ser desfeita.",
    ) { deletingNote?.let { n -> scope.launch { deleteNote(n) } } }
    OrvyaDialog(
        visible = confirmConvert,
        onDismiss = { confirmConvert = false },
        title = "Criar processo a partir do atendimento",
        message = "Os clientes e o vínculo com “${consultation?.subject ?: ""}” vão para o cadastro do processo; os registros ficam neste atendimento.",
        buttons = listOf(
            DialogButton("Revisar novo processo") { sheet = ConsultationSheet.MATTER },
            DialogButton("Cancelar", DialogRole.CANCEL),
        ),
    )
}

/** Edição de um registro como texto (a formatação rica, se houver, é avisada antes de ser substituída). */
@Composable
private fun ConsultationNoteEditor(consultationId: String, note: ConsultationNote, onSaved: (Consultation) -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    var text by remember { mutableStateOf(note.plainText) }
    val rich = ConsultationHTML.hasRichFormatting(note.contentHtml)

    suspend fun save() {
        val svc = ConsultationsService(session.client)
        var updated: Consultation? = null
        val ok = runner.run { updated = svc.updateNote(consultationId, note.id, ConsultationHTML.htmlFromPlainText(text)) }
        val result = updated
        if (ok && result != null) {
            toasts.success("Registro atualizado.")
            onSaved(result)
            dismiss()
        } else {
            runner.error?.let { toasts.error(it) }
        }
    }

    OrvyaScreen(
        title = "Editar registro",
        // "Salvar" fixo embaixo, sempre à mão (sobe com o teclado).
        bottomBar = {
            BottomAction("Salvar", enabled = text.isNotBlank(), loading = runner.isRunning, testTag = "consultations.note.salvar") {
                scope.launch { save() }
            }
        },
    ) {
        OrvyaForm(enabled = !runner.isRunning) {
            FormSection(footer = if (rich) "A formatação deste registro (negrito, listas, links) será substituída por texto simples ao salvar." else null) {
                FormMultilineField("Registro", text, { text = it }, Modifier.testTag("consultations.note.edit"), minLines = 6, error = runner.message("contentHtml"))
            }
        }
    }
}

/** "Excluir registros" em lote: um pedido por registro, preservando o último (o servidor recusa apagar o único). */
@Composable
private fun ConsultationNotesBatchDelete(consultation: Consultation, onDone: (Consultation) -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val zone = session.me?.timeZone ?: SaoPaulo
    var selected by remember { mutableStateOf(setOf<String>()) }
    var running by remember { mutableStateOf(false) }
    var confirm by remember { mutableStateOf(false) }
    val deletable = consultation.notes.filter { it.permissions.canDelete }

    suspend fun run() {
        running = true
        try {
            val svc = ConsultationsService(session.client)
            // Mantém ao menos um registro: se todos foram escolhidos, o mais recente fica.
            val ids = consultation.notes.map { it.id }.filter { it in selected }.toMutableList()
            if (ids.size >= consultation.notes.size) ids.removeAt(0)
            var latest: Consultation? = null
            var ok = 0
            var failed = 0
            for (nid in ids) {
                try {
                    latest = svc.deleteNote(consultation.id, nid)
                    ok++
                } catch (e: kotlinx.coroutines.CancellationException) {
                    throw e
                } catch (e: Throwable) {
                    failed++
                }
            }
            latest?.let(onDone)
            if (failed == 0) {
                toasts.success(if (ok == 1) "Registro excluído." else "$ok registros excluídos.")
            } else {
                toasts.error("$ok de ${ids.size} registros excluídos. $failed não ${if (failed == 1) "pôde ser excluído" else "puderam ser excluídos"}.")
            }
            dismiss()
        } finally {
            running = false
        }
    }

    OrvyaScreen(
        title = "Excluir registros",
        // Fixo embaixo; a confirmação vem antes de excluir.
        bottomBar = {
            BottomAction(
                "Excluir registros", enabled = selected.isNotEmpty(), loading = running, destructive = true,
                testTag = "consultations.registros.excluir",
            ) { confirm = true }
        },
    ) {
        LazyColumn(Modifier.fillMaxSize()) {
            dividedItems(deletable, key = { it.id }) { n ->
                val isOn = n.id in selected
                ListRow(onClick = { selected = if (isOn) selected - n.id else selected + n.id }) {
                    SelectionMark(isOn)
                    Spacer(Modifier.width(12.dp))
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Text(n.occurredAt?.let { BR.dateTime(it, zone) } ?: "", style = Orvya.type.subheadline.w(FontWeight.SemiBold), color = Orvya.colors.ink)
                        Text(n.plainText, style = Orvya.type.footnote, color = Orvya.colors.ink, maxLines = 3, overflow = TextOverflow.Ellipsis)
                    }
                }
            }
        }
    }
    OrvyaDialog(
        visible = confirm,
        onDismiss = { confirm = false },
        title = "Excluir registros?",
        message = "Os registros selecionados serão excluídos. O atendimento precisa manter ao menos um registro; o último será preservado.",
        buttons = listOf(
            DialogButton("Excluir", DialogRole.DESTRUCTIVE) { scope.launch { run() } },
            DialogButton("Cancelar", DialogRole.CANCEL),
        ),
    )
}
