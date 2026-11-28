import Foundation

/// Cálculos do escritório: atualização judicial (`/calculations`), RGPS pela Fábrica de Cálculos
/// (`/rgps-calculations`, `/rgps/...`) e a biblioteca "Meus cálculos" (`/saved-calculations`).
public struct CalculationsService: Sendable {
    public let client: APIClient

    public init(client: APIClient) { self.client = client }

    // MARK: - Atualização judicial

    public struct ListFilter: Sendable, Hashable {
        public var q: String?
        public var status: String?
        public var matterId: String?
        public var contactId: String?

        public init(q: String? = nil, status: String? = nil, matterId: String? = nil, contactId: String? = nil) {
            self.q = q
            self.status = status
            self.matterId = matterId
            self.contactId = contactId
        }
    }

    /// `GET /calculations` (paginação por deslocamento, `limit` 1–100).
    public func list(_ filter: ListFilter = ListFilter(), offset: Int = 0, limit: Int = 25) async throws -> CalcOffsetPage<CalcListItem> {
        var q = Query()
        q.add("q", filter.q?.nilIfBlank)
        q.add("status", filter.status)
        q.add("matterId", filter.matterId)
        q.add("contactId", filter.contactId)
        q.add("offset", offset)
        q.add("limit", limit)
        return try await client.send(.get("/calculations", query: q.items))
    }

    /// Índices com a cobertura das séries (`GET /calculations/indices`).
    public func indices() async throws -> [CalcIndexInfo] {
        let r: CalcIndexList = try await client.send(.get("/calculations/indices"))
        return r.items
    }

    public func get(_ id: String) async throws -> CalcDetail {
        try await client.send(.get("/calculations/\(id)"))
    }

    /// Grava um rascunho novo (201 `{id}`).
    public func create(_ envelope: CalcEnvelope) async throws -> String {
        let r: CalcCreated = try await client.send(.post("/calculations", envelope))
        return r.id
    }

    /// Edita (volta a rascunho); `expectedUpdatedAt` dá 409 `CALCULATION_CHANGED` se outra sessão alterou.
    public func update(_ id: String, _ envelope: CalcEnvelope) async throws -> String {
        let r: CalcCreated = try await client.send(.put("/calculations/\(id)", envelope))
        return r.id
    }

    public func delete(_ id: String) async throws {
        try await client.execute(.delete("/calculations/\(id)"))
    }

    /// Calcula a versão salva e guarda o resultado.
    public func run(_ id: String) async throws -> CalcComputeResponse {
        try await client.send(.post("/calculations/\(id)/run"))
    }

    public func duplicate(_ id: String) async throws -> String {
        let r: CalcCreated = try await client.send(.post("/calculations/\(id)/duplicate"))
        return r.id
    }

    /// Simulação sem gravar (`POST /calculations/compute`).
    public func compute(_ input: CalcInput) async throws -> CalcComputeResponse {
        try await client.send(.post("/calculations/compute", input))
    }

    /// PDF da memória do último resultado (409 `CALCULATION_DRAFT` sem cálculo).
    public func pdf(_ id: String) async throws -> DownloadedFile {
        try await client.download(.get("/calculations/\(id)/pdf"), fallbackName: "calculo.pdf")
    }

    /// PDF de uma entrada sem gravar (`POST /calculations/pdf`).
    public func previewPdf(_ input: CalcInput) async throws -> DownloadedFile {
        try await client.download(.post("/calculations/pdf", input), fallbackName: "calculo.pdf")
    }

    /// Salva o PDF em Documentos (exige o plano `documents`).
    public func savePdf(_ id: String) async throws -> String {
        let r: CalcDocumentCreated = try await client.send(.post("/calculations/\(id)/save-pdf"))
        return r.documentId
    }

    // MARK: - Meus cálculos

    public struct LibraryFilter: Sendable, Hashable {
        public var q: String?
        public var type: String?
        public var matterId: String?
        public var contactId: String?

        public init(q: String? = nil, type: String? = nil, matterId: String? = nil, contactId: String? = nil) {
            self.q = q
            self.type = type
            self.matterId = matterId
            self.contactId = contactId
        }
    }

    public func library(_ filter: LibraryFilter = LibraryFilter(), offset: Int = 0, limit: Int = 30) async throws -> CalcOffsetPage<SavedCalcItem> {
        var q = Query()
        q.add("q", filter.q?.nilIfBlank)
        q.add("type", filter.type)
        q.add("matterId", filter.matterId)
        q.add("contactId", filter.contactId)
        q.add("offset", offset)
        q.add("limit", limit)
        return try await client.send(.get("/saved-calculations", query: q.items))
    }

    // MARK: - RGPS

    public func rgpsStatus() async throws -> RgpsIntegrationStatus {
        try await client.send(.get("/rgps/status"))
    }

