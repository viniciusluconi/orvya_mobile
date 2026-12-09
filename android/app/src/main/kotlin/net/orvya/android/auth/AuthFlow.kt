package net.orvya.android.auth

import android.net.Uri
import androidx.compose.foundation.Image
import net.orvya.core.ui.sfIcon
import net.orvya.core.ui.pressDim
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.draw.clip
import androidx.compose.material3.Icon
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.border
import androidx.compose.foundation.background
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
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import java.time.Instant
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import net.orvya.android.R
import net.orvya.core.nav.NavStack
import net.orvya.core.nav.NavStackHost
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.rememberDismiss
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.state.LoadState
import net.orvya.core.state.rememberActionRunner
import net.orvya.core.state.rememberLoader
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.theme.w
import net.orvya.core.ui.ActionIconButton
import net.orvya.core.ui.BannerView
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.FieldBlock
import net.orvya.core.ui.FilledTextField
import net.orvya.core.ui.HelpText
import net.orvya.core.ui.LoadingStateView
import net.orvya.core.ui.OrvyaDivider
import net.orvya.core.ui.OrvyaLogo
import net.orvya.core.ui.PillButton
import net.orvya.core.ui.PillKind
import net.orvya.core.ui.PromptDialog
import net.orvya.core.ui.TextLinkButton
import net.orvya.kit.ApiError
import net.orvya.kit.ResetChallenge

/** Estado do login com o Google em andamento (o retorno chega pela Activity). */
class GoogleAuthState {
    var busy by mutableStateOf(false)
    var error by mutableStateOf<String?>(null)
    var pendingCallback by mutableStateOf<GoogleSignIn.Callback?>(null)
}

/**
 * Telas públicas: entrar (e-mail e senha ou Google), recuperar a senha e aceitar convite. O cadastro de escritório fica na
 * web.
 */
@Composable
fun AuthFlowView(google: GoogleAuthState, inviteToken: String?, onInviteHandled: () -> Unit) {
    val stack = remember { NavStack() }
    LaunchedEffect(inviteToken) {
        if (inviteToken != null) {
            stack.push { AcceptInviteView(inviteToken) }
            onInviteHandled()
        }
    }
    val session = LocalSession.current
    fun openLogin(email: String = "") = stack.push {
        LoginView(
            google = google,
            onForgot = { stack.push { ForgotPasswordView() } },
            onInvite = { token -> stack.push { AcceptInviteView(token) } },
            onClose = { stack.pop() },
            initialEmail = email,
        )
    }
    fun openSignup() = stack.push {
        SignupFlowView(
            onClose = { stack.pop() },
            // "Já tem uma conta?" ou o e-mail que já tem conta: troca o cadastro pela entrada, com o e-mail preenchido.
            onLogin = { email -> stack.pop(1); openLogin(email) },
            onForgot = { stack.push { ForgotPasswordView() } },
        )
    }
    // Aviso da sessão (expirada, encerrada em outro aparelho): vai direto para a entrada, onde o aviso aparece.
    LaunchedEffect(Unit) { if (session.notice != null && stack.depth == 0) openLogin() }
    NavStackHost(stack) {
        WelcomeView(onStart = { openSignup() }, onLogin = { openLogin() })
    }
}

