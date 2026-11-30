package net.orvya.feature.calculations

import java.math.BigDecimal
import java.time.LocalDate
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import net.orvya.feature.calculations.data.CalcDates
import net.orvya.feature.calculations.data.CalcDecimal
import net.orvya.feature.calculations.data.CalcDetail
import net.orvya.feature.calculations.data.CalcEnvelope
import net.orvya.feature.calculations.data.CalcFormat
import net.orvya.feature.calculations.data.CalcIndexList
import net.orvya.feature.calculations.data.CalcInput
import net.orvya.feature.calculations.data.CalcInterestRule
import net.orvya.feature.calculations.data.CalcItemInput
import net.orvya.feature.calculations.data.CalcListItem
import net.orvya.feature.calculations.data.CalcOffsetPage
import net.orvya.feature.calculations.data.CalcResult
import net.orvya.feature.calculations.data.CalcSheetBuilder
import net.orvya.feature.calculations.data.CalculationsService
import net.orvya.feature.calculations.data.RgpsCountKind
import net.orvya.feature.calculations.data.RgpsDays360Method
import net.orvya.feature.calculations.data.RgpsDetail
import net.orvya.feature.calculations.data.RgpsIntegrationStatus
import net.orvya.feature.calculations.data.RgpsListItem
import net.orvya.feature.calculations.data.RgpsOptions
import net.orvya.feature.calculations.data.RgpsOutcome
import net.orvya.feature.calculations.data.RgpsPatterns
import net.orvya.feature.calculations.data.RgpsReading
import net.orvya.feature.calculations.data.RgpsSalaries
import net.orvya.feature.calculations.data.RgpsSaveBody
import net.orvya.feature.calculations.data.RgpsSex
import net.orvya.feature.calculations.data.RgpsSimulators
import net.orvya.feature.calculations.data.RgpsSpecialItem
import net.orvya.feature.calculations.data.RgpsSpecialTimePage
import net.orvya.feature.calculations.data.RgpsTcPeriod
import net.orvya.feature.calculations.data.RgpsTime
import net.orvya.feature.calculations.data.SavedCalcItem
import net.orvya.kit.ApiError
import net.orvya.kit.doubleValue
import net.orvya.kit.get
import net.orvya.kit.intValue
import net.orvya.kit.iso
import net.orvya.kit.stringValue
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

@Serializable
private data class ExpectedSheet(
    val title: String,
    val description: String,
    val headerLines: List<String>,
    val columns: List<Column>,
    val rows: List<Row>,
    val totals: Map<String, String>,
    val summary: List<Summary>,
    val vertical: List<Block>,
    val notes: List<String>,
) {
    @Serializable data class Column(val key: String, val label: String, val numeric: Boolean)
    @Serializable data class Row(val seq: Int, val isFuture: Boolean, val isPayment: Boolean, val cells: Map<String, String>, val memo: List<String>)
    @Serializable data class Summary(val label: String, val sign: String, val value: String, val emphasis: String)
    @Serializable data class Line(val label: String, val sign: String, val value: String)
    @Serializable data class Block(val title: String, val lines: List<Line>)
}

/** Porte de `CalculationsDecodingTests.swift`. */
class CalculationsDecodingTest {
    private fun d(s: String): LocalDate = LocalDate.parse(s)

    // Formato de `CalculationsService::list` (CalculationsTest::test_lista_com_filtros_paginacao_e_total_do_ultimo_resultado).
    @Test
    fun decodesListPage() {
        val json = """
        {"items":[{"id":"clc1","description":"Busca Única","updateDate":"2026-10-01T00:00:00.000Z","status":"COMPUTED","createdById":"u1",
          "updatedAt":"2026-11-28T12:00:00.123Z","matter":{"id":"m1","title":"Ação de cobrança"},"contact":null,
          "results":[{"grandTotalDisplay":"1000.00"}],"grandTotalDisplay":"1000.00","canManage":true},
         {"id":"clc2","description":"","updateDate":"2026-10-01T00:00:00.000Z","status":"DRAFT","createdById":"u2","updatedAt":"2026-11-28T11:00:00.000Z",
          "matter":null,"contact":{"id":"c1","name":"Maria Souza"},"results":[],"grandTotalDisplay":null,"canManage":false}],
         "total":2,"offset":0,"limit":25}
        """
        val page = decode<CalcOffsetPage<CalcListItem>>(json)
        assertEquals(2, page.total)
        assertFalse(page.hasMore)
        assertEquals("2026-10-01", page.items[0].updateDate?.iso)
        assertEquals("1000.00", page.items[0].grandTotalDisplay)
        assertEquals("Calculado", page.items[0].statusLabel)
        assertEquals("Ação de cobrança", page.items[0].links)
        assertEquals("Cálculo sem descrição", page.items[1].title)
        assertNull(page.items[1].grandTotalDisplay)
        assertFalse(page.items[1].canManage)
    }

