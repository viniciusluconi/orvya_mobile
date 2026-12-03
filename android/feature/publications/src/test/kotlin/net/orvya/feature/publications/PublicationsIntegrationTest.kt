package net.orvya.feature.publications

import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import net.orvya.feature.publications.data.PubTitleItem
import net.orvya.feature.publications.data.Publication
import net.orvya.feature.publications.data.PublicationActivityInput
import net.orvya.feature.publications.data.PublicationAssignInput
import net.orvya.feature.publications.data.PublicationImportItem
import net.orvya.feature.publications.data.PublicationImportPayload
import net.orvya.feature.publications.data.PublicationPeriod
import net.orvya.feature.publications.data.PublicationSearch
import net.orvya.feature.publications.data.PublicationSearchInput
import net.orvya.feature.publications.data.PublicationSearchScope
import net.orvya.feature.publications.data.PublicationStandaloneActivityInput
import net.orvya.feature.publications.data.PublicationStatus
import net.orvya.feature.publications.data.PublicationsService
import net.orvya.kit.ActivityType
import net.orvya.kit.ApiClient
import net.orvya.kit.Endpoint
import net.orvya.kit.Page
import net.orvya.kit.SaoPaulo
import net.orvya.kit.get
import net.orvya.kit.iso
import net.orvya.kit.jsonObjectOf
import net.orvya.kit.stringValue
import net.orvya.kit.todayIn
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Publicações contra o backend real (seed de demonstração: escritório Silva no plano Interno, com publicações e 2
 * pesquisas), porte de `PublicationsIntegrationTests.swift`. Cada teste importa as próprias publicações (conteúdo com
 * sufixo único) e as retira do app no fim.
 */
class PublicationsIntegrationTest {
    private val teardown = Teardown()

    @After
    fun tearDown() = teardown.run()

    private fun today(): String = todayIn(SaoPaulo).iso

    /** Importa publicações com o sufixo no texto e devolve-as na ordem da lista (mais recente primeiro). */
    private suspend fun importOwn(svc: PublicationsService, suffix: String, count: Int): List<Publication> {
        val items = (0 until count).map { i ->
            PublicationImportItem(
                publishedAt = today(),
                journal = "DJE-IT",
                content = "Intimação $suffix-$i: fica a parte autora intimada para, no prazo de 15 (quinze) dias, apresentar réplica à contestação.",
            )
        }
        val result = svc.importItems(items)
        assertEquals(count, result.imported)
        assertEquals(0, result.rejected)
        val page = svc.list(status = PublicationStatus.RECEIVED, query = suffix, limit = 100)
        assertEquals("as importadas aparecem em Recebidas pela busca do texto", count, page.items.size)
        // No fim, as que ainda estão abertas saem do app ("Não é do escritório").
        page.items.forEach { p -> teardown.add { runCatching { svc.exclude(p.id) } } }
        return page.items
    }

    private suspend fun firstMatterId(client: ApiClient): String {
        // Lista de processos do módulo Matters (filtros no corpo): os ativos, do último andamento.
        val page: Page<JsonElement> = client.send(Endpoint.post("/matters/search", jsonObjectOf("limit" to 5)))
        val id = page.items.firstOrNull()?.get("id")?.stringValue
        assertNotNull("o seed tem processos", id)
        return id!!
    }

    @Test
    fun countsAndListsDecodeForEveryTabAndPeriod() = runBlocking {
        val s = IT.login()
        val svc = PublicationsService(s.client)
        val counts = svc.counts()
        assertTrue("o seed cadastra pesquisas", counts.searches > 0)
        for (status in PublicationStatus.entries) {
            val page = svc.list(status = status, limit = 100)
            // Os testes de interface usam a mesma pilha: só compara quando nada mudou entre as duas leituras.
            val again = svc.counts()
            if (again.count(status) == counts.count(status)) {
                assertEquals("contador da aba ${status.raw}", counts.count(status), page.total)
            }
            assertTrue(page.items.all { it.status == status.raw })
            page.items.firstOrNull()?.let { first ->
                val detail = svc.detail(first.id)
                assertEquals(first.id, detail.id)
                assertNotNull("a página traz as atividades", detail.activities)
                // Os textos reais passam pelas regras de texto puro e de destaque sem erro.
                PubText.highlighted(PubText.plain(detail.content), null, true, androidx.compose.ui.graphics.Color.Red, androidx.compose.ui.graphics.Color.Blue)
            }
        }
        for (period in PublicationPeriod.entries) {
            val page = svc.list(status = PublicationStatus.RECEIVED, period = period, limit = 5)
            assertTrue(page.items.size <= 5)
        }
    }

