package net.orvya.feature.activities

import java.time.Instant
import java.time.LocalDate
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import net.orvya.feature.activities.data.ActivitiesService
import net.orvya.feature.activities.data.Activity
import net.orvya.feature.activities.data.ActivityCalendarPage
import net.orvya.feature.activities.data.ActivityComment
import net.orvya.feature.activities.data.ActivityDetail
import net.orvya.feature.activities.data.ActivityHoliday
import net.orvya.feature.activities.data.ActivityIcalFeed
import net.orvya.feature.activities.data.ActivityInput
import net.orvya.feature.activities.data.ActivityListQuery
import net.orvya.feature.activities.data.ActivityPermissions
import net.orvya.feature.activities.data.ActivityQuickPatch
import net.orvya.feature.activities.data.ActivityRecentComment
import net.orvya.feature.activities.data.ActivityTaskList
import net.orvya.feature.activities.data.ActivityTitleCatalogItem
import net.orvya.feature.activities.data.ActivityUploadFile
import net.orvya.feature.activities.data.Patch
import net.orvya.kit.ActivityType
import net.orvya.kit.ApiError
import net.orvya.kit.OrvyaJson
import net.orvya.kit.Page
import net.orvya.kit.SaoPaulo
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

/** Respostas reais de `ActivitiesService::out`/`detail` (Eloquent `toArray` + campos calculados). */
object ActivityFixtures {
    val listItem = """
    {"id":"cmact0001","tenantId":"t1","type":"HEARING","title":"Audiência de conciliação","titleItemId":"ti1",
     "description":"Levar documentos.","status":"OPEN","priority":2,"startAt":"2026-12-10T17:00:00.000Z","endAt":"2026-12-10T18:30:00.000Z",
     "allDay":false,"dueDate":"2026-12-10","location":null,"modality":"VIRTUAL","courthouse":"Fórum Central","courtRoom":"Sala 4",
     "meetingUrl":"https://meet.example.com/abc","alertAmount":1,"alertUnit":"DAYS","alertAt":"2026-12-09T17:00:00.000Z","alertSentAt":null,
     "externalEmails":[],"responsibleId":null,"responsibleTeamId":"team1","createdById":"u1","taskListId":null,"matterId":"m1",
     "consultationId":null,"parentActivityId":null,"recurrenceRule":null,"recurrenceUntil":null,"recurrenceParentId":null,
     "sourcePublicationId":null,"sourceMovementId":null,"completedAt":null,"completedById":null,"completionResult":null,"version":3,
     "createdAt":"2026-11-20T12:00:00.000Z","updatedAt":"2026-11-21T12:00:00.000Z","deletedAt":null,"commentCount":2,"checklistCount":1,
     "responsibleTeam":{"id":"team1","name":"Trabalhista"},"matter":{"id":"m1","title":"Ana x Banco","type":"LAWSUIT","cnjNumber":"00012345620268260100"},
     "consultation":null,"participantIds":["u2","u3"],"overdue":false}
    """.trimIndent()

