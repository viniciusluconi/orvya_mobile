package net.orvya.feature.contacts

import android.content.Context
import android.net.Uri
import android.provider.ContactsContract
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
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import net.orvya.core.files.FilePreviewOverlay
import net.orvya.core.files.rememberFilePreviewer
import net.orvya.core.nav.AppRoute
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.BottomSecondaryAction
import net.orvya.core.nav.HideTabBar
import net.orvya.core.nav.LocalNavigator
import net.orvya.core.nav.LocalRouter
import net.orvya.core.nav.LocalSheetContext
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
import net.orvya.core.theme.StatusTone
import net.orvya.core.theme.w
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.ConfirmDeleteDialog
import net.orvya.core.ui.DialogButton
import net.orvya.core.ui.DialogRole
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.FilterCard
import net.orvya.core.ui.FilterCardBar
import net.orvya.core.ui.FormPicker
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
import net.orvya.core.ui.RefreshBox
import net.orvya.core.ui.SelectionMark
import net.orvya.core.ui.StateMessageView
import net.orvya.core.ui.StatusBadge
import net.orvya.core.ui.TextLinkButton
import net.orvya.core.ui.sfIcon
import net.orvya.feature.contacts.data.Contact
import net.orvya.feature.contacts.data.ContactBatchAction
import net.orvya.feature.contacts.data.ContactEmail
import net.orvya.feature.contacts.data.ContactFilters
import net.orvya.feature.contacts.data.ContactInput
import net.orvya.feature.contacts.data.ContactLabels
import net.orvya.feature.contacts.data.ContactPhone
import net.orvya.feature.contacts.data.ContactsService

/** Ids enviados à mesclagem (folha por item). */
internal data class ContactsMergeRequest(val ids: List<String>, val stamp: Long = System.nanoTime())

/**
 * Lista de contatos (`/app/contacts`) no padrão do Astrea: cartões do perfil logo abaixo do topo, linhas com o nome e os
 * dados em cinza; pesquisa pela lupa do cabeçalho, filtros, seleção com lote, mesclagem, importação e exportação.
 */
