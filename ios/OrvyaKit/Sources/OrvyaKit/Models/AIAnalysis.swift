import Foundation

// Análise com IA (`/ai-analyses`): o pedido grava a análise e a fila a processa; a tela consulta a mais recente do item a
// cada 2 s enquanto ela estiver na fila ou em andamento. O resultado depende da tarefa (`kind`).

public enum AIKind: String, Codable, Sendable, CaseIterable, Identifiable {
    case publication = "PUBLICATION"
    case matterSummary = "MATTER_SUMMARY"
    case movementClient = "MOVEMENT_CLIENT"
    case document = "DOCUMENT"
    case draft = "DRAFT"
    case documentReview = "DOCUMENT_REVIEW"
    case caseLaw = "CASE_LAW"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .publication: "Análise da publicação"
        case .matterSummary: "Resumo do processo"
        case .movementClient: "Explicação do andamento ao cliente"
        case .document: "Leitura do documento"
        case .draft: "Minuta"
        case .documentReview: "Revisão de peça"
        case .caseLaw: "Pesquisa de jurisprudência"
        }
    }

    /// Tarefas que são um retrato do pedido (opções próprias), sem "desatualizada".
    public var isSnapshot: Bool { self == .draft || self == .caseLaw }

    /// Tipo de item analisado.
    public var subject: AISubjectKind {
        switch self {
        case .publication: .publication
        case .matterSummary, .draft, .caseLaw: .matter
        case .movementClient: .movement
        case .document, .documentReview: .document
        }
    }
}

public enum AISubjectKind: String, Sendable, CaseIterable, Identifiable {
    case matter, document, publication, movement
    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .matter: "Processo"
        case .document: "Documento"
        case .publication: "Publicação"
        case .movement: "Andamento"
        }
    }

    public var kinds: [AIKind] { AIKind.allCases.filter { $0.subject == self } }
}

public enum AIStatus: String, Codable, Sendable {
    case queued = "QUEUED", running = "RUNNING", done = "DONE", failed = "FAILED"

    public var isPending: Bool { self == .queued || self == .running }
}

public enum AILevel {
    public static func label(_ v: String?) -> String {
        switch v {
        case "ALTA": "Alta"
        case "MEDIA": "Média"
        case "BAIXA": "Baixa"
        default: v ?? ""
        }
    }
}

/// Tipos de documento da minuta (`AiPrompts::DRAFT_TYPES`).
public enum AIDraftTypes {
    public static let all: [(value: String, label: String)] = [
        ("PETICAO_INICIAL", "Petição inicial"),
        ("CONTESTACAO", "Contestação"),
        ("REPLICA", "Réplica"),
        ("MANIFESTACAO", "Manifestação"),
        ("RECURSO", "Recurso"),
        ("CONTRARRAZOES", "Contrarrazões"),
        ("EMBARGOS_DECLARACAO", "Embargos de declaração"),
        ("ACORDO", "Minuta de acordo"),
        ("NOTIFICACAO", "Notificação extrajudicial"),
        ("CONTRATO_HONORARIOS", "Contrato de honorários"),
        ("PROCURACAO", "Procuração"),
        ("OUTRO", "Outro documento"),
    ]
    public static let maxDocuments = 5
}

/// Análise com IA (`AiAnalysis`); `result` fica como JSON e é lido pelo formato da tarefa.
public struct AIAnalysis: Decodable, Sendable, Hashable, Identifiable {
    public let id: String
    public let kind: AIKind
    public let status: AIStatus
    public let result: JSONValue?
    public let errorMessage: String?
    public let model: String?
    public let modelLabel: String?
    public let stale: Bool
    public let options: JSONValue?
    public let feedback: String?
    public let creditsCharged: Int
    public let requestedByName: String?
    public let createdAt: Date?
    public let finishedAt: Date?
    public let clientText: String?
    public let publishedAt: Date?
    public let publishedByName: String?
    public let canPublish: Bool

    public var isPending: Bool { status.isPending }

