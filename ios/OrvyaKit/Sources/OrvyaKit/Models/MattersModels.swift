import Foundation

// Processos e casos (`backend/app/Modules/Matters`): lista, detalhe, visão geral, andamentos, instâncias e valores.
// Os nomes levam o prefixo `Matter` para não colidir com os modelos dos outros módulos.

// MARK: - Rótulos e enums do módulo

public enum MatterLabels {
    public static let types: [(value: String, label: String)] = [("LAWSUIT", "Judicial"), ("CASE", "Extrajudicial")]
    public static let statuses: [(value: String, label: String)] = [("ACTIVE", "Ativos"), ("CLOSED", "Encerrados"), ("ALL", "Todos")]
    public static let instances: [(value: String, label: String)] = [
        ("FIRST", "1º Grau"), ("SECOND", "2º Grau"), ("SUPERIOR", "Superior"), ("SUPREME", "Supremo"), ("OTHER", "Outra"),
    ]
    public static let lastMovementKinds: [(value: String, label: String)] = [
        ("LAST_MOVEMENT", "Último andamento"), ("NO_MOVEMENT", "Sem movimento"), ("CREATED", "Cadastrados"),
        ("DISTRIBUTED", "Distribuídos"), ("CLOSED", "Encerrados"),
    ]
    public static let monitorStatuses: [(value: String, label: String)] = [
        ("LINKED", "Vinculados"), ("UNLINKED", "Não vinculados"), ("FAILED", "Com falha de conexão"),
    ]
    public static let visibilities: [(value: String, label: String)] = [
        ("PUBLIC", "Todos do escritório"), ("PRIVATE", "Acesso privado"), ("TEAM", "Equipe selecionada"),
    ]
    public static let courtSearchTypes: [(value: String, label: String)] = [
        ("CNJ", "Pelo número do processo (CNJ)"), ("ORIGIN", "Pelo número de origem"),
    ]
    public static let poles: [(value: String, label: String)] = [
        ("ACTIVE", "Polo ativo"), ("PASSIVE", "Polo passivo"), ("THIRD", "Terceiros interessados"),
    ]
    /// Base de juros e multa dos valores do processo (`DEMAND_CHARGE_TYPE_LABEL`).
    public static let chargeTypes: [(value: Int, label: String)] = [(1, "Original"), (2, "Corrigido")]

    public static func type(_ v: String?) -> String { label(types, v) }
    public static func instance(_ v: String?) -> String { label(instances, v) }
    public static func lastMovementKind(_ v: String?) -> String { label(lastMovementKinds, v) }
    public static func monitorStatus(_ v: String?) -> String { label(monitorStatuses, v) }
    public static func instanceKind(_ v: String?) -> String { v == "APPEAL" ? "Recurso" : v == "INCIDENT" ? "Desdobramento" : (v ?? "") }

    public static func matterStatus(_ v: String?) -> String { v == "CLOSED" ? "Encerrado" : "Ativo" }

    private static func label(_ list: [(value: String, label: String)], _ v: String?) -> String {
        guard let v else { return "" }
        return list.first { $0.value == v }?.label ?? v
    }

    /// Descrição do vínculo com o tribunal (o ícone de Wi-Fi do web).
    public static func monitorDescription(monitored: Bool, status: String?) -> String {
        if status == "SUSPENDED" { return "Monitoramento suspenso pela cota do plano" }
        if status == "PENDING" { return "Monitoramento aguardando a primeira coleta" }
        if !monitored { return "Não vinculado ao tribunal" }
        if status == "FAILED" { return "A última consulta ao tribunal falhou; nova tentativa automática" }
        return "Vinculado ao tribunal (busca automática)"
    }

    /// Situação visual do vínculo: ativo, com problema ou desligado.
    public enum MonitorState: Sendable { case active, problem, off }

    public static func monitorState(monitored: Bool, status: String?) -> MonitorState {
        let problem = status == "SUSPENDED" || (monitored && status == "FAILED")
        if monitored && !problem { return .active }
        return problem ? .problem : .off
    }

    /// Particípio da ação em lote ("processos encerrados").
    public static let bulkDone: [String: String] = [
        "CHANGE_CLIENT": "alterados", "CHANGE_RESPONSIBLE": "alterados", "CLOSE": "encerrados", "ACTIVATE": "ativados",
        "DELETE": "excluídos", "CREATE_MONITORS": "vinculados ao tribunal", "UNLINK": "desvinculados do tribunal",
        "MARK_IMPORTANT": "marcados como importantes", "UNMARK_IMPORTANT": "desmarcados como importantes",
    ]
}

/// Ações em lote de `POST /matters/bulk`.
public enum MatterBulkAction: String, Sendable, CaseIterable, Encodable {
    case changeClient = "CHANGE_CLIENT", changeResponsible = "CHANGE_RESPONSIBLE", close = "CLOSE", activate = "ACTIVATE"
    case delete = "DELETE", createMonitors = "CREATE_MONITORS", unlink = "UNLINK"
    case markImportant = "MARK_IMPORTANT", unmarkImportant = "UNMARK_IMPORTANT"

