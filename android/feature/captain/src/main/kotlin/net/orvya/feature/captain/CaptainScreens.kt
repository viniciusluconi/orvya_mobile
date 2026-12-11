package net.orvya.feature.captain

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.view.WindowManager
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.LifecycleResumeEffect
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import net.orvya.core.captain.CaptainAccess
import net.orvya.core.nav.AppRoute
import net.orvya.core.nav.LocalNavigator
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.nav.ScreenSearch
import net.orvya.core.nav.TopBarIconButton
import net.orvya.core.nav.TopBarMenuButton
import net.orvya.core.nav.rememberDismiss
import net.orvya.core.nav.rememberRouteOpener
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.w
import net.orvya.core.ui.ActionIconButton
import net.orvya.core.ui.BannerView
import net.orvya.core.ui.ConfirmDeleteDialog
import net.orvya.core.ui.DialogButton
import net.orvya.core.ui.DialogRole
import net.orvya.core.ui.EmptyStateView
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.ListRow
import net.orvya.core.ui.LoadingStateView
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.OrvyaDialog
import net.orvya.core.ui.OrvyaDivider
import net.orvya.core.ui.OrvyaTextInput
import net.orvya.core.ui.PromptDialog
import net.orvya.core.ui.RefreshBox
import net.orvya.core.ui.RowDivider
import net.orvya.core.ui.StateMessageView
import net.orvya.core.ui.fieldBackground
import net.orvya.core.ui.pressDim
import net.orvya.core.ui.sfIcon
import net.orvya.kit.BR
import net.orvya.kit.CaptainAccountView
import net.orvya.kit.CaptainApproval
import net.orvya.kit.CaptainChat
import net.orvya.kit.CaptainChatConfig
import net.orvya.kit.CaptainDecision
import net.orvya.kit.CaptainErrors
import net.orvya.kit.CaptainMentionItem
import net.orvya.kit.CaptainMessage
import net.orvya.kit.CaptainProposal
import net.orvya.kit.CaptainService
import net.orvya.kit.OfficeAction
import net.orvya.kit.SaoPaulo
import net.orvya.kit.can

/** Abre as rotas a partir do chat (empilha na folha do Captain). */
@Composable
internal fun rememberCaptainOpener(): (AppRoute) -> Unit = rememberRouteOpener()

/** Máximo de itens citados com @ numa mensagem (o servidor recusa mais). */
private const val MAX_MENTIONS = 6

/**
 * Sigilo: a tela do Captain não aparece em capturas nem na prévia dos apps recentes (FLAG_SECURE), porque mostra dados de
 * processos e clientes.
 */
@Composable
private fun SecureScreen() {
    val context = LocalContext.current
    DisposableEffect(context) {
        val window = context.findActivity()?.window
        window?.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        onDispose { window?.clearFlags(WindowManager.LayoutParams.FLAG_SECURE) }
    }
}

private tailrec fun Context.findActivity(): Activity? = when (this) {
    is Activity -> this
    is ContextWrapper -> baseContext.findActivity()
    else -> null
}

private fun Context.isOnline(): Boolean {
    val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager ?: return true
    val caps = cm.getNetworkCapabilities(cm.activeNetwork) ?: return false
    return caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
}

