package net.orvya.feature.matters

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch
import net.orvya.core.files.FilePreviewOverlay
import net.orvya.core.files.rememberFilePreviewer
import net.orvya.core.captain.rememberCaptainStatus
import net.orvya.core.nav.AppRoute
import net.orvya.core.nav.CaptainMention
import net.orvya.core.nav.LocalNavigator
import net.orvya.core.nav.rememberRouteOpener
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.nav.TopBarMenuButton
import net.orvya.core.nav.rememberDismiss
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.state.LoadState
import net.orvya.core.state.rememberLoader
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.monospacedDigits
import net.orvya.core.theme.w
import net.orvya.core.ui.DialogButton
import net.orvya.core.ui.DialogRole
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.LoadingStateView
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.OrvyaDialog
import net.orvya.core.ui.OrvyaIcon
import net.orvya.core.ui.ProgressSpinner
import net.orvya.core.ui.SoftCard
import net.orvya.core.ui.StateMessageView
import net.orvya.core.ui.pressDim
import net.orvya.feature.matters.data.MatterActivityLabels
import net.orvya.feature.matters.data.MatterDetail
import net.orvya.feature.matters.data.MatterEditGroup
import net.orvya.feature.matters.data.MatterExpenseRow
import net.orvya.feature.matters.data.MatterHearingSuggestion
import net.orvya.feature.matters.data.MatterHonoraryRow
import net.orvya.feature.matters.data.MatterMovement
import net.orvya.feature.matters.data.MatterOverview
import net.orvya.feature.matters.data.MattersService
import net.orvya.kit.ActivityType
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.canCreateActivity

/** Seções do processo (`tab=` do web; `summary`/`history` são os nomes antigos). */
internal enum class MatterTab(val raw: String, val label: String) {
    DATA("data", "Visão geral"),
    EVENTS("events", "Andamentos"),
    ACTIVITIES("activities", "Atividades"),
    DOCUMENTS("documents", "Documentos"),
    FINANCIAL("financial", "Financeiro");

    companion object {
        fun from(param: String?): MatterTab = when (param) {
            "events", "history" -> EVENTS
            "activities" -> ACTIVITIES
            "documents" -> DOCUMENTS
            "financial", "values" -> FINANCIAL
            else -> DATA
        }
    }
}

/** Formulários abertos a partir do processo. */
internal sealed class MatterSheet {
    data class Edit(val group: MatterEditGroup) : MatterSheet()
    data class Activity(val type: String, val movementId: String?, val suggestion: MatterHearingSuggestion?) : MatterSheet()
    data object Record : MatterSheet()
    data class Movement(val movement: MatterMovement?) : MatterSheet()
    data class Instance(val kind: String) : MatterSheet()
    data object Consultation : MatterSheet()
    data object Upload : MatterSheet()
    data object Link : MatterSheet()
    data object Generate : MatterSheet()
    data object AttachChild : MatterSheet()
    data object AttachParent : MatterSheet()
    data object CurrentInstance : MatterSheet()
    data class Honorary(val row: MatterHonoraryRow?) : MatterSheet()
    data class Expense(val row: MatterExpenseRow?) : MatterSheet()
}

/** Ações do processo com confirmação. */
private enum class MatterAsk { CLOSE, LINK, UNLINK, DELETE }

/**
 * Ícones dos tipos de atividade: os mesmos da agenda e das listas de atividades (tarefa com a lista, não com o ✓ de
 * concluir; registro com o documento).
 */
internal object MatterActivityIcons {
    fun symbol(type: String): String = when (type) {
        "DEADLINE" -> "hourglass"
        "HEARING" -> "building.columns"
        "TASK" -> "checklist"
        "EVENT" -> "calendar"
        "RECORD" -> "doc.text"
        else -> "circle"
    }
}

