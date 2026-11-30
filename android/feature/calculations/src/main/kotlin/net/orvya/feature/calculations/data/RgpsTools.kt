package net.orvya.feature.calculations.data

import java.math.BigDecimal
import java.math.RoundingMode
import java.time.LocalDate
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import net.orvya.kit.BR
import net.orvya.kit.doubleValue
import net.orvya.kit.get
import net.orvya.kit.iso
import net.orvya.kit.stringValue

// RGPS Utilidades que rodam no aparelho (como no web, que roda no navegador): soma de tempo, intervalos (DIAS360),
// conversor especial, prescrição de parcelas sucessivas, Simulador TC e Simulador RMA. Porte de
// `@orvya/shared/calc/rgps/time.ts` e `simulators.ts`, mais os rótulos da Fábrica (`labels.ts`).

data class RgpsOption(val value: String, val label: String)

private fun o(value: String, label: String) = RgpsOption(value, label)

/** Rótulos da Fábrica (contrato 1.5.33). */
object RgpsLabels {
    val especies: List<Pair<Int, String>> = listOf(
        21 to "Pensão por morte previdenciária",
        25 to "Auxílio-reclusão",
        31 to "Auxílio por incapacidade temporária (previdenciário)",
        32 to "Aposentadoria por incapacidade permanente (previdenciária)",
        36 to "Auxílio-acidente previdenciário",
        41 to "Aposentadoria por idade",
        42 to "Aposentadoria por tempo de contribuição",
        46 to "Aposentadoria especial",
        57 to "Aposentadoria por tempo de contribuição do professor",
        80 to "Salário-maternidade",
        87 to "Benefício assistencial à pessoa com deficiência (BPC)",
        88 to "Benefício assistencial à pessoa idosa (BPC)",
        91 to "Auxílio por incapacidade temporária (acidentário)",
        92 to "Aposentadoria por incapacidade permanente (acidentária)",
        93 to "Pensão por morte acidentária",
        94 to "Auxílio-acidente (acidente do trabalho)",
        95 to "Auxílio-suplementar (acidente do trabalho)",
    )

    fun especieLabel(code: Int?): String {
        if (code == null) return "—"
        val e = especies.firstOrNull { it.first == code } ?: return code.toString()
        return "$code — ${e.second}"
    }

    val tipoSegurado = listOf(o("COMUM", "Comum"), o("PCD", "Pessoa com deficiência"), o("RURICOLA", "Rurícola (trabalhador rural)"))

    val formaContagem = listOf(
        o("COMUM", "Comum"), o("ESPECIAL_25", "Especial 25 anos"), o("ESPECIAL_20", "Especial 20 anos"),
        o("ESPECIAL_15", "Especial 15 anos"), o("RURAL", "Rural"), o("MAGISTERIO", "Magistério"), o("NAO_COMPUTAR", "Não computar"),
    )

    val motivoContagem = listOf(
        o("NAO_DEFINIDO", "Não definido"),
        o("CONTADO_PELO_INSS", "Contado pelo INSS"),
        o("CONFORME_PEDIDO_INICIAL", "Conforme o pedido inicial"),
        o("CONFORME_DETERMINACAO_JUDICIAL", "Conforme determinação judicial"),
        o("COMPUTADO_NA_SENTENCA", "Computado na sentença"),
        o("CONTAGEM_RECIPROCA", "Contagem recíproca"),
    )

    val naturezaVinculo = listOf(
        o("EMPREGADO", "Empregado"),
        o("EMPREGADO_DOMESTICO", "Empregado doméstico"),
        o("CONTRIBUINTE_INDIVIDUAL", "Contribuinte individual"),
        o("CONTRIB_INDIVIDUAL_PRESTADOR_SERVICO", "Contribuinte individual prestador de serviço"),
        o("TRABALHADOR_AVULSO", "Trabalhador avulso"),
        o("SEGURADO_ESPECIAL", "Segurado especial"),
        o("SEGURADO_FACULTATIVO", "Facultativo"),
        o("LC_123_CONTRIBUINTE_INDIVIDUAL", "Contribuinte individual (LC 123/2006)"),
        o("LC_123_FACULTATIVO", "Facultativo (LC 123/2006)"),
        o("BENEFICIO_INCAPACIDADE", "Benefício por incapacidade"),
        o("AUXILIO_ACIDENTE", "Auxílio-acidente"),
        o("SALARIO_MATERNIDADE", "Salário-maternidade"),
        o("OUTROS_BENEFICIOS_INSS", "Outros benefícios do INSS"),
        o("RECLUSO", "Recluso"),
        o("SERVICO_MILITAR", "Serviço militar"),
    )

