import Foundation

/// Valor JSON arbitrário, para partes da API sem esquema fixo (preferências, metadados, detalhes de erro).
public enum JSONValue: Codable, Sendable, Hashable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let n = try? c.decode(Double.self) { self = .number(n) }
        else if let s = try? c.decode(String.self) { self = .string(s) }
        else if let a = try? c.decode([JSONValue].self) { self = .array(a) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case let .bool(b): try c.encode(b)
        case let .number(n):
            if n.rounded() == n, abs(n) < 1e15 { try c.encode(Int64(n)) } else { try c.encode(n) }
        case let .string(s): try c.encode(s)
        case let .array(a): try c.encode(a)
        case let .object(o): try c.encode(o)
        }
    }

    public subscript(key: String) -> JSONValue? {
        if case let .object(o) = self { return o[key] }
        return nil
    }

    public var stringValue: String? { if case let .string(s) = self { return s }; return nil }
    public var boolValue: Bool? { if case let .bool(b) = self { return b }; return nil }
    public var doubleValue: Double? { if case let .number(n) = self { return n }; return nil }
    public var intValue: Int? { doubleValue.map { Int($0) } }
    public var arrayValue: [JSONValue]? { if case let .array(a) = self { return a }; return nil }
    public var objectValue: [String: JSONValue]? { if case let .object(o) = self { return o }; return nil }
    public var isNull: Bool { self == .null }
}

/// Data "pura" (YYYY-MM-DD), sem fuso: prazos, vencimentos e aniversários da API.
public struct LocalDate: Codable, Sendable, Hashable, Comparable, CustomStringConvertible {
    public let year: Int
    public let month: Int
    public let day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// Aceita "2026-11-28" e também um instante ISO ("2026-11-28T00:00:00.000Z"), usando só a data.
    public init?(iso: String) {
        let head = iso.prefix(10)
        let parts = head.split(separator: "-")
        guard parts.count == 3, let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]),
              (1...12).contains(m), (1...31).contains(d) else { return nil }
        var comps = DateComponents()
        comps.year = y
        comps.month = m
        comps.day = d
        guard let date = Calendar.utc.date(from: comps), Calendar.utc.component(.day, from: date) == d else { return nil }
        year = y
        month = m
        day = d
    }

    /// A data do calendário local do aparelho (ou do fuso informado) para um instante.
    public init(_ date: Date, timeZone: TimeZone = .current) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let c = cal.dateComponents([.year, .month, .day], from: date)
        year = c.year ?? 1970
        month = c.month ?? 1
        day = c.day ?? 1
    }

    public static var today: LocalDate { LocalDate(Date()) }

    public var iso: String { String(format: "%04d-%02d-%02d", year, month, day) }
    public var description: String { iso }

    /// Meia-noite em UTC: base dos cálculos de dias, como `parseISODate` do pacote shared.
    public var utcDate: Date {
        Calendar.utc.date(from: DateComponents(year: year, month: month, day: day)) ?? Date(timeIntervalSince1970: 0)
    }

    /// Meia-noite no fuso local, para preencher seletores de data.
    public var localDate: Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: day)) ?? Date()
    }

    public func adding(days: Int) -> LocalDate {
        LocalDate(utcDate.addingTimeInterval(Double(days) * 86_400), timeZone: .utc)
    }

    public static func < (a: LocalDate, b: LocalDate) -> Bool { a.iso < b.iso }

    public init(from decoder: Decoder) throws {
        let s = try decoder.singleValueContainer().decode(String.self)
        guard let v = LocalDate(iso: s) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Data inválida: \(s)"))
        }
        self = v
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(iso)
    }
}

public extension TimeZone {
    static let utc = TimeZone(identifier: "UTC")!
    /// Fuso usado pelo Orvya nas regras de prazos e agenda.
    static let saoPaulo = TimeZone(identifier: "America/Sao_Paulo")!
}

public extension Calendar {
    static let utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .utc
        return c
    }()
}

public enum OrvyaJSON {
    /// Instantes da API: ISO 8601 com ou sem milissegundos ("2026-11-28T17:00:00.000Z"), ou só a data.
    public static func parseInstant(_ s: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = fractional.date(from: s) { return d }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        if let d = plain.date(from: s) { return d }
        if s.count == 10, let local = LocalDate(iso: s) { return local.utcDate }
        // Carbon sem fuso ("2026-11-28 17:00:00"): o banco grava em UTC.
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .utc
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f.date(from: s)
    }

    public static func formatInstant(_ d: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: d)
    }

    public static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let c = try decoder.singleValueContainer()
            if let ms = try? c.decode(Double.self) { return Date(timeIntervalSince1970: ms / 1000) }
            let s = try c.decode(String.self)
            guard let date = parseInstant(s) else {
                throw DecodingError.dataCorruptedError(in: c, debugDescription: "Instante inválido: \(s)")
            }
            return date
        }
        return d
    }

    public static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .custom { date, encoder in
            var c = encoder.singleValueContainer()
            try c.encode(formatInstant(date))
        }
        e.outputFormatting = [.sortedKeys]
        return e
    }
}

/// Codificação que distingue "não enviar" de "enviar null" nos PATCH/PUT parciais.
public enum Patch<Value: Encodable & Sendable>: Encodable, Sendable {
    case set(Value)
    case null

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case let .set(v): try c.encode(v)
        case .null: try c.encodeNil()
        }
    }
}

/// Corpo vazio `{}` (muitos POST da API exigem um objeto JSON).
public struct EmptyBody: Codable, Sendable {
    public init() {}
}

/// Resposta sem corpo relevante (204 ou JSON ignorado).
public struct NoContent: Decodable, Sendable {
    public init() {}
    public init(from decoder: Decoder) throws {}
}
