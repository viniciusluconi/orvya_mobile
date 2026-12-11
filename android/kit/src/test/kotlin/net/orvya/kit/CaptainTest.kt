package net.orvya.kit

import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.runBlocking
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Before
import org.junit.Test

/** Captain: formatos de `OfficeChat`, `OfficeTasks` e `OfficeAccountService`, o leitor de eventos (SSE) e o envio pelo chat. */
class CaptainTest {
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

    private fun client() = ApiClient(
        ApiConfiguration(server.url("/").toString()),
        MemoryCredentialStore(SessionCredentials(sessionToken = "sid", csrfToken = "tok")),
    )

    private inline fun <reified T> decode(s: String): T = OrvyaJson.decodeFromString(s)

    @Test
    fun statusAndConfig() {
        val off = decode<CaptainStatus>("""{"available":false}""")
        assertFalse(off.usable)
        val s = decode<CaptainStatus>("""{"available":true,"ready":true,"canUse":true,"features":{"publications":true,"triage":false,"copilot":true},"reason":null}""")
        assertTrue(s.usable)
        assertTrue(s.canRun("publications"))
        assertTrue("ausente conta como ligada", s.feature("matters"))
        assertFalse(s.feature("triage"))
        val admins = decode<CaptainStatus>("""{"available":true,"ready":true,"canUse":false,"features":{},"reason":"Só os administradores do escritório usam o Captain."}""")
        assertFalse(admins.usable)
        assertFalse("sem créditos no status: some como antes", admins.visible)
        assertNull(admins.credits)

        val c = decode<CaptainChatConfig>(
            """{"status":{"available":true,"ready":true,"canUse":true,"features":{}},"skills":[{"id":"resumo","label":"Resumir processo","group":"Processos e agenda","description":"Situação atual.","mention":"matter","placeholder":"Cite o processo com @"},{"id":"agenda","label":"Minha semana","group":"Processos e agenda","description":"","mention":null,"placeholder":""}],"mentionTypes":["matter","contact"]}""",
        )
        assertEquals(listOf("resumo", "agenda"), c.skills.map { it.id })
        assertEquals("matter", c.skills[0].mention)
        assertNull(c.skills[1].mention)
        assertEquals(listOf("matter", "contact"), c.mentionTypes)
    }

    @Test
    fun creditsInStatusAndAccount() {
        val low = decode<CaptainStatus>(
            """{"available":true,"ready":true,"canUse":true,"features":{},"credits":{"total":500,"used":412.5,"left":87.5,"low":true,"blocked":false},"reason":null}""",
        )
        assertTrue(low.visible && low.usable && low.canRun("copilot"))
        val c = low.credits!!
        assertEquals(500.0, c.total, 0.0)
        assertEquals(87.5, c.left, 0.0)
        assertTrue(c.low)
        assertFalse(low.blocked)
        assertEquals(0.825f, c.usedFraction, 0.0001f)
        assertEquals(
            "Restam 87,5 dos 500 créditos do Captain neste mês. Quando acabarem, ele volta a responder no dia 1º.",
            CaptainCreditsFormat.lowWarning(c),
        )
        assertEquals("412,5 de 500 créditos usados neste mês", CaptainCreditsFormat.usage(c))

        // Sem créditos: canUse vem falso, mas o Captain continua à vista (com o aviso e o campo travado).
        val blocked = decode<CaptainStatus>(
            """{"available":true,"ready":true,"canUse":false,"features":{},"credits":{"total":500,"used":500.004,"left":0,"low":true,"blocked":true},"reason":"Os créditos do Captain deste mês acabaram. Eles voltam no dia 1º do próximo mês."}""",
        )
        assertTrue(blocked.visible)
        assertTrue(blocked.blocked)
        assertFalse(blocked.usable)
        assertFalse(blocked.canRun("copilot"))
        assertEquals(1f, blocked.credits!!.usedFraction, 0f)
        assertFalse(decode<CaptainStatus>("""{"available":false,"credits":{"blocked":true}}""").visible)

        // Números como texto (servidor que manda decimal entre aspas) também entram.
        assertEquals(12.25, decode<CaptainCredits>("""{"total":"20","used":"12.25","left":7.75}""").used, 0.0)

        // `captain/account` novo (créditos) e o antigo (respostas): os dois decodificam.
        val account = decode<CaptainAccountView>(
            """{"available":true,"ready":true,"features":{},"members":"ALL","monthlyCreditLimit":300,"usage":{"month":"2026-12","actions":38,"planCredits":500,"total":300,"used":120.5,"left":179.5,"low":false,"blocked":false}}""",
        )
        assertEquals(300.0, account.monthlyCreditLimit!!, 0.0)
        assertEquals(500.0, account.usage!!.planCredits, 0.0)
        assertEquals(179.5, account.usage!!.credits.left, 0.0)
        val old = decode<CaptainAccountView>("""{"available":true,"monthlyActionLimit":null,"usage":{"month":"2026-11","actions":38,"includedActions":100,"extraActions":0}}""")
        assertEquals(38, old.usage!!.actions)
        assertNull(old.monthlyCreditLimit)
        assertEquals(0.0, old.usage!!.total, 0.0)
    }

