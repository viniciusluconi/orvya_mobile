import Foundation

// Modelos do módulo Documentos (`backend/app/Modules/Documents`, `frontend/apps/web/src/modules/documents/types.ts`).

/// Documento do escritório (`DocumentItem` do web): arquivo, link ou documento padrão (HTML ou gerado de modelo).
public struct DocumentRecord: Decodable, Sendable, Identifiable, Hashable {
    public struct MatterLink: Decodable, Sendable, Hashable {
        public let id: String
        public let title: String
        public let type: String?
    }
    public struct ConsultationLink: Decodable, Sendable, Hashable {
        public let id: String
        public let subject: String
    }
    public struct ContactLink: Decodable, Sendable, Hashable {
        public let id: String
        public let name: String
    }
    public struct TemplateLink: Decodable, Sendable, Hashable {
        public let id: String
        public let title: String
    }

    public let id: String
    public let kind: String
    public let description: String
    public let url: String?
    public let fileName: String?
    public let mimeType: String?
    public let sizeBytes: Int?
    public let templateId: String?
    public let template: TemplateLink?
    /// Só em `GET /documents/{id}` e nas respostas das mutações.
    public let contentHtml: String?
    public let matterId: String?
    public let matter: MatterLink?
    public let consultationId: String?
    public let consultation: ConsultationLink?
    public let contactId: String?
    public let contact: ContactLink?
    public let responsibleId: String?
    public let createdById: String?
    public let shareWithClient: Bool
    public let canEdit: Bool
    public let createdAt: Date?
    public let updatedAt: Date?

    enum CodingKeys: String, CodingKey {
        case id, kind, description, url, fileName, mimeType, sizeBytes, templateId, template, contentHtml, matterId, matter
        case consultationId, consultation, contactId, contact, responsibleId, createdById, shareWithClient, canEdit, createdAt, updatedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        kind = c.cgLenient(String.self, .kind) ?? "FILE"
        description = c.cgLenient(String.self, .description) ?? ""
        url = c.cgLenient(String.self, .url)
        fileName = c.cgLenient(String.self, .fileName)
        mimeType = c.cgLenient(String.self, .mimeType)
        sizeBytes = c.cgInt(.sizeBytes)
        templateId = c.cgLenient(String.self, .templateId)
        template = c.cgLenient(TemplateLink.self, .template)
        contentHtml = c.cgLenient(String.self, .contentHtml)
        matterId = c.cgLenient(String.self, .matterId)
        matter = c.cgLenient(MatterLink.self, .matter)
        consultationId = c.cgLenient(String.self, .consultationId)
        consultation = c.cgLenient(ConsultationLink.self, .consultation)
        contactId = c.cgLenient(String.self, .contactId)
        contact = c.cgLenient(ContactLink.self, .contact)
        responsibleId = c.cgLenient(String.self, .responsibleId)
        createdById = c.cgLenient(String.self, .createdById)
        shareWithClient = c.cgBool(.shareWithClient)
        canEdit = c.cgBool(.canEdit)
        createdAt = c.cgLenient(Date.self, .createdAt)
        updatedAt = c.cgLenient(Date.self, .updatedAt)
    }

    public var isLink: Bool { kind == "LINK" }
    /// Documento padrão em HTML (sem arquivo): baixa como PDF/DOCX gerado na hora.
    public var isStandardHTML: Bool { kind == "STANDARD" && fileName == nil }
    public var isPDF: Bool { mimeType == "application/pdf" || (fileName?.lowercased().hasSuffix(".pdf") ?? false) }

    /// "Arquivo", "Link", "Documento padrão" (`DOCUMENT_KIND_LABEL`).
    public var kindLabel: String { DocumentLabels.kind(kind) }

    /// Linha de apoio da lista: arquivo e tamanho, link ou modelo.
    public var subtitle: String {
        switch kind {
        case "FILE":
            let size = sizeBytes.map { " · \(BR.fileSize($0))" } ?? ""
            return (fileName ?? "") + size
        case "LINK": return url ?? ""
        default: return template.map { "Modelo: \($0.title)" } ?? "Documento padrão"
        }
    }

