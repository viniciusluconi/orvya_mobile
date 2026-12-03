package net.orvya.feature.financial.data

import java.time.LocalDate
import kotlinx.serialization.Serializable
import net.orvya.kit.ApiClient
import net.orvya.kit.DownloadedFile
import net.orvya.kit.Endpoint
import net.orvya.kit.HttpMethod
import net.orvya.kit.MultipartForm
import net.orvya.kit.Query
import net.orvya.kit.iso
import net.orvya.kit.jsonObjectOf

/**
 * Cobranças do escritório aos seus clientes no provedor credenciado na conta (Asaas ou Efí), credenciamento do
 * provedor e certificado/saldo/extrato da Efí (backend/app/Modules/{Asaas,Efi}). Todas com `financial.access`;
 * credenciar, trocar padrões e certificado exigem também administrador.
 */
class FinancialChargesService(private val client: ApiClient) {

    /** Ids do provedor (`pay_…`, numéricos da Efí, `carnet:<id>`) vão no caminho como estão: o cliente codifica a URL. */
    private fun path(id: String): String = id.replace("/", "")

    private fun account(accountId: String) = jsonObjectOf("accountId" to accountId)

    // MARK: - Situação, listagem e exportação

    suspend fun summary(accountId: String, filters: FinChargeFilters = FinChargeFilters()): FinChargeSummary =
        client.send(Endpoint.get("/financial/charges/summary", filters.query(accountId, list = false)))

    suspend fun list(accountId: String, filters: FinChargeFilters = FinChargeFilters(), page: Int = 1, pageSize: Int = 30): FinChargesPage {
        val q = filters.query(accountId, list = true).add("page", page).add("pageSize", pageSize)
        return client.send(Endpoint.get("/financial/charges", q))
    }

    /** Todas as linhas do filtro (seleção "todos"), de 100 em 100. */
    suspend fun listAll(accountId: String, filters: FinChargeFilters, max: Int = 1000): List<FinChargeRow> {
        val out = mutableListOf<FinChargeRow>()
        var page = 1
        while (true) {
            val p = list(accountId, filters, page, 100)
            out += p.items
            if (!p.hasMore || p.items.isEmpty() || out.size >= max) break
            page += 1
        }
        return out
    }

    /** CSV das cobranças do filtro (`cobrancas-AAAA-MM-DD.csv`). */
    suspend fun exportCSV(accountId: String, filters: FinChargeFilters = FinChargeFilters()): DownloadedFile =
        client.download(Endpoint.get("/financial/charges/export", filters.query(accountId, list = true)), fallbackName = "cobrancas.csv")

    /** PDF com os boletos (1 a 50 cobranças; `carnet:<id>` traz o carnê). */
    suspend fun boletos(accountId: String, ids: List<String>): DownloadedFile =
        client.download(
            Endpoint.get("/financial/charges/boletos", listOf("accountId" to accountId, "ids" to ids.joinToString(","))),
            fallbackName = if (ids.size == 1) "boleto-${ids[0]}.pdf" else "boletos.pdf",
        )

    // MARK: - Emissão, edição e remoção

    suspend fun create(input: FinChargeInput): FinChargeRow = client.send(Endpoint.post("/financial/charges", input))

    suspend fun update(id: String, input: FinChargeInput): FinChargeRow =
        client.send(Endpoint.put("/financial/charges/${path(id)}", input.copy(contactId = null, installmentCount = null)))

    suspend fun remove(id: String, accountId: String) =
        client.execute(Endpoint(HttpMethod.DELETE, "/financial/charges/${path(id)}", query = listOf("accountId" to accountId)))

    /** Até 50 por chamada; `carnet:<id>` cancela as parcelas em aberto do carnê. */
    suspend fun removeMany(accountId: String, ids: List<String>): FinChargeBulkResult =
        client.send(Endpoint.post("/financial/charges/bulk-delete", jsonObjectOf("accountId" to accountId, "ids" to ids)))

    // MARK: - Detalhe e ações do provedor (Efí)

    suspend fun detail(id: String, accountId: String): FinChargeDetail =
        client.send(Endpoint.get("/financial/charges/${path(id)}/detail", listOf("accountId" to accountId)))

