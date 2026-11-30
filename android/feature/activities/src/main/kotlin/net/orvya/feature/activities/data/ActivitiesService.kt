package net.orvya.feature.activities.data

import java.net.URLEncoder
import java.time.LocalDate
import net.orvya.kit.ActivityType
import net.orvya.kit.ApiClient
import net.orvya.kit.DownloadedFile
import net.orvya.kit.Endpoint
import net.orvya.kit.HttpMethod
import net.orvya.kit.MultipartForm
import net.orvya.kit.Page
import net.orvya.kit.RequestBody
import net.orvya.kit.iso
import net.orvya.kit.jsonObjectOf
import net.orvya.kit.nilIfBlank
import net.orvya.kit.query
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/** Atividades, listas de tarefas, títulos tabelados, feriados e feed iCal (`backend/app/Modules/{Activities,Ical,Me}`). */
class ActivitiesService(private val client: ApiClient) {
    private fun path(id: String): String = "/activities/" + URLEncoder.encode(id, "UTF-8").replace("+", "%20")

    // MARK: - Consultas

    /** `GET /activities` paginado por cursor (`view=list`). */
    suspend fun list(query: ActivityListQuery): Page<Activity> =
        client.send(Endpoint.get("/activities", query.copy(view = "list").queryItems))

    /** `GET /activities?view=calendar`: o intervalo inteiro, até 3.000 itens (`truncated` acima disso). */
    suspend fun calendar(query: ActivityListQuery): ActivityCalendarPage =
        client.send(Endpoint.get("/activities", query.copy(view = "calendar", cursor = null, limit = null).queryItems))

    suspend fun detail(id: String): ActivityDetail = client.send(Endpoint.get(path(id)))

    /** Lixeira: excluídas nos últimos 30 dias (o não coordenador só vê as que criou). */
    suspend fun trash(): Page<Activity> = client.send(Endpoint.get("/activities/trash"))

    /** Planilha `atividades-AAAAMMDD-HHmm.xlsx` com os mesmos filtros da lista. */
    suspend fun exportSpreadsheet(query: ActivityListQuery): DownloadedFile =
        client.download(Endpoint.get("/activities/export", query.copy(cursor = null, limit = null).queryItems), "atividades.xlsx")

    /** PDF das atividades filtradas. */
    suspend fun printPDF(query: ActivityListQuery): DownloadedFile =
        client.download(Endpoint.get("/activities/print", query.copy(cursor = null, limit = null).queryItems), "atividades.pdf")

    /** Últimos 30 comentários e menções nas atividades em que a pessoa está envolvida. */
    suspend fun recentComments(): List<ActivityRecentComment> = client.send(Endpoint.get("/comments/recent"))

    // MARK: - Criação e edição

    suspend fun create(input: ActivityInput): ActivityDetail = client.send(Endpoint.post("/activities", input.toJson()))

    /**
     * Edição com controle de versão: `If-Match: <version>` (409 `VERSION_CONFLICT` quando outra pessoa alterou).
     * `following` aplica também às próximas ocorrências da série.
     */
    suspend fun update(id: String, input: ActivityInput, version: Int, following: Boolean = false): ActivityDetail {
        val endpoint = Endpoint(
            HttpMethod.PUT, path(id),
            query = listOf("scope" to if (following) "following" else "this"),
            body = RequestBody.encode(input.copy(type = null).toJson()),
            headers = mapOf("If-Match" to "$version"),
        )
        return client.send(endpoint)
    }

    /** Salva só as observações (o servidor mescla o restante do registro). */
    suspend fun updateDescription(id: String, description: String?, version: Int): ActivityDetail {
        val body = JsonObject(mapOf("description" to (description?.let { JsonPrimitive(it) } ?: JsonNull)))
        val endpoint = Endpoint(
            HttpMethod.PUT, path(id),
            query = listOf("scope" to "this"),
            body = RequestBody.encode(body),
            headers = mapOf("If-Match" to "$version"),
        )
        return client.send(endpoint)
    }

    /** Responsável, prioridade ou data (`PATCH …/quick`). Em evento e audiência, `dueDate` desloca o início mantendo a hora. */
    suspend fun quick(id: String, patch: ActivityQuickPatch): ActivityDetail =
        client.send(Endpoint.patch(path(id) + "/quick", patch.toJson()))

    suspend fun reschedule(id: String, preset: ActivityReschedulePreset): ActivityDetail {
        val body = when (preset) {
            ActivityReschedulePreset.Tomorrow -> jsonObjectOf("preset" to "TOMORROW")
            ActivityReschedulePreset.NextMonday -> jsonObjectOf("preset" to "NEXT_MONDAY")
            ActivityReschedulePreset.None -> jsonObjectOf("preset" to "NONE")
            is ActivityReschedulePreset.Date -> jsonObjectOf("preset" to "DATE", "date" to preset.date.iso)
        }
        return client.send(Endpoint.post(path(id) + "/reschedule", body))
    }

