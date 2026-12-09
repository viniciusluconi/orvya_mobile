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
    val offer: SignupOffer? = null,
)

/** Oferta do cadastro: teste grátis, dias e se pede cartão (a linha abaixo do título e o texto do botão final). */
@Serializable
data class SignupOffer(val trialEnabled: Boolean = false, val trialDays: Int = 0, val cardRequiredForTrial: Boolean = false)

/** Cadastro aguardando o código enviado por e-mail (`POST /auth/signup` e `/auth/signup/resend`). */
@Serializable
data class PendingSignup(
    val token: String,
    val email: String,
    val phone: String? = null,
    val expiresAt: Instant? = null,
    val resendAt: Instant? = null,
)

/** Dados do cadastro por e-mail, nas etapas do web (`SignupPage`): nome, e-mail, carteira, celular (opcional), origem e senha. */
data class SignupDraft(
    val name: String = "",
    val email: String = "",
    val processVolume: String? = null,
    val phone: String = "",
    val source: String? = null,
    val otherSource: String = "",
    val password: String = "",
)

/** Regras e opções do cadastro, iguais às do web (`@orvya/shared`, schemas/auth.ts) e às do backend. */
object Signup {
    /** DDDs em uso no Brasil seguidos do nono dígito (`MOBILE_PHONE_PATTERN`, App\Core\Support\Phone). */
    private val MOBILE = Regex("^(1[1-9]|2[12478]|3[1-578]|4[1-9]|5[1345]|6[1-9]|7[134579]|8[1-9]|9[1-9])9\\d{8}$")
    private val EMAIL = Regex("^[^\\s@]+@[^\\s@]+\\.[^\\s@]{2,}$")

    /** Tamanho da carteira de processos (`SIGNUP_PROCESS_VOLUME_LABELS`). */
    val volumes = listOf(
        "UP_TO_50" to "Até 50 processos",
        "FROM_51_TO_150" to "De 51 a 150 processos",
        "FROM_151_TO_400" to "De 151 a 400 processos",
        "FROM_401_TO_1500" to "De 401 a 1.500 processos",
        "OVER_1500" to "Mais de 1.500 processos",
        "ADVISORY" to "Só faço consultoria, sem processos",
        "STUDENT" to "Ainda estou na faculdade de Direito",
        "OUTSIDE_LAW" to "Não trabalho com Direito",
    )

    /** "Como conheceu o Orvya?" (`SIGNUP_SOURCE_LABELS`), opcional. */
    val sources = listOf(
        "GOOGLE" to "Pesquisa no Google",
        "INSTAGRAM" to "Instagram",
        "FACEBOOK" to "Facebook",
        "YOUTUBE" to "YouTube",
        "LINKEDIN" to "LinkedIn",
        "REFERRAL" to "Indicação de amigos ou colegas",
        "WHATSAPP" to "WhatsApp",
        "ADS" to "Anúncios na internet",
        "EVENTS" to "Eventos jurídicos",
        "OTHER" to "Outros",
    )

    /** Dígitos digitados ou colados, sem o DDI +55 nem o zero de operadora (`mobilePhoneDigits`). */
    fun phoneDigits(value: String): String {
        val d = value.filter(Char::isDigit).trimStart('0')
        return if (d.length > 11 && d.startsWith("55")) d.drop(2) else d
    }

    fun nameProblem(name: String): String? = when {
        name.isBlank() -> "Conte pra gente o seu nome."
        name.trim().length < 2 -> "Escreva o nome completo."
        else -> null
    }

    fun emailProblem(email: String): String? = when {
        email.isBlank() -> "Informe o e-mail que você vai usar."
        !EMAIL.matches(email.trim()) -> "Confira o e-mail digitado."
        else -> null
    }

    /** Celular opcional no cadastro (12/2026): vazio não é problema; preenchido, vale o formato com DDD e nono dígito. */
    fun phoneProblem(phone: String): String? = when {
        phoneDigits(phone).isEmpty() -> null
        !MOBILE.matches(phoneDigits(phone)) -> "Informe um celular válido com DDD, como (45) 99999-9999."
        else -> null
    }

    fun otherProblem(draft: SignupDraft): String? =
        if (draft.source == "OTHER" && draft.otherSource.trim().length < 2) "Conte como conheceu o Orvya." else null

    fun passwordProblem(password: String): String? =
        if (password.codePointCount(0, password.length) < 6) "Use pelo menos 6 caracteres." else null

    /** Recusa do e-mail de uma conta que já existe (AuthService::SIGNUP_EXISTS). */
    fun isExistingAccount(message: String?): Boolean = message?.startsWith("Este e-mail já possui cadastro") == true

    /** Linha abaixo do título da primeira etapa; sem teste grátis, nada de "grátis" nem "sem cartão". */
    fun offerLine(offer: SignupOffer?): String = when {
        offer?.trialEnabled != true -> "Crie sua conta e escolha o plano quando quiser."
        offer.cardRequiredForTrial -> "São ${offer.trialDays} dias grátis para conhecer tudo."
        else -> "São ${offer.trialDays} dias grátis para conhecer tudo, sem informar cartão de crédito."
    }

    /**
     * Corpo de `POST /auth/signup` (a origem "Como conheceu" só vai respondida). Sem celular, a chave `phone` não vai: o
     * servidor aceita a ausência, mas recusa `phone` vazio ou nulo (422).
     */
    fun body(d: SignupDraft): Map<String, Any?> = buildMap {
        put("name", d.name.trim())
        put("email", d.email.trim().lowercase())
        val digits = phoneDigits(d.phone)
        if (digits.isNotEmpty()) put("phone", digits)
        put("password", d.password)
        d.source?.let { put("attribution", mapOf("sources" to listOf(it), "other" to if (it == "OTHER") d.otherSource.trim() else "")) }
        d.processVolume?.let { put("processVolume", it) }
    }
}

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

    /** Cadastro de escritório por e-mail: devolve o desafio do código enviado por e-mail (o escritório nasce na confirmação). */
    suspend fun signup(draft: SignupDraft): PendingSignup =
        client.send(Endpoint.post("/auth/signup", toJsonElement(Signup.body(draft)) as kotlinx.serialization.json.JsonObject))

    /** Confirma o código de seis dígitos: cria o escritório e abre a sessão (o cookie vem na resposta). */
    suspend fun verifySignup(token: String, code: String): LoginResult =
        client.send(Endpoint.post("/auth/signup/verify", jsonObjectOf("token" to token, "code" to code)))

    /** Reenvia o código; com `email`, corrige o endereço no mesmo cadastro. */
    suspend fun resendSignup(token: String, email: String? = null): PendingSignup =
        client.send(Endpoint.post("/auth/signup/resend", jsonObjectOf("token" to token, "email" to email?.trim()?.lowercase())))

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
