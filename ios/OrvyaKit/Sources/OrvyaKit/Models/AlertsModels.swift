import Foundation

// Notificações (`backend/app/Modules/Alerts`).

/// Categorias dos avisos (`ALERT_CATEGORIES`), na ordem das abas do web.
public enum AlertCategory: String, Sendable, CaseIterable, Codable {
    case publication = "PUBLICATION", movement = "MOVEMENT", lawsuit = "LAWSUIT", task = "TASK", calendar = "CALENDAR"
    case financial = "FINANCIAL", customerPortal = "CUSTOMER_PORTAL", integration = "INTEGRATION", other = "OTHER"

    public var label: String {
        switch self {
        case .publication: "Publicações"
        case .movement: "Andamentos"
        case .lawsuit: "Processos"
        case .task: "Tarefas"
        case .calendar: "Agenda"
        case .financial: "Financeiro"
        case .customerPortal: "Portal do Cliente"
        case .integration: "Integração"
        case .other: "Outros"
        }
    }
}

/// Sugestão de audiência detectada num andamento (`MovementHearingSuggestion`).
public struct HearingSuggestion: Decodable, Sendable, Hashable, Identifiable {
    public struct Candidate: Decodable, Sendable, Hashable, Identifiable {
        public let id: String
        public let title: String
        public let startAt: Date?
        public let canApply: Bool
    }

    public let movementId: String
    /// SCHEDULED, RESCHEDULED ou CANCELED.
    public let event: String
    public let title: String
    public let date: LocalDate?
    /// "HH:mm".
    public let time: String?
    public let previousDate: LocalDate?
    public let previousTime: String?
    public let modality: String?
    public let location: String?
    public let courthouse: String?
    public let courtRoom: String?
    public let meetingUrl: String?
    public let rule: String?
    public let confidence: Double
    public let excerpt: String?
    /// CREATE, RESCHEDULE ou CANCEL.
    public let action: String
    public let activities: [Candidate]
    public let canApply: Bool
    /// UP, DOWN ou `nil`.
    public let feedback: String?

    public var id: String { movementId }

    /// Abaixo disto (já ajustada pelos votos) a sugestão pede conferência.
    public var isLowConfidence: Bool { confidence < 0.5 && feedback != "UP" }

    public var actionLabel: String {
        switch action {
        case "CREATE": "Criar audiência"
        case "RESCHEDULE": "Redesignar audiência"
        case "CANCEL": "Cancelar audiência"
        default: action
        }
    }

    public var eventLabel: String {
        switch event {
        case "SCHEDULED": "Audiência agendada"
        case "RESCHEDULED": "Audiência redesignada"
        case "CANCELED": "Audiência cancelada"
        default: event
        }
    }

    /// "Criar audiência · 10/12/2026 · 14:00 · Virtual".
    public var summary: String {
        [actionLabel, date.map { BR.date($0) }, time, modality.map(ActivityModality.label)].compactMap { $0 }.joined(separator: " · ")
    }
}

public struct AlertMatterRef: Decodable, Sendable, Hashable, Identifiable {
    public let id: String
    public let title: String
    public let cnjNumber: String?
}

public struct AlertItem: Decodable, Sendable, Hashable, Identifiable {
    public let id: String
    /// Texto da categoria (`AlertCategory(rawValue:)` para os conhecidos).
    public let category: String
    public let important: Bool
    public let title: String
    public let body: String?
    /// Rota da web (`/app/matters/{id}`, `/app/workspace?activity=ID`).
    public let link: String?
    public let readAt: Date?
    public let createdAt: Date
    public let movementMatterId: String?
    public let contextLabel: String?
    public let matter: AlertMatterRef?
    public let hearingSuggestions: [HearingSuggestion]

    enum CodingKeys: String, CodingKey {
        case id, category, important, title, body, link, readAt, createdAt, movementMatterId, contextLabel, matter, hearingSuggestions
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        category = try c.decodeIfPresent(String.self, forKey: .category) ?? AlertCategory.other.rawValue
        important = try c.decodeIfPresent(Bool.self, forKey: .important) ?? false
        title = try c.decode(String.self, forKey: .title)
        body = try c.decodeIfPresent(String.self, forKey: .body)
        link = try c.decodeIfPresent(String.self, forKey: .link)
        readAt = try c.decodeIfPresent(Date.self, forKey: .readAt)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        movementMatterId = try c.decodeIfPresent(String.self, forKey: .movementMatterId)
        contextLabel = try c.decodeIfPresent(String.self, forKey: .contextLabel)
        matter = try c.decodeIfPresent(AlertMatterRef.self, forKey: .matter)
        hearingSuggestions = try c.decodeIfPresent([HearingSuggestion].self, forKey: .hearingSuggestions) ?? []
    }

