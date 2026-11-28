import Foundation

/// Matriz de permissões do escritório, igual a `Permissions` de `@orvya/shared` (o servidor confere de novo cada ação;
/// aqui só se escondem ou desabilitam os botões).
public enum OfficeAction: Sendable {
    case adminAccess, financialAccess, honorariesAccess, publicationsAccess, activityCreateLegal, recordsCreate, recordsEditOthers, planManage
}

public enum ActivityType: String, Codable, Sendable, CaseIterable {
    case task = "TASK", event = "EVENT", deadline = "DEADLINE", hearing = "HEARING", record = "RECORD"

    public var label: String {
        switch self {
        case .task: "Tarefa"
        case .event: "Evento"
        case .deadline: "Prazo"
        case .hearing: "Audiência"
        case .record: "Registro"
        }
    }

    public var isLegal: Bool { self == .deadline || self == .hearing }
    /// Tipos agendáveis (sem o Registro, que só existe na aba Atividades do processo).
    public static let scheduled: [ActivityType] = [.task, .event, .deadline, .hearing]
}

public struct ActivityRef: Sendable {
    public var type: ActivityType
    public var createdById: String
    public var responsibleId: String?
    public var responsibleTeamId: String?
    public var participantIds: [String]

    public init(type: ActivityType, createdById: String, responsibleId: String?, responsibleTeamId: String? = nil, participantIds: [String] = []) {
        self.type = type
        self.createdById = createdById
        self.responsibleId = responsibleId
        self.responsibleTeamId = responsibleTeamId
        self.participantIds = participantIds
    }
}

public struct MatterRef: Sendable {
    public var createdById: String
    public var responsibleId: String
    public var visibility: String
    public var teamId: String?
    public var participantIds: [String]

    public init(createdById: String, responsibleId: String, visibility: String, teamId: String?, participantIds: [String]) {
        self.createdById = createdById
        self.responsibleId = responsibleId
        self.visibility = visibility
        self.teamId = teamId
        self.participantIds = participantIds
    }
}

public extension MemberContext {
    private var isCoordinator: Bool { profile == .coordinator }

    private func isResponsible(_ a: ActivityRef) -> Bool {
        a.responsibleId == userId || (a.responsibleTeamId.map { (teamIds ?? []).contains($0) } ?? false)
    }

    func can(_ action: OfficeAction) -> Bool {
        switch action {
        case .adminAccess: isAdmin
        case .financialAccess: canAccessFinancial
        case .honorariesAccess: canAccessHonoraries || canAccessFinancial
        case .publicationsAccess: profile != .collaborator
        case .activityCreateLegal: profile != .collaborator
        case .recordsCreate: true
        case .recordsEditOthers: isCoordinator
        case .planManage: isAdmin
        }
    }

    func canCreateActivity(_ type: ActivityType) -> Bool {
        type.isLegal ? profile != .collaborator : true
    }

    func canEditActivity(_ a: ActivityRef) -> Bool {
        if isCoordinator { return true }
        if a.type.isLegal {
            if profile == .collaborator { return false }
            if profile == .supervisedLawyer { return a.createdById == userId }
            return isResponsible(a) || a.createdById == userId
        }
        if profile == .autonomousLawyer { return a.createdById == userId || isResponsible(a) }
        return a.createdById == userId
    }

    func canCompleteActivity(_ a: ActivityRef) -> Bool {
        if a.type == .record { return false }
        if isCoordinator { return true }
        let involved = isResponsible(a) || a.participantIds.contains(userId)
        if a.type.isLegal {
            if profile == .collaborator { return false }
            if profile == .supervisedLawyer { return a.createdById == userId }
            return isResponsible(a)
        }
        if profile == .collaborator { return isResponsible(a) }
        return involved
    }

    func canDeleteActivity(_ a: ActivityRef) -> Bool {
        if isCoordinator { return true }
        if a.type.isLegal, profile == .collaborator { return false }
        return a.createdById == userId
    }

    func canViewMatter(_ m: MatterRef) -> Bool {
        if m.visibility == "PUBLIC" { return true }
        if isCoordinator, isAdmin { return true }
        let own = m.createdById == userId || m.responsibleId == userId || m.participantIds.contains(userId)
        if m.visibility == "PRIVATE" { return own }
        return own || (m.teamId.map { (teamIds ?? []).contains($0) } ?? false)
    }

    func canEditRecord(createdById: String, responsibleId: String?) -> Bool {
        if isCoordinator { return true }
        if profile == .collaborator { return createdById == userId }
        return createdById == userId || responsibleId == userId
    }

    func canDeleteRecord(createdById: String) -> Bool {
        isCoordinator || createdById == userId
    }
}

/// Áreas e papéis da plataforma (Super Admin), como `hasPlatformPermission` do shared.
public enum PlatformArea: String, Sendable, CaseIterable {
    case clients = "CLIENTS", billing = "BILLING", platform = "PLATFORM", operations = "OPERATIONS"

    public var label: String {
        switch self {
        case .clients: "Clientes"
        case .billing: "Cobrança"
        case .platform: "Plataforma"
        case .operations: "Operação"
        }
    }
}

public extension Me.User {
    func hasPlatformArea(_ area: PlatformArea) -> Bool {
        isPrimarySuperAdmin || platformAreas.contains(area.rawValue)
    }

    var isPlatformStaff: Bool { platformRole != .none }
    /// SUPPORT só lê o painel (e responde no Atendimento).
    var canWritePlatform: Bool { platformRole == .superAdmin }
}