    /// "Encerrando 3 processos…"
    public func runningMessage(count: Int) -> String {
        let n = count == 1 ? "1 processo" : "\(count) processos"
        switch self {
        case .changeClient: return "Alterando o cliente de \(n)"
        case .changeResponsible: return "Alterando o responsável de \(n)"
        case .close: return "Encerrando \(n)"
        case .activate: return "Ativando \(n)"
        case .delete: return "Excluindo \(n)"
        case .createMonitors: return "Vinculando \(n) ao tribunal"
        case .unlink: return "Desvinculando \(n) do tribunal"
        case .markImportant: return "Marcando \(n) como \(count == 1 ? "importante" : "importantes")"
        case .unmarkImportant: return "Desmarcando \(n) como \(count == 1 ? "importante" : "importantes")"
        }
    }

    private var singular: String {
        switch self {
        case .changeClient, .changeResponsible: "alterado"
        case .close: "encerrado"
        case .activate: "ativado"
        case .delete: "excluído"
        case .createMonitors: "vinculado ao tribunal"
        case .unlink: "desvinculado do tribunal"
        case .markImportant: "marcado como importante"
        case .unmarkImportant: "desmarcado como importante"
        }
    }

    /// "3 processos encerrados com sucesso." / "2 de 3 processos encerrados; 1 falhou."
    public func doneMessage(done: Int, failed: Int) -> String {
        let total = done + failed
        let what = done == 1 ? "processo \(singular)" : "processos \(MatterLabels.bulkDone[rawValue] ?? "")"
        if failed == 0 { return "\(done) \(what) com sucesso." }
        if done == 0 { return total == 1 ? "Não foi possível concluir a ação no processo." : "Não foi possível concluir a ação nos \(total) processos." }
        return "\(done) de \(total) \(what); \(failed) \(failed == 1 ? "falhou" : "falharam")."
    }
}

// MARK: - Referências simples

public struct MatterCourtRef: Codable, Sendable, Hashable, Identifiable {
    public let id: String
    public let code: String
    public let name: String?

    public init(id: String, code: String, name: String?) {
        self.id = id
        self.code = code
        self.name = name
    }
}

public struct MatterFolderRef: Decodable, Sendable, Hashable {
    public let id: String
    public let name: String
    public let number: String?
}

public struct MatterNamedRef: Decodable, Sendable, Hashable, Identifiable {
    public let id: String
    public let name: String
}

public struct MatterRelatedRef: Decodable, Sendable, Hashable, Identifiable {
    public let id: String
    public let title: String
    public let type: String
    public let status: String
    public let cnjNumber: String?
}

public struct MatterPermissions: Decodable, Sendable, Hashable {
    public let canEdit: Bool
    public let canDelete: Bool

    public init(canEdit: Bool, canDelete: Bool) {
        self.canEdit = canEdit
        self.canDelete = canDelete
    }
}

/// Cota de monitoramento (`PlanLimitsService::monitoringQuota` e `GET /lawsuit-monitors/quota`).
public struct MatterMonitoringQuota: Decodable, Sendable, Hashable {
    public let limit: Double
    public let active: Double
    public let suspended: Double
    public let available: Double
    public let provider: String?
    public let sandbox: Bool?
}

// MARK: - Lista

public struct MatterListItem: Decodable, Sendable, Identifiable, Hashable {
    public let id: String
    public let recordNumber: String
    public let title: String
    public let type: String
    public let status: String
    public let instance: String?
    public let cnjNumber: String?
    public let clientNames: [String]
    public let clientIds: [String]
    public let subject: String?
    public let folder: MatterFolderRef?
    public let actionType: String?
    public let forum: String?
    public let lastMovementAt: Date?
    public let isImportant: Bool
    public let isMonitored: Bool
    public let monitorStatus: String?
    public let responsibleId: String?
    public let responsibleTeamId: String?
    public let responsibleTeamName: String?
    public let createdById: String
    public let parentMatterId: String?
    public let attachedCount: Int
    public let createdAt: Date?
    public let distributedAt: LocalDate?
    public let closedAt: Date?

    public var isCase: Bool { type == "CASE" }
    /// Número do processo formatado ou "Ficha 0001".
    public var displayNumber: String { cnjNumber.map { BR.cnj($0) } ?? "Ficha \(recordNumber)" }
}

/// Resposta de `POST /matters/search` (`total` com filtros e `grandTotal` só com a visibilidade).
public struct MatterSearchPage: Decodable, Sendable {
    public let items: [MatterListItem]
    public let nextCursor: String?
    public let total: Int
    public let grandTotal: Int

    public var page: Page<MatterListItem> { Page(items: items, nextCursor: nextCursor, total: total) }
}

/// Período da lista (`lastMovement` dos filtros).
public struct MatterPeriodFilter: Codable, Sendable, Hashable {
    public var kind: String
    public var from: LocalDate?
    public var to: LocalDate?

    public init(kind: String = "LAST_MOVEMENT", from: LocalDate? = nil, to: LocalDate? = nil) {
        self.kind = kind
        self.from = from
        self.to = to
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(kind, forKey: .kind)
        try c.encode(from, forKey: .from)
        try c.encode(to, forKey: .to)
    }
}

/// Filtros da lista de processos (`matterFilters`), também usados na exportação e impressão (`?filters=`).
public struct MatterFilters: Codable, Sendable, Hashable {
    public var status: String
    public var lastMovement: MatterPeriodFilter?
    public var responsibleIds: [String]
    public var clientIds: [String]
    public var teamId: String?
    public var type: String
    public var important: Bool?
    public var monitorStatus: [String]
    public var instances: [String]
    public var q: String?

