import Foundation

// Cálculos do escritório: atualização judicial (motor próprio, `/calculations`) e RGPS pela Fábrica de Cálculos
// (`/rgps-calculations`, `/rgps/...`), mais a biblioteca "Meus cálculos" (`/saved-calculations`).
// Números do motor sempre como texto decimal com ponto ("1234.56"): o servidor recusa número JSON.

// MARK: - Apoio

/// Lê um inteiro que pode chegar como número JSON inteiro, decimal ou texto.
extension KeyedDecodingContainer {
    func calcInt(_ key: Key) throws -> Int {
        if let i = try? decode(Int.self, forKey: key) { return i }
        if let d = try? decode(Double.self, forKey: key) { return Int(d) }
        if let s = try? decode(String.self, forKey: key), let d = Double(s) { return Int(d) }
        return 0
    }

    func calcIntIfPresent(_ key: Key) -> Int? {
        if let i = try? decode(Int.self, forKey: key) { return i }
        if let d = try? decode(Double.self, forKey: key) { return Int(d) }
        if let s = try? decode(String.self, forKey: key), let d = Double(s) { return Int(d) }
        return nil
    }

    /// Texto decimal que pode chegar como número (PHP às vezes serializa `numeric` como número).
    func calcDecimalIfPresent(_ key: Key) -> String? {
        if let s = try? decode(String.self, forKey: key) { return s }
        if let d = try? decode(Double.self, forKey: key) { return CalcDecimal.fromDouble(d) }
        return nil
    }
}

/// Processo vinculado (`{id, title}`).
public struct CalcMatterRef: Codable, Sendable, Hashable {
    public let id: String
    public let title: String

    public init(id: String, title: String) {
        self.id = id
        self.title = title
    }
}

/// Pessoa vinculada (`{id, name}`).
public struct CalcContactRef: Codable, Sendable, Hashable {
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

/// Página por deslocamento (`{items, total, offset, limit}`), usada pelas listas de cálculos.
public struct CalcOffsetPage<T: Decodable & Sendable>: Decodable, Sendable {
    public let items: [T]
    public let total: Int
    public let offset: Int
    public let limit: Int

    public var hasMore: Bool { offset + items.count < total }
    public var nextOffset: Int { offset + items.count }
}

public struct CalcCreated: Decodable, Sendable, Hashable {
    public let id: String
}

public struct CalcDocumentCreated: Decodable, Sendable, Hashable {
    public let documentId: String
}

// MARK: - Atualização judicial: catálogo

public enum CalcCatalog {
    /// Índices na ordem do seletor (`INDEX_CODES`).
    public static let indexCodes = ["IPCA", "IPCA_15", "IPCA_E", "INPC", "IGP_M", "IGP_DI", "IPA_DI", "IPC_DI", "IPC_FIPE", "IPC_IBGE", "CDI_MENSAL", "CDI_DIARIO", "NONE"]

    public static let indexLabels: [String: String] = [
        "IPCA": "IPCA (IBGE)",
        "IPCA_15": "IPCA-15 (IBGE)",
        "IPCA_E": "IPCA-E (IBGE)",
        "INPC": "INPC (IBGE)",
        "IGP_M": "IGP-M (FGV)",
        "IGP_DI": "IGP-DI (FGV)",
        "IPA_DI": "IPA-DI (FGV)",
        "IPC_DI": "IPC-DI / IPC-Brasil (FGV)",
        "IPC_FIPE": "IPC-FIPE (FIPE)",
        "IPC_IBGE": "IPC-IBGE (extinto)",
        "CDI_MENSAL": "CDI mensal (% a.m.)",
        "CDI_DIARIO": "CDI diário (% a.d.)",
        "NONE": "Sem correção",
    ]

    public static let rateLabels: [String: String] = [
        "TAXA_LEGAL": "Taxa Legal",
        "SELIC_DIARIA": "SELIC diária",
        "SELIC_META": "meta SELIC",
        "POUPANCA": "juros da poupança",
        "JUROS_6_12": "juros de 6% e 12% a.a.",
    ]

    /// Modalidades de juros na ordem do formulário web.
    public static let interestKinds: [(value: String, label: String)] = [
        ("NONE", "Sem juros"),
        ("COUNTING", "Taxa personalizada"),
        ("LEGAL_RATE_TEMA1368", "Taxa Legal — Tema 1368"),
        ("LEGAL_RATE_12_6", "6% / 12% / Taxa Legal"),
        ("SAVINGS", "Poupança"),
        ("SELIC_DAILY", "SELIC diária"),
    ]

    public static let periods: [(value: String, label: String)] = [("DAY", "Dia"), ("MONTH", "Mês"), ("YEAR", "Ano")]
    public static let feeTypes: [(value: String, label: String)] = [("PERCENT", "Percentual"), ("FIXED", "Valor fixo")]
    public static let article523: [(value: String, label: String)] = [
        ("NONE", "Não aplicar"), ("FINE", "Multa de 10%"), ("FINE_AND_FEES", "Multa e honorários de 10%"),
    ]
    public static let itemKinds: [(value: String, label: String)] = [("DEBIT", "Débito / pagamento"), ("COST", "Custas")]

    public static let statusLabels: [String: String] = [
        "DRAFT": "Rascunho",
        "COMPUTED": "Calculado",
        "STALE": "Índices revisados — recalcule",
    ]

    /// Limite de parcelas aceito pelo motor.
    public static let maxItems = 480
    public static let defaultCutover12 = LocalDate(year: 2003, month: 2, day: 12)
    public static let defaultLegalRateStart = LocalDate(year: 2024, month: 8, day: 30)

    public static func indexLabel(_ code: String) -> String { indexLabels[code] ?? code }

    public static func seriesLabel(_ code: String) -> String {
        if code == "TAXA_LEGAL" || code == "SELIC_DIARIA" || code == "SELIC_META" { return rateLabels[code] ?? code }
        return indexLabel(code)
    }

