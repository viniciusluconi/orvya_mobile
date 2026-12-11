package net.orvya.feature.captain

import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import net.orvya.kit.ApiClient
import net.orvya.kit.ApiConfiguration
import net.orvya.kit.CaptainDecision
import net.orvya.kit.CaptainService
import net.orvya.kit.MemoryCredentialStore
import net.orvya.kit.SessionCredentials
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

/** A conversa monta a resposta pelos eventos no mesmo índice do servidor e retoma a mesma mensagem ao confirmar. */
class CaptainChatModelTest {
    private lateinit var server: MockWebServer
    private val routes = mutableMapOf<String, (RecordedRequest) -> MockResponse>()

    @Before
    fun setUp() {
        server = MockWebServer()
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                val path = request.requestUrl!!.encodedPath.removePrefix("/api/v1")
                return routes["${request.method} $path"]?.invoke(request) ?: MockResponse().setResponseCode(404)
            }
        }
        server.start()
    }

    @After
    fun tearDown() = server.shutdown()

    private fun service() = CaptainService(
        ApiClient(ApiConfiguration(server.url("/").toString()), MemoryCredentialStore(SessionCredentials(sessionToken = "s", csrfToken = "t"))),
    )

    private fun sse(vararg events: Pair<String, String>) = MockResponse().setBody(events.joinToString("") { (e, d) -> "event: $e\ndata: $d\n\n" })

    @Test
    fun streamsApprovalAndResumesTheSameMessage() = runBlocking {
        routes["POST /captain/chat/messages"] = {
            sse(
                "start" to """{"chat":{"id":"c1","title":"Prazo"},"message":{"id":"u1","role":"USER","content":"Mude o prazo"}}""",
                "text" to """{"text":"Vou mudar. "}""",
                "tool" to """{"index":1,"name":"editar_atividade","label":"Editando a atividade"}""",
                "approval" to """{"index":1,"summary":"Aguardando a sua confirmação","approval":{"state":"requested","title":"Editar prazo","callId":"call_1","runId":"r1","changes":[{"label":"Data","before":"10/12","after":"15/12"}]}}""",
                "done" to """{"message":{"id":"a1","role":"ASSISTANT","content":"Vou mudar.","parts":[{"type":"text","text":"Vou mudar. "},{"type":"tool","name":"editar_atividade","label":"Editando a atividade","summary":"Aguardando a sua confirmação","approval":{"state":"requested","title":"Editar prazo","callId":"call_1","runId":"r1"}}],"status":"OK"},"chat":{"id":"c1","title":"Prazo"}}""",
            )
        }
        routes["POST /captain/chat/messages/a1/decide"] = {
            sse(
                "approval" to """{"index":1,"summary":"Feito","approval":{"state":"done","title":"Editar prazo","result":{"href":"/app/workspace?activity=x"}}}""",
                "text" to """{"text":"Pronto."}""",
                "done" to """{"message":{"id":"a1","role":"ASSISTANT","content":"Vou mudar.\n\nPronto.","parts":[{"type":"text","text":"Vou mudar. "},{"type":"tool","approval":{"state":"done","title":"Editar prazo"}},{"type":"text","text":"Pronto."}],"status":"OK"}}""",
            )
        }
        val model = CaptainChatModel(service(), this, null)
        assertTrue(model.send("Mude o prazo", null, emptyList()))
        assertFalse("uma resposta por vez", model.send("outra", null, emptyList()))
        withTimeout(5000) { while (model.streaming) kotlinx.coroutines.delay(10) }
        assertEquals("c1", model.chatId)
        assertEquals(listOf("u1", "a1"), model.messages.map { it.id })
        val pending = model.messages[1].parts[1].approval!!
        assertTrue(pending.pending)
        assertNull(model.live)

        assertTrue(model.decide(model.messages[1], listOf(CaptainDecision("call_1", true))))
        withTimeout(5000) { while (model.streaming) kotlinx.coroutines.delay(10) }
        assertEquals("a resposta retomada fica no mesmo lugar", listOf("u1", "a1"), model.messages.map { it.id })
        assertEquals("done", model.messages[1].parts[1].approval?.state)
        assertNull(model.error)
    }

    @Test
    fun deepGoesInTheBodyAndTheAutomaticTitleArrivesAfterDone() = runBlocking {
        val bodies = mutableListOf<String>()
        routes["POST /captain/chat/messages"] = { req ->
            bodies += req.body.readUtf8()
            val n = bodies.size
            sse(
                "start" to """{"chat":{"id":"c9","title":"Nova conversa"},"message":{"id":"u$n","role":"USER","content":"Pergunta $n"}}""",
                "text" to """{"text":"Resposta $n."}""",
                "done" to """{"message":{"id":"a$n","role":"ASSISTANT","content":"Resposta $n.","status":"OK"},"chat":{"id":"c9","title":"Nova conversa"}}""",
                // O título automático (web 2.6.0) vem depois do `done`, com a conexão ainda aberta.
                "chat" to """{"chat":{"id":"c9","title":"Análise do processo Silva"}}""",
            )
        }
        val model = CaptainChatModel(service(), this, null)
        assertTrue(model.send("Pergunta 1", null, emptyList(), deep = true))
        assertTrue("a resposta está chegando", model.streaming)
        withTimeout(5000) { while (model.streaming) kotlinx.coroutines.delay(10) }
        assertEquals("c9", model.chatId)
        assertEquals("o título que o Captain deu", "Análise do processo Silva", model.chat?.title)
        assertEquals(1, model.finished)
        assertTrue(bodies[0], bodies[0].contains("\"deep\":true"))

        assertTrue(model.send("Pergunta 2", null, emptyList()))
        withTimeout(5000) { while (model.streaming) kotlinx.coroutines.delay(10) }
        assertFalse("Análise profunda só quando ligada: ${bodies[1]}", bodies[1].contains("deep"))
        assertTrue(bodies[1].contains("\"chatId\":\"c9\""))
        assertEquals(listOf("u1", "a1", "u2", "a2"), model.messages.map { it.id })
        assertEquals(2, model.finished)
    }

    @Test
    fun refusedBeforeAnswerReturnsTheDraft() = runBlocking {
        routes["POST /captain/chat/messages"] = {
            MockResponse().setResponseCode(422).setBody("""{"error":{"code":"PLAN_LIMIT_REACHED","message":"O escritório chegou ao teto de 50 respostas do Captain neste mês."}}""")
        }
        val model = CaptainChatModel(service(), this, null)
        model.send("Oi", null, emptyList())
        withTimeout(5000) { while (model.streaming) kotlinx.coroutines.delay(10) }
        assertTrue(model.messages.isEmpty())
        assertEquals("Oi", model.restoreDraft)
        assertTrue(model.error!!.contains("teto de 50"))
        assertFalse("o envio volta a ficar livre", model.streaming)
    }
}
