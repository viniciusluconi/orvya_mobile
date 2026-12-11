package net.orvya.feature.matters

import net.orvya.core.captain.CaptainTopBarButton
import net.orvya.core.nav.isTabRoot
import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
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
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import net.orvya.core.files.copyToClipboard
import net.orvya.core.nav.AppRoute
import net.orvya.core.nav.LocalRouter
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.nav.RouteLink
import net.orvya.core.nav.ScreenSearch
import net.orvya.core.nav.TopBarIconButton
import net.orvya.core.nav.TopBarMenuButton
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.state.rememberPagedLoader
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.monospacedDigits
import net.orvya.core.theme.w
import net.orvya.core.ui.ConfirmDeleteDialog
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.LoadingStateView
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.OrvyaDropdown
import net.orvya.core.ui.OrvyaIcon
import net.orvya.core.ui.PagedList
import net.orvya.core.ui.PillButton
import net.orvya.core.ui.RefreshBox
import net.orvya.core.ui.StateMessageView
import net.orvya.core.ui.pressDim
import net.orvya.core.ui.sfIcon
import net.orvya.feature.matters.data.MatterCourtText
import net.orvya.feature.matters.data.MatterFilters
import net.orvya.feature.matters.data.MatterLabels
import net.orvya.feature.matters.data.MatterListItem
import net.orvya.feature.matters.data.MatterSort
import net.orvya.feature.matters.data.MattersService
import net.orvya.kit.BR
import net.orvya.kit.canDeleteRecord
import net.orvya.kit.canEditRecord
import net.orvya.kit.nilIfBlank

/** Raiz da aba Processos: lista com busca, filtros e ações por linha (`/app/matters`). */
@Composable
internal fun MattersListScreen() {
    val session = LocalSession.current
    key(session.contextVersion) { MattersListContent() }
}

/** Etiqueta de um filtro em vigor (o toque remove o filtro). */
private data class MatterChip(val id: String, val label: String, val clear: (MatterFilters) -> MatterFilters)

