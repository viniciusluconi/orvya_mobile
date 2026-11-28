import Foundation

// Workflows: modelos de atividades aplicados na conclusão da publicação (módulo Workflows do backend).

/// Data base da etapa (`WORKFLOW_BASE_DATE_LABEL`).
public enum WorkflowBaseDate: String, Codable, Sendable, CaseIterable, Hashable {
    case activityDate = "ACTIVITY_DATE", creationDate = "CREATION_DATE"

    public var label: String {
        switch self {
        case .activityDate: "data da atividade"
        case .creationDate: "data da criação"
        }
    }
}

/// Responsável pela atividade criada (`WORKFLOW_RESPONSIBLE_LABEL`).
public enum WorkflowResponsibleMode: String, Codable, Sendable, CaseIterable, Hashable {
    case creator = "CREATOR", activityResponsible = "ACTIVITY_RESPONSIBLE", specificUser = "SPECIFIC_USER"

    public var label: String {
        switch self {
        case .creator: "Criador da tarefa"
        case .activityResponsible: "Responsável pela atividade"
        case .specificUser: "Uma pessoa específica"
        }
    }
}

/// Prioridades (`PRIORITY_LABEL`), na ordem das listas de escolha.
public enum WorkflowPriority {
    public static let levels = [3, 2, 1, 0]

    public static func label(_ level: Int) -> String {
        switch level {
        case 1: "Baixa"
        case 2: "Média"
        case 3: "Alta"
        default: "Sem prioridade"
        }
    }
}

/// Etapa do workflow (`sign`, `days`, `businessDays` e `baseDate` dão a data; o resto, a atividade criada).
public struct WorkflowStep: Codable, Sendable, Hashable {
    public var id: String?
    public var position: Int?
    public var type: String
    public var title: String
    public var sign: Int
    public var days: Int
    public var businessDays: Bool
    public var baseDate: String
    public var priority: Int
    public var responsibleMode: String
    public var responsibleUserId: String?

    public init(id: String? = nil, type: ActivityType = .task, title: String = "", sign: Int = 1, days: Int = 0, businessDays: Bool = true,
                baseDate: WorkflowBaseDate = .activityDate, priority: Int = 0, responsibleMode: WorkflowResponsibleMode = .activityResponsible,
                responsibleUserId: String? = nil) {
        self.id = id
        position = nil
        self.type = type.rawValue
        self.title = title
        self.sign = sign
        self.days = days
        self.businessDays = businessDays
        self.baseDate = baseDate.rawValue
        self.priority = priority
        self.responsibleMode = responsibleMode.rawValue
        self.responsibleUserId = responsibleUserId
    }

    enum CodingKeys: String, CodingKey {
        case id, position, type, title, sign, days, businessDays, baseDate, priority, responsibleMode, responsibleUserId
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id)
        position = try c.decodeIfPresent(Int.self, forKey: .position)
        type = try c.decodeIfPresent(String.self, forKey: .type) ?? ActivityType.task.rawValue
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        sign = try c.decodeIfPresent(Int.self, forKey: .sign) ?? 1
        days = try c.decodeIfPresent(Int.self, forKey: .days) ?? 0
        businessDays = try c.decodeIfPresent(Bool.self, forKey: .businessDays) ?? true
        baseDate = try c.decodeIfPresent(String.self, forKey: .baseDate) ?? WorkflowBaseDate.activityDate.rawValue
        priority = try c.decodeIfPresent(Int.self, forKey: .priority) ?? 0
        responsibleMode = try c.decodeIfPresent(String.self, forKey: .responsibleMode) ?? WorkflowResponsibleMode.activityResponsible.rawValue
        responsibleUserId = try c.decodeIfPresent(String.self, forKey: .responsibleUserId)
    }

    /// Corpo enviado em `steps[]` (sem `position`, que o servidor recalcula pela ordem).
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(id, forKey: .id)
        try c.encode(type, forKey: .type)
        try c.encode(title, forKey: .title)
        try c.encode(sign >= 0 ? 1 : -1, forKey: .sign)
        try c.encode(days, forKey: .days)
        try c.encode(businessDays, forKey: .businessDays)
        try c.encode(baseDate, forKey: .baseDate)
        try c.encode(priority, forKey: .priority)
        try c.encode(responsibleMode, forKey: .responsibleMode)
        if responsibleMode == WorkflowResponsibleMode.specificUser.rawValue, let responsibleUserId {
            try c.encode(responsibleUserId, forKey: .responsibleUserId)
        } else {
            try c.encodeNil(forKey: .responsibleUserId)
        }
    }

    public var baseDateValue: WorkflowBaseDate { WorkflowBaseDate(rawValue: baseDate) ?? .activityDate }
    public var responsibleModeValue: WorkflowResponsibleMode { WorkflowResponsibleMode(rawValue: responsibleMode) ?? .activityResponsible }
    public var activityType: ActivityType { ActivityType(rawValue: type) ?? .task }

    /// "Somar 5 dias úteis à data da atividade" (`ruleText` do web).
    public var ruleText: String {
        if days == 0 { return baseDateValue == .creationDate ? "Na data da criação" : "Na data da atividade" }
        let unit = businessDays ? (days == 1 ? "dia útil" : "dias úteis") : (days == 1 ? "dia corrido" : "dias corridos")
        return "\(sign > 0 ? "Somar" : "Subtrair") \(days) \(unit) \(sign > 0 ? "à" : "da") \(baseDateValue.label)"
    }

    /// Conferência local do editor (`workflowStepSchema`).
    public var validationErrors: [String: String] {
        var e: [String: String] = [:]
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { e["title"] = "Obrigatório" } else if t.count > 500 { e["title"] = "Máximo de 500 caracteres" }
        if days < 0 { e["days"] = "Mínimo 0" } else if days > 3650 { e["days"] = "Máximo de 3650" }
        if responsibleModeValue == .specificUser, responsibleUserId?.isEmpty != false { e["responsibleUserId"] = "Obrigatório" }
        return e
    }
}

