package net.orvya.feature.contacts

import java.time.LocalDate
import java.util.UUID
import net.orvya.feature.contacts.data.Contact
import net.orvya.feature.contacts.data.ContactAddress
import net.orvya.feature.contacts.data.ContactBankAccount
import net.orvya.feature.contacts.data.ContactBatchAction
import net.orvya.feature.contacts.data.ContactDocuments
import net.orvya.feature.contacts.data.ContactEmail
import net.orvya.feature.contacts.data.ContactFilters
import net.orvya.feature.contacts.data.ContactInput
import net.orvya.feature.contacts.data.ContactPhone
import net.orvya.feature.contacts.data.ContactsService
import net.orvya.kit.ApiError
import net.orvya.kit.iso
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

/** Contatos contra o backend real (seed: 40 contatos do escritório Silva criados pela coordenadora). */
class ContactsIntegrationTest {
    private fun newInput(name: String) = ContactInput(
        name = name,
        isClient = false,
        phones = listOf(ContactPhone(type = "MOBILE_BUSINESS", number = "(11) 98888-7777")),
        emails = listOf(ContactEmail(type = "BUSINESS", address = "${name.replace(" ", ".")}@exemplo.com.br")),
        addresses = listOf(ContactAddress(zipCode = "01310-100", street = "Av. Paulista", number = "1000", district = "Bela Vista", city = "São Paulo", state = "SP")),
        documents = ContactDocuments(cpf = "529.982.247-25"),
        birthDate = LocalDate.of(1985, 3, 10),
    )

    @Test
    fun fullFlowCreateReadEditNotificationsBatchDelete() = integration {
        val s = IT.login()
        val svc = ContactsService(s.client)
        val name = "Contato ${IT.uniqueSuffix()}"
        val input = newInput(name)
        val key = UUID.randomUUID().toString()

        val created = svc.create(input, key)
        try {
            // O servidor padroniza a caixa dos nomes próprios: compara sem diferenciar.
            assertEquals(name.lowercase(), created.name.lowercase())
            assertEquals(true, created.canEdit)
            assertEquals("CPF gravado só com dígitos", "52998224725", created.documents.cpf)
            assertEquals("1985-03-10", created.birthDate?.iso)
            // Mesma chave e mesmo corpo: o servidor devolve o mesmo contato (nova tentativa sem duplicar).
            assertEquals(created.id, svc.create(input, key).id)
            assertApiError(409, "REQUEST_INTENT_CONFLICT") { svc.create(input.copy(name = "$name outro"), key) }

            val found = svc.list(ContactFilters(q = name))
            assertEquals(listOf(created.id), found.items.map { it.id })
            assertEquals(1, found.total)
            assertTrue((found.totalAll ?: 0) >= 40)

            val base = ContactInput.from(svc.get(created.id))
            val edit = base.copy(
                nickname = "Apelido Android",
                isClient = true,
                phones = base.phones + ContactPhone(type = "WHATSAPP", number = "(11) 97777-6666", carrier = "Vivo"),
                bankAccount = ContactBankAccount(type = "SAVINGS", bank = "001", agency = "1234", account = "5678-9"),
            )
            val updated = svc.update(created.id, edit)
            assertEquals("Apelido Android", updated.nickname)
            assertTrue(updated.isClient)
            val detail = svc.get(created.id)
            assertEquals(2, detail.phones.size)
            assertEquals("Vivo", detail.phones.last().carrier)
            assertEquals("Conta poupança", detail.bankAccount?.typeLabel)
            assertEquals(s.me.user.name, detail.createdByName)
            // Ida e volta: o formulário reaberto com o detalhe não deve parecer alterado.
            assertEquals(ContactInput.from(detail), ContactInput.from(svc.get(created.id)))

            // Validação do servidor por campo.
            try {
                svc.update(created.id, edit.copy(documents = edit.documents.copy(cpf = "111.111.111-11"), emails = listOf(ContactEmail(address = "sem-arroba"))))
                fail("CPF e e-mail inválidos deveriam ser recusados")
            } catch (e: ApiError) {
                assertEquals(422, e.status)
                assertNotNull("${e.fieldMessages}", e.fieldMessages["documents.cpf"])
                assertNotNull("${e.fieldMessages}", e.fieldMessages["emails.0.address"])
            }

            val summary = svc.summary(created.id)
            assertEquals(0, summary.counts.matters)
            assertEquals(0, summary.counts.notifications)
            assertTrue(svc.relatedMatters(created.id).isEmpty())
            svc.relatedConsultations(created.id)
            svc.relatedDocuments(created.id)
            if (summary.expenses != null) {
                svc.relatedExpenses(created.id)
                svc.relatedHonoraries(created.id)
            } else {
                assertApiError(403) { svc.relatedExpenses(created.id) }
            }

            val email = detail.emails[0].address
            val notification = svc.addNotification(created.id, "MOVEMENTS", email.uppercase())
            assertEquals(email, notification.email)
            assertEquals("Andamentos dos processos", notification.typeLabel)
            assertApiError(422) { svc.addNotification(created.id, "MOVEMENTS", email) }
            val filtered = svc.list(
                ContactFilters(q = name, notifications = ContactFilters.NotificationFilter.WITH, notificationType = "MOVEMENTS"),
            )
            assertEquals(1, filtered.items.firstOrNull()?.notificationsCount)
            assertEquals(listOf(notification.id), svc.notifications(created.id).map { it.id })
            svc.removeNotification(created.id, notification.id)
            assertTrue(svc.notifications(created.id).isEmpty())

            val toContact = svc.batch(listOf(created.id), ContactBatchAction.SET_CONTACT)
            assertEquals(listOf(created.id), toContact.updated)
            assertFalse(svc.get(created.id).isClient)
        } finally {
            runCatching { svc.delete(created.id) }
        }
        assertApiError(404) { svc.get(created.id) }
    }