/** Lista de conversas do Captain (Menu › Captain e o botão do topo das abas). */
@Composable
internal fun CaptainHomeScreen() {
    SecureScreen()
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val navigator = LocalNavigator.current
    val scope = rememberCoroutineScope()
    val service = remember(session.client) { CaptainService(session.client) }
    val isAdmin = session.member?.can(OfficeAction.ADMIN_ACCESS) == true
    var config by remember(session.contextVersion) { mutableStateOf<CaptainChatConfig?>(null) }
    var chats by remember(session.contextVersion) { mutableStateOf<List<CaptainChat>?>(null) }
    var error by remember { mutableStateOf<Throwable?>(null) }
    var search by remember { mutableStateOf("") }
    var usage by remember { mutableStateOf<CaptainAccountView?>(null) }
    var renaming by remember { mutableStateOf<CaptainChat?>(null) }
    var deleting by remember { mutableStateOf<CaptainChat?>(null) }
    var showSetup by remember { mutableStateOf(false) }
    val zone = session.me?.timeZone ?: SaoPaulo

    suspend fun load() {
        try {
            if (config == null) config = service.chatConfig().also { CaptainAccess.update(it.status) }
            chats = service.chats(search.ifBlank { null })
            error = null
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            if (chats == null) error = e else toasts.error(CaptainErrors.message(e))
        }
    }

    LaunchedEffect(session.contextVersion, search) {
        if (search.isNotEmpty()) delay(300)
        load()
    }
    LaunchedEffect(isAdmin) {
        if (isAdmin) usage = runCatching { service.account() }.getOrNull()
    }
    // De volta de uma conversa: a lista mostra o título e a ordem novos.
    LifecycleResumeEffect(Unit) {
        scope.launch { if (chats != null) load() }
        onPauseOrDispose { }
    }

    fun openChat(id: String?) = navigator.push { CaptainConversationScreen(AppRoute.Captain(chatId = id, newChat = id == null)) { scope.launch { load() } } }

    val status = config?.status ?: CaptainAccess.status
    OrvyaScreen(
        title = "Captain",
        titleContent = { net.orvya.core.ui.CaptainLogo(style = Orvya.type.barTitle, beta = true) },
        search = ScreenSearch(search, { search = it }, "Buscar nas conversas"),
        actions = {
            if (isAdmin) TopBarIconButton("gearshape", "Configurar o Captain", Modifier.testTag("captain.configurar")) { showSetup = true }
            if (status?.usable == true) TopBarIconButton("square.and.pencil", "Nova conversa", Modifier.testTag("captain.nova")) { openChat(null) }
        },
    ) {
        val list = chats
        when {
            error != null && list == null -> ErrorStateView(error!!) { load() }
            list == null -> LoadingStateView("Carregando conversas…")
            status != null && !status.usable -> StateMessageView(
                "Captain indisponível",
                status.reason ?: "O Captain não está disponível no plano do escritório.",
                "sparkles",
            )
            else -> RefreshBox({ load() }) {
                LazyColumn(Modifier.fillMaxSize().testTag("captain.conversas")) {
                    status?.takeIf { !it.ready }?.let {
                        item(key = "notReady") { BannerView(it.reason ?: "O Captain está indisponível no momento. Tente mais tarde.", modifier = Modifier.padding(OrvyaLayout.margin)) }
                    }
                    usage?.usage?.let { u ->
                        item(key = "usage") {
                            Text(
                                "Respostas do Captain em ${u.month.takeLast(2)}/${u.month.take(4)}: ${BR.integer(u.actions)} de ${BR.integer(u.includedActions)} incluídas no plano" +
                                    (if (u.extraActions > 0) ", ${BR.integer(u.extraActions)} extras" else "") +
                                    ". Respostas extras se contratam no Orvya pelo computador.",
                                style = Orvya.type.footnote,
                                color = Orvya.colors.graphite,
                                modifier = Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 12.dp).testTag("captain.consumo"),
                            )
                        }
                    }
                    if (list.isEmpty()) {
                        item(key = "empty") {
                            Box(Modifier.fillParentMaxSize()) {
                                if (search.isNotEmpty()) EmptyStateView("Nenhuma conversa encontrada", icon = "magnifyingglass")
                                else StateMessageView(
                                    "Pergunte ao Captain",
                                    "Prazos da semana, resumo de um processo, triagem das publicações, minutas e mensagens para o cliente. As respostas usam os dados do escritório que você pode ver.",
                                    "sparkles",
                                ) {
                                    net.orvya.core.ui.PillButton("Nova conversa", Modifier.padding(top = 8.dp).testTag("captain.nova.vazio"), icon = "square.and.pencil") { openChat(null) }
                                }
                            }
                        }
                    }
                    items(list, key = { it.id }) { c ->
                        ListRow(
                            Modifier.testTag("captain.conversa"),
                            onClick = { openChat(c.id) },
                            actions = listOf(
                                MenuItem(if (c.pinned) "Desafixar" else "Fixar", icon = "pin") {
                                    scope.launch {
                                        try {
                                            service.pin(c.id, !c.pinned)
                                            load()
                                        } catch (e: CancellationException) {
                                            throw e
                                        } catch (e: Throwable) {
                                            toasts.error(CaptainErrors.message(e))
                                        }
                                    }
                                },
                                MenuItem("Renomear", icon = "pencil") { renaming = c },
                                MenuItem("Excluir", icon = "trash", destructive = true, dividerBefore = true) { deleting = c },
                            ),
                        ) {
                            if (c.pinned) {
                                Icon(sfIcon("pin"), contentDescription = "Fixada", tint = Orvya.colors.graphite, modifier = Modifier.size(16.dp))
                                Spacer(Modifier.width(8.dp))
                            }
                            Column(Modifier.weight(1f)) {
                                Text(c.title.ifBlank { "Conversa" }, style = Orvya.type.body, color = Orvya.colors.ink, maxLines = 2, overflow = TextOverflow.Ellipsis)
                                (c.lastMessageAt ?: c.createdAt)?.let { Text(BR.dateTime(it, zone), style = Orvya.type.caption, color = Orvya.colors.graphite) }
                            }
                        }
                        RowDivider()
                    }
                }
            }
        }
    }
    PromptDialog(
        visible = renaming != null,
        onDismiss = { renaming = null },
        title = "Renomear conversa",
        placeholder = "Título",
        initial = renaming?.title ?: "",
        confirmTitle = "Salvar",
    ) { title ->
        val c = renaming ?: return@PromptDialog
        renaming = null
        if (title.isBlank()) return@PromptDialog
        scope.launch {
            try {
                service.rename(c.id, title)
                load()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Throwable) {
                toasts.error(CaptainErrors.message(e))
            }
        }
    }
    ConfirmDeleteDialog(
        visible = deleting != null,
        onDismiss = { deleting = null },
        title = "Excluir conversa?",
        message = "A conversa e os anexos dela saem do Orvya. Esta ação não pode ser desfeita.",
    ) {
        val c = deleting ?: return@ConfirmDeleteDialog
        deleting = null
        scope.launch {
            try {
                service.remove(c.id)
                toasts.success("Conversa excluída.")
                load()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Throwable) {
                toasts.error(CaptainErrors.message(e))
            }
        }
    }
    OrvyaDialog(
        showSetup, { showSetup = false }, "Configurar o Captain no computador",
        "Funcionalidades, quem usa, teto do mês, base de conhecimento, assistentes, ferramentas e a triagem automática das publicações se configuram no Orvya pelo computador, em Configurações › Captain.",
        listOf(DialogButton("OK", DialogRole.CANCEL)),
    )
}

