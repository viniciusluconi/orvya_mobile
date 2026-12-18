import Foundation

/// Arquivo a enviar nos multipart de documentos (camada de dados, sem UIKit).
public struct DocumentUploadFile: Sendable, Hashable {
    public let data: Data
    public let fileName: String
    public let mimeType: String

    public init(data: Data, fileName: String, mimeType: String? = nil) {
        self.data = data
        self.fileName = fileName
        self.mimeType = mimeType ?? MultipartForm.mimeType(forExtension: (fileName as NSString).pathExtension)
    }
}

/// Documentos e modelos (`backend/app/Modules/Documents/routes.php`).
public struct DocumentsService: Sendable {
    public let client: APIClient

    public init(client: APIClient) { self.client = client }

    // MARK: Lista e detalhe

    /// `GET /documents` (padrão 25 por página).
    public func list(_ filters: DocumentFilters = DocumentFilters(), cursor: String? = nil, limit: Int = 25) async throws -> Page<DocumentRecord> {
        var q = filters.query
        q.add("limit", limit)
        q.add("cursor", cursor)
        return try await client.send(.get("/documents", query: q.items))
    }

    /// Todos os resultados (seleção "todos os resultados" do lote; páginas de 30 como no web).
    public func all(_ filters: DocumentFilters, max: Int = 3000) async throws -> [DocumentRecord] {
        var items: [DocumentRecord] = []
        var cursor: String?
        repeat {
            let page = try await list(filters, cursor: cursor, limit: 30)
            items += page.items
            cursor = page.nextCursor
        } while cursor != nil && items.count < max
        return items
    }

    public func get(_ id: String) async throws -> DocumentRecord {
        try await client.send(.get("/documents/\(id)"))
    }

    // MARK: Criação

    /// `POST /documents` (multipart): até 20 arquivos de 25 MB, ~29 MB no total; devolve um documento por arquivo.
    public func upload(files: [DocumentUploadFile], description: String, links: DocumentLinks = DocumentLinks()) async throws -> [DocumentRecord] {
        var form = MultipartForm()
        for f in files { form.addFile("files", data: f.data, fileName: f.fileName, mimeType: f.mimeType) }
        form.add("description", description.trimmingCharacters(in: .whitespacesAndNewlines))
        form.add("matterId", links.matterId)
        form.add("consultationId", links.consultationId)
        form.add("contactId", links.contactId)
        form.add("responsibleId", links.responsibleId)
        form.add("shareWithClient", links.shareWithClient.map { $0 ? "true" : "false" })
        return try await client.send(Endpoint(.post, "/documents", body: .multipart(form)))
    }

    /// `POST /documents/link` (sem esquema vira https://).
    public func createLink(_ input: DocumentLinkInput) async throws -> DocumentRecord {
        try await client.send(.post("/documents/link", input))
    }

    /// `POST /documents/draft` — documento padrão em HTML (não compartilhado), sem modelo. `origin` `CAPTAIN` marca a minuta
    /// do Assistente (sai em DOCX/PDF limpa, salvo `blankTemplate`, o modelo em branco pedido expressamente).
    public func createDraft(description: String, contentHtml: String, links: DocumentLinks = DocumentLinks(), origin: String? = nil,
                            blankTemplate: Bool? = nil) async throws -> DocumentRecord {
        struct Body: Encodable {
            let description: String
            let contentHtml: String
            let matterId: String?
            let consultationId: String?
            let contactId: String?
            let responsibleId: String?
            let origin: String?
            let blankTemplate: Bool?
        }
        return try await client.send(.post("/documents/draft", Body(description: description, contentHtml: contentHtml, matterId: links.matterId,
                                                                     consultationId: links.consultationId, contactId: links.contactId,
                                                                     responsibleId: links.responsibleId, origin: origin,
                                                                     blankTemplate: blankTemplate)))
    }