    public init(status: String = "ACTIVE", lastMovement: MatterPeriodFilter? = nil, responsibleIds: [String] = [], clientIds: [String] = [],
                teamId: String? = nil, type: String = "ALL", important: Bool? = nil, monitorStatus: [String] = [], instances: [String] = [], q: String? = nil) {
        self.status = status
        self.lastMovement = lastMovement
        self.responsibleIds = responsibleIds
        self.clientIds = clientIds
        self.teamId = teamId
        self.type = type
        self.important = important
        self.monitorStatus = monitorStatus
        self.instances = instances
        self.q = q
    }

    public static let `default` = MatterFilters()

    /// Quantos filtros estão em vigor (a situação padrão "Ativos" também conta, como no web).
    public var activeCount: Int {
        var n = status != "ALL" ? 1 : 0
        if lastMovement != nil { n += 1 }
        n += responsibleIds.count + clientIds.count
        if teamId != nil { n += 1 }
        if type != "ALL" { n += 1 }
        if important == true { n += 1 }
        n += monitorStatus.count + instances.count
        return n
    }

    /// Há restrição além da situação padrão (decide o estado vazio do módulo).
    public var isFiltering: Bool {
        var copy = self
        copy.q = nil
        return copy != MatterFilters.default || !(q ?? "").trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// JSON compacto para `?filters=` (exportação e impressão).
    public var json: String {
        let data = (try? OrvyaJSON.encoder().encode(self)) ?? Data("{}".utf8)
        return String(decoding: data, as: UTF8.self)
    }
}

/// Ordenações aceitas pelo backend (`updatedAt` cai no padrão).
public enum MatterSort: String, Sendable, CaseIterable, Identifiable {
    case lastMovementDesc = "lastMovementAt:desc", lastMovementAsc = "lastMovementAt:asc"
    case titleAsc = "title:asc", titleDesc = "title:desc"
    case createdDesc = "createdAt:desc", createdAsc = "createdAt:asc"
    case distributedDesc = "distributedAt:desc", distributedAsc = "distributedAt:asc"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .lastMovementDesc: "Último andamento: mais recente"
        case .lastMovementAsc: "Último andamento: mais antigo"
        case .titleAsc: "Processo: A a Z"
        case .titleDesc: "Processo: Z a A"
        case .createdDesc: "Cadastro: mais recente"
        case .createdAsc: "Cadastro: mais antigo"
        case .distributedDesc: "Distribuição: mais recente"
        case .distributedAsc: "Distribuição: mais antiga"
        }
    }
}

// MARK: - Detalhe

public struct MatterParty: Decodable, Sendable, Identifiable, Hashable {
    public let id: String
    public let contactId: String
    public let contactName: String
    public let contactKind: String?
    public let roleId: String?
    public let roleName: String?
    public let roleOppositeId: String?
    public let pole: String?
    public let isClient: Bool
    public let isMainClient: Bool

    /// Polo efetivo: o gravado ou, nos registros antigos, o da qualificação.
    public var effectivePole: String? { pole ?? MatterPoles.pole(forRole: roleName) }
}

public struct MatterInstanceRow: Decodable, Sendable, Identifiable, Hashable {
    public let id: String
    public let kind: String
    public let parentId: String?
    public let instance: String
    public let courtId: String?
    public let court: MatterCourtRef?
    public let cnjNumber: String?
    public let searchType: String?
    public let status: String
    public let isMonitored: Bool
    public let createdAt: Date?
    /// Só na criação em modo AUTO.
    public let found: Bool?
    /// Só ao ligar/desligar o monitoramento da instância.
    public let quota: MatterMonitoringQuota?

    /// "Recurso · 2º Grau"
    public var label: String { "\(MatterLabels.instanceKind(kind)) · \(MatterLabels.instance(instance))" }
}

public struct MatterDetail: Decodable, Sendable, Identifiable, Hashable {
    public let id: String
    public let recordNumber: String
    public let type: String
    public let title: String
    public let status: String
    public let instance: String?
    public let instanceLabel: String?
    public let cnjNumber: String?
    public let cnjFormatted: String?
    public let court: MatterCourtRef?
    public let courtId: String?
    public let courtDivision: String?
    public let courtBranch: String?
    public let courtForum: String?
    public let actionType: String?
    public let tribunalUrl: String?
    public let subject: String?
    public let notes: String?
    public let claimValue: String?
    public let convictionValue: String?
    public let distributedAt: LocalDate?
    public let responsibleId: String?
    public let responsibleName: String?
    public let responsibleTeamId: String?
    public let responsibleTeam: MatterNamedRef?
    public let createdById: String
    public let createdByName: String?
    public let visibility: String
    public let judicialSecrecy: Bool?
    public let teamId: String?
    public let team: MatterNamedRef?
    public let isImportant: Bool
    public let isMonitored: Bool
    public let monitorStatus: String?
    public let lastMovementAt: Date?
    public let closedAt: Date?
    public let folder: MatterFolderRef?
    public let parentMatter: MatterRelatedRef?
    public let attached: [MatterRelatedRef]
    public let instances: [MatterInstanceRow]
    public let honoraryBannerDismissed: Bool?
    public let fromConsultation: MatterConsultationRef?
    public let parties: [MatterParty]
    public let clientNames: [String]
    public let version: Int
    public let createdAt: Date?
    public let updatedAt: Date?
    public let permissions: MatterPermissions
    /// Só na resposta de `POST /matters/{id}/monitor`.
    public let quota: MatterMonitoringQuota?