    @Test
    fun mergeImportAndExport() = integration {
        val s = IT.login()
        val svc = ContactsService(s.client)
        val suffix = IT.uniqueSuffix()
        val a = newInput("Mescla A $suffix").copy(phones = listOf(ContactPhone(number = "(11) 91111-1111")))
        val b = newInput("Mescla B $suffix").copy(
            phones = listOf(ContactPhone(number = "(11) 92222-2222")),
            nickname = "Apelido B",
            documents = ContactDocuments(),
        )
        val keep = svc.create(a, UUID.randomUUID().toString())
        val other = svc.create(b, UUID.randomUUID().toString())
        val cleanupIds = mutableListOf(keep.id, other.id)
        try {
            val merged = svc.merge(keep.id, listOf(other.id), mapOf("name" to keep.id, "nickname" to other.id))
            cleanupIds.remove(other.id)
            assertEquals(keep.id, merged.contact.id)
            assertEquals("Apelido B", merged.contact.nickname)
            assertEquals(setOf("(11) 91111-1111", "(11) 92222-2222"), merged.contact.phones.map { it.number }.toSet())
            assertApiError(404) { svc.get(other.id) }
            assertApiError(422) { svc.merge(keep.id, listOf(keep.id), emptyMap()) }

            // Importação CSV: duas linhas válidas e uma com CPF inválido; o CSV rejeitado volta para correção.
            val csv = "nome;tipo;cliente;cpf_cnpj;email;telefone\nImport Um $suffix;PF;sim;;um.$suffix@exemplo.com.br;(11) 3333-4444\nImport Dois $suffix;PJ;não;;;\nImport Ruim $suffix;PF;;123;;\n"
            val result = svc.importCSV(csv.toByteArray(), "contatos.csv")
            val page = svc.list(ContactFilters(q = "Import"), limit = 200)
            val mine = page.items.filter { it.name.lowercase().endsWith(suffix.lowercase()) }
            cleanupIds += mine.map { it.id }
            assertEquals(2, result.createdCount)
            assertEquals(listOf(4), result.errors.map { it.line })
            assertTrue(result.rejectedCsv.contains("Import Ruim"))
            assertApiError(422) { svc.importCSV("sem cabecalho\n".toByteArray()) }
            assertEquals(2, mine.size)
            assertEquals("COMPANY", mine.firstOrNull { it.name.lowercase().startsWith("import dois") }?.kind)
            assertEquals(true, mine.firstOrNull { it.name.lowercase().startsWith("import um") }?.isClient)

            val xlsx = svc.export(ContactFilters(q = suffix))
            assertTrue(xlsx.fileName, xlsx.fileName.endsWith(".xlsx"))
            assertEquals("planilha XLSX (zip)", "PK", String(xlsx.data.copyOf(2)))
        } finally {
            val cleanup = svc.batchAll(cleanupIds, ContactBatchAction.DELETE)
            assertTrue("${cleanup.failed}", cleanup.failed.isEmpty())
        }
    }

