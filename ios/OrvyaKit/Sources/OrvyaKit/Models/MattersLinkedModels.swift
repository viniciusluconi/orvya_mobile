import Foundation

// Itens de outros módulos exibidos dentro do processo (abas Atividades, Documentos e Financeiro, atendimentos,
// sugestões de audiência). Só os campos que as telas do processo usam; prefixo `Matter` para não colidir.

// MARK: - Atividades do processo (GET /activities?matterId=)

public struct MatterActivityRow: Decodable, Sendable, Identifiable, Hashable {
    public struct Team: Decodable, Sendable, Hashable {
        public let id: String
        public let name: String
    }

    public let id: String
    public let type: String
    public let title: String
    public let description: String?
    public let status: String
    public let priority: Int?
    public let startAt: Date?
    public let endAt: Date?
    public let allDay: Bool?
    public let dueDate: LocalDate?
    public let location: String?
    public let responsibleId: String?
    public let responsibleTeamId: String?
    public let responsibleTeam: Team?
    public let createdById: String?
    public let participantIds: [String]?
    public let overdue: Bool?
    public let completedAt: Date?
    public let sourceMovementId: String?

    public var activityType: ActivityType? { ActivityType(rawValue: type) }

    public var ref: ActivityRef? {
        guard let t = activityType else { return nil }
        return ActivityRef(type: t, createdById: createdById ?? "", responsibleId: responsibleId, responsibleTeamId: responsibleTeamId, participantIds: participantIds ?? [])
    }
}

public enum MatterActivityLabels {
    public static let statuses: [(value: String, label: String)] = [
        ("ALL", "Todas"), ("OPEN", "Em aberto"), ("OVERDUE", "Vencidas"), ("DONE", "Concluídas"), ("CANCELED", "Canceladas"),
    ]
    public static let priorities: [(value: Int, label: String)] = [(3, "Alta"), (2, "Média"), (1, "Baixa"), (0, "Sem prioridade")]
    public static let sorts: [(value: String, label: String)] = [
        ("dueDate:asc", "Data: próximas primeiro"), ("priority:desc", "Prioridade: alta primeiro"), ("createdAt:desc", "Mais recentes"),
    ]
    public static let modalities: [(value: String, label: String)] = [
        ("PRESENCIAL", "Presencial"), ("VIRTUAL", "Virtual"), ("HIBRIDO", "Híbrido"), ("NAO_SE_APLICA", "Não se aplica"),
    ]

    public static func status(_ v: String) -> String {
        switch v {
        case "OPEN": "Em aberto"
        case "DONE": "Concluída"
        case "CANCELED": "Cancelada"
        default: v
        }
    }

    public static func type(_ v: String) -> String { ActivityType(rawValue: v)?.label ?? v }
}

/// Filtros da aba Atividades do processo.
public struct MatterActivityQuery: Sendable, Hashable {
    public var status = "ALL"
    public var type: String?
    public var priority: Int?
    public var from: LocalDate?
    public var to: LocalDate?
    public var q = ""
    public var sort = "dueDate:asc"

    public init() {}

    public var isFiltering: Bool { status != "ALL" || type != nil || priority != nil || from != nil || to != nil || !q.trimmingCharacters(in: .whitespaces).isEmpty }
}

/// Título tabelado das atividades (`GET /activity-title-items/{type}`).
public struct MatterActivityTitleItem: Decodable, Sendable, Identifiable, Hashable {
    public let id: String
    public let type: String?
    public let name: String
    public let defaultDescription: String?
}

/// Lista de tarefas do usuário (`GET /task-lists`).
public struct MatterTaskList: Decodable, Sendable, Identifiable, Hashable {
    public let id: String
    public let name: String
    public let isDefault: Bool?
}

