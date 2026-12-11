package net.orvya.feature.publications

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.selection.SelectionContainer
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
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.time.ZoneId
import kotlinx.coroutines.launch
import net.orvya.core.nav.AppRoute
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.nav.RouteLink
import net.orvya.core.nav.TopBarIconButton
import net.orvya.core.nav.rememberDismiss
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.theme.monospacedDigits
import net.orvya.core.theme.w
import net.orvya.core.ui.AddFieldButton
import net.orvya.core.ui.BannerView
import net.orvya.core.ui.DialogButton
import net.orvya.core.ui.DialogRole
import net.orvya.core.ui.EntityPicker
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.FieldErrorText
import net.orvya.core.ui.FormButton
import net.orvya.core.ui.FormRow
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.FormToggle
import net.orvya.core.ui.InfoRow
import net.orvya.core.ui.LoadingStateView
import net.orvya.core.ui.MenuButton
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.OrvyaDialog
import net.orvya.core.ui.OrvyaDropdown
import net.orvya.core.ui.OrvyaIcon
import net.orvya.core.ui.ProgressSpinner
import net.orvya.core.ui.RefreshBox
import net.orvya.core.ui.RowDivider
import net.orvya.core.ui.StateMessageView
import net.orvya.core.ui.StatusBadge
import net.orvya.core.ui.a11yLabel
import net.orvya.feature.publications.data.Publication
import net.orvya.feature.publications.data.PublicationNeighbors
import net.orvya.feature.publications.data.PublicationPeriod
import net.orvya.feature.publications.data.PublicationStatus
import net.orvya.feature.publications.data.PublicationSuggestion
import net.orvya.feature.publications.data.PublicationsService
import net.orvya.kit.ActivityType
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.OfficeAction
import net.orvya.kit.SaoPaulo
import net.orvya.kit.SuggestOption
import net.orvya.kit.SuggestType
import net.orvya.kit.can
import net.orvya.kit.canCreateActivity

/**
 * Página da publicação: texto completo com prazos e datas em destaque, processo (vincular sem concluir), atividades
 * sugeridas e criadas, tratamento (concluir, dispensar, restaurar, não é do escritório) e anterior/próxima da lista.
 */
