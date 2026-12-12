package net.orvya.feature.captain

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.view.WindowManager
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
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
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.core.content.ContextCompat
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
import net.orvya.core.theme.StatusTone
import net.orvya.core.theme.w
import net.orvya.core.ui.BannerView
import net.orvya.core.ui.CaptainColors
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
import net.orvya.core.ui.PillKind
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
import net.orvya.kit.CaptainApproval
import net.orvya.kit.CaptainChat
import net.orvya.kit.CaptainChatConfig
import net.orvya.kit.CaptainCredits
import net.orvya.kit.CaptainCreditsFormat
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

/** "/analisar" no começo do texto: liga a Análise profunda (e sai do texto), como o `DEEP_COMMAND` do web. */
internal val DEEP_COMMAND = Regex("^/analisar(?:\\s+|$)", RegexOption.IGNORE_CASE)

/** O mesmo comando seguido de espaço, enquanto a pessoa digita: vira a pílula na hora. */
private val DEEP_COMMAND_TYPED = Regex("^/analisar\\s+", RegexOption.IGNORE_CASE)

/** Ícone da Análise profunda (camadas; no iPhone, square.3.layers.3d). */
private const val DEEP_ICON = "square.3.layers.3d"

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
 * Conversa do Captain, a tela de todas as entradas (o botão do emblema na barra de baixo e "Perguntar ao Captain" dos
 * detalhes): nova, em branco (com o item citado e a habilidade, quando vem de um detalhe; nada é enviado sem a pessoa
 * tocar em Enviar), ou a guardada (`chatId`). No topo, só os botões padrão do app: o voltar, "Conversas" (as guardadas, numa
 * folha) e "Nova conversa". A resposta chega em tempo real; enviar fica bloqueado enquanto ela chega. Os créditos do mês
 * aparecem num aviso em cima quando estão no fim (amarelo) ou acabaram (vermelho, com o campo travado).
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
    // Análise profunda ligada para a próxima mensagem (desliga depois do envio).
    var deep by remember(target) { mutableStateOf(false) }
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
    // Áudio: a fala vira texto no aparelho e vai como mensagem (o áudio não é enviado nem guardado). Um por conversa: trocar
    // de conversa (Conversas, Nova conversa) descarta a gravação, para o texto nunca ir para a conversa anterior.
    val dictation = remember(target) { CaptainDictation(context.applicationContext) }
    DisposableEffect(dictation) { onDispose { dictation.cancel() } }
    // Fora do app (outro app, tela bloqueada) a gravação é descartada, sem enviar nada, como no iPhone.
    LifecycleResumeEffect(dictation) { onPauseOrDispose { dictation.cancel() } }

    LaunchedEffect(Unit) {
        config = runCatching { service.chatConfig() }.getOrNull()?.also { CaptainAccess.update(it.status) }
    }
    LaunchedEffect(model) { model.load() }
    // Os créditos do mês mudam a cada resposta: relê a situação (o aviso de créditos e a folha Conversas).
    LaunchedEffect(model, model.finished) { if (model.finished > 0) CaptainAccess.refresh(session) }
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

    // A situação mais recente (relida depois de cada resposta) e, enquanto não chega, a do `chat/config`.
    val status = CaptainAccess.status ?: config?.status
    val skills = config?.skills ?: emptyList()
    val skillById = skills.associateBy { it.id }
    val canSend = status?.canRun("copilot") != false
    // Sem créditos no mês: o Captain aparece com o aviso vermelho e o campo travado.
    val blocked = status?.blocked == true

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
        // "/analisar" no começo liga a Análise profunda e sai do texto.
        val command = DEEP_COMMAND.containsMatchIn(draft.trimStart())
        val text = if (command) draft.trimStart().replaceFirst(DEEP_COMMAND, "") else draft
        if (text.isBlank() && skill == null) {
            if (command) {
                deep = true
                draft = ""
            }
            return
        }
        if (model.send(text, skill, mentions, deep || command)) {
            stick = true
            draft = ""
            skill = null
            deep = false
            mentions = emptyList()
            decisions.value = emptyMap()
        }
    }

    fun startDictation() {
        model.error = null
        dictation.start(
            onText = { text ->
                draft = text
                submit()
            },
            onError = { model.error = it },
        )
    }

    val micPermission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        if (granted) startDictation() else model.error = "Permita o microfone nas configurações do Android para enviar áudio ao Captain."
    }

    fun record() {
        if (!context.isOnline()) {
            model.error = "Sem conexão. O Captain precisa de internet."
            return
        }
        if (ContextCompat.checkSelfPermission(context, Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) {
            startDictation()
        } else {
            micPermission.launch(Manifest.permission.RECORD_AUDIO)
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
            // Créditos do mês (web 2.6.0): acabaram (vermelho, com o motivo do servidor) ou estão no fim (amarelo).
            val credits = status?.credits
            when {
                blocked -> BannerView(
                    status?.reason?.ifBlank { null } ?: CaptainCreditsFormat.BLOCKED, tone = StatusTone.DANGER, icon = "bolt",
                    modifier = Modifier.padding(horizontal = OrvyaLayout.margin).padding(top = 8.dp).testTag("captain.creditos.acabaram"),
                )
                credits != null && credits.low && status?.usable == true -> BannerView(
                    CaptainCreditsFormat.lowWarning(credits), tone = StatusTone.WARNING, icon = "bolt",
                    modifier = Modifier.padding(horizontal = OrvyaLayout.margin).padding(top = 8.dp).testTag("captain.creditos.poucos"),
                )
            }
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
                                    onStop = if (model.liveId == m.id) ({ model.stop() }) else null,
                                )
                            }
                        }
                        val live = model.live
                        if (live != null && model.liveId == CaptainChatModel.LIVE_ID) {
                            item(key = CaptainChatModel.LIVE_ID) {
                                CaptainAssistantMessage(
                                    live, live = true, canAct = false, onDecide = { _, _ -> }, onProposal = { proposal(it) },
                                    onStop = { model.stop() },
                                )
                            }
                        }
                    }
                }
                // Botão que leva ao fim da conversa, quando a pessoa subiu: só a seta, sem fundo, borda nem sombra, no cinza a 60%
                // (o `ConversationScrollButton` do web 2.6.0), com 44 dp de toque.
                if (!empty && !stick && count > 0) {
                    Box(
                        Modifier.align(Alignment.BottomCenter).padding(bottom = 4.dp).size(44.dp)
                            .semantics { contentDescription = "Ir para o fim da conversa" }
                            .pressDim {
                                stick = true
                                scope.launch { runCatching { listState.scrollToEnd(count) } }
                            }
                            .testTag("captain.fim"),
                        contentAlignment = Alignment.Center,
                    ) {
                        Icon(sfIcon("arrow.down"), contentDescription = null, tint = Orvya.colors.graphite.copy(alpha = 0.6f), modifier = Modifier.size(22.dp))
                    }
                }
            }
            model.error?.let {
                Text(
                    it, style = Orvya.type.footnote, color = Orvya.colors.statusDanger,
                    modifier = Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin).padding(top = 6.dp).testTag("captain.erro"),
                )
            }
            if (status != null && !status.usable && !blocked) {
                Text(status.reason ?: "O Captain não está disponível.", style = Orvya.type.footnote, color = Orvya.colors.graphite, modifier = Modifier.padding(OrvyaLayout.margin))
            } else {
                if (status != null && !canSend && !blocked) {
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
                if (dictation.phase != CaptainDictation.Phase.IDLE) {
                    DictationBar(dictation)
                } else PromptInput(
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
                            // "/analisar " no começo (colado, ou sem habilidades no "/"): liga a Análise profunda e sai do texto.
                            DEEP_COMMAND_TYPED.containsMatchIn(v) -> {
                                deep = true
                                draft = v.replaceFirst(DEEP_COMMAND_TYPED, "")
                            }
                            else -> draft = v
                        }
                    },
                    placeholder = when {
                        blocked -> "Sem créditos do Captain neste mês"
                        else -> chosenSkill?.placeholder?.ifBlank { null } ?: "Pergunte ao Captain"
                    },
                    focus = focus,
                    enabled = !blocked,
                    chips = {
                        chosenSkill?.let { s ->
                            SelectedChip(
                                "/${s.label}", "Remover a habilidade ${s.label}", Modifier.testTag("captain.habilidade.escolhida"), icon = skillIcon(s.id),
                            ) { skill = null }
                        }
                        if (deep) {
                            SelectedChip("Análise profunda", "Desligar a análise profunda", Modifier.testTag("captain.profunda.escolhida"), icon = DEEP_ICON) {
                                deep = false
                            }
                        }
                        mentions.forEach { m ->
                            SelectedChip(
                                "@${m.label}", "Remover ${m.label}", Modifier.testTag("captain.citado"), icon = CaptainMentionItem.TYPE_ICONS[m.type],
                            ) { mentions = mentions - m }
                        }
                    },
                    hasChips = chosenSkill != null || deep || mentions.isNotEmpty(),
                    menu = {
                        ComposerMenu(
                            enabled = !blocked,
                            canCite = mentions.size < MAX_MENTIONS && !model.streaming,
                            canSkills = skills.isNotEmpty() && !model.streaming,
                            deep = deep,
                            onCite = { picking = true },
                            onSkills = { choosingSkill = true },
                            onDeep = {
                                deep = !deep
                                focusTick++
                            },
                        )
                    },
                    action = {
                        if (model.streaming) {
                            ComposerCircle("Interromper a resposta", Orvya.colors.ink, Modifier.testTag("captain.parar"), onClick = { model.stop() }) {
                                Box(Modifier.size(10.dp).clip(RoundedCornerShape(2.dp)).background(Orvya.colors.canvas))
                            }
                        } else {
                            // Sem texto: o microfone, para falar em vez de digitar (o texto transcrito é enviado).
                            if (draft.isBlank() && canSend && !blocked && dictation.available) {
                                Box(
                                    Modifier.size(40.dp).semantics { contentDescription = "Enviar áudio" }
                                        .testTag("captain.audio").pressDim { record() },
                                    contentAlignment = Alignment.Center,
                                ) {
                                    Icon(sfIcon("mic"), contentDescription = null, tint = Orvya.colors.graphite, modifier = Modifier.size(22.dp))
                                }
                            }
                            val ready = canSend && !blocked && (draft.isNotBlank() || chosenSkill != null)
                            // Enviar no roxo do Captain (600 no claro, 500 no escuro); apagado sem o que enviar.
                            ComposerCircle(
                                "Enviar", if (ready) CaptainColors.button() else Orvya.colors.graphite.copy(alpha = 0.35f),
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
        CaptainSkillsSheet(
            skills,
            // "/analisar" na lista do "/" (como o `DEEP_SKILL` do web): liga a Análise profunda.
            onDeep = {
                choosingSkill = false
                deep = true
                focusTick++
            },
        ) { s ->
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
        "A resposta atual sai da conversa e a nova usa créditos do Captain do mês.",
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
                "O Captain pode errar: confira antes de usar. Cada resposta usa créditos do Captain do mês.",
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
            // "Ver todas" no roxo do Captain.
            SuggestionCard(
                "Ver todas", "Todas as habilidades do Captain, por assunto.", Modifier.testTag("captain.habilidades.todas"),
                titleColor = CaptainColors.accent(),
            ) { onAll() }
        }
    }
}

@Composable
private fun SuggestionCard(
    title: String,
    description: String,
    modifier: Modifier = Modifier,
    titleColor: Color = Orvya.colors.ink,
    onClick: () -> Unit,
) {
    val c = Orvya.colors
    val shape = RoundedCornerShape(16.dp)
    Column(
        modifier.width(220.dp).clip(shape).background(c.soft, shape).pressDim(onClick = onClick).padding(horizontal = 14.dp, vertical = 12.dp),
        verticalArrangement = Arrangement.spacedBy(2.dp),
    ) {
        Text(title, style = Orvya.type.subheadline.w(FontWeight.Medium), color = titleColor, maxLines = 1, overflow = TextOverflow.Ellipsis)
        Text(description, style = Orvya.type.footnote, color = c.graphite, minLines = 2, maxLines = 2, overflow = TextOverflow.Ellipsis)
    }
}

/**
 * Campo de mensagem em LINHA ÚNICA (o `PromptInput` "linha única" do web 2.6.0): uma moldura arredondada (cantos de 24 dp)
 * sobre o fundo da tela, com a borda no roxo do Captain no foco, e numa linha só o "+", o texto (que cresce até 6 linhas) e o
 * enviar (ou parar), com os botões embaixo quando o texto cresce. As pílulas (habilidade, Análise profunda e itens
 * citados) ficam numa fileira em cima, dentro da mesma moldura, só quando existem. `enabled` falso (sem créditos): campo e
 * botões travados, no cinza.
 */
@Composable
private fun PromptInput(
    draft: String,
    onDraftChange: (String) -> Unit,
    placeholder: String,
    focus: FocusRequester,
    enabled: Boolean,
    chips: @Composable () -> Unit,
    hasChips: Boolean,
    menu: @Composable () -> Unit,
    action: @Composable () -> Unit,
) {
    val c = Orvya.colors
    var focused by remember { mutableStateOf(false) }
    val shape = RoundedCornerShape(24.dp)
    Column(
        Modifier.fillMaxWidth().padding(start = OrvyaLayout.margin, end = OrvyaLayout.margin, top = 4.dp, bottom = 10.dp)
            .clip(shape).background(if (enabled) c.card else c.soft, shape)
            .border(1.dp, if (focused && enabled) CaptainColors.accent() else c.line, shape)
            .padding(4.dp)
            .testTag("captain.campo"),
    ) {
        if (hasChips) {
            Row(
                Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(start = 6.dp, end = 6.dp, top = 6.dp, bottom = 2.dp),
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) { chips() }
        }
        // [+] [texto] [enviar]: os botões ficam embaixo quando o texto cresce; uma linha de texto fica no meio deles (40 dp).
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.Bottom) {
            menu()
            OrvyaTextInput(
                draft,
                onDraftChange,
                placeholder,
                Modifier.weight(1f).padding(horizontal = 4.dp, vertical = 9.dp).heightIn(min = 22.dp).focusRequester(focus)
                    .onFocusChanged { focused = it.isFocused }.testTag("captain.mensagem"),
                singleLine = false,
                maxLines = 6,
                enabled = enabled,
                cursorColor = CaptainColors.accent(),
                // Na linha única, um texto de exemplo comprido termina em reticências em vez de quebrar a linha.
                placeholderMaxLines = 1,
            )
            action()
        }
    }
}

/**
 * Gravando o áudio para o Captain, no lugar do campo: o X descarta, o ponto vermelho pulsa ao lado do tempo e das
 * barrinhas da voz, e o botão roxo para e envia (o texto transcrito vai como mensagem). Terminando a transcrição, o botão
 * mostra o indicador e "Transcrevendo…" fica no lugar do tempo.
 */
@Composable
private fun DictationBar(dictation: CaptainDictation) {
    val c = Orvya.colors
    val finishing = dictation.phase == CaptainDictation.Phase.FINISHING
    var now by remember { mutableLongStateOf(System.currentTimeMillis()) }
    LaunchedEffect(dictation.startedAt, finishing) {
        while (!finishing) {
            now = System.currentTimeMillis()
            delay(250)
        }
    }
    val seconds = ((now - dictation.startedAt) / 1000).coerceAtLeast(0)
    val elapsed = String.format(java.util.Locale.ROOT, "%d:%02d", seconds / 60, seconds % 60)
    val pulse = (now / 500) % 2 == 0L
    val shape = RoundedCornerShape(24.dp)
    Row(
        Modifier.fillMaxWidth().padding(start = OrvyaLayout.margin, end = OrvyaLayout.margin, top = 4.dp, bottom = 10.dp)
            .clip(shape).background(c.card, shape).border(1.dp, CaptainColors.accent(), shape)
            .padding(4.dp).testTag("captain.gravando"),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(
            Modifier.size(40.dp).semantics { contentDescription = "Descartar o áudio" }
                .testTag("captain.audio.descartar").pressDim(!finishing) { dictation.cancel() },
            contentAlignment = Alignment.Center,
        ) {
            Icon(sfIcon("xmark"), contentDescription = null, tint = if (finishing) c.graphite.copy(alpha = 0.4f) else c.graphite, modifier = Modifier.size(20.dp))
        }
        Row(
            Modifier.weight(1f).padding(horizontal = 6.dp)
                .semantics(mergeDescendants = true) {
                    contentDescription = if (finishing) "Transcrevendo o áudio" else "Gravando áudio, $elapsed"
                    liveRegion = LiveRegionMode.Polite
                },
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            if (finishing) {
                Text("Transcrevendo…", style = Orvya.type.body, color = c.graphite, maxLines = 1)
            } else {
                Box(Modifier.size(10.dp).clip(CircleShape).background(c.statusDanger.copy(alpha = if (pulse) 1f else 0.3f)))
                Text(elapsed, style = Orvya.type.body, color = c.ink, maxLines = 1)
                LevelBars(dictation.levels, Modifier.weight(1f).height(24.dp))
            }
        }
        ComposerCircle(
            "Enviar áudio", if (finishing) c.graphite.copy(alpha = 0.35f) else CaptainColors.button(),
            Modifier.testTag("captain.audio.enviar"), enabled = !finishing, onClick = { dictation.finish() },
        ) {
            if (finishing) {
                androidx.compose.material3.CircularProgressIndicator(Modifier.size(16.dp), color = Color.White, strokeWidth = 2.dp)
            } else {
                Icon(sfIcon("arrow.up"), contentDescription = null, tint = Color.White, modifier = Modifier.size(18.dp))
            }
        }
    }
}

/** Barrinhas do nível da voz durante a gravação (as mais recentes à direita). */
@Composable
private fun LevelBars(levels: List<Float>, modifier: Modifier = Modifier) {
    val color = Orvya.colors.graphite
    Row(modifier, horizontalArrangement = Arrangement.spacedBy(2.dp, Alignment.End), verticalAlignment = Alignment.CenterVertically) {
        levels.forEach { level ->
            Box(Modifier.width(2.5.dp).height((3f + level * 21f).dp).clip(CircleShape).background(color))
        }
    }
}

/** Ícone da habilidade no roxo do Captain, num quadrado de cantos arredondados no fundo roxo suave. */
@Composable
private fun SkillIcon(id: String) {
    Box(Modifier.size(36.dp).background(CaptainColors.soft(), RoundedCornerShape(10.dp)), contentAlignment = Alignment.Center) {
        Icon(sfIcon(skillIcon(id)), contentDescription = null, tint = CaptainColors.accent(), modifier = Modifier.size(20.dp))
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

/**
 * [+] do campo de mensagem: "Citar um item" (@), "Usar uma habilidade" (/) e "Análise profunda" (liga e desliga, com o
 * check quando ligada; desliga sozinha depois do envio). Os anexos entram depois neste mesmo menu.
 */
@Composable
private fun ComposerMenu(
    enabled: Boolean,
    canCite: Boolean,
    canSkills: Boolean,
    deep: Boolean,
    onCite: () -> Unit,
    onSkills: () -> Unit,
    onDeep: () -> Unit,
) {
    MenuButton(
        listOf(
            MenuItem("Citar um item", icon = "at", enabled = canCite, testTag = "captain.citar") { onCite() },
            MenuItem("Usar uma habilidade", icon = "wand.and.stars", enabled = canSkills, testTag = "captain.habilidades") { onSkills() },
            MenuItem(
                "Análise profunda", icon = DEEP_ICON, checked = deep, dividerBefore = true, testTag = "captain.profunda",
                subtitle = if (deep) "Ligada para a próxima mensagem" else "Resposta mais cuidadosa",
            ) { onDeep() },
        ),
    ) { openMenu ->
        ComposerCircle("Opções da mensagem", Color.Transparent, Modifier.testTag("captain.mais"), enabled = enabled, onClick = openMenu) {
            Icon(sfIcon("plus"), contentDescription = null, tint = if (enabled) Orvya.colors.icon else Orvya.colors.graphite, modifier = Modifier.size(22.dp))
        }
    }
}

/**
 * Pílula removível dentro do campo (o `captain-chip` do web): a habilidade, a Análise profunda ou um item citado, com o ícone,
 * no fundo roxo suave, borda roxa clara e texto no roxo do Captain.
 */
@Composable
private fun SelectedChip(text: String, removeLabel: String, modifier: Modifier = Modifier, icon: String? = null, onRemove: () -> Unit) {
    val tint = CaptainColors.ink()
    Row(
        modifier.clip(CircleShape).background(CaptainColors.soft()).border(1.dp, CaptainColors.line(), CircleShape)
            .heightIn(min = 28.dp).padding(start = if (icon != null) 8.dp else 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (icon != null) {
            Icon(sfIcon(icon), contentDescription = null, tint = tint, modifier = Modifier.size(14.dp))
            Spacer(Modifier.width(4.dp))
        }
        Text(
            text, style = Orvya.type.footnote.w(FontWeight.Medium), color = tint, maxLines = 1, overflow = TextOverflow.Ellipsis,
            modifier = Modifier.widthIn(max = 200.dp),
        )
        Box(Modifier.size(28.dp).semantics { contentDescription = removeLabel }.pressDim(onClick = onRemove), contentAlignment = Alignment.Center) {
            Icon(sfIcon("xmark"), contentDescription = null, tint = tint, modifier = Modifier.size(12.dp))
        }
    }
}

/**
 * Folha "Habilidades": as do `/`, agrupadas, com o ícone, o nome e a descrição; em cima, "Análise profunda" (o `/analisar`
 * do web, que não é habilidade do servidor: liga a resposta mais cuidadosa). Tocar escolhe e fecha.
 */
@Composable
private fun CaptainSkillsSheet(skills: List<CaptainSkill>, onDeep: () -> Unit, onPick: (CaptainSkill) -> Unit) {
    val dismiss = rememberDismiss()
    val c = Orvya.colors
    OrvyaScreen(title = "Habilidades", navigationIcon = NavIcon.Close("Fechar", dismiss)) {
        if (skills.isEmpty()) {
            EmptyStateView("Nenhuma habilidade disponível", icon = "wand.and.stars")
        } else {
            LazyColumn(Modifier.fillMaxSize().testTag("captain.habilidades.lista")) {
                item(key = "analisar") {
                    ListRow(Modifier.testTag("captain.habilidade.analisar"), onClick = onDeep) {
                        Box(Modifier.size(36.dp).background(CaptainColors.soft(), RoundedCornerShape(10.dp)), contentAlignment = Alignment.Center) {
                            Icon(sfIcon(DEEP_ICON), contentDescription = null, tint = CaptainColors.accent(), modifier = Modifier.size(20.dp))
                        }
                        Spacer(Modifier.width(12.dp))
                        Column(Modifier.weight(1f)) {
                            Text("Análise profunda", style = Orvya.type.body, color = c.ink)
                            Text(
                                "Resposta mais cuidadosa, para casos que pedem análise detalhada. Gasta mais créditos.",
                                style = Orvya.type.footnote, color = c.graphite,
                            )
                        }
                    }
                    RowDivider()
                }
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
 * "Nova conversa" no topo. Para todos, os créditos do mês no topo (do `captain/status`: a barra roxa, amarela no fim e
 * vermelha quando acabaram); para administradores, no fim, onde se configura o Captain (no computador). Tocar numa conversa
 * fecha a folha e a abre no chat, no lugar da atual.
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
    // O saldo de créditos atualizado ao abrir a folha.
    LaunchedEffect(Unit) { CaptainAccess.refresh(session) }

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
                    status?.takeIf { it.available }?.credits?.takeIf { it.total > 0 || it.blocked }?.let { credits ->
                        item(key = "credits") {
                            CreditsUsage(credits, status?.reason)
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
                                            PillButton("Nova conversa", Modifier.padding(top = 8.dp).testTag("captain.nova.vazio"), compact = true, kind = PillKind.CAPTAIN) { onNew() }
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

/**
 * Créditos do mês na folha Conversas (para todos): "X de Y créditos usados neste mês", a barra (roxa; amarela com poucos;
 * vermelha quando acabaram) e onde se contratam mais (no computador) ou, sem créditos, o motivo (quando eles voltam).
 */
@Composable
private fun CreditsUsage(credits: CaptainCredits, reason: String?) {
    val c = Orvya.colors
    val tint = when {
        credits.blocked -> c.statusDanger
        credits.low -> c.statusWarning
        else -> CaptainColors.accent()
    }
    Column(
        Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 12.dp)
            .semantics(mergeDescendants = true) {}.testTag("captain.creditos"),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Icon(sfIcon("bolt"), contentDescription = null, tint = tint, modifier = Modifier.size(16.dp))
            Spacer(Modifier.width(6.dp))
            Text(CaptainCreditsFormat.usage(credits), style = Orvya.type.subheadline.w(FontWeight.Medium), color = c.ink)
        }
        Spacer(Modifier.height(8.dp))
        UsageBar(credits.usedFraction, tint)
        Spacer(Modifier.height(6.dp))
        Text(
            when {
                credits.blocked -> reason?.ifBlank { null } ?: CaptainCreditsFormat.BLOCKED
                credits.low -> "Restam ${CaptainCreditsFormat.credits(credits.left)}. Quando acabarem, o Captain volta a responder no dia 1º."
                else -> "Cada pergunta gasta créditos conforme o tamanho do trabalho. Eles voltam no dia 1º de cada mês."
            },
            style = Orvya.type.caption,
            color = if (credits.blocked) c.statusDanger else c.graphite,
        )
    }
}

/** Barra do consumo do mês (cinza névoa, com a parte usada na cor do aviso). */
@Composable
private fun UsageBar(fraction: Float, color: Color) {
    Box(Modifier.fillMaxWidth().height(6.dp).clip(CircleShape).background(Orvya.colors.soft)) {
        Box(Modifier.fillMaxWidth(fraction).fillMaxHeight().clip(CircleShape).background(color))
    }
}

/** Tipo do item na escolha do @: o escolhido no fundo roxo suave do Captain, com a borda e o ícone roxos. */
@Composable
private fun Chip(title: String, icon: String, selected: Boolean = false, onClick: () -> Unit) {
    val c = Orvya.colors
    Row(
        Modifier.clip(CircleShape).background(if (selected) CaptainColors.soft() else c.soft)
            .border(1.dp, if (selected) CaptainColors.line() else Color.Transparent, CircleShape)
            .pressDim(onClick = onClick).padding(horizontal = 12.dp, vertical = 7.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(sfIcon(icon), contentDescription = null, tint = if (selected) CaptainColors.accent() else c.icon, modifier = Modifier.size(14.dp))
        Spacer(Modifier.width(6.dp))
        Text(
            title, style = Orvya.type.subheadline, color = if (selected) CaptainColors.ink() else c.ink, maxLines = 1, overflow = TextOverflow.Ellipsis,
            modifier = Modifier.widthIn(max = 220.dp),
        )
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
