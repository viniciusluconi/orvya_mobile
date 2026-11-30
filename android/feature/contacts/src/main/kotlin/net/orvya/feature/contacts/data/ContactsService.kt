package net.orvya.feature.contacts.data

import java.util.concurrent.TimeUnit
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import net.orvya.kit.ApiClient
import net.orvya.kit.DownloadedFile
import net.orvya.kit.Endpoint
import net.orvya.kit.HttpMethod
import net.orvya.kit.MultipartForm
import net.orvya.kit.OrvyaJson
import net.orvya.kit.get
import net.orvya.kit.isNull
import net.orvya.kit.jsonObjectOf
import net.orvya.kit.stringValue
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.OkHttpClient
import okhttp3.Request

/**
 * Contatos (`backend/app/Modules/Contacts/routes.php`): lista, CRUD, lote, mesclagem, importação, exportação, resumo,
 * abas relacionadas e notificações por e-mail.
 */
internal class ContactsService(private val client: ApiClient) {
    // MARK: Lista

    /** `GET /contacts` (ordem por nome; `limit` 1–200, padrão 25). */
    suspend fun list(filters: ContactFilters = ContactFilters(), cursor: String? = null, limit: Int = 25): ContactsPage {
        val q = filters.query.add("limit", limit).add("cursor", cursor)
        return client.send(Endpoint.get("/contacts", q))
    }

    /** Todos os ids dos resultados ("selecionar todos os resultados" do web, em páginas de 50). */
    suspend fun allIds(filters: ContactFilters, max: Int = 5000): List<String> {
        val ids = mutableListOf<String>()
        var cursor: String? = null
        do {
            val page = list(filters, cursor, 50)
            ids += page.items.map { it.id }
            cursor = page.nextCursor
        } while (cursor != null && ids.size < max)
        return ids
    }

    /** `GET /contacts/export` — planilha XLSX com os filtros da lista (até 20.000; acima, 422 `EXPORT_LIMIT_EXCEEDED`). */
    suspend fun export(filters: ContactFilters = ContactFilters()): DownloadedFile =
        client.download(Endpoint.get("/contacts/export", filters.query), fallbackName = "contatos.xlsx")

    /** `POST /contacts/import` — CSV (≤ 5 MB) no campo `file`. */
    suspend fun importCSV(data: ByteArray, fileName: String = "contatos.csv"): ContactImportResult {
        val form = MultipartForm().addFile("file", data, fileName, "text/csv")
        return client.send(Endpoint.multipart(HttpMethod.POST, "/contacts/import", form))
    }

    // MARK: CRUD

    suspend fun get(id: String): Contact = client.send(Endpoint.get("/contacts/$id"))

    /** `POST /contacts` com `Idempotency-Key` (repetir com a mesma chave não duplica o contato). */
    suspend fun create(input: ContactInput, idempotencyKey: String): Contact =
        client.send(Endpoint.post("/contacts", input.toJson()).withHeaders(mapOf("Idempotency-Key" to idempotencyKey)))

    /** `PUT /contacts/{id}` — devolve o registro sem `canEdit`/`createdByName` (releia o detalhe para as permissões). */
    suspend fun update(id: String, input: ContactInput): Contact = client.send(Endpoint.put("/contacts/$id", input.toJson()))

    /** `DELETE /contacts/{id}` — 409 `CONTACT_HAS_MATTERS` com processo ativo. */
    suspend fun delete(id: String) = client.execute(Endpoint.delete("/contacts/$id"))

    /** `POST /contacts/batch` — até 100 ids por chamada; falhas por item não abortam. */
    suspend fun batch(ids: List<String>, action: ContactBatchAction): ContactBatchResult =
        client.send(Endpoint.post("/contacts/batch", jsonObjectOf("ids" to ids, "action" to action.raw)))