    @Test
    fun creditsFormat() {
        assertEquals("12", CaptainCreditsFormat.number(12.0))
        assertEquals("3,5", CaptainCreditsFormat.number(3.5))
        assertEquals("3,5", CaptainCreditsFormat.number(3.59))
        assertEquals("0,3", CaptainCreditsFormat.number(0.1 + 0.2))
        assertEquals("2,3", CaptainCreditsFormat.number(2.3))
        assertEquals("0", CaptainCreditsFormat.number(0.04))
        assertEquals("1.250", CaptainCreditsFormat.number(1250.0))
        assertEquals("1 crédito", CaptainCreditsFormat.credits(1.0))
        assertEquals("1 crédito", CaptainCreditsFormat.credits(1.04))
        assertEquals("1,5 créditos", CaptainCreditsFormat.credits(1.5))
        assertEquals("0 créditos", CaptainCreditsFormat.credits(0.0))
        assertEquals("87,5 créditos", CaptainCreditsFormat.credits(87.5))
    }

    @Test
    fun chatWithPartsApprovalsAndProposals() {
        val d = decode<CaptainChatDetail>(
            """
            {"chat":{"id":"c1","title":"Prazos da semana","pinned":true,"lastMessageAt":"2026-12-10T12:00:00+00:00","createdAt":"2026-12-10T11:00:00+00:00"},
             "messages":[
              {"id":"m1","role":"USER","content":"Crie o prazo","parts":[{"type":"attachment","name":"ata.pdf","mime":"application/pdf","size":1200}],"mentions":[{"type":"matter","id":"mt1","label":"Silva x Souza"}],"skill":"prazo","proposals":[],"status":null,"error":null,"createdAt":"2026-12-10T11:00:00+00:00"},
              {"id":"m2","role":"ASSISTANT","content":"Pronto.","parts":[
                 {"type":"tool","name":"ver_processo","label":"Lendo o processo","summary":"Cadastro, andamentos e atividades"},
                 {"type":"tool","name":"editar_atividade","label":"Editando a atividade","summary":"Aguardando a sua confirmação","approval":{"state":"requested","title":"Editar prazo","item":"Réplica","changes":[{"label":"Data","before":"10/12/2026","after":"15/12/2026"},{"label":"Responsável","before":null,"after":"Carla"}],"runId":"r1","callId":"call_1"}},
                 {"type":"tool","name":"excluir_atividade","label":"Excluindo","summary":"Feito","approval":{"state":"done","title":"Excluir tarefa","item":"Ligar","danger":true,"warning":"Vai para a lixeira.","changes":[],"result":{"label":"Ligar","href":"/app/workspace?activity=a1"}}},
                 {"type":"text","text":"Pronto."}],
               "mentions":[],"skill":null,
               "proposals":[{"type":"DEADLINE","title":"Réplica","titleItemId":"ti1","date":"2026-12-15","time":null,"matterId":"mt1","matterTitle":"Silva x Souza","description":"Prazo de 15 dias"},
                            {"type":"DOCUMENT","title":"Notificação","content":"Prezado...","matterId":null,"matterTitle":null,"contactId":"ct1","contactName":"Maria"}],
               "status":"OK","error":null,"createdAt":"2026-12-10T11:00:05+00:00"}]}
            """,
        )
        assertTrue(d.chat.pinned)
        val user = d.messages[0]
        assertTrue(user.isUser)
        assertEquals("ata.pdf", user.parts[0].name)
        assertEquals("Silva x Souza", user.mentions[0].label)
        val a = d.messages[1]
        assertFalse(a.isUser)
        val pending = a.parts[1].approval!!
        assertTrue(pending.pending)
        assertEquals("call_1", pending.callId)
        assertEquals("10/12/2026", pending.changes[0].before)
        assertNull(pending.changes[1].before)
        val done = a.parts[2].approval!!
        assertFalse(done.pending)
        assertTrue(done.danger)
        assertEquals("/app/workspace?activity=a1", done.result?.href)
        assertEquals("2026-12-15", a.proposals[0].dueDate?.iso)
        assertFalse(a.proposals[0].isDocument)
        assertTrue(a.proposals[1].isDocument)
        assertEquals("Prezado...", a.proposals[1].content)
    }

