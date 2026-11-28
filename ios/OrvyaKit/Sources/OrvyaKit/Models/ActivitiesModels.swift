import Foundation

// Atividades (tarefas, eventos, prazos, audiências e registros): `backend/app/Modules/Activities`.

/// Situação da atividade (`ACTIVITY_STATUSES`). Mantida como texto para não quebrar com valores novos.
public enum ActivityStatus {
    public static let open = "OPEN"
    public static let done = "DONE"
    public static let canceled = "CANCELED"

    /// "A concluir", "Concluída", "Cancelada" (`ACTIVITY_STATUS_LABEL`).
    public static func label(_ status: String) -> String {
        switch status {
        case open: "A concluir"
        case done: "Concluída"
        case canceled: "Cancelada"
        default: status
        }
    }
}

/// Prioridade 0–3 (`PRIORITY_LABEL`): 0 sem prioridade, 1 baixa, 2 média, 3 alta.
public enum ActivityPriority {
    /// Na ordem das listas de escolha: da mais alta para "sem prioridade".
    public static let levels = [3, 2, 1, 0]

    public static func label(_ value: Int) -> String {
        switch value {
        case 1: "Baixa"
        case 2: "Média"
        case 3: "Alta"
        default: "Sem prioridade"
        }
    }

    /// "Prioridade alta" ou "Sem prioridade".
    public static func text(_ value: Int) -> String {
        (1...3).contains(value) ? "Prioridade \(label(value).lowercased())" : label(0)
    }
}

public enum ActivityModality {
    public static let all = ["PRESENCIAL", "VIRTUAL", "HIBRIDO", "NAO_SE_APLICA"]

    public static func label(_ value: String) -> String {
        switch value {
        case "PRESENCIAL": "Presencial"
        case "VIRTUAL": "Virtual"
        case "HIBRIDO": "Híbrido"
        case "NAO_SE_APLICA": "Não se aplica"
        default: value
        }
    }

    /// Virtual ou Híbrida: fórum, sala e endereço dão lugar ao link da sala virtual.
    public static func isOnline(_ value: String?) -> Bool { value == "VIRTUAL" || value == "HIBRIDO" }
}

public enum ActivityRecurrence {
    public static let all = ["DAILY", "WEEKDAYS", "WEEKLY", "MONTHLY", "YEARLY", "BIWEEKLY", "QUARTERLY", "SEMIANNUAL"]

    public static func label(_ rule: String) -> String {
        switch rule {
        case "DAILY": "Todos os dias"
        case "WEEKDAYS": "De segunda a sexta"
        case "WEEKLY": "Toda semana"
        case "MONTHLY": "Todo mês"
        case "YEARLY": "Todo ano"
        case "BIWEEKLY": "A cada 2 semanas"
        case "QUARTERLY": "A cada 3 meses"
        case "SEMIANNUAL": "A cada 6 meses"
        default: rule
        }
    }
}

public extension ActivityType {
    /// Artigo e nome em minúsculas ("a tarefa", "o evento"), como `TYPE_NOUN` do web.
    var noun: String {
        switch self {
        case .task: "tarefa"
        case .event: "evento"
        case .deadline: "prazo"
        case .hearing: "audiência"
        case .record: "registro"
        }
    }

    var article: String { self == .task || self == .hearing ? "a" : "o" }
    var addTitle: String { "Adicionar \(noun)" }
    var editTitle: String { "Editar \(noun)" }
    /// "Tarefas", "Eventos"… (filtros da agenda).
    var plural: String {
        switch self {
        case .task: "Tarefas"
        case .event: "Eventos"
        case .deadline: "Prazos"
        case .hearing: "Audiências"
        case .record: "Registros"
        }
    }
}

public struct ActivityTeamRef: Codable, Sendable, Hashable, Identifiable {
    public let id: String
    public let name: String
}

/// Processo ou caso vinculado (`matter:id,title,type,cnjNumber`).
public struct ActivityMatterRef: Decodable, Sendable, Hashable, Identifiable {
    public let id: String
    public let title: String
    /// `LAWSUIT` (judicial) ou `CASE` (extrajudicial).
    public let type: String?
    public let cnjNumber: String?
}

