import Foundation

// Meu perfil (`backend/app/Modules/Me`, `/auth/*` e `/me/whatsapp`): identificação, notificações, fuso, segurança e privacidade.

/// `GET/PUT /me/profile`.
public struct MyProfile: Decodable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let nickname: String?
    public let email: String
    public let hasPhoto: Bool
}

/// `GET/PUT /me/preferences` (o servidor mescla as preferências enviadas com as gravadas).
public struct AccountPreferences: Decodable, Sendable, Equatable {
    public let userId: String?
    public let timezone: String?
    public let notificationPrefs: JSONValue?
    public let widgetsConfig: [String: Bool]?
    /// Ausente em impersonação (o token do feed é credencial permanente).
    public let icalToken: String?
}

/// `GET/PUT /me/privacy`.
public struct PrivacySettings: Decodable, Sendable, Equatable {
    public let adMeasurementOptOut: Bool
    public let since: Date?
}

/// `GET/PUT /me/whatsapp`: avisos pelo WhatsApp oficial do Orvya.
public struct WhatsAppConsent: Decodable, Sendable, Equatable {
    public struct Text: Decodable, Sendable, Equatable {
        public let label: String
        public let text: String
    }

    public let available: Bool
    public let phone: String?
    public let hasPhone: Bool
    /// `nil`: ainda sem decisão.
    public let account: Bool?
    public let marketing: Bool?
    public let texts: [String: Text]?

    public var accountText: Text? { texts?["account"] }
    public var marketingText: Text? { texts?["marketing"] }
}

/// `GET /public/settings`: só o que o app usa (login com Google e os vídeos do Suporte).
public struct PublicSettings: Decodable, Sendable, Equatable {
    public struct Support: Decodable, Sendable, Equatable {
        public let videos: [Video]?
    }

    public struct Video: Decodable, Sendable, Equatable, Hashable {
        public let title: String
        public let url: String
        public let thumbnail: String?
    }

    public let signupEnabled: Bool?
    public let googleLoginEnabled: Bool?
    public let support: Support?

    public var videos: [Video] { (support?.videos ?? []).filter { !$0.url.isEmpty } }
}

/// Fusos do seletor da aba Agenda (`TIMEZONE_OPTIONS` de `App\Core\Shared\Schemas\Office`).
public enum TimeZoneOptions {
    public static let all: [(value: String, label: String)] = [
        ("America/Sao_Paulo", "São Paulo, Sul e Sudeste do Brasil (BA, GO, DF, MG, ES)"),
        ("America/Fortaleza", "Fortaleza, Nordeste do Brasil (MA, PI, CE, RN, PB)"),
        ("America/Recife", "Recife (PE)"),
        ("America/Maceio", "Maceió (AL, SE)"),
        ("America/Belem", "Belém (PA, AP)"),
        ("America/Araguaina", "Araguaína (TO)"),
        ("America/Cuiaba", "Cuiabá (MT)"),
        ("America/Campo_Grande", "Campo Grande (MS)"),
        ("America/Manaus", "Manaus (AM)"),
        ("America/Porto_Velho", "Porto Velho (RO)"),
        ("America/Boa_Vista", "Boa Vista (RR)"),
        ("America/Rio_Branco", "Rio Branco (AC)"),
        ("America/Noronha", "Fernando de Noronha"),
    ]

    /// Opções do seletor, incluindo o fuso gravado quando ele não está na lista (como o web).
    public static func options(including current: String?) -> [(value: String, label: String)] {
        guard let current, !current.isEmpty, !all.contains(where: { $0.value == current }) else { return all }
        return all + [(current, current)]
    }
}

/// Regras de campos do perfil, iguais ao pacote compartilhado (`mobilePhoneSchema`, `changePasswordSchema`, `profileSchema`).
public enum ProfileRules {
    /// DDDs em uso no Brasil seguidos do nono dígito (`MOBILE_PHONE_PATTERN`).
    public static let mobilePattern = #"^(1[1-9]|2[12478]|3[1-578]|4[1-9]|5[1345]|6[1-9]|7[134579]|8[1-9]|9[1-9])9\d{8}$"#

