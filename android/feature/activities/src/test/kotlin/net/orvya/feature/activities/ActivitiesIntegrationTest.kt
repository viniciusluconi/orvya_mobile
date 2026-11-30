package net.orvya.feature.activities

import java.net.HttpURLConnection
import java.net.URL
import java.util.UUID
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonElement
import net.orvya.feature.activities.data.ActivitiesService
import net.orvya.feature.activities.data.ActivityChecklistItem
import net.orvya.feature.activities.data.ActivityInput
import net.orvya.feature.activities.data.ActivityListQuery
import net.orvya.feature.activities.data.ActivityPermissions
import net.orvya.feature.activities.data.ActivityQuickPatch
import net.orvya.feature.activities.data.ActivityRecordInput
import net.orvya.feature.activities.data.ActivityReschedulePreset
import net.orvya.feature.activities.data.ActivityUploadFile
import net.orvya.kit.ActivityType
import net.orvya.kit.ApiError
import net.orvya.kit.Endpoint
import net.orvya.kit.LookupService
import net.orvya.kit.Page
import net.orvya.kit.canCompleteActivity
import net.orvya.kit.canCreateActivity
import net.orvya.kit.canEditActivity
import net.orvya.kit.get
import net.orvya.kit.jsonObjectOf
import net.orvya.kit.stringValue
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Assume.assumeTrue
import org.junit.Test

/** Porte de `ActivitiesIntegrationTests.swift`: fluxos de atividades contra o backend de testes (seed sintético). */
class ActivitiesIntegrationTest {
    private val teardown = Teardown()

    @After
    fun tearDown() = teardown.run()

    /** Exclui a atividade no fim do teste (vai para a lixeira, que o cron expurga). */
    private fun cleanUp(svc: ActivitiesService, id: String) = teardown.add { svc.delete(id) }

