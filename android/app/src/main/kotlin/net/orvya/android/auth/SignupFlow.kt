package net.orvya.android.auth

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.union
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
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
import androidx.compose.ui.draw.clip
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
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.OffsetMapping
import androidx.compose.ui.text.input.TransformedText
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.withLink
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import java.time.Instant
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import net.orvya.core.nav.LocalNavigator
import net.orvya.core.session.LocalSession
import net.orvya.core.state.LoadState
import net.orvya.core.state.rememberActionRunner
import net.orvya.core.state.rememberLoader
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.theme.w
import net.orvya.core.ui.ActionIconButton
import net.orvya.core.ui.BannerView
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.FieldBlock
import net.orvya.core.ui.FilledTextField
import net.orvya.core.ui.FilledValueLabel
import net.orvya.core.ui.HelpText
import net.orvya.core.ui.OptionListScreen
import net.orvya.core.ui.OrvyaDivider
import net.orvya.core.ui.OrvyaSymbol
import net.orvya.core.ui.PillButton
import net.orvya.core.ui.PillKind
import net.orvya.core.ui.TextLinkButton
import net.orvya.core.ui.pressDim
import net.orvya.core.ui.sfIcon
import net.orvya.kit.PendingSignup
import net.orvya.kit.Signup
import net.orvya.kit.SignupDraft

/** Etapas do cadastro, as mesmas do web (`SignupPage`): nome e e-mail, carteira, celular, senha e o código do e-mail. */
private enum class SignupStep(val progress: Int) { IDENTITY(1), VOLUME(2), PHONE(3), PASSWORD(4), CODE(5), EXISTING(0) }

private const val SITE = "https://orvya.net"

/**
 * Criar conta (escritório novo) dentro do app, com as etapas e as regras do cadastro do web e a mesma API
 * (`/auth/signup`, `/auth/signup/verify`, `/auth/signup/resend`). O escritório nasce na confirmação do código, que já abre a
 * sessão. Layout das telas públicas: o X (ou voltar) em círculo no alto, o símbolo, o título centralizado e os campos em
 * pílula; "Entrar" fica no rodapé da primeira etapa.
 */
