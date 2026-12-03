package net.orvya.feature.activities.data

import java.time.Instant
import kotlinx.serialization.json.JsonElement
import net.orvya.kit.ApiClient
import net.orvya.kit.Endpoint
import net.orvya.kit.Page
import net.orvya.kit.jsonObjectOf

/** Notificações e sugestões de audiência (`backend/app/Modules/Alerts`). Funcionam também no modo somente leitura. */
class AlertsService(private val client: ApiClient) {
    suspend fun list(query: AlertListQuery): Page<AlertItem> = client.send(Endpoint.get("/alerts", query.queryItems))

    suspend fun counts(): AlertCounts = client.send(Endpoint.get("/alerts/counts"))

    /** Marca como lida (o `createdAt` acelera a busca no servidor particionado). */
    suspend fun markRead(id: String, createdAt: Instant? = null): AlertItem =
        client.send(Endpoint.post("/alerts/$id/read", jsonObjectOf("createdAt" to createdAt?.apiString())))

    suspend fun markUnread(id: String): AlertItem = client.send(Endpoint.post("/alerts/$id/unread"))

    /** Todas da aba aberta: categoria, só as importantes ou todas. */
    suspend fun markAllRead(category: AlertCategory? = null, importantOnly: Boolean = false): AlertBulkResult =
        client.send(Endpoint.post("/alerts/read-all", jsonObjectOf("category" to category?.raw, "important" to if (importantOnly) true else null)))

    suspend fun markAllUnread(category: AlertCategory? = null, importantOnly: Boolean = false): AlertBulkResult =
        client.send(Endpoint.post("/alerts/unread-all", jsonObjectOf("category" to category?.raw, "important" to if (importantOnly) true else null)))

    suspend fun setImportant(id: String, important: Boolean): AlertItem =
        client.send(Endpoint.patch("/alerts/$id/important", jsonObjectOf("important" to important)))

    // MARK: - Sugestões de audiência

    /** A sugestão tratada (audiência criada, remarcada ou cancelada) deixa de aparecer no aviso. */
    suspend fun markSuggestionHandled(alertId: String, movementId: String) =
        client.execute(Endpoint.post("/alerts/$alertId/hearing-suggestions/$movementId/handled"))

    /** Voto "correta" (UP) ou "incorreta" (DOWN); o negativo oculta a sugestão. */
    suspend fun voteSuggestion(alertId: String, movementId: String, up: Boolean): HearingFeedbackResult =
        client.send(Endpoint.post("/alerts/$alertId/hearing-suggestions/$movementId/feedback", jsonObjectOf("vote" to if (up) "UP" else "DOWN")))

    suspend fun removeSuggestionVote(alertId: String, movementId: String) =
        client.execute(Endpoint.delete("/alerts/$alertId/hearing-suggestions/$movementId/feedback"))

    /** Sugestões da lista de andamentos do processo (sem depender do aviso). */
    suspend fun matterSuggestions(matterId: String): List<HearingSuggestion> {
        val root: JsonElement = client.send(Endpoint.get("/matters/$matterId/hearing-suggestions"))
        return AlertsMatterHearingSuggestions.parse(root)
    }

    suspend fun voteMatterSuggestion(matterId: String, movementId: String, up: Boolean): HearingFeedbackResult =
        client.send(Endpoint.post("/matters/$matterId/hearing-suggestions/$movementId/feedback", jsonObjectOf("vote" to if (up) "UP" else "DOWN")))

    suspend fun removeMatterSuggestionVote(matterId: String, movementId: String) =
        client.execute(Endpoint.delete("/matters/$matterId/hearing-suggestions/$movementId/feedback"))
}
