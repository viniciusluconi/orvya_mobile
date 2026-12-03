package net.orvya.feature.financial.data

import java.time.LocalDate
import net.orvya.kit.ApiClient
import net.orvya.kit.DownloadedFile
import net.orvya.kit.Endpoint
import net.orvya.kit.HttpMethod
import net.orvya.kit.MultipartForm
import net.orvya.kit.Query
import net.orvya.kit.iso
import net.orvya.kit.jsonObjectOf
import net.orvya.kit.query

/**
 * Financeiro do escritório: contas, categorias, centros de custo, lançamentos (anexos, baixa, recorrência),
 * transferências, fluxo de caixa, faturas e faturamento (backend/app/Modules/Financial e Office › billing-settings).
 * Todas as rotas exigem `financial.access`; fluxo de caixa, faturas e escrita das configurações exigem o plano `financial`.
 */
class FinancialService(private val client: ApiClient) {

    // MARK: - Contas

    suspend fun accounts(): List<FinAccount> = client.send(Endpoint.get("/financial/accounts"))

    suspend fun account(id: String): FinAccount = client.send(Endpoint.get("/financial/accounts/$id"))

    suspend fun createAccount(input: FinAccountInput): FinAccount = client.send(Endpoint.post("/financial/accounts", input.toJson()))

    suspend fun updateAccount(id: String, input: FinAccountInput): FinAccount = client.send(Endpoint.put("/financial/accounts/$id", input.toJson()))

    suspend fun deleteAccount(id: String) = client.execute(Endpoint.delete("/financial/accounts/$id"))

    // MARK: - Categorias e centros de custo

    suspend fun categories(): FinCategoryList = client.send(Endpoint.get("/financial/categories"))

    suspend fun createCategory(input: FinCategoryInput): FinCategory = client.send(Endpoint.post("/financial/categories", input.toJson()))

    suspend fun updateCategory(id: String, input: FinCategoryInput): FinCategory =
        client.send(Endpoint.put("/financial/categories/$id", input.toJson()))

    suspend fun deleteCategory(id: String) = client.execute(Endpoint.delete("/financial/categories/$id"))

    suspend fun costCenters(): List<FinCostCenter> = client.send(Endpoint.get("/financial/cost-centers"))

    suspend fun createCostCenter(name: String, status: String = "ACTIVE"): FinCostCenter =
        client.send(Endpoint.post("/financial/cost-centers", jsonObjectOf("name" to name, "status" to status)))

    suspend fun updateCostCenter(id: String, name: String, status: String): FinCostCenter =
        client.send(Endpoint.put("/financial/cost-centers/$id", jsonObjectOf("name" to name, "status" to status)))

    suspend fun deleteCostCenter(id: String) = client.execute(Endpoint.delete("/financial/cost-centers/$id"))

    // MARK: - Lançamentos

    /** Lista por cursor, ordenada por vencimento; traz os totais do período (sem transferências, salvo filtro por conta). */
    suspend fun entries(filters: FinEntryFilters = FinEntryFilters(), cursor: String? = null, limit: Int = 50): FinEntriesPage {
        val q = filters.query().add("cursor", cursor).add("limit", limit)
        return client.send(Endpoint.get("/financial/entries", q))
    }

    /** Todos os lançamentos do filtro (seleção "todos do filtro"), página a página com `limit=100`. */
    suspend fun allEntries(filters: FinEntryFilters, max: Int = 2000): List<FinEntry> {
        val out = mutableListOf<FinEntry>()
        var cursor: String? = null
        do {
            val page = entries(filters, cursor, 100)
            out += page.items
            cursor = page.nextCursor
        } while (cursor != null && out.size < max)
        return out
    }

    suspend fun entriesSummary(filters: FinEntryFilters = FinEntryFilters()): FinEntrySummary =
        client.send(Endpoint.get("/financial/entries/summary", filters.query()))

    suspend fun entry(id: String): FinEntry = client.send(Endpoint.get("/financial/entries/$id"))

    suspend fun createEntry(input: FinEntryInput): FinEntry = client.send(Endpoint.post("/financial/entries", input.toJson()))

    /** Edição (`scope`: `this` | `following` nas séries mensais); não manda `direction` nem `recurringMonthly`. */
    suspend fun updateEntry(id: String, input: FinEntryInput): FinEntry =
        client.send(Endpoint.put("/financial/entries/$id", input.copy(direction = null, recurringMonthly = null).toJson()))

