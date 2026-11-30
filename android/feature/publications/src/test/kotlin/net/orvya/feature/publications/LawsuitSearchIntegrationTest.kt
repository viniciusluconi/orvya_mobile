package net.orvya.feature.publications

import java.util.UUID
import kotlinx.coroutines.runBlocking
import net.orvya.feature.publications.data.LawsuitSearch
import net.orvya.feature.publications.data.LawsuitSearchCNJ
import net.orvya.feature.publications.data.LawsuitSearchCreateInput
import net.orvya.feature.publications.data.LawsuitSearchGroup
import net.orvya.feature.publications.data.LawsuitSearchKind
import net.orvya.feature.publications.data.LawsuitSearchService
import net.orvya.feature.publications.data.LawsuitSearchStatusFilter
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test

/**
 * Monitor de buscas contra o backend real, porte de `LawsuitSearchIntegrationTests.swift`. O seed do escritório Silva cria,
 * pela coordenadora, buscas por CNJ e um lote pela OAB. As buscas criadas aqui são removidas no fim, e só são criadas
 * quando o motor de buscas da pilha é o de demonstração (nenhuma consulta real a tribunais).
 */
class LawsuitSearchIntegrationTest {
    private val teardown = Teardown()

    @After
    fun tearDown() = teardown.run()

    /** Número CNJ válido e único (justiça estadual, TJSP). */
    private fun randomCnj(): String {
        val n7 = "%07d".format((1_000_000..9_999_999).random())
        val year = "2024"
        val j = "8"
        val tr = "26"
        val origin = "0001"
        return n7 + LawsuitSearchCNJ.checkDigits(n7, year, j, tr, origin) + year + j + tr + origin
    }

    private suspend fun seededFinishedSearch(svc: LawsuitSearchService): LawsuitSearch {
        val page = svc.list(LawsuitSearchGroup.INDIVIDUAL, LawsuitSearchStatusFilter.NOT_FOUND, limit = 100)
        val found = page.items.firstOrNull { it.mode == "CNJ" && !it.isPaused }
        assertNotNull("o seed cria uma busca por CNJ não encontrada", found)
        return found!!
    }

    @Test
    fun quotaListsAndDetailsDecode() = runBlocking {
        val s = IT.login()
        val svc = LawsuitSearchService(s.client)
        val quota = svc.quota()
        assertTrue("o plano Interno tem vagas de monitoramento", quota.limitCount > 0)
        assertEquals(quota.available.toInt(), quota.remainingCount)
        for (group in LawsuitSearchGroup.entries) {
            val page = svc.list(group, limit = 100)
            assertEquals(minOf(page.total ?: 0, 100), page.items.size)
            if (group != LawsuitSearchGroup.LINKS) {
                page.items.forEach { assertTrue("a lista não traz os resultados", it.result.isEmpty()) }
            } else {
                assertTrue(page.items.all { it.isLink })
            }
            // As regras de tela leem os itens reais sem erro.
            page.items.forEach { it.situation; it.resultSummary; it.title }
        }
        val batch = svc.list(LawsuitSearchGroup.BATCH, limit = 10)
        val oab = batch.items.firstOrNull { it.mode == "OAB_BATCH" }
        assertNotNull("o seed cria uma busca pela OAB", oab)
        oab!!
        assertEquals(LawsuitSearchKind.OAB, oab.kind)
        assertNotNull(oab.oabNumber)
        val detail = svc.detail(oab.id, limit = 30)
        assertEquals(oab.id, detail.id)
        assertTrue(detail.result.size <= detail.resultCount)
        assertEquals((0 until detail.result.size).toList(), detail.result.map { it.resultIndex })
        detail.result.forEach { it.courtLabel; it.distributedOn; lawsuitNameCase(it.title) }
        val filtered = svc.list(LawsuitSearchGroup.BATCH, query = oab.oabNumber)
        assertTrue(filtered.items.any { it.id == oab.id })
        // Os vínculos de monitoramento também abrem pelo detalhe (id `monitoring:<id>`).
        svc.list(LawsuitSearchGroup.LINKS, limit = 1).items.firstOrNull()?.let { link ->
            val linkDetail = svc.detail(link.id, limit = 30)
            assertTrue(linkDetail.isLink)
        }
        Unit
    }

    @Test
    fun cnjSearchIsIdempotentPausableAndRemovable() = runBlocking {
        val s = IT.login()
        val svc = LawsuitSearchService(s.client)
        assumeTrue("Motor de buscas real: o teste não cria buscas em tribunais.", svc.quota().isDemo)
        val cnj = randomCnj()
        val key = UUID.randomUUID().toString()
        val created = svc.create(LawsuitSearchCreateInput.Cnj(listOf(cnj)), key)
        created.items.forEach { c -> teardown.add { runCatching { svc.remove(c.id) } } }
        assertEquals(1, created.items.size)
        assertEquals(LawsuitSearchGroup.INDIVIDUAL, created.resultsGroup)
        val id = created.items.first().id
        val replay = svc.create(LawsuitSearchCreateInput.Cnj(listOf(cnj)), key)
        assertEquals("a mesma chave devolve a mesma busca", listOf(id), replay.items.map { it.id })

        val detail = svc.detail(id)
        assertEquals("CNJ", detail.mode)
        assertEquals(cnj, detail.cnjNumber)
        assertEquals(BR.cnj(cnj), detail.title)
        assertEquals(true, detail.canManage)
        val listed = svc.list(LawsuitSearchGroup.INDIVIDUAL, query = cnj.take(12))
        assertTrue(listed.items.any { it.id == id })

        // A busca pode terminar antes do pedido de pausa: as duas respostas são as do servidor.
        try {
            val paused = svc.pause(id)
            assertTrue(paused.isPaused)
            assertTrue(paused.canResumeSearch)
            val pausedList = svc.list(LawsuitSearchGroup.INDIVIDUAL, LawsuitSearchStatusFilter.PAUSED, cnj.take(12))
            assertTrue(pausedList.items.any { it.id == id })
            assertApiError(409, "SEARCH_PAUSED") { svc.importResult(id, 0, false) }
            val resumed = svc.resume(id)
            assertFalse(resumed.isPaused)
        } catch (e: ApiError) {
            assertEquals("$e", "SEARCH_ALREADY_FINISHED", e.code)
        }

        svc.remove(id)
        assertApiError(404) { svc.detail(id) }
        assertApiError(404) { svc.remove(id) }
        assertApiError(409, "REQUEST_RESOURCE_REMOVED") { svc.create(LawsuitSearchCreateInput.Cnj(listOf(cnj)), key) }
        Unit
    }