    suspend fun carnet(carnetId: String, accountId: String): FinCarnetDetail =
        client.send(Endpoint.get("/financial/charges/carnets/${path(carnetId)}", listOf("accountId" to accountId)))

    suspend fun cancelCarnet(carnetId: String, accountId: String) =
        client.execute(Endpoint.post("/financial/charges/carnets/${path(carnetId)}/cancel", account(accountId)))

    /** Baixa manual no provedor (sem movimentar valores). */
    suspend fun settle(id: String, accountId: String) =
        client.execute(Endpoint.post("/financial/charges/${path(id)}/settle", account(accountId)))

    /** Novo vencimento (posterior a hoje). */
    suspend fun changeDueDate(id: String, accountId: String, dueDate: LocalDate) =
        client.execute(Endpoint.post("/financial/charges/${path(id)}/due-date", jsonObjectOf("accountId" to accountId, "dueDate" to dueDate.iso)))

    suspend fun addNote(id: String, accountId: String, text: String) =
        client.execute(Endpoint.post("/financial/charges/${path(id)}/notes", jsonObjectOf("accountId" to accountId, "description" to text)))

    suspend fun addCarnetNote(carnetId: String, accountId: String, text: String) =
        client.execute(Endpoint.post("/financial/charges/carnets/${path(carnetId)}/notes", jsonObjectOf("accountId" to accountId, "description" to text)))

    suspend fun resend(id: String, accountId: String, email: String) =
        client.execute(Endpoint.post("/financial/charges/${path(id)}/resend", jsonObjectOf("accountId" to accountId, "email" to email)))

    suspend fun resendCarnet(carnetId: String, accountId: String, email: String) =
        client.execute(Endpoint.post("/financial/charges/carnets/${path(carnetId)}/resend", jsonObjectOf("accountId" to accountId, "email" to email)))

    /** Vincula uma cobrança emitida fora do Orvya a uma entrada em aberto da mesma conta e do mesmo valor. */
    suspend fun linkEntry(id: String, accountId: String, entryId: String) =
        client.execute(Endpoint.post("/financial/charges/${path(id)}/link-entry", jsonObjectOf("accountId" to accountId, "entryId" to entryId)))

    // MARK: - Vínculo com contatos

    suspend fun contactCandidates(id: String, accountId: String): FinChargeContactCandidates =
        client.send(Endpoint.get("/financial/charges/${path(id)}/contact", listOf("accountId" to accountId)))

    suspend fun linkContact(id: String, accountId: String, contactId: String): FinChargeContactLinked =
        client.send(Endpoint.post("/financial/charges/${path(id)}/contact", jsonObjectOf("accountId" to accountId, "contactId" to contactId)))

    /** Cadastra o pagador como contato e vincula. */
    suspend fun createContactFromPayer(id: String, accountId: String): FinChargeContactLinked =
        client.send(Endpoint.post("/financial/charges/${path(id)}/contact/new", account(accountId)))

    /** Aba Cobranças do contato: todas as contas credenciadas. */
    suspend fun byContact(contactId: String): FinContactCharges = client.send(Endpoint.get("/financial/charges/contacts/$contactId"))

    // MARK: - Nota fiscal (Asaas)

    suspend fun invoice(id: String, accountId: String): FinChargeInvoiceView =
        client.send(Endpoint.get("/financial/charges/${path(id)}/invoice", listOf("accountId" to accountId)))

    suspend fun issueInvoice(id: String, input: FinChargeInvoiceInput): FinChargeInvoiceIssued =
        client.send(Endpoint.post("/financial/charges/${path(id)}/invoice", input))

    suspend fun municipalServices(accountId: String, q: String): List<FinMunicipalService> =
        client.send(Endpoint.get("/financial/charges/municipal-services", listOf("accountId" to accountId, "q" to q)))

    // MARK: - Sincronização (Efí)

    suspend fun syncStatus(accountId: String): FinChargeSync = client.send(Endpoint.get("/financial/charges/sync", listOf("accountId" to accountId)))

    suspend fun sync(accountId: String): FinChargeSync = client.send(Endpoint.post("/financial/charges/sync", account(accountId)))

    // MARK: - Credenciamento do provedor

    private fun providerBase(accountId: String) = "/financial/accounts/$accountId/charge-provider"

