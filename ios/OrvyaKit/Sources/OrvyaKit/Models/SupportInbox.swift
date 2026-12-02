import Foundation

// Super Admin › Atendimento: o suporte do Orvya pelo WhatsApp da plataforma (`/superadmin/support/...`). Não confundir
// com o módulo Atendimentos dos escritórios. Os tipos seguem `modules/superadmin/pages/support/types.ts` do web; a
// leitura é tolerante (campos ausentes viram o padrão) porque a API do painel muda sem versão.

private extension KeyedDecodingContainer {
    func sx<T: Decodable>(_ type: T.Type, _ key: Key) -> T? { (try? decodeIfPresent(type, forKey: key)) ?? nil }
    func sx<T: Decodable>(_ type: T.Type, _ key: Key, default value: T) -> T { sx(type, key) ?? value }
}

/// Contadores do Atendimento (o item do menu mostra `attention`).
public struct SupportCounts: Decodable, Sendable, Equatable {
    public let waiting: Int
    public let mine: Int
    public let unread: Int
    public let attention: Int

    public init(waiting: Int = 0, mine: Int = 0, unread: Int = 0, attention: Int = 0) {
        self.waiting = waiting
        self.mine = mine
        self.unread = unread
        self.attention = attention
    }

    enum K: String, CodingKey { case waiting, mine, unread, attention }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        waiting = c.sx(Int.self, .waiting, default: 0)
        mine = c.sx(Int.self, .mine, default: 0)
        unread = c.sx(Int.self, .unread, default: 0)
        attention = c.sx(Int.self, .attention, default: 0)
    }
}

public struct SupportPerson: Decodable, Sendable, Equatable, Hashable {
    public let id: String
    public let name: String
}

/// Linha da lista de conversas.
public struct SupportConversationRow: Decodable, Sendable, Equatable, Identifiable, Hashable {
    public let id: String
    public let channel: String
    public let title: String
    public let phone: String?
    public let username: String?
    public let email: String?
    public let preview: String?
    /// `IN` (a pessoa escreveu por último) ou `OUT`.
    public let direction: String?
    public let lastMessageAt: Date?
    public var unread: Int
    /// `AI` (automático) ou `HUMAN` (com a equipe).
    public let mode: String
    public let waiting: Bool
    public let assignee: SupportPerson?
    public let windowOpen: Bool
    public let tenants: [String]
    public let portal: [String]
    public let rating: Int?
    public let closed: Bool
    public let hasInbound: Bool

    enum K: String, CodingKey {
        case id, channel, title, phone, username, email, preview, direction, lastMessageAt, unread, mode, waiting, assignee, windowOpen
        case tenants, portal, rating, closed, hasInbound
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        id = try c.decode(String.self, forKey: .id)
        channel = c.sx(String.self, .channel, default: "WHATSAPP")
        title = c.sx(String.self, .title, default: "Contato")
        phone = c.sx(String.self, .phone)
        username = c.sx(String.self, .username)
        email = c.sx(String.self, .email)
        preview = c.sx(String.self, .preview)
        direction = c.sx(String.self, .direction)
        lastMessageAt = c.sx(Date.self, .lastMessageAt)
        unread = c.sx(Int.self, .unread, default: 0)
        mode = c.sx(String.self, .mode, default: "HUMAN")
        waiting = c.sx(Bool.self, .waiting, default: false)
        assignee = c.sx(SupportPerson.self, .assignee)
        windowOpen = c.sx(Bool.self, .windowOpen, default: false)
        tenants = c.sx([String].self, .tenants, default: [])
        portal = c.sx([String].self, .portal, default: [])
        rating = c.sx(Int.self, .rating)
        closed = c.sx(Bool.self, .closed, default: false)
        hasInbound = c.sx(Bool.self, .hasInbound, default: false)
    }

    /// Selo de quem atende, como na lista do web (`modeBadge`).
    public func modeLabel(me userId: String?) -> String {
        if mode == "AI" { return "Automático" }
        guard let assignee else { return "Aguardando a equipe" }
        return assignee.id == userId ? "Com você" : "Equipe: \(assignee.name)"
    }

    /// Primeiro nome para as respostas rápidas ({nome}): nunca o número, o nome de usuário nem o e-mail.
    public var firstName: String? { SupportText.firstName(title) }
}

/// Regra de arquivo do canal (rótulo, tamanho máximo e formatos aceitos, separados por vírgula).
public struct SupportMediaRule: Decodable, Sendable, Equatable, Hashable {
    public let label: String
    public let maxMb: Double
    public let accept: String

