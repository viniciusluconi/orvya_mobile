import Foundation

// RGPS Utilidades que rodam no aparelho (como no web, que roda no navegador): soma de tempo, intervalos (DIAS360),
// conversor especial, prescrição de parcelas sucessivas, Simulador TC e Simulador RMA. Porte de
// `@orvya/shared/calc/rgps/time.ts` e `simulators.ts`, mais os rótulos da Fábrica (`labels.ts`).

// MARK: - Rótulos da Fábrica (contrato 1.5.33)

public struct RgpsOption: Sendable, Hashable, Identifiable {
    public let value: String
    public let label: String
    public var id: String { value }

    public init(_ value: String, _ label: String) {
        self.value = value
        self.label = label
    }
}

public enum RgpsLabels {
    public static let especies: [(code: Int, label: String)] = [
        (21, "Pensão por morte previdenciária"),
        (25, "Auxílio-reclusão"),
        (31, "Auxílio por incapacidade temporária (previdenciário)"),
        (32, "Aposentadoria por incapacidade permanente (previdenciária)"),
        (36, "Auxílio-acidente previdenciário"),
        (41, "Aposentadoria por idade"),
        (42, "Aposentadoria por tempo de contribuição"),
        (46, "Aposentadoria especial"),
        (57, "Aposentadoria por tempo de contribuição do professor"),
        (80, "Salário-maternidade"),
        (87, "Benefício assistencial à pessoa com deficiência (BPC)"),
        (88, "Benefício assistencial à pessoa idosa (BPC)"),
        (91, "Auxílio por incapacidade temporária (acidentário)"),
        (92, "Aposentadoria por incapacidade permanente (acidentária)"),
        (93, "Pensão por morte acidentária"),
        (94, "Auxílio-acidente (acidente do trabalho)"),
        (95, "Auxílio-suplementar (acidente do trabalho)"),
    ]

    public static func especieLabel(_ code: Int?) -> String {
        guard let code else { return "—" }
        if let e = especies.first(where: { $0.code == code }) { return "\(code) — \(e.label)" }
        return String(code)
    }

    public static let tipoSegurado = [RgpsOption("COMUM", "Comum"), RgpsOption("PCD", "Pessoa com deficiência"), RgpsOption("RURICOLA", "Rurícola (trabalhador rural)")]

    public static let formaContagem = [
        RgpsOption("COMUM", "Comum"), RgpsOption("ESPECIAL_25", "Especial 25 anos"), RgpsOption("ESPECIAL_20", "Especial 20 anos"),
        RgpsOption("ESPECIAL_15", "Especial 15 anos"), RgpsOption("RURAL", "Rural"), RgpsOption("MAGISTERIO", "Magistério"),
        RgpsOption("NAO_COMPUTAR", "Não computar"),
    ]

    public static let motivoContagem = [
        RgpsOption("NAO_DEFINIDO", "Não definido"),
        RgpsOption("CONTADO_PELO_INSS", "Contado pelo INSS"),
        RgpsOption("CONFORME_PEDIDO_INICIAL", "Conforme o pedido inicial"),
        RgpsOption("CONFORME_DETERMINACAO_JUDICIAL", "Conforme determinação judicial"),
        RgpsOption("COMPUTADO_NA_SENTENCA", "Computado na sentença"),
        RgpsOption("CONTAGEM_RECIPROCA", "Contagem recíproca"),
    ]

    public static let naturezaVinculo = [
        RgpsOption("EMPREGADO", "Empregado"),
        RgpsOption("EMPREGADO_DOMESTICO", "Empregado doméstico"),
        RgpsOption("CONTRIBUINTE_INDIVIDUAL", "Contribuinte individual"),
        RgpsOption("CONTRIB_INDIVIDUAL_PRESTADOR_SERVICO", "Contribuinte individual prestador de serviço"),
        RgpsOption("TRABALHADOR_AVULSO", "Trabalhador avulso"),
        RgpsOption("SEGURADO_ESPECIAL", "Segurado especial"),
        RgpsOption("SEGURADO_FACULTATIVO", "Facultativo"),
        RgpsOption("LC_123_CONTRIBUINTE_INDIVIDUAL", "Contribuinte individual (LC 123/2006)"),
        RgpsOption("LC_123_FACULTATIVO", "Facultativo (LC 123/2006)"),
        RgpsOption("BENEFICIO_INCAPACIDADE", "Benefício por incapacidade"),
        RgpsOption("AUXILIO_ACIDENTE", "Auxílio-acidente"),
        RgpsOption("SALARIO_MATERNIDADE", "Salário-maternidade"),
        RgpsOption("OUTROS_BENEFICIOS_INSS", "Outros benefícios do INSS"),
        RgpsOption("RECLUSO", "Recluso"),
        RgpsOption("SERVICO_MILITAR", "Serviço militar"),
    ]

