package net.orvya.feature.contacts

import java.time.LocalDate
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import net.orvya.feature.contacts.data.DocumentBatchResult
import net.orvya.feature.contacts.data.DocumentDocxInspection
import net.orvya.feature.contacts.data.DocumentDocxVariableGroup
import net.orvya.feature.contacts.data.DocumentFilters
import net.orvya.feature.contacts.data.DocumentLinks
import net.orvya.feature.contacts.data.DocumentRecord
import net.orvya.feature.contacts.data.DocumentRendered
import net.orvya.feature.contacts.data.DocumentTemplate
import net.orvya.feature.contacts.data.DocumentTemplateVariableGroup
import net.orvya.feature.contacts.data.DocumentUpdate
import net.orvya.feature.contacts.data.DocumentUploadFile
import net.orvya.feature.contacts.data.DocumentsService
import net.orvya.kit.OrvyaJson
import net.orvya.kit.Page
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Respostas montadas a partir de `DocumentsService::decorate` e `TemplatesService` (list, inspect, render). */
class DocumentsDecodingTest {
    companion object {
        const val FILE_JSON = """{"id":"d1","kind":"FILE","description":"Contrato assinado","url":null,"fileName":"contrato.pdf","mimeType":"application/pdf","sizeBytes":204800,"templateId":null,"template":null,"matterId":"m1","matter":{"id":"m1","title":"Maria Souza x INSS","type":"LAWSUIT"},"consultationId":null,"consultation":null,"contactId":"cm1a","contact":{"id":"cm1a","name":"Maria Souza"},"responsibleId":"u1","createdById":"u1","shareWithClient":true,"canEdit":true,"createdAt":"2026-11-01T12:00:00.000Z","updatedAt":"2026-11-02T12:00:00.000Z"}"""

        val PAGE_JSON = """
        {"items":[$FILE_JSON,
         {"id":"d2","kind":"LINK","description":"Pasta no Drive","url":"drive.example.com/pasta","fileName":null,"mimeType":null,"sizeBytes":null,"templateId":null,"template":null,"matterId":null,"matter":null,"consultationId":"cs1","consultation":{"id":"cs1","subject":"Revisão de contrato"},"contactId":null,"contact":null,"responsibleId":"u2","createdById":"u1","shareWithClient":false,"canEdit":false,"createdAt":"2026-11-01T12:00:00.000Z","updatedAt":"2026-11-01T12:00:00.000Z"},
         {"id":"d3","kind":"STANDARD","description":"Procuração PF — Maria Souza","url":null,"fileName":null,"mimeType":null,"sizeBytes":null,"templateId":"tp1","template":{"id":"tp1","title":"Procuração PF"},"contentHtml":"<p>Outorgante: Maria</p>","matterId":"m1","matter":{"id":"m1","title":"Maria Souza x INSS","type":"LAWSUIT"},"consultationId":null,"consultation":null,"contactId":"cm1a","contact":{"id":"cm1a","name":"Maria Souza"},"responsibleId":"u1","createdById":"u1","shareWithClient":false,"canEdit":true,"createdAt":"2026-11-01T12:00:00.000Z","updatedAt":"2026-11-01T12:00:00.000Z"}
        ],"nextCursor":"eyJvIjoyNX0","total":30}
        """
    }

    @Test
    fun decodesKindsAndSubtitles() {
        val page = decode<Page<DocumentRecord>>(PAGE_JSON)
        assertEquals(30, page.total)
        val (file, link, standard) = page.items
        assertTrue(file.isPDF)
        assertFalse(file.isStandardHTML)
        assertTrue(file.subtitle.startsWith("contrato.pdf · "))
        assertEquals("Maria Souza x INSS", file.matter?.title)
        assertTrue(file.shareWithClient)
        assertEquals("Link", link.kindLabel)
        assertEquals("https://drive.example.com/pasta", link.linkURL)
        assertEquals("Revisão de contrato", link.consultation?.subject)
        assertFalse(link.canEdit)
        assertTrue(standard.isStandardHTML)
        assertEquals("Modelo: Procuração PF", standard.subtitle)
        assertEquals("<p>Outorgante: Maria</p>", standard.contentHtml)
    }

