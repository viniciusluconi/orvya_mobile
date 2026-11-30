package net.orvya.feature.activities

import kotlinx.coroutines.runBlocking
import net.orvya.feature.activities.data.AlertCategory
import net.orvya.feature.activities.data.AlertCounts
import net.orvya.feature.activities.data.AlertItem
import net.orvya.feature.activities.data.AlertListQuery
import net.orvya.feature.activities.data.AlertsMatterHearingSuggestions
import net.orvya.feature.activities.data.AlertsService
import net.orvya.kit.OrvyaJson
import net.orvya.kit.Page
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Porte de `AlertsDecodingTests.swift`: respostas de `AlertsInboxService` decoradas com contexto e sugestões. */
class AlertsDecodingTest {
    private var server: FakeServer? = null

    @After
    fun tearDown() {
        server?.shutdown()
    }

    private val movementAlert = """
    {"id":"al1","tenantId":"t1","userId":"u1","category":"MOVEMENT","important":false,"title":"Novo andamento em 00012345620268260100",
     "body":"Audiência de conciliação designada para 10/12/2026 às 14:00.","link":"/app/matters/m1?tab=events&movementId=mv1",
     "readAt":null,"createdAt":"2026-11-28T12:00:00.000Z","movementMatterId":"m1","movementGroupKey":"g1","movementIds":["mv1"],
     "handledMovementIds":[],"matter":{"id":"m1","title":"Ana x Banco","cnjNumber":"00012345620268260100"},"contextLabel":null,
     "hearingSuggestions":[{"event":"SCHEDULED","title":"Audiência de conciliação","date":"2026-12-10","time":"14:00","previousDate":null,
       "previousTime":null,"modality":"VIRTUAL","meetingUrl":"https://meet.example.com/x","location":null,"courthouse":null,"courtRoom":null,
       "rule":"SCHEDULED/AGENDADA_PARA","confidence":0.9,"movementId":"mv1","action":"CREATE","activities":[],"excerpt":"Designo audiência…",
       "canApply":true,"feedback":null}]}
    """.trimIndent()

    @Test
    fun alertWithHearingSuggestion() {
        val a = decode<AlertItem>(movementAlert)
        assertTrue(a.isUnread)
        assertEquals(AlertCategory.MOVEMENT, a.categoryValue)
        assertEquals(1, a.hearingSuggestions.size)
        val s = a.hearingSuggestions.first()
        assertEquals("Criar audiência · 10/12/2026 · 14:00 · Virtual", s.summary)
        assertFalse(s.isLowConfidence)
        assertEquals("0001234-56.2026.8.26.0100 · Ana x Banco", a.contextText)
        assertEquals("Novo andamento em 0001234-56.2026.8.26.0100", AlertItem.formatText(a.title))
    }

    @Test
    fun applyingKeepsContextAndSuggestions() {
        val listed = decode<AlertItem>(movementAlert)
        // A resposta de marcar vem sem a decoração da lista.
        val server = decode<AlertItem>("""{"id":"al1","category":"MOVEMENT","important":true,"title":"Novo andamento","body":null,"link":null,"readAt":"2026-11-28T13:00:00.000Z","createdAt":"2026-11-28T12:00:00.000Z"}""")
        val merged = listed.applying(server)
        assertFalse(merged.isUnread)
        assertTrue(merged.important)
        assertEquals(1, merged.hearingSuggestions.size)
        assertEquals("m1", merged.matter?.id)
        assertEquals(listed.link, merged.link)
    }

    @Test
    fun plainAlertPageAndCounts() {
        val json = """{"items":[{"id":"al2","tenantId":"t1","userId":"u1","category":"TASK","important":true,"title":"Você é o responsável por uma tarefa","body":"Revisar minuta","link":"/app/workspace?activity=a1","readAt":"2026-11-28T13:00:00.000Z","createdAt":"2026-11-28T12:00:00.000Z","movementMatterId":null,"movementGroupKey":null,"movementIds":[],"handledMovementIds":[],"contextLabel":"Revisar minuta","matter":null}],"nextCursor":"eyJvIjozMH0","total":31}"""
        val page = decode<Page<AlertItem>>(json)
        assertEquals(31, page.total)
        assertEquals("eyJvIjozMH0", page.nextCursor)
        assertEquals("Revisar minuta", page.items.first().contextText)
        assertTrue(page.items.first().hearingSuggestions.isEmpty())
        val counts = decode<AlertCounts>("""{"unread":4,"important":1,"byCategory":{"PUBLICATION":0,"MOVEMENT":3,"TASK":1}}""")
        assertEquals(3, counts.byCategory["MOVEMENT"])
    }

    @Test
    fun matterSuggestionsList() {
        val json = """{"items":[{"event":"CANCELED","title":"Audiência","date":null,"time":null,"previousDate":null,"previousTime":null,"modality":null,"meetingUrl":null,"location":null,"courthouse":null,"courtRoom":null,"rule":"CANCELED/SEM_DATA","confidence":0.42,"movementId":"mv2","action":"CANCEL","activities":[{"id":"a9","title":"Audiência una","startAt":"2026-12-01T13:00:00.000Z","canApply":true}],"excerpt":null,"canApply":true,"feedback":null}]}"""
        val items = AlertsMatterHearingSuggestions.parse(OrvyaJson.parseToJsonElement(json))
        assertEquals("a9", items.first().activities.first().id)
        assertTrue(items.first().isLowConfidence)
        // O serviço também devolve um mapa por andamento ou lista vazia.
        val map = AlertsMatterHearingSuggestions.parse(OrvyaJson.parseToJsonElement("""{"items":{"mv3":{"movementId":"mv3","date":"2026-12-02"},"mv4":{"movementId":"mv4","date":"2026-12-05"}}}"""))
        assertEquals(listOf("mv4", "mv3"), map.map { it.movementId })
        assertTrue(AlertsMatterHearingSuggestions.parse(OrvyaJson.parseToJsonElement("""{"items":[]}""")).isEmpty())
    }

    @Test
    fun listQueryAndBulkBodies() = runBlocking {
        val q = AlertListQuery(category = AlertCategory.TASK, importantOnly = false, read = AlertListQuery.ReadFilter.READ, cursor = "abc")
        val items = q.queryItems
        assertEquals("TASK", items.first { it.first == "category" }.second)
        assertEquals("true", items.first { it.first == "read" }.second)
        assertNull(items.firstOrNull { it.first == "unread" })

        val s = FakeServer().also { server = it }
        s.on("POST", "/alerts/read-all", body = """{"updated":3}""")
        val r = AlertsService(s.client()).markAllRead(importantOnly = true)
        assertEquals(3, r.updated)
        assertEquals("""{"important":true}""", s.request("POST", "/alerts/read-all")!!.body.readUtf8())
    }
}
