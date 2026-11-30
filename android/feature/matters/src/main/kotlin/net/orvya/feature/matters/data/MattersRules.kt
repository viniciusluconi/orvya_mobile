package net.orvya.feature.matters.data

import java.math.BigDecimal
import java.text.DecimalFormat
import java.text.DecimalFormatSymbols
import java.text.Normalizer
import java.time.LocalDate
import net.orvya.kit.BR

// Regras do módulo de processos portadas do pacote shared (`packages/shared/src/matters.ts`) e do web
// (`MatterHistoryTab.tsx`): polos, título, juízo, número CNJ e leitura dos andamentos.

/** Remove os acentos (o `folding(.diacriticInsensitive)` do iOS). */
internal fun String.foldDiacritics(): String =
    Normalizer.normalize(this, Normalizer.Form.NFD).replace(Regex("\\p{Mn}+"), "")

/** Polos das partes pela qualificação (`MATTER_ROLE_PAIRS`). */
object MatterPoles {
    /** O primeiro nome de cada par identifica o polo ativo; o segundo, o passivo. */
    val rolePairs: List<Pair<String, String>> = listOf(
        "Autor" to "Réu", "Acusante" to "Acusado", "Adotante" to "Adotado", "Agravante" to "Agravado", "Apelante" to "Apelado",
        "Comunicante" to "Comunicado", "Corrigente" to "Corrigido", "Embargante" to "Embargado", "Excipiente" to "Excepto",
        "Exequente" to "Executado", "Expropriante" to "Expropriado", "Impetrante" to "Impetrado", "Impugnante" to "Impugnado",
        "Interpelante" to "Interpelado", "Inventariante" to "Inventariado", "Noticiante" to "Noticiado", "Notificante" to "Notificado",
        "Nunciante" to "Nunciado", "Ofendido" to "Ofensor", "Opoente" to "Oposto", "Reclamante" to "Reclamado", "Recorrente" to "Recorrido",
        "Representante" to "Representado", "Requerente" to "Requerido", "Suscitante" to "Suscitado",
    )

    internal fun normalize(s: String): String = s.trim().foldDiacritics().lowercase(BR.locale)

    private val active: Set<String> = (rolePairs.map { it.first } + listOf("Autora", "Polo Ativo")).map(::normalize).toSet()
    private val passive: Set<String> = (
        rolePairs.map { it.second } +
            listOf("Ré", "Requerida", "Reclamada", "Executada", "Impetrada", "Recorrida", "Apelada", "Agravada", "Polo Passivo")
        ).map(::normalize).toSet()

    /** `ACTIVE`, `PASSIVE` ou nulo (qualificação sem polo conhecido). */
    fun pole(forRole: String?): String? {
        if (forRole.isNullOrBlank()) return null
        val r = normalize(forRole)
        if (r in active) return "ACTIVE"
        if (r in passive) return "PASSIVE"
        return null
    }

    /** Qualificação oposta pelo nome (Autor → Réu). */
    fun oppositeRole(of: String): String? {
        val n = normalize(of)
        for ((a, p) in rolePairs) {
            if (normalize(a) == n) return p
            if (normalize(p) == n) return a
        }
        return null
    }

    /** Polo editável no formulário: sem polo gravado, a qualificação decide; sem ela, cliente no ativo e demais no passivo. */
    fun editablePole(pole: String?, roleName: String?, isClient: Boolean): String =
        pole ?: pole(roleName) ?: (if (isClient) "ACTIVE" else "PASSIVE")

    /** Garante uma linha (vazia) em cada polo editável. */
    fun withEmptyPoles(parties: List<MatterPartyInput>): List<MatterPartyInput> {
        val out = parties.toMutableList()
        for (pole in listOf("ACTIVE", "PASSIVE")) {
            if (parties.none { it.pole == pole }) out += MatterPartyInput(pole = pole)
        }
        return out
    }
}

/** Parte para o título (nome, qualificação e polo). */
data class MatterTitlePart(val name: String, val roleName: String, val pole: String?)