public struct ActivityConsultationRef: Decodable, Sendable, Hashable, Identifiable {
    public let id: String
    public let subject: String
}

/// Permissões calculadas pelo servidor (detalhe e subatividades).
public struct ActivityPermissions: Decodable, Sendable, Hashable {
    public let canEdit: Bool
    public let canDelete: Bool
    public let canComplete: Bool

    public init(canEdit: Bool, canDelete: Bool, canComplete: Bool) {
        self.canEdit = canEdit
        self.canDelete = canDelete
        self.canComplete = canComplete
    }
}

/// Atividade como sai nas listas (`ActivitiesService::out`).
public struct Activity: Decodable, Sendable, Identifiable, Hashable {
    public let id: String
    public let type: ActivityType
    public let title: String
    public let titleItemId: String?
    public let description: String?
    public let status: String
    public let priority: Int
    public let startAt: Date?
    public let endAt: Date?
    public let allDay: Bool
    public let dueDate: LocalDate?
    public let location: String?
    public let modality: String?
    public let courthouse: String?
    public let courtRoom: String?
    public let meetingUrl: String?
    public let alertAmount: Int?
    public let alertUnit: String?
    public let alertAt: Date?
    public let externalEmails: [String]
    public let responsibleId: String?
    public let responsibleTeamId: String?
    public let responsibleTeam: ActivityTeamRef?
    public let createdById: String
    public let participantIds: [String]
    public let taskListId: String?
    public let matterId: String?
    public let matter: ActivityMatterRef?
    public let consultationId: String?
    public let consultation: ActivityConsultationRef?
    public let parentActivityId: String?
    public let recurrenceRule: String?
    public let recurrenceUntil: LocalDate?
    public let recurrenceParentId: String?
    public let sourcePublicationId: String?
    public let sourceMovementId: String?
    public let completedAt: Date?
    public let completedById: String?
    public let completionResult: String?
    public let version: Int
    public let createdAt: Date
    public let updatedAt: Date?
    public let deletedAt: Date?
    public let overdue: Bool
    public let commentCount: Int
    public let checklistCount: Int
    /// Só no detalhe e nas subatividades.
    public let permissions: ActivityPermissions?
    /// Só na lixeira: quando a atividade será removida definitivamente.
    public let purgeAt: Date?

