import Foundation

/// Atividades, listas de tarefas, títulos tabelados, feriados e feed iCal (`backend/app/Modules/{Activities,Ical,Me}`).
public struct ActivitiesService: Sendable {
    public let client: APIClient

    public init(client: APIClient) { self.client = client }

    private static func path(_ id: String) -> String {
        "/activities/" + (id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id)
    }

    // MARK: - Consultas

    /// `GET /activities` paginado por cursor (`view=list`).
    public func list(_ query: ActivityListQuery) async throws -> Page<Activity> {
        var q = query
        q.view = .list
        return try await client.send(.get("/activities", query: q.queryItems))
    }

    /// `GET /activities?view=calendar`: o intervalo inteiro, até 3.000 itens (`truncated` acima disso).
    public func calendar(_ query: ActivityListQuery) async throws -> ActivityCalendarPage {
        var q = query
        q.view = .calendar
        q.cursor = nil
        q.limit = nil
        return try await client.send(.get("/activities", query: q.queryItems))
    }

    public func detail(id: String) async throws -> ActivityDetail {
        try await client.send(.get(Self.path(id)))
    }

    /// Lixeira: excluídas nos últimos 30 dias (o não coordenador só vê as que criou).
    public func trash() async throws -> Page<Activity> {
        try await client.send(.get("/activities/trash"))
    }

    /// Planilha `atividades-AAAAMMDD-HHmm.xlsx` com os mesmos filtros da lista.
    public func exportSpreadsheet(_ query: ActivityListQuery) async throws -> DownloadedFile {
        var q = query
        q.cursor = nil
        q.limit = nil
        return try await client.download(.get("/activities/export", query: q.queryItems), fallbackName: "atividades.xlsx")
    }

    /// PDF das atividades filtradas.
    public func printPDF(_ query: ActivityListQuery) async throws -> DownloadedFile {
        var q = query
        q.cursor = nil
        q.limit = nil
        return try await client.download(.get("/activities/print", query: q.queryItems), fallbackName: "atividades.pdf")
    }

    /// Últimos 30 comentários e menções nas atividades em que a pessoa está envolvida.
    public func recentComments() async throws -> [ActivityRecentComment] {
        try await client.send(.get("/comments/recent"))
    }

    // MARK: - Criação e edição

    public func create(_ input: ActivityInput) async throws -> ActivityDetail {
        try await client.send(.post("/activities", input))
    }

    /// Edição com controle de versão: `If-Match: <version>` (409 `VERSION_CONFLICT` quando outra pessoa alterou).
    /// `following` aplica também às próximas ocorrências da série.
    public func update(id: String, _ input: ActivityInput, version: Int, following: Bool = false) async throws -> ActivityDetail {
        var body = input
        body.type = nil
        let endpoint = Endpoint(.put, Self.path(id), query: [URLQueryItem(name: "scope", value: following ? "following" : "this")],
                                body: .encode(body), headers: ["If-Match": String(version)])
        return try await client.send(endpoint)
    }