/**
 * Uma conversa do Captain, nova (`chatId` nulo, já preparada pela rota com a habilidade, o item citado e o rascunho) ou
 * guardada. A resposta chega em tempo real; enviar fica bloqueado enquanto ela chega.
 */
@Composable
internal fun CaptainConversationScreen(route: AppRoute.Captain, onChanged: () -> Unit = {}) {
    SecureScreen()
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val context = LocalContext.current
    val open = rememberCaptainOpener()
    val scope = rememberCoroutineScope()
    val service = remember(session.client) { CaptainService(session.client) }
    val model = remember(route) { CaptainChatModel(service, scope, route.chatId) }
    var config by remember { mutableStateOf<CaptainChatConfig?>(null) }
    var draft by remember(route) { mutableStateOf(route.draft ?: "") }
    var skill by remember(route) { mutableStateOf(route.skill) }
    var mentions by remember(route) {
        mutableStateOf(route.mention?.let { listOf(CaptainMentionItem(it.type, it.id, it.label)) } ?: emptyList())
    }
    var picking by remember { mutableStateOf(false) }
    var confirmRedo by remember { mutableStateOf(false) }
    val decisions = remember { mutableStateOf<Map<String, Boolean>>(emptyMap()) }
    val listState = rememberLazyListState()

    LaunchedEffect(route) {
        config = runCatching { service.chatConfig() }.getOrNull()?.also { CaptainAccess.update(it.status) }
        model.load()
    }
    // De volta ao app depois de a conexão cair no meio da resposta: relê a conversa (o servidor guardou até ali).
    LifecycleResumeEffect(model) {
        if (model.interrupted && !model.streaming) scope.launch { model.load() }
        onPauseOrDispose { }
    }
    LaunchedEffect(model.restoreDraft) {
        model.restoreDraft?.let { if (draft.isBlank()) draft = it }
        model.restoreDraft = null
    }
    val count = model.messages.size + (if (model.live != null && model.liveId == CaptainChatModel.LIVE_ID) 1 else 0)
    LaunchedEffect(count, model.live?.parts?.size, model.live?.content?.length) {
        if (count > 0) runCatching { listState.animateScrollToItem(count - 1) }
    }

    val status = config?.status ?: CaptainAccess.status
    val skills = config?.skills ?: emptyList()
    val skillById = skills.associateBy { it.id }
    val canSend = status?.canRun("copilot") != false

    fun submit() {
        if (!context.isOnline()) {
            model.error = "Sem conexão. O Captain precisa de internet, e a pergunta não fica guardada para enviar depois."
            return
        }
        if (draft.isBlank() && skill == null) return
        if (model.send(draft, skill, mentions)) {
            draft = ""
            skill = null
            mentions = emptyList()
            decisions.value = emptyMap()
            onChanged()
        }
    }

    fun decide(m: CaptainMessage, a: CaptainApproval, approved: Boolean) {
        val callId = a.callId ?: return
        val chosen = decisions.value + (callId to approved)
        decisions.value = chosen
        val pending = (m.parts.mapNotNull { it.approval }).filter { it.pending }
        // Com vários cartões na mesma resposta, envia quando todos tiverem decisão.
        if (pending.all { it.callId in chosen }) {
            if (!context.isOnline()) {
                model.error = "Sem conexão. Responda à confirmação quando a internet voltar."
                return
            }
            model.decide(m, pending.map { CaptainDecision(it.callId!!, chosen[it.callId] == true) })
        }
    }

    fun proposal(p: CaptainProposal) {
        open(
            AppRoute.ActivityDraft(
                type = p.type, title = p.title, titleItemId = p.titleItemId, date = p.date, time = p.time,
                matterId = p.matterId, matterTitle = p.matterTitle, description = p.description,
            ),
        )
    }

    val chosenSkill = skill?.let { skillById[it] }
    val chatTitle = model.chat?.title?.ifBlank { null }
    OrvyaScreen(
        title = chatTitle ?: "Captain",
        // Conversa nova (sem título ainda): o logotipo do Captain com o selo Beta, como no cabeçalho do chat do web.
        titleContent = if (chatTitle == null) ({ net.orvya.core.ui.CaptainLogo(style = Orvya.type.barTitle, beta = true) }) else null,
        actions = {
            // Aberta direto (botão do Captain na barra de abas, links): as conversas guardadas ficam a um toque.
            val stack = LocalNavigator.current
            if (!stack.canPop) TopBarIconButton("list.bullet", "Conversas", Modifier.testTag("captain.conversas.abrir")) { stack.push { CaptainHomeScreen() } }
            val lastAssistant = model.messages.lastOrNull()?.takeIf { !it.isUser }
            if (model.chatId != null && lastAssistant != null && !model.streaming) {
                TopBarMenuButton(
                    "ellipsis", "Mais ações",
                    listOf(MenuItem("Gerar de novo", icon = "arrow.clockwise") { confirmRedo = true }),
                    Modifier.testTag("captain.conversa.mais"),
                )
            }
        },
    ) {
        Column(Modifier.fillMaxSize().background(Orvya.colors.canvas)) {
            Box(Modifier.weight(1f).fillMaxWidth()) {
                when {
                    model.loading -> LoadingStateView("Carregando conversa…")
                    model.loadError != null -> ErrorStateView(model.loadError!!) { model.load() }
                    model.messages.isEmpty() && model.live == null -> Column(
                        Modifier.fillMaxSize().padding(OrvyaLayout.margin),
                        verticalArrangement = Arrangement.Center,
                        horizontalAlignment = Alignment.CenterHorizontally,
                    ) {
                        // A conversa vazia do web: o emblema animado e "Comece a usar o Captain, <nome>".
                        net.orvya.core.ui.CaptainEmblem(56.dp)
                        Spacer(Modifier.size(16.dp))
                        val first = session.me?.user?.let { u -> u.nickname?.ifBlank { null } ?: u.name.trim().substringBefore(' ') }?.ifBlank { null }
                        Text(
                            "Comece a usar o Captain" + (first?.let { ", $it" } ?: ""),
                            style = Orvya.type.body.w(FontWeight.Medium),
                            color = Orvya.colors.ink,
                            textAlign = TextAlign.Center,
                        )
                        Spacer(Modifier.size(4.dp))
                        Text(
                            "Precisa de um resumo do processo, quer conferir os prazos da semana ou redigir uma minuta? Cite processos, contatos e publicações com @. Cada resposta usa 1 resposta do Captain do mês.",
                            style = Orvya.type.footnote,
                            color = Orvya.colors.graphite,
                            textAlign = TextAlign.Center,
                        )
                    }
                    else -> LazyColumn(
                        Modifier.fillMaxSize().testTag("captain.mensagens"),
                        state = listState,
                        contentPadding = PaddingValues(OrvyaLayout.margin),
                        verticalArrangement = Arrangement.spacedBy(14.dp),
                    ) {
                        items(model.messages, key = { it.id }) { m ->
                            val shown = if (model.liveId == m.id) model.live ?: m else m
                            if (shown.isUser) {
                                CaptainUserBubble(shown, shown.skill?.let { skillById[it]?.label ?: it })
                            } else {
                                CaptainAssistantMessage(
                                    shown, live = model.liveId == m.id, canAct = !model.streaming && canSend,
                                    onDecide = { a, ok -> decide(shown, a, ok) },
                                    onProposal = { proposal(it) },
                                )
                            }
                        }
                        val live = model.live
                        if (live != null && model.liveId == CaptainChatModel.LIVE_ID) {
                            item(key = CaptainChatModel.LIVE_ID) {
                                CaptainAssistantMessage(live, live = true, canAct = false, onDecide = { _, _ -> }, onProposal = { proposal(it) })
                            }
                        }
                    }
                }
            }
            OrvyaDivider()
            model.error?.let {
                Text(it, style = Orvya.type.footnote, color = Orvya.colors.statusDanger, modifier = Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin).padding(top = 6.dp).testTag("captain.erro"))
            }
            if (status != null && !status.usable) {
                Text(status.reason ?: "O Captain não está disponível.", style = Orvya.type.footnote, color = Orvya.colors.graphite, modifier = Modifier.padding(OrvyaLayout.margin))
            } else {
                // Habilidades do / como atalhos acima do teclado.
                if (skills.isNotEmpty() && chosenSkill == null && !model.streaming) {
                    LazyRow(
                        Modifier.fillMaxWidth().testTag("captain.habilidades"),
                        contentPadding = PaddingValues(horizontal = OrvyaLayout.margin, vertical = 6.dp),
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        items(skills, key = { it.id }) { s -> Chip(s.label, "sparkles") { skill = s.id } }
                    }
                }
                if (chosenSkill != null || mentions.isNotEmpty()) {
                    LazyRow(
                        Modifier.fillMaxWidth(),
                        contentPadding = PaddingValues(horizontal = OrvyaLayout.margin, vertical = 6.dp),
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        chosenSkill?.let { s -> item(key = "skill") { Chip("/ ${s.label}", "xmark", selected = true) { skill = null } } }
                        items(mentions, key = { "${it.type}:${it.id}" }) { m -> Chip("@ ${m.label}", "xmark", selected = true) { mentions = mentions - m } }
                    }
                }
                Row(Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 8.dp), verticalAlignment = Alignment.Bottom) {
                    ActionIconButton("at", "Citar um item com @", Modifier.testTag("captain.citar"), enabled = mentions.size < MAX_MENTIONS && !model.streaming) { picking = true }
                    Row(Modifier.weight(1f).fieldBackground().padding(vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                        OrvyaTextInput(
                            draft,
                            { v ->
                                // "@" digitado abre a escolha do item (como no web), sem deixar o @ no texto.
                                if (v.length == draft.length + 1 && v.endsWith("@") && mentions.size < MAX_MENTIONS) {
                                    draft = v.dropLast(1)
                                    picking = true
                                } else {
                                    draft = v
                                }
                            },
                            chosenSkill?.placeholder?.ifBlank { null } ?: "Pergunte ao Captain",
                            Modifier.weight(1f).testTag("captain.mensagem"),
                            singleLine = false,
                            maxLines = 6,
                        )
                    }
                    if (model.streaming) {
                        ActionIconButton("stop.circle", "Interromper a resposta", Modifier.testTag("captain.parar")) { model.stop() }
                    } else {
                        ActionIconButton(
                            "paperplane.fill",
                            "Enviar",
                            Modifier.testTag("captain.enviar"),
                            enabled = canSend && (draft.isNotBlank() || chosenSkill != null),
                        ) { submit() }
                    }
                }
            }
        }
    }

    OrvyaSheet(visible = picking, onDismiss = { picking = false }) {
        MentionPicker(service, config?.mentionTypes ?: listOf("matter", "contact", "activity", "document", "publication"), skill?.let { skillById[it]?.mention }) { item ->
            picking = false
            if (mentions.none { it.type == item.type && it.id == item.id }) mentions = (mentions + item).take(MAX_MENTIONS)
        }
    }
    OrvyaDialog(
        confirmRedo, { confirmRedo = false }, "Gerar a resposta de novo?",
        "A resposta atual sai da conversa e o Captain responde outra vez. Isso usa mais 1 resposta do Captain do mês.",
        listOf(
            DialogButton("Gerar de novo") {
                if (!context.isOnline()) model.error = "Sem conexão. O Captain precisa de internet." else model.regenerate()
            },
            DialogButton("Cancelar", DialogRole.CANCEL),
        ),
    )
}