    @Test
    fun importedPublicationIsTreatedDiscardedRestoredAndExcluded() = runBlocking {
        val s = IT.login()
        val svc = PublicationsService(s.client)
        val suffix = IT.uniqueSuffix()
        val own = importOwn(svc, suffix, 2)
        val a = own[0]
        val b = own[1]
        assertEquals("IMPORT", a.source)
        assertEquals("DJE-IT", a.journal)

        // Página: anterior e próxima na mesma lista, sugestões pelo texto.
        val detail = svc.detail(a.id)
        assertEquals(0, detail.activities?.size)
        assertNull(detail.search)
        val neighbors = svc.neighbors(a.id, PublicationStatus.RECEIVED, suffix)
        assertEquals(2, neighbors.total)
        assertEquals(1, neighbors.position)
        assertEquals(b.id, neighbors.nextId)
        val suggestions = svc.suggestions(a.id)
        assertTrue("\"prazo de 15 dias\" vira prazo sugerido", suggestions.any { it.type == "DEADLINE" && it.dueDate != null })

        // Dispensar → Dispensadas; restaurar → Recebidas; restaurar de novo é recusado.
        val discarded = svc.discard(a.id)
        assertEquals(PublicationStatus.REJECTED, discarded.statusValue)
        assertEquals(s.me.user.id, discarded.treatedById)
        val rejectedPage = svc.list(status = PublicationStatus.REJECTED, query = suffix)
        assertEquals(listOf(a.id), rejectedPage.items.map { it.id })
        val restored = svc.restore(a.id)
        assertEquals(PublicationStatus.RECEIVED, restored.statusValue)
        assertApiError(422, "PUBLICATION_NOT_REJECTED") { svc.restore(a.id) }

        // "Não é do escritório": some do app (página 404) e das listas.
        val excluded = svc.exclude(a.id)
        assertTrue(excluded.excluded)
        assertApiError(404) { svc.detail(a.id) }
        assertApiError(404) { svc.discard(a.id) }
        assertTrue(svc.exclude(b.id).excluded)
        val after = svc.list(status = PublicationStatus.RECEIVED, query = suffix)
        assertEquals(0, after.total)
    }

