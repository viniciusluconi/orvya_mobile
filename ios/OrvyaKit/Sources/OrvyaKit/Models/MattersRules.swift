import Foundation

// Regras do módulo de processos portadas do pacote shared (`packages/shared/src/matters.ts`) e do web
// (`MatterHistoryTab.tsx`): polos, título, juízo, número CNJ e leitura dos andamentos.

/// Polos das partes pela qualificação (`MATTER_ROLE_PAIRS`).
public enum MatterPoles {
    /// O primeiro nome de cada par identifica o polo ativo; o segundo, o passivo.
    public static let rolePairs: [(active: String, passive: String)] = [
        ("Autor", "Réu"), ("Acusante", "Acusado"), ("Adotante", "Adotado"), ("Agravante", "Agravado"), ("Apelante", "Apelado"),
        ("Comunicante", "Comunicado"), ("Corrigente", "Corrigido"), ("Embargante", "Embargado"), ("Excipiente", "Excepto"),
        ("Exequente", "Executado"), ("Expropriante", "Expropriado"), ("Impetrante", "Impetrado"), ("Impugnante", "Impugnado"),
        ("Interpelante", "Interpelado"), ("Inventariante", "Inventariado"), ("Noticiante", "Noticiado"), ("Notificante", "Notificado"),
        ("Nunciante", "Nunciado"), ("Ofendido", "Ofensor"), ("Opoente", "Oposto"), ("Reclamante", "Reclamado"), ("Recorrente", "Recorrido"),
        ("Representante", "Representado"), ("Requerente", "Requerido"), ("Suscitante", "Suscitado"),
    ]

    private static let active: Set<String> = Set((rolePairs.map(\.active) + ["Autora", "Polo Ativo"]).map(normalize))
    private static let passive: Set<String> = Set((rolePairs.map(\.passive) + ["Ré", "Requerida", "Reclamada", "Executada", "Impetrada", "Recorrida",
                                                                                 "Apelada", "Agravada", "Polo Passivo"]).map(normalize))

    static func normalize(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR")).lowercased()
    }

    /// `ACTIVE`, `PASSIVE` ou nil (qualificação sem polo conhecido).
    public static func pole(forRole roleName: String?) -> String? {
        guard let roleName, !roleName.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        let r = normalize(roleName)
        if active.contains(r) { return "ACTIVE" }
        if passive.contains(r) { return "PASSIVE" }
        return nil
    }

    /// Qualificação oposta pelo nome (Autor → Réu).
    public static func oppositeRole(of name: String) -> String? {
        let n = normalize(name)
        for pair in rolePairs {
            if normalize(pair.active) == n { return pair.passive }
            if normalize(pair.passive) == n { return pair.active }
        }
        return nil
    }

    /// Polo editável no formulário: sem polo gravado, a qualificação decide; sem ela, cliente no ativo e demais no passivo.
    public static func editablePole(_ pole: String?, roleName: String?, isClient: Bool) -> String {
        pole ?? Self.pole(forRole: roleName) ?? (isClient ? "ACTIVE" : "PASSIVE")
    }

    /// Garante uma linha (vazia) em cada polo editável.
    public static func withEmptyPoles(_ parties: [MatterPartyInput]) -> [MatterPartyInput] {
        var out = parties
        for pole in ["ACTIVE", "PASSIVE"] where !parties.contains(where: { $0.pole == pole }) {
            out.append(MatterPartyInput(pole: pole))
        }
        return out
    }
}

/// Título do processo pelas partes (`formatMatterTitle`): "Ana Silva e Outro x Banco Alfa".
public enum MatterTitle {
    public static func make(_ parties: [(name: String, roleName: String, pole: String?)], fallback: String = "Processo sem partes") -> String {
        let named = parties.filter { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty }
        func pole(_ p: (name: String, roleName: String, pole: String?)) -> String? {
            if let pole = p.pole, pole == "ACTIVE" || pole == "PASSIVE" || pole == "THIRD" { return pole }
            return MatterPoles.pole(forRole: p.roleName)
        }
        func label(_ rows: [(name: String, roleName: String, pole: String?)]) -> String {
            guard let first = rows.first else { return "" }
            return first.name.trimmingCharacters(in: .whitespaces) + (rows.count > 1 ? " e Outro" : "")
        }
        let a = label(named.filter { pole($0) == "ACTIVE" })
        let p = label(named.filter { pole($0) == "PASSIVE" })
        let joined = [a, p].filter { !$0.isEmpty }.joined(separator: " x ")
        if !joined.isEmpty { return joined }
        let any = label(named)
        if !any.isEmpty { return any }
        let f = fallback.trimmingCharacters(in: .whitespaces)
        return f.isEmpty ? "Processo sem partes" : f
    }
}

