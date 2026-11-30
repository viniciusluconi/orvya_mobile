package net.orvya.feature.contacts.data

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import net.orvya.kit.ApiClient
import net.orvya.kit.DownloadedFile
import net.orvya.kit.Endpoint
import net.orvya.kit.HttpMethod
import net.orvya.kit.MultipartForm
import net.orvya.kit.Page
import net.orvya.kit.jsonObjectOf

/** Documentos e modelos (`backend/app/Modules/Documents/routes.php`). */
internal class DocumentsService(private val client: ApiClient) {
    // MARK: Lista e detalhe

    /** `GET /documents` (padrão 25 por página). */
    suspend fun list(filters: DocumentFilters = DocumentFilters(), cursor: String? = null, limit: Int = 25): Page<DocumentRecord> {
        val q = filters.query.add("limit", limit).add("cursor", cursor)
        return client.send(Endpoint.get("/documents", q))
    }

    /** Todos os resultados (seleção "todos os resultados" do lote; páginas de 30 como no web). */
    suspend fun all(filters: DocumentFilters, max: Int = 3000): List<DocumentRecord> {
        val items = mutableListOf<DocumentRecord>()
        var cursor: String? = null
        do {
            val page = list(filters, cursor, 30)
            items += page.items
            cursor = page.nextCursor
        } while (cursor != null && items.size < max)
        return items
    }

    suspend fun get(id: String): DocumentRecord = client.send(Endpoint.get("/documents/$id"))

    // MARK: Criação

    /** `POST /documents` (multipart): até 20 arquivos de 25 MB, ~29 MB no total; devolve um documento por arquivo. */
    suspend fun upload(files: List<DocumentUploadFile>, description: String, links: DocumentLinks = DocumentLinks()): List<DocumentRecord> {
        val form = MultipartForm()
        for (f in files) form.addFile("files", f.data, f.fileName, f.mimeType)
        form.add("description", description.trim())
        form.add("matterId", links.matterId)
        form.add("consultationId", links.consultationId)
        form.add("contactId", links.contactId)
        form.add("responsibleId", links.responsibleId)
        form.add("shareWithClient", links.shareWithClient?.let { if (it) "true" else "false" })
        return client.send(Endpoint.multipart(HttpMethod.POST, "/documents", form))
    }

    /** `POST /documents/link` (sem esquema vira https://). */
    suspend fun createLink(input: DocumentLinkInput): DocumentRecord = client.send(
        Endpoint.post(
            "/documents/link",
            jsonObjectOf(
                "url" to input.url, "description" to input.description, "matterId" to input.links.matterId,
                "consultationId" to input.links.consultationId, "contactId" to input.links.contactId,
                "responsibleId" to input.links.responsibleId, "shareWithClient" to input.links.shareWithClient,
            ),
        ),
    )

    /** `POST /documents/draft` — documento padrão em HTML (não compartilhado), sem modelo. */
    suspend fun createDraft(description: String, contentHtml: String, links: DocumentLinks = DocumentLinks()): DocumentRecord = client.send(
        Endpoint.post(
            "/documents/draft",
            jsonObjectOf(
                "description" to description, "contentHtml" to contentHtml, "matterId" to links.matterId,
                "consultationId" to links.consultationId, "contactId" to links.contactId, "responsibleId" to links.responsibleId,
            ),
        ),
    )

    /** `POST /documents/from-template` — documento padrão HTML a partir de modelo HTML (422 `DOCX_TEMPLATE` para Word). */
    suspend fun createFromTemplate(
        templateId: String,
        clientId: String,
        title: String,
        matterId: String? = null,
        consultationId: String? = null,
        responsibleId: String? = null,
        contentHtml: String? = null,
    ): DocumentRecord = client.send(
        Endpoint.post(
            "/documents/from-template",
            jsonObjectOf(
                "templateId" to templateId, "clientId" to clientId, "title" to title, "matterId" to matterId,
                "consultationId" to consultationId, "responsibleId" to responsibleId, "contentHtml" to contentHtml,
            ),
        ),
    )

    /** `POST /documents/generated` — gera DOCX/PDF pelo serviço de documentos (503 `ENGINE_UNAVAILABLE` fora do ar). */
    suspend fun generate(input: DocumentGenerateInput): DocumentRecord = client.send(Endpoint.post("/documents/generated", input.toJson()))

    // MARK: Edição

    /** `PUT /documents/{id}`. */
    suspend fun update(id: String, patch: DocumentUpdate): DocumentRecord = client.send(Endpoint.put("/documents/$id", patch.toJson()))

    /** `POST /documents/{id}/file` — substitui o arquivo (1 arquivo ≤ 25 MB) com os campos de edição. */
    suspend fun replaceFile(id: String, file: DocumentUploadFile, patch: DocumentUpdate = DocumentUpdate()): DocumentRecord {
        val form = MultipartForm().addFile("file", file.data, file.fileName, file.mimeType)
        for ((k, v) in patch.multipartFields) form.add(k, v)
        return client.send(Endpoint.multipart(HttpMethod.POST, "/documents/$id/file", form))
    }

    suspend fun delete(id: String) = client.execute(Endpoint.delete("/documents/$id"))

    /** `POST /documents/batch` — até 100 ids; `failed` traz os ids que não mudaram. */
    suspend fun batch(ids: List<String>, action: DocumentBatchAction, responsibleId: String? = null): DocumentBatchResult =
        client.send(Endpoint.post("/documents/batch", jsonObjectOf("ids" to ids, "action" to action.raw, "responsibleId" to responsibleId)))

