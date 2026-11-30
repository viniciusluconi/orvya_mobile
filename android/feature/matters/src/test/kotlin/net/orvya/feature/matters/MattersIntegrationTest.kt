package net.orvya.feature.matters

import java.time.LocalDate
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonElement
import net.orvya.feature.matters.data.MatterActivityInput
import net.orvya.feature.matters.data.MatterActivityQuery
import net.orvya.feature.matters.data.MatterBulkAction
import net.orvya.feature.matters.data.MatterCNJ
import net.orvya.feature.matters.data.MatterConsultationInput
import net.orvya.feature.matters.data.MatterDemandInput
import net.orvya.feature.matters.data.MatterDetail
import net.orvya.feature.matters.data.MatterEditGroup
import net.orvya.feature.matters.data.MatterExpenseInput
import net.orvya.feature.matters.data.MatterExpenseUpdate
import net.orvya.feature.matters.data.MatterFilters
import net.orvya.feature.matters.data.MatterHTML
import net.orvya.feature.matters.data.MatterHonoraryInput
import net.orvya.feature.matters.data.MatterHonoraryUpdate
import net.orvya.feature.matters.data.MatterInput
import net.orvya.feature.matters.data.MatterInstanceInput
import net.orvya.feature.matters.data.MatterMovementInput
import net.orvya.feature.matters.data.MatterPartyInput
import net.orvya.feature.matters.data.MatterRecordInput
import net.orvya.feature.matters.data.MattersLinkedService
import net.orvya.feature.matters.data.MattersService
import net.orvya.kit.ApiClient
import net.orvya.kit.ApiConfiguration
import net.orvya.kit.ApiError
import net.orvya.kit.AuthService
import net.orvya.kit.BR
import net.orvya.kit.Endpoint
import net.orvya.kit.LookupService
import net.orvya.kit.Me
import net.orvya.kit.MemoryCredentialStore
import net.orvya.kit.Page
import net.orvya.kit.SaoPaulo
import net.orvya.kit.SuggestOption
import net.orvya.kit.SuggestType
import net.orvya.kit.boolValue
import net.orvya.kit.get
import net.orvya.kit.query
import net.orvya.kit.stringValue
import net.orvya.kit.todayIn
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Assume.assumeTrue
import org.junit.Before
import org.junit.Test

/** Apoio dos testes de integração (porte de `IntegrationSupport.swift`): pilha de testes com o seed sintético. */
internal object IT {
    val url: String get() = System.getProperty("orvya.it.url").orEmpty()
    val password: String get() = System.getProperty("orvya.it.password").orEmpty()
    val email: String get() = System.getProperty("orvya.it.email").orEmpty().ifEmpty { COORDINATOR }

    const val COORDINATOR = "coordenador@silva.demo"
    const val COLLABORATOR = "colaborador@silva.demo"
    const val OTHER_OFFICE = "coordenador@oliveira.demo"

    /** Sessão aberta e com a identidade aplicada, como o app faz depois do login. */
    class Session(val client: ApiClient, val me: Me)

    fun requireServer() {
        assumeTrue("Sem orvya.it.url/orvya.it.password: testes de integração só rodam contra a pilha de testes.", url.isNotEmpty() && password.isNotEmpty())
    }

    private val sessions = mutableMapOf<String, Session>()

    /**
     * Sessão da conta, aberta uma vez por execução (o login tem limite de tentativas no servidor). Com 429, espera e
     * tenta de novo.
     */
    suspend fun login(account: String = email): Session {
        sessions[account]?.let { return it }
        var wait = 5_000L
        repeat(8) { attempt ->
            try {
                val client = ApiClient(ApiConfiguration(url, "Orvya-Android-IntegrationTests"), MemoryCredentialStore())
                val auth = AuthService(client)
                auth.login(account, password)
                val me = auth.me()
                client.setContextIdentity(me.contextIdentity)
                return Session(client, me).also { sessions[account] = it }
            } catch (e: ApiError) {
                if (e.status != 429 || attempt == 7) throw e
                kotlinx.coroutines.delay(wait)
                wait = minOf(wait * 2, 60_000L)
            }
        }
        error("login")
    }

