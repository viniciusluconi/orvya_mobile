package net.orvya.feature.matters.data

import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.serialization.Serializable
import net.orvya.kit.ApiClient
import net.orvya.kit.ApiError
import net.orvya.kit.DownloadedFile
import net.orvya.kit.Endpoint
import net.orvya.kit.Page
import net.orvya.kit.Query
import net.orvya.kit.jsonObjectOf
import net.orvya.kit.nilIfBlank
import net.orvya.kit.query
import kotlin.coroutines.coroutineContext

/** Resultado somado de um lote: quantos concluíram, os ids que falharam e os motivos. */
data class MatterBulkOutcome(val done: Int, val failed: List<String>, val errors: List<MatterBulkResult.Failure>)

@Serializable
private data class MatterMovementPosition(val position: Int = 0)

/** Processos e casos (`backend/app/Modules/Matters/routes.php`), sugestões de audiência do processo e tarefas em lote. */
class MattersService(private val client: ApiClient) {

    // MARK: - Lista, exportação e lote

    /** `POST /matters/search` (filtros no corpo). */
    suspend fun search(filters: MatterFilters, sort: MatterSort = MatterSort.LAST_MOVEMENT_DESC, limit: Int = 30, cursor: String? = null): MatterSearchPage {
        val body = jsonObjectOf(
            "status" to filters.status,
            "lastMovement" to filters.lastMovement?.toJson(),
            "responsibleIds" to filters.responsibleIds,
            "clientIds" to filters.clientIds,
            "teamId" to filters.teamId,
            "type" to filters.type,
            "important" to filters.important,
            "monitorStatus" to filters.monitorStatus,
            "instances" to filters.instances,
            "q" to filters.q.nilIfBlank,
            "sort" to sort.raw,
            "limit" to limit,
            "cursor" to cursor,
        )
        return client.send(Endpoint.post("/matters/search", body))
    }

    /** Todos os ids do resultado ("Selecionar todos os resultados"), percorrendo as páginas. */
    suspend fun allIds(filters: MatterFilters, sort: MatterSort = MatterSort.LAST_MOVEMENT_DESC, max: Int = 5000): List<String> {
        val ids = mutableListOf<String>()
        var cursor: String? = null
        do {
            val page = search(filters, sort, 200, cursor)
            ids += page.items.map { it.id }
            cursor = page.nextCursor
        } while (cursor != null && ids.size < max)
        return ids
    }

    /** Planilha da lista (`GET /matters/export`, até 5.000 processos). */
    suspend fun exportList(filters: MatterFilters, sort: MatterSort = MatterSort.LAST_MOVEMENT_DESC): DownloadedFile =
        client.download(Endpoint.get("/matters/export", query { add("filters", filters.json); add("sort", sort.raw) }), "processos.xlsx")

    /** PDF da lista (`GET /matters/print?kind=LISTA|FICHA|RESUMO`). */
    suspend fun printList(kind: String, filters: MatterFilters, sort: MatterSort = MatterSort.LAST_MOVEMENT_DESC): DownloadedFile =
        client.download(Endpoint.get("/matters/print", query { add("kind", kind); add("filters", filters.json); add("sort", sort.raw) }), "processos.pdf")

    /** `POST /matters/bulk` (202): até 500 ids por tarefa. */
    suspend fun bulk(action: MatterBulkAction, ids: List<String>, clientId: String? = null, roleId: String? = null, responsibleId: String? = null): MatterJobRef {
        val body = jsonObjectOf(
            "action" to action.raw,
            "ids" to ids,
            "params" to jsonObjectOf("clientId" to clientId, "roleId" to roleId, "responsibleId" to responsibleId),
        )
        return client.send(Endpoint.post("/matters/bulk", body))
    }

    /** `GET /jobs/{id}` (só o próprio usuário vê a tarefa). */
    suspend fun job(id: String): MatterJobStatus = client.send(Endpoint.get("/jobs/$id"))