    public struct RgpsListFilter: Sendable, Hashable {
        public var q: String?
        public var kind: String?
        public var status: String?
        public var matterId: String?
        public var contactId: String?

        public init(q: String? = nil, kind: String? = nil, status: String? = nil, matterId: String? = nil, contactId: String? = nil) {
            self.q = q
            self.kind = kind
            self.status = status
            self.matterId = matterId
            self.contactId = contactId
        }
    }

    public func rgpsList(_ filter: RgpsListFilter = RgpsListFilter(), offset: Int = 0, limit: Int = 30) async throws -> CalcOffsetPage<RgpsListItem> {
        var q = Query()
        q.add("q", filter.q?.nilIfBlank)
        q.add("kind", filter.kind)
        q.add("status", filter.status)
        q.add("matterId", filter.matterId)
        q.add("contactId", filter.contactId)
        q.add("offset", offset)
        q.add("limit", limit)
        return try await client.send(.get("/rgps-calculations", query: q.items))
    }

    public func rgpsGet(_ id: String) async throws -> RgpsDetail {
        try await client.send(.get("/rgps-calculations/\(id)"))
    }

    public func rgpsCreate(_ body: RgpsSaveBody) async throws -> String {
        let r: CalcCreated = try await client.send(.post("/rgps-calculations", body))
        return r.id
    }

    public func rgpsUpdate(_ id: String, _ body: RgpsSaveBody) async throws -> String {
        let r: CalcCreated = try await client.send(.put("/rgps-calculations/\(id)", body))
        return r.id
    }

    public func rgpsDelete(_ id: String) async throws {
        try await client.execute(.delete("/rgps-calculations/\(id)"))
    }

    public func rgpsDuplicate(_ id: String) async throws -> String {
        let r: CalcCreated = try await client.send(.post("/rgps-calculations/\(id)/duplicate"))
        return r.id
    }

    /// Envia à fila da Fábrica (200 com `status = QUEUED`); acompanhe com `rgpsGet` a cada 3 s.
    public func rgpsRun(_ id: String) async throws -> RgpsDetail {
        try await client.send(.post("/rgps-calculations/\(id)/run"))
    }

    /// Demonstrativo em PDF (`tempo`, `rmi`, `atrasados`, `alcada`).
    public func rgpsPdf(_ id: String, part: String, fallbackName: String? = nil) async throws -> DownloadedFile {
        try await client.download(.get("/rgps-calculations/\(id)/pdf/\(part)"), fallbackName: fallbackName ?? "\(part).pdf")
    }

    public func rgpsSavePdf(_ id: String, part: String) async throws -> String {
        let r: CalcDocumentCreated = try await client.send(.post("/rgps-calculations/\(id)/save-pdf/\(part)"))
        return r.documentId
    }

    /// Envia um documento para leitura pela Fábrica (202 `{id}`); nada é gravado no escritório.
    public func startReading(_ type: RgpsReadingType, fileName: String, data: Data, mimeType: String) async throws -> String {
        var form = MultipartForm()
        form.addFile("file", data: data, fileName: fileName, mimeType: mimeType)
        let r: RgpsReadingStarted = try await client.send(Endpoint(.post, "/rgps/readings/\(type.rawValue)", body: .multipart(form)))
        return r.id
    }

    public func reading(_ id: String) async throws -> RgpsReading {
        try await client.send(.get("/rgps/readings/\(id)"))
    }

    /// Pesquisa de tempo especial (`termo`, decretos e tipos em CSV, `size` ≤ 50).
    public func specialTime(term: String?, decrees: [String], types: [String], page: Int = 1, size: Int = 20) async throws -> RgpsSpecialTimePage {
        var q = Query()
        q.add("termo", term?.nilIfBlank)
        q.add("decretos", decrees.isEmpty ? nil : decrees.joined(separator: ","))
        q.add("tipos", types.isEmpty ? nil : types.joined(separator: ","))
        q.add("page", page)
        q.add("size", size)
        return try await client.send(.get("/rgps/special-time", query: q.items))
    }

    /// Tabelas de reajuste ou de piso e teto (`AAAA-MM`).
    public func table(_ table: String, from: String?, to: String?) async throws -> [JSONValue] {
        var q = Query()
        q.add("competenciaInicial", from)
        q.add("competenciaFinal", to)
        let r: RgpsTableResponse = try await client.send(.get("/rgps/tables/\(table)", query: q.items))
        return r.items
    }

    /// Segmentador de PDF: devolve um PDF (um intervalo) ou um ZIP (vários).
    public func splitPdf(fileName: String, data: Data, ranges: String) async throws -> DownloadedFile {
        var form = MultipartForm()
        form.addFile("file", data: data, fileName: fileName, mimeType: "application/pdf")
        form.add("ranges", ranges)
        return try await client.download(Endpoint(.post, "/rgps/pdf-split", body: .multipart(form)), fallbackName: "segmentos.zip")
    }
}
