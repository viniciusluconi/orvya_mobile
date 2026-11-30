package net.orvya.feature.contacts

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
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import java.time.ZoneId
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import net.orvya.core.nav.AppRoute
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.BottomSecondaryAction
import net.orvya.core.nav.HideTabBar
import net.orvya.core.nav.LocalRouter
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.nav.ScreenSearch
import net.orvya.core.nav.TopBarIconButton
import net.orvya.core.nav.TopBarMenuButton
import net.orvya.core.nav.TopBarTextButton
import net.orvya.core.nav.rememberDismiss
import net.orvya.core.nav.rememberRouteOpener
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.state.rememberPagedLoader
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.w
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.DialogButton
import net.orvya.core.ui.DialogRole
import net.orvya.core.ui.EntityPicker
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.FormDateField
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
import net.orvya.core.ui.SegmentedControl
import net.orvya.core.ui.SelectionMark
import net.orvya.core.ui.StateMessageView
import net.orvya.core.ui.TextLinkButton
import net.orvya.core.ui.sfIcon
import net.orvya.feature.contacts.data.Consultation
import net.orvya.feature.contacts.data.ConsultationFilters
import net.orvya.feature.contacts.data.ConsultationsService
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.SaoPaulo
import net.orvya.kit.SuggestOption
import net.orvya.kit.SuggestType

private enum class ConsultationBatch { CLOSE, REOPEN, DELETE }

