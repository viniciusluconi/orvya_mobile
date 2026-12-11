package net.orvya.kit

import java.io.IOException
import java.net.URLDecoder
import java.util.concurrent.TimeUnit
import kotlin.coroutines.resumeWithException
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.runInterruptible
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.KSerializer
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.serializer
import okhttp3.Call
import okhttp3.Callback
import okhttp3.Cookie
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response

/** Origem do Orvya (ex. https://app.orvya.net). A API fica em `/api/v1`. */
data class ApiConfiguration(val baseUrl: String, val userAgent: String = "Orvya-Android") {
    val apiBase: HttpUrl get() = (baseUrl.trimEnd('/') + "/api/v1/").toHttpUrl()
}

/** Eventos da sessão que a interface precisa tratar. */
sealed class SessionEvent {
    /** O servidor recusou a sessão (expirada, revogada em outro aparelho, senha trocada). */
    data object Unauthenticated : SessionEvent()
    /** A sessão mudou de escritório ou de identidade em outro lugar (`SESSION_CONTEXT_CHANGED`). */
    data object ContextChanged : SessionEvent()
    data object InstallRequired : SessionEvent()
    data class Maintenance(val message: String) : SessionEvent()
}

/** Cookies da sessão guardados no aparelho (o Keychain do iOS; no Android, arquivo cifrado pelo Android Keystore). */
data class SessionCredentials(
    val sessionToken: String? = null,
    val sessionExpiresAt: Long? = null,
    val csrfToken: String? = null,
) {
    companion object { val empty = SessionCredentials() }
}

interface CredentialStore {
    fun load(): SessionCredentials
    fun save(credentials: SessionCredentials)
    fun clear()
}

class MemoryCredentialStore(private var value: SessionCredentials = SessionCredentials.empty) : CredentialStore {
    override fun load() = value
    override fun save(credentials: SessionCredentials) { value = credentials }
    override fun clear() { value = SessionCredentials.empty }
}

/**
 * Cliente da API `/api/v1` do Orvya: cookie de sessão guardado no aparelho, CSRF double-submit e o header de identidade
 * `X-Orvya-Context`, com o mesmo envelope de erro do app web (porte do `APIClient` do iOS).
 */