    /** Exclui o lançamento (transferência apaga os dois lados); `following` encerra a série mensal. */
    suspend fun deleteEntry(id: String, scope: String = "this") =
        client.execute(Endpoint(HttpMethod.DELETE, "/financial/entries/$id", query = listOf("scope" to scope)))

    /** Baixa: data e, opcionalmente, outra conta. */
    suspend fun settleEntry(id: String, date: LocalDate, accountId: String? = null): FinEntry =
        client.send(Endpoint.post("/financial/entries/$id/settle", jsonObjectOf("date" to date.iso, "accountId" to accountId)))

    suspend fun unsettleEntry(id: String): FinEntry = client.send(Endpoint.post("/financial/entries/$id/unsettle"))

    /** Anexos do lançamento (até 20 arquivos, 25 MB cada); devolve o lançamento com `attachments`. */
    suspend fun addEntryAttachments(id: String, files: List<FinUpload>): FinEntry {
        val form = MultipartForm()
        files.forEach { form.addFile("files", it.data, it.name, it.mimeType) }
        return client.send(Endpoint.multipart(HttpMethod.POST, "/financial/entries/$id/attachments", form))
    }

    suspend fun downloadEntryAttachment(id: String, index: Int, name: String): DownloadedFile =
        client.download(Endpoint.get("/financial/entries/$id/attachments/$index"), fallbackName = name)

    /** Remove pelo `id` (hash) do anexo; 409 `ATTACHMENTS_CHANGED` se a lista mudou. */
    suspend fun deleteEntryAttachment(id: String, attachmentId: String): FinEntry =
        client.send(Endpoint.delete("/financial/entries/$id/attachments/$attachmentId"))

    // MARK: - Transferências

    suspend fun createTransfer(input: FinTransferInput): FinTransfer = client.send(Endpoint.post("/financial/transfers", input.toJson()))

    suspend fun transfer(id: String): FinTransfer = client.send(Endpoint.get("/financial/transfers/$id"))

    suspend fun deleteTransfer(id: String) = client.execute(Endpoint.delete("/financial/transfers/$id"))

    // MARK: - Fluxo de caixa

    private fun cashFlowQuery(year: Int?, accountIds: List<String>, costCenterIds: List<String>): Query = Query().apply {
        add("year", year)
        if (accountIds.isNotEmpty()) add("accountIds", accountIds.joinToString(","))
        if (costCenterIds.isNotEmpty()) add("costCenterIds", costCenterIds.joinToString(","))
    }

    suspend fun cashFlow(year: Int? = null, accountIds: List<String> = emptyList(), costCenterIds: List<String> = emptyList()): FinCashFlow =
        client.send(Endpoint.get("/financial/cash-flow", cashFlowQuery(year, accountIds, costCenterIds)))

    /** Planilha XLSX do fluxo de caixa. */
    suspend fun exportCashFlow(year: Int? = null, accountIds: List<String> = emptyList(), costCenterIds: List<String> = emptyList()): DownloadedFile =
        client.download(
            Endpoint.get("/financial/cash-flow/export", cashFlowQuery(year, accountIds, costCenterIds)),
            fallbackName = "fluxo-de-caixa-${year ?: ""}.xlsx",
        )

    // MARK: - Faturas

    suspend fun toBill(q: String? = null): FinToBillList =
        client.send(Endpoint.get("/financial/to-bill", query { add("q", q?.trim()?.takeIf { it.isNotEmpty() }) }))

    suspend fun toBillClient(clientId: String): FinToBillClient = client.send(Endpoint.get("/financial/to-bill/$clientId"))

    suspend fun previewBill(clientId: String, honoraryIds: List<String>, expenseIds: List<String>): FinBillPreview =
        client.send(Endpoint.post("/financial/bills/preview", jsonObjectOf("clientId" to clientId, "honoraryIds" to honoraryIds, "expenseIds" to expenseIds)))

    suspend fun createBill(clientId: String, honoraryIds: List<String>, expenseIds: List<String>, dueDate: LocalDate, notes: String?): FinBill =
        client.send(
            Endpoint.post(
                "/financial/bills",
                jsonObjectOf(
                    "clientId" to clientId, "honoraryIds" to honoraryIds, "expenseIds" to expenseIds, "dueDate" to dueDate.iso,
                    "notes" to notes?.trim()?.takeIf { it.isNotEmpty() },
                ),
            ),
        )