    /// URL abrível de um documento LINK (o servidor aceita "www…" e grava com https://).
    public var linkURL: URL? {
        guard isLink, let raw = url?.trimmingCharacters(in: .whitespaces), !raw.isEmpty else { return nil }
        return URL(string: raw.contains("://") ? raw : "https://\(raw)")
    }
}

public enum DocumentLabels {
    public static let kinds: [(String, String)] = [("FILE", "Arquivo"), ("LINK", "Link"), ("STANDARD", "Documento padrão")]
    public static func kind(_ k: String) -> String { kinds.first { $0.0 == k }?.1 ?? k }
    public static let descriptionMax = 500
}

/// Ordenação da lista (`sort`; sem valor = criação, mais recentes primeiro).
public enum DocumentSort: String, Sendable, CaseIterable {
    case updatedDesc = "UPDATED_DESC", updatedAsc = "UPDATED_ASC"

    public var label: String {
        switch self {
        case .updatedDesc: "Última edição: mais recentes"
        case .updatedAsc: "Última edição: mais antigos"
        }
    }
}

/// Filtros da lista (`documentListQuery`).
public struct DocumentFilters: Sendable, Hashable {
    public enum Period: String, Sendable, CaseIterable { case created, updated }

    public var q = ""
    public var sort: DocumentSort = .updatedDesc
    public var kind = ""
    public var responsibleId = ""
    public var contactId: String?
    public var matterId: String?
    public var consultationId: String?
    public var period: Period = .updated
    public var from: LocalDate?
    public var to: LocalDate?

    public init() {}

    public var isFiltering: Bool {
        !q.trimmingCharacters(in: .whitespaces).isEmpty || !kind.isEmpty || !responsibleId.isEmpty || contactId != nil || matterId != nil
            || consultationId != nil || from != nil || to != nil
    }

    public var query: Query {
        var query = Query()
        query.add("q", q.trimmingCharacters(in: .whitespaces))
        query.add("sort", sort.rawValue)
        query.add("kind", kind)
        query.add("responsibleId", responsibleId)
        query.add("contactId", contactId)
        query.add("matterId", matterId)
        query.add("consultationId", consultationId)
        query.add("\(period.rawValue)From", from)
        query.add("\(period.rawValue)To", to)
        return query
    }
}

/// Vínculos de um documento (processo/caso **ou** atendimento, pessoa e responsável).
public struct DocumentLinks: Sendable, Hashable {
    public var matterId: String?
    public var consultationId: String?
    public var contactId: String?
    public var responsibleId: String?
    public var shareWithClient: Bool?

    public init(matterId: String? = nil, consultationId: String? = nil, contactId: String? = nil, responsibleId: String? = nil, shareWithClient: Bool? = nil) {
        self.matterId = matterId
        self.consultationId = consultationId
        self.contactId = contactId
        self.responsibleId = responsibleId
        self.shareWithClient = shareWithClient
    }
}

/// Corpo de `PUT /documents/{id}`: chave ausente mantém; `null` desvincula (processo, atendimento, pessoa).
public struct DocumentUpdate: Encodable, Sendable, Hashable {
    public var description: String?
    public var url: String?
    /// `nil` = não enviar; `.some(nil)` = desvincular.
    public var matterId: String??
    public var consultationId: String??
    public var contactId: String??
    public var responsibleId: String?
    public var contentHtml: String?
    public var shareWithClient: Bool?

    public init(description: String? = nil, url: String? = nil, matterId: String?? = nil, consultationId: String?? = nil, contactId: String?? = nil,
                responsibleId: String? = nil, contentHtml: String? = nil, shareWithClient: Bool? = nil) {
        self.description = description
        self.url = url
        self.matterId = matterId
        self.consultationId = consultationId
        self.contactId = contactId
        self.responsibleId = responsibleId
        self.contentHtml = contentHtml
        self.shareWithClient = shareWithClient
    }

    /// Edição completa dos vínculos (o formulário do web sempre envia os três).
    public init(description: String?, links: DocumentLinks, url: String? = nil) {
        self.init(description: description, url: url, matterId: .some(links.matterId), consultationId: .some(links.consultationId),
                  contactId: .some(links.contactId), responsibleId: links.responsibleId, shareWithClient: links.shareWithClient)
    }