/// Corpo de `POST /activities` com o processo (e o andamento de origem) já vinculados.
public struct MatterActivityInput: Encodable, Sendable, Equatable {
    public var type: String
    public var title: String
    public var titleItemId: String
    public var description: String?
    public var priority: Int
    public var startAt: Date?
    public var endAt: Date?
    public var allDay: Bool
    public var dueDate: LocalDate?
    public var location: String?
    public var modality: String?
    public var courthouse: String?
    public var courtRoom: String?
    public var meetingUrl: String?
    public var responsibleId: String?
    public var responsibleTeamId: String?
    public var participantIds: [String]
    public var taskListId: String?
    public var matterId: String
    public var sourceMovementId: String?

    public init(type: String, title: String, titleItemId: String, description: String? = nil, priority: Int = 0, startAt: Date? = nil, endAt: Date? = nil,
                allDay: Bool = false, dueDate: LocalDate? = nil, location: String? = nil, modality: String? = nil, courthouse: String? = nil,
                courtRoom: String? = nil, meetingUrl: String? = nil, responsibleId: String? = nil, responsibleTeamId: String? = nil,
                participantIds: [String] = [], taskListId: String? = nil, matterId: String, sourceMovementId: String? = nil) {
        self.type = type
        self.title = title
        self.titleItemId = titleItemId
        self.description = description
        self.priority = priority
        self.startAt = startAt
        self.endAt = endAt
        self.allDay = allDay
        self.dueDate = dueDate
        self.location = location
        self.modality = modality
        self.courthouse = courthouse
        self.courtRoom = courtRoom
        self.meetingUrl = meetingUrl
        self.responsibleId = responsibleId
        self.responsibleTeamId = responsibleTeamId
        self.participantIds = participantIds
        self.taskListId = taskListId
        self.matterId = matterId
        self.sourceMovementId = sourceMovementId
    }

    enum CodingKeys: String, CodingKey {
        case type, title, titleItemId, description, priority, startAt, endAt, allDay, dueDate, location, modality, courthouse, courtRoom, meetingUrl
        case responsibleId, responsibleTeamId, participantIds, taskListId, matterId, sourceMovementId
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(type, forKey: .type)
        try c.encode(title, forKey: .title)
        try c.encode(titleItemId, forKey: .titleItemId)
        try c.encodeIfPresent(description?.nilIfBlank, forKey: .description)
        try c.encode(priority, forKey: .priority)
        try c.encode(startAt, forKey: .startAt)
        try c.encode(endAt, forKey: .endAt)
        try c.encode(allDay, forKey: .allDay)
        try c.encode(dueDate, forKey: .dueDate)
        try c.encode(location?.nilIfBlank, forKey: .location)
        try c.encode(modality, forKey: .modality)
        try c.encode(courthouse?.nilIfBlank, forKey: .courthouse)
        try c.encode(courtRoom?.nilIfBlank, forKey: .courtRoom)
        try c.encode(meetingUrl?.nilIfBlank, forKey: .meetingUrl)
        try c.encode(responsibleId, forKey: .responsibleId)
        try c.encode(responsibleTeamId, forKey: .responsibleTeamId)
        try c.encode(participantIds, forKey: .participantIds)
        try c.encode(taskListId, forKey: .taskListId)
        try c.encode(matterId, forKey: .matterId)
        try c.encode(sourceMovementId, forKey: .sourceMovementId)
    }
}

/// Registro (RECORD) do processo: `POST /activities/records`.
public struct MatterRecordInput: Encodable, Sendable, Equatable {
    public var contentHtml: String
    public var matterId: String
    public var responsibleId: String?
    public var date: LocalDate
    public var time: String?

    public init(contentHtml: String, matterId: String, responsibleId: String?, date: LocalDate, time: String?) {
        self.contentHtml = contentHtml
        self.matterId = matterId
        self.responsibleId = responsibleId
        self.date = date
        self.time = time
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(contentHtml, forKey: .contentHtml)
        try c.encode(matterId, forKey: .matterId)
        try c.encode(responsibleId, forKey: .responsibleId)
        try c.encode(date, forKey: .date)
        try c.encode(time, forKey: .time)
    }

