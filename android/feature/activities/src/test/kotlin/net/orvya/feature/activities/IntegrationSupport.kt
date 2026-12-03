package net.orvya.feature.activities

import java.time.Instant
import java.time.LocalDate
import kotlinx.coroutines.runBlocking
import net.orvya.feature.activities.data.ActivitiesService
import net.orvya.feature.activities.data.ActivityInput
import net.orvya.feature.activities.data.ActivityTaskList
import net.orvya.feature.activities.data.ActivityTitleCatalogItem
import net.orvya.kit.ActivityType
import net.orvya.kit.ApiClient
import net.orvya.kit.ApiConfiguration
import net.orvya.kit.ApiError
import net.orvya.kit.AuthService
import net.orvya.kit.Me
import net.orvya.kit.MemoryCredentialStore
import net.orvya.kit.SaoPaulo
import net.orvya.kit.todayIn
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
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
    }

    fun requireServer(): String {
        assumeTrue("Sem orvya.it.url/orvya.it.password: testes de integração só rodam contra a pilha de testes.", baseUrl.isNotEmpty() && password.isNotEmpty())
        return baseUrl
    }

    /** Sessão aberta e com a identidade aplicada, como o app faz depois do login. */
    class Session(val client: ApiClient, val me: Me)

    private val sessions = mutableMapOf<Account, Session>()

    /**
     * Uma sessão por conta durante a execução: o login tem limite por IP (10 a cada 5 minutos, compartilhado com as outras
     * suítes da máquina). Com 429, espera e tenta de novo.
     */
    suspend fun login(account: Account = Account.COORDINATOR): Session {
        val url = requireServer()
        sessions[account]?.let { return it }
        val email = if (account == Account.COORDINATOR) System.getProperty("orvya.it.email").takeUnless { it.isNullOrEmpty() } ?: account.email else account.email
        var attempt = 0
        while (true) {
            try {
                val client = ApiClient(ApiConfiguration(url, "Orvya-Android-IntegrationTests"), MemoryCredentialStore())
                val auth = AuthService(client)
                auth.login(email, password)
                val me = auth.me()
                client.setContextIdentity(me.contextIdentity)
                return Session(client, me).also { sessions[account] = it }
            } catch (e: ApiError) {
                if (e.status != 429 || attempt >= 12) throw e
                attempt += 1
                kotlinx.coroutines.delay(30_000)
            }
        }
    }

    fun uniqueSuffix(): String = "android-it-${System.currentTimeMillis() / 1000}-${(1000..9999).random()}"
}

/** Limpeza no fim de cada teste, na ordem inversa (o `addTeardownBlock` do XCTest). */
class Teardown {
    private val blocks = mutableListOf<suspend () -> Unit>()

    fun add(block: suspend () -> Unit) { blocks += block }

    fun run() = runBlocking {
        blocks.asReversed().forEach { runCatching { it() } }
        blocks.clear()
    }
}

/** Espera um erro da API com o status (e o código) informados. */
suspend fun assertApiError(status: Int? = null, code: String? = null, block: suspend () -> Unit) {
    try {
        block()
        fail("Era esperado um erro da API")
    } catch (e: ApiError) {
        if (status != null) assertEquals(e.toString() + " " + e.userMessage, status, e.status)
        if (code != null) assertEquals(e.userMessage, code, e.code)
    }
}

/** Apoio dos fluxos de atividades: cada teste cria e apaga os próprios dados. */
object ActivityIT {
    val today: LocalDate get() = todayIn(SaoPaulo)

    /** Instante `hour:minute` de um dia no fuso de São Paulo. */
    fun instant(day: LocalDate, hour: Int, minute: Int = 0): Instant = day.atTime(hour, minute).atZone(SaoPaulo).toInstant()

    /** Item de título próprio do teste (o servidor exige um título da tabela do tipo). Quem chama apaga no fim. */
    suspend fun titleItem(svc: ActivitiesService, type: ActivityType, suffix: String): ActivityTitleCatalogItem =
        svc.createTitleItem(type, "${type.label} $suffix", "Observação padrão $suffix")

    suspend fun defaultList(svc: ActivitiesService): ActivityTaskList {
        val lists = svc.taskLists()
        val list = lists.firstOrNull { it.isDefault } ?: lists.firstOrNull()
        assertNotNull("a lista padrão é criada se faltar", list)
        return list!!
    }

    fun taskInput(item: ActivityTitleCatalogItem, list: ActivityTaskList, responsibleId: String, due: LocalDate? = today) = ActivityInput(
        type = ActivityType.TASK,
        title = item.name,
        titleItemId = item.id,
        taskListId = list.id,
        responsibleId = responsibleId,
        dueDate = due,
        description = "Criada pelos testes de integração do Android.",
    )
}
