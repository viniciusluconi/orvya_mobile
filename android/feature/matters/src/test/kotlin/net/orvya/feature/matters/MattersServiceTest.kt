package net.orvya.feature.matters

import java.util.concurrent.atomic.AtomicInteger
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import net.orvya.feature.matters.data.MatterBulkAction
import net.orvya.feature.matters.data.MatterFilters
import net.orvya.feature.matters.data.MatterInput
import net.orvya.feature.matters.data.MatterSort
import net.orvya.feature.matters.data.MattersService
import net.orvya.kit.ApiClient
import net.orvya.kit.ApiConfiguration
import net.orvya.kit.ApiError
import net.orvya.kit.MemoryCredentialStore
import net.orvya.kit.OrvyaJson
import net.orvya.kit.SessionCredentials
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Before
import org.junit.Test

/** Porte de `MattersServiceTests` (contratos dos pedidos com o servidor de teste). */
class MattersServiceTest {
    private lateinit var server: MockWebServer
    private val routes = mutableMapOf<String, (RecordedRequest) -> MockResponse>()

    @Before
    fun setUp() {
        server = MockWebServer()
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                val path = request.requestUrl!!.encodedPath.removePrefix("/api/v1")
                return routes["${request.method} $path"]?.invoke(request) ?: MockResponse().setResponseCode(404)
            }
        }
        server.start()
    }

    @After
    fun tearDown() = server.shutdown()

    private fun on(method: String, path: String, handler: (RecordedRequest) -> MockResponse) { routes["$method $path"] = handler }

    private fun json(status: Int, body: String) = MockResponse().setResponseCode(status).setBody(body)

    private fun service() = MattersService(
        ApiClient(ApiConfiguration(server.url("/").toString()), MemoryCredentialStore(SessionCredentials(sessionToken = "s1", csrfToken = "c1"))),
    )

    @Test
    fun updateSendsIfMatchAndSearchBody() = runBlocking {
        on("PUT", "/matters/cm1matter") { req ->
            assertEquals("3", req.getHeader("If-Match"))
            json(200, MatterFixtures.detail)
        }
        on("POST", "/matters/search") { req ->
            val body = OrvyaJson.parseToJsonElement(req.body.readUtf8()).jsonObject
            assertEquals("title:asc", body["sort"]?.jsonPrimitive?.content)
            assertEquals(30, body["limit"]?.jsonPrimitive?.int)
            assertEquals("ana", body["q"]?.jsonPrimitive?.content)
            json(200, MatterFixtures.listPage)
        }
        val svc = service()
        val m = svc.update("cm1matter", MatterInput(), 3)
        assertEquals("cm1matter", m.id)
        val page = svc.search(MatterFilters.DEFAULT.copy(q = "ana"), MatterSort.TITLE_ASC)
        assertEquals(57, page.grandTotal)
    }

    @Test
    fun versionConflictSurfacesCode() = runBlocking {
        on("PUT", "/matters/x") { json(409, """{"error":{"code":"VERSION_CONFLICT","message":"O registro foi alterado por outra pessoa."}}""") }
        try {
            service().update("x", MatterInput(), 1)
            fail("esperava 409")
        } catch (e: ApiError) {
            assertEquals("VERSION_CONFLICT", e.code)
            assertEquals(409, e.status)
        }
    }

    @Test
    fun runBulkPollsJobsAndCollectsFailures() = runBlocking {
        val polls = AtomicInteger(0)
        on("POST", "/matters/bulk") { req ->
            val body = OrvyaJson.parseToJsonElement(req.body.readUtf8()).jsonObject
            assertEquals("CHANGE_RESPONSIBLE", body["action"]?.jsonPrimitive?.content)
            assertEquals("u2", body["params"]?.jsonObject?.get("responsibleId")?.jsonPrimitive?.content)
            json(202, """{"jobId":"j1"}""")
        }
        on("GET", "/jobs/j1") {
            if (polls.incrementAndGet() < 2) {
                json(200, """{"id":"j1","state":"active","progress":50,"result":null,"failedReason":null}""")
            } else {
                json(200, """{"id":"j1","state":"completed","progress":100,"result":{"action":"CHANGE_RESPONSIBLE","total":2,"done":1,"failed":1,"errors":[{"id":"b","message":"Acesso negado."}]},"failedReason":null}""")
            }
        }
        val r = service().runBulk(MatterBulkAction.CHANGE_RESPONSIBLE, listOf("a", "b"), responsibleId = "u2", pollIntervalMs = 1)
        assertEquals(1, r.done)
        assertEquals(listOf("b"), r.failed)
        assertEquals("Acesso negado.", r.errors.first().message)
    }

    @Test
    fun movementsQueryAndExportFilters() = runBlocking {
        on("GET", "/matters/cm1/movements") { req ->
            assertEquals("limit=30&instanceId=ROOT", req.requestUrl?.query)
            json(200, """{"items":[],"nextCursor":null,"total":0}""")
        }
        on("GET", "/matters/export") { req ->
            val filters = req.requestUrl?.queryParameter("filters") ?: ""
            assertTrue(filters, filters.contains("\"status\":\"CLOSED\""))
            json(200, "PK")
                .addHeader("Content-Disposition", "attachment; filename=\"processos-20261128.xlsx\"")
                .addHeader("Content-Type", "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet")
        }
        val svc = service()
        val page = svc.movements("cm1", source = "ALL", instanceId = "ROOT")
        assertEquals(0, page.total)
        val file = svc.exportList(MatterFilters(status = "CLOSED"))
        assertEquals("processos-20261128.xlsx", file.fileName)
    }
}
