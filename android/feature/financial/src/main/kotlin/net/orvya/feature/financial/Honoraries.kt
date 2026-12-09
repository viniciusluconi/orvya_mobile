package net.orvya.feature.financial

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import java.time.LocalDate
import java.util.UUID
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import net.orvya.core.files.AttachmentPicker
import net.orvya.core.files.FilePreviewOverlay
import net.orvya.core.files.PickedFile
import net.orvya.core.files.PickedFilesList
import net.orvya.core.files.rememberFilePreviewer
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.HideTabBar
import net.orvya.core.nav.NavIcon
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.PreventSheetDismiss
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.nav.ScreenSearch
import net.orvya.core.nav.TopBarIconButton
import net.orvya.core.nav.TopBarMenuButton
import net.orvya.core.nav.TopBarTextButton
import net.orvya.core.nav.rememberDismiss
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.state.rememberActionRunner
import net.orvya.core.state.rememberLoader
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.theme.monospacedDigits
import net.orvya.core.theme.w
import net.orvya.core.ui.AddFieldButton
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.ConfirmDeleteDialog
import net.orvya.core.ui.DialogButton
import net.orvya.core.ui.DialogRole
import net.orvya.core.ui.EmptyStateView
import net.orvya.core.ui.EntityPicker
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.FormButton
import net.orvya.core.ui.FormDateField
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.FormStepper
import net.orvya.core.ui.FormToggle
import net.orvya.core.ui.ListRow
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.OrvyaDialog
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.OrvyaIcon
import net.orvya.core.ui.PillButton
import net.orvya.core.ui.MenuButton
import net.orvya.core.ui.RefreshBox
import net.orvya.core.ui.RowDivider
import net.orvya.core.ui.SectionHeader
import net.orvya.core.ui.StateMessageView
import net.orvya.core.ui.StatusBadge
import net.orvya.core.ui.TextLinkButton
import net.orvya.core.ui.sfIcon
import net.orvya.feature.financial.data.FinAttachment
import net.orvya.feature.financial.data.FinBillingFilters
import net.orvya.feature.financial.data.FinBillingLinks
import net.orvya.feature.financial.data.FinBillingSummary
import net.orvya.feature.financial.data.FinExpense
import net.orvya.feature.financial.data.FinExpenseCreateInput
import net.orvya.feature.financial.data.FinExpenseRowInput
import net.orvya.feature.financial.data.FinExpenseUpdateInput
import net.orvya.feature.financial.data.FinHonorary
import net.orvya.feature.financial.data.FinHonoraryCreateInput
import net.orvya.feature.financial.data.FinHonoraryRowInput
import net.orvya.feature.financial.data.FinHonoraryUpdateInput
import net.orvya.feature.financial.data.FinRef
import net.orvya.feature.financial.data.FinUpload
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.MemberLookup
import net.orvya.kit.SuggestOption
import net.orvya.kit.SuggestType

/** Honorários e despesas para quem tem `honoraries.access` (com ou sem o financeiro), no plano `billing`. */
@Composable
internal fun HonorariesScreen() {
    val access = rememberFinAccess()
    when {
        !access.honoraries -> OrvyaScreen(title = "Honorários") {
            FinLockedView("Acesso restrito", "Você não tem permissão para acessar honorários e despesas. Solicite ao administrador do escritório.")
        }
        !access.planBilling -> OrvyaScreen(title = "Honorários") {
            FinLockedView("Função fora do plano", "Esta função não está incluída no plano do escritório.")
        }
        else -> FinHonorariesContent(FinChrome("Honorários"))
    }
}