    fun uniqueSuffix(): String = "android-it-${System.currentTimeMillis() / 1000}-${(1000..9999).random()}"

    val today: LocalDate get() = todayIn(SaoPaulo)
}

/** Espera um erro da API com o status (e o código) informados. */
internal suspend fun assertApiError(status: Int? = null, code: String? = null, block: suspend () -> Unit) {
    try {
        block()
        fail("Era esperado um erro da API")
    } catch (e: ApiError) {
        if (status != null) assertEquals("$e ${e.userMessage}", status, e.status)
        if (code != null) assertEquals("$e ${e.userMessage}", code, e.code)
    }
}

/**
 * Processos contra o backend real (seed sintético: escritórios Silva e Oliveira), porte de `MattersIntegrationTests.swift`.
 * Cada teste cria o que usa, com nomes únicos, e apaga no fim (`@After`), mesmo quando uma verificação falha.
 */
class MattersIntegrationTest {
    private val cleanups = mutableListOf<suspend () -> Unit>()

    @Before
    fun setUp() = IT.requireServer()

    @After
    fun tearDown() = runBlocking<Unit> {
        for (cleanup in cleanups.reversed()) runCatching { cleanup() }
        cleanups.clear()
    }

    private fun onTeardown(block: suspend () -> Unit) { cleanups += block }

    // MARK: - Apoio

    /** Número CNJ válido e único (origem 0100; a origem 9999 simula "não encontrado" no provedor fictício). */
    private fun uniqueCnj(): String = MatterCNJ.make("%07d".format((1_000_000..9_999_999).random()), "2026", "8", "26", "0100")

    private class Fixture(val clientId: String, val otherId: String, val roleAutor: SuggestOption, val roleReu: SuggestOption)

    /** Dois contatos do seed e as qualificações Autor/Réu (globais). */
    private suspend fun fixture(s: IT.Session): Fixture {
        val clients: Page<JsonElement> = s.client.send(Endpoint.get("/contacts", query { add("isClient", "true"); add("limit", 5) }))
        val any: Page<JsonElement> = s.client.send(Endpoint.get("/contacts", query { add("limit", 20) }))
        val clientIds = clients.items.filter { it["isClient"].boolValue != false }.mapNotNull { it["id"].stringValue }
        val allIds = any.items.mapNotNull { it["id"].stringValue }
        val clientId = clientIds.firstOrNull() ?: allIds.firstOrNull()
        val otherId = allIds.firstOrNull { it != clientId }
        assumeTrue("seed sem contatos suficientes", clientId != null && otherId != null)
        val lookup = LookupService(s.client)
        val autor = lookup.suggest(SuggestType.STAKEHOLDER_ROLE, "Autor", 50).firstOrNull { it.label == "Autor" }
        val reu = lookup.suggest(SuggestType.STAKEHOLDER_ROLE, "Réu", 50).firstOrNull { it.label == "Réu" }
        assumeTrue("qualificações Autor/Réu ausentes no seed", autor != null && reu != null)
        return Fixture(clientId!!, otherId!!, autor!!, reu!!)
    }

    private suspend fun newMatter(s: IT.Session, f: Fixture, type: String = "LAWSUIT", visibility: String = "PUBLIC", subject: String): MatterDetail {
        val input = MatterInput(
            type = type,
            parties = listOf(
                MatterPartyInput(contactId = f.clientId, contactLabel = "Cliente", roleId = f.roleAutor.id, roleLabel = "Autor", pole = "ACTIVE", isClient = true, isMainClient = true),
                MatterPartyInput(contactId = f.otherId, contactLabel = "Contrária", roleId = f.roleReu.id, roleLabel = "Réu", pole = "PASSIVE"),
            ),
            instance = "FIRST",
            cnjNumber = if (type == "LAWSUIT") uniqueCnj() else null,
            subject = subject,
            claimValue = if (type == "LAWSUIT") "15800.50" else null,
            distributedAt = LocalDate.of(2026, 9, 15),
            responsibleId = s.me.user.id,
            visibility = visibility,
        )
        val m = MattersService(s.client).create(input)
        val client = s.client
        onTeardown { MattersService(client).delete(m.id) }
        return m
    }