@Composable
fun SignupFlowView(onClose: () -> Unit, onLogin: (email: String) -> Unit, onForgot: () -> Unit) {
    val session = LocalSession.current
    val settings = rememberLoader(Unit) { session.auth.publicSettings() }
    val loaded = (settings.state as? LoadState.Loaded)?.value
    var step by remember { mutableStateOf(SignupStep.IDENTITY) }
    var draft by remember { mutableStateOf(SignupDraft()) }
    var pending by remember { mutableStateOf<PendingSignup?>(null) }
    // Problemas apontados no próprio app (antes de enviar) ou devolvidos pela API, por campo.
    var problems by remember { mutableStateOf<Map<String, String>>(emptyMap()) }

    fun go(next: SignupStep) { problems = emptyMap(); step = next }
    fun back() = when (step) {
        SignupStep.IDENTITY, SignupStep.CODE -> onClose()
        SignupStep.VOLUME -> go(SignupStep.IDENTITY)
        SignupStep.PHONE -> go(SignupStep.VOLUME)
        SignupStep.PASSWORD -> go(SignupStep.PHONE)
        SignupStep.EXISTING -> go(SignupStep.IDENTITY)
    }
    BackHandler(enabled = step != SignupStep.IDENTITY && step != SignupStep.CODE) { back() }

    if (loaded != null && !loaded.signupEnabled) {
        SignupScaffold(close = true, progress = 0, onBack = onClose) {
            SignupHeading("Cadastro indisponível", "No momento, novos escritórios não podem ser criados por aqui. Fale com o suporte do Orvya.")
            PillButton("Voltar", kind = PillKind.SECONDARY, onClick = onClose)
        }
        return
    }
    val offer = loaded?.offer
    when (step) {
        SignupStep.IDENTITY -> IdentityStep(
            draft, problems, offerLine = Signup.offerLine(offer), trialNote = offer?.trialEnabled == true && !offer.cardRequiredForTrial,
            onChange = { draft = it; problems = emptyMap() }, onClose = onClose, onLogin = { onLogin(draft.email.trim()) },
            onNext = {
                val found = listOfNotNull(Signup.nameProblem(draft.name)?.let { "name" to it }, Signup.emailProblem(draft.email)?.let { "email" to it }).toMap()
                if (found.isEmpty()) go(SignupStep.VOLUME) else problems = found
            },
        )
        SignupStep.VOLUME -> VolumeStep(draft.processVolume, onBack = ::back) { draft = draft.copy(processVolume = it); go(SignupStep.PHONE) }
        SignupStep.PHONE -> PhoneStep(draft, problems, onChange = { draft = it; problems = emptyMap() }, onBack = ::back) {
            val found = listOfNotNull(Signup.phoneProblem(draft.phone)?.let { "phone" to it }, Signup.otherProblem(draft)?.let { "attribution.other" to it }).toMap()
            if (found.isEmpty()) go(SignupStep.PASSWORD) else problems = found
        }
        SignupStep.PASSWORD -> PasswordStep(
            draft, problems, trial = offer?.trialEnabled == true,
            onChange = { draft = it; problems = emptyMap() }, onBack = ::back,
            onSent = { pending = it; go(SignupStep.CODE) },
            onRejected = { fields ->
                when {
                    Signup.isExistingAccount(fields["email"]) -> go(SignupStep.EXISTING)
                    fields.containsKey("email") || fields.containsKey("name") -> { step = SignupStep.IDENTITY; problems = fields }
                    fields.containsKey("phone") || fields.containsKey("attribution.other") -> { step = SignupStep.PHONE; problems = fields }
                    else -> problems = fields
                }
            },
        )
        SignupStep.CODE -> pending?.let { p ->
            CodeStep(
                p, onPending = { pending = it }, onClose = onClose,
                onRestart = { draft = draft.copy(email = "", password = ""); pending = null; go(SignupStep.IDENTITY) },
            )
        } ?: LaunchedEffect(Unit) { go(SignupStep.IDENTITY) }
        SignupStep.EXISTING -> ExistingAccountStep(
            draft.email.trim(), onBack = ::back, onLogin = { onLogin(draft.email.trim()) }, onForgot = onForgot,
            onOtherEmail = { draft = draft.copy(email = "", password = ""); go(SignupStep.IDENTITY) },
        )
    }
}

/** 1: nome e e-mail. A API confere o e-mail só no envio, na etapa da senha. */
@Composable
private fun IdentityStep(
    draft: SignupDraft,
    problems: Map<String, String>,
    offerLine: String,
    trialNote: Boolean,
    onChange: (SignupDraft) -> Unit,
    onClose: () -> Unit,
    onLogin: () -> Unit,
    onNext: () -> Unit,
) {
    val c = Orvya.colors
    SignupScaffold(
        close = true, progress = SignupStep.IDENTITY.progress, onBack = onClose,
        footer = {
            OrvyaDivider()
            Row(Modifier.fillMaxWidth().padding(vertical = 18.dp), horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.CenterVertically) {
                Text("Já tem uma conta?", style = Orvya.type.callout, color = c.graphite)
                Spacer(Modifier.width(6.dp))
                TextLinkButton("Entrar", Modifier.testTag("signup.login"), style = Orvya.type.callout.w(FontWeight.SemiBold), onClick = onLogin)
            }
        },
    ) {
        SignupHeading("Comece a usar o Orvya", offerLine)
        FieldBlock("Como você se chama?", error = problems["name"]) {
            FilledTextField(
                "Nome e sobrenome", draft.name, { onChange(draft.copy(name = it.take(120))) },
                inputTag = "signup.name", pill = true, error = problems["name"] != null,
                capitalization = KeyboardCapitalization.Words, imeAction = ImeAction.Next,
            )
        }
        FieldBlock("Qual é o seu melhor e-mail?", error = problems["email"]) {
            FilledTextField(
                "voce@escritorio.com.br", draft.email, { onChange(draft.copy(email = it.trim())) },
                inputTag = "signup.email", pill = true, error = problems["email"] != null,
                keyboardType = KeyboardType.Email, imeAction = ImeAction.Done, onImeAction = onNext,
            )
        }
        PillButton("Continuar", Modifier.padding(top = 4.dp).testTag("signup.next"), enabled = draft.name.isNotBlank() && draft.email.isNotBlank(), onClick = onNext)
        if (trialNote) Text("Acabou o teste? Nada é cobrado sem você escolher um plano.", style = Orvya.type.footnote.w(FontWeight.SemiBold), color = c.ink)
        LegalText(legal("Ao continuar, você aceita os ", "."))
    }
}