    /// Extensões aceitas (".jpg") e tipos MIME ("image/jpeg").
    public var accepted: [String] { accept.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() } }

    public func accepts(fileName: String, mimeType: String?) -> Bool {
        let ext = "." + (fileName as NSString).pathExtension.lowercased()
        let mime = mimeType?.lowercased()
        return accepted.contains { $0 == ext || $0 == mime }
    }
}

/// O que o canal da conversa aceita: janela de atendimento, modelos, botões, arquivos e o tamanho do texto.
public struct SupportCapabilities: Decodable, Sendable, Equatable, Hashable {
    public let windowHours: Int?
    public let templates: Bool
    public let buttons: Bool
    /// `image`, `video`, `audio` e `document`.
    public let media: [String: SupportMediaRule]
    public let maxText: Int

    public init(windowHours: Int? = 24, templates: Bool = true, buttons: Bool = false, media: [String: SupportMediaRule] = [:], maxText: Int = 4096) {
        self.windowHours = windowHours
        self.templates = templates
        self.buttons = buttons
        self.media = media
        self.maxText = maxText
    }

    enum K: String, CodingKey { case windowHours, templates, buttons, media, maxText }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        windowHours = c.sx(Int.self, .windowHours)
        templates = c.sx(Bool.self, .templates, default: true)
        buttons = c.sx(Bool.self, .buttons, default: false)
        media = c.sx([String: SupportMediaRule].self, .media, default: [:])
        maxText = c.sx(Int.self, .maxText, default: 4096)
    }

    /// Tipo do arquivo pela extensão ou pelo formato, como o servidor confere (ele confere de novo pelo conteúdo).
    public func mediaType(fileName: String, mimeType: String?) -> String? {
        ["image", "video", "audio", "document"].first { media[$0]?.accepts(fileName: fileName, mimeType: mimeType) == true }
    }
}

/// Cabeçalho da conversa aberta: a linha da lista e o contato, o usuário, a janela e o canal.
public struct SupportConversationDetail: Decodable, Sendable, Equatable {
    public struct Contact: Decodable, Sendable, Equatable {
        public let id: String
        public let name: String?
        public let saved: String?
        public let profileName: String?
        public let number: String?
        public let phone: String?
        public let username: String?
        public let email: String?
    }

    public struct UserTenant: Decodable, Sendable, Equatable, Identifiable {
        public let id: String
        public let name: String?
        public let status: String?
        public let isAdmin: Bool?
        public let portal: Bool?
    }

    public struct User: Decodable, Sendable, Equatable {
        public let id: String
        public let name: String
        public let email: String
        public let active: Bool?
        public let phoneVerified: Bool?
        public let link: String?
        public let tenants: [UserTenant]?
    }

    public let row: SupportConversationRow
    public let contact: Contact?
    public let user: User?
    public let windowEndsAt: Date?
    public let handoffReason: String?
    public let openedAt: Date?
    public let closedAt: Date?
    public let awaitingRating: Bool
    public let ratingComment: String?
    public let channelReady: Bool
    public let channelReason: String?
    /// Motivo de a resposta livre estar bloqueada (janela de 24 h fechada, canal desligado): só sai modelo.
    public let replyBlocked: String?
    public let capabilities: SupportCapabilities

    public var id: String { row.id }

    enum K: String, CodingKey {
        case contact, user, windowEndsAt, handoffReason, openedAt, closedAt, awaitingRating, ratingComment, channelReady, channelReason
        case replyBlocked, capabilities
    }

    public init(from decoder: Decoder) throws {
        row = try SupportConversationRow(from: decoder)
        let c = try decoder.container(keyedBy: K.self)
        contact = c.sx(Contact.self, .contact)
        user = c.sx(User.self, .user)
        windowEndsAt = c.sx(Date.self, .windowEndsAt)
        handoffReason = c.sx(String.self, .handoffReason)
        openedAt = c.sx(Date.self, .openedAt)
        closedAt = c.sx(Date.self, .closedAt)
        awaitingRating = c.sx(Bool.self, .awaitingRating, default: false)
        ratingComment = c.sx(String.self, .ratingComment)
        channelReady = c.sx(Bool.self, .channelReady, default: true)
        channelReason = c.sx(String.self, .channelReason)
        replyBlocked = c.sx(String.self, .replyBlocked)
        capabilities = c.sx(SupportCapabilities.self, .capabilities) ?? SupportCapabilities()
    }

