import Foundation

// Assistente, a IA do Orvya no app do escritório (`backend/app/Modules/Assistente/Office`): situação, triagem guardada das
// publicações, tarefas de resposta única (publicação e processo) e o chat com a resposta em tempo real (SSE).

// MARK: - Situação

/// `GET /captain/status`: se o plano tem o Assistente, se a plataforma está pronta, se a pessoa pode usar e as
/// funcionalidades ligadas em Configurações › Assistente. Sem o Assistente no plano, só `available: false`.
/// Créditos do Assistente no mês (`credits` do `GET /captain/status`, desde a versão 2.6.0 do servidor): os do plano (ou o
/// teto do escritório, se for menor), os gastos e o que sobra. `low` a partir de 20% do total; `blocked` quando zerou e o
/// Assistente para até o mês seguinte.
public struct CaptainCredits: Decodable, Sendable, Equatable {
    public let total: Double
    public let used: Double
    public let left: Double
    public let low: Bool
    public let blocked: Bool

    enum CodingKeys: String, CodingKey { case total, used, left, low, blocked }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        total = try c.decodeIfPresent(Double.self, forKey: .total) ?? 0
        used = try c.decodeIfPresent(Double.self, forKey: .used) ?? 0
        left = try c.decodeIfPresent(Double.self, forKey: .left) ?? 0
        low = try c.decodeIfPresent(Bool.self, forKey: .low) ?? false
        blocked = try c.decodeIfPresent(Bool.self, forKey: .blocked) ?? false
    }

    public init(total: Double, used: Double, left: Double, low: Bool, blocked: Bool) {
        self.total = total
        self.used = used
        self.left = left
        self.low = low
        self.blocked = blocked
    }

    /// Créditos para ler, como o `formatCredits` do web: inteiros sem casas e frações com uma casa, arredondando para
    /// baixo, no formato brasileiro ("12", "3,5", "1.000").
    public static func format(_ value: Double) -> String {
        // A folga de 1e-9 evita que 2,3 vire 2,2 pelo erro da vírgula flutuante (2,3 × 10 = 22,999…).
        let floored = (value * 10 + 1e-9).rounded(.down) / 10
        let f = NumberFormatter()
        f.locale = BR.locale
        f.numberStyle = .decimal
        f.minimumFractionDigits = 0
        f.maximumFractionDigits = 1
        return f.string(from: NSNumber(value: floored)) ?? String(floored)
    }

    /// "1 crédito" ou "N créditos".
    public static func label(_ value: Double) -> String {
        let text = format(value)
        return text == "1" ? "1 crédito" : "\(text) créditos"
    }
}

public struct CaptainStatus: Decodable, Sendable, Equatable {
    public struct Features: Decodable, Sendable, Equatable {
        public let editor: Bool
        public let publications: Bool
        public let matters: Bool
        public let copilot: Bool
        public let knowledge: Bool
        public let research: Bool
        public let triage: Bool

        enum CodingKeys: String, CodingKey { case editor, publications, matters, copilot, knowledge, research, triage }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            editor = try c.decodeIfPresent(Bool.self, forKey: .editor) ?? true
            publications = try c.decodeIfPresent(Bool.self, forKey: .publications) ?? true
            matters = try c.decodeIfPresent(Bool.self, forKey: .matters) ?? true
            copilot = try c.decodeIfPresent(Bool.self, forKey: .copilot) ?? true
            knowledge = try c.decodeIfPresent(Bool.self, forKey: .knowledge) ?? true
            research = try c.decodeIfPresent(Bool.self, forKey: .research) ?? true
            triage = try c.decodeIfPresent(Bool.self, forKey: .triage) ?? true
        }