@Composable
private fun MattersListContent() {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val router = LocalRouter.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val service = remember(session.client) { MattersService(session.client) }
    val readOnly = session.matterReadOnly

    var filters by remember { mutableStateOf(MatterFilters.DEFAULT) }
    val sort = MatterSort.LAST_MOVEMENT_DESC
    var query by remember { mutableStateOf("") }
    var search by remember { mutableStateOf("") }
    /** Nomes dos filtros escolhidos por busca (cliente, equipe, responsável), para as etiquetas. */
    var labels by remember { mutableStateOf<Map<String, String>>(emptyMap()) }
    var grandTotal by remember { mutableStateOf<Int?>(null) }
    var showFilters by remember { mutableStateOf(false) }
    var showNewMatter by remember { mutableStateOf(false) }
    var rowDelete by remember { mutableStateOf<MatterListItem?>(null) }

    val effective = filters.copy(q = query.trim().nilIfBlank)
    val loader = rememberPagedLoader(effective, MatterEvents.revision, key = { it.id }) { cursor ->
        val page = service.search(effective, sort, 30, cursor)
        if (cursor == null) grandTotal = page.grandTotal
        page.page
    }

    LaunchedEffect(search) {
        if (search == query) return@LaunchedEffect
        delay(350)
        query = search
    }

    fun canEdit(item: MatterListItem) = session.member?.canEditRecord(item.createdById, item.responsibleId) ?: false
    fun canDelete(item: MatterListItem) = session.member?.canDeleteRecord(item.createdById) ?: false

    fun toggleImportant(item: MatterListItem) {
        scope.launch {
            matterPerform(toasts, if (item.isImportant) "Marca de importante removida." else "Processo marcado como importante.") {
                service.setImportant(item.id, !item.isImportant)
            }
            loader.reload()
        }
    }

    fun toggleStatus(item: MatterListItem) {
        val closing = item.status == "ACTIVE"
        scope.launch {
            matterPerform(toasts, if (closing) "O processo foi encerrado." else "O processo foi ativado.") {
                if (closing) service.close(item.id) else service.reopen(item.id)
            }
            loader.reload()
        }
    }

    fun rowActions(item: MatterListItem): List<MenuItem> {
        val out = mutableListOf<MenuItem>()
        item.cnjNumber?.let { cnj ->
            out += MenuItem("Copiar número do processo", icon = OrvyaIcon.copy) {
                copyToClipboard(context, BR.cnj(cnj))
                toasts.success("Número do processo copiado.")
            }
        }
        if (!readOnly && canEdit(item)) {
            out += MenuItem(
                if (item.isImportant) "Desmarcar como importante" else "Marcar como importante",
                icon = if (item.isImportant) OrvyaIcon.unimportant else OrvyaIcon.important,
            ) { toggleImportant(item) }
            out += MenuItem(
                if (item.status == "ACTIVE") "Encerrar" else "Ativar",
                icon = if (item.status == "ACTIVE") OrvyaIcon.complete else OrvyaIcon.reopen,
            ) { toggleStatus(item) }
        }
        if (!readOnly && canDelete(item)) {
            out += MenuItem("Excluir", icon = OrvyaIcon.delete, destructive = true) { rowDelete = item }
        }
        return out
    }

    // Etiquetas dos filtros em vigor.
    val chips = buildList {
        val f = filters
        if (f.status != "ALL") add(MatterChip("status", "Situação: ${if (f.status == "ACTIVE") "Ativos" else "Encerrados"}") { it.copy(status = "ALL") })
        f.lastMovement?.let { lm ->
            var text = MatterLabels.lastMovementKind(lm.kind)
            if (lm.from != null || lm.to != null) text += " ${lm.from?.let { BR.date(it) } ?: "…"} a ${lm.to?.let { BR.date(it) } ?: "…"}"
            add(MatterChip("lm", text) { it.copy(lastMovement = null) })
        }
        f.responsibleIds.forEach { id ->
            add(MatterChip("r$id", "Responsável ${labels["user:$id"] ?: ""}".trim()) { cur -> cur.copy(responsibleIds = cur.responsibleIds - id) })
        }
        f.clientIds.forEach { id ->
            add(MatterChip("c$id", "Contato ${labels["client:$id"] ?: ""}".trim()) { cur -> cur.copy(clientIds = cur.clientIds - id) })
        }
        f.teamId?.let { team -> add(MatterChip("team", "Equipe ${labels["team:$team"] ?: ""}".trim()) { it.copy(teamId = null) }) }
        if (f.type != "ALL") add(MatterChip("type", MatterLabels.type(f.type)) { it.copy(type = "ALL") })
        if (f.important == true) add(MatterChip("imp", "Importantes") { it.copy(important = null) })
        f.monitorStatus.forEach { m -> add(MatterChip("m$m", MatterLabels.monitorStatus(m)) { cur -> cur.copy(monitorStatus = cur.monitorStatus - m) }) }
        f.instances.forEach { i -> add(MatterChip("i$i", "Grau ${MatterLabels.instance(i)}") { it.copy(instances = emptyList()) }) }
    }

    OrvyaScreen(
        title = "Processos",
        leading = if (isTabRoot()) ({ CaptainTopBarButton() }) else null,
        search = ScreenSearch(search, { search = it }, "Pesquisar processos"),
        actions = {
            val count = filters.activeCount
            TopBarIconButton(OrvyaIcon.filter, if (count > 0) "Filtros ($count)" else "Filtros", Modifier.testTag("matters.filtros")) { showFilters = true }
            if (!readOnly) {
                val items = buildList {
                    add(MenuItem("Processo", icon = "briefcase", testTag = "matters.novo.processo") { showNewMatter = true })
                    if (session.me?.feature("lawsuitSearch") == true) {
                        add(MenuItem("Busca de processos automática", icon = "magnifyingglass") { router.push(AppRoute.Module("lawsuitSearch")) })
                    }
                }
                TopBarMenuButton("plus", "Adicionar", items, Modifier.testTag("matters.novo"))
            }
        },
    ) {
        when {
            !loader.loadedOnce && loader.isLoading -> LoadingStateView()
            loader.error != null && loader.items.isEmpty() -> ErrorStateView(loader.error!!) { loader.reload() }
            loader.loadedOnce && loader.items.isEmpty() && grandTotal == 0 && !effective.isFiltering -> {
                RefreshBox({ loader.reload() }) {
                    LazyColumn(Modifier.fillMaxSize().background(Orvya.colors.canvas)) {
                        item(key = "__empty") {
                            Box(Modifier.fillParentMaxSize()) {
                                StateMessageView("Nenhum processo", "Busque nos tribunais ou adicione manualmente.", "folder") {
                                    if (!readOnly) {
                                        PillButton(
                                            "Adicionar processo",
                                            modifier = Modifier.widthIn(max = 260.dp).padding(top = 6.dp).testTag("matters.empty.add"),
                                        ) { showNewMatter = true }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            else -> PagedList(
                loader,
                key = { it.id },
                modifier = Modifier.testTag("matters.lista"),
                emptyTitle = "Nenhum processo encontrado",
                emptyIcon = "magnifyingglass",
                header = {
                    if (chips.isNotEmpty()) {
                        item(key = "__chips") {
                            MatterChipsBar(chips.map { it.id to it.label }) { id ->
                                val chip = chips.firstOrNull { it.id == id } ?: return@MatterChipsBar
                                filters = chip.clear(filters)
                            }
                        }
                    }
                    val total = loader.total
                    if (effective.isFiltering && total != null) {
                        item(key = "__count") {
                            Text(
                                "${BR.integer(total)} de ${BR.integer(grandTotal ?: total)} processos",
                                style = Orvya.type.footnote,
                                color = Orvya.colors.graphite,
                                modifier = Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 6.dp).testTag("matters.count"),
                            )
                        }
                    }
                },
            ) { item ->
                val actions = rowActions(item)
                var menu by remember { mutableStateOf(false) }
                Box(Modifier.fillMaxWidth()) {
                    RouteLink(
                        AppRoute.Matter(item.id),
                        modifier = Modifier.testTag("matters.row.${item.id}"),
                        chevron = false,
                        onLongClick = if (actions.isNotEmpty()) ({ menu = true }) else null,
                    ) {
                        MatterListRow(item, Modifier.padding(horizontal = 16.dp, vertical = 14.dp))
                    }
                    Box(Modifier.align(Alignment.TopEnd).padding(end = OrvyaLayout.margin)) {
                        OrvyaDropdown(menu, { menu = false }, actions)
                    }
                }
            }
        }
    }

    OrvyaSheet(visible = showFilters, onDismiss = { showFilters = false }) {
        MatterFiltersSheet(filters, labels) { f, l ->
            filters = f
            labels = l
        }
    }

    OrvyaSheet(visible = showNewMatter, onDismiss = { showNewMatter = false }) {
        MatterFormView(MatterFormMode.Create(MatterFormPrefill())) { saved ->
            showNewMatter = false
            scope.launch { loader.reload() }
            // Fechado o formulário do cadastro, o processo salvo abre em folha sobre as abas.
            router.push(AppRoute.Matter(saved.id))
        }
    }

    ConfirmDeleteDialog(
        visible = rowDelete != null,
        onDismiss = { rowDelete = null },
        title = "Excluir ${rowDelete?.title ?: "processo"}?",
        message = MATTER_DELETE_MESSAGE,
    ) {
        val item = rowDelete ?: return@ConfirmDeleteDialog
        scope.launch {
            if (matterPerform(toasts, "O processo foi excluído.") { service.delete(item.id) }) loader.remove(item.id)
        }
    }
}

/**
 * Etiquetas dos filtros em vigor, em cápsulas cinza névoa (como as da agenda); o toque remove o filtro. A faixa rola de
 * borda a borda da tela, com a margem dentro dela.
 */
@Composable
private fun MatterChipsBar(chips: List<Pair<String, String>>, onRemove: (String) -> Unit) {
    val c = Orvya.colors
    Row(
        Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = OrvyaLayout.margin, vertical = 6.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        chips.forEach { (id, label) ->
            Row(
                Modifier.heightIn(min = 32.dp).clip(CircleShape).background(c.soft)
                    .semantics { contentDescription = "Remover filtro $label" }
                    .pressDim { onRemove(id) }
                    .padding(horizontal = 12.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(label, style = Orvya.type.footnote.w(FontWeight.Medium), color = c.ink, maxLines = 1)
                Spacer(Modifier.width(6.dp))
                Icon(sfIcon("xmark"), contentDescription = null, tint = c.icon, modifier = Modifier.size(11.dp))
            }
        }
    }
}

/**
 * Linha da lista no padrão do Astrea: as partes em seminegrito e, embaixo, em grafite, o número do processo (com o ícone do
 * monitoramento: verde ativo, âmbar com problema), a classe e o juízo; cada linha some quando falta o dado.
 */
@Composable
internal fun MatterListRow(item: MatterListItem, modifier: Modifier = Modifier) {
    val c = Orvya.colors
    val classe = item.actionType ?: if (item.isCase) "Extrajudicial" else null
    val juizo = item.forum?.let { MatterCourtText.format(it.split(" / ")) }
    Column(modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(item.title, style = Orvya.type.body.w(FontWeight.SemiBold), color = c.ink, maxLines = 2, overflow = TextOverflow.Ellipsis)
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(item.displayNumber, style = Orvya.type.subheadline.monospacedDigits(), color = c.graphite, maxLines = 1, overflow = TextOverflow.Ellipsis)
            if (item.isMonitored) MatterMonitorIcon(item.isMonitored, item.monitorStatus)
        }
        if (!classe.isNullOrEmpty()) Text(classe, style = Orvya.type.subheadline, color = c.graphite, maxLines = 1, overflow = TextOverflow.Ellipsis)
        if (!juizo.isNullOrEmpty()) Text(juizo, style = Orvya.type.subheadline, color = c.graphite, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

/** Texto da confirmação de exclusão do processo. */
internal const val MATTER_DELETE_MESSAGE =
    "Esta operação irá excluir o processo, prazos e audiências vinculados e as demais informações dele. Os participantes das atividades serão avisados. Contatos e atendimentos serão mantidos; documentos e processos apensados serão desvinculados. Não é possível desfazer. Não é possível excluir processos com lançamentos financeiros vinculados."
