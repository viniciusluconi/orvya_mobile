package net.orvya.feature.platform

import kotlinx.coroutines.runBlocking
import net.orvya.feature.platform.data.OdsignEnvelopeDraft
import net.orvya.feature.platform.data.OdsignListQuery
import net.orvya.feature.platform.data.OdsignRecipientInput
import net.orvya.feature.platform.data.OdsignService
import net.orvya.feature.platform.data.OdsignUpload
import net.orvya.feature.platform.data.linkValue
import kotlinx.serialization.json.JsonElement
import net.orvya.kit.ApiError
import net.orvya.kit.Endpoint
import net.orvya.kit.Page
import net.orvya.kit.get
import net.orvya.kit.stringValue
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

/**
 * Porte de `OdsignIntegrationTests.swift`: na pilha de testes, o plano inclui a função `odsign`, mas nenhum escritório
 * conectou uma conta ODSign (não há servidor do ODSign). Os testes conferem o contrato sem conexão, as permissões e o
 * isolamento; nada sai para o ODSign de verdade.
 */
class OdsignIntegrationTest {
    @Before
    fun requireServer() {
        IT.requireServer()
    }

    private fun samplePDF(): ByteArray =
        "%PDF-1.4\n1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj\n2 0 obj << /Type /Pages /Kids [] /Count 0 >> endobj\ntrailer << /Root 1 0 R >>\n%%EOF\n".toByteArray()

    private fun draft(subject: String, send: Boolean, email: String? = "destinatario@exemplo.com.br") = OdsignEnvelopeDraft(
        subject = subject, message = "Teste de integração do app Android", signingOrder = false, send = send, documents = listOf("upload:0"),
        recipients = listOf(
            OdsignRecipientInput(
                name = "Destinatário de teste", email = email, type = "signer", routingOrder = null, channel = "email", phone = null,
                authMethod = "signature", requireTaxId = true, whatsappAuth = false, smsAuth = false, signAs = emptyList(), signAsLabel = null,
                initials = false, attachmentRequests = emptyList(), contactId = null,
            ),
        ),
        fields = emptyList(), contactId = null, matterId = null, autoArchive = true,
    )

    @Test
    fun connectionListCountsAndExportWithoutAccount() = runBlocking {
        val session = IT.login(IT.Account.coordinator)
        assertTrue(session.me.feature("odsign"))
        val odsign = OdsignService(session.client)

        val connection = odsign.connection()
        assertTrue("a coordenadora é administradora do escritório", connection.canManage)
        val refreshed = odsign.connection(refresh = true)
        assertEquals(connection.connected, refreshed.connected)

        val counts = odsign.counts()
        val all = OdsignListQuery(period = "all")
        val page = odsign.envelopes(all)
        assertEquals("a lista sem período tem o total da situação Todos", counts.all, page.total)

        // A lista como o app abre (só a pesquisa muda a consulta) e com todos os filtros do contrato.
        odsign.envelopes(OdsignListQuery())
        odsign.envelopes(OdsignListQuery(q = "android-it"))
        odsign.envelopes(
            OdsignListQuery(folder = "deleted", q = "android-it", status = listOf("sent", "delivered"), sender = "mine", sort = "subject", dir = "asc"),
        )
        page.nextCursor?.let { odsign.envelopes(all, it) }

        val csv = odsign.exportCSV(all)
        assertTrue("cabeçalho do CSV", String(csv.data, Charsets.UTF_8).contains("Assunto"))
        assertTrue(csv.fileName, csv.fileName.endsWith(".csv"))

        // Detalhe, trilha e downloads dos envelopes do espelho (quando houver), decodificados nos modelos do app.
        page.items.take(3).forEach { e ->
            val d = odsign.envelope(e.id)
            assertEquals(e.id, d.id)
            if (connection.connected) odsign.events(e.id)
        }
    }

    @Test
    fun createAndAccountActionsNeedTheConnection() = runBlocking {
        val session = IT.login(IT.Account.coordinator)
        val odsign = OdsignService(session.client)
        val connection = odsign.connection()
        if (connection.hasMirror) {
            // Pilha com conta conectada: a criação de verdade fica para o fluxo da interface.
            assertTrue(odsign.counts().all >= 0)
            return@runBlocking
        }
        val upload = OdsignUpload("contrato-${IT.uniqueSuffix()}.pdf", samplePDF(), "application/pdf")
        assertApiError(409, "ODSIGN_NOT_CONNECTED") { odsign.create(draft("Assine: ${IT.uniqueSuffix()}", send = true), listOf(upload)) }
        assertApiError(409, "ODSIGN_NOT_CONNECTED") { odsign.create(draft("Rascunho ${IT.uniqueSuffix()}", send = false), listOf(upload)) }
        assertApiError(409, "ODSIGN_NOT_CONNECTED") { odsign.saveConnection(autoArchive = false) }
        assertApiError(409, "ODSIGN_NOT_CONNECTED") { odsign.refreshConnection() }
        assertApiError(409, "ODSIGN_NOT_CONNECTED") { odsign.disconnect() }
        assertApiError(409, "ODSIGN_NOT_CONNECTED") { odsign.sync() }
    }

