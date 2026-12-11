package net.orvya.feature.captain

import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.launch
import net.orvya.kit.ApiError
import net.orvya.kit.CaptainChat
import net.orvya.kit.CaptainDecision
import net.orvya.kit.CaptainErrors
import net.orvya.kit.CaptainEvent
import net.orvya.kit.CaptainMentionItem
import net.orvya.kit.CaptainMentionRef
import net.orvya.kit.CaptainMessage
import net.orvya.kit.CaptainPart
import net.orvya.kit.CaptainSend
import net.orvya.kit.CaptainService

/**
 * Estado de uma conversa do Captain: as mensagens guardadas e a resposta que está chegando (partes, propostas e texto, no
 * mesmo índice que o servidor usa nos eventos `tool`, `tool_done` e `approval`). Uma resposta por vez: o envio fica
 * bloqueado enquanto ela chega, e nada é reenviado sozinho quando a conexão cai (gastaria outra resposta).
 */
@Stable
class CaptainChatModel(private val service: CaptainService, private val scope: CoroutineScope, initialChatId: String?) {
    var chatId by mutableStateOf(initialChatId)
        private set
    var chat by mutableStateOf<CaptainChat?>(null)
        private set
    val messages = mutableStateListOf<CaptainMessage>()
    var loading by mutableStateOf(initialChatId != null)
        private set
    var loadError by mutableStateOf<Throwable?>(null)
        private set

    /** Resposta que está chegando: o id da mensagem retomada (confirmação) ou [LIVE_ID] (resposta nova). */
    var liveId by mutableStateOf<String?>(null)
        private set
    var live by mutableStateOf<CaptainMessage?>(null)
        private set
    var error by mutableStateOf<String?>(null)
    /** Mensagem que não chegou ao servidor (recusada antes de responder): volta para o campo. */
    var restoreDraft by mutableStateOf<String?>(null)
    /** A conexão caiu no meio da resposta: ao voltar ao app, a conversa é relida (a resposta fica guardada até ali). */
    var interrupted by mutableStateOf(false)
        private set
    private var job: Job? = null

    /**
     * Uma resposta está chegando (do envio até a conexão fechar, o que inclui o título automático depois do `done`). Estado
     * do Compose, para o enviar e o parar trocarem de lugar assim que a conexão fecha.
     */
    var streaming by mutableStateOf(false)
        private set

    /** Respostas terminadas nesta conversa (a tela relê o saldo de créditos a cada uma). */
    var finished by mutableIntStateOf(0)
        private set

    suspend fun load() {
        val id = chatId ?: run {
            loading = false
            return
        }
        try {
            val d = service.chat(id)
            chat = d.chat
            if (!streaming) {
                messages.clear()
                messages.addAll(d.messages)
            }
            loadError = null
            interrupted = false
        } catch (e: ApiError.Cancelled) {
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            if (messages.isEmpty()) loadError = e else error = CaptainErrors.message(e)
        } finally {
            loading = false
        }
    }

    /**
     * Envia a mensagem (`content`, a habilidade, os itens citados e, com `deep`, a Análise profunda). Devolve falso quando já há
     * uma resposta chegando.
     */
    fun send(content: String, skill: String?, mentions: List<CaptainMentionItem>, deep: Boolean = false): Boolean {
        if (streaming) return false
        val text = content.trim()
        val pending = CaptainMessage(
            id = PENDING_ID, role = "USER", content = text, skill = skill,
            mentions = mentions,
        )
        messages.add(pending)
        val body = CaptainSend(
            chatId = chatId,
            content = text.ifEmpty { null },
            skill = skill,
            mentions = mentions.map { CaptainMentionRef(it.type, it.id) }.ifEmpty { null },
            deep = if (deep) true else null,
        )
        run(LIVE_ID, CaptainMessage(id = LIVE_ID, role = "ASSISTANT"), service.send(body))
        return true
    }

    /** "Gerar de novo": refaz a última resposta (usa créditos do Captain do mês). */
    fun regenerate(): Boolean {
        val id = chatId ?: return false
        if (streaming) return false
        if (messages.lastOrNull()?.isUser == false) messages.removeAt(messages.lastIndex)
        run(LIVE_ID, CaptainMessage(id = LIVE_ID, role = "ASSISTANT"), service.send(CaptainSend(chatId = id, regenerate = true)))
        return true
    }

    /** Responde aos cartões de confirmação da mensagem; a mesma resposta continua chegando. */
    fun decide(message: CaptainMessage, decisions: List<CaptainDecision>): Boolean {
        if (streaming || decisions.isEmpty()) return false
        run(message.id, message, service.decide(message.id, decisions))
        return true
    }

