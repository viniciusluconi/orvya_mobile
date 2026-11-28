import Foundation

/// Workflows (`/workflows`): leitura para qualquer perfil com o plano `workflows`; criar, salvar e excluir só administradores.
public struct WorkflowsService: Sendable {
    public let client: APIClient

    public init(client: APIClient) { self.client = client }

    /// `GET /workflows`: todos, por título, com as etapas e a contagem.
    public func list() async throws -> [Workflow] {
        try await client.send(.get("/workflows"))
    }

    /// `GET /workflows/{id}`.
    public func get(id: String) async throws -> Workflow {
        try await client.send(.get("/workflows/\(id)"))
    }

    /// `POST /workflows` (201).
    public func create(_ input: WorkflowInput) async throws -> Workflow {
        try await client.send(.post("/workflows", input))
    }

    /// `PUT /workflows/{id}`: substitui título, descrição e etapas (a ordem da lista vira a posição).
    public func update(id: String, _ input: WorkflowInput) async throws -> Workflow {
        try await client.send(.put("/workflows/\(id)", input))
    }

    /// `DELETE /workflows/{id}` (204). Atividades já criadas não mudam.
    public func delete(id: String) async throws {
        try await client.execute(.delete("/workflows/\(id)"))
    }

    /// `POST /workflows/preview`: datas do rascunho a partir da data da atividade (considera feriados).
    public func previewDraft(baseDate: LocalDate?, steps: [WorkflowStep]) async throws -> WorkflowDraftPreview {
        struct StepBody: Encodable { let sign: Int; let days: Int; let businessDays: Bool; let baseDate: String }
        struct Body: Encodable {
            let baseDate: LocalDate?
            let steps: [StepBody]
        }
        let body = Body(baseDate: baseDate, steps: steps.map { StepBody(sign: $0.sign >= 0 ? 1 : -1, days: $0.days, businessDays: $0.businessDays, baseDate: $0.baseDate) })
        return try await client.send(.post("/workflows/preview", body))
    }

    /// `POST /workflows/{id}/preview`: datas do workflow salvo.
    public func preview(id: String, baseDate: LocalDate?) async throws -> WorkflowPreview {
        struct Body: Encodable { let baseDate: LocalDate? }
        return try await client.send(.post("/workflows/\(id)/preview", Body(baseDate: baseDate)))
    }
}