    public static func isDailySeries(_ code: String) -> Bool {
        code == "CDI_DIARIO" || code == "SELIC_DIARIA" || code == "SELIC_META"
    }
}

// MARK: - Atualização judicial: entrada

/// Regra de juros (união por `kind`), com só os campos de cada modalidade no envio.
public struct CalcInterestRule: Codable, Sendable, Hashable {
    public var kind: String
    public var ratePct: String?
    public var period: String?
    public var compound: Bool?
    public var proRata: Bool?
    public var cutover12Date: LocalDate?
    public var legalRateStartDate: LocalDate?

    public init(kind: String, ratePct: String? = nil, period: String? = nil, compound: Bool? = nil, proRata: Bool? = nil,
                cutover12Date: LocalDate? = nil, legalRateStartDate: LocalDate? = nil) {
        self.kind = kind
        self.ratePct = ratePct
        self.period = period
        self.compound = compound
        self.proRata = proRata
        self.cutover12Date = cutover12Date
        self.legalRateStartDate = legalRateStartDate
    }

    /// Padrões ao trocar a modalidade, como `switchInterest` do web.
    public static func switching(to kind: String) -> CalcInterestRule {
        switch kind {
        case "COUNTING": CalcInterestRule(kind: kind, ratePct: "1", period: "MONTH", compound: false, proRata: true)
        case "LEGAL_RATE_12_6": CalcInterestRule(kind: kind, cutover12Date: CalcCatalog.defaultCutover12, legalRateStartDate: CalcCatalog.defaultLegalRateStart)
        default: CalcInterestRule(kind: kind)
        }
    }

    enum CodingKeys: String, CodingKey { case kind, ratePct, period, compound, proRata, cutover12Date, legalRateStartDate }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = (try? c.decode(String.self, forKey: .kind)) ?? "NONE"
        ratePct = c.calcDecimalIfPresent(.ratePct)
        period = try? c.decodeIfPresent(String.self, forKey: .period)
        compound = try? c.decodeIfPresent(Bool.self, forKey: .compound)
        proRata = try? c.decodeIfPresent(Bool.self, forKey: .proRata)
        cutover12Date = try? c.decodeIfPresent(LocalDate.self, forKey: .cutover12Date)
        legalRateStartDate = try? c.decodeIfPresent(LocalDate.self, forKey: .legalRateStartDate)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(kind, forKey: .kind)
        switch kind {
        case "COUNTING":
            try c.encode(ratePct ?? "", forKey: .ratePct)
            try c.encode(period ?? "MONTH", forKey: .period)
            try c.encode(compound ?? false, forKey: .compound)
            try c.encode(proRata ?? false, forKey: .proRata)
        case "LEGAL_RATE_12_6":
            try c.encodeIfPresent(cutover12Date, forKey: .cutover12Date)
            try c.encodeIfPresent(legalRateStartDate, forKey: .legalRateStartDate)
        default:
            break
        }
    }
}

public struct CalcPenalty: Codable, Sendable, Hashable {
    public var percent: String
    public var onInterest: Bool
    public var onFutureInstallments: Bool

    public init(percent: String = "0", onInterest: Bool = false, onFutureInstallments: Bool = false) {
        self.percent = percent
        self.onInterest = onInterest
        self.onFutureInstallments = onFutureInstallments
    }

    enum CodingKeys: String, CodingKey { case percent, onInterest, onFutureInstallments }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        percent = c.calcDecimalIfPresent(.percent) ?? "0"
        onInterest = (try? c.decode(Bool.self, forKey: .onInterest)) ?? false
        onFutureInstallments = (try? c.decode(Bool.self, forKey: .onFutureInstallments)) ?? false
    }
}

public struct CalcAttorneyFee: Codable, Sendable, Hashable {
    public var type: String
    public var value: String
    public var onPenalty: Bool

    public init(type: String = "PERCENT", value: String = "0", onPenalty: Bool = true) {
        self.type = type
        self.value = value
        self.onPenalty = onPenalty
    }

    enum CodingKeys: String, CodingKey { case type, value, onPenalty }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        type = (try? c.decode(String.self, forKey: .type)) ?? "PERCENT"
        value = c.calcDecimalIfPresent(.value) ?? "0"
        onPenalty = (try? c.decode(Bool.self, forKey: .onPenalty)) ?? true
    }
}

public struct CalcFreeField: Codable, Sendable, Hashable {
    public var description: String
    public var value: String

    public init(description: String, value: String) {
        self.description = description
        self.value = value
    }

    enum CodingKeys: String, CodingKey { case description, value }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        description = (try? c.decode(String.self, forKey: .description)) ?? ""
        value = c.calcDecimalIfPresent(.value) ?? "0"
    }
}

/// Parcela da grade (data nula = linha ignorada; valor negativo = pagamento ou abatimento).
public struct CalcItemInput: Codable, Sendable, Hashable, Identifiable {
    /// Identidade local da linha na interface (não vai para a API).
    public var id = UUID()
    public var seq: Int
    public var date: LocalDate?
    public var value: String?
    public var interestFrom: LocalDate?
    public var description: String
    public var kind: String

    public init(seq: Int = 1, date: LocalDate? = nil, value: String? = nil, interestFrom: LocalDate? = nil, description: String = "", kind: String = "DEBIT") {
        self.seq = seq
        self.date = date
        self.value = value
        self.interestFrom = interestFrom
        self.description = description
        self.kind = kind
    }

    enum CodingKeys: String, CodingKey { case seq, date, value, interestFrom, description, kind }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        seq = c.calcIntIfPresent(.seq) ?? 1
        date = try? c.decodeIfPresent(LocalDate.self, forKey: .date)
        value = c.calcDecimalIfPresent(.value)
        interestFrom = try? c.decodeIfPresent(LocalDate.self, forKey: .interestFrom)
        description = (try? c.decode(String.self, forKey: .description)) ?? ""
        kind = (try? c.decode(String.self, forKey: .kind)) ?? "DEBIT"
    }

    /// Nulos explícitos, como o web envia.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(seq, forKey: .seq)
        if let date { try c.encode(date, forKey: .date) } else { try c.encodeNil(forKey: .date) }
        if let value, !value.isEmpty { try c.encode(value, forKey: .value) } else { try c.encodeNil(forKey: .value) }
        if let interestFrom { try c.encode(interestFrom, forKey: .interestFrom) } else { try c.encodeNil(forKey: .interestFrom) }
        try c.encode(description, forKey: .description)
        try c.encode(kind, forKey: .kind)
    }

    public static func == (a: CalcItemInput, b: CalcItemInput) -> Bool {
        a.seq == b.seq && a.date == b.date && a.value == b.value && a.interestFrom == b.interestFrom && a.description == b.description && a.kind == b.kind
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(seq)
        hasher.combine(date)
        hasher.combine(value)
        hasher.combine(description)
    }
}