    val detail = """
    {"id":"cmact0002","tenantId":"t1","type":"TASK","title":"Revisar minuta do contrato","titleItemId":"ti9","description":null,
     "status":"DONE","priority":0,"startAt":null,"endAt":null,"allDay":false,"dueDate":"2026-11-27","location":null,"modality":null,
     "courthouse":null,"courtRoom":null,"meetingUrl":null,"alertAmount":null,"alertUnit":null,"alertAt":null,"alertSentAt":null,
     "externalEmails":[],"responsibleId":"u1","responsibleTeamId":null,"createdById":"u2","taskListId":"tl1","matterId":"m1",
     "consultationId":null,"parentActivityId":null,"recurrenceRule":null,"recurrenceUntil":null,"recurrenceParentId":null,
     "sourcePublicationId":null,"sourceMovementId":null,"completedAt":"2026-11-27T20:00:00.000Z","completedById":"u1",
     "completionResult":"Minuta enviada ao cliente.","version":5,"createdAt":"2026-11-01T09:00:00.000Z","updatedAt":"2026-11-27T20:00:00.000Z",
     "deletedAt":null,"commentCount":0,"checklistCount":1,"responsibleTeam":null,
     "matter":{"id":"m1","title":"Ana x Banco","type":"LAWSUIT","cnjNumber":null,"parties":[{"contactName":"Ana Souza","roleName":"Autor"},{"contactName":"Banco S.A.","roleName":"Réu"}]},
     "consultation":null,"participantIds":[],"overdue":false,
     "breadcrumbs":[{"id":"m1","title":"Ana x Banco","type":"LAWSUIT"}],
     "attachments":[{"id":"att1","fileName":"minuta.pdf","mimeType":"application/pdf","sizeBytes":20480,"createdAt":"2026-11-27T19:00:00.000Z"}],
     "permissions":{"canEdit":true,"canDelete":false,"canComplete":true},
     "checklists":[{"id":"ck1","tenantId":"t1","activityId":"cmact0002","title":"Documentos","items":[{"id":"i1","text":"RG","done":true},{"id":"i2","text":"CPF","done":false}],"createdAt":"2026-11-02T10:00:00.000Z"}],
     "children":[{"id":"cmact0003","tenantId":"t1","type":"DEADLINE","title":"Réplica","titleItemId":null,"description":null,"status":"OPEN","priority":3,
       "startAt":null,"endAt":null,"allDay":false,"dueDate":"2026-11-20","location":null,"modality":null,"courthouse":null,"courtRoom":null,
       "meetingUrl":null,"alertAmount":2,"alertUnit":"DAYS","alertAt":"2026-11-18T11:00:00.000Z","alertSentAt":"2026-11-18T11:00:00.000Z",
       "externalEmails":[],"responsibleId":"u1","responsibleTeamId":null,"createdById":"u1","taskListId":null,"matterId":"m1",
       "consultationId":null,"parentActivityId":"cmact0002","recurrenceRule":null,"recurrenceUntil":null,"recurrenceParentId":null,
       "sourcePublicationId":null,"sourceMovementId":null,"completedAt":null,"completedById":null,"completionResult":null,"version":1,
       "createdAt":"2026-11-02T10:00:00.000Z","updatedAt":"2026-11-02T10:00:00.000Z","deletedAt":null,"commentCount":0,"checklistCount":0,
       "responsibleTeam":null,"matter":{"id":"m1","title":"Ana x Banco","type":"LAWSUIT","cnjNumber":null},"consultation":null,
       "participantIds":[],"overdue":true,"permissions":{"canEdit":true,"canDelete":true,"canComplete":true}}],
     "seriesId":null}
    """.trimIndent()
}

/** Porte de `ActivitiesDecodingTests.swift`. */
class ActivitiesDecodingTest {
    private var server: FakeServer? = null

    @After
    fun tearDown() {
        server?.shutdown()
    }

    @Test
    fun listItemDecodes() {
        val a = decode<Activity>(ActivityFixtures.listItem)
        assertEquals(ActivityType.HEARING, a.type)
        assertEquals(LocalDate.of(2026, 12, 10), a.dueDate)
        assertEquals("Trabalhista", a.responsibleTeam?.name)
        assertEquals(listOf("u2", "u3"), a.participantIds)
        assertEquals("00012345620268260100", a.matter?.cnjNumber)
        assertEquals(3, a.version)
        assertTrue(a.hasScheduledTime)
        assertTrue(a.isOpen)
        assertFalse(a.isRecurring)
        assertNull(a.permissions)
        assertEquals(LocalDate.of(2026, 12, 10), a.scheduleDay(SaoPaulo))
        assertEquals("team1", a.ref.responsibleTeamId)
    }

    @Test
    fun detailDecodesExtrasAndChildren() {
        val d = decode<ActivityDetail>(ActivityFixtures.detail)
        assertEquals("cmact0002", d.id)
        assertEquals("Minuta enviada ao cliente.", d.activity.completionResult)
        assertTrue(d.activity.isDone)
        assertEquals(2, d.matterDetail?.parties?.size)
        assertEquals("LAWSUIT", d.breadcrumbs.first().type)
        assertEquals(20480, d.attachments.first().sizeBytes)
        assertEquals(ActivityPermissions(canEdit = true, canDelete = false, canComplete = true), d.permissions)
        assertEquals(1, d.checklists.first().doneCount)
        assertEquals(true, d.children.first().permissions?.canDelete)
        assertEquals(true, d.children.first().isLate)
        assertNull(d.seriesId)
    }

