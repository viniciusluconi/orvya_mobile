package net.orvya.feature.calculations.data

import java.math.BigDecimal
import java.math.MathContext
import java.math.RoundingMode
import java.time.LocalDate
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import net.orvya.kit.OrvyaInstant
import net.orvya.kit.SaoPaulo
import net.orvya.kit.iso

// Memória de cálculo (planilha) a partir do resultado do motor: porte de `presentation/sheet.ts` e `format.ts` do
// pacote shared (e do `CalculationsSheet.swift` do iOS). Aritmética decimal exata com `BigDecimal` (sem Double).

/** Operações sobre texto decimal ("-1234.5678"), exatas. */
object CalcDecimal {
    /** Texto inválido vale zero (como o `parts` do iOS). */
    fun big(s: String?): BigDecimal = s?.trim()?.removePrefix("+")?.toBigDecimalOrNull() ?: BigDecimal.ZERO

    fun isZero(s: String): Boolean = big(s).signum() == 0
    fun isNegative(s: String): Boolean = big(s).signum() < 0
    fun isPositive(s: String): Boolean = big(s).signum() > 0

    fun abs(s: String): String = plain(big(s).abs())

    private fun plain(d: BigDecimal): String = if (d.signum() == 0) "0" else d.stripTrailingZeros().toPlainString()

    /** Arredondamento meio para cima (longe do zero) com `places` casas, sempre com as casas fixas ("1.005" → "1.01"). */
    fun roundHalfUp(s: String, places: Int): String = big(s).setScale(places, RoundingMode.HALF_UP).toPlainString().let {
        if (it.startsWith("-") && BigDecimal(it).signum() == 0) it.removePrefix("-") else it
    }

    /** `n` dígitos significativos (meio para cima), sem zeros à direita (`toSignificantDigits(15)`). */
    fun significant(s: String, digits: Int): String {
        val d = big(s)
        if (d.signum() == 0) return "0"
        return plain(d.round(MathContext(digits, RoundingMode.HALF_UP)))
    }

    /** Texto decimal a partir de um Double vindo da API (valores da Fábrica, que são números JSON). */
    fun fromDouble(d: Double): String {
        if (Math.rint(d) == d && kotlin.math.abs(d) < 1e15) return d.toLong().toString()
        return plain(BigDecimal.valueOf(d))
    }

    private fun groupThousands(int: String): String {
        val out = StringBuilder()
        int.reversed().forEachIndexed { i, ch ->
            if (i > 0 && i % 3 == 0) out.append('.')
            out.append(ch)
        }
        return out.reverse().toString()
    }

    /** "1234567.895" → "1.234.567,90"; "-54" → "-54,00" (`formatMoney`). */
    fun formatMoney(s: String): String {
        val r = big(s).setScale(2, RoundingMode.HALF_UP)
        val negative = r.signum() < 0
        val text = r.abs().toPlainString()
        val int = text.substringBefore('.')
        val frac = text.substringAfter('.', "00").padEnd(2, '0')
        return (if (negative) "-" else "") + "${groupThousands(int)},$frac"
    }

    /** "R$ 1.234,56" (negativo: "R$ -1,00", como o PDF e o web). */
    fun formatBRL(s: String): String = "R$ ${formatMoney(s)}"

    /** Percentual com 2 casas: "10" → "10,00". */
    fun formatPct(s: String): String = formatMoney(s)

    /** Fator com até 15 dígitos significativos: "1.075026788990540" → "1,07502678899054". */
    fun formatFactor(s: String): String = significant(s, 15).replace(".", ",")

    /** Converte o que a pessoa digita ("1.234,56", "R$ -10", "0,5") no texto da API ("1234.56"); `null` se inválido. */
    fun parseInput(text: String, allowNegative: Boolean = true): String? {
        var t = text.trim().replace("R$", "").replace("%", "").replace(" ", "").replace(" ", "")
        if (t.isEmpty()) return null
        var negative = false
        if (t.startsWith("-")) {
            negative = true
            t = t.substring(1)
        }
        if (negative && !allowNegative) return null
        if (t.contains(",")) {
            t = t.replace(".", "").replace(",", ".")
        } else if (t.contains(".")) {
            // "1.234" ou "1.234.567": pontos de milhar (como `parseNumberBR`); "1234.5": ponto decimal.
            val groups = t.split(".")
            if (groups.size > 1 && groups[0].length in 1..3 && groups.drop(1).all { it.length == 3 }) t = t.replace(".", "")
        }
        val pieces = t.split(".")
        if (pieces.size > 2 || !pieces.all { p -> p.all { it.isDigit() } }) return null
        if (pieces[0].isEmpty() && pieces.size != 2) return null
        val int = pieces[0].ifEmpty { "0" }
        val frac = if (pieces.size == 2) pieces[1] else ""
        if (pieces.size == 2 && frac.isEmpty()) return null
        val body = if (frac.isEmpty()) int else "$int.$frac"
        return if (negative) "-$body" else body
    }