    public static let grauDeficiencia = [RgpsOption("SEM_DEFICIENCIA", "Sem deficiência"), RgpsOption("LEVE", "Leve"), RgpsOption("MODERADO", "Moderada"), RgpsOption("GRAVE", "Grave")]
    public static let marcoCarencia = [RgpsOption("IMPLEMENTO_IDADE", "No implemento da idade"), RgpsOption("DER", "Na DER")]
    public static let efeitosExclusao = [
        RgpsOption("APENAS_TEMPO", "Apenas tempo"), RgpsOption("APENAS_CARENCIA", "Apenas carência"), RgpsOption("TEMPO_CARENCIA", "Tempo e carência"),
        RgpsOption("TEMPO_CARENCIA_QUALIDADE_SEGURADO", "Tempo, carência e qualidade de segurado"),
    ]
    public static let efeitosExclusaoEc103 = [
        RgpsOption("APENAS_TEMPO", "Apenas tempo"), RgpsOption("TEMPO_CARENCIA", "Tempo e carência"),
        RgpsOption("TEMPO_CARENCIA_QUALIDADE_SEGURADO", "Tempo, carência e qualidade de segurado"),
    ]
    public static let requisitoB41Pcd = [RgpsOption("INICIO_CONTRIBUICAO_COM_DEFICIENCIA", "Início da contribuição com deficiência"), RgpsOption("INICIO_DEFICIENCIA", "Início da deficiência")]

    public static let marcosTemporais = [
        RgpsOption("NA_DIB", "DIB na DER"),
        RgpsOption("DIREITO_ADQUIRIDO_ANTES_EC_20", "Direito adquirido pelas regras anteriores à EC 20/98"),
        RgpsOption("DIREITO_ADQUIRIDO_ANTES_EC_103", "Direito adquirido pelas regras anteriores à EC 103/2019"),
        RgpsOption("NA_MUDANCA_DAS_REGRAS_PROGRESSIVAS", "Direito adquirido nas alterações das regras progressivas"),
        RgpsOption("NA_LEI_9876", "Mudança no cálculo do salário de benefício (Lei 9.876/99)"),
        RgpsOption("NA_REGRA_DE_PONTOS_PARA_FATOR", "Mudança na regra dos pontos (Lei 8.213/91, art. 29-C, § 2º, I)"),
        RgpsOption("NO_RESTABELECIMENTO_DO_DIVISOR_MINIMO", "Restabelecimento do divisor mínimo (Lei 14.331/2022)"),
        RgpsOption("NA_MUDANCA_DAS_REGRAS_PROGRESSIVAS_SEM_DIVISOR_MINIMO", "Regras progressivas da EC 103/2019 (sem divisor mínimo)"),
    ]

    public static let criterioSalarioMaternidade = [RgpsOption("UM_DOZE_AVOS", "1/12 da soma dos 12 últimos salários"), RgpsOption("MEDIA_SIMPLES_DOZE_ULTIMOS", "Média simples dos 12 últimos salários")]

    public static let encadeamentoCorrecao = [
        RgpsOption("MANUAL_EM_VIGOR_PREVIDENCIARIO", "Manual de Cálculos da Justiça Federal em vigor — previdenciário"),
        RgpsOption("RES_134_PREVIDENCIARIO", "Resolução CJF 134/2010 — previdenciário"),
        RgpsOption("MANUAL_EM_VIGOR_CONDENATORIAS_FAZENDA", "Manual em vigor — condenatórias em geral contra a Fazenda Pública"),
        RgpsOption("CONFIGURADO_MANUALMENTE", "Configurado manualmente"),
    ]
    public static let encadeamentoJuros = [
        RgpsOption("MANUAL_EM_VIGOR_PREVIDENCIARIO", "Manual em vigor — previdenciário"),
        RgpsOption("MANUAL_EM_VIGOR_CONDENATORIAS_FAZENDA", "Manual em vigor — condenatórias contra a Fazenda Pública"),
        RgpsOption("MEIO_E_MANUAL_EM_VIGOR_PREVIDENCIARIO", "0,5% ao mês e, depois, o Manual em vigor"),
        RgpsOption("FIXO_UM", "1% ao mês"),
        RgpsOption("FIXO_MEIO", "0,5% ao mês"),
        RgpsOption("SEM_JUROS", "Sem juros"),
        RgpsOption("CONFIGURADO_MANUALMENTE", "Configurado manualmente"),
    ]
    public static let inicioSelic = [RgpsOption("DEZEMBRO_2021", "Dezembro de 2021 (EC 113/2021)"), RgpsOption("CITACAO", "Na citação"), RgpsOption("NAO_APLICAR", "Não aplicar")]
    public static let terminoSelic = [
        RgpsOption("DATA_ATUALIZACAO", "Até a data de atualização"), RgpsOption("SETEMBRO_2025", "Até setembro de 2025"),
        RgpsOption("OUTUBRO_2025", "Até outubro de 2025"), RgpsOption("NAO_APLICAR", "Não aplicar"),
    ]
    public static let criterioAlcada = [
        RgpsOption("VENCIDAS_MAIS_12_VINCENDAS", "Vencidas mais 12 vincendas"),
        RgpsOption("APENAS_VENCIDAS", "Apenas as vencidas"),
        RgpsOption("VENCIDAS_MAIS_VINCENDAS_APURADAS_ATE_12", "Vencidas mais as vincendas apuradas (até 12)"),
    ]
    public static let baseReajuste = [RgpsOption("BENEFICIO_INDEPENDENTE", "Benefício independente"), RgpsOption("RMI_ORIGINARIO", "RMI do benefício originário"), RgpsOption("SB_ORIGINARIO", "Salário de benefício do originário")]
    public static let criterioAbono = [
        RgpsOption("MANTER_CALCULO_DO_SISTEMA", "Manter o cálculo do sistema"), RgpsOption("EXCLUIR_PRIMEIRO", "Excluir o primeiro"),
        RgpsOption("EXCLUIR_ULTIMO", "Excluir o último"), RgpsOption("EXCLUIR_PRIMEIRO_E_ULTIMO", "Excluir o primeiro e o último"),
    ]
    public static let baseHonorarios = [RgpsOption("NAO_APURAR", "Não apurar"), RgpsOption("VALOR_DA_CONDENACAO", "Valor da condenação"), RgpsOption("VALOR_DA_CAUSA", "Valor da causa"), RgpsOption("VALOR_ARBITRADO", "Valor arbitrado")]