    enum CodingKeys: String, CodingKey { case contentHtml, matterId, responsibleId, date, time }
}

/// Resposta mínima das mutações de atividade (detalhe completo fica com o módulo de Atividades).
public struct MatterActivityCreated: Decodable, Sendable, Hashable {
    public let id: String
    public let type: String
    public let title: String
}

// MARK: - Documentos do processo

public struct MatterDocumentRow: Decodable, Sendable, Identifiable, Hashable {
    public struct TemplateRef: Decodable, Sendable, Hashable {
        public let id: String
        public let title: String
    }

    public let id: String
    /// `FILE`, `LINK` ou `STANDARD`.
    public let kind: String
    public let description: String
    public let url: String?
    public let fileName: String?
    public let mimeType: String?
    public let sizeBytes: Int?
    public let template: TemplateRef?
    public let responsibleId: String?
    public let createdById: String?
    public let shareWithClient: Bool?
    public let canEdit: Bool?
    public let createdAt: Date?
    public let updatedAt: Date?

    public var isLink: Bool { kind == "LINK" }
}

public enum MatterDocumentLabels {
    public static let kinds: [(value: String, label: String)] = [("FILE", "Arquivo"), ("LINK", "Link"), ("STANDARD", "Documento padrão")]
    public static func kind(_ v: String) -> String { kinds.first { $0.value == v }?.label ?? v }
}

/// Modelo de documento (`GET /document-templates`).
public struct MatterDocumentTemplate: Decodable, Sendable, Identifiable, Hashable {
    public struct Variable: Decodable, Sendable, Hashable, Identifiable {
        public let name: String
        public let label: String
        public var id: String { name }
    }

    public let id: String
    public let title: String
    public let fileName: String?
    public let storageKey: String?
    public let customVariables: [Variable]?

    public var isWord: Bool { storageKey?.isEmpty == false }

    enum CodingKeys: String, CodingKey { case id, title, fileName, storageKey, customVariables }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        fileName = try c.decodeIfPresent(String.self, forKey: .fileName)
        storageKey = try c.decodeIfPresent(String.self, forKey: .storageKey)
        // A coluna é JSON livre: só os pares nome/rótulo válidos contam (`readCustomVariables`).
        customVariables = (try? c.decodeIfPresent([Variable].self, forKey: .customVariables)) ?? nil
    }
}

public struct MatterDocumentCapabilities: Decodable, Sendable, Hashable {
    public let pdfAvailable: Bool
}

/// Corpo de `POST /documents/generated`.
public struct MatterGenerateDocumentInput: Encodable, Sendable, Equatable {
    public var templateId: String
    public var title: String
    public var matterId: String
    public var contactId: String?
    public var responsibleId: String
    public var format: String
    public var customValues: [String: String]

    public init(templateId: String, title: String, matterId: String, contactId: String?, responsibleId: String, format: String, customValues: [String: String]) {
        self.templateId = templateId
        self.title = title
        self.matterId = matterId
        self.contactId = contactId
        self.responsibleId = responsibleId
        self.format = format
        self.customValues = customValues
    }
}

// MARK: - Atendimentos do processo

public struct MatterConsultationRow: Decodable, Sendable, Identifiable, Hashable {
    public let id: String
    public let subject: String
    public let status: String?
    public let lastNoteAt: Date?
    public let notesCount: Int?
    public let createdAt: Date?
}

/// Corpo de `POST /consultations` vinculado ao processo.
public struct MatterConsultationInput: Encodable, Sendable, Equatable {
    public var clientIds: [String]
    public var subject: String
    public var matterId: String
    public var responsibleId: String?
    public var noteHtml: String

    public init(clientIds: [String], subject: String, matterId: String, responsibleId: String?, noteHtml: String) {
        self.clientIds = clientIds
        self.subject = subject
        self.matterId = matterId
        self.responsibleId = responsibleId
        self.noteHtml = noteHtml
    }
}