    /** Mesma regra de `rescheduleActivity` do web: com hora, `quick { startAt }`; sem hora, `reschedule DATE`. */
    suspend fun reschedule(id: String, day: LocalDate, startAt: java.time.Instant?): ActivityDetail {
        if (startAt != null) return quick(id, ActivityQuickPatch(startAt = startAt))
        return reschedule(id, ActivityReschedulePreset.Date(day))
    }

    // MARK: - Situação

    /** Conclui com resultado opcional; com arquivos vai em multipart, com a chave de idempotência. */
    suspend fun complete(id: String, result: String?, files: List<ActivityUploadFile> = emptyList(), idempotencyKey: String? = null): ActivityDetail =
        close(id, "complete", result, null, files, idempotencyKey)

    /** Cancela com motivo opcional; `sourceMovementId` quando o cancelamento vem da sugestão de audiência. */
    suspend fun cancel(
        id: String,
        reason: String?,
        sourceMovementId: String? = null,
        files: List<ActivityUploadFile> = emptyList(),
        idempotencyKey: String? = null,
    ): ActivityDetail = close(id, "cancel", reason, sourceMovementId, files, idempotencyKey)

    private suspend fun close(
        id: String,
        action: String,
        result: String?,
        sourceMovementId: String?,
        files: List<ActivityUploadFile>,
        idempotencyKey: String?,
    ): ActivityDetail {
        val text = result.nilIfBlank
        val path = path(id) + "/" + action
        if (files.isEmpty()) {
            return client.send(Endpoint.post(path, jsonObjectOf("result" to text, "sourceMovementId" to sourceMovementId)))
        }
        val form = MultipartForm()
        form.add("result", text)
        form.add("sourceMovementId", sourceMovementId)
        files.forEach { form.addFile("files", it.data, it.name, it.mimeType) }
        val headers = idempotencyKey?.let { mapOf("Idempotency-Key" to it) } ?: emptyMap()
        return client.send(Endpoint.multipart(HttpMethod.POST, path, form, headers))
    }

    suspend fun reopen(id: String): ActivityDetail = client.send(Endpoint.post(path(id) + "/reopen"))

    /** Exclui (lixeira por 30 dias). `following` exclui também as próximas ocorrências da série. */
    suspend fun delete(id: String, following: Boolean = false): ActivityDeleteResult =
        client.send(Endpoint(HttpMethod.DELETE, path(id), query = listOf("scope" to if (following) "following" else "this")))

    suspend fun restore(id: String): ActivityDetail = client.send(Endpoint.post(path(id) + "/restore"))

    // MARK: - Anexos

    suspend fun uploadAttachments(id: String, files: List<ActivityUploadFile>): List<ActivityAttachment> {
        val form = MultipartForm()
        files.forEach { form.addFile("files", it.data, it.name, it.mimeType) }
        return client.send(Endpoint.multipart(HttpMethod.POST, path(id) + "/attachments", form))
    }

    suspend fun downloadAttachment(activityId: String, attachment: ActivityAttachment): DownloadedFile =
        client.download(Endpoint.get(path(activityId) + "/attachments/" + attachment.id), attachment.fileName)

    /** Remove o anexo e devolve os que ficaram. */
    suspend fun deleteAttachment(activityId: String, attachmentId: String): List<ActivityAttachment> =
        client.send(Endpoint.delete(path(activityId) + "/attachments/" + attachmentId))

    // MARK: - Checklists

    suspend fun checklists(activityId: String): List<ActivityChecklist> = client.send(Endpoint.get(path(activityId) + "/checklists"))

    private fun checklistBody(title: String, items: List<ActivityChecklistItem>) =
        JsonObject(mapOf("title" to JsonPrimitive(title), "items" to JsonArray(items.map { it.toJson() })))

    suspend fun addChecklist(activityId: String, title: String, items: List<ActivityChecklistItem> = emptyList()): ActivityChecklist =
        client.send(Endpoint.post(path(activityId) + "/checklists", checklistBody(title, items)))

    /** Substitui o título e os itens (item sem id ganha um novo no servidor). */
    suspend fun updateChecklist(activityId: String, checklistId: String, title: String, items: List<ActivityChecklistItem>): ActivityChecklist =
        client.send(Endpoint.put(path(activityId) + "/checklists/" + checklistId, checklistBody(title, items)))

    /** Marca ou desmarca um item (`done` ausente inverte). */
    suspend fun toggleChecklistItem(activityId: String, checklistId: String, itemId: String, done: Boolean?): ActivityChecklist =
        client.send(Endpoint.patch(path(activityId) + "/checklists/$checklistId/items/$itemId", jsonObjectOf("done" to done)))

