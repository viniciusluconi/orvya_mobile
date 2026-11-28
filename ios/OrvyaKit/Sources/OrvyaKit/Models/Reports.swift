import Foundation

// Central de relatórios (`/reports`): filtros num objeto JSON na query (`?filters={...}`), contagem, PDF e a exportação
// de dados de cada módulo. Exige o plano `reports`; os financeiros exigem `financial.access` (e o fluxo de caixa, o
// plano `financial`).

public enum ReportType: String, Sendable, CaseIterable, Identifiable, Hashable {
    case activities, matters, contacts, consultations, parties, values
    case cashFlow = "cash-flow"
    case charges, statement

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .activities: "Atividades"
        case .matters: "Processos"
        case .contacts: "Contatos"
        case .consultations: "Atendimentos"
        case .parties: "Partes"
        case .values: "Valores dos processos"
        case .cashFlow: "Fluxo de caixa"
        case .charges: "Cobranças"
        case .statement: "Extrato"
        }
    }

    public var group: ReportGroup {
        switch self {
        case .activities, .contacts, .consultations: .office
        case .matters, .parties, .values: .matters
        case .cashFlow, .charges, .statement: .financial
        }
    }

    public var isFinancial: Bool { group == .financial }

    public var systemImage: String {
        switch self {
        case .activities: "checklist"
        case .matters: "briefcase"
        case .contacts: "person.2"
        case .consultations: "bubble.left.and.text.bubble.right"
        case .parties: "person.3"
        case .values: "dollarsign.circle"
        case .cashFlow: "chart.line.uptrend.xyaxis"
        case .charges: "qrcode"
        case .statement: "list.bullet.rectangle"
        }
    }
}

public enum ReportGroup: String, Sendable, CaseIterable, Identifiable {
    case office, matters, financial
    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .office: "Rotina do escritório"
        case .matters: "Processos e partes"
        case .financial: "Financeiro"
        }
    }

    /// Ordem do seletor: grupos e, dentro deles, a ordem de `REPORT_TABS`.
    public var types: [ReportType] { ReportType.allCases.filter { $0.group == self } }
}

/// Filtros de um relatório (objeto JSON livre, como no web). Valores vazios saem do objeto.
public struct ReportFilters: Sendable, Hashable {
    public private(set) var values: [String: JSONValue]

    public init(_ values: [String: JSONValue] = [:]) {
        self.values = [:]
        for (k, v) in values { self[k] = v }
    }

    public subscript(key: String) -> JSONValue? {
        get { values[key] }
        set {
            if let v = newValue, !ReportFilters.isEmpty(v) { values[key] = v } else { values.removeValue(forKey: key) }
        }
    }

    static func isEmpty(_ v: JSONValue) -> Bool {
        switch v {
        case .null: true
        case let .string(s): s.isEmpty
        case let .array(a): a.isEmpty
        default: false
        }
    }

    public func string(_ key: String) -> String? {
        switch values[key] {
        case let .string(s): s
        case let .number(n): n.rounded() == n ? String(Int(n)) : String(n)
        case let .bool(b): b ? "true" : "false"
        default: nil
        }
    }

    public func strings(_ key: String) -> [String] { (values[key]?.arrayValue ?? []).compactMap(\.stringValue) }
    public func bool(_ key: String) -> Bool { values[key]?.boolValue == true }

    public mutating func set(_ key: String, _ value: String?) { self[key] = value.map(JSONValue.string) }
    public mutating func set(_ key: String, _ values: [String]) { self[key] = .array(values.map(JSONValue.string)) }
    public mutating func set(_ key: String, bool: Bool?) { self[key] = bool.map(JSONValue.bool) }

    /// JSON do parâmetro `filters` (sem os vazios).
    public var json: String {
        let data = (try? OrvyaJSON.encoder().encode(JSONValue.object(values))) ?? Data("{}".utf8)
        return String(decoding: data, as: UTF8.self)
    }

