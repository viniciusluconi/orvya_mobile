package net.orvya.feature.calculations

import java.time.LocalDate
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import net.orvya.feature.calculations.data.CalcEnvelope
import net.orvya.feature.calculations.data.CalcInput
import net.orvya.feature.calculations.data.CalcInterestRule
import net.orvya.feature.calculations.data.CalcItemInput
import net.orvya.feature.calculations.data.CalcSheetBuilder
import net.orvya.feature.calculations.data.CalculationsService
import net.orvya.feature.calculations.data.RgpsIntegrationStatus
import net.orvya.feature.calculations.data.RgpsOptions
import net.orvya.feature.calculations.data.RgpsSaveBody
import net.orvya.kit.ApiClient
import net.orvya.kit.ApiError
import net.orvya.kit.Endpoint
import net.orvya.kit.Page
import net.orvya.kit.get
import net.orvya.kit.intValue
import net.orvya.kit.jsonObjectOf
import net.orvya.kit.stringValue
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Assume.assumeTrue
import org.junit.Test

/** Executa `body` e, aconteça o que acontecer, a limpeza; o erro do corpo (se houver) volta depois dela. */
suspend fun withCleanup(body: suspend () -> Unit, cleanup: suspend () -> Unit) {
    var failure: Throwable? = null
    try {
        body()
    } catch (e: Throwable) {
        failure = e
    }
    runCatching { cleanup() }
    failure?.let { throw it }
}

/** Primeiro processo visível (pula sem processos no seed). */
suspend fun firstMatterId(client: ApiClient): String {
    val page = client.send<Page<JsonElement>>(Endpoint.post("/matters/search", jsonObjectOf("status" to "ALL")))
    val id = page.items.firstOrNull()?.get("id").stringValue
    assumeTrue("seed sem processos", id != null)
    return id!!
}

/** Entrada mínima que o motor calcula sem séries: sem correção, sem juros, uma parcela de R$ 1.000,00. */
fun calcSampleInput(description: String): CalcInput = CalcInput.defaults(LocalDate.of(2026, 10, 1)).copy(
    description = description,
    index = "NONE",
    interest = CalcInterestRule("NONE"),
    items = listOf(CalcItemInput(seq = 1, date = LocalDate.of(2026, 1, 1), value = "1000.00", description = "Principal")),
)

/** Porte de `CalculationsIntegrationTests.swift`. */
class CalculationsIntegrationTest {
    @Test
    fun debtCalculationFullFlow() = integration {
        val s = IT.login(IT.Account.COORDINATOR)
        val svc = CalculationsService(s.client)
        val name = "Cálculo ${IT.uniqueSuffix()}"

        val indices = svc.indices()
        assertEquals(13, indices.size)
        assertEquals("NONE", indices.last().code)

        val id = svc.create(CalcEnvelope(calcSampleInput(name), null, null))
        val created = mutableListOf(id)
        var documentId: String? = null
        withCleanup({
            val draft = svc.get(id)
            assertEquals("DRAFT", draft.status)
            assertNull(draft.lastResult)
            assertTrue(draft.canManage)
            assertApiError(409, "CALCULATION_DRAFT") { svc.pdf(id) }

            val run = svc.run(id)
            assertEquals("1000.00", run.result.summary.grandTotalDisplay)
            assertNotNull(run.resultId)
            val computed = svc.get(id)
            assertEquals("COMPUTED", computed.status)
            val last = computed.lastResult!!
            val sheet = CalcSheetBuilder.build(last.input, last.result, last.computedAt)
            assertEquals("R$ 1.000,00", sheet.summary.last().value)

            val pdf = svc.pdf(id)
            assertTrue(pdf.isPDF)
            assertTrue(pdf.fileName, pdf.fileName.endsWith(".pdf"))

            // Lista com busca e filtro.
            val found = svc.list(CalculationsService.ListFilter(q = name))
            assertEquals(listOf(id), found.items.map { it.id })
            assertEquals("1000.00", found.items.first().grandTotalDisplay)
            assertEquals(0, svc.list(CalculationsService.ListFilter(q = name, status = "DRAFT")).total)

            // Duplicar, editar com a versão e recusar versão antiga.
            val copy = svc.duplicate(id)
            created += copy
            val copyDetail = svc.get(copy)
            assertEquals("DRAFT", copyDetail.status)
            assertEquals("$name (cópia)", copyDetail.input.description)
            val edited = copyDetail.input.copy(
                description = "$name editado",
                items = copyDetail.input.items + CalcItemInput(date = LocalDate.of(2026, 2, 1), value = "-100.00", description = "Pagamento"),
            )
            svc.update(copy, CalcEnvelope(edited, null, null, copyDetail.updatedAt))
            val afterEdit = svc.get(copy)
            assertEquals(2, afterEdit.input.items.size)
            assertEquals("-100.00", afterEdit.input.items[1].value)
            assertApiError(409, "CALCULATION_CHANGED") { svc.update(copy, CalcEnvelope(edited, null, null, copyDetail.updatedAt)) }
            assertEquals("900.00", svc.run(copy).result.summary.grandTotalDisplay)

            // Erros do motor chegam como mensagens por parcela.
            val invalid = calcSampleInput(name).copy(items = listOf(CalcItemInput(seq = 1, date = null, value = "10.00")))
            try {
                svc.create(CalcEnvelope(invalid, null, null))
                fail("o motor deveria recusar")
            } catch (e: ApiError) {
                assertEquals("CALCULATION_INVALID", e.code)
                assertFalse(e.fieldMessages.isEmpty())
            }

            // Salvar em Documentos.
            documentId = svc.savePdf(id)
            assertNotNull(documentId)
        }, {
            documentId?.let { runCatching { s.client.execute(Endpoint.delete("/documents/$it")) } }
            created.forEach { runCatching { svc.delete(it) } }
        })
        created.forEach { c -> assertApiError(404) { svc.get(c) } }
    }