    public static let valorCausaSituacao: [String: String] = [
        "abaixo": "Dentro do limite dos Juizados Especiais Federais",
        "igual": "Igual ao limite dos Juizados Especiais Federais",
        "acima": "Acima do limite dos Juizados Especiais Federais",
        "indisponivel": "Não apurado",
    ]

    public static let decretosTempoEspecial = [
        RgpsOption("decreto-53831-agentes", "Dec. 53.831/1964 — agentes nocivos"),
        RgpsOption("decreto-53831-ocupacoes", "Dec. 53.831/1964 — ocupações"),
        RgpsOption("decreto-83080-agentes", "Dec. 83.080/1979 — agentes nocivos"),
        RgpsOption("decreto-83080-atividades", "Dec. 83.080/1979 — atividades profissionais"),
        RgpsOption("decreto-2172", "Dec. 2.172/1997"),
        RgpsOption("decreto-3048", "Dec. 3.048/1999"),
    ]

    public static func label(_ options: [RgpsOption], _ value: String?) -> String? {
        guard let value else { return nil }
        return options.first { $0.value == value }?.label ?? value
    }
}

// MARK: - Tempo (ano de 360 dias, mês de 30)

public enum RgpsDays360Method: String, Sendable, CaseIterable, Identifiable {
    case us = "US", excel = "EXCEL", european = "EUROPEAN", actual = "ACTUAL"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .us: "360 US/NASD"
        case .excel: "360 Excel"
        case .european: "360 Europeu"
        case .actual: "Dias corridos"
        }
    }
}

public enum RgpsCountKind: String, Sendable, CaseIterable, Identifiable {
    case comum = "COMUM", especial15 = "ESPECIAL_15", especial20 = "ESPECIAL_20", especial25 = "ESPECIAL_25"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .comum: "Comum"
        case .especial15: "Especial 15"
        case .especial20: "Especial 20"
        case .especial25: "Especial 25"
        }
    }
}

public enum RgpsSex: String, Sendable, CaseIterable, Identifiable {
    case male = "M", female = "F"
    public var id: String { rawValue }
    public var label: String { self == .male ? "Masculino" : "Feminino" }
}

public struct RgpsDuration: Sendable, Hashable {
    public let negative: Bool
    public let years: Int
    public let months: Int
    public let days: Int
}

public enum RgpsTime {
    static func isLastOfFebruary(_ y: Int, _ m: Int, _ d: Int) -> Bool { m == 2 && d == CalcDates.daysInMonth(year: y, month: 2) }
    static func isLastOfMonth(_ y: Int, _ m: Int, _ d: Int) -> Bool { d == CalcDates.daysInMonth(year: y, month: m) }

    /// Dias entre duas datas, fim exclusivo, pelo método escolhido (DIAS360 das planilhas ou dias corridos).
    public static func days360(_ start: LocalDate, _ end: LocalDate, method: RgpsDays360Method = .excel) -> Int {
        if method == .actual { return CalcDates.daysBetween(start, end) }
        let y1 = start.year, m1 = start.month
        var d1 = start.day
        var y2 = end.year, m2 = end.month, d2 = end.day
        switch method {
        case .us:
            if isLastOfFebruary(y1, m1, d1) && isLastOfFebruary(y2, m2, d2) { d2 = 30 }
            if isLastOfFebruary(y1, m1, d1) { d1 = 30 }
            if d2 == 31 && d1 >= 30 { d2 = 30 }
            if d1 == 31 { d1 = 30 }
        case .excel:
            if isLastOfMonth(y1, m1, d1) { d1 = 30 }
            if d2 == 31 {
                if d1 < 30 {
                    d2 = 1
                    m2 += 1
                    if m2 > 12 { m2 = 1; y2 += 1 }
                } else {
                    d2 = 30
                }
            }
        default:
            if d1 == 31 { d1 = 30 }
            if d2 == 31 { d2 = 30 }
        }
        return (y2 - y1) * 360 + (m2 - m1) * 30 + (d2 - d1)
    }

    public static func splitDays(_ total: Int) -> RgpsDuration {
        let negative = total < 0
        var rest = Swift.abs(total)
        let years = rest / 360
        rest -= years * 360
        let months = rest / 30
        return RgpsDuration(negative: negative, years: years, months: months, days: rest - months * 30)
    }

    /// "1a 2m 15d"; compacto omite as unidades zeradas à esquerda; completo sempre mostra as três.
    public static func formatDuration(_ total: Int, full: Bool = false) -> String {
        let d = splitDays(total)
        let sign = d.negative ? "-" : ""
        if full || d.years > 0 { return "\(sign)\(d.years)a \(d.months)m \(d.days)d" }
        if d.months > 0 { return "\(sign)\(d.months)m \(d.days)d" }
        return "\(sign)\(d.days)d"
    }