    /** Envia o lote em blocos de 500 e acompanha cada tarefa até o fim. Devolve o resultado somado e os ids que falharam. */
    suspend fun runBulk(
        action: MatterBulkAction,
        ids: List<String>,
        clientId: String? = null,
        roleId: String? = null,
        responsibleId: String? = null,
        pollIntervalMs: Long = 1200,
        maxWaitMs: Long = 600_000,
        onProgress: ((Double) -> Unit)? = null,
    ): MatterBulkOutcome {
        val deadline = System.currentTimeMillis() + maxWaitMs
        val jobs = mutableListOf<Pair<String, Int>>()
        val unsent = mutableListOf<String>()
        var firstError: Throwable? = null
        var start = 0
        while (start < ids.size) {
            val batch = ids.subList(start, minOf(start + 500, ids.size)).toList()
            try {
                val ref = bulk(action, batch, clientId, roleId, responsibleId)
                jobs += ref.jobId to batch.size
            } catch (e: ApiError) {
                unsent += batch
                firstError = firstError ?: e
            }
            start += 500
        }
        if (jobs.isEmpty()) firstError?.let { throw it }
        var done = 0
        val failed = unsent.toMutableList()
        val errors = mutableListOf<MatterBulkResult.Failure>()
        var finished = 0
        for ((jobId, size) in jobs) {
            while (true) {
                coroutineContext.ensureActive()
                val st = job(jobId)
                val partial = (finished.toDouble() + st.progressPercent / 100 * size) / maxOf(1, ids.size).toDouble()
                onProgress?.invoke(minOf(1.0, partial))
                if (st.state == "completed") {
                    done += st.result?.done ?: size
                    val errs = st.result?.errors ?: emptyList()
                    errors += errs
                    failed += errs.map { it.id }
                    break
                }
                if (st.state == "failed") {
                    throw ApiError.Server(500, "JOB_FAILED", st.failedReason ?: ApiError.GENERIC_MESSAGE)
                }
                if (System.currentTimeMillis() > deadline) {
                    throw ApiError.Server(504, "JOB_TIMEOUT", "A ação continua em andamento no servidor. Atualize a lista em instantes.")
                }
                delay(pollIntervalMs)
            }
            finished += size
        }
        onProgress?.invoke(1.0)
        return MatterBulkOutcome(done, failed, errors)
    }

    // MARK: - Cadastro e detalhe

    suspend fun create(input: MatterInput): MatterDetail = client.send(Endpoint.post("/matters", input.normalized().toJson()))

    /** `POST /matters/lookup`: capa do processo no tribunal, sem gravar (plano `lawsuitSearch`). */
    suspend fun lookup(cnjNumber: String, courtId: String?): MatterLookupResult =
        client.send(Endpoint.post("/matters/lookup", jsonObjectOf("cnjNumber" to MatterCNJ.digits(cnjNumber), "courtId" to courtId)))

    suspend fun get(id: String): MatterDetail = client.send(Endpoint.get("/matters/$id"))

    /** `PUT /matters/{id}` completo com `If-Match: <version>` (409 `VERSION_CONFLICT` se mudou). */
    suspend fun update(id: String, input: MatterInput, version: Int?): MatterDetail {
        var endpoint = Endpoint.put("/matters/$id", input.toJson())
        if (version != null) endpoint = endpoint.withHeaders(mapOf("If-Match" to "$version"))
        return client.send(endpoint)
    }

    suspend fun delete(id: String) = client.execute(Endpoint.delete("/matters/$id"))

    suspend fun close(id: String): MatterDetail = client.send(Endpoint.post("/matters/$id/close"))

    suspend fun reopen(id: String): MatterDetail = client.send(Endpoint.post("/matters/$id/reopen"))

    suspend fun setImportant(id: String, important: Boolean) =
        client.execute(Endpoint.patch("/matters/$id/important", jsonObjectOf("important" to important)))