    public var isCase: Bool { type == "CASE" }
    public var isLawsuit: Bool { type == "LAWSUIT" }
    public var isActive: Bool { status == "ACTIVE" }
    public var mainClient: MatterParty? { parties.first { $0.isMainClient } ?? parties.first { $0.isClient } }
    /// Juízo único, como `formatMatterCourt` (sem trechos repetidos).
    public var courtText: String { MatterCourtText.format([courtDivision, courtBranch, courtForum]) }
    public var accessRef: MatterRef {
        MatterRef(createdById: createdById, responsibleId: responsibleId ?? "", visibility: visibility, teamId: teamId, participantIds: [])
    }
}

public struct MatterConsultationRef: Decodable, Sendable, Hashable {
    public let id: String
    public let subject: String
}

// MARK: - Visão geral

public struct MatterInstancesResponse: Decodable, Sendable, Hashable {
    public struct Root: Decodable, Sendable, Hashable {
        public let instance: String?
        public let status: String?
        public let isMonitored: Bool?
        public let monitorStatus: String?
        public let cnjNumber: String?
    }

    public let root: Root
    public let items: [MatterInstanceRow]
}

public struct MatterNextActivity: Decodable, Sendable, Identifiable, Hashable {
    public let id: String
    public let type: String
    public let title: String
    public let dueDate: LocalDate?
    public let startAt: Date?
    public let allDay: Bool?
    public let status: String?
    public let priority: Int?
    public let responsibleId: String?
    public let responsibleTeamId: String?
    public let responsibleName: String?
}

public struct MatterOverviewDocument: Decodable, Sendable, Identifiable, Hashable {
    public let id: String
    public let kind: String
    public let description: String
    public let fileName: String?
    public let url: String?
    public let mimeType: String?
    public let createdAt: Date?
}

public struct MatterOverviewConsultation: Decodable, Sendable, Identifiable, Hashable {
    public let id: String
    public let subject: String
    public let status: String?
    public let lastNoteAt: Date?
    public let createdAt: Date?
}

public struct MatterOverviewHonorary: Decodable, Sendable, Identifiable, Hashable {
    public let id: String
    public let kind: String?
    public let description: String?
    public let value: String?
    public let successPct: String?
    public let dueDate: LocalDate?
    public let status: String
}

public struct MatterOverviewExpense: Decodable, Sendable, Identifiable, Hashable {
    public let id: String
    public let description: String
    public let value: String
    public let date: LocalDate?
    public let status: String
}

public struct MatterOverview: Decodable, Sendable, Hashable {
    public struct Movements: Decodable, Sendable, Hashable {
        public let total: Int
        public let items: [MatterMovement]
    }

    public struct Demands: Decodable, Sendable, Hashable {
        public let count: Int
        public let totals: MatterDemandTotals
        public let items: [MatterDemand]
        public let lastCorrectedAt: Date?
    }

    public struct Attachments: Decodable, Sendable, Hashable {
        public let parent: MatterRelatedRef?
        public let children: [MatterRelatedRef]
    }

    public struct NextActivities: Decodable, Sendable, Hashable {
        public let open: Int
        public let done: Int
        public let overdue: Int
        public let canceled: Int
        public let items: [MatterNextActivity]
    }

    public struct Documents: Decodable, Sendable, Hashable {
        public let total: Int
        public let items: [MatterOverviewDocument]
    }

    public struct Consultations: Decodable, Sendable, Hashable {
        public let total: Int
        public let items: [MatterOverviewConsultation]
    }

    public struct Honoraries: Decodable, Sendable, Hashable {
        public let billed: String
        public let toBill: String
        public let total: String
        public let count: Int
        public let items: [MatterOverviewHonorary]?
    }

    public struct Expenses: Decodable, Sendable, Hashable {
        public let reimbursed: String
        public let toReimburse: String
        public let total: String
        public let count: Int
        public let items: [MatterOverviewExpense]?
    }

    public let matter: MatterDetail
    public let honoraryBanner: Bool
    public let movements: Movements
    public let instances: MatterInstancesResponse
    public let demands: Demands
    public let attachments: Attachments
    public let nextActivities: NextActivities
    public let documents: Documents
    public let consultations: Consultations
    /// Nulos sem `honoraries.access` ou sem o plano `billing`.
    public let honoraries: Honoraries?
    public let expenses: Expenses?

    /// Mesma visão geral com o processo atualizado (depois de uma ação que devolve `MatterDetail`).
    public func replacing(matter: MatterDetail) -> MatterOverview {
        MatterOverview(matter: matter, honoraryBanner: honoraryBanner, movements: movements, instances: instances, demands: demands,
                       attachments: attachments, nextActivities: nextActivities, documents: documents, consultations: consultations,
                       honoraries: honoraries, expenses: expenses)
    }

    public init(matter: MatterDetail, honoraryBanner: Bool, movements: Movements, instances: MatterInstancesResponse, demands: Demands,
                attachments: Attachments, nextActivities: NextActivities, documents: Documents, consultations: Consultations,
                honoraries: Honoraries?, expenses: Expenses?) {
        self.matter = matter
        self.honoraryBanner = honoraryBanner
        self.movements = movements
        self.instances = instances
        self.demands = demands
        self.attachments = attachments
        self.nextActivities = nextActivities
        self.documents = documents
        self.consultations = consultations
        self.honoraries = honoraries
        self.expenses = expenses
    }
}

// MARK: - Andamentos

