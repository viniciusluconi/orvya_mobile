import Foundation

// Memória de cálculo (planilha) a partir do resultado do motor: porte de `presentation/sheet.ts` e `format.ts` do
// pacote shared, que o web usa na página "Memória de cálculo". Aritmética decimal em texto (sem Double).

/// Operações sobre texto decimal ("-1234.5678"), exatas.
public enum CalcDecimal {
    struct Parts {
        var negative: Bool
        var int: String
        var frac: String
    }

    static func parts(_ s: String) -> Parts {
        var t = s.trimmingCharacters(in: .whitespaces)
        var negative = false
        if t.hasPrefix("-") { negative = true; t.removeFirst() } else if t.hasPrefix("+") { t.removeFirst() }
        // Notação científica (raro, vinda de Double): converte pelo Decimal.
        if t.lowercased().contains("e"), let d = Decimal(string: t, locale: Locale(identifier: "en_US_POSIX")) {
            let plain = NSDecimalNumber(decimal: d).stringValue
            return parts((negative ? "-" : "") + plain)
        }
        let split = t.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        var int = split.first ?? "0"
        var frac = split.count > 1 ? split[1] : ""
        int = String(int.drop { $0 == "0" })
        if int.isEmpty { int = "0" }
        while frac.hasSuffix("0") { frac.removeLast() }
        if !int.allSatisfy(\.isNumber) || !frac.allSatisfy(\.isNumber) { return Parts(negative: false, int: "0", frac: "") }
        return Parts(negative: negative, int: int, frac: frac)
    }

    public static func isZero(_ s: String) -> Bool {
        let p = parts(s)
        return p.int == "0" && p.frac.isEmpty
    }

    public static func isNegative(_ s: String) -> Bool {
        let p = parts(s)
        return p.negative && !(p.int == "0" && p.frac.isEmpty)
    }

    public static func isPositive(_ s: String) -> Bool { !isZero(s) && !isNegative(s) }

    public static func abs(_ s: String) -> String {
        let p = parts(s)
        return p.frac.isEmpty ? p.int : "\(p.int).\(p.frac)"
    }

    /// Soma 1 ao último dígito de uma sequência de dígitos (com vai-um).
    static func increment(_ digits: [Character]) -> [Character] {
        var d = digits
        var i = d.count - 1
        while i >= 0 {
            if d[i] == "9" { d[i] = "0"; i -= 1 } else { d[i] = Character(String(Int(String(d[i]))! + 1)); return d }
        }
        return ["1"] + d
    }

    /// Arredondamento meio para cima (longe do zero) com `places` casas, sempre com as casas fixas ("1.005" → "1.01").
    public static func roundHalfUp(_ s: String, places: Int) -> String {
        let p = parts(s)
        var frac = Array(p.frac)
        while frac.count < places + 1 { frac.append("0") }
        let kept = Array(frac.prefix(places))
        let next = frac[places]
        var digits = Array(p.int) + kept
        if next >= "5" { digits = increment(digits) }
        let intCount = digits.count - places
        let int = String(digits.prefix(intCount)).drop { $0 == "0" }
        let intText = int.isEmpty ? "0" : String(int)
        let fracText = String(digits.suffix(places))
        let zero = intText == "0" && fracText.allSatisfy { $0 == "0" }
        let body = places > 0 ? "\(intText).\(fracText)" : intText
        return (p.negative && !zero ? "-" : "") + body
    }