    /// Parâmetros "nativos" das exportações de cada módulo (listas repetidas; objetos aninhados ficam de fora).
    public var flatQuery: [URLQueryItem] {
        var q = Query()
        for key in values.keys.sorted() {
            switch values[key] {
            case let .string(s): q.add(key, s)
            case let .number(n): q.add(key, n.rounded() == n ? String(Int(n)) : String(n))
            case let .bool(b): q.add(key, b)
            case let .array(a): q.add(key, a.compactMap { $0.stringValue })
            default: break
            }
        }
        return q.items
    }

    /// Período do relatório (o de processos fica em `lastMovement`).
    public func period(for type: ReportType) -> (from: LocalDate?, to: LocalDate?) {
        let holder: [String: JSONValue]? = type == .matters ? values["lastMovement"]?.objectValue : values
        return (holder?["from"]?.stringValue.flatMap(LocalDate.init(iso:)), holder?["to"]?.stringValue.flatMap(LocalDate.init(iso:)))
    }

    /// Padrões de cada relatório (`defaults(type)` do web).
    public static func defaults(_ type: ReportType, today: LocalDate = CalcDates.todaySP()) -> ReportFilters {
        switch type {
        case .activities: ReportFilters(["status": .string("OPEN"), "sort": .string("dueDate:asc")])
        case .matters: ReportFilters(["status": .string("ACTIVE"), "type": .string("ALL"), "model": .string("LISTA"), "sort": .string("title:asc")])
        case .consultations: ReportFilters(["status": .string("ACTIVE")])
        case .cashFlow: ReportFilters(["year": .number(Double(today.year))])
        case .charges: ReportFilters(["sort": .string("dueDate"), "dir": .string("desc")])
        case .statement: ReportFilters(["from": .string(today.adding(days: -29).iso), "to": .string(today.iso)])
        default: ReportFilters()
        }
    }

    /// Os filtros que de fato valem (o relatório completo de um processo usa só o processo).
    public func effective(for type: ReportType) -> ReportFilters {
        if type == .matters, string("model") == "DETAIL" {
            var f = ReportFilters(["model": .string("DETAIL")])
            f["matterId"] = values["matterId"]
            return f
        }
        return self
    }

    /// Mensagem quando falta a seleção obrigatória (processo ou conta).
    public func missingSelection(for type: ReportType) -> String? {
        let needsMatter = type == .parties || type == .values || (type == .matters && string("model") == "DETAIL")
        if needsMatter && string("matterId") == nil { return "Selecione um processo." }
        if (type == .charges || type == .statement) && string("accountId") == nil { return "Selecione uma conta." }
        return nil
    }

    public func hasInvertedPeriod(for type: ReportType) -> Bool {
        let p = period(for: type)
        if let from = p.from, let to = p.to { return from > to }
        return false
    }
}

/// Contagem do relatório (`{count, unit}`; `unit` = "registros" ou "meses").
public struct ReportCount: Decodable, Sendable, Hashable {
    public let count: Int
    public let unit: String

    enum CodingKeys: String, CodingKey { case count, unit }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        count = c.calcIntIfPresent(.count) ?? 0
        unit = (try? c.decode(String.self, forKey: .unit)) ?? "registros"
    }

    public var text: String {
        if unit == "meses" { return count == 1 ? "mês no relatório" : "meses no relatório" }
        return count == 1 ? "registro no relatório" : "registros no relatório"
    }
}

/// Opções de apoio aos filtros (contas, centros de custo, listas de tarefas).
public struct ReportLookup: Sendable, Hashable, Identifiable {
    public let id: String
    public let name: String
    public let chargeEnabled: Bool
    public let chargeProvider: String?
}