/// Entrada do cálculo de débitos (`CalculationInput`).
public struct CalcInput: Codable, Sendable, Hashable {
    public var description: String
    public var updateDate: LocalDate
    public var index: String
    public var deflate: Bool
    public var interest: CalcInterestRule
    public var penalty: CalcPenalty
    public var attorneyFee: CalcAttorneyFee
    public var article523: String
    public var freeField: CalcFreeField?
    public var items: [CalcItemInput]

    public init(description: String, updateDate: LocalDate, index: String, deflate: Bool, interest: CalcInterestRule, penalty: CalcPenalty,
                attorneyFee: CalcAttorneyFee, article523: String, freeField: CalcFreeField?, items: [CalcItemInput]) {
        self.description = description
        self.updateDate = updateDate
        self.index = index
        self.deflate = deflate
        self.interest = interest
        self.penalty = penalty
        self.attorneyFee = attorneyFee
        self.article523 = article523
        self.freeField = freeField
        self.items = items
    }

    /// Estado inicial do formulário (`defaultInput`): IPCA-15, Taxa Legal do Tema 1368 e uma parcela vazia.
    public static func defaults(today: LocalDate) -> CalcInput {
        CalcInput(description: "", updateDate: today, index: "IPCA_15", deflate: false, interest: CalcInterestRule(kind: "LEGAL_RATE_TEMA1368"),
                  penalty: CalcPenalty(), attorneyFee: CalcAttorneyFee(), article523: "NONE", freeField: nil, items: [CalcItemInput()])
    }

    enum CodingKeys: String, CodingKey { case description, updateDate, index, deflate, interest, penalty, attorneyFee, article523, freeField, items }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        description = (try? c.decode(String.self, forKey: .description)) ?? ""
        updateDate = try c.decode(LocalDate.self, forKey: .updateDate)
        index = (try? c.decode(String.self, forKey: .index)) ?? "NONE"
        deflate = (try? c.decode(Bool.self, forKey: .deflate)) ?? false
        interest = (try? c.decode(CalcInterestRule.self, forKey: .interest)) ?? CalcInterestRule(kind: "NONE")
        penalty = (try? c.decode(CalcPenalty.self, forKey: .penalty)) ?? CalcPenalty()
        attorneyFee = (try? c.decode(CalcAttorneyFee.self, forKey: .attorneyFee)) ?? CalcAttorneyFee()
        article523 = (try? c.decode(String.self, forKey: .article523)) ?? "NONE"
        freeField = try? c.decodeIfPresent(CalcFreeField.self, forKey: .freeField)
        items = (try? c.decode([CalcItemInput].self, forKey: .items)) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(description, forKey: .description)
        try c.encode(updateDate, forKey: .updateDate)
        try c.encode(index, forKey: .index)
        try c.encode(deflate, forKey: .deflate)
        try c.encode(interest, forKey: .interest)
        try c.encode(penalty, forKey: .penalty)
        try c.encode(attorneyFee, forKey: .attorneyFee)
        try c.encode(article523, forKey: .article523)
        if let freeField { try c.encode(freeField, forKey: .freeField) } else { try c.encodeNil(forKey: .freeField) }
        // A posição na grade define a parcela (o validador renumera do mesmo jeito).
        let numbered = items.enumerated().map { i, item -> CalcItemInput in
            var copy = item
            copy.seq = i + 1
            return copy
        }
        try c.encode(numbered, forKey: .items)
    }

    /// Gera `count` parcelas mensais a partir da primeira (mesmo valor, descrição e tipo), como "Gerar parcelas mensais".
    public func generatingMonthlyItems(count: Int) -> CalcInput {
        guard let first = items.first, let start = first.date, count >= 1, count <= CalcCatalog.maxItems else { return self }
        var copy = self
        copy.items = (0..<count).map { i in
            var item = first
            item.id = UUID()
            item.seq = i + 1
            item.date = CalcDates.plusMonthsClamped(start, i)
            return item
        }
        return copy
    }
}

/// Envelope de criação/edição (`{input, matterId, contactId, expectedUpdatedAt}`).
public struct CalcEnvelope: Encodable, Sendable {
    public var input: CalcInput
    public var matterId: String?
    public var contactId: String?
    public var expectedUpdatedAt: String?

    public init(input: CalcInput, matterId: String?, contactId: String?, expectedUpdatedAt: String? = nil) {
        self.input = input
        self.matterId = matterId
        self.contactId = contactId
        self.expectedUpdatedAt = expectedUpdatedAt
    }

    enum CodingKeys: String, CodingKey { case input, matterId, contactId, expectedUpdatedAt }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(input, forKey: .input)
        if let matterId { try c.encode(matterId, forKey: .matterId) } else { try c.encodeNil(forKey: .matterId) }
        if let contactId { try c.encode(contactId, forKey: .contactId) } else { try c.encodeNil(forKey: .contactId) }
        try c.encodeIfPresent(expectedUpdatedAt, forKey: .expectedUpdatedAt)
    }
}

// MARK: - Atualização judicial: respostas

/// Linha da lista `GET /calculations`.
public struct CalcListItem: Decodable, Sendable, Hashable, Identifiable {
    public let id: String
    public let description: String
    public let updateDate: LocalDate?
    public let status: String
    public let createdById: String?
    public let updatedAt: Date?
    public let matter: CalcMatterRef?
    public let contact: CalcContactRef?
    public let grandTotalDisplay: String?
    public let canManage: Bool

    public var title: String { description.isEmpty ? "Cálculo sem descrição" : description }
    public var statusLabel: String { CalcCatalog.statusLabels[status] ?? status }
    public var links: String { [matter?.title, contact?.name].compactMap { $0 }.joined(separator: " · ") }