    val grauDeficiencia = listOf(o("SEM_DEFICIENCIA", "Sem deficiência"), o("LEVE", "Leve"), o("MODERADO", "Moderada"), o("GRAVE", "Grave"))
    val marcoCarencia = listOf(o("IMPLEMENTO_IDADE", "No implemento da idade"), o("DER", "Na DER"))
    val efeitosExclusao = listOf(
        o("APENAS_TEMPO", "Apenas tempo"), o("APENAS_CARENCIA", "Apenas carência"), o("TEMPO_CARENCIA", "Tempo e carência"),
        o("TEMPO_CARENCIA_QUALIDADE_SEGURADO", "Tempo, carência e qualidade de segurado"),
    )
    val efeitosExclusaoEc103 = listOf(
        o("APENAS_TEMPO", "Apenas tempo"), o("TEMPO_CARENCIA", "Tempo e carência"),
        o("TEMPO_CARENCIA_QUALIDADE_SEGURADO", "Tempo, carência e qualidade de segurado"),
    )
    val requisitoB41Pcd = listOf(o("INICIO_CONTRIBUICAO_COM_DEFICIENCIA", "Início da contribuição com deficiência"), o("INICIO_DEFICIENCIA", "Início da deficiência"))

    val marcosTemporais = listOf(
        o("NA_DIB", "DIB na DER"),
        o("DIREITO_ADQUIRIDO_ANTES_EC_20", "Direito adquirido pelas regras anteriores à EC 20/98"),
        o("DIREITO_ADQUIRIDO_ANTES_EC_103", "Direito adquirido pelas regras anteriores à EC 103/2019"),
        o("NA_MUDANCA_DAS_REGRAS_PROGRESSIVAS", "Direito adquirido nas alterações das regras progressivas"),
        o("NA_LEI_9876", "Mudança no cálculo do salário de benefício (Lei 9.876/99)"),
        o("NA_REGRA_DE_PONTOS_PARA_FATOR", "Mudança na regra dos pontos (Lei 8.213/91, art. 29-C, § 2º, I)"),
        o("NO_RESTABELECIMENTO_DO_DIVISOR_MINIMO", "Restabelecimento do divisor mínimo (Lei 14.331/2022)"),
        o("NA_MUDANCA_DAS_REGRAS_PROGRESSIVAS_SEM_DIVISOR_MINIMO", "Regras progressivas da EC 103/2019 (sem divisor mínimo)"),
    )

    val criterioSalarioMaternidade = listOf(o("UM_DOZE_AVOS", "1/12 da soma dos 12 últimos salários"), o("MEDIA_SIMPLES_DOZE_ULTIMOS", "Média simples dos 12 últimos salários"))

    val encadeamentoCorrecao = listOf(
        o("MANUAL_EM_VIGOR_PREVIDENCIARIO", "Manual de Cálculos da Justiça Federal em vigor — previdenciário"),
        o("RES_134_PREVIDENCIARIO", "Resolução CJF 134/2010 — previdenciário"),
        o("MANUAL_EM_VIGOR_CONDENATORIAS_FAZENDA", "Manual em vigor — condenatórias em geral contra a Fazenda Pública"),
        o("CONFIGURADO_MANUALMENTE", "Configurado manualmente"),
    )
    val encadeamentoJuros = listOf(
        o("MANUAL_EM_VIGOR_PREVIDENCIARIO", "Manual em vigor — previdenciário"),
        o("MANUAL_EM_VIGOR_CONDENATORIAS_FAZENDA", "Manual em vigor — condenatórias contra a Fazenda Pública"),
        o("MEIO_E_MANUAL_EM_VIGOR_PREVIDENCIARIO", "0,5% ao mês e, depois, o Manual em vigor"),
        o("FIXO_UM", "1% ao mês"),
        o("FIXO_MEIO", "0,5% ao mês"),
        o("SEM_JUROS", "Sem juros"),
        o("CONFIGURADO_MANUALMENTE", "Configurado manualmente"),
    )
    val inicioSelic = listOf(o("DEZEMBRO_2021", "Dezembro de 2021 (EC 113/2021)"), o("CITACAO", "Na citação"), o("NAO_APLICAR", "Não aplicar"))
    val terminoSelic = listOf(
        o("DATA_ATUALIZACAO", "Até a data de atualização"), o("SETEMBRO_2025", "Até setembro de 2025"),
        o("OUTUBRO_2025", "Até outubro de 2025"), o("NAO_APLICAR", "Não aplicar"),
    )
    val criterioAlcada = listOf(
        o("VENCIDAS_MAIS_12_VINCENDAS", "Vencidas mais 12 vincendas"),
        o("APENAS_VENCIDAS", "Apenas as vencidas"),
        o("VENCIDAS_MAIS_VINCENDAS_APURADAS_ATE_12", "Vencidas mais as vincendas apuradas (até 12)"),
    )
    val baseReajuste = listOf(o("BENEFICIO_INDEPENDENTE", "Benefício independente"), o("RMI_ORIGINARIO", "RMI do benefício originário"), o("SB_ORIGINARIO", "Salário de benefício do originário"))
    val criterioAbono = listOf(
        o("MANTER_CALCULO_DO_SISTEMA", "Manter o cálculo do sistema"), o("EXCLUIR_PRIMEIRO", "Excluir o primeiro"),
        o("EXCLUIR_ULTIMO", "Excluir o último"), o("EXCLUIR_PRIMEIRO_E_ULTIMO", "Excluir o primeiro e o último"),
    )
    val baseHonorarios = listOf(o("NAO_APURAR", "Não apurar"), o("VALOR_DA_CONDENACAO", "Valor da condenação"), o("VALOR_DA_CAUSA", "Valor da causa"), o("VALOR_ARBITRADO", "Valor arbitrado"))