/** Lista de atendimentos (`/app/consultations`): busca, situação, período, cliente e ações em lote. */
@Composable
internal fun ConsultationsListScreen() {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val router = LocalRouter.current
    val openRoute = rememberRouteOpener()
    val scope = rememberCoroutineScope()
    val service = remember(session.client) { ConsultationsService(session.client) }
    val readOnly = session.contactsReadOnly
    val zone = session.me?.timeZone ?: SaoPaulo

    var filters by remember { mutableStateOf(ConsultationFilters()) }
    var clientFilter by remember { mutableStateOf<SuggestOption?>(null) }
    var grandTotal by remember { mutableStateOf<Int?>(null) }
    var selecting by remember { mutableStateOf(false) }
    var selection by remember { mutableStateOf(setOf<String>()) }
    var showFilters by remember { mutableStateOf(false) }
    var showForm by remember { mutableStateOf(false) }
    var confirmDelete by remember { mutableStateOf(false) }
    var batchRunning by remember { mutableStateOf(false) }

    val loader = rememberPagedLoader<Consultation>(autoLoad = false, key = { it.id }) { cursor ->
        val page = service.list(filters, cursor)
        grandTotal = page.grandTotal
        page.page
    }
    LaunchedEffect(filters) {
        if (loader.loadedOnce) delay(350)
        selection = emptySet()
        loader.reload()
    }
    OnReturn { if (loader.loadedOnce) loader.reload() }
    HideTabBar(selecting)

    suspend fun toggle(c: Consultation) {
        try {
            val updated = if (c.isActive) service.close(c.id) else service.reopen(c.id)
            toasts.success(if (updated.isActive) "O atendimento foi reaberto." else "O atendimento foi encerrado.")
            loader.reload()
        } catch (e: Throwable) {
            if (e is kotlinx.coroutines.CancellationException) throw e
            toasts.error(e)
        }
    }

    /** O backend não tem lote para atendimentos: um pedido por item, só nos que a permissão e a situação permitem. */
    suspend fun runBatch(action: ConsultationBatch) {
        if (batchRunning) return
        batchRunning = true
        try {
            val chosen = loader.items.filter { it.id in selection }
            val eligible = chosen.filter { c ->
                when (action) {
                    ConsultationBatch.CLOSE -> c.permissions.canEdit && c.isActive
                    ConsultationBatch.REOPEN -> c.permissions.canEdit && !c.isActive
                    ConsultationBatch.DELETE -> c.permissions.canDelete
                }
            }
            val ok = mutableListOf<String>()
            val failed = mutableListOf<String>()
            var firstError: String? = null
            for (c in eligible) {
                try {
                    when (action) {
                        ConsultationBatch.CLOSE -> service.close(c.id)
                        ConsultationBatch.REOPEN -> service.reopen(c.id)
                        ConsultationBatch.DELETE -> service.delete(c.id)
                    }
                    ok += c.id
                } catch (e: kotlinx.coroutines.CancellationException) {
                    throw e
                } catch (e: Throwable) {
                    failed += c.id
                    if (firstError == null) firstError = (e as? ApiError)?.userMessage
                }
            }
            val skipped = chosen.size - eligible.size
            selection = failed.toSet()
            if (selection.isEmpty()) selecting = false
            loader.reload()
            val done = when (action) {
                ConsultationBatch.CLOSE -> BatchWords("encerrado", "encerrados", "encerrado")
                ConsultationBatch.REOPEN -> BatchWords("reaberto", "reabertos", "reaberto")
                ConsultationBatch.DELETE -> BatchWords("excluído", "excluídos", "excluído")
            }
            ContactsBatchMessage.show(
                ok.size, failed.size + skipped, chosen.size, ContactsPlural::consultations, done,
                firstError ?: (if (skipped > 0) "Alguns não se aplicam à ação ou à sua permissão." else null), toasts,
            )
        } finally {
            batchRunning = false
        }
    }

    OrvyaScreen(
        title = "Atendimentos",
        search = ScreenSearch(filters.q, { filters = filters.copy(q = it) }, "Buscar atendimentos"),
        actions = {
            if (selecting) {
                TopBarTextButton("OK") {
                    selecting = false
                    selection = emptySet()
                }
            } else {
                TopBarIconButton(OrvyaIcon.filter, "Filtros", Modifier.testTag("consultations.filtros")) { showFilters = true }
                if (!readOnly) {
                    TopBarMenuButton(
                        "plus", "Adicionar",
                        buildList {
                            add(MenuItem("Adicionar atendimento", icon = "plus", testTag = "consultations.novo") { showForm = true })
                            if (loader.items.isNotEmpty()) add(MenuItem("Selecionar", icon = OrvyaIcon.select) { selecting = true })
                        },
                        Modifier.testTag("consultations.menu"),
                    )
                }
            }
        },
        bottomBar = if (selecting) ({
            MenuButton(
                listOf(
                    MenuItem("Encerrar atendimentos", icon = OrvyaIcon.complete) { scope.launch { runBatch(ConsultationBatch.CLOSE) } },
                    MenuItem("Reabrir atendimentos", icon = OrvyaIcon.reopen) { scope.launch { runBatch(ConsultationBatch.REOPEN) } },
                    MenuItem("Excluir atendimentos", icon = OrvyaIcon.delete, destructive = true, dividerBefore = true) { confirmDelete = true },
                ),
                Modifier.weight(1f),
            ) { open ->
                PillButton(if (batchRunning) "Processando…" else "Ações (${selection.size})", enabled = selection.isNotEmpty() && !batchRunning, onClick = open)
            }
        }) else null,
    ) {
        when {
            !loader.loadedOnce && loader.isLoading -> LoadingStateView()
            loader.error != null && loader.items.isEmpty() -> ErrorStateView(loader.error!!) { loader.reload() }
            loader.loadedOnce && loader.items.isEmpty() && !filters.isFiltering && (grandTotal ?: 0) == 0 -> StateMessageView(
                "Agilize e organize seus atendimentos",
                "Registre as conversas com clientes e vincule documentos e atividades.",
                "bubble.left.and.text.bubble.right",
                Modifier.testTag("state.empty"),
            ) {
                if (!readOnly) PillButton("Adicionar atendimento", Modifier.widthIn(max = 280.dp)) { showForm = true }
            }
            else -> PagedList(
                loader,
                key = { it.id },
                modifier = Modifier.testTag("consultations.lista"),
                emptyTitle = "Nenhum atendimento encontrado",
                emptyIcon = "magnifyingglass",
                header = {
                    item(key = "count") {
                        Row(Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                            Text(
                                if (selecting && selection.isNotEmpty()) {
                                    "${ContactsPlural.consultations(selection.size)} ${if (selection.size == 1) "selecionado" else "selecionados"}"
                                } else {
                                    "${loader.total ?: loader.items.size} de ${grandTotal ?: 0} atendimentos"
                                },
                                style = Orvya.type.footnote, color = Orvya.colors.graphite, modifier = Modifier.weight(1f),
                            )
                            if (filters.isFiltering) {
                                TextLinkButton("Limpar filtros", style = Orvya.type.footnote) {
                                    filters = ConsultationFilters()
                                    clientFilter = null
                                }
                            }
                        }
                    }
                },
            ) { c ->
                val selected = c.id in selection
                ListRow(
                    onClick = {
                        if (selecting) selection = if (selected) selection - c.id else selection + c.id
                        else openRoute(AppRoute.Consultation(c.id))
                    },
                    actions = if (selecting || readOnly || !c.permissions.canEdit) emptyList() else listOf(
                        MenuItem(if (c.isActive) "Encerrar" else "Reabrir", icon = if (c.isActive) OrvyaIcon.complete else OrvyaIcon.reopen) {
                            scope.launch { toggle(c) }
                        },
                    ),
                ) {
                    if (selecting) {
                        SelectionMark(selected)
                        Spacer(Modifier.width(12.dp))
                    }
                    ConsultationRow(c, zone, Modifier.weight(1f))
                }
            }
        }
    }

    OrvyaSheet(visible = showFilters, onDismiss = { showFilters = false }) {
        ConsultationsFiltersSheet(filters, clientFilter) { f, c ->
            filters = f
            clientFilter = c
        }
    }
    OrvyaSheet(visible = showForm, onDismiss = { showForm = false }) {
        ConsultationFormSheet { saved ->
            scope.launch { loader.reload() }
            router.push(AppRoute.Consultation(saved.id))
        }
    }
    OrvyaDialog(
        visible = confirmDelete,
        onDismiss = { confirmDelete = false },
        title = "Excluir atendimentos?",
        message = "Os atendimentos selecionados que você pode excluir serão excluídos com os registros.",
        buttons = listOf(
            DialogButton("Excluir", DialogRole.DESTRUCTIVE) { scope.launch { runBatch(ConsultationBatch.DELETE) } },
            DialogButton("Cancelar", DialogRole.CANCEL),
        ),
    )
}