    @Test
    fun calendarPageAndTrash() {
        val cal = decode<ActivityCalendarPage>("""{"items":[${ActivityFixtures.listItem}],"nextCursor":null,"total":3200,"truncated":true}""")
        assertEquals(1, cal.items.size)
        assertEquals(true, cal.truncated)
        val withPurge = ActivityFixtures.listItem.replace(""""overdue":false}""", """"overdue":false,"purgeAt":"2026-12-28T10:00:00.000Z"}""")
        val trash = decode<Page<Activity>>("""{"items":[$withPurge],"nextCursor":null}""")
        assertNotNull(trash.items.first().purgeAt)
    }

    @Test
    fun commentsRecentListsTitlesAndIcal() {
        val comments = decode<List<ActivityComment>>("""[{"id":"c1","tenantId":"t1","activityId":"a1","matterId":null,"authorId":null,"kind":"AUTOMATIC","text":"Sistema criou a tarefa.","mentions":[],"createdAt":"2026-11-28T10:00:00.000Z","authorName":"Sistema"}]""")
        assertEquals("Sistema", comments.first().authorName)
        val recent = decode<List<ActivityRecentComment>>("""[{"id":"c2","tenantId":"t1","activityId":"a1","matterId":null,"authorId":"u2","kind":"MANUAL","text":"@Carla pode revisar?","mentions":["u1"],"createdAt":"2026-11-28T10:00:00.000Z","activity":{"id":"a1","title":"Réplica","type":"DEADLINE"},"authorName":"Rafael Costa","mentioned":true}]""")
        assertEquals(ActivityType.DEADLINE, recent.first().activity.type)
        assertTrue(recent.first().mentioned)
        val lists = decode<List<ActivityTaskList>>("""[{"id":"tl1","tenantId":"t1","ownerId":"u1","name":"Lista de tarefas","isDefault":true,"sortOrder":0,"openCount":4}]""")
        assertEquals(4, lists.first().openCount)
        val items = decode<List<ActivityTitleCatalogItem>>("""[{"id":"ti1","tenantId":"t1","type":"TASK","name":"Revisar minuta","defaultDescription":null,"createdAt":"2026-10-01T00:00:00.000Z","updatedAt":"2026-10-01T00:00:00.000Z"}]""")
        assertEquals("Revisar minuta", items.first().name)
        val holidays = decode<List<ActivityHoliday>>("""[{"id":"nat-2026-12-25","date":"2026-12-25","name":"Natal","scope":"NACIONAL","uf":null,"city":null,"isNational":true}]""")
        assertEquals(LocalDate.of(2026, 12, 25), holidays.first().date)
        val feed = decode<ActivityIcalFeed>("""{"url":"https://app.orvya.net/api/v1/ical/abc.ics","webcalUrl":"webcal://app.orvya.net/api/v1/ical/abc.ics"}""")
        assertTrue(feed.webcalUrl.startsWith("webcal://"))
    }

    @Test
    fun inputEncodesExplicitNullsAndInstants() {
        val input = ActivityInput(type = ActivityType.EVENT, title = "Reunião", startAt = Instant.ofEpochSecond(1_795_885_200), responsibleId = "u1")
        val json = input.toJson()
        assertEquals("EVENT", json["type"]?.jsonPrimitive?.content)
        assertEquals("2026-11-28T17:00:00.000Z", json["startAt"]?.jsonPrimitive?.content)
        assertTrue("a edição limpa campos com null explícito", json["dueDate"] is JsonNull)
        assertTrue(json["endAt"] is JsonNull)
        assertNull("origem ausente não vai no corpo", json["sourceMovementId"])
        assertEquals(JsonArray(emptyList()), json["participantIds"])
    }

    @Test
    fun quickPatchOmitsMissingAndSendsNull() {
        assertEquals("""{"dueDate":null}""", ActivityQuickPatch(dueDate = Patch.Clear).toJson().toString())
        assertEquals("""{"priority":3}""", ActivityQuickPatch(priority = 3).toJson().toString())
    }

