package net.orvya.feature.publications

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import net.orvya.feature.publications.data.PublicationCounts
import net.orvya.feature.publications.data.PublicationsService
import net.orvya.kit.ApiClient

/**
 * Contador da aba Publicações na barra inferior: as publicações recebidas a tratar (`RECEIVED` de
 * `GET /publications/counts`), o mesmo número do menu do web. Consulta a cada 5 min enquanto a sessão está aberta e acompanha
 * a própria tela de Publicações, que atualiza o número sempre que recarrega os contadores.
 */
object PublicationsBadge {
    var received by mutableIntStateOf(0)
        private set
    private var client: ApiClient? = null
    private var token = Any()

    suspend fun start(client: ApiClient) {
        val mine = Any()
        token = mine
        this.client = client
        received = 0
        try {
            while (token === mine) {
                refresh()
                delay(300_000)
            }
        } finally {
            if (token === mine) {
                this.client = null
                received = 0
            }
        }
    }

    /** Atualização imediata (depois de tratar publicações). */
    suspend fun refresh() {
        val c = client ?: return
        val mine = token
        val counts = try {
            PublicationsService(c).counts()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            return
        }
        if (mine === token) received = counts.received
    }

    /** Número já consultado pela tela de Publicações. */
    fun update(counts: PublicationCounts) {
        if (client != null) received = counts.received
    }
}