/** Conteúdo de Honorários | Despesas (aba Honorários do Financeiro ou tela própria). */
@Composable
internal fun FinHonorariesContent(chrome: FinChrome) {
    val session = LocalSession.current
    val access = rememberFinAccess()
    val scope = rememberCoroutineScope()
    var tab by rememberSaveable { mutableStateOf("honoraries") }
    var adding by remember { mutableStateOf<FinAddKind?>(null) }
    var reloadToken by remember { mutableIntStateOf(0) }
    val summary = rememberLoader(session.contextVersion) { session.finBilling.summary() }

    fun changed() {
        reloadToken += 1
        scope.launch { summary.load() }
    }

    val inner = FinChrome(chrome.title) {
        chrome.header?.invoke()
        FinSegmented(listOf(ChoiceOption("honoraries", "Honorários"), ChoiceOption("expenses", "Despesas")), tab, "financial.honorarios.aba") { tab = it }
    }
    val addItems = listOf(
        MenuItem("Honorário") { adding = FinAddKind.HONORARY },
        MenuItem("Honorário com % no êxito") { adding = FinAddKind.HONORARY_SUCCESS },
        MenuItem("Despesa") { adding = FinAddKind.BILLING_EXPENSE },
    )
    val addAction: @Composable RowScope.() -> Unit = {
        if (access.canWrite) TopBarMenuButton("plus", "Adicionar", addItems, Modifier.testTag("financial.honorarios.novo"))
    }
    val s = summary.value
    if (s != null && s.isEmpty && reloadToken == 0) {
        FinPage(inner, actions = addAction) {
            StateMessageView(
                "Aprimore sua gestão de honorários",
                "Lance honorários e despesas, acompanhe o que falta faturar e gere faturas para os clientes.", "briefcase",
            ) {
                if (access.canWrite) PillButton("Adicionar honorário", compact = true) { adding = FinAddKind.HONORARY }
            }
        }
    } else if (tab == "honoraries") {
        FinHonorariesList(s, reloadToken, inner, addAction) { changed() }
    } else {
        FinExpensesList(s, reloadToken, inner, addAction) { changed() }
    }
    OrvyaSheet(item = adding, onDismiss = { adding = null }) { kind -> FinAddSheet(kind, null) { changed() } }
}

// MARK: - Honorários

@Composable
private fun FinHonorariesList(
    summary: FinBillingSummary?,
    reloadToken: Int,
    chrome: FinChrome,
    addAction: @Composable RowScope.() -> Unit,
    onChange: () -> Unit,
) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val access = rememberFinAccess()
    val scope = rememberCoroutineScope()
    val list = remember { FinCursorList<FinHonorary, Int> { it.id } }
    var q by remember { mutableStateOf("") }
    val status by remember { mutableStateOf("") }
    var members by remember { mutableStateOf(emptyList<MemberLookup>()) }
    var editing by remember { mutableStateOf<FinHonorary?>(null) }
    var deleting by remember { mutableStateOf<FinHonorary?>(null) }
    var selecting by remember { mutableStateOf(false) }
    var selection by remember { mutableStateOf(emptySet<String>()) }
    var bulkDelete by remember { mutableStateOf(false) }

    suspend fun reload() {
        val svc = session.finBilling
        val f = FinBillingFilters(q = q, status = if (status.isEmpty()) emptyList() else listOf(status))
        list.fetch = { cursor -> svc.honoraries(f, cursor) to null }
        selection = emptySet()
        list.reload()
    }
    LaunchedEffect(q, status, reloadToken) {
        if (q.isNotEmpty()) delay(300)
        reload()
    }
    LaunchedEffect(Unit) { if (members.isEmpty()) members = loadMembers(session) }

    fun name(id: String) = members.firstOrNull { it.userId == id }?.name ?: ""

    suspend fun remove(rows: List<FinHonorary>) {
        val targets = rows.filter { it.isEditable }
        if (targets.isEmpty()) {
            toasts.error("Honorário faturado não pode ser excluído. Cancele a fatura antes.")
            return
        }
        var ok = 0
        var firstError: Throwable? = null
        for (h in targets) {
            try {
                session.finBilling.deleteHonorary(h.id)
                list.remove(h.id)
                ok += 1
            } catch (e: CancellationException) {
                throw e
            } catch (e: Throwable) {
                if (firstError == null) firstError = e
            }
        }
        val fe = firstError
        if (fe != null && ok == 0) {
            toasts.error(fe)
        } else if (ok < targets.size) {
            toasts.error("$ok de ${targets.size} honorários excluídos. ${(fe as? ApiError)?.userMessage ?: ""}")
        } else {
            toasts.success(if (ok == 1) "O honorário foi excluído." else "$ok honorários excluídos.")
        }
        selecting = false
        selection = emptySet()
        onChange()
    }

    HideTabBar(selecting)
    FinPage(
        chrome,
        actions = {
            if (selecting) {
                TopBarTextButton("OK", Modifier.testTag("financial.honorarios.selecaoFim")) {
                    selecting = false
                    selection = emptySet()
                }
            } else {
                if (access.canWrite && list.items.isNotEmpty()) TopBarIconButton(OrvyaIcon.select, "Selecionar") { selecting = true }
                addAction()
            }
        },
        search = ScreenSearch(q, { q = it }, "Buscar honorários"),
        bottomBar = if (selecting) {
            {
                val allSelected = list.items.isNotEmpty() && selection.size >= list.items.size
                TextLinkButton(if (allSelected) "Limpar seleção" else "Selecionar todos", enabled = list.items.isNotEmpty()) {
                    selection = if (allSelected) emptySet() else list.items.map { it.id }.toSet()
                }
                Spacer(Modifier.weight(1f))
                TextLinkButton("Excluir honorários (${selection.size})", enabled = selection.isNotEmpty(), color = Orvya.colors.statusDanger) { bulkDelete = true }
            }
        } else {
            null
        },
    ) {
        RefreshBox(onRefresh = {
            reload()
            onChange()
        }) {
            LazyColumn(Modifier.fillMaxSize().background(Orvya.colors.canvas).testTag("financial.honorarios.lista")) {
                item(key = "kpis") {
                    FinKpiGrid(
                        listOf(
                            FinKpiData("Total lançado (bruto)", BR.money(summary?.honoraries?.gross)),
                            FinKpiData("Faturado / recebido (líquido)", BR.money(summary?.honoraries?.billedReceivedNet), tone = StatusTone.SUCCESS),
                            FinKpiData("A faturar (líquido)", BR.money(summary?.honoraries?.toBillNet)),
                        ),
                    )
                }
                val err = list.error
                when {
                    !list.loadedOnce && list.loading -> item(key = "loading") { FinLoadingRow() }
                    err != null && list.items.isEmpty() -> item(key = "error") { ErrorStateView(err) { list.reload() } }
                    list.items.isEmpty() -> item(key = "empty") { EmptyStateView("Nenhum honorário encontrado", icon = "briefcase") }
                    else -> {
                        val total = list.total ?: list.items.size
                        item(key = "header") { SectionHeader(FinFormat.count(total, "honorário", "honorários")) }
                        items(list.items, key = { it.id }) { h ->
                            val actions = buildList {
                                add(MenuItem(if (h.isEditable) "Editar" else "Ver", icon = if (h.isEditable) OrvyaIcon.edit else "eye") { editing = h })
                                if (access.canWrite && h.isEditable) add(MenuItem("Excluir", icon = OrvyaIcon.delete, destructive = true) { deleting = h })
                            }
                            // Na seleção em lote, o toque marca a linha em vez de abrir a edição.
                            FinSelectableRow(
                                selecting = selecting,
                                selected = h.id in selection,
                                onToggle = { selection = if (h.id in selection) selection - h.id else selection + h.id },
                                actions = actions,
                                onClick = { editing = h },
                            ) { FinHonoraryRow(h, name(h.responsibleId)) }
                            RowDivider()
                            LaunchedEffect(h.id) { list.loadMore(h) }
                        }
                        if (list.loadingMore) item(key = "more") { FinLoadingRow() }
                    }
                }
            }
        }
    }
    OrvyaSheet(item = editing, onDismiss = { editing = null }) { h -> FinHonoraryFormScreen(h.kind, h) { onChange() } }
    ConfirmDeleteDialog(deleting != null, { deleting = null }, "Deseja excluir este honorário?", deleting?.description) {
        deleting?.let { h -> scope.launch { remove(listOf(h)) } }
    }
    ConfirmDeleteDialog(bulkDelete, { bulkDelete = false }, "Excluir os honorários selecionados?", "Somente honorários a faturar ou aguardando êxito são excluídos.") {
        val rows = list.items.filter { it.id in selection }
        scope.launch { remove(rows) }
    }
}