    enum CodingKeys: String, CodingKey {
        case id, kind, status, result, errorMessage, model, modelLabel, stale, options, feedback, creditsCharged, requestedByName
        case createdAt, finishedAt, clientText, publishedAt, publishedByName, canPublish
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        kind = try c.decode(AIKind.self, forKey: .kind)
        status = (try? c.decode(AIStatus.self, forKey: .status)) ?? .failed
        let raw = try? c.decodeIfPresent(JSONValue.self, forKey: .result)
        result = raw == .null ? nil : raw
        errorMessage = try? c.decodeIfPresent(String.self, forKey: .errorMessage)
        model = try? c.decodeIfPresent(String.self, forKey: .model)
        modelLabel = try? c.decodeIfPresent(String.self, forKey: .modelLabel)
        stale = (try? c.decode(Bool.self, forKey: .stale)) ?? false
        let opts = try? c.decodeIfPresent(JSONValue.self, forKey: .options)
        options = opts == .null ? nil : opts
        feedback = try? c.decodeIfPresent(String.self, forKey: .feedback)
        creditsCharged = c.calcIntIfPresent(.creditsCharged) ?? 0
        requestedByName = try? c.decodeIfPresent(String.self, forKey: .requestedByName)
        createdAt = try? c.decodeIfPresent(Date.self, forKey: .createdAt)
        finishedAt = try? c.decodeIfPresent(Date.self, forKey: .finishedAt)
        clientText = try? c.decodeIfPresent(String.self, forKey: .clientText)
        publishedAt = try? c.decodeIfPresent(Date.self, forKey: .publishedAt)
        publishedByName = try? c.decodeIfPresent(String.self, forKey: .publishedByName)
        canPublish = (try? c.decode(Bool.self, forKey: .canPublish)) ?? false
    }

    // MARK: Leitura do resultado por tarefa

    public var publication: AIPublicationResult? { kind == .publication ? result.map(AIPublicationResult.init) : nil }
    public var matterSummary: AIMatterSummaryResult? { kind == .matterSummary ? result.map(AIMatterSummaryResult.init) : nil }
    public var movement: AIMovementResult? { kind == .movementClient ? result.map(AIMovementResult.init) : nil }
    public var documentResult: AISectionsResult? { (kind == .document || kind == .documentReview || kind == .caseLaw) ? result.map(AISectionsResult.init) : nil }
    public var draft: AIDraftResult? { kind == .draft ? result.map(AIDraftResult.init) : nil }

    /// Pergunta da pesquisa de jurisprudência, quando houver.
    public var question: String? { options?["question"]?.stringValue }
}

/// `GET /ai-analyses/latest`: a análise mais recente do item e o motivo do bloqueio (segredo de justiça, opt-out).
public struct AILatest: Decodable, Sendable, Hashable {
    public let analysis: AIAnalysis?
    public let blockedReason: String?

    public init(analysis: AIAnalysis?, blockedReason: String?) {
        self.analysis = analysis
        self.blockedReason = blockedReason
    }
}

public struct AICitation: Sendable, Hashable {
    public let quote: String
    public let page: Int?
    public let endPage: Int?
    public let url: String?
    public let title: String?

    public var label: String {
        if let url, let host = URL(string: url)?.host { return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host }
        if let page { return endPage.map { "p. \(page)–\($0)" } ?? "p. \(page)" }
        return "trecho"
    }
}

public struct AISection: Sendable, Hashable {
    public struct Part: Sendable, Hashable {
        public let text: String
        public let citations: [AICitation]
    }

    public let title: String
    public let parts: [Part]
}

public struct AICaseLawFlag: Sendable, Hashable {
    public let text: String
    public let kind: String
    public let court: String?
    public let searchURL: String?

    public var kindLabel: String {
        switch kind {
        case "SUMULA_VINCULANTE": "Súmula vinculante"
        case "SUMULA": "Súmula"
        case "TEMA": "Tema"
        case "DECISAO": "Julgado"
        case "PROCESSO": "Processo"
        default: kind
        }
    }
}

extension JSONValue {
    var aiStrings: [String] { (arrayValue ?? []).compactMap(\.stringValue) }
}

public struct AIPublicationResult: Sendable, Hashable {
    public struct Suggestion: Sendable, Hashable {
        public let title: String
        public let type: String?
        public let dueDate: LocalDate?
        public let startAt: Date?
        public let reason: String?
    }

    public let summary: String
    public let actLabel: String
    public let actDescription: String
    public let action: String
    public let urgency: String?
    public let confidence: String?
    public let attention: [String]
    public let suggestions: [Suggestion]
    public let notes: [String]
    public let deadlineText: String?
    public let hearingText: String?