    @Test
    fun decodesIndicesAndDetailWithLastResult() {
        val indices = decode<CalcIndexList>("""{"items":[{"code":"IPCA","label":"IPCA (IBGE)","firstDate":"1980-01-01","coveredThrough":"2026-09-01","available":true,"unavailableReason":null},{"code":"IPC_IBGE","label":"IPC-IBGE (extinto)","firstDate":null,"coveredThrough":null,"available":false,"unavailableReason":"Sem fonte pública."}]}""")
        assertEquals(2, indices.items.size)
        assertEquals("2026-09-01", indices.items[0].coveredThrough?.iso)
        assertEquals(false, indices.items[1].available)

        val c = CalcFixtures.cases[0]
        val detailJSON = """{"id":"clc1","status":"COMPUTED","updatedAt":"2026-11-28T12:00:00.123Z","input":""" + c.input +
            ""","matter":null,"contact":{"id":"c1","name":"Maria"},"canManage":true,"lastResult":{"input":""" + c.input +
            ""","result":""" + c.result + ""","computedAt":"2026-10-15T17:30:45.123Z","indexVersions":{},"resultId":"r1"}}"""
        val detail = decode<CalcDetail>(detailJSON)
        assertEquals("texto exato para expectedUpdatedAt", "2026-11-28T12:00:00.123Z", detail.updatedAt)
        assertEquals(4, detail.input.items.size)
        assertEquals("COUNTING", detail.input.interest.kind)
        assertEquals("-12.34", detail.input.freeField?.value)
        assertEquals(false, detail.lastResult?.result?.summary?.grandTotalDisplay?.isEmpty())
        assertEquals("r1", detail.lastResult?.resultId)
        assertNotNull(detail.lastResult?.computedDate)
    }

    @Test
    fun encodesEnvelopeWithStringsAndExplicitNulls() {
        var input = CalcInput.defaults(LocalDate.of(2026, 11, 28))
        input = input.copy(
            items = listOf(CalcItemInput(seq = 9, date = d("2026-01-01"), value = "1000.00", description = "Principal"), CalcItemInput()),
            interest = CalcInterestRule.switching("COUNTING"),
        )
        val obj = CalcEnvelope(input, null, "c1", "2026-11-28T12:00:00.123Z").toJson().encoded().jsonObject
        assertTrue(obj["matterId"] is JsonNull)
        assertEquals("c1", obj["contactId"].stringValue)
        assertEquals("2026-11-28T12:00:00.123Z", obj["expectedUpdatedAt"].stringValue)
        val i = obj["input"]!!.jsonObject
        assertEquals("IPCA_15", i["index"].stringValue)
        assertTrue(i["freeField"] is JsonNull)
        val interest = i["interest"]!!.jsonObject
        assertEquals("número como texto: o motor recusa número JSON", "1", interest["ratePct"].stringValue)
        assertEquals("MONTH", interest["period"].stringValue)
        val items = i["items"]!!.jsonArray.map { it.jsonObject }
        assertEquals("a posição define a parcela", listOf(1, 2), items.map { it["seq"]!!.jsonPrimitive.intOrNull })
        assertEquals("1000.00", items[0]["value"].stringValue)
        assertTrue(items[1]["date"] is JsonNull)
        assertTrue(items[1]["value"] is JsonNull)
        assertNull("a identidade local não vai para a API", items[0]["localId"])
        assertNull(CalcInterestRule("LEGAL_RATE_TEMA1368").toJson().encoded()["ratePct"])
    }