    // MARK: - Fluxo completo do coordenador

    @Test
    fun createReadEditActionsAndDelete() = runBlocking<Unit> {
        val s = IT.login(IT.COORDINATOR)
        val f = fixture(s)
        val svc = MattersService(s.client)
        val tag = IT.uniqueSuffix()
        val m = newMatter(s, f, subject = "Assunto $tag")
        assertEquals("LAWSUIT", m.type)
        assertEquals(2, m.parties.size)
        assertEquals(f.clientId, m.mainClient?.contactId)
        assertEquals("15800.5", m.claimValue)
        assertEquals("2026-09-15", m.distributedAt?.toString())
        assertTrue(m.permissions.canEdit)
        assertTrue(m.permissions.canDelete)
        assertTrue(m.title.isNotEmpty())

        // Lista com busca pelo assunto e pelo número.
        var filters = MatterFilters.DEFAULT.copy(q = tag)
        val found = svc.search(filters)
        assertEquals(listOf(m.id), found.items.map { it.id })
        assertTrue(found.grandTotal >= found.total)
        filters = filters.copy(q = m.cnjNumber)
        assertTrue(svc.search(filters).items.any { it.id == m.id })
        filters = filters.copy(q = tag, status = "CLOSED")
        assertTrue("processo ativo não aparece entre os encerrados", svc.search(filters).items.isEmpty())

        // Detalhe e visão geral.
        val detail = svc.get(m.id)
        assertEquals(m.version, detail.version)
        val ov = svc.overview(m.id)
        assertEquals(m.id, ov.matter.id)
        assertEquals(0, ov.movements.total)
        assertEquals(0, ov.demands.count)

        // Edição por grupo com If-Match; versão antiga conflita.
        val edited = MatterInput.from(detail).copy(notes = "Observação $tag")
        val saved = svc.update(m.id, MatterEditGroup.NOTES.merge(detail, edited), detail.version)
        assertEquals("Observação $tag", saved.notes)
        assertEquals("fora do grupo continua igual", "15800.5", saved.claimValue)
        assertTrue(saved.version > detail.version)
        assertApiError(409, "VERSION_CONFLICT") { svc.update(m.id, MatterInput.from(detail).normalized(), detail.version) }

        // Importante, encerrar e ativar.
        svc.setImportant(m.id, true)
        assertTrue(svc.get(m.id).isImportant)
        val closed = svc.close(m.id)
        assertEquals("CLOSED", closed.status)
        assertNotNull(closed.closedAt)
        assertEquals("ACTIVE", svc.reopen(m.id).status)

        // Instância atual, recurso manual e monitoramento desligado.
        assertEquals("SECOND", svc.setCurrentInstance(m.id, "SECOND").instance)
        val court = LookupService(s.client).suggest(SuggestType.COURT, "TJ", 5).firstOrNull()
        if (court != null) {
            val row = svc.addInstance(m.id, MatterInstanceInput("APPEAL", "MANUAL", null, "SECOND", court.id, null, null, false))
            assertEquals("APPEAL", row.kind)
            assertFalse(row.isMonitored)
            assertTrue(svc.instances(m.id).items.any { it.id == row.id })
            assertApiError(422) { svc.addInstance(m.id, MatterInstanceInput("APPEAL", "MANUAL", null, "FIRST", court.id, null, null, false)) }
        }

        // Partes avulsas: incluir e remover um envolvido.
        val withParty = svc.addParty(m.id, MatterPartyInput(contactName = "Envolvido $tag", pole = "THIRD"))
        // O backend padroniza a capitalização de nomes próprios.
        val added = withParty.first { it.contactName.lowercase() == "envolvido $tag".lowercase() }
        val without = svc.removeParty(m.id, added.id)
        assertFalse(without.any { it.id == added.id })
        val createdContact = added.contactId
        val contactsClient = s.client
        onTeardown { contactsClient.execute(Endpoint.delete("/contacts/$createdContact")) }
        val onlyClient = svc.parties(m.id).first { it.isClient }
        assertApiError(422, "MATTER_NEEDS_CLIENT") { svc.removeParty(m.id, onlyClient.id) }

        // Exclusão: some da lista e do detalhe.
        svc.delete(m.id)
        assertApiError(404) { svc.get(m.id) }
        assertTrue(svc.search(filters.copy(status = "ALL")).items.isEmpty())
    }

