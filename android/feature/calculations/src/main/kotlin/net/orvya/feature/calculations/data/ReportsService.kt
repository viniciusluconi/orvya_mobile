package net.orvya.feature.calculations.data

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import net.orvya.kit.ApiClient
import net.orvya.kit.DownloadedFile
import net.orvya.kit.Endpoint
import net.orvya.kit.Query
import net.orvya.kit.boolValue
import net.orvya.kit.get
import net.orvya.kit.stringValue

/** Central de relatórios: contagem, PDF, exportação de dados e as listas de apoio dos filtros. */
class ReportsService(private val client: ApiClient) {
    private fun filtersQuery(filters: ReportFilters) = Query().add("filters", filters.json)

    /** `GET /reports/{type}/count?filters=`. */
    suspend fun count(type: ReportType, filters: ReportFilters): ReportCount =
        client.send(Endpoint.get("/reports/${type.raw}/count", filtersQuery(filters)))

    /** PDF do relatório (`GET /reports/{type}/print?filters=`). */
    suspend fun pdf(type: ReportType, filters: ReportFilters): DownloadedFile =
        client.download(Endpoint.get("/reports/${type.raw}/print", filtersQuery(filters)), "${type.raw}.pdf")

    /** Planilha (XLSX) ou CSV dos dados, pelo destino de cada relatório. */
    suspend fun export(target: ReportExportTarget): DownloadedFile = client.download(Endpoint.get(target.path, target.query), target.fileName)

    /** Planilha de atendimentos com os registros (`GET /reports/consultations/export`). */
    suspend fun exportConsultations(filters: ReportFilters): DownloadedFile =
        client.download(Endpoint.get("/reports/consultations/export", filtersQuery(filters)), "atendimentos.xlsx")

    // MARK: - Listas de apoio

    /** Contas financeiras (`GET /financial/accounts`), com o credenciamento de cobrança. */
    suspend fun accounts(): List<ReportLookup> = lookups(client.send(Endpoint.get("/financial/accounts")))

    /** Centros de custo (`GET /financial/cost-centers`). */
    suspend fun costCenters(): List<ReportLookup> = lookups(client.send(Endpoint.get("/financial/cost-centers")))

    /** Listas de tarefas (`GET /task-lists`). */
    suspend fun taskLists(): List<ReportLookup> = lookups(client.send(Endpoint.get("/task-lists")))

    companion object {
        fun lookups(raw: JsonElement): List<ReportLookup> {
            val list = (raw as? JsonArray) ?: (raw["items"] as? JsonArray) ?: emptyList()
            return list.mapNotNull { v ->
                val id = v["id"].stringValue ?: return@mapNotNull null
                ReportLookup(id, v["name"].stringValue ?: id, v["chargeEnabled"].boolValue == true, v["chargeProvider"].stringValue)
            }
        }
    }
}
