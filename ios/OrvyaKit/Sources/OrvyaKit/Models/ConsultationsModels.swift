import Foundation

// Modelos do módulo Atendimentos (`backend/app/Modules/Consultations`, `frontend/apps/web/src/modules/consultations/types.ts`).

public struct ConsultationPermissions: Decodable, Sendable, Hashable {
    public let canEdit: Bool
    public let canDelete: Bool

    public init(canEdit: Bool, canDelete: Bool) {
        self.canEdit = canEdit
        self.canDelete = canDelete
    }

    enum CodingKeys: String, CodingKey { case canEdit, canDelete }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        canEdit = c.cgBool(.canEdit)
        canDelete = c.cgBool(.canDelete)
    }

    public static let none = ConsultationPermissions(canEdit: false, canDelete: false)
}

/// Cliente ou processo vinculado (`{id, name}` / `{id, title, type}`).
public struct ConsultationClientRef: Decodable, Sendable, Hashable, Identifiable {
    public let id: String
    public let name: String
}

public struct ConsultationMatterRef: Decodable, Sendable, Hashable, Identifiable {
    public let id: String
    public let title: String
    public let type: String?

    enum CodingKeys: String, CodingKey { case id, title, type }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = c.cgLenient(String.self, .title) ?? ""
        type = c.cgLenient(String.self, .type)
    }
}

/// Item da lista (`GET /consultations`) e campos comuns do detalhe.
public struct Consultation: Decodable, Sendable, Identifiable, Hashable {
    public let id: String
    public let subject: String
    public let status: String
    public let clientIds: [String]
    public let clients: [ConsultationClientRef]
    public let matterId: String?
    public let matter: ConsultationMatterRef?
    public let responsibleId: String?
    public let responsibleName: String?
    public let createdById: String?
    public let createdByName: String?
    public let lastNoteAt: Date?
    public let notesCount: Int?
    public let closedAt: Date?
    public let createdAt: Date?
    public let permissions: ConsultationPermissions
    /// Só no detalhe (`GET /consultations/{id}` e respostas das mutações), em ordem decrescente.
    public let notes: [ConsultationNote]

    public var isActive: Bool { status == "ACTIVE" }
    public var statusLabel: String { isActive ? "Ativo" : "Encerrado" }
    public var clientNames: String { clients.map(\.name).joined(separator: ", ") }

    enum CodingKeys: String, CodingKey {
        case id, subject, status, clientIds, clients, matterId, matter, responsibleId, responsibleName, createdById, createdByName
        case lastNoteAt, notesCount, closedAt, createdAt, permissions, notes
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        subject = c.cgLenient(String.self, .subject) ?? ""
        status = c.cgLenient(String.self, .status) ?? "ACTIVE"
        clientIds = c.cgList(String.self, .clientIds)
        clients = c.cgList(ConsultationClientRef.self, .clients)
        matter = c.cgLenient(ConsultationMatterRef.self, .matter)
        matterId = c.cgLenient(String.self, .matterId) ?? matter?.id
        responsibleId = c.cgLenient(String.self, .responsibleId)
        responsibleName = c.cgLenient(String.self, .responsibleName)
        createdById = c.cgLenient(String.self, .createdById)
        createdByName = c.cgLenient(String.self, .createdByName)
        lastNoteAt = c.cgLenient(Date.self, .lastNoteAt)
        notesCount = c.cgInt(.notesCount)
        closedAt = c.cgLenient(Date.self, .closedAt)
        createdAt = c.cgLenient(Date.self, .createdAt)
        permissions = c.cgLenient(ConsultationPermissions.self, .permissions) ?? .none
        notes = c.cgList(ConsultationNote.self, .notes)
    }
}

/// Registro do atendimento (texto rico em HTML sanitizado no servidor).
public struct ConsultationNote: Decodable, Sendable, Identifiable, Hashable {
    public let id: String
    public let contentHtml: String
    public let occurredAt: Date?
    public let authorId: String?
    public let authorName: String?
    public let permissions: ConsultationPermissions

    enum CodingKeys: String, CodingKey { case id, contentHtml, occurredAt, authorId, authorName, permissions }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        contentHtml = c.cgLenient(String.self, .contentHtml) ?? ""
        occurredAt = c.cgLenient(Date.self, .occurredAt)
        authorId = c.cgLenient(String.self, .authorId)
        authorName = c.cgLenient(String.self, .authorName)
        permissions = c.cgLenient(ConsultationPermissions.self, .permissions) ?? .none
    }

    /// Texto puro do registro (para busca, prévia e edição como texto).
    public var plainText: String { ConsultationHTML.plainText(contentHtml) }
}

public struct ConsultationsPage: Decodable, Sendable {
    public let items: [Consultation]
    public let nextCursor: String?
    public let total: Int?
    public let grandTotal: Int?

    public var page: Page<Consultation> { Page(items: items, nextCursor: nextCursor, total: total) }
}

/// Filtros da lista (`Consultations/Schemas::listQuery`).
public struct ConsultationFilters: Sendable, Hashable {
    public enum Status: String, Sendable, CaseIterable { case active = "ACTIVE", closed = "CLOSED", all = "ALL" }

    public var q = ""
    public var status: Status = .active
    public var clientId: String?
    public var matterId: String?
    public var from: LocalDate?
    public var to: LocalDate?

    public init() {}

    public var isFiltering: Bool { status != .active || !q.trimmingCharacters(in: .whitespaces).isEmpty || clientId != nil || matterId != nil || from != nil || to != nil }

    public var query: Query {
        var query = Query()
        query.add("q", q.trimmingCharacters(in: .whitespaces))
        query.add("status", status.rawValue)
        query.add("clientId", clientId)
        query.add("matterId", matterId)
        query.add("from", from)
        query.add("to", to)
        return query
    }
}