    suspend fun provider(accountId: String): FinChargeProvider = client.send(Endpoint.get(providerBase(accountId)))

    suspend fun testProvider(accountId: String, credentials: FinChargeCredentials): FinChargeTestResult =
        client.send(Endpoint.post("${providerBase(accountId)}/test", credentials.copy(settings = null).toJson()))

    /** Salva as credenciais (e os padrões); devolve a visão com `webhook.manualSetup` quando o cadastro automático falhou. */
    suspend fun connectProvider(accountId: String, credentials: FinChargeCredentials): FinChargeProvider =
        client.send(Endpoint.post("${providerBase(accountId)}/connect", credentials.toJson()))

    suspend fun updateProviderSettings(accountId: String, settings: FinChargeSettings): FinChargeProvider =
        client.send(Endpoint.put("${providerBase(accountId)}/settings", settings.toJson()))

    @Serializable
    private data class WebhookStatus(val status: String? = null)

    suspend fun verifyWebhook(accountId: String): String? {
        val r: WebhookStatus = client.send(Endpoint.post("${providerBase(accountId)}/webhook/verify"))
        return r.status
    }

    suspend fun disconnectProvider(accountId: String) = client.execute(Endpoint.delete(providerBase(accountId)))

    // MARK: - Efí: certificado, saldo e extrato

    private fun efiBase(accountId: String) = "/financial/efi/$accountId"

    suspend fun efiCertificate(accountId: String): FinEfiCertificate = client.send(Endpoint.get("${efiBase(accountId)}/certificate"))

    /** Envia o .p12 (até 64 KB); o servidor confere no ambiente da conta e devolve os escopos testados. */
    suspend fun uploadEfiCertificate(accountId: String, file: FinUpload): FinEfiCertificate {
        val form = MultipartForm().addFile("file", file.data, file.name, file.mimeType)
        return client.send(Endpoint.multipart(HttpMethod.POST, "${efiBase(accountId)}/certificate", form))
    }

    suspend fun testEfiCertificate(accountId: String): FinEfiCertificate = client.send(Endpoint.post("${efiBase(accountId)}/certificate/test"))

    suspend fun deleteEfiCertificate(accountId: String) = client.execute(Endpoint.delete("${efiBase(accountId)}/certificate"))

    suspend fun efiBalance(accountId: String, fresh: Boolean = false): FinEfiBalance {
        val q = Query()
        if (fresh) q.add("fresh", "true")
        return client.send(Endpoint.get("${efiBase(accountId)}/balance", q))
    }

    private fun statementQuery(from: LocalDate?, to: LocalDate?, direction: String?, q: String?): Query = Query().apply {
        add("from", from)
        add("to", to)
        add("direction", direction)
        add("q", q?.trim()?.takeIf { it.isNotEmpty() })
    }

    suspend fun efiStatement(
        accountId: String, from: LocalDate? = null, to: LocalDate? = null, direction: String? = null, q: String? = null,
        page: Int = 1, pageSize: Int = 50,
    ): FinEfiStatement {
        val query = statementQuery(from, to, direction, q).add("page", page).add("pageSize", pageSize)
        return client.send(Endpoint.get("${efiBase(accountId)}/statement", query))
    }

    suspend fun syncEfiStatement(accountId: String) = client.execute(Endpoint.post("${efiBase(accountId)}/statement/sync"))

    suspend fun exportEfiStatement(accountId: String, from: LocalDate? = null, to: LocalDate? = null, direction: String? = null, q: String? = null): DownloadedFile =
        client.download(Endpoint.get("${efiBase(accountId)}/statement/export", statementQuery(from, to, direction, q)), fallbackName = "extrato-efi.csv")

    suspend fun efiStatementLine(accountId: String, lineId: String): FinEfiStatementLine =
        client.send(Endpoint.get("${efiBase(accountId)}/statement/${path(lineId)}"))

    /** Comprovante (PDF) de um Pix do extrato. */
    suspend fun efiReceipt(accountId: String, lineId: String): DownloadedFile =
        client.download(Endpoint.get("${efiBase(accountId)}/statement/${path(lineId)}/receipt"), fallbackName = "comprovante.pdf")
}
