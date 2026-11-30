package net.orvya.feature.contacts

import java.net.URI
import net.orvya.feature.contacts.data.ConsultationInput
import net.orvya.feature.contacts.data.ConsultationsService
import net.orvya.feature.contacts.data.ContactFilters
import net.orvya.feature.contacts.data.ContactsService
import net.orvya.feature.contacts.data.DocumentBatchAction
import net.orvya.feature.contacts.data.DocumentFilters
import net.orvya.feature.contacts.data.DocumentGenerateInput
import net.orvya.feature.contacts.data.DocumentLinkInput
import net.orvya.feature.contacts.data.DocumentLinks
import net.orvya.feature.contacts.data.DocumentUpdate
import net.orvya.feature.contacts.data.DocumentUploadFile
import net.orvya.feature.contacts.data.DocumentsService
import net.orvya.kit.ApiClient
import net.orvya.kit.LookupService
import net.orvya.kit.todayIn
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Documentos e modelos contra o backend real (seed: links, documentos padrão e modelos HTML "…PF/PJ" no Silva). */
class DocumentsIntegrationTest {
    private val pdfBytes = "%PDF-1.4\n1 0 obj<<>>endobj\ntrailer<<>>\n%%EOF\n".toByteArray()

    private suspend fun someClientId(client: ApiClient): String =
        ContactsService(client).list(ContactFilters(isClient = ContactFilters.ClientFilter.CLIENT), limit = 1).items.first().id

    private fun ByteArray.startsWithPK() = size >= 2 && this[0] == 'P'.code.toByte() && this[1] == 'K'.code.toByte()

    @Test
    fun filesUploadDownloadEditReplaceBatchDelete() = integration {
        val s = IT.login()
        val svc = DocumentsService(s.client)
        val consultations = ConsultationsService(s.client)
        val clientId = someClientId(s.client)
        val description = "Documento ${IT.uniqueSuffix()}"
        val text = "conteúdo de teste do app Android".toByteArray()

        assertApiError(422) { svc.upload(emptyList(), description) }
        val created = svc.upload(
            listOf(DocumentUploadFile(pdfBytes, "teste.pdf"), DocumentUploadFile(text, "nota.txt")),
            description, DocumentLinks(contactId = clientId),
        )
        var consultationId: String? = null
        try {
            assertEquals(2, created.size)
            assertTrue(created.all { it.kind == "FILE" && it.canEdit && it.contact?.id == clientId && it.responsibleId == s.me.user.id })
            val pdf = created.first { it.fileName == "teste.pdf" }
            val txt = created.first { it.fileName == "nota.txt" }
            assertTrue(pdf.isPDF)

            val found = svc.list(DocumentFilters(q = description, contactId = clientId, kind = "FILE"))
            assertEquals(created.map { it.id }.toSet(), found.items.map { it.id }.toSet())
            val today = todayIn()
            assertEquals(2, svc.list(DocumentFilters(q = description, period = DocumentFilters.Period.CREATED, from = today, to = today)).items.size)

            val downloaded = svc.file(txt)
            assertArrayEquals(text, downloaded.data)
            assertEquals("nota.txt", downloaded.fileName)
            assertTrue(svc.download(pdf.id).isPDF)

            val consultation = consultations.create(ConsultationInput(listOf(clientId), "Vínculo $description", noteHtml = "<p>Vínculo do documento</p>"))
            consultationId = consultation.id
            val edited = svc.update(txt.id, DocumentUpdate.withLinks("$description editado", DocumentLinks(consultationId = consultation.id, contactId = null)))
            assertEquals("$description editado", edited.description)
            assertEquals(consultation.id, edited.consultation?.id)
            assertNull("null desvincula a pessoa", edited.contact)
            assertApiError(422) { svc.update(txt.id, DocumentUpdate(description = "")) }

            val replaced = svc.replaceFile(txt.id, DocumentUploadFile(pdfBytes, "substituto.pdf"), DocumentUpdate(description = "$description substituído"))
            assertEquals("substituto.pdf", replaced.fileName)
            assertEquals("campos ausentes mantêm os vínculos", consultation.id, replaced.consultation?.id)
            assertTrue(svc.download(txt.id).isPDF)

            val shared = svc.batch(listOf(pdf.id, txt.id), DocumentBatchAction.SHARE)
            assertEquals(setOf(pdf.id, txt.id), shared.updated.toSet())
            assertTrue(svc.get(pdf.id).shareWithClient)
            svc.batch(listOf(pdf.id), DocumentBatchAction.UNSHARE)
            assertFalse(svc.get(pdf.id).shareWithClient)
            val other = LookupService(s.client).members().first { it.userId != s.me.user.id && (it.status == null || it.status == "ACTIVE") }
            assertEquals(listOf(pdf.id), svc.batch(listOf(pdf.id), DocumentBatchAction.RESPONSIBLE, other.userId).updated)
            assertEquals(other.userId, svc.get(pdf.id).responsibleId)
            assertApiError(422) { svc.batch(listOf(pdf.id), DocumentBatchAction.RESPONSIBLE) }

            val removed = svc.batchAll(listOf(pdf.id, txt.id), DocumentBatchAction.DELETE)
            assertEquals(setOf(pdf.id, txt.id), removed.updated.toSet())
            assertApiError(404) { svc.get(pdf.id) }
            assertApiError(404) { svc.download(txt.id) }
        } finally {
            runCatching { svc.batchAll(created.map { it.id }, DocumentBatchAction.DELETE) }
            consultationId?.let { runCatching { consultations.delete(it) } }
        }
    }