        public init(all: Bool) {
            editor = all
            publications = all
            matters = all
            copilot = all
            knowledge = all
            research = all
            triage = all
        }
    }

    public let available: Bool
    public let ready: Bool
    public let canUse: Bool
    public let features: Features
    public let reason: String?
    /// Créditos do mês (servidor 2.6.0 em diante).
    public let credits: CaptainCredits?

    enum CodingKeys: String, CodingKey { case available, ready, canUse, features, reason, credits }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        available = try c.decodeIfPresent(Bool.self, forKey: .available) ?? false
        ready = try c.decodeIfPresent(Bool.self, forKey: .ready) ?? false
        canUse = try c.decodeIfPresent(Bool.self, forKey: .canUse) ?? false
        features = try c.decodeIfPresent(Features.self, forKey: .features) ?? Features(all: false)
        reason = try c.decodeIfPresent(String.self, forKey: .reason)
        credits = try? c.decodeIfPresent(CaptainCredits.self, forKey: .credits)
    }

    public init(available: Bool, ready: Bool, canUse: Bool, features: Features, reason: String?, credits: CaptainCredits? = nil) {
        self.available = available
        self.ready = ready
        self.canUse = canUse
        self.features = features
        self.reason = reason
        self.credits = credits
    }

    /// O Assistente aparece para a pessoa (a barra de baixo, "Perguntar ao Assistente"). Com os créditos do mês esgotados, o
    /// servidor manda `canUse` falso, mas o Assistente continua à vista, com o aviso (como no web).
    public var isVisible: Bool { available && (canUse || credits?.blocked == true) }
    /// O chat responde agora.
    public var canChat: Bool { available && ready && canUse && features.copilot }
    /// "Resumir e sugerir prazo" na publicação.
    public var canAnalyzePublications: Bool { available && ready && canUse && features.publications }
    /// "Resumir processo".
    public var canSummarizeMatters: Bool { available && ready && canUse && features.matters }
}

// MARK: - Chat: configuração e @

/// Habilidade do `/` (`OfficeChat::SKILLS`), liberada conforme o módulo da pessoa.
public struct CaptainSkill: Decodable, Sendable, Hashable, Identifiable {
    public let id: String
    public let label: String
    public let group: String
    public let description: String
    /// Tipo de item que ela pede com @ (`matter`, `contact`, `publication`...).
    public let mention: String?
    public let placeholder: String
}

/// `GET /captain/chat/config`.
public struct CaptainChatConfig: Decodable, Sendable {
    public let status: CaptainStatus
    public let skills: [CaptainSkill]
    public let mentionTypes: [String]

    enum CodingKeys: String, CodingKey { case status, skills, mentionTypes }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        status = try c.decode(CaptainStatus.self, forKey: .status)
        skills = try c.decodeIfPresent([CaptainSkill].self, forKey: .skills) ?? []
        mentionTypes = try c.decodeIfPresent([String].self, forKey: .mentionTypes) ?? []
    }
}

/// Item do escritório citado com @ (resultado de `GET /captain/chat/mentions` e o que fica guardado na mensagem).
public struct CaptainMention: Codable, Sendable, Hashable, Identifiable {
    public let type: String
    public let id: String
    public let label: String
    public let sublabel: String?

    public init(type: String, id: String, label: String, sublabel: String? = nil) {
        self.type = type
        self.id = id
        self.label = label
        self.sublabel = sublabel
    }

    /// Chave única na lista (o mesmo id pode existir em tipos diferentes).
    public var key: String { "\(type):\(id)" }

    public static func typeLabel(_ type: String) -> String {
        switch type {
        case "matter": "Processo"
        case "contact": "Contato"
        case "activity": "Atividade"
        case "document": "Documento"
        case "publication": "Publicação"
        default: "Item"
        }
    }
}

// MARK: - Chat: conversas e mensagens

/// Conversa do Assistente (só da pessoa).
public struct CaptainChat: Decodable, Sendable, Hashable, Identifiable {
    public let id: String
    public var title: String
    public var pinned: Bool
    public let lastMessageAt: Date?
    public let createdAt: Date?

    enum CodingKeys: String, CodingKey { case id, title, pinned, lastMessageAt, createdAt }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? "Conversa"
        pinned = try c.decodeIfPresent(Bool.self, forKey: .pinned) ?? false
        lastMessageAt = try c.decodeIfPresent(Date.self, forKey: .lastMessageAt)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt)
    }
}

/// Linha "o que muda" do cartão de confirmação: o valor atual (ou nada, na criação) e o novo.
public struct CaptainChangeRow: Decodable, Sendable, Hashable {
    public let label: String
    public let before: String?
    public let after: String?
}

/// Cartão de confirmação de uma alteração pedida pelo Assistente (criar, editar, concluir ou excluir).
public struct CaptainApproval: Decodable, Sendable, Hashable {
    /// `requested`, `done`, `failed`, `denied`, `expired` ou `skipped`.
    public let state: String
    public let title: String
    public let item: String?
    public let changes: [CaptainChangeRow]
    public let danger: Bool
    public let warning: String?
    public let runId: String?
    public let callId: String?
    public let error: String?
    /// Link do item gravado (`result.href`), quando deu certo.
    public let resultHref: String?