    enum CodingKeys: String, CodingKey { case id, description, updateDate, status, createdById, updatedAt, matter, contact, grandTotalDisplay, canManage }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        description = (try? c.decodeIfPresent(String.self, forKey: .description)) ?? ""
        updateDate = try? c.decodeIfPresent(LocalDate.self, forKey: .updateDate)
        status = (try? c.decode(String.self, forKey: .status)) ?? "DRAFT"
        createdById = try? c.decodeIfPresent(String.self, forKey: .createdById)
        updatedAt = try? c.decodeIfPresent(Date.self, forKey: .updatedAt)
        matter = try? c.decodeIfPresent(CalcMatterRef.self, forKey: .matter)
        contact = try? c.decodeIfPresent(CalcContactRef.self, forKey: .contact)
        grandTotalDisplay = c.calcDecimalIfPresent(.grandTotalDisplay)
        canManage = (try? c.decode(Bool.self, forKey: .canManage)) ?? false
    }
}

/// Índice com a cobertura da série (`GET /calculations/indices`).
public struct CalcIndexInfo: Decodable, Sendable, Hashable, Identifiable {
    public let code: String
    public let label: String?
    public let firstDate: LocalDate?
    public let coveredThrough: LocalDate?
    public let available: Bool?
    public let unavailableReason: String?
    public var id: String { code }
}

public struct CalcIndexList: Decodable, Sendable {
    public let items: [CalcIndexInfo]
}

public struct CalcSeriesCoverage: Decodable, Sendable, Hashable {
    public let code: String
    public let firstDate: LocalDate?
    public let coveredThrough: LocalDate?
}

/// Parcela de débito ou pagamento no resultado.
public struct CalcItemResult: Decodable, Sendable, Hashable {
    public let seq: Int
    public let date: LocalDate
    public let description: String
    public let value: String
    public let isPayment: Bool
    public let isFuture: Bool
    public let correctionFactor: String
    public let updatedValue: String
    public let competenceFrom: String?
    public let competenceTo: String?
    public let interestFrom: LocalDate?
    public let interestTo: LocalDate?
    public let interestDays: Int
    public let interestMonths: Int
    public let interestFactor: String
    public let interest: String
    public let penalty: String
    public let penaltyDisplay: String
    public let total: String
    public let totalDisplay: String

    enum CodingKeys: String, CodingKey {
        case seq, date, description, value, isPayment, isFuture, correctionFactor, updatedValue, competenceFrom, competenceTo
        case interestFrom, interestTo, interestDays, interestMonths, interestFactor, interest, penalty, penaltyDisplay, total, totalDisplay
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        seq = try c.calcInt(.seq)
        date = try c.decode(LocalDate.self, forKey: .date)
        description = (try? c.decode(String.self, forKey: .description)) ?? ""
        value = c.calcDecimalIfPresent(.value) ?? "0"
        isPayment = (try? c.decode(Bool.self, forKey: .isPayment)) ?? false
        isFuture = (try? c.decode(Bool.self, forKey: .isFuture)) ?? false
        correctionFactor = c.calcDecimalIfPresent(.correctionFactor) ?? "1"
        updatedValue = c.calcDecimalIfPresent(.updatedValue) ?? "0"
        competenceFrom = try? c.decodeIfPresent(String.self, forKey: .competenceFrom)
        competenceTo = try? c.decodeIfPresent(String.self, forKey: .competenceTo)
        interestFrom = try? c.decodeIfPresent(LocalDate.self, forKey: .interestFrom)
        interestTo = try? c.decodeIfPresent(LocalDate.self, forKey: .interestTo)
        interestDays = try c.calcInt(.interestDays)
        interestMonths = try c.calcInt(.interestMonths)
        interestFactor = c.calcDecimalIfPresent(.interestFactor) ?? "1"
        interest = c.calcDecimalIfPresent(.interest) ?? "0"
        penalty = c.calcDecimalIfPresent(.penalty) ?? "0"
        penaltyDisplay = c.calcDecimalIfPresent(.penaltyDisplay) ?? "0"
        total = c.calcDecimalIfPresent(.total) ?? "0"
        totalDisplay = c.calcDecimalIfPresent(.totalDisplay) ?? "0"
    }
}

/// Custas e despesas (só correção).
public struct CalcCostResult: Decodable, Sendable, Hashable {
    public let seq: Int
    public let date: LocalDate
    public let description: String
    public let value: String
    public let competenceFrom: String?
    public let competenceTo: String?
    public let correctionFactor: String
    public let updatedValue: String

    enum CodingKeys: String, CodingKey { case seq, date, description, value, competenceFrom, competenceTo, correctionFactor, updatedValue }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        seq = try c.calcInt(.seq)
        date = try c.decode(LocalDate.self, forKey: .date)
        description = (try? c.decode(String.self, forKey: .description)) ?? ""
        value = c.calcDecimalIfPresent(.value) ?? "0"
        competenceFrom = try? c.decodeIfPresent(String.self, forKey: .competenceFrom)
        competenceTo = try? c.decodeIfPresent(String.self, forKey: .competenceTo)
        correctionFactor = c.calcDecimalIfPresent(.correctionFactor) ?? "1"
        updatedValue = c.calcDecimalIfPresent(.updatedValue) ?? "0"
    }
}

public struct CalcColumnTotals: Decodable, Sendable, Hashable {
    public let value: String
    public let updatedValue: String
    public let interest: String
    public let penalty: String
    public let penaltyDisplay: String
    public let total: String
    public let totalDisplay: String

    enum CodingKeys: String, CodingKey { case value, updatedValue, interest, penalty, penaltyDisplay, total, totalDisplay }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        value = c.calcDecimalIfPresent(.value) ?? "0"
        updatedValue = c.calcDecimalIfPresent(.updatedValue) ?? "0"
        interest = c.calcDecimalIfPresent(.interest) ?? "0"
        penalty = c.calcDecimalIfPresent(.penalty) ?? "0"
        penaltyDisplay = c.calcDecimalIfPresent(.penaltyDisplay) ?? "0"
        total = c.calcDecimalIfPresent(.total) ?? "0"
        totalDisplay = c.calcDecimalIfPresent(.totalDisplay) ?? "0"
    }
}

