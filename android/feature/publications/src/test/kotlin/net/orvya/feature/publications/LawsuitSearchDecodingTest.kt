package net.orvya.feature.publications

import kotlinx.coroutines.runBlocking
import net.orvya.feature.publications.data.LawsuitImportJob
import net.orvya.feature.publications.data.LawsuitMonitorQuota
import net.orvya.feature.publications.data.LawsuitSearch
import net.orvya.feature.publications.data.LawsuitSearchBatchImport
import net.orvya.feature.publications.data.LawsuitSearchCNJ
import net.orvya.feature.publications.data.LawsuitSearchCreateInput
import net.orvya.feature.publications.data.LawsuitSearchCreateResult
import net.orvya.feature.publications.data.LawsuitSearchGroup
import net.orvya.feature.publications.data.LawsuitSearchImportResult
import net.orvya.feature.publications.data.LawsuitSearchKind
import net.orvya.feature.publications.data.LawsuitSearchService
import net.orvya.feature.publications.data.LawsuitSearchStatusFilter
import net.orvya.feature.publications.data.SearchCatalog
import net.orvya.feature.publications.data.SearchModality
import net.orvya.kit.ApiClient
import net.orvya.kit.ApiConfiguration
import net.orvya.kit.MemoryCredentialStore
import net.orvya.kit.OrvyaJson
import net.orvya.kit.Page
import net.orvya.kit.SessionCredentials
import net.orvya.kit.iso
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Porte de `LawsuitSearchDecodingTests.swift`: respostas reais do Monitor de buscas e do catálogo do SearchApi. */
class LawsuitSearchDecodingTest {
    private inline fun <reified T> decode(json: String): T = OrvyaJson.decodeFromString(json)

    companion object {
        val oabDetail = """
        {"id":"cmmon1","tenantId":"t1","matterId":null,"mode":"OAB_BATCH","courtId":null,"cnjNumber":null,"oabNumber":"100000","oabUf":"SP",
         "status":"FOUND","lastSyncAt":"2026-11-28T10:00:00.000Z","creditsUsed":0,"createdById":"u1","createdAt":"2026-11-28T09:59:00.000Z",
         "updatedAt":"2026-11-28T10:00:00.000Z","pausedAt":null,"autoImport":false,"autoImportPending":false,"modalityId":"djen.oab","searchGroupId":null,
         "searchAttempt":1,"startedAt":"2026-11-28T09:59:01.000Z","finishedAt":"2026-11-28T10:00:00.000Z","errorCode":null,"errorMessage":null,
         "canManage":true,"canPause":false,"canResume":false,"cnjFormatted":null,"court":null,"sourceLabel":"DJEN · Todos os tribunais",
         "matterTitle":null,"resultCount":3,"importedCount":1,"importFailedCount":0,"importableCount":2,"resultNextCursor":"Mg==",
         "result":[
          {"cnjNumber":"10001236420268260100","title":"MARIA DA SILVA x BANCO EXEMPLO S.A.","actionType":"Procedimento Comum Cível","courtCode":"TJSP",
           "courtBranch":"1ª Vara Cível · Foro Central","courtForum":"","distributedAt":"2026-01-10","parties":[{"name":"Maria"}],
           "provenance":{"source":"DJEN","system":"Comunica","collectedAt":"2026-11-28T10:00:00.000Z","complete":false,"enrichment":[{"source":"DataJud","provisional":true,"fields":["subject"]}]},
           "resultIndex":0,"cnjFormatted":"1000123-64.2026.8.26.0100","importedMatterId":null,"importedMatterTitle":null},
          {"cnjNumber":"50000017720258240001","title":"JOÃO x ESTADO","courtCode":null,"courtBranch":"","courtForum":"","resultIndex":1,
           "cnjFormatted":"5000001-77.2025.8.24.0001","importedMatterId":"cmm9","importedMatterTitle":"João x Estado","importError":null}
         ]}
        """.trimIndent()
    }