    /// Salva só as observações (o servidor mescla o restante do registro).
    public func updateDescription(id: String, description: String?, version: Int) async throws -> ActivityDetail {
        struct Body: Encodable {
            let description: String?
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(description, forKey: .description)
            }
            enum CodingKeys: String, CodingKey { case description }
        }
        let endpoint = Endpoint(.put, Self.path(id), query: [URLQueryItem(name: "scope", value: "this")],
                                body: .encode(Body(description: description)), headers: ["If-Match": String(version)])
        return try await client.send(endpoint)
    }

    /// Responsável, prioridade ou data (`PATCH …/quick`). Em evento e audiência, `dueDate` desloca o início mantendo a hora.
    public func quick(id: String, _ patch: ActivityQuickPatch) async throws -> ActivityDetail {
        try await client.send(.patch(Self.path(id) + "/quick", patch))
    }

    public func reschedule(id: String, _ preset: ActivityReschedulePreset) async throws -> ActivityDetail {
        struct Body: Encodable { let preset: String; let date: LocalDate? }
        let body: Body = switch preset {
        case .tomorrow: Body(preset: "TOMORROW", date: nil)
        case .nextMonday: Body(preset: "NEXT_MONDAY", date: nil)
        case .none: Body(preset: "NONE", date: nil)
        case let .date(d): Body(preset: "DATE", date: d)
        }
        return try await client.send(.post(Self.path(id) + "/reschedule", body))
    }

    /// Mesma regra de `rescheduleActivity` do web: com hora, `quick { startAt }`; sem hora, `reschedule DATE`.
    public func reschedule(id: String, to day: LocalDate, startAt: Date?) async throws -> ActivityDetail {
        if let startAt { return try await quick(id: id, ActivityQuickPatch(startAt: startAt)) }
        return try await reschedule(id: id, .date(day))
    }

    // MARK: - Situação

    /// Conclui com resultado opcional; com arquivos vai em multipart, com a chave de idempotência.
    public func complete(id: String, result: String?, files: [ActivityUploadFile] = [], idempotencyKey: String? = nil) async throws -> ActivityDetail {
        try await close(id: id, action: "complete", result: result, sourceMovementId: nil, files: files, idempotencyKey: idempotencyKey)
    }

    /// Cancela com motivo opcional; `sourceMovementId` quando o cancelamento vem da sugestão de audiência.
    public func cancel(id: String, reason: String?, sourceMovementId: String? = nil, files: [ActivityUploadFile] = [], idempotencyKey: String? = nil) async throws -> ActivityDetail {
        try await close(id: id, action: "cancel", result: reason, sourceMovementId: sourceMovementId, files: files, idempotencyKey: idempotencyKey)
    }

    private func close(id: String, action: String, result: String?, sourceMovementId: String?, files: [ActivityUploadFile], idempotencyKey: String?) async throws -> ActivityDetail {
        let text = result?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfBlank
        let path = Self.path(id) + "/" + action
        if files.isEmpty {
            struct Body: Encodable { let result: String?; let sourceMovementId: String? }
            return try await client.send(.post(path, Body(result: text, sourceMovementId: sourceMovementId)))
        }
        var form = MultipartForm()
        form.add("result", text)
        form.add("sourceMovementId", sourceMovementId)
        for f in files { form.addFile("files", data: f.data, fileName: f.name, mimeType: f.mimeType) }
        var headers: [String: String] = [:]
        if let idempotencyKey { headers["Idempotency-Key"] = idempotencyKey }
        return try await client.send(Endpoint(.post, path, body: .multipart(form), headers: headers))
    }

    public func reopen(id: String) async throws -> ActivityDetail {
        try await client.send(.post(Self.path(id) + "/reopen"))
    }

    /// Exclui (lixeira por 30 dias). `following` exclui também as próximas ocorrências da série.
    @discardableResult
    public func delete(id: String, following: Bool = false) async throws -> ActivityDeleteResult {
        var endpoint = Endpoint.delete(Self.path(id))
        endpoint.query = [URLQueryItem(name: "scope", value: following ? "following" : "this")]
        return try await client.send(endpoint)
    }

    public func restore(id: String) async throws -> ActivityDetail {
        try await client.send(.post(Self.path(id) + "/restore"))
    }

    // MARK: - Anexos

    public func uploadAttachments(id: String, files: [ActivityUploadFile]) async throws -> [ActivityAttachment] {
        var form = MultipartForm()
        for f in files { form.addFile("files", data: f.data, fileName: f.name, mimeType: f.mimeType) }
        return try await client.send(Endpoint(.post, Self.path(id) + "/attachments", body: .multipart(form)))
    }

    public func downloadAttachment(activityId: String, attachment: ActivityAttachment) async throws -> DownloadedFile {
        try await client.download(.get(Self.path(activityId) + "/attachments/" + attachment.id), fallbackName: attachment.fileName)
    }

    /// Remove o anexo e devolve os que ficaram.
    public func deleteAttachment(activityId: String, attachmentId: String) async throws -> [ActivityAttachment] {
        try await client.send(.delete(Self.path(activityId) + "/attachments/" + attachmentId))
    }

    // MARK: - Checklists

    public func checklists(activityId: String) async throws -> [ActivityChecklist] {
        try await client.send(.get(Self.path(activityId) + "/checklists"))
    }

    private struct ChecklistBody: Encodable { let title: String; let items: [ActivityChecklistItem] }

    public func addChecklist(activityId: String, title: String, items: [ActivityChecklistItem] = []) async throws -> ActivityChecklist {
        try await client.send(.post(Self.path(activityId) + "/checklists", ChecklistBody(title: title, items: items)))
    }

    /// Substitui o título e os itens (item sem id ganha um novo no servidor).
    public func updateChecklist(activityId: String, checklistId: String, title: String, items: [ActivityChecklistItem]) async throws -> ActivityChecklist {
        try await client.send(.put(Self.path(activityId) + "/checklists/" + checklistId, ChecklistBody(title: title, items: items)))
    }

    /// Marca ou desmarca um item (`done` ausente inverte).
    public func toggleChecklistItem(activityId: String, checklistId: String, itemId: String, done: Bool?) async throws -> ActivityChecklist {
        struct Body: Encodable { let done: Bool? }
        return try await client.send(.patch(Self.path(activityId) + "/checklists/\(checklistId)/items/\(itemId)", Body(done: done)))
    }

    public func deleteChecklist(activityId: String, checklistId: String) async throws {
        try await client.execute(.delete(Self.path(activityId) + "/checklists/" + checklistId))
    }

    // MARK: - Comentários e histórico

    public func comments(activityId: String) async throws -> [ActivityComment] {
        try await client.send(.get(Self.path(activityId) + "/comments"))
    }

    /// Texto com `@Nome` e os ids mencionados (só membros ativos recebem o aviso).
    public func addComment(activityId: String, text: String, mentions: [String]) async throws -> ActivityComment {
        struct Body: Encodable { let text: String; let mentions: [String] }
        return try await client.send(.post(Self.path(activityId) + "/comments", Body(text: text, mentions: mentions)))
    }

    public func history(activityId: String) async throws -> [ActivityComment] {
        try await client.send(.get(Self.path(activityId) + "/history"))
    }

    /// Gera as atividades de um fluxo de trabalho a partir desta (plano `workflows`).
    public func applyWorkflow(activityId: String, workflowId: String) async throws -> ActivityWorkflowResult {
        struct Body: Encodable { let workflowId: String }
        return try await client.send(.post(Self.path(activityId) + "/apply-workflow", Body(workflowId: workflowId)))
    }

    // MARK: - Registros

    public func createRecord(_ input: ActivityRecordInput) async throws -> ActivityDetail {
        try await client.send(.post("/activities/records", input))
    }

    public func updateRecord(id: String, _ input: ActivityRecordInput) async throws -> ActivityDetail {
        try await client.send(.put("/activities/records/" + id, input))
    }

    // MARK: - Listas de tarefas

    /// Listas do próprio usuário (a padrão é criada se faltar), com as tarefas em aberto.
    public func taskLists() async throws -> [ActivityTaskList] {
        try await client.send(.get("/task-lists"))
    }

    private struct NameBody: Encodable { let name: String }

    public func createTaskList(name: String) async throws -> ActivityTaskList {
        try await client.send(.post("/task-lists", NameBody(name: name)))
    }

    public func renameTaskList(id: String, name: String) async throws -> ActivityTaskList {
        try await client.send(.put("/task-lists/" + id, NameBody(name: name)))
    }

    /// Nova ordem das listas (as que não são a padrão).
    public func reorderTaskLists(ids: [String]) async throws -> [ActivityTaskList] {
        struct Body: Encodable { let ids: [String] }
        return try await client.send(.patch("/task-lists/reorder", Body(ids: ids)))
    }

    /// As tarefas vão para a lista padrão (que não pode ser excluída: 422 `DEFAULT_LIST`).
    public func deleteTaskList(id: String) async throws {
        try await client.execute(.delete("/task-lists/" + id))
    }

    // MARK: - Títulos tabelados

    public func titleItems(type: ActivityType) async throws -> [ActivityTitleCatalogItem] {
        try await client.send(.get("/activity-title-items/" + type.rawValue))
    }

    private struct TitleBody: Encodable {
        let name: String
        let defaultDescription: String?
    }

    /// Cadastro pelo formulário (quem pode criar o tipo) ou pela Administração.
    public func createTitleItem(type: ActivityType, name: String, defaultDescription: String?) async throws -> ActivityTitleCatalogItem {
        try await client.send(.post("/activity-title-items/" + type.rawValue, TitleBody(name: name, defaultDescription: defaultDescription?.nilIfBlank)))
    }

    public func updateTitleItem(type: ActivityType, id: String, name: String, defaultDescription: String?) async throws -> ActivityTitleCatalogItem {
        try await client.send(.put("/activity-title-items/\(type.rawValue)/\(id)", TitleBody(name: name, defaultDescription: defaultDescription?.nilIfBlank)))
    }

    public func deleteTitleItem(type: ActivityType, id: String) async throws {
        try await client.execute(.delete("/activity-title-items/\(type.rawValue)/\(id)"))
    }

    // MARK: - Feriados

    public func holidays(year: Int) async throws -> [ActivityHoliday] {
        var q = Query()
        q.add("year", year)
        return try await client.send(.get("/holidays", query: q.items))
    }

    public func createHoliday(date: LocalDate, name: String, scope: String, uf: String?, city: String?) async throws -> ActivityHoliday {
        struct Body: Encodable {
            let date: LocalDate
            let name: String
            let scope: String
            let uf: String?
            let city: String?
        }
        return try await client.send(.post("/holidays", Body(date: date, name: name, scope: scope, uf: uf?.nilIfBlank, city: city?.nilIfBlank)))
    }

    public func deleteHoliday(id: String) async throws {
        try await client.execute(.delete("/holidays/" + id))
    }

    // MARK: - iCal

    /// Endereço do feed pessoal (404 em impersonação).
    public func icalFeed() async throws -> ActivityIcalFeed {
        try await client.send(.get("/me/ical-url"))
    }

    /// Gera um novo endereço; o anterior deixa de funcionar.
    public func rotateIcalFeed() async throws -> ActivityIcalFeed {
        try await client.send(.post("/me/ical-url/rotate"))
    }
}