    @Test
    fun generatesMonthlyItemsLikeTheWeb() {
        var input = CalcInput.defaults(LocalDate.of(2026, 11, 28))
        input = input.copy(items = listOf(CalcItemInput(date = d("2026-01-31"), value = "100", description = "Aluguel")))
        val out = input.generatingMonthlyItems(3)
        assertEquals(listOf("2026-01-31", "2026-02-28", "2026-03-31"), out.items.map { it.date?.iso })
        assertEquals(listOf("100", "100", "100"), out.items.map { it.value })
        assertEquals(3, out.items.map { it.localId }.toSet().size)
    }

    @Test
    fun engineErrorsBecomeFieldMessages() = runBlocking {
        val t = FakeServer()
        try {
            t.on("GET", "/auth/csrf", body = """{"csrfToken":"x"}""")
            t.on(
                "POST", "/calculations", status = 422,
                body = """{"error":{"code":"CALCULATION_INVALID","message":"Confira os dados do cálculo.","details":{"errors":[{"code":"NO_ITEMS","message":"Informe ao menos uma parcela com data."},{"code":"INVALID_NUMBER","message":"Valor numérico inválido.","seq":2,"field":"items.value"}]}}}""",
            )
            val service = CalculationsService(t.client())
            try {
                service.create(CalcEnvelope(CalcInput.defaults(CalcDates.todaySP()), null, null))
                fail("esperava erro")
            } catch (e: ApiError) {
                assertEquals("CALCULATION_INVALID", e.code)
                assertEquals("Informe ao menos uma parcela com data.", e.fieldMessages["errors.0"])
                assertEquals("Parcela 2: Valor numérico inválido.", e.fieldMessages["errors.1"])
            }
        } finally {
            t.shutdown()
        }
    }

    @Test
    fun serviceBuildsQueriesAndDownloads() = runBlocking {
        val t = FakeServer()
        try {
            t.on("GET", "/calculations", body = """{"items":[],"total":0,"offset":25,"limit":25}""")
            t.onBytes(
                "GET", "/calculations/c1/pdf", "%PDF-1.4".toByteArray(),
                mapOf("Content-Type" to "application/pdf", "Content-Disposition" to "attachment; filename*=UTF-8''C%C3%A1lculo%20-%2001-10-2026.pdf"),
            )
            val service = CalculationsService(t.client())
            service.list(CalculationsService.ListFilter(q = " ", status = "DRAFT", matterId = "m1"), offset = 25)
            val url = t.sent.last().requestUrl.toString()
            assertTrue(url, url.contains("status=DRAFT") && url.contains("matterId=m1") && url.contains("offset=25") && !url.contains("q="))
            val pdf = service.pdf("c1")
            assertEquals("Cálculo - 01-10-2026.pdf", pdf.fileName)
            assertTrue(pdf.isPDF)
        } finally {
            t.shutdown()
        }
    }

    // MARK: Planilha (memória de cálculo)

    @Test
    fun sheetMatchesTheWebPresentation() {
        for (c in CalcFixtures.cases) {
            val input = decode<CalcInput>(c.input)
            val result = decode<CalcResult>(c.result)
            val expected = decode<ExpectedSheet>(c.sheet)
            val sheet = CalcSheetBuilder.build(input, result, CalcFixtures.computedAt)
            assertEquals(c.name, expected.title, sheet.title)
            assertEquals(c.name, expected.description, sheet.description)
            assertEquals(c.name, expected.headerLines, sheet.headerLines)
            assertEquals(c.name, expected.columns.map { it.key }, sheet.columns.map { it.key })
            assertEquals(c.name, expected.columns.map { it.label }, sheet.columns.map { it.label })
            assertEquals(c.name, expected.rows.map { it.cells }, sheet.rows.map { it.cells })
            assertEquals(c.name, expected.rows.map { it.memo }, sheet.rows.map { it.memo })
            assertEquals(c.name, expected.rows.map { it.isPayment }, sheet.rows.map { it.isPayment })
            assertEquals(c.name, expected.totals, sheet.totals)
            assertEquals(c.name, expected.summary.map { it.label }, sheet.summary.map { it.label })
            assertEquals(c.name, expected.summary.map { it.sign }, sheet.summary.map { it.sign })
            assertEquals(c.name, expected.summary.map { it.value }, sheet.summary.map { it.value })
            assertEquals(c.name, expected.summary.map { it.emphasis }, sheet.summary.map { it.emphasis })
            assertEquals(c.name, expected.vertical.map { it.title }, sheet.vertical.map { it.title })
            assertEquals(
                c.name,
                expected.vertical.map { b -> b.lines.map { "${it.label}|${it.sign}|${it.value}" } },
                sheet.vertical.map { b -> b.lines.map { "${it.label}|${it.sign}|${it.value}" } },
            )
            assertEquals(c.name, expected.notes, sheet.notes)
        }
    }

