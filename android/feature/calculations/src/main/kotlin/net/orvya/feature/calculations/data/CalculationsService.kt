package net.orvya.feature.calculations.data

import kotlinx.serialization.json.JsonElement
import net.orvya.kit.ApiClient
import net.orvya.kit.DownloadedFile
import net.orvya.kit.Endpoint
import net.orvya.kit.HttpMethod
import net.orvya.kit.MultipartForm
import net.orvya.kit.Query
import net.orvya.kit.nilIfBlank

/**
 * Cálculos do escritório: atualização judicial (`/calculations`), RGPS pela Fábrica de Cálculos (`/rgps-calculations`,
 * `/rgps/...`) e a biblioteca "Meus cálculos" (`/saved-calculations`).
 */
class CalculationsService(private val client: ApiClient) {

    // MARK: - Atualização judicial

    data class ListFilter(val q: String? = null, val status: String? = null, val matterId: String? = null, val contactId: String? = null)

    /** `GET /calculations` (paginação por deslocamento, `limit` 1–100). */
    suspend fun list(filter: ListFilter = ListFilter(), offset: Int = 0, limit: Int = 25): CalcOffsetPage<CalcListItem> {
        val q = Query()
            .add("q", filter.q.nilIfBlank)
            .add("status", filter.status)
            .add("matterId", filter.matterId)
            .add("contactId", filter.contactId)
            .add("offset", offset)
            .add("limit", limit)
        return client.send(Endpoint.get("/calculations", q))
    }

    /** Índices com a cobertura das séries (`GET /calculations/indices`). */
    suspend fun indices(): List<CalcIndexInfo> = client.send<CalcIndexList>(Endpoint.get("/calculations/indices")).items

    suspend fun get(id: String): CalcDetail = client.send(Endpoint.get("/calculations/$id"))

    /** Grava um rascunho novo (201 `{id}`). */
    suspend fun create(envelope: CalcEnvelope): String = client.send<CalcCreated>(Endpoint.post("/calculations", envelope.toJson())).id

    /** Edita (volta a rascunho); `expectedUpdatedAt` dá 409 `CALCULATION_CHANGED` se outra sessão alterou. */
    suspend fun update(id: String, envelope: CalcEnvelope): String = client.send<CalcCreated>(Endpoint.put("/calculations/$id", envelope.toJson())).id

    suspend fun delete(id: String) = client.execute(Endpoint.delete("/calculations/$id"))

    /** Calcula a versão salva e guarda o resultado. */
    suspend fun run(id: String): CalcComputeResponse = client.send(Endpoint.post("/calculations/$id/run"))

    suspend fun duplicate(id: String): String = client.send<CalcCreated>(Endpoint.post("/calculations/$id/duplicate")).id

    /** Simulação sem gravar (`POST /calculations/compute`). */
    suspend fun compute(input: CalcInput): CalcComputeResponse = client.send(Endpoint.post("/calculations/compute", input.toJson()))

    /** PDF da memória do último resultado (409 `CALCULATION_DRAFT` sem cálculo). */
    suspend fun pdf(id: String): DownloadedFile = client.download(Endpoint.get("/calculations/$id/pdf"), "calculo.pdf")

    /** PDF de uma entrada sem gravar (`POST /calculations/pdf`). */
    suspend fun previewPdf(input: CalcInput): DownloadedFile = client.download(Endpoint.post("/calculations/pdf", input.toJson()), "calculo.pdf")

    /** Salva o PDF em Documentos (exige o plano `documents`). */
    suspend fun savePdf(id: String): String = client.send<CalcDocumentCreated>(Endpoint.post("/calculations/$id/save-pdf")).documentId

    // MARK: - Meus cálculos

    data class LibraryFilter(val q: String? = null, val type: String? = null, val matterId: String? = null, val contactId: String? = null)

    suspend fun library(filter: LibraryFilter = LibraryFilter(), offset: Int = 0, limit: Int = 30): CalcOffsetPage<SavedCalcItem> {
        val q = Query()
            .add("q", filter.q.nilIfBlank)
            .add("type", filter.type)
            .add("matterId", filter.matterId)
            .add("contactId", filter.contactId)
            .add("offset", offset)
            .add("limit", limit)
        return client.send(Endpoint.get("/saved-calculations", q))
    }

    // MARK: - RGPS