    enum CodingKeys: String, CodingKey {
        case id, type, title, titleItemId, description, status, priority, startAt, endAt, allDay, dueDate, location, modality
        case courthouse, courtRoom, meetingUrl, alertAmount, alertUnit, alertAt, externalEmails, responsibleId, responsibleTeamId
        case responsibleTeam, createdById, participantIds, taskListId, matterId, matter, consultationId, consultation
        case parentActivityId, recurrenceRule, recurrenceUntil, recurrenceParentId, sourcePublicationId, sourceMovementId
        case completedAt, completedById, completionResult, version, createdAt, updatedAt, deletedAt, overdue, commentCount
        case checklistCount, permissions, purgeAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        type = try c.decode(ActivityType.self, forKey: .type)
        title = try c.decode(String.self, forKey: .title)
        titleItemId = try c.decodeIfPresent(String.self, forKey: .titleItemId)
        description = try c.decodeIfPresent(String.self, forKey: .description)
        status = try c.decode(String.self, forKey: .status)
        priority = try c.decodeIfPresent(Int.self, forKey: .priority) ?? 0
        startAt = try c.decodeIfPresent(Date.self, forKey: .startAt)
        endAt = try c.decodeIfPresent(Date.self, forKey: .endAt)
        allDay = try c.decodeIfPresent(Bool.self, forKey: .allDay) ?? false
        dueDate = try c.decodeIfPresent(LocalDate.self, forKey: .dueDate)
        location = try c.decodeIfPresent(String.self, forKey: .location)
        modality = try c.decodeIfPresent(String.self, forKey: .modality)
        courthouse = try c.decodeIfPresent(String.self, forKey: .courthouse)
        courtRoom = try c.decodeIfPresent(String.self, forKey: .courtRoom)
        meetingUrl = try c.decodeIfPresent(String.self, forKey: .meetingUrl)
        alertAmount = try c.decodeIfPresent(Int.self, forKey: .alertAmount)
        alertUnit = try c.decodeIfPresent(String.self, forKey: .alertUnit)
        alertAt = try c.decodeIfPresent(Date.self, forKey: .alertAt)
        externalEmails = try c.decodeIfPresent([String].self, forKey: .externalEmails) ?? []
        responsibleId = try c.decodeIfPresent(String.self, forKey: .responsibleId)
        responsibleTeamId = try c.decodeIfPresent(String.self, forKey: .responsibleTeamId)
        responsibleTeam = try c.decodeIfPresent(ActivityTeamRef.self, forKey: .responsibleTeam)
        createdById = try c.decode(String.self, forKey: .createdById)
        participantIds = try c.decodeIfPresent([String].self, forKey: .participantIds) ?? []
        taskListId = try c.decodeIfPresent(String.self, forKey: .taskListId)
        matterId = try c.decodeIfPresent(String.self, forKey: .matterId)
        matter = try c.decodeIfPresent(ActivityMatterRef.self, forKey: .matter)
        consultationId = try c.decodeIfPresent(String.self, forKey: .consultationId)
        consultation = try c.decodeIfPresent(ActivityConsultationRef.self, forKey: .consultation)
        parentActivityId = try c.decodeIfPresent(String.self, forKey: .parentActivityId)
        recurrenceRule = try c.decodeIfPresent(String.self, forKey: .recurrenceRule)
        recurrenceUntil = try c.decodeIfPresent(LocalDate.self, forKey: .recurrenceUntil)
        recurrenceParentId = try c.decodeIfPresent(String.self, forKey: .recurrenceParentId)
        sourcePublicationId = try c.decodeIfPresent(String.self, forKey: .sourcePublicationId)
        sourceMovementId = try c.decodeIfPresent(String.self, forKey: .sourceMovementId)
        completedAt = try c.decodeIfPresent(Date.self, forKey: .completedAt)
        completedById = try c.decodeIfPresent(String.self, forKey: .completedById)
        completionResult = try c.decodeIfPresent(String.self, forKey: .completionResult)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 0
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt)
        deletedAt = try c.decodeIfPresent(Date.self, forKey: .deletedAt)
        overdue = try c.decodeIfPresent(Bool.self, forKey: .overdue) ?? false
        commentCount = try c.decodeIfPresent(Int.self, forKey: .commentCount) ?? 0
        checklistCount = try c.decodeIfPresent(Int.self, forKey: .checklistCount) ?? 0
        permissions = try c.decodeIfPresent(ActivityPermissions.self, forKey: .permissions)
        purgeAt = try c.decodeIfPresent(Date.self, forKey: .purgeAt)
    }

    public var isOpen: Bool { status == ActivityStatus.open }
    public var isDone: Bool { status == ActivityStatus.done }
    public var isCanceled: Bool { status == ActivityStatus.canceled }
    public var isRecord: Bool { type == .record }
    /// Ocorrência de série recorrente (a raiz tem `recurrenceRule`; as demais, `recurrenceParentId`).
    public var isRecurring: Bool { recurrenceParentId != nil || recurrenceRule != nil }
    /// Evento ou audiência com horário (não "dia inteiro").
    public var hasScheduledTime: Bool { (type == .event || type == .hearing) && !allDay }
    /// Atrasada: aberta com data anterior a hoje (o servidor calcula no fuso de São Paulo).
    public var isLate: Bool { overdue && isOpen }

    /// Dados usados pela matriz de permissões (`MemberContext.canEditActivity` etc.).
    public var ref: ActivityRef {
        ActivityRef(type: type, createdById: createdById, responsibleId: responsibleId, responsibleTeamId: responsibleTeamId, participantIds: participantIds)
    }

    /// Dia da agenda: o `dueDate` (que o servidor deriva do início em eventos e audiências).
    public func scheduleDay(timeZone: TimeZone) -> LocalDate? {
        if hasScheduledTime, let startAt { return LocalDate(startAt, timeZone: timeZone) }
        if let dueDate { return dueDate }
        return startAt.map { LocalDate($0, timeZone: timeZone) }
    }
}