    /// `n` dígitos significativos (meio para cima), sem zeros à direita (`toSignificantDigits(15)`).
    public static func significant(_ s: String, digits n: Int) -> String {
        let p = parts(s)
        if p.int == "0" && p.frac.isEmpty { return "0" }
        let all = Array(p.int == "0" ? "" : p.int) + Array(p.frac)
        // Posição do primeiro dígito não nulo dentro de `all`, contando a parte inteira.
        let intLen = p.int == "0" ? 0 : p.int.count
        guard let firstNonZero = all.firstIndex(where: { $0 != "0" }) else { return "0" }
        let end = firstNonZero + n
        if end >= all.count {
            return (p.negative ? "-" : "") + abs(s)
        }
        var kept = Array(all.prefix(end))
        if all[end] >= "5" { kept = increment(kept) }
        // Vai-um pode criar um dígito a mais à esquerda.
        let grew = kept.count > end
        let newIntLen = intLen + (grew ? 1 : 0)
        var intPart: String
        var fracPart: String
        if newIntLen > 0 {
            if kept.count >= newIntLen {
                intPart = String(kept.prefix(newIntLen))
                fracPart = String(kept.dropFirst(newIntLen))
            } else {
                intPart = String(kept) + String(repeating: "0", count: newIntLen - kept.count)
                fracPart = ""
            }
        } else {
            intPart = "0"
            fracPart = String(kept)
            if grew { fracPart = String(fracPart.dropFirst()) }
        }
        while fracPart.hasSuffix("0") { fracPart.removeLast() }
        let trimmedInt = intPart.drop { $0 == "0" }
        intPart = trimmedInt.isEmpty ? "0" : String(trimmedInt)
        return (p.negative ? "-" : "") + (fracPart.isEmpty ? intPart : "\(intPart).\(fracPart)")
    }

    /// Texto decimal a partir de um Double vindo da API (valores da Fábrica, que são números JSON).
    public static func fromDouble(_ d: Double) -> String {
        if d.rounded() == d, Swift.abs(d) < 1e15 { return String(Int64(d)) }
        return NSDecimalNumber(value: d).stringValue
    }

    static func groupThousands(_ int: String) -> String {
        var out: [Character] = []
        for (i, ch) in int.reversed().enumerated() {
            if i > 0 && i % 3 == 0 { out.append(".") }
            out.append(ch)
        }
        return String(out.reversed())
    }

    /// "1234567.895" → "1.234.567,90"; "-54" → "-54,00" (`formatMoney`).
    public static func formatMoney(_ s: String) -> String {
        let r = roundHalfUp(s, places: 2)
        let p = parts(r)
        var frac = p.frac
        while frac.count < 2 { frac.append("0") }
        let zero = p.int == "0" && p.frac.isEmpty
        return (p.negative && !zero ? "-" : "") + "\(groupThousands(p.int)),\(frac)"
    }

    /// "R$ 1.234,56" (negativo: "R$ -1,00", como o PDF e o web).
    public static func formatBRL(_ s: String) -> String { "R$ \(formatMoney(s))" }

    /// Percentual com 2 casas: "10" → "10,00".
    public static func formatPct(_ s: String) -> String { formatMoney(s) }

    /// Fator com até 15 dígitos significativos: "1.075026788990540" → "1,07502678899054".
    public static func formatFactor(_ s: String) -> String { significant(s, digits: 15).replacingOccurrences(of: ".", with: ",") }

    /// Converte o que a pessoa digita ("1.234,56", "R$ -10", "0,5") no texto da API ("1234.56"); `nil` se inválido.
    public static func parseInput(_ text: String, allowNegative: Bool = true) -> String? {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "R$", with: "").replacingOccurrences(of: "%", with: "")
            .replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "\u{00A0}", with: "")
        if t.isEmpty { return nil }
        var negative = false
        if t.hasPrefix("-") { negative = true; t.removeFirst() }
        if negative && !allowNegative { return nil }
        if t.contains(",") {
            t = t.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
        } else if t.contains(".") {
            // "1.234" ou "1.234.567": pontos de milhar (como `parseNumberBR`); "1234.5": ponto decimal.
            let groups = t.split(separator: ".", omittingEmptySubsequences: false)
            if groups.count > 1, (1...3).contains(groups[0].count), groups.dropFirst().allSatisfy({ $0.count == 3 }) {
                t = t.replacingOccurrences(of: ".", with: "")
            }
        }
        let pieces = t.split(separator: ".", omittingEmptySubsequences: false)
        guard pieces.count <= 2, pieces.allSatisfy({ $0.allSatisfy(\.isNumber) }), !(pieces.first?.isEmpty ?? true) || pieces.count == 2 else { return nil }
        let int = pieces[0].isEmpty ? "0" : String(pieces[0])
        let frac = pieces.count == 2 ? String(pieces[1]) : ""
        if pieces.count == 2 && frac.isEmpty { return nil }
        let body = frac.isEmpty ? int : "\(int).\(frac)"
        return negative ? "-\(body)" : body
    }

    /// Texto da API para o campo de edição ("1234.5" → "1.234,50"; percentuais sem casas fixas: "0.5" → "0,5").
    public static func inputText(_ s: String?, money: Bool = true) -> String {
        guard let s, !s.isEmpty else { return "" }
        if money { return formatMoney(s) }
        return s.replacingOccurrences(of: ".", with: ",")
    }
}

