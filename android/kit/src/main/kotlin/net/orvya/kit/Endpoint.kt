package net.orvya.kit

import java.time.LocalDate
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString

enum class HttpMethod { GET, POST, PUT, PATCH, DELETE }

/** Corpo de um pedido. */
sealed class RequestBody {
    data object None : RequestBody()
    class Json(val text: String) : RequestBody()
    class Multipart(val form: MultipartForm) : RequestBody()

    companion object {
        val emptyObject: RequestBody = Json("{}")

        /** Codifica um objeto `@Serializable`, um `JsonElement`, mapa ou lista. */
        inline fun <reified T> encode(value: T): RequestBody = Json(OrvyaJson.encodeToString(value))
    }
}

/** Um pedido à API `/api/v1`, montado pelos serviços de cada módulo. */
class Endpoint(
    val method: HttpMethod,
    path: String,
    val query: List<Pair<String, String>> = emptyList(),
    body: RequestBody = RequestBody.None,
    val headers: Map<String, String> = emptyMap(),
    contextual: Boolean? = null,
) {
    val path: String = if (path.startsWith("/")) path else "/$path"

    // Os POST/PUT/PATCH da API sempre levam um objeto JSON (como o `api.post(path, body ?? {})` do web).
    val body: RequestBody = if (body is RequestBody.None && method != HttpMethod.GET && method != HttpMethod.DELETE)
        RequestBody.emptyObject else body

    /** Envia `X-Orvya-Context` (identidade da sessão/escritório). Só os fluxos públicos de autenticação dispensam. */
    val contextual: Boolean = contextual ?: isContextual(this.path)

    fun withHeaders(extra: Map<String, String>) = Endpoint(method, path, query, body, headers + extra, contextual)

    companion object {
        fun get(path: String, query: List<Pair<String, String>> = emptyList()) = Endpoint(HttpMethod.GET, path, query)
        fun get(path: String, query: Query) = Endpoint(HttpMethod.GET, path, query.items)
        fun delete(path: String) = Endpoint(HttpMethod.DELETE, path)
        inline fun <reified B> delete(path: String, body: B) = Endpoint(HttpMethod.DELETE, path, body = RequestBody.encode(body))
        fun post(path: String) = Endpoint(HttpMethod.POST, path)
        inline fun <reified B> post(path: String, body: B) = Endpoint(HttpMethod.POST, path, body = RequestBody.encode(body))
        inline fun <reified B> put(path: String, body: B) = Endpoint(HttpMethod.PUT, path, body = RequestBody.encode(body))
        inline fun <reified B> patch(path: String, body: B) = Endpoint(HttpMethod.PATCH, path, body = RequestBody.encode(body))
        fun multipart(method: HttpMethod, path: String, form: MultipartForm, headers: Map<String, String> = emptyMap()) =
            Endpoint(method, path, body = RequestBody.Multipart(form), headers = headers)

        /** Mesma regra do `request` do web (`lib/api.ts`). */
        fun isContextual(path: String): Boolean {
            val publicAuth = listOf(
                "/auth/me", "/auth/csrf", "/auth/login", "/auth/signup", "/auth/forgot-password", "/auth/reset-password",
                "/auth/invite", "/auth/accept-invite", "/auth/google/identity", "/auth/google/callback",
                "/auth/google/start", "/auth/google/signup", "/auth/google/app",
            )
            if (publicAuth.any { path == it || path.startsWith("$it/") }) return false
            if (path.startsWith("/public/") || path.startsWith("/install") || path == "/plans" || path == "/version") return false
            return true
        }
    }
}

/** Montagem de query string como o `qs` do web: ignora vazios e repete chaves de listas. */
class Query {
    private val list = mutableListOf<Pair<String, String>>()
    val items: List<Pair<String, String>> get() = list.toList()

    fun add(name: String, value: String?): Query = apply { if (!value.isNullOrEmpty()) list += name to value }
    fun add(name: String, value: Int?): Query = add(name, value?.toString())
    fun add(name: String, value: Long?): Query = add(name, value?.toString())
    fun add(name: String, value: Boolean?): Query = add(name, value?.let { if (it) "true" else "false" })
    fun add(name: String, value: LocalDate?): Query = add(name, value?.iso)
    fun add(name: String, values: List<String>): Query = apply { values.forEach { add(name, it) } }
}

fun query(block: Query.() -> Unit): List<Pair<String, String>> = Query().apply(block).items

/** Página por cursor (`{ items, nextCursor, total? }`), padrão das listas do escritório. */
@Serializable
data class Page<T>(val items: List<T> = emptyList(), val nextCursor: String? = null, val total: Int? = null)

/** Página numerada (`{ data, page, pageSize, total }`), usada no Super Admin e em listas administrativas. */
@Serializable
data class NumberedPage<T>(val data: List<T> = emptyList(), val page: Int = 1, val pageSize: Int = 20, val total: Int = 0) {
    val hasMore: Boolean get() = page * pageSize < total
}

/** Arquivo baixado da API (PDF, XLSX, DOCX, anexos). */
class DownloadedFile(val data: ByteArray, val fileName: String, val mimeType: String) {
    val isPDF: Boolean get() = String(data.copyOf(minOf(1024, data.size)), Charsets.ISO_8859_1).contains("%PDF-")
}

/** Corpo vazio `{}`. */
@Serializable
class EmptyBody
