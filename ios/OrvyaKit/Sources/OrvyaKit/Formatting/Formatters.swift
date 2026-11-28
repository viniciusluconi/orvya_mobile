import Foundation

/// Formatos do Orvya em português do Brasil (`lib/format.ts` e `money.ts` do web).
public enum BR {
    public static let locale = Locale(identifier: "pt_BR")

    /// "R$ 1.234,56" a partir da string decimal da API ("1234.56").
    public static func money(_ value: String?) -> String {
        money(Decimal(string: value ?? "0", locale: Locale(identifier: "en_US_POSIX")) ?? 0)
    }

    public static func money(_ value: Decimal) -> String {
        let f = NumberFormatter()
        f.locale = locale
        f.numberStyle = .currency
        f.currencyCode = "BRL"
        f.minimumFractionDigits = 2
        f.maximumFractionDigits = 2
        return f.string(from: value as NSDecimalNumber) ?? "R$ 0,00"
    }

    public static func money(_ value: Double?) -> String { money(Decimal(value ?? 0)) }

    /// Converte "1.234,56", "R$ 10" ou "1234.56" na string decimal da API ("1234.56"), como `parseBRL`.
    public static func parseMoney(_ input: String) -> String {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        s = s.replacingOccurrences(of: "R$", with: "").replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "\u{00A0}", with: "")
        if s.isEmpty { return "0.00" }
        if s.contains(",") { s = s.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".") }
        guard let d = Decimal(string: s, locale: Locale(identifier: "en_US_POSIX")) else { return "0.00" }
        return decimalString(d)
    }

    public static func decimalString(_ d: Decimal) -> String {
        var value = d
        var rounded = Decimal()
        NSDecimalRound(&rounded, &value, 2, .plain)
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.minimumFractionDigits = 2
        f.maximumFractionDigits = 2
        f.usesGroupingSeparator = false
        return f.string(from: rounded as NSDecimalNumber) ?? "0.00"
    }

    public static func percent(_ value: Double, digits: Int = 2) -> String {
        let f = NumberFormatter()
        f.locale = locale
        f.numberStyle = .decimal
        f.minimumFractionDigits = 0
        f.maximumFractionDigits = digits
        return (f.string(from: NSNumber(value: value)) ?? "0") + "%"
    }

    public static func integer(_ value: Int) -> String {
        let f = NumberFormatter()
        f.locale = locale
        f.numberStyle = .decimal
        return f.string(from: NSNumber(value: value)) ?? String(value)
    }

    private static func formatter(_ format: String, _ tz: TimeZone) -> DateFormatter {
        let f = DateFormatter()
        f.locale = locale
        f.timeZone = tz
        f.dateFormat = format
        return f
    }

    /// "28/11/2026" para uma data pura.
    public static func date(_ d: LocalDate?) -> String {
        guard let d else { return "" }
        return String(format: "%02d/%02d/%04d", d.day, d.month, d.year)
    }

    /// "28/11/2026" para um instante, no fuso da pessoa.
    public static func date(_ d: Date?, timeZone: TimeZone = .current) -> String {
        guard let d else { return "" }
        return formatter("dd/MM/yyyy", timeZone).string(from: d)
    }

    /// "28/11/2026 às 14:30".
    public static func dateTime(_ d: Date?, timeZone: TimeZone = .current) -> String {
        guard let d else { return "" }
        return formatter("dd/MM/yyyy 'às' HH:mm", timeZone).string(from: d)
    }

    public static func time(_ d: Date?, timeZone: TimeZone = .current) -> String {
        guard let d else { return "" }
        return formatter("HH:mm", timeZone).string(from: d)
    }

    /// "sáb., 28 de nov." / "28 de novembro de 2026".
    public static func longDate(_ d: LocalDate) -> String {
        formatter("d 'de' MMMM 'de' yyyy", .utc).string(from: d.utcDate)
    }

    public static func weekdayShort(_ d: LocalDate) -> String {
        formatter("EEE, d 'de' MMM", .utc).string(from: d.utcDate)
    }

    public static func monthYear(_ d: LocalDate) -> String {
        formatter("MMMM 'de' yyyy", .utc).string(from: d.utcDate).capitalizedFirst
    }

    /// "há 5 minutos", "ontem".
    public static func relative(_ d: Date?, now: Date = Date()) -> String {
        guard let d else { return "" }
        #if canImport(Darwin)
        let f = RelativeDateTimeFormatter()
        f.locale = locale
        f.unitsStyle = .full
        return f.localizedString(for: d, relativeTo: now)
        #else
        let mins = Int(now.timeIntervalSince(d) / 60)
        if mins < 1 { return "agora" }
        if mins < 60 { return "há \(mins) min" }
        if mins < 1440 { return "há \(mins / 60) h" }
        return "há \(mins / 1440) dias"
        #endif
    }

    /// CPF "000.000.000-00" ou CNPJ "00.000.000/0000-00" a partir dos dígitos.
    public static func document(_ digits: String?) -> String {
        guard let digits else { return "" }
        let d = digits.filter(\.isNumber)
        if d.count == 11 { return mask(d, "###.###.###-##") }
        if d.count == 14 { return mask(d, "##.###.###/####-##") }
        return digits
    }

    /// Celular "(45) 99999-9999".
    public static func phone(_ digits: String?) -> String {
        guard let digits else { return "" }
        let d = digits.filter(\.isNumber)
        if d.count == 11 { return mask(d, "(##) #####-####") }
        if d.count == 10 { return mask(d, "(##) ####-####") }
        return digits
    }

    /// Número CNJ "0000000-00.0000.0.00.0000" a partir de 20 dígitos.
    public static func cnj(_ value: String?) -> String {
        guard let value else { return "" }
        let d = value.filter(\.isNumber)
        return d.count == 20 ? mask(d, "#######-##.####.#.##.####") : value
    }

    public static func mask(_ digits: String, _ pattern: String) -> String {
        var out = ""
        var it = digits.makeIterator()
        for ch in pattern {
            if ch == "#" {
                guard let next = it.next() else { break }
                out.append(next)
            } else {
                out.append(ch)
            }
        }
        return out
    }

    public static func fileSize(_ bytes: Int) -> String {
        let f = ByteCountFormatter()
        f.allowedUnits = [.useKB, .useMB, .useGB]
        f.countStyle = .file
        return f.string(fromByteCount: Int64(bytes)).replacingOccurrences(of: ".", with: ",")
    }
}

public extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }

    /// Iniciais para avatares ("Maria Souza" → "MS").
    var initials: String {
        let parts = split(separator: " ").filter { !$0.isEmpty }
        let letters = [parts.first, parts.count > 1 ? parts.last : nil].compactMap { $0?.first }
        return String(letters).uppercased()
    }

    var nilIfBlank: String? {
        let t = trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }
}
