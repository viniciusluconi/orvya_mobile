@file:UseSerializers(InstantSerializer::class, LocalDateSerializer::class)

package net.orvya.kit

import java.time.Instant
import kotlinx.serialization.Serializable
import kotlinx.serialization.UseSerializers

@Serializable
data class LoginResult(
    /** Destino que a web abriria: `/app/workspace`, `/portal` ou `/superadmin`. */
    val redirectTo: String? = null,
)

@Serializable
data class ResetChallenge(val token: String, val expiresAt: Instant? = null, val resendAt: Instant? = null)

@Serializable
data class InviteInfo(
    val email: String = "",
    val name: String? = null,
    val tenantName: String = "",
    val hasPassword: Boolean = false,
    val requiresGoogle: Boolean = false,
    val portal: Boolean = false,
)

@Serializable
data class SessionInfo(
    val id: String,
    val ip: String? = null,
    val userAgent: String? = null,
    val createdAt: Instant? = null,
    val lastSeenAt: Instant? = null,
    val current: Boolean = false,
)

/** Configurações públicas exibidas na entrada (`GET /public/settings`). */
@Serializable
data class PublicSettings(
    val googleLoginEnabled: Boolean = false,
    val signupEnabled: Boolean = false,
)

/** Autenticação e sessão (`backend/app/Modules/Auth`). */
class AuthService(val client: ApiClient) {
    suspend fun me(): Me = client.send(Endpoint.get("/auth/me"))

    suspend fun login(email: String, password: String, remember: Boolean = true): LoginResult =
        client.send(Endpoint.post("/auth/login", jsonObjectOf("email" to email.trim(), "password" to password, "remember" to remember)))

    /** Encerra a sessão no servidor (revoga e remove os aparelhos de push dela) e limpa o aparelho. */
    suspend fun logout() {
        runCatching { client.execute(Endpoint.post("/auth/logout")) }
        client.resetSession()
    }

    suspend fun forgotPassword(email: String): ResetChallenge =
        client.send(Endpoint.post("/auth/forgot-password", jsonObjectOf("email" to email.trim())))

    suspend fun resetPassword(token: String, code: String, password: String) =
        client.execute(Endpoint.post("/auth/reset-password/code", jsonObjectOf("token" to token, "code" to code, "password" to password)))

    /** Redefinição pelo link do e-mail (token longo). */
    suspend fun resetPassword(linkToken: String, password: String) =
        client.execute(Endpoint.post("/auth/reset-password", jsonObjectOf("token" to linkToken, "password" to password)))

    /**
     * Entrar com o Google no Android: troca o código de uso único do retorno da Custom Tab (`orvya://auth/google?code=`)
     * pela sessão, com o verificador PKCE do app (`POST /auth/google/app/exchange`).
     */
    suspend fun googleAppExchange(code: String, verifier: String): LoginResult =
        client.send(Endpoint.post("/auth/google/app/exchange", jsonObjectOf("code" to code, "verifier" to verifier)))

    /** Endereço que abre o Google na Custom Tab (`GET /auth/google/start?app=android&challenge=`). */
    fun googleStartUrl(challenge: String): String =
        client.configuration.apiBase.newBuilder().addPathSegments("auth/google/start")
            .addQueryParameter("purpose", "LOGIN")
            .addQueryParameter("app", "android")
            .addQueryParameter("challenge", challenge)
            .build().toString()

    suspend fun publicSettings(): PublicSettings = client.send(Endpoint.get("/public/settings"))

    suspend fun inviteInfo(token: String): InviteInfo = client.send(Endpoint.get("/auth/invite/$token"))

    suspend fun acceptInvite(token: String, name: String, password: String): LoginResult =
        client.send(Endpoint.post("/auth/accept-invite", jsonObjectOf("token" to token, "name" to name, "password" to password)))

    suspend fun changePassword(current: String, new: String, confirm: String) =
        client.execute(Endpoint.put("/auth/password", jsonObjectOf("currentPassword" to current, "newPassword" to new, "confirm" to confirm)))

    suspend fun updatePhone(phone: String) = client.execute(Endpoint.put("/auth/phone", jsonObjectOf("phone" to phone)))

    suspend fun switchTenant(tenantId: String) =
        client.execute(Endpoint.post("/auth/switch-tenant", jsonObjectOf("tenantId" to tenantId)))

    suspend fun sessions(): List<SessionInfo> = client.send(Endpoint.get("/auth/sessions"))

    suspend fun revokeSession(id: String) = client.execute(Endpoint.delete("/auth/sessions/$id"))
}