    /** Dispensa (ou volta a mostrar) a sugestão de cadastrar honorário. */
    suspend fun setHonoraryBanner(id: String, dismissed: Boolean = true) =
        client.execute(Endpoint.patch("/matters/$id/honorary-banner", jsonObjectOf("dismissed" to dismissed)))

    /** Carga única do detalhe (`GET /matters/{id}/overview`). */
    suspend fun overview(id: String): MatterOverview = client.send(Endpoint.get("/matters/$id/overview"))

    /** Relatório PDF do processo. */
    suspend fun report(id: String): DownloadedFile = client.download(Endpoint.get("/matters/$id/report"), "processo.pdf")

    // MARK: - Partes

    suspend fun exportParties(id: String): DownloadedFile = client.download(Endpoint.get("/matters/$id/parties/export"), "partes.xlsx")

    suspend fun parties(id: String): List<MatterParty> = client.send(Endpoint.get("/matters/$id/parties"))

    suspend fun addParty(id: String, party: MatterPartyInput): List<MatterParty> =
        client.send(Endpoint.post("/matters/$id/parties", party.toJson()))

    suspend fun updateParty(id: String, partyId: String, party: MatterPartyInput): List<MatterParty> =
        client.send(Endpoint.put("/matters/$id/parties/$partyId", party.toJson()))

    /** `422 MATTER_NEEDS_CLIENT` ao remover o último cliente. */
    suspend fun removeParty(id: String, partyId: String): List<MatterParty> = client.send(Endpoint.delete("/matters/$id/parties/$partyId"))

    // MARK: - Instâncias e tribunal

    suspend fun instances(id: String): MatterInstancesResponse = client.send(Endpoint.get("/matters/$id/instances"))

    /** Recurso ou desdobramento (manual ou buscando no tribunal). */
    suspend fun addInstance(id: String, input: MatterInstanceInput): MatterInstanceRow =
        client.send(Endpoint.post("/matters/$id/instances", input.toJson()))

    suspend fun setInstanceMonitoring(id: String, instanceId: String, enabled: Boolean): MatterInstanceRow {
        val path = "/matters/$id/instances/$instanceId/monitor"
        return client.send(if (enabled) Endpoint.post(path) else Endpoint.delete(path))
    }

    suspend fun setCurrentInstance(id: String, instance: String): MatterDetail =
        client.send(Endpoint.patch("/matters/$id/current-instance", jsonObjectOf("instance" to instance)))

    /** Vincula ao tribunal: `monitorStatus` pode voltar `SUSPENDED` (sem vaga) ou `FAILED`. `402 PLAN_LIMIT_REACHED` sem vagas. */
    suspend fun linkCourt(id: String): MatterDetail = client.send(Endpoint.post("/matters/$id/monitor"))

    suspend fun unlinkCourt(id: String): MatterDetail = client.send(Endpoint.delete("/matters/$id/monitor"))

    /** Vagas de monitoramento do escritório (`GET /lawsuit-monitors/quota`, plano `lawsuitSearch`). */
    suspend fun monitoringQuota(): MatterMonitoringQuota = client.send(Endpoint.get("/lawsuit-monitors/quota"))

    // MARK: - Apensos

    /** Apensa `childId` a este processo. Devolve este processo. */
    suspend fun attach(id: String, childId: String): MatterDetail =
        client.send(Endpoint.post("/matters/$id/attach", jsonObjectOf("childId" to childId)))

    /** Apensa este processo a `parentId`. Devolve este processo. */
    suspend fun attachTo(id: String, parentId: String): MatterDetail =
        client.send(Endpoint.post("/matters/$id/attach-to", jsonObjectOf("parentId" to parentId)))

    suspend fun detach(id: String): MatterDetail = client.send(Endpoint.delete("/matters/$id/attach"))

    // MARK: - Andamentos

    /** Andamentos do processo, do mais recente ao mais antigo. `instanceId = "ROOT"` = processo principal. */
    suspend fun movements(id: String, limit: Int = 30, cursor: String? = null, q: String? = null, source: String? = null, instanceId: String? = null): Page<MatterMovement> =
        client.send(Endpoint.get("/matters/$id/movements", movementsQuery(limit, cursor, q, source, instanceId)))

