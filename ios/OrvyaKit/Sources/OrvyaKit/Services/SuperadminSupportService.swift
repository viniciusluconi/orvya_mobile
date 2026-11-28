import Foundation

/// Super Admin › Atendimento: conversas e resposta (`backend/app/Modules/Support/routes.php`, área CLIENTS).
public struct SuperadminSupportService: Sendable {
    public let client: APIClient

    public init(client: APIClient) { self.client = client }

    private func path(_ id: String, _ suffix: String = "") -> String {
        "/superadmin/support/conversations/\(PlatformPath.segment(id))\(suffix)"
    }

    public func conversations(search: String? = nil, limit: Int = 40) async throws -> SAConversationList {
        var q = Query()
        q.add("q", search?.nilIfBlank)
        q.add("limit", limit)
        return try await client.send(.get("/superadmin/support/conversations", query: q.items))
    }

    public func counts() async throws -> SASupportCounts {
        try await client.send(.get("/superadmin/support/conversations/counts"))
    }

    /// Abre a conversa; `before` traz as anteriores; `after` + `since`, só o que é novo ou mudou.
    public func thread(id: String, before: String? = nil, after: String? = nil, since: String? = nil) async throws -> SAThread {
        var q = Query()
        q.add("before", before)
        q.add("after", after)
        q.add("since", since)
        return try await client.send(.get(path(id), query: q.items))
    }

    public func send(conversationId: String, text: String) async throws -> SAThread {
        struct Body: Encodable { let text: String }
        return try await client.send(.post(path(conversationId, "/messages"), Body(text: text)))
    }

    /// Arquivo da equipe (multipart `file` e `caption`), quando o canal aceita mensagem livre.
    public func sendFile(conversationId: String, fileName: String, data: Data, mimeType: String, caption: String?) async throws -> SAThread {
        var form = MultipartForm()
        form.addFile("file", data: data, fileName: fileName, mimeType: mimeType)
        form.add("caption", caption?.nilIfBlank)
        return try await client.send(Endpoint(.post, path(conversationId, "/files"), body: .multipart(form)))
    }

    /// Arquivo de uma mensagem (`media.url`), para baixar.
    public func file(mediaPath: String, fallbackName: String = "arquivo") async throws -> DownloadedFile {
        let clean = mediaPath.hasPrefix("/api/v1") ? String(mediaPath.dropFirst(7)) : mediaPath
        return try await client.download(.get(clean, query: [URLQueryItem(name: "download", value: "1")]), fallbackName: fallbackName)
    }

    public func templates(conversationId: String) async throws -> [SATemplate] {
        let r: SATemplates = try await client.send(.get(path(conversationId, "/templates")))
        return r.templates
    }

    public func sendTemplate(conversationId: String, templateId: String, values: [String: String]) async throws -> SAThread {
        struct Value: Encodable { let key: String; let value: String }
        struct Body: Encodable { let templateId: String; let values: [Value] }
        let list = values.keys.sorted().map { Value(key: $0, value: values[$0] ?? "") }
        return try await client.send(.post(path(conversationId, "/templates"), Body(templateId: templateId, values: list)))
    }

    /// Assume a conversa (a IA para de responder).
    public func take(conversationId: String) async throws -> SAThread {
        try await client.send(.post(path(conversationId, "/take")))
    }

    /// Devolve ao assistente.
    public func release(conversationId: String) async throws -> SAThread {
        try await client.send(.post(path(conversationId, "/release")))
    }

    /// Encerra o atendimento (com a janela aberta, pede a nota de 1 a 5).
    public func close(conversationId: String) async throws -> SAThread {
        try await client.send(.post(path(conversationId, "/close")))
    }

    /// Salva o nome do contato (vazio volta ao nome do WhatsApp).
    public func saveContact(conversationId: String, name: String?) async throws -> SAThread {
        struct Body: Encodable { let name: String? }
        return try await client.send(.put(path(conversationId, "/contact"), Body(name: name?.nilIfBlank)))
    }

    /// "Digitando…" para a pessoa (no máximo a cada 20 s).
    public func typing(conversationId: String) async throws {
        try await client.execute(.post(path(conversationId, "/typing")))
    }

    /// Agenda da Nova conversa.
    public func contacts(search: String? = nil, limit: Int = 40) async throws -> SAAgenda {
        var q = Query()
        q.add("q", search?.nilIfBlank)
        q.add("limit", limit)
        return try await client.send(.get("/superadmin/support/contacts", query: q.items))
    }

    /// Abre a conversa com um número (a primeira mensagem é um modelo); com o nome, salva o contato.
    public func start(phone: String, name: String?) async throws -> SAThread {
        struct Body: Encodable { let phone: String; let name: String? }
        return try await client.send(.post("/superadmin/support/conversations", Body(phone: phone, name: name?.nilIfBlank)))
    }

    /// Exclusão a pedido do titular: contato, conversas, mensagens e arquivos.
    public func deleteContact(contactId: String, reason: String?) async throws {
        var q = Query()
        q.add("reason", reason?.nilIfBlank)
        try await client.execute(Endpoint(.delete, "/superadmin/support/contacts/\(PlatformPath.segment(contactId))", query: q.items))
    }

    public func quickReplies() async throws -> [SAQuickReply] {
        let r: SAQuickReplies = try await client.send(.get("/superadmin/support/quick-replies"))
        return r.replies
    }
}