public struct MatterMovementActivity: Decodable, Sendable, Identifiable, Hashable {
    public let id: String
    public let title: String
    public let status: String
    public let startAt: Date?
    public let sourceMovementId: String?
}

public struct MatterMovementMatter: Decodable, Sendable, Hashable {
    public let id: String
    public let title: String
    public let type: String
    public let cnjNumber: String?
}

public struct MatterMovement: Decodable, Sendable, Identifiable, Hashable {
    public let id: String
    public let matterId: String
    public let instanceId: String?
    /// `MANUAL`, `AUTOMATIC` ou `PUBLICATION` (gravado ao concluir publicação; não editável).
    public let source: String
    public let occurredAt: Date
    public let contentHtml: String
    public let responsibleId: String?
    public let responsibleName: String?
    public let createdById: String?
    public let createdByName: String?
    public let shareWithClient: Bool
    public let provenance: JSONValue?
    public let createdAt: Date?
    /// A visão geral não traz as permissões de cada andamento.
    public let permissions: MatterPermissions?
    public let linkedActivities: [MatterMovementActivity]?
    /// Só nos andamentos globais (`GET /movements`).
    public let matter: MatterMovementMatter?

    public var isManual: Bool { source == "MANUAL" }
    public var parsed: MatterMovementText { MatterMovementText(html: contentHtml) }
    /// "Movimentado por": o tribunal informa no texto; manuais mostram o responsável.
    public var movedBy: String? { source == "AUTOMATIC" ? parsed.by : (responsibleName ?? createdByName) }
}

/// Corpo de `POST/PUT /matters/{id}/movements`.
public struct MatterMovementInput: Encodable, Sendable, Equatable {
    public var contentHtml: String
    public var responsibleId: String?
    public var date: LocalDate
    /// "HH:MM" ou nil.
    public var time: String?
    public var instanceId: String?
    public var shareWithClient: Bool

    public init(contentHtml: String, responsibleId: String?, date: LocalDate, time: String?, instanceId: String?, shareWithClient: Bool) {
        self.contentHtml = contentHtml
        self.responsibleId = responsibleId
        self.date = date
        self.time = time
        self.instanceId = instanceId
        self.shareWithClient = shareWithClient
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(contentHtml, forKey: .contentHtml)
        try c.encode(responsibleId, forKey: .responsibleId)
        try c.encode(date, forKey: .date)
        try c.encode(time, forKey: .time)
        try c.encode(instanceId, forKey: .instanceId)
        try c.encode(shareWithClient, forKey: .shareWithClient)
    }

    enum CodingKeys: String, CodingKey { case contentHtml, responsibleId, date, time, instanceId, shareWithClient }
}

// MARK: - Cadastro e edição

/// Parte no corpo do cadastro (`matterParty`): contato existente (`contactId`) ou novo (`contactName`).
public struct MatterPartyInput: Encodable, Sendable, Hashable, Identifiable {
    public var id = UUID()
    public var contactId: String?
    public var contactName: String?
    /// Nome exibido do contato existente (não vai ao servidor).
    public var contactLabel: String?
    public var roleId: String?
    public var roleName: String?
    public var roleLabel: String?
    public var roleOppositeId: String?
    public var pole: String
    public var isClient: Bool
    public var isMainClient: Bool

    public init(contactId: String? = nil, contactName: String? = nil, contactLabel: String? = nil, roleId: String? = nil, roleName: String? = nil,
                roleLabel: String? = nil, roleOppositeId: String? = nil, pole: String, isClient: Bool = false, isMainClient: Bool = false) {
        self.contactId = contactId
        self.contactName = contactName
        self.contactLabel = contactLabel
        self.roleId = roleId
        self.roleName = roleName
        self.roleLabel = roleLabel
        self.roleOppositeId = roleOppositeId
        self.pole = pole
        self.isClient = isClient
        self.isMainClient = isMainClient
    }

    /// Linha da parte já cadastrada (edição): nomes nulos, como `mergeMatterEdit`.
    public init(_ p: MatterParty) {
        self.init(contactId: p.contactId, contactLabel: p.contactName, roleId: p.roleId, roleLabel: p.roleName, roleOppositeId: p.roleOppositeId,
                  pole: MatterPoles.editablePole(p.pole, roleName: p.roleName, isClient: p.isClient), isClient: p.isClient, isMainClient: p.isMainClient)
    }

    public var displayName: String { contactLabel ?? contactName ?? "" }
    public var displayRole: String { roleLabel ?? roleName ?? "" }
    public var hasContact: Bool { contactId?.isEmpty == false || contactName?.nilIfBlank != nil }
    public var hasRole: Bool { roleId?.isEmpty == false || roleName?.nilIfBlank != nil }
    public var isBlank: Bool { !hasContact && !hasRole }

    enum CodingKeys: String, CodingKey { case contactId, contactName, roleId, roleName, pole, isClient, isMainClient }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(contactId, forKey: .contactId)
        try c.encode(contactId == nil ? contactName?.nilIfBlank : nil, forKey: .contactName)
        try c.encode(roleId, forKey: .roleId)
        try c.encode(roleId == nil ? roleName?.nilIfBlank : nil, forKey: .roleName)
        try c.encode(pole, forKey: .pole)
        try c.encode(isClient, forKey: .isClient)
        try c.encode(isClient && isMainClient, forKey: .isMainClient)
    }
}

