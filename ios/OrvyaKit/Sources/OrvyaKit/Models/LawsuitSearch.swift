import Foundation

// Busca de processos automática e Monitor de buscas (`/lawsuit-monitors`, módulos Monitors e SearchApi do backend).

/// Abas do Monitor de buscas (grupos de resultados).
public enum LawsuitSearchGroup: String, Sendable, CaseIterable, Hashable {
    case individual = "INDIVIDUAL", batch = "BATCH", links = "LINKS"

    public var label: String {
        switch self {
        case .individual: "Consulta processual"
        case .batch: "Consulta por advogado"
        case .links: "Em monitoramento"
        }
    }
}

/// Filtro de situação da lista (`LAWSUIT_SEARCH_STATUS_FILTERS`).
public enum LawsuitSearchStatusFilter: String, Sendable, CaseIterable, Hashable {
    case pending = "PENDING", paused = "PAUSED", found = "FOUND", linked = "LINKED", notFound = "NOT_FOUND", failed = "FAILED"

    public var label: String {
        switch self {
        case .pending: "Em andamento"
        case .paused: "Pausadas"
        case .found: "Com resultados"
        case .linked: "Importadas"
        case .notFound: "Sem resultados"
        case .failed: "Com falha"
        }
    }
}

/// Tipos de busca oferecidos (`LAWSUIT_SEARCH_KIND`).
public enum LawsuitSearchKind: String, Sendable, CaseIterable, Hashable {
    case cnj = "CNJ", oab = "OAB", source = "SOURCE"

    public var label: String {
        switch self {
        case .cnj: "Pelo número CNJ"
        case .oab: "Pela OAB"
        case .source: "Por tribunal ou fonte"
        }
    }

    public var description: String {
        switch self {
        case .cnj: "Identifica o tribunal pelo número e consulta automaticamente as fontes disponíveis: Diário de Justiça Eletrônico Nacional, sistema do tribunal e JUS.BR."
        case .oab: "Encontra os processos com publicações da inscrição no Diário de Justiça Eletrônico Nacional, em todos os tribunais ou somente nos escolhidos."
        case .source: "Consulta somente a fonte escolhida: o sistema de um tribunal em uma instância, o JUS.BR ou o STF. Se a fonte não responder, a busca não usa alternativas."
        }
    }

    /// Modos gravados que pertencem a cada tipo.
    public var modes: [String] {
        switch self {
        case .cnj: ["CNJ"]
        case .oab: ["OAB_BATCH"]
        case .source: ["MODALITY", "COURT_SELECTION"]
        }
    }

    /// A importação já pede monitoramento (sem a opção marcada).
    public var monitorsOnImport: Bool { self == .cnj }

    public var group: LawsuitSearchGroup { self == .oab ? .batch : .individual }

    /// Tipo de uma busca gravada (aceita os nomes antigos).
    public static func of(mode: String?) -> LawsuitSearchKind? {
        guard let mode, !mode.isEmpty else { return nil }
        if let k = LawsuitSearchKind(rawValue: mode) { return k }
        return allCases.first { $0.modes.contains(mode) }
    }
}

/// Limites da busca (`MAX_CNJ_PER_SEARCH`, `MAX_COURTS_PER_OAB_SEARCH`) e a modalidade da OAB no catálogo.
public enum LawsuitSearchLimits {
    public static let maxCnjPerSearch = 40
    public static let maxCourtsPerOabSearch = 40
    public static let oabModalityId = "djen.oab"
    public static let pendingStatuses: Set<String> = ["QUEUED", "RUNNING"]
}

/// Número CNJ: separação da lista e dígito verificador (mod 97), como `splitCnjList`/`isValidCnj` do shared.
public enum LawsuitSearchCNJ {
    public static func digits(_ s: String) -> String { s.filter(\.isASCII).filter(\.isNumber) }