    @Test
    fun linkStandaloneActivityAssignAndComplete() = runBlocking {
        val s = IT.login()
        val svc = PublicationsService(s.client)
        val suffix = IT.uniqueSuffix()
        val own = importOwn(svc, suffix, 2)
        val matterId = firstMatterId(s.client)
        val me = s.me.user.id
        val today = todayIn(SaoPaulo)

        // Vincular sem concluir: continua em Recebidas, agora com o processo.
        val linked = svc.link(own[0].id, matterId)
        assertEquals(matterId, linked.matter?.id)
        assertEquals(PublicationStatus.RECEIVED, linked.statusValue)
        assertApiError(422) { svc.link(own[0].id, "inexistente") }

        // Atividade avulsa ligada à publicação (sem concluí-la), depois excluída.
        // O título vem da tabela do tipo: sem item, o servidor recusa (como o formulário do web exige).
        assertApiError(422) {
            svc.createActivity(
                PublicationStandaloneActivityInput(
                    type = ActivityType.DEADLINE.raw, title = "Réplica", titleItemId = "inexistente", dueDate = today.plusDays(20),
                    responsibleId = me, matterId = matterId, sourcePublicationId = own[0].id,
                ),
            )
        }
        val titles = svc.titleItems(ActivityType.DEADLINE)
        var createdTitle: PubTitleItem? = null
        if (titles.isEmpty()) {
            createdTitle = svc.createTitleItem(ActivityType.DEADLINE, "Réplica $suffix", null)
            val id = createdTitle.id
            teardown.add { s.client.execute(Endpoint.delete("/activity-title-items/DEADLINE/$id")) }
        }
        val title = titles.firstOrNull() ?: createdTitle!!
        assertEquals("DEADLINE", title.type)
        val activity = svc.createActivity(
            PublicationStandaloneActivityInput(
                type = ActivityType.DEADLINE.raw, title = title.name, titleItemId = title.id, description = "Criada a partir da publicação (teste).",
                dueDate = today.plusDays(20), responsibleId = me, matterId = matterId, sourcePublicationId = own[0].id,
            ),
        )
        teardown.add { runCatching { s.client.execute(Endpoint.delete("/activities/${activity.id}")) } }
        var detail = svc.detail(own[0].id)
        assertEquals(PublicationStatus.RECEIVED, detail.statusValue)
        assertEquals(1, detail.activitiesCount)
        assertEquals(listOf(activity.id), detail.activities?.map { it.id })
        assertEquals(ActivityType.DEADLINE, detail.activities?.first()?.activityType)
        assertEquals(today.plusDays(20), detail.activities?.first()?.dueDate)
        s.client.execute(Endpoint.delete("/activities/${activity.id}"))
        detail = svc.detail(own[0].id)
        assertEquals(0, detail.activitiesCount)

        // Tarefa avulsa usa a lista padrão da pessoa.
        val lists = svc.taskLists()
        assertTrue(lists.any { it.isDefault == true })

        // Validações da conclusão: prazo sem data e workflow inexistente.
        assertApiError(422) {
            svc.assign(own[0].id, PublicationAssignInput(matterId, listOf(PublicationActivityInput(ActivityType.DEADLINE, "Sem data", null, null, me))))
        }
        assertApiError(422) { svc.assign(own[0].id, PublicationAssignInput(matterId, workflowId = "inexistente")) }

        // Concluir no processo com um prazo revisado.
        val due = today.plusDays(15)
        val assigned = svc.assign(
            own[0].id,
            PublicationAssignInput(matterId, listOf(PublicationActivityInput(ActivityType.DEADLINE, "Réplica $suffix", due, null, me))),
        )
        assigned.createdActivities.forEach { c -> teardown.add { runCatching { s.client.execute(Endpoint.delete("/activities/${c.id}")) } } }
        assertEquals(PublicationStatus.ASSIGNED, assigned.publication.statusValue)
        assertEquals(matterId, assigned.publication.matter?.id)
        assertEquals(1, assigned.createdActivities.size)
        assertEquals(due, assigned.createdActivities.first().dueDate)
        assertApiError(409, "PUBLICATION_ALREADY_ASSIGNED") { svc.complete(own[0].id) }
        assertApiError(409, "PUBLICATION_ALREADY_ASSIGNED") { svc.exclude(own[0].id) }
        for (c in assigned.createdActivities) s.client.execute(Endpoint.delete("/activities/${c.id}"))

        // Concluir sem processo: só marca como tratada.
        val completed = svc.complete(own[1].id)
        assertEquals(PublicationStatus.ASSIGNED, completed.statusValue)
        assertNull(completed.matter)
        assertEquals(s.me.user.name, completed.treatedByName)
        val done = svc.list(status = PublicationStatus.ASSIGNED, query = suffix)
        assertEquals(own.map { it.id }.toSet(), done.items.map { it.id }.toSet())
    }

    @Test
    fun csvImportReportsRejectedLinesAndJsonValidation() = runBlocking {
        val s = IT.login()
        val svc = PublicationsService(s.client)
        val suffix = IT.uniqueSuffix()
        val csv = "data;diario;conteudo;cnj\n${today()};DJE-IT;\"Despacho $suffix: manifestem-se as partes no prazo comum de 5 (cinco) dias.\";\n20/10/2026;DJE-IT;curto;\n"
        val result = svc.importPublications(PublicationImportPayload.parse(csv))
        val page = svc.list(status = PublicationStatus.RECEIVED, query = suffix)
        page.items.forEach { p -> teardown.add { runCatching { svc.exclude(p.id) } } }
        assertEquals(1, result.imported)
        assertEquals(1, result.rejected)
        assertEquals(2, result.errors.firstOrNull()?.line)
        assertEquals(1, result.rejectedItems.size)
        // As recusadas voltam ao campo como JSON, que a própria importação aceita de novo.
        val back = PublicationImportPayload.parse(importPrettyJson(result.rejectedItems))
        assertTrue(back is PublicationImportPayload.Items)
        assertEquals(1, page.items.size)
        for (p in page.items) svc.exclude(p.id)

        // Lista JSON com item inválido: nada é gravado e o erro vem por item.
        val invalid = buildJsonObject {
            put("publishedAt", JsonPrimitive("data"))
            put("content", JsonPrimitive("curto"))
        }
        val e = assertApiError(422) { svc.importPublications(PublicationImportPayload.Items(listOf(invalid))) }
        assertFalse("$e ${e.fieldMessages}", PublicationImportPayload.lineErrors(e).isEmpty())
        assertApiError(422) { svc.importPublications(PublicationImportPayload.Csv("   \n")) }
        Unit
    }

