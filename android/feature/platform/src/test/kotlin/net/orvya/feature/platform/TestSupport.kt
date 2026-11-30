package net.orvya.feature.platform

import net.orvya.kit.ApiClient
import net.orvya.kit.ApiConfiguration
import net.orvya.kit.MemoryCredentialStore
import net.orvya.kit.OrvyaJson
import net.orvya.kit.SessionCredentials
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest

/** Decodifica como o app (o `OrvyaJSON.decoder()` dos testes do iOS). */
inline fun <reified T> decode(json: String): T = OrvyaJson.decodeFromString(json)

/** Servidor falso (o `MockTransport` dos testes do iOS): rotas "MÉTODO /caminho" sem o prefixo `/api/v1`. */
class FakeServer {
    private val server = MockWebServer()
    private val routes = mutableMapOf<String, (RecordedRequest) -> MockResponse>()
    val sent = mutableListOf<RecordedRequest>()

    init {
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                synchronized(sent) { sent += request }
                val path = request.requestUrl!!.encodedPath.removePrefix("/api/v1")
                return routes["${request.method} $path"]?.invoke(request)
                    ?: MockResponse().setResponseCode(404).setBody("""{"error":{"code":"NOT_FOUND","message":"x"}}""")
            }
        }
        server.start()
    }

    fun on(method: String, path: String, status: Int = 200, body: String = "{}", headers: Map<String, String> = emptyMap()) {
        routes["$method $path"] = { MockResponse().setResponseCode(status).setBody(body).apply { headers.forEach { (k, v) -> addHeader(k, v) } } }
    }

    /** Cliente com a sessão aberta e sem o CSRF (o primeiro envio busca `/auth/csrf`, como o `makeClient` do iOS). */
    fun client(): ApiClient = ApiClient(
        ApiConfiguration(server.url("/").toString()),
        MemoryCredentialStore(SessionCredentials(sessionToken = "s1")),
    )

    fun first(method: String): RecordedRequest? = synchronized(sent) { sent.firstOrNull { it.method == method } }

    fun shutdown() = server.shutdown()
}
