package net.orvya.feature.financial.data

import net.orvya.kit.ApiClient
import net.orvya.kit.DownloadedFile
import net.orvya.kit.Endpoint
import net.orvya.kit.HttpMethod
import net.orvya.kit.MultipartForm
import net.orvya.kit.Page
import net.orvya.kit.Query

/**
 * Honorários e despesas/adiantamentos (backend/app/Modules/Billing): `honoraries.access` e plano `billing`.
 * Quem não tem `canAccessFinancial` vê só os itens dos processos/atendimentos visíveis.
 */
class FinancialBillingService(private val client: ApiClient) {

    // MARK: - Honorários

    suspend fun honoraries(filters: FinBillingFilters = FinBillingFilters(), cursor: String? = null, limit: Int = 50): Page<FinHonorary> {
        val q = filters.query().add("cursor", cursor).add("limit", limit)
        return client.send(Endpoint.get("/honoraries", q))
    }

    suspend fun honorary(id: String): FinHonorary = client.send(Endpoint.get("/honoraries/$id"))

    /** Cria as linhas (fixo: até 60, "Repetir mensalmente" gera 12) ou o honorário de êxito; devolve a lista criada. */
    suspend fun createHonoraries(input: FinHonoraryCreateInput): List<FinHonorary> = client.send(Endpoint.post("/honoraries", input.toJson()))

    suspend fun updateHonorary(id: String, input: FinHonoraryUpdateInput): FinHonorary = client.send(Endpoint.put("/honoraries/$id", input.toJson()))

    /** 409 `HONORARY_BILLED` quando já faturado. */
    suspend fun deleteHonorary(id: String) = client.execute(Endpoint.delete("/honoraries/$id"))

    // MARK: - Despesas e adiantamentos

    suspend fun expenses(filters: FinBillingFilters = FinBillingFilters(), cursor: String? = null, limit: Int = 50): Page<FinExpense> {
        val q = filters.query().add("cursor", cursor).add("limit", limit)
        return client.send(Endpoint.get("/expenses", q))
    }

    suspend fun expense(id: String): FinExpense = client.send(Endpoint.get("/expenses/$id"))

    /** Cria as linhas; com arquivos, envia multipart (`data` com o JSON e `files.<linha>` com os anexos de cada linha). */
    suspend fun createExpenses(input: FinExpenseCreateInput, filesByRow: Map<Int, List<FinUpload>> = emptyMap()): List<FinExpense> {
        val hasFiles = filesByRow.values.any { it.isNotEmpty() }
        if (!hasFiles) return client.send(Endpoint.post("/expenses", input.toJson()))
        val form = MultipartForm().add("data", input.toJson().toString())
        for (row in filesByRow.keys.sorted()) {
            for (f in filesByRow[row].orEmpty()) form.addFile("files.$row", f.data, f.name, f.mimeType)
        }
        return client.send(Endpoint.multipart(HttpMethod.POST, "/expenses", form))
    }

    suspend fun updateExpense(id: String, input: FinExpenseUpdateInput): FinExpense = client.send(Endpoint.put("/expenses/$id", input.toJson()))

    /** 409 `EXPENSE_BILLED` quando já faturada. */
    suspend fun deleteExpense(id: String) = client.execute(Endpoint.delete("/expenses/$id"))

    suspend fun addExpenseAttachments(id: String, files: List<FinUpload>): FinExpense {
        val form = MultipartForm()
        files.forEach { form.addFile("files", it.data, it.name, it.mimeType) }
        return client.send(Endpoint.multipart(HttpMethod.POST, "/expenses/$id/attachments", form))
    }

    suspend fun downloadExpenseAttachment(id: String, index: Int, name: String): DownloadedFile =
        client.download(Endpoint.get("/expenses/$id/attachments/$index"), fallbackName = name)

    /** Remove pela posição, conferindo o `id` (hash) visto pela pessoa (409 `ATTACHMENTS_CHANGED` se a lista mudou). */
    suspend fun deleteExpenseAttachment(id: String, index: Int, attachmentId: String?): FinExpense =
        client.send(Endpoint(HttpMethod.DELETE, "/expenses/$id/attachments/$index", query = Query().add("id", attachmentId).items))

    // MARK: - Resumo

    suspend fun summary(clientId: String? = null, matterId: String? = null, consultationId: String? = null): FinBillingSummary {
        val q = Query().add("clientId", clientId).add("matterId", matterId).add("consultationId", consultationId)
        return client.send(Endpoint.get("/billing/summary", q))
    }
}