/** Linha: assunto, situação e processo, clientes, último registro e responsável. */
@Composable
internal fun ConsultationRow(consultation: Consultation, zone: ZoneId, modifier: Modifier = Modifier) {
    val c = consultation
    Column(modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(c.subject, style = Orvya.type.body.w(FontWeight.SemiBold), color = Orvya.colors.ink, maxLines = 2, overflow = TextOverflow.Ellipsis)
        Text(
            listOfNotNull(if (c.isActive) "Ativo" else "Encerrado em ${BR.date(c.closedAt, zone)}", c.matter?.title).joinToString(" · "),
            style = Orvya.type.caption,
            color = if (c.isActive) Orvya.colors.statusSuccess else Orvya.colors.graphite,
        )
        if (c.clients.isNotEmpty()) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(sfIcon("person"), contentDescription = null, tint = Orvya.colors.graphite, modifier = Modifier.size(14.dp))
                Spacer(Modifier.width(4.dp))
                Text(c.clientNames, style = Orvya.type.caption, color = Orvya.colors.graphite, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
        }
        Row {
            c.lastNoteAt?.let { Text("Último registro ${BR.relative(it)}", style = Orvya.type.caption, color = Orvya.colors.graphite) }
            Spacer(Modifier.weight(1f))
            c.responsibleName?.let { Text(it, style = Orvya.type.caption, color = Orvya.colors.graphite) }
        }
    }
}

@Composable
private fun ConsultationsFiltersSheet(
    filters: ConsultationFilters,
    client: SuggestOption?,
    onApply: (ConsultationFilters, SuggestOption?) -> Unit,
) {
    val dismiss = rememberDismiss()
    var draft by remember { mutableStateOf(filters) }
    var draftClient by remember { mutableStateOf(client) }
    // "De" depois de "Até": o "Aplicar filtros" fica desabilitado e o aviso explica por quê.
    val invalidRange = draft.from != null && draft.to != null && draft.from!! > draft.to!!

    OrvyaScreen(
        title = "Filtros dos atendimentos",
        // "Limpar" e "Aplicar filtros" fixos embaixo, lado a lado.
        bottomBar = {
            BottomSecondaryAction("Limpar", testTag = "consultations.filtros.limpar") {
                draft = ConsultationFilters()
                draftClient = null
            }
            BottomAction("Aplicar filtros", enabled = !invalidRange, testTag = "consultations.filtros.aplicar") {
                onApply(draft.copy(q = filters.q, clientId = draftClient?.id), draftClient)
                dismiss()
            }
        },
    ) {
        OrvyaForm {
            SegmentedControl(
                listOf(
                    ChoiceOption(ConsultationFilters.Status.ACTIVE, "Ativos"),
                    ChoiceOption(ConsultationFilters.Status.CLOSED, "Encerrados"),
                    ChoiceOption(ConsultationFilters.Status.ALL, "Todos"),
                ),
                draft.status, { draft = draft.copy(status = it) },
                Modifier.padding(start = OrvyaLayout.margin, end = OrvyaLayout.margin, top = 16.dp),
            )
            FormSection("Criados", footer = if (invalidRange) "A data inicial precisa ser anterior à final." else null) {
                FormDateField("De", draft.from, { draft = draft.copy(from = it) }, placeholder = "Adicionar", allowsClear = true)
                FormDateField("Até", draft.to, { draft = draft.copy(to = it) }, placeholder = "Adicionar", allowsClear = true)
            }
            FormSection("Cliente") {
                EntityPicker("Cliente", SuggestType.CONTACT, draftClient, { draftClient = it }, placeholder = "Todos os clientes")
            }
        }
    }
}