    @Test
    fun movementsPositionAndGlobalList() = runBlocking<Unit> {
        val s = IT.login(IT.COORDINATOR)
        val f = fixture(s)
        val svc = MattersService(s.client)
        val tag = IT.uniqueSuffix()
        val m = newMatter(s, f, subject = "Andamentos $tag")

        val older = svc.createMovement(m.id, MatterMovementInput(MatterHTML.fromPlainText("Juntada $tag"), s.me.user.id, LocalDate.of(2026, 10, 1), "10:00", null, false))
        val newer = svc.createMovement(m.id, MatterMovementInput("<p>Despacho $tag</p>", null, LocalDate.of(2026, 10, 5), null, null, true))
        assertTrue(older.isManual)
        assertEquals(true, older.permissions?.canEdit)
        assertTrue(newer.shareWithClient)
        assertEquals("sem responsável, fica o usuário", s.me.user.id, newer.responsibleId)

        val page = svc.movements(m.id)
        assertEquals(2, page.total)
        assertEquals("do mais recente ao mais antigo", listOf(newer.id, older.id), page.items.map { it.id })
        assertEquals(1, svc.movementPosition(m.id, older.id))
        assertEquals(1, svc.movementPosition(m.id, older.id, source = "MANUAL", instanceId = "ROOT"))
        assertApiError(404) { svc.movementPosition(m.id, "inexistente") }
        assertEquals(listOf(newer.id), svc.movements(m.id, q = "Despacho $tag").items.map { it.id })
        assertTrue(svc.movements(m.id, source = "AUTOMATIC").items.isEmpty())

        val updated = svc.updateMovement(m.id, older.id, MatterMovementInput("<p>Juntada corrigida $tag</p>", s.me.user.id, LocalDate.of(2026, 10, 2), "09:30", null, false))
        assertTrue(MatterHTML.plainText(updated.contentHtml).contains("corrigida"))

        // A última movimentação do processo acompanha os andamentos.
        assertNotNull(svc.get(m.id).lastMovementAt)

        val global = svc.allMovements(q = tag)
        assertEquals(setOf(older.id, newer.id), global.items.map { it.id }.toSet())
        assertEquals(m.id, global.items.first().matter?.id)

        assertApiError(422) { svc.createMovement(m.id, MatterMovementInput("<p> </p>", null, IT.today, null, null, false)) }
        svc.hearingSuggestions(m.id)

        svc.deleteMovement(m.id, older.id)
        svc.deleteMovement(m.id, newer.id)
        assertEquals(0, svc.movements(m.id).total)
    }

