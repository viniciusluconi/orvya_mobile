import Foundation

// Configurações › Integrações: ODSign (`backend/app/Modules/Odsign`) e o credenciamento de cobranças por conta
// financeira (`backend/app/Modules/Asaas/TenantAsaasController`).

/// `GET /odsign/connection`.
public struct IntegrationOdsignConnection: Decodable, Sendable, Equatable {
    public struct Account: Decodable, Sendable, Equatable {
        public let id: String?
        public let name: String
    }

    public struct Person: Decodable, Sendable, Equatable {
        public let name: String
        public let email: String?
        public let roleLabel: String?
    }

    public struct ConnectedBy: Decodable, Sendable, Equatable {
        public let id: String?
        public let name: String
    }

    public let connected: Bool
    /// `ACTIVE`, `ACCOUNT_INACTIVE`, `RECONNECT_REQUIRED`, `REVOKED` ou `nil` (não conectada).
    public let status: String?
    public let statusLabel: String?
    public let canManage: Bool
    public let oauthAvailable: Bool?
    public let appUrl: String?
    public let autoArchive: Bool?
    public let lastSyncAt: Date?
    public let account: Account?
    /// Plano no ODSign (leitura do `GET /api/v1/account` do ODSign), sem esquema fixo.
    public let plan: JSONValue?
    public let reason: String?
    public let connectedAs: Person?
    public let connectedBy: ConnectedBy?
    public let connectedAt: Date?
    public let lastCheckedAt: Date?
    public let lastError: String?
    public let message: String?
    public let revokedOnOdsign: Bool?

    public var needsReconnect: Bool { status == "RECONNECT_REQUIRED" || status == "REVOKED" }
    public var stopped: Bool { status != nil && status != "ACTIVE" }

    /// Uso do mês no plano ("x de y no mês", "ilimitado", "não incluído").
    public struct PlanUsageLine: Sendable, Equatable {
        public let label: String
        public let text: String
        public let fraction: Double?
    }

    public var planName: String? { plan?["plan"]?["name"]?.stringValue }
    public var planStatusLabel: String? { plan?["plan"]?["status_label"]?.stringValue }
    public var planUntil: Date? { plan?["plan"]?["until"]?.stringValue.flatMap(OrvyaJSON.parseInstant) }
    public var planLink: URL? { plan?["links"]?["plan"]?.stringValue.flatMap(URL.init(string:)) }

    public var planUsage: [PlanUsageLine] {
        let usage = plan?["usage"]
        return [("envelopes", "Envelopes"), ("whatsapp", "Envios por WhatsApp"), ("sms", "Envios por SMS")].compactMap { key, label in
            guard let u = usage?[key], u.objectValue != nil else { return nil }
            let used = u["used"]?.intValue ?? 0
            let limit = u["limit"]?.intValue
            if u["limit"]?.isNull ?? true { return PlanUsageLine(label: label, text: "\(used) no mês · ilimitado", fraction: nil) }
            guard let limit, limit > 0 else { return PlanUsageLine(label: label, text: "Não incluído no plano", fraction: nil) }
            return PlanUsageLine(label: label, text: "\(used) de \(limit) no mês", fraction: min(1, Double(used) / Double(limit)))
        }
    }
}

/// `POST /odsign/oauth/start`.
public struct IntegrationOdsignStart: Decodable, Sendable, Equatable {
    public let attemptId: String
    public let authorizeUrl: String
}

/// `GET /odsign/oauth/attempts/{id}`.
public struct IntegrationOdsignAttempt: Decodable, Sendable, Equatable {
    public struct Result: Decodable, Sendable, Equatable {
        public let accountName: String?
        public let planName: String?
        public let userName: String?
        public let previousAccountName: String?
    }

    public let id: String
    /// `PENDING`, `CONFIRM`, `CONNECTED`, `CANCELED` ou `FAILED`.
    public let status: String
    public let mode: String?
    public let code: String?
    public let message: String?
    public let result: Result?

    public var isPending: Bool { status == "PENDING" }
}

/// `POST /odsign/sync`.
public struct IntegrationSyncResult: Decodable, Sendable, Equatable {
    public let imported: Int
    public let updated: Int
}

/// Conta financeira (`GET /financial/accounts`), só o que as Integrações usam.
public struct IntegrationFinancialAccount: Decodable, Sendable, Equatable, Identifiable, Hashable {
    public let id: String
    public let name: String
    public let isActive: Bool?
    public let chargeEnabled: Bool?
    public let chargeStatus: String?
    public let chargeProvider: String?

    public var label: String {
        var s = name
        if chargeEnabled == true { s += " · credenciada" } else if chargeStatus == "WEBHOOK_PENDING" { s += " · credenciamento pendente" }
        if isActive == false { s += " (inativa)" }
        return s
    }

    /// A credenciada, a pendente, a primeira ativa ou a primeira (como o web).
    public static func preferred(_ list: [IntegrationFinancialAccount]) -> IntegrationFinancialAccount? {
        list.first { $0.chargeEnabled == true } ?? list.first { $0.chargeStatus == "WEBHOOK_PENDING" } ?? list.first { $0.isActive != false } ?? list.first
    }
}

/// `GET /financial/accounts/{id}/charge-provider`.
public struct IntegrationChargeProvider: Decodable, Sendable, Equatable {
    public let accountId: String
    public let accountName: String?
    /// `ASAAS`, `EFI` ou `nil`.
    public let provider: String?
    public let enabled: Bool
    public let environment: String?
    public let keyMasked: String?
    public let walletId: String?
    public let status: String?
    public let webhookUrl: String?
    public let lastEventAt: Date?
    public let credentialedAt: Date?

    public var providerLabel: String? { provider.map { ["ASAAS": "Asaas", "EFI": "Efí Bank"][$0] ?? $0 } }
    public var environmentLabel: String? { environment.map { ["SANDBOX": "Sandbox", "PRODUCTION": "Produção", "SIMULATED": "Simulado"][$0] ?? $0 } }

    public var statusLabel: String? {
        guard let status else { return nil }
        if provider == "EFI" { return ["ACTIVE": "Ativa", "ERROR": "Erro na integração"][status] ?? status }
        return ["ACTIVE": "Webhook ativo", "WEBHOOK_PENDING": "Webhook pendente de cadastro manual", "ERROR": "Erro na integração"][status] ?? status
    }
}

/// `POST …/charge-provider/webhook/verify`.
public struct IntegrationWebhookStatus: Decodable, Sendable, Equatable {
    public let status: String
}