@Composable
internal fun PublicationDetailScreen(initialId: String, listContext: PublicationListContext?) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val context = LocalContext.current
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val service = remember(session.client) { PublicationsService(session.client) }

    var currentId by remember { mutableStateOf(initialId) }
    var publication by remember { mutableStateOf<Publication?>(null) }
    var loadError by remember { mutableStateOf<Throwable?>(null) }
    var neighbors by remember { mutableStateOf<PublicationNeighbors?>(null) }
    var suggestions by remember { mutableStateOf<List<PublicationSuggestion>?>(null) }
    var suggestionsLoading by remember { mutableStateOf(false) }
    var treated by remember { mutableStateOf<PublicationBulkAction?>(null) }
    var busy by remember { mutableStateOf<PublicationBulkAction?>(null) }
    var showAssign by remember { mutableStateOf(false) }
    var assignLocked by remember { mutableStateOf(false) }
    var addType by remember { mutableStateOf<PublicationActivityRequest?>(null) }
    var confirmComplete by remember { mutableStateOf(false) }
    var confirmDiscard by remember { mutableStateOf(false) }
    var confirmExclude by remember { mutableStateOf(false) }
    var highlight by remember { mutableStateOf(true) }
    var changingMatter by remember { mutableStateOf(false) }
    var matterChoice by remember { mutableStateOf<SuggestOption?>(null) }
    var linking by remember { mutableStateOf(false) }
    var matterError by remember { mutableStateOf<String?>(null) }

    val me = session.me
    val zone: ZoneId = me?.timeZone ?: SaoPaulo
    val readOnly = me?.isReadOnly == true
    val canAccess = session.member?.can(OfficeAction.PUBLICATIONS_ACCESS) == true && me?.feature("publications") != false

    fun listStatus(p: Publication): PublicationStatus = listContext?.status ?: p.statusValue ?: PublicationStatus.RECEIVED

    suspend fun loadNeighbors(p: Publication) {
        neighbors = runCatching {
            service.neighbors(p.id, listStatus(p), listContext?.query, listContext?.period ?: PublicationPeriod.ALL)
        }.getOrNull()
    }

    suspend fun loadExtras(p: Publication) {
        loadNeighbors(p)
        if (p.statusValue == PublicationStatus.RECEIVED && suggestions == null) {
            suggestionsLoading = true
            try {
                suggestions = service.suggestions(p.id)
            } catch (e: ApiError.Cancelled) {
                // Sem resposta: a próxima carga tenta de novo.
            } catch (e: kotlinx.coroutines.CancellationException) {
                throw e
            } catch (e: Throwable) {
                suggestions = emptyList()
            } finally {
                suggestionsLoading = false
            }
        }
    }

    suspend fun load() {
        try {
            val p = service.detail(currentId)
            publication = p
            loadError = null
            loadExtras(p)
        } catch (e: ApiError.Cancelled) {
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            if (publication == null) loadError = e else toasts.error(e)
        }
    }

    suspend fun refreshQuietly() {
        try {
            val p = service.detail(currentId)
            publication = p
            loadNeighbors(p)
        } catch (e: ApiError.Cancelled) {
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            toasts.error(e)
        }
    }

    fun go(target: String) {
        treated = null
        changingMatter = false
        matterChoice = null
        matterError = null
        suggestions = null
        neighbors = null
        publication = null
        loadError = null
        currentId = target
    }

    suspend fun link(matterId: String) {
        if (linking) return
        linking = true
        try {
            val updated = service.link(currentId, matterId)
            publication = updated
            changingMatter = false
            matterChoice = null
            matterError = null
            toasts.success(updated.matter?.let { "Publicação vinculada ao processo ${it.label}." } ?: "Publicação vinculada ao processo.")
        } catch (e: ApiError) {
            matterError = e.fieldMessages["matterId"]
            toasts.error(e)
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            toasts.error(e)
        } finally {
            linking = false
        }
    }

    suspend fun act(action: PublicationBulkAction) {
        val p = publication ?: return
        if (busy != null) return
        busy = action
        try {
            when (action) {
                PublicationBulkAction.COMPLETE -> publication = service.complete(p.id)
                PublicationBulkAction.DISCARD -> publication = service.discard(p.id)
                PublicationBulkAction.RESTORE -> publication = service.restore(p.id)
                PublicationBulkAction.EXCLUDE -> {
                    service.exclude(p.id)
                    toasts.success("A publicação foi excluída do aplicativo.")
                    val next = neighbors?.nextId ?: neighbors?.previousId
                    if (next != null) go(next) else dismiss()
                    return
                }
            }
            toasts.success(
                when (action) {
                    PublicationBulkAction.COMPLETE -> "A publicação foi concluída."
                    PublicationBulkAction.DISCARD -> "A publicação foi dispensada."
                    else -> "A publicação voltou para Recebidas."
                },
            )
            treated = action
            publication?.let { loadNeighbors(it) }
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            toasts.error(e)
        } finally {
            busy = null
        }
    }

    val pendingSuggestions = (suggestions ?: emptyList()).filter { it.type == ActivityType.DEADLINE.raw || it.type == ActivityType.HEARING.raw }

    fun pendingMessage(): String {
        val first = pendingSuggestions.firstOrNull() ?: return ""
        val what = if (pendingSuggestions.size == 1) {
            if (first.type == ActivityType.DEADLINE.raw) "um prazo (${first.dueDate?.let { "vence em ${BR.date(it)}" } ?: first.title})" else "uma audiência"
        } else {
            "${pendingSuggestions.size} prazos ou audiências"
        }
        return "O texto indica $what. Concluir agora não cria nenhuma atividade na agenda."
    }

    fun requestComplete(p: Publication) {
        // O texto indica prazo ou audiência e nada foi criado: conclui só depois de confirmar.
        if (pendingSuggestions.isNotEmpty() && (p.activities ?: emptyList()).isEmpty() && p.activitiesCount == 0) {
            confirmComplete = true
        } else {
            scope.launch { act(PublicationBulkAction.COMPLETE) }
        }
    }

    LaunchedEffect(currentId, canAccess) { if (canAccess) load() }
    // De volta de uma atividade (concluída ou cancelada lá): a lista de atividades da página se atualiza.
    OnReturnToTop { if (publication != null) refreshQuietly() }

    val p = publication
    OrvyaScreen(
        title = p?.let { "Publicação de ${BR.date(it.publishedAt, zone)}" } ?: "Publicação",
        actions = {
            if (p != null) {
                TopBarIconButton("chevron.up", "Publicação anterior", Modifier.testTag("publications.anterior"), enabled = neighbors?.previousId != null) {
                    neighbors?.previousId?.let { go(it) }
                }
                TopBarIconButton("chevron.down", "Próxima publicação", Modifier.testTag("publications.proxima"), enabled = neighbors?.nextId != null) {
                    neighbors?.nextId?.let { go(it) }
                }
                // Copiar o número do processo e o texto (o compartilhar do texto saiu: o app não encaminha conteúdo).
                val text = PubText.plain(p.content)
                val number = p.processNumber
                if (number != null || text.isNotEmpty()) {
                    var menu by remember { mutableStateOf(false) }
                    Box {
                        TopBarIconButton("ellipsis", "Mais ações", Modifier.testTag("publications.detalhe.mais")) { menu = true }
                        OrvyaDropdown(
                            menu,
                            { menu = false },
                            buildList {
                                if (number != null) add(MenuItem("Copiar número do processo", icon = OrvyaIcon.copy) { pubCopy(context, number, "Número do processo copiado.", toasts) })
                                if (text.isNotEmpty()) add(MenuItem("Copiar texto", icon = OrvyaIcon.copy) { pubCopy(context, text, "Texto da publicação copiado.", toasts) })
                            },
                        )
                    }
                }
            }
        },
    ) {
        val error = loadError
        when {
            !canAccess -> PubLockedView("Você não tem acesso às publicações", "Seu perfil ou o plano do escritório não permite ver publicações.")
            p != null -> RefreshBox({ refreshQuietly() }) {
                Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(bottom = 24.dp).testTag("publications.detalhe")) {
                    HeaderSection(p, neighbors, listStatus(p))
                    treated?.let { action ->
                        FormSection {
                            BannerView(treatedText(action), tone = StatusTone.SUCCESS, icon = "checkmark", modifier = Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 8.dp))
                            val next = neighbors?.nextId
                            if (next != null) {
                                FormButton("Ir para a próxima", Modifier.testTag("publications.detalhe.proxima")) { go(next) }
                            } else {
                                FormButton("Voltar para a lista") { dismiss() }
                            }
                        }
                    }
                    PublicationCaptainSection(
                        p = p,
                        zone = zone,
                        readOnly = readOnly,
                        canCreate = { t -> session.member?.canCreateActivity(t) == true },
                        onAdd = { type, prefill -> addType = PublicationActivityRequest(type, prefill) },
                    )
                    MatterSection(
                        p = p,
                        readOnly = readOnly,
                        changingMatter = changingMatter,
                        matterChoice = matterChoice,
                        linking = linking,
                        matterError = matterError,
                        onChange = { changingMatter = true; matterChoice = null; matterError = null },
                        onCancelChange = { changingMatter = false; matterChoice = null; matterError = null },
                        onChoice = { matterChoice = it },
                        onLink = { id -> scope.launch { link(id) } },
                    )
                    ActivitiesSection(
                        p = p,
                        zone = zone,
                        readOnly = readOnly,
                        suggestions = suggestions,
                        suggestionsLoading = suggestionsLoading,
                        canCreate = { t -> session.member?.canCreateActivity(t) == true },
                        onAssign = { showAssign = true },
                        onAdd = { addType = PublicationActivityRequest(it) },
                    )
                    TextSection(p, zone, listContext?.query, highlight) { highlight = it }
                    ActionsSection(
                        p = p,
                        readOnly = readOnly,
                        busy = busy,
                        onComplete = { requestComplete(p) },
                        onDiscard = { confirmDiscard = true },
                        onExclude = { confirmExclude = true },
                        onRestore = { scope.launch { act(PublicationBulkAction.RESTORE) } },
                    )
                }
            }
            error != null -> {
                val api = error as? ApiError
                if (api?.isNotFound == true || api?.isForbidden == true) {
                    StateMessageView("Publicação não encontrada", "Ela pode ter sido excluída do aplicativo ou você não tem acesso a ela.", "questionmark.folder")
                } else {
                    ErrorStateView(error) { load() }
                }
            }
            else -> LoadingStateView("Carregando publicação…")
        }
    }

    OrvyaSheet(visible = showAssign && p != null, onDismiss = { showAssign = false }, dismissEnabled = !assignLocked) {
        publication?.let { pub ->
            PublicationAssignSheet(pub, title = "Criar atividades", onLockChange = { assignLocked = it }, onClose = { showAssign = false; assignLocked = false }) {
                treated = PublicationBulkAction.COMPLETE
                scope.launch { refreshQuietly() }
            }
        }
    }
    OrvyaSheet(item = addType, onDismiss = { addType = null }) { request ->
        publication?.let { pub ->
            PublicationActivitySheet(pub, request.type, request.prefill) { scope.launch { refreshQuietly() } }
        }
    }
    OrvyaDialog(
        confirmComplete, { confirmComplete = false }, "Concluir sem criar atividades?", pendingMessage(),
        listOf(
            DialogButton("Concluir sem atividades") { scope.launch { act(PublicationBulkAction.COMPLETE) } },
            DialogButton("Voltar", DialogRole.CANCEL),
        ),
    )
    OrvyaDialog(
        confirmDiscard, { confirmDiscard = false }, "Dispensar publicação?", "Ela ficará na aba Dispensadas e poderá ser restaurada.",
        listOf(
            DialogButton("Dispensar") { scope.launch { act(PublicationBulkAction.DISCARD) } },
            DialogButton("Cancelar", DialogRole.CANCEL),
        ),
    )
    OrvyaDialog(
        confirmExclude, { confirmExclude = false }, "Esta publicação não é do escritório?",
        "Use quando ela chegou por engano (homônimo ou outro advogado). A publicação será excluída do aplicativo e não voltará nas próximas capturas. Esta ação não pode ser desfeita.",
        listOf(
            DialogButton("Excluir do aplicativo", DialogRole.DESTRUCTIVE) { scope.launch { act(PublicationBulkAction.EXCLUDE) } },
            DialogButton("Cancelar", DialogRole.CANCEL),
        ),
    )
}