@Composable
fun LoginView(google: GoogleAuthState, onForgot: () -> Unit, onInvite: (String) -> Unit, onClose: (() -> Unit)? = null, initialEmail: String = "") {
    val session = LocalSession.current
    val context = LocalContext.current
    val focus = LocalFocusManager.current
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    var email by rememberSaveable { mutableStateOf(initialEmail) }
    var password by remember { mutableStateOf("") }
    var showPassword by remember { mutableStateOf(false) }
    var showInvite by remember { mutableStateOf(false) }
    val c = Orvya.colors

    // Retorno do Google (Custom Tab → orvya://auth/google): troca o código pela sessão.
    LaunchedEffect(google.pendingCallback) {
        val cb = google.pendingCallback ?: return@LaunchedEffect
        google.pendingCallback = null
        val verifier = GoogleSignIn.takeVerifier(context)
        when {
            cb.error != null -> {
                google.error = if (cb.error == "cancelado") null else GoogleSignIn.message(cb.error)
                google.busy = false
            }
            cb.code != null && verifier != null -> {
                google.busy = true
                google.error = null
                try {
                    session.loginWithGoogle(cb.code, verifier)
                } catch (e: ApiError) {
                    google.error = e.userMessage
                } finally {
                    google.busy = false
                }
            }
            else -> {
                google.error = GoogleSignIn.message("sessao-expirada")
                google.busy = false
            }
        }
    }

    fun submit() {
        focus.clearFocus()
        google.error = null
        scope.launch { runner.run { session.login(email, password) } }
    }

    Column(
        Modifier.fillMaxSize().background(c.canvas)
            .windowInsetsPadding(WindowInsets.statusBars.union(WindowInsets.navigationBars).union(WindowInsets.ime))
            .verticalScroll(rememberScrollState()),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Column(
            Modifier.widthIn(max = 520.dp).fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 24.dp),
            verticalArrangement = Arrangement.spacedBy(20.dp),
        ) {
            if (onClose != null) {
                // Fechar (o X em círculo no alto à esquerda): volta à tela inicial.
                Box(
                    Modifier.size(44.dp).border(1.dp, c.line, CircleShape).clip(CircleShape)
                        .pressDim(true, onClick = onClose).semantics { contentDescription = "Fechar" }.testTag("login.close"),
                    contentAlignment = Alignment.Center,
                ) { Icon(sfIcon("xmark"), contentDescription = null, tint = c.ink, modifier = Modifier.size(22.dp)) }
            }
            Box(Modifier.fillMaxWidth().padding(top = if (onClose != null) 20.dp else 64.dp, bottom = 28.dp), contentAlignment = Alignment.Center) {
                OrvyaLogo(height = 64.dp)
            }
            session.notice?.let { BannerView(it, tone = StatusTone.INFO, icon = "info") }
            FieldBlock("E-mail", error = runner.message("email")) {
                FilledTextField(
                    "nome@escritorio.com.br", email, { email = it },
                    inputTag = "login.email",
                    pill = true,
                    error = runner.message("email") != null,
                    keyboardType = KeyboardType.Email,
                    imeAction = ImeAction.Next,
                    onImeAction = { focus.moveFocus(androidx.compose.ui.focus.FocusDirection.Down) },
                )
            }
            FieldBlock("Senha", error = runner.message("password")) {
                FilledTextField(
                    "Sua senha", password, { password = it },
                    inputTag = "login.password",
                    pill = true,
                    error = runner.message("password") != null,
                    secure = !showPassword,
                    // Senha à mostra: sem maiúscula automática nem correção (o teclado de senha, como no iOS).
                    keyboardType = KeyboardType.Password,
                    capitalization = KeyboardCapitalization.None,
                    imeAction = ImeAction.Go,
                    onImeAction = { if (email.isNotEmpty() && password.isNotEmpty()) submit() },
                    trailing = {
                        ActionIconButton(
                            if (showPassword) "eye.slash" else "eye",
                            if (showPassword) "Ocultar senha" else "Mostrar senha",
                            Modifier.testTag("login.showPassword"),
                            tint = c.icon,
                        ) { showPassword = !showPassword }
                    },
                )
            }
            val err = runner.error
            if (err != null && err.fieldMessages.isEmpty()) {
                BannerView(err.userMessage, tone = StatusTone.DANGER, modifier = Modifier.testTag("login.error"))
            } else if (google.error != null) {
                BannerView(google.error!!, tone = StatusTone.DANGER, modifier = Modifier.testTag("login.external.error"))
            }
            PillButton(
                "Entrar",
                modifier = Modifier.padding(top = 4.dp).testTag("login.submit"),
                enabled = email.isNotEmpty() && password.isNotEmpty() && !google.busy,
                loading = runner.isRunning,
            ) { submit() }

            Row(verticalAlignment = Alignment.CenterVertically) {
                OrvyaDivider(Modifier.weight(1f))
                Text("ou", style = Orvya.type.footnote, color = c.graphite, modifier = Modifier.padding(horizontal = 12.dp))
                OrvyaDivider(Modifier.weight(1f))
            }

            PillButton(
                modifier = Modifier.testTag("login.google"),
                kind = PillKind.SECONDARY,
                enabled = !runner.isRunning && !google.busy,
                loading = google.busy,
                onClick = {
                    focus.clearFocus()
                    runner.error = null
                    google.error = null
                    val challenge = GoogleSignIn.begin(context)
                    GoogleSignIn.open(context, session.auth.googleStartUrl(challenge), c.canvas.toArgb())
                },
            ) {
                Image(painterResource(R.drawable.google_g), contentDescription = null, modifier = Modifier.size(18.dp))
                Spacer(Modifier.width(10.dp))
                Text("Entrar com o Google", color = c.ink)
            }

            Column(Modifier.fillMaxWidth().padding(top = 12.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("Esqueceu a senha?", style = Orvya.type.subheadline, color = c.graphite)
                    Spacer(Modifier.width(4.dp))
                    TextLinkButton("Recupere aqui.", Modifier.testTag("login.forgot"), style = Orvya.type.subheadline, onClick = onForgot)
                }
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("Recebeu um convite?", style = Orvya.type.subheadline, color = c.graphite)
                    Spacer(Modifier.width(4.dp))
                    TextLinkButton("Abrir convite", Modifier.testTag("login.invite"), style = Orvya.type.subheadline) { showInvite = true }
                }
            }
        }
    }

    PromptDialog(
        visible = showInvite,
        onDismiss = { showInvite = false },
        title = "Abrir convite",
        message = "Cole o link recebido no e-mail de convite.",
        placeholder = "Código ou link do convite",
    ) { text ->
        val token = inviteTokenFrom(text)
        if (token.isNotEmpty()) onInvite(token)
    }
}