/** 2: tamanho da carteira de processos, num toque. */
@Composable
private fun VolumeStep(selected: String?, onBack: () -> Unit, onPick: (String) -> Unit) {
    val c = Orvya.colors
    SignupScaffold(close = false, progress = SignupStep.VOLUME.progress, onBack = onBack) {
        SignupHeading("Qual é o tamanho da sua carteira de processos?", "Com essa resposta, conhecemos melhor o seu escritório.", symbol = false)
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Signup.volumes.forEach { (value, label) ->
                val on = value == selected
                Row(
                    Modifier.fillMaxWidth().height(54.dp).clip(CircleShape)
                        .border(if (on) 2.dp else 1.dp, if (on) c.brandPrimary else c.line, CircleShape)
                        .pressDim(true) { onPick(value) }.padding(horizontal = 22.dp).testTag("signup.volume.$value"),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(label, style = Orvya.type.body.w(if (on) FontWeight.SemiBold else FontWeight.Normal), color = c.ink, modifier = Modifier.weight(1f))
                    if (on) Icon(sfIcon("checkmark"), contentDescription = "Selecionado", tint = c.brandPrimary, modifier = Modifier.size(20.dp))
                }
            }
        }
    }
}

/** 3: celular com DDD (opcional e, quando informado, sem confirmação) e "Como conheceu o Orvya?" (opcional). */
@Composable
private fun PhoneStep(draft: SignupDraft, problems: Map<String, String>, onChange: (SignupDraft) -> Unit, onBack: () -> Unit, onNext: () -> Unit) {
    val navigator = LocalNavigator.current
    SignupScaffold(close = false, progress = SignupStep.PHONE.progress, onBack = onBack) {
        SignupHeading(
            "Qual é o seu celular?",
            "Opcional: você pode informar depois, em Meu perfil. Sem propaganda: pelo WhatsApp, enviamos só os avisos da sua conta.",
            symbol = false,
        )
        FieldBlock("Celular com DDD (opcional)", error = problems["phone"]) {
            FilledTextField(
                "(00) 00000-0000", draft.phone, { onChange(draft.copy(phone = Signup.phoneDigits(it).take(11))) },
                inputTag = "signup.phone", pill = true, error = problems["phone"] != null,
                keyboardType = KeyboardType.Phone, visualTransformation = PhoneMask,
            )
        }
        FieldBlock("Como conheceu o Orvya? (opcional)") {
            FilledValueLabel(
                Signup.sources.firstOrNull { it.first == draft.source }?.second, "Escolha uma opção",
                modifier = Modifier.testTag("signup.source"),
            ) {
                navigator.push {
                    OptionListScreen(
                        "Como conheceu o Orvya?",
                        Signup.sources.map { (value, label) -> ChoiceOption(value, label) },
                        draft.source ?: "",
                    ) { onChange(draft.copy(source = it)) }
                }
            }
        }
        if (draft.source == "OTHER") {
            FieldBlock("Conte como foi", required = true, error = problems["attribution.other"]) {
                FilledTextField("", draft.otherSource, { onChange(draft.copy(otherSource = it.take(300))) }, inputTag = "signup.other", pill = true)
            }
        }
        PillButton("Continuar", Modifier.padding(top = 4.dp).testTag("signup.next"), onClick = onNext)
    }
}