    /// `POST /documents/from-template` — documento padrão HTML a partir de modelo HTML (422 `DOCX_TEMPLATE` para Word).
    public func createFromTemplate(_ input: DocumentFromTemplateInput) async throws -> DocumentRecord {
        try await client.send(.post("/documents/from-template", input))
    }

    /// `POST /documents/generated` — gera DOCX/PDF pelo serviço de documentos (503 `ENGINE_UNAVAILABLE` fora do ar).
    public func generate(_ input: DocumentGenerateInput) async throws -> DocumentRecord {
        try await client.send(.post("/documents/generated", input))
    }

    // MARK: Edição

    /// `PUT /documents/{id}`.
    public func update(_ id: String, _ patch: DocumentUpdate) async throws -> DocumentRecord {
        try await client.send(.put("/documents/\(id)", patch))
    }

    /// `POST /documents/{id}/file` — substitui o arquivo (1 arquivo ≤ 25 MB) com os campos de edição.
    public func replaceFile(_ id: String, file: DocumentUploadFile, patch: DocumentUpdate = DocumentUpdate()) async throws -> DocumentRecord {
        var form = MultipartForm()
        form.addFile("file", data: file.data, fileName: file.fileName, mimeType: file.mimeType)
        for (k, v) in patch.multipartFields { form.add(k, v) }
        return try await client.send(Endpoint(.post, "/documents/\(id)/file", body: .multipart(form)))
    }

    public func delete(_ id: String) async throws {
        try await client.execute(.delete("/documents/\(id)"))
    }

    /// `POST /documents/batch` — até 100 ids; `failed` traz os ids que não mudaram.
    public func batch(ids: [String], action: DocumentBatchAction, responsibleId: String? = nil) async throws -> DocumentBatchResult {
        struct Body: Encodable { let ids: [String]; let action: DocumentBatchAction; let responsibleId: String? }
        return try await client.send(.post("/documents/batch", Body(ids: ids, action: action, responsibleId: responsibleId)))
    }

    /// Lote em partes de 100, somando os resultados.
    public func batchAll(ids: [String], action: DocumentBatchAction, responsibleId: String? = nil) async throws -> DocumentBatchResult {
        var updated: [String] = []
        var failed: [String] = []
        for start in stride(from: 0, to: ids.count, by: 100) {
            let r = try await batch(ids: Array(ids[start..<min(start + 100, ids.count)]), action: action, responsibleId: responsibleId)
            updated += r.updated
            failed += r.failed
        }
        return DocumentBatchResult(updated: updated, failed: failed)
    }

    // MARK: Arquivos

    /// `GET /documents/{id}/download` — arquivo do armazenamento; documento padrão HTML sai como PDF. (LINK: abrir `url`.)
    public func download(_ id: String, fallbackName: String = "arquivo") async throws -> DownloadedFile {
        try await client.download(.get("/documents/\(id)/download"), fallbackName: fallbackName)
    }

    /// `GET /documents/{id}/export?format=pdf|docx` — só documentos padrão (422 `DOCUMENT_NOT_STANDARD`/`FORMAT_UNAVAILABLE`).
    public func export(_ id: String, format: String = "pdf", fallbackName: String = "documento") async throws -> DownloadedFile {
        try await client.download(.get("/documents/\(id)/export", query: [URLQueryItem(name: "format", value: format)]), fallbackName: "\(fallbackName).\(format)")
    }

    /// Arquivo para abrir/baixar, pela mesma regra do `openDocument` do web (padrão HTML → PDF exportado).
    public func file(for d: DocumentRecord) async throws -> DownloadedFile {
        if d.isStandardHTML { return try await export(d.id, format: "pdf", fallbackName: d.description) }
        return try await download(d.id, fallbackName: d.fileName ?? "arquivo")
    }

    // MARK: Modelos

    public func templates() async throws -> [DocumentTemplate] {
        try await client.send(.get("/document-templates"))
    }

    public func template(_ id: String) async throws -> DocumentTemplate {
        try await client.send(.get("/document-templates/\(id)"))
    }

    public func templateVariables() async throws -> [DocumentTemplateVariableGroup] {
        try await client.send(.get("/document-templates/variables"))
    }