    /// Dígitos digitados ou colados, sem o DDI +55 nem o zero de operadora.
    public static func mobileDigits(_ value: String) -> String {
        var d = value.filter(\.isNumber)
        while d.hasPrefix("0") { d.removeFirst() }
        if d.count > 11, d.hasPrefix("55") { d = String(d.dropFirst(2)) }
        return d
    }

    /// Celular válido (11 dígitos) ou a mensagem de erro do web.
    public static func validateMobile(_ value: String) -> Result<String, ValidationMessage> {
        if value.trimmingCharacters(in: .whitespaces).isEmpty { return .failure(ValidationMessage("Informe seu celular.")) }
        let d = mobileDigits(value)
        guard d.range(of: mobilePattern, options: .regularExpression) != nil else {
            return .failure(ValidationMessage("Informe um celular válido com DDD, como (45) 99999-9999."))
        }
        return .success(d)
    }

    /// Erros por campo da troca de senha (`currentPassword`, `newPassword`, `confirm`).
    public static func passwordErrors(current: String, new: String, confirm: String) -> [String: String] {
        var out: [String: String] = [:]
        if current.isEmpty { out["currentPassword"] = "Informe a senha atual" }
        if new.count < 6 { out["newPassword"] = "A senha deve ter pelo menos 6 caracteres." }
        if new != confirm { out["confirm"] = "As senhas não conferem." }
        return out
    }

    /// Erros do nome e do apelido (`name` 2–120, `nickname` até 60).
    public static func profileErrors(name: String, nickname: String) -> [String: String] {
        var out: [String: String] = [:]
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if n.count < 2 { out["name"] = "Informe seu nome." } else if n.count > 120 { out["name"] = "Máximo de 120 caracteres" }
        if nickname.trimmingCharacters(in: .whitespacesAndNewlines).count > 60 { out["nickname"] = "Máximo de 60 caracteres" }
        return out
    }

    /// Descrição curta do aparelho a partir do User-Agent (`describeUserAgent` do web, mais o app do iPhone).
    public static func describeUserAgent(_ ua: String?) -> String {
        guard let ua, !ua.isEmpty else { return "Navegador desconhecido" }
        if ua.hasPrefix("Orvya-iOS") { return "App do Orvya no iPhone" }
        func has(_ p: String) -> Bool { ua.range(of: p, options: .regularExpression) != nil }
        let browser = has("Edg/") ? "Edge" : has("OPR/") ? "Opera" : has("Firefox/") ? "Firefox" : has("Chrome/") ? "Chrome"
            : has("Safari/") ? "Safari" : ua.range(of: "node|axios|curl|supertest", options: [.regularExpression, .caseInsensitive]) != nil ? "Cliente de API" : "Navegador"
        let os: String? = has("Windows") ? "Windows" : has("Android") ? "Android" : has("iPhone|iPad") ? "iOS" : has("Mac OS X") ? "macOS" : has("Linux") ? "Linux" : nil
        return os.map { "\(browser) em \($0)" } ?? browser
    }
}

public struct ValidationMessage: Error, Sendable, Equatable {
    public let message: String
    public init(_ message: String) { self.message = message }
}

// MARK: - Notificações