private fun treatedText(action: PublicationBulkAction): String = when (action) {
    PublicationBulkAction.COMPLETE -> "Publicação concluída."
    PublicationBulkAction.DISCARD -> "Publicação dispensada. Ela fica na aba Dispensadas e pode ser restaurada."
    PublicationBulkAction.RESTORE -> "A publicação voltou para Recebidas."
    PublicationBulkAction.EXCLUDE -> "A publicação foi excluída do aplicativo."
}

@Composable
private fun HeaderSection(p: Publication, neighbors: PublicationNeighbors?, listStatus: PublicationStatus) {
    val n = neighbors
    val position = n?.position
    FormSection(footer = if (n != null && position != null && n.total > 0) "$position de ${n.total} na lista de ${listStatus.tabLabel.lowercase(BR.locale)}" else null) {
        FormRow {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    if (!p.journal.isNullOrEmpty()) Text(p.journal, style = Orvya.type.subheadline, color = Orvya.colors.graphite)
                    Spacer(Modifier.weight(1f))
                    val s = p.statusValue
                    if (s != null && s != PublicationStatus.RECEIVED) StatusBadge(s.label, s.tone)
                }
                p.processNumber?.let { number ->
                    SelectionContainer { Text(number, style = Orvya.type.body.monospacedDigits(), color = Orvya.colors.ink) }
                }
            }
        }
    }
}

