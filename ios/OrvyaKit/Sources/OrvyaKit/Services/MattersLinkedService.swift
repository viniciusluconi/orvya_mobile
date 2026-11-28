import Foundation

/// Endpoints de outros módulos usados dentro do processo (atividades, documentos, atendimentos, honorários e despesas,
/// documentos das partes), sempre filtrados ou vinculados ao processo.
public struct MattersLinkedService: Sendable {
    public let client: APIClient

    public init(client: APIClient) { self.client = client }

    // MARK: - Atividades (aba Atividades e "Adicionar" do processo)

    /// `GET /activities?matterId=` com os filtros da aba (inclui os registros).
    public func activities(matterId: String, query f: MatterActivityQuery, limit: Int = 30, cursor: String? = nil) async throws -> Page<MatterActivityRow> {
        var q = Query()
        q.add("matterId", matterId)
        q.add("status", f.status)
        q.add("types", f.type)
        q.add("priority", f.priority)
        q.add("from", f.from)
        q.add("to", f.to)
        q.add("q", f.q.nilIfBlank)
        q.add("sort", f.sort)
        q.add("limit", limit)
        q.add("cursor", cursor)
        return try await client.send(.get("/activities", query: q.items))
    }

    /// Títulos tabelados do tipo (o servidor exige `titleItemId` na criação).
    public func titleItems(type: String) async throws -> [MatterActivityTitleItem] {
        try await client.send(.get("/activity-title-items/\(type)"))
    }

    /// Cadastra um título na tabela do tipo (admin ou quem pode criar o tipo).
    public func createTitleItem(type: String, name: String) async throws -> MatterActivityTitleItem {
        struct Body: Encodable { let name: String }
        return try await client.send(.post("/activity-title-items/\(type)", Body(name: name)))
    }

    /// Listas de tarefas do usuário (a tarefa exige uma; o servidor cria a padrão se faltar).
    public func taskLists() async throws -> [MatterTaskList] {
        try await client.send(.get("/task-lists"))
    }

    /// `POST /activities` (403 para colaborador em prazo/audiência).
    public func createActivity(_ input: MatterActivityInput) async throws -> MatterActivityCreated {
        try await client.send(.post("/activities", input))
    }

    /// Registro do processo (`POST /activities/records`).
    public func createRecord(_ input: MatterRecordInput) async throws -> MatterActivityCreated {
        try await client.send(.post("/activities/records", input))
    }

    /// Cancela a audiência apontada pela sugestão do andamento.
    public func cancelActivity(_ id: String, sourceMovementId: String?) async throws {
        struct Body: Encodable { let sourceMovementId: String? }
        try await client.execute(.post("/activities/\(id)/cancel", Body(sourceMovementId: sourceMovementId)))
    }

    /// Exclui a atividade (limpeza dos testes e da criação desfeita).
    public func deleteActivity(_ id: String) async throws {
        try await client.execute(.delete("/activities/\(id)"))
    }

    // MARK: - Documentos (aba Documentos)

    public func documents(matterId: String, q: String?, kind: String?, limit: Int = 30, cursor: String? = nil) async throws -> Page<MatterDocumentRow> {
        var query = Query()
        query.add("matterId", matterId)
        query.add("q", q?.nilIfBlank)
        query.add("kind", kind)
        query.add("limit", limit)
        query.add("cursor", cursor)
        return try await client.send(.get("/documents", query: query.items))
    }

    /// Envio de arquivos (multipart; um documento por arquivo, tudo ou nada).
    public func uploadDocuments(_ form: MultipartForm) async throws -> [MatterDocumentRow] {
        try await client.send(Endpoint(.post, "/documents", body: .multipart(form)))
    }

    /// Monta o formulário do envio (os arquivos entram com `addFile("files", ...)`).
    public static func uploadForm(description: String, matterId: String, contactId: String?, responsibleId: String?, shareWithClient: Bool) -> MultipartForm {
        var form = MultipartForm()
        form.add("description", description)
        form.add("matterId", matterId)
        form.add("contactId", contactId)
        form.add("responsibleId", responsibleId)
        form.add("shareWithClient", shareWithClient ? "true" : "false")
        return form
    }

    public func createLink(url: String, description: String, matterId: String, responsibleId: String?, shareWithClient: Bool) async throws -> MatterDocumentRow {
        struct Body: Encodable { let url: String; let description: String; let matterId: String; let responsibleId: String?; let shareWithClient: Bool }
        return try await client.send(.post("/documents/link", Body(url: url, description: description, matterId: matterId, responsibleId: responsibleId, shareWithClient: shareWithClient)))
    }