public struct MatterCreatedRef: Decodable, Sendable, Hashable {
    public let id: String
}

/// Pré-preenchimento de "Transformar em processo" (`POST /consultations/{id}/convert`).
public struct MatterConsultationPrefill: Decodable, Sendable, Hashable {
    public struct Client: Decodable, Sendable, Hashable {
        public let id: String
        public let name: String
    }

    public let title: String
    public let fromConsultationId: String?
    public let responsibleId: String?
    public let clients: [Client]
    public let notes: String?
}

// MARK: - Honorários e despesas do processo

public struct MatterHonoraryRow: Decodable, Sendable, Identifiable, Hashable {
    public let id: String
    /// `FIXED` ou `SUCCESS_PERCENTAGE`.
    public let kind: String?
    public let description: String?
    public let value: String?
    public let successPct: String?
    public let dueDate: LocalDate?
    public let status: String
    public let billId: String?
    public let clientId: String?
    public let responsibleId: String?
    public let alertOnClose: Bool?

    /// Só a faturar (ou aguardando êxito) e sem fatura: editar e excluir.
    public var isEditable: Bool { (status == "TO_BILL" || status == "PENDING_SUCCESS") && billId == nil }
}

public struct MatterExpenseRow: Decodable, Sendable, Identifiable, Hashable {
    public let id: String
    /// `CLIENT_EXPENSE` ou `ADVANCE`.
    public let kind: String?
    public let description: String
    public let value: String
    public let date: LocalDate?
    public let status: String
    public let billId: String?
    public let clientId: String?
    public let responsibleId: String?

    public var isEditable: Bool { (status == "TO_REIMBURSE" || status == "ADVANCED") && billId == nil }
}

public enum MatterBillingLabels {
    public static func honoraryStatus(_ v: String) -> String {
        ["TO_BILL": "A faturar", "BILLED": "Faturado", "RECEIVED": "Recebido", "PENDING_SUCCESS": "Aguardando êxito"][v] ?? v
    }

    public static func expenseStatus(_ v: String) -> String {
        ["TO_REIMBURSE": "A reembolsar", "BILLED": "Faturada", "REIMBURSED": "Reembolsada", "ADVANCED": "Adiantado"][v] ?? v
    }

    public static let expenseKinds: [(value: String, label: String)] = [("CLIENT_EXPENSE", "Despesa"), ("ADVANCE", "Adiantamento")]
}

/// Honorário: `POST /honoraries` (uma linha fixa ou % no êxito).
public struct MatterHonoraryInput: Encodable, Sendable, Equatable {
    public struct Row: Encodable, Sendable, Equatable {
        public var dueDate: LocalDate
        public var value: String
        public var description: String
        public var recurringMonthly: Bool

        public init(dueDate: LocalDate, value: String, description: String, recurringMonthly: Bool) {
            self.dueDate = dueDate
            self.value = value
            self.description = description
            self.recurringMonthly = recurringMonthly
        }
    }

    public var kind: String
    public var items: [Row]
    public var successPct: String?
    public var alertOnClose: Bool
    public var description: String?
    public var matterId: String
    public var clientId: String
    public var responsibleId: String

    public init(kind: String, items: [Row], successPct: String?, alertOnClose: Bool, description: String?, matterId: String, clientId: String, responsibleId: String) {
        self.kind = kind
        self.items = items
        self.successPct = successPct
        self.alertOnClose = alertOnClose
        self.description = description
        self.matterId = matterId
        self.clientId = clientId
        self.responsibleId = responsibleId
    }
}

/// Edição de honorário: `PUT /honoraries/{id}`.
public struct MatterHonoraryUpdate: Encodable, Sendable, Equatable {
    public var dueDate: LocalDate?
    public var value: String?
    public var description: String
    public var successPct: String?

