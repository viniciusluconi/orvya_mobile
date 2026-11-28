import Foundation

// Super Admin › Atendimento (`backend/app/Modules/Support`): conversas do WhatsApp da plataforma e do chat do site/app.

public struct SASupportCounts: Decodable, Sendable, Equatable {
    /// Com a equipe, sem ninguém atribuído.
    public let waiting: Int
    public let mine: Int
    public let unread: Int
    /// O que o item do menu mostra.
    public let attention: Int
}

/// Linha da lista de conversas (`SupportTimelineService::row`).
public struct SAConversation: Decodable, Sendable, Identifiable, Hashable {
    public let id: String
    /// WHATSAPP, SITE ou APP.
    public let channel: String
    public let assistant: Bool
    public let title: String
    public let phone: String?
    public let username: String?
    public let email: String?
    public let preview: String?
    public let direction: String?
    public let lastMessageAt: Date?
    public let unread: Int
    /// AI ou HUMAN.
    public let mode: String
    public let waiting: Bool
    public let assignee: PlatformRef?
    public let windowOpen: Bool
    public let verified: Bool
    public let tenants: [String]
    public let portal: [String]
    public let rating: Int?
    public let closed: Bool
    public let hasInbound: Bool

    enum CodingKeys: String, CodingKey {
        case id, channel, assistant, title, phone, username, email, preview, direction, lastMessageAt, unread, mode, waiting, assignee
        case windowOpen, verified, tenants, portal, rating, closed, hasInbound
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        channel = c.platformLoose(String.self, .channel) ?? "WHATSAPP"
        assistant = c.platformLoose(Bool.self, .assistant) ?? true
        title = c.platformLoose(String.self, .title) ?? "Contato"
        phone = c.platformLoose(String.self, .phone)
        username = c.platformLoose(String.self, .username)
        email = c.platformLoose(String.self, .email)
        preview = c.platformLoose(String.self, .preview)
        direction = c.platformLoose(String.self, .direction)
        lastMessageAt = c.platformLoose(PlatformInstant.self, .lastMessageAt)?.date
        unread = c.platformLoose(PlatformText.self, .unread)?.int ?? 0
        mode = c.platformLoose(String.self, .mode) ?? "AI"
        waiting = c.platformLoose(Bool.self, .waiting) ?? false
        assignee = c.platformLoose(PlatformRef.self, .assignee)
        windowOpen = c.platformLoose(Bool.self, .windowOpen) ?? true
        verified = c.platformLoose(Bool.self, .verified) ?? false
        tenants = c.platformLoose([String].self, .tenants) ?? []
        portal = c.platformLoose([String].self, .portal) ?? []
        rating = c.platformLoose(PlatformText.self, .rating)?.int
        closed = c.platformLoose(Bool.self, .closed) ?? false
        hasInbound = c.platformLoose(Bool.self, .hasInbound) ?? false
    }

    public var channelLabel: String { SALabels.supportChannel[channel] ?? channel }
    public var subtitle: String? { phone ?? email ?? username }
}

public struct SAQuickReply: Codable, Sendable, Hashable, Identifiable {
    public let shortcut: String
    public let text: String
    public var id: String { shortcut }

    public init(shortcut: String, text: String) {
        self.shortcut = shortcut
        self.text = text
    }
}

/// `GET superadmin/support/conversations`.
public struct SAConversationList: Decodable, Sendable {
    public struct Channel: Decodable, Sendable, Hashable {
        public let ready: Bool
        public let reason: String?
    }

    public let conversations: [SAConversation]
    public let more: Bool
    public let counts: SASupportCounts?
    public let quickReplies: [SAQuickReply]
    public let channel: Channel?

    enum CodingKeys: String, CodingKey { case conversations, more, counts, quickReplies, channel }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        conversations = try c.decode([SAConversation].self, forKey: .conversations)
        more = c.platformLoose(Bool.self, .more) ?? false
        counts = c.platformLoose(SASupportCounts.self, .counts)
        quickReplies = c.platformLoose([SAQuickReply].self, .quickReplies) ?? []
        channel = c.platformLoose(Channel.self, .channel)
    }
}

/// Cabeçalho da conversa aberta (`SupportTimelineService::detail`).
public struct SAConversationDetail: Decodable, Sendable {
    public struct Contact: Decodable, Sendable, Hashable {
        public let id: String
        public let name: String?
        public let nameSource: String?
        public let saved: String?
        public let profileName: String?
        public let number: String?
        public let phone: String?
        public let username: String?
        public let email: String?
    }

    public struct LinkedUser: Decodable, Sendable, Hashable {
        public struct Tenant: Decodable, Sendable, Hashable {
            public let id: String
            public let name: String?
            public let status: String?
            public let profile: String?
            public let isAdmin: Bool?
            public let portal: Bool?
        }