    @Test
    fun contactWithActiveMatterCannotBeDeleted() = integration {
        val s = IT.login()
        val svc = ContactsService(s.client)
        val page = svc.list(ContactFilters(isClient = ContactFilters.ClientFilter.CLIENT), limit = 50)
        var target: Contact? = null
        for (c in page.items) {
            if (svc.summary(c.id).counts.activeMatters > 0) {
                target = c
                break
            }
        }
        val contact = target ?: error("o seed liga clientes a processos ativos")
        assertApiError(409, "CONTACT_HAS_MATTERS") { svc.delete(contact.id) }
        val batch = svc.batch(listOf(contact.id), ContactBatchAction.DELETE)
        assertEquals("o lote informa a falha sem abortar", listOf(contact.id), batch.failed.map { it.id })
        assertTrue(svc.relatedMatters(contact.id).any { it.status == "ACTIVE" })
    }

    @Test
    fun collaboratorCannotEditOrDeleteOthersContactsButManagesOwn() = integration {
        val collaborator = IT.login(IT.Account.COLLABORATOR)
        val svc = ContactsService(collaborator.client)
        val page = svc.list(limit = 50)
        val others = page.items.firstOrNull { it.canEdit == false } ?: error("contatos do seed são da coordenadora")
        assertEquals(false, others.canDelete)
        assertApiError(403, "FORBIDDEN") { svc.update(others.id, ContactInput(name = others.name)) }
        assertApiError(403, "FORBIDDEN") { svc.delete(others.id) }
        assertEquals(listOf(others.id), svc.batch(listOf(others.id), ContactBatchAction.SET_CLIENT).failed.map { it.id })

        // Sem acesso a honorários: o resumo não traz valores e as abas financeiras são recusadas.
        val summary = svc.summary(others.id)
        assertNull(summary.expenses)
        assertNull(summary.counts.honoraries)
        assertApiError(403) { svc.relatedHonoraries(others.id) }

        val own = svc.create(newInput("Colaborador ${IT.uniqueSuffix()}"), UUID.randomUUID().toString())
        try {
            assertEquals(true, own.canEdit)
            assertEquals(true, own.canDelete)
            svc.update(own.id, ContactInput.from(own).copy(nickname = "Meu"))
        } finally {
            svc.delete(own.id)
        }
    }

    @Test
    fun otherOfficeCannotReachSilvaContacts() = integration {
        val silva = IT.login()
        val id = ContactsService(silva.client).list(limit = 1).items.first().id
        val svc = ContactsService(IT.login(IT.Account.OTHER_OFFICE).client)
        assertApiError(404) { svc.get(id) }
        assertApiError(404) { svc.summary(id) }
        assertApiError(404) { svc.relatedDocuments(id) }
        assertApiError(404) { svc.notifications(id) }
        assertApiError(404) { svc.update(id, ContactInput(name = "Invasão")) }
        assertApiError(404) { svc.delete(id) }
        assertTrue(svc.list(ContactFilters(ids = listOf(id))).items.isEmpty())
        assertEquals(listOf(id), svc.batch(listOf(id), ContactBatchAction.DELETE).failed.map { it.id })
    }
}
