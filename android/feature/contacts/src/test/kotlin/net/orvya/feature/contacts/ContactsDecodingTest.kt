package net.orvya.feature.contacts

import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import net.orvya.feature.contacts.data.Contact
import net.orvya.feature.contacts.data.ContactBatchAction
import net.orvya.feature.contacts.data.ContactBatchResult
import net.orvya.feature.contacts.data.ContactConsultationRow
import net.orvya.feature.contacts.data.ContactDocumentRow
import net.orvya.feature.contacts.data.ContactEmail
import net.orvya.feature.contacts.data.ContactExpenseRow
import net.orvya.feature.contacts.data.ContactFilters
import net.orvya.feature.contacts.data.ContactHonoraryRow
import net.orvya.feature.contacts.data.ContactImportResult
import net.orvya.feature.contacts.data.ContactInput
import net.orvya.feature.contacts.data.ContactLabels
import net.orvya.feature.contacts.data.ContactMatterRow
import net.orvya.feature.contacts.data.ContactMergeResult
import net.orvya.feature.contacts.data.ContactNotification
import net.orvya.feature.contacts.data.ContactSummary
import net.orvya.feature.contacts.data.ContactsCEPLookup
import net.orvya.feature.contacts.data.ContactsPage
import net.orvya.feature.contacts.data.ContactsService
import net.orvya.kit.OrvyaJson
import net.orvya.kit.iso
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Respostas montadas a partir de `ContactsService.php` (list, get, summary, related, merge, import) e de ContactsTest.php. */
class ContactsDecodingTest {
    companion object {
        const val LIST_JSON = """
        {"items":[
          {"id":"cm1a","kind":"PERSON","isClient":true,"name":"Maria Souza","nickname":"Mari",
           "phones":[{"type":"MOBILE_BUSINESS","number":"(11) 98888-7777","operator":null}],
           "emails":[{"type":"BUSINESS","address":"maria@exemplo.com.br"}],
           "documents":{"cpf":"12345678909"},"createdAt":"2026-10-26T13:00:00.000Z","notificationsCount":1,"canEdit":true,"canDelete":false},
          {"id":"cm1b","kind":"COMPANY","isClient":false,"name":"Construtora Horizonte S.A.","nickname":"Horizonte",
           "phones":[],"emails":[],"documents":[],"createdAt":"2026-10-26T13:00:00.000Z","notificationsCount":0,"canEdit":false,"canDelete":false}
        ],"nextCursor":"eyJvIjoyNX0","total":41,"totalAll":80}
        """

        const val DETAIL_JSON = """
        {"id":"cm1a","tenantId":"t1","kind":"PERSON","isClient":true,"aiOptOut":false,"name":"Maria Souza","nickname":null,"code":"C-01",
         "photoKey":null,"origin":"Site","treatment":"SRA","birthDate":"1985-03-10T00:00:00.000Z","deathDate":null,"isDeceased":false,
         "gender":"F","maritalStatus":"MARRIED","profession":"Engenheiro(a)","company":null,"economicActivity":null,"fatherName":"José",
         "motherName":"Ana","birthplaceCity":"Campinas","birthplaceCountry":"Brasil","nationality":"brasileira","contactPerson":null,
         "contactRole":null,"simplesNacional":false,"comments":"Cliente desde 2020.",
         "phones":[{"type":"WHATSAPP","number":"(11) 98888-7777","operator":"Vivo"}],
         "emails":[{"type":"PERSONAL","address":"maria@exemplo.com.br"}],
         "websites":[{"url":"www.exemplo.com.br"}],
         "addresses":[{"type":"BUSINESS","zipCode":"01310-100","street":"Av. Paulista","number":"1000","district":"Bela Vista","complement":"cj. 12","city":"São Paulo","state":"SP","country":"Brasil"}],
         "documents":{"cpf":"12345678909","rg":{"number":"12.345.678-9","issuer":"SSP/SP","issuedAt":"2005-01-02"},"cnh":{"number":"123","category":"AB","expiresAt":"2030-05-01"}},
         "bankAccount":{"type":"CHECKING","bank":"341","agency":"0001","account":"12345-6","pix":null},
         "createdById":"u1","createdAt":"2026-10-26T13:00:00.000Z","updatedAt":"2026-11-20T10:00:00.000Z","deletedAt":null,
         "createdByName":"Carla Mendes","canEdit":true,"canDelete":true}
        """
    }

