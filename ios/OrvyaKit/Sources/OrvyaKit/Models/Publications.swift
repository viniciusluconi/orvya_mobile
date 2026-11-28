import Foundation

// Publicações (módulo Publications do backend): lista, página da publicação, tratamento, importação e pesquisas em diários.

/// Abas da lista: Recebidas → Concluídas | Dispensadas (`EXCLUDED` nunca aparece).
public enum PublicationStatus: String, Codable, Sendable, CaseIterable, Hashable {
    case received = "RECEIVED", assigned = "ASSIGNED", rejected = "REJECTED"

    /// Rótulo da situação (`PUBLICATION_STATUS_LABEL`).
    public var label: String {
        switch self {
        case .received: "Recebida"
        case .assigned: "Concluída"
        case .rejected: "Dispensada"
        }
    }

    /// Nome da aba da lista.
    public var tabLabel: String {
        switch self {
        case .received: "Recebidas"
        case .assigned: "Concluídas"
        case .rejected: "Dispensadas"
        }
    }
}

/// Período da lista (`PUBLICATION_PERIODS`).
public enum PublicationPeriod: String, Codable, Sendable, CaseIterable, Hashable {
    case all, last7 = "7d", last30 = "30d", last90 = "90d", last365 = "365d"

    public var label: String {
        switch self {
        case .all: "Todo o período"
        case .last7: "Últimos 7 dias"
        case .last30: "Últimos 30 dias"
        case .last90: "Últimos 90 dias"
        case .last365: "Últimos 12 meses"
        }
    }
}

/// Processo vinculado ou sugerido pelo CNJ (`{ id, recordNumber, label, sublabel }`).
public struct PublicationMatterRef: Decodable, Sendable, Hashable, Identifiable {
    public let id: String
    public let recordNumber: String?
    public let label: String
    public let sublabel: String?

    public init(id: String, recordNumber: String?, label: String, sublabel: String?) {
        self.id = id
        self.recordNumber = recordNumber
        self.label = label
        self.sublabel = sublabel
    }

    /// "Ficha 4525 - 5003147-12.2026.8.24.0060 - M de Cristo x Fabiano Camargo" (`matterTitle` do web).
    public func fullTitle(processNumber: String? = nil) -> String {
        var parts: [String] = []
        if let r = recordNumber, !r.isEmpty { parts.append("Ficha \(r)") }
        if let n = (processNumber?.isEmpty == false ? processNumber : sublabel), !n.isEmpty { parts.append(n) }
        parts.append(label)
        return parts.joined(separator: " - ")
    }
}

/// Pesquisa que capturou a publicação (só na página da publicação).
public struct PublicationSearchRef: Decodable, Sendable, Hashable {
    public let id: String
    public let name: String
    public let oabNumber: String?
    public let oabUf: String?
}

/// Atividade criada a partir da publicação (página da publicação, só as que a pessoa vê).
public struct PublicationActivity: Decodable, Sendable, Hashable, Identifiable {
    public let id: String
    public let type: String
    public let title: String
    public let status: String
    public let dueDate: LocalDate?
    public let startAt: Date?
    public let allDay: Bool?
    public let responsibleName: String?

    public var activityType: ActivityType? { ActivityType(rawValue: type) }
}

/// Item da lista (`GET /publications`) e, com `search`/`activities`, a página da publicação (`GET /publications/{id}`).
public struct Publication: Decodable, Sendable, Hashable, Identifiable {
    public let id: String
    public let searchId: String?
    public let source: String
    public let publishedAt: Date
    public let journal: String?
    public let content: String
    public let cnjNumber: String?
    public let cnjFormatted: String?
    public let status: String
    public let matterId: String?
    public let matter: PublicationMatterRef?
    public let matterSuggestion: PublicationMatterRef?
    public let treatedById: String?
    public let treatedByName: String?
    public let treatedAt: Date?
    public let activitiesCount: Int
    public let hasAiAnalysis: Bool?
    public let createdAt: Date?
    /// Só na página da publicação.
    public let search: PublicationSearchRef?
    /// Só na página da publicação: as atividades que a pessoa vê (`activitiesCount` conta todas).
    public let activities: [PublicationActivity]?