    val valorCausaSituacao = mapOf(
        "abaixo" to "Dentro do limite dos Juizados Especiais Federais",
        "igual" to "Igual ao limite dos Juizados Especiais Federais",
        "acima" to "Acima do limite dos Juizados Especiais Federais",
        "indisponivel" to "Não apurado",
    )

    val decretosTempoEspecial = listOf(
        o("decreto-53831-agentes", "Dec. 53.831/1964 — agentes nocivos"),
        o("decreto-53831-ocupacoes", "Dec. 53.831/1964 — ocupações"),
        o("decreto-83080-agentes", "Dec. 83.080/1979 — agentes nocivos"),
        o("decreto-83080-atividades", "Dec. 83.080/1979 — atividades profissionais"),
        o("decreto-2172", "Dec. 2.172/1997"),
        o("decreto-3048", "Dec. 3.048/1999"),
    )

    fun label(options: List<RgpsOption>, value: String?): String? {
        if (value == null) return null
        return options.firstOrNull { it.value == value }?.label ?: value
    }
}

// MARK: - Tempo (ano de 360 dias, mês de 30)

enum class RgpsDays360Method(val raw: String, val label: String) {
    US("US", "360 US/NASD"), EXCEL("EXCEL", "360 Excel"), EUROPEAN("EUROPEAN", "360 Europeu"), ACTUAL("ACTUAL", "Dias corridos"),
}

enum class RgpsCountKind(val raw: String, val label: String) {
    COMUM("COMUM", "Comum"), ESPECIAL_15("ESPECIAL_15", "Especial 15"), ESPECIAL_20("ESPECIAL_20", "Especial 20"), ESPECIAL_25("ESPECIAL_25", "Especial 25"),
}

enum class RgpsSex(val raw: String, val label: String) { MALE("M", "Masculino"), FEMALE("F", "Feminino") }

data class RgpsDuration(val negative: Boolean, val years: Int, val months: Int, val days: Int)

class RgpsToolError(override val message: String) : Exception(message)

/** Resultado das ferramentas locais (o `Result` do Swift). */
sealed class RgpsOutcome<out T> {
    data class Ok<T>(val value: T) : RgpsOutcome<T>()
    data class Failure(val message: String) : RgpsOutcome<Nothing>()

    fun get(): T = when (this) {
        is Ok -> value
        is Failure -> throw RgpsToolError(message)
    }
}

object RgpsTime {
    private fun isLastOfFebruary(y: Int, m: Int, d: Int) = m == 2 && d == CalcDates.daysInMonth(y, 2)
    private fun isLastOfMonth(y: Int, m: Int, d: Int) = d == CalcDates.daysInMonth(y, m)

    /** Dias entre duas datas, fim exclusivo, pelo método escolhido (DIAS360 das planilhas ou dias corridos). */
    fun days360(start: LocalDate, end: LocalDate, method: RgpsDays360Method = RgpsDays360Method.EXCEL): Int {
        if (method == RgpsDays360Method.ACTUAL) return CalcDates.daysBetween(start, end)
        val y1 = start.year
        val m1 = start.monthValue
        var d1 = start.dayOfMonth
        var y2 = end.year
        var m2 = end.monthValue
        var d2 = end.dayOfMonth
        when (method) {
            RgpsDays360Method.US -> {
                if (isLastOfFebruary(y1, m1, d1) && isLastOfFebruary(y2, m2, d2)) d2 = 30
                if (isLastOfFebruary(y1, m1, d1)) d1 = 30
                if (d2 == 31 && d1 >= 30) d2 = 30
                if (d1 == 31) d1 = 30
            }
            RgpsDays360Method.EXCEL -> {
                if (isLastOfMonth(y1, m1, d1)) d1 = 30
                if (d2 == 31) {
                    if (d1 < 30) {
                        d2 = 1
                        m2 += 1
                        if (m2 > 12) {
                            m2 = 1
                            y2 += 1
                        }
                    } else {
                        d2 = 30
                    }
                }
            }
            else -> {
                if (d1 == 31) d1 = 30
                if (d2 == 31) d2 = 30
            }
        }
        return (y2 - y1) * 360 + (m2 - m1) * 30 + (d2 - d1)
    }

    fun splitDays(total: Int): RgpsDuration {
        val negative = total < 0
        var rest = kotlin.math.abs(total)
        val years = rest / 360
        rest -= years * 360
        val months = rest / 30
        return RgpsDuration(negative, years, months, rest - months * 30)
    }

    /** "1a 2m 15d"; compacto omite as unidades zeradas à esquerda; completo sempre mostra as três. */
    fun formatDuration(total: Int, full: Boolean = false): String {
        val d = splitDays(total)
        val sign = if (d.negative) "-" else ""
        if (full || d.years > 0) return "$sign${d.years}a ${d.months}m ${d.days}d"
        if (d.months > 0) return "$sign${d.months}m ${d.days}d"
        return "$sign${d.days}d"
    }

    fun formatDayCount(total: Int): String = "${BR.integer(total)} ${if (kotlin.math.abs(total) == 1) "dia" else "dias"}"