    /// A equipe pode escrever livremente (texto, emoji, arquivo, áudio).
    public var canReplyFreely: Bool { channelReady && replyBlocked == nil }
}

/// Arquivo ou localização de uma mensagem. `url` é a rota da API (`/superadmin/support/conversations/{id}/files/{item}`).
public struct SupportItemMedia: Decodable, Sendable, Equatable, Hashable {
    /// `image`, `video`, `audio`, `document`, `sticker` ou `location`.
    public let type: String
    public let mime: String?
    public let name: String?
    public let size: Double?
    public let voice: Bool
    public let url: String?
    public let error: String?

    enum K: String, CodingKey { case type, mime, name, size, voice, url, error }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        type = c.sx(String.self, .type, default: "document")
        mime = c.sx(String.self, .mime)
        name = c.sx(String.self, .name)
        size = c.sx(Double.self, .size)
        voice = c.sx(Bool.self, .voice, default: false)
        url = c.sx(String.self, .url)
        error = c.sx(String.self, .error)
    }
}

/// Botão de uma mensagem (com botões, lista ou modelo).
public struct SupportButton: Decodable, Sendable, Equatable, Hashable {
    public let id: String?
    public let title: String
    /// Modelo: `url`, `phone`, `copy`, `reply` ou `other`.
    public let kind: String?
    public let url: String?
    public let phone: String?
    public let code: String?

    enum K: String, CodingKey { case id, title, text, kind, url, phone, code }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        id = c.sx(String.self, .id)
        title = c.sx(String.self, .title) ?? c.sx(String.self, .text) ?? ""
        kind = c.sx(String.self, .kind)
        url = c.sx(String.self, .url)
        phone = c.sx(String.self, .phone)
        code = c.sx(String.self, .code)
    }
}

/// Parte interativa: na recebida, o botão tocado (`id`, `title`); na enviada, os botões, a lista, o cabeçalho e o rodapé.
public struct SupportInteractive: Decodable, Sendable, Equatable, Hashable {
    public struct Row: Decodable, Sendable, Equatable, Hashable {
        public let id: String?
        public let title: String
        public let description: String?
    }

    public let id: String?
    public let title: String?
    public let type: String?
    public let buttons: [SupportButton]
    public let button: String?
    public let rows: [Row]
    public let media: String?
    public let footer: String?

    enum K: String, CodingKey { case id, title, type, buttons, button, rows, media, footer }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        id = c.sx(String.self, .id)
        title = c.sx(String.self, .title)
        type = c.sx(String.self, .type)
        buttons = c.sx([SupportButton].self, .buttons, default: [])
        button = c.sx(String.self, .button)
        rows = c.sx([Row].self, .rows, default: [])
        media = c.sx(String.self, .media)
        footer = c.sx(String.self, .footer)
    }
}

/// Item da linha do tempo: mensagem recebida (`in`), enviada (`out`) ou evento (`event`: assumiu, devolveu, encerrou…).
public struct SupportItem: Decodable, Sendable, Equatable, Identifiable, Hashable {
    public enum Kind: String, Sendable { case incoming = "in", outgoing = "out", event }

    public struct Unsupported: Decodable, Sendable, Equatable, Hashable {
        public let label: String
        public let text: String
    }

    public let key: String
    public let kind: Kind
    public let at: Date
    /// Número da mensagem em texto (bigint); "0" nos eventos.
    public let seq: String
    public let messageId: String?
    public let type: String?
    public let typeLabel: String?
    public let text: String?
    public let media: SupportItemMedia?
    public let interactive: SupportInteractive?
    public let unsupported: Unsupported?
    public let intent: String?
    /// Enviada: `TEAM`, `AI` (mensagens antigas) ou `SYSTEM`.
    public let author: String?
    /// Enviada: o nome de quem respondeu, "Resposta automática" ou "Pedido de nota".
    public let label: String?
    public let template: String?
    /// Enviada: `queued`, `accepted`, `sent`, `delivered`, `read` ou `failed`.
    public let status: String?
    public let statusLabel: String?
    public let error: String?
    public let action: String?

    public var id: String { key }