    @Test
    fun createValidatesPayloadBeforeCallingOdsign() = runBlocking {
        val session = IT.login(IT.Account.coordinator)
        val odsign = OdsignService(session.client)
        val upload = OdsignUpload("contrato.pdf", samplePDF(), "application/pdf")
        assertApiError(status = 422) { odsign.create(draft("", send = true, email = null), listOf(upload)) }
    }

    @Test
    fun oauthStartIsForAdminsAndAttemptsAreOwned() = runBlocking {
        val session = IT.login(IT.Account.coordinator)
        val odsign = OdsignService(session.client)
        try {
            val start = odsign.oauthStart("connect")
            assertTrue(start.authorizeUrl.contains("code_challenge_method=S256"))
            try {
                assertEquals("PENDING", odsign.oauthAttempt(start.attemptId).status)
                // A tentativa é de quem começou: outra pessoa do escritório não a enxerga.
                val other = IT.login(IT.Account.AUTONOMOUS)
                assertApiError(status = 404) { OdsignService(other.client).oauthAttempt(start.attemptId) }
            } finally {
                assertEquals("CANCELED", odsign.oauthCancel(start.attemptId).status)
            }
        } catch (e: ApiError) {
            assertEquals("sem as credenciais do aplicativo Orvya no ODSign", "ODSIGN_OAUTH_UNAVAILABLE", e.code)
            assertEquals(422, e.status)
        }
        assertApiError(status = 404) { odsign.oauthAttempt("tentativa-inexistente") }
    }

    @Test
    fun collaboratorCannotManageTheConnection() = runBlocking {
        val collaborator = IT.login(IT.Account.COLLABORATOR)
        val odsign = OdsignService(collaborator.client)
        val connection = odsign.connection()
        assertFalse(connection.canManage)
        assertNull("só administradores veem quem conectou", connection.connectedBy)
        assertApiError(status = 403) { odsign.saveConnection(autoArchive = true) }
        assertApiError(status = 403) { odsign.oauthStart("connect") }
        assertApiError(status = 403) { odsign.disconnect() }
        // A lista e os contadores valem para todos os membros.
        odsign.counts()
        odsign.envelopes(OdsignListQuery())
        Unit
    }

    @Test
    fun unknownAndForeignEnvelopesAreNotFound() = runBlocking {
        val silva = IT.login(IT.Account.coordinator)
        val odsign = OdsignService(silva.client)
        val missing = "env-inexistente-${IT.uniqueSuffix()}"
        assertApiError(404, "ODSIGN_ENVELOPE_NOT_FOUND") { odsign.envelope(missing) }
        assertApiError(status = 404) { odsign.resend(missing) }
        assertApiError(status = 404) { odsign.void(missing, "Teste") }
        assertApiError(status = 404) { odsign.delete(missing) }
        assertApiError(status = 404) { odsign.restore(missing) }
        assertApiError(status = 404) { odsign.link(missing, contactId = linkValue(null), matterId = null, autoArchive = null) }

        // Envelopes do Silva (se houver) não abrem para o Oliveira.
        val all = OdsignListQuery(period = "all")
        val oliveira = IT.login(IT.Account.OTHER_OFFICE)
        val theirs = OdsignService(oliveira.client)
        odsign.envelopes(all).items.firstOrNull()?.let { e -> assertApiError(status = 404) { theirs.envelope(e.id) } }
        val theirPage = theirs.envelopes(all)
        val ours = odsign.envelopes(all).items.map { it.id }.toSet()
        assertTrue(theirPage.items.none { it.id in ours })
    }

    @Test
    fun orvyaDocumentsAndContactPrefillForTheComposer() = runBlocking {
        val session = IT.login(IT.Account.coordinator)
        val odsign = OdsignService(session.client)
        // Documentos do Orvya para o envelope: o seed tem o "Relatório demonstrativo" em PDF; links não entram.
        val docs = odsign.orvyaDocuments("Relatório demonstrativo")
        assertTrue("o seed tem o relatório demonstrativo", docs.any { it.fileExtension == "pdf" })
        assertTrue(docs.none { it.kind == "LINK" })
        odsign.orvyaDocuments(null)
        // Contato para preencher um destinatário.
        val contacts: Page<JsonElement> = session.client.send(Endpoint.get("/contacts", listOf("limit" to "5")))
        val contactId = contacts.items.firstNotNullOfOrNull { it["id"].stringValue }
        if (contactId != null) {
            val p = odsign.contactPrefill(contactId)
            assertEquals(contactId, p.id)
            assertTrue(p.name.isNotEmpty())
        }
    }
}