    /** Texto da API para o campo de edição ("1234.5" → "1.234,50"; percentuais sem casas fixas: "0.5" → "0,5"). */
    fun inputText(s: String?, money: Boolean = true): String {
        if (s.isNullOrEmpty()) return ""
        if (money) return formatMoney(s)
        return s.replace(".", ",")
    }

    /** Mesmo número ("1000" e "1000.00"), para não marcar alteração só pela formatação. */
    fun same(a: String?, b: String?): Boolean {
        if (a == null || b == null) return a == null && b == null
        val x = a.toBigDecimalOrNull()
        val y = b.toBigDecimalOrNull()
        if (x == null || y == null) return a == b
        return x.compareTo(y) == 0
    }
}

/** Formatos de data do motor (sem fuso nos civis; data e hora em Brasília). */
object CalcFormat {
    /** "AAAA-MM-DD" → "DD/MM/AAAA". */
    fun date(d: LocalDate): String = "%02d/%02d/%04d".format(d.dayOfMonth, d.monthValue, d.year)

    /** "AAAA-MM" ou "AAAA-MM-DD" → "MM/AAAA". */
    fun month(ym: String): String {
        val p = ym.split("-").filter { it.isNotEmpty() }
        if (p.size < 2) return ym
        return "${p[1]}/${p[0]}"
    }

    fun month(d: LocalDate): String = "%02d/%04d".format(d.monthValue, d.year)

    /** Data e hora em America/Sao_Paulo: "15/10/2026 14:30". */
    fun dateTimeBR(iso: String, zone: ZoneId = SaoPaulo): String {
        val date = OrvyaInstant.parse(iso) ?: return iso
        val z = date.atZone(zone)
        return "%02d/%02d/%04d %02d:%02d".format(z.dayOfMonth, z.monthValue, z.year, z.hour, z.minute)
    }
}

/** Datas civis do motor. */
object CalcDates {
    fun daysInMonth(year: Int, month: Int): Int = java.time.YearMonth.of(year, month).lengthOfMonth()

    /** Competência: ano × 12 + (mês − 1). */
    fun comp(d: LocalDate): Int = d.year * 12 + (d.monthValue - 1)

    fun compToDate(c: Int, day: Int = 1): LocalDate {
        val year = Math.floorDiv(c, 12)
        val month = c - year * 12 + 1
        return LocalDate.of(year, month, day)
    }

    /** "AAAA-MM" da competência. */
    fun compToYm(c: Int): String = compToDate(c).iso.take(7)

    fun plusMonthsClamped(d: LocalDate, n: Int): LocalDate = d.plusMonths(n.toLong())

    fun plusDays(d: LocalDate, n: Int): LocalDate = d.plusDays(n.toLong())

    fun daysBetween(a: LocalDate, b: LocalDate): Int = ChronoUnit.DAYS.between(a, b).toInt()

    /** Hoje no fuso de São Paulo (como `todayIso` do web). */
    fun todaySP(): LocalDate = LocalDate.now(SaoPaulo)
}

// MARK: - Modelo da planilha

data class CalcSheetColumn(val key: String, val label: String, val numeric: Boolean)

data class CalcSheetRow(val seq: Int, val isFuture: Boolean, val isPayment: Boolean, val cells: Map<String, String>, val memo: List<String>)

/** `sign`: "", "(+)" ou "(−)"; `emphasis`: "normal", "subtotal" ou "total". */
data class CalcSummaryLine(val label: String, val sign: String, val value: String, val emphasis: String)

data class CalcVerticalBlock(val title: String, val lines: List<Line>) {
    data class Line(val label: String, val sign: String, val value: String)
}

