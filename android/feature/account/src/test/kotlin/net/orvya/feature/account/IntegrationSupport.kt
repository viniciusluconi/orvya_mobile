package net.orvya.feature.account

import net.orvya.kit.ApiClient
import net.orvya.kit.ApiConfiguration
import net.orvya.kit.ApiError
import net.orvya.kit.AuthService
import net.orvya.kit.Me
import net.orvya.kit.MemoryCredentialStore
import net.orvya.kit.SessionCredentials
import org.junit.Assert.assertEquals
import org.junit.Assert.fail
import org.junit.Assume.assumeTrue

/**
 * Testes contra uma instância real do backend (pilha isolada com o seed sintético), porte do `IntegrationSupport.swift`.
 * Propriedades do Gradle: `orvya.it.url`, `orvya.it.password` e `orvya.it.email` (sem URL, os testes são pulados).
 */
object IT {
    val baseUrl: String get() = System.getProperty("orvya.it.url").orEmpty()
    val password: String get() = System.getProperty("orvya.it.password").orEmpty()

    /** Contas sintéticas do seed (README › Contas fictícias), todas com a mesma senha de demonstração. */
    enum class Account(val email: String) {
        COORDINATOR("coordenador@silva.demo"),
        AUTONOMOUS("autonomo@silva.demo"),
        SUPERVISED("supervisionado@silva.demo"),
        COLLABORATOR("colaborador@silva.demo"),
        OTHER_OFFICE("coordenador@oliveira.demo"),
        PORTAL_CLIENT("cliente@silva.demo"),
        SUPER_ADMIN("superadmin@orvya.demo"),
    }

    fun requireServer(): String {
        assumeTrue("Sem orvya.it.url/orvya.it.password: testes de integração só rodam contra a pilha de testes.", baseUrl.isNotEmpty() && password.isNotEmpty())
        return baseUrl
    }

    fun email(account: Account): String =
        if (account == Account.COORDINATOR) System.getProperty("orvya.it.email").takeUnless { it.isNullOrEmpty() } ?: account.email else account.email

    fun client(store: MemoryCredentialStore = MemoryCredentialStore()): ApiClient =
        ApiClient(ApiConfiguration(requireServer(), "Orvya-Android-IntegrationTests"), store)

    /** Sessão aberta e com a identidade aplicada, como o app faz depois do login. */
    class Session(val client: ApiClient, val me: Me, val store: MemoryCredentialStore) {
        val credentials: SessionCredentials get() = store.load()
    }

    private val cache = java.util.concurrent.ConcurrentHashMap<Account, Session>()

    /**
     * Sessão da conta, aberta uma vez por execução e reaproveitada pelos testes: o login tem limite por IP (10 a cada 5 min)
     * e a pilha de testes é compartilhada. Testes que encerram ou alteram a sessão usam [freshLogin].
     */
    suspend fun login(account: Account = Account.COORDINATOR): Session {
        cache[account]?.let { return it }
        val s = freshLogin(account)
        cache[account] = s
        return s
    }

    /** Sessão nova, só deste teste (logout, encerrar sessão). */
    suspend fun freshLogin(account: Account): Session {
        val store = MemoryCredentialStore()
        val client = client(store)
        val auth = AuthService(client)
        withLoginRetry { auth.login(email(account), password) }
        val me = auth.me()
        client.setContextIdentity(me.contextIdentity)
        return Session(client, me, store)
    }

    /** Repete o pedido enquanto o limite de tentativas de login estiver estourado (até ~6 min, além da janela de 5 min do limite). */
    suspend fun <T> withLoginRetry(block: suspend () -> T): T {
        var attempt = 0
        while (true) {
            try {
                return block()
            } catch (e: ApiError) {
                if (e.code != "RATE_LIMITED" || attempt >= 18) throw e
                attempt += 1
                kotlinx.coroutines.delay(20_000)
            }
        }
    }

    /** Contas que podem faltar no seed desta pilha (portal, Super Admin): sem ela, o teste é pulado. */
    suspend fun loginIfSeeded(account: Account): Session = try {
        login(account)
    } catch (e: ApiError) {
        assumeTrue("Conta ${account.email} indisponível nesta pilha (${e.code}).", e.code != "INVALID_CREDENTIALS")
        throw e
    }

    fun uniqueSuffix(): String = "android-it-${System.currentTimeMillis() / 1000}-${(1000..9999).random()}"
}

/** Espera um erro da API com o status (e o código) informados. */
suspend fun assertApiError(status: Int? = null, code: String? = null, block: suspend () -> Unit) {
    try {
        block()
        fail("Era esperado um erro da API")
    } catch (e: ApiError) {
        if (status != null) assertEquals("${e.code}: ${e.userMessage}", status, e.status)
        if (code != null) assertEquals(e.userMessage, code, e.code)
    }
}

/** Status de um erro da API (ou `null` quando não houve erro). */
suspend fun apiErrorOf(block: suspend () -> Unit): ApiError? = try {
    block()
    null
} catch (e: ApiError) {
    e
}