/// Corpo completo de `POST /matters` e `PUT /matters/{id}` (o PUT é sempre completo).
public struct MatterInput: Encodable, Sendable, Equatable {
    public var type: String
    public var title: String
    public var parties: [MatterPartyInput]
    public var instance: String?
    public var cnjNumber: String?
    public var courtId: String?
    public var courtDivision: String?
    public var courtBranch: String?
    public var courtForum: String?
    public var actionType: String?
    public var tribunalUrl: String?
    public var subject: String?
    public var notes: String?
    public var claimValue: String?
    public var convictionValue: String?
    public var distributedAt: LocalDate?
    public var responsibleId: String?
    public var responsibleTeamId: String?
    public var visibility: String
    public var teamId: String?
    public var fromConsultationId: String?
    public var judicialSecrecy: Bool

    public init(type: String = "LAWSUIT", title: String = "", parties: [MatterPartyInput] = [], instance: String? = "FIRST", cnjNumber: String? = nil,
                courtId: String? = nil, courtDivision: String? = nil, courtBranch: String? = nil, courtForum: String? = nil, actionType: String? = nil,
                tribunalUrl: String? = nil, subject: String? = nil, notes: String? = nil, claimValue: String? = nil, convictionValue: String? = nil,
                distributedAt: LocalDate? = nil, responsibleId: String? = nil, responsibleTeamId: String? = nil, visibility: String = "PUBLIC",
                teamId: String? = nil, fromConsultationId: String? = nil, judicialSecrecy: Bool = false) {
        self.type = type
        self.title = title
        self.parties = parties
        self.instance = instance
        self.cnjNumber = cnjNumber
        self.courtId = courtId
        self.courtDivision = courtDivision
        self.courtBranch = courtBranch
        self.courtForum = courtForum
        self.actionType = actionType
        self.tribunalUrl = tribunalUrl
        self.subject = subject
        self.notes = notes
        self.claimValue = claimValue
        self.convictionValue = convictionValue
        self.distributedAt = distributedAt
        self.responsibleId = responsibleId
        self.responsibleTeamId = responsibleTeamId
        self.visibility = visibility
        self.teamId = teamId
        self.fromConsultationId = fromConsultationId
        self.judicialSecrecy = judicialSecrecy
    }

    /// Estado atual do processo, para mesclar só o grupo editado (`mergeMatterEdit`).
    public init(_ m: MatterDetail) {
        self.init(type: m.type, title: m.title, parties: m.parties.map(MatterPartyInput.init), instance: m.instance, cnjNumber: m.cnjNumber,
                  courtId: m.courtId, courtDivision: m.courtDivision, courtBranch: m.courtBranch, courtForum: m.courtForum, actionType: m.actionType,
                  tribunalUrl: m.tribunalUrl, subject: m.subject, notes: m.notes, claimValue: m.claimValue, convictionValue: m.convictionValue,
                  distributedAt: m.distributedAt, responsibleId: m.responsibleTeamId == nil ? m.responsibleId : nil,
                  responsibleTeamId: m.responsibleTeamId, visibility: m.visibility, teamId: m.teamId, judicialSecrecy: m.judicialSecrecy ?? false)
    }

    /// Título derivado das partes ("Autor e Outro x Réu").
    public var generatedTitle: String {
        MatterTitle.make(parties.map { (name: $0.displayName, roleName: $0.displayRole, pole: $0.pole) })
    }

    /// Corpo pronto para envio: título das partes, linhas vazias fora, campos judiciais limpos no extrajudicial.
    public func normalized() -> MatterInput {
        var b = self
        b.parties = parties.filter { !$0.isBlank }
        b.title = MatterTitle.make(b.parties.map { (name: $0.displayName, roleName: $0.displayRole, pole: $0.pole) })
        b.cnjNumber = cnjNumber.flatMap { MatterCNJ.digits($0).nilIfBlank }
        b.tribunalUrl = tribunalUrl?.nilIfBlank
        b.courtDivision = courtDivision?.nilIfBlank
        b.actionType = actionType?.nilIfBlank
        b.subject = subject?.nilIfBlank
        b.notes = notes?.nilIfBlank
        if type == "CASE" {
            b.cnjNumber = nil
            b.tribunalUrl = nil
            b.claimValue = nil
            b.convictionValue = nil
            b.distributedAt = nil
        }
        if visibility != "TEAM" { b.teamId = nil }
        return b
    }

    enum CodingKeys: String, CodingKey {
        case type, title, parties, instance, cnjNumber, courtId, courtDivision, courtBranch, courtForum, actionType, tribunalUrl, subject, notes
        case claimValue, convictionValue, distributedAt, responsibleId, responsibleTeamId, visibility, teamId, fromConsultationId, judicialSecrecy
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(type, forKey: .type)
        try c.encode(title, forKey: .title)
        try c.encode(parties, forKey: .parties)
        try c.encode(instance, forKey: .instance)
        try c.encode(cnjNumber, forKey: .cnjNumber)
        try c.encode(courtId, forKey: .courtId)
        try c.encode(courtDivision, forKey: .courtDivision)
        try c.encode(courtBranch, forKey: .courtBranch)
        try c.encode(courtForum, forKey: .courtForum)
        try c.encode(actionType, forKey: .actionType)
        try c.encode(tribunalUrl, forKey: .tribunalUrl)
        try c.encode(subject, forKey: .subject)
        try c.encode(notes, forKey: .notes)
        // Valores ausentes não alteram a coluna; nulos limpam. O formulário sempre informa os dois.
        try c.encode(claimValue, forKey: .claimValue)
        try c.encode(convictionValue, forKey: .convictionValue)
        try c.encode(distributedAt, forKey: .distributedAt)
        try c.encode(responsibleId, forKey: .responsibleId)
        try c.encode(responsibleTeamId, forKey: .responsibleTeamId)
        try c.encode(visibility, forKey: .visibility)
        try c.encode(teamId, forKey: .teamId)
        try c.encodeIfPresent(fromConsultationId, forKey: .fromConsultationId)
        try c.encode(judicialSecrecy, forKey: .judicialSecrecy)
    }
}