    @Test
    fun demandsCrudRecalculateAndExport() = runBlocking<Unit> {
        val s = IT.login(IT.COORDINATOR)
        val f = fixture(s)
        val svc = MattersService(s.client)
        val m = newMatter(s, f, subject = "Valores ${IT.uniqueSuffix()}")
        val types = svc.demandTypes()
        assertTrue(types.economicIndexes.isNotEmpty())
        assertEquals(listOf(1, 2, 3), types.riskTypes.map { it.value })

        val d = svc.createDemand(m.id, MatterDemandInput("Danos morais", "1000.00", LocalDate.of(2025, 1, 1), null, interestPct = "1,5", penaltyPct = null, risk = 2, provisionPct = "50"))
        assertEquals("1.5", d.interestPct)
        assertEquals("500.00", d.provisionValue)
        assertEquals("Possível", d.riskLabel)
        val list = svc.demands(m.id)
        assertEquals(listOf(d.id), list.items.map { it.id })
        assertEquals("1000.00", list.totals.original)
        assertEquals(true, list.matter.canEdit)

        val changed = svc.updateDemand(m.id, d.id, MatterDemandInput("Danos materiais", "600", LocalDate.of(2025, 1, 1), null, interestPct = null, penaltyPct = null, risk = null, provisionPct = null))
        assertEquals("Danos materiais", changed.subject)
        assertEquals("600", changed.correctedValue)
        val recalc = svc.recalculateDemands(m.id)
        assertEquals(1, recalc.items.size)
        assertNotNull(recalc.lastCorrectedAt)

        val xlsx = svc.exportDemands(m.id)
        assertTrue(xlsx.fileName.endsWith(".xlsx"))
        assertTrue(xlsx.data.size > 100)
        assertTrue(svc.exportParties(m.id).fileName.endsWith(".xlsx"))
        assertTrue(svc.report(m.id).isPDF)

        assertApiError(422) { svc.createDemand(m.id, MatterDemandInput("x", "1.00", IT.today, "Inexistente", interestPct = null, penaltyPct = null, risk = null, provisionPct = null)) }
        svc.deleteDemand(m.id, d.id)
        assertTrue(svc.demands(m.id).items.isEmpty())
    }

    @Test
    fun attachmentsAndBulkJob() = runBlocking<Unit> {
        val s = IT.login(IT.COORDINATOR)
        val f = fixture(s)
        val svc = MattersService(s.client)
        val tag = IT.uniqueSuffix()
        val parent = newMatter(s, f, subject = "Principal $tag")
        val child = newMatter(s, f, type = "CASE", subject = "Apenso $tag")

        assertTrue(svc.attach(parent.id, child.id).attached.any { it.id == child.id })
        assertApiError(422, "MATTER_ATTACH_SELF") { svc.attach(parent.id, parent.id) }
        assertApiError(422, "MATTER_ATTACH_CYCLE") { svc.attachTo(parent.id, child.id) }
        assertNull(svc.detach(child.id).parentMatter)
        assertApiError(422, "MATTER_NOT_ATTACHED") { svc.detach(child.id) }
        assertEquals(parent.id, svc.attachTo(child.id, parent.id).parentMatter?.id)
        // O detalhe com o apenso decodifica e a visão geral traz os vínculos.
        assertEquals(parent.id, svc.overview(child.id).attachments.parent?.id)

        // Lote assíncrono: marca as duas como importantes e acompanha a tarefa em /jobs/{id}.
        val result = svc.runBulk(MatterBulkAction.MARK_IMPORTANT, listOf(parent.id, child.id), pollIntervalMs = 500, maxWaitMs = 120_000)
        assertEquals(2, result.done)
        assertTrue(result.failed.isEmpty())
        assertTrue(svc.get(parent.id).isImportant)
        assertTrue(svc.get(child.id).isImportant)
        assertApiError(422) { svc.bulk(MatterBulkAction.CHANGE_RESPONSIBLE, listOf(parent.id)) }

        // "Selecionar todos os resultados" e exportação/impressão com os mesmos filtros.
        val filters = MatterFilters(status = "ALL", q = tag)
        assertEquals(setOf(parent.id, child.id), svc.allIds(filters).toSet())
        assertTrue(svc.exportList(filters).fileName.endsWith(".xlsx"))
        assertTrue(svc.printList("LISTA", filters).isPDF)
    }