    /// "a, b; c" (ou uma por linha) → números só com dígitos, sem repetidos, na ordem.
    public static func split(_ text: String) -> [String] {
        let parts = text.split(whereSeparator: { $0 == "," || $0 == ";" || $0 == "\n" || $0 == "\r" })
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.map(digits)
        var seen = Set<String>()
        return parts.filter { seen.insert($0).inserted }
    }

    public static func checkDigits(n7: String, year: String, j: String, tr: String, origin: String) -> String {
        let base = n7 + year + j + tr + origin + "00"
        var r = 0
        for ch in base { if let d = ch.wholeNumberValue { r = (r * 10 + d) % 97 } }
        return String(format: "%02d", 98 - r)
    }

    public static func isValid(_ value: String) -> Bool {
        let d = Array(digits(value))
        guard d.count == 20 else { return false }
        let s = { (a: Int, b: Int) in String(d[a..<b]) }
        return checkDigits(n7: s(0, 7), year: s(9, 13), j: s(13, 14), tr: s(14, 16), origin: s(16, 20)) == s(7, 9)
    }

    /// Inscrição da OAB normalizada (2 a 8 dígitos e a letra opcional), como `oabNumberSchema`.
    public static func normalizeOab(_ s: String) -> String {
        s.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "/", with: "").replacingOccurrences(of: "-", with: "").uppercased()
    }

    public static func isValidOab(_ s: String) -> Bool {
        normalizeOab(s).range(of: #"^\d{2,8}[A-Z]?$"#, options: .regularExpression) != nil
    }
}

public struct LawsuitSearchCourt: Decodable, Sendable, Hashable {
    public let id: String
    public let code: String?
    public let name: String?
}

/// Origem dos dados do resultado (fonte, sistema e se os dados vieram completos).
public struct LawsuitSearchProvenance: Decodable, Sendable, Hashable {
    public struct Enrichment: Decodable, Sendable, Hashable {
        public let source: String?
        public let provisional: Bool?
    }

    public let source: String?
    public let system: String?
    public let complete: Bool?
    public let provisional: Bool?
    public let enrichment: [Enrichment]?
}

/// Processo encontrado pela busca (ou cadastro vinculado, nos vínculos de monitoramento).
public struct LawsuitSearchResult: Decodable, Sendable, Hashable, Identifiable {
    public let resultIndex: Int
    public let cnjNumber: String?
    public let cnjFormatted: String?
    public let title: String?
    public let actionType: String?
    public let courtCode: String?
    public let courtBranch: String?
    public let courtForum: String?
    /// Data (ou instante) de distribuição, quando a fonte informa.
    public let distributedAt: String?
    public let provenance: LawsuitSearchProvenance?
    public let importError: String?
    public let importedMatterId: String?
    public let importedMatterTitle: String?

    public var id: Int { resultIndex }
    public var isImported: Bool { importedMatterId?.isEmpty == false }
    public var distributedOn: LocalDate? { distributedAt.flatMap(LocalDate.init(iso:)) }

    enum CodingKeys: String, CodingKey {
        case resultIndex, cnjNumber, cnjFormatted, title, actionType, courtCode, courtBranch, courtForum, distributedAt, provenance
        case importError, importedMatterId, importedMatterTitle
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        resultIndex = try c.decode(Int.self, forKey: .resultIndex)
        cnjNumber = try c.decodeIfPresent(String.self, forKey: .cnjNumber)
        cnjFormatted = try c.decodeIfPresent(String.self, forKey: .cnjFormatted)
        title = try c.decodeIfPresent(String.self, forKey: .title)
        actionType = try? c.decodeIfPresent(String.self, forKey: .actionType)
        courtCode = try? c.decodeIfPresent(String.self, forKey: .courtCode)
        courtBranch = try? c.decodeIfPresent(String.self, forKey: .courtBranch)
        courtForum = try? c.decodeIfPresent(String.self, forKey: .courtForum)
        distributedAt = try? c.decodeIfPresent(String.self, forKey: .distributedAt)
        provenance = try? c.decodeIfPresent(LawsuitSearchProvenance.self, forKey: .provenance)
        importError = try? c.decodeIfPresent(String.self, forKey: .importError)
        importedMatterId = try c.decodeIfPresent(String.self, forKey: .importedMatterId)
        importedMatterTitle = try c.decodeIfPresent(String.self, forKey: .importedMatterTitle)
    }