@Composable
private fun RowScope.FinHonoraryRow(honorary: FinHonorary, responsible: String) {
    val c = Orvya.colors
    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(honorary.description, style = Orvya.type.body.w(FontWeight.Medium), color = c.ink, maxLines = 2, overflow = TextOverflow.Ellipsis)
        val pct = honorary.successPct
        if (honorary.isSuccess && pct != null) {
            Text("${FinFormat.numberInput(BR.decimal(pct).toDouble())}% no êxito", style = Orvya.type.caption, color = c.graphite)
        }
        Text(
            listOfNotNull(honorary.matter?.label ?: honorary.consultation?.label, honorary.client?.label, responsible.ifEmpty { null })
                .filter { it.isNotEmpty() }.joinToString(" · "),
            style = Orvya.type.caption, color = c.graphite, maxLines = 2, overflow = TextOverflow.Ellipsis,
        )
        StatusBadge(honorary.statusLabel, FinTone.billing(honorary.status))
    }
    Spacer(Modifier.width(8.dp))
    Column(horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Text(honorary.value?.let { BR.money(it) } ?: "—", style = Orvya.type.body.monospacedDigits(), color = c.ink)
        honorary.dueDate?.let { Text(BR.date(it), style = Orvya.type.caption, color = c.graphite) }
        honorary.receivedValue?.let { Text("Recebido ${BR.money(it)}", style = Orvya.type.caption2, color = c.statusSuccess) }
    }
}

// MARK: - Despesas e adiantamentos