    @Test
    fun collaboratorReadsButCannotManageAnotherAuthorsCalculation() = integration {
        val owner = CalculationsService(IT.login(IT.Account.COORDINATOR).client)
        val id = owner.create(CalcEnvelope(calcSampleInput("Permissão ${IT.uniqueSuffix()}"), null, null))
        var copy: String? = null
        val other = CalculationsService(IT.login(IT.Account.COLLABORATOR).client)
        withCleanup({
            val seen = other.get(id)
            assertFalse(seen.canManage)
            assertApiError(403) { other.update(id, CalcEnvelope(seen.input, null, null)) }
            assertApiError(403) { other.run(id) }
            assertApiError(403) { other.delete(id) }
            // Duplicar cria uma cópia da própria pessoa, que ela pode gerenciar.
            copy = other.duplicate(id)
            assertTrue(other.get(copy!!).canManage)
        }, {
            copy?.let { runCatching { other.delete(it) } }
            runCatching { owner.delete(id) }
        })
    }

    @Test
    fun otherOfficeCannotSeeTheCalculation() = integration {
        val svc = CalculationsService(IT.login(IT.Account.COORDINATOR).client)
        val name = "Isolamento ${IT.uniqueSuffix()}"
        val id = svc.create(CalcEnvelope(calcSampleInput(name), null, null))
        withCleanup({
            svc.run(id)
            val theirs = CalculationsService(IT.login(IT.Account.OTHER_OFFICE).client)
            assertApiError(404) { theirs.get(id) }
            assertApiError(404) { theirs.run(id) }
            assertApiError(404) { theirs.duplicate(id) }
            assertApiError(404) { theirs.pdf(id) }
            assertApiError(404) { theirs.delete(id) }
            assertEquals(0, theirs.list(CalculationsService.ListFilter(q = name)).total)
        }, {
            runCatching { svc.delete(id) }
        })
    }

    private suspend fun rgpsStatusOrSkip(svc: CalculationsService, message: String): RgpsIntegrationStatus = try {
        svc.rgpsStatus()
    } catch (e: ApiError) {
        assumeTrue(message, e.code != "FEATURE_DISABLED")
        throw e
    }