    suspend fun deleteChecklist(activityId: String, checklistId: String) =
        client.execute(Endpoint.delete(path(activityId) + "/checklists/" + checklistId))

    // MARK: - Comentários e histórico

    suspend fun comments(activityId: String): List<ActivityComment> = client.send(Endpoint.get(path(activityId) + "/comments"))

    /** Texto com `@Nome` e os ids mencionados (só membros ativos recebem o aviso). */
    suspend fun addComment(activityId: String, text: String, mentions: List<String>): ActivityComment =
        client.send(Endpoint.post(path(activityId) + "/comments", jsonObjectOf("text" to text, "mentions" to mentions)))

    suspend fun history(activityId: String): List<ActivityComment> = client.send(Endpoint.get(path(activityId) + "/history"))

    /** Gera as atividades de um fluxo de trabalho a partir desta (plano `workflows`). */
    suspend fun applyWorkflow(activityId: String, workflowId: String): ActivityWorkflowResult =
        client.send(Endpoint.post(path(activityId) + "/apply-workflow", jsonObjectOf("workflowId" to workflowId)))

    // MARK: - Registros

    suspend fun createRecord(input: ActivityRecordInput): ActivityDetail = client.send(Endpoint.post("/activities/records", input.toJson()))

    suspend fun updateRecord(id: String, input: ActivityRecordInput): ActivityDetail =
        client.send(Endpoint.put("/activities/records/$id", input.toJson()))

    // MARK: - Listas de tarefas

    /** Listas do próprio usuário (a padrão é criada se faltar), com as tarefas em aberto. */
    suspend fun taskLists(): List<ActivityTaskList> = client.send(Endpoint.get("/task-lists"))

    suspend fun createTaskList(name: String): ActivityTaskList = client.send(Endpoint.post("/task-lists", jsonObjectOf("name" to name)))

    suspend fun renameTaskList(id: String, name: String): ActivityTaskList =
        client.send(Endpoint.put("/task-lists/$id", jsonObjectOf("name" to name)))

    /** Nova ordem das listas (as que não são a padrão). */
    suspend fun reorderTaskLists(ids: List<String>): List<ActivityTaskList> =
        client.send(Endpoint.patch("/task-lists/reorder", jsonObjectOf("ids" to ids)))

    /** As tarefas vão para a lista padrão (que não pode ser excluída: 422 `DEFAULT_LIST`). */
    suspend fun deleteTaskList(id: String) = client.execute(Endpoint.delete("/task-lists/$id"))

    // MARK: - Títulos tabelados

    suspend fun titleItems(type: ActivityType): List<ActivityTitleCatalogItem> = client.send(Endpoint.get("/activity-title-items/${type.raw}"))

    /** Cadastro pelo formulário (quem pode criar o tipo) ou pela Administração. */
    suspend fun createTitleItem(type: ActivityType, name: String, defaultDescription: String?): ActivityTitleCatalogItem =
        client.send(Endpoint.post("/activity-title-items/${type.raw}", jsonObjectOf("name" to name, "defaultDescription" to defaultDescription.nilIfBlank)))

    suspend fun updateTitleItem(type: ActivityType, id: String, name: String, defaultDescription: String?): ActivityTitleCatalogItem =
        client.send(Endpoint.put("/activity-title-items/${type.raw}/$id", jsonObjectOf("name" to name, "defaultDescription" to defaultDescription.nilIfBlank)))

    suspend fun deleteTitleItem(type: ActivityType, id: String) = client.execute(Endpoint.delete("/activity-title-items/${type.raw}/$id"))

    // MARK: - Feriados

    suspend fun holidays(year: Int): List<ActivityHoliday> = client.send(Endpoint.get("/holidays", query { add("year", year) }))

    suspend fun createHoliday(date: LocalDate, name: String, scope: String, uf: String?, city: String?): ActivityHoliday =
        client.send(
            Endpoint.post(
                "/holidays",
                jsonObjectOf("date" to date.iso, "name" to name, "scope" to scope, "uf" to uf.nilIfBlank, "city" to city.nilIfBlank),
            ),
        )

    suspend fun deleteHoliday(id: String) = client.execute(Endpoint.delete("/holidays/$id"))

    // MARK: - iCal

    /** Endereço do feed pessoal (404 em impersonação). */
    suspend fun icalFeed(): ActivityIcalFeed = client.send(Endpoint.get("/me/ical-url"))

    /** Gera um novo endereço; o anterior deixa de funcionar. */
    suspend fun rotateIcalFeed(): ActivityIcalFeed = client.send(Endpoint.post("/me/ical-url/rotate"))
}