/** 4: a senha; o envio cria o pré-cadastro e manda o código para o e-mail. */
@Composable
private fun PasswordStep(
    draft: SignupDraft,
    problems: Map<String, String>,
    trial: Boolean,
    onChange: (SignupDraft) -> Unit,
    onBack: () -> Unit,
    onSent: (PendingSignup) -> Unit,
    onRejected: (Map<String, String>) -> Unit,
) {
    val session = LocalSession.current
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    var show by remember { mutableStateOf(false) }
    var local by remember { mutableStateOf<String?>(null) }
    val c = Orvya.colors
    fun send() {
        local = Signup.passwordProblem(draft.password)
        if (local != null) return
        scope.launch {
            var challenge: PendingSignup? = null
            val ok = runner.run { challenge = session.auth.signup(draft) }
            if (ok) challenge?.let(onSent) else runner.error?.let { e -> if (e.fieldMessages.isNotEmpty()) onRejected(e.fieldMessages) }
        }
    }
    SignupScaffold(close = false, progress = SignupStep.PASSWORD.progress, onBack = { if (!runner.isRunning) onBack() }) {
        SignupHeading("Última etapa: a sua senha", "Escolha a senha que você vai usar para entrar no Orvya.", symbol = false)
        val error = local ?: problems["password"]
        FieldBlock("Crie uma senha", required = true, error = error) {
            FilledTextField(
                "Sua senha", draft.password, { onChange(draft.copy(password = it)); local = null },
                inputTag = "signup.password", pill = true, error = error != null, secure = !show, enabled = !runner.isRunning,
                keyboardType = if (show) KeyboardType.Text else KeyboardType.Password, imeAction = ImeAction.Go, onImeAction = ::send,
                trailing = { ActionIconButton(if (show) "eye.slash" else "eye", if (show) "Ocultar senha" else "Mostrar senha", tint = c.icon) { show = !show } },
            )
        }
        HelpText("Use pelo menos 6 caracteres.")
        val general = runner.error?.takeIf { it.fieldMessages.isEmpty() }?.userMessage ?: problems["form"]
        general?.let { BannerView(it, tone = StatusTone.DANGER, modifier = Modifier.testTag("signup.error")) }
        PillButton(
            if (trial) "Começar meu teste grátis" else "Criar minha conta",
            Modifier.padding(top = 4.dp).testTag("signup.submit"),
            enabled = draft.password.isNotEmpty(), loading = runner.isRunning, onClick = ::send,
        )
        // O aceite dos avisos pelo WhatsApp só aparece quando há um celular informado (ele é opcional desde 12/2026).
        LegalText(
            legal(
                "Ao criar a conta, você aceita os ",
                if (draft.phone.isNotEmpty()) {
                    " e concorda em receber pelo WhatsApp, no celular informado, os avisos da sua conta e da assinatura. Para parar, é só responder PARAR."
                } else {
                    "."
                },
            ),
        )
    }
}