    @Test
    fun activitiesDocumentsAndConsultationsLinkedToMatter() = runBlocking<Unit> {
        val s = IT.login(IT.COORDINATOR)
        val f = fixture(s)
        val svc = MattersService(s.client)
        val linked = MattersLinkedService(s.client)
        val tag = IT.uniqueSuffix()
        val m = newMatter(s, f, subject = "Vínculos $tag")
        val client = s.client

        // Tarefa com título tabelado e a lista padrão do usuário.
        var items = linked.titleItems("TASK")
        if (items.isEmpty()) {
            val created = linked.createTitleItem("TASK", "Tarefa $tag")
            onTeardown { client.execute(Endpoint.delete("/activity-title-items/TASK/${created.id}")) }
            items = listOf(created)
        }
        val lists = linked.taskLists()
        val list = lists.firstOrNull { it.isDefault == true } ?: lists.first()
        val task = linked.createActivity(
            MatterActivityInput(type = "TASK", title = items[0].name, titleItemId = items[0].id, dueDate = IT.today.plusDays(3), responsibleId = s.me.user.id, taskListId = list.id, matterId = m.id),
        )
        onTeardown { MattersLinkedService(client).deleteActivity(task.id) }
        assertEquals("TASK", task.type)
        val record = linked.createRecord(MatterRecordInput("<p>Registro $tag</p>", m.id, null, IT.today, "08:15"))
        onTeardown { MattersLinkedService(client).deleteActivity(record.id) }

        var q = MatterActivityQuery()
        val all = linked.activities(m.id, q)
        assertEquals("a aba inclui os registros", setOf(task.id, record.id), all.items.map { it.id }.toSet())
        assertTrue(all.items.all { it.activityType != null })
        q = q.copy(type = "TASK")
        assertEquals(listOf(task.id), linked.activities(m.id, q).items.map { it.id })
        q = q.copy(type = null, status = "DONE")
        assertTrue(linked.activities(m.id, q).items.isEmpty())
        assertEquals("registros não entram nos contadores do resumo", 1, svc.overview(m.id).nextActivities.open)

        // Documento por link vinculado ao processo.
        val doc = linked.createLink("https://example.com/$tag", "Link $tag", m.id, null, false)
        onTeardown { MattersLinkedService(client).deleteDocument(doc.id) }
        assertEquals(listOf(doc.id), linked.documents(m.id, tag, null).items.map { it.id })
        assertTrue(linked.documents(m.id, null, "FILE").items.isEmpty())

        // Envio de arquivo (multipart) vinculado ao processo.
        val form = MattersLinkedService.uploadForm("Arquivo $tag", m.id, null, null, false)
            .addFile("files", "conteúdo $tag".toByteArray(), "nota-$tag.txt", "text/plain")
        val uploaded = linked.uploadDocuments(form)
        uploaded.forEach { d -> onTeardown { MattersLinkedService(client).deleteDocument(d.id) } }
        assertEquals(1, uploaded.size)
        val file = linked.downloadDocument(uploaded.first().id)
        assertEquals("conteúdo $tag", file.data.toString(Charsets.UTF_8))
        assertEquals(2, svc.overview(m.id).documents.total)

        // Modelos de documento e capacidades decodificam.
        linked.templates()
        linked.templateCapabilities()

        // Atendimento vinculado ao processo.
        val cons = linked.createConsultation(MatterConsultationInput(listOf(f.clientId), "Atendimento $tag", m.id, s.me.user.id, "<p>Primeiro registro</p>"))
        onTeardown { MattersLinkedService(client).deleteConsultation(cons.id) }
        assertTrue(linked.consultations(m.id).items.any { it.id == cons.id })

        // Documentos (CPF/CNPJ) das partes numa consulta.
        assertEquals(setOf(f.clientId, f.otherId), linked.contactDocuments(listOf(f.clientId, f.otherId)).map { it.id }.toSet())
    }