    private init(copy base: AlertItem, readAt: Date?, important: Bool) {
        id = base.id
        category = base.category
        self.important = important
        title = base.title
        body = base.body
        link = base.link
        self.readAt = readAt
        createdAt = base.createdAt
        movementMatterId = base.movementMatterId
        contextLabel = base.contextLabel
        matter = base.matter
        hearingSuggestions = base.hearingSuggestions
    }

    /// Este aviso com a leitura e a importância devolvidas pelo servidor (as respostas de marcar não trazem
    /// o vínculo nem as sugestões decoradas da lista).
    public func applying(_ server: AlertItem) -> AlertItem {
        AlertItem(copy: self, readAt: server.readAt, important: server.important)
    }

    public var isUnread: Bool { readAt == nil }
    public var categoryValue: AlertCategory { AlertCategory(rawValue: category) ?? .other }

    /// Vínculo exibido abaixo do título: contexto, número CNJ e título do processo, sem repetir (`alertContextLabel`).
    public var contextText: String? {
        var parts: [String] = []
        for p in [contextLabel == matter?.title ? nil : contextLabel, matter?.cnjNumber.map { BR.cnj($0) }, matter?.title] {
            guard let t = p?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { continue }
            let formatted = AlertItem.formatText(t)
            if !parts.contains(formatted) { parts.append(formatted) }
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Números CNJ (20 dígitos) embutidos no texto ficam formatados.
    public static func formatText(_ text: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: "\\b\\d{20}\\b") else { return text }
        let ns = text as NSString
        var out = text
        for m in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).reversed() {
            let raw = ns.substring(with: m.range)
            if let r = Range(m.range, in: out) { out.replaceSubrange(r, with: BR.cnj(raw)) }
        }
        return out
    }
}

public struct AlertCounts: Decodable, Sendable, Hashable {
    public let unread: Int
    public let important: Int
    public let byCategory: [String: Int]

    public init(unread: Int, important: Int, byCategory: [String: Int]) {
        self.unread = unread
        self.important = important
        self.byCategory = byCategory
    }
}

/// Filtros de `GET /alerts`.
public struct AlertListQuery: Sendable, Hashable {
    public enum ReadFilter: Sendable, Hashable { case all, unread, read }

    public var category: AlertCategory?
    public var importantOnly = false
    public var read: ReadFilter = .unread
    public var limit = 30
    public var cursor: String?

    public init(category: AlertCategory? = nil, importantOnly: Bool = false, read: ReadFilter = .unread, limit: Int = 30, cursor: String? = nil) {
        self.category = category
        self.importantOnly = importantOnly
        self.read = read
        self.limit = limit
        self.cursor = cursor
    }

    public var queryItems: [URLQueryItem] {
        var q = Query()
        q.add("category", category?.rawValue)
        if importantOnly { q.add("important", true) }
        switch read {
        case .unread: q.add("unread", true)
        case .read: q.add("read", true)
        case .all: break
        }
        q.add("limit", limit)
        q.add("cursor", cursor)
        return q.items
    }
}

public struct AlertBulkResult: Decodable, Sendable {
    public let updated: Int
}

public struct HearingFeedbackResult: Decodable, Sendable {
    public let ok: Bool
    public let vote: String?
}

public struct AlertsMatterHearingSuggestions: Decodable, Sendable {
    public let items: [HearingSuggestion]

    enum CodingKeys: String, CodingKey { case items }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // O serviço devolve um mapa por andamento (objeto) ou lista vazia.
        if let list = try? c.decode([HearingSuggestion].self, forKey: .items) {
            items = list
        } else if let map = try? c.decode([String: HearingSuggestion].self, forKey: .items) {
            items = map.values.sorted { ($0.date?.iso ?? "") > ($1.date?.iso ?? "") }
        } else {
            items = []
        }
    }
}