/** 5: código de seis dígitos enviado por e-mail; corrigir o e-mail reenvia o código no mesmo cadastro. */
@Composable
private fun CodeStep(pending: PendingSignup, onPending: (PendingSignup) -> Unit, onClose: () -> Unit, onRestart: () -> Unit) {
    val session = LocalSession.current
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    var code by remember { mutableStateOf("") }
    var editing by remember { mutableStateOf(false) }
    var email by remember(pending.email) { mutableStateOf(pending.email) }
    var notice by remember { mutableStateOf<String?>(null) }
    var local by remember { mutableStateOf<String?>(null) }
    var now by remember { mutableStateOf(Instant.now()) }
    LaunchedEffect(pending.token) { while (true) { now = Instant.now(); delay(1000) } }
    val wait = maxOf(0L, ((pending.resendAt ?: now).toEpochMilli() - now.toEpochMilli() + 999) / 1000)
    val expired = pending.expiresAt?.let { !now.isBefore(it) } == true
    val c = Orvya.colors

    fun resend(correct: Boolean) {
        if (correct) { local = Signup.emailProblem(email); if (local != null) return }
        notice = null
        scope.launch {
            var value: PendingSignup? = null
            val ok = runner.run { value = session.auth.resendSignup(pending.token, if (correct) email else null) }
            if (ok) value?.let {
                onPending(it); editing = false; code = ""
                notice = "Enviamos um novo código. Se não chegar em alguns minutos, olhe o spam."
            }
        }
    }
    fun confirm() {
        if (editing) { resend(true); return }
        if (code.length != 6) { local = "Digite os seis números do código."; return }
        scope.launch { runner.run { session.auth.verifySignup(pending.token, code); session.didOpenSession() } }
    }

    SignupScaffold(close = true, progress = SignupStep.CODE.progress, onBack = onClose) {
        SignupHeading(
            "Confirme o seu e-mail",
            buildAnnotatedString {
                append("Mandamos um código de 6 dígitos para ")
                withStyle(SpanStyle(fontWeight = FontWeight.SemiBold, color = c.ink)) { append(pending.email) }
                append(". Se não aparecer, olhe também o spam.")
            },
        )
        val error = local ?: runner.message("code") ?: runner.message("email")
        if (editing) {
            FieldBlock("E-mail correto", required = true, error = error) {
                FilledTextField("", email, { email = it.trim(); local = null }, inputTag = "signup.newEmail", pill = true, keyboardType = KeyboardType.Email)
            }
        } else {
            FieldBlock("Código recebido", error = error) {
                FilledTextField(
                    "000000", code, { code = it.filter(Char::isDigit).take(6); local = null },
                    inputTag = "signup.code", pill = true, error = error != null, keyboardType = KeyboardType.NumberPassword,
                    imeAction = ImeAction.Done, onImeAction = ::confirm,
                )
            }
            HelpText(if (expired) "O código venceu. Peça outro abaixo." else "O código vale por 15 minutos.")
        }
        runner.generalMessage?.let { BannerView(it, tone = StatusTone.DANGER, modifier = Modifier.testTag("signup.error")) }
        notice?.let { Text(it, style = Orvya.type.footnote, color = c.graphite) }
        PillButton(
            if (editing) "Salvar e reenviar o código" else "Confirmar e entrar",
            Modifier.testTag("signup.confirm"),
            enabled = if (editing) wait == 0L else !expired && code.length == 6,
            loading = runner.isRunning, onClick = ::confirm,
        )
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
            TextLinkButton(if (wait > 0) "Reenviar em $wait s" else "Reenviar código", Modifier.testTag("signup.resend"), enabled = wait == 0L && !runner.isRunning) { resend(false) }
            TextLinkButton(if (editing) "Voltar ao código" else "Corrigir e-mail", enabled = !runner.isRunning) { editing = !editing; local = null }
        }
        Spacer(Modifier.height(4.dp))
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.CenterVertically) {
            Text("Quer usar outro e-mail?", style = Orvya.type.footnote, color = c.graphite)
            Spacer(Modifier.width(4.dp))
            TextLinkButton("Recomeçar", style = Orvya.type.footnote.w(FontWeight.SemiBold), enabled = !runner.isRunning, onClick = onRestart)
        }
    }
}

/** E-mail de uma conta que já existe: entrar, recuperar a senha ou usar outro e-mail. */
@Composable
private fun ExistingAccountStep(email: String, onBack: () -> Unit, onLogin: () -> Unit, onForgot: () -> Unit, onOtherEmail: () -> Unit) {
    val c = Orvya.colors
    SignupScaffold(close = false, progress = 0, onBack = onBack) {
        SignupHeading(
            "Esse e-mail já tem conta no Orvya",
            buildAnnotatedString {
                append("Encontramos uma conta com ")
                withStyle(SpanStyle(fontWeight = FontWeight.SemiBold, color = c.ink)) { append(email) }
                append(". Entre para continuar ou recupere a senha.")
            },
        )
        PillButton("Entrar com este e-mail", Modifier.testTag("signup.existing.login"), onClick = onLogin)
        PillButton("Recuperar a senha", kind = PillKind.SECONDARY, onClick = onForgot)
        TextLinkButton("Usar outro e-mail", Modifier.fillMaxWidth(), onClick = onOtherEmail)
    }
}

/**
 * Moldura das telas do cadastro: o botão em círculo no alto à esquerda (X para fechar ou a seta para voltar), a barra de
 * andamento das cinco etapas, o conteúdo com rolagem e, opcionalmente, o rodapé fixo embaixo.
 */