        public let id: String
        public let name: String
        public let email: String?
        public let active: Bool?
        public let phoneVerified: Bool?
        public let tenants: [Tenant]?
    }

    public let row: SAConversation
    public let contact: Contact?
    public let user: LinkedUser?
    public let windowEndsAt: Date?
    public let handoffReason: String?
    public let openedAt: Date?
    public let closedAt: Date?
    public let awaitingRating: Bool
    public let ratingComment: String?
    public let channelReady: Bool
    public let channelReason: String?
    /// Por que a conversa não aceita mensagem livre agora (janela fechada, canal desligado); nulo: aceita.
    public let replyBlocked: String?
    public let capabilities: JSONValue?

    enum CodingKeys: String, CodingKey {
        case contact, user, windowEndsAt, handoffReason, openedAt, closedAt, awaitingRating, ratingComment, channelReady, channelReason
        case replyBlocked, capabilities
    }

    public init(from decoder: Decoder) throws {
        row = try SAConversation(from: decoder)
        let c = try decoder.container(keyedBy: CodingKeys.self)
        contact = c.platformLoose(Contact.self, .contact)
        user = c.platformLoose(LinkedUser.self, .user)
        windowEndsAt = c.platformLoose(PlatformInstant.self, .windowEndsAt)?.date
        handoffReason = c.platformLoose(String.self, .handoffReason)
        openedAt = c.platformLoose(PlatformInstant.self, .openedAt)?.date
        closedAt = c.platformLoose(PlatformInstant.self, .closedAt)?.date
        awaitingRating = c.platformLoose(Bool.self, .awaitingRating) ?? false
        ratingComment = c.platformLoose(String.self, .ratingComment)
        channelReady = c.platformLoose(Bool.self, .channelReady) ?? false
        channelReason = c.platformLoose(String.self, .channelReason)
        replyBlocked = c.platformLoose(String.self, .replyBlocked)
        capabilities = c.platformLoose(JSONValue.self, .capabilities)
    }

    /// O canal aceita arquivos da equipe (capacidade `media` do canal; ausente vale sim no WhatsApp).
    public var acceptsFiles: Bool {
        if let media = capabilities?["media"] { return media.boolValue ?? (media.objectValue?.isEmpty == false || media.arrayValue?.isEmpty == false) }
        return row.channel == "WHATSAPP"
    }

    /// O canal tem modelos de mensagem (WhatsApp).
    public var hasTemplates: Bool {
        capabilities?["templates"]?.boolValue ?? (row.channel == "WHATSAPP")
    }
}

/// Item da linha do tempo: mensagem recebida (`in`), enviada (`out`) ou evento (`event`).
public struct SAThreadItem: Decodable, Sendable, Identifiable, Hashable {
    public struct Media: Decodable, Sendable, Hashable {
        public let type: String
        public let mime: String?
        public let name: String?
        public let size: Int?
        public let voice: Bool
        /// Caminho na API (`/superadmin/support/conversations/{id}/files/{item}`); nulo quando o arquivo não está disponível.
        public let url: String?
        public let error: String?

        enum CodingKeys: String, CodingKey { case type, mime, name, size, voice, url, error }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            type = c.platformLoose(String.self, .type) ?? "document"
            mime = c.platformLoose(String.self, .mime)
            name = c.platformLoose(String.self, .name)
            size = c.platformLoose(PlatformText.self, .size)?.int
            voice = c.platformLoose(Bool.self, .voice) ?? false
            url = c.platformLoose(String.self, .url)
            error = c.platformLoose(String.self, .error)
        }

        public var isLocation: Bool { type == "location" }
    }

    public struct Unsupported: Decodable, Sendable, Hashable {
        public let label: String
        public let text: String
    }

    public let key: String
    public let kind: String
    public let messageId: String?
    public let seq: String?
    public let at: Date?
    public let type: String?
    public let typeLabel: String?
    public let text: String?
    public let media: Media?
    public let author: String?
    public let label: String?
    public let template: String?
    public let status: String?
    public let statusLabel: String?
    public let error: String?
    public let action: String?
    public let intent: String?
    public let unsupported: Unsupported?

    enum CodingKeys: String, CodingKey {
        case key, kind, messageId = "id", seq, at, type, typeLabel, text, media, author, label, template, status, statusLabel, error, action
        case intent, unsupported
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = try c.decode(String.self, forKey: .key)
        kind = c.platformLoose(String.self, .kind) ?? "event"
        messageId = c.platformLoose(PlatformText.self, .messageId)?.value
        seq = c.platformLoose(PlatformText.self, .seq)?.value
        at = c.platformLoose(PlatformInstant.self, .at)?.date
        type = c.platformLoose(String.self, .type)
        typeLabel = c.platformLoose(String.self, .typeLabel)
        text = c.platformLoose(String.self, .text)
        media = c.platformLoose(Media.self, .media)
        author = c.platformLoose(String.self, .author)
        label = c.platformLoose(String.self, .label)
        template = c.platformLoose(String.self, .template)
        status = c.platformLoose(String.self, .status)
        statusLabel = c.platformLoose(String.self, .statusLabel)
        error = c.platformLoose(String.self, .error)
        action = c.platformLoose(String.self, .action)
        intent = c.platformLoose(String.self, .intent)
        unsupported = c.platformLoose(Unsupported.self, .unsupported)
    }

    public var id: String { key }
    public var isInbound: Bool { kind == "in" }
    public var isEvent: Bool { kind == "event" }
    public var seqNumber: Int64 { Int64(seq ?? "0") ?? 0 }
}