/// Parte do processo no detalhe da atividade (para o lembrete por WhatsApp).
public struct ActivityMatterParty: Decodable, Sendable, Hashable {
    public let contactName: String
    public let roleName: String?
}

public struct ActivityDetailMatter: Decodable, Sendable, Hashable {
    public let id: String
    public let title: String
    public let type: String?
    public let cnjNumber: String?
    public let parties: [ActivityMatterParty]?
}

/// Vínculo do cabeçalho: processo (`LAWSUIT`/`CASE`), atendimento (`CONSULTATION`) ou atividade-pai (tipo dela).
public struct ActivityBreadcrumb: Decodable, Sendable, Hashable, Identifiable {
    public let id: String
    public let title: String
    public let type: String
}

public struct ActivityAttachment: Decodable, Sendable, Hashable, Identifiable {
    public let id: String
    public let fileName: String
    public let mimeType: String?
    public let sizeBytes: Int?
    public let createdAt: Date?
}

public struct ActivityChecklistItem: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var text: String
    public var done: Bool

    public init(id: String = "", text: String, done: Bool = false) {
        self.id = id
        self.text = text
        self.done = done
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        // Item novo vai sem id: o servidor gera o UUID.
        if !id.isEmpty { try c.encode(id, forKey: .id) }
        try c.encode(text, forKey: .text)
        try c.encode(done, forKey: .done)
    }

    enum CodingKeys: String, CodingKey { case id, text, done }
}

public struct ActivityChecklist: Decodable, Sendable, Hashable, Identifiable {
    public let id: String
    public let activityId: String?
    public let title: String
    public let items: [ActivityChecklistItem]
    public let createdAt: Date?

    public var doneCount: Int { items.filter(\.done).count }
}

/// Detalhe (`GET /activities/{id}` e respostas das mutações): a atividade e o que só o detalhe traz.
public struct ActivityDetail: Decodable, Sendable, Identifiable, Hashable {
    public let activity: Activity
    public let matterDetail: ActivityDetailMatter?
    public let breadcrumbs: [ActivityBreadcrumb]
    public let attachments: [ActivityAttachment]
    public let permissions: ActivityPermissions
    public let checklists: [ActivityChecklist]
    public let children: [Activity]
    public let seriesId: String?

    public var id: String { activity.id }

    enum CodingKeys: String, CodingKey { case matter, breadcrumbs, attachments, permissions, checklists, children, seriesId }

    public init(from decoder: Decoder) throws {
        activity = try Activity(from: decoder)
        let c = try decoder.container(keyedBy: CodingKeys.self)
        matterDetail = try c.decodeIfPresent(ActivityDetailMatter.self, forKey: .matter)
        breadcrumbs = try c.decodeIfPresent([ActivityBreadcrumb].self, forKey: .breadcrumbs) ?? []
        attachments = try c.decodeIfPresent([ActivityAttachment].self, forKey: .attachments) ?? []
        permissions = try c.decodeIfPresent(ActivityPermissions.self, forKey: .permissions) ?? ActivityPermissions(canEdit: false, canDelete: false, canComplete: false)
        checklists = try c.decodeIfPresent([ActivityChecklist].self, forKey: .checklists) ?? []
        children = try c.decodeIfPresent([Activity].self, forKey: .children) ?? []
        seriesId = try c.decodeIfPresent(String.self, forKey: .seriesId)
    }
}

/// Resposta de `GET /activities?view=calendar`: até 3.000 itens, sem paginação.
public struct ActivityCalendarPage: Decodable, Sendable {
    public let items: [Activity]
    public let total: Int?
    public let truncated: Bool?
}

/// Comentário manual ou registro automático do histórico.
public struct ActivityComment: Decodable, Sendable, Hashable, Identifiable {
    public let id: String
    public let activityId: String?
    public let authorId: String?
    public let authorName: String?
    public let kind: String
    public let text: String
    public let mentions: [String]
    public let createdAt: Date

