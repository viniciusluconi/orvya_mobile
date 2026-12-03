package net.orvya.feature.contacts.data

import java.time.Instant
import net.orvya.kit.ApiClient
import net.orvya.kit.DownloadedFile
import net.orvya.kit.Endpoint
import net.orvya.kit.OrvyaInstant
import net.orvya.kit.jsonObjectOf

/**
 * Atendimentos (`backend/app/Modules/Consultations/routes.php`): lista, CRUD, encerrar/reabrir, registros, conversão em
 * processo e relatório em PDF.
 */
internal class ConsultationsService(private val client: ApiClient) {
    /** `GET /consultations` — ordem pelo último registro; `status` padrão ACTIVE. */
    suspend fun list(filters: ConsultationFilters = ConsultationFilters(), cursor: String? = null, limit: Int = 25): ConsultationsPage {
        val q = filters.query.add("limit", limit).add("cursor", cursor)
        return client.send(Endpoint.get("/consultations", q))
    }

    /** Todos os resultados dos filtros (seleção "todos os resultados" do lote; páginas de 100). */
    suspend fun all(filters: ConsultationFilters, max: Int = 3000): List<Consultation> {
        val items = mutableListOf<Consultation>()
        var cursor: String? = null
        do {
            val page = list(filters, cursor, 100)
            items += page.items
            cursor = page.nextCursor
        } while (cursor != null && items.size < max)
        return items
    }

    suspend fun get(id: String): Consultation = client.send(Endpoint.get("/consultations/$id"))

    /** `POST /consultations` — exige `noteHtml`; marca os contatos como clientes. */
    suspend fun create(input: ConsultationInput): Consultation = client.send(Endpoint.post("/consultations", input.toJson()))

    suspend fun update(id: String, input: ConsultationInput): Consultation =
        client.send(Endpoint.put("/consultations/$id", input.copy(noteHtml = null).toJson()))

    suspend fun delete(id: String) = client.execute(Endpoint.delete("/consultations/$id"))

    suspend fun close(id: String): Consultation = client.send(Endpoint.post("/consultations/$id/close"))

    suspend fun reopen(id: String): Consultation = client.send(Endpoint.post("/consultations/$id/reopen"))

    // MARK: Registros

    private fun noteBody(html: String, occurredAt: Instant?) =
        jsonObjectOf("contentHtml" to html, "occurredAt" to occurredAt?.let { OrvyaInstant.format(it) })

    /** `POST /consultations/{id}/notes` — `occurredAt` padrão agora; 422 com texto vazio após a sanitização. */
    suspend fun addNote(id: String, html: String, occurredAt: Instant? = null): Consultation =
        client.send(Endpoint.post("/consultations/$id/notes", noteBody(html, occurredAt)))

    /** `PUT /consultations/{id}/notes/{nid}` — autor ou coordenador. */
    suspend fun updateNote(id: String, noteId: String, html: String, occurredAt: Instant? = null): Consultation =
        client.send(Endpoint.put("/consultations/$id/notes/$noteId", noteBody(html, occurredAt)))

    /** `DELETE /consultations/{id}/notes/{nid}` — 422 `CONSULTATION_NEEDS_NOTE` no último registro. */
    suspend fun deleteNote(id: String, noteId: String): Consultation = client.send(Endpoint.delete("/consultations/$id/notes/$noteId"))

    // MARK: Processo e relatório

    /** `POST /consultations/{id}/convert` — pré-preenchimento do processo (não cria nada). */
    suspend fun convert(id: String, type: String = "LAWSUIT"): ConsultationConversion =
        client.send(Endpoint.post("/consultations/$id/convert", jsonObjectOf("type" to type)))

    /** `POST /matters` com os clientes do atendimento/contato e `fromConsultationId` (vincula o atendimento ao processo). */
    suspend fun createMatter(draft: ConsultationMatterDraft): ConsultationCreatedRef = client.send(Endpoint.post("/matters", draft.toJson()))

    /** `GET /consultations/{id}/report` — ficha em PDF com todos os registros. */
    suspend fun report(id: String): DownloadedFile = client.download(Endpoint.get("/consultations/$id/report"), "atendimento.pdf")
}