    init(_ v: JSONValue) {
        summary = v["summary"]?.stringValue ?? ""
        actLabel = v["actLabel"]?.stringValue ?? ""
        actDescription = v["actDescription"]?.stringValue ?? ""
        action = v["action"]?.stringValue ?? ""
        urgency = v["urgency"]?.stringValue
        confidence = v["confidence"]?.stringValue
        attention = v["attention"]?.aiStrings ?? []
        notes = v["notes"]?.aiStrings ?? []
        suggestions = (v["suggestions"]?.arrayValue ?? []).map { s in
            Suggestion(title: s["title"]?.stringValue ?? "", type: s["type"]?.stringValue,
                       dueDate: s["dueDate"]?.stringValue.flatMap(LocalDate.init(iso:)),
                       startAt: s["startAt"]?.stringValue.flatMap(OrvyaJSON.parseInstant), reason: s["reason"]?.stringValue)
        }
        if let d = v["deadline"], d != .null, let days = d["days"]?.intValue {
            let business = d["business"]?.boolValue == true ? "úteis" : "corridos"
            let purpose = d["purpose"]?.stringValue.map { " — \($0)" } ?? ""
            deadlineText = "\(days) dias \(business)\(purpose)"
        } else {
            deadlineText = nil
        }
        if let h = v["hearing"], h != .null, let date = h["date"]?.stringValue {
            let when = [LocalDate(iso: date).map(BR.date) ?? date, h["time"]?.stringValue].compactMap { $0 }.joined(separator: " às ")
            hearingText = [h["kind"]?.stringValue, when, h["place"]?.stringValue].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        } else {
            hearingText = nil
        }
    }
}

public struct AIMatterSummaryResult: Sendable, Hashable {
    public struct Event: Sendable, Hashable {
        public let date: LocalDate?
        public let event: String
    }

    public let summary: String
    public let current: String
    public let timeline: [Event]
    public let nextSteps: [String]
    public let attention: [String]
    public let notes: [String]

    init(_ v: JSONValue) {
        summary = v["summary"]?.stringValue ?? ""
        current = v["current"]?.stringValue ?? ""
        timeline = (v["timeline"]?.arrayValue ?? []).map { Event(date: $0["date"]?.stringValue.flatMap(LocalDate.init(iso:)), event: $0["event"]?.stringValue ?? "") }
        nextSteps = v["nextSteps"]?.aiStrings ?? []
        attention = v["attention"]?.aiStrings ?? []
        notes = v["notes"]?.aiStrings ?? []
    }
}

public struct AIMovementResult: Sendable, Hashable {
    public let text: String
    public let internalNote: String
    public let notes: [String]

    init(_ v: JSONValue) {
        text = v["texto"]?.stringValue ?? ""
        internalNote = v["internalNote"]?.stringValue ?? ""
        notes = v["notes"]?.aiStrings ?? []
    }
}

/// Leitura, revisão de peça e jurisprudência: seções com citações.
public struct AISectionsResult: Sendable, Hashable {
    public let sections: [AISection]
    public let citedParts: Int
    public let flags: [AICaseLawFlag]
    public let sources: [(url: String, title: String)]
    public let notes: [String]

    init(_ v: JSONValue) {
        sections = (v["sections"]?.arrayValue ?? []).map { s in
            AISection(title: s["title"]?.stringValue ?? "", parts: (s["parts"]?.arrayValue ?? []).map { p in
                AISection.Part(text: p["text"]?.stringValue ?? "", citations: (p["citations"]?.arrayValue ?? []).map { c in
                    AICitation(quote: c["quote"]?.stringValue ?? "", page: c["page"]?.intValue, endPage: c["endPage"]?.intValue,
                               url: c["url"]?.stringValue.flatMap { $0.hasPrefix("https://") || $0.hasPrefix("http://") ? $0 : nil }, title: c["title"]?.stringValue)
                })
            })
        }
        citedParts = v["citedParts"]?.intValue ?? 0
        flags = AISectionsResult.flags(v["flags"])
        sources = (v["sources"]?.arrayValue ?? []).compactMap { s in
            guard let url = s["url"]?.stringValue, url.hasPrefix("http") else { return nil }
            return (url, s["title"]?.stringValue ?? url)
        }
        notes = v["notes"]?.aiStrings ?? []
    }

    static func flags(_ v: JSONValue?) -> [AICaseLawFlag] {
        (v?.arrayValue ?? []).map { f in
            AICaseLawFlag(text: f["text"]?.stringValue ?? "", kind: f["kind"]?.stringValue ?? "", court: f["court"]?.stringValue,
                          searchURL: f["searchUrl"]?.stringValue.flatMap { $0.hasPrefix("http") ? $0 : nil })
        }
    }