public struct CalcSummary: Decodable, Sendable, Hashable {
    public let subtotal: String
    public let subtotalDisplay: String
    public let attorneyFee: String
    public let subtotalAfterFees: String
    public let subtotalAfterFeesDisplay: String
    public let art523Fine: String
    public let art523Fees: String
    public let subtotalAfter523: String
    public let subtotalAfter523Display: String
    public let costsTotal: String
    public let freeField: CalcFreeField?
    public let grandTotal: String
    public let grandTotalDisplay: String

    enum CodingKeys: String, CodingKey {
        case subtotal, subtotalDisplay, attorneyFee, subtotalAfterFees, subtotalAfterFeesDisplay, art523Fine, art523Fees
        case subtotalAfter523, subtotalAfter523Display, costsTotal, freeField, grandTotal, grandTotalDisplay
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        subtotal = c.calcDecimalIfPresent(.subtotal) ?? "0"
        subtotalDisplay = c.calcDecimalIfPresent(.subtotalDisplay) ?? "0"
        attorneyFee = c.calcDecimalIfPresent(.attorneyFee) ?? "0"
        subtotalAfterFees = c.calcDecimalIfPresent(.subtotalAfterFees) ?? "0"
        subtotalAfterFeesDisplay = c.calcDecimalIfPresent(.subtotalAfterFeesDisplay) ?? "0"
        art523Fine = c.calcDecimalIfPresent(.art523Fine) ?? "0"
        art523Fees = c.calcDecimalIfPresent(.art523Fees) ?? "0"
        subtotalAfter523 = c.calcDecimalIfPresent(.subtotalAfter523) ?? "0"
        subtotalAfter523Display = c.calcDecimalIfPresent(.subtotalAfter523Display) ?? "0"
        costsTotal = c.calcDecimalIfPresent(.costsTotal) ?? "0"
        freeField = try? c.decodeIfPresent(CalcFreeField.self, forKey: .freeField)
        grandTotal = c.calcDecimalIfPresent(.grandTotal) ?? "0"
        grandTotalDisplay = c.calcDecimalIfPresent(.grandTotalDisplay) ?? "0"
    }
}

public struct CalcWarning: Decodable, Sendable, Hashable {
    public let code: String
    public let seq: Int?

    enum CodingKeys: String, CodingKey { case code, seq }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = (try? c.decode(String.self, forKey: .code)) ?? ""
        seq = c.calcIntIfPresent(.seq)
    }

    /// Texto exato de cada aviso (`warningMessage`).
    public var message: String {
        switch code {
        case "ROW_WITHOUT_DATE_IGNORED": "Parcela \(seq ?? 0) tem valor, mas não tem data, e foi ignorada."
        case "INTEREST_FROM_AFTER_UPDATE": "Parcela \(seq ?? 0): os juros começam na data de atualização ou depois dela e ficaram zerados."
        case "FUTURE_ITEMS": "Há parcelas com vencimento posterior à data de atualização (marcadas com *)."
        case "SELIC_WITH_CORRECTION": "A SELIC já inclui atualização monetária; verifique se a correção pelo índice deve ser mantida."
        default: code
        }
    }
}

/// Resultado do motor (`CalculationResult`).
public struct CalcResult: Decodable, Sendable, Hashable {
    public let engineVersion: String?
    public let updateDate: LocalDate
    public let correctionBaseDate: LocalDate
    public let index: String
    public let interestKind: String
    public let seriesCoverage: [CalcSeriesCoverage]
    public let items: [CalcItemResult]
    public let costs: [CalcCostResult]
    public let columnTotals: CalcColumnTotals
    public let summary: CalcSummary
    public let warnings: [CalcWarning]

    enum CodingKeys: String, CodingKey { case engineVersion, updateDate, correctionBaseDate, index, interestKind, seriesCoverage, items, costs, columnTotals, summary, warnings }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        engineVersion = try? c.decodeIfPresent(String.self, forKey: .engineVersion)
        updateDate = try c.decode(LocalDate.self, forKey: .updateDate)
        correctionBaseDate = (try? c.decode(LocalDate.self, forKey: .correctionBaseDate)) ?? updateDate
        index = (try? c.decode(String.self, forKey: .index)) ?? "NONE"
        interestKind = (try? c.decode(String.self, forKey: .interestKind)) ?? "NONE"
        seriesCoverage = (try? c.decode([CalcSeriesCoverage].self, forKey: .seriesCoverage)) ?? []
        items = try c.decode([CalcItemResult].self, forKey: .items)
        costs = (try? c.decode([CalcCostResult].self, forKey: .costs)) ?? []
        columnTotals = try c.decode(CalcColumnTotals.self, forKey: .columnTotals)
        summary = try c.decode(CalcSummary.self, forKey: .summary)
        warnings = (try? c.decode([CalcWarning].self, forKey: .warnings)) ?? []
    }
}

/// Resposta de `POST /calculations/{id}/run` e `lastResult` do detalhe.
public struct CalcComputeResponse: Decodable, Sendable, Hashable {
    public let input: CalcInput
    public let result: CalcResult
    public let computedAt: String
    public let resultId: String?

    public var computedDate: Date? { OrvyaJSON.parseInstant(computedAt) }
}

/// Detalhe `GET /calculations/{id}`.
public struct CalcDetail: Decodable, Sendable, Hashable, Identifiable {
    public let id: String
    public let status: String
    /// Texto exato do servidor: volta em `expectedUpdatedAt` (concorrência otimista).
    public let updatedAt: String
    public let input: CalcInput
    public let matter: CalcMatterRef?
    public let contact: CalcContactRef?
    public let canManage: Bool
    public let lastResult: CalcComputeResponse?

    public var statusLabel: String { CalcCatalog.statusLabels[status] ?? status }

    enum CodingKeys: String, CodingKey { case id, status, updatedAt, input, matter, contact, canManage, lastResult }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        status = (try? c.decode(String.self, forKey: .status)) ?? "DRAFT"
        updatedAt = (try? c.decode(String.self, forKey: .updatedAt)) ?? ""
        input = try c.decode(CalcInput.self, forKey: .input)
        matter = try? c.decodeIfPresent(CalcMatterRef.self, forKey: .matter)
        contact = try? c.decodeIfPresent(CalcContactRef.self, forKey: .contact)
        canManage = (try? c.decode(Bool.self, forKey: .canManage)) ?? false
        lastResult = try c.decodeIfPresent(CalcComputeResponse.self, forKey: .lastResult)
    }
}