    /// Juízo no formato do app (vara · foro).
    public var courtLabel: String? {
        let parts = [courtBranch, courtForum].compactMap { $0?.nilIfBlank }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// Busca gravada ou vínculo de monitoramento (`mode: LINK`, id `monitoring:<id>`).
public struct LawsuitSearch: Decodable, Sendable, Hashable, Identifiable {
    public let id: String
    public let mode: String
    public let status: String
    public let pausedAt: Date?
    public let canManage: Bool?
    public let canPause: Bool?
    public let canResume: Bool?
    public let canRetry: Bool?
    public let monitoringStatus: String?
    public let sourceLabel: String?
    public let autoImport: Bool?
    public let autoImportPending: Bool?
    public let importedCount: Int?
    public let importFailedCount: Int?
    public let importableCount: Int?
    public let resultCount: Int
    public let resultNextCursor: String?
    public let cnjNumber: String?
    public let cnjFormatted: String?
    public let oabNumber: String?
    public let oabUf: String?
    public let court: LawsuitSearchCourt?
    public let matterId: String?
    public let matterTitle: String?
    public let errorMessage: String?
    public let errorCode: String?
    public let lastSyncAt: Date?
    public let nextAttemptAt: Date?
    public let createdAt: Date?
    public let finishedAt: Date?
    /// Só no detalhe (e nos vínculos): a página atual dos resultados.
    public let result: [LawsuitSearchResult]

    enum CodingKeys: String, CodingKey {
        case id, mode, status, pausedAt, canManage, canPause, canResume, canRetry, monitoringStatus, sourceLabel, autoImport
        case autoImportPending, importedCount, importFailedCount, importableCount, resultCount, resultNextCursor, cnjNumber
        case cnjFormatted, oabNumber, oabUf, court, matterId, matterTitle, errorMessage, errorCode, lastSyncAt, nextAttemptAt
        case createdAt, finishedAt, result
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        mode = try c.decode(String.self, forKey: .mode)
        status = try c.decode(String.self, forKey: .status)
        pausedAt = try c.decodeIfPresent(Date.self, forKey: .pausedAt)
        canManage = try c.decodeIfPresent(Bool.self, forKey: .canManage)
        canPause = try c.decodeIfPresent(Bool.self, forKey: .canPause)
        canResume = try c.decodeIfPresent(Bool.self, forKey: .canResume)
        canRetry = try c.decodeIfPresent(Bool.self, forKey: .canRetry)
        monitoringStatus = try c.decodeIfPresent(String.self, forKey: .monitoringStatus)
        sourceLabel = try c.decodeIfPresent(String.self, forKey: .sourceLabel)
        autoImport = try c.decodeIfPresent(Bool.self, forKey: .autoImport)
        autoImportPending = try c.decodeIfPresent(Bool.self, forKey: .autoImportPending)
        importedCount = try c.decodeIfPresent(Int.self, forKey: .importedCount)
        importFailedCount = try c.decodeIfPresent(Int.self, forKey: .importFailedCount)
        importableCount = try c.decodeIfPresent(Int.self, forKey: .importableCount)
        resultCount = try c.decodeIfPresent(Int.self, forKey: .resultCount) ?? 0
        resultNextCursor = try c.decodeIfPresent(String.self, forKey: .resultNextCursor)
        cnjNumber = try c.decodeIfPresent(String.self, forKey: .cnjNumber)
        cnjFormatted = try c.decodeIfPresent(String.self, forKey: .cnjFormatted)
        oabNumber = try c.decodeIfPresent(String.self, forKey: .oabNumber)
        oabUf = try c.decodeIfPresent(String.self, forKey: .oabUf)
        court = try c.decodeIfPresent(LawsuitSearchCourt.self, forKey: .court)
        matterId = try c.decodeIfPresent(String.self, forKey: .matterId)
        matterTitle = try c.decodeIfPresent(String.self, forKey: .matterTitle)
        errorMessage = try c.decodeIfPresent(String.self, forKey: .errorMessage)
        errorCode = try c.decodeIfPresent(String.self, forKey: .errorCode)
        lastSyncAt = try c.decodeIfPresent(Date.self, forKey: .lastSyncAt)
        nextAttemptAt = try c.decodeIfPresent(Date.self, forKey: .nextAttemptAt)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt)
        finishedAt = try c.decodeIfPresent(Date.self, forKey: .finishedAt)
        result = try c.decodeIfPresent([LawsuitSearchResult].self, forKey: .result) ?? []
    }

    // MARK: Regras da tela (lawsuitSearch/api.ts)

    public var isLink: Bool { mode == "LINK" }
    public var isSuspended: Bool { monitoringStatus == "SUSPENDED" }
    public var isPaused: Bool { status == "PAUSED" || pausedAt != nil }
    public var canManageSearch: Bool { !isLink && canManage != false }
    public var canPauseSearch: Bool { canManageSearch && !isPaused && (canPause ?? isPending) }
    public var canResumeSearch: Bool { canManageSearch && isPaused }
    public var kind: LawsuitSearchKind? { LawsuitSearchKind.of(mode: mode) }
    public var monitorsOnImport: Bool { kind?.monitorsOnImport ?? false }

    /// A busca (ou a coleta do vínculo, ou a importação automática) ainda está em execução no servidor.
    public var isPending: Bool {
        !isSuspended && !isPaused
            && (autoImportPending == true || LawsuitSearchLimits.pendingStatuses.contains(status) || monitoringStatus == "PENDING")
    }

    /// Nome da busca: o número, a inscrição ou o processo vinculado.
    public var title: String {
        if let c = cnjFormatted, !c.isEmpty { return c }
        if let o = oabNumber, !o.isEmpty { return "OAB \(o)/\(oabUf ?? "")" }
        return matterTitle ?? "Busca de processos"
    }

    public var kindLabel: String { kind?.label ?? "Monitoramento" }

    public enum Tone: Sendable, Hashable { case success, warning, danger, info, neutral }

    /// Situação apresentada na lista e no detalhe.
    public var situation: (label: String, tone: Tone) {
        if isLink {
            switch monitoringStatus ?? "PENDING" {
            case "SUSPENDED": return ("Suspenso pela cota", .warning)
            case "QUEUED": return ("Sincronização agendada", .warning)
            case "RUNNING": return ("Sincronizando", .warning)
            case "FAILED": return ("Falha na sincronização", .danger)
            case "LINKED": return ("Monitorando", .success)
            default: return ("Aguardando primeira coleta", .warning)
            }
        }
        if isPaused { return ("Pausada", .warning) }
        if autoImport == true, status == "LINKED" { return ("Adicionados ao escritório", .success) }
        let label = Self.statusLabel(status)
        if status == "FAILED" { return (label, .danger) }
        if isPending { return (label, .warning) }
        switch status {
        case "LINKED": return (label, .success)
        case "FOUND": return (label, .info)
        default: return (label, .neutral)
        }
    }

    public static func statusLabel(_ status: String) -> String {
        switch status {
        case "QUEUED": "Na fila"
        case "RUNNING": "Buscando"
        case "PAUSED": "Pausada"
        case "FAILED": "Falhou"
        case "FOUND": "Encontrado"
        case "NOT_FOUND": "Não encontrado"
        case "LINKED": "Vinculado"
        default: status
        }
    }

    /// Resumo da coluna Resultados.
    public var resultSummary: String {
        if isLink { return "\(resultCount) vínculo(s)" }
        if autoImport == true { return "\(importedCount ?? 0) adicionado(s) · \(resultCount) encontrado(s)" }
        if isPending { return "—" }
        let imported = resultCount - (importableCount ?? resultCount)
        return "\(resultCount) processo(s)" + (imported > 0 ? " · \(imported) importado(s)" : "")
    }

    /// Releitura semanal por OAB interrompida: aviso no detalhe sem mudar a busca concluída.
    public var oabRerunFailed: Bool { errorCode == "OAB_RERUN_FAILED" && status != "FAILED" && !isPaused }
}

/// Vagas de monitoramento (`GET /lawsuit-monitors/quota`).
public struct LawsuitMonitorQuota: Decodable, Sendable, Hashable {
    public let limit: Double
    public let active: Double
    public let suspended: Double
    public let available: Double
    public let used: Double?
    public let remaining: Double?
    public let provider: String?
    public let sandbox: Bool?