    enum CodingKeys: String, CodingKey { case state, title, item, changes, danger, warning, runId, callId, error, result }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        state = try c.decodeIfPresent(String.self, forKey: .state) ?? "requested"
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? "Alteração"
        item = try c.decodeIfPresent(String.self, forKey: .item)
        changes = (try? c.decodeIfPresent([CaptainChangeRow].self, forKey: .changes)) ?? []
        danger = (try? c.decodeIfPresent(Bool.self, forKey: .danger)) ?? false
        warning = try c.decodeIfPresent(String.self, forKey: .warning)
        runId = try c.decodeIfPresent(String.self, forKey: .runId)
        callId = try c.decodeIfPresent(String.self, forKey: .callId)
        error = try c.decodeIfPresent(String.self, forKey: .error)
        let result = try? c.decodeIfPresent(JSONValue.self, forKey: .result)
        resultHref = result?["href"]?.stringValue
    }

    /// Ainda espera a resposta da pessoa.
    public var isPending: Bool { state == "requested" && callId != nil }

    public var stateLabel: String {
        switch state {
        case "done": "Feito"
        case "failed": "Não deu certo"
        case "denied": "Você recusou"
        case "expired": "Confirmação expirada"
        case "skipped": "Não confirmada"
        default: "Aguardando a sua confirmação"
        }
    }
}

/// Uma parte da resposta: trecho de texto, consulta às ferramentas (com o cartão de confirmação, quando é alteração)
/// ou arquivo anexado pela pessoa.
public struct CaptainPart: Decodable, Sendable, Hashable {
    public var type: String
    public var text: String?
    public var name: String?
    public var label: String?
    public var summary: String?
    public var approval: CaptainApproval?

    public init(type: String, text: String? = nil, name: String? = nil, label: String? = nil, summary: String? = nil, approval: CaptainApproval? = nil) {
        self.type = type
        self.text = text
        self.name = name
        self.label = label
        self.summary = summary
        self.approval = approval
    }

    enum CodingKeys: String, CodingKey { case type, text, name, label, summary, approval }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        type = try c.decodeIfPresent(String.self, forKey: .type) ?? "text"
        text = try c.decodeIfPresent(String.self, forKey: .text)
        name = try c.decodeIfPresent(String.self, forKey: .name)
        label = try c.decodeIfPresent(String.self, forKey: .label)
        summary = try c.decodeIfPresent(String.self, forKey: .summary)
        approval = try? c.decodeIfPresent(CaptainApproval.self, forKey: .approval)
    }
}

/// Proposta mostrada como cartão: uma atividade para conferir e salvar (`DEADLINE`, `HEARING`, `TASK`, `EVENT`) ou uma
/// minuta (`DOCUMENT`). Nada é gravado sem a pessoa.
public struct CaptainProposal: Decodable, Sendable, Hashable {
    public let type: String
    public let title: String
    public let titleItemId: String?
    /// "YYYY-MM-DD" da atividade (sem hora; `time` nas audiências e eventos).
    public let date: LocalDate?
    public let time: String?
    public let matterId: String?
    public let matterTitle: String?
    public let description: String?
    public let content: String?
    public let contactId: String?
    public let contactName: String?
    /// Minuta que é o modelo em branco pedido expressamente (sai em DOCX/PDF como modelo ao salvar nos documentos).
    public let blankTemplate: Bool

    enum CodingKeys: String, CodingKey { case type, title, titleItemId, date, time, matterId, matterTitle, description, content, contactId, contactName, blankTemplate }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        type = try c.decodeIfPresent(String.self, forKey: .type) ?? "TASK"
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        titleItemId = try c.decodeIfPresent(String.self, forKey: .titleItemId)
        date = (try? c.decodeIfPresent(String.self, forKey: .date)).flatMap(LocalDate.init(iso:))
        time = try c.decodeIfPresent(String.self, forKey: .time)
        matterId = try c.decodeIfPresent(String.self, forKey: .matterId)
        matterTitle = try c.decodeIfPresent(String.self, forKey: .matterTitle)
        description = try c.decodeIfPresent(String.self, forKey: .description)
        content = try c.decodeIfPresent(String.self, forKey: .content)
        contactId = try c.decodeIfPresent(String.self, forKey: .contactId)
        contactName = try c.decodeIfPresent(String.self, forKey: .contactName)
        blankTemplate = (try? c.decodeIfPresent(Bool.self, forKey: .blankTemplate)) ?? false
    }

    public var isDocument: Bool { type == "DOCUMENT" }
}