    public static func == (a: AISectionsResult, b: AISectionsResult) -> Bool {
        a.sections == b.sections && a.citedParts == b.citedParts && a.flags == b.flags && a.notes == b.notes && a.sources.map(\.url) == b.sources.map(\.url)
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(sections)
        hasher.combine(citedParts)
    }
}

public struct AIDraftResult: Sendable, Hashable {
    public let title: String
    public let html: String
    public let pending: [String]
    public let flags: [AICaseLawFlag]
    public let remarks: String
    public let typeLabel: String
    public let savedDocumentId: String?
    public let notes: [String]

    init(_ v: JSONValue) {
        title = v["title"]?.stringValue ?? ""
        html = v["html"]?.stringValue ?? ""
        pending = v["pending"]?.aiStrings ?? []
        flags = AISectionsResult.flags(v["flags"])
        remarks = v["remarks"]?.stringValue ?? ""
        typeLabel = v["typeLabel"]?.stringValue ?? ""
        savedDocumentId = v["savedDocumentId"]?.stringValue
        notes = v["notes"]?.aiStrings ?? []
    }
}

/// Minuta salva como documento (`POST /ai-analyses/{id}/document`).
public struct AIDraftSaved: Decodable, Sendable {
    public struct Doc: Decodable, Sendable, Hashable {
        public let id: String
        public let description: String?
    }

    public let analysis: AIAnalysis
    public let document: Doc
}

/// Quem recebe os dados (`GET /office/ai-analysis`).
public struct AIOfficeSettings: Decodable, Sendable, Hashable {
    public let offered: Bool
    public let providers: [String]

    enum CodingKeys: String, CodingKey { case offered, providers }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        offered = (try? c.decode(Bool.self, forKey: .offered)) ?? false
        providers = (try? c.decode([String].self, forKey: .providers)) ?? []
    }

    /// "o provedor de IA contratado pelo Orvya (Anthropic)" ou a lista de provedores.
    public var providerText: String {
        let list = providers.isEmpty ? ["Anthropic"] : providers
        if list.count == 1 { return "o provedor de IA contratado pelo Orvya (\(list[0]))" }
        return "os provedores de IA contratados pelo Orvya (\(list.dropLast().joined(separator: ", ")) e \(list[list.count - 1]))"
    }
}

// MARK: - Créditos (somente leitura no iOS)

public struct AICreditCost: Decodable, Sendable, Hashable {
    public let kind: String
    public let label: String
    public let base: Int
    public let perStep: Int
    public let pageStep: Int
    public let includedPages: Int

    enum CodingKeys: String, CodingKey { case kind, label, base, perStep, pageStep, includedPages }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = (try? c.decode(String.self, forKey: .kind)) ?? ""
        label = (try? c.decode(String.self, forKey: .label)) ?? kind
        base = c.calcIntIfPresent(.base) ?? 0
        perStep = c.calcIntIfPresent(.perStep) ?? 0
        pageStep = c.calcIntIfPresent(.pageStep) ?? 0
        includedPages = c.calcIntIfPresent(.includedPages) ?? 0
    }

    /// "2 créditos" ou "2 créditos até 10 páginas, +2 a cada 10 páginas".
    public var text: String {
        guard perStep > 0 else { return AICredits.text(base) }
        let extra = "+\(perStep) a cada \(pageStep == 1 ? "página" : "\(pageStep) páginas")"
        if includedPages > 0 { return "\(AICredits.text(base)) até \(includedPages == 1 ? "1 página" : "\(includedPages) páginas"), \(extra)" }
        return "\(AICredits.text(base)), \(extra)"
    }
}

public struct AICreditBucket: Decodable, Sendable, Hashable, Identifiable {
    public let id: String
    public let source: String
    public let sourceLabel: String
    public let amount: Int
    public let remaining: Int
    public let expiresAt: Date?
    public let note: String?

    enum CodingKeys: String, CodingKey { case id, source, sourceLabel, amount, remaining, expiresAt, note }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        source = (try? c.decode(String.self, forKey: .source)) ?? ""
        sourceLabel = (try? c.decode(String.self, forKey: .sourceLabel)) ?? source
        amount = c.calcIntIfPresent(.amount) ?? 0
        remaining = c.calcIntIfPresent(.remaining) ?? 0
        expiresAt = try? c.decodeIfPresent(Date.self, forKey: .expiresAt)
        note = try? c.decodeIfPresent(String.self, forKey: .note)
    }
}