    public var limitCount: Int { Self.int(limit) }
    public var activeCount: Int { Self.int(active) }
    public var suspendedCount: Int { Self.int(suspended) }
    public var remainingCount: Int { Self.int(remaining ?? available) }
    /// Fração em uso (0…1); sem limite, cheia.
    public var usage: Double { limit > 0 ? min(1, active / limit) : 1 }
    public var isDemo: Bool { provider == "mock" || sandbox == true }

    private static func int(_ v: Double) -> Int { v.isFinite ? Int(v) : Int.max }
}

// MARK: - Catálogo das fontes (busca por tribunal ou fonte)

public struct SearchModalityOption: Decodable, Sendable, Hashable {
    public let value: String
    public let label: String
}

/// Campo dinâmico da modalidade: `cnj`, `text` (com regex) ou `select`.
public struct SearchModalityField: Decodable, Sendable, Hashable, Identifiable {
    public let name: String
    public let label: String
    public let hint: String?
    public let type: String
    public let required: Bool
    public let pattern: String?
    public let patternMessage: String?
    public let maxLength: Int?
    public let inputMode: String?
    public let placeholder: String?
    public let uppercase: Bool?
    public let options: [SearchModalityOption]?
    public let defaultValue: String?
    public let acceptsMessage: String?

    public var id: String { name }