/// Mensagem guardada da conversa (da pessoa ou do Assistente).
public struct CaptainMessage: Decodable, Sendable, Hashable, Identifiable {
    public let id: String
    /// `USER` ou `ASSISTANT`.
    public let role: String
    public var content: String
    public var parts: [CaptainPart]
    public var mentions: [CaptainMention]
    public let skill: String?
    public var proposals: [CaptainProposal]
    /// `OK`, `STOPPED` (interrompida) ou `FAILED`.
    public var status: String?
    public var error: String?
    public let createdAt: Date?

    public init(id: String, role: String, content: String, parts: [CaptainPart] = [], mentions: [CaptainMention] = [], skill: String? = nil,
                proposals: [CaptainProposal] = [], status: String? = nil, error: String? = nil, createdAt: Date? = nil) {
        self.id = id
        self.role = role
        self.content = content
        self.parts = parts
        self.mentions = mentions
        self.skill = skill
        self.proposals = proposals
        self.status = status
        self.error = error
        self.createdAt = createdAt
    }

    enum CodingKeys: String, CodingKey { case id, role, content, parts, mentions, skill, proposals, status, error, createdAt }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        role = try c.decodeIfPresent(String.self, forKey: .role) ?? "ASSISTANT"
        content = try c.decodeIfPresent(String.self, forKey: .content) ?? ""
        parts = (try? c.decodeIfPresent([CaptainPart].self, forKey: .parts)) ?? []
        mentions = (try? c.decodeIfPresent([CaptainMention].self, forKey: .mentions)) ?? []
        skill = try c.decodeIfPresent(String.self, forKey: .skill)
        proposals = (try? c.decodeIfPresent([CaptainProposal].self, forKey: .proposals)) ?? []
        status = try c.decodeIfPresent(String.self, forKey: .status)
        error = try c.decodeIfPresent(String.self, forKey: .error)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt)
    }

    public var isUser: Bool { role == "USER" }
    /// Cartões de confirmação que ainda esperam resposta.
    public var pendingApprovals: [CaptainApproval] { parts.compactMap(\.approval).filter(\.isPending) }
}

/// `GET /captain/chats/{id}`.
public struct CaptainChatDetail: Decodable, Sendable {
    public let chat: CaptainChat
    public let messages: [CaptainMessage]
}

/// Corpo de `POST /captain/chat/messages`.
public struct CaptainChatInput: Encodable, Sendable {
    public struct MentionRef: Encodable, Sendable {
        public let type: String
        public let id: String
    }

    public var chatId: String?
    public var content: String?
    public var mentions: [MentionRef]?
    public var skill: String?
    public var regenerate: Bool?
    /// Análise profunda (o item do "+" ou "/analisar"): a resposta vai para o modelo forte e gasta mais créditos.
    public var deep: Bool?

    public init(chatId: String?, content: String?, mentions: [CaptainMention] = [], skill: String? = nil, regenerate: Bool = false,
                deep: Bool = false) {
        self.chatId = chatId
        self.content = content
        self.mentions = mentions.isEmpty ? nil : mentions.map { MentionRef(type: $0.type, id: $0.id) }
        self.skill = skill
        self.regenerate = regenerate ? true : nil
        self.deep = deep ? true : nil
    }
}

/// Decisão sobre um cartão de confirmação (`POST /captain/chat/messages/{id}/decide`).
public struct CaptainDecision: Encodable, Sendable {
    public let callId: String
    public let approved: Bool

    public init(callId: String, approved: Bool) {
        self.callId = callId
        self.approved = approved
    }
}

// MARK: - Eventos da resposta (SSE)

/// Evento SSE bruto (`event:` e as linhas `data:` juntas).
public struct ServerSentEvent: Sendable, Equatable {
    public let event: String
    public let data: String

    public init(event: String, data: String) {
        self.event = event
        self.data = data
    }
}

/// Junta as linhas da resposta em eventos SSE: `event:` e `data:` (várias linhas `data:` viram uma, com `\n`), até a
/// linha em branco. Comentários (`:`) e campos desconhecidos são ignorados.
public struct SSEParser: Sendable {
    private var event = ""
    private var data: [String] = []