    @Test
    fun decodesListWithEmptyDocumentsAsPHPArray() {
        val page = decode<ContactsPage>(LIST_JSON)
        assertEquals(2, page.items.size)
        assertEquals(41, page.total)
        assertEquals(80, page.totalAll)
        assertEquals("eyJvIjoyNX0", page.nextCursor)
        val maria = page.items[0]
        assertEquals("123.456.789-09", maria.documents.mainDocumentLabel)
        assertEquals("(11) 98888-7777 · Celular comercial", maria.phones.first().label)
        assertEquals(true, maria.canEdit)
        assertEquals(false, maria.canDelete)
        assertEquals(1, maria.notificationsCount)
        assertTrue(maria.isPerson)
        val company = page.items[1]
        assertFalse(company.isPerson)
        assertEquals("Pessoa jurídica", company.kindLabel)
        assertEquals("", company.documents.mainDocumentLabel)
    }

    @Test
    fun decodesDetailAllSections() {
        val c = decode<Contact>(DETAIL_JSON)
        assertEquals("data civil sem recuar um dia", "1985-03-10", c.birthDate?.iso)
        assertEquals("SRA", c.treatment)
        assertEquals("Casado(a)", ContactLabels.label(ContactLabels.maritalStatuses, c.maritalStatus))
        assertEquals("Vivo", c.phones.first().carrier)
        assertEquals("https://www.exemplo.com.br", c.websites.first().openableURL)
        assertEquals("Av. Paulista, 1000 - cj. 12 · Bela Vista · São Paulo/SP · CEP 01310-100", c.addresses.first().label)
        assertEquals("SSP/SP", c.documents.rg?.issuer)
        assertEquals("AB", c.documents.cnh?.category)
        assertEquals("Conta corrente", c.bankAccount?.typeLabel)
        assertEquals("Carla Mendes", c.createdByName)
        assertEquals("341 · 0001 · 12345-6", c.mergeDisplay("bankAccount"))
        assertEquals("10/03/1985", c.mergeDisplay("birthDate"))
    }

    @Test
    fun inputEncodesEveryKeyWithNullsAndDigitsOnlyDocuments() {
        val c = decode<Contact>(DETAIL_JSON)
        val input = ContactInput.from(c).copy(
            documents = ContactInput.from(c).documents.copy(cpf = "123.456.789-09"),
            emails = listOf(ContactEmail(type = "BUSINESS", address = " Maria@Exemplo.com.BR ")),
            nickname = "  ",
        )
        // Passa pelo texto, como o corpo enviado.
        val json = OrvyaJson.parseToJsonElement(input.toJson().toString()).jsonObject
        assertTrue("texto vazio vai como null", json["nickname"] is JsonNull)
        assertTrue(json["deathDate"] is JsonNull)
        assertEquals("1985-03-10", json["birthDate"]?.jsonPrimitive?.content)
        assertEquals("maria@exemplo.com.br", json["emails"]!!.jsonArray.first().jsonObject["address"]?.jsonPrimitive?.content)
        val docs = json["documents"]!!.jsonObject
        assertEquals("12345678909", docs["cpf"]?.jsonPrimitive?.content)
        assertTrue("bloco de documento vazio vai como null", docs["ctps"] is JsonNull)
        assertEquals("SSP/SP", docs["rg"]!!.jsonObject["issuer"]?.jsonPrimitive?.content)
        assertEquals("Vivo", json["phones"]!!.jsonArray.first().jsonObject["operator"]?.jsonPrimitive?.content)
        assertEquals("341", json["bankAccount"]!!.jsonObject["bank"]?.jsonPrimitive?.content)
        assertEquals(JsonPrimitive(false), json["aiOptOut"])

        val empty = OrvyaJson.parseToJsonElement(ContactInput(name = "Novo").toJson().toString()).jsonObject
        assertTrue(empty["bankAccount"] is JsonNull)
        assertNull("ausente mantém a escolha anterior", empty["aiOptOut"])
        assertEquals("PERSON", empty["kind"]?.jsonPrimitive?.content)
    }