    /** "dd/mm/aaaa" → data (ou `null`). */
    fun parseDateBR(text: String): LocalDate? {
        val p = text.trim().split("/")
        if (p.size != 3 || p[0].length != 2 || p[1].length != 2 || p[2].length != 4) return null
        val d = runCatching { LocalDate.parse("${p[2]}-${p[1]}-${p[0]}") }.getOrNull() ?: return null
        return d.takeIf { it.year in 1900..2199 }
    }

    fun formatDateBR(d: LocalDate): String = CalcFormat.date(d)

    data class Term(val sign: Int, val text: String, val days: Int)

    sealed class Expression {
        data class Ok(val days: Int, val terms: List<Term>) : Expression()
        data class Failure(val message: String) : Expression()
    }

    /** Soma de tempo: termos (`3a 5m 3d`) ou intervalos (`01/03/1990 a 01/04/1990`) com `+` e `-`. */
    fun parseExpression(input: String): Expression {
        val text = input.replace("−", "-").replace("–", "-").trim()
        if (text.isEmpty()) return Expression.Failure("Digite um tempo, como 3a 5m 3d, ou um intervalo, como 01/03/1990 a 01/04/1990.")
        // Separa os operadores "+" e "-" (as datas usam "/").
        val parts = mutableListOf<String>()
        var current = StringBuilder()
        for (ch in text) {
            if (ch == '+' || ch == '-') {
                parts += current.toString()
                parts += ch.toString()
                current = StringBuilder()
            } else {
                current.append(ch)
            }
        }
        parts += current.toString()
        val terms = mutableListOf<Term>()
        var sign = 1
        var expectTerm = true
        for (raw in parts) {
            val part = raw.trim()
            if (part.isEmpty()) continue
            if (part == "+" || part == "-") {
                if (part == "-") sign = if (sign == -1 && expectTerm) 1 else -1
                expectTerm = true
                continue
            }
            val words = part.split(' ', '\t').filter { it.isNotEmpty() }
            if (words.size == 3 && words[1].lowercase() == "a" && words[0].contains("/") && words[2].contains("/")) {
                val start = parseDateBR(words[0])
                val end = parseDateBR(words[2])
                if (start == null || end == null) return Expression.Failure("Data inválida em \"$part\".")
                terms += Term(sign, "${words[0]} a ${words[2]}", days360(start, end, RgpsDays360Method.EXCEL))
            } else {
                var total = 0
                for (unit in words) {
                    val lower = unit.lowercase()
                    val last = lower.lastOrNull()
                    val n = lower.dropLast(1).toIntOrNull()
                    if (last == null || last !in "amd" || n == null || lower.length < 2 || lower.length > 7 || !lower.dropLast(1).all { it.isDigit() || it == '-' || it == '+' }) {
                        return Expression.Failure("Não entendi \"$unit\". Use a para anos, m para meses e d para dias, ou duas datas separadas por a.")
                    }
                    total += when (last) {
                        'a' -> n * 360
                        'm' -> n * 30
                        else -> n
                    }
                }
                terms += Term(sign, formatDuration(total), total)
            }
            sign = 1
            expectTerm = false
        }
        if (terms.isEmpty() || expectTerm) return Expression.Failure("A expressão termina com um operador.")
        return Expression.Ok(terms.sumOf { it.sign * it.days }, terms)
    }

    /** Texto normalizado da expressão para o histórico ("3a 5m 3d + 10a 0m 4d"). */
    fun describe(terms: List<Term>): String = terms.mapIndexed { i, t ->
        if (i == 0) "${if (t.sign < 0) "-" else ""}${t.text}" else "${if (t.sign < 0) " - " else " + "}${t.text}"
    }.joinToString("")

    internal fun yearsOf(kind: RgpsCountKind, sex: RgpsSex): Int = when (kind) {
        RgpsCountKind.COMUM -> if (sex == RgpsSex.MALE) 35 else 30
        RgpsCountKind.ESPECIAL_15 -> 15
        RgpsCountKind.ESPECIAL_20 -> 20
        RgpsCountKind.ESPECIAL_25 -> 25
    }

    /** Fator com duas casas: tempo exigido no destino ÷ tempo exigido na origem, em centésimos. */
    fun specialFactorCents(from: RgpsCountKind, to: RgpsCountKind, sex: RgpsSex): Int {
        val ratio = yearsOf(to, sex).toDouble() / yearsOf(from, sex).toDouble()
        return Math.round(ratio * 100).toInt()
    }

    fun factorText(cents: Int): String = "%d,%02d".format(cents / 100, cents % 100)

    /** Dias convertidos, truncados. */
    fun convertDays(days: Int, factorCents: Int): Int = Math.floorDiv(days * factorCents, 100)

    // MARK: Prescrição

    enum class PrescriptionStatus(val raw: String, val label: String) {
        NONE("NONE", "Sem parcelas prescritas"), PARTIAL("PARTIAL", "Prescrição parcial"), TOTAL("TOTAL", "Prescrição total"),
    }

    data class PrescriptionInput(
        val months: Int,
        val firstDue: LocalDate,
        val lastDue: LocalDate,
        val filing: LocalDate,
        val interruption: LocalDate? = null,
        val interruptionHalf: Boolean = false,
        val suspensionStart: LocalDate? = null,
        val suspensionEnd: LocalDate? = null,
    )