@Composable
private fun SignupScaffold(
    close: Boolean,
    progress: Int,
    onBack: () -> Unit,
    footer: (@Composable () -> Unit)? = null,
    content: @Composable () -> Unit,
) {
    val c = Orvya.colors
    Column(
        Modifier.fillMaxSize().background(c.canvas)
            .windowInsetsPadding(WindowInsets.statusBars.union(WindowInsets.navigationBars).union(WindowInsets.ime)),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Row(
            Modifier.widthIn(max = 520.dp).fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Box(
                Modifier.size(44.dp).border(1.dp, c.line, CircleShape).clip(CircleShape)
                    .pressDim(true, onClick = onBack)
                    .semantics { contentDescription = if (close) "Fechar" else "Voltar" }
                    .testTag(if (close) "signup.close" else "signup.back"),
                contentAlignment = Alignment.Center,
            ) { Icon(sfIcon(if (close) "xmark" else "chevron.left"), contentDescription = null, tint = c.ink, modifier = Modifier.size(22.dp)) }
            if (progress > 0) {
                Spacer(Modifier.width(16.dp))
                Box(Modifier.weight(1f).height(6.dp).clip(CircleShape).background(c.soft)) {
                    Box(Modifier.fillMaxWidth(progress / 5f).height(6.dp).clip(CircleShape).background(c.brandPrimary))
                }
                Spacer(Modifier.width(16.dp))
                Text("$progress de 5", style = Orvya.type.footnote, color = c.graphite)
            }
        }
        Column(
            Modifier.weight(1f).widthIn(max = 520.dp).fillMaxWidth().verticalScroll(rememberScrollState())
                .padding(horizontal = OrvyaLayout.margin).padding(top = 12.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(18.dp),
        ) { content() }
        if (footer != null) Column(Modifier.widthIn(max = 520.dp).fillMaxWidth().padding(horizontal = OrvyaLayout.margin)) { footer() }
    }
}

@Composable
private fun SignupHeading(title: String, subtitle: String, symbol: Boolean = true) = SignupHeading(title, AnnotatedString(subtitle), symbol)

/** O símbolo do Orvya (nas telas de entrada e confirmação), o título em negrito e o texto de apoio, centralizados. */
@Composable
private fun SignupHeading(title: String, subtitle: AnnotatedString, symbol: Boolean = true) {
    val c = Orvya.colors
    Column(Modifier.fillMaxWidth().padding(bottom = 8.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        if (symbol) {
            OrvyaSymbol(56.dp)
            Spacer(Modifier.height(20.dp))
        } else {
            Spacer(Modifier.height(8.dp))
        }
        Text(
            title, style = Orvya.type.title.w(FontWeight.Bold), color = c.ink, textAlign = TextAlign.Center,
            modifier = Modifier.semantics { heading() },
        )
        Spacer(Modifier.height(10.dp))
        Text(subtitle, style = Orvya.type.callout, color = c.graphite, textAlign = TextAlign.Center)
    }
}

/** Aviso legal com os links dos Termos de Uso e da Política de Privacidade do site. */
@Composable
private fun legal(prefix: String, suffix: String): AnnotatedString {
    val link = TextLinkStyles(SpanStyle(color = Orvya.colors.brandPrimary, fontWeight = FontWeight.SemiBold))
    return buildAnnotatedString {
        append(prefix)
        withLink(LinkAnnotation.Url("$SITE/termos", link)) { append("Termos de Uso") }
        append(" e a ")
        withLink(LinkAnnotation.Url("$SITE/privacidade", link)) { append("Política de Privacidade") }
        append(" do Orvya")
        append(suffix)
    }
}

@Composable
private fun LegalText(text: AnnotatedString) {
    Text(text, style = Orvya.type.footnote, color = Orvya.colors.graphite, modifier = Modifier.fillMaxWidth())
}

/** Máscara do celular enquanto digita: "(45) 99999-9999", guardando só os dígitos. */
internal object PhoneMask : VisualTransformation {
    override fun filter(text: AnnotatedString): TransformedText {
        val d = text.text
        val out = StringBuilder()
        // Posição de cada dígito no texto mascarado, para o cursor andar junto.
        val map = IntArray(d.length + 1)
        d.forEachIndexed { i, ch ->
            when (i) {
                0 -> out.append('(')
                2 -> out.append(") ")
                7 -> out.append('-')
            }
            map[i] = out.length
            out.append(ch)
        }
        map[d.length] = out.length
        val mapping = object : OffsetMapping {
            override fun originalToTransformed(offset: Int) = map[offset.coerceIn(0, d.length)]
            override fun transformedToOriginal(offset: Int): Int {
                for (i in 0..d.length) if (map[i] >= offset) return i
                return d.length
            }
        }
        return TransformedText(AnnotatedString(out.toString()), mapping)
    }
}