    public func docxVariables() async throws -> [DocumentDocxVariableGroup] {
        try await client.send(.get("/document-templates/docx-variables"))
    }

    public func capabilities() async throws -> DocumentCapabilities {
        try await client.send(.get("/document-templates/capabilities"))
    }

    /// `POST /document-templates/generated-title` — título calculado com as variáveis do nome do arquivo.
    public func previewTitle(_ input: DocumentGenerateInput) async throws -> String {
        struct R: Decodable { let title: String }
        let r: R = try await client.send(.post("/document-templates/generated-title", input))
        return r.title
    }

    /// `POST /document-templates/{id}/render` — HTML preenchido para o documento padrão.
    public func render(templateId: String, matterId: String?, consultationId: String?, clientId: String?) async throws -> DocumentRendered {
        struct Body: Encodable { let matterId: String?; let consultationId: String?; let clientId: String? }
        return try await client.send(.post("/document-templates/\(templateId)/render", Body(matterId: matterId, consultationId: consultationId, clientId: clientId)))
    }

    /// `POST /document-templates/validate` (admin) — variáveis do .docx (≤ 10 MB; mais de 30 próprias → 422).
    public func inspectDocx(_ file: DocumentUploadFile) async throws -> DocumentDocxInspection {
        var form = MultipartForm()
        form.addFile("file", data: file.data, fileName: file.fileName, mimeType: file.mimeType)
        return try await client.send(Endpoint(.post, "/document-templates/validate", body: .multipart(form)))
    }

    /// `POST /document-templates/docx` ou `POST /document-templates/{id}/docx` (admin; arquivo opcional na edição).
    public func saveDocxTemplate(id: String? = nil, title: String, fileName: String, customVariables: [DocumentTemplate.CustomVariable], file: DocumentUploadFile?) async throws -> DocumentTemplate {
        var form = MultipartForm()
        if let file { form.addFile("file", data: file.data, fileName: file.fileName, mimeType: file.mimeType) }
        form.add("title", title.trimmingCharacters(in: .whitespacesAndNewlines))
        form.add("fileName", fileName.trimmingCharacters(in: .whitespacesAndNewlines))
        let json = (try? OrvyaJSON.encoder().encode(customVariables)).map { String(decoding: $0, as: UTF8.self) } ?? "[]"
        form.add("customVariables", json)
        let path = id.map { "/document-templates/\($0)/docx" } ?? "/document-templates/docx"
        return try await client.send(Endpoint(.post, path, body: .multipart(form)))
    }

    /// `POST /document-templates` / `PUT /document-templates/{id}` (admin) — modelo HTML.
    public func saveHTMLTemplate(id: String? = nil, title: String, contentHtml: String) async throws -> DocumentTemplate {
        struct Body: Encodable { let title: String; let contentHtml: String }
        let body = Body(title: title.trimmingCharacters(in: .whitespacesAndNewlines), contentHtml: contentHtml)
        if let id { return try await client.send(.put("/document-templates/\(id)", body)) }
        return try await client.send(.post("/document-templates", body))
    }

    /// `POST /document-templates/order` (admin) — todos os ids, na nova ordem.
    public func reorderTemplates(_ ids: [String]) async throws {
        struct Body: Encodable { let ids: [String] }
        try await client.execute(.post("/document-templates/order", Body(ids: ids)))
    }

    public func duplicateTemplate(_ id: String) async throws -> DocumentTemplate {
        try await client.send(.post("/document-templates/\(id)/duplicate"))
    }

    public func deleteTemplate(_ id: String) async throws {
        try await client.execute(.delete("/document-templates/\(id)"))
    }

    /// `GET /document-templates/{id}/download` — DOCX original ou convertido do HTML.
    public func downloadTemplate(_ id: String, fallbackName: String = "modelo.docx") async throws -> DownloadedFile {
        try await client.download(.get("/document-templates/\(id)/download"), fallbackName: fallbackName)
    }
}