    @Test
    fun triageListAndDetail() {
        val list = decode<CaptainTriageList>(
            """{"items":{"p1":{"urgency":"ALTA","actLabel":"Intimação","actDescription":"Intimação para réplica","summary":"Réplica em 15 dias.","deadline":{"title":"Réplica","dueDate":"2026-03-23"},"automatic":true}}}""",
        )
        val t = list.items.getValue("p1")
        assertEquals("Urgente", CaptainUrgency.label(t.urgency))
        assertEquals("2026-03-23", t.deadline?.date?.iso)
        assertTrue(decode<CaptainTriageList>("""{"items":{}}""").items.isEmpty())

        val stored = decode<CaptainStoredTriage>(
            """{"triage":{"result":{"summary":"Intimação para réplica.","act":"INTIMACAO","actLabel":"Intimação","actDescription":"","action":"Apresentar réplica.","deadline":{"days":15,"business":true,"purpose":"Réplica","basis":"art. 351"},"hearing":null,"urgency":"MEDIA","attention":["Conferir documentos"],"confidence":"ALTA","suggestions":[{"type":"DEADLINE","title":"Réplica","dueDate":"2026-03-23","reason":"Sugerido","source":"AI"},{"type":"HEARING","title":"Audiência","startAt":"2026-04-01T12:00:00.000Z","reason":"x","source":"AI"},{"type":"TASK","title":"Avisar o cliente","dueDate":null,"reason":"x","source":"AI"}]},"notes":[],"model":"claude","automatic":true,"at":"2026-03-02T15:00:00.000Z"}}""",
        )
        val r = stored.triage!!.result
        assertEquals(15, r.deadline?.days)
        assertEquals(listOf("DEADLINE", "HEARING", "TASK"), r.suggestions.map { it.type })
        assertEquals("2026-03-23", r.suggestions[0].date?.iso)
        assertTrue(r.suggestions[1].startAt != null)
        assertNull(decode<CaptainStoredTriage>("""{"triage":null}""").triage)
    }