    data class PrescriptionResult(val status: PrescriptionStatus, val cutoff: LocalDate, val memory: List<String>)

    /** Corte na dívida: ajuizamento menos a suspensão e, depois, menos o prazo; com marco interruptivo anterior. */
    fun prescription(input: PrescriptionInput): RgpsOutcome<PrescriptionResult> {
        val months = input.months
        if (months < 1 || months > 600) return RgpsOutcome.Failure("Informe o prazo em meses (de 1 a 600).")
        val firstDue = input.firstDue
        val lastDue = input.lastDue
        val filing = input.filing
        if (lastDue < firstDue) return RgpsOutcome.Failure("A última parcela não pode vencer antes da primeira.")
        if (lastDue > filing) return RgpsOutcome.Failure("A última parcela não pode ser posterior ao ajuizamento.")
        val memory = mutableListOf("Prazo prescricional: $months meses. Ajuizamento: ${formatDateBR(filing)}.")

        var suspended = 0
        var suspensionNote: String? = null
        val start = input.suspensionStart
        if (start != null) {
            val end = input.suspensionEnd
            if (end != null && end < start) return RgpsOutcome.Failure("O fim da suspensão não pode ser anterior ao início.")
            if (start >= filing) return RgpsOutcome.Failure("A suspensão precisa começar antes do ajuizamento.")
            val last = if (end != null && end < filing) end else CalcDates.plusDays(filing, -1)
            repeat(4) {
                val windowStart = CalcDates.plusMonthsClamped(CalcDates.plusDays(filing, -suspended), -months)
                val from = if (start > windowStart) start else windowStart
                val next = if (from > last) 0 else CalcDates.daysBetween(from, last) + 1
                if (next == suspended) return@repeat
                suspended = next
            }
            val until = if (end != null && end < filing) formatDateBR(end) else "o ajuizamento (${formatDateBR(filing)})"
            suspensionNote = "Suspensão: ${formatDateBR(start)} até $until, ${formatDayCount(suspended)}, ${if (suspended > 0) "com efeito sobre a dívida" else "sem efeito sobre a dívida"}."
        }
        var cutoff = CalcDates.plusMonthsClamped(CalcDates.plusDays(filing, -suspended), -months)

        var interruptionNote: String? = null
        val date = input.interruption
        if (date != null) {
            if (date >= filing) return RgpsOutcome.Failure("O marco interruptivo precisa ser anterior ao ajuizamento.")
            val restart = if (input.interruptionHalf) months / 2 else months
            interruptionNote = "Marco interruptivo anterior: ${formatDateBR(date)} — reinício ${if (input.interruptionHalf) "pela metade" else "integral"} por $restart meses."
            val preserved = CalcDates.plusMonthsClamped(date, -months)
            val restartEnds = CalcDates.plusMonthsClamped(date, restart)
            if (CalcDates.plusDays(filing, -suspended) <= restartEnds && preserved < cutoff) cutoff = preserved
        }

        val status: PrescriptionStatus
        if (firstDue >= cutoff) {
            status = PrescriptionStatus.NONE
            memory += "Período não prescrito: ${formatDateBR(firstDue)} a ${formatDateBR(lastDue)}."
        } else if (lastDue < cutoff) {
            status = PrescriptionStatus.TOTAL
            memory += "Período prescrito: ${formatDateBR(firstDue)} a ${formatDateBR(lastDue)}."
            memory += "Data de corte na dívida: ${formatDateBR(cutoff)}."
        } else {
            status = PrescriptionStatus.PARTIAL
            memory += "Período prescrito: ${formatDateBR(firstDue)} a ${formatDateBR(CalcDates.plusDays(cutoff, -1))}."
            memory += "Período não prescrito: ${formatDateBR(cutoff)} a ${formatDateBR(lastDue)}."
            memory += "Data de corte na dívida: ${formatDateBR(cutoff)}."
        }
        interruptionNote?.let { memory += it }
        suspensionNote?.let { memory += it }
        return RgpsOutcome.Ok(PrescriptionResult(status, cutoff, memory))
    }
}

// MARK: - Simulador TC

data class RgpsTcPeriod(
    val start: LocalDate? = null,
    val end: LocalDate? = null,
    val description: String = "",
    val kind: RgpsCountKind = RgpsCountKind.COMUM,
    val countsForGrace: Boolean = true,
    val priority: Boolean = false,
    val id: String = java.util.UUID.randomUUID().toString(),
)

data class RgpsTcRow(val index: Int, val simple: Int, val converted: Int, val concurrent: Boolean, val outside: Boolean)

data class RgpsAge(val years: Int, val months: Int, val days: Int)

data class RgpsTcResult(
    val simple: Int,
    val converted: Int,
    val grace: Int,
    val age: RgpsAge,
    val rows: List<RgpsTcRow>,
    val notes: List<String>,
    val until: LocalDate,
)

object RgpsSimulators {
    /** Conversão de especial em comum vedada para tempo posterior à EC 103/2019. */
    val specialToCommonUntil: LocalDate = LocalDate.of(2019, 11, 13)
    /** Conversão de comum em especial vedada desde a Lei 9.032/1995. */
    val commonToSpecialUntil: LocalDate = LocalDate.of(1995, 4, 28)

