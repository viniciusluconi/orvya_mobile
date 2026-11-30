package net.orvya.feature.activities

import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonElement
import net.orvya.feature.activities.data.ActivitiesService
import net.orvya.feature.activities.data.AlertCategory
import net.orvya.feature.activities.data.AlertListQuery
import net.orvya.feature.activities.data.AlertsService
import net.orvya.kit.ActivityType
import net.orvya.kit.Endpoint
import net.orvya.kit.Page
import net.orvya.kit.get
import net.orvya.kit.jsonObjectOf
import net.orvya.kit.stringValue
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test

/** Porte de `AlertsIntegrationTests.swift`: notificações contra o backend de testes. */
class AlertsIntegrationTest {
    private val teardown = Teardown()

    @After
    fun tearDown() = teardown.run()

    /** Uma tarefa atribuída ao colaborador gera o aviso; ele marca como lida, não lida e importante. */
    @Test
    fun assignedTaskCreatesAlertAndMarks() = runBlocking {
        val coordinator = IT.login()
        val collaborator = IT.login(IT.Account.COLLABORATOR)
        val acts = ActivitiesService(coordinator.client)
        val suffix = IT.uniqueSuffix()
        val item = ActivityIT.titleItem(acts, ActivityType.TASK, suffix)
        teardown.add { acts.deleteTitleItem(ActivityType.TASK, item.id) }
        val list = ActivityIT.defaultList(acts)
        val task = acts.create(ActivityIT.taskInput(item, list, collaborator.me.user.id))
        teardown.add { acts.delete(task.id) }

        val alerts = AlertsService(collaborator.client)
        val before = alerts.counts()
        val page = alerts.list(AlertListQuery(category = AlertCategory.TASK, read = AlertListQuery.ReadFilter.UNREAD, limit = 100))
        val alert = page.items.firstOrNull { it.link?.contains(task.id) == true }
        assertNotNull("o responsável recebe o aviso da tarefa", alert)
        alert!!
        assertEquals(AlertCategory.TASK, alert.categoryValue)
        assertTrue(alert.isUnread)
        assertEquals("/app/workspace?activity=${task.id}", alert.link)
        assertTrue(before.unread >= 1)
        assertTrue((before.byCategory["TASK"] ?: 0) >= 1)

        val read = alerts.markRead(alert.id, alert.createdAt)
        assertNotNull(read.readAt)
        assertEquals(before.unread - 1, alerts.counts().unread)
        assertTrue(alerts.list(AlertListQuery(category = AlertCategory.TASK, read = AlertListQuery.ReadFilter.READ, limit = 100)).items.any { it.id == alert.id })
        assertNull(alerts.markUnread(alert.id).readAt)

        assertTrue(alerts.setImportant(alert.id, true).important)
        assertTrue(alerts.list(AlertListQuery(importantOnly = true, read = AlertListQuery.ReadFilter.ALL, limit = 100)).items.any { it.id == alert.id })
        alerts.setImportant(alert.id, false)

        // Marcar todas como lidas vale para a aba (categoria) aberta.
        assertTrue(alerts.markAllRead(AlertCategory.TASK).updated >= 1)
        assertTrue(alerts.list(AlertListQuery(category = AlertCategory.TASK, read = AlertListQuery.ReadFilter.UNREAD)).items.isEmpty())
        alerts.markAllUnread(AlertCategory.TASK)
        assertTrue(alerts.list(AlertListQuery(category = AlertCategory.TASK, read = AlertListQuery.ReadFilter.UNREAD, limit = 100)).items.any { it.id == alert.id })
        alerts.markRead(alert.id)

        // O aviso é só do destinatário: outra pessoa (e outro escritório) recebe 404.
        assertApiError(404) { AlertsService(coordinator.client).markRead(alert.id) }
        val other = IT.login(IT.Account.OTHER_OFFICE)
        assertApiError(404) { AlertsService(other.client).setImportant(alert.id, true) }
    }

    @Test
    fun paginationAndCountsShape() = runBlocking {
        val alerts = AlertsService(IT.login().client)
        val counts = alerts.counts()
        assertEquals(AlertCategory.entries.map { it.raw }.toSet(), counts.byCategory.keys)
        assertEquals(counts.byCategory.values.sum(), counts.unread)
        val first = alerts.list(AlertListQuery(read = AlertListQuery.ReadFilter.ALL, limit = 1))
        first.nextCursor?.let { cursor ->
            val second = alerts.list(AlertListQuery(read = AlertListQuery.ReadFilter.ALL, limit = 1, cursor = cursor))
            assertNotEquals(first.items.firstOrNull()?.id, second.items.firstOrNull()?.id)
        }
        Unit
    }

    @Test
    fun matterHearingSuggestionsAreScopedToVisibleMatters() = runBlocking {
        val silva = IT.login()
        val matters: Page<JsonElement> = silva.client.send(Endpoint.post("/matters/search", jsonObjectOf("status" to "ALL")))
        val matterId = matters.items.firstOrNull()?.get("id").stringValue
        assumeTrue("seed sem processos", matterId != null)
        AlertsService(silva.client).matterSuggestions(matterId!!)
        val other = IT.login(IT.Account.OTHER_OFFICE)
        assertApiError(404) { AlertsService(other.client).matterSuggestions(matterId) }
    }
}