/// Corpo de criação/edição (`Consultations/Schemas::create|update`).
public struct ConsultationInput: Encodable, Sendable, Hashable {
    public var clientIds: [String]
    public var subject: String
    public var matterId: String?
    public var responsibleId: String?
    /// Primeiro registro (HTML), só na criação.
    public var noteHtml: String?

    public init(clientIds: [String], subject: String, matterId: String? = nil, responsibleId: String? = nil, noteHtml: String? = nil) {
        self.clientIds = clientIds
        self.subject = subject
        self.matterId = matterId
        self.responsibleId = responsibleId
        self.noteHtml = noteHtml
    }

    enum CodingKeys: String, CodingKey { case clientIds, subject, matterId, responsibleId, noteHtml }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(clientIds, forKey: .clientIds)
        try c.encode(subject.trimmingCharacters(in: .whitespacesAndNewlines), forKey: .subject)
        try c.cgEncodeOrNull(matterId, .matterId)
        if let responsibleId { try c.encode(responsibleId, forKey: .responsibleId) }
        if let noteHtml { try c.encode(noteHtml, forKey: .noteHtml) }
    }
}

/// Pré-preenchimento de `POST /consultations/{id}/convert` (não cria nada).
public struct ConsultationConversion: Decodable, Sendable, Hashable {
    public let type: String
    public let title: String
    public let fromConsultationId: String
    public let responsibleId: String?
    public let clients: [ConsultationClientRef]
    public let notes: String?
}

/// Processo criado a partir de clientes (atendimento convertido ou "Adicionar processo" do contato): `POST /matters`.
public struct ConsultationMatterDraft: Encodable, Sendable, Hashable {
    public struct Party: Encodable, Sendable, Hashable {
        public var contactId: String
        public var roleId: String?
        public var roleName: String?
        public var isClient = true
        public var isMainClient = false

        public init(contactId: String, roleId: String? = nil, roleName: String? = nil, isMainClient: Bool = false) {
            self.contactId = contactId
            self.roleId = roleId
            self.roleName = roleName
            self.isMainClient = isMainClient
        }
    }

    public var type = "LAWSUIT"
    public var parties: [Party] = []
    public var cnjNumber: String?
    public var responsibleId: String?
    public var visibility = "PUBLIC"
    public var notes: String?
    public var fromConsultationId: String?

    public init() {}

    enum CodingKeys: String, CodingKey { case type, parties, cnjNumber, responsibleId, visibility, notes, fromConsultationId }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(type, forKey: .type)
        try c.encode(parties, forKey: .parties)
        try c.cgEncodeOrNull(cnjNumber.map { $0.filter(\.isNumber) }?.nilIfBlank, .cnjNumber)
        try c.cgEncodeOrNull(responsibleId, .responsibleId)
        try c.encode(visibility, forKey: .visibility)
        try c.cgEncodeOrNull(notes?.nilIfBlank, .notes)
        try c.cgEncodeOrNull(fromConsultationId, .fromConsultationId)
    }
}

/// Referência mínima do registro criado (`{ id, ... }`).
public struct ConsultationCreatedRef: Decodable, Sendable, Hashable {
    public let id: String
}

/// HTML dos registros: texto puro seguro e montagem de HTML a partir de texto digitado no app.
public enum ConsultationHTML {
    /// Converte o HTML sanitizado do servidor em texto puro (quebras de bloco viram linhas; entidades decodificadas).
    public static func plainText(_ html: String) -> String {
        var s = html
        for tag in ["</p>", "</div>", "</li>", "</h1>", "</h2>", "</h3>", "</h4>", "</blockquote>", "</tr>"] {
            s = s.replacingOccurrences(of: tag, with: "\n", options: .caseInsensitive)
        }
        s = s.replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: "<li[^>]*>", with: "• ", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        s = decodeEntities(s)
        let lines = s.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        var out: [String] = []
        for line in lines {
            if line.isEmpty, out.last?.isEmpty ?? true { continue }
            out.append(line)
        }
        while out.last?.isEmpty == true { out.removeLast() }
        return out.joined(separator: "\n")
    }

    /// Texto digitado → HTML com um parágrafo por linha (o servidor sanitiza de novo).
    public static func html(fromPlainText text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: "\n")
            .map { line in
                let escaped = escape(line)
                return escaped.isEmpty ? "<p><br></p>" : "<p>\(escaped)</p>"
            }
            .joined()
    }

    public static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    /// O registro tem formatação além de parágrafos (negrito, listas, links…), que a edição em texto simples perderia.
    public static func hasRichFormatting(_ html: String) -> Bool {
        let stripped = html.replacingOccurrences(of: "</?p>|<br\\s*/?>", with: "", options: [.regularExpression, .caseInsensitive])
        return stripped.range(of: "<[a-zA-Z]", options: .regularExpression) != nil
    }

    public static func decodeEntities(_ s: String) -> String {
        var out = s
        let named: [String: String] = ["&nbsp;": " ", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&apos;": "'"]
        for (k, v) in named { out = out.replacingOccurrences(of: k, with: v) }
        // Numéricas (&#233; / &#xE9;).
        while let r = out.range(of: "&#(x[0-9a-fA-F]+|[0-9]+);", options: .regularExpression) {
            let body = out[r].dropFirst(2).dropLast()
            let code: UInt32? = body.hasPrefix("x") || body.hasPrefix("X") ? UInt32(body.dropFirst(), radix: 16) : UInt32(body)
            let replacement = code.flatMap(Unicode.Scalar.init).map { String(Character($0)) } ?? ""
            out.replaceSubrange(r, with: replacement)
        }
        return out.replacingOccurrences(of: "&amp;", with: "&")
    }
}