@Composable
private fun MatterSection(
    p: Publication,
    readOnly: Boolean,
    changingMatter: Boolean,
    matterChoice: SuggestOption?,
    linking: Boolean,
    matterError: String?,
    onChange: () -> Unit,
    onCancelChange: () -> Unit,
    onChoice: (SuggestOption?) -> Unit,
    onLink: (String) -> Unit,
) {
    val c = Orvya.colors
    val open = p.statusValue != PublicationStatus.ASSIGNED
    val canLink = open && !readOnly
    val suggestion = if (p.matter == null && open) p.matterSuggestion else null
    val choosing = canLink && (changingMatter || (p.matter == null && suggestion == null))
    FormSection("Processo") {
        val m = p.matter
        if (m != null && !changingMatter) {
            RouteLink(AppRoute.Matter(m.id), Modifier.testTag("publications.detalhe.processo")) {
                Text(m.fullTitle(p.processNumber), style = Orvya.type.body, color = c.brandPrimary, modifier = Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 12.dp))
            }
            RowDivider()
            if (p.statusValue == PublicationStatus.RECEIVED) {
                PubNoteRow("Ao concluir, a publicação entra nos andamentos deste processo.")
            } else if (p.statusValue == PublicationStatus.ASSIGNED) {
                RouteLink(AppRoute.Matter(m.id, tab = "events")) {
                    Text(
                        "A publicação está nos andamentos do processo. Ver andamentos",
                        style = Orvya.type.footnote,
                        color = c.brandPrimary,
                        modifier = Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 12.dp),
                    )
                }
                RowDivider()
            }
            if (canLink) FormButton("Trocar processo", enabled = !linking) { onChange() }
        }
        if (suggestion != null && !changingMatter) {
            FormRow { Text(suggestion.fullTitle(p.processNumber), style = Orvya.type.body, color = c.brandPrimary) }
            if (canLink) {
                FormButton("Vincular a este processo", Modifier.testTag("publications.vincularSugerido"), enabled = !linking, loading = linking) { onLink(suggestion.id) }
                FormButton("Escolher outro", enabled = !linking) { onChange() }
            }
        }
        if (p.matter == null && suggestion == null && !choosing) {
            FormRow {
                Text(
                    if (p.statusValue == PublicationStatus.ASSIGNED) "Concluída sem processo vinculado." else "Esta publicação não está vinculada a um processo.",
                    style = Orvya.type.body,
                    color = c.graphite,
                )
            }
        }
        if (choosing) {
            if (p.matter == null && suggestion == null) {
                PubNoteRow("Vincule a publicação ao processo dela: ao concluir, ela entra nos andamentos do processo.")
            }
            EntityPicker(if (p.matter == null) "Processo" else "Novo processo", SuggestType.MATTER, matterChoice, onChoice, placeholder = "Título ou número")
            FieldErrorText(matterError, Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 4.dp))
            FormButton("Vincular", Modifier.testTag("publications.vincular"), enabled = matterChoice != null && !linking, loading = linking) {
                matterChoice?.let { onLink(it.id) }
            }
            if (p.matter != null || suggestion != null) {
                FormButton("Cancelar", enabled = !linking) { onCancelChange() }
            }
            val number = p.processNumber
            if (number != null && p.matter == null && suggestion == null) {
                PubNoteRow("Nenhum processo cadastrado com o número $number.")
            }
        }
    }
}

