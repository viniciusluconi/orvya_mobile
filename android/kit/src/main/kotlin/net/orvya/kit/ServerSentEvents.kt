package net.orvya.kit

/** Um evento de uma resposta `text/event-stream`: o nome (`event:`, padrão "message") e os dados (`data:`, linhas unidas). */
data class ServerSentEvent(val event: String, val data: String)

/**
 * Leitor de eventos (SSE) linha a linha: `event:` dá o nome, cada `data:` acrescenta uma linha aos dados, linha em branco
 * fecha o evento e linhas que começam com `:` são comentários. `id:` e `retry:` são ignorados (o app não reconecta sozinho:
 * repetir uma pergunta ao Captain gastaria outra resposta).
 */
class ServerSentEventParser {
    private var event: String? = null
    private val data = StringBuilder()
    private var hasData = false

    /** Uma linha da resposta (sem a quebra); devolve o evento quando a linha em branco o fecha. */
    fun feed(rawLine: String): ServerSentEvent? {
        val line = rawLine.removeSuffix("\r")
        if (line.isEmpty()) return dispatch()
        if (line.startsWith(":")) return null
        val colon = line.indexOf(':')
        val field = if (colon < 0) line else line.substring(0, colon)
        var value = if (colon < 0) "" else line.substring(colon + 1)
        if (value.startsWith(" ")) value = value.substring(1)
        when (field) {
            "event" -> event = value
            "data" -> {
                if (hasData) data.append('\n')
                data.append(value)
                hasData = true
            }
        }
        return null
    }

    /** Fim da resposta: um evento sem a linha em branco final ainda vale. */
    fun finish(): ServerSentEvent? = dispatch()

    private fun dispatch(): ServerSentEvent? {
        val out = if (hasData) ServerSentEvent(event ?: "message", data.toString()) else null
        event = null
        data.setLength(0)
        hasData = false
        return out
    }
}