    @Test
    fun listQueryItems() {
        val q = ActivityListQuery(
            types = listOf(ActivityType.TASK, ActivityType.DEADLINE),
            status = "OPEN",
            from = LocalDate.parse("2026-11-01"),
            people = listOf("u1", "u2"),
            q = "  réplica ",
        )
        val items = q.queryItems
        assertEquals("TASK,DEADLINE", items.first { it.first == "types" }.second)
        assertEquals("u1,u2", items.first { it.first == "people" }.second)
        assertEquals("réplica", items.first { it.first == "q" }.second)
        assertNull(items.firstOrNull { it.first == "roles" })
    }

    @Test
    fun updateSendsIfMatchAndScope() = runBlocking {
        val s = FakeServer().also { server = it }
        s.on("PUT", "/activities/cmact0002", body = ActivityFixtures.detail)
        val d = ActivitiesService(s.client()).update("cmact0002", ActivityInput(type = ActivityType.TASK, title = "x"), version = 5, following = true)
        assertEquals(5, d.activity.version)
        val req = s.request("PUT", "/activities/cmact0002")!!
        assertEquals("5", req.getHeader("If-Match"))
        assertEquals("scope=following", req.requestUrl!!.encodedQuery)
        val body = OrvyaJson.parseToJsonElement(req.body.readUtf8()).jsonObject
        assertNull("o tipo não muda na edição", body["type"])
    }

    @Test
    fun versionConflictIsReported() = runBlocking {
        val s = FakeServer().also { server = it }
        s.on(
            "PUT", "/activities/a1", status = 409,
            body = """{"error":{"code":"VERSION_CONFLICT","message":"Esta atividade foi alterada por outra pessoa. Recarregue para ver a versão mais recente.","details":{"version":7}}}""",
        )
        try {
            ActivitiesService(s.client()).updateDescription("a1", "x", 6)
            fail("deveria falhar")
        } catch (e: ApiError) {
            assertEquals(409, e.status)
            assertEquals("VERSION_CONFLICT", e.code)
        }
    }

    @Test
    fun completeWithFilesIsMultipartWithIdempotencyKey() = runBlocking {
        val s = FakeServer().also { server = it }
        s.on("POST", "/activities/a1/complete", body = ActivityFixtures.detail)
        s.on("POST", "/activities/a2/complete", body = ActivityFixtures.detail)
        val svc = ActivitiesService(s.client())
        svc.complete(
            "a1", "Feito", listOf(ActivityUploadFile("ata.pdf", "%PDF-1.4".toByteArray(), "application/pdf")),
            idempotencyKey = "8b0f6c1e-2f4a-4d7b-9a7e-1c2d3e4f5a6b",
        )
        svc.complete("a2", "  ")
        val multipart = s.request("POST", "/activities/a1/complete")!!
        assertEquals("8b0f6c1e-2f4a-4d7b-9a7e-1c2d3e4f5a6b", multipart.getHeader("Idempotency-Key"))
        assertTrue(multipart.getHeader("Content-Type")!!.startsWith("multipart/form-data"))
        val text = multipart.body.readUtf8()
        assertTrue(text.contains("""name="result""""))
        assertTrue(text.contains("""name="files"; filename="ata.pdf""""))
        assertEquals("{}", s.request("POST", "/activities/a2/complete")!!.body.readUtf8())
    }

    @Test
    fun deleteUsesScope() = runBlocking {
        val s = FakeServer().also { server = it }
        s.on("DELETE", "/activities/a1", body = """{"deleted":1}""")
        val r = ActivitiesService(s.client()).delete("a1")
        assertEquals(1, r.deleted)
        assertEquals("scope=this", s.request("DELETE", "/activities/a1")!!.requestUrl!!.encodedQuery)
    }

    @Test
    fun detailBodyIsAJsonObject() {
        // O detalhe também serve de corpo de teste: decodifica de novo a partir do objeto (sem perder a atividade).
        val d = decode<ActivityDetail>(ActivityFixtures.detail)
        val el = OrvyaJson.encodeToJsonElement(ActivityDetail.serializer(), d)
        assertTrue(el is JsonObject)
        assertEquals("cmact0002", (el as JsonObject)["id"]?.jsonPrimitive?.content)
    }
}
