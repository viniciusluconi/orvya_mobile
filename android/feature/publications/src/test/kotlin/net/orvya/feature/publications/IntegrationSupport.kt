package net.orvya.feature.publications

import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import net.orvya.kit.ApiClient
import net.orvya.kit.ApiConfiguration
import net.orvya.kit.ApiError
import net.orvya.kit.AuthService
import net.orvya.kit.Me
import net.orvya.kit.MemoryCredentialStore
import org.junit.Assert.assertEquals
import org.junit.Assert.fail
import org.junit.Assume.assumeTrue

/**
 * Testes contra uma instância real do backend (pilha isolada com o seed sintético), porte do `IntegrationSupport.swift`.
 * Propriedades do Gradle: `orvya.it.url`, `orvya.it.password` e `orvya.it.email` (sem URL, os testes são pulados).
 */
internal object IT {
    val baseUrl: String get() = System.getProperty("orvya.it.url").orEmpty()
    val password: String get() = System.getProperty("orvya.it.password").orEmpty()

    /** Contas sintéticas do seed (README › Contas fictícias), todas com a mesma senha de demonstração. */
    enum class Account(val email: String) {
        COORDINATOR("coordenador@silva.demo"),
        COLLABORATOR("colaborador@silva.demo"),
        OTHER_OFFICE("coordenador@oliveira.demo"),
    }

    fun requireServer(): String {
        assumeTrue(
            "Sem orvya.it.url/orvya.it.password: testes de integração só rodam contra a pilha de testes.",
            baseUrl.isNotEmpty() && password.isNotEmpty(),
        )
        return baseUrl
    }

    /** Sessão aberta e com a identidade aplicada, como o app faz depois do login. */
    class Session(val client: ApiClient, val me: Me)

    /** Sessões abertas por conta, reaproveitadas entre os testes (o login tem limite de tentativas no servidor). */
    private val sessions = mutableMapOf<Account, Session>()

    suspend fun login(account: Account = Account.COORDINATOR): Session {
        val url = requireServer()
        sessions[account]?.let { return it }
        val email = if (account == Account.COORDINATOR) {
            System.getProperty("orvya.it.email").takeUnless { it.isNullOrEmpty() } ?: account.email
        } else {
            account.email
        }
        val client = ApiClient(ApiConfiguration(url, "Orvya-Android-IntegrationTests"), MemoryCredentialStore())
        val auth = AuthService(client)
        // A pilha de testes é compartilhada: com 429 (muitas tentativas), espera e tenta de novo.
        var attempt = 0
        while (true) {
            try {
                auth.login(email, password)
                break
            } catch (e: ApiError) {
                if (e.status != 429 || attempt >= 8) throw e
                attempt += 1
                delay(5_000L * attempt)
            }
        }
        val me = auth.me()
        client.setContextIdentity(me.contextIdentity)
        return Session(client, me).also { sessions[account] = it }
    }

    fun uniqueSuffix(): String = "android-it-${System.currentTimeMillis() / 1000}-${(1000..9999).random()}"
}

/** Limpeza no fim de cada teste, na ordem inversa (o `addTeardownBlock` do XCTest). */
internal class Teardown {
    private val blocks = mutableListOf<suspend () -> Unit>()

    fun add(block: suspend () -> Unit) { blocks += block }

    fun run() = runBlocking {
        blocks.asReversed().forEach { runCatching { it() } }
        blocks.clear()
    }
}

/** Espera um erro da API com o status (e o código) informados; devolve o erro para outras conferências. */
internal suspend fun assertApiError(status: Int? = null, code: String? = null, block: suspend () -> Unit): ApiError {
    try {
        block()
    } catch (e: ApiError) {
        if (status != null) assertEquals("$e ${e.code} ${e.userMessage}", status, e.status)
        if (code != null) assertEquals("$e ${e.userMessage}", code, e.code)
        return e
    }
    fail("Era esperado um erro da API")
    throw IllegalStateException()
}