    @Test
    fun templatesAndHelpers() {
        val templates = decode<List<DocumentTemplate>>("""[{"id":"tp1","tenantId":"t1","title":"Procuração PF","contentHtml":"<p>{{cliente.nome}}</p>","fileName":null,"storageKey":null,"sourceName":null,"customVariables":null,"position":0,"authorId":null,"sizeBytes":null,"createdAt":"2026-10-26T13:00:00.000Z","updatedAt":"2026-10-26T13:00:00.000Z","authorName":"Orvya"},{"id":"tp2","title":"Contrato","contentHtml":"","fileName":"Contrato - ${'$'}{Nome_pessoa}","storageKey":"tenants/t1/templates/x.docx","sourceName":"contrato.docx","customVariables":[{"name":"Valor_acordado","label":"Valor acordado"}],"position":1,"authorId":"u1","sizeBytes":"10240","authorName":"Carla Mendes"}]""")
        assertFalse(templates[0].isDocx)
        assertTrue(templates[0].customVariables.isEmpty())
        assertEquals("Procuração PF", templates[0].baseTitle)
        assertFalse(templates[0].hasTitleVariables)
        assertTrue(templates[1].isDocx)
        assertTrue(templates[1].hasTitleVariables)
        assertEquals("Valor acordado", templates[1].customVariables.first().label)
        assertEquals(10240, templates[1].sizeBytes)

        val vars = decode<List<DocumentTemplateVariableGroup>>("""[{"group":"Cliente","items":[{"key":"cliente.nome","label":"Nome do cliente"}]}]""")
        assertEquals("cliente.nome", vars.first().items.first().key)
        val docx = decode<List<DocumentDocxVariableGroup>>("""[{"title":"Escritório e outros","variables":[{"label":"Nome","name":"Nome_escritório"},{"label":"Logo","name":"Logo_escritório","hint":"Imagem do logotipo do escritório"}]}]""")
        assertEquals("${'$'}{Nome_escritório}", docx.first().variables.first().token)
        val insp = decode<DocumentDocxInspection>("""{"variables":["Nome_pessoa"],"custom":["Valor_acordado"]}""")
        assertEquals(listOf("Valor_acordado"), insp.custom)
        val rendered = decode<DocumentRendered>("""{"templateId":"tp1","title":"Procuração PF","contentHtml":"<p>Maria</p>"}""")
        assertEquals("<p>Maria</p>", rendered.contentHtml)
        val batch = decode<DocumentBatchResult>("""{"updated":["d1"],"failed":["d2"]}""")
        assertEquals(listOf("d2"), batch.failed)
    }

    @Test
    fun updateDistinguishesAbsentFromNull() {
        val unlink = DocumentUpdate.withLinks("Novo", DocumentLinks(matterId = null, consultationId = "cs1", contactId = null, responsibleId = null))
        val json = OrvyaJson.parseToJsonElement(unlink.toJson().toString()).jsonObject
        assertTrue(json["matterId"] is JsonNull)
        assertEquals("cs1", json["consultationId"]?.jsonPrimitive?.content)
        assertTrue(json["contactId"] is JsonNull)
        assertNull("responsável só muda quando preenchido", json["responsibleId"])
        val share = OrvyaJson.parseToJsonElement(DocumentUpdate(shareWithClient = true).toJson().toString()).jsonObject
        assertEquals(1, share.size)
        assertEquals("true", share["shareWithClient"]?.jsonPrimitive?.content)
        assertEquals("", unlink.multipartFields.first { it.first == "matterId" }.second)

        val f = DocumentFilters(period = DocumentFilters.Period.CREATED, from = LocalDate.of(2026, 11, 1), matterId = "m1")
        val q = f.query.items
        assertEquals("2026-11-01", q.first { it.first == "createdFrom" }.second)
        assertEquals("UPDATED_DESC", q.first { it.first == "sort" }.second)
        assertNull(q.firstOrNull { it.first == "updatedFrom" })
    }

    @Test
    fun uploadMultipartAndDownloads() = runTest {
        val server = FakeServer()
        try {
            server.on("POST", "/documents") { req ->
                val body = req.body.readUtf8()
                assertTrue("vários arquivos vão como files[]", body.contains("name=\"files[]\"; filename=\"a.pdf\""))
                assertTrue(body.contains("name=\"files[]\"; filename=\"b.png\""))
                assertTrue(body.contains("name=\"description\"\r\n\r\nRG e CPF"))
                assertTrue(body.contains("name=\"contactId\"\r\n\r\ncm1a"))
                assertFalse(body.contains("name=\"matterId\""))
                response(201, "[$FILE_JSON,${FILE_JSON.replace("\"d1\"", "\"d9\"")}]")
            }
            server.on("GET", "/documents/d3/export") { req ->
                assertEquals("format=pdf", req.requestUrl?.encodedQuery)
                response(200, "%PDF-1.7", mapOf("Content-Type" to "application/pdf", "Content-Disposition" to "attachment; filename*=UTF-8''Procura%C3%A7%C3%A3o.pdf"))
            }
            server.on("POST", "/document-templates/docx") { req ->
                val body = req.body.readUtf8()
                assertTrue(body.contains("name=\"customVariables\"\r\n\r\n[{\"label\":\"Valor\",\"name\":\"Valor_acordado\"}]"))
                response(201, """{"id":"tp9","title":"Contrato","customVariables":[{"name":"Valor_acordado","label":"Valor"}],"storageKey":"k.docx"}""")
            }
            val svc = DocumentsService(server.client())
            val created = svc.upload(
                listOf(DocumentUploadFile("x".toByteArray(), "a.pdf"), DocumentUploadFile("y".toByteArray(), "b.png")),
                " RG e CPF ",
                DocumentLinks(contactId = "cm1a"),
            )
            assertEquals(listOf("d1", "d9"), created.map { it.id })
            val page = decode<Page<DocumentRecord>>(PAGE_JSON)
            val pdf = svc.file(page.items[2])
            assertEquals("Procuração.pdf", pdf.fileName)
            val tpl = svc.saveDocxTemplate(
                title = "Contrato", fileName = "Contrato",
                customVariables = listOf(DocumentTemplate.CustomVariable("Valor_acordado", "Valor")),
                file = DocumentUploadFile("PK".toByteArray(), "c.docx"),
            )
            assertTrue(tpl.isDocx)
        } finally {
            server.shutdown()
        }
    }
}
