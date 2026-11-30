package net.orvya.feature.matters

import androidx.compose.foundation.background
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
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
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
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import net.orvya.core.files.copyToClipboard
import net.orvya.core.nav.AppRoute
import net.orvya.core.nav.RouteLink
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.theme.monospacedDigits
import net.orvya.core.theme.w
import net.orvya.core.ui.ActionIconButton
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.ConfirmDeleteDialog
import net.orvya.core.ui.EmptyStateView
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.FormPicker
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.OrvyaIcon
import net.orvya.core.ui.RefreshBox
import net.orvya.core.ui.RowDivider
import net.orvya.core.ui.StatusBadge
import net.orvya.core.ui.sfIcon
import net.orvya.feature.matters.data.MatterActivityLabels
import net.orvya.feature.matters.data.MatterDetail
import net.orvya.feature.matters.data.MatterHTML
import net.orvya.feature.matters.data.MatterMovement
import net.orvya.feature.matters.data.MattersService
import net.orvya.kit.ActivityType
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.canCreateActivity

/** Andamentos do processo com filtro de instância, realce do andamento aberto pela notificação (`movementId`) e ações. */
@Composable
internal fun MatterMovementsTab(
    matter: MatterDetail,
    focusId: String?,
    refreshToken: Int,
    open: (MatterSheet) -> Unit,
    onChanged: suspend () -> Unit,
) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val scope = rememberCoroutineScope()
    val svc = remember(session.client) { MattersService(session.client) }
    val listState = rememberLazyListState()

    var instanceId by remember { mutableStateOf("") }
    var items by remember { mutableStateOf<List<MatterMovement>>(emptyList()) }
    var total by remember { mutableStateOf<Int?>(null) }
    var cursor by remember { mutableStateOf<String?>(null) }
    var loading by remember { mutableStateOf(false) }
    var loadingMore by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<Throwable?>(null) }
    var highlighted by remember { mutableStateOf<String?>(null) }
    var pendingFocus by remember { mutableStateOf<String?>(null) }
    var started by remember { mutableStateOf(false) }
    val instance = instanceId.ifEmpty { null }

    /** Primeira página; com andamento a realçar, carrega até a posição dele (`/position`). */
    suspend fun reload() {
        loading = true
        try {
            var limit = 30
            val focus = pendingFocus
            if (focus != null) {
                try {
                    val position = svc.movementPosition(matter.id, focus, instanceId = instance)
                    limit = minOf(200, maxOf(30, position + 10))
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Throwable) {
                    toasts.error(e)
                    pendingFocus = null
                }
            }
            val page = svc.movements(matter.id, limit = limit, instanceId = instance)
            var list = page.items
            var next = page.nextCursor
            total = page.total
            error = null
            val target = pendingFocus
            if (target != null) {
                // Posição além da primeira página grande: continua carregando até achar (limite de segurança).
                var guardCount = 0
                while (list.none { it.id == target } && next != null && guardCount < 20) {
                    val more = svc.movements(matter.id, limit = 200, cursor = next, instanceId = instance)
                    list = list + more.items
                    next = more.nextCursor
                    guardCount += 1
                }
                pendingFocus = null
                items = list
                cursor = next
                if (list.any { it.id == target }) highlighted = target
            } else {
                items = list
                cursor = next
            }
        } catch (e: ApiError.Cancelled) {
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            error = e
        } finally {
            loading = false
        }
    }

    suspend fun loadMoreIfNeeded(mv: MatterMovement) {
        val next = cursor
        if (mv.id != items.lastOrNull()?.id || next == null || loadingMore) return
        loadingMore = true
        try {
            val page = runCatching { svc.movements(matter.id, limit = 30, cursor = next, instanceId = instance) }.getOrNull()
            if (page != null) {
                val known = items.map { it.id }.toHashSet()
                items = items + page.items.filter { it.id !in known }
                cursor = page.nextCursor
            }
        } finally {
            loadingMore = false
        }
    }

    suspend fun changed() {
        reload()
        onChanged()
    }

    LaunchedEffect(instanceId, refreshToken) {
        if (!started) {
            started = true
            pendingFocus = focusId
        }
        reload()
    }

    // Andamento aberto por link: rola até ele e tira o realce depois de 3 segundos.
    LaunchedEffect(highlighted) {
        val id = highlighted ?: return@LaunchedEffect
        val index = items.indexOfFirst { it.id == id }
        if (index >= 0) {
            val offset = (if (matter.instances.isNotEmpty()) 1 else 0) + 1
            listState.scrollToItem(index + offset)
        }
        delay(3000)
        if (highlighted == id) highlighted = null
    }

    val headerTitle = total?.takeIf { items.isNotEmpty() }?.let { if (it == 1) "1 andamento" else "${BR.integer(it)} andamentos" } ?: "Andamentos"

    RefreshBox({ reload() }) {
        LazyColumn(Modifier.fillMaxSize().background(Orvya.colors.canvas).testTag("matters.andamentos"), state = listState) {
            if (matter.instances.isNotEmpty()) {
                item(key = "__instance") {
                    FormPicker(
                        "Instância",
                        listOf(ChoiceOption("", "Todas as instâncias"), ChoiceOption("ROOT", "Processo principal")) +
                            matter.instances.map { ChoiceOption(it.id, it.label) },
                        instanceId,
                        { instanceId = it },
                        Modifier.testTag("matters.andamentos.instancia"),
                    )
                }
            }
            item(key = "__header") {
                // Mesmo padrão das abas Atividades e Documentos: total no título e "+" à direita.
                MatterSectionHeader(headerTitle) {
                    if (!session.matterReadOnly) {
                        ActionIconButton("plus", "Adicionar andamento", Modifier.testTag("matters.andamentos.adicionar")) { open(MatterSheet.Movement(null)) }
                    }
                }
            }
            val err = error
            when {
                loading && items.isEmpty() -> item(key = "__loading") { MatterRowSpinner() }
                err != null && items.isEmpty() -> item(key = "__error") { Box(Modifier.fillParentMaxSize()) { ErrorStateView(err) { reload() } } }
                items.isEmpty() -> item(key = "__empty") { Box(Modifier.fillParentMaxSize()) { EmptyStateView("Nenhum andamento", icon = "clock.arrow.circlepath") } }
            }
            itemsIndexed(items, key = { _, mv -> mv.id }) { _, mv ->
                Column {
                    MatterMovementRow(
                        movement = mv,
                        instanceLabel = mv.instanceId?.let { iid -> matter.instances.firstOrNull { it.id == iid }?.label },
                        highlighted = highlighted == mv.id,
                        open = open,
                        onChanged = { scope.launch { changed() } },
                    )
                    RowDivider()
                }
                LaunchedEffect(mv.id) { loadMoreIfNeeded(mv) }
            }
            if (loadingMore) item(key = "__more") { MatterRowSpinner() }
        }
    }
}

