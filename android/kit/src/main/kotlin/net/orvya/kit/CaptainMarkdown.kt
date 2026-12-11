package net.orvya.kit

/**
 * Markdown das respostas do Captain, no formato que o chat do web mostra (`modules/captain/chat`): parágrafos, títulos
 * (`###`), listas, tabelas simples, blocos de código e os blocos ```orvya (cartões dos itens do Orvya: a primeira linha com
 * o tipo e o nome com link, as seguintes "Rótulo: valor"). No texto: **negrito**, *itálico*, `código`, !!vermelho!!,
 * ++verde++ e [links](destino). Leitor próprio e pequeno: nada de HTML, nada de imagens.
 */
object CaptainMarkdown {
    sealed class Block {
        data class Heading(val level: Int, val text: String) : Block()
        data class Paragraph(val text: String) : Block()
        data class Bullets(val items: List<String>) : Block()
        data class Numbered(val items: List<String>, val start: Int = 1) : Block()
        data class Table(val header: List<String>, val rows: List<List<String>>) : Block()
        data class Code(val text: String) : Block()
        /** Bloco ```orvya: um ou mais cartões (separados por linha em branco). */
        data class Cards(val cards: List<Card>) : Block()
        data object Rule : Block()
    }

    /** Cartão de um item: a linha do título (com o link) e as linhas "Rótulo: valor". */
    data class Card(val title: String, val rows: List<Pair<String, String>>) {
        private val head: MatchResult? get() = cardHead.matchEntire(title)

        /** O tipo da primeira linha ("Tipo: nome", como o `parseItemBlock` do web), sem marcação nem link; vazio sem tipo. */
        val kind: String get() = head?.groupValues?.get(1)?.trim() ?: ""

        /** O nome do item (com o link e os destaques), sem o tipo. */
        val name: String get() = head?.groupValues?.get(2)?.trim() ?: title
    }

    /** Primeira linha de cada item: "Tipo: nome". O tipo não leva marcação nem link (o `HEAD` do web). */
    private val cardHead = Regex("^([^:\\[\\]*!+]{1,30}?):\\s*(.+)$")

    /** Linhas seguintes: "Rótulo: valor" (o `ROW` do web); sem rótulo, a linha vira uma observação na largura do cartão. */
    private val cardRow = Regex("^([^:\\[\\]*!+]{1,40}?):\\s+(.+)$")

    /** Marcador de lista que o modelo às vezes põe dentro do bloco. */
    private val cardBullet = Regex("^(?:[-*•]|\\d{1,2}[.)])\\s+")

    enum class Tone { RED, GREEN }

    /** Trecho de texto com o estilo: negrito, itálico, código, cor e link. */
    data class Span(
        val text: String,
        val bold: Boolean = false,
        val italic: Boolean = false,
        val code: Boolean = false,
        val tone: Tone? = null,
        val link: String? = null,
    )

    private val bullet = Regex("^\\s*[-*•]\\s+(.*)$")
    private val numbered = Regex("^\\s*(\\d+)[.)]\\s+(.*)$")
    private val heading = Regex("^(#{1,6})\\s+(.*)$")
    private val tableSep = Regex("^\\s*\\|?\\s*:?-{2,}:?\\s*(\\|\\s*:?-{2,}:?\\s*)*\\|?\\s*$")

    fun parse(markdown: String): List<Block> {
        val lines = markdown.replace("\r\n", "\n").split("\n")
        val out = mutableListOf<Block>()
        var i = 0
        val paragraph = mutableListOf<String>()
        fun flush() {
            if (paragraph.isNotEmpty()) {
                out += Block.Paragraph(paragraph.joinToString("\n").trim())
                paragraph.clear()
            }
        }
        while (i < lines.size) {
            val line = lines[i]
            val trimmed = line.trim()
            when {
                trimmed.startsWith("```") -> {
                    flush()
                    val lang = trimmed.removePrefix("```").trim().lowercase()
                    val body = mutableListOf<String>()
                    i++
                    while (i < lines.size && !lines[i].trim().startsWith("```")) {
                        body += lines[i]
                        i++
                    }
                    out += if (lang == "orvya") Block.Cards(cards(body)) else Block.Code(body.joinToString("\n"))
                }
                trimmed.isEmpty() -> flush()
                heading.matches(trimmed) -> {
                    flush()
                    val m = heading.find(trimmed)!!
                    out += Block.Heading(m.groupValues[1].length, m.groupValues[2].trim())
                }
                trimmed == "---" || trimmed == "***" -> {
                    flush()
                    out += Block.Rule
                }
                trimmed.startsWith("|") && i + 1 < lines.size && tableSep.matches(lines[i + 1]) -> {
                    flush()
                    val header = cells(trimmed)
                    i += 2
                    val rows = mutableListOf<List<String>>()
                    while (i < lines.size && lines[i].trim().startsWith("|")) {
                        rows += cells(lines[i].trim())
                        i++
                    }
                    out += Block.Table(header, rows)
                    continue
                }
                bullet.matches(line) -> {
                    flush()
                    val items = mutableListOf<String>()
                    while (i < lines.size && bullet.matches(lines[i])) {
                        items += bullet.find(lines[i])!!.groupValues[1].trim()
                        i++
                    }
                    out += Block.Bullets(items)
                    continue
                }
                numbered.matches(line) -> {
                    flush()
                    val items = mutableListOf<String>()
                    val start = numbered.find(line)!!.groupValues[1].toIntOrNull() ?: 1
                    while (i < lines.size && numbered.matches(lines[i])) {
                        items += numbered.find(lines[i])!!.groupValues[2].trim()
                        i++
                    }
                    out += Block.Numbered(items, start)
                    continue
                }
                else -> paragraph += line
            }
            i++
        }
        flush()
        return out
    }

