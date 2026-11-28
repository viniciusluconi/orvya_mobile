import Foundation

// Suporte e chat de suporte no app (`backend/app/Modules/Support/Site/AppChatController`, `supportChat/chat.ts` do web).

/// `GET /support/chat/status`.
public struct SupportChatStatus: Decodable, Sendable, Equatable {
    public var enabled: Bool
    public var online: Bool
    public var hours: String
    public var assistant: Bool
    public var open: Bool
    /// O último telefone do chat ou o celular do perfil, só com dígitos (E.164).
    public var phone: String?
    /// A equipe da plataforma no próprio escritório só vê a prévia: não começa nem envia.
    public var preview: Bool

    public init(enabled: Bool = false, online: Bool = false, hours: String = "", assistant: Bool = false, open: Bool = false, phone: String? = nil, preview: Bool = false) {
        self.enabled = enabled
        self.online = online
        self.hours = hours
        self.assistant = assistant
        self.open = open
        self.phone = phone
        self.preview = preview
    }

    /// Campos ausentes valem como desligados (`normalizeStatus`).
    public init(from decoder: Decoder) throws {
        enum K: String, CodingKey { case enabled, online, hours, assistant, open, phone, preview }
        let c = try decoder.container(keyedBy: K.self)
        enabled = (try? c.decodeIfPresent(Bool.self, forKey: .enabled)) == true
        online = (try? c.decodeIfPresent(Bool.self, forKey: .online)) == true
        hours = ((try? c.decodeIfPresent(String.self, forKey: .hours)) ?? nil)?.trimmingCharacters(in: .whitespaces) ?? ""
        assistant = (try? c.decodeIfPresent(Bool.self, forKey: .assistant)) == true
        open = (try? c.decodeIfPresent(Bool.self, forKey: .open)) == true
        phone = ((try? c.decodeIfPresent(String.self, forKey: .phone)) ?? nil)?.nilIfBlank
        preview = (try? c.decodeIfPresent(Bool.self, forKey: .preview)) == true
    }

    /// Linha de status do cabeçalho (`statusLine`).
    public var line: (text: String, online: Bool) {
        if !enabled { return ("Atendimento por e-mail", false) }
        if online { return ("Equipe online", true) }
        if assistant { return (hours.isEmpty ? "Assistente virtual online" : "Assistente virtual online · equipe em \(hours)", true) }
        return (hours.isEmpty ? "Fora do horário" : "Fora do horário · \(hours)", false)
    }
}

public struct SupportChatMessage: Decodable, Sendable, Equatable, Identifiable, Hashable {
    public let id: String
    public let seq: Int
    /// `VISITOR`, `TEAM`, `ASSISTANT` (IA, sempre identificada) ou `SYSTEM`.
    public let author: String
    public let text: String
    public let at: Date

    public var isMine: Bool { author == "VISITOR" }
    public var isNotice: Bool { author == "SYSTEM" }

    /// Quem escreveu, como a pessoa vê (`authorLabel`).
    public var authorLabel: String? {
        switch author {
        case "TEAM": "Equipe Orvya"
        case "ASSISTANT": "Assistente virtual · IA"
        default: nil
        }
    }
}

/// `POST /support/chat` e `GET /support/chat/messages`.
public struct SupportChatThread: Decodable, Sendable, Equatable {
    public let status: String?
    public let online: Bool?
    public let typing: Bool?
    public let messages: [SupportChatMessage]

    public var closed: Bool { status == "closed" }

    public init(from decoder: Decoder) throws {
        enum K: String, CodingKey { case status, online, typing, messages }
        let c = try decoder.container(keyedBy: K.self)
        status = try c.decodeIfPresent(String.self, forKey: .status)
        online = try c.decodeIfPresent(Bool.self, forKey: .online)
        typing = try c.decodeIfPresent(Bool.self, forKey: .typing)
        // Mensagens fora do formato são descartadas, como o `isMessage` do web.
        let raw = (try? c.decodeIfPresent([FailableMessage].self, forKey: .messages)) ?? []
        messages = raw.compactMap(\.value)
    }

    private struct FailableMessage: Decodable {
        let value: SupportChatMessage?
        init(from decoder: Decoder) throws { value = try? SupportChatMessage(from: decoder) }
    }
}

/// `POST /support/chat/messages`.
public struct SupportChatSent: Decodable, Sendable, Equatable {
    public let message: SupportChatMessage
}

/// Regras do chat no cliente (`chat.ts`): texto, limites de envio e telefone.
public enum SupportChatRules {
    public static let maxText = 1000
    public static let maxLinks = 3
    public static let pollOpen: TimeInterval = 4
    public static let minGap: TimeInterval = 1.5
    public static let burstCount = 20
    public static let burstWindow: TimeInterval = 600
    public static let assistantWait: TimeInterval = 45
    public static let supportEmail = "suporte@orvya.net"
    public static let previewNotice = "Prévia da equipe do Orvya: a mensagem não é enviada."

    public static func greeting(_ name: String) -> String {
        "Olá\(name.isEmpty ? "" : ", \(name)")! Que bom ter você por aqui. Estamos prontos para ajudar no que você precisar."
    }

    public static let phoneQuestion = "Antes de começarmos, poderia nos informar o melhor telefone para contato? Assim conseguimos falar com você se a conversa for interrompida."
    public static let messageQuestion = "Muito obrigado! Agora conte para nós: como podemos ajudar você hoje?"

    public static func receivedNotice(_ status: SupportChatStatus?) -> String {
        guard let status, !status.online, !status.hours.isEmpty else { return "Recebemos a sua mensagem! A equipe já vai responder por aqui." }
        return "Recebemos a sua mensagem! A equipe atende em \(status.hours) e responde por aqui."
    }