@Composable
private fun ActivitiesSection(
    p: Publication,
    zone: ZoneId,
    readOnly: Boolean,
    suggestions: List<PublicationSuggestion>?,
    suggestionsLoading: Boolean,
    canCreate: (ActivityType) -> Boolean,
    onAssign: () -> Unit,
    onAdd: (ActivityType) -> Unit,
) {
    val c = Orvya.colors
    val received = p.statusValue == PublicationStatus.RECEIVED
    val types = if (readOnly || p.statusValue == PublicationStatus.REJECTED) emptyList() else ActivityType.scheduled.filter(canCreate)
    val visible = p.activities ?: emptyList()
    val hidden = maxOf(0, p.activitiesCount - visible.size)
    FormSection(
        header = if (received && !suggestions.isNullOrEmpty()) "Sugestões a partir do texto" else "Atividades",
        footer = if (received && visible.isNotEmpty()) "As atividades já criadas aparecem acima; concluir registra a publicação no processo." else null,
    ) {
        if (received) {
            if (suggestionsLoading) {
                FormRow {
                    ProgressSpinner()
                    Spacer(Modifier.width(10.dp))
                    Text("Lendo prazos e datas do texto…", style = Orvya.type.footnote, color = c.graphite)
                }
            } else if (!suggestions.isNullOrEmpty()) {
                suggestions.forEach { s ->
                    FormRow {
                        Row(verticalAlignment = Alignment.Top) {
                            PubActivityTypeIcon(s.activityType)
                            Spacer(Modifier.width(10.dp))
                            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                Text(s.title, style = Orvya.type.subheadline, color = c.ink)
                                Text(
                                    "${s.activityType?.label ?: s.type} · ${PubDates.whenText(s.type, s.dueDate, s.startAt, false, zone)}",
                                    style = Orvya.type.caption.monospacedDigits(),
                                    color = if (s.type == ActivityType.DEADLINE.raw) c.statusDanger else c.graphite,
                                )
                                if (!s.reason.isNullOrEmpty()) Text(s.reason, style = Orvya.type.caption, color = c.graphite, maxLines = 3)
                            }
                        }
                    }
                }
            }
            if (!readOnly) {
                val n = suggestions?.size ?: 0
                FormRow(Modifier.testTag("publications.criarAtividades"), onClick = onAssign, enabled = !suggestionsLoading) {
                    Text(
                        when (n) {
                            0 -> "Criar atividades e concluir"
                            1 -> "Revisar e criar a atividade"
                            else -> "Revisar e criar as $n atividades"
                        },
                        style = Orvya.type.body.w(FontWeight.SemiBold),
                        color = if (suggestionsLoading) c.graphite else c.brandPrimary,
                    )
                }
            }
        }
        visible.forEach { a ->
            val label = "${a.activityType?.label ?: a.type}: ${a.title}"
            RouteLink(AppRoute.Activity(a.id), Modifier.a11yLabel(label)) {
                Row(Modifier.weight(1f).padding(horizontal = OrvyaLayout.margin, vertical = 11.dp), verticalAlignment = Alignment.Top) {
                    PubActivityTypeIcon(a.activityType)
                    Spacer(Modifier.width(10.dp))
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        Text(
                            a.title,
                            style = Orvya.type.subheadline,
                            color = c.ink,
                            textDecoration = if (a.status != "OPEN") TextDecoration.LineThrough else null,
                        )
                        Text(
                            listOfNotNull(PubDates.whenText(a.type, a.dueDate, a.startAt, a.allDay, zone), a.responsibleName).joinToString(" · "),
                            style = Orvya.type.caption.monospacedDigits(),
                            color = c.graphite,
                        )
                    }
                    if (a.status == "DONE") StatusBadge("Concluída", StatusTone.SUCCESS)
                    if (a.status == "CANCELED") StatusBadge("Cancelada", StatusTone.DANGER)
                }
            }
            RowDivider()
        }
        if (!received && visible.isEmpty() && hidden == 0) {
            FormRow { Text("Nenhuma atividade criada a partir desta publicação.", style = Orvya.type.body, color = c.graphite) }
        }
        if (hidden > 0) {
            PubNoteRow(if (hidden == 1) "Mais 1 atividade que você não tem acesso para ver." else "Mais $hidden atividades que você não tem acesso para ver.")
        }
        if (types.isNotEmpty()) {
            MenuButton(
                types.map { t -> MenuItem(t.label, icon = t.pubSymbol) { onAdd(t) } },
                Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 10.dp),
            ) { openMenu ->
                // Campo cinza de adicionar, sem o texto azul de link.
                AddFieldButton(
                    if (received) "Adicionar sem concluir" else "Adicionar atividade",
                    icon = "plus",
                    modifier = Modifier.testTag("publications.adicionarAtividade")
                        .a11yLabel(if (received) "Adicionar atividade sem concluir a publicação" else "Adicionar atividade"),
                ) { openMenu() }
            }
        }
    }
}