@Composable
internal fun ContactsListScreen() {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val router = LocalRouter.current
    val navigator = LocalNavigator.current
    val inSheet = LocalSheetContext.current != null
    val openRoute = rememberRouteOpener()
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val previewer = rememberFilePreviewer()
    val service = remember(session.client) { ContactsService(session.client) }
    val readOnly = session.contactsReadOnly

    var filters by remember { mutableStateOf(ContactFilters()) }
    var totalAll by remember { mutableStateOf<Int?>(null) }
    var selecting by remember { mutableStateOf(false) }
    var selection by remember { mutableStateOf(setOf<String>()) }
    var showFilters by remember { mutableStateOf(false) }
    var showForm by remember { mutableStateOf(false) }
    var prefill by remember { mutableStateOf<ContactInput?>(null) }
    var editing by remember { mutableStateOf<Contact?>(null) }
    var showImport by remember { mutableStateOf(false) }
    var mergeRequest by remember { mutableStateOf<ContactsMergeRequest?>(null) }
    var deleting by remember { mutableStateOf<Contact?>(null) }
    var confirmBatchDelete by remember { mutableStateOf(false) }
    var batchRunning by remember { mutableStateOf(false) }
    var selectingAll by remember { mutableStateOf(false) }

    val loader = rememberPagedLoader<Contact>(autoLoad = false, key = { it.id }) { cursor ->
        val page = service.list(filters, cursor, limit = 50)
        totalAll = page.totalAll
        page.page
    }
    LaunchedEffect(filters) {
        if (loader.loadedOnce) delay(350)
        selection = emptySet()
        loader.reload()
    }
    // Volta do detalhe (edição ou exclusão): relê a lista, como a invalidação do web.
    OnReturn { if (loader.loadedOnce) loader.reload() }
    HideTabBar(selecting)

    fun endSelection() {
        selecting = false
        selection = emptySet()
    }

    fun openNotifications(c: Contact) {
        // "Notificações" do menu da linha: abre o contato direto na aba Notificações, como o botão da lista do web.
        if (inSheet) navigator.push { ContactDetailScreen(c.id, ContactDetailTab.NOTIFICATIONS) } else router.push(AppRoute.Contact(c.id))
    }

    suspend fun delete(c: Contact) {
        deleting = null
        try {
            service.delete(c.id)
            loader.remove(c.id)
            toasts.success("O contato foi excluído.")
        } catch (e: Throwable) {
            if (e is kotlinx.coroutines.CancellationException) throw e
            toasts.error(e)
        }
    }

    suspend fun selectAll() {
        selectingAll = true
        try {
            selection = service.allIds(filters).toSet()
        } catch (e: Throwable) {
            if (e is kotlinx.coroutines.CancellationException) throw e
            toasts.error(e)
        } finally {
            selectingAll = false
        }
    }

    suspend fun runBatch(action: ContactBatchAction) {
        if (selection.isEmpty() || batchRunning) return
        batchRunning = true
        val ids = selection.toList()
        try {
            val result = service.batchAll(ids, action)
            selection = result.failed.map { it.id }.toSet()
            if (selection.isEmpty()) selecting = false
            loader.reload()
            val done = if (action == ContactBatchAction.DELETE) BatchWords("excluído", "excluídos", "excluído") else BatchWords("atualizado", "atualizados", "alterado")
            ContactsBatchMessage.show(result.updated.size, result.failed.size, ids.size, ContactsPlural::contacts, done, result.failed.firstOrNull()?.message, toasts)
        } catch (e: Throwable) {
            if (e is kotlinx.coroutines.CancellationException) throw e
            toasts.error(e)
        } finally {
            batchRunning = false
        }
    }

    val countText = if (selecting) {
        if (selection.isEmpty()) "Toque para selecionar"
        else "${ContactsPlural.contacts(selection.size)} ${if (selection.size == 1) "selecionado" else "selecionados"} de ${loader.total ?: loader.items.size}"
    } else {
        ContactsPlural.contacts(loader.total ?: loader.items.size)
    }

    OrvyaScreen(
        title = "Contatos",
        search = ScreenSearch(filters.q, { filters = filters.copy(q = it) }, "Buscar contatos"),
        actions = {
            if (selecting) {
                TopBarTextButton("OK", Modifier.testTag("contacts.selecaoFim")) { endSelection() }
            } else {
                // Só ícones, como a cápsula do Astrea no iPhone.
                TopBarIconButton(OrvyaIcon.filter, "Filtros", Modifier.testTag("contacts.filtros")) { showFilters = true }
                TopBarMenuButton(
                    "plus", "Adicionar",
                    buildList {
                        if (!readOnly) {
                            add(MenuItem("Adicionar contato", icon = "person.badge.plus", testTag = "contacts.novo") { prefill = null; showForm = true })
                            add(MenuItem("Importar planilha", icon = "square.and.arrow.down", testTag = "contacts.importar") { showImport = true })
                        }
                        add(MenuItem("Exportar planilha", icon = "tablecells", testTag = "contacts.exportar") {
                            scope.launch { previewer.open { service.export(filters) } }
                        })
                        if (!readOnly && loader.items.isNotEmpty()) {
                            add(MenuItem("Selecionar", icon = OrvyaIcon.select, dividerBefore = true, testTag = "contacts.selecionar") { selecting = true })
                        }
                    },
                    Modifier.testTag("contacts.menu"),
                )
            }
        },
        bottomBar = if (selecting) ({
            BottomSecondaryAction(
                if (selectingAll) "Selecionando…" else "Todos os resultados",
                enabled = !(selectingAll || batchRunning),
                testTag = "contacts.selecionarTodos",
            ) { scope.launch { selectAll() } }
            val n = selection.size
            MenuButton(
                listOf(
                    MenuItem("Definir como clientes", icon = "person.crop.circle.badge.checkmark") { scope.launch { runBatch(ContactBatchAction.SET_CLIENT) } },
                    MenuItem("Definir como contatos", icon = "person.crop.circle") { scope.launch { runBatch(ContactBatchAction.SET_CONTACT) } },
                    MenuItem(
                        when {
                            n > 10 -> "Mesclar contatos (no máximo 10)"
                            n < 2 -> "Mesclar contatos (ao menos 2)"
                            else -> "Mesclar contatos"
                        },
                        icon = "arrow.triangle.merge",
                        enabled = n in 2..10,
                        dividerBefore = true,
                    ) { mergeRequest = ContactsMergeRequest(selection.toList()) },
                    MenuItem("Excluir selecionados", icon = OrvyaIcon.delete, destructive = true, dividerBefore = true) { confirmBatchDelete = true },
                ),
                Modifier.weight(1f).testTag("contacts.acoesLote"),
            ) { open ->
                PillButton(
                    if (batchRunning) "Processando…" else "Ações ($n)",
                    enabled = n > 0 && !batchRunning && !readOnly,
                    onClick = open,
                )
            }
        }) else null,
    ) {
        when {
            !loader.loadedOnce && loader.isLoading -> LoadingStateView()
            loader.error != null && loader.items.isEmpty() -> ErrorStateView(loader.error!!) { loader.reload() }
            loader.loadedOnce && loader.items.isEmpty() && !filters.isFiltering && (totalAll ?: 0) == 0 -> RefreshBox({ loader.reload() }) {
                StateMessageView(
                    "Organize seus clientes e contatos",
                    "Cadastre clientes, partes contrárias e parceiros.",
                    "person.2",
                    Modifier.testTag("state.empty"),
                ) {
                    if (!readOnly) {
                        Column(Modifier.widthIn(max = 280.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                            PillButton("Adicionar contato") { prefill = null; showForm = true }
                            PillButton("Importar planilha", kind = PillKind.SECONDARY) { showImport = true }
                        }
                    }
                }
            }
            else -> PagedList(
                loader,
                key = { it.id },
                modifier = Modifier.testTag("contacts.lista"),
                emptyTitle = "Nenhum contato encontrado",
                emptyIcon = "magnifyingglass",
                header = {
                    if (!selecting) {
                        item(key = "cards") {
                            // Cartões do perfil, logo abaixo do topo. Somem durante a seleção, como o botão de filtros.
                            FilterCardBar {
                                ContactsProfileCard.entries.forEach { card ->
                                    FilterCard(
                                        card.title, card.icon, selected = filters.isClient == card.filter,
                                        modifier = Modifier.testTag("contacts.perfil.${card.identifier}"),
                                    ) { filters = filters.copy(isClient = card.filter) }
                                }
                            }
                        }
                    }
                    if (filters.isFiltering || selecting) {
                        item(key = "count") {
                            Row(
                                Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 4.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Text(countText, style = Orvya.type.footnote, color = Orvya.colors.graphite, modifier = Modifier.weight(1f))
                                if (filters.isFiltering) {
                                    TextLinkButton("Limpar filtros", Modifier.testTag("contacts.limparFiltros"), style = Orvya.type.footnote) {
                                        filters = ContactFilters()
                                    }
                                }
                            }
                        }
                    }
                },
            ) { c ->
                val selected = c.id in selection
                ListRow(
                    modifier = Modifier.testTag("contacts.row.${c.id}"),
                    onClick = {
                        if (selecting) selection = if (selected) selection - c.id else selection + c.id
                        else openRoute(AppRoute.Contact(c.id))
                    },
                    actions = if (selecting) emptyList() else buildList {
                        if (!readOnly && c.canEdit == true) add(MenuItem("Editar", icon = OrvyaIcon.edit) { editing = c })
                        val n = c.notificationsCount ?: 0
                        add(MenuItem(if (n > 0) "Notificações ($n)" else "Notificações", icon = "bell") { openNotifications(c) })
                        if (!readOnly && c.canDelete == true) add(MenuItem("Excluir", icon = OrvyaIcon.delete, destructive = true) { deleting = c })
                    },
                ) {
                    if (selecting) {
                        SelectionMark(selected)
                        Spacer(Modifier.width(12.dp))
                    }
                    ContactListRow(c, Modifier.weight(1f))
                }
            }
        }
        FilePreviewOverlay(previewer)
    }

    OrvyaSheet(visible = showFilters, onDismiss = { showFilters = false }) {
        ContactsFiltersSheet(filters) { filters = it }
    }
    ContactFormSheet(
        visible = showForm,
        onDismiss = { showForm = false },
        contactId = null,
        prefill = prefill,
    ) { saved ->
        scope.launch { loader.reload() }
        router.push(AppRoute.Contact(saved.id))
    }
    ContactFormSheet(visible = editing != null, onDismiss = { editing = null }, contactId = editing?.id) {
        scope.launch { loader.reload() }
    }
    OrvyaSheet(visible = showImport, onDismiss = {
        showImport = false
        scope.launch { loader.reload() }
    }) {
        ContactImportView(onClose = {
            showImport = false
            scope.launch { loader.reload() }
        })
    }
    OrvyaSheet(item = mergeRequest, onDismiss = { mergeRequest = null }) { request ->
        ContactMergeView(request.ids) { keptId ->
            mergeRequest = null
            endSelection()
            scope.launch { loader.reload() }
            router.push(AppRoute.Contact(keptId))
        }
    }
    ConfirmDeleteDialog(
        visible = deleting != null,
        onDismiss = { deleting = null },
        title = "Excluir contato",
        message = deleting?.let { "Confirma a exclusão do contato ${it.name}?" },
    ) { deleting?.let { c -> scope.launch { delete(c) } } }
    OrvyaDialog(
        visible = confirmBatchDelete,
        onDismiss = { confirmBatchDelete = false },
        title = "Excluir ${ContactsPlural.contacts(selection.size)}?",
        message = "Contatos vinculados a processos ativos não serão excluídos e continuarão selecionados.",
        buttons = listOf(
            DialogButton("Excluir", DialogRole.DESTRUCTIVE) { scope.launch { runBatch(ContactBatchAction.DELETE) } },
            DialogButton("Cancelar", DialogRole.CANCEL),
        ),
    )
}

/**
 * Linha da lista no padrão do Astrea: o nome em peso médio (com o selo de cliente) e, em cinza embaixo, o apelido, o
 * primeiro telefone e o primeiro e-mail; o sino azul quando o contato recebe notificações.
 */
@Composable
internal fun ContactListRow(contact: Contact, modifier: Modifier = Modifier) {
    Row(modifier.fillMaxWidth(), verticalAlignment = Alignment.Top) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    contact.name,
                    style = Orvya.type.body.w(FontWeight.Medium),
                    color = Orvya.colors.ink,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false),
                )
                if (contact.isClient) {
                    Spacer(Modifier.width(6.dp))
                    StatusBadge("Cliente", StatusTone.INFO)
                }
            }
            contact.nickname?.takeIf { it.isNotEmpty() }?.let { RowDetail(it) }
            contact.phones.firstOrNull()?.let { RowDetail(it.label) }
            contact.emails.firstOrNull()?.address?.takeIf { it.isNotEmpty() }?.let { RowDetail(it) }
        }
        if ((contact.notificationsCount ?: 0) > 0) {
            Spacer(Modifier.width(12.dp))
            Icon(
                sfIcon("bell.fill"),
                contentDescription = null,
                tint = Orvya.colors.brandPrimary,
                modifier = Modifier.padding(top = 3.dp).size(16.dp).semantics { contentDescription = "Com notificação" },
            )
        }
    }
}