/** Aceita o link do e-mail (`.../invite/<token>` ou `?token=`) ou só o token. */
fun inviteTokenFrom(input: String): String {
    val t = input.trim()
    val uri = runCatching { Uri.parse(t) }.getOrNull()
    if (uri != null && uri.host != null) {
        uri.getQueryParameter("token")?.let { return it }
        return uri.pathSegments.lastOrNull() ?: ""
    }
    return t
}

/** Recuperação de senha: e-mail → código de seis dígitos do e-mail + nova senha (`/auth/reset-password/code`). */
@Composable
fun ForgotPasswordView() {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    var email by rememberSaveable { mutableStateOf("") }
    var challenge by remember { mutableStateOf<ResetChallenge?>(null) }
    var code by remember { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    var now by remember { mutableStateOf(Instant.now()) }
    LaunchedEffect(challenge?.token) {
        while (challenge != null) {
            now = Instant.now()
            delay(1000)
        }
    }
    fun request() = scope.launch { runner.run { challenge = session.auth.forgotPassword(email) } }

    OrvyaScreen(title = "Recuperar senha") {
        Column(
            Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = OrvyaLayout.margin, vertical = 24.dp),
            verticalArrangement = Arrangement.spacedBy(20.dp),
        ) {
            val ch = challenge
            if (ch == null) {
                Text("Informe o e-mail da sua conta. Enviaremos um código para criar uma nova senha.", style = Orvya.type.body, color = Orvya.colors.graphite)
                FieldBlock("E-mail", error = runner.message("email")) {
                    FilledTextField("", email, { email = it }, inputTag = "forgot.email", pill = true, keyboardType = KeyboardType.Email)
                }
                runner.generalMessage?.let { BannerView(it, tone = StatusTone.DANGER) }
                PillButton("Enviar código", Modifier.testTag("forgot.submit"), enabled = email.isNotEmpty(), loading = runner.isRunning) { request() }
            } else {
                Text("Se houver uma conta com $email, você receberá um código de seis dígitos por e-mail.", style = Orvya.type.body, color = Orvya.colors.graphite)
                FieldBlock("Código", error = runner.message("code")) {
                    FilledTextField("000000", code, { code = it.filter(Char::isDigit).take(6) }, inputTag = "forgot.code", pill = true, keyboardType = KeyboardType.NumberPassword)
                }
                FieldBlock("Nova senha", error = runner.message("password")) {
                    FilledTextField("", password, { password = it }, inputTag = "forgot.password", pill = true, secure = true)
                }
                HelpText("Use pelo menos 6 caracteres.")
                runner.generalMessage?.let { BannerView(it, tone = StatusTone.DANGER) }
                PillButton("Salvar nova senha", Modifier.testTag("forgot.reset"), enabled = code.length == 6 && password.length >= 6, loading = runner.isRunning) {
                    scope.launch {
                        val ok = runner.run { session.auth.resetPassword(ch.token, code, password) }
                        if (ok) {
                            toasts.success("Senha alterada. Entre com a nova senha.")
                            dismiss()
                        }
                    }
                }
                val wait = maxOf(0L, ((ch.resendAt ?: now).toEpochMilli() - now.toEpochMilli() + 999) / 1000)
                TextLinkButton(
                    if (wait > 0) "Reenviar código em $wait s" else "Reenviar código",
                    Modifier.fillMaxWidth(),
                    enabled = wait == 0L && !runner.isRunning,
                ) { request() }
            }
        }
    }
}