public struct AICreditMovement: Decodable, Sendable, Hashable, Identifiable {
    public let id: String
    public let kind: String
    public let amount: Int
    public let balanceAfter: Int
    public let taskLabel: String?
    public let note: String?
    public let userName: String?
    public let createdAt: Date?

    public var kindLabel: String {
        switch kind {
        case "GRANT": "Crédito"
        case "DEBIT": "Uso"
        case "REFUND": "Devolução"
        case "EXPIRE": "Vencimento"
        case "REVOKE": "Estorno"
        default: kind
        }
    }

    enum CodingKeys: String, CodingKey { case id, kind, amount, balanceAfter, taskLabel, note, userName, createdAt }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        kind = (try? c.decode(String.self, forKey: .kind)) ?? ""
        amount = c.calcIntIfPresent(.amount) ?? 0
        balanceAfter = c.calcIntIfPresent(.balanceAfter) ?? 0
        taskLabel = try? c.decodeIfPresent(String.self, forKey: .taskLabel)
        note = try? c.decodeIfPresent(String.self, forKey: .note)
        userName = try? c.decodeIfPresent(String.self, forKey: .userName)
        createdAt = try? c.decodeIfPresent(Date.self, forKey: .createdAt)
    }
}

/// Saldo, origem, custos e extrato (`GET /office/ai-credits`). Pacotes, compra e pedidos em aberto não são lidos: o app
/// não vende conteúdo digital (App Review 3.1.1).
public struct AICreditsSummary: Decodable, Sendable, Hashable {
    public let active: Bool
    public let balance: Int
    public let buckets: [AICreditBucket]
    public let monthly: Int
    public let planName: String?
    public let renewsAt: Date?
    public let usedThisMonth: Int
    public let costs: [AICreditCost]
    public let movements: [AICreditMovement]

    enum CodingKeys: String, CodingKey { case active, balance, buckets, monthly, planName, renewsAt, usedThisMonth, costs, movements }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        active = (try? c.decode(Bool.self, forKey: .active)) ?? false
        balance = c.calcIntIfPresent(.balance) ?? 0
        buckets = (try? c.decode([AICreditBucket].self, forKey: .buckets)) ?? []
        monthly = c.calcIntIfPresent(.monthly) ?? 0
        planName = try? c.decodeIfPresent(String.self, forKey: .planName)
        renewsAt = (try? c.decodeIfPresent(Date.self, forKey: .renewsAt)) ?? nil
        usedThisMonth = c.calcIntIfPresent(.usedThisMonth) ?? 0
        costs = (try? c.decode([AICreditCost].self, forKey: .costs)) ?? []
        movements = (try? c.decode([AICreditMovement].self, forKey: .movements)) ?? []
    }

    public func cost(for kind: AIKind) -> AICreditCost? { costs.first { $0.kind == kind.rawValue } }
}

public enum AICredits {
    public static func text(_ n: Int) -> String { n == 1 ? "1 crédito" : "\(BR.integer(n)) créditos" }
}

// MARK: - Itens que podem ser analisados (busca)

/// Item escolhido para a análise (processo, documento, publicação ou andamento).
public struct AISubjectItem: Sendable, Hashable, Identifiable {
    public let id: String
    public let kind: AISubjectKind
    public let title: String
    public let subtitle: String?
    /// Documento: a IA lê PDF, Word, texto ou documento do Orvya (o servidor confere de novo).
    public let readable: Bool

    public init(id: String, kind: AISubjectKind, title: String, subtitle: String? = nil, readable: Bool = true) {
        self.id = id
        self.kind = kind
        self.title = title
        self.subtitle = subtitle
        self.readable = readable
    }

    /// Mesmo critério de `aiReadable` do web.
    public static func isReadable(kind: String?, fileName: String?, mimeType: String?) -> Bool {
        if kind == "LINK" { return false }
        if kind == "STANDARD" && (fileName ?? "").isEmpty { return true }
        let mime = (mimeType ?? "").split(separator: ";").first.map { $0.trimmingCharacters(in: .whitespaces).lowercased() } ?? ""
        let name = fileName ?? ""
        let ext = name.contains(".") ? (name.split(separator: ".").last.map { $0.lowercased() } ?? "") : ""
        let docx = "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
        let textTypes = ["text/plain", "text/markdown", "text/csv", "text/html", "application/rtf"]
        return mime == "application/pdf" || ext == "pdf" || mime == docx || ext == "docx" || textTypes.contains(mime) || ["txt", "md", "csv", "html", "htm"].contains(ext)
    }
}
