package net.orvya.feature.platform

import kotlinx.coroutines.runBlocking
import kotlinx.serialization.encodeToString
import net.orvya.feature.platform.data.PlatformHTML
import net.orvya.feature.platform.data.PortalEmail
import net.orvya.feature.platform.data.PortalInvoice
import net.orvya.feature.platform.data.PortalLabels
import net.orvya.feature.platform.data.PortalMatter
import net.orvya.feature.platform.data.PortalMatterDetail
import net.orvya.feature.platform.data.PortalMe
import net.orvya.feature.platform.data.PortalNewsItem
import net.orvya.feature.platform.data.PortalProfile
import net.orvya.feature.platform.data.PortalProfileUpdate
import net.orvya.feature.platform.data.PortalService
import net.orvya.kit.BR
import net.orvya.kit.OrvyaJson
import net.orvya.kit.iso
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Porte de `PortalDecodingTests.swift`: respostas do Portal do Cliente como `PortalService.php` monta. */
class PortalDecodingTest {
    @Test
    fun meAndMatters() {
        val me = decode<PortalMe>("""{"contact":{"id":"c1","name":"Maria Souza","kind":"PERSON"},"office":{"id":"t1","name":"Silva & Associados"},"user":{"name":"Maria Souza","email":"cliente@silva.demo"}}""")
        assertEquals("Silva & Associados", me.office?.name)
        assertEquals("PERSON", me.contact.kind)

        val json = """[{"id":"m1","recordNumber":"0007","title":"Ação de cobrança","type":"LAWSUIT","status":"ACTIVE","cnjNumber":"00012345620268260100","actionType":"Procedimento Comum Cível","courtDivision":"2ª Vara Cível","courtForum":"Foro Central","courtBranch":null,"lastMovementAt":"2026-11-20T13:00:00.000Z","createdAt":"2026-10-01T12:00:00.000Z","cnjFormatted":"0001234-56.2026.8.26.0100","sharedMovements":3},{"id":"m2","recordNumber":"0008","title":"Consultoria","type":"CASE","status":"CLOSED","cnjNumber":null,"actionType":null,"courtDivision":null,"courtForum":null,"courtBranch":null,"lastMovementAt":null,"createdAt":"2026-10-02T12:00:00.000Z","cnjFormatted":null,"sharedMovements":0}]"""
        val matters = decode<List<PortalMatter>>(json)
        assertEquals(2, matters.size)
        assertEquals("2ª Vara Cível / Foro Central", matters[0].court)
        assertEquals(3, matters[0].sharedMovements)
        assertTrue(matters[0].isActive)
        assertNull(matters[1].lastMovementAt)
        assertEquals("Extrajudicial", PortalLabels.matterType(matters[1].type))
        assertEquals("Vara / Foro", PortalLabels.court(listOf("Vara", "vara", " ", null, "Foro")))
    }

    @Test
    fun matterDetailWithMovementsHearingsAndDocuments() {
        val json = """
        {"id":"m1","recordNumber":"0007","title":"Ação de cobrança","type":"LAWSUIT","status":"ACTIVE","cnjNumber":"00012345620268260100",
         "cnjFormatted":"0001234-56.2026.8.26.0100","actionType":"Procedimento Comum Cível","court":"2ª Vara Cível / Foro Central","subject":null,
         "distributedAt":"2026-09-10T00:00:00.000Z","lastMovementAt":"2026-11-20T13:00:00.000Z","responsibleName":"Carla Mendes",
         "movements":[{"id":"mv1","occurredAt":"2026-11-20T13:00:00.000Z","contentHtml":"<p>Juntada de petição</p>","explanation":null},
                      {"id":"mv2","occurredAt":"2026-11-18T13:00:00.000Z","contentHtml":null,"explanation":{"text":"O juiz marcou a audiência.","publishedAt":"2026-11-19T10:00:00.000Z"}}],
         "hearings":[{"id":"h1","title":"Audiência de conciliação","startAt":"2026-12-03T17:00:00.000Z","endAt":null,"location":null,"modality":"VIRTUAL","courthouse":"Fórum João Mendes","courtRoom":"Sala 3","meetingUrl":"https://meet.example/abc"}],
         "documents":[{"id":"d1","kind":"FILE","description":"Relatório demonstrativo — PDF para download","fileName":"relatorio-demonstrativo.pdf","mimeType":"application/pdf","sizeBytes":1234,"url":null,"createdAt":"2026-11-01T12:00:00.000Z"},
                      {"id":"d2","kind":"LINK","description":"Pasta compartilhada","fileName":null,"mimeType":null,"sizeBytes":null,"url":"https://drive.example/x","createdAt":"2026-11-02T12:00:00.000Z"}]}
        """
        val d = decode<PortalMatterDetail>(json)
        assertEquals(2, d.movements.size)
        assertNull(d.movements[1].contentHtml)
        assertEquals("O juiz marcou a audiência.", d.movements[1].explanation?.text)
        assertEquals("Virtual · Fórum João Mendes · Sala 3", d.hearings.first().place)
        assertEquals(1234, d.documents.first().sizeBytes)
        assertTrue(d.documents[1].isLink)
        assertEquals("Carla Mendes", d.responsibleName)
        assertEquals("Juntada de petição", PlatformHTML.plainText(d.movements[0].contentHtml!!))
    }