    /// O apelido do perfil ou o primeiro nome.
    public static func callName(name: String, nickname: String?) -> String {
        if let n = nickname?.trimmingCharacters(in: .whitespaces), !n.isEmpty { return n }
        return name.trimmingCharacters(in: .whitespaces).split(separator: " ").first.map(String.init) ?? ""
    }

    /// Sem caracteres de controle (menos a quebra de linha) e sem linhas em branco demais.
    public static func cleanText(_ raw: String) -> String {
        var s = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        s = String(s.unicodeScalars.filter { $0 == "\n" || !($0.value < 0x20 || $0.value == 0x7F) }.map(Character.init))
        while s.contains("\n\n\n") { s = s.replacingOccurrences(of: "\n\n\n", with: "\n\n") }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static let linkPattern = #"\b(?:https?://|www\.)[^\s<>"]+"#

    public static func linkCount(_ text: String) -> Int {
        guard let re = try? NSRegularExpression(pattern: linkPattern, options: [.caseInsensitive]) else { return 0 }
        return re.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text))
    }

    public static func textError(_ raw: String) -> String? {
        let text = cleanText(raw)
        if text.isEmpty { return "Escreva a mensagem." }
        if text.count > maxText { return "Use no máximo \(BR.integer(maxText)) caracteres." }
        if linkCount(text) > maxLinks { return "Envie no máximo \(maxLinks) links por mensagem." }
        return nil
    }

    /// Intervalo mínimo e no máximo 20 mensagens em 10 minutos.
    public static func sendGate(history: [Date], now: Date = Date()) -> String? {
        let recent = history.filter { now.timeIntervalSince($0) < burstWindow }
        if let last = recent.last, now.timeIntervalSince(last) < minGap { return "Aguarde um instante antes de mandar outra mensagem." }
        if recent.count >= burstCount { return "Você mandou muitas mensagens seguidas. Aguarde alguns minutos para continuar." }
        return nil
    }

    /// Partes do texto com os links http/https separados (o texto nunca é interpretado como marcação).
    public struct TextPart: Sendable, Equatable {
        public let text: String
        public let url: URL?
    }

    public static func linkParts(_ text: String) -> [TextPart] {
        guard let re = try? NSRegularExpression(pattern: linkPattern, options: [.caseInsensitive]) else { return [TextPart(text: text, url: nil)] }
        var parts: [TextPart] = []
        let ns = text as NSString
        var last = 0
        for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            var raw = ns.substring(with: m.range)
            while let ch = raw.last, ".,;:!?)".contains(ch) { raw.removeLast() }
            let start = m.range.location
            if start > last { parts.append(TextPart(text: ns.substring(with: NSRange(location: last, length: start - last)), url: nil)) }
            let href = raw.lowercased().hasPrefix("www.") ? "https://\(raw)" : raw
            let url = URL(string: href).flatMap { ["http", "https"].contains($0.scheme?.lowercased() ?? "") ? $0 : nil }
            parts.append(TextPart(text: raw, url: url))
            last = start + (raw as NSString).length
        }
        if last < ns.length { parts.append(TextPart(text: ns.substring(from: last), url: nil)) }
        return parts
    }

    /// Junta as mensagens novas às da tela, sem repetir e na ordem do servidor.
    public static func merge(_ current: [SupportChatMessage], _ incoming: [SupportChatMessage]) -> [SupportChatMessage] {
        var byId: [String: SupportChatMessage] = [:]
        for m in current { byId[m.id] = m }
        for m in incoming { byId[m.id] = m }
        return byId.values.sorted { $0.seq < $1.seq }
    }

    /// Telefone em E.164, só com dígitos (`phoneE164`), ou `nil`.
    public static func phoneE164(_ input: String?) -> String? {
        let raw = (input ?? "").trimmingCharacters(in: .whitespaces)
        if raw.isEmpty { return nil }
        let international = raw.hasPrefix("+") || raw.hasPrefix("00")
        var digits = raw.filter(\.isNumber)
        if raw.hasPrefix("00") { digits = String(digits.dropFirst(2)) }
        if !international {
            while digits.hasPrefix("0") { digits.removeFirst() }
            if digits.count == 10 || digits.count == 11 { digits = "55" + digits }
        }
        if digits.hasPrefix("55"), digits.count >= 12 {
            return String(digits.dropFirst(2)).range(of: #"^[1-9][1-9](\d{8}|9\d{8})$"#, options: .regularExpression) != nil ? digits : nil
        }
        return international && digits.range(of: #"^[1-9]\d{7,14}$"#, options: .regularExpression) != nil ? digits : nil
    }

    public static func phoneError(_ raw: String) -> String? {
        if raw.trimmingCharacters(in: .whitespaces).isEmpty { return "Informe o telefone." }
        return phoneE164(raw) == nil ? "Use o DDD e o número, como (45) 99999-1234, ou + e o código do país." : nil
    }

    /// Telefone já conhecido: primeiro como brasileiro e, se não for, como internacional.
    public static func knownPhone(_ raw: String?) -> String? {
        let digits = (raw ?? "").filter(\.isNumber)
        if digits.isEmpty { return nil }
        return phoneE164(digits) ?? phoneE164("+" + digits)
    }

    /// Brasileiro como "(45) 99999-1234"; de outro país, "+" e os dígitos.
    public static func formatPhone(_ value: String?) -> String {
        let digits = (value ?? "").filter(\.isNumber)
        if digits.isEmpty { return "" }
        if digits.hasPrefix("55"), digits.count == 12 || digits.count == 13 { return BR.phone(String(digits.dropFirst(2))) }
        return "+" + digits
    }
}