/// Formatos de data do motor (sem fuso nos civis; data e hora em Brasília).
public enum CalcFormat {
    /// "AAAA-MM-DD" → "DD/MM/AAAA".
    public static func date(_ d: LocalDate) -> String { String(format: "%02d/%02d/%04d", d.day, d.month, d.year) }

    /// "AAAA-MM" ou "AAAA-MM-DD" → "MM/AAAA".
    public static func month(_ ym: String) -> String {
        let p = ym.split(separator: "-")
        guard p.count >= 2 else { return ym }
        return "\(p[1])/\(p[0])"
    }

    public static func month(_ d: LocalDate) -> String { String(format: "%02d/%04d", d.month, d.year) }

    /// Data e hora em America/Sao_Paulo: "15/10/2026 14:30".
    public static func dateTimeBR(_ iso: String) -> String {
        guard let date = OrvyaJSON.parseInstant(iso) else { return iso }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .saoPaulo
        let c = cal.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return String(format: "%02d/%02d/%04d %02d:%02d", c.day ?? 1, c.month ?? 1, c.year ?? 1970, c.hour ?? 0, c.minute ?? 0)
    }
}

// MARK: - Modelo da planilha

public struct CalcSheetColumn: Sendable, Hashable {
    public let key: String
    public let label: String
    public let numeric: Bool
}

public struct CalcSheetRow: Sendable, Hashable, Identifiable {
    public let seq: Int
    public let isFuture: Bool
    public let isPayment: Bool
    public let cells: [String: String]
    public let memo: [String]
    public var id: Int { seq }
}

public struct CalcSummaryLine: Sendable, Hashable {
    public let label: String
    /// "", "(+)" ou "(−)".
    public let sign: String
    public let value: String
    /// "normal", "subtotal" ou "total".
    public let emphasis: String
}

public struct CalcVerticalBlock: Sendable, Hashable {
    public struct Line: Sendable, Hashable {
        public let label: String
        public let sign: String
        public let value: String
    }

    public let title: String
    public let lines: [Line]
}

/// Planilha de débitos judiciais (tela, impressão e PDF usam o mesmo modelo).
public struct CalcSheet: Sendable, Hashable {
    public let title: String
    public let description: String
    public let headerLines: [String]
    public let columns: [CalcSheetColumn]
    public let rows: [CalcSheetRow]
    public let totals: [String: String]
    public let summary: [CalcSummaryLine]
    public let vertical: [CalcVerticalBlock]
    public let notes: [String]
}

public enum CalcSheetBuilder {
    static let futureNote = "(*) Parcela com vencimento posterior à data de atualização: sem correção e sem juros."

    static let periodNames: [String: (String, String)] = ["MONTH": ("mês", "m"), "YEAR": ("ano", "a"), "DAY": ("dia", "d")]