    public init() {}

    public mutating func feed(_ raw: String) -> ServerSentEvent? {
        var line = raw
        if line.hasSuffix("\r") { line.removeLast() }
        if line.isEmpty {
            defer {
                event = ""
                data = []
            }
            guard !data.isEmpty else { return nil }
            return ServerSentEvent(event: event.isEmpty ? "message" : event, data: data.joined(separator: "\n"))
        }
        if line.hasPrefix(":") { return nil }
        let field: Substring
        var value: Substring
        if let colon = line.firstIndex(of: ":") {
            field = line[..<colon]
            value = line[line.index(after: colon)...]
            if value.hasPrefix(" ") { value = value.dropFirst() }
        } else {
            field = line[...]
            value = ""
        }
        switch field {
        case "event": event = String(value)
        case "data": data.append(String(value))
        default: break
        }
        return nil
    }

    /// Fim da resposta sem a linha em branco final.
    public mutating func finish() -> ServerSentEvent? { feed("") }
}

/// Eventos da resposta do Assistente (`OfficeChat::stream`).
public enum CaptainStreamEvent: Sendable {
    /// A mensagem da pessoa guardada e a conversa (nova, na primeira mensagem).
    case start(chat: CaptainChat?, message: CaptainMessage?)
    case text(String)
    case tool(index: Int, name: String, label: String)
    case toolDone(index: Int, summary: String?)
    case proposal(CaptainProposal)
    case approval(index: Int, summary: String?, approval: CaptainApproval)
    case done(message: CaptainMessage, chat: CaptainChat?)
    /// Depois do `done` da primeira resposta: a conversa com o título que o Assistente deu a ela.
    case chat(CaptainChat)
    /// Falha do Assistente no meio da resposta (o que saiu até ali fica guardado em `assistant`).
    case failed(message: String, code: String?, assistant: CaptainMessage?)

    private struct Start: Decodable { let chat: CaptainChat?; let message: CaptainMessage? }
    private struct Text: Decodable { let text: String? }
    private struct Tool: Decodable { let index: Int; let name: String?; let label: String? }
    private struct ToolDone: Decodable { let index: Int; let summary: String? }
    private struct Proposal: Decodable { let proposal: CaptainProposal }
    private struct Approval: Decodable { let index: Int; let summary: String?; let approval: CaptainApproval }
    private struct Done: Decodable { let message: CaptainMessage; let chat: CaptainChat? }
    private struct ChatUpdate: Decodable { let chat: CaptainChat }
    private struct Failure: Decodable { let message: String?; let code: String?; let assistant: CaptainMessage? }

    /// Evento conhecido, ou `nil` para os que o app não usa.
    public init?(_ sse: ServerSentEvent) throws {
        let data = Data(sse.data.utf8)
        let decoder = OrvyaJSON.decoder()
        switch sse.event {
        case "start":
            let v = try decoder.decode(Start.self, from: data)
            self = .start(chat: v.chat, message: v.message)
        case "text":
            self = .text(try decoder.decode(Text.self, from: data).text ?? "")
        case "tool":
            let v = try decoder.decode(Tool.self, from: data)
            self = .tool(index: v.index, name: v.name ?? "", label: v.label ?? "Consultando o Orvya")
        case "tool_done":
            let v = try decoder.decode(ToolDone.self, from: data)
            self = .toolDone(index: v.index, summary: v.summary)
        case "proposal":
            self = .proposal(try decoder.decode(Proposal.self, from: data).proposal)
        case "approval":
            let v = try decoder.decode(Approval.self, from: data)
            self = .approval(index: v.index, summary: v.summary, approval: v.approval)
        case "done":
            let v = try decoder.decode(Done.self, from: data)
            self = .done(message: v.message, chat: v.chat)
        case "chat":
            self = .chat(try decoder.decode(ChatUpdate.self, from: data).chat)
        case "error":
            let v = try decoder.decode(Failure.self, from: data)
            self = .failed(message: v.message ?? "O Assistente não conseguiu responder agora. Tente de novo.", code: v.code, assistant: v.assistant)
        default:
            return nil
        }
    }
}

// MARK: - Triagem das publicações

/// Vencimento sugerido na triagem da lista.
public struct CaptainTriageDeadline: Decodable, Sendable, Hashable {
    public let title: String
    public let dueDate: LocalDate?