    /** Lote em partes de 100, somando os resultados (como `runIdBatches` do web). */
    suspend fun batchAll(ids: List<String>, action: ContactBatchAction): ContactBatchResult {
        val updated = mutableListOf<String>()
        val failed = mutableListOf<ContactBatchResult.Failure>()
        for (chunk in ids.chunked(100)) {
            val r = batch(chunk, action)
            updated += r.updated
            failed += r.failed
        }
        return ContactBatchResult(updated, failed)
    }

    /** `POST /contacts/merge` — `fieldChoices`: campo → id do contato cujo valor fica. */
    suspend fun merge(keepId: String, mergeIds: List<String>, fieldChoices: Map<String, String>): ContactMergeResult =
        client.send(Endpoint.post("/contacts/merge", jsonObjectOf("keepId" to keepId, "mergeIds" to mergeIds, "fieldChoices" to fieldChoices)))

    // MARK: Abas do detalhe

    suspend fun summary(id: String): ContactSummary = client.send(Endpoint.get("/contacts/$id/summary"))

    suspend fun relatedMatters(id: String): List<ContactMatterRow> = client.send(Endpoint.get("/contacts/$id/related/matters"))

    suspend fun relatedConsultations(id: String): List<ContactConsultationRow> = client.send(Endpoint.get("/contacts/$id/related/consultations"))

    suspend fun relatedDocuments(id: String): List<ContactDocumentRow> = client.send(Endpoint.get("/contacts/$id/related/documents"))

    /** Plano `billing` e `honoraries.access` (senão 403). */
    suspend fun relatedExpenses(id: String): List<ContactExpenseRow> = client.send(Endpoint.get("/contacts/$id/related/expenses"))

    suspend fun relatedHonoraries(id: String): List<ContactHonoraryRow> = client.send(Endpoint.get("/contacts/$id/related/honoraries"))

    // MARK: Notificações ao cliente

    suspend fun notifications(id: String): List<ContactNotification> = client.send(Endpoint.get("/contacts/$id/notifications"))

    /** `POST /contacts/{id}/notifications` — 422 `email` quando já existe o mesmo tipo para o e-mail. */
    suspend fun addNotification(id: String, type: String, email: String): ContactNotification =
        client.send(Endpoint.post("/contacts/$id/notifications", jsonObjectOf("type" to type, "email" to email.trim().lowercase())))

    suspend fun removeNotification(id: String, notificationId: String) =
        client.execute(Endpoint.delete("/contacts/$id/notifications/$notificationId"))
}

/** Consulta de CEP no ViaCEP (API pública, chamada direto do aparelho como o web faz no navegador; só o CEP sai do app). */
internal class ContactsCEPLookup(
    private val base: HttpUrl = "https://viacep.com.br/ws/".toHttpUrl(),
    private val http: OkHttpClient = OkHttpClient.Builder().callTimeout(10, TimeUnit.SECONDS).build(),
) {
    /** Endereço do CEP, ou `null` (CEP incompleto, inexistente ou falha de rede — falha silenciosa, como no web). */
    suspend fun lookup(cep: String): ContactCEPResult? {
        val digits = cep.filter { it.isDigit() }
        if (digits.length != 8) return null
        val url = base.newBuilder().addPathSegment(digits).addPathSegment("json").build()
        return withContext(Dispatchers.IO) {
            runCatching {
                http.newCall(Request.Builder().url(url).header("Accept", "application/json").build()).execute().use { response ->
                    if (!response.isSuccessful) return@use null
                    val body = OrvyaJson.parseToJsonElement(response.body?.string().orEmpty()) as? JsonObject ?: return@use null
                    if (!body["erro"].isNull) return@use null
                    ContactCEPResult(
                        street = body["logradouro"].stringValue ?: "",
                        district = body["bairro"].stringValue ?: "",
                        city = body["localidade"].stringValue ?: "",
                        state = body["uf"].stringValue ?: "",
                    )
                }
            }.getOrNull()
        }
    }
}

/** Lista de textos como JSON (para os corpos montados à mão). */
internal fun jsonStrings(values: List<String>): JsonArray = JsonArray(values.map { JsonPrimitive(it) })
