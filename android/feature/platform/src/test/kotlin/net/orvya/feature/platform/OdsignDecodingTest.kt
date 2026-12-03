package net.orvya.feature.platform

import kotlinx.coroutines.runBlocking
import net.orvya.feature.platform.data.OdsignCatalog
import net.orvya.feature.platform.data.OdsignConnection
import net.orvya.feature.platform.data.OdsignCounts
import net.orvya.feature.platform.data.OdsignEnvelope
import net.orvya.feature.platform.data.OdsignEnvelopeDetail
import net.orvya.feature.platform.data.OdsignEnvelopeDraft
import net.orvya.feature.platform.data.OdsignListQuery
import net.orvya.feature.platform.data.OdsignRecipientInput
import net.orvya.feature.platform.data.OdsignService
import net.orvya.feature.platform.data.OdsignUpload
import net.orvya.feature.platform.data.linkValue
import net.orvya.kit.ApiError
import net.orvya.kit.OrvyaJson
import net.orvya.kit.Page
import net.orvya.kit.iso
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

/**
 * Porte de `OdsignDecodingTests.swift`: respostas do módulo ODSign como `OdsignConnectionService::status` e
 * `OdsignEnvelopesService::view` montam, com o plano repassado do `account-starter.json` dos testes do backend.
 */
class OdsignDecodingTest {
    @Test
    fun connectionWithPlanAndEmptyPhpArrays() {
        val json = """
        {"connected":true,"status":"ACTIVE","statusLabel":"Conectada","canManage":true,"oauthAvailable":true,"appUrl":"https://app.odsign.com.br",
         "autoArchive":true,"lastSyncAt":"2026-11-28T12:00:00.000Z","lastWebhookAt":null,"account":{"id":"2","name":"Frutuoso e Luconi Advogados"},
         "plan":{"fetchedAt":"2026-11-28T12:00:00+00:00","plan":{"id":9,"name":"Starter","cycle":"monthly","free":true,"status":"free","status_label":"Gratuito","until":"2026-12-15"},
                 "usage":{"envelopes":{"used":2,"limit":5,"remaining":3},"whatsapp":{"used":0,"limit":null,"remaining":null},"sms":{"used":0,"limit":0,"remaining":0}},
                 "capabilities":{"channels":[{"key":"email","label":"E-mail","available":true,"reason":null},{"key":"sms","label":"SMS","available":false,"reason":"Fora do plano"}],
                                 "auth_methods":[{"key":"selfie","label":"Selfie com documento","available":false,"reason":"Plano Starter"}],"file_types":["PDF","JPG"],"max_files":5,"max_file_mb":10},
                 "features":[],"links":{"plan":"https://app.odsign.com.br/plano"}},
         "reason":null,"connectedAs":{"name":"Vinicius Luconi","email":"v@frutuoso.test","role":"admin","roleLabel":"Administrador"},
         "connectedBy":{"id":"u1","name":"Carla Mendes"},"connectedAt":"2026-11-16T10:00:00.000Z","lastWebhookEvent":null,"lastCheckedAt":null,
         "lastError":null,"scopes":[],"updatedAt":"2026-11-28T12:00:00.000Z"}
        """
        val c = decode<OdsignConnection>(json)
        assertTrue(c.connected)
        assertTrue(c.hasMirror)
        assertEquals("Frutuoso e Luconi Advogados", c.account?.name)
        assertEquals("Starter", c.plan?.name)
        assertEquals("2 de 5 no mês", c.plan?.usage("envelopes")?.text)
        assertEquals("0 no mês · ilimitado", c.plan?.usage("whatsapp")?.text)
        assertEquals("Não incluído no plano", c.plan?.usage("sms")?.text)
        assertEquals(listOf("Envio por SMS", "Selfie com documento"), c.plan?.unavailable)
        assertEquals(listOf("pdf", "jpg"), c.plan?.fileTypes)
        assertEquals(false, c.plan?.availability("channels", "sms")?.available)
        assertEquals("2026-12-15", c.plan?.until?.iso)
        assertEquals("Administrador", c.connectedAs?.roleLabel)
        assertEquals("Carla Mendes", c.connectedBy?.name)

        val none = decode<OdsignConnection>("""{"connected":false,"status":null,"statusLabel":null,"canManage":false,"oauthAvailable":false,"appUrl":"https://app.odsign.com.br","autoArchive":true,"lastSyncAt":null,"lastWebhookAt":null,"account":null,"plan":null,"reason":null}""")
        assertFalse(none.hasMirror)
        assertNull(none.plan)
    }

