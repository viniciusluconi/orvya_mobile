package net.orvya.kit

import java.math.BigDecimal
import java.math.RoundingMode
import java.text.DecimalFormat
import java.text.DecimalFormatSymbols
import java.text.NumberFormat
import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import java.util.Locale

/** Formatos do Orvya em português do Brasil (`lib/format.ts` e `money.ts` do web; `BR` do iOS). */
object BR {
    val locale: Locale = Locale.forLanguageTag("pt-BR")

    /** "R$ 1.234,56" a partir da string decimal da API ("1234.56"). */
    fun money(value: String?): String = money(value?.trim()?.toBigDecimalOrNull() ?: BigDecimal.ZERO)

    fun money(value: BigDecimal): String {
        val f = NumberFormat.getCurrencyInstance(locale) as DecimalFormat
        f.minimumFractionDigits = 2
        f.maximumFractionDigits = 2
        // O Java usa espaço rígido entre o "R$" e o número; o iOS usa o mesmo caractere.
        return f.format(value.setScale(2, RoundingMode.HALF_EVEN))
    }

    fun money(value: Double?): String = money(BigDecimal.valueOf(value ?: 0.0))

    /** Converte "1.234,56", "R$ 10" ou "1234.56" na string decimal da API ("1234.56"), como `parseBRL`. */
    fun parseMoney(input: String): String {
        var s = input.trim().replace("R$", "").replace(" ", "").replace(" ", "")
        if (s.isEmpty()) return "0.00"
        if (s.contains(",")) s = s.replace(".", "").replace(",", ".")
        val d = s.toBigDecimalOrNull() ?: return "0.00"
        return decimalString(d)
    }

    fun decimalString(d: BigDecimal): String = d.setScale(2, RoundingMode.HALF_UP).toPlainString()

    /** Valor decimal da API como número (para somas e gráficos; nunca para enviar). */
    fun decimal(value: String?): BigDecimal = value?.trim()?.toBigDecimalOrNull() ?: BigDecimal.ZERO

    /** Texto do campo de dinheiro a partir do valor da API ("1234.5" → "1.234,50"). */
    fun moneyInput(value: String?): String {
        val d = value?.toBigDecimalOrNull() ?: return ""
        val f = DecimalFormat("#,##0.00", DecimalFormatSymbols(locale))
        return f.format(d)
    }

    fun percent(value: Double, digits: Int = 2): String {
        val f = NumberFormat.getNumberInstance(locale)
        f.minimumFractionDigits = 0
        f.maximumFractionDigits = digits
        return f.format(value) + "%"
    }

    fun number(value: Double, digits: Int = 2): String {
        val f = NumberFormat.getNumberInstance(locale)
        f.minimumFractionDigits = 0
        f.maximumFractionDigits = digits
        return f.format(value)
    }

    fun integer(value: Int): String = NumberFormat.getIntegerInstance(locale).format(value)

    private fun fmt(pattern: String, zone: ZoneId): DateTimeFormatter = DateTimeFormatter.ofPattern(pattern, locale).withZone(zone)

    /** "28/11/2026" para uma data pura. */
    fun date(d: LocalDate?): String = d?.let { "%02d/%02d/%04d".format(it.dayOfMonth, it.monthValue, it.year) } ?: ""

    /** "28/11/2026" para um instante, no fuso da pessoa. */
    fun date(d: Instant?, zone: ZoneId = SaoPaulo): String = d?.let { fmt("dd/MM/yyyy", zone).format(it) } ?: ""

    /** "28/11/2026 às 14:30". */
    fun dateTime(d: Instant?, zone: ZoneId = SaoPaulo): String = d?.let { fmt("dd/MM/yyyy 'às' HH:mm", zone).format(it) } ?: ""

    fun time(d: Instant?, zone: ZoneId = SaoPaulo): String = d?.let { fmt("HH:mm", zone).format(it) } ?: ""

    /** "28 de novembro de 2026". */
    fun longDate(d: LocalDate): String = DateTimeFormatter.ofPattern("d 'de' MMMM 'de' yyyy", locale).format(d)

    /** "sáb., 28 de nov." */
    fun weekdayShort(d: LocalDate): String = DateTimeFormatter.ofPattern("EEE, d 'de' MMM", locale).format(d)