/// Preferências de notificação como o web lê e grava (Meu perfil › Notificações): rádio de canal, coluna Celular (push)
/// e os e-mails diários. Funções puras sobre o JSON de `notificationPrefs`.
public struct NotificationPreferences: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        /// E-mail + área de notificações, só a área, ou (com `withNone`) nenhum.
        case channel(keys: [String], withNone: Bool)
        /// Receber ou não na área de notificações.
        case toggle(key: String, onLabel: String)
        /// E-mail diário: todos os dias, dias úteis ou nunca.
        case daily(key: String)
    }

    public struct Option: Sendable, Equatable, Hashable {
        public let value: String
        public let label: String
    }

    public struct Row: Sendable, Equatable, Identifiable {
        public let id: String
        public let label: String
        public let hint: String?
        public let kind: Kind

        public var options: [Option] {
            switch kind {
            case let .channel(_, withNone):
                return withNone ? [NotificationPreferences.both, NotificationPreferences.alerts, NotificationPreferences.noneOption]
                    : [NotificationPreferences.both, NotificationPreferences.alerts]
            case let .toggle(_, onLabel):
                return [Option(value: "ON", label: onLabel), Option(value: "OFF", label: "Não receber")]
            case .daily:
                return [Option(value: "EVERY_DAY", label: "Receber por email todos os dias"),
                        Option(value: "BUSINESS_DAYS", label: "Receber por email apenas em dias úteis"),
                        Option(value: "NONE", label: "Não receber")]
            }
        }

        /// Chaves do push no celular (coluna Celular). Os e-mails diários não vão ao celular.
        public var pushKeys: [String]? {
            switch kind {
            case let .channel(keys, _): keys
            case let .toggle(key, _): [key]
            case .daily: nil
            }
        }
    }

    static let both = Option(value: "EMAIL_AND_ALERTS", label: "Receber por email e na área de notificações")
    static let alerts = Option(value: "ALERTS_ONLY", label: "Receber apenas na área de notificações")
    static let noneOption = Option(value: "NONE", label: "Não receber nem por email nem na área de notificações")
    static let receive = "Receber na área de notificações"

    /// E-mails que só saem com opção explícita (`EMAIL_OPT_IN_KEYS`).
    static let emailOptIn: Set<String> = ["movements", "overdueTasks"]

    /// As linhas do web, na mesma ordem. `odsign` só aparece com o módulo ligado.
    public static func rows(odsign: Bool) -> [Row] {
        var rows: [Row] = [
            Row(id: "movements", label: "Andamentos", hint: "Novos andamentos dos processos monitorados.", kind: .channel(keys: ["movements"], withNone: false)),
            Row(id: "events", label: "Eventos da agenda", hint: "Eventos, audiências e prazos dos quais você participa.", kind: .channel(keys: ["events", "hearings", "deadlines"], withNone: false)),
            Row(id: "publications", label: "Publicações", hint: nil, kind: .channel(keys: ["publications"], withNone: true)),
            Row(id: "financial", label: "Financeiro", hint: "Faturas vencidas e honorários de êxito a cobrar quando o processo é encerrado.", kind: .toggle(key: "financial", onLabel: receive)),
            Row(id: "billPaid", label: "Pagamentos de boletos", hint: nil, kind: .toggle(key: "billPaid", onLabel: "Receber notificações quando boletos emitidos forem pagos")),
            Row(id: "odsign", label: "Assinaturas eletrônicas (ODSign)", hint: "Envelopes concluídos, recusados, anulados ou expirados, de todo o escritório.", kind: .toggle(key: "odsign", onLabel: receive)),
            Row(id: "dailyDigest", label: "Compromissos do dia (agenda)", hint: "Resumo diário, às 7h, dos compromissos em aberto do dia.", kind: .daily(key: "dailyDigest")),
            Row(id: "dailyReport", label: "Relatório do dia (agenda)", hint: "Resumo diário, às 19h, das atividades do dia cumpridas, não cumpridas e pendentes.", kind: .daily(key: "dailyReport")),
            Row(id: "overdueTasks", label: "Tarefas atrasadas", hint: "Resumo diário, às 7h, das atividades em aberto que já venceram.", kind: .channel(keys: ["overdueTasks"], withNone: false)),
            Row(id: "tasks", label: "Tarefas delegadas", hint: "Quando alguém delegar uma tarefa para você.", kind: .channel(keys: ["tasks"], withNone: false)),
            Row(id: "comments", label: "Comentários nas atividades", hint: "Comentários nas atividades em que você participa e menções a você.", kind: .toggle(key: "comments", onLabel: receive)),
        ]
        if !odsign { rows.removeAll { $0.id == "odsign" } }
        return rows
    }

    public private(set) var raw: [String: JSONValue]

    public init(_ value: JSONValue?) {
        raw = value?.objectValue ?? [:]
    }

    public var json: JSONValue { .object(raw) }

    private func section(_ name: String) -> [String: JSONValue] { raw[name]?.objectValue ?? [:] }

    func emailEnabled(_ key: String) -> Bool {
        let v = section("email")[key]
        return Self.emailOptIn.contains(key) ? v == .bool(true) : v != .bool(false)
    }

    func inAppOff(_ key: String) -> Bool { section("inApp")[key] == .bool(false) }

    /// Valor do rádio da linha.
    public func value(of row: Row) -> String {
        switch row.kind {
        case let .channel(keys, withNone):
            if keys.allSatisfy(emailEnabled) { return "EMAIL_AND_ALERTS" }
            if withNone, keys.allSatisfy(inAppOff) { return "NONE" }
            return "ALERTS_ONLY"
        case let .toggle(key, _):
            return inAppOff(key) ? "OFF" : "ON"
        case let .daily(key):
            return raw[key]?.stringValue ?? "BUSINESS_DAYS"
        }
    }

    public mutating func set(_ value: String, for row: Row) {
        switch row.kind {
        case let .channel(keys, _):
            merge(["email": .object(Dictionary(uniqueKeysWithValues: keys.map { ($0, JSONValue.bool(value == "EMAIL_AND_ALERTS")) })),
                   "inApp": .object(Dictionary(uniqueKeysWithValues: keys.map { ($0, JSONValue.bool(value != "NONE")) }))])
        case let .toggle(key, _):
            merge(["inApp": .object([key: .bool(value == "ON")])])
        case let .daily(key):
            raw[key] = .string(value)
        }
    }

    /// Push indisponível: o aviso não é gravado na área de notificações.
    public func pushDisabled(_ row: Row) -> Bool {
        guard let keys = row.pushKeys else { return true }
        return keys.allSatisfy(inAppOff)
    }

    public func pushOn(_ row: Row) -> Bool {
        guard let keys = row.pushKeys, !pushDisabled(row) else { return false }
        return keys.allSatisfy { section("push")[$0] != .bool(false) }
    }

    public mutating func setPush(_ on: Bool, for row: Row) {
        guard let keys = row.pushKeys else { return }
        merge(["push": .object(Dictionary(uniqueKeysWithValues: keys.map { ($0, JSONValue.bool(on)) }))])
    }

    public var movementsInvolved: Bool { raw["movementsScope"]?["involved"]?.boolValue == true }
    public var movementsAllPublic: Bool { raw["movementsScope"]?["allPublic"]?.boolValue == true }

    public mutating func setMovementsScope(involved: Bool? = nil, allPublic: Bool? = nil) {
        var scope: [String: JSONValue] = [:]
        if let involved { scope["involved"] = .bool(involved) }
        if let allPublic { scope["allPublic"] = .bool(allPublic) }
        merge(["movementsScope": .object(scope)])
    }

    /// Mescla profunda de objetos, como o `deepMerge` do web e o `merge` do `MeService`.
    mutating func merge(_ patch: [String: JSONValue]) {
        raw = Self.deepMerge(raw, patch)
    }

    static func deepMerge(_ a: [String: JSONValue], _ b: [String: JSONValue]) -> [String: JSONValue] {
        var out = a
        for (k, v) in b {
            if case let .object(bo) = v, case let .object(ao)? = a[k] { out[k] = .object(deepMerge(ao, bo)) } else { out[k] = v }
        }
        return out
    }
}