    public init(dueDate: LocalDate?, value: String?, description: String, successPct: String?) {
        self.dueDate = dueDate
        self.value = value
        self.description = description
        self.successPct = successPct
    }
}

/// Despesa: `POST /expenses` (JSON, uma linha).
public struct MatterExpenseInput: Encodable, Sendable, Equatable {
    public struct Row: Encodable, Sendable, Equatable {
        public var date: LocalDate
        public var value: String
        public var description: String

        public init(date: LocalDate, value: String, description: String) {
            self.date = date
            self.value = value
            self.description = description
        }
    }

    public var kind: String
    public var items: [Row]
    public var matterId: String
    public var clientId: String
    public var responsibleId: String

    public init(kind: String, items: [Row], matterId: String, clientId: String, responsibleId: String) {
        self.kind = kind
        self.items = items
        self.matterId = matterId
        self.clientId = clientId
        self.responsibleId = responsibleId
    }
}

/// Edição de despesa: `PUT /expenses/{id}`.
public struct MatterExpenseUpdate: Encodable, Sendable, Equatable {
    public var kind: String
    public var date: LocalDate
    public var value: String
    public var description: String

    public init(kind: String, date: LocalDate, value: String, description: String) {
        self.kind = kind
        self.date = date
        self.value = value
        self.description = description
    }
}

// MARK: - Sugestões de audiência (GET /matters/{id}/hearing-suggestions)

public struct MatterHearingSuggestion: Decodable, Sendable, Identifiable, Hashable {
    public struct Candidate: Decodable, Sendable, Hashable, Identifiable {
        public let id: String
        public let title: String
        public let startAt: Date?
        public let canApply: Bool
    }

    public let movementId: String
    public let excerpt: String?
    /// `CREATE`, `RESCHEDULE` ou `CANCEL`.
    public let action: String
    public let activities: [Candidate]
    public let canApply: Bool
    public let feedback: String?
    /// `SCHEDULED`, `RESCHEDULED` ou `CANCELED`.
    public let event: String
    public let title: String
    /// "AAAA-MM-DD"
    public let date: String?
    /// "HH:MM"
    public let time: String?
    public let modality: String?
    public let location: String?
    public let courthouse: String?
    public let courtRoom: String?
    public let meetingUrl: String?
    public let confidence: Double?

    public var id: String { movementId }

    /// "Criar audiência · 10/12/2026 · 14:00 · Virtual"
    public var label: String {
        let action = ["CREATE": "Criar audiência", "RESCHEDULE": "Redesignar audiência", "CANCEL": "Cancelar audiência"][self.action] ?? self.action
        let day = date.flatMap(LocalDate.init(iso:)).map { BR.date($0) }
        let mod = modality.flatMap { m in MatterActivityLabels.modalities.first { $0.value == m }?.label }
        return [action, day, time, mod].compactMap { $0 }.joined(separator: " · ")
    }

    /// Abaixo de 0,5 de confiança (sem voto positivo), a sugestão pede conferência.
    public var isLowConfidence: Bool { (confidence ?? 1) < 0.5 && feedback != "UP" }

    public var eventLabel: String {
        ["SCHEDULED": "Audiência agendada", "RESCHEDULED": "Audiência redesignada", "CANCELED": "Audiência cancelada"][event] ?? event
    }
}

public struct MatterHearingSuggestions: Decodable, Sendable, Hashable {
    public let items: [MatterHearingSuggestion]
}

// MARK: - Documentos (CPF/CNPJ) das partes: GET /contacts?ids=

public struct MatterContactDocuments: Decodable, Sendable, Identifiable, Hashable {
    public let id: String
    public let documents: JSONValue?

    /// CPF ou CNPJ formatado.
    public var label: String {
        if let cpf = documents?["cpf"]?.stringValue, !cpf.isEmpty { return BR.document(cpf) }
        if let cnpj = documents?["cnpj"]?.stringValue, !cnpj.isEmpty { return BR.document(cnpj) }
        return ""
    }
}
