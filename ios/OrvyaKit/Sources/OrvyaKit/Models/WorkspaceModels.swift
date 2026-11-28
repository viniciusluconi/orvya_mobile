import Foundation

// Área de trabalho (`backend/app/Modules/Workspace`) e os indicadores de outros módulos que aparecem nela.

public struct WorkspaceSummary: Decodable, Sendable, Hashable {
    public struct Commitments: Decodable, Sendable, Hashable {
        public let today: Int
        public let overdue: Int
        public let next7Days: Int
    }

    public struct Matters: Decodable, Sendable, Hashable {
        public let newMovementsToday: Int
        public let withoutMovements30dActive: Int
        public let withoutMovements60dActive: Int
    }

    public let commitments: Commitments
    public let matters: Matters
}

/// Compromissos em aberto por dia do mês (`{ days: { "YYYY-MM-DD": n } }`, só os dias com compromisso).
public struct WorkspaceCalendar: Decodable, Sendable, Hashable {
    public let days: [String: Int]

    enum CodingKeys: String, CodingKey { case days }

    public init(days: [String: Int]) { self.days = days }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Mês sem compromissos chega como `{}` ou, em PHP, como lista vazia `[]`.
        if let d = try? c.decode([String: Int].self, forKey: .days) {
            days = d
        } else {
            days = [:]
        }
    }

    public func count(on day: LocalDate) -> Int { days[day.iso] ?? 0 }
}

/// Resumo por período (`GET /dashboards/my-activities`).
public struct WorkspaceMyActivities: Decodable, Sendable, Hashable {
    public struct ByType: Decodable, Sendable, Hashable {
        public let type: ActivityType
        public let concluded: Int
        public let overdue: Int
        public let open: Int
    }

    public let period: String
    public let from: LocalDate?
    public let to: LocalDate?
    public let concluded: Int
    public let overdue: Int
    public let open: Int
    public let byType: [ByType]
    public let updatedAt: Date?
}

/// Números do escritório (`GET /workspace/statistics`); valores em reais `null` sem permissão.
public struct WorkspaceStatistics: Decodable, Sendable, Hashable {
    public let activeConsultations: Int
    public let honorariesToBill: String?
    public let expensesToBill: String?
    public let documents30d: Int
    public let movements30d: Int
    public let updatedAt: Date?
}

/// Lembretes das atividades em aberto da pessoa (`GET /workspace/reminders`).
public struct WorkspaceReminders: Decodable, Sendable, Hashable {
    public struct Item: Decodable, Sendable, Hashable, Identifiable {
        public let id: String
        public let type: ActivityType
        public let title: String
        public let dueDate: LocalDate?
        public let startAt: Date?
        public let endAt: Date?
        public let allDay: Bool?
        public let responsibleId: String?
        public let responsibleTeamId: String?
        public let matter: WorkspaceMatterRef?
    }

    public let today: [Item]
    public let tomorrow: [Item]
    public let future: [Item]
}

/// Processo resumido (`{ id, title }`).
public struct WorkspaceMatterRef: Decodable, Sendable, Hashable, Identifiable {
    public let id: String
    public let title: String
}

/// Processos recentes ou importantes (`GET /workspace/matters`).
public struct WorkspaceMatter: Decodable, Sendable, Hashable, Identifiable {
    public let id: String
    public let title: String
    public let type: String?
    public let cnjNumber: String?
    public let isImportant: Bool?
    public let updatedAt: Date?
    public let lastMovementAt: Date?
    public let responsibleId: String?
}

/// Período do resumo `my-activities`.
public enum WorkspacePeriod: String, Sendable, CaseIterable {
    case today = "TODAY", week = "WEEK", month = "MONTH", nextWeek = "NEXT_WEEK"

    public var label: String {
        switch self {
        case .today: "Hoje"
        case .week: "Esta semana"
        case .month: "Este mês"
        case .nextWeek: "Próxima semana"
        }
    }
}

// MARK: - Indicadores de outros módulos exibidos na Área de trabalho

/// Conta financeira, só com os campos do card Financeiro (`GET /financial/accounts`).
public struct WorkspaceFinancialAccount: Decodable, Sendable, Hashable, Identifiable {
    public let id: String
    public let name: String
    public let isDefault: Bool?
    public let isActive: Bool
    public let chargeEnabled: Bool?
    public let balance: String?
    public let forecastBalance: String?
}

/// Totais da lista de lançamentos (`GET /financial/entries?limit=1` → `totals`).
public struct WorkspaceEntriesTotals: Decodable, Sendable, Hashable {
    public let settledBalance: String?
    public let inPending: String?
    public let outPending: String?
    public let settledCount: Int?
    public let inPendingCount: Int?
    public let outPendingCount: Int?
}

public struct WorkspaceEntriesPage: Decodable, Sendable {
    public let totals: WorkspaceEntriesTotals?
}

/// Situação das cobranças de uma conta (`GET /financial/charges/summary`).
public struct WorkspaceChargeSummary: Decodable, Sendable, Hashable {
    public struct Group: Decodable, Sendable, Hashable {
        public let count: Int
        public let value: String
        public let netValue: String?
    }

    public let groups: [String: Group]

    /// Recebidas, Confirmadas, Aguardando pagamento e Vencidas (`CHARGE_GROUPS`).
    public static let order = ["RECEIVED", "CONFIRMED", "PENDING", "OVERDUE"]

    public static func label(_ group: String) -> String {
        switch group {
        case "RECEIVED": "Recebidas"
        case "CONFIRMED": "Confirmadas"
        case "PENDING": "Aguardando pagamento"
        case "OVERDUE": "Vencidas"
        default: group
        }
    }
}

/// Contadores das pastas do ODSign (`GET /odsign/envelopes/counts`): só o que o card usa.
public struct WorkspaceEnvelopeCounts: Decodable, Sendable, Hashable {
    public let progress: Int?
}

/// Envelope concluído (`GET /odsign/envelopes?folder=completed&period=7d`): só a data de conclusão.
public struct WorkspaceCompletedEnvelope: Decodable, Sendable, Hashable, Identifiable {
    public let id: String
    public let completedAt: Date?
}

/// Concluídos hoje e na semana (domingo a sábado), contados no aparelho como no web.
public struct WorkspaceEnvelopeTotals: Sendable, Hashable {
    public let today: Int
    public let week: Int

    public init(today: Int, week: Int) {
        self.today = today
        self.week = week
    }
}