/** Um andamento no formato das consultas dos tribunais: data, movimento (nome em destaque + complemento) e "movimentado por". */
@Composable
internal fun MatterMovementRow(
    movement: MatterMovement,
    instanceLabel: String?,
    highlighted: Boolean,
    open: (MatterSheet) -> Unit,
    onChanged: () -> Unit,
) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val c = Orvya.colors
    val zone = session.matterZone
    val readOnly = session.matterReadOnly
    val parsed = remember(movement.contentHtml) { movement.parsed }
    var askDelete by remember { mutableStateOf(false) }

    val day = BR.date(movement.occurredAt, zone)
    val time = BR.time(movement.occurredAt, zone)
    // Data sem horário informado pelo tribunal chega à meia-noite: mostra só o dia.
    val dateText = if (time == "00:00") day else "$day · $time"

    val createKinds = if (readOnly) emptyList() else listOf("DEADLINE", "HEARING", "TASK").filter { t ->
        ActivityType.from(t)?.let { session.member?.canCreateActivity(it) } ?: false
    }
    val actions = buildList {
        createKinds.forEach { kind ->
            add(MenuItem("Criar ${MatterActivityLabels.type(kind).lowercase()}", icon = MatterActivityIcons.symbol(kind)) {
                open(MatterSheet.Activity(kind, movement.id, null))
            })
        }
        if (!readOnly && movement.permissions?.canEdit == true) {
            add(MenuItem("Editar andamento", icon = OrvyaIcon.edit) { open(MatterSheet.Movement(movement)) })
        }
        if (!readOnly && movement.permissions?.canDelete == true) {
            add(MenuItem("Excluir andamento", icon = OrvyaIcon.delete, destructive = true) { askDelete = true })
        }
        add(MenuItem("Copiar texto", icon = OrvyaIcon.copy) {
            copyToClipboard(context, MatterHTML.plainText(movement.contentHtml))
            toasts.success("Texto do andamento copiado.")
        })
    }

    MatterLongPressRow(
        actions,
        Modifier.testTag("matters.andamento.${movement.id}"),
        // O realce do andamento aberto por link fica no fundo da linha.
        background = if (highlighted) c.blue100 else c.canvas,
    ) {
        Column(
            Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 12.dp),
            verticalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            Text(dateText, style = Orvya.type.caption.monospacedDigits(), color = c.graphite)
            if (movement.isManual) {
                MatterExpandableText(MatterHTML.plainText(movement.contentHtml))
            } else {
                if (parsed.title.isNotEmpty()) Text(parsed.title, style = Orvya.type.subheadline.w(FontWeight.SemiBold), color = c.ink)
                if (parsed.body.isNotEmpty()) MatterExpandableText(parsed.body, color = if (parsed.title.isEmpty()) c.ink else c.graphite)
            }
            // Selos e instância numa linha; "movimentado por" na de baixo.
            if (movement.isManual || movement.shareWithClient || instanceLabel != null) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    if (movement.isManual) StatusBadge("Registro manual")
                    if (movement.shareWithClient) StatusBadge("Compartilhado com o cliente", StatusTone.INFO)
                    if (instanceLabel != null) Text(instanceLabel, style = Orvya.type.caption, color = c.graphite, maxLines = 1)
                }
            }
            movement.movedBy?.let { by -> Text("Movimentado por $by", style = Orvya.type.caption, color = c.graphite, maxLines = 1, overflow = TextOverflow.Ellipsis) }
            movement.linkedActivities.orEmpty().forEach { a ->
                RouteLink(AppRoute.Activity(a.id), chevron = false) {
                    Icon(sfIcon("calendar.badge.checkmark"), contentDescription = null, tint = c.brandPrimary, modifier = Modifier.size(14.dp))
                    Spacer(Modifier.width(6.dp))
                    Text(
                        listOfNotNull(a.title, a.startAt?.let { BR.dateTime(it, zone) }, if (a.status != "OPEN") MatterActivityLabels.status(a.status) else null)
                            .joinToString(" · "),
                        style = Orvya.type.caption,
                        color = c.brandPrimary,
                        maxLines = 2,
                        modifier = Modifier.padding(vertical = 4.dp),
                    )
                }
            }
        }
    }

    ConfirmDeleteDialog(askDelete, { askDelete = false }, "Excluir andamento?", "Esta ação não poderá ser desfeita.") {
        scope.launch {
            val svc = MattersService(session.client)
            if (matterPerform(toasts, "O andamento foi excluído.") { svc.deleteMovement(movement.matterId, movement.id) }) onChanged()
        }
    }
}