/// Erro do motor em `details.errors[]` de 422 `CALCULATION_INVALID`.
public struct CalcEngineError: Decodable, Sendable, Hashable {
    public let code: String
    public let message: String
    public let seq: Int?
    public let field: String?
}

// MARK: - Datas civis do motor

public enum CalcDates {
    public static func daysInMonth(year: Int, month: Int) -> Int {
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        guard let date = Calendar.utc.date(from: comps), let range = Calendar.utc.range(of: .day, in: .month, for: date) else { return 30 }
        return range.count
    }

    /// Competência: ano × 12 + (mês − 1).
    public static func comp(_ d: LocalDate) -> Int { d.year * 12 + (d.month - 1) }

    public static func compToDate(_ c: Int, day: Int = 1) -> LocalDate {
        let year = Int((Double(c) / 12).rounded(.down))
        let month = c - year * 12 + 1
        return LocalDate(year: year, month: month, day: day)
    }

    /// "AAAA-MM" da competência.
    public static func compToYm(_ c: Int) -> String { String(compToDate(c).iso.prefix(7)) }

    public static func plusMonthsClamped(_ d: LocalDate, _ n: Int) -> LocalDate {
        let c = comp(d) + n
        let target = compToDate(c)
        return LocalDate(year: target.year, month: target.month, day: min(d.day, daysInMonth(year: target.year, month: target.month)))
    }

    public static func plusDays(_ d: LocalDate, _ n: Int) -> LocalDate { d.adding(days: n) }

    public static func daysBetween(_ a: LocalDate, _ b: LocalDate) -> Int {
        Int(((b.utcDate.timeIntervalSince1970 - a.utcDate.timeIntervalSince1970) / 86_400).rounded())
    }

    /// Hoje no fuso de São Paulo (como `todayIso` do web).
    public static func todaySP(now: Date = Date()) -> LocalDate { LocalDate(now, timeZone: .saoPaulo) }
}

// MARK: - RGPS (Fábrica de Cálculos)

public enum RgpsCatalogLabels {
    public static let kindLabels: [String: String] = [
        "BENEFICIOS": "RGPS Benefícios",
        "ATRASADOS": "RGPS Atrasados",
        "VALOR_CAUSA": "Valor da causa (RGPS)",
    ]

    public static let statusLabels: [String: String] = [
        "DRAFT": "Rascunho",
        "QUEUED": "Na fila da Fábrica",
        "RUNNING": "Calculando na Fábrica",
        "COMPUTED": "Calculado",
        "FAILED": "Falhou",
    ]

    /// Tipos da biblioteca "Meus cálculos" (`DEBT` + RGPS).
    public static let savedTypeLabels: [(value: String, label: String)] = [
        ("DEBT", "Atualização judicial"),
        ("BENEFICIOS", "RGPS Benefícios"),
        ("ATRASADOS", "RGPS Atrasados"),
        ("VALOR_CAUSA", "Valor da causa (RGPS)"),
    ]

    public static func isRunning(_ status: String?) -> Bool { status == "QUEUED" || status == "RUNNING" }
}

/// Situação da integração (`GET /rgps/status`).
public struct RgpsIntegrationStatus: Decodable, Sendable, Hashable {
    public let active: Bool
    public let tables: Bool
    public let message: String?

    enum CodingKeys: String, CodingKey { case active, tables, message }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        active = (try? c.decode(Bool.self, forKey: .active)) ?? false
        tables = (try? c.decode(Bool.self, forKey: .tables)) ?? false
        message = try? c.decodeIfPresent(String.self, forKey: .message)
    }
}

/// Linha de `GET /rgps-calculations`.
public struct RgpsListItem: Decodable, Sendable, Hashable, Identifiable {
    public let id: String
    public let kind: String
    public let kindLabel: String?
    public let description: String
    public let status: String
    public let summaryLabel: String?
    public let summaryValue: String?
    public let matter: CalcMatterRef?
    public let contact: CalcContactRef?
    public let updatedAt: Date?
    public let computedAt: Date?
    public let canManage: Bool

    enum CodingKeys: String, CodingKey { case id, kind, kindLabel, description, status, summaryLabel, summaryValue, matter, contact, updatedAt, computedAt, canManage }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        kind = (try? c.decode(String.self, forKey: .kind)) ?? "BENEFICIOS"
        kindLabel = try? c.decodeIfPresent(String.self, forKey: .kindLabel)
        description = (try? c.decodeIfPresent(String.self, forKey: .description)) ?? ""
        status = (try? c.decode(String.self, forKey: .status)) ?? "DRAFT"
        summaryLabel = try? c.decodeIfPresent(String.self, forKey: .summaryLabel)
        summaryValue = c.calcDecimalIfPresent(.summaryValue)
        matter = try? c.decodeIfPresent(CalcMatterRef.self, forKey: .matter)
        contact = try? c.decodeIfPresent(CalcContactRef.self, forKey: .contact)
        updatedAt = try? c.decodeIfPresent(Date.self, forKey: .updatedAt)
        computedAt = try? c.decodeIfPresent(Date.self, forKey: .computedAt)
        canManage = (try? c.decode(Bool.self, forKey: .canManage)) ?? false
    }
}

/// Linha de "Meus cálculos" (`GET /saved-calculations`).
public struct SavedCalcItem: Decodable, Sendable, Hashable, Identifiable {
    public let rawId: String
    public let type: String
    public let typeLabel: String?
    public let description: String
    public let status: String
    public let summaryLabel: String?
    public let summaryValue: String?
    public let matter: CalcMatterRef?
    public let contact: CalcContactRef?
    public let updatedAt: Date?
    public let canManage: Bool