    @Test
    fun summaryWithAndWithoutBilling() {
        val withMoney = """{"counts":{"documents":3,"consultations":1,"matters":2,"activeMatters":1,"expenses":4,"honoraries":2,"notifications":0},"expenses":{"advanced":"1500.00","used":"320.50","balance":"1179.50"},"honoraries":{"gross":"5000.00","billedReceived":"2500.00","toBill":"2500.00"}}"""
        val s = decode<ContactSummary>(withMoney)
        assertEquals(4, s.counts.expenses)
        assertEquals("1179.50", s.expenses?.balance)
        assertEquals("2500.00", s.honoraries?.toBill)
        val without = """{"counts":{"documents":0,"consultations":0,"matters":0,"activeMatters":0,"expenses":null,"honoraries":null,"notifications":2},"expenses":null,"honoraries":null}"""
        val n = decode<ContactSummary>(without)
        assertNull(n.counts.honoraries)
        assertNull(n.expenses)
    }

    @Test
    fun relatedTabs() {
        val matters = decode<List<ContactMatterRow>>("""[{"id":"m1","title":"Maria Souza x INSS","type":"LAWSUIT","status":"ACTIVE","cnjNumber":"00012345620268260100","responsibleId":"u1","responsibleTeamId":null,"lastMovementAt":"2026-11-10T12:00:00.000Z","actionType":null,"courtForum":null,"isClient":true,"responsibleName":"Carla Mendes"}]""")
        assertEquals("Judicial", matters.first().typeLabel)
        assertTrue(matters.first().isClient)
        val consultations = decode<List<ContactConsultationRow>>("""[{"id":"c1","subject":"Revisão de contrato","status":"CLOSED","responsibleId":"u2","lastNoteAt":null,"createdAt":"2026-09-01T12:00:00.000Z","matterId":null,"responsibleName":null}]""")
        assertEquals("CLOSED", consultations.first().status)
        val docs = decode<List<ContactDocumentRow>>("""[{"id":"d1","kind":"LINK","description":"Pasta no Drive","fileName":null,"url":"https://drive.example/x","mimeType":null,"sizeBytes":null,"createdAt":"2026-11-01T12:00:00.000Z","responsibleId":"u1","responsibleName":"Carla Mendes"},{"id":"d2","kind":"FILE","description":"RG","fileName":"rg.pdf","url":null,"mimeType":"application/pdf","sizeBytes":"20480","createdAt":"2026-11-01T12:00:00.000Z","responsibleId":"u1","responsibleName":null}]""")
        assertEquals(listOf("Link", "Arquivo"), docs.map { it.typeLabel })
        assertEquals(20480, docs[1].sizeBytes)
        val expenses = decode<List<ContactExpenseRow>>("""[{"id":"e1","kind":"ADVANCE","date":"2026-11-02T00:00:00.000000Z","description":"Adiantamento","status":"OPEN","value":"500.00","billNumber":null,"matterTitle":null,"clientBalance":"500.00"},{"id":"e2","kind":"CLIENT_EXPENSE","date":"2026-11-03","description":"Custas","status":"TO_REIMBURSE","value":120.5,"billNumber":12,"matterTitle":"Maria x INSS","clientBalance":"379.50"}]""")
        assertEquals("2026-11-02", expenses[0].date?.iso)
        assertTrue(expenses[0].isAdvance)
        assertEquals("120.50", expenses[1].value)
        assertEquals(12, expenses[1].billNumber)
        val honoraries = decode<List<ContactHonoraryRow>>("""[{"id":"h1","kind":"FIXED","status":"TO_BILL","dueDate":"2026-12-10T00:00:00.000Z","description":"Honorários iniciais","value":"2500.00","receivedValue":null,"matterTitle":null,"responsibleName":"Rafael Costa"}]""")
        assertEquals("2026-12-10", honoraries.first().dueDate?.iso)
        assertEquals("A faturar", ContactLabels.billingStatuses[honoraries[0].status])
    }

    @Test
    fun notificationsMergeImportAndBatch() {
        val n = decode<List<ContactNotification>>("""[{"id":"n1","tenantId":"t1","contactId":"cm1a","type":"BILLS","email":"cobranca@teste.local","isActive":true,"lastSentAt":null,"createdAt":"2026-11-01T12:00:00.000Z"}]""")
        assertEquals("Faturas emitidas", n.first().typeLabel)
        val merge = decode<ContactMergeResult>("{\"contact\":$DETAIL_JSON,\"moved\":{\"matterParties\":2,\"documents\":1,\"consultations\":0}}")
        assertEquals("cm1a", merge.contact.id)
        assertEquals(2, merge.moved?.get("matterParties"))
        val imp = decode<ContactImportResult>("""{"created":1,"errors":[{"line":3,"message":"CPF/CNPJ inválido"},{"line":4,"message":"Nome obrigatório"}],"rejectedCsv":"nome,cpf_cnpj\nBeltrano,123\n,\n"}""")
        assertEquals(1, imp.createdCount)
        assertEquals(listOf(3, 4), imp.errors.map { it.line })
        assertTrue(imp.rejectedCsv.contains("Beltrano"))
        val batch = decode<ContactBatchResult>("""{"updated":["a"],"failed":[{"id":"b","message":"Este contato está vinculado a 1 processo ativo."}]}""")
        assertEquals("b", batch.failed.first().id)
    }

