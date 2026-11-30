package net.orvya.feature.financial

import java.io.File
import kotlinx.coroutines.delay
import kotlinx.serialization.json.jsonObject
import kotlinx.coroutines.runBlocking
import net.orvya.kit.ApiClient
import net.orvya.kit.ApiConfiguration
import net.orvya.kit.ApiError
import net.orvya.kit.AuthService
import net.orvya.kit.CredentialStore
import net.orvya.kit.Me
import net.orvya.kit.OrvyaJson
import net.orvya.kit.SessionCredentials
import net.orvya.kit.jsonObjectOf
import net.orvya.kit.stringValue
import net.orvya.kit.textValue
import org.junit.Assert.assertEquals
import org.junit.Assert.fail
import org.junit.Assume.assumeTrue

/**
 * Testes contra uma instância real do backend (pilha de testes local com o seed sintético), o `IT` dos testes do iOS.
 * Propriedades (passadas pelo `scripts/check.sh <módulo> it`): `orvya.it.url`, `orvya.it.password` e `orvya.it.email`.
 * Sem URL ou senha, os testes são pulados (o CI sem backend continua verde).
 */
object IT {
    val baseUrl: String get() = System.getProperty("orvya.it.url").orEmpty()
    val password: String get() = System.getProperty("orvya.it.password").orEmpty()

    /** Contas sintéticas do seed (README › Contas fictícias). */
    enum class Account(private val fixed: String?) {
        COORDINATOR(null),
        AUTONOMOUS("autonomo@silva.demo"),
        SUPERVISED("supervisionado@silva.demo"),
        COLLABORATOR("colaborador@silva.demo"),
        OTHER_OFFICE("coordenador@oliveira.demo");

        val email: String
            get() = fixed ?: System.getProperty("orvya.it.email").orEmpty().ifEmpty { "coordenador@silva.demo" }
    }

    fun requireServer() {
        assumeTrue("Sem orvya.it.url/orvya.it.password: testes de integração só rodam contra a pilha de testes.", baseUrl.isNotEmpty() && password.isNotEmpty())
    }

    /** Sessão aberta e com a identidade aplicada, como o app faz depois do login. */
    class Session(val client: ApiClient, val me: Me)

    private val sessions = mutableMapOf<Account, Session>()

    /**
     * Uma sessão por conta, guardada em `build/it-sessions` e reaproveitada entre execuções: o login do backend tem limite
     * por IP (10 a cada 5 minutos), compartilhado por todos os módulos que rodam integração nesta máquina. Um 429 no login
     * espera a janela e tenta de novo.
     */
    suspend fun login(account: Account = Account.COORDINATOR): Session {
        requireServer()
        sessions[account]?.let { return it }
        val store = FileCredentialStore(File("build/it-sessions/${account.name.lowercase()}.json"))
        val client = ApiClient(ApiConfiguration(baseUrl, userAgent = "Orvya-Android-IntegrationTests"), store)
        val auth = AuthService(client)
        val saved = if (client.hasSession) runCatching { auth.me() }.getOrNull()?.takeIf { it.user.email.equals(account.email, ignoreCase = true) } else null
        val me = saved ?: run {
            client.resetSession()
            var attempt = 0
            while (true) {
                try {
                    auth.login(account.email, password)
                    break
                } catch (e: ApiError) {
                    if (e.status != 429 || attempt >= 12) throw e
                    attempt++
                    delay(30_000L)
                }
            }
            auth.me()
        }
        client.setContextIdentity(me.contextIdentity)
        return Session(client, me).also { sessions[account] = it }
    }

    /** Cookies da sessão de teste num arquivo do diretório de build do módulo (fora do git). */
    private class FileCredentialStore(private val file: File) : CredentialStore {
        override fun load(): SessionCredentials = runCatching {
            val o = OrvyaJson.parseToJsonElement(file.readText()).jsonObject
            SessionCredentials(o["sessionToken"].stringValue, o["sessionExpiresAt"].textValue?.toLongOrNull(), o["csrfToken"].stringValue)
        }.getOrDefault(SessionCredentials.empty)

        override fun save(credentials: SessionCredentials) {
            runCatching {
                file.parentFile?.mkdirs()
                file.writeText(
                    jsonObjectOf(
                        "sessionToken" to credentials.sessionToken,
                        "sessionExpiresAt" to credentials.sessionExpiresAt,
                        "csrfToken" to credentials.csrfToken,
                    ).toString(),
                )
            }
        }

        override fun clear() {
            file.delete()
        }
    }

    fun uniqueSuffix(): String = "android-it-${System.currentTimeMillis() / 1000}-${(1000..9999).random()}"
}

/** Corre o teste de integração (pula sem a pilha de testes). */
fun integration(block: suspend () -> Unit) {
    IT.requireServer()
    runBlocking { block() }
}

/** Espera um erro da API com o status e o código informados (o `XCTAssertAPIError` do iOS). */
suspend fun assertApiError(status: Int? = null, code: String? = null, block: suspend () -> Any?) {
    try {
        block()
        fail("Era esperado um erro da API")
    } catch (e: ApiError) {
        if (status != null) assertEquals("$e ${e.code}", status, e.status)
        if (code != null) assertEquals("$e", code, e.code)
    }
}