/** Planilha de débitos judiciais (tela, impressão e PDF usam o mesmo modelo). */
data class CalcSheet(
    val title: String,
    val description: String,
    val headerLines: List<String>,
    val columns: List<CalcSheetColumn>,
    val rows: List<CalcSheetRow>,
    val totals: Map<String, String>,
    val summary: List<CalcSummaryLine>,
    val vertical: List<CalcVerticalBlock>,
    val notes: List<String>,
)

object CalcSheetBuilder {
    private const val futureNote = "(*) Parcela com vencimento posterior à data de atualização: sem correção e sem juros."

    private val periodNames = mapOf("MONTH" to ("mês" to "m"), "YEAR" to ("ano" to "a"), "DAY" to ("dia" to "d"))

    /** Linha "Juros de mora" do cabeçalho (`interestHeader`). */
    fun interestHeader(rule: CalcInterestRule): String = when (rule.kind) {
        "COUNTING" -> {
            val regime = if (rule.compound == true) "compostos" else "simples"
            val period = rule.period ?: "MONTH"
            val proRata = if (rule.proRata == true && period != "DAY") ", pró-rata" else ""
            "Juros de mora: $regime de ${CalcDecimal.formatPct(rule.ratePct ?: "0")}% ao ${periodNames[period]?.first ?: "mês"}$proRata"
        }
        "LEGAL_RATE_TEMA1368" -> "Juros de mora: Taxa Legal (Lei 14.905/2024) com retroação do Tema 1368/STJ"
        "LEGAL_RATE_12_6" -> {
            val c12 = rule.cutover12Date ?: CalcCatalog.defaultCutover12
            val tl0 = rule.legalRateStartDate ?: CalcCatalog.defaultLegalRateStart
            val twelve = "12% a.a. de ${CalcFormat.date(c12)} a ${CalcFormat.date(CalcDates.plusDays(tl0, -1))}"
            "Juros de mora: Taxa Legal desde ${CalcFormat.date(tl0)}; $twelve; 6% a.a. antes"
        }
        "SAVINGS" -> "Juros de mora: juros da poupança (sem TR)"
        "SELIC_DAILY" -> "Juros de mora: SELIC diária"
        else -> "Sem juros de mora"
    }

    /** Título da coluna de juros; `null` = coluna omitida. */
    fun interestColumn(rule: CalcInterestRule): String? = when (rule.kind) {
        "COUNTING" -> "Juros (${CalcDecimal.formatPct(rule.ratePct ?: "0")}% a.${periodNames[rule.period ?: "MONTH"]?.second ?: "m"}.)"
        "LEGAL_RATE_TEMA1368", "LEGAL_RATE_12_6" -> "Juros (Taxa Legal)"
        "SAVINGS" -> "Juros (poupança)"
        "SELIC_DAILY" -> "Juros (SELIC)"
        else -> null
    }

    private fun signed(x: String): Pair<String, String> =
        if (CalcDecimal.isNegative(x)) "(−)" to CalcDecimal.formatBRL(CalcDecimal.abs(x)) else "(+)" to CalcDecimal.formatBRL(x)

    private fun period(from: LocalDate?, to: LocalDate?): String? {
        if (from == null || to == null) return null
        return "${CalcFormat.date(from)} a ${CalcFormat.date(to)}"
    }

    private fun comp(ym: String): Int? {
        val p = ym.split("-")
        if (p.size < 2) return null
        val y = p[0].toIntOrNull() ?: return null
        val m = p[1].toIntOrNull() ?: return null
        return y * 12 + (m - 1)
    }

