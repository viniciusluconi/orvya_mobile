package net.orvya.feature.publications.data

import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import net.orvya.kit.ActivityType
import net.orvya.kit.ApiClient
import net.orvya.kit.Endpoint
import net.orvya.kit.Page
import net.orvya.kit.jsonObjectOf
import net.orvya.kit.nilIfBlank
import net.orvya.kit.query

/**
 * Publicações (`/publications`, `/publication-searches`): exige `publications.access` (todos menos Colaborador) e o plano
 * `publications`. Cada método é um endpoint usado pelas telas do web.
 */
class PublicationsService(private val client: ApiClient) {

    // MARK: - Lista

    /** `GET /publications/counts`: contadores das abas e quantidade de pesquisas cadastradas. */
    suspend fun counts(): PublicationCounts = client.send(Endpoint.get("/publications/counts"))

    /** `GET /publications`: uma aba (situação), período e busca (conteúdo, diário ou CNJ com 4+ dígitos), do mais recente. */
    suspend fun list(
        status: PublicationStatus = PublicationStatus.RECEIVED,
        query: String? = null,
        period: PublicationPeriod = PublicationPeriod.ALL,
        limit: Int = 20,
        cursor: String? = null,
    ): Page<Publication> = client.send(
        Endpoint.get(
            "/publications",
            query {
                add("status", status.raw)
                add("q", query.nilIfBlank)
                add("period", period.raw)
                add("limit", limit)
                add("cursor", cursor)
            },
        ),
    )

    // MARK: - Página da publicação

    /** `GET /publications/{id}`: o item da lista, a pesquisa que a capturou e as atividades criadas a partir dela. */
    suspend fun detail(id: String): Publication = client.send(Endpoint.get("/publications/$id"))

    /** `GET /publications/{id}/neighbors`: anterior e próxima na lista de origem (mesma aba, busca e período). */
    suspend fun neighbors(
        id: String,
        status: PublicationStatus,
        query: String? = null,
        period: PublicationPeriod = PublicationPeriod.ALL,
    ): PublicationNeighbors = client.send(
        Endpoint.get(
            "/publications/$id/neighbors",
            query {
                add("status", status.raw)
                add("q", query.nilIfBlank)
                add("period", period.raw)
            },
        ),
    )

    /** `GET /publications/{id}/suggestions`: prazos, audiências e datas que o texto indica. */
    suspend fun suggestions(id: String): List<PublicationSuggestion> =
        client.send<PublicationSuggestionsResponse>(Endpoint.get("/publications/$id/suggestions")).suggestions

    // MARK: - Tratamento

    /** `POST /publications/{id}/link`: vincula a um processo sem concluir (a publicação continua na mesma aba). */
    suspend fun link(id: String, matterId: String): Publication =
        client.send(Endpoint.post("/publications/$id/link", jsonObjectOf("matterId" to matterId)))

    /** `POST /publications/{id}/assign`: conclui no processo, cria as atividades revisadas e aplica o workflow escolhido. */
    suspend fun assign(id: String, input: PublicationAssignInput): PublicationAssignResult =
        client.send(Endpoint.post("/publications/$id/assign", input.toJson()))

    /** `POST /publications/{id}/complete`: conclui (registra no processo vinculado, se houver e for visível). */
    suspend fun complete(id: String): Publication = client.send(Endpoint.post("/publications/$id/complete"))

    /** `POST /publications/{id}/discard`: vai para Dispensadas (pode ser restaurada). */
    suspend fun discard(id: String): Publication = client.send(Endpoint.post("/publications/$id/discard"))

    /** `POST /publications/{id}/restore`: a dispensada volta para Recebidas. */
    suspend fun restore(id: String): Publication = client.send(Endpoint.post("/publications/$id/restore"))

    /** `POST /publications/{id}/exclude`: "Não é do escritório" — apaga o conteúdo e a publicação some do app. */
    suspend fun exclude(id: String): PublicationExcludeResult = client.send(Endpoint.post("/publications/$id/exclude"))

    // MARK: - Importação

    /** `POST /publications/import` com a lista JSON ou o CSV (até 500 publicações). */
    suspend fun importPublications(payload: PublicationImportPayload, searchId: String? = null): PublicationImportResult =
        client.send(Endpoint.post("/publications/import", payload.toJson(searchId)))

    /** Importação de itens já montados (por exemplo, a partir de um formulário). */
    suspend fun importItems(items: List<PublicationImportItem>, searchId: String? = null): PublicationImportResult {
        val values: List<JsonElement> = items.map { item ->
            val o = linkedMapOf<String, JsonElement>("publishedAt" to JsonPrimitive(item.publishedAt), "content" to JsonPrimitive(item.content))
            item.journal?.let { o["journal"] = JsonPrimitive(it) }
            item.cnjNumber?.let { o["cnjNumber"] = JsonPrimitive(it) }
            JsonObject(o)
        }
        return importPublications(PublicationImportPayload.Items(values), searchId)
    }

    // MARK: - Pesquisas em diários

    /** `GET /publication-searches`: nomes pesquisados, uso do limite do plano e provedor. */
    suspend fun searches(): PublicationSearchList = client.send(Endpoint.get("/publication-searches"))

    /** `POST /publication-searches`. Ativar além do limite: `402 PLAN_LIMIT_REACHED`. */
    suspend fun createSearch(input: PublicationSearchInput): PublicationSearch =
        client.send(Endpoint.post("/publication-searches", input))

    /** `PUT /publication-searches/{id}`. */
    suspend fun updateSearch(id: String, input: PublicationSearchInput): PublicationSearch =
        client.send(Endpoint.put("/publication-searches/$id", input))

    /** `DELETE /publication-searches/{id}` (204). */
    suspend fun deleteSearch(id: String) = client.execute(Endpoint.delete("/publication-searches/$id"))

    // MARK: - Atividade avulsa a partir da publicação (módulo Activities)

    /** `GET /task-lists`: listas da pessoa; a padrão recebe as tarefas. */
    suspend fun taskLists(): List<PublicationTaskList> = client.send(Endpoint.get("/task-lists"))

    /** `GET /activity-title-items/{type}`: títulos tabelados do tipo (a atividade avulsa exige um deles). */
    suspend fun titleItems(type: ActivityType): List<PubTitleItem> = client.send(Endpoint.get("/activity-title-items/${type.raw}"))

    /** `POST /activity-title-items/{type}`: cadastro de título pelo formulário (quem pode criar o tipo). */
    suspend fun createTitleItem(type: ActivityType, name: String, defaultDescription: String?): PubTitleItem =
        client.send(
            Endpoint.post(
                "/activity-title-items/${type.raw}",
                jsonObjectOf("name" to name, "defaultDescription" to defaultDescription.nilIfBlank),
            ),
        )

    /** `POST /activities` com `sourcePublicationId`: a atividade fica ligada à publicação sem concluí-la. */
    suspend fun createActivity(input: PublicationStandaloneActivityInput): PublicationStandaloneActivity =
        client.send(Endpoint.post("/activities", input))
}

/** Item de importação JSON (`items[]` de `POST /publications/import`). */
data class PublicationImportItem(
    /** `AAAA-MM-DD`, ISO com fuso ou `DD/MM/AAAA`. */
    val publishedAt: String,
    val journal: String? = null,
    val content: String,
    val cnjNumber: String? = null,
)
