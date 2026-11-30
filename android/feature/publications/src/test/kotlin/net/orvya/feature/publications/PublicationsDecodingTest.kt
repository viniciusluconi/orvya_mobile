package net.orvya.feature.publications

import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import net.orvya.feature.publications.data.Publication
import net.orvya.feature.publications.data.PublicationActivityInput
import net.orvya.feature.publications.data.PublicationAssignInput
import net.orvya.feature.publications.data.PublicationAssignResult
import net.orvya.feature.publications.data.PublicationCounts
import net.orvya.feature.publications.data.PublicationExcludeResult
import net.orvya.feature.publications.data.PublicationImportLineError
import net.orvya.feature.publications.data.PublicationImportPayload
import net.orvya.feature.publications.data.PublicationImportResult
import net.orvya.feature.publications.data.PublicationNeighbors
import net.orvya.feature.publications.data.PublicationPeriod
import net.orvya.feature.publications.data.PublicationSearch
import net.orvya.feature.publications.data.PublicationSearchInput
import net.orvya.feature.publications.data.PublicationSearchList
import net.orvya.feature.publications.data.PublicationSearchScope
import net.orvya.feature.publications.data.PublicationStatus
import net.orvya.feature.publications.data.PublicationSuggestionsResponse
import net.orvya.feature.publications.data.PublicationsService
import net.orvya.kit.ActivityType
import net.orvya.kit.ApiClient
import net.orvya.kit.ApiConfiguration
import net.orvya.kit.ApiError
import net.orvya.kit.FieldError
import net.orvya.kit.MemoryCredentialStore
import net.orvya.kit.OrvyaInstant
import net.orvya.kit.OrvyaJson
import net.orvya.kit.Page
import net.orvya.kit.SessionCredentials
import net.orvya.kit.iso
import net.orvya.kit.stringValue
import net.orvya.kit.get
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

/** Porte de `PublicationsDecodingTests.swift`: respostas reais do módulo Publications. */
class PublicationsDecodingTest {
    private inline fun <reified T> decode(json: String): T = OrvyaJson.decodeFromString(json)

    companion object {
        val listItem = """
        {"id":"cmpub1","tenantId":"t1","searchId":"cmsrch1","source":"IMPORT","publishedAt":"2026-11-20T15:00:00.000Z",
         "journal":"DJE-SP","content":"Intimação: fica a parte autora intimada para, no prazo de 15 (quinze) dias, apresentar réplica à contestação. Processo 1000123-64.2026.8.26.0100.",
         "cnjNumber":"10001236420268260100","status":"RECEIVED","matterId":null,"treatedById":null,"treatedAt":null,"createdAt":"2026-11-20T15:00:01.123Z",
         "cnjFormatted":"1000123-64.2026.8.26.0100","matter":null,
         "matterSuggestion":{"id":"cmm1","recordNumber":"4.525","label":"M de Cristo x Fabiano Camargo","sublabel":"1000123-64.2026.8.26.0100"},
         "treatedByName":null,"activitiesCount":0,"hasAiAnalysis":false}
        """.trimIndent()
    }

    @Test
    fun listPageDecodes() {
        val page = decode<Page<Publication>>("""{"items":[$listItem],"nextCursor":"MjA=","total":42}""")
        assertEquals(42, page.total)
        assertEquals("MjA=", page.nextCursor)
        val p = page.items.first()
        assertEquals(PublicationStatus.RECEIVED, p.statusValue)
        assertEquals("1000123-64.2026.8.26.0100", p.processNumber)
        assertNull(p.matter)
        assertEquals("cmm1", p.linkedOrSuggested?.id)
        assertEquals("Ficha 4.525 - 1000123-64.2026.8.26.0100 - M de Cristo x Fabiano Camargo", p.linkedOrSuggested?.fullTitle(p.processNumber))
        assertEquals("Importação manual", p.sourceLabel)
        assertNull(p.activities)
        assertEquals(1_795_186_800L, p.publishedAt.epochSecond)
    }

