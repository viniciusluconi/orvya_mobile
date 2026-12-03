package net.orvya.feature.calculations

import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import net.orvya.feature.calculations.data.AIAnalysis
import net.orvya.feature.calculations.data.AIAnalysisService
import net.orvya.feature.calculations.data.AICredits
import net.orvya.feature.calculations.data.AICreditsSummary
import net.orvya.feature.calculations.data.AIKind
import net.orvya.feature.calculations.data.AILatest
import net.orvya.feature.calculations.data.AILevel
import net.orvya.feature.calculations.data.AIOfficeSettings
import net.orvya.feature.calculations.data.AIStatus
import net.orvya.feature.calculations.data.AISubjectItem
import net.orvya.feature.calculations.data.AIText
import net.orvya.kit.OrvyaJson
import net.orvya.kit.iso
import net.orvya.kit.stringValue
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Porte de `AIAnalysisDecodingTests.swift` (formatos de `AiAnalysisService::view`, `latest` e `AiCreditsService::summary`). */
class AIAnalysisDecodingTest {
    @Test
    fun decodesPublicationAnalysisDone() {
        val a = decode<AIAnalysis>(
            """
            {"id":"ai1","kind":"PUBLICATION","status":"DONE","result":{"summary":"Intimação para contestar.","act":"INTIMACAO","actLabel":"Intimação","actDescription":"Prazo para contestação.",
              "action":"Apresentar contestação.","deadline":{"days":15,"business":true,"purpose":"Contestação","basis":"CPC, art. 335"},"hearing":null,"urgency":"ALTA",
              "attention":["Conferir a data da juntada."],"confidence":"MEDIA","suggestions":[{"type":"DEADLINE","title":"Contestação","dueDate":"2026-12-18","reason":"15 dias úteis","source":"AI"}],"notes":[]},
             "errorMessage":null,"model":"claude-opus-5-5","modelLabel":"Claude Opus 5.5","stale":false,"options":null,"feedback":"UP","creditsCharged":1,
             "requestedByName":"Carla Mendes","createdAt":"2026-11-28T12:00:00.000Z","finishedAt":"2026-11-28T12:00:20.000Z"}
            """,
        )
        assertEquals(AIKind.PUBLICATION, a.kind)
        assertEquals(AIStatus.DONE, a.status)
        assertFalse(a.isPending)
        assertEquals(1, a.creditsCharged)
        val r = a.publication!!
        assertEquals("ALTA", r.urgency)
        assertEquals("Média", AILevel.label(r.confidence))
        assertEquals("15 dias úteis — Contestação", r.deadlineText)
        assertEquals("2026-12-18", r.suggestions.firstOrNull()?.dueDate?.iso)
        assertNull(a.matterSummary)
    }

    @Test
    fun decodesLatestPendingAndBlocked() {
        val latest = decode<AILatest>("""{"analysis":{"id":"ai2","kind":"MATTER_SUMMARY","status":"RUNNING","result":null,"errorMessage":null,"model":"m","modelLabel":"M","stale":false,"options":null,"feedback":null,"creditsCharged":0,"requestedByName":null,"createdAt":"2026-11-28T12:00:00.000Z","finishedAt":null},"blockedReason":null}""")
        assertEquals(true, latest.analysis?.isPending)
        assertNull(latest.analysis?.result)
        val blocked = decode<AILatest>("""{"analysis":null,"blockedReason":"Processo em segredo de justiça: a análise com IA não está disponível."}""")
        assertNull(blocked.analysis)
        assertNotNull(blocked.blockedReason)
    }