    public static func formatDayCount(_ total: Int) -> String {
        "\(BR.integer(total)) \(Swift.abs(total) == 1 ? "dia" : "dias")"
    }

    /// "dd/mm/aaaa" → data (ou `nil`).
    public static func parseDateBR(_ text: String) -> LocalDate? {
        let t = text.trimmingCharacters(in: .whitespaces)
        let p = t.split(separator: "/")
        guard p.count == 3, p[0].count == 2, p[1].count == 2, p[2].count == 4 else { return nil }
        guard let d = LocalDate(iso: "\(p[2])-\(p[1])-\(p[0])"), (1900...2199).contains(d.year) else { return nil }
        return d
    }

    public static func formatDateBR(_ d: LocalDate) -> String { CalcFormat.date(d) }

    public struct Term: Sendable, Hashable {
        public let sign: Int
        public let text: String
        public let days: Int
    }

    public enum Expression: Sendable, Hashable {
        case ok(days: Int, terms: [Term])
        case failure(String)
    }

    /// Soma de tempo: termos (`3a 5m 3d`) ou intervalos (`01/03/1990 a 01/04/1990`) com `+` e `-`.
    public static func parseExpression(_ input: String) -> Expression {
        let text = input.replacingOccurrences(of: "−", with: "-").replacingOccurrences(of: "–", with: "-").trimmingCharacters(in: .whitespaces)
        if text.isEmpty { return .failure("Digite um tempo, como 3a 5m 3d, ou um intervalo, como 01/03/1990 a 01/04/1990.") }
        // Separa os operadores "+" e "-" (as datas usam "/").
        var parts: [String] = []
        var current = ""
        for ch in text {
            if ch == "+" || ch == "-" {
                parts.append(current)
                parts.append(String(ch))
                current = ""
            } else {
                current.append(ch)
            }
        }
        parts.append(current)
        var terms: [Term] = []
        var sign = 1
        var expectTerm = true
        for raw in parts {
            let part = raw.trimmingCharacters(in: .whitespaces)
            if part.isEmpty { continue }
            if part == "+" || part == "-" {
                if part == "-" { sign = (sign == -1 && expectTerm) ? 1 : -1 }
                expectTerm = true
                continue
            }
            let words = part.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            if words.count == 3, words[1].lowercased() == "a", words[0].contains("/"), words[2].contains("/") {
                guard let start = parseDateBR(words[0]), let end = parseDateBR(words[2]) else { return .failure("Data inválida em \"\(part)\".") }
                terms.append(Term(sign: sign, text: "\(words[0]) a \(words[2])", days: days360(start, end, method: .excel)))
            } else {
                var total = 0
                for unit in words {
                    let lower = unit.lowercased()
                    guard let last = lower.last, "amd".contains(last), let n = Int(lower.dropLast()), lower.count >= 2, lower.count <= 7 else {
                        return .failure("Não entendi \"\(unit)\". Use a para anos, m para meses e d para dias, ou duas datas separadas por a.")
                    }
                    total += last == "a" ? n * 360 : last == "m" ? n * 30 : n
                }
                terms.append(Term(sign: sign, text: formatDuration(total), days: total))
            }
            sign = 1
            expectTerm = false
        }
        if terms.isEmpty || expectTerm { return .failure("A expressão termina com um operador.") }
        return .ok(days: terms.reduce(0) { $0 + $1.sign * $1.days }, terms: terms)
    }

    /// Texto normalizado da expressão para o histórico ("3a 5m 3d + 10a 0m 4d").
    public static func describe(_ terms: [Term]) -> String {
        terms.enumerated().map { i, t in
            i == 0 ? "\(t.sign < 0 ? "-" : "")\(t.text)" : "\(t.sign < 0 ? " - " : " + ")\(t.text)"
        }.joined()
    }

    static func yearsOf(_ kind: RgpsCountKind, _ sex: RgpsSex) -> Int {
        switch kind {
        case .comum: sex == .male ? 35 : 30
        case .especial15: 15
        case .especial20: 20
        case .especial25: 25
        }
    }

    /// Fator com duas casas: tempo exigido no destino ÷ tempo exigido na origem, em centésimos.
    public static func specialFactorCents(_ from: RgpsCountKind, _ to: RgpsCountKind, _ sex: RgpsSex) -> Int {
        let ratio = Double(yearsOf(to, sex)) / Double(yearsOf(from, sex))
        return Int((ratio * 100).rounded())
    }

    public static func factorText(_ cents: Int) -> String { String(format: "%d,%02d", cents / 100, cents % 100) }

    /// Dias convertidos, truncados.
    public static func convertDays(_ days: Int, factorCents: Int) -> Int {
        let product = days * factorCents
        return Int((Double(product) / 100).rounded(.down))
    }

    // MARK: Prescrição

    public enum PrescriptionStatus: String, Sendable {
        case none = "NONE", partial = "PARTIAL", total = "TOTAL"

        public var label: String {
            switch self {
            case .none: "Sem parcelas prescritas"
            case .partial: "Prescrição parcial"
            case .total: "Prescrição total"
            }
        }
    }

    public struct PrescriptionInput: Sendable {
        public var months: Int
        public var firstDue: LocalDate
        public var lastDue: LocalDate
        public var filing: LocalDate
        public var interruption: LocalDate?
        public var interruptionHalf: Bool
        public var suspensionStart: LocalDate?
        public var suspensionEnd: LocalDate?