/// Juízo num campo só (`formatMatterCourt` + `dedupeCourtParts`): descarta trechos contidos em outro.
public enum MatterCourtText {
    private static func words(_ value: String) -> Set<String> {
        let plain = value.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR")).lowercased()
            .replacingOccurrences(of: "º", with: "").replacingOccurrences(of: "°", with: "").replacingOccurrences(of: "ª", with: "")
        return Set(plain.split { !($0.isLetter || $0.isNumber) }.map(String.init).filter { !$0.isEmpty })
    }

    /// Um trecho cujas palavras já estão todas em outro some; fica o mais completo, na posição do primeiro.
    public static func dedupe(_ values: [String?]) -> [String] {
        var parts: [(value: String, words: Set<String>)] = []
        for raw in values {
            guard let value = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { continue }
            let w = words(value)
            if parts.contains(where: { w.isSubset(of: $0.words) }) { continue }
            guard let covered = parts.firstIndex(where: { $0.words.isSubset(of: w) }) else {
                parts.append((value, w))
                continue
            }
            parts[covered] = (value, w)
            var i = parts.count - 1
            while i > covered {
                if parts[i].words.isSubset(of: w) { parts.remove(at: i) }
                i -= 1
            }
        }
        return parts.map(\.value)
    }

    public static func format(_ parts: [String?]) -> String { dedupe(parts).joined(separator: " / ") }
}

/// Número CNJ: dígito verificador (mod 97), máscara e geração de números válidos.
public enum MatterCNJ {
    public static func digits(_ value: String) -> String { value.filter(\.isNumber) }

    static func mod97(_ digits: String) -> Int {
        var r = 0
        for ch in digits {
            guard let d = ch.wholeNumberValue else { continue }
            r = (r * 10 + d) % 97
        }
        return r
    }

    public static func checkDigits(n7: String, year: String, j: String, tr: String, origin: String) -> String {
        String(format: "%02d", 98 - mod97(n7 + year + j + tr + origin + "00"))
    }

    public static func isValid(_ value: String?) -> Bool {
        guard let value else { return false }
        let d = Array(digits(value))
        guard d.count == 20 else { return false }
        func part(_ a: Int, _ b: Int) -> String { String(d[a..<b]) }
        return checkDigits(n7: part(0, 7), year: part(9, 13), j: part(13, 14), tr: part(14, 16), origin: part(16, 20)) == part(7, 9)
    }

    /// Monta um número válido a partir das partes (testes e simulações).
    public static func make(n7: String, year: String, j: String, tr: String, origin: String) -> String {
        n7 + checkDigits(n7: n7, year: year, j: j, tr: tr, origin: origin) + year + j + tr + origin
    }

    /// Máscara parcial durante a digitação ("0000000-00.0000.0.00.0000").
    public static func mask(_ value: String) -> String {
        var out = BR.mask(String(digits(value).prefix(20)), "#######-##.####.#.##.####")
        while let last = out.last, !last.isNumber { out.removeLast() }
        return out
    }
}

/// Conversões simples de HTML (andamentos e registros) para texto, e de texto para HTML do editor.
public enum MatterHTML {
    private static let entities: [String: String] = [
        "nbsp": " ", "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "#39": "'",
        "aacute": "á", "agrave": "à", "acirc": "â", "atilde": "ã", "auml": "ä", "eacute": "é", "egrave": "è", "ecirc": "ê", "euml": "ë",
        "iacute": "í", "icirc": "î", "iuml": "ï", "oacute": "ó", "ograve": "ò", "ocirc": "ô", "otilde": "õ", "ouml": "ö",
        "uacute": "ú", "uuml": "ü", "ccedil": "ç", "Aacute": "Á", "Eacute": "É", "Iacute": "Í", "Oacute": "Ó", "Uacute": "Ú",
        "Atilde": "Ã", "Otilde": "Õ", "Ccedil": "Ç", "Acirc": "Â", "Ecirc": "Ê", "Ocirc": "Ô", "ordm": "º", "ordf": "ª", "deg": "°",
    ]