    /** Interrompe a resposta: a conexão fecha e o servidor guarda o que chegou, como interrompida. */
    fun stop() {
        val j = job ?: return
        j.cancel()
        live = live?.copy(status = "STOPPED")
        scope.launch {
            // O servidor grava a resposta interrompida logo depois de perceber a conexão fechada.
            delay(1500)
            load()
        }
    }

    /** A conversa saiu da tela (ou deu lugar a outra): fecha a resposta em andamento, sem reler; o servidor guarda o que chegou. */
    fun dispose() {
        job?.cancel()
    }

    /** Título novo (a conversa foi renomeada na folha "Conversas"). */
    fun updateChat(c: CaptainChat) {
        if (c.id == chatId) chat = c
    }

    private fun run(id: String, start: CaptainMessage, flow: Flow<CaptainEvent>) {
        error = null
        interrupted = false
        liveId = id
        live = start
        streaming = true
        job = scope.launch {
            val self = coroutineContext[Job]
            try {
                flow.collect { apply(it) }
            } catch (e: CancellationException) {
                throw e
            } catch (e: ApiError.Server) {
                messages.firstOrNull { it.id == PENDING_ID }?.let { restoreDraft = it.content }
                messages.removeAll { it.id == PENDING_ID }
                error = CaptainErrors.message(e)
            } catch (e: ApiError) {
                // A conexão caiu: a resposta fica guardada no servidor até ali; ao voltar, a conversa é relida.
                error = if (e.isNetwork) "A conexão caiu durante a resposta. A conversa será atualizada quando a internet voltar." else e.userMessage
                interrupted = e.isNetwork
                if (messages.any { it.id == PENDING_ID } && chatId == null) {
                    messages.firstOrNull { it.id == PENDING_ID }?.let { restoreDraft = it.content }
                    messages.removeAll { it.id == PENDING_ID }
                }
            } catch (e: Throwable) {
                error = ApiError.GENERIC_MESSAGE
            } finally {
                finishLive()
                // Só a resposta atual libera o envio (uma retomada pode já ter começado outra).
                if (job == null || job === self) {
                    streaming = false
                    finished++
                }
            }
        }
    }

    private fun finishLive() {
        val l = live
        val id = liveId
        if (l != null && id != null && l.id == LIVE_ID && (l.content.isNotBlank() || l.parts.isNotEmpty())) {
            // Resposta sem o `done` (interrompida): fica como chegou até a conversa ser relida.
            messages.add(l.copy(status = l.status ?: "STOPPED"))
        }
        live = null
        liveId = null
    }

    private fun apply(e: CaptainEvent) {
        // O título automático chega depois do `done` (a resposta já saiu de "chegando").
        if (e is CaptainEvent.Chat) {
            if (e.chat.id == chatId) chat = e.chat
            return
        }
        val l = live ?: return
        when (e) {
            is CaptainEvent.Start -> {
                e.chat?.let { chat = it; chatId = it.id }
                e.message?.let { m ->
                    val i = messages.indexOfFirst { it.id == PENDING_ID }
                    if (i >= 0) messages[i] = m
                }
            }
            is CaptainEvent.Text -> {
                val parts = l.parts.toMutableList()
                val last = parts.lastOrNull()
                if (last != null && last.type == "text") parts[parts.lastIndex] = last.copy(text = (last.text ?: "") + e.text)
                else parts += CaptainPart(type = "text", text = e.text)
                live = l.copy(parts = parts, content = l.content + e.text)
            }
            is CaptainEvent.Tool -> live = l.copy(parts = l.parts + CaptainPart(type = "tool", name = e.name, label = e.label))
            is CaptainEvent.ToolDone -> live = l.copy(parts = l.parts.update(e.index) { it.copy(summary = e.summary) })
            is CaptainEvent.Approval -> live = l.copy(parts = l.parts.update(e.index) { it.copy(summary = e.summary, approval = e.approval) })
            is CaptainEvent.Proposal -> live = l.copy(proposals = l.proposals + e.proposal)
            is CaptainEvent.Done -> {
                e.chat?.let { chat = it }
                e.message?.let { place(it) }
                live = null
                liveId = null
            }
            is CaptainEvent.Error -> {
                error = e.message
                e.assistant?.let { place(it) }
                live = null
                liveId = null
            }
            is CaptainEvent.Chat -> Unit
        }
    }

    /** Guarda a mensagem final no lugar da retomada ou no fim. */
    private fun place(m: CaptainMessage) {
        val i = messages.indexOfFirst { it.id == m.id }
        if (i >= 0) messages[i] = m else messages.add(m)
    }

    private fun List<CaptainPart>.update(index: Int, transform: (CaptainPart) -> CaptainPart): List<CaptainPart> =
        if (index in indices) toMutableList().also { it[index] = transform(it[index]) } else this

    companion object {
        const val LIVE_ID = "__live"
        const val PENDING_ID = "__pending"
    }
}