@Composable
private fun RowDetail(text: String) {
    Text(text, style = Orvya.type.subheadline, color = Orvya.colors.graphite, maxLines = 1, overflow = TextOverflow.Ellipsis)
}

/** Cartões do perfil no alto da lista (o filtro "Tipo" do web: Todos, Cliente e Contato). */
private enum class ContactsProfileCard(val title: String, val icon: String, val identifier: String, val filter: ContactFilters.ClientFilter) {
    ALL("Todos", "person.2", "todos", ContactFilters.ClientFilter.ALL),
    CLIENTS("Clientes", "person.crop.circle.badge.checkmark", "clientes", ContactFilters.ClientFilter.CLIENT),
    CONTACTS("Contatos", "person.crop.circle", "contatos", ContactFilters.ClientFilter.CONTACT),
}

/** Filtros da lista (Tipo, Notificações, Tipo de notificação), aplicados juntos. */
@Composable
private fun ContactsFiltersSheet(filters: ContactFilters, onApply: (ContactFilters) -> Unit) {
    val dismiss = rememberDismiss()
    var draft by remember { mutableStateOf(filters) }
    OrvyaScreen(
        title = "Filtros dos contatos",
        // "Limpar" e "Aplicar filtros" fixos embaixo, lado a lado.
        bottomBar = {
            BottomSecondaryAction("Limpar", testTag = "contacts.filtros.limpar") { draft = ContactFilters() }
            BottomAction("Aplicar filtros", testTag = "contacts.filtros.aplicar") {
                // A pesquisa fica na lista; a folha cuida só dos filtros que mostra.
                onApply(draft.copy(q = filters.q))
                dismiss()
            }
        },
    ) {
        OrvyaForm {
            FormPicker(
                "Tipo",
                listOf(
                    ChoiceOption(ContactFilters.ClientFilter.ALL, "Todos"),
                    ChoiceOption(ContactFilters.ClientFilter.CLIENT, "Cliente"),
                    ChoiceOption(ContactFilters.ClientFilter.CONTACT, "Contato"),
                ),
                draft.isClient,
                { draft = draft.copy(isClient = it) },
            )
            FormPicker(
                "Notificações",
                listOf(
                    ChoiceOption(ContactFilters.NotificationFilter.ALL, "Todos"),
                    ChoiceOption(ContactFilters.NotificationFilter.WITH, "Com notificação"),
                    ChoiceOption(ContactFilters.NotificationFilter.WITHOUT, "Sem notificação"),
                ),
                draft.notifications,
                { draft = draft.copy(notifications = it) },
            )
            FormPicker(
                "Tipo de notificação",
                listOf(ChoiceOption("", "Todas")) + options(ContactLabels.notificationTypes),
                draft.notificationType,
                { draft = draft.copy(notificationType = it) },
            )
        }
    }
}