    enum K: String, CodingKey {
        case key, kind, at, seq, id, type, typeLabel, text, media, interactive, unsupported, intent, author, label, template, status
        case statusLabel, error, action
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        key = try c.decode(String.self, forKey: .key)
        kind = Kind(rawValue: c.sx(String.self, .kind, default: "event")) ?? .event
        at = try c.decode(Date.self, forKey: .at)
        seq = c.sx(String.self, .seq) ?? c.sx(Int.self, .seq).map(String.init) ?? "0"
        messageId = c.sx(String.self, .id)
        type = c.sx(String.self, .type)
        typeLabel = c.sx(String.self, .typeLabel)
        text = c.sx(String.self, .text)
        media = c.sx(SupportItemMedia.self, .media)
        interactive = c.sx(SupportInteractive.self, .interactive)
        unsupported = c.sx(Unsupported.self, .unsupported)
        intent = c.sx(String.self, .intent)
        author = c.sx(String.self, .author)
        label = c.sx(String.self, .label)
        template = c.sx(String.self, .template)
        status = c.sx(String.self, .status)
        statusLabel = c.sx(String.self, .statusLabel)
        error = c.sx(String.self, .error)
        action = c.sx(String.self, .action)
    }

    var order: Int {
        switch kind {
        case .incoming: 0
        case .outgoing: 1
        case .event: 2
        }
    }
}

/// Conversa aberta: cabeçalho, contadores e itens. `since` volta na próxima atualização (com `after`).
public struct SupportThread: Decodable, Sendable, Equatable {
    public var conversation: SupportConversationDetail
    public var counts: SupportCounts
    public var items: [SupportItem]
    public var hasMore: Bool
    public var since: String?
    public var updates: [SupportItem]?

    enum K: String, CodingKey { case conversation, counts, items, hasMore, since, updates }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        conversation = try c.decode(SupportConversationDetail.self, forKey: .conversation)
        counts = c.sx(SupportCounts.self, .counts) ?? SupportCounts()
        items = c.sx([SupportItem].self, .items, default: [])
        hasMore = c.sx(Bool.self, .hasMore, default: false)
        since = c.sx(String.self, .since)
        updates = c.sx([SupportItem].self, .updates)
    }

    public enum MergeMode: Sendable { case full, after }

    /// `seq` é um número em texto (bigint): compara pelo tamanho e depois pelos dígitos.
    static func compareSeq(_ a: String, _ b: String) -> Int {
        if a.count != b.count { return a.count < b.count ? -1 : 1 }
        return a == b ? 0 : (a < b ? -1 : 1)
    }

    /// Mesma ordem do servidor: hora, depois recebida, enviada e evento no mesmo instante, depois o `seq`.
    static func ordered(_ a: SupportItem, _ b: SupportItem) -> Bool {
        if a.at != b.at { return a.at < b.at }
        if a.order != b.order { return a.order < b.order }
        return compareSeq(a.seq, b.seq) < 0
    }

    /// Última mensagem mostrada (o cursor `after` da atualização); eventos não têm `seq`.
    public var lastSeq: String? {
        var last: String?
        for i in items where i.kind != .event {
            if last == nil || Self.compareSeq(i.seq, last!) > 0 { last = i.seq }
        }
        return last
    }

    /// Primeira mensagem carregada (o cursor `before` das mensagens anteriores).
    public var firstSeq: String? { items.first { $0.kind != .event }?.seq }

    /// Junta o que chegou: itens novos pela chave, as mensagens que mudaram (`updates`) no lugar e o cabeçalho sempre o
    /// mais recente, como o `mergeThread` do web. `full` é a resposta com as últimas mensagens; `after`, só o que é novo.
    public func merged(with incoming: SupportThread, mode: MergeMode) -> SupportThread {
        var out = incoming
        out.updates = nil
        guard conversation.id == incoming.conversation.id else {
            out.items = incoming.items.sorted(by: Self.ordered)
            return out
        }
        var byKey: [String: SupportItem] = [:]
        for i in items { byKey[i.key] = i }
        for i in incoming.items { byKey[i.key] = i }
        for u in incoming.updates ?? [] where byKey[u.key] != nil { byKey[u.key] = u }
        let keys = Set(incoming.items.map(\.key))
        let keepsOlder = mode == .after || items.contains { !keys.contains($0.key) }
        out.hasMore = keepsOlder ? hasMore : incoming.hasMore
        out.items = byKey.values.sorted(by: Self.ordered)
        return out
    }

    /// Junta as mensagens anteriores (`before`) às já carregadas.
    public func prepending(_ older: SupportThread) -> SupportThread {
        var out = self
        let keys = Set(items.map(\.key))
        out.items = (older.items.filter { !keys.contains($0.key) } + items).sorted(by: Self.ordered)
        out.hasMore = older.hasMore
        return out
    }
}