        public init(months: Int, firstDue: LocalDate, lastDue: LocalDate, filing: LocalDate, interruption: LocalDate? = nil, interruptionHalf: Bool = false,
                    suspensionStart: LocalDate? = nil, suspensionEnd: LocalDate? = nil) {
            self.months = months
            self.firstDue = firstDue
            self.lastDue = lastDue
            self.filing = filing
            self.interruption = interruption
            self.interruptionHalf = interruptionHalf
            self.suspensionStart = suspensionStart
            self.suspensionEnd = suspensionEnd
        }
    }

    public struct PrescriptionResult: Sendable, Hashable {
        public let status: PrescriptionStatus
        public let cutoff: LocalDate
        public let memory: [String]
    }

    /// Corte na dívida: ajuizamento menos a suspensão e, depois, menos o prazo; com marco interruptivo anterior.
    public static func prescription(_ input: PrescriptionInput) -> Result<PrescriptionResult, RgpsToolError> {
        let months = input.months
        guard months >= 1, months <= 600 else { return .failure(RgpsToolError("Informe o prazo em meses (de 1 a 600).")) }
        let firstDue = input.firstDue, lastDue = input.lastDue, filing = input.filing
        if lastDue < firstDue { return .failure(RgpsToolError("A última parcela não pode vencer antes da primeira.")) }
        if lastDue > filing { return .failure(RgpsToolError("A última parcela não pode ser posterior ao ajuizamento.")) }
        var memory = ["Prazo prescricional: \(months) meses. Ajuizamento: \(formatDateBR(filing))."]

        var suspended = 0
        var suspensionNote: String?
        if let start = input.suspensionStart {
            if let end = input.suspensionEnd, end < start { return .failure(RgpsToolError("O fim da suspensão não pode ser anterior ao início.")) }
            if start >= filing { return .failure(RgpsToolError("A suspensão precisa começar antes do ajuizamento.")) }
            let last: LocalDate
            if let end = input.suspensionEnd, end < filing { last = end } else { last = CalcDates.plusDays(filing, -1) }
            for _ in 0..<4 {
                let windowStart = CalcDates.plusMonthsClamped(CalcDates.plusDays(filing, -suspended), -months)
                let from = start > windowStart ? start : windowStart
                let next = from > last ? 0 : CalcDates.daysBetween(from, last) + 1
                if next == suspended { break }
                suspended = next
            }
            let until: String
            if let end = input.suspensionEnd, end < filing { until = formatDateBR(end) } else { until = "o ajuizamento (\(formatDateBR(filing)))" }
            suspensionNote = "Suspensão: \(formatDateBR(start)) até \(until), \(formatDayCount(suspended)), \(suspended > 0 ? "com efeito sobre a dívida" : "sem efeito sobre a dívida")."
        }
        var cutoff = CalcDates.plusMonthsClamped(CalcDates.plusDays(filing, -suspended), -months)

        var interruptionNote: String?
        if let date = input.interruption {
            if date >= filing { return .failure(RgpsToolError("O marco interruptivo precisa ser anterior ao ajuizamento.")) }
            let restart = input.interruptionHalf ? months / 2 : months
            interruptionNote = "Marco interruptivo anterior: \(formatDateBR(date)) — reinício \(input.interruptionHalf ? "pela metade" : "integral") por \(restart) meses."
            let preserved = CalcDates.plusMonthsClamped(date, -months)
            let restartEnds = CalcDates.plusMonthsClamped(date, restart)
            if CalcDates.plusDays(filing, -suspended) <= restartEnds && preserved < cutoff { cutoff = preserved }
        }

        let status: PrescriptionStatus
        if firstDue >= cutoff {
            status = .none
            memory.append("Período não prescrito: \(formatDateBR(firstDue)) a \(formatDateBR(lastDue)).")
        } else if lastDue < cutoff {
            status = .total
            memory.append("Período prescrito: \(formatDateBR(firstDue)) a \(formatDateBR(lastDue)).")
            memory.append("Data de corte na dívida: \(formatDateBR(cutoff)).")
        } else {
            status = .partial
            memory.append("Período prescrito: \(formatDateBR(firstDue)) a \(formatDateBR(CalcDates.plusDays(cutoff, -1))).")
            memory.append("Período não prescrito: \(formatDateBR(cutoff)) a \(formatDateBR(lastDue)).")
            memory.append("Data de corte na dívida: \(formatDateBR(cutoff)).")
        }
        if let interruptionNote { memory.append(interruptionNote) }
        if let suspensionNote { memory.append(suspensionNote) }
        return .success(PrescriptionResult(status: status, cutoff: cutoff, memory: memory))
    }
}

public struct RgpsToolError: Error, Sendable, Hashable {
    public let message: String
    public init(_ message: String) { self.message = message }
}

// MARK: - Simulador TC

public struct RgpsTcPeriod: Sendable, Hashable, Identifiable {
    public var id = UUID()
    public var start: LocalDate?
    public var end: LocalDate?
    public var description: String
    public var kind: RgpsCountKind
    public var countsForGrace: Bool
    public var priority: Bool

    public init(start: LocalDate? = nil, end: LocalDate? = nil, description: String = "", kind: RgpsCountKind = .comum, countsForGrace: Bool = true, priority: Bool = false) {
        self.start = start
        self.end = end
        self.description = description
        self.kind = kind
        self.countsForGrace = countsForGrace
        self.priority = priority
    }
}