    enum CodingKeys: String, CodingKey {
        case id, searchId, source, publishedAt, journal, content, cnjNumber, cnjFormatted, status, matterId, matter, matterSuggestion
        case treatedById, treatedByName, treatedAt, activitiesCount, hasAiAnalysis, createdAt, search, activities
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        searchId = try c.decodeIfPresent(String.self, forKey: .searchId)
        source = try c.decodeIfPresent(String.self, forKey: .source) ?? ""
        publishedAt = try c.decode(Date.self, forKey: .publishedAt)
        journal = try c.decodeIfPresent(String.self, forKey: .journal)
        content = try c.decodeIfPresent(String.self, forKey: .content) ?? ""
        cnjNumber = try c.decodeIfPresent(String.self, forKey: .cnjNumber)
        cnjFormatted = try c.decodeIfPresent(String.self, forKey: .cnjFormatted)
        status = try c.decode(String.self, forKey: .status)
        matterId = try c.decodeIfPresent(String.self, forKey: .matterId)
        matter = try c.decodeIfPresent(PublicationMatterRef.self, forKey: .matter)
        matterSuggestion = try c.decodeIfPresent(PublicationMatterRef.self, forKey: .matterSuggestion)
        treatedById = try c.decodeIfPresent(String.self, forKey: .treatedById)
        treatedByName = try c.decodeIfPresent(String.self, forKey: .treatedByName)
        treatedAt = try c.decodeIfPresent(Date.self, forKey: .treatedAt)
        activitiesCount = try c.decodeIfPresent(Int.self, forKey: .activitiesCount) ?? 0
        hasAiAnalysis = try c.decodeIfPresent(Bool.self, forKey: .hasAiAnalysis)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt)
        search = try c.decodeIfPresent(PublicationSearchRef.self, forKey: .search)
        activities = try c.decodeIfPresent([PublicationActivity].self, forKey: .activities)
    }

    public var statusValue: PublicationStatus? { PublicationStatus(rawValue: status) }
    /// O número exibido: o formatado ou os dígitos.
    public var processNumber: String? { (cnjFormatted?.isEmpty == false ? cnjFormatted : nil) ?? (cnjNumber?.isEmpty == false ? cnjNumber : nil) }
    /// O vinculado ou, sem vínculo, o sugerido pelo mesmo número.
    public var linkedOrSuggested: PublicationMatterRef? { matter ?? matterSuggestion }
    /// "Captura automática do DJEN" / "Importação manual".
    public var sourceLabel: String {
        switch source {
        case "DJEN": "Captura automática do DJEN"
        case "IMPORT": "Importação manual"
        default: source
        }
    }
}

/// Contadores das abas (`GET /publications/counts`).
public struct PublicationCounts: Decodable, Sendable, Hashable {
    public let received: Int
    public let assigned: Int
    public let rejected: Int
    public let searches: Int

    enum CodingKeys: String, CodingKey {
        case received = "RECEIVED", assigned = "ASSIGNED", rejected = "REJECTED", searches
    }

    public init(received: Int, assigned: Int, rejected: Int, searches: Int) {
        self.received = received
        self.assigned = assigned
        self.rejected = rejected
        self.searches = searches
    }

    public func count(for status: PublicationStatus) -> Int {
        switch status {
        case .received: received
        case .assigned: assigned
        case .rejected: rejected
        }
    }

    public var isEmpty: Bool { received + assigned + rejected == 0 }
}

/// Anterior e próxima na lista de origem; `position` é nula quando a publicação já saiu dela.
public struct PublicationNeighbors: Decodable, Sendable, Hashable {
    public let previousId: String?
    public let nextId: String?
    public let position: Int?
    public let total: Int
}

/// Atividade sugerida pelas regras do texto (`PublicationRules::suggestFromText`).
public struct PublicationSuggestion: Decodable, Sendable, Hashable {
    public let type: String
    public let title: String
    public let dueDate: LocalDate?
    public let startAt: Date?
    public let reason: String?

    public init(type: String, title: String, dueDate: LocalDate?, startAt: Date?, reason: String?) {
        self.type = type
        self.title = title
        self.dueDate = dueDate
        self.startAt = startAt
        self.reason = reason
    }

