package net.orvya.core.captain

import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CancellationException
import net.orvya.core.session.LocalSession
import net.orvya.core.session.SessionStore
import net.orvya.kit.CaptainService
import net.orvya.kit.CaptainStatus

/**
 * Situação do Captain para a sessão e o escritório atuais (`GET /captain/status`), lida uma vez e relida na troca de conta ou
 * de escritório e depois de cada resposta (os créditos do mês mudam). Decide se aparecem o botão do Captain na barra de
 * baixo e os atalhos dos detalhes ([CaptainStatus.visible]) e se dá para usar ([CaptainStatus.usable]). Falha na primeira
 * leitura (sem rede, servidor antigo) esconde o Captain sem avisar.
 *
 * Desde 11/12/2026 (revisão 3) o Captain abre só pelo botão da barra de baixo e pelos atalhos dos detalhes: saíram o botão
 * do topo das abas e o item "Experimente o Captain" do Menu.
 */
object CaptainAccess {
    var status by mutableStateOf<CaptainStatus?>(null)
        private set
    private var loadedFor: Pair<Int, String?>? = null

    /** Captain no plano e liberado para a pessoa, com créditos no mês. */
    val usable: Boolean get() = status?.usable == true

    /** O Captain aparece (liberado, ou sem créditos no mês, com o aviso). */
    val visible: Boolean get() = status?.visible == true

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

    /**
     * Relê a situação sem esconder o Captain se a leitura falhar (os créditos mudam a cada resposta; a folha Conversas mostra
     * o saldo). Fora do contexto já lido, faz a leitura de sempre.
     */
    suspend fun refresh(session: SessionStore) {
        val key = session.contextVersion to session.me?.contextIdentity
        if (session.me == null || loadedFor != key) return ensure(session)
        try {
            status = CaptainService(session.client).status()
        } catch (e: CancellationException) {
            throw e
        } catch (_: Throwable) {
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