public struct RgpsTcRow: Sendable, Hashable {
    public let index: Int
    public let simple: Int
    public let converted: Int
    public let concurrent: Bool
    public let outside: Bool
}

public struct RgpsTcResult: Sendable, Hashable {
    public let simple: Int
    public let converted: Int
    public let grace: Int
    public let age: (years: Int, months: Int, days: Int)
    public let rows: [RgpsTcRow]
    public let notes: [String]
    public let until: LocalDate

    public static func == (a: RgpsTcResult, b: RgpsTcResult) -> Bool {
        a.simple == b.simple && a.converted == b.converted && a.grace == b.grace && a.rows == b.rows && a.until == b.until
            && a.age.years == b.age.years && a.age.months == b.age.months && a.age.days == b.age.days
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(simple)
        hasher.combine(converted)
        hasher.combine(grace)
    }
}

public enum RgpsSimulators {
    /// Conversão de especial em comum vedada para tempo posterior à EC 103/2019.
    public static let specialToCommonUntil = LocalDate(year: 2019, month: 11, day: 13)
    /// Conversão de comum em especial vedada desde a Lei 9.032/1995.
    public static let commonToSpecialUntil = LocalDate(year: 1995, month: 4, day: 28)

    static func factorAt(_ kind: RgpsCountKind, _ target: RgpsCountKind, _ sex: RgpsSex, _ segmentEnd: LocalDate) -> Int {
        if kind == target { return 100 }
        if target == .comum { return segmentEnd <= specialToCommonUntil ? RgpsTime.specialFactorCents(kind, target, sex) : 100 }
        if kind == .comum { return segmentEnd <= commonToSpecialUntil ? RgpsTime.specialFactorCents(kind, target, sex) : 0 }
        return RgpsTime.specialFactorCents(kind, target, sex)
    }

    /// Idade civil (anos, meses e dias completos).
    public static func ageAt(_ birth: LocalDate, _ at: LocalDate) -> (years: Int, months: Int, days: Int) {
        var years = at.year - birth.year
        var months = at.month - birth.month
        var days = at.day - birth.day
        if days < 0 {
            months -= 1
            let prevMonth = at.month == 1 ? 12 : at.month - 1
            let prevYear = at.month == 1 ? at.year - 1 : at.year
            days += CalcDates.daysInMonth(year: prevYear, month: prevMonth)
        }
        if months < 0 {
            years -= 1
            months += 12
        }
        return (years, months, days)
    }

    /// Contagem rápida de tempo e carência (Simulador TC).
    public static func simulateTc(sex: RgpsSex, birth: LocalDate, target: RgpsCountKind, until limit: LocalDate?, periods: [RgpsTcPeriod], today: LocalDate) -> Result<RgpsTcResult, RgpsToolError> {
        let until = limit ?? today
        if periods.isEmpty { return .failure(RgpsToolError("Informe ao menos um período.")) }
        struct P { let index: Int; let start: LocalDate; let end: LocalDate; let kind: RgpsCountKind; let grace: Bool; let priority: Bool; let outside: Bool }
        var clipped: [P] = []
        for (i, p) in periods.enumerated() {
            guard let s = p.start, let e = p.end else { return .failure(RgpsToolError("Período \(i + 1): informe o início e o término.")) }
            if e < s { return .failure(RgpsToolError("Período \(i + 1): o término é anterior ao início.")) }
            clipped.append(P(index: i, start: s, end: e > until ? until : e, kind: p.kind, grace: p.countsForGrace, priority: p.priority, outside: s > until))
        }
        let live = clipped.filter { !$0.outside }
        var marks: Set<LocalDate> = [CalcDates.plusDays(specialToCommonUntil, 1), CalcDates.plusDays(commonToSpecialUntil, 1)]
        for p in live {
            marks.insert(p.start)
            marks.insert(CalcDates.plusDays(p.end, 1))
        }
        let bounds = marks.sorted()
        var convertedBy: [Int: Int] = [:]
        var concurrent = Set<Int>()
        var simple = 0
        var converted = 0
        if bounds.count > 1 {
            for i in 0..<(bounds.count - 1) {
                let a = bounds[i], b = bounds[i + 1]
                let covering = live.filter { $0.start <= a && CalcDates.plusDays($0.end, 1) >= b }
                if covering.isEmpty { continue }
                if covering.count > 1 { covering.forEach { concurrent.insert($0.index) } }
                let segmentEnd = CalcDates.plusDays(b, -1)
                let winner = covering.sorted { x, y in
                    if x.priority != y.priority { return x.priority }
                    let fx = factorAt(x.kind, target, sex, segmentEnd), fy = factorAt(y.kind, target, sex, segmentEnd)
                    if fx != fy { return fx > fy }
                    return x.index < y.index
                }[0]
                let length = RgpsTime.days360(a, b, method: .excel)
                let value = RgpsTime.convertDays(length, factorCents: factorAt(winner.kind, target, sex, segmentEnd))
                simple += length
                converted += value
                convertedBy[winner.index, default: 0] += value
            }
        }
        var monthsSet = Set<Int>()
        for p in live where p.grace {
            let a = CalcDates.comp(p.start), b = CalcDates.comp(p.end)
            if a <= b { for c in a...b { monthsSet.insert(c) } }
        }
        let rows = clipped.map { p in
            RgpsTcRow(index: p.index, simple: p.outside ? 0 : RgpsTime.days360(p.start, CalcDates.plusDays(p.end, 1), method: .excel),
                      converted: convertedBy[p.index] ?? 0, concurrent: concurrent.contains(p.index), outside: p.outside)
        }
        var notes = ["Simulação aproximada: não analisa salários, recolhimentos abaixo do mínimo, prazos de recolhimento nem o direito ao benefício."]
        if target == .comum && live.contains(where: { $0.kind != .comum && $0.end > specialToCommonUntil }) {
            notes.append("Tempo especial depois de 13/11/2019 entra como comum (EC 103/2019, art. 25, § 2º).")
        }
        if target != .comum && live.contains(where: { $0.kind == .comum && $0.end > commonToSpecialUntil }) {
            notes.append("Tempo comum depois de 28/04/1995 não entra na contagem especial (Lei 9.032/1995).")
        }
        if !concurrent.isEmpty { notes.append("Períodos concomitantes contados uma vez só, com o prioritário ou o de maior fator.") }
        return .success(RgpsTcResult(simple: simple, converted: converted, grace: monthsSet.count, age: ageAt(birth, until), rows: rows, notes: notes, until: until))
    }

