import Foundation

/// Análise com IA (`/ai-analyses`), configurações da IA do escritório e o saldo de créditos (somente leitura).
public struct AIAnalysisService: Sendable {
    public let client: APIClient

    public init(client: APIClient) { self.client = client }

    /// Opções da minuta (`DRAFT`) e da pesquisa (`CASE_LAW`).
    public struct Options: Encodable, Sendable, Hashable {
        public var type: String?
        public var instructions: String?
        public var documentIds: [String]?
        public var templateId: String?
        public var question: String?

        public init(type: String? = nil, instructions: String? = nil, documentIds: [String]? = nil, templateId: String? = nil, question: String? = nil) {
            self.type = type
            self.instructions = instructions
            self.documentIds = documentIds
            self.templateId = templateId
            self.question = question
        }

        enum CodingKeys: String, CodingKey { case type, instructions, documentIds, templateId, question }

        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encodeIfPresent(type, forKey: .type)
            try c.encodeIfPresent(instructions, forKey: .instructions)
            try c.encodeIfPresent(documentIds, forKey: .documentIds)
            // A minuta envia `templateId: null` quando não há modelo (como o web).
            if type != nil {
                if let templateId { try c.encode(templateId, forKey: .templateId) } else { try c.encodeNil(forKey: .templateId) }
            }
            try c.encodeIfPresent(question, forKey: .question)
        }
    }

    struct RequestBody: Encodable {
        let kind: AIKind
        let id: String
        let refresh: Bool
        let options: Options?
    }

    /// Pede a análise (ou recebe a em andamento / a pronta sem mudança). `refresh` pede outra e cobra de novo.
    public func request(kind: AIKind, subjectId: String, refresh: Bool = false, options: Options? = nil) async throws -> AIAnalysis {
        try await client.send(.post("/ai-analyses", RequestBody(kind: kind, id: subjectId, refresh: refresh, options: options)))
    }

    /// A mais recente do item e o motivo do bloqueio; consulte a cada 2 s enquanto estiver pendente.
    public func latest(kind: AIKind, subjectId: String) async throws -> AILatest {
        var q = Query()
        q.add("kind", kind.rawValue)
        q.add("id", subjectId)
        return try await client.send(.get("/ai-analyses/latest", query: q.items))
    }

    public func get(_ id: String) async throws -> AIAnalysis {
        try await client.send(.get("/ai-analyses/\(id)"))
    }

    struct FeedbackBody: Encodable {
        let value: String?

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            if let value { try c.encode(value, forKey: .value) } else { try c.encodeNil(forKey: .value) }
        }

        enum CodingKeys: String, CodingKey { case value }
    }

    /// Avaliação (`UP`, `DOWN` ou `nil` para retirar).
    public func feedback(_ id: String, value: String?) async throws -> AIAnalysis {
        try await client.send(.put("/ai-analyses/\(id)/feedback", FeedbackBody(value: value)))
    }

    struct ClientTextBody: Encodable {
        let text: String
        let publish: Bool
    }

    /// Explicação do andamento: grava o texto revisado e, com `publish`, publica no Portal do Cliente.
    public func saveClientText(_ id: String, text: String, publish: Bool) async throws -> AIAnalysis {
        try await client.send(.put("/ai-analyses/\(id)/client-text", ClientTextBody(text: text, publish: publish)))
    }

    /// Tira a explicação do Portal do Cliente.
    public func unpublish(_ id: String) async throws -> AIAnalysis {
        try await client.send(Endpoint(.delete, "/ai-analyses/\(id)/publication"))
    }

    /// Salva a minuta pronta como documento do processo.
    public func saveDraftDocument(_ id: String) async throws -> AIDraftSaved {
        try await client.send(.post("/ai-analyses/\(id)/document"))
    }

    public func officeSettings() async throws -> AIOfficeSettings {
        try await client.send(.get("/office/ai-analysis"))
    }

    /// Saldo e extrato de créditos (`{active:false}` sem a cobrança por créditos).
    public func credits() async throws -> AICreditsSummary {
        try await client.send(.get("/office/ai-credits"))
    }

    // MARK: - Itens para analisar

    struct CursorPage: Decodable {
        let items: [JSONValue]
        let nextCursor: String?
    }

    /// Documentos que a pessoa vê (`GET /documents`), para a leitura/revisão ou como base da minuta.
    public func documents(query: String?, matterId: String? = nil, limit: Int = 30) async throws -> [AISubjectItem] {
        var q = Query()
        q.add("q", query?.nilIfBlank)
        q.add("matterId", matterId)
        q.add("limit", limit)
        let page: CursorPage = try await client.send(.get("/documents", query: q.items))
        return page.items.compactMap { d in
            guard let id = d["id"]?.stringValue else { return nil }
            let kind = d["kind"]?.stringValue
            let file = d["fileName"]?.stringValue
            return AISubjectItem(id: id, kind: .document, title: d["description"]?.stringValue ?? file ?? "Documento",
                                 subtitle: d["matter"]?["title"]?.stringValue ?? file,
                                 readable: AISubjectItem.isReadable(kind: kind, fileName: file, mimeType: d["mimeType"]?.stringValue))
        }
    }

    /// Publicações recebidas (`GET /publications`), com o plano `publications` e o acesso do perfil.
    public func publications(query: String?, limit: Int = 30) async throws -> [AISubjectItem] {
        var q = Query()
        q.add("q", query?.nilIfBlank)
        q.add("limit", limit)
        let page: CursorPage = try await client.send(.get("/publications", query: q.items))
        return page.items.compactMap { p in
            guard let id = p["id"]?.stringValue else { return nil }
            let date = p["publishedAt"]?.stringValue.flatMap(OrvyaJSON.parseInstant).map { BR.date($0, timeZone: .saoPaulo) }
            let title = p["cnjNumber"]?.stringValue.map(BR.cnj) ?? p["source"]?.stringValue ?? "Publicação"
            let content = (p["content"]?.stringValue ?? "").prefix(120)
            return AISubjectItem(id: id, kind: .publication, title: [date, title].compactMap { $0 }.joined(separator: " · "),
                                 subtitle: content.isEmpty ? nil : String(content))
        }
    }

    /// Andamentos do processo (`GET /matters/{id}/movements`), para a explicação ao cliente.
    public func movements(matterId: String, query: String? = nil, limit: Int = 30) async throws -> [AISubjectItem] {
        var q = Query()
        q.add("q", query?.nilIfBlank)
        q.add("limit", limit)
        let page: CursorPage = try await client.send(.get("/matters/\(matterId)/movements", query: q.items))
        return page.items.compactMap { m in
            guard let id = m["id"]?.stringValue else { return nil }
            let when = m["occurredAt"]?.stringValue.flatMap(OrvyaJSON.parseInstant).map { BR.dateTime($0, timeZone: .saoPaulo) }
            let text = AIText.plain(m["description"]?.stringValue ?? m["title"]?.stringValue ?? m["contentHtml"]?.stringValue ?? "")
            return AISubjectItem(id: id, kind: .movement, title: when ?? "Andamento", subtitle: text.isEmpty ? nil : String(text.prefix(160)))
        }
    }

    public struct Template: Sendable, Hashable, Identifiable {
        public let id: String
        public let title: String
    }

    /// Modelos do escritório para a minuta (`GET /document-templates`).
    public func templates() async throws -> [Template] {
        let raw: JSONValue = try await client.send(.get("/document-templates"))
        let list = raw.arrayValue ?? raw["items"]?.arrayValue ?? []
        return list.compactMap { t in
            guard let id = t["id"]?.stringValue else { return nil }
            return Template(id: id, title: t["title"]?.stringValue ?? "Modelo")
        }
    }
}

public enum AIText {
    /// Texto simples a partir do HTML sanitizado do servidor (andamentos e minutas).
    public static func plain(_ html: String) -> String {
        var s = html
        for tag in ["</p>", "<br>", "<br/>", "<br />", "</li>", "</h1>", "</h2>", "</h3>", "</h4>", "</div>"] {
            s = s.replacingOccurrences(of: tag, with: "\n", options: .caseInsensitive)
        }
        s = s.replacingOccurrences(of: "<li>", with: "• ", options: .caseInsensitive)
        s = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        let entities = ["&nbsp;": " ", "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&ordm;": "º", "&ordf;": "ª", "&sect;": "§"]
        for (k, v) in entities { s = s.replacingOccurrences(of: k, with: v) }
        while s.contains("\n\n\n") { s = s.replacingOccurrences(of: "\n\n\n", with: "\n\n") }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