    fun build(input: CalcInput, result: CalcResult, computedAt: String): CalcSheet {
        val res = result
        val df = res.correctionBaseDate
        val indexLabel = CalcCatalog.indexLabel(input.index)
        val pen = input.penalty
        val hasPenalty = CalcDecimal.isPositive(pen.percent)
        val penaltyPct = CalcDecimal.formatPct(pen.percent)
        val interestCol = interestColumn(input.interest)
        val fee = input.attorneyFee

        // Cabeçalho
        val until = when (input.index) {
            "NONE" -> ""
            "CDI_DIARIO" -> " (correção monetária até ${CalcFormat.date(CalcDates.plusDays(df, -1))})"
            else -> " (correção monetária até ${CalcFormat.month(CalcDates.compToYm(CalcDates.comp(df) - 1))})"
        }
        val deflated = if (input.deflate && input.index != "NONE") " (com deflação)" else ""
        val headerLines = mutableListOf(
            "Data de atualização: ${CalcFormat.date(res.updateDate)}$until",
            "Índice de correção: $indexLabel$deflated",
            interestHeader(input.interest),
        )
        if (hasPenalty) {
            val onInterest = if (pen.onInterest) " e os juros" else ""
            val onFuture = if (pen.onFutureInstallments) "; inclui parcelas a vencer" else ""
            headerLines += "Multa: $penaltyPct% sobre o valor corrigido$onInterest$onFuture"
        }
        if (CalcDecimal.isPositive(fee.value)) {
            val base = if (!hasPenalty) "" else if (fee.onPenalty) ", incluindo a multa" else ", sem incidência sobre a multa"
            headerLines += if (fee.type == "FIXED") "Honorários: valor fixo de ${CalcDecimal.formatBRL(fee.value)}"
            else "Honorários: ${CalcDecimal.formatPct(fee.value)}% sobre o subtotal$base"
        }
        if (input.article523 != "NONE") {
            headerLines += if (input.article523 == "FINE_AND_FEES") "Art. 523, §1º, do CPC: multa de 10% e honorários de 10%"
            else "Art. 523, §1º, do CPC: multa de 10%"
        }

        // Tabela
        val columns = mutableListOf(
            CalcSheetColumn("seq", "Nº", false),
            CalcSheetColumn("description", "Descrição", false),
            CalcSheetColumn("date", "Data", false),
            CalcSheetColumn("value", "Valor original", true),
            CalcSheetColumn("updatedValue", "Valor corrigido", true),
        )
        if (interestCol != null) {
            columns += CalcSheetColumn("interest", interestCol, true)
            columns += CalcSheetColumn("interestPeriod", "Período dos juros", false)
        }
        if (hasPenalty) columns += CalcSheetColumn("penalty", "Multa ($penaltyPct%)", true)
        columns += CalcSheetColumn("total", "Total", true)

        fun correctionMemo(date: LocalDate, from: String?, to: String?, factor: String): String {
            if (input.index == "NONE") return "Correção: sem correção monetária"
            if (from == null || to == null) return "Correção: sem variação até a data de atualização · fator 1"
            val factorText = "fator ${CalcDecimal.formatFactor(factor)}"
            if (input.index == "CDI_DIARIO") {
                return "Correção: $indexLabel de ${CalcFormat.date(date)} a ${CalcFormat.date(CalcDates.plusDays(df, -1))} · $factorText"
            }
            val n = (comp(to) ?: 0) - (comp(from) ?: 0) + 1
            val window = "de ${CalcFormat.month(from)} a ${CalcFormat.month(to)}"
            return "Correção: $indexLabel $window ($n competência${if (n > 1) "s" else ""}) · $factorText"
        }

        fun interestMemo(it: CalcItemResult): String =
            if (it.interestFrom != null) "Juros: ${it.interestDays} dias / ${it.interestMonths} meses · fator ${CalcDecimal.formatFactor(it.interestFactor)}"
            else "Juros: não incidem"

        val rows = res.items.map { it ->
            val memoCorrection = correctionMemo(it.date, it.competenceFrom, it.competenceTo, it.correctionFactor)
            CalcSheetRow(
                seq = it.seq, isFuture = it.isFuture, isPayment = it.isPayment,
                cells = mapOf(
                    "seq" to "${if (it.isFuture) "*" else ""}${it.seq}",
                    "description" to it.description,
                    "date" to CalcFormat.date(it.date),
                    "value" to CalcDecimal.formatMoney(it.value),
                    "updatedValue" to CalcDecimal.formatMoney(it.updatedValue),
                    "interest" to CalcDecimal.formatMoney(it.interest),
                    "interestPeriod" to (period(it.interestFrom, it.interestTo) ?: "—"),
                    "penalty" to CalcDecimal.formatMoney(it.penaltyDisplay),
                    "total" to CalcDecimal.formatMoney(it.totalDisplay),
                ),
                memo = if (interestCol != null) listOf(memoCorrection, interestMemo(it)) else listOf(memoCorrection),
            )
        }
        val t = res.columnTotals
        val totals = mapOf(
            "description" to "TOTAIS",
            "value" to CalcDecimal.formatMoney(t.value),
            "updatedValue" to CalcDecimal.formatMoney(t.updatedValue),
            "interest" to CalcDecimal.formatMoney(t.interest),
            "penalty" to CalcDecimal.formatMoney(t.penaltyDisplay),
            "total" to CalcDecimal.formatMoney(t.totalDisplay),
        )

        // Resumo
        val s = res.summary
        val summary = mutableListOf<CalcSummaryLine>()
        fun subtotal(label: String, value: String) { summary += CalcSummaryLine(label, "", CalcDecimal.formatBRL(value), "subtotal") }
        fun addition(label: String, value: String) {
            val (sign, v) = signed(value)
            summary += CalcSummaryLine(label, sign, v, "normal")
        }
        subtotal("Subtotal", s.subtotalDisplay)
        if (!CalcDecimal.isZero(s.attorneyFee)) {
            val noPenalty = if (hasPenalty && !fee.onPenalty) ", sem incidência sobre a multa" else ""
            addition(
                if (fee.type == "FIXED") "Honorários advocatícios (valor fixo)" else "Honorários advocatícios (${CalcDecimal.formatPct(fee.value)}%$noPenalty)",
                s.attorneyFee,
            )
            subtotal("Subtotal", s.subtotalAfterFeesDisplay)
        }
        if (input.article523 != "NONE") {
            addition("Multa do art. 523, §1º, do CPC (10%)", s.art523Fine)
            if (input.article523 == "FINE_AND_FEES") addition("Honorários do art. 523, §1º, do CPC (10%)", s.art523Fees)
            subtotal("Subtotal", s.subtotalAfter523Display)
        }
        for (c in res.costs) {
            addition("${CalcFormat.date(c.date)} – ${c.description.ifEmpty { "Custa/despesa" }} – valor original ${CalcDecimal.formatBRL(c.value)}", c.updatedValue)
        }
        if (res.costs.isNotEmpty()) subtotal("Subtotal de custas e despesas", s.costsTotal)
        s.freeField?.let { ff -> addition(ff.description.ifEmpty { "Outros valores" }, ff.value) }
        summary += CalcSummaryLine("TOTAL GERAL", "", CalcDecimal.formatBRL(s.grandTotalDisplay), "total")

        // Layout vertical (cartões no celular)
        val vertical = res.items.map { it ->
            val lines = mutableListOf(
                CalcVerticalBlock.Line("Valor original em ${CalcFormat.date(it.date)}", "", CalcDecimal.formatBRL(it.value)),
                CalcVerticalBlock.Line("Valor corrigido", "", CalcDecimal.formatBRL(it.updatedValue)),
            )
            if (interestCol != null) {
                val p = period(it.interestFrom, it.interestTo) ?: "não incidem"
                val (sign, v) = signed(it.interest)
                lines += CalcVerticalBlock.Line("$interestCol – $p", sign, v)
            }
            if (hasPenalty) {
                val (sign, v) = signed(it.penaltyDisplay)
                lines += CalcVerticalBlock.Line("Multa de $penaltyPct%", sign, v)
            }
            lines += CalcVerticalBlock.Line("Total da parcela", "", CalcDecimal.formatBRL(it.totalDisplay))
            CalcVerticalBlock("${if (it.isFuture) "*" else ""}${it.seq}${if (it.description.isEmpty()) "" else " – ${it.description}"}", lines)
        }

        // Notas e rodapé
        val notes = mutableListOf<String>()
        if (res.items.any { it.isFuture }) notes += futureNote
        val series = res.seriesCoverage.mapNotNull { c ->
            val covered = c.coveredThrough ?: return@mapNotNull null
            val u = if (CalcCatalog.isDailySeries(c.code)) CalcFormat.date(covered) else CalcFormat.month(covered)
            "${CalcCatalog.seriesLabel(c.code)} até $u"
        }
        val indices = if (series.isEmpty()) "" else " Índices: ${series.joinToString("; ")}."
        notes += "Calculado em ${CalcFormat.dateTimeBR(computedAt)}.$indices"

        return CalcSheet("PLANILHA DE DÉBITOS JUDICIAIS", input.description, headerLines, columns, rows, totals, summary, vertical, notes)
    }
}