@Composable
private fun Chip(title: String, icon: String, selected: Boolean = false, onClick: () -> Unit) {
    val c = Orvya.colors
    Row(
        Modifier.clip(CircleShape).background(if (selected) c.blue100 else c.soft).pressDim(onClick = onClick).padding(horizontal = 12.dp, vertical = 7.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (!selected) {
            Icon(sfIcon(icon), contentDescription = null, tint = c.aiViolet, modifier = Modifier.size(14.dp))
            Spacer(Modifier.width(6.dp))
        }
        Text(title, style = Orvya.type.subheadline, color = c.ink, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.widthIn(max = 220.dp))
        if (selected) {
            Spacer(Modifier.width(6.dp))
            Icon(sfIcon(icon), contentDescription = "Remover", tint = c.graphite, modifier = Modifier.size(14.dp))
        }
    }
}

/** Escolha do item citado com @: o tipo e a busca (`chat/mentions`). */
@Composable
private fun MentionPicker(service: CaptainService, types: List<String>, preferred: String?, onPick: (CaptainMentionItem) -> Unit) {
    val dismiss = rememberDismiss()
    var type by remember { mutableStateOf(preferred?.takeIf { it in types } ?: types.firstOrNull()) }
    var query by remember { mutableStateOf("") }
    var items by remember { mutableStateOf<List<CaptainMentionItem>?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(type, query) {
        if (query.isNotEmpty()) delay(300)
        try {
            items = service.mentions(query.ifBlank { null }, type)
            error = null
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            error = CaptainErrors.message(e)
        }
    }
    OrvyaScreen(title = "Citar com @", navigationIcon = net.orvya.core.nav.NavIcon.Close("Fechar", dismiss)) {
        Column(Modifier.fillMaxSize()) {
            LazyRow(
                contentPadding = PaddingValues(horizontal = OrvyaLayout.margin, vertical = 8.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                items(types, key = { it }) { t -> Chip(CaptainMentionItem.TYPE_LABELS[t] ?: t, CaptainMentionItem.TYPE_ICONS[t] ?: "tray", selected = t == type) { type = t } }
            }
            Row(Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin).fieldBackground().padding(vertical = 10.dp)) {
                OrvyaTextInput(query, { query = it }, "Buscar", Modifier.fillMaxWidth().testTag("captain.citar.busca"))
            }
            error?.let { Text(it, style = Orvya.type.footnote, color = Orvya.colors.statusDanger, modifier = Modifier.padding(OrvyaLayout.margin)) }
            val list = items
            when {
                list == null -> LoadingStateView()
                list.isEmpty() -> EmptyStateView("Nada encontrado", icon = "magnifyingglass")
                else -> LazyColumn(Modifier.fillMaxSize()) {
                    items(list, key = { "${it.type}:${it.id}" }) { item ->
                        ListRow(Modifier.testTag("captain.citar.item"), onClick = { onPick(item) }) {
                            Icon(sfIcon(CaptainMentionItem.TYPE_ICONS[item.type] ?: "tray"), contentDescription = null, tint = Orvya.colors.icon, modifier = Modifier.size(20.dp))
                            Spacer(Modifier.width(12.dp))
                            Column(Modifier.weight(1f)) {
                                Text(item.label, style = Orvya.type.body, color = Orvya.colors.ink, maxLines = 2, overflow = TextOverflow.Ellipsis)
                                item.sublabel?.takeIf { it.isNotBlank() }?.let { Text(it, style = Orvya.type.caption, color = Orvya.colors.graphite, maxLines = 1, overflow = TextOverflow.Ellipsis) }
                            }
                        }
                        RowDivider()
                    }
                }
            }
        }
    }
}