    public var activityType: ActivityType? { ActivityType(rawValue: type) }
}

struct PublicationSuggestionsResponse: Decodable, Sendable {
    let suggestions: [PublicationSuggestion]
}

/// Atividade a criar na conclusão (`createActivities[]` de `POST /publications/{id}/assign`).
public struct PublicationActivityInput: Encodable, Sendable, Hashable {
    public var type: String
    public var title: String
    /// Prazo e tarefa: `AAAA-MM-DD`.
    public var dueDate: LocalDate?
    /// Audiência e evento: instante com fuso.
    public var startAt: Date?
    public var responsibleId: String

    public init(type: ActivityType, title: String, dueDate: LocalDate?, startAt: Date?, responsibleId: String) {
        self.type = type.rawValue
        self.title = title
        self.dueDate = dueDate
        self.startAt = startAt
        self.responsibleId = responsibleId
    }

    enum CodingKeys: String, CodingKey { case type, title, dueDate, startAt, responsibleId }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(type, forKey: .type)
        try c.encode(title, forKey: .title)
        if let dueDate { try c.encode(dueDate, forKey: .dueDate) } else { try c.encodeNil(forKey: .dueDate) }
        if let startAt { try c.encode(startAt, forKey: .startAt) } else { try c.encodeNil(forKey: .startAt) }
        try c.encode(responsibleId, forKey: .responsibleId)
    }
}

/// Corpo de `POST /publications/{id}/assign`.
public struct PublicationAssignInput: Encodable, Sendable {
    public var matterId: String
    public var createActivities: [PublicationActivityInput]
    public var workflowId: String?

    public init(matterId: String, createActivities: [PublicationActivityInput] = [], workflowId: String? = nil) {
        self.matterId = matterId
        self.createActivities = createActivities
        self.workflowId = workflowId
    }

    enum CodingKeys: String, CodingKey { case matterId, createActivities, workflowId }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(matterId, forKey: .matterId)
        try c.encode(createActivities, forKey: .createActivities)
        if let workflowId { try c.encode(workflowId, forKey: .workflowId) } else { try c.encodeNil(forKey: .workflowId) }
    }
}

/// Atividade criada pela conclusão (`createdActivities[]`).
public struct PublicationCreatedActivity: Decodable, Sendable, Hashable, Identifiable {
    public let id: String
    public let type: String
    public let title: String
    public let dueDate: LocalDate?
    public let startAt: Date?
    public let responsibleId: String?
}

/// Resposta da conclusão no processo: a publicação e as atividades criadas.
public struct PublicationAssignResult: Decodable, Sendable {
    public let publication: Publication
    public let createdActivities: [PublicationCreatedActivity]

    enum CodingKeys: String, CodingKey { case createdActivities }

    public init(from decoder: Decoder) throws {
        publication = try Publication(from: decoder)
        let c = try decoder.container(keyedBy: CodingKeys.self)
        createdActivities = try c.decodeIfPresent([PublicationCreatedActivity].self, forKey: .createdActivities) ?? []
    }
}

/// "Não é do escritório": `{ id, excluded: true }`.
public struct PublicationExcludeResult: Decodable, Sendable, Hashable {
    public let id: String
    public let excluded: Bool
}

/// Item de importação JSON (`items[]` de `POST /publications/import`).
public struct PublicationImportItem: Codable, Sendable, Hashable {
    /// `AAAA-MM-DD`, ISO com fuso ou `DD/MM/AAAA`.
    public var publishedAt: String
    public var journal: String?
    public var content: String
    public var cnjNumber: String?

    public init(publishedAt: String, journal: String? = nil, content: String, cnjNumber: String? = nil) {
        self.publishedAt = publishedAt
        self.journal = journal
        self.content = content
        self.cnjNumber = cnjNumber
    }
}

/// Linha recusada na importação.
public struct PublicationImportLineError: Decodable, Sendable, Hashable {
    public let line: Int
    public let message: String

    public init(line: Int, message: String) {
        self.line = line
        self.message = message
    }
}

/// Resultado da importação: as válidas são gravadas; as recusadas voltam para correção.
public struct PublicationImportResult: Decodable, Sendable {
    public let imported: Int
    public let rejected: Int
    public let errors: [PublicationImportLineError]
    public let rejectedItems: [JSONValue]
}