    @Test
    fun invoicesWithPaymentOptions() {
        val json = """[{"id":"b1","number":12,"issueDate":"2026-11-01T00:00:00.000Z","dueDate":"2026-11-10T00:00:00.000Z","netValue":"1500.5","grossValue":"1500.5","status":"OPEN","paidAt":null,"boletoUrl":"https://pay.example/b","chargeUrl":null,"pixPayload":"00020126...","identificationField":"23793.38128","overdue":true},{"id":"b2","number":11,"issueDate":"2026-10-01T00:00:00.000Z","dueDate":"2026-10-10T00:00:00.000Z","netValue":"800","grossValue":"800","status":"PAID","paidAt":"2026-10-09T15:00:00.000Z","boletoUrl":null,"chargeUrl":null,"pixPayload":null,"identificationField":null,"overdue":false}]"""
        val list = decode<List<PortalInvoice>>(json)
        assertEquals("data civil sem recuar um dia", "2026-11-10", list[0].dueDate?.iso)
        assertEquals(BR.money("1500.50"), BR.money(list[0].netValue))
        assertTrue(list[0].hasPaymentOptions)
        assertEquals(true, list[0].overdue)
        assertTrue(list[1].isPaid)
        assertFalse(list[1].hasPaymentOptions)
    }

    @Test
    fun newsWithoutIdAndProfileRoundTrip() {
        val news = decode<List<PortalNewsItem>>("""[{"title":"Recesso forense","body":"O escritório fecha de 20/12 a 06/01.","date":"2026-12-01","link":null},{"id":7,"title":"Novo canal","body":"WhatsApp","date":"2026-11-15T00:00:00.000Z","link":"https://silva.example"}]""")
        assertEquals("Recesso forense|2026-12-01", news[0].id)
        assertEquals("7", news[1].newsId)
        assertEquals("2026-11-15", news[1].localDate?.iso)

        val profile = decode<PortalProfile>("""{"id":"c1","name":"Maria Souza","kind":"PERSON","phones":[{"type":"MOBILE_PERSONAL","number":"(11) 98765-4321","operator":"Vivo"}],"emails":null,"addresses":[{"type":"PERSONAL","zipCode":"01001-000","street":"Praça da Sé","number":100,"district":"Sé","complement":null,"city":"São Paulo","state":"SP","country":"Brasil"}]}""")
        assertEquals("Vivo", profile.phones.first().carrier)
        assertTrue("nulo vira lista vazia", profile.emails.isEmpty())
        assertEquals("100", profile.addresses.first().number)

        val update = PortalProfileUpdate(profile.phones, listOf(PortalEmail(type = "PERSONAL", address = "maria@exemplo.com.br")), profile.addresses)
        val body = OrvyaJson.encodeToString(update)
        assertTrue(body, body.contains(""""operator":"Vivo""""))
        assertTrue(body, body.contains(""""address":"maria@exemplo.com.br""""))
        assertFalse(body, body.contains("carrier"))
    }

    @Test
    fun serviceRoutes() = runBlocking {
        val server = FakeServer()
        try {
            server.on("GET", "/portal/documents", body = "[]")
            server.on("PUT", "/portal/profile", body = """{"id":"c1","name":"Maria","phones":[],"emails":[],"addresses":[]}""")
            server.on("GET", "/auth/csrf", body = """{"csrfToken":"tok"}""")
            server.on(
                "GET", "/portal/documents/d1/download", body = "%PDF-1.4",
                headers = mapOf("Content-Type" to "application/pdf", "Content-Disposition" to "attachment; filename=\"relatorio.pdf\""),
            )
            val service = PortalService(server.client())
            assertTrue(service.documents().isEmpty())
            val saved = service.updateProfile(PortalProfileUpdate())
            assertEquals("Maria", saved.name)
            val file = service.download("d1")
            assertEquals("relatorio.pdf", file.fileName)
            assertTrue(file.isPDF)
            assertEquals("tok", server.first("PUT")?.getHeader("X-CSRF-Token"))
        } finally {
            server.shutdown()
        }
    }
}
