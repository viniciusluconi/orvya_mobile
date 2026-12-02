import Foundation

/// Super Admin › Atendimento (`/superadmin/support/...`): conversas do WhatsApp do Orvya. Ler pede `platform.read`;
/// responder, assumir, devolver, encerrar, salvar contato e enviar modelo pedem `platform.support.reply` (Super Admin e
/// Suporte, com a área Clientes).
public struct SupportInboxService: Sendable {
    public let client: APIClient

    public init(client: APIClient) { self.client = client }

    private static let base = "/superadmin/support"

    public func list(query: String? = nil, limit: Int = 40) async throws -> SupportConversationList {
        var q = Query()
        q.add("q", query?.trimmingCharacters(in: .whitespacesAndNewlines))
        q.add("limit", limit)
        return try await client.send(.get("\(Self.base)/conversations", query: q.items))
    }

    public func counts() async throws -> SupportCounts {
        try await client.send(.get("\(Self.base)/conversations/counts"))
    }

    /// Conversa aberta. Sem cursor, as últimas mensagens; `before`, as anteriores; `after` (com `since`), só o que é novo
    /// e o que mudou (✓✓, falha, arquivo que terminou de baixar).
    public func thread(id: String, before: String? = nil, after: String? = nil, since: String? = nil) async throws -> SupportThread {
        var q = Query()
        q.add("before", before)
        q.add("after", after)
        if after != nil { q.add("since", since) }
        return try await client.send(.get("\(Self.base)/conversations/\(id)", query: q.items))
    }

    public func send(id: String, text: String) async throws -> SupportThread {
        struct Body: Encodable { let text: String }
        return try await client.send(.post("\(Self.base)/conversations/\(id)/messages", Body(text: text)))
    }

    /// Arquivo da equipe (foto, vídeo, áudio ou documento), com legenda opcional (o áudio vai sem legenda).
    public func sendFile(id: String, data: Data, fileName: String, mimeType: String, caption: String? = nil) async throws -> SupportThread {
        var form = MultipartForm()
        form.addFile("file", data: data, fileName: fileName, mimeType: mimeType)
        if let caption = caption?.trimmingCharacters(in: .whitespacesAndNewlines), !caption.isEmpty { form.add("caption", caption) }
        return try await client.send(Endpoint(.post, "\(Self.base)/conversations/\(id)/files", body: .multipart(form)))
    }

    /// Arquivo de uma mensagem (`media.url` da linha do tempo).
    public func file(url: String, fallbackName: String = "arquivo") async throws -> DownloadedFile {
        try await client.download(.get(url), fallbackName: fallbackName)
    }

    public func templates(id: String) async throws -> [SupportTemplate] {
        struct R: Decodable { let templates: [SupportTemplate] }
        let r: R = try await client.send(.get("\(Self.base)/conversations/\(id)/templates"))
        return r.templates
    }

    public func sendTemplate(id: String, templateId: String, values: [String: String]) async throws -> SupportThread {
        struct Value: Encodable { let key: String; let value: String }
        struct Body: Encodable { let templateId: String; let values: [Value] }
        let list = values.keys.sorted().map { Value(key: $0, value: values[$0] ?? "") }
        return try await client.send(.post("\(Self.base)/conversations/\(id)/templates", Body(templateId: templateId, values: list)))
    }

    /// Assumir: o atendimento automático para nesta conversa.
    public func take(id: String) async throws -> SupportThread {
        try await client.send(.post("\(Self.base)/conversations/\(id)/take"))
    }

    /// Devolver para o atendimento automático.
    public func release(id: String) async throws -> SupportThread {
        try await client.send(.post("\(Self.base)/conversations/\(id)/release"))
    }

    /// Encerrar o atendimento (com a janela aberta, a pessoa recebe o pedido de nota de 1 a 5).
    public func close(id: String) async throws -> SupportThread {
        try await client.send(.post("\(Self.base)/conversations/\(id)/close"))
    }

    /// Salva o nome do contato (vazio volta ao nome do cadastro).
    public func saveContact(id: String, name: String?) async throws -> SupportThread {
        struct Body: Encodable { let name: String? }
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        return try await client.send(.put("\(Self.base)/conversations/\(id)/contact", Body(name: trimmed?.isEmpty == false ? trimmed : nil)))
    }

    /// "Digitando…" para a pessoa (no máximo a cada 20 s).
    public func typing(id: String) async throws {
        try await client.execute(.post("\(Self.base)/conversations/\(id)/typing"))
    }

    public func agenda(query: String? = nil, limit: Int = 40) async throws -> SupportAgenda {
        var q = Query()
        q.add("q", query?.trimmingCharacters(in: .whitespacesAndNewlines))
        q.add("limit", limit)
        return try await client.send(.get("\(Self.base)/contacts", query: q.items))
    }

    /// Abre a conversa com um número ou contato (a primeira mensagem é um modelo); com o nome, salva o contato.
    public func start(phone: String, name: String? = nil) async throws -> SupportThread {
        struct Body: Encodable { let phone: String; let name: String? }
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        return try await client.send(.post("\(Self.base)/conversations", Body(phone: phone, name: trimmed?.isEmpty == false ? trimmed : nil)))
    }

    public func quickReplies() async throws -> [SupportQuickReply] {
        struct R: Decodable { let replies: [SupportQuickReply] }
        let r: R = try await client.send(.get("\(Self.base)/quick-replies"))
        return r.replies
    }
}