    enum CodingKeys: String, CodingKey { case description, url, matterId, consultationId, contactId, responsibleId, contentHtml, shareWithClient }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        if let description { try c.encode(description, forKey: .description) }
        if let url { try c.encode(url, forKey: .url) }
        if let matterId { try c.cgEncodeOrNull(matterId, .matterId) }
        if let consultationId { try c.cgEncodeOrNull(consultationId, .consultationId) }
        if let contactId { try c.cgEncodeOrNull(contactId, .contactId) }
        if let responsibleId { try c.encode(responsibleId, forKey: .responsibleId) }
        if let contentHtml { try c.encode(contentHtml, forKey: .contentHtml) }
        if let shareWithClient { try c.encode(shareWithClient, forKey: .shareWithClient) }
    }

    /// Campos de texto do multipart de "Substituir arquivo" (`''` desvincula, como no web).
    public var multipartFields: [(String, String)] {
        var out: [(String, String)] = []
        if let description { out.append(("description", description)) }
        if let matterId { out.append(("matterId", matterId ?? "")) }
        if let consultationId { out.append(("consultationId", consultationId ?? "")) }
        if let contactId { out.append(("contactId", contactId ?? "")) }
        if let responsibleId { out.append(("responsibleId", responsibleId)) }
        if let shareWithClient { out.append(("shareWithClient", shareWithClient ? "true" : "false")) }
        return out
    }
}

public enum DocumentBatchAction: String, Sendable, Encodable {
    case delete = "DELETE", responsible = "RESPONSIBLE", share = "SHARE", unshare = "UNSHARE"
}

public struct DocumentBatchResult: Decodable, Sendable, Hashable {
    public let updated: [String]
    public let failed: [String]
}

// MARK: - Modelos de documento

public struct DocumentTemplate: Decodable, Sendable, Identifiable, Hashable {
    public struct CustomVariable: Codable, Sendable, Hashable {
        public var name: String
        public var label: String
        public init(name: String, label: String) {
            self.name = name
            self.label = label
        }
    }

    public let id: String
    public let title: String
    public let contentHtml: String?
    public let fileName: String?
    public let storageKey: String?
    public let sourceName: String?
    public let customVariables: [CustomVariable]
    public let position: Int?
    public let authorId: String?
    public let authorName: String?
    public let sizeBytes: Int?
    public let createdAt: Date?
    public let updatedAt: Date?

    /// Modelo Word (.docx com `${Variavel}`); sem arquivo, é um modelo HTML (`{{grupo.campo}}`).
    public var isDocx: Bool { !(storageKey ?? "").isEmpty }

    enum CodingKeys: String, CodingKey {
        case id, title, contentHtml, fileName, storageKey, sourceName, customVariables, position, authorId, authorName, sizeBytes, createdAt, updatedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = c.cgLenient(String.self, .title) ?? ""
        contentHtml = c.cgLenient(String.self, .contentHtml)
        fileName = c.cgLenient(String.self, .fileName)
        storageKey = c.cgLenient(String.self, .storageKey)
        sourceName = c.cgLenient(String.self, .sourceName)
        customVariables = c.cgList(CustomVariable.self, .customVariables)
        position = c.cgInt(.position)
        authorId = c.cgLenient(String.self, .authorId)
        authorName = c.cgLenient(String.self, .authorName)
        sizeBytes = c.cgInt(.sizeBytes)
        createdAt = c.cgLenient(Date.self, .createdAt)
        updatedAt = c.cgLenient(Date.self, .updatedAt)
    }