    @Test
    fun filtersBuildQueryLikeTheWeb() {
        val f = ContactFilters(
            q = " maria ",
            isClient = ContactFilters.ClientFilter.CLIENT,
            notifications = ContactFilters.NotificationFilter.WITH,
            notificationType = "BILLS",
            ids = listOf("a", "b"),
        )
        val items = f.query.items
        assertEquals("maria", items.first { it.first == "q" }.second)
        assertEquals("true", items.first { it.first == "isClient" }.second)
        assertEquals(listOf("a", "b"), items.filter { it.first == "ids" }.map { it.second })
        assertTrue(f.isFiltering)
        assertTrue(ContactFilters().query.items.isEmpty())
    }

    @Test
    fun createSendsIdempotencyKeyAndBatchChunks() = runTest {
        val server = FakeServer()
        try {
            server.on("POST", "/contacts") { req ->
                assertEquals("11111111-2222-4333-8444-555555555555", req.getHeader("Idempotency-Key"))
                response(201, DETAIL_JSON)
            }
            server.on("POST", "/contacts/batch") { req ->
                val body = OrvyaJson.parseToJsonElement(req.body.readUtf8()) as JsonObject
                val ids = body["ids"]!!.jsonArray
                assertTrue(ids.size <= 100)
                assertEquals("SET_CLIENT", body["action"]?.jsonPrimitive?.content)
                response(200, "{\"updated\":${JsonArray(ids)},\"failed\":[]}")
            }
            val svc = ContactsService(server.client())
            val created = svc.create(ContactInput(name = "Maria Souza"), "11111111-2222-4333-8444-555555555555")
            assertEquals("cm1a", created.id)
            val ids = (1..230).map { "id$it" }
            val result = svc.batchAll(ids, ContactBatchAction.SET_CLIENT)
            assertEquals(230, result.updated.size)
            assertEquals(3, server.sent.count { it.requestUrl?.encodedPath == "/api/v1/contacts/batch" })
        } finally {
            server.shutdown()
        }
    }

    @Test
    fun importSendsCSVInFileField() = runTest {
        val server = FakeServer()
        try {
            server.on("POST", "/contacts/import") { req ->
                val body = req.body.readUtf8()
                assertTrue(body.contains("name=\"file\"; filename=\"contatos.csv\""))
                assertTrue(body.contains("Content-Type: text/csv"))
                response(200, """{"created":2,"errors":[],"rejectedCsv":""}""")
            }
            val r = ContactsService(server.client()).importCSV(ContactImportResult.TEMPLATE_CSV.toByteArray())
            assertEquals(2, r.createdCount)
        } finally {
            server.shutdown()
        }
    }

    @Test
    fun cepLookupParsesViaCEPAndFailsSilently() = runTest {
        val server = FakeServer()
        try {
            server.on("GET", "/ws/01310100/json") {
                response(200, """{"cep":"01310-100","logradouro":"Avenida Paulista","bairro":"Bela Vista","localidade":"São Paulo","uf":"SP"}""")
            }
            server.on("GET", "/ws/99999999/json") { response(200, """{"erro":"true"}""") }
            val lookup = ContactsCEPLookup(base = server.url("/ws/"))
            val found = lookup.lookup("01310-100")
            assertEquals("Avenida Paulista", found?.street)
            assertEquals("SP", found?.state)
            assertNull(lookup.lookup("99999-999"))
            assertNull(lookup.lookup("123"))
        } finally {
            server.shutdown()
        }
    }

    @Test
    fun masksTrimTrailingPunctuation() {
        assertEquals("(11) 98888-7777", ContactsMasks.phone("11988887777"))
        assertEquals("(11", ContactsMasks.phone("11"))
        assertEquals("", ContactsMasks.phone("("))
        assertEquals("123.456.789-09", ContactsMasks.cpf("12345678909"))
        assertEquals("01310-100", ContactsMasks.cep("01310100"))
        assertEquals("0001234-56.2026.8.26.0100", ContactsMasks.cnj("00012345620268260100"))
    }
}
