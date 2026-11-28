import Foundation

// Business Intelligence (`/dashboards/...`): números limitados pela visibilidade do membro.

/// Contagem por tipo de atividade (`Totals`).
public struct DashboardTotals: Decodable, Sendable, Hashable {
    public let task: Int
    public let event: Int
    public let deadline: Int
    public let hearing: Int
    public let total: Int

    enum CodingKeys: String, CodingKey {
        case task = "TASK", event = "EVENT", deadline = "DEADLINE", hearing = "HEARING", total
    }

    public init(task: Int = 0, event: Int = 0, deadline: Int = 0, hearing: Int = 0, total: Int = 0) {
        self.task = task
        self.event = event
        self.deadline = deadline
        self.hearing = hearing
        self.total = total
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        task = c.calcIntIfPresent(.task) ?? 0
        event = c.calcIntIfPresent(.event) ?? 0
        deadline = c.calcIntIfPresent(.deadline) ?? 0
        hearing = c.calcIntIfPresent(.hearing) ?? 0
        total = c.calcIntIfPresent(.total) ?? 0
    }

    /// Valor por tipo, na ordem do web (prazos, audiências, eventos, tarefas).
    public func value(_ type: DashboardActivityType) -> Int {
        switch type {
        case .deadline: deadline
        case .hearing: hearing
        case .event: event
        case .task: task
        }
    }
}

public enum DashboardActivityType: String, Sendable, CaseIterable, Identifiable {
    case deadline = "DEADLINE", hearing = "HEARING", event = "EVENT", task = "TASK"
    public var id: String { rawValue }

    public var plural: String {
        switch self {
        case .deadline: "Prazos"
        case .hearing: "Audiências"
        case .event: "Eventos"
        case .task: "Tarefas"
        }
    }

    public var singular: String {
        switch self {
        case .deadline: "Prazo"
        case .hearing: "Audiência"
        case .event: "Evento"
        case .task: "Tarefa"
        }
    }
}

/// Atividades por responsável e tipo (`ByResp`).
public struct DashboardByResponsible: Decodable, Sendable, Hashable, Identifiable {
    public let userId: String
    public let name: String
    public let totals: DashboardTotals
    public var id: String { userId }

    enum CodingKeys: String, CodingKey { case userId, name }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        userId = (try? c.decode(String.self, forKey: .userId)) ?? UUID().uuidString
        name = (try? c.decode(String.self, forKey: .name)) ?? ""
        totals = try DashboardTotals(from: decoder)
    }
}

public struct DashboardBucket: Decodable, Sendable, Hashable, Identifiable {
    public let key: String
    public let label: String
    public let count: Int
    public var id: String { key }

    enum CodingKeys: String, CodingKey { case key, label, count }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = (try? c.decode(String.self, forKey: .key)) ?? UUID().uuidString
        label = (try? c.decode(String.self, forKey: .label)) ?? ""
        count = c.calcIntIfPresent(.count) ?? 0
    }
}

public struct DashboardMonthVariation: Decodable, Sendable, Hashable, Identifiable {
    public let key: String
    public let label: String
    public let count: Int
    /// Variação percentual sobre o mês anterior.
    public let variation: Double
    public var id: String { key }

    enum CodingKeys: String, CodingKey { case key, label, count, variation }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = (try? c.decode(String.self, forKey: .key)) ?? UUID().uuidString
        label = (try? c.decode(String.self, forKey: .label)) ?? ""
        count = c.calcIntIfPresent(.count) ?? 0
        variation = (try? c.decode(Double.self, forKey: .variation)) ?? 0
    }
}

/// `GET /dashboards/overview?period=30|60|90&clientId=`.
public struct DashboardOverview: Decodable, Sendable, Hashable {
    public struct Overdue: Decodable, Sendable, Hashable {
        public let totals: DashboardTotals
        public let byResponsible: [DashboardByResponsible]
    }

    public struct Movement: Decodable, Sendable, Hashable {
        public let periodDays: Int
        public let active: Int
        public let withMovement: Int
        public let withoutMovement: Int
        public let weekly: [DashboardBucket]
        public let monthly: [DashboardBucket]