class ApiClient(
    val configuration: ApiConfiguration,
    private val store: CredentialStore,
    http: OkHttpClient? = null,
) {
    private val http: OkHttpClient = http ?: OkHttpClient.Builder()
        .followRedirects(false)
        .followSslRedirects(false)
        .retryOnConnectionFailure(true)
        .connectTimeout(30, TimeUnit.SECONDS)
        .readTimeout(60, TimeUnit.SECONDS)
        .writeTimeout(120, TimeUnit.SECONDS)
        .cache(null)
        .build()

    private val lock = Any()
    @Volatile private var credentials: SessionCredentials = store.load()
    @Volatile private var contextIdentity: String? = null
    @Volatile private var generation = 0
    private val csrfMutex = Mutex()
    @Volatile private var eventHandler: ((SessionEvent) -> Unit)? = null

    fun setEventHandler(handler: ((SessionEvent) -> Unit)?) { eventHandler = handler }

    val hasSession: Boolean get() = !credentials.sessionToken.isNullOrEmpty()

    /** Identidade aceita pela interface (`[userId, tenantId, kind, impersonationMode]` em JSON). */
    fun setContextIdentity(identity: String?) = synchronized(lock) {
        if (identity != contextIdentity) generation += 1
        contextIdentity = identity
    }

    val currentIdentity: String? get() = contextIdentity

    /** Descarta a sessão local (logout, conta trocada). Pedidos em andamento terminam como cancelados. */
    fun resetSession() = synchronized(lock) {
        generation += 1
        contextIdentity = null
        credentials = SessionCredentials.empty
        store.clear()
    }

    // MARK: - Pedidos

    suspend inline fun <reified T> send(endpoint: Endpoint): T = send(endpoint, serializer())

    suspend fun <T> send(endpoint: Endpoint, deserializer: KSerializer<T>): T {
        val (body, response) = perform(endpoint)
        val text = body.toString(Charsets.UTF_8)
        if (response.code == 204 || text.isBlank()) {
            @Suppress("UNCHECKED_CAST")
            if (deserializer.descriptor.serialName == "kotlin.Unit") return Unit as T
            throw ApiError.Decoding("Resposta vazia")
        }
        return try {
            OrvyaJson.decodeFromString(deserializer, text)
        } catch (e: Exception) {
            throw ApiError.Decoding("${endpoint.method} ${endpoint.path}: ${e.message}")
        }
    }

    /** Pedido cuja resposta não interessa (204 ou JSON ignorado). */
    suspend fun execute(endpoint: Endpoint) {
        perform(endpoint)
    }

    /** Baixa um arquivo (PDF, XLSX, DOCX, anexos), com o nome do `Content-Disposition`. */
    suspend fun download(endpoint: Endpoint, fallbackName: String = "arquivo"): DownloadedFile {
        val (body, response) = perform(endpoint)
        val cd = response.header("Content-Disposition").orEmpty()
        val mime = (response.header("Content-Type") ?: "application/octet-stream").substringBefore(";").trim()
        return DownloadedFile(body, fileName(cd) ?: fallbackName, mime)
    }

    private class Result(val body: ByteArray, val code: Int, val headers: okhttp3.Headers) {
        fun header(name: String) = headers[name]
    }

    private suspend fun perform(endpoint: Endpoint, csrfRetried: Boolean = false): Pair<ByteArray, Result> {
        val form = (endpoint.body as? RequestBody.Multipart)?.form
        if (form != null && form.payloadBytes > MultipartForm.MAX_TOTAL_BYTES) {
            throw ApiError.Server(413, "PAYLOAD_TOO_LARGE", ApiError.UPLOAD_TOO_LARGE_MESSAGE)
        }
        if (endpoint.method != HttpMethod.GET) ensureCsrf()
        val startedGeneration = generation
        val request = buildRequest(endpoint)
        val result = try {
            call(request)
        } catch (e: CancellationException) {
            throw e
        } catch (e: IOException) {
            throw ApiError.Network(e.toString())
        }
        // Resposta de um contexto anterior (troca de conta/escritório) não pode repor dados nem encerrar a sessão nova.
        if (startedGeneration != generation) throw ApiError.Cancelled()
        val hadSession = hasSession
        absorbCookies(result.headers, request.url)
        if (result.code in 200..299) return result.body to result

        val error = parseError(result.code, result.body, result.header("X-Request-Id"))
        if (error.code == "CSRF_INVALID" && !csrfRetried) {
            // O servidor recusou antes de processar: renovar o token e repetir é seguro.
            updateCredentials { it.copy(csrfToken = null) }
            return perform(endpoint, csrfRetried = true)
        }
        throw sessionAware(error, hadSession)
    }

    /** Avisa a interface dos erros que mexem na sessão (contexto trocado, instalação, sessão recusada). */
    private fun sessionAware(error: ApiError.Server, hadSession: Boolean): ApiError.Server {
        when (error.code) {
            "SESSION_CONTEXT_CHANGED" -> eventHandler?.invoke(SessionEvent.ContextChanged)
            "INSTALL_REQUIRED" -> eventHandler?.invoke(SessionEvent.InstallRequired)
            else -> if (error.isUnauthenticated && hadSession) {
                updateCredentials { it.copy(sessionToken = null) }
                eventHandler?.invoke(SessionEvent.Unauthenticated)
            }
        }
        return error
    }

    // MARK: - Eventos em tempo real (SSE)

    /** Cliente sem prazo de leitura: a resposta do Captain chega aos poucos e pode levar minutos entre o início e o fim. */
    private val streamHttp: OkHttpClient by lazy { this.http.newBuilder().readTimeout(0, TimeUnit.SECONDS).build() }

    /**
     * Pedido cuja resposta vem em eventos (`text/event-stream`), como o chat do Captain. Os cabeçalhos, os cookies, o CSRF e
     * o contexto são os de [send]; uma resposta fora de 2xx vira o [ApiError] de sempre, antes do primeiro evento.
     * Cancelar quem coleta fecha a conexão (no Captain, a resposta fica guardada até ali, como interrompida). O conteúdo dos
     * eventos nunca vai para o log.
     */
    fun events(endpoint: Endpoint): Flow<ServerSentEvent> = flow {
        if (endpoint.method != HttpMethod.GET) ensureCsrf()
        var csrfRetried = false
        while (true) {
            val startedGeneration = generation
            val request = buildRequest(endpoint).newBuilder().header("Accept", "text/event-stream").build()
            val call = streamHttp.newCall(request)
            val job = currentCoroutineContext()[Job]
            val cancelOnCompletion = job?.invokeOnCompletion { call.cancel() }
            try {
                val response = try {
                    runInterruptible(Dispatchers.IO) { call.execute() }
                } catch (e: IOException) {
                    currentCoroutineContext().ensureActive()
                    throw ApiError.Network(e.toString())
                }
                response.use { r ->
                    if (startedGeneration != generation) throw ApiError.Cancelled()
                    val hadSession = hasSession
                    absorbCookies(r.headers, request.url)
                    if (r.code !in 200..299) {
                        val bytes = runInterruptible(Dispatchers.IO) { r.body?.bytes() ?: ByteArray(0) }
                        val error = parseError(r.code, bytes, r.header("X-Request-Id"))
                        if (error.code == "CSRF_INVALID" && !csrfRetried) {
                            csrfRetried = true
                            updateCredentials { it.copy(csrfToken = null) }
                            ensureCsrf()
                            return@use
                        }
                        throw sessionAware(error, hadSession)
                    }
                    val source = r.body?.source() ?: return@flow
                    val parser = ServerSentEventParser()
                    while (true) {
                        val line = try {
                            runInterruptible(Dispatchers.IO) { source.readUtf8Line() }
                        } catch (e: IOException) {
                            currentCoroutineContext().ensureActive()
                            throw ApiError.Network(e.toString())
                        } ?: break
                        parser.feed(line)?.let { emit(it) }
                    }
                    parser.finish()?.let { emit(it) }
                    return@flow
                }
            } finally {
                cancelOnCompletion?.dispose()
            }
        }
    }

    private suspend fun call(request: Request): Result = suspendCancellableCoroutine { cont ->
        val call = http.newCall(request)
        cont.invokeOnCancellation { call.cancel() }
        call.enqueue(object : Callback {
            override fun onFailure(call: Call, e: IOException) {
                if (cont.isActive) cont.resumeWithException(e)
            }

            override fun onResponse(call: Call, response: Response) {
                try {
                    val bytes = response.use { it.body?.bytes() ?: ByteArray(0) }
                    cont.resumeWith(kotlin.Result.success(Result(bytes, response.code, response.headers)))
                } catch (e: IOException) {
                    if (cont.isActive) cont.resumeWithException(e)
                }
            }
        })
    }

    private fun updateCredentials(transform: (SessionCredentials) -> SessionCredentials) = synchronized(lock) {
        credentials = transform(credentials)
        store.save(credentials)
    }

    private suspend fun ensureCsrf() {
        if (!credentials.csrfToken.isNullOrEmpty()) return
        // Mutações concorrentes compartilham a inicialização (como `ensureCsrf` do web).
        csrfMutex.withLock {
            if (!credentials.csrfToken.isNullOrEmpty()) return
            fetchCsrf()
        }
        if (credentials.csrfToken.isNullOrEmpty()) {
            throw ApiError.Server(403, "CSRF_INVALID", "Não foi possível iniciar sua sessão. Tente novamente.")
        }
    }

    private suspend fun fetchCsrf() {
        val request = buildRequest(Endpoint(HttpMethod.GET, "/auth/csrf", contextual = false))
        val result = try {
            call(request)
        } catch (e: CancellationException) {
            throw e
        } catch (e: IOException) {
            throw ApiError.Network(e.toString())
        }
        absorbCookies(result.headers, request.url)
        if (result.code !in 200..299) throw parseError(result.code, result.body, result.header("X-Request-Id"))
        if (credentials.csrfToken.isNullOrEmpty()) {
            val token = runCatching {
                OrvyaJson.parseToJsonElement(result.body.toString(Charsets.UTF_8)).jsonObject["csrfToken"]?.jsonPrimitive?.content
            }.getOrNull()
            if (!token.isNullOrEmpty()) updateCredentials { it.copy(csrfToken = token) }
        }
    }

    private fun buildRequest(endpoint: Endpoint): Request {
        val url = configuration.apiBase.newBuilder().apply {
            endpoint.path.trimStart('/').split('/').filter { it.isNotEmpty() }.forEach { addPathSegment(it) }
            // `+` em query é espaço para o PHP: o OkHttp codifica o `+` como %2B em addQueryParameter.
            endpoint.query.forEach { (k, v) -> addQueryParameter(k, v) }
        }.build()
        val builder = Request.Builder().url(url)
            .header("Accept", "application/json")
            .header("User-Agent", configuration.userAgent)
            .header("Cache-Control", "no-store")
        val creds = credentials
        val cookies = mutableListOf<String>()
        creds.sessionToken?.takeIf { it.isNotEmpty() }?.let { cookies += "orvya_sid=$it" }
        creds.csrfToken?.takeIf { it.isNotEmpty() }?.let {
            cookies += "orvya_csrf=$it"
            if (endpoint.method != HttpMethod.GET) builder.header("X-CSRF-Token", it)
        }
        if (cookies.isNotEmpty()) builder.header("Cookie", cookies.joinToString("; "))
        if (endpoint.contextual) contextIdentity?.let { builder.header("X-Orvya-Context", it) }
        val body = when (val b = endpoint.body) {
            is RequestBody.None -> null
            is RequestBody.Json -> b.text.toRequestBody("application/json".toMediaType())
            is RequestBody.Multipart -> b.form.encoded().toRequestBody(b.form.contentType.toMediaType())
        }
        builder.method(endpoint.method.name, body)
        endpoint.headers.forEach { (k, v) -> builder.header(k, v) }
        return builder.build()
    }

    private fun absorbCookies(headers: okhttp3.Headers, url: HttpUrl) {
        val parsed = Cookie.parseAll(url, headers)
        if (parsed.isEmpty()) return
        synchronized(lock) {
            var c = credentials
            var changed = false
            val now = System.currentTimeMillis()
            for (cookie in parsed) {
                when (cookie.name) {
                    "orvya_sid" -> {
                        if (cookie.value.isEmpty() || cookie.expiresAt <= now) {
                            if (c.sessionToken != null) { c = c.copy(sessionToken = null, sessionExpiresAt = null); changed = true }
                        } else {
                            c = c.copy(sessionToken = cookie.value, sessionExpiresAt = if (cookie.persistent) cookie.expiresAt else null)
                            changed = true
                        }
                    }
                    "orvya_csrf" -> {
                        c = c.copy(csrfToken = cookie.value.ifEmpty { null })
                        changed = true
                    }
                }
            }
            if (changed) {
                credentials = c
                store.save(c)
            }
        }
    }

    companion object {
        fun fileName(contentDisposition: String): String? {
            val star = Regex("filename\\*=UTF-8''([^;]+)", RegexOption.IGNORE_CASE).find(contentDisposition)
            if (star != null) {
                val decoded = runCatching { URLDecoder.decode(star.groupValues[1], "UTF-8") }.getOrNull()
                if (!decoded.isNullOrEmpty()) return decoded
            }
            val plain = Regex("filename=\"([^\"]*)\"", RegexOption.IGNORE_CASE).find(contentDisposition)
            return plain?.groupValues?.get(1)?.takeIf { it.isNotEmpty() }
        }

        fun parseError(status: Int, data: ByteArray, requestId: String?): ApiError.Server {
            val envelope = runCatching {
                OrvyaJson.decodeFromString(ErrorEnvelope.serializer(), data.toString(Charsets.UTF_8))
            }.getOrNull()
            val tooLarge = status == 413
            val code = envelope?.error?.code ?: if (tooLarge) "PAYLOAD_TOO_LARGE" else "HTTP_ERROR"
            val message = envelope?.error?.message ?: if (tooLarge) ApiError.UPLOAD_TOO_LARGE_MESSAGE else ApiError.GENERIC_MESSAGE
            val fields = (envelope?.error?.details?.fieldErrors ?: emptyList()).toMutableList()
            // Erros do motor de cálculos (`details.errors[]` de CALCULATION_INVALID): viram itens `errors.N` da lista de campos.
            envelope?.error?.details?.errors?.arrayValue?.forEachIndexed { i, item ->
                val text = item["message"].stringValue
                if (!text.isNullOrEmpty()) {
                    val seq = item["seq"].intValue
                    val prefixed = if (seq != null && !text.startsWith("Parcela $seq")) "Parcela $seq: $text" else text
                    fields += FieldError("errors.$i", prefixed)
                }
            }
            return ApiError.Server(status, code, message, fields, envelope?.error?.requestId ?: requestId)
        }
    }
}

/** Cria uma chave nova de idempotência. */
fun newIdempotencyKey(): String = java.util.UUID.randomUUID().toString()