/** Convite para um escritório ou para o portal do cliente (`/auth/invite/{token}` e `/auth/accept-invite`). */
@Composable
fun AcceptInviteView(token: String) {
    val session = LocalSession.current
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    val loader = rememberLoader(token) { session.auth.inviteInfo(token) }
    var name by remember { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    OrvyaScreen(title = "Convite") {
        when (val s = loader.state) {
            LoadState.Idle, LoadState.Loading -> LoadingStateView()
            is LoadState.Failed -> ErrorStateView(s.error) { loader.load() }
            is LoadState.Loaded -> {
                val invite = s.value
                LaunchedEffect(invite) { if (name.isEmpty()) name = invite.name ?: "" }
                Column(
                    Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = OrvyaLayout.margin, vertical = 24.dp),
                    verticalArrangement = Arrangement.spacedBy(18.dp),
                ) {
                    Text(
                        if (invite.portal) "Portal do cliente de ${invite.tenantName}" else "Convite para ${invite.tenantName}",
                        style = Orvya.type.title2.w(FontWeight.Bold),
                        color = Orvya.colors.ink,
                    )
                    Text(invite.email, style = Orvya.type.body, color = Orvya.colors.graphite)
                    if (invite.requiresGoogle) {
                        BannerView(
                            "Esta conta entra com o Google. Toque em \"Entrar com o Google\" na tela de entrada, ou use \"Esqueceu a senha? Recupere aqui.\" para criar uma senha e depois aceite o convite.",
                            tone = StatusTone.INFO,
                        )
                    } else {
                        FieldBlock("Seu nome", error = runner.message("name")) {
                            FilledTextField("", name, { name = it }, pill = true, capitalization = KeyboardCapitalization.Words)
                        }
                        FieldBlock(if (invite.hasPassword) "Sua senha" else "Crie uma senha", error = runner.message("password")) {
                            FilledTextField("", password, { password = it }, pill = true, secure = true)
                        }
                        if (!invite.hasPassword) HelpText("Use pelo menos 6 caracteres.")
                        runner.generalMessage?.let { BannerView(it, tone = StatusTone.DANGER) }
                        PillButton("Aceitar convite", enabled = name.length >= 2 && password.length >= 6, loading = runner.isRunning) {
                            scope.launch {
                                runner.run {
                                    session.auth.acceptInvite(token, name, password)
                                    session.didOpenSession()
                                }
                            }
                        }
                    }
                    Spacer(Modifier.height(8.dp))
                }
            }
        }
    }
}