    public func deleteDocument(_ id: String) async throws {
        try await client.execute(.delete("/documents/\(id)"))
    }

    /// Arquivo do documento (FILE/STANDARD; o HTML padrão sai em PDF).
    public func downloadDocument(_ id: String, fallbackName: String = "documento") async throws -> DownloadedFile {
        try await client.download(.get("/documents/\(id)/download"), fallbackName: fallbackName)
    }

    public func templates() async throws -> [MatterDocumentTemplate] {
        try await client.send(.get("/document-templates"))
    }

    public func templateCapabilities() async throws -> MatterDocumentCapabilities {
        try await client.send(.get("/document-templates/capabilities"))
    }

    /// Gera o documento pelo modelo (DOCX ou PDF) já vinculado ao processo.
    public func generateDocument(_ input: MatterGenerateDocumentInput) async throws -> MatterDocumentRow {
        try await client.send(.post("/documents/generated", input))
    }

    // MARK: - Atendimentos do processo

    public func consultations(matterId: String, limit: Int = 20, cursor: String? = nil) async throws -> Page<MatterConsultationRow> {
        var q = Query()
        q.add("matterId", matterId)
        q.add("status", "ALL")
        q.add("limit", limit)
        q.add("cursor", cursor)
        return try await client.send(.get("/consultations", query: q.items))
    }

    public func createConsultation(_ input: MatterConsultationInput) async throws -> MatterCreatedRef {
        try await client.send(.post("/consultations", input))
    }

    /// Dados do atendimento para cadastrar o processo a partir dele.
    public func convertConsultation(_ id: String, type: String) async throws -> MatterConsultationPrefill {
        struct Body: Encodable { let type: String }
        return try await client.send(.post("/consultations/\(id)/convert", Body(type: type)))
    }

    /// Nome do contato (pré-preenchimento do cliente pelo contato).
    public func contact(_ id: String) async throws -> MatterNamedRef {
        try await client.send(.get("/contacts/\(id)"))
    }

    public func deleteConsultation(_ id: String) async throws {
        try await client.execute(.delete("/consultations/\(id)"))
    }

    // MARK: - Honorários e despesas (honoraries.access + plano billing)

    public func honoraries(matterId: String, limit: Int = 30, cursor: String? = nil) async throws -> Page<MatterHonoraryRow> {
        var q = Query()
        q.add("matterId", matterId)
        q.add("limit", limit)
        q.add("cursor", cursor)
        return try await client.send(.get("/honoraries", query: q.items))
    }

    public func expenses(matterId: String, limit: Int = 30, cursor: String? = nil) async throws -> Page<MatterExpenseRow> {
        var q = Query()
        q.add("matterId", matterId)
        q.add("limit", limit)
        q.add("cursor", cursor)
        return try await client.send(.get("/expenses", query: q.items))
    }

    public func createHonorary(_ input: MatterHonoraryInput) async throws -> [MatterHonoraryRow] {
        try await client.send(.post("/honoraries", input))
    }

    public func updateHonorary(_ id: String, _ input: MatterHonoraryUpdate) async throws -> MatterHonoraryRow {
        try await client.send(.put("/honoraries/\(id)", input))
    }

    /// Só a faturar (`409 HONORARY_BILLED`).
    public func deleteHonorary(_ id: String) async throws {
        try await client.execute(.delete("/honoraries/\(id)"))
    }

    public func createExpense(_ input: MatterExpenseInput) async throws -> [MatterExpenseRow] {
        try await client.send(.post("/expenses", input))
    }

    public func updateExpense(_ id: String, _ input: MatterExpenseUpdate) async throws -> MatterExpenseRow {
        try await client.send(.put("/expenses/\(id)", input))
    }

    public func deleteExpense(_ id: String) async throws {
        try await client.execute(.delete("/expenses/\(id)"))
    }

    // MARK: - Documentos das partes

    /// CPF/CNPJ dos contatos das partes numa consulta só (`GET /contacts?ids=a,b&limit=200`).
    public func contactDocuments(ids: [String]) async throws -> [MatterContactDocuments] {
        guard !ids.isEmpty else { return [] }
        struct Page: Decodable { let items: [MatterContactDocuments] }
        var q = Query()
        q.add("ids", ids.joined(separator: ","))
        q.add("limit", 200)
        let page: Page = try await client.send(.get("/contacts", query: q.items))
        return page.items
    }
}
