package net.orvya.feature.captain

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.view.WindowManager
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.scrollBy
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.interaction.DragInteraction
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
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
import net.orvya.core.nav.NavIcon
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.nav.ScreenSearch
import net.orvya.core.nav.TopBarIconButton
import net.orvya.core.nav.rememberDismiss
import net.orvya.core.nav.rememberRouteOpener
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.w
import net.orvya.core.ui.BannerView
import net.orvya.core.ui.CaptainEmblem
import net.orvya.core.ui.CaptainLogo
import net.orvya.core.ui.ConfirmDeleteDialog
import net.orvya.core.ui.DialogButton
import net.orvya.core.ui.DialogRole
import net.orvya.core.ui.EmptyStateView
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.ListRow
import net.orvya.core.ui.LoadingStateView
import net.orvya.core.ui.MenuButton
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.OrvyaDialog
import net.orvya.core.ui.OrvyaDivider
import net.orvya.core.ui.OrvyaTextInput
import net.orvya.core.ui.PillButton
import net.orvya.core.ui.PromptDialog
import net.orvya.core.ui.RefreshBox
import net.orvya.core.ui.RowDivider
import net.orvya.core.ui.StateMessageView
import net.orvya.core.ui.TextLinkButton
import net.orvya.core.ui.fieldBackground
import net.orvya.core.ui.pressDim
import net.orvya.core.ui.sectionHeader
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
import net.orvya.kit.CaptainSkill
import net.orvya.kit.OfficeAction
import net.orvya.kit.SaoPaulo
import net.orvya.kit.can

/** Abre as rotas a partir do chat (empilha na folha do Captain). */
@Composable
internal fun rememberCaptainOpener(): (AppRoute) -> Unit = rememberRouteOpener()

/** Máximo de itens citados com @ numa mensagem (o servidor recusa mais). */
private const val MAX_MENTIONS = 6

/** Habilidades sugeridas na conversa vazia, nesta ordem (as que a configuração trouxer; na falta, as primeiras). */
private val SUGGESTED_SKILLS = listOf("agenda", "resumo", "publicacoes", "minuta")

/** Ícone de cada habilidade (o nome do SF Symbol do iPhone; o desenho é o equivalente do catálogo). */
private val SKILL_ICONS = mapOf(
    "resumo" to "doc.text.magnifyingglass",
    "agenda" to "calendar",
    "publicacoes" to "doc.text",
    "audiencia" to "building.columns",
    "cliente" to "person.crop.circle",
    "explicar" to "person.wave.2",
    "pesquisa" to "books.vertical",
    "minuta" to "doc.plaintext",
    "email" to "envelope",
    "revisar" to "checkmark.circle",
    "prazo" to "calendar.badge.clock",
    "tarefas" to "checklist",
    "financeiro" to "dollarsign.circle",
)

internal fun skillIcon(id: String): String = SKILL_ICONS[id] ?: "wand.and.stars"

/** Até 4 sugestões: as de [SUGGESTED_SKILLS] que existirem e, completando, as primeiras das demais. */
internal fun suggestedSkills(skills: List<CaptainSkill>): List<CaptainSkill> {
    val byId = skills.associateBy { it.id }
    val first = SUGGESTED_SKILLS.mapNotNull { byId[it] }
    return (first + skills.filter { s -> first.none { it.id == s.id } }).take(4)
}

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

/**
 * A conversa aberta na tela: a da rota e, depois, a escolhida em "Conversas" ou uma nova ("Nova conversa"), no mesmo
 * lugar. `nonce` troca a conversa mesmo quando o pedido se repete (duas conversas novas seguidas). `title`: o título já
 * conhecido (escolhida na lista), mostrado enquanto ela carrega.
 */
private data class ChatTarget(val route: AppRoute.Captain, val nonce: Int = 0, val title: String? = null)

/**
 * Conversa do Captain, a tela de todas as entradas (barra inferior, botão do topo das abas, Menu e "Perguntar ao Captain"
 * dos detalhes): nova, em branco (com o item citado e a habilidade, quando vem de um detalhe; nada é enviado sem a pessoa
 * tocar em Enviar), ou a guardada (`chatId`). No topo, só os botões padrão do app: o voltar, "Conversas" (as guardadas, numa
 * folha) e "Nova conversa". A resposta chega em tempo real; enviar fica bloqueado enquanto ela chega.
 */