    /// Um cálculo de atualização e um RGPS podem ter o mesmo id: a chave da lista inclui o tipo.
    public var id: String { "\(type)-\(rawId)" }
    public var isDebt: Bool { type == "DEBT" }
    public var title: String { description.isEmpty ? "Cálculo sem descrição" : description }
    public var typeName: String { RgpsCatalogLabels.savedTypeLabels.first { $0.value == type }?.label ?? typeLabel ?? type }
    public var statusLabel: String { isDebt ? (CalcCatalog.statusLabels[status] ?? status) : (RgpsCatalogLabels.statusLabels[status] ?? status) }

    enum CodingKeys: String, CodingKey { case id, type, typeLabel, description, status, summaryLabel, summaryValue, matter, contact, updatedAt, canManage }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        rawId = try c.decode(String.self, forKey: .id)
        type = (try? c.decode(String.self, forKey: .type)) ?? "DEBT"
        typeLabel = try? c.decodeIfPresent(String.self, forKey: .typeLabel)
        description = (try? c.decodeIfPresent(String.self, forKey: .description)) ?? ""
        status = (try? c.decode(String.self, forKey: .status)) ?? "DRAFT"
        summaryLabel = try? c.decodeIfPresent(String.self, forKey: .summaryLabel)
        summaryValue = c.calcDecimalIfPresent(.summaryValue)
        matter = try? c.decodeIfPresent(CalcMatterRef.self, forKey: .matter)
        contact = try? c.decodeIfPresent(CalcContactRef.self, forKey: .contact)
        updatedAt = try? c.decodeIfPresent(Date.self, forKey: .updatedAt)
        canManage = (try? c.decode(Bool.self, forKey: .canManage)) ?? false
    }
}

public struct RgpsOptions: Codable, Sendable, Hashable {
    public var calcularRmi: Bool?
    public var porGrupos: Bool?

    public init(calcularRmi: Bool? = nil, porGrupos: Bool? = nil) {
        self.calcularRmi = calcularRmi
        self.porGrupos = porGrupos
    }
}

public struct RgpsPdf: Decodable, Sendable, Hashable, Identifiable {
    public let part: String
    public let label: String
    public let name: String
    public let pages: Int?
    public let size: Int?
    public var id: String { part }

    enum CodingKeys: String, CodingKey { case part, label, name, pages, size }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        part = try c.decode(String.self, forKey: .part)
        label = (try? c.decode(String.self, forKey: .label)) ?? part
        name = (try? c.decode(String.self, forKey: .name)) ?? "\(part).pdf"
        pages = c.calcIntIfPresent(.pages)
        size = c.calcIntIfPresent(.size)
    }
}

public struct RgpsError: Decodable, Sendable, Hashable {
    public let code: String?
    public let message: String
}

public struct RgpsSummary: Decodable, Sendable, Hashable {
    public let label: String
    public let value: String?

    enum CodingKeys: String, CodingKey { case label, value }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        label = (try? c.decode(String.self, forKey: .label)) ?? ""
        value = c.calcDecimalIfPresent(.value)
    }
}

/// Detalhe `GET /rgps-calculations/{id}`: a entrada segue o contrato da Fábrica (objeto livre).
public struct RgpsDetail: Decodable, Sendable, Hashable, Identifiable {
    public let id: String
    public let kind: String
    public let kindLabel: String?
    public let description: String
    public let status: String
    public let input: [String: JSONValue]
    public let options: RgpsOptions
    public let result: JSONValue?
    public let messages: [String]
    public let error: RgpsError?
    /// Links "https://" para reabrir na Fábrica (`tempo`, `rmi`, `atrasados`).
    public let permalinks: [String: String]
    public let pdfs: [RgpsPdf]
    public let summary: RgpsSummary?
    public let matter: CalcMatterRef?
    public let contact: CalcContactRef?
    public let canManage: Bool
    public let createdAt: Date?
    /// Texto exato do servidor (concorrência otimista).
    public let updatedAt: String
    public let queuedAt: Date?
    public let computedAt: Date?

    public var isRunning: Bool { RgpsCatalogLabels.isRunning(status) }
    public var statusLabel: String { RgpsCatalogLabels.statusLabels[status] ?? status }

    enum CodingKeys: String, CodingKey {
        case id, kind, kindLabel, description, status, input, options, result, messages, error, permalinks, pdfs, summary, matter, contact
        case canManage, createdAt, updatedAt, queuedAt, computedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        kind = (try? c.decode(String.self, forKey: .kind)) ?? "BENEFICIOS"
        kindLabel = try? c.decodeIfPresent(String.self, forKey: .kindLabel)
        description = (try? c.decodeIfPresent(String.self, forKey: .description)) ?? ""
        status = (try? c.decode(String.self, forKey: .status)) ?? "DRAFT"
        // `{}` vazio do PHP pode chegar como `[]`.
        input = ((try? c.decode(JSONValue.self, forKey: .input))?.objectValue) ?? [:]
        options = (try? c.decode(RgpsOptions.self, forKey: .options)) ?? RgpsOptions()
        let raw = try? c.decodeIfPresent(JSONValue.self, forKey: .result)
        result = (raw == nil || raw == .null) ? nil : raw
        messages = ((try? c.decode([JSONValue].self, forKey: .messages)) ?? []).compactMap(\.stringValue)
        error = try? c.decodeIfPresent(RgpsError.self, forKey: .error)
        let links = ((try? c.decode(JSONValue.self, forKey: .permalinks))?.objectValue) ?? [:]
        permalinks = links.compactMapValues { $0.stringValue }.filter { $0.value.hasPrefix("https://") }
        pdfs = (try? c.decode([RgpsPdf].self, forKey: .pdfs)) ?? []
        summary = try? c.decodeIfPresent(RgpsSummary.self, forKey: .summary)
        matter = try? c.decodeIfPresent(CalcMatterRef.self, forKey: .matter)
        contact = try? c.decodeIfPresent(CalcContactRef.self, forKey: .contact)
        canManage = (try? c.decode(Bool.self, forKey: .canManage)) ?? false
        createdAt = try? c.decodeIfPresent(Date.self, forKey: .createdAt)
        updatedAt = (try? c.decode(String.self, forKey: .updatedAt)) ?? ""
        queuedAt = try? c.decodeIfPresent(Date.self, forKey: .queuedAt)
        computedAt = try? c.decodeIfPresent(Date.self, forKey: .computedAt)
    }
}