/** Título do processo pelas partes (`formatMatterTitle`): "Ana Silva e Outro x Banco Alfa". */
object MatterTitle {
    fun make(parties: List<MatterTitlePart>, fallback: String = "Processo sem partes"): String {
        val named = parties.filter { it.name.isNotBlank() }
        fun pole(p: MatterTitlePart): String? {
            if (p.pole == "ACTIVE" || p.pole == "PASSIVE" || p.pole == "THIRD") return p.pole
            return MatterPoles.pole(p.roleName)
        }
        fun label(rows: List<MatterTitlePart>): String {
            val first = rows.firstOrNull() ?: return ""
            return first.name.trim() + if (rows.size > 1) " e Outro" else ""
        }
        val a = label(named.filter { pole(it) == "ACTIVE" })
        val p = label(named.filter { pole(it) == "PASSIVE" })
        val joined = listOf(a, p).filter { it.isNotEmpty() }.joinToString(" x ")
        if (joined.isNotEmpty()) return joined
        val any = label(named)
        if (any.isNotEmpty()) return any
        val f = fallback.trim()
        return f.ifEmpty { "Processo sem partes" }
    }
}

/** Juízo num campo só (`formatMatterCourt` + `dedupeCourtParts`): descarta trechos contidos em outro. */
object MatterCourtText {
    private fun words(value: String): Set<String> {
        val plain = value.foldDiacritics().lowercase(BR.locale).replace("º", "").replace("°", "").replace("ª", "")
        return plain.split(Regex("[^\\p{L}\\p{N}]+")).filter { it.isNotEmpty() }.toSet()
    }

    /** Um trecho cujas palavras já estão todas em outro some; fica o mais completo, na posição do primeiro. */
    fun dedupe(values: List<String?>): List<String> {
        val parts = mutableListOf<Pair<String, Set<String>>>()
        for (raw in values) {
            val value = raw?.trim()
            if (value.isNullOrEmpty()) continue
            val w = words(value)
            if (parts.any { it.second.containsAll(w) }) continue
            val covered = parts.indexOfFirst { w.containsAll(it.second) }
            if (covered < 0) {
                parts += value to w
                continue
            }
            parts[covered] = value to w
            var i = parts.size - 1
            while (i > covered) {
                if (w.containsAll(parts[i].second)) parts.removeAt(i)
                i -= 1
            }
        }
        return parts.map { it.first }
    }

    fun format(parts: List<String?>): String = dedupe(parts).joinToString(" / ")
}

/** Número CNJ: dígito verificador (mod 97), máscara e geração de números válidos. */
object MatterCNJ {
    fun digits(value: String): String = value.filter { it.isDigit() }

    internal fun mod97(digits: String): Int {
        var r = 0
        for (ch in digits) {
            if (!ch.isDigit()) continue
            r = (r * 10 + (ch - '0')) % 97
        }
        return r
    }

    fun checkDigits(n7: String, year: String, j: String, tr: String, origin: String): String =
        "%02d".format(98 - mod97(n7 + year + j + tr + origin + "00"))

    fun isValid(value: String?): Boolean {
        if (value == null) return false
        val d = digits(value)
        if (d.length != 20) return false
        return checkDigits(d.substring(0, 7), d.substring(9, 13), d.substring(13, 14), d.substring(14, 16), d.substring(16, 20)) == d.substring(7, 9)
    }

    /** Monta um número válido a partir das partes (testes e simulações). */
    fun make(n7: String, year: String, j: String, tr: String, origin: String): String =
        n7 + checkDigits(n7, year, j, tr, origin) + year + j + tr + origin

    /** Máscara parcial durante a digitação ("0000000-00.0000.0.00.0000"). */
    fun mask(value: String): String {
        var out = BR.mask(digits(value).take(20), "#######-##.####.#.##.####")
        while (out.isNotEmpty() && !out.last().isDigit()) out = out.dropLast(1)
        return out
    }
}