    /// Título-base do documento gerado (`fileName` do modelo, que pode ter `${variáveis}`).
    public var baseTitle: String { (fileName?.nilIfBlank) ?? title }
    public var hasTitleVariables: Bool { baseTitle.range(of: #"\$\{[^{}]*\}"#, options: .regularExpression) != nil }
}

/// Grupo de variáveis dos modelos HTML (`GET /document-templates/variables`).
public struct DocumentTemplateVariableGroup: Decodable, Sendable, Hashable, Identifiable {
    public struct Item: Decodable, Sendable, Hashable { public let key: String; public let label: String }
    public let group: String
    public let items: [Item]
    public var id: String { group }
}

/// Grupo de variáveis dos modelos Word (`GET /document-templates/docx-variables`).
public struct DocumentDocxVariableGroup: Decodable, Sendable, Hashable, Identifiable {
    public struct Variable: Decodable, Sendable, Hashable {
        public let label: String
        public let name: String
        public let hint: String?
        public var token: String { "${\(name)}" }
    }
    public let title: String
    public let variables: [Variable]
    public var id: String { title }
}

public struct DocumentCapabilities: Decodable, Sendable, Hashable {
    public let pdfAvailable: Bool
}

/// Resultado de `POST /document-templates/validate` (variáveis encontradas no .docx).
public struct DocumentDocxInspection: Decodable, Sendable, Hashable {
    public let variables: [String]
    public let custom: [String]

    enum CodingKeys: String, CodingKey { case variables, custom }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        variables = c.cgList(String.self, .variables)
        custom = c.cgList(String.self, .custom)
    }
}

/// `POST /document-templates/{id}/render` — HTML do modelo preenchido.
public struct DocumentRendered: Decodable, Sendable, Hashable {
    public let templateId: String
    public let title: String
    public let contentHtml: String
}

/// Corpo de `POST /documents/generated` e `POST /document-templates/generated-title`.
public struct DocumentGenerateInput: Encodable, Sendable, Hashable {
    public enum Format: String, Sendable, Encodable, CaseIterable { case docx = "DOCX", pdf = "PDF" }

    public var templateId: String
    public var title: String
    public var matterId: String?
    public var consultationId: String?
    public var contactId: String?
    public var responsibleId: String
    public var format: Format = .docx
    public var customValues: [String: String] = [:]

    public init(templateId: String, title: String, matterId: String? = nil, consultationId: String? = nil, contactId: String? = nil,
                responsibleId: String, format: Format = .docx, customValues: [String: String] = [:]) {
        self.templateId = templateId
        self.title = title
        self.matterId = matterId
        self.consultationId = consultationId
        self.contactId = contactId
        self.responsibleId = responsibleId
        self.format = format
        self.customValues = customValues
    }

    enum CodingKeys: String, CodingKey { case templateId, title, matterId, consultationId, contactId, responsibleId, format, customValues }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(templateId, forKey: .templateId)
        try c.encode(title, forKey: .title)
        try c.cgEncodeOrNull(matterId, .matterId)
        try c.cgEncodeOrNull(consultationId, .consultationId)
        try c.cgEncodeOrNull(contactId, .contactId)
        try c.encode(responsibleId, forKey: .responsibleId)
        try c.encode(format, forKey: .format)
        try c.encode(customValues, forKey: .customValues)
    }
}

/// Corpo de `POST /documents/from-template` (documento padrão HTML a partir de modelo HTML).
public struct DocumentFromTemplateInput: Encodable, Sendable, Hashable {
    public var templateId: String
    public var clientId: String
    public var title: String
    public var matterId: String?
    public var consultationId: String?
    public var responsibleId: String?
    public var contentHtml: String?

    public init(templateId: String, clientId: String, title: String, matterId: String? = nil, consultationId: String? = nil,
                responsibleId: String? = nil, contentHtml: String? = nil) {
        self.templateId = templateId
        self.clientId = clientId
        self.title = title
        self.matterId = matterId
        self.consultationId = consultationId
        self.responsibleId = responsibleId
        self.contentHtml = contentHtml
    }
}

/// Corpo de `POST /documents/link`.
public struct DocumentLinkInput: Encodable, Sendable, Hashable {
    public var url: String
    public var description: String
    public var matterId: String?
    public var consultationId: String?
    public var contactId: String?
    public var responsibleId: String?
    public var shareWithClient: Bool?

    public init(url: String, description: String, links: DocumentLinks = DocumentLinks()) {
        self.url = url
        self.description = description
        matterId = links.matterId
        consultationId = links.consultationId
        contactId = links.contactId
        responsibleId = links.responsibleId
        shareWithClient = links.shareWithClient
    }
}