    private fun cells(row: String): List<String> = row.trim().removePrefix("|").removeSuffix("|").split("|").map { it.trim() }

    private fun cards(body: List<String>): List<Card> {
        val groups = mutableListOf<MutableList<String>>(mutableListOf())
        for (l in body) {
            if (l.isBlank()) {
                if (groups.last().isNotEmpty()) groups += mutableListOf<String>()
            } else {
                groups.last() += l.trim().replaceFirst(cardBullet, "")
            }
        }
        return groups.filter { it.isNotEmpty() }.map { g ->
            val rows = g.drop(1).map { l ->
                val m = cardRow.matchEntire(l)
                if (m != null) m.groupValues[1].trim() to m.groupValues[2].trim() else "" to l
            }
            Card(g.first(), rows)
        }
    }

    /** Divide o texto em trechos com estilo. Marcadores sem par ficam como texto. */
    fun inline(text: String): List<Span> {
        val out = mutableListOf<Span>()
        parseInline(text, Span(""), out)
        // Junta trechos vizinhos do mesmo estilo.
        val merged = mutableListOf<Span>()
        for (s in out) {
            val last = merged.lastOrNull()
            if (last != null && last.copy(text = "") == s.copy(text = "")) merged[merged.size - 1] = last.copy(text = last.text + s.text) else merged += s
        }
        return merged.filter { it.text.isNotEmpty() }
    }

    /** Texto sem as marcações (para compartilhar e para a leitura em voz). */
    fun plain(markdown: String): String = parse(markdown).joinToString("\n\n") { b ->
        fun p(s: String) = inline(s).joinToString("") { it.text }
        when (b) {
            is Block.Heading -> p(b.text)
            is Block.Paragraph -> p(b.text)
            is Block.Bullets -> b.items.joinToString("\n") { "• ${p(it)}" }
            is Block.Numbered -> b.items.mapIndexed { i, s -> "${b.start + i}. ${p(s)}" }.joinToString("\n")
            is Block.Table -> (listOf(b.header) + b.rows).joinToString("\n") { r -> r.joinToString(" | ") { p(it) } }
            is Block.Code -> b.text
            is Block.Cards -> b.cards.joinToString("\n\n") { c -> (listOf(p(c.title)) + c.rows.map { (k, v) -> if (k.isEmpty()) p(v) else "$k: ${p(v)}" }).joinToString("\n") }
            Block.Rule -> ""
        }
    }.trim()

    private val markers = listOf("**", "!!", "++", "__", "*", "_", "`")

    private fun parseInline(text: String, style: Span, out: MutableList<Span>) {
        var i = 0
        val buf = StringBuilder()
        fun emit() {
            if (buf.isNotEmpty()) {
                out += style.copy(text = buf.toString())
                buf.setLength(0)
            }
        }
        while (i < text.length) {
            val c = text[i]
            if (c == '\\' && i + 1 < text.length) {
                buf.append(text[i + 1])
                i += 2
                continue
            }
            if (c == '[') {
                val close = findClosingBracket(text, i)
                if (close > 0 && close + 1 < text.length && text[close + 1] == '(') {
                    val end = text.indexOf(')', close + 2)
                    if (end > 0) {
                        emit()
                        parseInline(text.substring(i + 1, close), style.copy(link = text.substring(close + 2, end).trim()), out)
                        i = end + 1
                        continue
                    }
                }
            }
            val marker = markers.firstOrNull { text.startsWith(it, i) }
            if (marker != null && !(style.code)) {
                val end = text.indexOf(marker, i + marker.length)
                val inner = if (end > i + marker.length) text.substring(i + marker.length, end) else null
                // Itálico com _ só fora de palavras (nomes_de_arquivo ficam como estão).
                val wordy = marker == "_" && i > 0 && text[i - 1].isLetterOrDigit()
                if (inner != null && !inner.startsWith(" ") && !wordy) {
                    emit()
                    val next = when (marker) {
                        "**", "__" -> style.copy(bold = true)
                        "*", "_" -> style.copy(italic = true)
                        "!!" -> style.copy(tone = Tone.RED)
                        "++" -> style.copy(tone = Tone.GREEN)
                        else -> style.copy(code = true)
                    }
                    if (marker == "`") out += next.copy(text = inner) else parseInline(inner, next, out)
                    i = end + marker.length
                    continue
                }
            }
            buf.append(c)
            i++
        }
        emit()
    }

    private fun findClosingBracket(text: String, open: Int): Int {
        var depth = 0
        for (j in open until text.length) {
            when (text[j]) {
                '[' -> depth++
                ']' -> {
                    depth--
                    if (depth == 0) return j
                }
            }
        }
        return -1
    }
}