    /** Faturas do mês de emissão ("AAAA-MM"); sem paginação. */
    suspend fun bills(month: String? = null, status: List<String> = emptyList(), clientId: String? = null, q: String? = null): FinBillList {
        val query = Query().apply {
            add("month", month)
            if (status.isNotEmpty()) add("status", status.joinToString(","))
            add("clientId", clientId)
            add("q", q?.trim()?.takeIf { it.isNotEmpty() })
        }
        return client.send(Endpoint.get("/financial/bills", query))
    }

    suspend fun bill(id: String): FinBill = client.send(Endpoint.get("/financial/bills/$id"))

    suspend fun markBillPaid(id: String, date: LocalDate, accountId: String? = null): FinBill =
        client.send(Endpoint.post("/financial/bills/$id/mark-paid", jsonObjectOf("date" to date.iso, "accountId" to accountId)))

    suspend fun reopenBill(id: String): FinBill = client.send(Endpoint.post("/financial/bills/$id/reopen"))

    suspend fun cancelBill(id: String): FinBill = client.send(Endpoint.post("/financial/bills/$id/cancel"))

    /** PDF da fatura (`grouped` ou `separated`). */
    suspend fun billPDF(id: String, layout: String = "grouped", number: Int? = null): DownloadedFile =
        client.download(Endpoint.get("/financial/bills/$id/pdf", listOf("layout" to layout)), fallbackName = "fatura-${number ?: id}.pdf")

    // MARK: - Faturamento (administrador)

    suspend fun billingSettings(): FinBillingSettings = client.send(Endpoint.get("/office/billing-settings"))

    /** Só número, retenções e Simples Nacional (como o formulário do web); tipo de serviço e observações ficam como estão. */
    suspend fun updateBillingSettings(nextInvoiceNumber: Int, taxes: List<FinBillingTaxRule>, simplesNacional: Boolean): FinBillingSettings =
        client.send(
            Endpoint.put(
                "/office/billing-settings",
                jsonObjectOf(
                    "nextInvoiceNumber" to nextInvoiceNumber,
                    "taxes" to taxes.map { jsonObjectOf("name" to it.name, "pct" to it.pct.json, "minRetention" to it.minRetention.json) },
                    "simplesNacional" to simplesNacional,
                ),
            ),
        )

    // MARK: - Boleto/Pix de lançamento e fatura (provedor credenciado na conta)

    private fun chargeBody(billingType: String, dueDate: LocalDate?, notifyClient: Boolean?) =
        jsonObjectOf("billingType" to billingType, "dueDate" to dueDate?.iso, "notifyClient" to notifyClient)

    /** Emite a cobrança do lançamento de entrada (`billingType`: `BOLETO`, `PIX` ou `UNDEFINED`). */
    suspend fun chargeEntry(id: String, billingType: String = "UNDEFINED", dueDate: LocalDate? = null, notifyClient: Boolean? = null): FinChargeResult =
        client.send(Endpoint.post("/financial/entries/$id/charge", chargeBody(billingType, dueDate, notifyClient)))

    suspend fun entryCharge(id: String): FinChargeResult = client.send(Endpoint.get("/financial/entries/$id/charge"))

    suspend fun cancelEntryCharge(id: String) = client.execute(Endpoint.delete("/financial/entries/$id/charge"))

    /** Só no ambiente simulado/sandbox (409 `NOT_SANDBOX` em produção). */
    suspend fun simulateEntryPayment(id: String, event: String = "PAYMENT_RECEIVED") =
        client.execute(Endpoint.post("/financial/entries/$id/charge/simulate-payment", jsonObjectOf("event" to event)))

    suspend fun chargeBill(id: String, billingType: String = "UNDEFINED", dueDate: LocalDate? = null, notifyClient: Boolean? = null): FinChargeResult =
        client.send(Endpoint.post("/financial/bills/$id/charge", chargeBody(billingType, dueDate, notifyClient)))

    suspend fun billCharge(id: String): FinChargeResult = client.send(Endpoint.get("/financial/bills/$id/charge"))

    suspend fun cancelBillCharge(id: String) = client.execute(Endpoint.delete("/financial/bills/$id/charge"))

    suspend fun simulateBillPayment(id: String, event: String = "PAYMENT_RECEIVED") =
        client.execute(Endpoint.post("/financial/bills/$id/charge/simulate-payment", jsonObjectOf("event" to event)))
}
