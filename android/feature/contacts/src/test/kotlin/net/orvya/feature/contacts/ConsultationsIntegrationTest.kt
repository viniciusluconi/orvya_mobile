package net.orvya.feature.contacts

import java.time.Instant
import net.orvya.feature.contacts.data.ConsultationFilters
import net.orvya.feature.contacts.data.ConsultationHTML
import net.orvya.feature.contacts.data.ConsultationInput
import net.orvya.feature.contacts.data.ConsultationsService
import net.orvya.feature.contacts.data.ContactFilters
import net.orvya.feature.contacts.data.ContactsService
import net.orvya.kit.ApiClient
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Atendimentos contra o backend real (seed: 10 atendimentos do Silva com 1 a 3 registros cada). */
class ConsultationsIntegrationTest {
    /** Um cliente do seed para vincular (a criação marca os contatos como clientes; usamos quem já é). */
    private suspend fun someClientId(client: ApiClient): String =
        ContactsService(client).list(ContactFilters(isClient = ContactFilters.ClientFilter.CLIENT), limit = 1).items.first().id

    @Test
    fun fullFlowNotesCloseReopenConvertReportDelete() = integration {
        val s = IT.login()
        val svc = ConsultationsService(s.client)
        val clientId = someClientId(s.client)
        val subject = "Atendimento ${IT.uniqueSuffix()}"

        assertApiError(422) { svc.create(ConsultationInput(emptyList(), subject, noteHtml = "<p>x</p>")) }
        val created = svc.create(ConsultationInput(listOf(clientId), subject, noteHtml = ConsultationHTML.htmlFromPlainText("Primeiro registro\nCom duas linhas")))
        try {
            assertEquals(subject, created.subject)
            assertTrue(created.isActive)
            assertEquals(1, created.notes.size)
            assertTrue(created.notes[0].plainText, created.notes[0].plainText.startsWith("Primeiro registro"))
            assertTrue(created.notes[0].plainText, created.notes[0].plainText.endsWith("Com duas linhas"))
            assertEquals("sem responsável, fica quem criou", s.me.user.id, created.responsibleId)
            assertTrue(created.permissions.canEdit && created.permissions.canDelete)
            assertEquals(listOf(clientId), created.clients.map { it.id })

            val found = svc.list(ConsultationFilters(q = subject))
            assertEquals(listOf(created.id), found.items.map { it.id })
            assertTrue((found.grandTotal ?: 0) >= 1)
            assertTrue(svc.all(ConsultationFilters(clientId = clientId, status = ConsultationFilters.Status.ALL)).any { it.id == created.id })

            val occurred = Instant.now().minusSeconds(3600)
            val withNote = svc.addNote(created.id, "<p>Segundo <strong>registro</strong></p>", occurred)
            assertEquals(2, withNote.notes.size)
            val second = withNote.notes.first { it.plainText == "Segundo registro" }
            assertEquals(occurred.epochSecond.toDouble(), (second.occurredAt?.epochSecond ?: 0).toDouble(), 1.0)
            val edited = svc.updateNote(created.id, second.id, "<p>Segundo registro revisado</p>")
            assertTrue(edited.notes.any { it.plainText == "Segundo registro revisado" })
            assertApiError(422) { svc.addNote(created.id, "<p> </p>") }

            val afterDelete = svc.deleteNote(created.id, second.id)
            assertEquals(1, afterDelete.notes.size)
            assertApiError(422, "CONSULTATION_NEEDS_NOTE") { svc.deleteNote(created.id, afterDelete.notes[0].id) }

            assertEquals("$subject (editado)", svc.update(created.id, ConsultationInput(listOf(clientId), "$subject (editado)")).subject)

            val closed = svc.close(created.id)
            assertEquals("CLOSED", closed.status)
            assertNotNull(closed.closedAt)
            assertTrue("a lista padrão mostra só os ativos", svc.list(ConsultationFilters(q = subject)).items.isEmpty())
            assertEquals(listOf(created.id), svc.list(ConsultationFilters(q = subject, status = ConsultationFilters.Status.CLOSED)).items.map { it.id })
            assertTrue(svc.reopen(created.id).isActive)

            val conversion = svc.convert(created.id, "LAWSUIT")
            assertEquals(created.id, conversion.fromConsultationId)
            assertEquals("$subject (editado)", conversion.title)
            assertEquals(listOf(clientId), conversion.clients.map { it.id })
            assertTrue(conversion.notes ?: "", conversion.notes?.contains("Primeiro registro") == true)

            val report = svc.report(created.id)
            assertTrue(report.isPDF)
            assertTrue(report.fileName, report.fileName.startsWith("atendimento-"))
        } finally {
            runCatching { svc.delete(created.id) }
        }
        assertApiError(404) { svc.get(created.id) }
    }

    @Test
    fun collaboratorCannotEditOthersConsultationButCanAddNotes() = integration {
        val collaborator = IT.login(IT.Account.COLLABORATOR)
        val svc = ConsultationsService(collaborator.client)
        val page = svc.list(ConsultationFilters(status = ConsultationFilters.Status.ALL), limit = 50)
        val others = page.items.firstOrNull { !it.permissions.canEdit } ?: error("o seed tem atendimentos de outros responsáveis")
        assertFalse(others.permissions.canDelete)
        val detail = svc.get(others.id)
        assertApiError(403) { svc.update(others.id, ConsultationInput(detail.clientIds, detail.subject)) }
        assertApiError(403) { svc.close(others.id) }
        assertApiError(403) { svc.delete(others.id) }
        detail.notes.firstOrNull { !it.permissions.canEdit }?.let { foreign ->
            assertApiError(403) { svc.updateNote(others.id, foreign.id, "<p>x</p>") }
        }
        // Quem vê o atendimento registra; o próprio registro pode ser removido depois.
        val withNote = svc.addNote(others.id, "<p>Registro do colaborador ${IT.uniqueSuffix()}</p>")
        val mine = withNote.notes.first { it.authorId == collaborator.me.user.id && it.permissions.canDelete }
        svc.deleteNote(others.id, mine.id)
    }

    @Test
    fun otherOfficeCannotReachSilvaConsultation() = integration {
        val silva = IT.login()
        val id = ConsultationsService(silva.client).list(ConsultationFilters(status = ConsultationFilters.Status.ALL), limit = 1).items.first().id
        val svc = ConsultationsService(IT.login(IT.Account.OTHER_OFFICE).client)
        assertApiError(404) { svc.get(id) }
        assertApiError(404) { svc.addNote(id, "<p>x</p>") }
        assertApiError(404) { svc.close(id) }
        assertApiError(404) { svc.report(id) }
        assertApiError(404) { svc.delete(id) }
    }
}