    /// Linha "Juros de mora" do cabeçalho (`interestHeader`).
    public static func interestHeader(_ rule: CalcInterestRule) -> String {
        switch rule.kind {
        case "COUNTING":
            let regime = rule.compound == true ? "compostos" : "simples"
            let period = rule.period ?? "MONTH"
            let proRata = rule.proRata == true && period != "DAY" ? ", pró-rata" : ""
            return "Juros de mora: \(regime) de \(CalcDecimal.formatPct(rule.ratePct ?? "0"))% ao \(periodNames[period]?.0 ?? "mês")\(proRata)"
        case "LEGAL_RATE_TEMA1368":
            return "Juros de mora: Taxa Legal (Lei 14.905/2024) com retroação do Tema 1368/STJ"
        case "LEGAL_RATE_12_6":
            let c12 = rule.cutover12Date ?? CalcCatalog.defaultCutover12
            let tl0 = rule.legalRateStartDate ?? CalcCatalog.defaultLegalRateStart
            let twelve = "12% a.a. de \(CalcFormat.date(c12)) a \(CalcFormat.date(CalcDates.plusDays(tl0, -1)))"
            return "Juros de mora: Taxa Legal desde \(CalcFormat.date(tl0)); \(twelve); 6% a.a. antes"
        case "SAVINGS":
            return "Juros de mora: juros da poupança (sem TR)"
        case "SELIC_DAILY":
            return "Juros de mora: SELIC diária"
        default:
            return "Sem juros de mora"
        }
    }

    /// Título da coluna de juros; `nil` = coluna omitida.
    public static func interestColumn(_ rule: CalcInterestRule) -> String? {
        switch rule.kind {
        case "COUNTING": return "Juros (\(CalcDecimal.formatPct(rule.ratePct ?? "0"))% a.\(periodNames[rule.period ?? "MONTH"]?.1 ?? "m").)"
        case "LEGAL_RATE_TEMA1368", "LEGAL_RATE_12_6": return "Juros (Taxa Legal)"
        case "SAVINGS": return "Juros (poupança)"
        case "SELIC_DAILY": return "Juros (SELIC)"
        default: return nil
        }
    }

    static func signed(_ x: String) -> (sign: String, value: String) {
        if CalcDecimal.isNegative(x) { return ("(−)", CalcDecimal.formatBRL(CalcDecimal.abs(x))) }
        return ("(+)", CalcDecimal.formatBRL(x))
    }

    static func period(_ from: LocalDate?, _ to: LocalDate?) -> String? {
        guard let from, let to else { return nil }
        return "\(CalcFormat.date(from)) a \(CalcFormat.date(to))"
    }

    static func comp(ym: String) -> Int? {
        let p = ym.split(separator: "-")
        guard p.count >= 2, let y = Int(p[0]), let m = Int(p[1]) else { return nil }
        return y * 12 + (m - 1)
    }