    @Test
    fun honorariesAndExpensesOfMatter() = runBlocking<Unit> {
        val s = IT.login(IT.COORDINATOR)
        assumeTrue("plano sem honorários", s.me.feature("billing"))
        val f = fixture(s)
        val linked = MattersLinkedService(s.client)
        val tag = IT.uniqueSuffix()
        val m = newMatter(s, f, subject = "Honorários $tag")
        val client = s.client

        val hons = linked.createHonorary(
            MatterHonoraryInput(
                "FIXED", listOf(MatterHonoraryInput.Row(IT.today.plusDays(10), "1500.00", "Entrada $tag", false)),
                null, false, null, m.id, f.clientId, s.me.user.id,
            ),
        )
        val h = hons.first()
        onTeardown { MattersLinkedService(client).deleteHonorary(h.id) }
        assertEquals("TO_BILL", h.status)
        assertEquals("1600", linked.updateHonorary(h.id, MatterHonoraryUpdate(null, "1600.00", "Entrada $tag", null)).value)
        assertEquals(listOf(h.id), linked.honoraries(m.id).items.map { it.id })

        val exps = linked.createExpense(MatterExpenseInput("CLIENT_EXPENSE", listOf(MatterExpenseInput.Row(IT.today, "80.00", "Custas $tag")), m.id, f.clientId, s.me.user.id))
        val e = exps.first()
        onTeardown { MattersLinkedService(client).deleteExpense(e.id) }
        assertEquals("90", linked.updateExpense(e.id, MatterExpenseUpdate("CLIENT_EXPENSE", IT.today, "90.00", "Custas $tag")).value)
        assertEquals(listOf(e.id), linked.expenses(m.id).items.map { it.id })
        val ov = MattersService(s.client).overview(m.id)
        assertEquals(1, ov.honoraries?.count)
        assertEquals(1, ov.expenses?.count)

        linked.deleteExpense(e.id)
        linked.deleteHonorary(h.id)
        assertTrue(linked.honoraries(m.id).items.isEmpty())
    }

    @Test
    fun lookupByNumberRespectsPlanAndSource() = runBlocking<Unit> {
        val s = IT.login(IT.COORDINATOR)
        val svc = MattersService(s.client)
        val cnj = uniqueCnj()
        try {
            assertEquals(cnj, svc.lookup(BR.cnj(cnj), null).cnjNumber)
        } catch (e: ApiError) {
            // Sem o plano (403 FEATURE_DISABLED), não encontrado (404) ou fonte indisponível (502): nada é gravado.
            assertTrue("$e", (e.status ?: 0) in listOf(403, 404, 502))
        }
        assertApiError(422) { svc.lookup("1000123-00.2026.8.26.0100", null) }
    }

    // MARK: - Permissões por perfil

    @Test
    fun collaboratorCanReadButNotChangeOthersMatter() = runBlocking<Unit> {
        val coordinator = IT.login(IT.COORDINATOR)
        val f = fixture(coordinator)
        val m = newMatter(coordinator, f, subject = "Permissão ${IT.uniqueSuffix()}")

        val collaborator = IT.login(IT.COLLABORATOR)
        val svc = MattersService(collaborator.client)
        val seen = svc.get(m.id)
        assertFalse("colaborador só edita o que criou", seen.permissions.canEdit)
        assertFalse(seen.permissions.canDelete)
        assertApiError(403) { svc.update(m.id, MatterInput.from(seen).normalized(), seen.version) }
        assertApiError(403) { svc.close(m.id) }
        assertApiError(403) { svc.setImportant(m.id, true) }
        assertApiError(403) { svc.delete(m.id) }
        assertApiError(403) { svc.createDemand(m.id, MatterDemandInput("x", "1.00", IT.today, null, interestPct = null, penaltyPct = null, risk = null, provisionPct = null)) }
        // Andamento interno é permitido; compartilhar com o cliente exige editar o processo.
        val mv = svc.createMovement(m.id, MatterMovementInput("<p>Interno</p>", null, IT.today, null, null, false))
        assertEquals(true, mv.permissions?.canDelete)
        assertApiError(403) { svc.createMovement(m.id, MatterMovementInput("<p>Ao cliente</p>", null, IT.today, null, null, true)) }
        svc.deleteMovement(m.id, mv.id)

        // Colaborador não cria prazo nem audiência.
        val linked = MattersLinkedService(collaborator.client)
        MattersLinkedService(coordinator.client).titleItems("DEADLINE").firstOrNull()?.let { title ->
            assertApiError(403) {
                linked.createActivity(MatterActivityInput(type = "DEADLINE", title = title.name, titleItemId = title.id, dueDate = IT.today, responsibleId = collaborator.me.user.id, matterId = m.id))
            }
        }

        // Lote reaplica a regra individual: a tarefa termina com a falha do processo.
        val result = svc.runBulk(MatterBulkAction.CLOSE, listOf(m.id), pollIntervalMs = 500, maxWaitMs = 120_000)
        assertEquals(0, result.done)
        assertEquals(listOf(m.id), result.failed)
        assertEquals("ACTIVE", MattersService(coordinator.client).get(m.id).status)
    }

