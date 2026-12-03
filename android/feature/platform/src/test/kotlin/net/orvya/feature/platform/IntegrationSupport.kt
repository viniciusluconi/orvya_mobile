package net.orvya.feature.platform

import kotlin.random.Random
import kotlinx.coroutines.delay
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import net.orvya.kit.ApiClient
import net.orvya.kit.ApiConfiguration
import net.orvya.kit.ApiError
import net.orvya.kit.AuthService
import net.orvya.kit.MemoryCredentialStore
import net.orvya.kit.Me
import org.junit.Assert.assertEquals
import org.junit.Assert.fail
import org.junit.Assume.assumeTrue

/**
 * Testes contra uma instância real do backend (pilha de testes com o seed sintético), porte do `IntegrationSupport.swift`.
 * Propriedades `orvya.it.url`, `orvya.it.password` e `orvya.it.email`; sem elas, valem as variáveis `ORVYA_IT_BASE_URL`,
 * `ORVYA_IT_PASSWORD` e `ORVYA_IT_EMAIL` (as que o `scripts/check.sh <módulo> it` exporta). Sem URL, os testes são pulados.
 */
object IT {
    private fun setting(property: String, env: String): String =
        System.getProperty(property)?.takeIf { it.isNotBlank() } ?: System.getenv(env)?.takeIf { it.isNotBlank() } ?: ""

    val url: String get() = setting("orvya.it.url", "ORVYA_IT_BASE_URL")
    val password: String get() = setting("orvya.it.password", "ORVYA_IT_PASSWORD")
    val officeEmail: String get() = setting("orvya.it.email", "ORVYA_IT_EMAIL").ifEmpty { "coordenador@silva.demo" }

    /** Contas sintéticas do seed (`DemoSeeder` e `DevelopmentSeeder`). */
    object Account {
        val coordinator: String get() = officeEmail
        const val AUTONOMOUS = "autonomo@silva.demo"
        const val COLLABORATOR = "colaborador@silva.demo"
        const val OTHER_OFFICE = "coordenador@oliveira.demo"
        const val PORTAL_CLIENT = "cliente@silva.demo"
    }

    fun requireServer(): String {
        assumeTrue("Sem orvya.it.url/orvya.it.password: testes de integração só rodam contra a pilha de testes.", url.isNotEmpty() && password.isNotEmpty())
        return url
    }

    /** Sessão aberta e com a identidade aplicada, como o app faz depois do login. */
    class Session(val client: ApiClient, val me: Me)

    private val sessions = mutableMapOf<String, Session>()
    private val loginLock = Mutex()

    /**
     * Uma sessão por conta em todo o processo de testes: o login tem limite por IP (10 a cada 5 minutos) e a pilha é
     * compartilhada com os testes dos outros módulos. No 429, espera a janela e tenta de novo (até ~6 minutos).
     */
    suspend fun login(email: String): Session = loginLock.withLock {
        sessions[email]?.let { return@withLock it }
        val client = ApiClient(ApiConfiguration(requireServer(), userAgent = "Orvya-Android-IntegrationTests"), MemoryCredentialStore())
        val auth = AuthService(client)
        var attempt = 0
        while (true) {
            try {
                auth.login(email, password)
                break
            } catch (e: ApiError) {
                if (e.code != "RATE_LIMITED" || attempt >= 24) throw e
                attempt++
                delay(15_000)
            }
        }
        val me = auth.me()
        client.setContextIdentity(me.contextIdentity)
        Session(client, me).also { sessions[email] = it }
    }

    fun uniqueSuffix(): String = "android-it-${System.currentTimeMillis() / 1000}-${Random.nextInt(1000, 9999)}"
}

/** Confere que a chamada falha com o erro da API esperado (status e código). */
suspend fun assertApiError(status: Int? = null, code: String? = null, block: suspend () -> Any?) {
    try {
        block()
        fail("Era esperado um erro da API")
    } catch (e: ApiError) {
        if (status != null) assertEquals("$e (${e.code}: ${e.userMessage})", status, e.status)
        if (code != null) assertEquals("$e (${e.userMessage})", code, e.code)
    }
}
