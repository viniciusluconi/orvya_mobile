package net.orvya.feature.publications.data

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonPrimitive
import net.orvya.kit.ApiClient
import net.orvya.kit.Endpoint
import net.orvya.kit.Page
import net.orvya.kit.jsonObjectOf
import net.orvya.kit.query

/**
 * Busca de processos automática e Monitor de buscas (`/lawsuit-monitors`). Escritas exigem `records.create` e o plano
 * `lawsuitSearch`; gerenciar (pausar, retomar, remover, repetir) é do criador ou do coordenador.
 */
class LawsuitSearchService(private val client: ApiClient) {

    /** `GET /lawsuit-monitors`: uma aba do Monitor (individuais, por OAB ou vínculos), com situação e busca por CNJ/OAB. */
    suspend fun list(
        group: LawsuitSearchGroup,
        status: LawsuitSearchStatusFilter? = null,
        query: String? = null,
        limit: Int = 25,
        cursor: String? = null,
    ): Page<LawsuitSearch> = client.send(
        Endpoint.get(
            "/lawsuit-monitors",
            query {
                add("mode", group.raw)
                if (group != LawsuitSearchGroup.LINKS) add("status", status?.raw)
                add("q", query?.trim()?.take(40))
                add("limit", limit)
                add("cursor", cursor)
            },
        ),
    )

    /** `GET /lawsuit-monitors/{id}`: a busca com uma página dos resultados (30, 60 ou 100 por página). */
    suspend fun detail(id: String, cursor: String? = null, limit: Int = 30): LawsuitSearch =
        client.send(Endpoint.get("/lawsuit-monitors/$id", query { add("cursor", cursor); add("limit", limit) }))

    /** `GET /lawsuit-monitors/quota`: vagas de monitoramento (CNJs distintos acompanhados). */
    suspend fun quota(): LawsuitMonitorQuota = client.send(Endpoint.get("/lawsuit-monitors/quota"))

    /** `GET /lawsuit-monitors/catalog`: fontes da busca por tribunal ou fonte, com a disponibilidade de agora. */
    suspend fun catalog(): SearchCatalog = client.send(Endpoint.get("/lawsuit-monitors/catalog"))

    /** `POST /lawsuit-monitors` (202). A mesma chave de idempotência devolve as mesmas buscas (rede ruim, toque repetido). */
    suspend fun create(input: LawsuitSearchCreateInput, idempotencyKey: String? = null): LawsuitSearchCreateResult {
        val headers = if (idempotencyKey != null) mapOf("Idempotency-Key" to idempotencyKey) else emptyMap()
        return client.send(Endpoint.post("/lawsuit-monitors", input.toJson()).withHeaders(headers))
    }

    /** `POST /lawsuit-monitors/{id}/import`: cadastra um processo encontrado (CNJ já monitora; OAB/fonte só com `monitor`). */
    suspend fun importResult(id: String, resultIndex: Int, monitor: Boolean): LawsuitSearchImportResult =
        client.send(Endpoint.post("/lawsuit-monitors/$id/import", jsonObjectOf("resultIndex" to resultIndex, "monitor" to monitor)))

    /** `POST /lawsuit-monitors/{id}/import-batch` (202): todos (menos `exclude`) ou os índices escolhidos, em segundo plano. */
    suspend fun importBatch(id: String, all: Boolean, resultIndexes: List<Int>, exclude: List<Int>, monitor: Boolean): LawsuitSearchBatchImport =
        client.send(
            Endpoint.post(
                "/lawsuit-monitors/$id/import-batch",
                jsonObjectOf(
                    "all" to all,
                    "monitor" to monitor,
                    "resultIndexes" to JsonArray(resultIndexes.map { JsonPrimitive(it) }),
                    "exclude" to JsonArray(exclude.map { JsonPrimitive(it) }),
                ),
            ),
        )

    /** `GET /jobs/{id}`: andamento da importação em lote. */
    suspend fun job(id: String): LawsuitImportJob = client.send(Endpoint.get("/jobs/$id"))

    /** `POST /lawsuit-monitors/{id}/retry` (202): repete a busca com falha ou reagenda a coleta do vínculo. */
    suspend fun retry(id: String): LawsuitSearch = client.send(Endpoint.post("/lawsuit-monitors/$id/retry"))

    /** `POST /lawsuit-monitors/{id}/retry-auto-import` (202): reenvia os processos pendentes da importação automática. */
    suspend fun retryAutoImport(id: String) = client.execute(Endpoint.post("/lawsuit-monitors/$id/retry-auto-import"))

    /** `POST /lawsuit-monitors/{id}/pause`. */
    suspend fun pause(id: String): LawsuitSearch = client.send(Endpoint.post("/lawsuit-monitors/$id/pause"))

    /** `POST /lawsuit-monitors/{id}/resume` (202). */
    suspend fun resume(id: String): LawsuitSearch = client.send(Endpoint.post("/lawsuit-monitors/$id/resume"))

    /** `DELETE /lawsuit-monitors/{id}` (204). Vínculos de monitoramento: `422 MONITORING_SEPARATE`. */
    suspend fun remove(id: String) = client.execute(Endpoint.delete("/lawsuit-monitors/$id"))
}