    @Test
    fun moneyFactorAndDateFormats() {
        for ((input, money, brl) in CalcFixtures.money) {
            assertEquals(input, money, CalcDecimal.formatMoney(input))
            assertEquals(input, brl, CalcDecimal.formatBRL(input))
        }
        for ((input, out) in CalcFixtures.factor) assertEquals(input, out, CalcDecimal.formatFactor(input))
        for ((input, out) in CalcFixtures.dateTime) assertEquals(input, out, CalcFormat.dateTimeBR(input))
        assertEquals("1234.56", CalcDecimal.parseInput("1.234,56"))
        assertEquals("-0.50", CalcDecimal.parseInput("-0,50"))
        assertEquals("1234", CalcDecimal.parseInput("1.234"))
        assertEquals("1234.5", CalcDecimal.parseInput("1234.5"))
        assertEquals("10", CalcDecimal.parseInput("R$ 10"))
        assertNull(CalcDecimal.parseInput("abc"))
        assertNull(CalcDecimal.parseInput("-5", allowNegative = false))
        assertEquals("1.234,50", CalcDecimal.inputText("1234.5"))
        assertEquals("0,5", CalcDecimal.inputText("0.5", money = false))
    }

    // MARK: RGPS

    // Formato de `RgpsCalculationsService::view` (RgpsCalculationsTest).
    @Test
    fun decodesRgpsDetailListAndLibrary() {
        val detail = decode<RgpsDetail>(
            """
            {"id":"rg1","kind":"BENEFICIOS","kindLabel":"RGPS Benefícios","description":"Aposentadoria — Maria","status":"COMPUTED",
             "input":{"dataApuracao":"2026-11-28","dadosSegurado":{"nascimento":"1966-03-10","sexo":"F","tipo":"COMUM"},"opcoesContagem":{"especie":42},"periodosContribuicao":[]},
             "options":{"calcularRmi":true},"result":{"tempo":{"totais":{"simples":10800,"convertido":10800,"carencia":360,"idade":60.7}}},
             "messages":["Cálculo concluído."],"error":null,"permalinks":{"tempo":"https://fabrica.example/p/1","rmi":"javascript:alert(1)"},
             "pdfs":[{"part":"tempo","label":"Demonstrativo de tempo de contribuição","name":"tempo.pdf","pages":3,"size":12345}],
             "summary":{"label":"Tempo de contribuição","value":null},"matter":{"id":"m1","title":"Aposentadoria"},"contact":null,"canManage":true,
             "createdAt":"2026-11-27T10:00:00.000Z","updatedAt":"2026-11-28T10:00:00.456Z","queuedAt":"2026-11-28T10:00:01.000Z","computedAt":"2026-11-28T10:00:40.000Z"}
            """,
        )
        assertEquals("2026-11-28T10:00:00.456Z", detail.updatedAt)
        assertEquals(42, detail.input["opcoesContagem"]["especie"].intValue)
        assertEquals(true, detail.options.calcularRmi)
        assertEquals("só links https", mapOf("tempo" to "https://fabrica.example/p/1"), detail.permalinks)
        assertEquals(3, detail.pdfs.firstOrNull()?.pages)
        assertEquals("Calculado", detail.statusLabel)
        assertFalse(detail.isRunning)

        val empty = decode<RgpsDetail>("""{"id":"rg2","kind":"ATRASADOS","description":"","status":"QUEUED","input":[],"options":[],"result":null,"messages":[],"error":{"code":null,"message":"Na fila."},"permalinks":[],"pdfs":[],"summary":null,"matter":null,"contact":null,"canManage":false,"createdAt":"2026-11-27T10:00:00.000Z","updatedAt":"2026-11-28T10:00:00.000Z","queuedAt":null,"computedAt":null}""")
        assertTrue(empty.input.isEmpty())
        assertTrue(empty.isRunning)
        assertEquals("Na fila.", empty.error?.message)

        val list = decode<CalcOffsetPage<RgpsListItem>>("""{"items":[{"id":"rg1","kind":"VALOR_CAUSA","kindLabel":"Valor da causa (RGPS)","description":"X","status":"COMPUTED","summaryLabel":"Valor da causa","summaryValue":"84320.15","matter":null,"contact":null,"updatedAt":"2026-11-28T10:00:00.000Z","computedAt":null,"canManage":true}],"total":1,"offset":0,"limit":30}""")
        assertEquals("84320.15", list.items[0].summaryValue)

        val lib = decode<CalcOffsetPage<SavedCalcItem>>("""{"items":[{"id":"x1","type":"DEBT","typeLabel":"Atualização judicial","description":"Cobrança","status":"STALE","summaryLabel":"Total","summaryValue":"1000.00","matter":null,"contact":null,"updatedAt":"2026-11-28T10:00:00.000Z","canManage":true},{"id":"x1","type":"BENEFICIOS","typeLabel":"RGPS Benefícios","description":"","status":"FAILED","summaryLabel":null,"summaryValue":null,"matter":null,"contact":null,"updatedAt":"2026-11-28T09:00:00.000Z","canManage":false}],"total":2,"offset":0,"limit":30}""")
        assertNotEquals("mesmo id em tipos diferentes", lib.items[0].id, lib.items[1].id)
        assertEquals("Índices revisados — recalcule", lib.items[0].statusLabel)
        assertEquals("Falhou", lib.items[1].statusLabel)
        assertEquals("RGPS Benefícios", lib.items[1].typeName)
    }