    // MARK: Simulador RMA

    public struct ReadjustmentRow: Sendable, Hashable {
        public let competencia: String
        public let integral: Double?
        public let proporcional: Double?
        public let fonte: String?

        public init?(_ v: JSONValue) {
            guard let c = v["competencia"]?.stringValue else { return nil }
            competencia = String(c.prefix(7))
            integral = v["integral"]?.doubleValue
            proporcional = v["proporcional"]?.doubleValue
            fonte = v["fonte"]?.stringValue
        }

        public init(competencia: String, integral: Double?, proporcional: Double?, fonte: String? = nil) {
            self.competencia = competencia
            self.integral = integral
            self.proporcional = proporcional
            self.fonte = fonte
        }
    }

    public struct LimitRow: Sendable, Hashable {
        public let competencia: String
        public let salarioMinimo: Double
        public let maiorTetoBeneficio: Double

        public init?(_ v: JSONValue) {
            guard let c = v["competencia"]?.stringValue, let min = v["salarioMinimo"]?.doubleValue, let teto = v["maiorTetoBeneficio"]?.doubleValue else { return nil }
            competencia = String(c.prefix(7))
            salarioMinimo = min
            maiorTetoBeneficio = teto
        }

        public init(competencia: String, salarioMinimo: Double, maiorTetoBeneficio: Double) {
            self.competencia = competencia
            self.salarioMinimo = salarioMinimo
            self.maiorTetoBeneficio = maiorTetoBeneficio
        }
    }

    public struct RmaRow: Sendable, Hashable {
        public let competencia: String
        /// Percentual aplicado ("5,4321").
        public let rate: String
        public let before: Decimal
        public let after: Decimal
        public let note: String?
        public let source: String?
    }

    public struct RmaResult: Sendable, Hashable {
        public let rows: [RmaRow]
        public let rma: Decimal
        public let until: String
    }

    static func money(_ v: Decimal) -> Decimal {
        var value = v
        var out = Decimal()
        NSDecimalRound(&out, &value, 2, .plain)
        return out
    }

    static func dec(_ d: Double) -> Decimal { Decimal(string: CalcDecimal.fromDouble(d), locale: Locale(identifier: "en_US_POSIX")) ?? Decimal(d) }

    /// Evolução da renda pelos reajustes anuais, com piso e teto (Simulador RMA).
    public static func projectRma(dib: LocalDate, rmi: String, until rawUntil: String, floor: Bool, ceiling: Bool,
                                  readjustments: [ReadjustmentRow], limits: [LimitRow]) -> Result<RmaResult, RgpsToolError> {
        if dib < LocalDate(year: 1994, month: 7, day: 1) {
            return .failure(RgpsToolError("O simulador vale para DIB a partir de 01/07/1994 (Plano Real). Use RGPS Atrasados para benefícios anteriores."))
        }
        guard let start = Decimal(string: rmi, locale: Locale(identifier: "en_US_POSIX")), start > 0 else {
            return .failure(RgpsToolError("Informe a renda mensal inicial."))
        }
        var value = start
        let dibYm = String(dib.iso.prefix(7))
        let validUntil = rawUntil.count == 7 && rawUntil.dropFirst(4).first == "-" && Int(rawUntil.prefix(4)) != nil && Int(rawUntil.suffix(2)) != nil
        let until = validUntil ? rawUntil : CalcDates.compToYm(CalcDates.comp(dib) + 600)
        if until < dibYm { return .failure(RgpsToolError("O limite da projeção é anterior à DIB.")) }
        let byYm = Dictionary(readjustments.map { ($0.competencia, $0) }, uniquingKeysWith: { a, _ in a })
        let sortedLimits = limits.sorted { $0.competencia < $1.competencia }
        func limitAt(_ ym: String) -> LimitRow? { sortedLimits.last { $0.competencia <= ym } }
        var rows: [RmaRow] = []
        var first = true
        let applicable = readjustments.filter { $0.integral != nil && $0.competencia > dibYm && $0.competencia <= until }.sorted { $0.competencia < $1.competencia }
        for r in applicable {
            let proportional = first ? byYm[dibYm]?.proporcional : nil
            let rate = dec(proportional ?? r.integral ?? 0)
            let before = value
            var after = money(before * (rate + 1))
            var note: String? = first && proportional != nil ? "Proporcional à DIB em \(CalcFormat.month(dibYm))" : nil
            if let limit = limitAt(r.competencia) {
                if floor && after < dec(limit.salarioMinimo) {
                    after = money(dec(limit.salarioMinimo))
                    note = [note, "elevada ao salário mínimo"].compactMap { $0 }.joined(separator: "; ")
                }
                if ceiling && after > dec(limit.maiorTetoBeneficio) {
                    after = money(dec(limit.maiorTetoBeneficio))
                    note = [note, "limitada ao teto"].compactMap { $0 }.joined(separator: "; ")
                }
            }
            var pct = rate * 100
            var rounded = Decimal()
            NSDecimalRound(&rounded, &pct, 4, .plain)
            let rateText = NSDecimalNumber(decimal: rounded).stringValue.replacingOccurrences(of: ".", with: ",")
            rows.append(RmaRow(competencia: r.competencia, rate: rateText, before: before, after: after, note: note, source: r.fonte))
            value = after
            first = false
        }
        return .success(RmaResult(rows: rows, rma: value, until: until))
    }
}