    @Test
    fun taskLifecycleWithVersionChecklistCommentsAttachmentsAndTrash() = runBlocking {
        val session = IT.login()
        val svc = ActivitiesService(session.client)
        val suffix = IT.uniqueSuffix()
        val item = ActivityIT.titleItem(svc, ActivityType.TASK, suffix)
        teardown.add { svc.deleteTitleItem(ActivityType.TASK, item.id) }

        val list = ActivityIT.defaultList(svc)
        val detail = svc.create(ActivityIT.taskInput(item, list, session.me.user.id))
        cleanUp(svc, detail.id)
        assertEquals("o título vem do item da tabela", item.name, detail.activity.title)
        assertEquals(ActivityType.TASK, detail.activity.type)
        assertTrue(detail.activity.isOpen)
        assertEquals(ActivityIT.today, detail.activity.dueDate)
        assertEquals(list.id, detail.activity.taskListId)
        assertTrue(detail.permissions.canEdit && detail.permissions.canDelete && detail.permissions.canComplete)

        // Lista da tarefa com busca.
        val page = svc.list(ActivityListQuery(taskListId = list.id, types = listOf(ActivityType.TASK), q = suffix))
        assertTrue(page.items.any { it.id == detail.id })

        // Edição com If-Match; a versão antiga é recusada.
        val edit = ActivityIT.taskInput(item, list, session.me.user.id).copy(priority = 3, description = "Observação editada $suffix")
        val edited = svc.update(detail.id, edit, detail.activity.version)
        assertEquals(3, edited.activity.priority)
        assertTrue(edited.activity.version > detail.activity.version)
        assertApiError(409, "VERSION_CONFLICT") { svc.update(detail.id, edit, detail.activity.version) }
        val notes = svc.updateDescription(detail.id, "Só as observações", edited.activity.version)
        assertEquals("Só as observações", notes.activity.description)

        // Ações rápidas e reagendamento.
        assertEquals(1, svc.quick(detail.id, ActivityQuickPatch(priority = 1)).activity.priority)
        assertEquals(ActivityIT.today.plusDays(1), svc.reschedule(detail.id, ActivityReschedulePreset.Tomorrow).activity.dueDate)
        assertNull("só a tarefa pode ficar sem data", svc.reschedule(detail.id, ActivityReschedulePreset.None).activity.dueDate)
        assertEquals(ActivityIT.today.plusDays(3), svc.reschedule(detail.id, ActivityIT.today.plusDays(3), null).activity.dueDate)

        // Checklist.
        val checklist = svc.addChecklist(detail.id, "Documentos", listOf(ActivityChecklistItem(text = "RG")))
        assertEquals(1, checklist.items.size)
        val withItem = svc.updateChecklist(detail.id, checklist.id, "Documentos", checklist.items + ActivityChecklistItem(text = "CPF"))
        assertEquals(2, withItem.items.size)
        assertFalse("o servidor dá id aos itens novos", withItem.items.any { it.id.isEmpty() })
        assertEquals(1, svc.toggleChecklistItem(detail.id, checklist.id, withItem.items[0].id, true).doneCount)
        assertEquals(1, svc.checklists(detail.id).size)
        svc.deleteChecklist(detail.id, checklist.id)
        assertTrue(svc.checklists(detail.id).isEmpty())

        // Comentário com menção e histórico.
        val members = LookupService(session.client).members()
        val mention = members.firstOrNull { it.userId != session.me.user.id && (it.status == null || it.status == "ACTIVE") }
        val comment = svc.addComment(detail.id, "Pode revisar? $suffix", listOfNotNull(mention?.userId))
        assertEquals("MANUAL", comment.kind)
        assertTrue(svc.comments(detail.id).any { it.id == comment.id })
        val history = svc.history(detail.id)
        assertFalse(history.isEmpty())
        assertTrue(history.all { it.kind == "AUTOMATIC" })

        // Anexo: enviar, baixar e excluir.
        val content = "Anexo de teste $suffix".toByteArray()
        val attachments = svc.uploadAttachments(detail.id, listOf(ActivityUploadFile("teste-$suffix.txt", content, "text/plain")))
        val attachment = attachments.firstOrNull { it.fileName == "teste-$suffix.txt" }
        assertNotNull(attachment)
        assertEquals(content.size, attachment!!.sizeBytes)
        val downloaded = svc.downloadAttachment(detail.id, attachment)
        assertArrayEquals(content, downloaded.data)
        assertEquals(attachment.fileName, downloaded.fileName)
        assertFalse(svc.deleteAttachment(detail.id, attachment.id).any { it.id == attachment.id })

        // Concluir (com documento e chave de idempotência), reabrir, cancelar.
        val doc = ActivityUploadFile("resultado-$suffix.txt", "ok".toByteArray(), "text/plain")
        val done = svc.complete(detail.id, "Concluída pelo teste", listOf(doc), UUID.randomUUID().toString())
        assertTrue(done.activity.isDone)
        assertEquals("Concluída pelo teste", done.activity.completionResult)
        assertEquals(session.me.user.id, done.activity.completedById)
        assertTrue(done.attachments.any { it.fileName == doc.name })
        val reopened = svc.reopen(detail.id)
        assertTrue(reopened.activity.isOpen)
        assertNull(reopened.activity.completedAt)
        val canceled = svc.cancel(detail.id, "Motivo do teste")
        assertTrue(canceled.activity.isCanceled)
        assertEquals("Motivo do teste", canceled.activity.completionResult)
        svc.reopen(detail.id)

        // Lixeira: excluir, aparecer na lixeira, restaurar.
        assertEquals(1, svc.delete(detail.id).deleted)
        assertApiError(404) { svc.detail(detail.id) }
        val trashed = svc.trash().items.firstOrNull { it.id == detail.id }
        assertNotNull(trashed)
        assertNotNull(trashed!!.purgeAt)
        assertNull(svc.restore(detail.id).activity.deletedAt)
        assertEquals(detail.id, svc.detail(detail.id).id)
    }

    @Test
    fun recurringEventEditFollowingAndDeleteFollowing() = runBlocking {
        val session = IT.login()
        val svc = ActivitiesService(session.client)
        val suffix = IT.uniqueSuffix()
        val item = ActivityIT.titleItem(svc, ActivityType.EVENT, suffix)
        teardown.add { svc.deleteTitleItem(ActivityType.EVENT, item.id) }

        val first = ActivityIT.today.plusDays(1)
        val input = ActivityInput(
            type = ActivityType.EVENT, title = item.name, titleItemId = item.id,
            startAt = ActivityIT.instant(first, 10), endAt = ActivityIT.instant(first, 11),
            responsibleId = session.me.user.id, modality = "PRESENCIAL", location = "Escritório",
            recurrenceRule = "WEEKLY", recurrenceUntil = first.plusDays(21), alertAmount = 2, alertUnit = "HOURS",
        )
        val root = svc.create(input)
        cleanUp(svc, root.id)
        assertEquals("WEEKLY", root.activity.recurrenceRule)
        assertEquals(root.id, root.seriesId)
        assertEquals("o servidor deriva o dia do início em São Paulo", first, root.activity.dueDate)

        val calendar = svc.calendar(ActivityListQuery(from = ActivityIT.today, to = first.plusDays(30), q = suffix, types = listOf(ActivityType.EVENT)))
        val series = calendar.items.filter { it.id == root.id || it.recurrenceParentId == root.id }.sortedBy { it.startAt }
        series.filter { it.id != root.id }.forEach { cleanUp(svc, it.id) }
        assertEquals("semanal por 21 dias: a raiz e mais 3 ocorrências", 4, series.size)
        assertEquals(false, calendar.truncated)

        // "Esta e as próximas": a 2ª ocorrência e as seguintes mudam; a raiz não.
        val second = svc.detail(series[1].id)
        svc.update(second.id, ActivityInput.editing(second.activity).copy(location = "Sala $suffix"), second.activity.version, following = true)
        assertEquals("Sala $suffix", svc.detail(series[2].id).activity.location)
        assertEquals("Escritório", svc.detail(root.id).activity.location)

        // Excluir a 3ª e as próximas encerra a série.
        assertEquals(2, svc.delete(series[2].id, following = true).deleted)
        assertApiError(404) { svc.detail(series[3].id) }
        svc.detail(series[1].id)
        Unit
    }