    @Test
    fun decodesReadingsSpecialTimeAndStatus() {
        val running = decode<RgpsReading>("""{"state":"running"}""")
        assertEquals("running", running.state)
        val done = decode<RgpsReading>("""{"state":"done","result":{"dadosSegurado":{"nome":"Maria","nascimento":"1966-03-10"},"periodosContribuicao":[]},"messages":["Lido."]}""")
        assertEquals("Maria", done.result["dadosSegurado"]["nome"].stringValue)
        val status = decode<RgpsIntegrationStatus>("""{"active":false,"tables":true,"message":"A integração com a Fábrica de Cálculos está sem chave de API. Avise o administrador da plataforma."}""")
        assertFalse(status.active)
        val page = decode<RgpsSpecialTimePage>(
            """
            {"items":[{"entrada":{"id":"e1","decreto":{"titulo":"Decreto 3.048/1999","anexo":"Anexo IV","tipo":"AGENTE_NOCIVO","fonte":{"nome":"Planalto","url":"https://www.planalto.gov.br/x"}},
              "item":{"codigo":"1.0.1","nome":[{"texto":"Arsênio"}],"descricao":[{"texto":"Extração","revogado":"2003"}],"tempoMinimo":[{"texto":"25 anos"}]}},"termoCorrigido":"arsenio"}],
             "page":{"current":1,"last":3,"size":20,"count":41}}
            """,
        )
        assertEquals(3, page.page.last)
        val item = RgpsSpecialItem.from(page.items[0])!!
        assertEquals("1.0.1", item.code)
        assertEquals("Decreto 3.048/1999 · Anexo IV", item.decree)
        assertEquals("Agente nocivo", item.typeLabel)
        assertEquals("25 anos", item.minimumTime)
        assertEquals("Revogado: 2003", item.descriptions.firstOrNull()?.note)
        assertEquals("https://www.planalto.gov.br/x", item.sourceURL)
    }

