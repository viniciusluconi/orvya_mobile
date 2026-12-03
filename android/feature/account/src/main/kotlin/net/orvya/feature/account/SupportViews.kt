package net.orvya.feature.account

import android.content.Context
import android.net.Uri
import androidx.browser.customtabs.CustomTabsIntent
import androidx.compose.foundation.Image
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
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.LinkAnnotation
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLinkStyles
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withLink
import androidx.compose.ui.unit.dp
import java.net.HttpURLConnection
import java.net.URL
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import net.orvya.core.files.openUrl
import net.orvya.core.nav.AppRoute
import net.orvya.core.nav.LocalNavigator
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.rememberRouteOpener
import net.orvya.core.session.LocalSession
import net.orvya.core.state.rememberLoader
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.OrvyaRadius
import net.orvya.core.theme.StatusTone
import net.orvya.core.theme.w
import net.orvya.core.ui.ActionIconButton
import net.orvya.core.ui.FormNavRow
import net.orvya.core.ui.FormRow
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.LoadingStateView
import net.orvya.core.ui.OrvyaDivider
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.OrvyaTextInput
import net.orvya.core.ui.PillButton
import net.orvya.core.ui.PillKind
import net.orvya.core.ui.RefreshBox
import net.orvya.core.ui.StateMessageView
import net.orvya.core.ui.TextLinkButton
import net.orvya.core.ui.fieldBackground
import net.orvya.core.ui.sfIcon
import net.orvya.feature.account.data.AccountProfileService
import net.orvya.feature.account.data.SupportChatMessage
import net.orvya.feature.account.data.SupportChatRules
import net.orvya.feature.account.data.SupportChatService
import net.orvya.feature.account.data.SupportChatStatus
import net.orvya.kit.ApiClient
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.SaoPaulo
import net.orvya.kit.userMessage

private data class SupportGuide(val title: String, val tip: String, val module: String, val icon: String)

private val supportGuides = listOf(
    SupportGuide("Processos", "Andamentos, prazos e audiências.", "matters", "briefcase"),
    SupportGuide("Agenda", "Tarefas e compromissos da equipe.", "agenda", "calendar"),
    SupportGuide("Contatos", "Clientes, partes e atendimentos.", "contacts", "person.2"),
    SupportGuide("Documentos", "Modelos e arquivos.", "documents", "doc.on.doc"),
)

/** Abre a página no navegador dentro do app (Custom Tab, o `SFSafariViewController` do iPhone). */
internal fun openInAppBrowser(context: Context, url: String) {
    runCatching { CustomTabsIntent.Builder().setShowTitle(true).build().launchUrl(context, Uri.parse(url)) }
        .onFailure { openUrl(context, url) }
}