@Composable
private fun FinExpensesList(
    summary: FinBillingSummary?,
    reloadToken: Int,
    chrome: FinChrome,
    addAction: @Composable RowScope.() -> Unit,
    onChange: () -> Unit,
) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val access = rememberFinAccess()
    val scope = rememberCoroutineScope()
    val list = remember { FinCursorList<FinExpense, Int> { it.id } }
    var kind by rememberSaveable { mutableStateOf("CLIENT_EXPENSE") }
    var q by remember { mutableStateOf("") }
    var status by remember { mutableStateOf("") }
    var members by remember { mutableStateOf(emptyList<MemberLookup>()) }
    var editing by remember { mutableStateOf<FinExpense?>(null) }
    var deleting by remember { mutableStateOf<FinExpense?>(null) }
    val advance = kind == "ADVANCE"

    suspend fun reload() {
        val svc = session.finBilling
        val f = FinBillingFilters(q = q, status = if (status.isEmpty()) emptyList() else listOf(status), kind = kind)
        list.fetch = { cursor -> svc.expenses(f, cursor) to null }
        list.reload()
    }
    LaunchedEffect(kind, q, status, reloadToken) {
        if (q.isNotEmpty()) delay(300)
        reload()
    }
    LaunchedEffect(Unit) { if (members.isEmpty()) members = loadMembers(session) }

    suspend fun remove(e: FinExpense) {
        try {
            session.finBilling.deleteExpense(e.id)
            list.remove(e.id)
            toasts.success(if (e.isAdvance) "O adiantamento foi excluído." else "A despesa foi excluída.")
            onChange()
        } catch (ex: CancellationException) {
            throw ex
        } catch (ex: Throwable) {
            toasts.error(ex)
        }
    }

    FinPage(chrome, actions = addAction, search = ScreenSearch(q, { q = it }, if (advance) "Buscar adiantamentos" else "Buscar despesas")) {
        RefreshBox(onRefresh = {
            reload()
            onChange()
        }) {
            LazyColumn(Modifier.fillMaxSize().background(Orvya.colors.canvas).testTag("financial.despesas.lista")) {
                item(key = "kind") {
                    FinSegmented(listOf(ChoiceOption("CLIENT_EXPENSE", "Despesas"), ChoiceOption("ADVANCE", "Adiantamentos")), kind) {
                        kind = it
                        status = ""
                    }
                }
                // Indicadores em seção própria, como em Lançamentos e Cobranças.
                item(key = "kpis") {
                    FinKpiGrid(
                        if (advance) {
                            listOf(
                                FinKpiData("Total adiantado", BR.money(summary?.advances?.advanced)),
                                FinKpiData("Total utilizado", BR.money(summary?.advances?.used)),
                                FinKpiData(
                                    "Saldo", BR.money(summary?.advances?.balance),
                                    tone = if (FinFormat.isNegative(summary?.advances?.balance)) StatusTone.DANGER else StatusTone.SUCCESS,
                                ),
                            )
                        } else {
                            listOf(
                                FinKpiData("Total reembolsado", BR.money(summary?.expenses?.reimbursed), tone = StatusTone.SUCCESS),
                                FinKpiData("Total a reembolsar", BR.money(summary?.expenses?.toReimburse)),
                            )
                        },
                    )
                }
                val err = list.error
                when {
                    !list.loadedOnce && list.loading -> item(key = "loading") { FinLoadingRow() }
                    err != null && list.items.isEmpty() -> item(key = "error") { ErrorStateView(err) { list.reload() } }
                    list.items.isEmpty() -> item(key = "empty") {
                        EmptyStateView(if (advance) "Nenhum adiantamento encontrado" else "Nenhuma despesa encontrada", icon = "creditcard")
                    }
                    else -> {
                        val total = list.total ?: list.items.size
                        item(key = "header") {
                            SectionHeader(if (advance) FinFormat.count(total, "adiantamento", "adiantamentos") else FinFormat.count(total, "despesa", "despesas"))
                        }
                        items(list.items, key = { it.id }) { e ->
                            val actions = buildList {
                                add(MenuItem(if (e.isEditable) "Editar" else "Ver", icon = if (e.isEditable) OrvyaIcon.edit else "eye") { editing = e })
                                if (access.canWrite && e.isEditable) add(MenuItem("Excluir", icon = OrvyaIcon.delete, destructive = true) { deleting = e })
                            }
                            FinPushRow({ editing = e }, actions = actions) {
                                FinExpenseRow(e, members.firstOrNull { it.userId == e.responsibleId }?.name ?: "")
                            }
                            RowDivider()
                            LaunchedEffect(e.id) { list.loadMore(e) }
                        }
                        if (list.loadingMore) item(key = "more") { FinLoadingRow() }
                    }
                }
            }
        }
    }
    OrvyaSheet(item = editing, onDismiss = { editing = null }) { e -> FinExpenseFormScreen(e) { onChange() } }
    ConfirmDeleteDialog(
        deleting != null, { deleting = null }, if (advance) "Deseja excluir este adiantamento?" else "Deseja excluir esta despesa?", deleting?.description,
    ) { deleting?.let { e -> scope.launch { remove(e) } } }
}