    @Test
    fun detailOfOabSearch() {
        val s = decode<LawsuitSearch>(oabDetail)
        assertEquals(LawsuitSearchKind.OAB, s.kind)
        assertFalse(s.isPending)
        assertFalse(s.monitorsOnImport)
        assertEquals("OAB 100000/SP", s.title)
        assertEquals("Encontrado", s.situation.first)
        assertEquals(LawsuitSearch.Tone.INFO, s.situation.second)
        assertEquals("3 processo(s) · 1 importado(s)", s.resultSummary)
        assertEquals(2, s.result.size)
        assertEquals("1ª Vara Cível · Foro Central", s.result[0].courtLabel)
        assertEquals("2026-01-10", s.result[0].distributedOn?.iso)
        assertEquals(false, s.result[0].provenance?.complete)
        assertEquals(true, s.result[0].provenance?.enrichment?.first()?.provisional)
        assertFalse(s.result[0].isImported)
        assertTrue(s.result[1].isImported)
        assertNull(s.result[1].courtLabel)
        assertFalse(s.canPauseSearch)
        assertTrue(s.canManageSearch)
        // Com o "x" minúsculo o texto já não está todo em caixa alta: fica como veio (igual ao iOS).
        assertEquals("MARIA DA SILVA x BANCO EXEMPLO S.A.", lawsuitNameCase(s.result[0].title))
        assertEquals("João da Silva e Banco do Brasil", lawsuitNameCase("JOÃO DA SILVA E BANCO DO BRASIL"))
    }

    @Test
    fun looseFieldsDoNotBreakTheResult() {
        val json = """{"resultIndex":4,"title":"X","actionType":{"code":1},"courtBranch":12,"provenance":"texto","importError":["a"]}"""
        val r = decode<net.orvya.feature.publications.data.LawsuitSearchResult>(json)
        assertEquals(4, r.resultIndex)
        assertNull(r.actionType)
        assertNull(r.provenance)
        assertNull(r.importError)
    }

    @Test
    fun listItemsPendingPausedAndLinks() {
        val json = """
        {"items":[
          {"id":"cmmon2","mode":"CNJ","status":"RUNNING","pausedAt":null,"canManage":true,"canPause":true,"canResume":false,"cnjNumber":"10001236420268260100",
           "cnjFormatted":"1000123-64.2026.8.26.0100","oabNumber":null,"oabUf":null,"court":null,"sourceLabel":"Automática pela número","matterId":null,
           "matterTitle":null,"resultCount":0,"importedCount":0,"importFailedCount":0,"importableCount":0,"resultNextCursor":null,"result":[],
           "createdAt":"2026-11-28T09:59:00.000Z","autoImport":false,"autoImportPending":false},
          {"id":"cmmon3","mode":"MODALITY","status":"PAUSED","pausedAt":"2026-11-28T10:01:00.000Z","canManage":false,"canPause":false,"canResume":true,
           "cnjNumber":"10001236420268260100","cnjFormatted":"1000123-64.2026.8.26.0100","court":{"id":"c1","code":"TJSP","name":"Tribunal de Justiça - SP"},
           "resultCount":0,"result":[],"createdAt":"2026-11-28T09:59:00.000Z"},
          {"id":"monitoring:pm1","mode":"LINK","status":"QUEUED","monitoringStatus":"SUSPENDED","canRetry":false,"cnjNumber":"10001236420268260100",
           "cnjFormatted":"1000123-64.2026.8.26.0100","oabNumber":null,"oabUf":null,"court":null,"sourceLabel":"Monitoramento automático","matterId":"cmm1",
           "matterTitle":"Ana x Banco","createdAt":"2026-11-01T10:00:00.000Z","lastSyncAt":null,"nextAttemptAt":"2026-11-29T10:00:00.000Z",
           "errorMessage":null,"resultCount":1,"importableCount":0,"resultNextCursor":null,
           "result":[{"resultIndex":0,"cnjNumber":"10001236420268260100","cnjFormatted":"1000123-64.2026.8.26.0100","title":"Ana x Banco","importedMatterId":"cmm1","importedMatterTitle":"Ana x Banco","parties":[]}]}
        ],"nextCursor":null,"total":3}
        """.trimIndent()
        val page = decode<Page<LawsuitSearch>>(json)
        assertEquals(3, page.items.size)
        val running = page.items[0]
        assertTrue(running.isPending)
        assertTrue(running.canPauseSearch)
        assertEquals(LawsuitSearch.Tone.WARNING, running.situation.second)
        assertEquals("—", running.resultSummary)
        assertTrue(running.monitorsOnImport)
        val paused = page.items[1]
        assertTrue(paused.isPaused)
        assertFalse(paused.isPending)
        assertFalse("sem canManage não retoma", paused.canResumeSearch)
        assertEquals("Pausada", paused.situation.first)
        assertEquals(LawsuitSearchKind.SOURCE, paused.kind)
        val link = page.items[2]
        assertTrue(link.isLink)
        assertTrue(link.isSuspended)
        assertFalse(link.isPending)
        assertFalse(link.canManageSearch)
        assertEquals("Suspenso pela cota", link.situation.first)
        assertEquals("1 vínculo(s)", link.resultSummary)
        assertEquals("Monitoramento", link.kindLabel)
        assertEquals("cmm1", link.result.first().importedMatterId)
    }