    @Test
    fun detailWithSearchAndActivities() {
        val json = """
        {"id":"cmpub2","tenantId":"t1","searchId":"cmsrch1","source":"DJEN","publishedAt":"2026-11-21T12:00:00.000Z","journal":null,
         "content":"<p>Designo audiência</p>","cnjNumber":null,"status":"ASSIGNED","matterId":"cmm1","treatedById":"u1","treatedAt":"2026-11-22T10:00:00.000Z",
         "createdAt":"2026-11-21T12:00:00.000Z","cnjFormatted":null,
         "matter":{"id":"cmm1","recordNumber":"12","label":"Ana x Banco","sublabel":null},"matterSuggestion":null,"treatedByName":"Carla Mendes",
         "activitiesCount":3,"hasAiAnalysis":true,
         "search":{"id":"cmsrch1","name":"Carla Mendes","oabNumber":"100000","oabUf":"SP"},
         "activities":[
          {"id":"a1","type":"DEADLINE","title":"Réplica","status":"OPEN","dueDate":"2026-12-11T00:00:00.000Z","startAt":null,"allDay":false,"responsibleName":"Carla Mendes"},
          {"id":"a2","type":"HEARING","title":"Audiência de conciliação","status":"DONE","dueDate":"2026-12-18T00:00:00.000Z","startAt":"2026-12-18T17:30:00.000Z","allDay":false,"responsibleName":"Equipe Cível"}
         ]}
        """.trimIndent()
        val p = decode<Publication>(json)
        assertEquals(PublicationStatus.ASSIGNED, p.statusValue)
        assertEquals("SP", p.search?.oabUf)
        assertEquals(2, p.activities?.size)
        assertEquals("2026-12-11", p.activities?.first()?.dueDate?.iso)
        assertEquals(ActivityType.HEARING, p.activities?.last()?.activityType)
        assertEquals("Ficha 12 - Ana x Banco", p.matter?.fullTitle())
        assertEquals("Captura automática do DJEN", p.sourceLabel)
        assertEquals("Carla Mendes", p.treatedByName)
        assertEquals("Designo audiência", PubText.plain(p.content))
    }

    @Test
    fun assignResultCarriesCreatedActivities() {
        val json = listItem.dropLast(1) + ""","createdActivities":[{"id":"a9","type":"DEADLINE","title":"Réplica","dueDate":"2026-12-11T00:00:00.000Z","startAt":null,"responsibleId":"u1"}]}"""
        val r = decode<PublicationAssignResult>(json)
        assertEquals("cmpub1", r.publication.id)
        assertEquals(listOf("a9"), r.createdActivities.map { it.id })
        assertEquals("2026-12-11", r.createdActivities.first().dueDate?.iso)
    }

    @Test
    fun countsNeighborsSuggestions() {
        val c = decode<PublicationCounts>("""{"RECEIVED":9,"ASSIGNED":4,"REJECTED":2,"searches":2}""")
        assertEquals(9, c.count(PublicationStatus.RECEIVED))
        assertEquals(2, c.count(PublicationStatus.REJECTED))
        assertFalse(c.isEmpty)
        val n = decode<PublicationNeighbors>("""{"previousId":null,"nextId":"cmpub3","position":1,"total":9}""")
        assertNull(n.previousId)
        assertEquals(1, n.position)
        val s = decode<PublicationSuggestionsResponse>(
            """
            {"suggestions":[
             {"type":"DEADLINE","title":"Prazo: apresentar réplica","dueDate":"2026-12-11","reason":"Prazo de 15 dias úteis a partir de 21/11/2026."},
             {"type":"HEARING","title":"Audiência de conciliação","startAt":"2026-12-18T17:30:00.000Z","reason":"Data de audiência encontrada no texto (18/12/2026)."},
             {"type":"TASK","title":"Verificar compromisso de 20/12/2026","dueDate":"2026-12-20","reason":"Data futura mencionada na publicação."}
            ]}
            """.trimIndent(),
        )
        assertEquals(3, s.suggestions.size)
        assertEquals("2026-12-11", s.suggestions[0].dueDate?.iso)
        assertNotNull(s.suggestions[1].startAt)
        assertEquals(ActivityType.TASK, s.suggestions[2].activityType)
    }

    @Test
    fun importResultAndExclude() {
        val r = decode<PublicationImportResult>(
            """{"imported":1,"rejected":1,"errors":[{"line":2,"message":"content: Conteúdo muito curto"}],"rejectedItems":[{"publishedAt":"20/10/2026","journal":null,"content":"curto","cnjNumber":null}]}""",
        )
        assertEquals(1, r.imported)
        assertEquals(2, r.errors.first().line)
        assertEquals("curto", r.rejectedItems.first()["content"].stringValue)
        val e = decode<PublicationExcludeResult>("""{"id":"cmpub1","excluded":true}""")
        assertTrue(e.excluded)
    }