@Composable
private fun RowScope.FinExpenseRow(expense: FinExpense, responsible: String) {
    val c = Orvya.colors
    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(expense.description, style = Orvya.type.body.w(FontWeight.Medium), color = c.ink, maxLines = 2, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false))
            val count = expense.attachments?.size ?: 0
            if (count > 0) {
                Spacer(Modifier.width(6.dp))
                Icon(sfIcon("paperclip"), contentDescription = "$count anexo(s)", tint = c.ink, modifier = Modifier.size(14.dp))
            }
        }
        Text(
            listOfNotNull(expense.matter?.label ?: expense.consultation?.label, expense.client?.label, responsible.ifEmpty { null })
                .filter { it.isNotEmpty() }.joinToString(" · "),
            style = Orvya.type.caption, color = c.graphite, maxLines = 2, overflow = TextOverflow.Ellipsis,
        )
        StatusBadge(expense.statusLabel, FinTone.billing(expense.status))
    }
    Spacer(Modifier.width(8.dp))
    Column(horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Text(BR.money(expense.value), style = Orvya.type.body.monospacedDigits(), color = c.ink)
        Text(BR.date(expense.date), style = Orvya.type.caption, color = c.graphite)
    }
}

// MARK: - Formulários

/** Vínculos comuns: processo ou atendimento, cliente e responsável (`LinkFields` do web). */
@Composable
private fun FinBillingLinkFields(
    link: SuggestOption?,
    onLink: (SuggestOption?) -> Unit,
    client: SuggestOption?,
    onClient: (SuggestOption?) -> Unit,
    responsibleId: String,
    onResponsible: (String) -> Unit,
    members: List<MemberLookup>,
    messages: (String) -> String?,
    linkRequired: Boolean,
) {
    val access = rememberFinAccess()
    FormSection {
        EntityPicker(
            if (linkRequired) "Processo ou atendimento*" else "Processo ou atendimento", SuggestType.MATTER_OR_CONSULTATION, link, onLink,
            placeholder = "Encontre processo ou atendimento",
        )
        FinFieldError(messages("matterId") ?: messages("consultationId"))
        EntityPicker("Cliente*", SuggestType.CONTACT, client, onClient, placeholder = "Digite o nome do cliente")
        FinFieldError(messages("clientId"))
        FinMemberPicker("Responsável", members, responsibleId, access.userName, onResponsible)
        FinFieldError(messages("responsibleId"))
    }
}

private fun linkIds(link: SuggestOption?): Pair<String?, String?> {
    if (link == null) return null to null
    return if (link.kind == "CONSULTATION") null to link.id else link.id to null
}

private fun linkOption(matter: FinRef?, consultation: FinRef?, matterId: String?, consultationId: String?): SuggestOption? = when {
    matterId != null -> SuggestOption(matterId, matter?.label?.ifEmpty { null } ?: "Processo", kind = "MATTER")
    consultationId != null -> SuggestOption(consultationId, consultation?.label?.ifEmpty { null } ?: "Atendimento", kind = "CONSULTATION")
    else -> null
}

private class HonoraryRow(dueDate: LocalDate, value: String = "", description: String = "", recurring: Boolean = false) {
    val id: String = UUID.randomUUID().toString()
    var dueDate by mutableStateOf(dueDate)
    var value by mutableStateOf(value)
    var description by mutableStateOf(description)
    var recurring by mutableStateOf(recurring)
}