    @Test
    fun rgpsSaveBodyEncodesObjectInput() {
        val body = RgpsSaveBody("ATRASADOS", "Teste", mapOf("beneficiosDevidos" to JsonArray(emptyList())), RgpsOptions(), null, null)
        val obj = body.toJson().encoded().jsonObject
        assertTrue(obj["input"] is JsonObject)
        assertTrue(obj["options"] is JsonObject)
        assertTrue(obj["matterId"] is JsonNull)
    }

    // MARK: RGPS Utilidades (casos de time.test.ts e simulators.test.ts)

    @Test
    fun days360AndIntervals() {
        assertEquals(30, RgpsTime.days360(d("1990-03-01"), d("1990-04-01")))
        assertEquals(360, RgpsTime.days360(d("2000-01-01"), d("2000-12-31")))
        assertEquals(30, RgpsTime.days360(d("2001-02-28"), d("2001-03-31")))
        assertEquals(27, RgpsTime.days360(d("2001-02-01"), d("2001-02-28")))
        assertEquals(358, RgpsTime.days360(d("2001-02-28"), d("2002-02-28")))
        assertEquals(360, RgpsTime.days360(d("2001-02-28"), d("2002-02-28"), RgpsDays360Method.US))
        assertEquals(360, RgpsTime.days360(d("2001-02-28"), d("2002-02-28"), RgpsDays360Method.EUROPEAN))
        assertEquals(365, RgpsTime.days360(d("2001-02-28"), d("2002-02-28"), RgpsDays360Method.ACTUAL))
        assertEquals(32, RgpsTime.days360(d("2001-02-28"), d("2001-03-31"), RgpsDays360Method.EUROPEAN))
        assertEquals("1a 0m 5d", RgpsTime.formatDuration(RgpsTime.days360(d("2001-02-28"), d("2002-02-28"), RgpsDays360Method.ACTUAL), full = true))
        assertEquals("0a 11m 28d", RgpsTime.formatDuration(RgpsTime.days360(d("2001-02-28"), d("2002-02-28")), full = true))
    }

    private fun ok(e: RgpsTime.Expression): RgpsTime.Expression.Ok = e as? RgpsTime.Expression.Ok ?: throw AssertionError("esperava sucesso: $e")

    @Test
    fun timeExpression() {
        val sum = ok(RgpsTime.parseExpression("3a 5m 3d + 10a 0m 4d")).days
        assertEquals(4837, sum)
        assertEquals("13a 5m 7d", RgpsTime.formatDuration(4837))
        assertEquals("4.837 dias", RgpsTime.formatDayCount(4837))
        assertEquals("11m 29d", RgpsTime.formatDuration(ok(RgpsTime.parseExpression("1a - 1d")).days))
        val negative = ok(RgpsTime.parseExpression("2m − 1a")).days
        assertEquals(-300, negative)
        assertEquals("-10m 0d", RgpsTime.formatDuration(-300))
        assertEquals("-1 dia", RgpsTime.formatDayCount(-1))
        val normalized = ok(RgpsTime.parseExpression("45d + 13m"))
        assertEquals(listOf("1m 15d", "1a 1m 0d"), normalized.terms.map { it.text })
        assertEquals("1a 2m 15d", RgpsTime.formatDuration(normalized.days))
        assertEquals(390, ok(RgpsTime.parseExpression("01/03/1990 a 01/04/1990 + 01/01/2000 a 31/12/2000")).days)
        for (bad in listOf("3x", "1a +", "31/02/2000 a 01/03/2000")) {
            if (RgpsTime.parseExpression(bad) is RgpsTime.Expression.Ok) fail(bad)
        }
        assertEquals("2024-02-29", RgpsTime.parseDateBR("29/02/2024")?.iso)
    }