public struct SupportQuickReply: Codable, Sendable, Equatable, Hashable, Identifiable {
    public let shortcut: String
    public let text: String
    public var id: String { shortcut }

    public init(shortcut: String, text: String) {
        self.shortcut = shortcut
        self.text = text
    }

    /// Texto com {nome} trocado pelo primeiro nome da pessoa.
    public func filled(firstName: String?) -> String {
        text.replacingOccurrences(of: "{nome}", with: firstName ?? "", options: .caseInsensitive)
            .replacingOccurrences(of: "  ", with: " ")
    }
}

/// Lista de conversas, com os contadores, as respostas rápidas e a situação do canal.
public struct SupportConversationList: Decodable, Sendable, Equatable {
    public struct Channel: Decodable, Sendable, Equatable {
        public let ready: Bool
        public let reason: String?
    }

    public let conversations: [SupportConversationRow]
    public let more: Bool
    public let counts: SupportCounts
    public let quickReplies: [SupportQuickReply]
    public let hours: String?
    public let channel: Channel

    enum K: String, CodingKey { case conversations, more, counts, quickReplies, hours, channel }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        conversations = c.sx([SupportConversationRow].self, .conversations, default: [])
        more = c.sx(Bool.self, .more, default: false)
        counts = c.sx(SupportCounts.self, .counts) ?? SupportCounts()
        quickReplies = c.sx([SupportQuickReply].self, .quickReplies, default: [])
        hours = c.sx(String.self, .hours)
        channel = c.sx(Channel.self, .channel) ?? Channel(ready: true, reason: nil)
    }
}

/// Agenda da Nova conversa: contatos salvos, usuários com celular e cadastros, e o número digitado.
public struct SupportAgenda: Decodable, Sendable, Equatable {
    public struct Contact: Decodable, Sendable, Equatable, Identifiable, Hashable {
        public let number: String?
        public let bsuid: String?
        public let phone: String?
        public let name: String
        public let detail: String
        public let source: String?
        public let conversationId: String?
        public var id: String { conversationId ?? number ?? bsuid ?? name }

        enum K: String, CodingKey { case number, bsuid, phone, name, detail, source, conversationId }
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: K.self)
            number = c.sx(String.self, .number)
            bsuid = c.sx(String.self, .bsuid)
            phone = c.sx(String.self, .phone)
            name = c.sx(String.self, .name, default: "Contato")
            detail = c.sx(String.self, .detail, default: "")
            source = c.sx(String.self, .source)
            conversationId = c.sx(String.self, .conversationId)
        }
    }

    public struct Typed: Decodable, Sendable, Equatable {
        public let number: String
        public let phone: String
    }

    public let contacts: [Contact]
    public let more: Bool
    public let typed: Typed?

    enum K: String, CodingKey { case contacts, more, typed }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        contacts = c.sx([Contact].self, .contacts, default: [])
        more = c.sx(Bool.self, .more, default: false)
        typed = c.sx(Typed.self, .typed)
    }
}

/// Modelo aprovado pela Meta que a equipe pode enviar (começa a conversa e retoma depois da janela de 24 h).
public struct SupportTemplate: Decodable, Sendable, Equatable, Identifiable, Hashable {
    public struct Field: Decodable, Sendable, Equatable, Hashable, Identifiable {
        /// `body.1`, `header.1`, `button.0`…
        public let key: String
        public let component: String
        public let label: String
        public let hint: String?
        public let value: String
        /// Informação do campo: a mesma em mais de um lugar aparece uma vez na tela.
        public let variable: String?
        /// `url` (final do link) ou `copy_code` (cupom do botão Copiar código).
        public let kind: String?
        public var id: String { key }