public enum ReportCatalog {
    public static let activityStatus: [(String, String)] = [("ALL", "Todas"), ("OPEN", "A concluir"), ("OVERDUE", "Atrasadas"), ("DONE", "Concluídas"), ("CANCELED", "Canceladas")]
    public static let activityTypes: [(String, String)] = [("TASK", "Tarefa"), ("EVENT", "Evento"), ("DEADLINE", "Prazo"), ("HEARING", "Audiência")]
    public static let activityRoles: [(String, String)] = [("RESPONSIBLE", "Responsáveis"), ("PARTICIPANT", "Envolvidos"), ("CREATOR", "Quem criou")]
    public static let activityPriority: [(String, String)] = [("0", "Sem prioridade"), ("1", "Baixa"), ("2", "Média"), ("3", "Alta")]
    public static let activitySort: [(String, String)] = [("dueDate:asc", "Data crescente"), ("dueDate:desc", "Data decrescente"), ("priority:desc", "Prioridade"), ("title:asc", "Título"), ("createdAt:desc", "Mais recentes")]

    public static let matterModels: [(String, String)] = [("LISTA", "Lista de processos"), ("FICHA", "Fichas completas"), ("RESUMO", "Resumo por tipo, responsável e instância"), ("DETAIL", "Relatório completo de um processo")]
    public static let matterStatus: [(String, String)] = [("ACTIVE", "Ativos"), ("CLOSED", "Encerrados"), ("ALL", "Todos")]
    public static let matterTypes: [(String, String)] = [("ALL", "Todos"), ("LAWSUIT", "Processo judicial"), ("CASE", "Caso extrajudicial")]
    public static let lastMovementKinds: [(String, String)] = [("LAST_MOVEMENT", "Último andamento"), ("NO_MOVEMENT", "Sem movimento"), ("CREATED", "Cadastrados"), ("DISTRIBUTED", "Distribuídos"), ("CLOSED", "Encerrados")]
    public static let monitorStatus: [(String, String)] = [("LINKED", "Vinculados"), ("UNLINKED", "Não vinculados"), ("FAILED", "Com falha de conexão")]
    public static let instances: [(String, String)] = [("FIRST", "1º Grau"), ("SECOND", "2º Grau"), ("SUPERIOR", "Superior"), ("SUPREME", "Supremo"), ("OTHER", "Outra")]
    public static let matterSort: [(String, String)] = [
        ("title:asc", "Título A–Z"), ("title:desc", "Título Z–A"), ("lastMovementAt:desc", "Movimentação mais recente"), ("lastMovementAt:asc", "Movimentação mais antiga"),
        ("createdAt:desc", "Cadastros mais recentes"), ("createdAt:asc", "Cadastros mais antigos"), ("distributedAt:desc", "Distribuição mais recente"), ("distributedAt:asc", "Distribuição mais antiga"),
    ]

    public static let contactProfile: [(String, String)] = [("true", "Cliente"), ("false", "Contato")]
    public static let contactNotifications: [(String, String)] = [("WITH", "Com notificação"), ("WITHOUT", "Sem notificação")]
    public static let contactNotificationTypes: [(String, String)] = [("MOVEMENTS", "Andamentos dos processos"), ("HEARINGS", "Audiências agendadas"), ("BILLS", "Faturas emitidas")]

    public static let chargeGroups: [(String, String)] = [("RECEIVED", "Recebidas"), ("CONFIRMED", "Confirmadas"), ("PENDING", "Aguardando pagamento"), ("OVERDUE", "Vencidas"), ("OTHER", "Outras situações")]
    public static let chargeBillingTypes: [(String, String)] = [
        ("UNDEFINED", "Pergunte ao cliente"), ("BOLETO", "Boleto Bancário"), ("CREDIT_CARD", "Cartão de crédito"), ("PIX", "Pix"),
        ("CARNET", "Carnê"), ("DEBIT_CARD", "Cartão de débito"), ("TRANSFER", "Transferência"), ("DEPOSIT", "Depósito"),
    ]
    public static let chargeSources: [(String, String)] = [("ORVYA", "Emitida pelo Orvya"), ("PROVIDER", "Emitida fora do Orvya")]
    public static let chargeSort: [(String, String)] = [("dueDate", "Vencimento"), ("name", "Cliente"), ("value", "Valor"), ("description", "Descrição"), ("billingType", "Forma de pagamento")]
    public static let sortDir: [(String, String)] = [("asc", "Crescente"), ("desc", "Decrescente")]
    public static let statementDirection: [(String, String)] = [("IN", "Entradas"), ("OUT", "Saídas")]

