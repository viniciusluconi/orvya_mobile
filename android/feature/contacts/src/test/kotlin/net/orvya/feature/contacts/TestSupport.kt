package net.orvya.feature.contacts

import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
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

/** Corpo JSON como objeto (o `JSONSerialization` dos testes do iOS). */
fun JsonElement.obj(): JsonObject = this as JsonObject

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

    /** Rota com a resposta calculada a partir do pedido (para conferir cabeçalhos e corpo). */
    fun on(method: String, path: String, handler: (RecordedRequest) -> MockResponse) {
        routes["$method $path"] = handler
    }

    fun url(path: String) = server.url(path)

    /** Cliente com a sessão e o CSRF já abertos (o `InMemoryCredentialStore(sessionToken:csrfToken:)` do iOS). */
    fun client(): ApiClient = ApiClient(
        ApiConfiguration(server.url("/").toString()),
        MemoryCredentialStore(SessionCredentials(sessionToken = "s", csrfToken = "c")),
    )

    fun shutdown() = server.shutdown()
}

fun response(status: Int = 200, body: String, headers: Map<String, String> = emptyMap()): MockResponse =
    MockResponse().setResponseCode(status).setBody(body).apply { headers.forEach { (k, v) -> addHeader(k, v) } }