    @Test
    fun importPayloadParsingAndLineErrors() {
        val items = PublicationImportPayload.parse("""  {"items":[{"publishedAt":"2026-11-20","content":"x"}]}""")
        assertEquals(1, (items as PublicationImportPayload.Items).items.size)
        val array = PublicationImportPayload.parse("""[{"a":1},{"b":2}]""")
        assertEquals(2, (array as PublicationImportPayload.Items).items.size)
        val csv = PublicationImportPayload.parse("data;diario;conteudo;cnj\n20/10/2026;DJE;texto;\n")
        assertTrue((csv as PublicationImportPayload.Csv).text.startsWith("data;"))
        try {
            PublicationImportPayload.parse("   ")
            fail("vazio")
        } catch (e: PublicationImportPayload.ParseError) {
            assertEquals(PublicationImportPayload.ParseError.Kind.EMPTY, e.kind)
        }
        try {
            PublicationImportPayload.parse("{nope")
            fail("JSON inválido")
        } catch (e: PublicationImportPayload.ParseError) {
            assertEquals(PublicationImportPayload.ParseError.Kind.INVALID_JSON, e.kind)
        }

        val error = ApiError.Server(
            422, "VALIDATION_ERROR", "Revise os campos indicados",
            listOf(
                FieldError("items.1.content", "Conteúdo muito curto"),
                FieldError("items.1.publishedAt", "Data inválida"),
                FieldError("items.0", "Obrigatório"),
                FieldError("csv", "Informe o arquivo"),
            ),
        )
        assertEquals(
            listOf(
                PublicationImportLineError(1, "linha: Obrigatório"),
                PublicationImportLineError(2, "content: Conteúdo muito curto; publishedAt: Data inválida"),
            ),
            PublicationImportPayload.lineErrors(error),
        )
    }

    @Test
    fun searchListAndSituation() {
        val json = """
        {"items":[
          {"id":"s1","tenantId":"t1","kind":"DIARIO","personKind":"PF","name":"Carla Mendes","homonymRisk":false,"oabNumber":"100000","oabUf":"SP","cpf":null,
           "scope":"ALL","states":[],"recipientIds":["u1","u2"],"isActive":true,"activeFrom":"2026-10-28T12:00:00.000Z","createdAt":"2026-10-28T12:00:00.000Z",
           "lastSyncAt":"2026-11-28T06:00:00.000Z","lastError":null,"lastErrorAt":null},
          {"id":"s2","tenantId":"t1","kind":"DIARIO","personKind":"PJ","name":"Silva & Associados","homonymRisk":true,"oabNumber":null,"oabUf":null,"cpf":null,
           "scope":"MANY_STATES","states":["SP","RJ"],"recipientIds":["u1"],"isActive":true,"activeFrom":"2026-11-18T12:00:00.000Z","createdAt":"2026-11-18T12:00:00.000Z",
           "lastSyncAt":null,"lastError":"O diário não respondeu.","lastErrorAt":"2026-11-28T06:00:00.000Z"},
          {"id":"s3","tenantId":"t1","kind":"DIARIO","personKind":"PF","name":"Rafael Costa","homonymRisk":false,"oabNumber":"5555","oabUf":"PR","cpf":"52998224725",
           "scope":"ONE_STATE","states":["PR"],"recipientIds":["u2"],"isActive":false,"activeFrom":"2030-01-01T00:00:00.000Z","createdAt":"2026-11-18T12:00:00.000Z"}
        ],"limit":15,"used":2,"provider":{"name":"DJEN","automatic":true}}
        """.trimIndent()
        val list = decode<PublicationSearchList>(json)
        assertEquals(3, list.items.size)
        assertEquals(15, list.limitCount)
        assertFalse(list.isFull)
        assertTrue(list.provider.automatic)
        assertEquals(1, list.captureFailures)
        val now = OrvyaInstant.parse("2026-11-28T12:00:00.000Z")!!
        assertEquals(PublicationSearch.Situation.Active, list.items[0].situation(now))
        assertEquals(PublicationSearch.Situation.Failed("O diário não respondeu."), list.items[1].situation(now))
        assertEquals(PublicationSearch.Situation.Inactive, list.items[2].situation(now))
        assertEquals(PublicationSearchScope.MANY_STATES, list.items[1].scopeValue)
        val zero = decode<PublicationSearchList>("""{"items":[],"limit":0,"used":0,"provider":{"name":"manual","automatic":false}}""")
        assertTrue(zero.isFull)
    }