/// Conteúdo a importar: lista JSON (`[...]` ou `{ items }`) ou CSV com cabeçalho `data;diario;conteudo;cnj`.
public enum PublicationImportPayload: Sendable {
    case items([JSONValue])
    case csv(String)

    public enum ParseError: Error, Sendable, Equatable {
        case empty
        case invalidJSON
    }

    /// Como o modal do web: começa com `[` ou `{` é JSON; senão, CSV.
    public static func parse(_ raw: String) throws -> PublicationImportPayload {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ParseError.empty }
        if trimmed.hasPrefix("[") || trimmed.hasPrefix("{") {
            guard let value = try? JSONDecoder().decode(JSONValue.self, from: Data(trimmed.utf8)) else { throw ParseError.invalidJSON }
            if let list = value.arrayValue { return .items(list) }
            return .items(value["items"]?.arrayValue ?? [])
        }
        return .csv(trimmed)
    }

    /// Erros por linha de uma recusa da lista JSON (`fieldErrors` em `items.<índice>.<campo>`), como `importLineErrors` do web.
    public static func lineErrors(from error: APIError) -> [PublicationImportLineError] {
        guard case let .server(_, _, _, fields, _) = error else { return [] }
        var byLine: [Int: [String]] = [:]
        for f in fields {
            let parts = f.path.split(separator: ".", maxSplits: 2).map(String.init)
            guard parts.count >= 2, parts[0] == "items", let index = Int(parts[1]) else { continue }
            let field = parts.count > 2 ? parts[2] : "linha"
            byLine[index + 1, default: []].append("\(field): \(f.message)")
        }
        return byLine.keys.sorted().map { PublicationImportLineError(line: $0, message: byLine[$0]!.joined(separator: "; ")) }
    }
}

struct PublicationImportBody: Encodable {
    var items: [JSONValue]?
    var csv: String?
    var searchId: String?
}

// MARK: - Pesquisas em diários

/// Abrangência da pesquisa (`PUBLICATION_SCOPE_LABEL`).
public enum PublicationSearchScope: String, Codable, Sendable, CaseIterable, Hashable {
    case all = "ALL", oneState = "ONE_STATE", manyStates = "MANY_STATES"

    public var label: String {
        switch self {
        case .all: "Todos os diários"
        case .oneState: "Um estado"
        case .manyStates: "Diferentes estados"
        }
    }
}

/// Nome pesquisado nos diários oficiais (`GET /publication-searches`).
public struct PublicationSearch: Decodable, Sendable, Hashable, Identifiable {
    public let id: String
    public let kind: String?
    public let personKind: String
    public let name: String
    public let homonymRisk: Bool
    public let oabNumber: String?
    public let oabUf: String?
    public let cpf: String?
    public let scope: String
    public let states: [String]
    public let recipientIds: [String]
    public let isActive: Bool
    public let activeFrom: Date?
    public let createdAt: Date?
    public let lastSyncAt: Date?
    public let lastError: String?
    public let lastErrorAt: Date?

    public var scopeValue: PublicationSearchScope? { PublicationSearchScope(rawValue: scope) }
    public var isPerson: Bool { personKind == "PF" }

    /// "Inativa", "Ativa a partir de…", "Falha na captura" ou "Ativa" (coluna Situação do web).
    public func situation(now: Date = Date()) -> Situation {
        if !isActive { return .inactive }
        if let from = activeFrom, from > now { return .scheduled(from) }
        if let e = lastError, !e.isEmpty { return .failed(e) }
        return .active
    }

    public enum Situation: Sendable, Hashable {
        case inactive, scheduled(Date), failed(String), active
    }
}

/// Lista de pesquisas com o uso do limite do plano e o provedor de captura.
public struct PublicationSearchList: Decodable, Sendable {
    public struct Provider: Decodable, Sendable, Hashable {
        public let name: String?
        public let automatic: Bool
    }

    public let items: [PublicationSearch]
    public let limit: Double?
    public let used: Int
    public let provider: Provider