    @Test
    fun specialConverter() {
        assertEquals(71, RgpsTime.specialFactorCents(RgpsCountKind.COMUM, RgpsCountKind.ESPECIAL_25, RgpsSex.MALE))
        assertEquals(140, RgpsTime.specialFactorCents(RgpsCountKind.ESPECIAL_25, RgpsCountKind.COMUM, RgpsSex.MALE))
        assertEquals(120, RgpsTime.specialFactorCents(RgpsCountKind.ESPECIAL_25, RgpsCountKind.COMUM, RgpsSex.FEMALE))
        assertEquals(233, RgpsTime.specialFactorCents(RgpsCountKind.ESPECIAL_15, RgpsCountKind.COMUM, RgpsSex.MALE))
        assertEquals(167, RgpsTime.specialFactorCents(RgpsCountKind.ESPECIAL_15, RgpsCountKind.ESPECIAL_25, RgpsSex.FEMALE))
        assertEquals(255, RgpsTime.convertDays(360, 71))
        assertEquals(7, RgpsTime.convertDays(11, 71))
        assertEquals(7, RgpsTime.convertDays(10, 71))
        assertEquals(18, RgpsTime.convertDays(15, 120))
        assertEquals(4, RgpsTime.convertDays(3, 140))
        assertEquals("1,40", RgpsTime.factorText(140))
    }

    @Test
    fun prescription() {
        val base = RgpsTime.PrescriptionInput(60, d("2015-01-10"), d("2023-05-10"), d("2023-06-15"))
        val r = RgpsTime.prescription(base).get()
        assertEquals(RgpsTime.PrescriptionStatus.PARTIAL, r.status)
        assertEquals("2018-06-15", r.cutoff.iso)
        assertEquals(
            listOf(
                "Prazo prescricional: 60 meses. Ajuizamento: 15/06/2023.",
                "Período prescrito: 10/01/2015 a 14/06/2018.",
                "Período não prescrito: 15/06/2018 a 10/05/2023.",
                "Data de corte na dívida: 15/06/2018.",
            ),
            r.memory,
        )
        var full = base.copy(interruption = d("2020-01-10"))
        assertEquals(RgpsTime.PrescriptionStatus.NONE, RgpsTime.prescription(full).get().status)
        assertEquals("2015-01-10", RgpsTime.prescription(full).get().cutoff.iso)
        full = full.copy(interruptionHalf = true)
        assertEquals("2018-06-15", RgpsTime.prescription(full).get().cutoff.iso)
        val s = RgpsTime.prescription(base.copy(suspensionStart = d("2021-01-01"))).get()
        assertEquals("2016-01-01", s.cutoff.iso)
        assertEquals("Suspensão: 01/01/2021 até o ajuizamento (15/06/2023), 895 dias, com efeito sobre a dívida.", s.memory.last())
        val late = RgpsTime.prescription(base.copy(lastDue = d("2024-12-10")))
        assertEquals("A última parcela não pode ser posterior ao ajuizamento.", (late as RgpsOutcome.Failure).message)
        val total = base.copy(filing = d("2030-06-15"), lastDue = d("2016-01-10"))
        assertEquals(RgpsTime.PrescriptionStatus.TOTAL, RgpsTime.prescription(total).get().status)
    }

    @Test
    fun tcSimulator() {
        val r = RgpsSimulators.simulateTc(
            RgpsSex.MALE, d("1960-05-10"), RgpsCountKind.COMUM, d("2026-11-24"),
            listOf(
                RgpsTcPeriod(d("2000-01-01"), d("2000-12-31"), "Empresa comum", RgpsCountKind.COMUM),
                RgpsTcPeriod(d("2000-07-01"), d("2001-06-30"), "Empresa especial", RgpsCountKind.ESPECIAL_25),
            ),
            d("2026-11-24"),
        ).get()
        assertEquals(listOf(540, 684, 18), listOf(r.simple, r.converted, r.grace))
        assertEquals(listOf(listOf(360, 180, 1), listOf(360, 504, 1)), r.rows.map { listOf(it.simple, it.converted, if (it.concurrent) 1 else 0) })
        assertEquals(listOf(66, 6, 14), listOf(r.age.years, r.age.months, r.age.days))

        val ec103 = RgpsSimulators.simulateTc(
            RgpsSex.FEMALE, d("1970-01-01"), RgpsCountKind.COMUM, d("2020-06-30"),
            listOf(RgpsTcPeriod(d("2019-01-01"), d("2021-12-31"), "Hospital", RgpsCountKind.ESPECIAL_25, countsForGrace = false)),
            d("2026-11-24"),
        ).get()
        assertEquals(listOf(540, 602, 0), listOf(ec103.simple, ec103.converted, ec103.grace))
        assertTrue(ec103.notes.any { it.contains("13/11/2019") })

        val bad = RgpsSimulators.simulateTc(RgpsSex.MALE, d("1960-01-01"), RgpsCountKind.COMUM, null, listOf(RgpsTcPeriod(d("2001-01-02"), d("2001-01-01"))), d("2026-11-24"))
        assertEquals("Período 1: o término é anterior ao início.", (bad as RgpsOutcome.Failure).message)
        val age = RgpsSimulators.ageAt(d("2000-02-29"), d("2026-02-28"))
        assertEquals(listOf(25, 11, 30), listOf(age.years, age.months, age.days))
    }