    enum CodingKeys: String, CodingKey {
        case name, label, hint, type, required, pattern, patternMessage, maxLength, inputMode, placeholder, uppercase, options
        case defaultValue = "default", acceptsMessage
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        label = try c.decodeIfPresent(String.self, forKey: .label) ?? name
        hint = try c.decodeIfPresent(String.self, forKey: .hint)
        type = try c.decode(String.self, forKey: .type)
        required = try c.decodeIfPresent(Bool.self, forKey: .required) ?? false
        pattern = try c.decodeIfPresent(String.self, forKey: .pattern)
        patternMessage = try c.decodeIfPresent(String.self, forKey: .patternMessage)
        maxLength = try c.decodeIfPresent(Int.self, forKey: .maxLength)
        inputMode = try c.decodeIfPresent(String.self, forKey: .inputMode)
        placeholder = try c.decodeIfPresent(String.self, forKey: .placeholder)
        uppercase = try c.decodeIfPresent(Bool.self, forKey: .uppercase)
        options = try c.decodeIfPresent([SearchModalityOption].self, forKey: .options)
        defaultValue = try c.decodeIfPresent(String.self, forKey: .defaultValue)
        acceptsMessage = try c.decodeIfPresent(String.self, forKey: .acceptsMessage)
    }

    /// Conferência local (obrigatório e número CNJ), como `modalityErrors` do web; o resto vem da API.
    public func validationMessage(for raw: String?) -> String? {
        let value = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty {
            return required && !(type == "select" && defaultValue != nil) ? "Obrigatório" : nil
        }
        if type == "cnj", !LawsuitSearchCNJ.isValid(value) { return "Número CNJ inválido" }
        return nil
    }
}

public struct SearchModalityNotice: Decodable, Sendable, Hashable {
    public let code: String
    public let text: String
    public let tone: String?
}

public struct SearchModalityAvailability: Decodable, Sendable, Hashable {
    public let state: String
    public let message: String?
}

/// Modalidade do catálogo (tribunal + instância + sistema, JUS.BR, STF ou OAB).
public struct SearchModality: Decodable, Sendable, Hashable, Identifiable {
    public let id: String
    public let version: String?
    public let group: String
    public let groupLabel: String?
    public let segment: String?
    public let label: String
    public let source: String
    public let court: String?
    public let grade: String?
    public let systems: [String]
    public let fields: [SearchModalityField]
    public let notices: [SearchModalityNotice]
    public let available: Bool
    public let availability: SearchModalityAvailability?

