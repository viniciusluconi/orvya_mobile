package net.orvya.kit

import java.util.concurrent.TimeUnit
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Before
import org.junit.Test

/** Porte de `APIClientTests.swift`: cookies, CSRF, identidade, erros e descarte de respostas de outro contexto. */
class ApiClientTest {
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

    private fun client(store: CredentialStore) = ApiClient(ApiConfiguration(server.url("/").toString()), store)

    private fun json(status: Int, body: String, vararg headers: Pair<String, String>) =
        MockResponse().setResponseCode(status).setBody(body).apply { headers.forEach { addHeader(it.first, it.second) } }

    @Test
    fun loginStoresSessionCookieAndSendsCsrf() = runBlocking {
        on("GET", "/auth/csrf") { json(200, """{"csrfToken":"tok123"}""", "Set-Cookie" to "orvya_csrf=tok123; path=/; samesite=strict") }
        on("POST", "/auth/login") { req ->
            assertEquals("tok123", req.getHeader("X-CSRF-Token"))
            assertEquals("orvya_csrf=tok123", req.getHeader("Cookie"))
            assertNull(req.getHeader("X-Orvya-Context"))
            json(200, """{"redirectTo":"/app/workspace"}""", "Set-Cookie" to "orvya_sid=abcdef; expires=Mon, 28 Dec 2099 17:00:00 GMT; Max-Age=2592000; path=/; httponly; samesite=lax")
        }
        val store = MemoryCredentialStore()
        val result = AuthService(client(store)).login(" ana@x.com ", "segredo")
        assertEquals("/app/workspace", result.redirectTo)
        assertEquals("abcdef", store.load().sessionToken)
        assertEquals("tok123", store.load().csrfToken)
        assertNotNull(store.load().sessionExpiresAt)
        server.takeRequest() // csrf
        val body = OrvyaJson.parseToJsonElement(server.takeRequest().body.readUtf8()).jsonObject
        assertEquals("ana@x.com", body["email"]!!.jsonPrimitive.content)
        assertTrue(body["remember"]!!.jsonPrimitive.boolean)
    }

    @Test
    fun contextHeaderAndCookiesOnAuthenticatedRequests() = runBlocking {
        on("GET", "/matters") { req ->
            assertEquals("""["u1","t1","APP",null]""", req.getHeader("X-Orvya-Context"))
            assertEquals("orvya_sid=s1; orvya_csrf=c1", req.getHeader("Cookie"))
            assertNull(req.getHeader("X-CSRF-Token"))
            assertEquals("q=a%2Bb&status=ACTIVE&status=CLOSED", req.requestUrl!!.encodedQuery)
            json(200, """{"items":[],"nextCursor":null}""")
        }
        val client = client(MemoryCredentialStore(SessionCredentials("s1", null, "c1")))
        client.setContextIdentity("""["u1","t1","APP",null]""")
        val page: Page<JsonElement> = client.send(Endpoint.get("/matters", query { add("q", "a+b"); add("status", listOf("ACTIVE", "CLOSED")); add("empty", "") }))
        assertEquals(0, page.items.size)
    }

    @Test
    fun unauthenticatedClearsSessionAndNotifies() = runBlocking {
        on("GET", "/activities") {
            json(401, """{"error":{"code":"UNAUTHENTICATED","message":"Sua sessão expirou. Entre novamente."}}""", "Set-Cookie" to "orvya_sid=; expires=Thu, 01 Jan 1970 00:00:01 GMT; path=/")
        }
        val store = MemoryCredentialStore(SessionCredentials("s1", null, "c1"))
        val client = client(store)
        val events = mutableListOf<SessionEvent>()
        client.setEventHandler { events += it }
        try {
            client.send<JsonElement>(Endpoint.get("/activities"))
            fail("deveria falhar")
        } catch (e: ApiError) {
            assertTrue(e.isUnauthenticated)
            assertEquals("Sua sessão expirou. Entre novamente.", e.userMessage)
        }
        assertNull(store.load().sessionToken)
        assertEquals(listOf<SessionEvent>(SessionEvent.Unauthenticated), events)
    }

    @Test
    fun invalidCredentialsIsNotSessionExpiry() = runBlocking {
        on("POST", "/auth/login") { json(401, """{"error":{"code":"INVALID_CREDENTIALS","message":"E-mail ou senha inválidos."}}""") }
        try {
            AuthService(client(MemoryCredentialStore(SessionCredentials(csrfToken = "c1")))).login("a@b.c", "x")
            fail("deveria falhar")
        } catch (e: ApiError) {
            assertFalse(e.isUnauthenticated)
            assertEquals("INVALID_CREDENTIALS", e.code)
        }
    }