// MARK: - Extrator de padrões

public enum RgpsPatterns {
    public static let all: [(key: String, label: String, regex: String)] = [
        ("nb", "Número de benefício (NB)", #"\b\d{3}\.?\d{3}\.?\d{3}-?\d\b"#),
        ("cpf", "CPF", #"\b\d{3}\.\d{3}\.\d{3}-\d{2}\b"#),
        ("cnpj", "CNPJ", #"\b\d{2}\.\d{3}\.\d{3}/\d{4}-\d{2}\b"#),
        ("nit", "NIT/PIS/PASEP", #"\b\d{3}\.\d{5}\.\d{2}-\d\b"#),
        ("cnj", "Número do processo (CNJ)", #"\b\d{7}-\d{2}\.\d{4}\.\d\.\d{2}\.\d{4}\b"#),
        ("data", "Datas (dd/mm/aaaa)", #"\b(?:0[1-9]|[12]\d|3[01])/(?:0[1-9]|1[0-2])/\d{4}\b"#),
        ("competencia", "Competências (mm/aaaa)", #"(?<![\d/])(?:0[1-9]|1[0-2])/\d{4}\b"#),
        ("valor", "Valores (R$ 1.234,56)", #"(?:R\$\s?)?\b\d{1,3}(?:\.\d{3})*,\d{2}\b"#),
    ]

    /// Ocorrências do padrão no texto (até 5.000); `nil` quando a expressão personalizada é inválida.
    public static func matches(pattern: String, in text: String, unique: Bool) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = text as NSString
        var found: [String] = []
        for m in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let s = ns.substring(with: m.range)
            if !s.isEmpty { found.append(s) }
            if found.count >= 5000 { break }
        }
        if unique {
            var seen = Set<String>()
            return found.filter { seen.insert($0).inserted }
        }
        return found
    }
}

// MARK: - Salários de contribuição (texto colado)

public enum RgpsSalaries {
    /// Lê "01/2020 2.500,00" ou "2020-01;2500.00", uma competência por linha.
    public static func parse(_ text: String) -> (salaries: [JSONValue], errors: [String]) {
        var salaries: [JSONValue] = []
        var errors: [String] = []
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let pattern = #"^(?:(\d{2})/(\d{4})|(\d{4})-(\d{2}))[\s;,\t]+(?:R\$\s*)?([\d.]+(?:,\d{1,2})?|\d+(?:\.\d{1,2})?)$"#
        let regex = try? NSRegularExpression(pattern: pattern)
        for (i, line) in lines.enumerated() {
            let ns = line as NSString
            guard let m = regex?.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else {
                errors.append("Linha \(i + 1): use \"MM/AAAA valor\".")
                continue
            }
            func group(_ n: Int) -> String? {
                let r = m.range(at: n)
                return r.location == NSNotFound ? nil : ns.substring(with: r)
            }
            let competencia: String
            if let mm = group(1), let yyyy = group(2) { competencia = "\(yyyy)-\(mm)" } else { competencia = "\(group(3) ?? "")-\(group(4) ?? "")" }
            let raw = group(5) ?? ""
            let normalized = raw.contains(",") ? raw.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".") : raw
            let month = Int(competencia.suffix(2)) ?? 0
            guard (1...12).contains(month), let valor = Double(normalized) else {
                errors.append("Linha \(i + 1): competência ou valor inválido.")
                continue
            }
            salaries.append(.object(["competencia": .string(competencia), "valor": .number(valor), "origem": .string("USUARIO")]))
        }
        return (salaries, errors)
    }

    /// Texto editável a partir dos salários do período ("01/2020 2.500,00").
    public static func text(_ salaries: [JSONValue]) -> String {
        salaries.compactMap { s -> String? in
            guard let c = s["competencia"]?.stringValue else { return nil }
            let p = c.split(separator: "-")
            let comp = p.count >= 2 ? "\(p[1])/\(p[0])" : c
            let valor = s["valor"]?.doubleValue ?? 0
            return "\(comp) \(CalcDecimal.formatMoney(CalcDecimal.fromDouble(valor)))"
        }.joined(separator: "\n")
    }
}