    enum CodingKeys: String, CodingKey { case id, activityId, authorId, authorName, kind, text, mentions, createdAt }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        activityId = try c.decodeIfPresent(String.self, forKey: .activityId)
        authorId = try c.decodeIfPresent(String.self, forKey: .authorId)
        authorName = try c.decodeIfPresent(String.self, forKey: .authorName)
        kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? "MANUAL"
        text = try c.decode(String.self, forKey: .text)
        mentions = try c.decodeIfPresent([String].self, forKey: .mentions) ?? []
        createdAt = try c.decode(Date.self, forKey: .createdAt)
    }
}

/// Comentário recente do painel do cabeçalho (`GET /comments/recent`).
public struct ActivityRecentComment: Decodable, Sendable, Hashable, Identifiable {
    public struct ActivitySummary: Decodable, Sendable, Hashable {
        public let id: String
        public let title: String
        public let type: ActivityType
    }

    public let id: String
    public let text: String
    public let authorName: String?
    public let mentioned: Bool
    public let mentions: [String]?
    public let createdAt: Date
    public let activity: ActivitySummary
}

public struct ActivityTaskList: Decodable, Sendable, Hashable, Identifiable {
    public let id: String
    public let ownerId: String?
    public let name: String
    public let isDefault: Bool
    public let sortOrder: Int?
    public let openCount: Int?
}

public struct ActivityTitleCatalogItem: Decodable, Sendable, Hashable, Identifiable {
    public let id: String
    public let type: String
    public let name: String
    public let defaultDescription: String?

    public init(id: String, type: String, name: String, defaultDescription: String?) {
        self.id = id
        self.type = type
        self.name = name
        self.defaultDescription = defaultDescription
    }
}

public struct ActivityHoliday: Decodable, Sendable, Hashable, Identifiable {
    public let id: String
    public let date: LocalDate
    public let name: String
    /// NACIONAL, FORENSE, MUNICIPAL ou ESTADUAL.
    public let scope: String
    public let uf: String?
    public let city: String?
    public let isNational: Bool?
}

/// Link do feed iCal pessoal (`GET /me/ical-url`).
public struct ActivityIcalFeed: Decodable, Sendable, Hashable {
    public let url: String
    public let webcalUrl: String
}

public struct ActivityDeleteResult: Decodable, Sendable {
    public let deleted: Int
}

public struct ActivityWorkflowResult: Decodable, Sendable {
    public let created: Int
    public let ids: [String]
    public let dates: [String]?
}

// MARK: - Consultas e corpos

/// Filtros de `GET /activities` (e de `/activities/export` e `/activities/print`).
public struct ActivityListQuery: Sendable, Hashable {
    public enum View: String, Sendable { case list, calendar }

    public var types: [ActivityType] = []
    /// OPEN, DONE, CANCELED, ALL ou OVERDUE; `nil` = todos.
    public var status: String?
    public var from: LocalDate?
    public var to: LocalDate?
    public var includeOverdue: Bool?
    public var responsibleIds: [String] = []
    public var responsibleTeamIds: [String] = []
    public var participantIds: [String] = []
    public var createdByIds: [String] = []
    public var people: [String] = []
    /// RESPONSIBLE, PARTICIPANT, CREATOR (só com `people`).
    public var roles: [String] = []
    public var matterId: String?
    public var consultationId: String?
    public var taskListId: String?
    public var parentActivityId: String?
    public var q: String?
    public var mine: Bool?
    public var priority: Int?
    public var view: View?
    /// `dueDate|priority|title|createdAt` + `:asc|:desc`.
    public var sort: String?
    public var limit: Int?
    public var cursor: String?

    public init() {}