    @Test
    fun rgpsCalculationFlowAndPermissions() = integration {
        val svc = CalculationsService(IT.login(IT.Account.COORDINATOR).client)
        val status = rgpsStatusOrSkip(svc, "Cálculos previdenciários desligados para o escritório de demonstração.")
        val name = "RGPS ${IT.uniqueSuffix()}"
        val input: Map<String, JsonElement> = mapOf(
            "dataApuracao" to JsonPrimitive("2026-11-28"),
            "der" to JsonNull,
            "dadosSegurado" to JsonObject(mapOf("nascimento" to JsonPrimitive("1966-03-10"), "sexo" to JsonPrimitive("F"), "tipo" to JsonPrimitive("COMUM"))),
            "opcoesContagem" to JsonObject(mapOf("especie" to JsonPrimitive(42))),
            "periodosContribuicao" to JsonArray(
                listOf(
                    JsonObject(
                        mapOf(
                            "dataInicial" to JsonPrimitive("1990-01-01"), "dataFinal" to JsonPrimitive("2020-12-31"), "descricao" to JsonPrimitive("Empresa"),
                            "formaContagem" to JsonPrimitive("COMUM"), "naturezaVinculo" to JsonPrimitive("EMPREGADO"), "motivoContagem" to JsonPrimitive("NAO_DEFINIDO"),
                            "contarCarencia" to JsonPrimitive(true), "prioritario" to JsonPrimitive(false), "salarios" to JsonArray(emptyList()),
                        ),
                    ),
                ),
            ),
            "periodosPcd" to JsonArray(emptyList()),
            "processo" to JsonObject(emptyMap()),
        )
        val id = svc.rgpsCreate(RgpsSaveBody("BENEFICIOS", name, input, RgpsOptions(calcularRmi = true), null, null))
        val created = mutableListOf(id)
        withCleanup({
            val detail = svc.rgpsGet(id)
            assertEquals("DRAFT", detail.status)
            assertEquals("BENEFICIOS", detail.kind)
            assertEquals(42, detail.input["opcoesContagem"]["especie"].intValue)
            assertEquals(true, detail.options.calcularRmi)
            assertTrue(detail.canManage)

            val changed = detail.input + ("der" to JsonPrimitive("2026-11-01"))
            svc.rgpsUpdate(id, RgpsSaveBody("BENEFICIOS", name, changed, detail.options, null, null, detail.updatedAt))
            assertApiError(409, "CALCULATION_CHANGED") {
                svc.rgpsUpdate(id, RgpsSaveBody("BENEFICIOS", name, changed, detail.options, null, null, detail.updatedAt))
            }
            assertApiError(422) { svc.rgpsUpdate(id, RgpsSaveBody("ATRASADOS", name, changed, detail.options, null, null)) }

            assertEquals(listOf(id), svc.rgpsList(CalculationsService.RgpsListFilter(q = name, kind = "BENEFICIOS")).items.map { it.id })
            assertEquals(listOf("BENEFICIOS"), svc.library(CalculationsService.LibraryFilter(q = name)).items.map { it.type })

            val copy = svc.rgpsDuplicate(id)
            created += copy
            val copyDetail = svc.rgpsGet(copy)
            assertEquals("$name (cópia)", copyDetail.description)
            assertEquals("DRAFT", copyDetail.status)

            if (!status.active) assertApiError(422, "RGPS_INTEGRATION_OFF") { svc.rgpsRun(id) }
            assertApiError(404) { svc.rgpsPdf(id, "tempo") }

            val collaborator = CalculationsService(IT.login(IT.Account.COLLABORATOR).client)
            assertFalse(collaborator.rgpsGet(id).canManage)
            assertApiError(403) { collaborator.rgpsDelete(id) }

            val oliveira = CalculationsService(IT.login(IT.Account.OTHER_OFFICE).client)
            assertApiError(404) { oliveira.rgpsGet(id) }
            assertApiError(404) { oliveira.rgpsDelete(id) }
        }, {
            created.forEach { runCatching { svc.rgpsDelete(it) } }
        })
        assertApiError(404) { svc.rgpsGet(id) }
    }

    @Test
    fun pdfSplitterReturnsTheRequestedPages() = integration {
        val svc = CalculationsService(IT.login(IT.Account.COORDINATOR).client)
        rgpsStatusOrSkip(svc, "Utilidades RGPS desligadas para o escritório de demonstração.")
        // Um PDF real do Orvya: a memória de um cálculo.
        val id = svc.create(CalcEnvelope(calcSampleInput("Segmentador ${IT.uniqueSuffix()}"), null, null))
        withCleanup({
            svc.run(id)
            val pdf = svc.pdf(id)
            val part = svc.splitPdf("calculo.pdf", pdf.data, "1")
            assertTrue(part.mimeType, part.isPDF)
            assertApiError(422) { svc.splitPdf("calculo.pdf", pdf.data, "abc") }
        }, {
            runCatching { svc.delete(id) }
        })
    }
}