        enum CodingKeys: String, CodingKey { case periodDays, active, withMovement, withoutMovement, weekly, monthly }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            periodDays = c.calcIntIfPresent(.periodDays) ?? 30
            active = c.calcIntIfPresent(.active) ?? 0
            withMovement = c.calcIntIfPresent(.withMovement) ?? 0
            withoutMovement = c.calcIntIfPresent(.withoutMovement) ?? 0
            weekly = (try? c.decode([DashboardBucket].self, forKey: .weekly)) ?? []
            monthly = (try? c.decode([DashboardBucket].self, forKey: .monthly)) ?? []
        }
    }

    public struct Matters: Decodable, Sendable, Hashable {
        public let months: [DashboardMonthVariation]
        public let current: Int
        public let variation: Double
        public let lawsuits: Int
        public let cases: Int

        enum CodingKeys: String, CodingKey { case months, current, variation, lawsuits, cases }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            months = (try? c.decode([DashboardMonthVariation].self, forKey: .months)) ?? []
            current = c.calcIntIfPresent(.current) ?? 0
            variation = (try? c.decode(Double.self, forKey: .variation)) ?? 0
            lawsuits = c.calcIntIfPresent(.lawsuits) ?? 0
            cases = c.calcIntIfPresent(.cases) ?? 0
        }
    }

    public let updatedAt: Date?
    public let overdue: Overdue
    public let movement: Movement
    public let matters: Matters
}

public struct DashboardPeriodLabel: Decodable, Sendable, Hashable {
    public let label: String
}

public struct DashboardPersonCount: Decodable, Sendable, Hashable, Identifiable {
    public let userId: String
    public let name: String
    public let count: Int
    public let pct: Double?
    public var id: String { userId }

    enum CodingKeys: String, CodingKey { case userId, name, count, pct }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        userId = (try? c.decode(String.self, forKey: .userId)) ?? UUID().uuidString
        name = (try? c.decode(String.self, forKey: .name)) ?? ""
        count = c.calcIntIfPresent(.count) ?? 0
        pct = try? c.decodeIfPresent(Double.self, forKey: .pct)
    }
}

public struct DashboardCreatedClosed: Decodable, Sendable, Hashable, Identifiable {
    public let key: String
    public let label: String
    public let created: Int
    public let closed: Int
    public var id: String { key }

    enum CodingKeys: String, CodingKey { case key, label, created, closed }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = (try? c.decode(String.self, forKey: .key)) ?? UUID().uuidString
        label = (try? c.decode(String.self, forKey: .label)) ?? ""
        created = c.calcIntIfPresent(.created) ?? 0
        closed = c.calcIntIfPresent(.closed) ?? 0
    }
}

/// `GET /dashboards/strategic?period=&responsibleIds=a,b`.
public struct DashboardStrategic: Decodable, Sendable, Hashable {
    public struct MovementByResponsible: Decodable, Sendable, Hashable {
        public let insufficient: Bool
        public let minimum: Int
        public let items: [DashboardPersonCount]
    }

    public struct ByResponsibleBlock: Decodable, Sendable, Hashable {
        public let totals: DashboardTotals
        public let items: [DashboardByResponsible]
    }

    public struct ActiveMatters: Decodable, Sendable, Hashable {
        public let total: Int
        public let items: [DashboardPersonCount]
    }

    public let updatedAt: Date?
    public let period: DashboardPeriodLabel
    public let movementByResponsible: MovementByResponsible
    public let toDoByResponsible: ByResponsibleBlock
    public let activeMattersByResponsible: ActiveMatters
    public let doneByResponsible: ByResponsibleBlock
    public let mattersCreatedClosed: [DashboardCreatedClosed]
}

public struct DashboardPersonalMonth: Decodable, Sendable, Hashable, Identifiable {
    public let key: String
    public let label: String
    public let totals: DashboardTotals
    public var id: String { key }

    enum CodingKeys: String, CodingKey { case key, label }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = (try? c.decode(String.self, forKey: .key)) ?? UUID().uuidString
        label = (try? c.decode(String.self, forKey: .label)) ?? ""
        totals = try DashboardTotals(from: decoder)
    }
}

/// `GET /dashboards/personal`.
public struct DashboardPersonal: Decodable, Sendable, Hashable {
    public let updatedAt: Date?
    public let months: [DashboardPersonalMonth]
    public let totals: DashboardTotals
}

/// `GET /dashboards/activities?period=&responsibleIds=`.
public struct DashboardActivities: Decodable, Sendable, Hashable {
    public struct Block: Decodable, Sendable, Hashable {
        public let totals: DashboardTotals
        public let byResponsible: [DashboardByResponsible]
    }

    public let updatedAt: Date?
    public let period: DashboardPeriodLabel
    public let toDo: Block
    public let done: Block
}

public enum DashboardPeriod: String, Sendable, CaseIterable, Identifiable {
    case week, month, next30, last30, last90, year
    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .week: "Esta semana"
        case .month: "Este mês"
        case .next30: "Próximos 30 dias"
        case .last30: "Últimos 30 dias"
        case .last90: "Últimos 90 dias"
        case .year: "Este ano"
        }
    }
}