    @Test
    fun deadlineAndHearingValidationAndRecord() = runBlocking {
        val session = IT.login()
        val svc = ActivitiesService(session.client)
        val suffix = IT.uniqueSuffix()
        val item = ActivityIT.titleItem(svc, ActivityType.DEADLINE, suffix)
        teardown.add { svc.deleteTitleItem(ActivityType.DEADLINE, item.id) }

        // Prazo sem data: 422 com o campo.
        var input = ActivityInput(type = ActivityType.DEADLINE, title = item.name, titleItemId = item.id, responsibleId = session.me.user.id)
        try {
            svc.create(input)
            fail("prazo sem data limite deveria ser recusado")
        } catch (e: ApiError) {
            assertEquals(422, e.status)
            assertNotNull(e.fieldMessages["dueDate"])
        }
        // Sem título da tabela.
        assertApiError(422) { svc.create(input.copy(titleItemId = null, dueDate = ActivityIT.today.plusDays(5))) }

        input = input.copy(dueDate = ActivityIT.today.plusDays(5), alertAmount = 2, alertUnit = "DAYS")
        val deadline = svc.create(input)
        cleanUp(svc, deadline.id)
        assertEquals(ActivityIT.today.plusDays(5), deadline.activity.dueDate)
        assertNotNull(deadline.activity.alertAt)
        assertApiError(422, "DATE_REQUIRED") { svc.reschedule(deadline.id, ActivityReschedulePreset.None) }

        // Registro do processo (texto rico, data e hora).
        val matters: Page<JsonElement> = session.client.send(Endpoint.post("/matters/search", jsonObjectOf("status" to "ALL")))
        val matterId = matters.items.firstOrNull()?.get("id").stringValue
        assumeTrue("seed sem processos", matterId != null)
        val record = svc.createRecord(ActivityRecordInput("<p>Registro $suffix</p>", matterId!!, session.me.user.id, ActivityIT.today, "09:30"))
        cleanUp(svc, record.id)
        assertEquals(ActivityType.RECORD, record.activity.type)
        assertEquals("Registro $suffix", record.activity.title)
        val updated = svc.updateRecord(record.id, ActivityRecordInput("<p>Registro editado $suffix</p>", matterId, session.me.user.id, ActivityIT.today, null))
        assertTrue("registro sem hora fica como dia inteiro", updated.activity.allDay)
        assertApiError(403, "FORBIDDEN") { svc.complete(record.id, null) }
        assertApiError(422, "RECORD_READONLY") { svc.reschedule(record.id, ActivityReschedulePreset.Tomorrow) }
        val records = svc.list(ActivityListQuery(matterId = matterId, types = listOf(ActivityType.RECORD)))
        assertTrue(records.items.any { it.id == record.id })
    }

    @Test
    fun taskListsCrudAndReorder() = runBlocking {
        val session = IT.login(IT.Account.AUTONOMOUS)
        val svc = ActivitiesService(session.client)
        val tag = IT.uniqueSuffix().takeLast(12)
        val a = svc.createTaskList("Lista A $tag")
        val b = svc.createTaskList("Lista B $tag")
        teardown.add { svc.deleteTaskList(a.id) }
        teardown.add { svc.deleteTaskList(b.id) }
        assertFalse(a.isDefault)
        assertEquals("Renomeada $tag", svc.renameTaskList(a.id, "Renomeada $tag").name)
        val custom = svc.taskLists().filter { !it.isDefault }.map { it.id }
        val reordered = svc.reorderTaskLists(listOf(b.id, a.id) + custom.filter { it != a.id && it != b.id })
        val order = reordered.filter { !it.isDefault }.map { it.id }
        assertTrue(order.indexOf(b.id) < order.indexOf(a.id))
        val def = ActivityIT.defaultList(svc)
        assertApiError(422, "DEFAULT_LIST") { svc.deleteTaskList(def.id) }
        svc.deleteTaskList(a.id)
        assertFalse(svc.taskLists().any { it.id == a.id })
        // A lista é só de quem a criou.
        val other = IT.login()
        assertApiError(404) { ActivitiesService(other.client).renameTaskList(b.id, "x") }
    }