    private fun factorAt(kind: RgpsCountKind, target: RgpsCountKind, sex: RgpsSex, segmentEnd: LocalDate): Int {
        if (kind == target) return 100
        if (target == RgpsCountKind.COMUM) return if (segmentEnd <= specialToCommonUntil) RgpsTime.specialFactorCents(kind, target, sex) else 100
        if (kind == RgpsCountKind.COMUM) return if (segmentEnd <= commonToSpecialUntil) RgpsTime.specialFactorCents(kind, target, sex) else 0
        return RgpsTime.specialFactorCents(kind, target, sex)
    }

    /** Idade civil (anos, meses e dias completos). */
    fun ageAt(birth: LocalDate, at: LocalDate): RgpsAge {
        var years = at.year - birth.year
        var months = at.monthValue - birth.monthValue
        var days = at.dayOfMonth - birth.dayOfMonth
        if (days < 0) {
            months -= 1
            val prevMonth = if (at.monthValue == 1) 12 else at.monthValue - 1
            val prevYear = if (at.monthValue == 1) at.year - 1 else at.year
            days += CalcDates.daysInMonth(prevYear, prevMonth)
        }
        if (months < 0) {
            years -= 1
            months += 12
        }
        return RgpsAge(years, months, days)
    }

    private data class P(val index: Int, val start: LocalDate, val end: LocalDate, val kind: RgpsCountKind, val grace: Boolean, val priority: Boolean, val outside: Boolean)

    /** Contagem rápida de tempo e carência (Simulador TC). */
    fun simulateTc(sex: RgpsSex, birth: LocalDate, target: RgpsCountKind, until: LocalDate?, periods: List<RgpsTcPeriod>, today: LocalDate): RgpsOutcome<RgpsTcResult> {
        val limit = until ?: today
        if (periods.isEmpty()) return RgpsOutcome.Failure("Informe ao menos um período.")
        val clipped = mutableListOf<P>()
        periods.forEachIndexed { i, p ->
            val s = p.start
            val e = p.end
            if (s == null || e == null) return RgpsOutcome.Failure("Período ${i + 1}: informe o início e o término.")
            if (e < s) return RgpsOutcome.Failure("Período ${i + 1}: o término é anterior ao início.")
            clipped += P(i, s, if (e > limit) limit else e, p.kind, p.countsForGrace, p.priority, s > limit)
        }
        val live = clipped.filter { !it.outside }
        val marks = mutableSetOf(CalcDates.plusDays(specialToCommonUntil, 1), CalcDates.plusDays(commonToSpecialUntil, 1))
        for (p in live) {
            marks += p.start
            marks += CalcDates.plusDays(p.end, 1)
        }
        val bounds = marks.sorted()
        val convertedBy = mutableMapOf<Int, Int>()
        val concurrent = mutableSetOf<Int>()
        var simple = 0
        var converted = 0
        if (bounds.size > 1) {
            for (i in 0 until bounds.size - 1) {
                val a = bounds[i]
                val b = bounds[i + 1]
                val covering = live.filter { it.start <= a && CalcDates.plusDays(it.end, 1) >= b }
                if (covering.isEmpty()) continue
                if (covering.size > 1) covering.forEach { concurrent += it.index }
                val segmentEnd = CalcDates.plusDays(b, -1)
                val winner = covering.sortedWith { x, y ->
                    if (x.priority != y.priority) return@sortedWith if (x.priority) -1 else 1
                    val fx = factorAt(x.kind, target, sex, segmentEnd)
                    val fy = factorAt(y.kind, target, sex, segmentEnd)
                    if (fx != fy) return@sortedWith if (fx > fy) -1 else 1
                    x.index.compareTo(y.index)
                }[0]
                val length = RgpsTime.days360(a, b, RgpsDays360Method.EXCEL)
                val value = RgpsTime.convertDays(length, factorAt(winner.kind, target, sex, segmentEnd))
                simple += length
                converted += value
                convertedBy[winner.index] = (convertedBy[winner.index] ?: 0) + value
            }
        }
        val monthsSet = mutableSetOf<Int>()
        for (p in live.filter { it.grace }) {
            val a = CalcDates.comp(p.start)
            val b = CalcDates.comp(p.end)
            if (a <= b) for (c in a..b) monthsSet += c
        }
        val rows = clipped.map { p ->
            RgpsTcRow(
                p.index, if (p.outside) 0 else RgpsTime.days360(p.start, CalcDates.plusDays(p.end, 1), RgpsDays360Method.EXCEL),
                convertedBy[p.index] ?: 0, p.index in concurrent, p.outside,
            )
        }
        val notes = mutableListOf("Simulação aproximada: não analisa salários, recolhimentos abaixo do mínimo, prazos de recolhimento nem o direito ao benefício.")
        if (target == RgpsCountKind.COMUM && live.any { it.kind != RgpsCountKind.COMUM && it.end > specialToCommonUntil }) {
            notes += "Tempo especial depois de 13/11/2019 entra como comum (EC 103/2019, art. 25, § 2º)."
        }
        if (target != RgpsCountKind.COMUM && live.any { it.kind == RgpsCountKind.COMUM && it.end > commonToSpecialUntil }) {
            notes += "Tempo comum depois de 28/04/1995 não entra na contagem especial (Lei 9.032/1995)."
        }
        if (concurrent.isNotEmpty()) notes += "Períodos concomitantes contados uma vez só, com o prioritário ou o de maior fator."
        return RgpsOutcome.Ok(RgpsTcResult(simple, converted, monthsSet.size, ageAt(birth, limit), rows, notes, limit))
    }