    @Test
    fun linkDocument() = integration {
        val s = IT.login()
        val svc = DocumentsService(s.client)
        val description = "Link ${IT.uniqueSuffix()}"
        assertApiError(422) { svc.createLink(DocumentLinkInput("javascript:alert(1)", description)) }
        val link = svc.createLink(DocumentLinkInput("exemplo.com.br/pasta", description))
        try {
            assertEquals("LINK", link.kind)
            assertEquals("https://exemplo.com.br/pasta", link.url)
            assertEquals("exemplo.com.br", URI(link.linkURL!!).host)
            assertEquals("https://exemplo.com.br/outra", svc.update(link.id, DocumentUpdate(url = "https://exemplo.com.br/outra")).url)
            assertApiError(422, "DOCUMENT_IS_LINK") { svc.replaceFile(link.id, DocumentUploadFile(pdfBytes, "x.pdf")) }
            assertApiError(422, "DOCUMENT_NOT_STANDARD") { svc.export(link.id) }
        } finally {
            svc.delete(link.id)
        }
        assertApiError(404) { svc.get(link.id) }
    }

    @Test
    fun templatesRenderStandardDocumentAndGenerateDocx() = integration {
        val s = IT.login()
        val svc = DocumentsService(s.client)
        val clientId = someClientId(s.client)
        val html = svc.templates().firstOrNull { !it.isDocx } ?: error("o seed cria modelos HTML")
        assertTrue(svc.templateVariables().any { g -> g.items.any { it.key == "cliente.nome" } })
        assertFalse(svc.docxVariables().isEmpty())
        svc.capabilities()
        assertEquals(html.title, svc.template(html.id).title)

        val rendered = svc.render(html.id, null, null, clientId)
        assertFalse(rendered.contentHtml.isEmpty())
        assertFalse("variáveis preenchidas", rendered.contentHtml.contains("{{cliente.nome}}"))

        val title = "Padrão ${IT.uniqueSuffix()}"
        val standard = svc.createFromTemplate(html.id, clientId, title, contentHtml = rendered.contentHtml)
        val toDelete = mutableListOf(standard.id)
        try {
            assertEquals("STANDARD", standard.kind)
            assertTrue(standard.isStandardHTML)
            assertEquals(html.id, standard.template?.id)
            assertEquals(clientId, standard.contact?.id)
            assertNotNull(svc.get(standard.id).contentHtml)
            assertTrue(svc.export(standard.id, "pdf", title).isPDF)
            assertTrue(svc.export(standard.id, "docx", title).data.startsWithPK())

            val input = DocumentGenerateInput(templateId = html.id, title = "Gerado ${IT.uniqueSuffix()}", contactId = clientId, responsibleId = s.me.user.id)
            assertFalse(svc.previewTitle(input).isEmpty())
            val generated = svc.generate(input)
            toDelete += generated.id
            assertEquals("STANDARD", generated.kind)
            assertTrue(generated.fileName ?: "", generated.fileName?.endsWith(".docx") == true)
            assertTrue(svc.file(generated).data.startsWithPK())
            assertApiError(422, "FORMAT_UNAVAILABLE") { svc.export(generated.id, "pdf") }

            assertTrue(svc.downloadTemplate(html.id).data.startsWithPK())
        } finally {
            svc.batchAll(toDelete, DocumentBatchAction.DELETE)
        }
    }