    @Test
    fun publicationSearchesCrudAndValidation() = runBlocking {
        val s = IT.login()
        val svc = PublicationsService(s.client)
        val before = svc.searches()
        assertTrue(before.items.size >= 2)
        assertTrue(before.limitCount > 0)
        val name = "Pesquisa ${IT.uniqueSuffix()}"
        // Inativa: não consome o limite de nomes do plano.
        val input = PublicationSearchInput(
            name = name, homonymRisk = false, oabNumber = "123456", oabUf = "SP", cpf = null, scope = PublicationSearchScope.ONE_STATE.raw,
            states = listOf("SP"), recipientIds = listOf(s.me.user.id), isActive = false,
        )
        val created = svc.createSearch(input)
        teardown.add { runCatching { svc.deleteSearch(created.id) } }
        assertEquals(name, created.name)
        assertEquals(listOf("SP"), created.states)
        assertFalse(created.isActive)
        assertEquals(PublicationSearch.Situation.Inactive, created.situation())
        val edit = input.copy(name = "$name editada", scope = PublicationSearchScope.MANY_STATES.raw, states = listOf("SP", "RJ"))
        val updated = svc.updateSearch(created.id, edit)
        assertEquals("$name editada", updated.name)
        assertEquals(setOf("SP", "RJ"), updated.states.toSet())
        assertEquals(PublicationSearchScope.MANY_STATES, updated.scopeValue)
        val listed = svc.searches()
        assertTrue(listed.items.any { it.id == created.id })
        svc.deleteSearch(created.id)
        assertApiError(404) { svc.deleteSearch(created.id) }

        // Pessoa física sem OAB, um estado sem estado escolhido e sem destinatários.
        val invalid = PublicationSearchInput(
            name = "Ana", homonymRisk = true, oabNumber = null, oabUf = null, cpf = null, scope = PublicationSearchScope.ONE_STATE.raw,
            states = emptyList(), recipientIds = emptyList(), isActive = false,
        )
        val e = assertApiError(422) { svc.createSearch(invalid) }
        assertNotNull("${e.fieldMessages}", e.fieldMessages["recipientIds"])
    }

    @Test
    fun collaboratorHasNoAccessToPublications() = runBlocking {
        val s = IT.login(IT.Account.COLLABORATOR)
        val svc = PublicationsService(s.client)
        assertApiError(403) { svc.counts() }
        assertApiError(403) { svc.list() }
        assertApiError(403) { svc.searches() }
        assertApiError(403) { svc.importItems(listOf(PublicationImportItem(publishedAt = today(), content = "Conteúdo suficiente para importar."))) }
        Unit
    }

    @Test
    fun otherOfficeCannotReachSilvaPublications() = runBlocking {
        val silva = IT.login()
        // Uma publicação do seed (as importadas pelos testes podem ser tratadas por eles ao mesmo tempo).
        val page = PublicationsService(silva.client).list(status = PublicationStatus.RECEIVED, limit = 100)
        val seeded = page.items.firstOrNull { !(it.journal ?: "").startsWith("DJE-IT") && !(it.journal ?: "").startsWith("DJE-UI") }
        assertNotNull("o seed tem publicações recebidas", seeded)
        val id = seeded!!.id
        val other = IT.login(IT.Account.OTHER_OFFICE)
        val svc = PublicationsService(other.client)
        assertApiError(404) { svc.detail(id) }
        assertApiError(404) { svc.neighbors(id, PublicationStatus.RECEIVED) }
        assertApiError(404) { svc.suggestions(id) }
        assertApiError(404) { svc.discard(id) }
        assertApiError(404) { svc.exclude(id) }
        val theirs = svc.list(status = PublicationStatus.RECEIVED, limit = 100)
        assertFalse(theirs.items.any { it.id == id })
        // Continua intacta no escritório de origem.
        val still = PublicationsService(silva.client).detail(id)
        assertEquals(PublicationStatus.RECEIVED, still.statusValue)
    }
}

