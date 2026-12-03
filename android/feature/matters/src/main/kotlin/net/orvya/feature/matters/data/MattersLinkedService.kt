package net.orvya.feature.matters.data

import net.orvya.kit.ApiClient
import net.orvya.kit.DownloadedFile
import net.orvya.kit.Endpoint
import net.orvya.kit.HttpMethod
import net.orvya.kit.MultipartForm
import net.orvya.kit.Page
import net.orvya.kit.jsonObjectOf
import net.orvya.kit.nilIfBlank
import net.orvya.kit.query

/**
 * Endpoints de outros módulos usados dentro do processo (atividades, documentos, atendimentos, honorários e despesas,
 * documentos das partes), sempre filtrados ou vinculados ao processo.
 */
class MattersLinkedService(private val client: ApiClient) {

    // MARK: - Atividades (aba Atividades e "Adicionar" do processo)

    /** `GET /activities?matterId=` com os filtros da aba (inclui os registros). */
    suspend fun activities(matterId: String, filter: MatterActivityQuery, limit: Int = 30, cursor: String? = null): Page<MatterActivityRow> =
        client.send(
            Endpoint.get(
                "/activities",
                query {
                    add("matterId", matterId)
                    add("status", filter.status)
                    add("types", filter.type)
                    add("priority", filter.priority)
                    add("from", filter.from)
                    add("to", filter.to)
                    add("q", filter.q.nilIfBlank)
                    add("sort", filter.sort)
                    add("limit", limit)
                    add("cursor", cursor)
                },
            ),
        )

    /** Títulos tabelados do tipo (o servidor exige `titleItemId` na criação). */
    suspend fun titleItems(type: String): List<MatterActivityTitleItem> = client.send(Endpoint.get("/activity-title-items/$type"))

    /** Cadastra um título na tabela do tipo (admin ou quem pode criar o tipo). */
    suspend fun createTitleItem(type: String, name: String): MatterActivityTitleItem =
        client.send(Endpoint.post("/activity-title-items/$type", jsonObjectOf("name" to name)))

    /** Listas de tarefas do usuário (a tarefa exige uma; o servidor cria a padrão se faltar). */
    suspend fun taskLists(): List<MatterTaskList> = client.send(Endpoint.get("/task-lists"))

    /** `POST /activities` (403 para colaborador em prazo/audiência). */
    suspend fun createActivity(input: MatterActivityInput): MatterActivityCreated = client.send(Endpoint.post("/activities", input.toJson()))

    /** Registro do processo (`POST /activities/records`). */
    suspend fun createRecord(input: MatterRecordInput): MatterActivityCreated = client.send(Endpoint.post("/activities/records", input.toJson()))

    /** Cancela a audiência apontada pela sugestão do andamento. */
    suspend fun cancelActivity(id: String, sourceMovementId: String?) =
        client.execute(Endpoint.post("/activities/$id/cancel", jsonObjectOf("sourceMovementId" to sourceMovementId)))

    suspend fun deleteActivity(id: String) = client.execute(Endpoint.delete("/activities/$id"))

    // MARK: - Documentos (aba Documentos)

    suspend fun documents(matterId: String, q: String?, kind: String?, limit: Int = 30, cursor: String? = null): Page<MatterDocumentRow> =
        client.send(
            Endpoint.get(
                "/documents",
                query {
                    add("matterId", matterId)
                    add("q", q.nilIfBlank)
                    add("kind", kind)
                    add("limit", limit)
                    add("cursor", cursor)
                },
            ),
        )

    /** Envio de arquivos (multipart; um documento por arquivo, tudo ou nada). */
    suspend fun uploadDocuments(form: MultipartForm): List<MatterDocumentRow> =
        client.send(Endpoint.multipart(HttpMethod.POST, "/documents", form))

    suspend fun createLink(url: String, description: String, matterId: String, responsibleId: String?, shareWithClient: Boolean): MatterDocumentRow =
        client.send(
            Endpoint.post(
                "/documents/link",
                jsonObjectOf("url" to url, "description" to description, "matterId" to matterId, "responsibleId" to responsibleId, "shareWithClient" to shareWithClient),
            ),
        )

    suspend fun deleteDocument(id: String) = client.execute(Endpoint.delete("/documents/$id"))