    @Test
    fun templateAdministrationIsAdminOnly() = integration {
        val admin = IT.login()
        val svc = DocumentsService(admin.client)
        val source = svc.templates().first { !it.isDocx }
        val copy = svc.duplicateTemplate(source.id)
        try {
            assertTrue(copy.title, copy.title.endsWith("(cópia)"))
            val renamed = svc.saveHTMLTemplate(copy.id, "${copy.title} Android", "<p>{{cliente.nome}}</p>")
            assertEquals("${copy.title} Android", renamed.title)

            val ids = svc.templates().map { it.id }
            svc.reorderTemplates(ids.reversed())
            assertEquals(ids.reversed(), svc.templates().map { it.id })
            svc.reorderTemplates(ids)
            assertApiError(422) { svc.reorderTemplates(ids.drop(1)) }
            assertApiError(422) { svc.inspectDocx(DocumentUploadFile("x".toByteArray(), "nao-e-word.txt")) }

            val collaborator = DocumentsService(IT.login(IT.Account.COLLABORATOR).client)
            assertTrue("todos veem os modelos", collaborator.templates().any { it.id == copy.id })
            assertApiError(403) { collaborator.duplicateTemplate(copy.id) }
            assertApiError(403) { collaborator.deleteTemplate(copy.id) }
            assertApiError(403) { collaborator.reorderTemplates(ids) }
        } finally {
            svc.deleteTemplate(copy.id)
        }
        assertApiError(404) { svc.template(copy.id) }
    }

    @Test
    fun collaboratorCannotEditOthersDocuments() = integration {
        val collaborator = IT.login(IT.Account.COLLABORATOR)
        val svc = DocumentsService(collaborator.client)
        val others = svc.all(DocumentFilters(), max = 200).firstOrNull { !it.canEdit } ?: error("o seed tem documentos de outros responsáveis")
        assertApiError(403) { svc.update(others.id, DocumentUpdate(description = "Alterado")) }
        assertApiError(403) { svc.delete(others.id) }
        assertEquals("o lote não aborta; o item fica em falha", listOf(others.id), svc.batch(listOf(others.id), DocumentBatchAction.DELETE).failed)
        assertEquals(others.id, svc.get(others.id).id)

        // Envio próprio: quem cria edita e exclui.
        val doc = svc.upload(listOf(DocumentUploadFile(pdfBytes, "meu.pdf")), "Meu ${IT.uniqueSuffix()}").first()
        assertTrue(doc.canEdit)
        svc.delete(doc.id)
    }

    @Test
    fun otherOfficeCannotReachSilvaDocuments() = integration {
        val silva = IT.login()
        val first = DocumentsService(silva.client).list(limit = 1).items.first()
        val id = first.id
        val svc = DocumentsService(IT.login(IT.Account.OTHER_OFFICE).client)
        assertApiError(404) { svc.get(id) }
        assertApiError(404) { svc.download(id) }
        assertApiError(404) { svc.update(id, DocumentUpdate(description = "x")) }
        assertApiError(404) { svc.delete(id) }
        assertEquals(listOf(id), svc.batch(listOf(id), DocumentBatchAction.DELETE).failed)
        assertFalse(svc.list(DocumentFilters(q = first.description)).items.any { it.id == id })
    }
}