    @Test
    fun collaboratorPermissions() = runBlocking {
        val coordinator = IT.login()
        val svc = ActivitiesService(coordinator.client)
        val suffix = IT.uniqueSuffix()
        val item = ActivityIT.titleItem(svc, ActivityType.TASK, suffix)
        teardown.add { svc.deleteTitleItem(ActivityType.TASK, item.id) }
        val list = ActivityIT.defaultList(svc)
        val task = svc.create(ActivityIT.taskInput(item, list, coordinator.me.user.id))
        cleanUp(svc, task.id)

        val collaborator = IT.login(IT.Account.COLLABORATOR)
        val csvc = ActivitiesService(collaborator.client)
        // Vê (sem processo), mas não edita, não exclui nem conclui a tarefa de outra pessoa.
        val seen = csvc.detail(task.id)
        assertEquals(ActivityPermissions(canEdit = false, canDelete = false, canComplete = false), seen.permissions)
        val member = collaborator.me.membership!!
        assertFalse(member.canEditActivity(seen.activity.ref))
        assertFalse(member.canCompleteActivity(seen.activity.ref))
        assertApiError(403) { csvc.update(task.id, ActivityIT.taskInput(item, list, coordinator.me.user.id), seen.activity.version) }
        assertApiError(403) { csvc.complete(task.id, null) }
        assertApiError(403) { csvc.delete(task.id) }
        assertApiError(403) { csvc.quick(task.id, ActivityQuickPatch(priority = 2)) }
        // Comentar é permitido a quem vê.
        csvc.addComment(task.id, "Comentário do colaborador $suffix", emptyList())
        // Prazo e audiência: o perfil não cria.
        val deadline = ActivityInput(type = ActivityType.DEADLINE, title = "Prazo", titleItemId = item.id, responsibleId = collaborator.me.user.id, dueDate = ActivityIT.today)
        assertApiError(403) { csvc.create(deadline) }
        assertFalse(member.canCreateActivity(ActivityType.DEADLINE))
        assertApiError(403) { csvc.createTitleItem(ActivityType.HEARING, "Audiência $suffix", null) }
    }

    @Test
    fun otherOfficeCannotSeeSilvaActivity() = runBlocking {
        val silva = IT.login()
        val page = ActivitiesService(silva.client).list(ActivityListQuery(limit = 1))
        val id = page.items.firstOrNull()?.id
        assumeTrue("seed sem atividades", id != null)
        val other = ActivitiesService(IT.login(IT.Account.OTHER_OFFICE).client)
        assertApiError(404) { other.detail(id!!) }
        assertApiError(404) { other.comments(id!!) }
        assertApiError(404) { other.reopen(id!!) }
        assertApiError(404) { other.restore(id!!) }
        assertFalse(other.list(ActivityListQuery()).items.any { it.id == id })
    }

    @Test
    fun calendarRecentCommentsExportAndIcal() = runBlocking {
        val session = IT.login()
        val svc = ActivitiesService(session.client)
        val from = ActivityIT.today.withDayOfMonth(1)
        val q = ActivityListQuery(from = from, to = from.plusDays(40), status = "ALL")
        val cal = svc.calendar(q)
        assertFalse("o seed distribui atividades no mês corrente", cal.items.isEmpty())
        assertTrue("sem processo, os registros ficam de fora", cal.items.all { it.type != ActivityType.RECORD })
        val late = svc.calendar(ActivityListQuery(status = "OVERDUE"))
        assertTrue(late.items.all { it.isOpen && it.overdue })

        svc.recentComments()
        val sheet = svc.exportSpreadsheet(q)
        assertTrue(sheet.fileName.endsWith(".xlsx"))
        assertEquals("PK", String(sheet.data.copyOf(2)))

        val feed = svc.icalFeed()
        assertTrue(feed.webcalUrl.startsWith("webcal://"))
        fun publicFeed(url: String): Pair<Int, String> {
            val path = url.substring(url.indexOf("/api/v1/"))
            val conn = URL(IT.baseUrl.trimEnd('/') + path).openConnection() as HttpURLConnection
            return try {
                val status = conn.responseCode
                val body = if (status in 200..299) conn.inputStream.bufferedReader().readText() else ""
                status to body
            } finally {
                conn.disconnect()
            }
        }
        val (status, body) = publicFeed(feed.url)
        assertEquals(200, status)
        assertTrue(body.contains("BEGIN:VCALENDAR"))
        val rotated = svc.rotateIcalFeed()
        assertNotEquals(feed.url, rotated.url)
        assertEquals("o link anterior deixa de funcionar", 404, publicFeed(feed.url).first)
    }
}