/// Conversa, contadores e itens (resposta de abrir, responder, assumir, devolver e encerrar).
public struct SAThread: Decodable, Sendable {
    public let conversation: SAConversationDetail
    public let counts: SASupportCounts?
    public let items: [SAThreadItem]
    public let hasMore: Bool
    public let updates: [SAThreadItem]
    /// Mandar na próxima atualização (`after` + `since`).
    public let since: String?

    enum CodingKeys: String, CodingKey { case conversation, counts, items, hasMore, updates, since }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        conversation = try c.decode(SAConversationDetail.self, forKey: .conversation)
        counts = c.platformLoose(SASupportCounts.self, .counts)
        items = (try? c.decode([SAThreadItem].self, forKey: .items)) ?? []
        hasMore = c.platformLoose(Bool.self, .hasMore) ?? false
        updates = c.platformLoose([SAThreadItem].self, .updates) ?? []
        since = c.platformLoose(String.self, .since)
    }

    /// Último `seq` de mensagem (para o `after`).
    public var lastSeq: String? {
        items.filter { !$0.isEvent }.max { $0.seqNumber < $1.seqNumber }?.seq
    }

    /// Junta itens novos e atualizados numa linha do tempo ordenada, sem repetir chaves.
    public static func merge(_ current: [SAThreadItem], adding new: [SAThreadItem], updates: [SAThreadItem] = []) -> [SAThreadItem] {
        var byKey: [String: SAThreadItem] = [:]
        var order: [String] = []
        for item in current + new + updates {
            if byKey[item.key] == nil { order.append(item.key) }
            byKey[item.key] = item
        }
        return order.compactMap { byKey[$0] }.sorted {
            let a = $0.at ?? .distantPast, b = $1.at ?? .distantPast
            if a != b { return a < b }
            return $0.seqNumber < $1.seqNumber
        }
    }
}

/// Modelo aprovado do WhatsApp, com os campos que a equipe preenche.
public struct SATemplate: Decodable, Sendable, Identifiable, Hashable {
    public struct Field: Decodable, Sendable, Hashable, Identifiable {
        public let key: String
        public let component: String?
        public let label: String?
        public let hint: String?
        public let variable: String?
        public let kind: String?
        public let value: String?
        public var id: String { key }
    }

    public let id: String
    public let name: String
    public let language: String?
    public let category: String?
    public let categoryLabel: String?
    public let preview: JSONValue?
    public let fields: [Field]
    /// Por que o modelo não pode ser enviado daqui (arquivo no cabeçalho, conversa sem número).
    public let blocked: String?

    public var previewBody: String? { preview?["body"]?.stringValue }
    public var previewHeader: String? { preview?["header"]?.stringValue }
}

public struct SATemplates: Decodable, Sendable {
    public let templates: [SATemplate]
}

/// Agenda da Nova conversa (contatos salvos, usuários com celular, cadastros).
public struct SAAgendaContact: Decodable, Sendable, Identifiable, Hashable {
    public let number: String?
    public let bsuid: String?
    public let phone: String?
    public let name: String
    public let detail: String?
    public let source: String?
    public let conversationId: String?

    public var id: String { number ?? bsuid ?? name }
}

public struct SAAgenda: Decodable, Sendable {
    public let contacts: [SAAgendaContact]
    public let more: Bool

    enum CodingKeys: String, CodingKey { case contacts, more }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // `contacts` vem como lista; um mapa (chaves do PHP) também é aceito.
        if let list = c.platformLoose([SAAgendaContact].self, .contacts) {
            contacts = list
        } else if let map = c.platformLoose([String: SAAgendaContact].self, .contacts) {
            contacts = Array(map.values)
        } else {
            contacts = []
        }
        more = c.platformLoose(Bool.self, .more) ?? false
    }
}

public struct SAQuickReplies: Decodable, Sendable {
    public let replies: [SAQuickReply]
}