    @Test
    fun privateMatterIsHiddenFromCollaborator() = runBlocking<Unit> {
        val coordinator = IT.login(IT.COORDINATOR)
        val f = fixture(coordinator)
        val tag = IT.uniqueSuffix()
        val m = newMatter(coordinator, f, visibility = "PRIVATE", subject = "Privado $tag")
        val svc = MattersService(IT.login(IT.COLLABORATOR).client)
        assertApiError(404) { svc.get(m.id) }
        assertApiError(404) { svc.overview(m.id) }
        assertTrue(svc.search(MatterFilters(status = "ALL", q = tag)).items.isEmpty())
    }

    // MARK: - Isolamento entre escritórios

    @Test
    fun otherOfficeGetsNotFoundEverywhere() = runBlocking<Unit> {
        val silva = IT.login(IT.COORDINATOR)
        val f = fixture(silva)
        val tag = IT.uniqueSuffix()
        val m = newMatter(silva, f, subject = "Isolamento $tag")
        val mv = MattersService(silva.client).createMovement(m.id, MatterMovementInput("<p>x</p>", null, IT.today, null, null, false))

        val oliveira = IT.login(IT.OTHER_OFFICE)
        assertNotEquals(silva.me.tenant?.id, oliveira.me.tenant?.id)
        val svc = MattersService(oliveira.client)
        assertApiError(404) { svc.get(m.id) }
        assertApiError(404) { svc.overview(m.id) }
        assertApiError(404) { svc.movements(m.id) }
        assertApiError(404) { svc.demands(m.id) }
        assertApiError(404) { svc.update(m.id, MatterInput.from(m).normalized(), m.version) }
        assertApiError(404) { svc.deleteMovement(m.id, mv.id) }
        assertApiError(404) { svc.delete(m.id) }
        assertApiError(404) { svc.bulk(MatterBulkAction.MARK_IMPORTANT, listOf(m.id)) }
        assertTrue(svc.search(MatterFilters(status = "ALL", q = tag)).items.isEmpty())
        assertFalse(svc.allMovements(q = "x", matterId = m.id).items.any { it.id == mv.id })
        assertEquals("o processo continua intacto no escritório Silva", m.id, MattersService(silva.client).get(m.id).id)
    }

    // MARK: - Consultas do seed (decodificação de dados reais)

    @Test
    fun seedListDetailAndTabsDecode() = runBlocking<Unit> {
        val s = IT.login(IT.COORDINATOR)
        val svc = MattersService(s.client)
        val linked = MattersLinkedService(s.client)
        val page = svc.search(MatterFilters(status = "ALL"), limit = 50)
        assertTrue("seed sem processos", page.items.isNotEmpty())
        // Até 5 processos do seed: detalhe, visão geral e cada aba decodificam nos modelos do app.
        for (item in page.items.take(5)) {
            val ov = svc.overview(item.id)
            assertEquals(item.id, ov.matter.id)
            assertEquals(ov.matter.id, svc.get(item.id).id)
            svc.instances(item.id)
            svc.movements(item.id).items.forEach { it.parsed }
            linked.activities(item.id, MatterActivityQuery())
            linked.documents(item.id, null, null)
            linked.consultations(item.id)
            svc.demands(item.id)
            if (s.me.feature("billing")) {
                linked.honoraries(item.id)
                linked.expenses(item.id)
            }
            linked.contactDocuments(ov.matter.parties.map { it.contactId }.distinct())
        }
        svc.allMovements(limit = 50)
        page.nextCursor?.let { svc.search(MatterFilters(status = "ALL"), cursor = it) }
    }
}