/** Honorário (linhas com vencimento, valor e "Repetir mensalmente") ou honorário com % no êxito. */
@Composable
internal fun FinHonoraryFormScreen(kind: String, editing: FinHonorary?, onSaved: () -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val access = rememberFinAccess()
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    val success = kind == "SUCCESS_PERCENTAGE"
    val locked = editing?.let { !it.isEditable } ?: false
    val today = access.today
    var link by remember { mutableStateOf(editing?.let { linkOption(it.matter, it.consultation, it.matterId, it.consultationId) }) }
    var client by remember { mutableStateOf(editing?.let { h -> h.client?.let { SuggestOption(it.id, it.label) } ?: SuggestOption(h.clientId, "Cliente") }) }
    var responsibleId by remember { mutableStateOf(editing?.responsibleId ?: access.userId) }
    var members by remember { mutableStateOf(emptyList<MemberLookup>()) }
    val rows = remember {
        mutableStateListOf(
            if (editing != null && !success) {
                HonoraryRow(editing.dueDate ?: today, FinFormat.input(editing.value), editing.description, editing.recurringMonthly ?: false)
            } else {
                HonoraryRow(today)
            },
        )
    }
    var addCount by remember { mutableIntStateOf(1) }
    var pct by remember { mutableStateOf(editing?.successPct?.let { FinFormat.numberInput(BR.decimal(it).toDouble()) } ?: "") }
    var alertOnClose by remember { mutableStateOf(editing?.alertOnClose ?: false) }
    var successDescription by remember { mutableStateOf(if (success) editing?.description ?: "" else "") }
    LaunchedEffect(Unit) { if (members.isEmpty()) members = loadMembers(session) }

    val title = if (success) (if (editing == null) "Honorário de êxito" else "Editar honorário de êxito") else (if (editing == null) "Adicionar honorário" else "Editar honorário")
    // Botão de baixo: "Adicionar honorário" (ou "honorários", com várias linhas) na criação e "Salvar" na edição.
    val saveTitle = if (editing != null) "Salvar" else if (!success && rows.size > 1) "Adicionar honorários" else "Adicionar honorário"

    fun err(i: Int, field: String): String? = runner.message("items.$i.$field") ?: if (editing != null) runner.message(field) else null

    suspend fun save() {
        val (matterId, consultationId) = linkIds(link)
        val links = FinBillingLinks(matterId, consultationId, client?.id ?: "", responsibleId)
        val svc = session.finBilling
        val pctValue = if (pct.isEmpty()) null else FinFormat.number(pct)
        val ok = runner.run {
            when {
                editing != null && success ->
                    svc.updateHonorary(editing.id, FinHonoraryUpdateInput(description = successDescription, successPct = pctValue, alertOnClose = alertOnClose, links = links))
                editing != null -> {
                    val r = rows[0]
                    svc.updateHonorary(editing.id, FinHonoraryUpdateInput(r.dueDate, FinFormat.api(r.value) ?: "", r.description, links = links))
                }
                success -> svc.createHonoraries(
                    FinHonoraryCreateInput("SUCCESS_PERCENTAGE", successPct = pctValue, alertOnClose = alertOnClose, description = successDescription.trim().ifEmpty { null }, links = links),
                )
                else -> svc.createHonoraries(
                    FinHonoraryCreateInput("FIXED", rows.map { FinHonoraryRowInput(it.dueDate, FinFormat.api(it.value) ?: "", it.description, it.recurring) }, links = links),
                )
            }
        }
        if (!ok) return
        toasts.success("O honorário foi salvo.")
        onSaved()
        dismiss()
    }

    PreventSheetDismiss(rememberFinDirty(link?.id, client?.id, responsibleId, pct, alertOnClose, successDescription, rows.map { listOf(it.dueDate, it.value, it.description, it.recurring) }) || runner.isRunning)
    OrvyaScreen(
        title = title,
        navigationIcon = NavIcon.Close("Cancelar") { if (!runner.isRunning) dismiss() },
        bottomBar = {
            BottomAction(saveTitle, enabled = !locked && !access.readOnly, loading = runner.isRunning, testTag = "financial.salvar") { scope.launch { save() } }
        },
    ) {
        OrvyaForm {
            if (locked) FormSection { FinBanner("Honorário já faturado não pode ser alterado. Cancele a fatura antes.", StatusTone.WARNING, "lock") }
            FinFormError(runner)
            FinBillingLinkFields(link, { link = it }, client, { client = it }, responsibleId, { responsibleId = it }, members, { runner.message(it) }, true)
            if (success) {
                FormSection {
                    FinPercentField("% de honorário", pct, { pct = it }, runner.message("successPct"))
                    FormToggle("Alertar ao encerrar o processo", alertOnClose, { alertOnClose = it })
                    FinTextField(
                        "Ex.: 20% do proveito econômico obtido", successDescription, { successDescription = it },
                        testTag = "financial.descricao", multiline = true, error = runner.message("description"),
                    )
                }
            } else {
                rows.forEachIndexed { i, row ->
                    FormSection(if (rows.size > 1) "Linha ${i + 1}" else null) {
                        FormDateField("Vencimento", row.dueDate, { d -> if (d != null) row.dueDate = d })
                        FinFieldError(err(i, "dueDate"))
                        FinMoneyField("Valor", row.value, { row.value = it }, err(i, "value"))
                        FinTextField("Ex.: Honorários iniciais", row.description, { row.description = it }, testTag = "financial.descricao", error = err(i, "description"))
                        if (editing == null) FormToggle("Repetir mensalmente", row.recurring, { row.recurring = it })
                        if (rows.size > 1) FormButton("Remover linha", destructive = true) { rows.remove(row) }
                    }
                }
                if (editing == null) {
                    FormSection(footer = if (rows.any { it.recurring }) "Linhas com \"Repetir mensalmente\" geram 12 parcelas mensais." else null) {
                        FormStepper(FinFormat.count(addCount, "linha", "linhas"), addCount, { addCount = it }, 1..20)
                        Box(Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 8.dp)) {
                            AddFieldButton("Adicionar linhas", icon = "plus", enabled = rows.size < 60) {
                                val n = minOf(addCount, 60 - rows.size)
                                repeat(n) { rows.add(HonoraryRow(access.today)) }
                            }
                        }
                        FinFieldError(runner.message("items"))
                    }
                }
            }
        }
    }
}

