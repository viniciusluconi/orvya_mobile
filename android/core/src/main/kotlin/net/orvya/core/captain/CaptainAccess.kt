package net.orvya.core.captain

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.platform.testTag
import kotlinx.coroutines.CancellationException
import net.orvya.core.nav.AppRoute
import net.orvya.core.nav.rememberRouteOpener
import net.orvya.core.session.LocalSession
import net.orvya.core.theme.Orvya
import net.orvya.core.ui.CaptainMark
import net.orvya.core.ui.pressDim
import net.orvya.core.session.SessionStore
import net.orvya.kit.CaptainService
import net.orvya.kit.CaptainStatus

/**
 * Situação do Captain para a sessão e o escritório atuais (`GET /captain/status`), lida uma vez e relida na troca de conta ou
 * de escritório. Decide se aparecem o botão do topo das abas, o item do Menu e os botões dos detalhes. Falha na leitura
 * (sem rede, servidor antigo) esconde o Captain sem avisar.
 */
object CaptainAccess {
    var status by mutableStateOf<CaptainStatus?>(null)
        private set
    private var loadedFor: Pair<Int, String?>? = null

    /** Captain no plano e liberado para a pessoa. */
    val usable: Boolean get() = status?.usable == true

    suspend fun ensure(session: SessionStore, force: Boolean = false) {
        val key = session.contextVersion to session.me?.contextIdentity
        if (session.me == null) {
            status = null
            loadedFor = null
            return
        }
        if (!force && loadedFor == key && status != null) return
        if (loadedFor != key) status = null
        loadedFor = key
        status = try {
            CaptainService(session.client).status()
        } catch (e: CancellationException) {
            throw e
        } catch (_: Throwable) {
            null
        }
    }

    /** Situação lida no chat (`chat/config`) vale como a mais recente. */
    fun update(value: CaptainStatus) { status = value }

    fun reset() {
        status = null
        loadedFor = null
    }
}

/** Situação do Captain na tela (carrega na primeira vez e a cada troca de contexto). */
@Composable
fun rememberCaptainStatus(): CaptainStatus? {
    val session = LocalSession.current
    LaunchedEffect(session.contextVersion, session.me?.contextIdentity) { CaptainAccess.ensure(session) }
    return CaptainAccess.status
}

/**
 * Botão do Captain no topo das abas principais: abre direto uma conversa nova. Some quando o Captain não está liberado.
 * Só a marca, 22 dp, na mesma cor dos outros botões do topo (o azul do app), como os demais botões da barra.
 */
@Composable
fun CaptainTopBarButton() {
    val status = rememberCaptainStatus()
    val open = rememberRouteOpener()
    if (status?.usable == true) {
        Box(
            Modifier.size(44.dp).semantics { contentDescription = "Captain" }.testTag("captain.open")
                .pressDim { open(AppRoute.Captain(newChat = true)) },
            contentAlignment = Alignment.Center,
        ) { CaptainMark(22.dp, color = Orvya.colors.brandPrimary) }
    }
}