    @Test
    fun sseParserJoinsDataAndIgnoresComments() {
        val p = ServerSentEventParser()
        val lines = listOf(": comentário", "event: text", "data: {\"text\":", "data: \"oi\"}", "", "data: sem nome", "", "event: done", "data: {}")
        val out = lines.mapNotNull { p.feed(it) } + listOfNotNull(p.finish())
        assertEquals(3, out.size)
        assertEquals(ServerSentEvent("text", "{\"text\":\n\"oi\"}"), out[0])
        assertEquals("message", out[1].event)
        assertEquals("done", out[2].event)
        assertNull("nada pendente", p.finish())
    }

    @Test
    fun eventParsingSkipsUnknownAndInvalid() {
        assertNull(CaptainEvent.parse(ServerSentEvent("ping", "{}")))
        assertNull(CaptainEvent.parse(ServerSentEvent("text", "não é json")))
        val e = CaptainEvent.parse(ServerSentEvent("error", """{"message":"Teto do mês.","code":"PLAN_LIMIT_REACHED","assistant":null}""")) as CaptainEvent.Error
        assertEquals("PLAN_LIMIT_REACHED", e.code)
        assertEquals("Teto do mês.", e.message)
        val ap = CaptainEvent.parse(ServerSentEvent("approval", """{"index":2,"summary":"Aguardando","approval":{"state":"requested","title":"Criar prazo","changes":[]}}""")) as CaptainEvent.Approval
        assertEquals(2, ap.index)
        // O título automático da conversa nova (web 2.6.0), depois do `done`.
        val titled = CaptainEvent.parse(ServerSentEvent("chat", """{"chat":{"id":"c1","title":"Prazos da semana","pinned":false}}""")) as CaptainEvent.Chat
        assertEquals("c1", titled.chat.id)
        assertEquals("Prazos da semana", titled.chat.title)
        assertNull("sem a conversa, fica de fora", CaptainEvent.parse(ServerSentEvent("chat", """{"chat":null}""")))
        assertNull(CaptainEvent.parse(ServerSentEvent("chat", """{}""")))
        // Sem o texto do servidor, o motivo dos créditos que acabaram.
        val noCredits = CaptainEvent.parse(ServerSentEvent("error", """{"code":"PLAN_LIMIT_REACHED"}""")) as CaptainEvent.Error
        assertTrue(noCredits.message.startsWith(CaptainCreditsFormat.BLOCKED))
    }

    @Test
    fun sendStreamsEventsWithSessionHeaders() = runBlocking {
        val body = buildString {
            append("event: start\ndata: {\"chat\":{\"id\":\"c1\",\"title\":\"Oi\",\"pinned\":false},\"message\":{\"id\":\"m1\",\"role\":\"USER\",\"content\":\"Oi\"}}\n\n")
            append("event: tool\ndata: {\"index\":0,\"name\":\"listar_prazos\",\"label\":\"Consultando prazos e audiências\"}\n\n")
            append("event: tool_done\ndata: {\"index\":0,\"summary\":\"2 resultados\"}\n\n")
            append("event: text\ndata: {\"text\":\"Olá, \"}\n\n")
            append("event: text\ndata: {\"text\":\"Carla.\"}\n\n")
            append("event: proposal\ndata: {\"proposal\":{\"type\":\"TASK\",\"title\":\"Ligar\"}}\n\n")
            append("event: keepalive\ndata: {}\n\n")
            append("event: done\ndata: {\"message\":{\"id\":\"m2\",\"role\":\"ASSISTANT\",\"content\":\"Olá, Carla.\",\"status\":\"OK\"},\"chat\":{\"id\":\"c1\",\"title\":\"Oi\"}}\n\n")
            append("event: chat\ndata: {\"chat\":{\"id\":\"c1\",\"title\":\"Saudação à Carla\"}}\n\n")
        }
        routes["POST /captain/chat/messages"] = { req ->
            assertEquals("tok", req.getHeader("X-CSRF-Token"))
            assertTrue(req.getHeader("Cookie")!!.contains("orvya_sid=sid"))
            val sent = req.body.readUtf8()
            assertTrue(sent, sent.contains("\"content\":\"Oi\"") && sent.contains("\"skill\":\"agenda\"") && sent.contains("\"type\":\"matter\""))
            assertFalse("Análise profunda desligada não vai no corpo: $sent", sent.contains("deep"))
            MockResponse().setResponseCode(200).addHeader("Content-Type", "text/event-stream").setBody(body)
        }
        val events = CaptainService(client()).send(CaptainSend(content = "Oi", skill = "agenda", mentions = listOf(CaptainMentionRef("matter", "mt1")))).toList()
        assertEquals(8, events.size)
        assertEquals("c1", (events[0] as CaptainEvent.Start).chat?.id)
        assertEquals("Olá, Carla.", events.filterIsInstance<CaptainEvent.Text>().joinToString("") { it.text })
        assertEquals("2 resultados", (events[2] as CaptainEvent.ToolDone).summary)
        assertEquals("m2", (events[6] as CaptainEvent.Done).message?.id)
        assertEquals("Saudação à Carla", (events.last() as CaptainEvent.Chat).chat.title)
    }

