package net.orvya.feature.platform

import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonElement
import net.orvya.feature.platform.data.OdsignService
import net.orvya.feature.platform.data.PortalDocument
import net.orvya.feature.platform.data.PortalEmail
import net.orvya.feature.platform.data.PortalPhone
import net.orvya.feature.platform.data.PortalProfileUpdate
import net.orvya.feature.platform.data.PortalService
import net.orvya.kit.Endpoint
import net.orvya.kit.Page
import net.orvya.kit.get
import net.orvya.kit.jsonObjectOf
import net.orvya.kit.stringValue
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

/**
 * Porte de `PortalIntegrationTests.swift`: Portal do Cliente contra o seed de desenvolvimento. `cliente@silva.demo` é o
 * cliente principal de um processo do Silva, com os andamentos desse processo e o "Relatório demonstrativo" compartilhados.
 */
class PortalIntegrationTest {
    @Before
    fun requireServer() {
        IT.requireServer()
    }

    @Test
    fun portalReadsMattersDocumentsInvoicesAndNews() = runBlocking {
        val session = IT.login(IT.Account.PORTAL_CLIENT)
        assertEquals("PORTAL", session.me.sessionKind)
        assertTrue(session.me.isPortal)
        val portal = PortalService(session.client)

        val me = portal.me()
        assertEquals(session.me.tenant?.id, me.office?.id)
        assertFalse(me.contact.name.isEmpty())

        val matters = portal.matters()
        assertFalse("o cliente principal tem ao menos um processo", matters.isEmpty())
        var sharedPDF: PortalDocument? = null
        for (m in matters) {
            val detail = portal.matter(m.id)
            assertEquals(m.id, detail.id)
            assertEquals(m.title, detail.title)
            // Andamentos: só os compartilhados (com texto) ou os explicados (sem o texto do andamento).
            detail.movements.forEach { mv -> assertTrue(mv.contentHtml != null || mv.explanation != null) }
            if (sharedPDF == null) sharedPDF = detail.documents.firstOrNull { it.description.startsWith("Relatório demonstrativo") }
        }
        val others = portal.documents()
        if (sharedPDF == null) sharedPDF = others.firstOrNull { it.description.startsWith("Relatório demonstrativo") }
        val doc = sharedPDF
        assertNotNull("o seed compartilha o relatório demonstrativo com o cliente", doc)
        val file = portal.download(doc!!.id, "relatorio.pdf")
        assertTrue(file.isPDF)
        assertTrue(file.data.isNotEmpty())

        val invoices = portal.invoices()
        assertFalse("faturas canceladas não aparecem", invoices.any { it.status == "CANCELED" })
        portal.news()
        Unit
    }

    @Test
    fun profileUpdateRoundTrip() = runBlocking {
        val session = IT.login(IT.Account.PORTAL_CLIENT)
        val portal = PortalService(session.client)
        val original = portal.profile()
        val restore = PortalProfileUpdate(original.phones, original.emails, original.addresses)
        try {
            val suffix = IT.uniqueSuffix().takeLast(4)
            val extra = PortalPhone(type = "WHATSAPP", number = "(11) 9$suffix-0000")
            val changed = portal.updateProfile(PortalProfileUpdate(original.phones + extra, original.emails, original.addresses))
            assertTrue(changed.phones.any { it.number == extra.number })

            // Validação do servidor: e-mail inválido volta com o caminho do campo.
            assertApiError(status = 422) {
                portal.updateProfile(PortalProfileUpdate(original.phones, listOf(PortalEmail(type = "PERSONAL", address = "invalido")), original.addresses))
            }
        } finally {
            val restored = portal.updateProfile(restore)
            assertEquals(original.phones.map { it.number }, restored.phones.map { it.number })
            assertEquals(original.emails.map { it.address.lowercase() }, restored.emails.map { it.address.lowercase() })
            assertEquals(original.addresses.size, restored.addresses.size)
        }
    }

    @Test
    fun portalAndOfficeWorldsAreSeparated() = runBlocking {
        val portal = IT.login(IT.Account.PORTAL_CLIENT)
        // Rotas do escritório e da plataforma: 404 para a sessão do portal.
        assertApiError(status = 404) { OdsignService(portal.client).connection() }
        assertApiError(status = 404) { portal.client.send<JsonElement>(Endpoint.get("/superadmin/dashboard")) }

        // Rotas do portal: 404 para a sessão do app (equipe), de qualquer perfil.
        val coordinator = IT.login(IT.Account.coordinator)
        assertApiError(status = 404) { PortalService(coordinator.client).matters() }
        val collaborator = IT.login(IT.Account.COLLABORATOR)
        assertApiError(status = 404) { PortalService(collaborator.client).me() }
    }

    @Test
    fun otherOfficeMatterAndUnknownDocumentAreNotFound() = runBlocking {
        val oliveira = IT.login(IT.Account.OTHER_OFFICE)
        val theirs: Page<JsonElement> = oliveira.client.send(Endpoint.post("/matters/search", jsonObjectOf("status" to "ALL")))
        val foreignId = theirs.items.firstOrNull()?.get("id").stringValue
        assertNotNull("o escritório Oliveira tem processos no seed", foreignId)
        val portal = IT.login(IT.Account.PORTAL_CLIENT)
        val service = PortalService(portal.client)
        assertApiError(status = 404) { service.matter(foreignId!!) }
        assertApiError(status = 404) { service.download("doc-inexistente-${IT.uniqueSuffix()}") }
        // Processo do próprio escritório em que o contato não é cliente também é 404.
        val silva = IT.login(IT.Account.coordinator)
        val ours: Page<JsonElement> = silva.client.send(Endpoint.post("/matters/search", jsonObjectOf("status" to "ALL")))
        val mine = service.matters().map { it.id }.toSet()
        val notMine = ours.items.mapNotNull { it["id"].stringValue }.firstOrNull { it !in mine }
        if (notMine != null) assertApiError(status = 404) { service.matter(notMine) }
    }
}