@Composable
private fun TextSection(p: Publication, zone: ZoneId, query: String?, highlight: Boolean, onHighlight: (Boolean) -> Unit) {
    val c = Orvya.colors
    val text = remember(p.content) { PubText.plain(p.content) }
    val hasRules = remember(text) { PubText.marks(text, null, true).isNotEmpty() }
    FormSection("Texto da publicação") {
        InfoRow(if (p.source == "DJEN") "Disponibilizada em" else "Data da publicação", BR.date(p.publishedAt, zone))
        InfoRow("Diário", p.journal)
        InfoRow("Origem", p.sourceLabel)
        p.search?.let { s ->
            InfoRow("Pesquisa", listOfNotNull(s.name, s.oabNumber?.let { "OAB/${s.oabUf ?: ""} $it" }).joinToString(" · "))
        }
        InfoRow("Recebida em", p.createdAt?.let { BR.dateTime(it, zone) })
        val who = p.treatedByName
        val at = p.treatedAt
        if (who != null && at != null && p.statusValue != PublicationStatus.RECEIVED) {
            InfoRow(if (p.statusValue == PublicationStatus.ASSIGNED) "Concluída por" else "Dispensada por", "$who em ${BR.dateTime(at, zone)}")
        }
        if (text.isEmpty()) {
            FormRow { Text("Conteúdo da publicação não informado.", style = Orvya.type.body, color = c.graphite) }
        } else {
            if (hasRules) {
                FormToggle("Destacar prazos e datas", highlight, onHighlight, Modifier.testTag("publications.destacar"))
            }
            val annotated = remember(text, query, highlight, c) { PubText.highlighted(text, query, highlight, c.statusDanger, c.brandPrimary) }
            SelectionContainer(Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 12.dp).testTag("publications.texto")) {
                Text(annotated, style = Orvya.type.body.copy(lineHeight = 26.sp), color = c.ink)
            }
            RowDivider()
        }
    }
}