    /** "Novembro de 2026". */
    fun monthYear(d: LocalDate): String = DateTimeFormatter.ofPattern("MMMM 'de' yyyy", locale).format(d).capitalizedFirst

    /** Formata uma data com um padrão do `DateTimeFormatter` em português. */
    fun format(d: LocalDate, pattern: String): String = DateTimeFormatter.ofPattern(pattern, locale).format(d)

    fun format(d: Instant, pattern: String, zone: ZoneId = SaoPaulo): String = fmt(pattern, zone).format(d)

    /** "há 5 minutos", "ontem". */
    fun relative(d: Instant?, now: Instant = Instant.now()): String {
        if (d == null) return ""
        val diff = Duration.between(d, now)
        val future = diff.isNegative
        val secs = kotlin.math.abs(diff.seconds)
        val mins = secs / 60
        val text = when {
            secs < 60 -> return "agora"
            mins < 60 -> if (mins == 1L) "1 minuto" else "$mins minutos"
            mins < 1440 -> (mins / 60).let { if (it == 1L) "1 hora" else "$it horas" }
            mins < 2880 -> return if (future) "amanhã" else "ontem"
            mins < 43200 -> (mins / 1440).let { "$it dias" }
            mins < 525600 -> (mins / 43200).let { if (it == 1L) "1 mês" else "$it meses" }
            else -> (mins / 525600).let { if (it == 1L) "1 ano" else "$it anos" }
        }
        return if (future) "em $text" else "há $text"
    }

    /** CPF "000.000.000-00" ou CNPJ "00.000.000/0000-00" a partir dos dígitos. */
    fun document(digits: String?): String {
        if (digits == null) return ""
        val d = digits.filter { it.isDigit() }
        return when (d.length) {
            11 -> mask(d, "###.###.###-##")
            14 -> mask(d, "##.###.###/####-##")
            else -> digits
        }
    }

    /** Celular "(45) 99999-9999". */
    fun phone(digits: String?): String {
        if (digits == null) return ""
        val d = digits.filter { it.isDigit() }
        return when (d.length) {
            11 -> mask(d, "(##) #####-####")
            10 -> mask(d, "(##) ####-####")
            else -> digits
        }
    }

    /** Número CNJ "0000000-00.0000.0.00.0000" a partir de 20 dígitos. */
    fun cnj(value: String?): String {
        if (value == null) return ""
        val d = value.filter { it.isDigit() }
        return if (d.length == 20) mask(d, "#######-##.####.#.##.####") else value
    }

    fun mask(digits: String, pattern: String): String {
        val out = StringBuilder()
        val it = digits.iterator()
        for (ch in pattern) {
            if (ch == '#') {
                if (!it.hasNext()) break
                out.append(it.next())
            } else {
                out.append(ch)
            }
        }
        return out.toString()
    }

    fun fileSize(bytes: Long): String {
        val kb = bytes / 1024.0
        return when {
            kb < 1024 -> "${number(maxOf(kb, 1.0).let { Math.round(it).toDouble() }, 0)} KB"
            kb < 1024 * 1024 -> "${number(kb / 1024, 1)} MB"
            else -> "${number(kb / 1024 / 1024, 1)} GB"
        }
    }

    fun fileSize(bytes: Int): String = fileSize(bytes.toLong())
}

val String.capitalizedFirst: String get() = if (isEmpty()) this else substring(0, 1).uppercase(BR.locale) + substring(1)

/** Iniciais para avatares ("Maria Souza" → "MS"). */
val String.initials: String
    get() {
        val parts = split(" ").filter { it.isNotBlank() }
        val letters = listOfNotNull(parts.firstOrNull()?.firstOrNull(), if (parts.size > 1) parts.last().firstOrNull() else null)
        return letters.joinToString("").uppercase(BR.locale)
    }

/** `null` quando o texto está vazio (só espaços). */
val String?.nilIfBlank: String? get() = this?.trim()?.takeIf { it.isNotEmpty() }

/** Instante → data civil no fuso informado. */
fun Instant.toLocalDate(zone: ZoneId = SaoPaulo): LocalDate = atZone(zone).toLocalDate()

/** Meia-noite UTC da data civil. */
val LocalDate.utcInstant: Instant get() = atStartOfDay(ZoneOffset.UTC).toInstant()