    @Test
    fun envelopePageAndCounts() {
        val json = """{"items":[{"id":"e1","odsignId":"9f1c2a7e-0000-4000-8000-000000000001","subject":"Contrato de honorários","status":"sent","statusLabel":"Em curso","progress":50,"waitingFor":"me","recipientsText":"Maria Souza, Carla Mendes","senderName":"Carla Mendes","origin":"ORVYA","createdBy":{"id":"u1","name":"Carla Mendes"},"contact":{"id":"c1","name":"Maria Souza"},"matter":{"id":"m1","title":"Ação de cobrança","cnjNumber":null},"matterRestricted":false,"signedDocumentId":null,"expiresAt":"2026-12-05T12:00:00.000Z","completedAt":null,"updatedAt":"2026-11-28T11:00:00.000Z","deletedAt":null,"deletedBy":null}],"nextCursor":"30","total":31}"""
        val page = decode<Page<OdsignEnvelope>>(json)
        assertEquals(31, page.total)
        assertEquals("30", page.nextCursor)
        val e = page.items.first()
        assertTrue(e.inProgress)
        assertTrue(e.voidable)
        assertEquals("Aguardando Carla Mendes", e.waitingText)
        assertEquals("Em curso", e.label)
        assertNotNull(e.expiresAt)
        assertEquals("Ação de cobrança", e.matter?.title)

        val counts = decode<OdsignCounts>("""{"all":31,"action":1,"drafts":2,"progress":10,"completed":15,"expiring":1,"closed":3,"deleted":4,"unseen":2}""")
        assertEquals(4, counts.count("deleted"))
        assertEquals(31, counts.count(""))
    }

    @Test
    fun envelopeDetailFromOdsignPassthrough() {
        val json = """
        {"id":"e1","odsignId":"abc","subject":"Contrato","status":"completed","statusLabel":"Concluído","progress":100,"waitingFor":null,
         "recipientsText":"Maria","senderName":"Carla","origin":"ODSIGN","createdBy":null,"contact":null,"matter":null,"matterRestricted":true,
         "signedDocumentId":"d9","expiresAt":null,"completedAt":"2026-11-27T10:00:00.000Z","updatedAt":"2026-11-27T10:00:00.000Z","deletedAt":null,"deletedBy":null,
         "message":"Olá!","editable":false,"signingOrder":true,"currentRoutingOrder":2,"sender":{"name":"Carla","email":"carla@silva.demo"},"folder":"completed",
         "voidReason":null,"reminders":{"enabled":true,"delayDays":"2","frequencyDays":3},"expiration":{"enabled":false,"afterDays":null,"warnDays":null},
         "originalSha256":"aa","finalSha256":"bb","hasFinal":true,"hasCertificate":true,
         "proofs":{"timestamp":{"status":"issued","issued":true,"issuedAt":"2026-11-27T10:01:00-03:00","lastError":null,"nextAttemptAt":null,"authority":"ACT","issuerName":null,"serial":12345},"seal":null,"package":true},
         "createdAt":"2026-11-20T10:00:00.000Z","sentAt":"2026-11-20T10:05:00.000Z","voidedAt":null,"declinedAt":null,
         "documents":[{"id":11,"name":"contrato.pdf","order":1,"pages":"3","size":20480}],
         "recipients":[{"id":101,"type":"signer","typeLabel":"Assinatura obrigatória","roleName":null,"name":"Maria Souza","email":"maria@exemplo.com.br","phone":"5511987654321",
                        "channel":"whatsapp","authMethod":"sms","authLabel":"Token por SMS","requireTaxId":true,"taxId":"123.456.789-00","hasAccessCode":false,"whatsappAuth":false,
                        "smsAuth":true,"privateMessage":null,"colorIndex":0,"routingOrder":1,"status":"signed","statusLabel":"Assinado","current":false,
                        "sentAt":"2026-11-20 10:05:00","deliveredAt":null,"signedAt":"2026-11-21T09:00:00Z","declinedAt":null,"declineReason":null,
                        "signAs":["contractor"],"signAsLabel":null,"signAsText":"Contratante","initials":true,"initialedAt":null,
                        "attachmentRequests":[{"name":"CPF","help":null,"required":true}],"contact":{"id":"c1","name":"Maria Souza"}},
                       {"id":null,"type":"cc","name":"Cópia","routingOrder":"2","status":"completed"}],
         "fields":[],"signedDocument":{"id":"d9","description":"Assinado: Contrato","fileName":"contrato-assinado.pdf"},"autoArchive":true,"autoArchiveOverride":null,
         "actions":{"send":false,"resend":false,"void":false,"download":true,"archive":true,"sign":false,"delete":true,"restore":false},
         "appUrl":"https://app.odsign.com.br/envelopes/abc","stale":false,"staleReason":null,"missing":false,"lastSyncedAt":"2026-11-27T10:00:00.000Z"}
        """
        val d = decode<OdsignEnvelopeDetail>(json)
        assertEquals("completed", d.summary.status)
        assertEquals(2, d.currentRoutingOrder)
        assertEquals("2", d.reminderDelayDays)
        assertEquals("3", d.reminderFrequencyDays)
        assertEquals("12345", d.timestampProof?.serial)
        assertNotNull("ISO com fuso -03:00", d.timestampProof?.issuedAt)
        assertTrue(d.packageProof)
        assertEquals(3, d.documents.first().pages)
        assertEquals(2, d.recipients.size)
        val r = d.recipients[0]
        assertEquals("101", r.id)
        assertNotNull("data do ODSign sem o T", r.sentAt)
        assertEquals("+55 11 98765-4321", OdsignCatalog.formatPhone(r.phone))
        assertEquals("CPF", r.attachmentRequests.first().name)
        assertEquals(2, d.recipients[1].routingOrder)
        assertNotEquals(d.recipients[0].id, d.recipients[1].id)
        assertEquals(true, d.actions?.archive)
        assertEquals("contrato-assinado.pdf", d.signedDocument?.fileName)
    }