/** Conversões simples de HTML (andamentos e registros) para texto, e de texto para HTML do editor. */
object MatterHTML {
    private val entities: Map<String, String> = mapOf(
        "nbsp" to " ", "amp" to "&", "lt" to "<", "gt" to ">", "quot" to "\"", "apos" to "'", "#39" to "'",
        "aacute" to "á", "agrave" to "à", "acirc" to "â", "atilde" to "ã", "auml" to "ä", "eacute" to "é", "egrave" to "è", "ecirc" to "ê", "euml" to "ë",
        "iacute" to "í", "icirc" to "î", "iuml" to "ï", "oacute" to "ó", "ograve" to "ò", "ocirc" to "ô", "otilde" to "õ", "ouml" to "ö",
        "uacute" to "ú", "uuml" to "ü", "ccedil" to "ç", "Aacute" to "Á", "Eacute" to "É", "Iacute" to "Í", "Oacute" to "Ó", "Uacute" to "Ú",
        "Atilde" to "Ã", "Otilde" to "Õ", "Ccedil" to "Ç", "Acirc" to "Â", "Ecirc" to "Ê", "Ocirc" to "Ô", "ordm" to "º", "ordf" to "ª", "deg" to "°",
    )

    fun decodeEntities(s: String): String {
        if (!s.contains('&')) return s
        val out = StringBuilder()
        var i = 0
        while (i < s.length) {
            if (s[i] == '&') {
                val semi = s.indexOf(';', i)
                if (semi >= 0 && semi - i <= 10) {
                    val name = s.substring(i + 1, semi)
                    if (name.startsWith("#")) {
                        val num = name.drop(1)
                        val code = if (num.lowercase().startsWith("x")) num.drop(1).toIntOrNull(16) else num.toIntOrNull()
                        if (code != null && code > 0 && Character.isValidCodePoint(code)) {
                            out.appendCodePoint(code)
                            i = semi + 1
                            continue
                        }
                    } else {
                        val v = entities[name] ?: entities[name.lowercase()]
                        if (v != null) {
                            out.append(v)
                            i = semi + 1
                            continue
                        }
                    }
                }
            }
            out.append(s[i])
            i += 1
        }
        return out.toString()
    }

    private val blockTags = listOf("p", "div", "li", "tr", "h1", "h2", "h3", "h4", "h5", "h6", "blockquote")

    /** Linhas de texto (quebras em `<br>` e no fim de blocos), sem tags. */
    fun lines(html: String): List<String> {
        val text = StringBuilder()
        var i = 0
        while (i < html.length) {
            if (html[i] == '<') {
                val close = html.indexOf('>', i)
                if (close >= 0) {
                    val tag = html.substring(i + 1, close).lowercase()
                    val name = tag.trim().split(' ', '/', '\t').firstOrNull { it.isNotEmpty() } ?: ""
                    val closing = tag.startsWith("/")
                    val bare = if (closing) tag.drop(1).trim() else name
                    if (name == "br" || bare.startsWith("br")) {
                        text.append('\n')
                    } else if (closing && blockTags.any { bare.startsWith(it) && (bare.length == it.length || !bare[it.length].isLetter()) }) {
                        text.append('\n')
                    } else if (!closing && name == "li") {
                        text.append("• ")
                    }
                    i = close + 1
                    continue
                }
            }
            text.append(html[i])
            i += 1
        }
        return decodeEntities(text.toString()).split("\n")
            .map { it.replace("\t", " ").trim() }
            .filter { it.isNotEmpty() }
    }

    fun plainText(html: String): String = lines(html).joinToString("\n")

    /** Texto do primeiro `<strong>`/`<b>` (o nome do movimento nos andamentos importados). */
    fun firstStrong(html: String): String? {
        val lower = String(CharArray(html.length) { html[it].lowercaseChar() })
        for (tag in listOf("strong", "b")) {
            var search = 0
            while (true) {
                val r = lower.indexOf("<$tag", search)
                if (r < 0) break
                val after = r + tag.length + 1
                if (after >= lower.length) break
                val next = lower[after]
                if (next == '>' || next == ' ') {
                    val gt = lower.indexOf('>', after)
                    if (gt < 0) break
                    val end = lower.indexOf("</$tag>", gt)
                    if (end < 0) break
                    val inner = lines(html.substring(gt + 1, end)).joinToString(" ").trim()
                    return inner.ifEmpty { null }
                }
                search = after
            }
        }
        return null
    }

    fun escape(s: String): String =
        s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace("\"", "&quot;")