        enum K: String, CodingKey { case key, component, label, hint, value, variable, kind }
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: K.self)
            key = try c.decode(String.self, forKey: .key)
            component = c.sx(String.self, .component, default: "body")
            label = c.sx(String.self, .label, default: key)
            hint = c.sx(String.self, .hint)
            value = c.sx(String.self, .value, default: "")
            variable = c.sx(String.self, .variable)
            kind = c.sx(String.self, .kind)
        }
    }

    public struct PreviewButton: Decodable, Sendable, Equatable, Hashable {
        public let type: String?
        public let text: String
        public let url: String?
    }

    public struct Preview: Decodable, Sendable, Equatable, Hashable {
        public let header: String?
        public let media: String?
        public let body: String
        public let footer: String?
        public let buttons: [PreviewButton]

        enum K: String, CodingKey { case header, media, body, footer, buttons }
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: K.self)
            header = c.sx(String.self, .header)
            media = c.sx(String.self, .media)
            body = c.sx(String.self, .body, default: "")
            footer = c.sx(String.self, .footer)
            buttons = c.sx([PreviewButton].self, .buttons, default: [])
        }
    }

    public let id: String
    public let name: String
    public let language: String
    public let category: String
    public let categoryLabel: String
    public let preview: Preview
    public let fields: [Field]
    /// Motivo de o modelo não poder sair para esta pessoa (Marketing sem aceite, por exemplo).
    public let blocked: String?

    /// Primeiro campo com a mesma informação: é ele que aparece, e o valor vale para os outros.
    public func source(of field: Field) -> Field {
        guard let v = field.variable else { return field }
        return fields.first { $0.variable == v } ?? field
    }

    /// Campos mostrados na tela (sem as repetições da mesma informação).
    public var shownFields: [Field] { fields.filter { source(of: $0) == $0 } }

    /// Prévia com o que a equipe digitou no lugar de cada {{…}}; o campo vazio mostra o nome dele entre colchetes.
    public func filled(_ text: String?, component: String, values: [String: String]) -> String? {
        guard var out = text else { return nil }
        guard let regex = try? NSRegularExpression(pattern: #"\{\{\s*([A-Za-z0-9_]+)\s*\}\}"#) else { return out }
        let ns = out as NSString
        for m in regex.matches(in: out, range: NSRange(location: 0, length: ns.length)).reversed() {
            let name = ns.substring(with: m.range(at: 1))
            guard let field = fields.first(where: { $0.key == "\(component).\(name)" }) else { continue }
            let typed = (values[source(of: field).key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            out = (out as NSString).replacingCharacters(in: m.range, with: typed.isEmpty ? "[\(field.label)]" : typed)
        }
        return out
    }
}

/// Textos e datas do Atendimento, como o WhatsApp mostra (no fuso de São Paulo, como o web).
public enum SupportText {
    public static let timeZone = TimeZone(identifier: "America/Sao_Paulo") ?? .current

    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = timeZone
        c.locale = Locale(identifier: "pt_BR")
        return c
    }

    /// Primeiro nome: nunca o número, o nome de usuário nem o e-mail.
    public static func firstName(_ title: String) -> String? {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty || t.hasPrefix("+") || t.contains("@") || t == "Sem número" { return nil }
        return t.split(whereSeparator: \.isWhitespace).first.map(String.init)
    }

    /// "14:05".
    public static func time(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "pt_BR")
        f.timeZone = timeZone
        f.dateFormat = "HH:mm"
        return f.string(from: date)
    }

    /// Dia como o WhatsApp mostra: "Hoje", "Ontem", o dia da semana até 6 dias atrás e, antes disso, a data.
    public static func day(_ date: Date, now: Date = Date()) -> String {
        let cal = calendar
        let a = cal.startOfDay(for: date)
        let b = cal.startOfDay(for: now)
        let days = cal.dateComponents([.day], from: a, to: b).day ?? 99
        if days == 0 { return "Hoje" }
        if days == 1 { return "Ontem" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "pt_BR")
        f.timeZone = timeZone
        if days > 1 && days < 7 {
            f.dateFormat = "EEEE"
            let s = f.string(from: date)
            return s.prefix(1).uppercased() + s.dropFirst()
        }
        f.dateFormat = "dd/MM/yyyy"
        return f.string(from: date)
    }

    /// Hora para hoje; antes, "Ontem", o dia da semana ou a data (lista de conversas).
    public static func listWhen(_ date: Date?, now: Date = Date()) -> String {
        guard let date else { return "" }
        let d = day(date, now: now)
        return d == "Hoje" ? time(date) : d
    }

    public static func sameDay(_ a: Date, _ b: Date) -> Bool { calendar.isDate(a, inSameDayAs: b) }

    /// Iniciais do avatar; sem nome (só o número ou o usuário), nil (avatar genérico).
    public static func initials(_ title: String) -> String? {
        guard firstName(title) != nil else { return nil }
        let parts = title.split(whereSeparator: \.isWhitespace).filter { $0.first?.isLetter == true }
        let letters = [parts.first, parts.count > 1 ? parts.last : nil].compactMap { $0?.first }.map { String($0).uppercased() }
        return letters.isEmpty ? nil : letters.joined()
    }
}