/// Corpo de `POST/PUT /rgps-calculations`.
public struct RgpsSaveBody: Encodable, Sendable {
    public var kind: String
    public var description: String
    public var input: [String: JSONValue]
    public var options: RgpsOptions
    public var matterId: String?
    public var contactId: String?
    public var expectedUpdatedAt: String?

    public init(kind: String, description: String, input: [String: JSONValue], options: RgpsOptions, matterId: String?, contactId: String?, expectedUpdatedAt: String? = nil) {
        self.kind = kind
        self.description = description
        self.input = input
        self.options = options
        self.matterId = matterId
        self.contactId = contactId
        self.expectedUpdatedAt = expectedUpdatedAt
    }

    enum CodingKeys: String, CodingKey { case kind, description, input, options, matterId, contactId, expectedUpdatedAt }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(kind, forKey: .kind)
        try c.encode(description, forKey: .description)
        try c.encode(JSONValue.object(input), forKey: .input)
        try c.encode(options, forKey: .options)
        if let matterId { try c.encode(matterId, forKey: .matterId) } else { try c.encodeNil(forKey: .matterId) }
        if let contactId { try c.encode(contactId, forKey: .contactId) } else { try c.encodeNil(forKey: .contactId) }
        try c.encodeIfPresent(expectedUpdatedAt, forKey: .expectedUpdatedAt)
    }
}

/// Tipos de leitura de documento pela Fábrica.
public enum RgpsReadingType: String, Sendable, CaseIterable {
    case cnis, carta, rdctc, pap, prevjud
    case calcTempo = "calc-tempo"
    case calcRmi = "calc-rmi"
    case calcAtrasados = "calc-atrasados"
}

public struct RgpsReadingStarted: Decodable, Sendable {
    public let id: String
}

/// Andamento da leitura (`{state: running|done|failed}`).
public struct RgpsReading: Decodable, Sendable {
    public let state: String
    public let result: JSONValue?
    public let messages: [String]
    public let error: String?

    enum CodingKeys: String, CodingKey { case state, result, messages, error }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        state = (try? c.decode(String.self, forKey: .state)) ?? "running"
        result = try? c.decodeIfPresent(JSONValue.self, forKey: .result)
        messages = ((try? c.decode([JSONValue].self, forKey: .messages)) ?? []).compactMap(\.stringValue)
        error = try? c.decodeIfPresent(String.self, forKey: .error)
    }
}

/// Pesquisa de tempo especial (`GET /rgps/special-time`).
public struct RgpsSpecialTimePage: Decodable, Sendable {
    public struct PageInfo: Decodable, Sendable, Hashable {
        public let current: Int
        public let last: Int
        public let count: Int

        enum CodingKeys: String, CodingKey { case current, last, count }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            current = c.calcIntIfPresent(.current) ?? 1
            last = c.calcIntIfPresent(.last) ?? 1
            count = c.calcIntIfPresent(.count) ?? 0
        }
    }

    public let items: [JSONValue]
    public let page: PageInfo
}

/// Trecho normativo (texto com introdução/revogação).
public struct RgpsTrecho: Sendable, Hashable {
    public let texto: String
    public let introduzido: String?
    public let revogado: String?
    public let observacao: String?
    public let notaEditorial: String?

    public var note: String? {
        let parts = [introduzido.map { "Introduzido: \($0)" }, revogado.map { "Revogado: \($0)" }, observacao, notaEditorial].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    public static func list(_ v: JSONValue?) -> [RgpsTrecho] {
        (v?.arrayValue ?? []).compactMap { t in
            guard let texto = t["texto"]?.stringValue else { return nil }
            return RgpsTrecho(texto: texto, introduzido: t["introduzido"]?.stringValue, revogado: t["revogado"]?.stringValue,
                              observacao: t["observacao"]?.stringValue, notaEditorial: t["notaEditorial"]?.stringValue)
        }
    }
}

/// Item da pesquisa de tempo especial, lido do JSON da Fábrica.
public struct RgpsSpecialItem: Sendable, Hashable, Identifiable {
    public let id: String
    public let code: String
    public let decree: String
    public let typeLabel: String?
    public let names: [RgpsTrecho]
    public let descriptions: [RgpsTrecho]
    public let minimumTime: String?
    public let classification: String?
    public let observations: [RgpsTrecho]
    public let sourceName: String?
    public let sourceURL: String?
    public let correctedTerm: String?

    public init?(_ v: JSONValue) {
        guard let e = v["entrada"], let id = e["id"]?.stringValue else { return nil }
        self.id = id
        let item = e["item"]
        code = item?["codigo"]?.stringValue ?? e["secao"]?["codigo"]?.stringValue ?? "—"
        decree = [e["decreto"]?["titulo"]?.stringValue, e["decreto"]?["anexo"]?.stringValue].compactMap { $0 }.joined(separator: " · ")
        switch e["decreto"]?["tipo"]?.stringValue {
        case "AGENTE_NOCIVO": typeLabel = "Agente nocivo"
        case .some: typeLabel = "Categoria profissional"
        case .none: typeLabel = nil
        }
        names = RgpsTrecho.list(item?["nome"])
        descriptions = RgpsTrecho.list(item?["descricao"])
        let minimum = RgpsTrecho.list(item?["tempoMinimo"]).map(\.texto)
        minimumTime = minimum.isEmpty ? nil : minimum.joined(separator: ", ")
        let cls = RgpsTrecho.list(item?["classificacao"]).map(\.texto)
        classification = cls.isEmpty ? nil : cls.joined(separator: ", ")
        observations = RgpsTrecho.list(item?["observacoes"])
        sourceName = e["decreto"]?["fonte"]?["nome"]?.stringValue
        let url = e["decreto"]?["fonte"]?["url"]?.stringValue
        sourceURL = (url?.hasPrefix("https://") ?? false) ? url : nil
        correctedTerm = v["termoCorrigido"]?.stringValue
    }
}

/// Tabelas da Fábrica (`GET /rgps/tables/{limites|reajuste}`).
public struct RgpsTableResponse: Decodable, Sendable {
    public let items: [JSONValue]
}