    // MARK: Simulador RMA

    data class ReadjustmentRow(val competencia: String, val integral: Double?, val proporcional: Double?, val fonte: String? = null) {
        companion object {
            fun from(v: JsonElement): ReadjustmentRow? {
                val c = v["competencia"].stringValue ?: return null
                return ReadjustmentRow(c.take(7), v["integral"].doubleValue, v["proporcional"].doubleValue, v["fonte"].stringValue)
            }
        }
    }

    data class LimitRow(val competencia: String, val salarioMinimo: Double, val maiorTetoBeneficio: Double) {
        companion object {
            fun from(v: JsonElement): LimitRow? {
                val c = v["competencia"].stringValue ?: return null
                val min = v["salarioMinimo"].doubleValue ?: return null
                val teto = v["maiorTetoBeneficio"].doubleValue ?: return null
                return LimitRow(c.take(7), min, teto)
            }
        }
    }

    /** `rate`: percentual aplicado ("5,4321"). */
    data class RmaRow(val competencia: String, val rate: String, val before: BigDecimal, val after: BigDecimal, val note: String?, val source: String?)

    data class RmaResult(val rows: List<RmaRow>, val rma: BigDecimal, val until: String)

    private fun money(v: BigDecimal): BigDecimal = v.setScale(2, RoundingMode.HALF_UP)

    private fun dec(d: Double): BigDecimal = BigDecimal(CalcDecimal.fromDouble(d))

    /** Evolução da renda pelos reajustes anuais, com piso e teto (Simulador RMA). */
    fun projectRma(
        dib: LocalDate,
        rmi: String,
        until: String,
        floor: Boolean,
        ceiling: Boolean,
        readjustments: List<ReadjustmentRow>,
        limits: List<LimitRow>,
    ): RgpsOutcome<RmaResult> {
        if (dib < LocalDate.of(1994, 7, 1)) {
            return RgpsOutcome.Failure("O simulador vale para DIB a partir de 01/07/1994 (Plano Real). Use RGPS Atrasados para benefícios anteriores.")
        }
        val start = rmi.toBigDecimalOrNull()
        if (start == null || start.signum() <= 0) return RgpsOutcome.Failure("Informe a renda mensal inicial.")
        var value: BigDecimal = start
        val dibYm = dib.iso.take(7)
        val validUntil = until.length == 7 && until[4] == '-' && until.take(4).toIntOrNull() != null && until.takeLast(2).toIntOrNull() != null
        val limitYm = if (validUntil) until else CalcDates.compToYm(CalcDates.comp(dib) + 600)
        if (limitYm < dibYm) return RgpsOutcome.Failure("O limite da projeção é anterior à DIB.")
        val byYm = readjustments.groupBy { it.competencia }.mapValues { it.value.first() }
        val sortedLimits = limits.sortedBy { it.competencia }
        fun limitAt(ym: String): LimitRow? = sortedLimits.lastOrNull { it.competencia <= ym }
        val rows = mutableListOf<RmaRow>()
        var first = true
        val applicable = readjustments.filter { it.integral != null && it.competencia > dibYm && it.competencia <= limitYm }.sortedBy { it.competencia }
        for (r in applicable) {
            val proportional = if (first) byYm[dibYm]?.proporcional else null
            val rate = dec(proportional ?: r.integral ?: 0.0)
            val before = value
            var after = money(before.multiply(rate.add(BigDecimal.ONE)))
            var note: String? = if (first && proportional != null) "Proporcional à DIB em ${CalcFormat.month(dibYm)}" else null
            val limit = limitAt(r.competencia)
            if (limit != null) {
                if (floor && after < dec(limit.salarioMinimo)) {
                    after = money(dec(limit.salarioMinimo))
                    note = listOfNotNull(note, "elevada ao salário mínimo").joinToString("; ")
                }
                if (ceiling && after > dec(limit.maiorTetoBeneficio)) {
                    after = money(dec(limit.maiorTetoBeneficio))
                    note = listOfNotNull(note, "limitada ao teto").joinToString("; ")
                }
            }
            val pct = rate.multiply(BigDecimal(100)).setScale(4, RoundingMode.HALF_UP)
            val rateText = (if (pct.signum() == 0) "0" else pct.stripTrailingZeros().toPlainString()).replace(".", ",")
            rows += RmaRow(r.competencia, rateText, before, after, note, r.fonte)
            value = after
            first = false
        }
        return RgpsOutcome.Ok(RmaResult(rows, value, limitYm))
    }
}

// MARK: - Extrator de padrões

data class RgpsPattern(val key: String, val label: String, val regex: String)