    enum CodingKeys: String, CodingKey {
        case id, version, group, groupLabel, segment, label, source, court, grade, systems, fields, notices, available, availability
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        version = try c.decodeIfPresent(String.self, forKey: .version)
        group = try c.decode(String.self, forKey: .group)
        groupLabel = try c.decodeIfPresent(String.self, forKey: .groupLabel)
        segment = try c.decodeIfPresent(String.self, forKey: .segment)
        label = try c.decode(String.self, forKey: .label)
        source = try c.decodeIfPresent(String.self, forKey: .source) ?? "COURT"
        court = try c.decodeIfPresent(String.self, forKey: .court)
        grade = try c.decodeIfPresent(String.self, forKey: .grade)
        systems = try c.decodeIfPresent([String].self, forKey: .systems) ?? []
        fields = try c.decodeIfPresent([SearchModalityField].self, forKey: .fields) ?? []
        notices = try c.decodeIfPresent([SearchModalityNotice].self, forKey: .notices) ?? []
        availability = try c.decodeIfPresent(SearchModalityAvailability.self, forKey: .availability)
        available = try c.decodeIfPresent(Bool.self, forKey: .available) ?? (availability?.state != "disabled")
    }

    public var isDisabled: Bool { availability?.state == "disabled" }
    /// Os valores iniciais: o padrão de cada `select`.
    public var initialParameters: [String: String] {
        var out: [String: String] = [:]
        for f in fields where f.type == "select" { if let d = f.defaultValue { out[f.name] = d } }
        return out
    }
}

public struct SearchCatalog: Decodable, Sendable {
    public let version: String?
    public let checkedAt: Date?
    public let items: [SearchModality]

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(String.self, forKey: .version)
        checkedAt = try? c.decodeIfPresent(Date.self, forKey: .checkedAt)
        items = try c.decodeIfPresent([SearchModality].self, forKey: .items) ?? []
    }

    enum CodingKeys: String, CodingKey { case version, checkedAt, items }

    /// Grupo da busca por fonte (sem a OAB, que tem tipo próprio), como `SourceSearchForm`.
    public struct Group: Sendable, Hashable, Identifiable {
        public let value: String
        public let label: String
        public let items: [SearchModality]
        public var id: String { value }
        public var isDisabled: Bool { items.allSatisfy { !$0.available } }
    }

    public var sourceGroups: [Group] {
        let modalities = items.filter { $0.source != "OAB" }
        var order: [String] = []
        var byGroup: [String: [SearchModality]] = [:]
        for m in modalities {
            if byGroup[m.group] == nil { order.append(m.group) }
            byGroup[m.group, default: []].append(m)
        }
        return order.map { value in
            let list = byGroup[value] ?? []
            let base: String
            if value == "NACIONAL" {
                var systems: [String] = []
                for s in list.flatMap(\.systems) where !systems.contains(s) { systems.append(s) }
                base = "Fontes nacionais — " + systems.joined(separator: ", ")
            } else {
                base = list.first?.groupLabel ?? value
            }
            let off = list.allSatisfy { !$0.available }
            return Group(value: value, label: off ? "\(base) (desativado)" : base, items: list)
        }
    }