@Composable
internal fun CaptainConversationScreen(route: AppRoute.Captain) {
    SecureScreen()
    val session = LocalSession.current
    val context = LocalContext.current
    val open = rememberCaptainOpener()
    val scope = rememberCoroutineScope()
    val service = remember(session.client) { CaptainService(session.client) }
    var target by remember(route) { mutableStateOf(ChatTarget(route)) }
    val model = remember(target) { CaptainChatModel(service, scope, target.route.chatId) }
    // A conversa que sai da tela (ou dá lugar a outra) fecha a resposta em andamento; o servidor guarda o que chegou.
    DisposableEffect(model) { onDispose { model.dispose() } }
    var config by remember { mutableStateOf<CaptainChatConfig?>(null) }
    var draft by remember(target) { mutableStateOf(target.route.draft ?: "") }
    var skill by remember(target) { mutableStateOf(target.route.skill) }
    var mentions by remember(target) {
        mutableStateOf(target.route.mention?.let { listOf(CaptainMentionItem(it.type, it.id, it.label)) } ?: emptyList())
    }
    var picking by remember { mutableStateOf(false) }
    var choosingSkill by remember { mutableStateOf(false) }
    var showHistory by remember { mutableStateOf(false) }
    var confirmRedo by remember { mutableStateOf(false) }
    val decisions = remember(target) { mutableStateOf<Map<String, Boolean>>(emptyMap()) }
    val listState = remember(target) { LazyListState() }
    val focus = remember { FocusRequester() }
    var focusTick by remember { mutableIntStateOf(0) }

    LaunchedEffect(Unit) {
        config = runCatching { service.chatConfig() }.getOrNull()?.also { CaptainAccess.update(it.status) }
    }
    LaunchedEffect(model) { model.load() }
    // De volta ao app depois de a conexão cair no meio da resposta: relê a conversa (o servidor guardou até ali).
    LifecycleResumeEffect(model) {
        if (model.interrupted && !model.streaming) scope.launch { model.load() }
        onPauseOrDispose { }
    }
    LaunchedEffect(model.restoreDraft) {
        model.restoreDraft?.let { if (draft.isBlank()) draft = it }
        model.restoreDraft = null
    }
    // Habilidade escolhida sem item a citar: o campo ganha o foco (depois de a folha das habilidades fechar).
    LaunchedEffect(focusTick) {
        if (focusTick > 0) {
            delay(300)
            runCatching { focus.requestFocus() }
        }
    }
    // A conversa só desce sozinha enquanto a pessoa está no fim; se ela subir, aparece o botão que leva ao fim.
    var stick by remember(target) { mutableStateOf(true) }
    var userScrolling by remember(target) { mutableStateOf(false) }
    LaunchedEffect(listState) {
        listState.interactionSource.interactions.collect { if (it is DragInteraction.Start) userScrolling = true }
    }
    LaunchedEffect(listState) {
        snapshotFlow { listState.isScrollInProgress }.collect { scrolling ->
            if (!scrolling && userScrolling) {
                userScrolling = false
                stick = !listState.canScrollForward
            }
        }
    }
    val count = model.messages.size + (if (model.live != null && model.liveId == CaptainChatModel.LIVE_ID) 1 else 0)
    LaunchedEffect(count, model.live?.parts?.size, model.live?.content?.length, model.live?.proposals?.size) {
        if (count > 0 && stick) runCatching { listState.scrollToEnd(count) }
    }

    val status = config?.status ?: CaptainAccess.status
    val skills = config?.skills ?: emptyList()
    val skillById = skills.associateBy { it.id }
    val canSend = status?.canRun("copilot") != false

    fun startNew() {
        target = ChatTarget(AppRoute.Captain(newChat = true), target.nonce + 1)
    }

    fun openChat(c: CaptainChat) {
        if (c.id != model.chatId) target = ChatTarget(AppRoute.Captain(chatId = c.id), target.nonce + 1, c.title.ifBlank { null })
    }

    fun chooseSkill(s: CaptainSkill) {
        skill = s.id
        // A habilidade pede um item (processo, contato...) e nenhum foi citado: abre a escolha do @.
        if (s.mention != null && mentions.isEmpty()) picking = true else focusTick++
    }

    fun submit() {
        if (!context.isOnline()) {
            model.error = "Sem conexão. O Captain precisa de internet, e a pergunta não fica guardada para enviar depois."
            return
        }
        if (draft.isBlank() && skill == null) return
        if (model.send(draft, skill, mentions)) {
            stick = true
            draft = ""
            skill = null
            mentions = emptyList()
            decisions.value = emptyMap()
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
    val chatTitle = model.chat?.title?.ifBlank { null } ?: target.title
    // "Nova conversa" só quando há o que recomeçar (a conversa já tem mensagens ou foi salva).
    val canRestart = model.chatId != null || model.messages.isNotEmpty() || model.live != null
    val lastAnswerId = model.messages.lastOrNull()?.takeIf { !it.isUser }?.id
    val canRegenerate = model.chatId != null && !model.streaming && canSend
    OrvyaScreen(
        title = chatTitle ?: "Captain",
        // Conversa nova (sem título ainda): o logotipo do Captain com o selo Beta, como no cabeçalho do chat do web.
        titleContent = if (chatTitle == null) ({ CaptainLogo(style = Orvya.type.barTitle, beta = true) }) else null,
        actions = {
            TopBarIconButton("clock.arrow.circlepath", "Conversas", Modifier.testTag("captain.historico")) { showHistory = true }
            if (canRestart) TopBarIconButton("square.and.pencil", "Nova conversa", Modifier.testTag("captain.nova")) { startNew() }
        },
    ) {
        Column(Modifier.fillMaxSize().background(Orvya.colors.canvas)) {
            val empty = !model.loading && model.loadError == null && model.messages.isEmpty() && model.live == null
            Box(Modifier.weight(1f).fillMaxWidth()) {
                when {
                    model.loading -> LoadingStateView("Carregando conversa…")
                    model.loadError != null -> ErrorStateView(model.loadError!!) { model.load() }
                    empty -> {
                        val first = session.me?.user?.let { u -> u.nickname?.ifBlank { null } ?: u.name.trim().substringBefore(' ') }?.ifBlank { null }
                        CaptainIntro(first)
                    }
                    else -> LazyColumn(
                        Modifier.fillMaxSize().testTag("captain.mensagens"),
                        state = listState,
                        contentPadding = PaddingValues(start = OrvyaLayout.margin, end = OrvyaLayout.margin, top = 12.dp, bottom = 16.dp),
                        verticalArrangement = Arrangement.spacedBy(20.dp),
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
                                    onRegenerate = if (m.id == lastAnswerId && canRegenerate) ({ confirmRedo = true }) else null,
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
                // Botão que leva ao fim da conversa, quando a pessoa subiu.
                if (!empty && !stick && count > 0) {
                    Box(
                        Modifier.align(Alignment.BottomCenter).padding(bottom = 8.dp).size(40.dp)
                            .shadow(4.dp, CircleShape).clip(CircleShape).background(Orvya.colors.card)
                            .border(1.dp, Orvya.colors.line, CircleShape)
                            .semantics { contentDescription = "Ir para o fim da conversa" }
                            .pressDim {
                                stick = true
                                scope.launch { runCatching { listState.scrollToEnd(count) } }
                            }
                            .testTag("captain.fim"),
                        contentAlignment = Alignment.Center,
                    ) {
                        Icon(sfIcon("arrow.down"), contentDescription = null, tint = Orvya.colors.ink, modifier = Modifier.size(20.dp))
                    }
                }
            }
            model.error?.let {
                Text(
                    it, style = Orvya.type.footnote, color = Orvya.colors.statusDanger,
                    modifier = Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin).padding(top = 6.dp).testTag("captain.erro"),
                )
            }
            if (status != null && !status.usable) {
                Text(status.reason ?: "O Captain não está disponível.", style = Orvya.type.footnote, color = Orvya.colors.graphite, modifier = Modifier.padding(OrvyaLayout.margin))
            } else {
                if (status != null && !canSend) {
                    Text(
                        status.reason ?: "O Captain está indisponível no momento. Tente mais tarde.",
                        style = Orvya.type.footnote, color = Orvya.colors.graphite,
                        modifier = Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin).padding(top = 6.dp),
                    )
                }
                // Sugestões (o `Suggestion` do web) logo acima do campo, só na conversa vazia; a última abre todas.
                if (empty && canSend && skills.isNotEmpty()) {
                    SuggestionsRow(suggestedSkills(skills), onSkill = { chooseSkill(it) }, onAll = { choosingSkill = true })
                }
                PromptInput(
                    draft = draft,
                    onDraftChange = { v ->
                        when {
                            // "@" digitado no fim abre a escolha do item (como no web), sem deixar o @ no texto.
                            v.length == draft.length + 1 && v.endsWith("@") && mentions.size < MAX_MENTIONS -> {
                                draft = v.dropLast(1)
                                picking = true
                            }
                            // "/" como primeiro caractere abre as habilidades (e não fica no texto).
                            draft.isEmpty() && v == "/" && skills.isNotEmpty() -> choosingSkill = true
                            else -> draft = v
                        }
                    },
                    placeholder = chosenSkill?.placeholder?.ifBlank { null } ?: "Pergunte ao Captain",
                    focus = focus,
                    chips = {
                        chosenSkill?.let { s ->
                            SelectedChip("/${s.label}", Orvya.colors.aiViolet, "Remover a habilidade ${s.label}", Modifier.testTag("captain.habilidade.escolhida")) { skill = null }
                        }
                        mentions.forEach { m ->
                            SelectedChip("@${m.label}", Orvya.colors.brandPrimary, "Remover ${m.label}", Modifier.testTag("captain.citado")) { mentions = mentions - m }
                        }
                    },
                    hasChips = chosenSkill != null || mentions.isNotEmpty(),
                    menu = {
                        ComposerMenu(
                            canCite = mentions.size < MAX_MENTIONS && !model.streaming,
                            canSkills = skills.isNotEmpty() && !model.streaming,
                            onCite = { picking = true },
                            onSkills = { choosingSkill = true },
                        )
                    },
                    action = {
                        if (model.streaming) {
                            ComposerCircle("Interromper a resposta", Orvya.colors.ink, Modifier.testTag("captain.parar"), onClick = { model.stop() }) {
                                Box(Modifier.size(10.dp).clip(RoundedCornerShape(2.dp)).background(Orvya.colors.canvas))
                            }
                        } else {
                            val ready = canSend && (draft.isNotBlank() || chosenSkill != null)
                            ComposerCircle(
                                "Enviar", if (ready) Orvya.colors.buttonPrimary else Orvya.colors.graphite.copy(alpha = 0.35f),
                                Modifier.testTag("captain.enviar"), enabled = ready, onClick = { submit() },
                            ) {
                                Icon(sfIcon("arrow.up"), contentDescription = null, tint = Color.White, modifier = Modifier.size(18.dp))
                            }
                        }
                    },
                )
            }
        }
    }

    OrvyaSheet(visible = picking, onDismiss = { picking = false }) {
        MentionPicker(service, config?.mentionTypes ?: listOf("matter", "contact", "activity", "document", "publication"), skill?.let { skillById[it]?.mention }) { item ->
            picking = false
            if (mentions.none { it.type == item.type && it.id == item.id }) mentions = (mentions + item).take(MAX_MENTIONS)
        }
    }
    OrvyaSheet(visible = choosingSkill, onDismiss = { choosingSkill = false }) {
        CaptainSkillsSheet(skills) { s ->
            choosingSkill = false
            chooseSkill(s)
        }
    }
    OrvyaSheet(visible = showHistory, onDismiss = { showHistory = false }) {
        CaptainHistorySheet(
            onPick = { c ->
                showHistory = false
                openChat(c)
            },
            onNew = {
                showHistory = false
                startNew()
            },
            onRenamed = { c -> model.updateChat(c) },
            onDeleted = { id -> if (id == model.chatId) startNew() },
        )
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

/**
 * Conversa vazia (o `ConversationEmptyState` do web): no meio, o emblema animado, o convite com o primeiro nome, a linha
 * explicativa e o aviso de que o Captain pode errar. As sugestões ficam logo acima do campo.
 */
@Composable
private fun CaptainIntro(firstName: String?) {
    val c = Orvya.colors
    BoxWithConstraints(Modifier.fillMaxSize()) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).heightIn(min = maxHeight)
                .padding(horizontal = 32.dp, vertical = 24.dp).testTag("captain.vazia"),
            verticalArrangement = Arrangement.Center,
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            CaptainEmblem(56.dp)
            Spacer(Modifier.height(16.dp))
            Text(
                "Comece a usar o Captain" + (firstName?.let { ", $it" } ?: ""),
                style = Orvya.type.body.w(FontWeight.Medium),
                color = c.ink,
                textAlign = TextAlign.Center,
            )
            Spacer(Modifier.height(4.dp))
            Text(
                "Pergunte sobre processos, prazos e publicações, ou peça uma minuta.",
                style = Orvya.type.subheadline,
                color = c.graphite,
                textAlign = TextAlign.Center,
            )
            Spacer(Modifier.height(12.dp))
            Text(
                "O Captain pode errar: confira antes de usar. Cada resposta conta na franquia do mês.",
                style = Orvya.type.caption,
                color = c.graphite,
                textAlign = TextAlign.Center,
            )
        }
    }
}

/**
 * Sugestões (o `Suggestion` do web) numa fileira rolável logo acima do campo: cartões de 220 dp com o nome da habilidade e
 * a descrição; o último, "Ver todas", abre a folha das habilidades.
 */
@Composable
private fun SuggestionsRow(suggestions: List<CaptainSkill>, onSkill: (CaptainSkill) -> Unit, onAll: () -> Unit) {
    LazyRow(
        Modifier.fillMaxWidth().testTag("captain.sugestoes"),
        contentPadding = PaddingValues(start = OrvyaLayout.margin, end = OrvyaLayout.margin, top = 4.dp, bottom = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        items(suggestions, key = { it.id }) { s ->
            SuggestionCard(s.label, s.description, Modifier.testTag("captain.sugestao.${s.id}")) { onSkill(s) }
        }
        item(key = "todas") {
            SuggestionCard("Ver todas", "Todas as habilidades do Captain, por assunto.", Modifier.testTag("captain.habilidades.todas")) { onAll() }
        }
    }
}

@Composable
private fun SuggestionCard(title: String, description: String, modifier: Modifier = Modifier, onClick: () -> Unit) {
    val c = Orvya.colors
    val shape = RoundedCornerShape(16.dp)
    Column(
        modifier.width(220.dp).clip(shape).background(c.soft, shape).pressDim(onClick = onClick).padding(horizontal = 14.dp, vertical = 12.dp),
        verticalArrangement = Arrangement.spacedBy(2.dp),
    ) {
        Text(title, style = Orvya.type.subheadline.w(FontWeight.SemiBold), color = c.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
        Text(description, style = Orvya.type.footnote, color = c.graphite, minLines = 2, maxLines = 2, overflow = TextOverflow.Ellipsis)
    }
}

/**
 * Campo de mensagem (o `PromptInput` do web): uma moldura arredondada sobre o fundo da tela, com a borda azul no foco, que
 * contém as pílulas da habilidade e dos itens citados, o texto e, embaixo, o "+" à esquerda e o enviar (ou parar) à direita.
 */
@Composable
private fun PromptInput(
    draft: String,
    onDraftChange: (String) -> Unit,
    placeholder: String,
    focus: FocusRequester,
    chips: @Composable () -> Unit,
    hasChips: Boolean,
    menu: @Composable () -> Unit,
    action: @Composable () -> Unit,
) {
    val c = Orvya.colors
    var focused by remember { mutableStateOf(false) }
    val shape = RoundedCornerShape(22.dp)
    Column(
        Modifier.fillMaxWidth().padding(start = OrvyaLayout.margin, end = OrvyaLayout.margin, top = 4.dp, bottom = 10.dp)
            .clip(shape).background(c.card, shape).border(1.dp, if (focused) c.brandPrimary else c.line, shape)
            .padding(start = 6.dp, end = 6.dp, top = 10.dp, bottom = 6.dp)
            .testTag("captain.campo"),
    ) {
        if (hasChips) {
            Row(
                Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = 6.dp).padding(bottom = 8.dp),
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) { chips() }
        }
        OrvyaTextInput(
            draft,
            onDraftChange,
            placeholder,
            Modifier.fillMaxWidth().padding(horizontal = 8.dp).heightIn(min = 24.dp).focusRequester(focus)
                .onFocusChanged { focused = it.isFocused }.testTag("captain.mensagem"),
            singleLine = false,
            maxLines = 6,
        )
        Row(Modifier.fillMaxWidth().padding(top = 4.dp), verticalAlignment = Alignment.CenterVertically) {
            menu()
            Spacer(Modifier.weight(1f))
            action()
        }
    }
}

/** Ícone da habilidade em violeta (a cor da IA), num quadrado de cantos arredondados no violeta a 12%. */
@Composable
private fun SkillIcon(id: String) {
    val violet = Orvya.colors.aiViolet
    Box(Modifier.size(36.dp).background(violet.copy(alpha = 0.12f), RoundedCornerShape(10.dp)), contentAlignment = Alignment.Center) {
        Icon(sfIcon(skillIcon(id)), contentDescription = null, tint = violet, modifier = Modifier.size(20.dp))
    }
}

/** Círculo de 32 dp do campo de mensagem ("+", enviar, parar), com 40 dp de toque. */
@Composable
private fun ComposerCircle(
    contentDescription: String,
    background: Color,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    onClick: () -> Unit,
    content: @Composable BoxScope.() -> Unit,
) {
    Box(
        modifier.size(40.dp).semantics { this.contentDescription = contentDescription }.pressDim(enabled, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Box(Modifier.size(32.dp).clip(CircleShape).background(background), contentAlignment = Alignment.Center, content = content)
    }
}

/** [+] do campo de mensagem: "Citar um item" (@) e "Usar uma habilidade" (/). Os anexos entram depois neste mesmo menu. */
@Composable
private fun ComposerMenu(canCite: Boolean, canSkills: Boolean, onCite: () -> Unit, onSkills: () -> Unit) {
    MenuButton(
        listOf(
            MenuItem("Citar um item", icon = "at", enabled = canCite, testTag = "captain.citar") { onCite() },
            MenuItem("Usar uma habilidade", icon = "wand.and.stars", enabled = canSkills, testTag = "captain.habilidades") { onSkills() },
        ),
    ) { openMenu ->
        ComposerCircle("Citar um item ou usar uma habilidade", Color.Transparent, Modifier.testTag("captain.mais"), onClick = openMenu) {
            Icon(sfIcon("plus"), contentDescription = null, tint = Orvya.colors.icon, modifier = Modifier.size(22.dp))
        }
    }
}

/** Pílula removível dentro do campo: a habilidade escolhida (violeta) ou um item citado (azul). */
@Composable
private fun SelectedChip(text: String, tint: Color, removeLabel: String, modifier: Modifier = Modifier, onRemove: () -> Unit) {
    Row(
        modifier.clip(CircleShape).background(tint.copy(alpha = 0.12f)).heightIn(min = 28.dp).padding(start = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            text, style = Orvya.type.footnote.w(FontWeight.Medium), color = tint, maxLines = 1, overflow = TextOverflow.Ellipsis,
            modifier = Modifier.widthIn(max = 200.dp),
        )
        Box(Modifier.size(28.dp).semantics { contentDescription = removeLabel }.pressDim(onClick = onRemove), contentAlignment = Alignment.Center) {
            Icon(sfIcon("xmark"), contentDescription = null, tint = tint, modifier = Modifier.size(12.dp))
        }
    }
}

/** Folha "Habilidades": as do `/`, agrupadas, com o ícone, o nome e a descrição. Tocar escolhe e fecha. */
@Composable
private fun CaptainSkillsSheet(skills: List<CaptainSkill>, onPick: (CaptainSkill) -> Unit) {
    val dismiss = rememberDismiss()
    val c = Orvya.colors
    OrvyaScreen(title = "Habilidades", navigationIcon = NavIcon.Close("Fechar", dismiss)) {
        if (skills.isEmpty()) {
            EmptyStateView("Nenhuma habilidade disponível", icon = "wand.and.stars")
        } else {
            LazyColumn(Modifier.fillMaxSize().testTag("captain.habilidades.lista")) {
                skills.groupBy { it.group.ifBlank { "Outras" } }.forEach { (group, list) ->
                    sectionHeader(group, key = "grupo:$group")
                    items(list, key = { it.id }) { s ->
                        ListRow(Modifier.testTag("captain.habilidade.${s.id}"), onClick = { onPick(s) }) {
                            SkillIcon(s.id)
                            Spacer(Modifier.width(12.dp))
                            Column(Modifier.weight(1f)) {
                                Text(s.label, style = Orvya.type.body, color = c.ink)
                                if (s.description.isNotBlank()) Text(s.description, style = Orvya.type.footnote, color = c.graphite)
                            }
                        }
                        RowDivider()
                    }
                }
            }
        }
    }
}

/**
 * Folha "Conversas": as guardadas da pessoa (fixadas primeiro), com a busca, Fixar, Renomear e Excluir no toque longo e
 * "Nova conversa" no topo. Para administradores, o consumo do mês no topo e, no fim, onde se configura o Captain (no
 * computador). Tocar numa conversa fecha a folha e a abre no chat, no lugar da atual.
 */
@Composable
private fun CaptainHistorySheet(
    onPick: (CaptainChat) -> Unit,
    onNew: () -> Unit,
    onRenamed: (CaptainChat) -> Unit,
    onDeleted: (String) -> Unit,
) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val scope = rememberCoroutineScope()
    val dismiss = rememberDismiss()
    val c = Orvya.colors
    val service = remember(session.client) { CaptainService(session.client) }
    val isAdmin = session.member?.can(OfficeAction.ADMIN_ACCESS) == true
    var chats by remember(session.contextVersion) { mutableStateOf<List<CaptainChat>?>(null) }
    var error by remember { mutableStateOf<Throwable?>(null) }
    var search by remember { mutableStateOf("") }
    var usage by remember { mutableStateOf<CaptainAccountView?>(null) }
    var renaming by remember { mutableStateOf<CaptainChat?>(null) }
    var deleting by remember { mutableStateOf<CaptainChat?>(null) }
    val zone = session.me?.timeZone ?: SaoPaulo
    val status = CaptainAccess.status

    suspend fun load() {
        try {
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

    OrvyaScreen(
        title = "Conversas",
        navigationIcon = NavIcon.Close("Fechar", dismiss),
        search = ScreenSearch(search, { search = it }, "Buscar nas conversas"),
        actions = {
            if (status?.usable != false) TopBarIconButton("square.and.pencil", "Nova conversa", Modifier.testTag("captain.conversas.nova")) { onNew() }
        },
    ) {
        val list = chats
        when {
            error != null && list == null -> ErrorStateView(error!!) { load() }
            list == null -> LoadingStateView("Carregando conversas…")
            else -> RefreshBox({ load() }) {
                LazyColumn(Modifier.fillMaxSize().testTag("captain.conversas")) {
                    status?.takeIf { it.usable && !it.ready }?.let {
                        item(key = "notReady") {
                            BannerView(it.reason ?: "O Captain está indisponível no momento. Tente mais tarde.", modifier = Modifier.padding(OrvyaLayout.margin))
                        }
                    }
                    usage?.usage?.takeIf { it.includedActions > 0 }?.let { u ->
                        item(key = "usage") {
                            val over = u.actions >= u.includedActions
                            Column(
                                Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 12.dp)
                                    .semantics(mergeDescendants = true) {}.testTag("captain.consumo"),
                            ) {
                                Text(
                                    "${BR.integer(u.actions)} de ${BR.integer(u.includedActions)} respostas do mês",
                                    style = Orvya.type.subheadline.w(FontWeight.Medium),
                                    color = c.ink,
                                )
                                Spacer(Modifier.height(6.dp))
                                UsageBar((u.actions.toFloat() / u.includedActions).coerceIn(0f, 1f), if (over) c.statusDanger else c.brandPrimary)
                                Spacer(Modifier.height(6.dp))
                                Text(
                                    if (over) {
                                        "A franquia do mês acabou. Respostas extras são contratadas no Orvya, pelo computador."
                                    } else {
                                        "Parte da franquia fica reservada à triagem automática das publicações. Respostas extras são contratadas no Orvya, pelo computador."
                                    },
                                    style = Orvya.type.caption,
                                    color = c.graphite,
                                )
                            }
                            RowDivider()
                        }
                    }
                    if (list.isEmpty()) {
                        item(key = "empty") {
                            Box(Modifier.fillParentMaxWidth().fillParentMaxHeight(0.7f)) {
                                if (search.isNotEmpty()) {
                                    EmptyStateView("Nenhuma conversa encontrada", icon = "magnifyingglass")
                                } else {
                                    StateMessageView(
                                        "Nenhuma conversa ainda",
                                        "Pergunte sobre prazos, processos e publicações, ou peça uma minuta. Cite itens com @.",
                                        "bubble.left.and.text.bubble.right",
                                    ) {
                                        if (status?.usable != false) {
                                            PillButton("Nova conversa", Modifier.padding(top = 8.dp).testTag("captain.nova.vazio"), compact = true) { onNew() }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    items(list, key = { it.id }) { chat ->
                        ListRow(
                            Modifier.testTag("captain.conversa"),
                            onClick = { onPick(chat) },
                            actions = listOf(
                                MenuItem(if (chat.pinned) "Desafixar" else "Fixar", icon = "pin") {
                                    scope.launch {
                                        try {
                                            service.pin(chat.id, !chat.pinned)
                                            load()
                                        } catch (e: CancellationException) {
                                            throw e
                                        } catch (e: Throwable) {
                                            toasts.error(CaptainErrors.message(e))
                                        }
                                    }
                                },
                                MenuItem("Renomear", icon = "pencil") { renaming = chat },
                                MenuItem("Excluir", icon = "trash", destructive = true, dividerBefore = true) { deleting = chat },
                            ),
                        ) {
                            Column(Modifier.weight(1f)) {
                                Text(chat.title.ifBlank { "Conversa" }, style = Orvya.type.body, color = c.ink, maxLines = 2, overflow = TextOverflow.Ellipsis)
                                (chat.lastMessageAt ?: chat.createdAt)?.let { Text(BR.dateTime(it, zone), style = Orvya.type.caption, color = c.graphite) }
                            }
                            if (chat.pinned) {
                                Spacer(Modifier.width(8.dp))
                                Icon(sfIcon("pin"), contentDescription = "Fixada", tint = c.graphite, modifier = Modifier.size(16.dp))
                            }
                        }
                        RowDivider()
                    }
                    if (isAdmin) {
                        item(key = "setup") {
                            Row(
                                Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 16.dp)
                                    .semantics(mergeDescendants = true) {}.testTag("captain.configurar"),
                                verticalAlignment = Alignment.Top,
                            ) {
                                Icon(sfIcon("desktopcomputer"), contentDescription = null, tint = c.icon, modifier = Modifier.size(22.dp))
                                Spacer(Modifier.width(12.dp))
                                Column {
                                    Text("Configurar o Captain no computador", style = Orvya.type.subheadline.w(FontWeight.Medium), color = c.ink)
                                    Text(
                                        "Base de conhecimento, assistentes, ferramentas e preferências ficam no Orvya pelo computador, em Configurações › Captain.",
                                        style = Orvya.type.caption,
                                        color = c.graphite,
                                    )
                                }
                            }
                        }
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
        val chat = renaming ?: return@PromptDialog
        renaming = null
        if (title.isBlank()) return@PromptDialog
        scope.launch {
            try {
                onRenamed(service.rename(chat.id, title.trim().take(120)))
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
        message = "A conversa e os arquivos enviados nela saem do Orvya. Não é possível desfazer.",
    ) {
        val chat = deleting ?: return@ConfirmDeleteDialog
        deleting = null
        scope.launch {
            try {
                service.remove(chat.id)
                toasts.success("Conversa excluída.")
                onDeleted(chat.id)
                load()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Throwable) {
                toasts.error(CaptainErrors.message(e))
            }
        }
    }
}

/** Barra do consumo do mês (cinza névoa, com a parte usada na cor do aviso). */
@Composable
private fun UsageBar(fraction: Float, color: Color) {
    Box(Modifier.fillMaxWidth().height(6.dp).clip(CircleShape).background(Orvya.colors.soft)) {
        Box(Modifier.fillMaxWidth(fraction).fillMaxHeight().clip(CircleShape).background(color))
    }
}

@Composable
private fun Chip(title: String, icon: String, selected: Boolean = false, onClick: () -> Unit) {
    val c = Orvya.colors
    Row(
        Modifier.clip(CircleShape).background(if (selected) c.blue100 else c.soft).pressDim(onClick = onClick).padding(horizontal = 12.dp, vertical = 7.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(sfIcon(icon), contentDescription = null, tint = if (selected) c.brandPrimary else c.icon, modifier = Modifier.size(14.dp))
        Spacer(Modifier.width(6.dp))
        Text(title, style = Orvya.type.subheadline, color = c.ink, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.widthIn(max = 220.dp))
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
    OrvyaScreen(title = "Citar um item", navigationIcon = NavIcon.Close("Fechar", dismiss)) {
        Column(Modifier.fillMaxSize()) {
            LazyRow(
                contentPadding = PaddingValues(horizontal = OrvyaLayout.margin, vertical = 8.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                items(types, key = { it }) { t -> Chip(CaptainMentionItem.TYPE_LABELS[t] ?: t, CaptainMentionItem.TYPE_ICONS[t] ?: "tray", selected = t == type) { type = t } }
            }
            Row(Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin).fieldBackground().padding(vertical = 10.dp)) {
                OrvyaTextInput(query, { query = it }, "Buscar no Orvya", Modifier.fillMaxWidth().testTag("captain.citar.busca"))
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

/** Leva a conversa ao fim: até a última mensagem e, dela, até a última linha (respostas mais altas que a tela). */
private suspend fun LazyListState.scrollToEnd(count: Int) {
    if (count <= 0) return
    scrollToItem(count - 1)
    scroll { scrollBy(100_000f) }
}