    @Test
    fun assignAndSearchBodiesEncodeLikeTheWeb() {
        val input = PublicationAssignInput(
            "cmm1",
            listOf(
                PublicationActivityInput(ActivityType.DEADLINE, "Réplica", java.time.LocalDate.parse("2026-12-11"), null, "u1"),
                PublicationActivityInput(ActivityType.HEARING, "Audiência", null, OrvyaInstant.parse("2026-12-18T17:30:00.000Z"), "u1"),
            ),
        )
        val expected = OrvyaJson.parseToJsonElement(
            """{"createActivities":[{"dueDate":"2026-12-11","responsibleId":"u1","startAt":null,"title":"Réplica","type":"DEADLINE"},{"dueDate":null,"responsibleId":"u1","startAt":"2026-12-18T17:30:00.000Z","title":"Audiência","type":"HEARING"}],"matterId":"cmm1","workflowId":null}""",
        )
        assertEquals(expected, input.toJson())

        val search = PublicationSearchInput(
            name = "Ana", homonymRisk = true, oabNumber = "123", oabUf = "SP", cpf = null,
            scope = PublicationSearchScope.ONE_STATE.raw, states = listOf("SP"), recipientIds = listOf("u1"),
        )
        val s = OrvyaJson.encodeToJsonElement(PublicationSearchInput.serializer(), search).jsonObject
        assertEquals("DIARIO", s["kind"]?.jsonPrimitive?.content)
        assertEquals("PF", s["personKind"]?.jsonPrimitive?.content)
        assertEquals("ONE_STATE", s["scope"]?.jsonPrimitive?.content)
        assertEquals(true, s["isActive"]?.jsonPrimitive?.boolean)
        assertNull(s["cpf"])
    }

    @Test
    fun serviceSendsQueryAndTreatmentPaths() = runBlocking {
        val server = MockWebServer()
        val routes = mutableMapOf<String, (RecordedRequest) -> MockResponse>()
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                val path = "/" + request.requestUrl!!.pathSegments.joinToString("/").removePrefix("api/v1/")
                return routes["${request.method} $path"]?.invoke(request) ?: MockResponse().setResponseCode(404)
            }
        }
        server.start()
        try {
            fun json(status: Int, body: String) = MockResponse().setResponseCode(status).setBody(body)
            routes["GET /auth/csrf"] = { MockResponse().setResponseCode(200).setBody("""{"csrfToken":"c1"}""").addHeader("Set-Cookie", "orvya_csrf=c1; path=/") }
            routes["GET /publications"] = { req ->
                assertEquals("status=REJECTED&q=r%C3%A9plica&period=30d&limit=20", req.requestUrl!!.encodedQuery)
                json(200, """{"items":[$listItem],"nextCursor":null,"total":1}""")
            }
            routes["POST /publications/cmpub1/discard"] = { req ->
                assertEquals("c1", req.getHeader("X-CSRF-Token"))
                assertEquals("{}", req.body.readUtf8())
                json(200, listItem.replace(""""status":"RECEIVED"""", """"status":"REJECTED""""))
            }
            routes["POST /publications/import"] = { req ->
                val body = OrvyaJson.parseToJsonElement(req.body.readUtf8()) as JsonObject
                assertEquals("data;diario;conteudo;cnj\n20/10/2026;DJE;Texto longo o bastante;", body["csv"]?.jsonPrimitive?.content)
                assertNull(body["items"])
                json(201, """{"imported":1,"rejected":0,"errors":[],"rejectedItems":[]}""")
            }
            val client = ApiClient(ApiConfiguration(server.url("/").toString()), MemoryCredentialStore(SessionCredentials("s1", null, "c1")))
            val svc = PublicationsService(client)
            val page = svc.list(PublicationStatus.REJECTED, " réplica ", PublicationPeriod.LAST30)
            assertEquals(1, page.items.size)
            val discarded = svc.discard("cmpub1")
            assertEquals(PublicationStatus.REJECTED, discarded.statusValue)
            val imported = svc.importPublications(PublicationImportPayload.parse("data;diario;conteudo;cnj\n20/10/2026;DJE;Texto longo o bastante;"))
            assertEquals(1, imported.imported)
        } finally {
            server.shutdown()
        }
    }

    @Test
    fun highlightMarksDeadlinesDatesAndQuery() {
        val text = "Fica intimada para, no prazo de 15 (quinze) dias úteis, apresentar réplica. Audiência em 18/12/2026 às 14h30."
        val marks = PubText.marks(text, "réplica", rules = true)
        assertEquals(listOf(PubText.Mark.DEADLINE, PubText.Mark.MATCH, PubText.Mark.DATE), marks.map { it.mark })
        assertEquals("prazo de 15 (quinze) dias úteis", text.substring(marks[0].range.first, marks[0].range.last + 1))
        assertEquals("18/12/2026 às 14h30", text.substring(marks[2].range.first, marks[2].range.last + 1))
        assertEquals("1 processo encontrado", PubText.count(1, "processo encontrado", "processos encontrados"))
        assertEquals("3 processos encontrados", PubText.count(3, "processo encontrado", "processos encontrados"))
        assertEquals("a\n\nb", PubText.plain("<p>a</p><p></p>\r\n<p>b</p>"))
    }
}