    public var queryItems: [URLQueryItem] {
        var q = Query()
        q.add("types", types.map(\.rawValue).joined(separator: ","))
        q.add("status", status)
        q.add("from", from)
        q.add("to", to)
        q.add("includeOverdue", includeOverdue)
        q.add("responsibleIds", responsibleIds.joined(separator: ","))
        q.add("responsibleTeamIds", responsibleTeamIds.joined(separator: ","))
        q.add("participantIds", participantIds.joined(separator: ","))
        q.add("createdByIds", createdByIds.joined(separator: ","))
        q.add("people", people.joined(separator: ","))
        q.add("roles", roles.joined(separator: ","))
        q.add("matterId", matterId)
        q.add("consultationId", consultationId)
        q.add("taskListId", taskListId)
        q.add("parentActivityId", parentActivityId)
        q.add("q", self.q?.trimmingCharacters(in: .whitespacesAndNewlines))
        q.add("mine", mine)
        q.add("priority", priority)
        q.add("view", view?.rawValue)
        q.add("sort", sort)
        q.add("limit", limit)
        q.add("cursor", cursor)
        return q.items
    }
}

/// Campos de criação e edição (`activityFields`). Na edição vai o formulário inteiro, com `null` explícito,
/// como o web: o servidor mescla com o registro e revalida por tipo.
public struct ActivityInput: Encodable, Sendable, Equatable {
    /// Só na criação.
    public var type: ActivityType?
    public var title: String
    public var titleItemId: String?
    public var description: String?
    public var priority: Int = 0
    public var startAt: Date?
    public var endAt: Date?
    public var allDay: Bool = false
    public var dueDate: LocalDate?
    public var location: String?
    public var modality: String?
    public var courthouse: String?
    public var courtRoom: String?
    public var meetingUrl: String?
    public var alertAmount: Int?
    public var alertUnit: String?
    public var externalEmails: [String] = []
    public var responsibleId: String?
    public var responsibleTeamId: String?
    public var participantIds: [String] = []
    public var taskListId: String?
    public var matterId: String?
    public var consultationId: String?
    public var parentActivityId: String?
    public var recurrenceRule: String?
    public var recurrenceUntil: LocalDate?
    /// Só na criação (origem em publicação ou andamento); ausentes não são enviados.
    public var sourcePublicationId: String?
    public var sourceMovementId: String?

    public init(type: ActivityType? = nil, title: String = "") {
        self.type = type
        self.title = title
    }

    /// O formulário de edição preenchido com o registro atual (o PUT leva todos os campos).
    public init(editing a: Activity) {
        type = nil
        title = a.title
        titleItemId = a.titleItemId
        description = a.description
        priority = a.priority
        startAt = a.startAt
        endAt = a.endAt
        allDay = a.allDay
        dueDate = a.dueDate
        location = a.location
        modality = a.modality
        courthouse = a.courthouse
        courtRoom = a.courtRoom
        meetingUrl = a.meetingUrl
        alertAmount = a.alertAmount
        alertUnit = a.alertUnit
        externalEmails = a.externalEmails
        responsibleId = a.responsibleId
        responsibleTeamId = a.responsibleTeamId
        participantIds = a.participantIds
        taskListId = a.taskListId
        matterId = a.matterId
        consultationId = a.consultationId
        parentActivityId = a.parentActivityId
        recurrenceRule = a.recurrenceRule
        recurrenceUntil = a.recurrenceUntil
    }