    public var oabModality: SearchModality? { items.first { $0.id == LawsuitSearchLimits.oabModalityId } }
}

// MARK: - Criação e importação

/// Corpo de `POST /lawsuit-monitors` por tipo de busca.
public enum LawsuitSearchCreateInput: Encodable, Sendable, Hashable {
    case cnj([String])
    case oab(number: String, uf: String, courtIds: [String])
    case modality(id: String, parameters: [String: String])

    enum CodingKeys: String, CodingKey { case mode, cnjNumbers, oabNumber, oabUf, courtIds, modalityId, parameters }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case let .cnj(numbers):
            try c.encode("CNJ", forKey: .mode)
            try c.encode(numbers, forKey: .cnjNumbers)
        case let .oab(number, uf, courtIds):
            try c.encode("OAB_BATCH", forKey: .mode)
            try c.encode(LawsuitSearchCNJ.normalizeOab(number), forKey: .oabNumber)
            try c.encode(uf, forKey: .oabUf)
            try c.encode(courtIds, forKey: .courtIds)
        case let .modality(id, parameters):
            try c.encode("MODALITY", forKey: .mode)
            try c.encode(id, forKey: .modalityId)
            try c.encode(parameters, forKey: .parameters)
        }
    }

    public var kind: LawsuitSearchKind {
        switch self {
        case .cnj: .cnj
        case .oab: .oab
        case .modality: .source
        }
    }
}

/// Busca criada (o registro gravado: `id`, `mode`, `status`).
public struct LawsuitSearchCreated: Decodable, Sendable, Hashable, Identifiable {
    public let id: String
    public let mode: String
    public let status: String
}

public struct LawsuitSearchCreateResult: Decodable, Sendable {
    public let items: [LawsuitSearchCreated]
    public let creditsUsed: Int?
    public let credits: LawsuitMonitorQuota?

    /// Aba dos resultados para onde a tela leva depois de aceitar.
    public var resultsGroup: LawsuitSearchGroup {
        (LawsuitSearchKind.of(mode: items.first?.mode) ?? .cnj).group
    }
}

/// Resultado da importação de um processo encontrado.
public struct LawsuitSearchImportResult: Decodable, Sendable, Hashable {
    /// Id do processo cadastrado (ou já existente).
    public let id: String
    public let created: Bool
    public let movements: Int
    public let movementsPending: Bool?
    public let monitoring: Bool?
}

/// Importação em lote enfileirada (`{ jobId, total }`).
public struct LawsuitSearchBatchImport: Decodable, Sendable, Hashable {
    public let jobId: String
    public let total: Int
}

/// Tarefa em segundo plano (`GET /jobs/{id}`), para acompanhar a importação em lote.
public struct LawsuitImportJob: Decodable, Sendable, Hashable {
    public struct Result: Decodable, Sendable, Hashable {
        public let total: Int?
        public let done: Int?
        public let failed: Int?
        public let pendingMovements: Int?
        public let unmonitored: Int?
        public let interrupted: Bool?
    }

    public let id: String
    public let state: String
    public let progress: JSONValue?
    public let result: Result?
    public let failedReason: String?

    enum CodingKeys: String, CodingKey { case id, state, progress, result, failedReason }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        state = try c.decodeIfPresent(String.self, forKey: .state) ?? "waiting"
        progress = try c.decodeIfPresent(JSONValue.self, forKey: .progress)
        result = try? c.decodeIfPresent(Result.self, forKey: .result)
        failedReason = try c.decodeIfPresent(String.self, forKey: .failedReason)
    }

    public var isFinished: Bool { state == "completed" || state == "failed" }
    /// Percentual (0…100) quando o servidor informa um número.
    public var percent: Double? { progress?.doubleValue }
}