/// Workflow (`GET /workflows` traz `stepCount`; `GET /workflows/{id}` traz o registro com as etapas).
public struct Workflow: Decodable, Sendable, Hashable, Identifiable {
    public let id: String
    public let title: String
    public let description: String?
    public let createdAt: Date?
    public let stepCount: Int?
    public let steps: [WorkflowStep]

    enum CodingKeys: String, CodingKey { case id, title, description, createdAt, stepCount, steps }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        description = try c.decodeIfPresent(String.self, forKey: .description)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt)
        stepCount = try c.decodeIfPresent(Int.self, forKey: .stepCount)
        steps = try c.decodeIfPresent([WorkflowStep].self, forKey: .steps) ?? []
    }

    public var activityCount: Int { stepCount ?? steps.count }
}

/// Corpo de `POST /workflows` e `PUT /workflows/{id}`.
public struct WorkflowInput: Encodable, Sendable, Hashable {
    public var title: String
    public var description: String?
    public var steps: [WorkflowStep]

    public init(title: String, description: String?, steps: [WorkflowStep]) {
        self.title = title
        self.description = description
        self.steps = steps
    }

    enum CodingKeys: String, CodingKey { case title, description, steps }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(title, forKey: .title)
        if let d = description?.nilIfBlank { try c.encode(d, forKey: .description) } else { try c.encodeNil(forKey: .description) }
        try c.encode(steps, forKey: .steps)
    }

    /// Conferência local (`workflowSchema`): título 1–116, descrição até 256, até 100 etapas válidas.
    public var validationErrors: [String: String] {
        var e: [String: String] = [:]
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { e["title"] = "Obrigatório" } else if t.count > 116 { e["title"] = "Máximo de 116 caracteres" }
        if (description ?? "").trimmingCharacters(in: .whitespacesAndNewlines).count > 256 { e["description"] = "Máximo de 256 caracteres" }
        if steps.count > 100 { e["steps"] = "Máximo de 100 atividades" }
        for (i, s) in steps.enumerated() { for (k, v) in s.validationErrors { e["steps.\(i).\(k)"] = v } }
        return e
    }
}

/// Simulação de datas do rascunho (`POST /workflows/preview`).
public struct WorkflowDraftPreview: Decodable, Sendable, Hashable {
    public let baseDate: String?
    public let dates: [String]

    public var localDates: [LocalDate?] { dates.map { LocalDate(iso: $0) } }
}

/// Etapa com a data simulada (`POST /workflows/{id}/preview`).
public struct WorkflowPreviewStep: Decodable, Sendable, Hashable {
    public let step: WorkflowStep
    public let date: LocalDate?

    enum CodingKeys: String, CodingKey { case date }

    public init(from decoder: Decoder) throws {
        step = try WorkflowStep(from: decoder)
        let c = try decoder.container(keyedBy: CodingKeys.self)
        date = try c.decodeIfPresent(LocalDate.self, forKey: .date)
    }
}

public struct WorkflowPreview: Decodable, Sendable, Hashable {
    public let baseDate: String?
    public let steps: [WorkflowPreviewStep]
}
