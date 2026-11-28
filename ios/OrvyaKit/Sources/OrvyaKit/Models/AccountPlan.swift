import Foundation

// Plano de uso (`backend/app/Modules/Subscription`): situação da assinatura, limites, uso e faturas em modo consulta.
// O app não mostra preços nem oferece contratação, troca de plano, reativação ou pagamento (App Review 3.1.1):
// os valores existem no modelo só porque a API os envia.

/// Fatura da plataforma (`SubscriptionService::invoiceView`).
public struct SubscriptionInvoice: Decodable, Sendable, Equatable, Identifiable, Hashable {
    public let id: String
    public let kind: String
    public let description: String?
    public let dueDate: Date?
    public let status: String
    public let billingType: String?
    public let paidAt: Date?
    public let failureReason: String?
    public let canceledAt: Date?
    public let createdAt: Date?
    public let simulated: Bool?
    public let issuanceStatus: String?

    public var title: String { description?.nilIfBlank ?? Self.kindLabels[kind] ?? kind }
    public var kindLabel: String { Self.kindLabels[kind] ?? kind }
    public var statusLabel: String { Self.statusLabels[status] ?? status }
    public var isOpen: Bool { ["PENDING", "OVERDUE", "AWAITING_RISK_ANALYSIS"].contains(status) }
    public var isPaid: Bool { ["CONFIRMED", "RECEIVED", "RECEIVED_IN_CASH"].contains(status) }

    public var billingTypeLabel: String? {
        guard let billingType else { return nil }
        return ["PIX": "PIX", "BOLETO": "Boleto", "CREDIT_CARD": "Cartão de crédito", "UNDEFINED": "Página de pagamento"][billingType] ?? billingType
    }

    public var issuanceLabel: String? {
        guard let issuanceStatus else { return nil }
        return ["ISSUED": "Emitida", "VERIFYING": "Em emissão", "FAILED": "Falhou na emissão"][issuanceStatus] ?? issuanceStatus
    }

    public static let kindLabels = ["SUBSCRIPTION": "Assinatura", "PRORATION": "Pro-rata", "MANUAL": "Avulsa", "AI_CREDITS": "Créditos de IA"]
    public static let statusLabels = [
        "PENDING": "Em aberto", "AWAITING_RISK_ANALYSIS": "Em análise", "CONFIRMED": "Confirmada", "RECEIVED": "Recebida",
        "RECEIVED_IN_CASH": "Recebida em dinheiro", "OVERDUE": "Vencida", "REFUND_REQUESTED": "Estorno solicitado",
        "REFUND_IN_PROGRESS": "Estorno em andamento", "REFUNDED": "Estornada", "CHARGEBACK_REQUESTED": "Chargeback",
        "CHARGEBACK_DISPUTE": "Disputa de chargeback", "AWAITING_CHARGEBACK_REVERSAL": "Aguardando reversão", "CANCELED": "Cancelada",
    ]
}

/// `GET /subscription`.
public struct SubscriptionOverview: Decodable, Sendable, Equatable {
    public struct Tenant: Decodable, Sendable, Equatable {
        public let id: String
        public let name: String
        public let status: String
        public let trialEndsAt: Date?
        public let trialDaysLeft: Int?
        public let readOnly: Bool
        public let suspendedReason: String?
    }

    public struct Subscription: Decodable, Sendable, Equatable {
        public struct PlanRef: Decodable, Sendable, Equatable {
            public let id: String?
            public let code: String
            public let name: String
        }

        public let id: String
        public let status: String
        public let cycle: String
        public let billingType: String?
        public let isComplimentary: Bool
        public let currentPeriodStart: Date?
        public let currentPeriodEnd: Date?
        public let cancelAt: Date?
        public let canceledAt: Date?
        public let cancelReason: String?
        public let pendingPlan: PlanRef?
        public let pendingCycle: String?
        public let pendingChangeAt: Date?
        public let plan: PlanRef

        public var statusLabel: String { Self.statusLabels[status] ?? status }
        public var cycleLabel: String { SubscriptionOverview.cycleLabel(cycle) }
        public var hasScheduledChange: Bool { pendingPlan != nil || pendingCycle != nil }
        public var cancelScheduled: Bool { cancelAt != nil && status != "CANCELED" }
        /// Cancelar é permitido em qualquer situação ativa, sem cancelamento já agendado.
        public var canCancel: Bool { !["CANCELED", "PENDING_PAYMENT", "TRIAL"].contains(status) && cancelAt == nil && !isComplimentary }

        public static let statusLabels = [
            "TRIAL": "Teste grátis", "PENDING_PAYMENT": "Aguardando pagamento", "ACTIVE": "Ativa", "PAST_DUE": "Inadimplente",
            "SUSPENDED": "Suspensa", "CANCELED": "Cancelada",
        ]
    }

    public let mode: String?
    public let tenant: Tenant
    public let subscription: Subscription?
    public let limits: PlanLimitsInfo
    public let usage: PlanUsageInfo
    public let openInvoice: SubscriptionInvoice?
    public let overdueInvoice: SubscriptionInvoice?

    public static func cycleLabel(_ cycle: String) -> String { ["MONTHLY": "Mensal", "YEARLY": "Anual"][cycle] ?? cycle }

    /// Uso de um limite em fração (0–1), quando o limite é positivo.
    public static func ratio(used: Int, max: Double?) -> Double? {
        guard let max, max > 0 else { return nil }
        return min(1, Double(used) / max)
    }

    /// Motivos do cancelamento (`CANCEL_REASONS`).
    public static let cancelReasons = ["Preço", "Não estou usando", "Mudança para outro sistema", "Encerramento do escritório", "Outro"]
}

/// `POST /subscription/cancel`.
public struct SubscriptionCancelResult: Decodable, Sendable, Equatable {
    public let status: String?
    public let cancelAt: Date?
}

/// Filtro da tabela de faturas (Todas, Em aberto, Pagas) e busca pela descrição.
public enum InvoiceFilter: String, Sendable, CaseIterable, Identifiable {
    case all = "ALL", open = "OPEN", paid = "PAID"

    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .all: "Todas"
        case .open: "Em aberto"
        case .paid: "Pagas"
        }
    }

    public func apply(_ list: [SubscriptionInvoice], search: String) -> [SubscriptionInvoice] {
        let q = search.trimmingCharacters(in: .whitespaces).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: BR.locale)
        return list.filter { i in
            switch self {
            case .all: true
            case .open: i.isOpen
            case .paid: i.isPaid
            }
        }.filter { i in
            q.isEmpty || "\(i.title) \(i.statusLabel)".folding(options: [.caseInsensitive, .diacriticInsensitive], locale: BR.locale).contains(q)
        }
    }
}