    @Test
    fun autoImportStatusAndRerunNotice() {
        val json = oabDetail
            .replace(""""status":"FOUND"""", """"status":"LINKED"""")
            .replace(""""autoImport":false""", """"autoImport":true""")
            .replace(""""errorCode":null""", """"errorCode":"OAB_RERUN_FAILED"""")
        val s = decode<LawsuitSearch>(json)
        assertEquals("Adicionados ao escritório", s.situation.first)
        assertEquals("1 adicionado(s) · 3 encontrado(s)", s.resultSummary)
        assertTrue(s.oabRerunFailed)
    }

    @Test
    fun quotaCreateImportAndJob() {
        val q = decode<LawsuitMonitorQuota>("""{"limit":3000,"active":12,"suspended":0,"available":2988,"used":12,"remaining":2988,"provider":"mock","sandbox":true}""")
        assertEquals(2988, q.remainingCount)
        assertEquals(12.0 / 3000.0, q.usage, 0.0001)
        assertTrue(q.isDemo)
        val created = decode<LawsuitSearchCreateResult>(
            """
            {"items":[{"id":"cmmon5","tenantId":"t1","mode":"OAB_BATCH","status":"QUEUED","result":[],"parameters":{"numero":"123456","uf":"SP"},"searchAttempt":0,
                       "createdAt":"2026-11-28T10:00:00.000Z"}],
             "creditsUsed":0,"credits":{"limit":3000,"active":12,"suspended":0,"available":2988,"used":12,"remaining":2988,"provider":"engine","sandbox":false}}
            """.trimIndent(),
        )
        assertEquals(listOf("cmmon5"), created.items.map { it.id })
        assertEquals(LawsuitSearchGroup.BATCH, created.resultsGroup)
        assertEquals(false, created.credits?.isDemo)
        val imported = decode<LawsuitSearchImportResult>("""{"id":"cmm7","created":true,"movements":4,"movementsPending":false,"monitoring":true}""")
        assertTrue(imported.created)
        val batch = decode<LawsuitSearchBatchImport>("""{"jobId":"job-1","total":2}""")
        assertEquals(2, batch.total)
        val job = decode<LawsuitImportJob>(
            """{"id":"job-1","name":"monitors.importBatch","state":"completed","progress":100,"result":{"total":2,"done":2,"failed":0,"errors":[],"pendingMovements":1},"failedReason":null}""",
        )
        assertTrue(job.isFinished)
        assertEquals(2, job.result?.done)
        assertEquals(1, job.result?.pendingMovements)
        assertEquals(100.0, job.percent!!, 0.0)
        val active = decode<LawsuitImportJob>("""{"id":"job-2","state":"active","progress":{"done":1,"total":3}}""")
        assertFalse(active.isFinished)
        assertNull(active.percent)
    }

    @Test
    fun catalogGroupsAndFieldValidation() {
        val json = """
        {"version":"7","checkedAt":"2026-11-28T10:00:00.000Z","items":[
          {"id":"djen.oab","version":"1","group":"NACIONAL","groupLabel":"Nacional","segment":"NATIONAL","label":"OAB no DJEN","source":"OAB","court":null,"grade":null,
           "systems":["DJEN"],"fields":[{"name":"numero","label":"Inscrição","type":"text","required":true,"pattern":"^\\d{2,8}[A-Z]?$","patternMessage":"Inválido.","maxLength":9,"uppercase":true}],
           "notices":[],"available":true,"availability":{"state":"available","message":null}},
          {"id":"jusbr.cnj","version":"1","group":"NACIONAL","groupLabel":"Nacional","segment":"NATIONAL","label":"JUS.BR","source":"JUSBR","court":null,"grade":null,
           "systems":["JUS.BR"],"fields":[{"name":"numero","label":"Número do processo","type":"cnj","required":true,"acceptsMessage":"Só processos do PJe."}],
           "notices":[{"code":"slow","text":"Pode demorar alguns minutos.","tone":"info"}],"available":true,"availability":{"state":"degraded","message":"Lento"}},
          {"id":"tjsp.esaj.g1","version":"1","group":"TJSP","groupLabel":"TJSP — Tribunal de Justiça de São Paulo","segment":"STATE","label":"1º grau · e-SAJ","source":"COURT",
           "court":"TJSP","grade":"G1","systems":["e-SAJ"],
           "fields":[{"name":"numero","label":"Número","type":"cnj","required":true},
                     {"name":"foro","label":"Foro","type":"select","required":true,"options":[{"value":"100","label":"Central"},{"value":"224","label":"Guarulhos"}],"default":"100"}],
           "notices":[{"code":"captcha","text":"O tribunal pode pedir verificação.","tone":"warning"}],"available":false,"availability":{"state":"disabled","message":"Fora do ar."}}
        ]}
        """.trimIndent()
        val c = decode<SearchCatalog>(json)
        assertEquals(3, c.items.size)
        assertEquals("djen.oab", c.oabModality?.id)
        val groups = c.sourceGroups
        assertEquals(listOf("NACIONAL", "TJSP"), groups.map { it.value })
        assertEquals("Fontes nacionais — JUS.BR", groups[0].label)
        assertEquals("a OAB tem tipo próprio", listOf("jusbr.cnj"), groups[0].items.map { it.id })
        assertEquals("TJSP — Tribunal de Justiça de São Paulo (desativado)", groups[1].label)
        assertTrue(groups[1].isDisabled)
        val tj = groups[1].items[0]
        assertTrue(tj.isDisabled)
        assertEquals(mapOf("foro" to "100"), tj.initialParameters)
        assertEquals("100", tj.fields[1].defaultValue)
        assertEquals("Obrigatório", tj.fields[0].validationMessage(""))
        assertEquals("Número CNJ inválido", tj.fields[0].validationMessage("1000123-64.2026.8.26.0101"))
        assertNull(tj.fields[0].validationMessage("1000123-64.2026.8.26.0100"))
        assertNull("select com padrão", tj.fields[1].validationMessage(""))
        // Item mínimo, como o catálogo dublado dos testes do backend.
        val minimal = decode<SearchModality>("""{"id":"djen.oab","group":"NACIONAL","label":"OAB","source":"OAB","availability":{"state":"disabled","message":"Desligado"},"fields":[]}""")
        assertFalse(minimal.available)
        assertTrue(minimal.systems.isEmpty())
    }

    @Test
    fun cnjRulesAndCreateBodies() {
        assertTrue(LawsuitSearchCNJ.isValid("1000123-64.2026.8.26.0100"))
        assertFalse(LawsuitSearchCNJ.isValid("1000123-46.2026.8.26.0100"))
        assertFalse(LawsuitSearchCNJ.isValid("123"))
        assertEquals("64", LawsuitSearchCNJ.checkDigits("1000123", "2026", "8", "26", "0100"))
        assertEquals(
            listOf("10001236420268260100", "50000017720258240001"),
            LawsuitSearchCNJ.split("1000123-64.2026.8.26.0100, 1000123-64.2026.8.26.0100;\n5000001-77.2025.8.24.0001\n\n"),
        )
        assertTrue(LawsuitSearchCNJ.isValidOab("123.456 a"))
        assertEquals("12345B", LawsuitSearchCNJ.normalizeOab("12.345-b"))
        assertFalse(LawsuitSearchCNJ.isValidOab("1"))

        fun json(s: String) = OrvyaJson.parseToJsonElement(s)
        assertEquals(json("""{"cnjNumbers":["10001236420268260100"],"mode":"CNJ"}"""), LawsuitSearchCreateInput.Cnj(listOf("10001236420268260100")).toJson())
        assertEquals(
            json("""{"courtIds":[],"mode":"OAB_BATCH","oabNumber":"123456A","oabUf":"SP"}"""),
            LawsuitSearchCreateInput.Oab("123.456a", "SP", emptyList()).toJson(),
        )
        assertEquals(
            json("""{"modalityId":"tjsp.esaj.g1","mode":"MODALITY","parameters":{"foro":"100","numero":"1"}}"""),
            LawsuitSearchCreateInput.Modality("tjsp.esaj.g1", mapOf("numero" to "1", "foro" to "100")).toJson(),
        )
        assertEquals(LawsuitSearchKind.SOURCE, LawsuitSearchKind.of("COURT_SELECTION"))
        assertEquals(LawsuitSearchGroup.BATCH, LawsuitSearchKind.of("OAB_BATCH")?.group)
    }

    @Test
    fun createSendsIdempotencyKeyAndListQuery() = runBlocking {
        val server = MockWebServer()
        val routes = mutableMapOf<String, (RecordedRequest) -> MockResponse>()
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                val path = "/" + request.requestUrl!!.pathSegments.joinToString("/").removePrefix("api/v1/")
                return routes["${request.method} $path"]?.invoke(request) ?: MockResponse().setResponseCode(404)
            }
        }
        server.start()
        try {
            fun json(status: Int, body: String) = MockResponse().setResponseCode(status).setBody(body)
            routes["GET /auth/csrf"] = { MockResponse().setResponseCode(200).setBody("""{"csrfToken":"c1"}""").addHeader("Set-Cookie", "orvya_csrf=c1; path=/") }
            routes["POST /lawsuit-monitors"] = { req ->
                assertEquals("chave-1", req.getHeader("Idempotency-Key"))
                json(202, """{"items":[{"id":"m1","mode":"CNJ","status":"QUEUED"}],"creditsUsed":0,"credits":null}""")
            }
            routes["GET /lawsuit-monitors"] = { req ->
                assertEquals("mode=LINKS&q=1000123&limit=25", req.requestUrl!!.encodedQuery)
                json(200, """{"items":[],"nextCursor":null,"total":0}""")
            }
            routes["GET /lawsuit-monitors/monitoring:pm1"] = { req ->
                assertEquals("limit=60", req.requestUrl!!.encodedQuery)
                json(200, """{"id":"monitoring:pm1","mode":"LINK","status":"LINKED","monitoringStatus":"LINKED","resultCount":0,"result":[]}""")
            }
            val client = ApiClient(ApiConfiguration(server.url("/").toString()), MemoryCredentialStore(SessionCredentials("s1", null, "c1")))
            val svc = LawsuitSearchService(client)
            val r = svc.create(LawsuitSearchCreateInput.Cnj(listOf("10001236420268260100")), idempotencyKey = "chave-1")
            assertEquals("m1", r.items.first().id)
            assertEquals(LawsuitSearchGroup.INDIVIDUAL, r.resultsGroup)
            val page = svc.list(LawsuitSearchGroup.LINKS, LawsuitSearchStatusFilter.FAILED, "1000123")
            assertEquals(0, page.total)
            val link = svc.detail("monitoring:pm1", limit = 60)
            assertEquals("Monitorando", link.situation.first)
        } finally {
            server.shutdown()
        }
    }
}