    @Test
    fun decodesResultsOfEachKind() {
        val summary = decode<AIAnalysis>("""{"id":"a","kind":"MATTER_SUMMARY","status":"DONE","result":{"summary":"S","current":"Aguarda sentença","timeline":[{"date":"2026-01-10","event":"Distribuição"},{"date":null,"event":"Citação"}],"nextSteps":["Réplica"],"attention":[],"notes":["Só os 200 andamentos mais recentes."]},"stale":true,"creditsCharged":2,"createdAt":"2026-11-28T12:00:00.000Z","finishedAt":null}""")
        assertEquals(listOf("2026-01-10", null), summary.matterSummary?.timeline?.map { it.date?.iso })
        assertTrue(summary.stale)

        val movement = decode<AIAnalysis>("""{"id":"b","kind":"MOVEMENT_CLIENT","status":"DONE","result":{"texto":"O juiz marcou audiência.","internalNote":"Confirmar a data.","notes":[]},"stale":false,"creditsCharged":1,"clientText":"Texto revisado","publishedAt":"2026-11-28T13:00:00.000Z","publishedByName":"Carla","canPublish":true,"createdAt":"2026-11-28T12:00:00.000Z","finishedAt":"2026-11-28T12:00:10.000Z"}""")
        assertEquals("O juiz marcou audiência.", movement.movement?.text)
        assertEquals("Texto revisado", movement.clientText)
        assertTrue(movement.canPublish)
        assertNotNull(movement.publishedAt)

        val document = decode<AIAnalysis>("""{"id":"c","kind":"DOCUMENT_REVIEW","status":"DONE","result":{"sections":[{"title":"Pontos a corrigir","parts":[{"text":"O valor da causa diverge.","citations":[{"quote":"R${'$'} 10.000,00","page":2,"endPage":null},{"quote":"x","page":3,"endPage":4}]}]}],"citedParts":1,"flags":[{"text":"Súmula 7/STJ","kind":"SUMULA","court":"STJ","searchUrl":"https://scon.stj.jus.br/x"}],"notes":[]},"stale":false,"creditsCharged":5,"createdAt":"2026-11-28T12:00:00.000Z","finishedAt":null}""")
        val sections = document.documentResult!!
        assertEquals(listOf("p. 2", "p. 3–4"), sections.sections.firstOrNull()?.parts?.firstOrNull()?.citations?.map { it.label })
        assertEquals("Súmula", sections.flags.firstOrNull()?.kindLabel)

        val caseLaw = decode<AIAnalysis>("""{"id":"d","kind":"CASE_LAW","status":"DONE","result":{"sections":[{"title":"Entendimento","parts":[{"text":"O STJ entende...","citations":[{"quote":"q","page":null,"endPage":null,"url":"https://www.stj.jus.br/a","title":"REsp 1"}]}]}],"citedParts":1,"sources":[{"url":"https://www.stj.jus.br/a","title":"REsp 1"}],"searches":2,"notes":[]},"options":{"question":"Prescrição intercorrente na execução fiscal"},"stale":false,"creditsCharged":5,"createdAt":"2026-11-28T12:00:00.000Z","finishedAt":null}""")
        assertEquals("Prescrição intercorrente na execução fiscal", caseLaw.question)
        assertEquals("REsp 1", caseLaw.documentResult?.sources?.firstOrNull()?.title)
        assertEquals("stj.jus.br", caseLaw.documentResult?.sections?.firstOrNull()?.parts?.firstOrNull()?.citations?.firstOrNull()?.label)

        val draft = decode<AIAnalysis>("""{"id":"e","kind":"DRAFT","status":"DONE","result":{"title":"Contestação","html":"<p>Excelentíssimo</p><p>[preencher]</p>","pending":["[preencher] qualificação"],"flags":[],"remarks":"Conferir prazos.","typeLabel":"Contestação","savedDocumentId":null,"notes":[]},"options":{"type":"CONTESTACAO","instructions":"","documentIds":[],"templateId":null},"stale":false,"creditsCharged":15,"createdAt":"2026-11-28T12:00:00.000Z","finishedAt":null}""")
        assertEquals("Contestação", draft.draft?.title)
        assertNull(draft.draft?.savedDocumentId)
        assertEquals("Excelentíssimo\n[preencher]", AIText.plain(draft.draft?.html ?: ""))

        val failed = decode<AIAnalysis>("""{"id":"f","kind":"DOCUMENT","status":"FAILED","result":null,"errorMessage":"Não foi possível ler o documento.","stale":false,"creditsCharged":0,"createdAt":"2026-11-28T12:00:00.000Z","finishedAt":null}""")
        assertEquals(AIStatus.FAILED, failed.status)
        assertEquals("Não foi possível ler o documento.", failed.errorMessage)
    }