    public static func decodeEntities(_ s: String) -> String {
        guard s.contains("&") else { return s }
        var out = ""
        var i = s.startIndex
        while i < s.endIndex {
            if s[i] == "&", let semi = s[i...].firstIndex(of: ";"), s.distance(from: i, to: semi) <= 10 {
                let name = String(s[s.index(after: i)..<semi])
                if name.hasPrefix("#") {
                    let num = name.dropFirst()
                    let code = num.lowercased().hasPrefix("x") ? Int(num.dropFirst(), radix: 16) : Int(num)
                    if let code, code > 0, let scalar = Unicode.Scalar(code) {
                        out.unicodeScalars.append(scalar)
                        i = s.index(after: semi)
                        continue
                    }
                } else if let v = entities[name] ?? entities[name.lowercased()] {
                    out += v
                    i = s.index(after: semi)
                    continue
                }
            }
            out.append(s[i])
            i = s.index(after: i)
        }
        return out
    }

    /// Linhas de texto (quebras em `<br>` e no fim de blocos), sem tags.
    public static func lines(_ html: String) -> [String] {
        var text = ""
        var i = html.startIndex
        while i < html.endIndex {
            if html[i] == "<", let close = html[i...].firstIndex(of: ">") {
                let tag = html[html.index(after: i)..<close].lowercased()
                let name = tag.trimmingCharacters(in: .whitespaces).split(whereSeparator: { $0 == " " || $0 == "/" || $0 == "\t" }).first.map(String.init) ?? ""
                let closing = tag.hasPrefix("/")
                let bare = closing ? String(tag.dropFirst()).trimmingCharacters(in: .whitespaces) : name
                if name == "br" || bare.hasPrefix("br") {
                    text += "\n"
                } else if closing, ["p", "div", "li", "tr", "h1", "h2", "h3", "h4", "h5", "h6", "blockquote"].contains(where: { bare.hasPrefix($0) && (bare.count == $0.count || !bare[bare.index(bare.startIndex, offsetBy: $0.count)].isLetter) }) {
                    text += "\n"
                } else if !closing, name == "li" {
                    text += "• "
                }
                i = html.index(after: close)
                continue
            }
            text.append(html[i])
            i = html.index(after: i)
        }
        return decodeEntities(text).split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.replacingOccurrences(of: "\t", with: " ").trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    public static func plainText(_ html: String) -> String { lines(html).joined(separator: "\n") }

    /// Texto do primeiro `<strong>`/`<b>` (o nome do movimento nos andamentos importados).
    public static func firstStrong(_ html: String) -> String? {
        let lower = html.lowercased()
        for tag in ["strong", "b"] {
            var search = lower.startIndex
            while let r = lower.range(of: "<\(tag)", range: search..<lower.endIndex) {
                let after = r.upperBound
                guard after < lower.endIndex else { break }
                let next = lower[after]
                if next == ">" || next == " " {
                    guard let gt = lower[after...].firstIndex(of: ">"), let end = lower.range(of: "</\(tag)>", range: gt..<lower.endIndex) else { break }
                    let startOffset = lower.distance(from: lower.startIndex, to: lower.index(after: gt))
                    let endOffset = lower.distance(from: lower.startIndex, to: end.lowerBound)
                    let s = html.index(html.startIndex, offsetBy: startOffset)
                    let e = html.index(html.startIndex, offsetBy: endOffset)
                    let inner = lines(String(html[s..<e])).joined(separator: " ").trimmingCharacters(in: .whitespaces)
                    return inner.isEmpty ? nil : inner
                }
                search = after
            }
        }
        return nil
    }

    public static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    /// HTML simples a partir do texto digitado: parágrafos por linha em branco, `<br>` nas quebras simples.
    public static func fromPlainText(_ text: String) -> String {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        let paragraphs = normalized.components(separatedBy: "\n\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        return paragraphs.map { "<p>" + $0.split(separator: "\n", omittingEmptySubsequences: false).map { escape(String($0)) }.joined(separator: "<br>") + "</p>" }.joined()
    }

    /// Texto para o editor a partir do HTML gravado (parágrafos separados por linha em branco).
    public static func toEditableText(_ html: String) -> String {
        var s = html
        for close in ["</p>", "</P>", "</div>", "</li>", "</h1>", "</h2>", "</h3>"] { s = s.replacingOccurrences(of: close, with: "\u{1}") }
        let blocks = s.components(separatedBy: "\u{1}")
        return blocks.map { lines($0).joined(separator: "\n") }.filter { !$0.isEmpty }.joined(separator: "\n\n")
    }
}

/// Andamento separado como os tribunais exibem: nome do movimento, complemento e "Movimentado por" (`parseMovement`).
public struct MatterMovementText: Sendable, Hashable {
    public let title: String
    public let body: String
    public let by: String?

    public init(html: String) {
        var lines = MatterHTML.lines(html)
        let strong = MatterHTML.firstStrong(html) ?? ""
        var by: String?
        if let last = lines.last, last.lowercased().hasPrefix("movimentado por:") {
            let value = last.dropFirst("movimentado por:".count).trimmingCharacters(in: .whitespaces)
            if !value.isEmpty {
                by = value
                lines.removeLast()
            }
        }
        let titled = !strong.isEmpty && lines.first == strong
        title = titled ? lines[0] : ""
        body = (titled ? Array(lines.dropFirst()) : lines).joined(separator: "\n")
        self.by = by
    }

    /// Tipo destacado pelo nome do movimento (Audiência, Intimação, Prazo, Decisão).
    public var kind: MatterMovementKind? { MatterMovementKind.classify(title) }
}

public enum MatterMovementKind: String, Sendable {
    case hearing = "Audiência", summons = "Intimação", deadline = "Prazo", decision = "Decisão"

    public static func classify(_ title: String) -> MatterMovementKind? {
        let name = title.folding(options: [.diacriticInsensitive], locale: Locale(identifier: "pt_BR")).uppercased()
        guard !name.isEmpty else { return nil }
        func has(_ any: [String]) -> Bool { any.contains { name.contains($0) } }
        if name.contains("AUDIENCIA") { return .hearing }
        if has(["INTIMA", "CITACAO", "CITAD", "NOTIFICA"]) { return .summons }
        if name.contains("PRAZO") { return .deadline }
        if has(["SENTENCA", "DECISAO", "DESPACHO", "ACORDAO", "JULGAD", "LIMINAR", "TUTELA", "HOMOLOG"]),
           !has(["CONCLUS", "REMETID", "REMESSA", "AGUARD"]) { return .decision }
        return nil
    }
}

/// Tempo desde a distribuição ("há 9 anos e 2 meses").
public enum MatterElapsed {
    public static func since(_ d: LocalDate, today: LocalDate = .today) -> String? {
        var months = (today.year - d.year) * 12 + (today.month - d.month) - (today.day < d.day ? 1 : 0)
        if months < 0 { return nil }
        if months == 0 { return "há menos de 1 mês" }
        let years = months / 12
        months %= 12
        let parts = [years > 0 ? "\(years) \(years == 1 ? "ano" : "anos")" : "", months > 0 ? "\(months) \(months == 1 ? "mês" : "meses")" : ""].filter { !$0.isEmpty }
        return "há " + parts.joined(separator: " e ")
    }
}

/// Percentual da API ("1.5") no formato brasileiro ("1,5%").
public enum MatterPercent {
    public static func format(_ value: String?) -> String {
        guard let value, !value.isEmpty, let d = Decimal(string: value, locale: Locale(identifier: "en_US_POSIX")) else { return "" }
        let f = NumberFormatter()
        f.locale = BR.locale
        f.numberStyle = .decimal
        f.minimumFractionDigits = 0
        f.maximumFractionDigits = 4
        return (f.string(from: d as NSDecimalNumber) ?? value) + "%"
    }

    /// Para o campo de edição ("1,5").
    public static func editable(_ value: String?) -> String {
        guard let value, !value.isEmpty, let d = Decimal(string: value, locale: Locale(identifier: "en_US_POSIX")) else { return "" }
        let f = NumberFormatter()
        f.locale = BR.locale
        f.numberStyle = .decimal
        f.usesGroupingSeparator = false
        f.maximumFractionDigits = 4
        return f.string(from: d as NSDecimalNumber) ?? value
    }
}