object RgpsPatterns {
    val all = listOf(
        RgpsPattern("nb", "Número de benefício (NB)", """\b\d{3}\.?\d{3}\.?\d{3}-?\d\b"""),
        RgpsPattern("cpf", "CPF", """\b\d{3}\.\d{3}\.\d{3}-\d{2}\b"""),
        RgpsPattern("cnpj", "CNPJ", """\b\d{2}\.\d{3}\.\d{3}/\d{4}-\d{2}\b"""),
        RgpsPattern("nit", "NIT/PIS/PASEP", """\b\d{3}\.\d{5}\.\d{2}-\d\b"""),
        RgpsPattern("cnj", "Número do processo (CNJ)", """\b\d{7}-\d{2}\.\d{4}\.\d\.\d{2}\.\d{4}\b"""),
        RgpsPattern("data", "Datas (dd/mm/aaaa)", """\b(?:0[1-9]|[12]\d|3[01])/(?:0[1-9]|1[0-2])/\d{4}\b"""),
        RgpsPattern("competencia", "Competências (mm/aaaa)", """(?<![\d/])(?:0[1-9]|1[0-2])/\d{4}\b"""),
        RgpsPattern("valor", "Valores (R$ 1.234,56)", """(?:R\$\s?)?\b\d{1,3}(?:\.\d{3})*,\d{2}\b"""),
    )

    /** Ocorrências do padrão no texto (até 5.000); `null` quando a expressão personalizada é inválida. */
    fun matches(pattern: String, text: String, unique: Boolean): List<String>? {
        val regex = runCatching { Regex(pattern) }.getOrNull() ?: return null
        val found = mutableListOf<String>()
        for (m in regex.findAll(text)) {
            if (m.value.isNotEmpty()) found += m.value
            if (found.size >= 5000) break
        }
        return if (unique) found.distinct() else found
    }
}

// MARK: - Salários de contribuição (texto colado)

object RgpsSalaries {
    private val pattern = Regex("""^(?:(\d{2})/(\d{4})|(\d{4})-(\d{2}))[\s;,\t]+(?:R\$\s*)?([\d.]+(?:,\d{1,2})?|\d+(?:\.\d{1,2})?)$""")

    /** Lê "01/2020 2.500,00" ou "2020-01;2500.00", uma competência por linha. */
    fun parse(text: String): Pair<List<JsonElement>, List<String>> {
        val salaries = mutableListOf<JsonElement>()
        val errors = mutableListOf<String>()
        val lines = text.split('\n', '\r').map { it.trim() }.filter { it.isNotEmpty() }
        lines.forEachIndexed { i, line ->
            val m = pattern.find(line)
            if (m == null) {
                errors += "Linha ${i + 1}: use \"MM/AAAA valor\"."
                return@forEachIndexed
            }
            fun group(n: Int): String? = m.groups[n]?.value
            val competencia = if (group(1) != null && group(2) != null) "${group(2)}-${group(1)}" else "${group(3) ?: ""}-${group(4) ?: ""}"
            val raw = group(5) ?: ""
            val normalized = if (raw.contains(",")) raw.replace(".", "").replace(",", ".") else raw
            val month = competencia.takeLast(2).toIntOrNull() ?: 0
            val valor = normalized.toDoubleOrNull()
            if (month !in 1..12 || valor == null) {
                errors += "Linha ${i + 1}: competência ou valor inválido."
                return@forEachIndexed
            }
            salaries += JsonObject(mapOf("competencia" to JsonPrimitive(competencia), "valor" to JsonPrimitive(valor), "origem" to JsonPrimitive("USUARIO")))
        }
        return salaries to errors
    }

    /** Texto editável a partir dos salários do período ("01/2020 2.500,00"). */
    fun text(salaries: List<JsonElement>): String = salaries.mapNotNull { s ->
        val c = s["competencia"].stringValue ?: return@mapNotNull null
        val p = c.split("-")
        val comp = if (p.size >= 2) "${p[1]}/${p[0]}" else c
        val valor = s["valor"].doubleValue ?: 0.0
        "$comp ${CalcDecimal.formatMoney(CalcDecimal.fromDouble(valor))}"
    }.joinToString("\n")
}

// MARK: - Leitura e escrita por caminho num JSON ("a.b.0.c")

object RgpsJSON {
    fun get(root: JsonElement?, path: List<String>): JsonElement? {
        val first = path.firstOrNull() ?: return root
        val rest = path.drop(1)
        return when (root) {
            is JsonObject -> get(root[first], rest)
            is JsonArray -> {
                val i = first.toIntOrNull() ?: return null
                if (i !in root.indices) null else get(root[i], rest)
            }
            else -> null
        }
    }

    fun set(root: JsonElement?, path: List<String>, value: JsonElement): JsonElement {
        val first = path.firstOrNull() ?: return value
        val rest = path.drop(1)
        val i = first.toIntOrNull()
        if (root is JsonArray && i != null) {
            val a = root.toMutableList()
            while (a.size <= i) a += JsonObject(emptyMap())
            a[i] = set(a[i], rest, value)
            return JsonArray(a)
        }
        val o = (root as? JsonObject)?.toMutableMap() ?: mutableMapOf()
        o[first] = set(o[first], rest, value)
        return JsonObject(o)
    }

    fun split(path: String): List<String> = path.split(".").filter { it.isNotEmpty() }
}

internal val JsonNullValue: JsonElement = JsonNull