private class ExpenseRow(date: LocalDate, value: String = "", description: String = "") {
    val id: String = UUID.randomUUID().toString()
    var date by mutableStateOf(date)
    var value by mutableStateOf(value)
    var description by mutableStateOf(description)
    var files by mutableStateOf(emptyList<PickedFile>())
}

/** Despesa ou adiantamento: linhas com data, valor, descrição e anexos (comprovantes) por linha. */
@Composable
internal fun FinExpenseFormScreen(editing: FinExpense?, onSaved: () -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val access = rememberFinAccess()
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    val previewer = rememberFilePreviewer()
    val locked = editing?.let { !it.isEditable } ?: false
    var kind by remember { mutableStateOf(editing?.kind ?: "CLIENT_EXPENSE") }
    var link by remember { mutableStateOf(editing?.let { linkOption(it.matter, it.consultation, it.matterId, it.consultationId) }) }
    var client by remember { mutableStateOf(editing?.let { e -> e.client?.let { SuggestOption(it.id, it.label) } ?: SuggestOption(e.clientId, "Cliente") }) }
    var responsibleId by remember { mutableStateOf(editing?.responsibleId ?: access.userId) }
    var members by remember { mutableStateOf(emptyList<MemberLookup>()) }
    val rows = remember {
        mutableStateListOf(
            if (editing != null) ExpenseRow(editing.date ?: access.today, FinFormat.input(editing.value), editing.description) else ExpenseRow(access.today),
        )
    }
    var addCount by remember { mutableIntStateOf(1) }
    var existing by remember { mutableStateOf(editing?.attachments ?: emptyList()) }
    var savedData by remember { mutableStateOf(false) }
    var attachmentPending by remember { mutableStateOf(false) }
    var removing by remember { mutableStateOf<FinAttachment?>(null) }
    LaunchedEffect(Unit) { if (members.isEmpty()) members = loadMembers(session) }

    fun err(i: Int, field: String): String? = runner.message("items.$i.$field") ?: if (editing != null) runner.message(field) else null

    suspend fun save() {
        val (matterId, consultationId) = linkIds(link)
        val links = FinBillingLinks(matterId, consultationId, client?.id ?: "", responsibleId)
        val svc = session.finBilling
        val currentRows = rows.toList()
        val alreadySaved = savedData
        var uploadFailed = false
        val ok = runner.run {
            if (editing != null) {
                val r = currentRows[0]
                if (!alreadySaved) {
                    svc.updateExpense(editing.id, FinExpenseUpdateInput(kind, r.date, FinFormat.api(r.value) ?: "", r.description, links))
                }
                if (r.files.isNotEmpty()) {
                    try {
                        svc.addExpenseAttachments(editing.id, r.files.map { it.finUpload })
                    } catch (e: Throwable) {
                        if (e !is CancellationException) uploadFailed = true
                        throw e
                    }
                }
            } else {
                val items = currentRows.map { FinExpenseRowInput(it.date, FinFormat.api(it.value) ?: "", it.description) }
                val byRow = mutableMapOf<Int, List<FinUpload>>()
                currentRows.forEachIndexed { i, r -> if (r.files.isNotEmpty()) byRow[i] = r.files.map { it.finUpload } }
                svc.createExpenses(FinExpenseCreateInput(kind, items, links), byRow)
            }
        }
        if (uploadFailed) {
            savedData = true
            attachmentPending = true
            toasts.error("Os dados da despesa foram salvos, mas o envio dos anexos falhou.")
            onSaved()
            return
        }
        if (!ok) return
        toasts.success(if (kind == "ADVANCE") "O adiantamento foi salvo." else "A despesa foi salva.")
        onSaved()
        dismiss()
    }

    suspend fun removeAttachment(a: FinAttachment) {
        val id = editing?.id ?: return
        try {
            val updated = session.finBilling.deleteExpenseAttachment(id, a.index, a.id)
            existing = updated.attachments ?: emptyList()
            toasts.success("Anexo removido.")
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            toasts.error(e)
        }
    }

    PreventSheetDismiss(rememberFinDirty(kind, link?.id, client?.id, responsibleId, rows.map { listOf(it.date, it.value, it.description, it.files.size) }) || runner.isRunning || attachmentPending)
    OrvyaScreen(
        title = if (editing == null) "Adicionar despesa" else "Editar despesa",
        navigationIcon = NavIcon.Close("Cancelar") { if (!runner.isRunning) dismiss() },
        bottomBar = {
            BottomAction(
                if (editing != null) "Salvar" else if (kind == "ADVANCE") "Adicionar adiantamento" else "Adicionar despesa",
                enabled = !locked && !access.readOnly, loading = runner.isRunning, testTag = "financial.salvar",
            ) { scope.launch { save() } }
        },
    ) {
        OrvyaForm {
            if (locked) FormSection { FinBanner("Despesa já faturada não pode ser alterada. Cancele a fatura antes.", StatusTone.WARNING, "lock") }
            if (attachmentPending) {
                FormSection { FinBanner("Os dados da despesa foram salvos, mas o envio dos anexos falhou. Salvar tenta enviar os anexos de novo.") }
            }
            FinFormError(runner)
            FormSection {
                FinSegmented(listOf(ChoiceOption("CLIENT_EXPENSE", "Despesa"), ChoiceOption("ADVANCE", "Adiantamento")), kind) { kind = it }
            }
            FinBillingLinkFields(link, { link = it }, client, { client = it }, responsibleId, { responsibleId = it }, members, { runner.message(it) }, false)
            rows.forEachIndexed { i, row ->
                FormSection(if (rows.size > 1) "Linha ${i + 1}" else null) {
                    FormDateField("Data", row.date, { d -> if (d != null) row.date = d })
                    FinFieldError(err(i, "date"))
                    FinMoneyField("Valor", row.value, { row.value = it }, err(i, "value"))
                    FinTextField(
                        if (kind == "ADVANCE") "Ex.: Adiantamento para custas" else "Ex.: Custas iniciais", row.description, { row.description = it },
                        testTag = "financial.descricao", error = err(i, "description"),
                    )
                    if (i == 0 && existing.isNotEmpty()) {
                        existing.forEach { a ->
                            ListRow(
                                onClick = {
                                    editing?.id?.let { id -> scope.launch { previewer.open { session.finBilling.downloadExpenseAttachment(id, a.index, a.name) } } }
                                },
                                actions = if (!locked) listOf(MenuItem("Remover", icon = OrvyaIcon.delete, destructive = true) { removing = a }) else emptyList(),
                            ) {
                                Icon(sfIcon("paperclip"), contentDescription = null, tint = Orvya.colors.brandPrimary, modifier = Modifier.size(20.dp))
                                Spacer(Modifier.width(12.dp))
                                Text(a.name, style = Orvya.type.body, color = Orvya.colors.brandPrimary, maxLines = 2, overflow = TextOverflow.Ellipsis)
                            }
                            RowDivider()
                        }
                    }
                    Column(Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        PickedFilesList(row.files, { row.files = it })
                        if (!locked) AttachmentPicker(row.files, { row.files = it }, label = "Carregar documento (comprovante)")
                    }
                    RowDivider()
                    if (rows.size > 1) FormButton("Remover linha", destructive = true) { rows.remove(row) }
                }
            }
            if (editing == null) {
                FormSection {
                    FormStepper(FinFormat.count(addCount, "linha", "linhas"), addCount, { addCount = it }, 1..20)
                    Box(Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 8.dp)) {
                        AddFieldButton("Adicionar linhas", icon = "plus", enabled = rows.size < 60) {
                            val n = minOf(addCount, 60 - rows.size)
                            repeat(n) { rows.add(ExpenseRow(access.today)) }
                        }
                    }
                    FinFieldError(runner.message("items"))
                }
            }
        }
        FilePreviewOverlay(previewer)
    }
    val att = removing
    OrvyaDialog(
        visible = att != null, onDismiss = { removing = null }, title = "Remover anexo?", message = att?.name,
        buttons = listOf(
            DialogButton("Remover", DialogRole.DESTRUCTIVE, "confirm.delete") { att?.let { a -> scope.launch { removeAttachment(a) } } },
            DialogButton("Cancelar", DialogRole.CANCEL),
        ),
    )
}