/// Grupos de edição do detalhe (`MATTER_EDIT_GROUPS`): o PUT é completo, mas só os campos do grupo mudam.
public enum MatterEditGroup: String, Sendable, CaseIterable, Identifiable {
    case process, parties, access, values, notes

    public var id: String { rawValue }

    public func title(isCase: Bool) -> String {
        switch self {
        case .process: "Dados processuais"
        case .parties: "Partes e envolvidos"
        case .access: "Responsável e acesso"
        case .values: "Valores cadastrais"
        case .notes: isCase ? "Descrição e observações" : "Assunto e observações"
        }
    }

    /// Mescla os campos do grupo editado sobre o processo atual (`mergeMatterEdit`).
    public func merge(current m: MatterDetail, edited e: MatterInput) -> MatterInput {
        var body = MatterInput(m)
        switch self {
        case .process:
            body.type = e.type
            body.instance = e.instance
            body.cnjNumber = e.cnjNumber
            body.courtId = e.courtId
            body.actionType = e.actionType
            body.tribunalUrl = e.tribunalUrl
            body.distributedAt = e.distributedAt
            if e.courtDivision?.nilIfBlank != m.courtText.nilIfBlank {
                body.courtDivision = e.courtDivision
                body.courtBranch = nil
                body.courtForum = nil
            }
            body.judicialSecrecy = e.judicialSecrecy
        case .parties:
            body.parties = e.parties
        case .access:
            body.responsibleId = e.responsibleId
            body.responsibleTeamId = e.responsibleTeamId
            body.visibility = e.visibility
            body.teamId = e.teamId
            body.judicialSecrecy = e.judicialSecrecy
        case .values:
            body.claimValue = e.claimValue
            body.convictionValue = e.convictionValue
        case .notes:
            body.subject = e.subject
            body.notes = e.notes
        }
        var out = body.normalized()
        if self != .parties {
            // O título só muda quando as partes mudam (o servidor grava o que vier).
            out.title = m.title
        }
        return out
    }
}

// MARK: - Consulta pelo número (POST /matters/lookup)

public struct MatterLookupParty: Decodable, Sendable, Hashable {
    public let contactId: String?
    public let contactName: String
    public let roleId: String?
    public let roleName: String?
    public let pole: String?
    public let isClient: Bool
}

public struct MatterLookupResult: Decodable, Sendable, Hashable {
    public let cnjNumber: String
    public let court: MatterCourtRef?
    public let instance: String?
    public let courtDivision: String?
    public let actionType: String?
    public let subject: String?
    public let claimValue: String?
    public let distributedAt: LocalDate?
    public let parties: [MatterLookupParty]

    /// Junta as partes encontradas às já informadas (`mergeLookupParties`).
    public func mergedParties(into current: [MatterPartyInput]) -> [MatterPartyInput] {
        var result = current.filter { !$0.isBlank }
        for party in parties {
            let name = party.contactName.trimmingCharacters(in: .whitespaces).lowercased()
            let pole = party.pole ?? MatterPoles.pole(forRole: party.roleName) ?? (party.isClient ? "ACTIVE" : "PASSIVE")
            if let i = result.firstIndex(where: { (party.contactId != nil && $0.contactId == party.contactId) || $0.displayName.trimmingCharacters(in: .whitespaces).lowercased() == name }) {
                if !result[i].hasRole {
                    result[i].roleId = party.roleId
                    result[i].roleName = party.roleId == nil ? party.roleName : nil
                    result[i].roleLabel = party.roleName
                    result[i].pole = pole
                }
            } else {
                result.append(MatterPartyInput(contactId: party.contactId, contactName: party.contactId == nil ? party.contactName : nil,
                                               contactLabel: party.contactName, roleId: party.roleId, roleName: party.roleId == nil ? party.roleName : nil,
                                               roleLabel: party.roleName, pole: pole, isClient: party.isClient))
            }
        }
        return MatterPoles.withEmptyPoles(result)
    }
}

// MARK: - Recursos e desdobramentos

public struct MatterInstanceInput: Encodable, Sendable, Equatable {
    public var kind: String
    public var mode: String
    public var parentId: String?
    public var instance: String
    public var courtId: String
    public var searchType: String?
    public var cnjNumber: String?
    public var monitor: Bool

    public init(kind: String, mode: String, parentId: String?, instance: String, courtId: String, searchType: String?, cnjNumber: String?, monitor: Bool) {
        self.kind = kind
        self.mode = mode
        self.parentId = parentId
        self.instance = instance
        self.courtId = courtId
        self.searchType = searchType
        self.cnjNumber = cnjNumber
        self.monitor = monitor
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(kind, forKey: .kind)
        try c.encode(mode, forKey: .mode)
        try c.encode(parentId, forKey: .parentId)
        try c.encode(instance, forKey: .instance)
        try c.encode(courtId, forKey: .courtId)
        try c.encode(mode == "AUTO" ? searchType : nil, forKey: .searchType)
        try c.encode(cnjNumber.flatMap { MatterCNJ.digits($0).nilIfBlank }, forKey: .cnjNumber)
        try c.encode(monitor, forKey: .monitor)
    }