@Composable
private fun ActionsSection(
    p: Publication,
    readOnly: Boolean,
    busy: PublicationBulkAction?,
    onComplete: () -> Unit,
    onDiscard: () -> Unit,
    onExclude: () -> Unit,
    onRestore: () -> Unit,
) {
    @Composable
    fun ActionButton(title: String, action: PublicationBulkAction, tag: String, prominent: Boolean = false, destructive: Boolean = false, perform: () -> Unit) {
        val c = Orvya.colors
        FormRow(Modifier.testTag(tag), onClick = if (busy == null) perform else null) {
            Box(Modifier.weight(1f), contentAlignment = Alignment.Center) {
                if (busy == action) {
                    ProgressSpinner()
                } else {
                    Text(
                        title,
                        style = Orvya.type.body.w(if (prominent) FontWeight.SemiBold else FontWeight.Normal),
                        color = when {
                            busy != null -> c.graphite
                            destructive -> c.statusDanger
                            else -> c.brandPrimary
                        },
                    )
                }
            }
        }
    }
    val m = p.matter
    if (!readOnly) {
        FormSection {
            when (p.statusValue ?: PublicationStatus.ASSIGNED) {
                PublicationStatus.RECEIVED -> {
                    ActionButton("Concluir", PublicationBulkAction.COMPLETE, "publications.concluir", prominent = true, perform = onComplete)
                    ActionButton("Dispensar", PublicationBulkAction.DISCARD, "publications.dispensar", perform = onDiscard)
                    ActionButton("Não é do escritório", PublicationBulkAction.EXCLUDE, "publications.naoEDoEscritorio", destructive = true, perform = onExclude)
                }
                PublicationStatus.REJECTED -> {
                    ActionButton("Restaurar", PublicationBulkAction.RESTORE, "publications.restaurar", prominent = true, perform = onRestore)
                    ActionButton("Não é do escritório", PublicationBulkAction.EXCLUDE, "publications.naoEDoEscritorio", destructive = true, perform = onExclude)
                }
                PublicationStatus.ASSIGNED -> {
                    if (m != null) {
                        SeeInMatter(m.id)
                    } else {
                        FormRow { Text("Concluída sem processo vinculado.", style = Orvya.type.body, color = Orvya.colors.graphite) }
                    }
                }
            }
        }
    } else if (p.statusValue == PublicationStatus.ASSIGNED && m != null) {
        FormSection { SeeInMatter(m.id) }
    }
}

@Composable
private fun SeeInMatter(matterId: String) {
    RouteLink(AppRoute.Matter(matterId, tab = "events")) {
        Text("Ver no processo", style = Orvya.type.body, color = Orvya.colors.brandPrimary, modifier = Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 12.dp))
    }
    RowDivider()
}