    @Test
    fun validationAndRulesOnFinishedSearch() = runBlocking {
        val s = IT.login()
        val svc = LawsuitSearchService(s.client)
        // Recusadas pela validação: nenhuma busca é criada.
        assertApiError(422) { svc.create(LawsuitSearchCreateInput.Cnj(listOf("123"))) }
        assertApiError(422) { svc.create(LawsuitSearchCreateInput.Cnj(emptyList())) }
        assertApiError(422) { svc.create(LawsuitSearchCreateInput.Oab("1", "SP", emptyList())) }
        assertApiError(422) { svc.create(LawsuitSearchCreateInput.Cnj((0 until 41).map { randomCnj() })) }

        val finished = seededFinishedSearch(svc)
        assertFalse(finished.isPending)
        assertApiError(409, "SEARCH_ALREADY_FINISHED") { svc.retry(finished.id) }
        assertApiError(409, "SEARCH_ALREADY_FINISHED") { svc.pause(finished.id) }
        assertApiError(422, "MONITOR_RESULT_NOT_FOUND") { svc.importResult(finished.id, 9_999, false) }
        assertApiError(422, "MONITOR_NOTHING_TO_IMPORT") { svc.importBatch(finished.id, false, listOf(9_999), emptyList(), false) }
        assertApiError(422) { svc.importBatch(finished.id, false, emptyList(), emptyList(), false) }
        // Resumir uma busca que não está pausada não muda nada.
        val same = svc.resume(finished.id)
        assertEquals(finished.status, same.status)
        assertApiError(422, "MONITORING_SEPARATE") { svc.remove("monitoring:inexistente") }
        assertApiError(404) { svc.job("inexistente-${UUID.randomUUID()}") }
        Unit
    }

    @Test
    fun collaboratorSeesButCannotManageCoordinatorSearches() = runBlocking {
        val coordinator = IT.login()
        val target = seededFinishedSearch(LawsuitSearchService(coordinator.client))
        val s = IT.login(IT.Account.COLLABORATOR)
        val svc = LawsuitSearchService(s.client)
        val page = svc.list(LawsuitSearchGroup.INDIVIDUAL, limit = 100)
        val mine = page.items.firstOrNull { it.id == target.id }
        assertNotNull("a lista é do escritório inteiro", mine)
        assertEquals(false, mine!!.canManage)
        assertFalse(mine.canManageSearch)
        assertApiError(403) { svc.pause(target.id) }
        assertApiError(403) { svc.resume(target.id) }
        assertApiError(403) { svc.retry(target.id) }
        assertApiError(403) { svc.remove(target.id) }
        val still = LawsuitSearchService(coordinator.client).detail(target.id)
        assertEquals(target.id, still.id)
    }

    @Test
    fun otherOfficeCannotReachSilvaSearches() = runBlocking {
        val silva = IT.login()
        val target = seededFinishedSearch(LawsuitSearchService(silva.client))
        val other = IT.login(IT.Account.OTHER_OFFICE)
        val svc = LawsuitSearchService(other.client)
        assertApiError(404) { svc.detail(target.id) }
        assertApiError(404) { svc.pause(target.id) }
        assertApiError(404) { svc.retry(target.id) }
        assertApiError(404) { svc.remove(target.id) }
        assertApiError(404) { svc.importResult(target.id, 0, false) }
        val theirs = svc.list(LawsuitSearchGroup.INDIVIDUAL, limit = 100)
        assertFalse(theirs.items.any { it.id == target.id })
    }

    @Test
    fun catalogDecodesWhenTheSearchEngineAnswers() = runBlocking {
        val s = IT.login()
        val svc = LawsuitSearchService(s.client)
        try {
            val catalog = svc.catalog()
            for (m in catalog.items) {
                assertTrue(m.id.isNotEmpty())
                assertTrue(m.fields.all { it.name.isNotEmpty() })
            }
            catalog.sourceGroups
            catalog.oabModality
        } catch (e: ApiError) {
            // O catálogo vem do serviço de buscas (engine): fora do ar, o backend responde com erro do servidor.
            assertTrue("$e ${e.userMessage}", (e.status ?: 0) >= 500)
        }
        // O colaborador também consulta o catálogo (records.create vale para todos os perfis).
        val collaborator = IT.login(IT.Account.COLLABORATOR)
        try {
            LawsuitSearchService(collaborator.client).catalog()
        } catch (e: ApiError) {
            assertNotEquals("$e", 403, e.status)
        }
        Unit
    }
}
