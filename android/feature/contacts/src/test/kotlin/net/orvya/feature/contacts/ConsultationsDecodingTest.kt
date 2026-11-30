package net.orvya.feature.contacts

import java.time.LocalDate
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import net.orvya.feature.contacts.data.Consultation
import net.orvya.feature.contacts.data.ConsultationConversion
import net.orvya.feature.contacts.data.ConsultationFilters
import net.orvya.feature.contacts.data.ConsultationHTML
import net.orvya.feature.contacts.data.ConsultationInput
import net.orvya.feature.contacts.data.ConsultationMatterDraft
import net.orvya.feature.contacts.data.ConsultationsPage
import net.orvya.feature.contacts.data.ConsultationsService
import net.orvya.kit.OrvyaJson
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Respostas montadas a partir de `ConsultationsService.php` (list, get, convert). */
class ConsultationsDecodingTest {
    companion object {
        const val LIST_JSON = """
        {"items":[{"id":"cs1","subject":"Revisão de contrato de aluguel","permissions":{"canEdit":true,"canDelete":false},"status":"ACTIVE",
          "clientIds":["cm1a","cm1b"],"clients":[{"id":"cm1a","name":"Maria Souza"},{"id":"cm1b","name":"—"}],
          "matter":{"id":"m1","title":"Maria Souza x Imobiliária","type":"LAWSUIT"},"responsibleId":"u1","responsibleName":"Carla Mendes",
          "lastNoteAt":"2026-11-20T15:30:00.000Z","notesCount":3,"closedAt":null,"createdAt":"2026-10-01T12:00:00.000Z"}],
         "nextCursor":null,"total":1,"grandTotal":12}
        """

        const val DETAIL_JSON = """
        {"clientIds":["cm1a"],"id":"cs1","tenantId":"t1","subject":"Revisão de contrato de aluguel","status":"CLOSED","matterId":null,
         "responsibleId":"u1","createdById":"u2","closedAt":"2026-11-21T10:00:00.000Z","lastNoteAt":"2026-11-20T15:30:00.000Z",
         "createdAt":"2026-10-01T12:00:00.000Z","updatedAt":"2026-11-21T10:00:00.000Z","deletedAt":null,
         "clients":[{"id":"cm1a","name":"Maria Souza"}],"matter":null,"responsibleName":"Carla Mendes","createdByName":"Rafael Costa",
         "notes":[
          {"id":"n2","tenantId":"t1","consultationId":"cs1","contentHtml":"<p>Cliente trouxe o contrato &amp; os recibos.</p><ul><li>Item <strong>um</strong></li><li>Item dois</li></ul>","occurredAt":"2026-11-20T15:30:00.000Z","authorId":"u1","createdAt":"2026-11-20T15:30:00.000Z","authorName":"Carla Mendes","permissions":{"canEdit":true,"canDelete":true}},
          {"id":"n1","tenantId":"t1","consultationId":"cs1","contentHtml":"<p>Primeiro contato.</p><p>Retorno em 5 dias.</p>","occurredAt":"2026-10-01T12:00:00.000Z","authorId":"u2","createdAt":"2026-10-01T12:00:00.000Z","authorName":"Rafael Costa","permissions":{"canEdit":false,"canDelete":false}}
         ],
         "permissions":{"canEdit":true,"canDelete":true}}
        """
    }

    @Test
    fun decodesList() {
        val page = decode<ConsultationsPage>(LIST_JSON)
        assertEquals(12, page.grandTotal)
        val c = page.items.first()
        assertTrue(c.isActive)
        assertEquals("Maria Souza, —", c.clientNames)
        assertEquals("Maria Souza x Imobiliária", c.matter?.title)
        assertEquals("o id vem do processo quando a lista não traz matterId", "m1", c.linkedMatterId)
        assertEquals(3, c.notesCount)
        assertTrue(c.permissions.canEdit)
        assertFalse(c.permissions.canDelete)
        assertTrue(c.notes.isEmpty())
    }

    @Test
    fun decodesDetailWithNotesAndPlainText() {
        val c = decode<Consultation>(DETAIL_JSON)
        assertEquals("Encerrado", c.statusLabel)
        assertEquals("Rafael Costa", c.createdByName)
        assertEquals(listOf("n2", "n1"), c.notes.map { it.id })
        assertEquals("Cliente trouxe o contrato & os recibos.\n• Item um\n• Item dois", c.notes[0].plainText)
        assertEquals("Primeiro contato.\nRetorno em 5 dias.", c.notes[1].plainText)
        assertTrue(ConsultationHTML.hasRichFormatting(c.notes[0].contentHtml))
        assertFalse(ConsultationHTML.hasRichFormatting(c.notes[1].contentHtml))
        assertFalse(c.notes[1].permissions.canEdit)
    }