    /** Arquivo do documento (FILE/STANDARD; o HTML padrão sai em PDF). */
    suspend fun downloadDocument(id: String, fallbackName: String = "documento"): DownloadedFile =
        client.download(Endpoint.get("/documents/$id/download"), fallbackName)

    suspend fun templates(): List<MatterDocumentTemplate> = client.send(Endpoint.get("/document-templates"))

    suspend fun templateCapabilities(): MatterDocumentCapabilities = client.send(Endpoint.get("/document-templates/capabilities"))

    /** Gera o documento pelo modelo (DOCX ou PDF) já vinculado ao processo. */
    suspend fun generateDocument(input: MatterGenerateDocumentInput): MatterDocumentRow =
        client.send(Endpoint.post("/documents/generated", input.toJson()))

    // MARK: - Atendimentos do processo

    suspend fun consultations(matterId: String, limit: Int = 20, cursor: String? = null): Page<MatterConsultationRow> =
        client.send(Endpoint.get("/consultations", query { add("matterId", matterId); add("status", "ALL"); add("limit", limit); add("cursor", cursor) }))

    suspend fun createConsultation(input: MatterConsultationInput): MatterCreatedRef = client.send(Endpoint.post("/consultations", input.toJson()))

    /** Dados do atendimento para cadastrar o processo a partir dele. */
    suspend fun convertConsultation(id: String, type: String): MatterConsultationPrefill =
        client.send(Endpoint.post("/consultations/$id/convert", jsonObjectOf("type" to type)))

    /** Nome do contato (pré-preenchimento do cliente pelo contato). */
    suspend fun contact(id: String): MatterNamedRef = client.send(Endpoint.get("/contacts/$id"))

    suspend fun deleteConsultation(id: String) = client.execute(Endpoint.delete("/consultations/$id"))

    // MARK: - Honorários e despesas (honoraries.access + plano billing)

    suspend fun honoraries(matterId: String, limit: Int = 30, cursor: String? = null): Page<MatterHonoraryRow> =
        client.send(Endpoint.get("/honoraries", query { add("matterId", matterId); add("limit", limit); add("cursor", cursor) }))

    suspend fun expenses(matterId: String, limit: Int = 30, cursor: String? = null): Page<MatterExpenseRow> =
        client.send(Endpoint.get("/expenses", query { add("matterId", matterId); add("limit", limit); add("cursor", cursor) }))

    suspend fun createHonorary(input: MatterHonoraryInput): List<MatterHonoraryRow> = client.send(Endpoint.post("/honoraries", input.toJson()))

    suspend fun updateHonorary(id: String, input: MatterHonoraryUpdate): MatterHonoraryRow =
        client.send(Endpoint.put("/honoraries/$id", input.toJson()))

    /** Só a faturar (`409 HONORARY_BILLED`). */
    suspend fun deleteHonorary(id: String) = client.execute(Endpoint.delete("/honoraries/$id"))

    suspend fun createExpense(input: MatterExpenseInput): List<MatterExpenseRow> = client.send(Endpoint.post("/expenses", input.toJson()))

    suspend fun updateExpense(id: String, input: MatterExpenseUpdate): MatterExpenseRow = client.send(Endpoint.put("/expenses/$id", input.toJson()))

    suspend fun deleteExpense(id: String) = client.execute(Endpoint.delete("/expenses/$id"))

    // MARK: - Documentos das partes

    /** CPF/CNPJ dos contatos das partes numa consulta só (`GET /contacts?ids=a,b&limit=200`). */
    suspend fun contactDocuments(ids: List<String>): List<MatterContactDocuments> {
        if (ids.isEmpty()) return emptyList()
        val page: MatterContactDocumentsPage = client.send(Endpoint.get("/contacts", query { add("ids", ids.joinToString(",")); add("limit", 200) }))
        return page.items
    }

    companion object {
        /** Monta o formulário do envio (os arquivos entram com `addFiles("files", ...)`). */
        fun uploadForm(description: String, matterId: String, contactId: String?, responsibleId: String?, shareWithClient: Boolean): MultipartForm =
            MultipartForm()
                .add("description", description)
                .add("matterId", matterId)
                .add("contactId", contactId)
                .add("responsibleId", responsibleId)
                .add("shareWithClient", if (shareWithClient) "true" else "false")
    }
}