    @Test
    fun deepAnalysisGoesInTheBodyOnlyWhenOn() = runBlocking {
        val bodies = mutableListOf<String>()
        routes["POST /captain/chat/messages"] = { req ->
            bodies += req.body.readUtf8()
            MockResponse().setResponseCode(200).addHeader("Content-Type", "text/event-stream").setBody("event: done\ndata: {}\n\n")
        }
        val svc = CaptainService(client())
        svc.send(CaptainSend(chatId = "c1", content = "Analise o processo", deep = true)).toList()
        svc.send(CaptainSend(chatId = "c1", content = "E agora?")).toList()
        assertTrue(bodies[0], bodies[0].contains("\"deep\":true"))
        assertFalse(bodies[1], bodies[1].contains("deep"))
        assertEquals("""{"chatId":"c1","content":"Analise o processo","deep":true}""", OrvyaJson.encodeToString(CaptainSend.serializer(), CaptainSend(chatId = "c1", content = "Analise o processo", deep = true)))
    }

    @Test
    fun sendFailureBeforeStreamIsTheUsualError() = runBlocking {
        routes["POST /captain/chat/messages"] = {
            MockResponse().setResponseCode(402).setBody("""{"error":{"code":"PLAN_LIMIT_REACHED","message":"O escritório chegou ao teto de 50 respostas do Captain neste mês."}}""")
        }
        try {
            CaptainService(client()).send(CaptainSend(content = "Oi")).toList()
            fail("devia falhar")
        } catch (e: ApiError.Server) {
            assertEquals("PLAN_LIMIT_REACHED", e.code)
            assertTrue(CaptainErrors.message(e).contains("teto de 50"))
        }
    }

    @Test
    fun triageListQueryAndDecide() = runBlocking {
        routes["GET /captain/publications/triage"] = { req ->
            assertEquals("p1,p2", req.requestUrl!!.queryParameter("ids"))
            MockResponse().setBody("""{"items":{"p2":{"urgency":"BAIXA","summary":"Ciência."}}}""")
        }
        routes["POST /captain/chat/messages/m2/decide"] = { req ->
            assertTrue(req.body.readUtf8().contains("\"decisions\":[{\"callId\":\"call_1\",\"approved\":true}]"))
            MockResponse().setBody("event: approval\ndata: {\"index\":1,\"summary\":\"Feito\",\"approval\":{\"state\":\"done\",\"title\":\"Criar prazo\"}}\n\n")
        }
        val svc = CaptainService(client())
        assertEquals(setOf("p2"), svc.triageList(listOf("p1", "p2", "p1")).keys)
        assertTrue(svc.triageList(emptyList()).isEmpty())
        val ev = svc.decide("m2", listOf(CaptainDecision("call_1", true))).toList()
        assertEquals("done", (ev.single() as CaptainEvent.Approval).approval.state)
    }
}