    enum CodingKeys: String, CodingKey { case title, dueDate }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        dueDate = (try? c.decodeIfPresent(String.self, forKey: .dueDate)).flatMap(LocalDate.init(iso:))
    }
}

/// Urgência da triagem (`ALTA`, `MEDIA`, `BAIXA`).
public enum CaptainUrgency: String, Sendable, Hashable {
    case high = "ALTA", medium = "MEDIA", low = "BAIXA"

    public var label: String {
        switch self {
        case .high: "Urgente"
        case .medium: "Média"
        case .low: "Baixa"
        }
    }

    /// O nível por extenso ("Alta", "Média", "Baixa"), como o `LEVEL_LABEL` do web (também na confiança da triagem).
    public var levelLabel: String {
        switch self {
        case .high: "Alta"
        case .medium: "Média"
        case .low: "Baixa"
        }
    }
}

/// Resumo da triagem guardada de uma publicação, para a lista (`GET /captain/publications/triage?ids=`).
public struct CaptainTriageSummary: Decodable, Sendable, Hashable {
    public let urgency: String
    public let actLabel: String
    public let actDescription: String
    public let summary: String
    public let deadline: CaptainTriageDeadline?
    public let automatic: Bool

    enum CodingKeys: String, CodingKey { case urgency, actLabel, actDescription, summary, deadline, automatic }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        urgency = try c.decodeIfPresent(String.self, forKey: .urgency) ?? "MEDIA"
        actLabel = try c.decodeIfPresent(String.self, forKey: .actLabel) ?? ""
        actDescription = try c.decodeIfPresent(String.self, forKey: .actDescription) ?? ""
        summary = try c.decodeIfPresent(String.self, forKey: .summary) ?? ""
        deadline = try? c.decodeIfPresent(CaptainTriageDeadline.self, forKey: .deadline)
        automatic = try c.decodeIfPresent(Bool.self, forKey: .automatic) ?? false
    }

    public var urgencyValue: CaptainUrgency { CaptainUrgency(rawValue: urgency) ?? .medium }
}

struct CaptainTriageListResponse: Decodable {
    let items: [String: CaptainTriageSummary]

    enum CodingKeys: String, CodingKey { case items }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // `(object)[]` do PHP chega como `{}`; uma lista vazia também é aceita.
        items = (try? c.decodeIfPresent([String: CaptainTriageSummary].self, forKey: .items)) ?? [:]
    }
}

/// Atividade sugerida pela análise (prazo calculado com os feriados do escritório, audiência ou tarefa).
public struct CaptainActivitySuggestion: Decodable, Sendable, Hashable {
    public let type: String
    public let title: String
    public let dueDate: LocalDate?
    public let startAt: Date?
    public let reason: String?

    enum CodingKeys: String, CodingKey { case type, title, dueDate, startAt, reason }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        type = try c.decodeIfPresent(String.self, forKey: .type) ?? "TASK"
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        dueDate = (try? c.decodeIfPresent(String.self, forKey: .dueDate)).flatMap(LocalDate.init(iso:))
        startAt = try? c.decodeIfPresent(Date.self, forKey: .startAt)
        reason = try c.decodeIfPresent(String.self, forKey: .reason)
    }
}

/// Análise de uma publicação (`OfficeTasks::publicationResult`).
public struct CaptainPublicationAnalysis: Decodable, Sendable, Hashable {
    public struct Deadline: Decodable, Sendable, Hashable {
        public let days: Int
        public let business: Bool
        public let purpose: String?
        public let basis: String?
    }

    public struct Hearing: Decodable, Sendable, Hashable {
        public let date: LocalDate?
        public let time: String?
        public let kind: String?
        public let place: String?

