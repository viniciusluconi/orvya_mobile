package net.orvya.kit

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement

/** Erro de campo do envelope da API (`details.fieldErrors`). */
@Serializable
data class FieldError(val path: String = "", val message: String = "")

/** Erros do app, a partir do envelope único da API (`{ "error": { code, message, details, requestId } }`). */
sealed class ApiError(message: String) : Exception(message) {
    /** Resposta de erro do servidor com o envelope da API (ou o 413 do nginx, sem envelope). */
    class Server(
        val httpStatus: Int,
        val errorCode: String,
        val serverMessage: String,
        val fieldErrors: List<FieldError> = emptyList(),
        val requestId: String? = null,
    ) : ApiError(serverMessage)

    /** Sem conexão ou falha de transporte (DNS, TLS, tempo esgotado). */
    class Network(val detail: String) : ApiError(detail)

    /** Resposta inesperada (JSON que não decodifica). */
    class Decoding(val detail: String) : ApiError(detail)

    /** Operação cancelada (troca de conta ou de escritório no meio do pedido). */
    class Cancelled : ApiError("Operação cancelada.")

    val status: Int? get() = (this as? Server)?.httpStatus
    val code: String? get() = (this as? Server)?.errorCode

    /** Mensagem amigável, como `errorMessage` do app web. */
    val userMessage: String
        get() = when (this) {
            is Server -> if (code == "HTTP_ERROR" && status in 502..504) UNAVAILABLE_MESSAGE
            else serverMessage.ifEmpty { GENERIC_MESSAGE }
            is Network -> NETWORK_MESSAGE
            is Decoding -> GENERIC_MESSAGE
            is Cancelled -> "Operação cancelada."
        }

    /** Erros de campo por caminho (`path` do Zod/PHP, ex. `email` ou `parties.0.name`). */
    val fieldMessages: Map<String, String>
        get() {
            val s = this as? Server ?: return emptyMap()
            val out = LinkedHashMap<String, String>()
            s.fieldErrors.forEach { if (it.path !in out) out[it.path] = it.message }
            return out
        }

    val isUnauthenticated: Boolean get() = code == "UNAUTHENTICATED" || (status == 401 && code != "INVALID_CREDENTIALS")
    val isForbidden: Boolean get() = status == 403 && code != "CSRF_INVALID"
    val isNotFound: Boolean get() = status == 404
    val isNetwork: Boolean get() = this is Network
    val isReadOnly: Boolean get() = code == "TENANT_READ_ONLY" || code == "IMPERSONATION_READ_ONLY"
    val isPlanLimit: Boolean get() = code == "PLAN_LIMIT_REACHED" || code == "FEATURE_DISABLED"

    override val message: String get() = userMessage

    companion object {
        const val GENERIC_MESSAGE = "Não foi possível concluir a operação. Tente novamente."
        const val NETWORK_MESSAGE = "Sem conexão com o servidor. Verifique sua internet e tente novamente."
        const val UNAVAILABLE_MESSAGE = "O servidor está indisponível no momento. Tente novamente em instantes."
        const val VALIDATION_MESSAGE = "Revise os campos indicados"
        const val UPLOAD_TOO_LARGE_MESSAGE =
            "O envio ultrapassa o limite de 29 MB. Envie menos arquivos por vez ou reduza o tamanho deles."
    }
}

/** Mensagem amigável de qualquer erro (o `errorDescription` do iOS). */
val Throwable.userMessage: String
    get() = (this as? ApiError)?.userMessage ?: ApiError.GENERIC_MESSAGE

@Serializable
internal data class ErrorEnvelope(val error: Body? = null) {
    @Serializable
    data class Body(
        val code: String? = null,
        val message: String? = null,
        val details: Details? = null,
        val requestId: String? = null,
    )

    @Serializable
    data class Details(val fieldErrors: List<FieldError>? = null, val errors: JsonElement? = null)
}