    @Test
    fun csrfInvalidRefreshesOnceAndRetries() = runBlocking {
        var calls = 0
        on("GET", "/auth/csrf") { json(200, """{"csrfToken":"novo"}""", "Set-Cookie" to "orvya_csrf=novo; path=/") }
        on("POST", "/activities") { req ->
            calls++
            if (req.getHeader("X-CSRF-Token") == "velho") json(403, """{"error":{"code":"CSRF_INVALID","message":"Sessão inválida."}}""")
            else json(201, """{"id":"a1"}""")
        }
        val client = client(MemoryCredentialStore(SessionCredentials("s", null, "velho")))
        val out: Map<String, String> = client.send(Endpoint.post("/activities", jsonObjectOf("title" to "x")))
        assertEquals("a1", out["id"])
        assertEquals(2, calls)
    }

    @Test
    fun validationErrorsAreMappedByPath() = runBlocking {
        on("POST", "/contacts") {
            json(422, """{"error":{"code":"VALIDATION_ERROR","message":"Revise os campos indicados","details":{"fieldErrors":[{"path":"name","message":"Informe o nome."},{"path":"name","message":"segunda"}]},"requestId":"r1"}}""")
        }
        try {
            client(MemoryCredentialStore(SessionCredentials("s", null, "c"))).execute(Endpoint.post("/contacts", jsonObjectOf("name" to "")))
            fail("deveria falhar")
        } catch (e: ApiError) {
            assertEquals("Informe o nome.", e.fieldMessages["name"])
            assertEquals(422, e.status)
        }
    }

    @Test
    fun networkAndGatewayMessages() {
        assertEquals(ApiError.NETWORK_MESSAGE, ApiError.Network("x").userMessage)
        assertEquals(ApiError.UNAVAILABLE_MESSAGE, ApiError.Server(502, "HTTP_ERROR", "").userMessage)
    }

    @Test
    fun staleResponseAfterContextSwitchIsDiscarded() = runBlocking {
        on("GET", "/matters") { json(200, """{"items":[]}""").setBodyDelay(400, TimeUnit.MILLISECONDS) }
        val client = client(MemoryCredentialStore(SessionCredentials("s", null, "c")))
        client.setContextIdentity("A")
        val task = async { runCatching { client.send<JsonElement>(Endpoint.get("/matters")) } }
        delay(100)
        client.setContextIdentity("B")
        val result = task.await()
        assertTrue(result.exceptionOrNull() is ApiError.Cancelled)
    }

    @Test
    fun payloadTooLargeIsRejectedLocally() = runBlocking {
        val form = MultipartForm().addFile("files", ByteArray(MultipartForm.MAX_TOTAL_BYTES + 1), "a.pdf", "application/pdf")
        try {
            client(MemoryCredentialStore(SessionCredentials("s", null, "c"))).execute(Endpoint.multipart(HttpMethod.POST, "/documents", form))
            fail("deveria falhar")
        } catch (e: ApiError) {
            assertEquals("PAYLOAD_TOO_LARGE", e.code)
        }
    }

    @Test
    fun downloadFileName() {
        assertEquals("Relatório final.pdf", ApiClient.fileName("attachment; filename=\"a.pdf\"; filename*=UTF-8''Relat%C3%B3rio%20final.pdf"))
        assertEquals("b.xlsx", ApiClient.fileName("inline; filename=\"b.xlsx\""))
        assertNull(ApiClient.fileName(""))
    }

    @Test
    fun calculationErrorsBecomeFieldErrors() {
        val e = ApiClient.parseError(422, """{"error":{"code":"CALCULATION_INVALID","message":"Revise","details":{"errors":[{"seq":2,"message":"Valor inválido"}]}}}""".toByteArray(), null)
        assertEquals("Parcela 2: Valor inválido", e.fieldMessages["errors.0"])
    }

    @Test
    fun emptyBodyForUnit() = runBlocking {
        on("DELETE", "/contacts/1") { MockResponse().setResponseCode(204) }
        client(MemoryCredentialStore(SessionCredentials("s", null, "c"))).send<Unit>(Endpoint.delete("/contacts/1"))
    }
}

private fun JsonObject.str(k: String) = this[k]?.jsonPrimitive?.content