    enum CodingKeys: String, CodingKey { case kind, mode, parentId, instance, courtId, searchType, cnjNumber, monitor }
}

// MARK: - Valores do processo (demandas)

public struct MatterDemandTotals: Decodable, Sendable, Hashable {
    public let original: String
    public let corrected: String
    public let provision: String
    public let correctedProvision: String
}

public struct MatterDemand: Decodable, Sendable, Identifiable, Hashable {
    public let id: String
    public let subject: String
    public let originalValue: String
    public let baseDate: LocalDate
    public let indexCode: String?
    public let interestType: Int?
    public let interestPct: String?
    public let penaltyType: Int?
    public let penaltyPct: String?
    public let risk: Int?
    public let riskLabel: String?
    public let provisionPct: String?
    public let correctedValue: String?
    public let correctedAt: Date?
    public let provisionValue: String
    public let correctedProvisionValue: String
    public let indexMissing: Bool?
    public let calc: JSONValue?
}

public struct MatterDemandsResponse: Decodable, Sendable, Hashable {
    public struct MatterInfo: Decodable, Sendable, Hashable {
        public let id: String
        public let title: String
        public let type: String
        public let canEdit: Bool?
    }

    public let matter: MatterInfo
    public let items: [MatterDemand]
    public let totals: MatterDemandTotals
    public let lastCorrectedAt: Date?
}

public struct MatterDemandRecalc: Decodable, Sendable, Hashable {
    public let items: [MatterDemand]
    public let totals: MatterDemandTotals
    public let lastCorrectedAt: Date?
    public let indexMissing: Bool
}

public struct MatterDemandTypes: Decodable, Sendable, Hashable {
    public struct Index: Decodable, Sendable, Hashable, Identifiable {
        public let value: String
        public let label: String
        public let hasSeries: Bool
        public let lastMonth: String?
        public var id: String { value }

        /// "IPCA (até 10/2026)"
        public var display: String {
            guard hasSeries, let m = lastMonth else { return label }
            return "\(label) (até \(m.split(separator: "-").reversed().joined(separator: "/")))"
        }
    }

    public struct Option: Decodable, Sendable, Hashable, Identifiable {
        public let value: Int
        public let label: String
        public var id: Int { value }
    }

    public let economicIndexes: [Index]
    public let riskTypes: [Option]
    public let chargeTypes: [Option]?
}

/// Corpo de `POST/PUT /matters/{id}/demands`. Percentuais como texto (vírgula aceita).
public struct MatterDemandInput: Encodable, Sendable, Equatable {
    public var subject: String
    public var originalValue: String
    public var baseDate: LocalDate
    public var indexCode: String?
    public var interestType: Int
    public var interestPct: String?
    public var penaltyType: Int
    public var penaltyPct: String?
    public var risk: Int?
    public var provisionPct: String?

    public init(subject: String, originalValue: String, baseDate: LocalDate, indexCode: String?, interestType: Int = 1, interestPct: String?,
                penaltyType: Int = 1, penaltyPct: String?, risk: Int?, provisionPct: String?) {
        self.subject = subject
        self.originalValue = originalValue
        self.baseDate = baseDate
        self.indexCode = indexCode
        self.interestType = interestType
        self.interestPct = interestPct
        self.penaltyType = penaltyType
        self.penaltyPct = penaltyPct
        self.risk = risk
        self.provisionPct = provisionPct
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(subject.trimmingCharacters(in: .whitespacesAndNewlines), forKey: .subject)
        try c.encode(originalValue, forKey: .originalValue)
        try c.encode(baseDate, forKey: .baseDate)
        try c.encode(indexCode?.nilIfBlank, forKey: .indexCode)
        try c.encode(interestType, forKey: .interestType)
        try c.encode(interestPct?.nilIfBlank, forKey: .interestPct)
        try c.encode(penaltyType, forKey: .penaltyType)
        try c.encode(penaltyPct?.nilIfBlank, forKey: .penaltyPct)
        try c.encode(risk, forKey: .risk)
        try c.encode(provisionPct?.nilIfBlank, forKey: .provisionPct)
    }

    enum CodingKeys: String, CodingKey { case subject, originalValue, baseDate, indexCode, interestType, interestPct, penaltyType, penaltyPct, risk, provisionPct }
}

// MARK: - Tarefas em segundo plano (GET /jobs/{id})

public struct MatterBulkResult: Decodable, Sendable, Hashable {
    public struct Failure: Decodable, Sendable, Hashable {
        public let id: String
        public let title: String?
        public let message: String
    }

    public let action: String?
    public let total: Int
    public let done: Int
    public let failed: Int
    public let errors: [Failure]
}

public struct MatterJobStatus: Decodable, Sendable, Hashable {
    public let id: String
    public let name: String?
    /// `waiting`, `delayed`, `active`, `completed` ou `failed`.
    public let state: String
    public let progress: JSONValue?
    public let result: MatterBulkResult?
    public let failedReason: String?

    public var isFinished: Bool { state == "completed" || state == "failed" }
    public var progressPercent: Double { progress?.doubleValue ?? 0 }
}

public struct MatterJobRef: Decodable, Sendable, Hashable {
    public let jobId: String
}