    @Test
    fun catalogRules() {
        assertTrue(OdsignCatalog.phoneValid("(11) 98765-4321"))
        assertTrue(OdsignCatalog.phoneValid("+351 912 345 678"))
        assertFalse(OdsignCatalog.phoneValid("1234"))
        assertTrue(OdsignCatalog.phoneNeeded("viewer", "sms", null, whatsappAuth = false, smsAuth = false))
        assertFalse(OdsignCatalog.phoneNeeded("viewer", "email", "sms", whatsappAuth = false, smsAuth = false))
        assertTrue(OdsignCatalog.phoneNeeded("signer", "email", "whatsapp", whatsappAuth = false, smsAuth = false))
        assertTrue(OdsignCatalog.emailValid("ana@exemplo.com.br"))
        assertFalse(OdsignCatalog.emailValid("ana@"))
    }

    @Test
    fun signAsSlots() {
        assertEquals(listOf("party"), setSignAs(emptyList(), 0, "party"))
        assertEquals(listOf("party", "witness"), setSignAs(listOf("party"), 1, "witness"))
        assertEquals(listOf("approve"), setSignAs(listOf("party", "witness"), 1, "approve"))
        assertEquals(listOf("witness"), setSignAs(listOf("party", "witness"), 0, ""))
    }

    @Test
    fun createSendsMultipartPayloadAndFiles() = runBlocking {
        val server = FakeServer()
        try {
            server.on("GET", "/auth/csrf", body = """{"csrfToken":"tok"}""")
            server.on("POST", "/odsign/envelopes", status = 409, body = """{"error":{"code":"ODSIGN_NOT_CONNECTED","message":"O escritório ainda não conectou uma conta ODSign."}}""")
            server.on("DELETE", "/odsign/envelopes/e1", body = """{"ok":true,"voided":true,"notice":null}""")
            server.on("PATCH", "/odsign/envelopes/e1", status = 422, body = """{"error":{"code":"VALIDATION","message":"x"}}""")
            val service = OdsignService(server.client())
            val draft = OdsignEnvelopeDraft(
                subject = "Assine: contrato.pdf", message = null, signingOrder = false, send = true, documents = listOf("upload:0", "document:d1"),
                recipients = listOf(
                    OdsignRecipientInput(
                        name = "Maria", email = "maria@exemplo.com.br", type = "signer", routingOrder = null, channel = "email", phone = null,
                        authMethod = "signature", requireTaxId = true, whatsappAuth = false, smsAuth = false, signAs = emptyList(), signAsLabel = null,
                        initials = false, attachmentRequests = emptyList(), contactId = null,
                    ),
                ),
                fields = emptyList(), contactId = null, matterId = null, autoArchive = true,
            )
            try {
                service.create(draft, listOf(OdsignUpload("contrato.pdf", "%PDF-1.4".toByteArray(), "application/pdf")))
                fail("era esperado o 409")
            } catch (e: ApiError) {
                assertEquals("ODSIGN_NOT_CONNECTED", e.code)
            }
            val post = server.first("POST")!!
            val body = post.body.readUtf8()
            assertTrue(body.contains("""name="payload""""))
            assertTrue(body, body.contains("""name="files[]"; filename="contrato.pdf""""))
            assertTrue(body, body.contains(""""documents":["upload:0","document:d1"]"""))
            assertTrue(body.contains(""""send":true"""))

            val removed = service.delete("e1", "Uma ou mais partes recusaram os termos")
            assertTrue(removed.voided)
            assertTrue(server.first("DELETE")!!.body.readUtf8().contains("recusaram"))

            runCatching { service.link("e1", contactId = linkValue(null), matterId = null, autoArchive = false) }
            val patchBody = server.first("PATCH")!!.body.readUtf8()
            assertEquals(
                "ausente mantém o vínculo; null desvincula",
                OrvyaJson.parseToJsonElement("""{"autoArchive":false,"contactId":null}"""),
                OrvyaJson.parseToJsonElement(patchBody),
            )
        } finally {
            server.shutdown()
        }
    }

    @Test
    fun listQueryItems() {
        val q = OdsignListQuery(folder = "deleted", q = "  ", status = listOf("sent", "delivered"))
        val items = q.items(cursor = "30")
        assertTrue(items.contains("status" to "sent,delivered"))
        assertFalse("busca em branco não vai", items.any { it.first == "q" })
        assertTrue(items.contains("cursor" to "30"))
    }
}