    public static func build(input: CalcInput, result res: CalcResult, computedAt: String) -> CalcSheet {
        let df = res.correctionBaseDate
        let indexLabel = CalcCatalog.indexLabel(input.index)
        let pen = input.penalty
        let hasPenalty = CalcDecimal.isPositive(pen.percent)
        let penaltyPct = CalcDecimal.formatPct(pen.percent)
        let interestCol = interestColumn(input.interest)
        let fee = input.attorneyFee

        // Cabeçalho
        let until: String
        if input.index == "NONE" {
            until = ""
        } else if input.index == "CDI_DIARIO" {
            until = " (correção monetária até \(CalcFormat.date(CalcDates.plusDays(df, -1))))"
        } else {
            until = " (correção monetária até \(CalcFormat.month(CalcDates.compToYm(CalcDates.comp(df) - 1))))"
        }
        let deflated = input.deflate && input.index != "NONE" ? " (com deflação)" : ""
        var headerLines = [
            "Data de atualização: \(CalcFormat.date(res.updateDate))\(until)",
            "Índice de correção: \(indexLabel)\(deflated)",
            interestHeader(input.interest),
        ]
        if hasPenalty {
            let onInterest = pen.onInterest ? " e os juros" : ""
            let onFuture = pen.onFutureInstallments ? "; inclui parcelas a vencer" : ""
            headerLines.append("Multa: \(penaltyPct)% sobre o valor corrigido\(onInterest)\(onFuture)")
        }
        if CalcDecimal.isPositive(fee.value) {
            let base = !hasPenalty ? "" : fee.onPenalty ? ", incluindo a multa" : ", sem incidência sobre a multa"
            headerLines.append(fee.type == "FIXED"
                ? "Honorários: valor fixo de \(CalcDecimal.formatBRL(fee.value))"
                : "Honorários: \(CalcDecimal.formatPct(fee.value))% sobre o subtotal\(base)")
        }
        if input.article523 != "NONE" {
            headerLines.append(input.article523 == "FINE_AND_FEES"
                ? "Art. 523, §1º, do CPC: multa de 10% e honorários de 10%"
                : "Art. 523, §1º, do CPC: multa de 10%")
        }

        // Tabela
        var columns = [
            CalcSheetColumn(key: "seq", label: "Nº", numeric: false),
            CalcSheetColumn(key: "description", label: "Descrição", numeric: false),
            CalcSheetColumn(key: "date", label: "Data", numeric: false),
            CalcSheetColumn(key: "value", label: "Valor original", numeric: true),
            CalcSheetColumn(key: "updatedValue", label: "Valor corrigido", numeric: true),
        ]
        if let interestCol {
            columns.append(CalcSheetColumn(key: "interest", label: interestCol, numeric: true))
            columns.append(CalcSheetColumn(key: "interestPeriod", label: "Período dos juros", numeric: false))
        }
        if hasPenalty { columns.append(CalcSheetColumn(key: "penalty", label: "Multa (\(penaltyPct)%)", numeric: true)) }
        columns.append(CalcSheetColumn(key: "total", label: "Total", numeric: true))

        func correctionMemo(date: LocalDate, from: String?, to: String?, factor: String) -> String {
            if input.index == "NONE" { return "Correção: sem correção monetária" }
            guard let from, let to else { return "Correção: sem variação até a data de atualização · fator 1" }
            let factorText = "fator \(CalcDecimal.formatFactor(factor))"
            if input.index == "CDI_DIARIO" {
                return "Correção: \(indexLabel) de \(CalcFormat.date(date)) a \(CalcFormat.date(CalcDates.plusDays(df, -1))) · \(factorText)"
            }
            let n = (comp(ym: to) ?? 0) - (comp(ym: from) ?? 0) + 1
            let window = "de \(CalcFormat.month(from)) a \(CalcFormat.month(to))"
            return "Correção: \(indexLabel) \(window) (\(n) competência\(n > 1 ? "s" : "")) · \(factorText)"
        }
        func interestMemo(_ it: CalcItemResult) -> String {
            it.interestFrom != nil
                ? "Juros: \(it.interestDays) dias / \(it.interestMonths) meses · fator \(CalcDecimal.formatFactor(it.interestFactor))"
                : "Juros: não incidem"
        }

        let rows = res.items.map { it -> CalcSheetRow in
            let memoCorrection = correctionMemo(date: it.date, from: it.competenceFrom, to: it.competenceTo, factor: it.correctionFactor)
            return CalcSheetRow(
                seq: it.seq, isFuture: it.isFuture, isPayment: it.isPayment,
                cells: [
                    "seq": "\(it.isFuture ? "*" : "")\(it.seq)",
                    "description": it.description,
                    "date": CalcFormat.date(it.date),
                    "value": CalcDecimal.formatMoney(it.value),
                    "updatedValue": CalcDecimal.formatMoney(it.updatedValue),
                    "interest": CalcDecimal.formatMoney(it.interest),
                    "interestPeriod": period(it.interestFrom, it.interestTo) ?? "—",
                    "penalty": CalcDecimal.formatMoney(it.penaltyDisplay),
                    "total": CalcDecimal.formatMoney(it.totalDisplay),
                ],
                memo: interestCol != nil ? [memoCorrection, interestMemo(it)] : [memoCorrection])
        }
        let t = res.columnTotals
        let totals = [
            "description": "TOTAIS",
            "value": CalcDecimal.formatMoney(t.value),
            "updatedValue": CalcDecimal.formatMoney(t.updatedValue),
            "interest": CalcDecimal.formatMoney(t.interest),
            "penalty": CalcDecimal.formatMoney(t.penaltyDisplay),
            "total": CalcDecimal.formatMoney(t.totalDisplay),
        ]

        // Resumo
        let s = res.summary
        var summary: [CalcSummaryLine] = []
        func subtotal(_ label: String, _ value: String) { summary.append(CalcSummaryLine(label: label, sign: "", value: CalcDecimal.formatBRL(value), emphasis: "subtotal")) }
        func addition(_ label: String, _ value: String) {
            let sv = signed(value)
            summary.append(CalcSummaryLine(label: label, sign: sv.sign, value: sv.value, emphasis: "normal"))
        }
        subtotal("Subtotal", s.subtotalDisplay)
        if !CalcDecimal.isZero(s.attorneyFee) {
            let noPenalty = hasPenalty && !fee.onPenalty ? ", sem incidência sobre a multa" : ""
            addition(fee.type == "FIXED" ? "Honorários advocatícios (valor fixo)" : "Honorários advocatícios (\(CalcDecimal.formatPct(fee.value))%\(noPenalty))", s.attorneyFee)
            subtotal("Subtotal", s.subtotalAfterFeesDisplay)
        }
        if input.article523 != "NONE" {
            addition("Multa do art. 523, §1º, do CPC (10%)", s.art523Fine)
            if input.article523 == "FINE_AND_FEES" { addition("Honorários do art. 523, §1º, do CPC (10%)", s.art523Fees) }
            subtotal("Subtotal", s.subtotalAfter523Display)
        }
        for c in res.costs {
            addition("\(CalcFormat.date(c.date)) – \(c.description.isEmpty ? "Custa/despesa" : c.description) – valor original \(CalcDecimal.formatBRL(c.value))", c.updatedValue)
        }
        if !res.costs.isEmpty { subtotal("Subtotal de custas e despesas", s.costsTotal) }
        if let ff = s.freeField { addition(ff.description.isEmpty ? "Outros valores" : ff.description, ff.value) }
        summary.append(CalcSummaryLine(label: "TOTAL GERAL", sign: "", value: CalcDecimal.formatBRL(s.grandTotalDisplay), emphasis: "total"))

        // Layout vertical (cartões no iPhone)
        let vertical = res.items.map { it -> CalcVerticalBlock in
            var lines = [
                CalcVerticalBlock.Line(label: "Valor original em \(CalcFormat.date(it.date))", sign: "", value: CalcDecimal.formatBRL(it.value)),
                CalcVerticalBlock.Line(label: "Valor corrigido", sign: "", value: CalcDecimal.formatBRL(it.updatedValue)),
            ]
            if let interestCol {
                let p = period(it.interestFrom, it.interestTo) ?? "não incidem"
                let sv = signed(it.interest)
                lines.append(.init(label: "\(interestCol) – \(p)", sign: sv.sign, value: sv.value))
            }
            if hasPenalty {
                let sv = signed(it.penaltyDisplay)
                lines.append(.init(label: "Multa de \(penaltyPct)%", sign: sv.sign, value: sv.value))
            }
            lines.append(.init(label: "Total da parcela", sign: "", value: CalcDecimal.formatBRL(it.totalDisplay)))
            return CalcVerticalBlock(title: "\(it.isFuture ? "*" : "")\(it.seq)\(it.description.isEmpty ? "" : " – \(it.description)")", lines: lines)
        }

        // Notas e rodapé
        var notes: [String] = []
        if res.items.contains(where: \.isFuture) { notes.append(futureNote) }
        let series = res.seriesCoverage.compactMap { c -> String? in
            guard let covered = c.coveredThrough else { return nil }
            let until = CalcCatalog.isDailySeries(c.code) ? CalcFormat.date(covered) : CalcFormat.month(covered)
            return "\(CalcCatalog.seriesLabel(c.code)) até \(until)"
        }
        let indices = series.isEmpty ? "" : " Índices: \(series.joined(separator: "; "))."
        notes.append("Calculado em \(CalcFormat.dateTimeBR(computedAt)).\(indices)")

        return CalcSheet(title: "PLANILHA DE DÉBITOS JUDICIAIS", description: input.description, headerLines: headerLines, columns: columns,
                         rows: rows, totals: totals, summary: summary, vertical: vertical, notes: notes)
    }
}