/** Suporte: central de ajuda, atalhos "Comece por aqui", vídeos e, com `features.supportChat`, o chat de suporte. */
@Composable
internal fun SupportScreen() {
    val session = LocalSession.current
    val context = LocalContext.current
    val navigator = LocalNavigator.current
    val openRoute = rememberRouteOpener()
    val me = session.me
    val firstName = SupportChatRules.callName(me?.user?.name ?: "", me?.user?.nickname)
    val loader = rememberLoader(Unit) { AccountProfileService(session.client).publicSettings() }
    OrvyaScreen(title = "Suporte") {
        RefreshBox(onRefresh = { loader.load() }) {
            OrvyaForm(Modifier.testTag("account.lista")) {
                FormSection {
                    FormRow {
                        Text("Olá, $firstName! Como podemos ajudar?", style = Orvya.type.headline, color = Orvya.colors.ink, modifier = Modifier.weight(1f).semantics { heading() })
                    }
                }
                if (me?.flag("supportChat") == true) {
                    FormSection(footer = "Atendimento pela equipe do Orvya, com o assistente virtual identificado como IA.") {
                        FormNavRow("Conversar com o suporte", Modifier.testTag("support.chat"), icon = "bubble.left.and.bubble.right") {
                            navigator.push { SupportChatView() }
                        }
                    }
                }
                FormSection {
                    FormRow(Modifier.testTag("support.helpCenter"), onClick = { openInAppBrowser(context, "https://orvya.net/ajuda") }) {
                        Icon(sfIcon("book"), contentDescription = null, tint = Orvya.colors.brandPrimary, modifier = Modifier.size(22.dp))
                        Spacer(Modifier.width(16.dp))
                        Column(Modifier.weight(1f)) {
                            Text("Central de ajuda", style = Orvya.type.body, color = Orvya.colors.brandPrimary)
                            Text("Guias passo a passo e soluções para problemas comuns.", style = Orvya.type.caption, color = Orvya.colors.graphite)
                        }
                    }
                    FormRow(onClick = { openEmail(context, SupportChatRules.SUPPORT_EMAIL) }) {
                        Icon(sfIcon("envelope"), contentDescription = null, tint = Orvya.colors.brandPrimary, modifier = Modifier.size(22.dp))
                        Spacer(Modifier.width(16.dp))
                        Text("E-mail: ${SupportChatRules.SUPPORT_EMAIL}", style = Orvya.type.body, color = Orvya.colors.brandPrimary, modifier = Modifier.weight(1f))
                    }
                }
                FormSection("Comece por aqui") {
                    supportGuides.forEach { g ->
                        FormRow(onClick = { openRoute(AppRoute.Module(g.module)) }) {
                            Icon(sfIcon(g.icon), contentDescription = null, tint = Orvya.colors.icon, modifier = Modifier.size(22.dp))
                            Spacer(Modifier.width(16.dp))
                            Column(Modifier.weight(1f)) {
                                Text(g.title, style = Orvya.type.body, color = Orvya.colors.ink)
                                Text(g.tip, style = Orvya.type.caption, color = Orvya.colors.graphite)
                            }
                            Icon(sfIcon("chevron.right"), contentDescription = null, tint = Orvya.colors.graphite.copy(alpha = 0.6f), modifier = Modifier.size(18.dp))
                        }
                    }
                }
                FormSection("Aprenda mais sobre o Orvya") {
                    val settings = loader.value
                    val error = loader.error
                    when {
                        settings != null -> {
                            if (settings.videos.isEmpty()) FormText("Nenhum vídeo publicado ainda.", color = Orvya.colors.graphite)
                            settings.videos.forEach { v ->
                                FormRow(onClick = { openInAppBrowser(context, v.url) }) {
                                    VideoThumbnail(v.thumbnail)
                                    Spacer(Modifier.width(12.dp))
                                    Text(v.title, style = Orvya.type.body, color = Orvya.colors.ink, maxLines = 2, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
                                }
                            }
                        }
                        error != null -> InlineRetryRow(error) { loader.load() }
                        else -> LoadingRow()
                    }
                }
            }
        }
    }
}

/** Miniatura do vídeo (baixada do endereço público, com cache em memória), ou o ícone de vídeo. */
@Composable
private fun VideoThumbnail(url: String?) {
    var image by remember(url) { mutableStateOf(url?.let { AccountImages.get("thumb:$it") }) }
    LaunchedEffect(url) {
        if (url == null || image != null || !url.startsWith("https://")) return@LaunchedEffect
        val decoded = withContext(Dispatchers.IO) {
            runCatching {
                val conn = URL(url).openConnection() as HttpURLConnection
                conn.connectTimeout = 10_000
                conn.readTimeout = 10_000
                try {
                    if (conn.responseCode in 200..299) AccountImages.decode(conn.inputStream.use { it.readBytes() }, maxSide = 320) else null
                } finally {
                    conn.disconnect()
                }
            }.getOrNull()
        }
        if (decoded != null) {
            AccountImages.put("thumb:$url", decoded)
            image = decoded
        }
    }
    Box(Modifier.size(width = 80.dp, height = 45.dp).clip(RoundedCornerShape(6.dp)).a11yHidden(), contentAlignment = Alignment.Center) {
        val img = image
        if (img != null) {
            Image(img, contentDescription = null, contentScale = ContentScale.Crop, modifier = Modifier.fillMaxSize())
        } else {
            Icon(sfIcon("play.rectangle.fill"), contentDescription = null, tint = Orvya.colors.brandPrimary, modifier = Modifier.size(28.dp))
        }
    }
}

// MARK: - Chat de suporte

/**
 * Estado do chat: conversa guiada (saudação → telefone → mensagem) sem atendimento aberto; depois, a conversa, com consulta a
 * cada 4 s enquanto a tela está aberta (sem SSE, como o web).
 */
@Stable
internal class SupportChatModel(client: ApiClient) {
    enum class Phase { LOADING, FAILED, OFF, GUIDED, TALK }

    private val service = SupportChatService(client)
    var phase by mutableStateOf(Phase.LOADING)
    var failure by mutableStateOf("")
    var status by mutableStateOf<SupportChatStatus?>(null)
    var messages by mutableStateOf(listOf<SupportChatMessage>())
    var pending by mutableStateOf<String?>(null)
    var serverTyping by mutableStateOf(false)
    var waitUntil by mutableStateOf<Long?>(null)
    var closed by mutableStateOf(false)
    var received by mutableStateOf<String?>(null)
    /** Telefone escolhido na conversa guiada (antes da mensagem). */
    var phone by mutableStateOf<String?>(null)
    var introPhone by mutableStateOf<String?>(null)

    private var seq = 0
    private val sent = mutableListOf<Long>()
    private var failures = 0

    val typing: Boolean get() = serverTyping || (waitUntil?.let { it > System.currentTimeMillis() } ?: false)

    suspend fun load() {
        phase = Phase.LOADING
        try {
            val s = service.status()
            status = s
            phase = if (!s.enabled) Phase.OFF else if (s.open) Phase.TALK else Phase.GUIDED
        } catch (e: ApiError.Cancelled) {
        } catch (e: ApiError) {
            if (e.code == "CHAT_DISABLED") phase = Phase.OFF else {
                failure = e.userMessage
                phase = Phase.FAILED
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            failure = ApiError.GENERIC_MESSAGE
            phase = Phase.FAILED
        }
    }

    /** Uma consulta; devolve a espera até a próxima (ou `null` para parar). */
    private suspend fun pollOnce(): Long? {
        return try {
            val r = service.messages(seq)
            failures = 0
            status = status?.copy(online = r.online == true)
            closed = r.closed
            serverTyping = r.typing == true
            absorb(r.messages)
            SupportChatRules.POLL_OPEN_MS
        } catch (e: ApiError.Cancelled) {
            SupportChatRules.POLL_OPEN_MS
        } catch (e: ApiError) {
            when (e.code) {
                "CHAT_NOT_FOUND" -> { restart(); null }
                "CHAT_DISABLED" -> { phase = Phase.OFF; null }
                else -> { failures += 1; minOf(60_000L, 10_000L * failures) }
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            failures += 1
            minOf(60_000L, 10_000L * failures)
        }
    }

    suspend fun poll() {
        while (phase == Phase.TALK) {
            val wait = pollOnce() ?: return
            delay(wait)
        }
    }

    private fun absorb(incoming: List<SupportChatMessage>) {
        if (incoming.isEmpty()) return
        val fresh = incoming.filter { it.seq > seq }
        seq = maxOf(seq, incoming.maxOf { it.seq })
        messages = SupportChatRules.merge(messages, incoming)
        if (fresh.any { !it.isMine }) {
            waitUntil = null
            received = null
        }
    }

    private fun restart() {
        seq = 0
        messages = emptyList()
        received = null
        serverTyping = false
        waitUntil = null
        closed = false
        phone = null
        introPhone = null
        status = status?.copy(open = false)
        phase = Phase.GUIDED
    }

    private fun check(raw: String): String? = SupportChatRules.textError(raw) ?: SupportChatRules.sendGate(sent)

    /** Começa o atendimento: devolve o erro (campo e mensagem) ou `null`. */
    suspend fun start(raw: String): Pair<String?, String>? {
        val phone = phone ?: return "phone" to "Informe o telefone."
        check(raw)?.let { return "message" to it }
        if (status?.preview == true) return "message" to SupportChatRules.PREVIEW_NOTICE
        val text = SupportChatRules.cleanText(raw)
        sent += System.currentTimeMillis()
        pending = text
        try {
            val r = service.start(phone, text)
            seq = 0
            messages = emptyList()
            introPhone = phone
            closed = r.closed
            status = status?.copy(online = r.online == true, open = true)
            val incoming = r.messages
            absorb(incoming)
            if (status?.assistant == true) {
                waitUntil = System.currentTimeMillis() + SupportChatRules.ASSISTANT_WAIT_MS
            } else if (incoming.none { !it.isMine }) {
                received = SupportChatRules.receivedNotice(status)
            }
            phase = Phase.TALK
            return null
        } catch (e: ApiError) {
            if (e.code == "CHAT_DISABLED") { phase = Phase.OFF; return null }
            e.fieldMessages["phone"]?.let { return "phone" to it }
            e.fieldMessages["message"]?.let { return "message" to it }
            return null to e.userMessage
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            return null to ApiError.GENERIC_MESSAGE
        } finally {
            pending = null
        }
    }

    suspend fun send(raw: String): String? {
        check(raw)?.let { return it }
        if (status?.preview == true) return SupportChatRules.PREVIEW_NOTICE
        val text = SupportChatRules.cleanText(raw)
        sent += System.currentTimeMillis()
        pending = text
        try {
            val m = service.send(text)
            absorb(listOf(m))
            closed = false
            if (status?.assistant == true) waitUntil = System.currentTimeMillis() + SupportChatRules.ASSISTANT_WAIT_MS
            return null
        } catch (e: ApiError) {
            if (e.code == "CHAT_NOT_FOUND") { restart(); return "O atendimento foi encerrado. Comece uma nova conversa." }
            if (e.code == "CHAT_DISABLED") { phase = Phase.OFF; return null }
            return e.fieldMessages["text"] ?: e.userMessage
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            return ApiError.GENERIC_MESSAGE
        } finally {
            pending = null
        }
    }
}

@Composable
internal fun SupportChatView() {
    val session = LocalSession.current
    val context = LocalContext.current
    val model = remember(session.client) { SupportChatModel(session.client) }
    var phoneDraft by remember { mutableStateOf("") }
    LaunchedEffect(model) {
        model.load()
        SupportChatRules.knownPhone(model.status?.phoneValue)?.let { phoneDraft = SupportChatRules.formatPhone(it) }
    }
    val scope = rememberCoroutineScope()
    OrvyaScreen(title = "Suporte Orvya") {
        Column(Modifier.fillMaxSize().background(Orvya.colors.canvas)) {
            model.status?.line?.let { (text, online) ->
                Box(Modifier.fillMaxWidth().padding(bottom = 6.dp), contentAlignment = Alignment.Center) {
                    AccountStatusLine(text, if (online) StatusTone.SUCCESS else StatusTone.NEUTRAL)
                }
            }
            when (model.phase) {
                SupportChatModel.Phase.LOADING -> LoadingStateView()
                SupportChatModel.Phase.FAILED -> StateMessageView("Não foi possível abrir o chat", model.failure, "exclamationmark.bubble") {
                    PillButton("Tentar novamente", Modifier.widthIn(max = 260.dp), kind = PillKind.SECONDARY) { scope.launch { model.load() } }
                }
                SupportChatModel.Phase.OFF -> StateMessageView(
                    "Atendimento por e-mail",
                    "O chat está fora do ar no momento. Escreva para ${SupportChatRules.SUPPORT_EMAIL} que respondemos por lá.",
                    "envelope",
                ) {
                    PillButton("Escrever e-mail", Modifier.widthIn(max = 260.dp), kind = PillKind.SECONDARY) { openEmail(context, SupportChatRules.SUPPORT_EMAIL) }
                }
                SupportChatModel.Phase.GUIDED, SupportChatModel.Phase.TALK -> SupportConversation(model, phoneDraft) { phoneDraft = it }
            }
        }
    }
}

@Composable
private fun SupportConversation(model: SupportChatModel, phoneDraft: String, onPhoneDraft: (String) -> Unit) {
    val session = LocalSession.current
    val scope = rememberCoroutineScope()
    val name = SupportChatRules.callName(session.me?.user?.name ?: "", session.me?.user?.nickname)
    val guided = model.phase == SupportChatModel.Phase.GUIDED
    val listState = rememberLazyListState()
    var draft by remember { mutableStateOf("") }
    var error by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    val talking = model.phase == SupportChatModel.Phase.TALK
    LaunchedEffect(talking) { if (talking) model.poll() }
    // O "digitando…" do assistente some sozinho depois da espera.
    LaunchedEffect(model.waitUntil) {
        val until = model.waitUntil ?: return@LaunchedEffect
        delay(maxOf(0L, until - System.currentTimeMillis()))
        if (model.waitUntil == until) model.waitUntil = null
    }
    val itemCount = listState.layoutInfo.totalItemsCount
    LaunchedEffect(model.messages.size, model.phone, model.pending, model.typing) {
        if (itemCount > 0) runCatching { listState.animateScrollToItem(itemCount - 1) }
    }

    fun submit() {
        scope.launch {
            busy = true
            val text = draft
            try {
                if (guided) {
                    val problem = model.start(text)
                    if (problem != null) {
                        error = problem.second
                        if (problem.first == "phone") model.phone = null
                        return@launch
                    }
                } else {
                    val problem = model.send(text)
                    if (problem != null) {
                        error = problem
                        return@launch
                    }
                }
                error = null
                draft = ""
            } finally {
                busy = false
            }
        }
    }

    Column(Modifier.fillMaxSize()) {
        LazyColumn(
            Modifier.weight(1f).fillMaxWidth(),
            state = listState,
            contentPadding = PaddingValues(OrvyaLayout.margin),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            if (guided || model.introPhone != null) {
                item(key = "greeting") { SupportChatBubble(SupportChatRules.greeting(name), mine = false) }
                item(key = "phoneQuestion") { SupportChatBubble(SupportChatRules.PHONE_QUESTION, mine = false) }
                val phone = model.phone ?: model.introPhone
                if (phone != null) {
                    item(key = "phone") { SupportChatBubble(SupportChatRules.formatPhone(phone), mine = true) }
                    item(key = "messageQuestion") { SupportChatBubble(SupportChatRules.MESSAGE_QUESTION, mine = false) }
                }
            }
            items(model.messages, key = { it.id }) { m ->
                if (m.isNotice) {
                    Text(m.text, style = Orvya.type.footnote, color = Orvya.colors.graphite, textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth())
                } else {
                    SupportChatBubble(m.text, m.isMine, m.authorLabel, m.at)
                }
            }
            model.pending?.let { pending ->
                item(key = "pending") {
                    Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.End) {
                        SupportChatBubble(pending, mine = true, modifier = Modifier.alpha(0.6f))
                        Text("Enviando…", style = Orvya.type.caption2, color = Orvya.colors.graphite)
                    }
                }
            }
            model.received?.let { received ->
                item(key = "received") {
                    Text(received, style = Orvya.type.footnote, color = Orvya.colors.graphite, textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth())
                }
            }
            if (model.typing) {
                item(key = "typing") {
                    Text("digitando…", style = Orvya.type.caption, color = Orvya.colors.graphite, modifier = Modifier.semantics { contentDescription = "A equipe está digitando" })
                }
            }
            if (model.closed) {
                item(key = "closed") {
                    Text("Atendimento encerrado. Escreva para reabrir.", style = Orvya.type.footnote, color = Orvya.colors.graphite, textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth())
                }
            }
            if (model.status?.preview == true) {
                item(key = "preview") {
                    Text(SupportChatRules.PREVIEW_NOTICE, style = Orvya.type.footnote, color = Orvya.colors.statusWarning, textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth())
                }
            }
        }
        OrvyaDivider()
        error?.let {
            Text(it, style = Orvya.type.footnote, color = Orvya.colors.statusDanger, modifier = Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin).padding(top = 6.dp))
        }
        if (guided && model.phone == null) {
            Row(Modifier.fillMaxWidth().padding(OrvyaLayout.margin), verticalAlignment = Alignment.CenterVertically) {
                Row(Modifier.weight(1f).fieldBackground(), verticalAlignment = Alignment.CenterVertically) {
                    OrvyaTextInput(phoneDraft, onPhoneDraft, "Telefone com DDD", Modifier.weight(1f).testTag("support.phone"), keyboardType = KeyboardType.Phone)
                }
                Spacer(Modifier.width(10.dp))
                PillButton("Continuar", compact = true, enabled = model.status?.preview != true) {
                    val e = SupportChatRules.phoneError(phoneDraft)
                    if (e != null) {
                        error = e
                    } else {
                        error = null
                        model.phone = SupportChatRules.phoneE164(phoneDraft)
                    }
                }
            }
        } else {
            Row(Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 8.dp), verticalAlignment = Alignment.Bottom) {
                Row(Modifier.weight(1f).fieldBackground().padding(vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                    OrvyaTextInput(
                        draft, { draft = it }, "Escreva sua mensagem",
                        Modifier.weight(1f).testTag("support.message"),
                        singleLine = false,
                        maxLines = 5,
                    )
                }
                if (guided) {
                    TextLinkButton("Trocar telefone", Modifier.padding(horizontal = 6.dp), style = Orvya.type.caption) { model.phone = null }
                }
                ActionIconButton(
                    "paperplane.fill",
                    "Enviar mensagem",
                    Modifier.testTag("support.send"),
                    enabled = !busy && draft.isNotBlank() && model.status?.preview != true,
                ) { submit() }
            }
        }
    }
}

/** Balão da conversa. Links http e https viram toque; o texto nunca é interpretado como marcação. */
@Composable
private fun SupportChatBubble(text: String, mine: Boolean, author: String? = null, at: java.time.Instant? = null, modifier: Modifier = Modifier) {
    val session = LocalSession.current
    val c = Orvya.colors
    Row(modifier.fillMaxWidth().semantics(mergeDescendants = true) {}, horizontalArrangement = if (mine) Arrangement.End else Arrangement.Start) {
        if (mine) Spacer(Modifier.width(40.dp))
        Column(Modifier.weight(1f, fill = false), horizontalAlignment = if (mine) Alignment.End else Alignment.Start, verticalArrangement = Arrangement.spacedBy(3.dp)) {
            if (author != null) {
                Text(author, style = Orvya.type.caption2.w(FontWeight.SemiBold), color = if (author.contains("IA")) c.aiViolet else c.graphite)
            }
            SelectionContainer {
                Text(
                    chatAnnotated(text, if (mine) androidx.compose.ui.graphics.Color.White else c.brandPrimary),
                    style = Orvya.type.body,
                    color = if (mine) androidx.compose.ui.graphics.Color.White else c.ink,
                    modifier = Modifier.background(if (mine) c.buttonPrimary else c.soft, RoundedCornerShape(OrvyaRadius.card)).padding(horizontal = 12.dp, vertical = 8.dp),
                )
            }
            if (at != null) Text(BR.time(at, session.me?.timeZone ?: SaoPaulo), style = Orvya.type.caption2, color = c.graphite)
        }
        if (!mine) Spacer(Modifier.width(40.dp))
    }
}

private fun chatAnnotated(text: String, linkColor: androidx.compose.ui.graphics.Color): AnnotatedString = buildAnnotatedString {
    for (part in SupportChatRules.linkParts(text)) {
        val url = part.url
        if (url != null) {
            withLink(LinkAnnotation.Url(url, TextLinkStyles(SpanStyle(color = linkColor, textDecoration = TextDecoration.Underline)))) { append(part.text) }
        } else {
            append(part.text)
        }
    }
}