    @Test
    fun htmlFromPlainTextEscapes() {
        assertEquals(
            "<p>Linha &lt;1&gt; &amp; &quot;2&quot;</p><p><br></p><p>Fim</p>",
            ConsultationHTML.htmlFromPlainText("Linha <1> & \"2\"\n\nFim\n"),
        )
        assertEquals("Café é  ok", ConsultationHTML.plainText("Caf&#233; &#xE9; &nbsp;ok"))
    }

    @Test
    fun convertAndFilters() {
        val conv = decode<ConsultationConversion>("""{"type":"LAWSUIT","title":"Revisão de contrato","fromConsultationId":"cs1","responsibleId":"u1","clients":[{"id":"cm1a","name":"Maria Souza"}],"notes":"Primeiro contato."}""")
        assertEquals("Maria Souza", conv.clients.first().name)
        var f = ConsultationFilters()
        assertFalse(f.isFiltering)
        assertEquals("ACTIVE", f.query.items.first { it.first == "status" }.second)
        f = f.copy(status = ConsultationFilters.Status.ALL, from = LocalDate.of(2026, 11, 1), clientId = "cm1a")
        assertTrue(f.isFiltering)
        assertEquals("2026-11-01", f.query.items.first { it.first == "from" }.second)
    }

    @Test
    fun requestBodies() {
        val input = ConsultationInput(clientIds = listOf("a"), subject = " Assunto ", matterId = null, noteHtml = "<p>x</p>")
        val json = OrvyaJson.parseToJsonElement(input.toJson().toString()).jsonObject
        assertEquals("Assunto", json["subject"]?.jsonPrimitive?.content)
        assertTrue("sem processo desvincula", json["matterId"] is JsonNull)
        assertNull("sem responsável o servidor usa quem cria", json["responsibleId"])
        assertEquals("<p>x</p>", json["noteHtml"]?.jsonPrimitive?.content)

        val draft = ConsultationMatterDraft(
            parties = listOf(ConsultationMatterDraft.Party(contactId = "cm1a", roleId = "r1", isMainClient = true)),
            responsibleId = "u1",
            fromConsultationId = "cs1",
            cnjNumber = "0001234-56.2026.8.26.0100",
        )
        val m = OrvyaJson.parseToJsonElement(draft.toJson().toString()).jsonObject
        assertEquals("00012345620268260100", m["cnjNumber"]?.jsonPrimitive?.content)
        assertEquals("true", m["parties"]!!.jsonArray.first().jsonObject["isClient"]?.jsonPrimitive?.content)
        assertEquals("PUBLIC", m["visibility"]?.jsonPrimitive?.content)
    }

    @Test
    fun servicePaths() = runTest {
        val server = FakeServer()
        try {
            server.on("POST", "/consultations/cs1/close") { response(200, DETAIL_JSON) }
            server.on("DELETE", "/consultations/cs1/notes/n1") { response(200, DETAIL_JSON) }
            server.on("POST", "/consultations/cs1/notes") { req ->
                val body = OrvyaJson.parseToJsonElement(req.body.readUtf8()).jsonObject
                assertEquals("<p>Novo</p>", body["contentHtml"]?.jsonPrimitive?.content)
                assertNull(body["occurredAt"])
                response(201, DETAIL_JSON)
            }
            server.on("GET", "/consultations/cs1/report") {
                response(
                    200, "%PDF-1.4 teste",
                    mapOf("Content-Type" to "application/pdf", "Content-Disposition" to "attachment; filename*=UTF-8''atendimento-Revis%C3%A3o.pdf"),
                )
            }
            val svc = ConsultationsService(server.client())
            svc.close("cs1")
            svc.deleteNote("cs1", "n1")
            svc.addNote("cs1", "<p>Novo</p>")
            val pdf = svc.report("cs1")
            assertEquals("atendimento-Revisão.pdf", pdf.fileName)
            assertTrue(pdf.isPDF)
        } finally {
            server.shutdown()
        }
    }

    @Test
    fun richTextKeepsListsAndLinks() {
        val text = ContactsRichText.attributed(
            "<p>Veja <a href=\"https://orvya.net\">o site</a></p><ol><li>Um</li><li><strong>Dois</strong></li></ol>",
            androidx.compose.ui.graphics.Color.Blue,
        )
        assertEquals("Veja o site\n1. Um\n2. Dois", text.text)
        assertEquals(1, text.getLinkAnnotations(0, text.length).size)
    }
}