/** Detalhe do processo (`/app/matters/:id`): visão geral, andamentos, atividades, documentos e financeiro. */
@Composable
internal fun MatterDetailScreen(id: String, initialTab: String?, movementId: String?) {
    val session = LocalSession.current
    key(id, session.contextVersion) {
        MatterDetailContent(id, if (movementId != null) "events" else initialTab, movementId)
    }
}

@Composable
private fun MatterDetailContent(id: String, initialTab: String?, movementId: String?) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val dismiss = rememberDismiss()
    val navigator = LocalNavigator.current
    val scope = rememberCoroutineScope()
    val previewer = rememberFilePreviewer()
    val svc = remember(session.client) { MattersService(session.client) }
    val readOnly = session.matterReadOnly

    val loader = rememberLoader(id) { svc.overview(id) }
    val openRoute = rememberRouteOpener()
    var tab by remember { mutableStateOf(MatterTab.from(initialTab)) }
    var sheet by remember { mutableStateOf<MatterSheet?>(null) }
    var ask by remember { mutableStateOf<MatterAsk?>(null) }
    var refreshToken by remember { mutableIntStateOf(0) }
    var busy by remember { mutableStateOf(false) }
    /** Andamento do link ou da notificação: realçado uma vez só; ao voltar à aba, a lista não pula de novo até ele. */
    var focusMovementId by remember { mutableStateOf(movementId) }

    suspend fun refresh() {
        loader.load()
        refreshToken += 1
    }

    /** Depois de uma alteração do processo: recarrega o detalhe e avisa a lista de processos aberta por baixo da folha. */
    suspend fun refreshAndNotify() {
        MatterEvents.changed()
        refresh()
    }

    // Atividade criada pelo processo: os contadores e a aba aberta se atualizam.
    val activityRevision = MatterEvents.activityRevision
    var seenActivityRevision by remember { mutableIntStateOf(activityRevision) }
    LaunchedEffect(activityRevision) {
        if (activityRevision != seenActivityRevision) {
            seenActivityRevision = activityRevision
            refresh()
        }
    }
    // De volta de uma tela empilhada nesta folha (atividade, contato, documento): o detalhe mostra o que mudou lá.
    OnReturnToScreen { scope.launch { refresh() } }

    var previousTab by remember { mutableStateOf(tab) }
    LaunchedEffect(tab) {
        if (previousTab == MatterTab.EVENTS && tab != MatterTab.EVENTS) focusMovementId = null
        previousTab = tab
    }

    when (val state = loader.state) {
        LoadState.Idle, LoadState.Loading -> OrvyaScreen(title = "") { LoadingStateView("Carregando processo…") }
        is LoadState.Failed -> OrvyaScreen(title = "") {
            val api = state.error as? ApiError
            if (api != null && (api.isNotFound || api.isForbidden)) {
                StateMessageView(
                    "Processo não encontrado",
                    "Ele pode ter sido excluído ou você não tem acesso a ele.",
                    "questionmark.folder",
                    Modifier.testTag("matters.detalhe.naoEncontrado"),
                )
            } else {
                ErrorStateView(state.error) { loader.load() }
            }
        }
        is LoadState.Loaded -> {
            val ov = state.value
            val m = ov.matter
            val canChange = m.permissions.canEdit && !readOnly

            fun canCreate(type: String): Boolean = ActivityType.from(type)?.let { session.member?.canCreateActivity(it) } ?: false

            fun toggleImportant() {
                val marking = !m.isImportant
                scope.launch {
                    if (matterPerform(toasts, if (marking) "Processo marcado como importante." else "Marca de importante removida.") { svc.setImportant(m.id, marking) }) {
                        MatterEvents.changed()
                    }
                    refresh()
                }
            }

            fun detach() {
                scope.launch {
                    busy = true
                    if (matterPerform(toasts, "Processo desapensado.") { svc.detach(m.id) }) MatterEvents.changed()
                    refresh()
                    busy = false
                }
            }

            fun perform(a: MatterAsk) {
                scope.launch {
                    busy = true
                    try {
                        when (a) {
                            MatterAsk.CLOSE -> {
                                val closing = m.isActive
                                if (matterPerform(toasts, if (closing) "O processo foi encerrado." else "O processo foi ativado.") {
                                        if (closing) svc.close(m.id) else svc.reopen(m.id)
                                    }
                                ) MatterEvents.changed()
                                refresh()
                            }
                            MatterAsk.LINK -> {
                                try {
                                    val r = svc.linkCourt(m.id)
                                    when (r.monitorStatus) {
                                        "SUSPENDED" -> toasts.info("O monitoramento está suspenso pela cota e será retomado quando houver vaga.")
                                        "FAILED" -> toasts.info("Processo não localizado no tribunal. O vínculo foi registrado com falha de conexão.")
                                        else -> toasts.success("Monitoramento ativado. A primeira coleta ocorrerá em segundo plano.")
                                    }
                                    MatterEvents.changed()
                                } catch (e: ApiError.Cancelled) {
                                } catch (e: ApiError) {
                                    toasts.error(e)
                                }
                                session.refresh()
                                refresh()
                            }
                            MatterAsk.UNLINK -> {
                                if (matterPerform(toasts, "Acompanhamento automático interrompido.") { svc.unlinkCourt(m.id) }) MatterEvents.changed()
                                session.refresh()
                                refresh()
                            }
                            MatterAsk.DELETE -> {
                                if (matterPerform(toasts, "O processo foi excluído.") { svc.delete(m.id) }) {
                                    // A lista por baixo da folha tira o processo excluído.
                                    MatterEvents.changed()
                                    dismiss()
                                }
                            }
                        }
                    } finally {
                        busy = false
                    }
                }
            }

            val addItems = buildList {
                listOf("DEADLINE", "HEARING", "TASK", "EVENT").filter { canCreate(it) }.forEach { t ->
                    add(MenuItem(MatterActivityLabels.type(t), icon = MatterActivityIcons.symbol(t)) { sheet = MatterSheet.Activity(t, null, null) })
                }
                add(MenuItem("Atendimento", icon = "bubble.left.and.text.bubble.right", dividerBefore = true) { sheet = MatterSheet.Consultation })
                add(MenuItem("Documento", icon = "doc.badge.plus", dividerBefore = true) { sheet = MatterSheet.Upload })
                add(MenuItem("Gerar documento", icon = "doc.text") { sheet = MatterSheet.Generate })
                if (m.isLawsuit && canChange) {
                    add(MenuItem("Recurso", icon = "arrow.up.forward.square", dividerBefore = true) { sheet = MatterSheet.Instance("APPEAL") })
                    add(MenuItem("Desdobramento", icon = "arrow.triangle.branch") { sheet = MatterSheet.Instance("INCIDENT") })
                }
            }

            // Captain: resumo (resposta única) e o chat com o processo citado; nunca em processo em segredo de justiça. Aparece
            // também sem créditos no mês (o resumo e o chat mostram o motivo).
            val captain = rememberCaptainStatus()
            val captainOn = captain?.visible == true && m.judicialSecrecy != true
            val moreItems = buildList {
                if (captainOn && captain?.feature("matters") == true) {
                    add(MenuItem("Resumir processo", icon = "sparkles", testTag = "matters.detalhe.captain.resumir") { navigator.push { MatterCaptainSummaryView(m.id, m.title) } })
                }
                if (captainOn && captain?.feature("copilot") == true) {
                    add(MenuItem("Perguntar ao Captain", icon = "bubble.left.and.text.bubble.right", testTag = "matters.detalhe.captain.perguntar") {
                        openRoute(AppRoute.Captain(newChat = true, mention = CaptainMention("matter", m.id, m.title)))
                    })
                }
                if (canChange) {
                    add(
                        MenuItem(
                            if (m.isImportant) "Desmarcar como importante" else "Marcar como importante",
                            icon = if (m.isImportant) OrvyaIcon.unimportant else OrvyaIcon.important,
                            testTag = "matters.detalhe.importante",
                        ) { toggleImportant() },
                    )
                    add(MenuItem("Editar", icon = OrvyaIcon.edit, dividerBefore = true, testTag = "matters.detalhe.editar") { sheet = MatterSheet.Edit(MatterEditGroup.PROCESS) })
                    add(
                        MenuItem(
                            if (m.isActive) "Encerrar" else "Ativar",
                            icon = if (m.isActive) OrvyaIcon.complete else OrvyaIcon.reopen,
                            testTag = "matters.detalhe.encerrar",
                        ) { if (m.isActive) ask = MatterAsk.CLOSE else perform(MatterAsk.CLOSE) },
                    )
                }
                if (m.isLawsuit && canChange) {
                    var first = true
                    if (!m.isMonitored || m.monitorStatus == "FAILED") {
                        add(MenuItem(if (m.isMonitored) "Tentar vincular novamente" else "Vincular ao tribunal", icon = "wifi", dividerBefore = first) { ask = MatterAsk.LINK })
                        first = false
                    }
                    if (m.isMonitored || m.instances.any { it.isMonitored }) {
                        add(MenuItem("Desvincular do tribunal", icon = "wifi.slash", dividerBefore = first) { ask = MatterAsk.UNLINK })
                        first = false
                    }
                    add(MenuItem("Alterar instância atual", icon = "building.columns", dividerBefore = first) { sheet = MatterSheet.CurrentInstance })
                }
                if (canChange) {
                    add(MenuItem("Apensar outro processo a este", icon = "paperclip", dividerBefore = true) { sheet = MatterSheet.AttachChild })
                    if (m.parentMatter == null) {
                        add(MenuItem("Apensar este processo a outro", icon = "link") { sheet = MatterSheet.AttachParent })
                    } else {
                        add(MenuItem("Desapensar este processo", icon = "link.badge.plus") { detach() })
                    }
                }
                add(MenuItem("Valores do processo", icon = "chart.line.uptrend.xyaxis", dividerBefore = true) { navigator.push { MatterValuesView(m.id) } })
                add(MenuItem("Relatório do processo (PDF)", icon = "doc.richtext") { scope.launch { previewer.open { svc.report(id) } } })
                add(MenuItem("Exportar partes (XLSX)", icon = "tablecells") { scope.launch { previewer.open { svc.exportParties(id) } } })
                if (!readOnly && m.permissions.canDelete) {
                    add(MenuItem("Excluir", icon = OrvyaIcon.delete, destructive = true, dividerBefore = true, testTag = "matters.detalhe.excluir") { ask = MatterAsk.DELETE })
                }
            }

            OrvyaScreen(
                title = m.title,
                modifier = Modifier.testTag("matters.detalhe"),
                actions = {
                    if (!readOnly) TopBarMenuButton("plus", "Adicionar ao processo", addItems, Modifier.testTag("matters.detalhe.adicionar"))
                    TopBarMenuButton("ellipsis", "Mais ações", moreItems, Modifier.testTag("matters.detalhe.mais"))
                },
            ) {
                Column(Modifier.fillMaxSize().background(Orvya.colors.canvas)) {
                    MatterTabStrip(tab, ov) { tab = it }
                    Box(Modifier.weight(1f).fillMaxWidth()) {
                        val open: (MatterSheet) -> Unit = { sheet = it }
                        when (tab) {
                            MatterTab.DATA -> MatterOverviewTab(ov, refreshToken, open) { refresh() }
                            MatterTab.EVENTS -> MatterMovementsTab(m, focusMovementId, refreshToken, open) { refreshAndNotify() }
                            MatterTab.ACTIVITIES -> MatterActivitiesTab(m, refreshToken, open)
                            MatterTab.DOCUMENTS -> MatterDocumentsTab(m, refreshToken, open) { refresh() }
                            MatterTab.FINANCIAL -> MatterFinancialTab(ov, refreshToken, open) { refresh() }
                        }
                    }
                }
                if (busy) {
                    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                        SoftCard(Modifier.width(72.dp), padding = 24.dp) { ProgressSpinner() }
                    }
                }
                FilePreviewOverlay(previewer)
            }

            val currentAsk = ask
            OrvyaDialog(
                visible = currentAsk != null,
                onDismiss = { ask = null },
                title = currentAsk?.let { askTitle(it, m) },
                message = currentAsk?.let { askMessage(it, m, session.me) },
                buttons = if (currentAsk == null) emptyList() else listOf(
                    DialogButton(askConfirm(currentAsk), if (currentAsk == MatterAsk.DELETE) DialogRole.DESTRUCTIVE else DialogRole.DEFAULT) { perform(currentAsk) },
                    DialogButton("Cancelar", DialogRole.CANCEL),
                ),
            )

            OrvyaSheet(item = sheet, onDismiss = { sheet = null }) { s ->
                val currentOv = loader.value ?: ov
                MatterSheetContent(
                    s, currentOv,
                    onMatterSaved = { saved ->
                        loader.set(currentOv.replacing(saved))
                        scope.launch { refreshAndNotify() }
                    },
                    onRefresh = { scope.launch { refresh() } },
                    onRefreshAndNotify = { scope.launch { refreshAndNotify() } },
                )
            }
        }
    }
}