    @Test
    fun decodesCreditsReadOnlyAndInactive() {
        val off = decode<AICreditsSummary>("""{"active":false}""")
        assertFalse(off.active)
        val s = decode<AICreditsSummary>(
            """
            {"active":true,"balance":42,"buckets":[{"id":"b1","source":"PLAN","sourceLabel":"Franquia do plano","amount":800,"remaining":40,"expiresAt":"2026-12-01T03:00:00.000Z","note":null}],
             "monthly":800,"planName":"Interno","renewsAt":"2026-12-01T03:00:00.000Z","usedThisMonth":760,
             "costs":[{"kind":"DOCUMENT","label":"Leitura de documento","base":2,"perStep":2,"pageStep":10,"includedPages":10},{"kind":"PUBLICATION","label":"Publicação","base":1,"perStep":0,"pageStep":0,"includedPages":0}],
             "packs":[{"id":"p100","credits":100,"price":"59.00","active":true}],"packValidityMonths":12,"openPurchases":[],
             "movements":[{"id":"mv1","kind":"DEBIT","amount":-2,"balanceAfter":42,"source":"PLAN","analysisKind":"DOCUMENT","taskLabel":"Leitura de documento","note":null,"userName":"Carla","createdAt":"2026-11-28T12:00:00.000Z"}],"canBuy":true}
            """,
        )
        assertEquals(42, s.balance)
        assertEquals(40, s.buckets.firstOrNull()?.remaining)
        assertEquals("2 créditos até 10 páginas, +2 a cada 10 páginas", s.cost(AIKind.DOCUMENT)?.text)
        assertEquals("1 crédito", s.cost(AIKind.PUBLICATION)?.text)
        assertEquals("Uso", s.movements.firstOrNull()?.kindLabel)
        assertEquals("1.000 créditos", AICredits.text(1000))
    }

    @Test
    fun officeSettingsProviderText() {
        assertEquals("o provedor de IA contratado pelo Orvya (Anthropic)", decode<AIOfficeSettings>("""{"offered":true,"providers":["Anthropic"]}""").providerText)
        assertEquals("os provedores de IA contratados pelo Orvya (Anthropic e OpenAI)", decode<AIOfficeSettings>("""{"offered":true,"providers":["Anthropic","OpenAI"]}""").providerText)
    }

    @Test
    fun readableDocuments() {
        assertTrue(AISubjectItem.isReadable("FILE", "peticao.pdf", "application/pdf"))
        assertTrue(AISubjectItem.isReadable("STANDARD", null, null))
        assertFalse(AISubjectItem.isReadable("LINK", null, null))
        assertFalse(AISubjectItem.isReadable("FILE", "foto.jpg", "image/jpeg"))
    }

    @Test
    fun requestBodyAndFeedbackNull() = runBlocking {
        val t = FakeServer()
        try {
            t.on("GET", "/auth/csrf", body = """{"csrfToken":"x"}""")
            val done = """{"id":"ai9","kind":"DRAFT","status":"QUEUED","result":null,"stale":false,"creditsCharged":15,"createdAt":"2026-11-28T12:00:00.000Z","finishedAt":null}"""
            t.on("POST", "/ai-analyses", body = done)
            t.on("PUT", "/ai-analyses/ai9/feedback", body = done)
            val s = AIAnalysisService(t.client())
            s.request(AIKind.DRAFT, "m1", refresh = true, options = AIAnalysisService.Options(type = "CONTESTACAO", instructions = "Teses", documentIds = listOf("d1")))
            val post = t.sent.last { it.method == "POST" && it.requestUrl!!.encodedPath == "/api/v1/ai-analyses" }
            val obj = OrvyaJson.parseToJsonElement(post.body.readUtf8()).jsonObject
            assertEquals("DRAFT", obj["kind"].stringValue)
            assertEquals(true, obj["refresh"]!!.jsonPrimitive.boolean)
            val options = obj["options"]!!.jsonObject
            assertTrue(options["templateId"] is JsonNull)
            assertEquals(listOf("d1"), (options["documentIds"] as JsonArray).map { it.stringValue })
            s.feedback("ai9", null)
            assertEquals("""{"value":null}""", t.sent.last().body.readUtf8())
        } finally {
            t.shutdown()
        }
    }
}