    suspend fun rgpsStatus(): RgpsIntegrationStatus = client.send(Endpoint.get("/rgps/status"))

    data class RgpsListFilter(
        val q: String? = null,
        val kind: String? = null,
        val status: String? = null,
        val matterId: String? = null,
        val contactId: String? = null,
    )

    suspend fun rgpsList(filter: RgpsListFilter = RgpsListFilter(), offset: Int = 0, limit: Int = 30): CalcOffsetPage<RgpsListItem> {
        val q = Query()
            .add("q", filter.q.nilIfBlank)
            .add("kind", filter.kind)
            .add("status", filter.status)
            .add("matterId", filter.matterId)
            .add("contactId", filter.contactId)
            .add("offset", offset)
            .add("limit", limit)
        return client.send(Endpoint.get("/rgps-calculations", q))
    }

    suspend fun rgpsGet(id: String): RgpsDetail = client.send(Endpoint.get("/rgps-calculations/$id"))

    suspend fun rgpsCreate(body: RgpsSaveBody): String = client.send<CalcCreated>(Endpoint.post("/rgps-calculations", body.toJson())).id

    suspend fun rgpsUpdate(id: String, body: RgpsSaveBody): String = client.send<CalcCreated>(Endpoint.put("/rgps-calculations/$id", body.toJson())).id

    suspend fun rgpsDelete(id: String) = client.execute(Endpoint.delete("/rgps-calculations/$id"))

    suspend fun rgpsDuplicate(id: String): String = client.send<CalcCreated>(Endpoint.post("/rgps-calculations/$id/duplicate")).id

    /** Envia à fila da Fábrica (200 com `status = QUEUED`); acompanhe com `rgpsGet` a cada 3 s. */
    suspend fun rgpsRun(id: String): RgpsDetail = client.send(Endpoint.post("/rgps-calculations/$id/run"))

    /** Demonstrativo em PDF (`tempo`, `rmi`, `atrasados`, `alcada`). */
    suspend fun rgpsPdf(id: String, part: String, fallbackName: String? = null): DownloadedFile =
        client.download(Endpoint.get("/rgps-calculations/$id/pdf/$part"), fallbackName ?: "$part.pdf")

    suspend fun rgpsSavePdf(id: String, part: String): String =
        client.send<CalcDocumentCreated>(Endpoint.post("/rgps-calculations/$id/save-pdf/$part")).documentId

    /** Envia um documento para leitura pela Fábrica (202 `{id}`); nada é gravado no escritório. */
    suspend fun startReading(type: RgpsReadingType, fileName: String, data: ByteArray, mimeType: String): String {
        val form = MultipartForm().addFile("file", data, fileName, mimeType)
        return client.send<RgpsReadingStarted>(Endpoint.multipart(HttpMethod.POST, "/rgps/readings/${type.raw}", form)).id
    }

    suspend fun reading(id: String): RgpsReading = client.send(Endpoint.get("/rgps/readings/$id"))

    /** Pesquisa de tempo especial (`termo`, decretos e tipos em CSV, `size` ≤ 50). */
    suspend fun specialTime(term: String?, decrees: List<String>, types: List<String>, page: Int = 1, size: Int = 20): RgpsSpecialTimePage {
        val q = Query()
            .add("termo", term.nilIfBlank)
            .add("decretos", if (decrees.isEmpty()) null else decrees.joinToString(","))
            .add("tipos", if (types.isEmpty()) null else types.joinToString(","))
            .add("page", page)
            .add("size", size)
        return client.send(Endpoint.get("/rgps/special-time", q))
    }

    /** Tabelas de reajuste ou de piso e teto (`AAAA-MM`). */
    suspend fun table(table: String, from: String?, to: String?): List<JsonElement> {
        val q = Query().add("competenciaInicial", from).add("competenciaFinal", to)
        return client.send<RgpsTableResponse>(Endpoint.get("/rgps/tables/$table", q)).items
    }

    /** Segmentador de PDF: devolve um PDF (um intervalo) ou um ZIP (vários). */
    suspend fun splitPdf(fileName: String, data: ByteArray, ranges: String): DownloadedFile {
        val form = MultipartForm().addFile("file", data, fileName, "application/pdf").add("ranges", ranges)
        return client.download(Endpoint.multipart(HttpMethod.POST, "/rgps/pdf-split", form), "segmentos.zip")
    }
}