    enum CodingKeys: String, CodingKey { case items, limit, used, provider }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        items = try c.decodeIfPresent([PublicationSearch].self, forKey: .items) ?? []
        limit = try c.decodeIfPresent(Double.self, forKey: .limit)
        used = try c.decodeIfPresent(Int.self, forKey: .used) ?? 0
        provider = try c.decodeIfPresent(Provider.self, forKey: .provider) ?? Provider(name: nil, automatic: false)
    }

    public var limitCount: Int { limit.map { $0.isFinite ? Int($0) : Int.max } ?? 0 }
    /// Sem vagas para um novo nome ativo.
    public var isFull: Bool { used >= limitCount }
    /// Nomes ativos com a última captura em falha.
    public var captureFailures: Int { items.filter { $0.isActive && ($0.lastError?.isEmpty == false) }.count }
}

/// Corpo de criação/edição da pesquisa (`publicationSearch`).
public struct PublicationSearchInput: Encodable, Sendable, Hashable {
    public var kind = "DIARIO"
    public var personKind: String
    public var name: String
    public var homonymRisk: Bool
    public var oabNumber: String?
    public var oabUf: String?
    public var cpf: String?
    public var scope: String
    public var states: [String]
    public var recipientIds: [String]
    public var isActive: Bool

    public init(personKind: String = "PF", name: String, homonymRisk: Bool, oabNumber: String?, oabUf: String?, cpf: String?,
                scope: PublicationSearchScope, states: [String], recipientIds: [String], isActive: Bool = true) {
        self.personKind = personKind
        self.name = name
        self.homonymRisk = homonymRisk
        self.oabNumber = oabNumber
        self.oabUf = oabUf
        self.cpf = cpf
        self.scope = scope.rawValue
        self.states = states
        self.recipientIds = recipientIds
        self.isActive = isActive
    }

    public init(_ search: PublicationSearch) {
        personKind = search.personKind
        name = search.name
        homonymRisk = search.homonymRisk
        oabNumber = search.oabNumber
        oabUf = search.oabUf
        cpf = search.cpf
        scope = search.scope
        states = search.states
        recipientIds = search.recipientIds
        isActive = search.isActive
    }
}

/// Unidades da federação (`UFS` do shared), na ordem das listas do web.
public enum PublicationUF {
    public static let all: [String] = [
        "AC", "AL", "AP", "AM", "BA", "CE", "DF", "ES", "GO", "MA", "MT", "MS", "MG", "PA", "PB", "PR", "PE", "PI", "RJ", "RN",
        "RS", "RO", "RR", "SC", "SP", "SE", "TO",
    ]
}

// MARK: - Atividade avulsa a partir da publicação

/// Lista de tarefas da pessoa (`GET /task-lists`): a padrão recebe as tarefas criadas aqui.
public struct PublicationTaskList: Decodable, Sendable, Hashable, Identifiable {
    public let id: String
    public let name: String
    public let isDefault: Bool?
}

/// Atividade ligada à publicação sem concluí-la (`POST /activities` com `sourcePublicationId`).
public struct PublicationStandaloneActivityInput: Encodable, Sendable {
    public var type: String
    public var title: String
    /// Item da tabela de títulos do tipo (`/activity-title-items/{type}`): o servidor exige e usa o nome dele.
    public var titleItemId: String
    public var description: String?
    public var dueDate: LocalDate?
    public var startAt: Date?
    public var endAt: Date?
    public var responsibleId: String
    public var taskListId: String?
    public var matterId: String?
    public var sourcePublicationId: String

    public init(type: ActivityType, title: String, titleItemId: String, description: String?, dueDate: LocalDate?, startAt: Date?, endAt: Date?,
                responsibleId: String, taskListId: String?, matterId: String?, sourcePublicationId: String) {
        self.type = type.rawValue
        self.title = title
        self.titleItemId = titleItemId
        self.description = description
        self.dueDate = dueDate
        self.startAt = startAt
        self.endAt = endAt
        self.responsibleId = responsibleId
        self.taskListId = taskListId
        self.matterId = matterId
        self.sourcePublicationId = sourcePublicationId
    }
}

/// Atividade criada (o servidor devolve o registro completo; aqui interessa o id).
public struct PublicationStandaloneActivity: Decodable, Sendable, Hashable, Identifiable {
    public let id: String
    public let type: String?
    public let title: String?
}