    enum CodingKeys: String, CodingKey {
        case type, title, titleItemId, description, priority, startAt, endAt, allDay, dueDate, location, modality, courthouse
        case courtRoom, meetingUrl, alertAmount, alertUnit, externalEmails, responsibleId, responsibleTeamId, participantIds
        case taskListId, matterId, consultationId, parentActivityId, recurrenceRule, recurrenceUntil, sourcePublicationId, sourceMovementId
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(type, forKey: .type)
        try c.encode(title, forKey: .title)
        try c.encode(titleItemId, forKey: .titleItemId)
        try c.encode(description, forKey: .description)
        try c.encode(priority, forKey: .priority)
        try c.encode(startAt.map(OrvyaJSON.formatInstant), forKey: .startAt)
        try c.encode(endAt.map(OrvyaJSON.formatInstant), forKey: .endAt)
        try c.encode(allDay, forKey: .allDay)
        try c.encode(dueDate, forKey: .dueDate)
        try c.encode(location, forKey: .location)
        try c.encode(modality, forKey: .modality)
        try c.encode(courthouse, forKey: .courthouse)
        try c.encode(courtRoom, forKey: .courtRoom)
        try c.encode(meetingUrl, forKey: .meetingUrl)
        try c.encode(alertAmount, forKey: .alertAmount)
        try c.encode(alertUnit, forKey: .alertUnit)
        try c.encode(externalEmails, forKey: .externalEmails)
        try c.encode(responsibleId, forKey: .responsibleId)
        try c.encode(responsibleTeamId, forKey: .responsibleTeamId)
        try c.encode(participantIds, forKey: .participantIds)
        try c.encode(taskListId, forKey: .taskListId)
        try c.encode(matterId, forKey: .matterId)
        try c.encode(consultationId, forKey: .consultationId)
        try c.encode(parentActivityId, forKey: .parentActivityId)
        try c.encode(recurrenceRule, forKey: .recurrenceRule)
        try c.encode(recurrenceUntil, forKey: .recurrenceUntil)
        try c.encodeIfPresent(sourcePublicationId, forKey: .sourcePublicationId)
        try c.encodeIfPresent(sourceMovementId, forKey: .sourceMovementId)
    }
}

/// Ações rápidas (`PATCH /activities/{id}/quick`): campo ausente não muda nada; `.null` apaga a data.
public struct ActivityQuickPatch: Encodable, Sendable {
    public var responsibleId: String?
    public var responsibleTeamId: String?
    public var dueDate: Patch<LocalDate>?
    public var startAt: Patch<String>?
    public var priority: Int?

    public init(responsibleId: String? = nil, responsibleTeamId: String? = nil, dueDate: Patch<LocalDate>? = nil, startAt: Date? = nil, priority: Int? = nil) {
        self.responsibleId = responsibleId
        self.responsibleTeamId = responsibleTeamId
        self.dueDate = dueDate
        self.startAt = startAt.map { .set(OrvyaJSON.formatInstant($0)) }
        self.priority = priority
    }

    enum CodingKeys: String, CodingKey { case responsibleId, responsibleTeamId, dueDate, startAt, priority }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(responsibleId, forKey: .responsibleId)
        try c.encodeIfPresent(responsibleTeamId, forKey: .responsibleTeamId)
        try c.encodeIfPresent(dueDate, forKey: .dueDate)
        try c.encodeIfPresent(startAt, forKey: .startAt)
        try c.encodeIfPresent(priority, forKey: .priority)
    }
}

/// Reagendamento (`POST /activities/{id}/reschedule`).
public enum ActivityReschedulePreset: Sendable, Equatable {
    case tomorrow, nextMonday, none
    case date(LocalDate)
}

/// Registro de processo (`POST/PUT /activities/records`).
public struct ActivityRecordInput: Encodable, Sendable, Equatable {
    public var contentHtml: String
    public var matterId: String
    public var responsibleId: String?
    public var date: LocalDate
    /// "HH:mm" ou `nil` (registro sem hora).
    public var time: String?

    public init(contentHtml: String, matterId: String, responsibleId: String?, date: LocalDate, time: String?) {
        self.contentHtml = contentHtml
        self.matterId = matterId
        self.responsibleId = responsibleId
        self.date = date
        self.time = time
    }

    enum CodingKeys: String, CodingKey { case contentHtml, matterId, responsibleId, date, time }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(contentHtml, forKey: .contentHtml)
        try c.encode(matterId, forKey: .matterId)
        try c.encode(responsibleId, forKey: .responsibleId)
        try c.encode(date, forKey: .date)
        try c.encode(time, forKey: .time)
    }
}

/// Arquivo enviado na conclusão, no cancelamento ou na aba Documentos.
public struct ActivityUploadFile: Sendable, Equatable {
    public let name: String
    public let data: Data
    public let mimeType: String

    public init(name: String, data: Data, mimeType: String) {
        self.name = name
        self.data = data
        self.mimeType = mimeType
    }
}