    /** Lote em partes de 100, somando os resultados. */
    suspend fun batchAll(ids: List<String>, action: DocumentBatchAction, responsibleId: String? = null): DocumentBatchResult {
        val updated = mutableListOf<String>()
        val failed = mutableListOf<String>()
        for (chunk in ids.chunked(100)) {
            val r = batch(chunk, action, responsibleId)
            updated += r.updated
            failed += r.failed
        }
        return DocumentBatchResult(updated, failed)
    }

    // MARK: Arquivos

    /** `GET /documents/{id}/download` — arquivo do armazenamento; documento padrão HTML sai como PDF. (LINK: abrir `url`.) */
    suspend fun download(id: String, fallbackName: String = "arquivo"): DownloadedFile =
        client.download(Endpoint.get("/documents/$id/download"), fallbackName)

    /** `GET /documents/{id}/export?format=pdf|docx` — só documentos padrão (422 `DOCUMENT_NOT_STANDARD`/`FORMAT_UNAVAILABLE`). */
    suspend fun export(id: String, format: String = "pdf", fallbackName: String = "documento"): DownloadedFile =
        client.download(Endpoint.get("/documents/$id/export", listOf("format" to format)), "$fallbackName.$format")

    /** Arquivo para abrir/baixar, pela mesma regra do `openDocument` do web (padrão HTML → PDF exportado). */
    suspend fun file(d: DocumentRecord): DownloadedFile =
        if (d.isStandardHTML) export(d.id, "pdf", d.description) else download(d.id, d.fileName ?: "arquivo")

    // MARK: Modelos

    suspend fun templates(): List<DocumentTemplate> = client.send(Endpoint.get("/document-templates"))

    suspend fun template(id: String): DocumentTemplate = client.send(Endpoint.get("/document-templates/$id"))

    suspend fun templateVariables(): List<DocumentTemplateVariableGroup> = client.send(Endpoint.get("/document-templates/variables"))

    suspend fun docxVariables(): List<DocumentDocxVariableGroup> = client.send(Endpoint.get("/document-templates/docx-variables"))

    suspend fun capabilities(): DocumentCapabilities = client.send(Endpoint.get("/document-templates/capabilities"))

    /** `POST /document-templates/generated-title` — título calculado com as variáveis do nome do arquivo. */
    suspend fun previewTitle(input: DocumentGenerateInput): String {
        val r: JsonObject = client.send(Endpoint.post("/document-templates/generated-title", input.toJson()))
        return (r["title"] as? JsonPrimitive)?.content ?: ""
    }

    /** `POST /document-templates/{id}/render` — HTML preenchido para o documento padrão. */
    suspend fun render(templateId: String, matterId: String?, consultationId: String?, clientId: String?): DocumentRendered = client.send(
        Endpoint.post(
            "/document-templates/$templateId/render",
            jsonObjectOf("matterId" to matterId, "consultationId" to consultationId, "clientId" to clientId),
        ),
    )

    /** `POST /document-templates/validate` (admin) — variáveis do .docx (≤ 10 MB; mais de 30 próprias → 422). */
    suspend fun inspectDocx(file: DocumentUploadFile): DocumentDocxInspection {
        val form = MultipartForm().addFile("file", file.data, file.fileName, file.mimeType)
        return client.send(Endpoint.multipart(HttpMethod.POST, "/document-templates/validate", form))
    }

    /** `POST /document-templates/docx` ou `POST /document-templates/{id}/docx` (admin; arquivo opcional na edição). */
    suspend fun saveDocxTemplate(
        id: String? = null,
        title: String,
        fileName: String,
        customVariables: List<DocumentTemplate.CustomVariable>,
        file: DocumentUploadFile?,
    ): DocumentTemplate {
        val form = MultipartForm()
        if (file != null) form.addFile("file", file.data, file.fileName, file.mimeType)
        form.add("title", title.trim())
        form.add("fileName", fileName.trim())
        // Chaves em ordem alfabética, como o codificador do iOS.
        val json = JsonArray(customVariables.map { jsonOf("label" to JsonPrimitive(it.label), "name" to JsonPrimitive(it.name)) })
        form.add("customVariables", json.toString())
        val path = id?.let { "/document-templates/$it/docx" } ?: "/document-templates/docx"
        return client.send(Endpoint.multipart(HttpMethod.POST, path, form))
    }

    /** `POST /document-templates` / `PUT /document-templates/{id}` (admin) — modelo HTML. */
    suspend fun saveHTMLTemplate(id: String? = null, title: String, contentHtml: String): DocumentTemplate {
        val body = jsonObjectOf("title" to title.trim(), "contentHtml" to contentHtml)
        return if (id != null) client.send(Endpoint.put("/document-templates/$id", body)) else client.send(Endpoint.post("/document-templates", body))
    }

    /** `POST /document-templates/order` (admin) — todos os ids, na nova ordem. */
    suspend fun reorderTemplates(ids: List<String>) = client.execute(Endpoint.post("/document-templates/order", jsonObjectOf("ids" to ids)))

    suspend fun duplicateTemplate(id: String): DocumentTemplate = client.send(Endpoint.post("/document-templates/$id/duplicate"))

    suspend fun deleteTemplate(id: String) = client.execute(Endpoint.delete("/document-templates/$id"))

    /** `GET /document-templates/{id}/download` — DOCX original ou convertido do HTML. */
    suspend fun downloadTemplate(id: String, fallbackName: String = "modelo.docx"): DownloadedFile =
        client.download(Endpoint.get("/document-templates/$id/download"), fallbackName)
}
