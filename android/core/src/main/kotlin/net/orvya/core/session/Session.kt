package net.orvya.core.session

import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import net.orvya.kit.ApiClient
import net.orvya.kit.ApiError
import net.orvya.kit.AuthService
import net.orvya.kit.Me
import net.orvya.kit.MemberContext
import net.orvya.kit.SessionEvent

/** Estado da sessão do app: carrega `/auth/me`, aplica a identidade (`X-Orvya-Context`) e reage à expiração. */
sealed class SessionState {
    data object Launching : SessionState()
    data object SignedOut : SessionState()
    data class SignedIn(val me: Me) : SessionState()
    data class Failed(val message: String) : SessionState()
}

/**
 * Sessão (o `SessionStore` do iOS). As telas leem `LocalSession.current`: `client`, `me`, `member`, `contextVersion`.
 */
@Stable
class SessionStore(val client: ApiClient, private val purgeFiles: () -> Unit = {}) {
    val auth = AuthService(client)
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    var state by mutableStateOf<SessionState>(SessionState.Launching)
        private set
    /** Mensagem exibida na tela de login depois de uma expiração ("Sua sessão expirou..."). */
    var notice by mutableStateOf<String?>(null)
    /** Muda a cada troca de conta/escritório: as telas usam como chave para descartar dados do contexto anterior. */
    var contextVersion by mutableIntStateOf(0)
        private set

    var onSignedIn: ((Me) -> Unit)? = null
    var onSignedOut: (() -> Unit)? = null

    val me: Me? get() = (state as? SessionState.SignedIn)?.me
    val member: MemberContext? get() = me?.membership

    suspend fun start() {
        client.setEventHandler { event -> scope.launch { handle(event) } }
        if (!client.hasSession) {
            state = SessionState.SignedOut
            return
        }
        refresh()
    }

    /** Relê a sessão; troca de identidade descarta os dados do contexto anterior. */
    suspend fun refresh() {
        try {
            apply(auth.me())
        } catch (e: ApiError) {
            when {
                e.isUnauthenticated -> signOutLocally(null)
                state is SessionState.SignedIn -> Unit
                else -> state = SessionState.Failed(e.userMessage)
            }
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            state = SessionState.Failed(ApiError.GENERIC_MESSAGE)
        }
    }

    private fun apply(me: Me) {
        val previous = this.me
        client.setContextIdentity(me.contextIdentity)
        val changed = previous?.contextIdentity != me.contextIdentity
        if (changed) contextVersion += 1
        state = SessionState.SignedIn(me)
        notice = null
        if (changed) onSignedIn?.invoke(me)
    }

    suspend fun login(email: String, password: String) {
        auth.login(email, password, remember = true)
        apply(auth.me())
    }

    /** Entrar com o Google: o código do retorno da Custom Tab e o verificador PKCE viram a sessão. */
    suspend fun loginWithGoogle(code: String, verifier: String) {
        auth.googleAppExchange(code, verifier)
        apply(auth.me())
    }

    /** Depois de um fluxo que já abriu a sessão no servidor (convite aceito). */
    suspend fun didOpenSession() = apply(auth.me())

    suspend fun switchTenant(tenantId: String) {
        auth.switchTenant(tenantId)
        purgeFiles()
        client.setContextIdentity(null)
        apply(auth.me())
    }

    suspend fun logout() {
        purgeFiles()
        // Como no iOS: o bloqueio do aparelho não passa para a próxima conta que entrar.
        AppLock.reset()
        onSignedOut?.invoke()
        auth.logout()
        contextVersion += 1
        state = SessionState.SignedOut
    }

    /** A conta saiu no servidor (as sessões junto): só limpa o aparelho. */
    suspend fun didDeleteAccount() = signOutLocally("Sua conta foi excluída.")

    private fun signOutLocally(notice: String?) {
        purgeFiles()
        onSignedOut?.invoke()
        client.resetSession()
        contextVersion += 1
        this.notice = notice
        state = SessionState.SignedOut
    }

    /** Sessão local de demonstração (testes de interface sem servidor). */
    fun openPreview(me: Me) {
        state = SessionState.SignedIn(me)
    }

    private suspend fun handle(event: SessionEvent) {
        when (event) {
            SessionEvent.Unauthenticated -> if (state is SessionState.SignedIn) signOutLocally("Sua sessão expirou. Entre novamente.")
            SessionEvent.ContextChanged -> refresh()
            SessionEvent.InstallRequired -> state = SessionState.Failed("A instalação do Orvya ainda não foi concluída.")
            is SessionEvent.Maintenance -> notice = event.message
        }
    }
}

val LocalSession = staticCompositionLocalOf<SessionStore> { error("SessionStore não fornecido") }