    /** HTML simples a partir do texto digitado: parágrafos por linha em branco, `<br>` nas quebras simples. */
    fun fromPlainText(text: String): String {
        val normalized = text.replace("\r\n", "\n")
        val paragraphs = normalized.split("\n\n").map { it.trim() }.filter { it.isNotEmpty() }
        return paragraphs.joinToString("") { p -> "<p>" + p.split("\n").joinToString("<br>") { escape(it) } + "</p>" }
    }

    /** Texto para o editor a partir do HTML gravado (parágrafos separados por linha em branco). */
    fun toEditableText(html: String): String {
        var s = html
        for (close in listOf("</p>", "</P>", "</div>", "</li>", "</h1>", "</h2>", "</h3>")) s = s.replace(close, "\u0001")
        return s.split("\u0001").map { lines(it).joinToString("\n") }.filter { it.isNotEmpty() }.joinToString("\n\n")
    }
}

/** Andamento separado como os tribunais exibem: nome do movimento, complemento e "Movimentado por" (`parseMovement`). */
class MatterMovementText(html: String) {
    val title: String
    val body: String
    val by: String?

    init {
        val lines = MatterHTML.lines(html).toMutableList()
        val strong = MatterHTML.firstStrong(html) ?: ""
        var byValue: String? = null
        val last = lines.lastOrNull()
        if (last != null && last.lowercase(BR.locale).startsWith("movimentado por:")) {
            val value = last.drop("movimentado por:".length).trim()
            if (value.isNotEmpty()) {
                byValue = value
                lines.removeAt(lines.lastIndex)
            }
        }
        val titled = strong.isNotEmpty() && lines.firstOrNull() == strong
        title = if (titled) lines[0] else ""
        body = (if (titled) lines.drop(1) else lines).joinToString("\n")
        by = byValue
    }

    /** Tipo destacado pelo nome do movimento (Audiência, Intimação, Prazo, Decisão). */
    val kind: MatterMovementKind? get() = MatterMovementKind.classify(title)
}

enum class MatterMovementKind(val label: String) {
    HEARING("Audiência"), SUMMONS("Intimação"), DEADLINE("Prazo"), DECISION("Decisão");

    companion object {
        fun classify(title: String): MatterMovementKind? {
            val name = title.foldDiacritics().uppercase(BR.locale)
            if (name.isEmpty()) return null
            fun has(any: List<String>) = any.any { name.contains(it) }
            if (name.contains("AUDIENCIA")) return HEARING
            if (has(listOf("INTIMA", "CITACAO", "CITAD", "NOTIFICA"))) return SUMMONS
            if (name.contains("PRAZO")) return DEADLINE
            if (has(listOf("SENTENCA", "DECISAO", "DESPACHO", "ACORDAO", "JULGAD", "LIMINAR", "TUTELA", "HOMOLOG")) &&
                !has(listOf("CONCLUS", "REMETID", "REMESSA", "AGUARD"))
            ) return DECISION
            return null
        }
    }
}

/** Tempo desde a distribuição ("há 9 anos e 2 meses"). */
object MatterElapsed {
    fun since(d: LocalDate, today: LocalDate): String? {
        var months = (today.year - d.year) * 12 + (today.monthValue - d.monthValue) - (if (today.dayOfMonth < d.dayOfMonth) 1 else 0)
        if (months < 0) return null
        if (months == 0) return "há menos de 1 mês"
        val years = months / 12
        months %= 12
        val parts = listOf(
            if (years > 0) "$years ${if (years == 1) "ano" else "anos"}" else "",
            if (months > 0) "$months ${if (months == 1) "mês" else "meses"}" else "",
        ).filter { it.isNotEmpty() }
        return "há " + parts.joinToString(" e ")
    }
}

/** Percentual da API ("1.5") no formato brasileiro ("1,5%"). */
object MatterPercent {
    fun format(value: String?): String {
        val d = value?.takeIf { it.isNotEmpty() }?.toBigDecimalOrNull() ?: return ""
        val f = DecimalFormat("#,##0.####", DecimalFormatSymbols(BR.locale))
        return f.format(d) + "%"
    }

    /** Para o campo de edição ("1,5"). */
    fun editable(value: String?): String {
        val d: BigDecimal = value?.takeIf { it.isNotEmpty() }?.toBigDecimalOrNull() ?: return ""
        val f = DecimalFormat("0.####", DecimalFormatSymbols(BR.locale))
        return f.format(d)
    }
}