    /// Atalhos de período (`PERIOD_PRESETS`).
    public enum Preset: String, Sendable, CaseIterable, Identifiable {
        case all, today, week, month, last30, custom
        public var id: String { rawValue }

        public var label: String {
            switch self {
            case .all: "Todo o período"
            case .today: "Hoje"
            case .week: "Esta semana"
            case .month: "Este mês"
            case .last30: "Últimos 30 dias"
            case .custom: "Escolher datas"
            }
        }
    }

    /// Datas de um atalho (semana de segunda a domingo).
    public static func range(_ preset: Preset, today: LocalDate = CalcDates.todaySP()) -> (from: LocalDate?, to: LocalDate?) {
        switch preset {
        case .today: return (today, today)
        case .last30: return (today.adding(days: -29), today)
        case .week:
            let weekday = Calendar.utc.component(.weekday, from: today.utcDate) // 1 = domingo
            let start = today.adding(days: -((weekday + 5) % 7))
            return (start, start.adding(days: 6))
        case .month:
            let last = CalcDates.daysInMonth(year: today.year, month: today.month)
            return (LocalDate(year: today.year, month: today.month, day: 1), LocalDate(year: today.year, month: today.month, day: last))
        case .all, .custom:
            return (nil, nil)
        }
    }

    public static func matchingPreset(from: LocalDate?, to: LocalDate?, today: LocalDate = CalcDates.todaySP()) -> Preset {
        if from == nil && to == nil { return .all }
        for p in [Preset.today, .week, .month, .last30] {
            let r = range(p, today: today)
            if r.from == from && r.to == to { return p }
        }
        return .custom
    }
}

/// Destino da exportação de dados de cada relatório (`exportTarget` do web).
public struct ReportExportTarget: Sendable, Hashable {
    public let path: String
    public let query: [URLQueryItem]
    public let fileName: String

    public var isCSV: Bool { fileName.hasSuffix(".csv") }

    public static func target(_ type: ReportType, _ f: ReportFilters) -> ReportExportTarget? {
        switch type {
        case .activities: return ReportExportTarget(path: "/activities/export", query: f.flatQuery, fileName: "atividades.xlsx")
        case .matters:
            if f.string("model") == "DETAIL" { return nil }
            var q = Query()
            q.add("filters", f.json)
            q.add("sort", f.string("sort") ?? "")
            return ReportExportTarget(path: "/matters/export", query: q.items, fileName: "processos.xlsx")
        case .contacts: return ReportExportTarget(path: "/contacts/export", query: f.flatQuery, fileName: "contatos.xlsx")
        case .consultations:
            var q = Query()
            q.add("filters", f.json)
            return ReportExportTarget(path: "/reports/consultations/export", query: q.items, fileName: "atendimentos.xlsx")
        case .parties:
            guard let id = f.string("matterId") else { return nil }
            return ReportExportTarget(path: "/matters/\(id)/parties/export", query: [], fileName: "partes.xlsx")
        case .values:
            guard let id = f.string("matterId") else { return nil }
            return ReportExportTarget(path: "/matters/\(id)/demands/export", query: [], fileName: "valores.xlsx")
        case .cashFlow: return ReportExportTarget(path: "/financial/cash-flow/export", query: f.flatQuery, fileName: "fluxo-de-caixa.xlsx")
        case .charges: return ReportExportTarget(path: "/financial/charges/export", query: f.flatQuery, fileName: "cobrancas.csv")
        case .statement:
            guard let id = f.string("accountId") else { return nil }
            return ReportExportTarget(path: "/financial/efi/\(id)/statement/export", query: f.flatQuery, fileName: "extrato.csv")
        }
    }
}