    /** Índice (0-based) do andamento na mesma ordem e filtros da lista, para abrir a página certa. */
    suspend fun movementPosition(id: String, movementId: String, q: String? = null, source: String? = null, instanceId: String? = null): Int {
        val query = Query().add("q", q.nilIfBlank).add("source", if (source == "ALL") null else source).add("instanceId", instanceId)
        val r: MatterMovementPosition = client.send(Endpoint.get("/matters/$id/movements/$movementId/position", query))
        return r.position
    }

    /** Andamentos globais (`GET /movements`): todos os processos visíveis. */
    suspend fun allMovements(limit: Int = 30, cursor: String? = null, q: String? = null, source: String? = null, matterId: String? = null): Page<MatterMovement> =
        client.send(Endpoint.get("/movements", movementsQuery(limit, cursor, q, source, null, matterId)))

    suspend fun createMovement(matterId: String, input: MatterMovementInput): MatterMovement =
        client.send(Endpoint.post("/matters/$matterId/movements", input.toJson()))

    /** Só andamentos manuais (`422 MOVEMENT_AUTOMATIC`). */
    suspend fun updateMovement(matterId: String, movementId: String, input: MatterMovementInput): MatterMovement =
        client.send(Endpoint.put("/matters/$matterId/movements/$movementId", input.toJson()))

    suspend fun deleteMovement(matterId: String, movementId: String) =
        client.execute(Endpoint.delete("/matters/$matterId/movements/$movementId"))

    // MARK: - Sugestões de audiência (módulo Alerts, por processo)

    suspend fun hearingSuggestions(matterId: String): List<MatterHearingSuggestion> {
        val r: MatterHearingSuggestions = client.send(Endpoint.get("/matters/$matterId/hearing-suggestions"))
        return r.items
    }

    /** Voto `UP`/`DOWN` (liberado em somente leitura). */
    suspend fun voteHearingSuggestion(matterId: String, movementId: String, vote: String) =
        client.execute(Endpoint.post("/matters/$matterId/hearing-suggestions/$movementId/feedback", jsonObjectOf("vote" to vote)))

    suspend fun removeHearingVote(matterId: String, movementId: String) =
        client.execute(Endpoint.delete("/matters/$matterId/hearing-suggestions/$movementId/feedback"))

    // MARK: - Valores do processo (demandas)

    suspend fun demands(id: String): MatterDemandsResponse = client.send(Endpoint.get("/matters/$id/demands"))

    suspend fun demandTypes(): MatterDemandTypes = client.send(Endpoint.get("/reference/demand-types"))

    suspend fun createDemand(id: String, input: MatterDemandInput): MatterDemand =
        client.send(Endpoint.post("/matters/$id/demands", input.toJson()))

    suspend fun updateDemand(id: String, demandId: String, input: MatterDemandInput): MatterDemand =
        client.send(Endpoint.put("/matters/$id/demands/$demandId", input.toJson()))

    suspend fun deleteDemand(id: String, demandId: String) = client.execute(Endpoint.delete("/matters/$id/demands/$demandId"))

    /** "Atualizar valores": recalcula e grava o valor corrigido de todas as matérias. */
    suspend fun recalculateDemands(id: String): MatterDemandRecalc = client.send(Endpoint.post("/matters/$id/demands/recalculate"))

    suspend fun exportDemands(id: String): DownloadedFile = client.download(Endpoint.get("/matters/$id/demands/export"), "valores.xlsx")

    companion object {
        fun movementsQuery(limit: Int, cursor: String?, q: String?, source: String?, instanceId: String?, matterId: String? = null): List<Pair<String, String>> =
            query {
                add("limit", limit)
                add("cursor", cursor)
                add("q", q.nilIfBlank)
                add("source", if (source == "ALL") null else source)
                add("instanceId", instanceId)
                add("matterId", matterId)
            }
    }
}
