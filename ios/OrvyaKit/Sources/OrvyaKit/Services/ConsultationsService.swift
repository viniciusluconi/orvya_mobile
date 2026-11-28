import Foundation

/// Atendimentos (`backend/app/Modules/Consultations/routes.php`): lista, CRUD, encerrar/reabrir, registros, conversão
/// em processo e relatório em PDF.
public struct ConsultationsService: Sendable {
    public let client: APIClient

    public init(client: APIClient) { self.client = client }

    /// `GET /consultations` — ordem pelo último registro; `status` padrão ACTIVE.
    public func list(_ filters: ConsultationFilters = ConsultationFilters(), cursor: String? = nil, limit: Int = 25) async throws -> ConsultationsPage {
        var q = filters.query
        q.add("limit", limit)
        q.add("cursor", cursor)
        return try await client.send(.get("/consultations", query: q.items))
    }

    /// Todos os resultados dos filtros (seleção "todos os resultados" do lote; páginas de 100).
    public func all(_ filters: ConsultationFilters, max: Int = 3000) async throws -> [Consultation] {
        var items: [Consultation] = []
        var cursor: String?
        repeat {
            let page = try await list(filters, cursor: cursor, limit: 100)
            items += page.items
            cursor = page.nextCursor
        } while cursor != nil && items.count < max
        return items
    }

    public func get(_ id: String) async throws -> Consultation {
        try await client.send(.get("/consultations/\(id)"))
    }

    /// `POST /consultations` — exige `noteHtml`; marca os contatos como clientes.
    public func create(_ input: ConsultationInput) async throws -> Consultation {
        try await client.send(.post("/consultations", input))
    }

    public func update(_ id: String, _ input: ConsultationInput) async throws -> Consultation {
        var body = input
        body.noteHtml = nil
        return try await client.send(.put("/consultations/\(id)", body))
    }

    public func delete(_ id: String) async throws {
        try await client.execute(.delete("/consultations/\(id)"))
    }

    public func close(_ id: String) async throws -> Consultation {
        try await client.send(.post("/consultations/\(id)/close"))
    }

    public func reopen(_ id: String) async throws -> Consultation {
        try await client.send(.post("/consultations/\(id)/reopen"))
    }

    // MARK: Registros

    struct NoteBody: Encodable {
        let contentHtml: String
        let occurredAt: Date?

        enum CodingKeys: String, CodingKey { case contentHtml, occurredAt }
        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(contentHtml, forKey: .contentHtml)
            if let occurredAt { try c.encode(occurredAt, forKey: .occurredAt) }
        }
    }

    /// `POST /consultations/{id}/notes` — `occurredAt` padrão agora; 422 com texto vazio após a sanitização.
    public func addNote(_ id: String, html: String, occurredAt: Date? = nil) async throws -> Consultation {
        try await client.send(.post("/consultations/\(id)/notes", NoteBody(contentHtml: html, occurredAt: occurredAt)))
    }

    /// `PUT /consultations/{id}/notes/{nid}` — autor ou coordenador.
    public func updateNote(_ id: String, noteId: String, html: String, occurredAt: Date? = nil) async throws -> Consultation {
        try await client.send(.put("/consultations/\(id)/notes/\(noteId)", NoteBody(contentHtml: html, occurredAt: occurredAt)))
    }

    /// `DELETE /consultations/{id}/notes/{nid}` — 422 `CONSULTATION_NEEDS_NOTE` no último registro.
    public func deleteNote(_ id: String, noteId: String) async throws -> Consultation {
        try await client.send(.delete("/consultations/\(id)/notes/\(noteId)"))
    }

    // MARK: Processo e relatório

    /// `POST /consultations/{id}/convert` — pré-preenchimento do processo (não cria nada).
    public func convert(_ id: String, type: String = "LAWSUIT") async throws -> ConsultationConversion {
        struct Body: Encodable { let type: String }
        return try await client.send(.post("/consultations/\(id)/convert", Body(type: type)))
    }

    /// `POST /matters` com os clientes do atendimento/contato e `fromConsultationId` (vincula o atendimento ao processo).
    public func createMatter(_ draft: ConsultationMatterDraft) async throws -> ConsultationCreatedRef {
        try await client.send(.post("/matters", draft))
    }

    /// `GET /consultations/{id}/report` — ficha em PDF com todos os registros.
    public func report(_ id: String) async throws -> DownloadedFile {
        try await client.download(.get("/consultations/\(id)/report"), fallbackName: "atendimento.pdf")
    }
}