    @Test
    fun rmaSimulator() {
        val readjustments = listOf(
            RgpsSimulators.ReadjustmentRow("2023-02", null, 0.0323),
            RgpsSimulators.ReadjustmentRow("2024-01", 0.0371, 0.0477, "PORTARIA INTERMINISTERIAL MPS/MF Nº 2/2024"),
            RgpsSimulators.ReadjustmentRow("2025-01", 0.0477, 0.0477),
        )
        val limits = listOf(
            RgpsSimulators.LimitRow("2023-01", 1302.0, 7507.49),
            RgpsSimulators.LimitRow("2024-01", 1412.0, 7786.02),
            RgpsSimulators.LimitRow("2025-01", 1518.0, 8157.41),
        )
        val r = RgpsSimulators.projectRma(d("2023-02-15"), "2000.00", "2025-12", true, true, readjustments, limits).get()
        assertEquals(listOf("2024-01", "2025-01"), r.rows.map { it.competencia })
        assertEquals(listOf("3,23", "4,77"), r.rows.map { it.rate })
        assertEquals(0, r.rows[0].after.compareTo(BigDecimal("2064.60")))
        assertEquals(0, r.rows[1].after.compareTo(BigDecimal("2163.08")))
        assertEquals(0, r.rma.compareTo(BigDecimal("2163.08")))
        val floor = RgpsSimulators.projectRma(d("2023-02-15"), "1302", "2024-06", true, true, readjustments, limits).get()
        assertEquals(1, floor.rows.size)
        assertEquals(0, floor.rows[0].after.compareTo(BigDecimal(1412)))
        assertEquals("Proporcional à DIB em 02/2023; elevada ao salário mínimo", floor.rows[0].note)
        if (RgpsSimulators.projectRma(d("1990-01-01"), "1", "", true, true, readjustments, limits) is RgpsOutcome.Ok) fail()
        val row = RgpsSimulators.ReadjustmentRow.from(JsonObject(mapOf("competencia" to JsonPrimitive("2024-01"), "integral" to JsonPrimitive(0.0371), "proporcional" to JsonNull)))
        assertEquals(0.0371, row?.integral)
    }

    @Test
    fun patternsAndSalaries() {
        val text = "NB 123.456.789-0, CPF 123.456.789-09, competência 01/2020 e 13/2020, R$ 1.234,56"
        assertEquals(listOf("123.456.789-09"), RgpsPatterns.matches(RgpsPatterns.all[1].regex, text, unique = true))
        assertEquals(listOf("01/2020"), RgpsPatterns.matches(RgpsPatterns.all.first { it.key == "competencia" }.regex, text, unique = true))
        assertNull(RgpsPatterns.matches("([", text, unique = true))
        val (salaries, errors) = RgpsSalaries.parse("01/2020 2.500,00\n2020-02;2600.50\nlixo")
        assertEquals(2, salaries.size)
        assertEquals("2020-01", salaries[0]["competencia"].stringValue)
        assertEquals(2600.5, salaries[1]["valor"].doubleValue)
        assertEquals(listOf("Linha 3: use \"MM/AAAA valor\"."), errors)
        assertEquals("01/2020 2.500,00\n02/2020 2.600,50", RgpsSalaries.text(salaries))
    }
}