/**
 * Seletor das seções: faixa rolável fixa sob a barra do topo, no mesmo fundo das listas, que mantém a seção escolhida à
 * vista ao trocar por código.
 */
@Composable
private fun MatterTabStrip(tab: MatterTab, ov: MatterOverview, onSelect: (MatterTab) -> Unit) {
    val c = Orvya.colors
    val state = rememberLazyListState()
    LaunchedEffect(tab) { state.animateScrollToItem(maxOf(0, tab.ordinal - 1)) }
    LazyRow(
        state = state,
        modifier = Modifier.fillMaxWidth().semantics { contentDescription = "Seções do processo" },
        contentPadding = PaddingValues(horizontal = OrvyaLayout.margin),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        itemsIndexed(MatterTab.entries.toList(), key = { _, t -> t.raw }) { _, t ->
            val selected = tab == t
            val count = tabCount(t, ov)
            Row(
                Modifier.padding(vertical = 5.dp).heightIn(min = 34.dp).clip(CircleShape)
                    .background(if (selected) c.buttonPrimary else c.soft)
                    .semantics {
                        this.selected = selected
                        contentDescription = count?.let { "${t.label}, $it" } ?: t.label
                    }
                    .testTag("matters.aba.${t.raw}")
                    .pressDim { onSelect(t) }
                    .padding(horizontal = 14.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                // Mesmo peso nas duas situações (o escolhido se distingue pelo azul): a cápsula não alarga ao ser escolhida.
                Text(t.label, style = Orvya.type.subheadline.w(FontWeight.Medium), color = if (selected) Color.White else c.ink, maxLines = 1)
                if (count != null) {
                    Spacer(Modifier.width(4.dp))
                    Text(
                        BR.integer(count),
                        style = Orvya.type.subheadline.w(FontWeight.Medium).monospacedDigits(),
                        color = if (selected) Color.White.copy(alpha = 0.85f) else c.graphite,
                    )
                }
            }
        }
    }
}

private fun tabCount(t: MatterTab, ov: MatterOverview): Int? {
    val n = when (t) {
        MatterTab.EVENTS -> ov.movements.total
        MatterTab.ACTIVITIES -> ov.nextActivities.open
        MatterTab.DOCUMENTS -> ov.documents.total
        else -> return null
    }
    return if (n > 0) n else null
}

private fun askTitle(a: MatterAsk, m: MatterDetail): String = when (a) {
    MatterAsk.CLOSE -> "Encerrar “${m.title}”?"
    MatterAsk.LINK -> "Vincular ao tribunal"
    MatterAsk.UNLINK -> "Desvincular “${m.title}” do tribunal?"
    MatterAsk.DELETE -> "Excluir ${m.title}?"
}

private fun askMessage(a: MatterAsk, m: MatterDetail, me: net.orvya.kit.Me?): String = when (a) {
    MatterAsk.CLOSE ->
        "O processo será marcado como encerrado. As atividades abertas, incluindo prazos e audiências, continuam pendentes. Honorários com alerta de êxito serão sinalizados aos responsáveis."
    MatterAsk.LINK -> {
        var text = "Os andamentos deste processo passam a ser buscados automaticamente. O monitoramento usa uma vaga por CNJ distinto."
        val plan = me?.plan
        val limit = plan?.limits?.monitoredLawsuits
        if (plan != null && limit != null) {
            val available = maxOf(0, limit.toInt() - plan.usage.monitoredLawsuits)
            text += " Vagas disponíveis: $available de ${limit.toInt()}."
        }
        text
    }
    MatterAsk.UNLINK ->
        "O acompanhamento automático deste processo e de suas instâncias será interrompido. Os andamentos já importados e as atividades cadastradas serão preservados."
    MatterAsk.DELETE -> (m.cnjFormatted?.let { "CNJ $it. " } ?: "") + MATTER_DELETE_MESSAGE
}

private fun askConfirm(a: MatterAsk): String = when (a) {
    MatterAsk.CLOSE -> "Encerrar processo"
    MatterAsk.LINK -> "Vincular"
    MatterAsk.UNLINK -> "Desvincular do tribunal"
    MatterAsk.DELETE -> "Excluir processo"
}

/** Formulário aberto a partir do processo, na folha do detalhe. */
@Composable
private fun MatterSheetContent(
    s: MatterSheet,
    ov: MatterOverview,
    onMatterSaved: (MatterDetail) -> Unit,
    onRefresh: () -> Unit,
    onRefreshAndNotify: () -> Unit,
) {
    val m = ov.matter
    val choice = MatterChoice(m.id, m.title)
    when (s) {
        is MatterSheet.Edit -> MatterFormView(MatterFormMode.Edit(m, s.group), onMatterSaved)
        // A atividade e o registro salvos avisam `MatterEvents`, que já atualiza este processo.
        is MatterSheet.Activity -> MatterActivityFormView(choice, s.type, s.movementId, s.suggestion) {}
        MatterSheet.Record -> MatterRecordFormView(choice) {}
        is MatterSheet.Movement -> MatterMovementFormView(choice, s.movement, m.instances) { onRefreshAndNotify() }
        is MatterSheet.Instance -> MatterInstanceFormView(m, s.kind, onRefresh)
        MatterSheet.Consultation -> MatterConsultationFormView(m, onRefresh)
        MatterSheet.Upload -> MatterUploadFormView(m, onRefresh)
        MatterSheet.Link -> MatterLinkFormView(m, onRefresh)
        MatterSheet.Generate -> MatterGenerateDocumentView(m, onRefresh)
        MatterSheet.AttachChild -> MatterAttachSheet(m, MatterAttachMode.CHILD, onMatterSaved)
        MatterSheet.AttachParent -> MatterAttachSheet(m, MatterAttachMode.PARENT, onMatterSaved)
        MatterSheet.CurrentInstance -> MatterCurrentInstanceSheet(m, onMatterSaved)
        is MatterSheet.Honorary -> MatterHonoraryFormView(m, s.row, onRefresh)
        is MatterSheet.Expense -> MatterExpenseFormView(m, s.row, onRefresh)
    }
}

/** Processo escolhido para um formulário (id e título). */
internal data class MatterChoice(val id: String, val title: String)