class CaptainMarkdownTest {
    @Test
    fun blocks() {
        val md = """
            Você tem **2 prazos** hoje.

            ### Prazos
            - Réplica em [Silva x Souza](/app/matters/m1)
            - Contestação
            1. Primeiro
            2. Segundo

            | Mês | Valor |
            | --- | ---: |
            | Dez | R$ 10 |

            ```orvya
            Prazo: [Réplica](?activity=a1)
            Quando: **Hoje, 17h40**
            Responsável: !!ninguém definido!!

            Processo: [Silva x Souza](/app/matters/m1)
            ```
            **Próximo passo:** criar o prazo.
        """.trimIndent()
        val b = CaptainMarkdown.parse(md)
        assertEquals(CaptainMarkdown.Block.Paragraph("Você tem **2 prazos** hoje."), b[0])
        assertEquals(CaptainMarkdown.Block.Heading(3, "Prazos"), b[1])
        assertEquals(2, (b[2] as CaptainMarkdown.Block.Bullets).items.size)
        assertEquals(listOf("Primeiro", "Segundo"), (b[3] as CaptainMarkdown.Block.Numbered).items)
        val t = b[4] as CaptainMarkdown.Block.Table
        assertEquals(listOf("Mês", "Valor"), t.header)
        assertEquals(listOf(listOf("Dez", "R$ 10")), t.rows)
        val cards = (b[5] as CaptainMarkdown.Block.Cards).cards
        assertEquals(2, cards.size)
        assertEquals("Prazo: [Réplica](?activity=a1)", cards[0].title)
        assertEquals("Prazo", cards[0].kind)
        assertEquals("[Réplica](?activity=a1)", cards[0].name)
        assertEquals("Processo", cards[1].kind)
        assertEquals("Quando" to "**Hoje, 17h40**", cards[0].rows[0])
        // Sem "Tipo:" na primeira linha (ou com link antes dos dois-pontos), o nome é a linha toda.
        val plain = CaptainMarkdown.Card("[Silva x Souza](/app/matters/m1): ativo", emptyList())
        assertEquals("", plain.kind)
        assertEquals(plain.title, plain.name)
        // Linhas como no `parseItemBlock` do web: marcador de lista sai; sem "Rótulo: " (dois-pontos e espaço), observação.
        val item = (CaptainMarkdown.parse("```orvya\n- Contato: [Maria](/app/contacts/c1)\n- Telefone: (11) 99999-0000\nhttps://orvya.net/x\nHorário:14h\n```")[0]
            as CaptainMarkdown.Block.Cards).cards.single()
        assertEquals("Contato", item.kind)
        assertEquals("Telefone" to "(11) 99999-0000", item.rows[0])
        assertEquals("" to "https://orvya.net/x", item.rows[1])
        assertEquals("" to "Horário:14h", item.rows[2])
        assertTrue(b[6] is CaptainMarkdown.Block.Paragraph)
    }

    @Test
    fun inlineStyles() {
        val s = CaptainMarkdown.inline("Vence **hoje** em [Silva](/app/matters/m1), !!atrasado!! e ++pago++; arquivo_nome_x e `cod`")
        assertEquals("Vence ", s[0].text)
        assertTrue(s[1].bold && s[1].text == "hoje")
        val link = s.first { it.link != null }
        assertEquals("/app/matters/m1", link.link)
        assertEquals("Silva", link.text)
        assertEquals(CaptainMarkdown.Tone.RED, s.first { it.text == "atrasado" }.tone)
        assertEquals(CaptainMarkdown.Tone.GREEN, s.first { it.text == "pago" }.tone)
        assertTrue(s.any { it.text.contains("arquivo_nome_x") })
        assertTrue(s.last().code)
        assertEquals(listOf(CaptainMarkdown.Span("2 * 3")), CaptainMarkdown.inline("2 * 3"))
        assertEquals("Vence hoje.\n\n• A\n• B", CaptainMarkdown.plain("Vence **hoje**.\n\n- A\n- [B](/x)"))
    }
}