        enum CodingKeys: String, CodingKey { case date, time, kind, place }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            date = (try? c.decodeIfPresent(String.self, forKey: .date)).flatMap(LocalDate.init(iso:))
            time = try c.decodeIfPresent(String.self, forKey: .time)
            kind = try c.decodeIfPresent(String.self, forKey: .kind)
            place = try c.decodeIfPresent(String.self, forKey: .place)
        }
    }

    public let summary: String
    public let actLabel: String?
    public let actDescription: String?
    public let action: String?
    public let deadline: Deadline?
    public let hearing: Hearing?
    public let urgency: String?
    public let attention: [String]
    public let confidence: String?
    public let suggestions: [CaptainActivitySuggestion]

    enum CodingKeys: String, CodingKey { case summary, actLabel, actDescription, action, deadline, hearing, urgency, attention, confidence, suggestions }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        summary = try c.decodeIfPresent(String.self, forKey: .summary) ?? ""
        actLabel = try c.decodeIfPresent(String.self, forKey: .actLabel)
        actDescription = try c.decodeIfPresent(String.self, forKey: .actDescription)
        action = try c.decodeIfPresent(String.self, forKey: .action)
        deadline = try? c.decodeIfPresent(Deadline.self, forKey: .deadline)
        hearing = try? c.decodeIfPresent(Hearing.self, forKey: .hearing)
        urgency = try c.decodeIfPresent(String.self, forKey: .urgency)
        attention = (try? c.decodeIfPresent([String].self, forKey: .attention)) ?? []
        confidence = try c.decodeIfPresent(String.self, forKey: .confidence)
        suggestions = (try? c.decodeIfPresent([CaptainActivitySuggestion].self, forKey: .suggestions)) ?? []
    }

    public var urgencyValue: CaptainUrgency { urgency.flatMap(CaptainUrgency.init(rawValue:)) ?? .medium }
}

/// Triagem guardada (`GET /captain/publications/{id}/triage`) ou a análise pedida pelo botão
/// (`POST /captain/tasks/publications/{id}`).
public struct CaptainPublicationTriage: Decodable, Sendable, Hashable {
    public let result: CaptainPublicationAnalysis
    public let notes: [String]
    public let automatic: Bool
    public let at: Date?

    enum CodingKeys: String, CodingKey { case result, notes, automatic, at }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        result = try c.decode(CaptainPublicationAnalysis.self, forKey: .result)
        notes = (try? c.decodeIfPresent([String].self, forKey: .notes)) ?? []
        automatic = try c.decodeIfPresent(Bool.self, forKey: .automatic) ?? false
        at = try? c.decodeIfPresent(Date.self, forKey: .at)
    }
}

struct CaptainTriageResponse: Decodable {
    let triage: CaptainPublicationTriage?
}

// MARK: - Resumo do processo

/// `POST /captain/tasks/matters/{id}`: resumo, situação atual, linha do tempo, próximos passos e pontos de atenção.
public struct CaptainMatterSummary: Decodable, Sendable, Hashable {
    public struct Event: Decodable, Sendable, Hashable {
        public let date: LocalDate?
        public let event: String

        enum CodingKeys: String, CodingKey { case date, event }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            date = (try? c.decodeIfPresent(String.self, forKey: .date)).flatMap(LocalDate.init(iso:))
            event = try c.decodeIfPresent(String.self, forKey: .event) ?? ""
        }
    }

    public struct Result: Decodable, Sendable, Hashable {
        public let summary: String
        public let current: String
        public let timeline: [Event]
        public let nextSteps: [String]
        public let attention: [String]

        enum CodingKeys: String, CodingKey { case summary, current, timeline, nextSteps, attention }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            summary = try c.decodeIfPresent(String.self, forKey: .summary) ?? ""
            current = try c.decodeIfPresent(String.self, forKey: .current) ?? ""
            timeline = (try? c.decodeIfPresent([Event].self, forKey: .timeline)) ?? []
            nextSteps = (try? c.decodeIfPresent([String].self, forKey: .nextSteps)) ?? []
            attention = (try? c.decodeIfPresent([String].self, forKey: .attention)) ?? []
        }
    }

    public let result: Result
    public let notes: [String]

    enum CodingKeys: String, CodingKey { case result, notes }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        result = try c.decode(Result.self, forKey: .result)
        notes = (try? c.decodeIfPresent([String].self, forKey: .notes)) ?? []
    }
}

// MARK: - Consumo (administradores)

/// `GET /captain/usage` (administradores): respostas por funcionalidade no mês.
public struct CaptainUsage: Decodable, Sendable {
    public let month: String
    public let byFeature: [String: Int]
    public let failed: Int

    enum CodingKeys: String, CodingKey { case month, byFeature, failed }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        month = try c.decodeIfPresent(String.self, forKey: .month) ?? ""
        byFeature = (try? c.decodeIfPresent([String: Int].self, forKey: .byFeature)) ?? [:]
        failed = try c.decodeIfPresent(Int.self, forKey: .failed) ?? 0
    }

    public var total: Int { byFeature.values.reduce(0, +) }
}
