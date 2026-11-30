package net.orvya.feature.matters

import java.time.LocalDate
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import net.orvya.feature.matters.data.MatterActivityRow
import net.orvya.feature.matters.data.MatterBulkAction
import net.orvya.feature.matters.data.MatterCNJ
import net.orvya.feature.matters.data.MatterConsultationRow
import net.orvya.feature.matters.data.MatterContactDocuments
import net.orvya.feature.matters.data.MatterCourtText
import net.orvya.feature.matters.data.MatterDemandInput
import net.orvya.feature.matters.data.MatterDemandRecalc
import net.orvya.feature.matters.data.MatterDemandTypes
import net.orvya.feature.matters.data.MatterDemandsResponse
import net.orvya.feature.matters.data.MatterDetail
import net.orvya.feature.matters.data.MatterDocumentRow
import net.orvya.feature.matters.data.MatterDocumentTemplate
import net.orvya.feature.matters.data.MatterEditGroup
import net.orvya.feature.matters.data.MatterElapsed
import net.orvya.feature.matters.data.MatterExpenseRow
import net.orvya.feature.matters.data.MatterFilters
import net.orvya.feature.matters.data.MatterHTML
import net.orvya.feature.matters.data.MatterHearingSuggestions
import net.orvya.feature.matters.data.MatterHonoraryRow
import net.orvya.feature.matters.data.MatterInput
import net.orvya.feature.matters.data.MatterInstanceInput
import net.orvya.feature.matters.data.MatterJobStatus
import net.orvya.feature.matters.data.MatterLookupResult
import net.orvya.feature.matters.data.MatterMonitoringQuota
import net.orvya.feature.matters.data.MatterMovement
import net.orvya.feature.matters.data.MatterMovementInput
import net.orvya.feature.matters.data.MatterMovementKind
import net.orvya.feature.matters.data.MatterMovementText
import net.orvya.feature.matters.data.MatterOverview
import net.orvya.feature.matters.data.MatterPartyInput
import net.orvya.feature.matters.data.MatterPercent
import net.orvya.feature.matters.data.MatterPeriodFilter
import net.orvya.feature.matters.data.MatterPoles
import net.orvya.feature.matters.data.MatterSearchPage
import net.orvya.feature.matters.data.MatterTitle
import net.orvya.feature.matters.data.MatterTitlePart
import net.orvya.kit.AccessProfile
import net.orvya.kit.ActivityType
import net.orvya.kit.BR
import net.orvya.kit.MatterRef
import net.orvya.kit.MemberContext
import net.orvya.kit.OrvyaJson
import net.orvya.kit.Page
import net.orvya.kit.canViewMatter
import net.orvya.kit.get
import net.orvya.kit.stringValue
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Respostas no formato de `MattersService::toDetail/toListItem`, `MatterOverviewService::overview`, `MovementsService::decorate`,
 * `DemandsService::view` e `JobsService::publicStatus` (datas como `Carbon::serializeUsing`, decimais como `DecimalValue`).
 */
object MatterFixtures {
    val detail = """
    {"id":"cm1matter","recordNumber":"0042","type":"LAWSUIT","title":"Ana Silva e Outro x Banco Alfa","status":"ACTIVE","instance":"FIRST",
     "instanceLabel":"1º Grau","cnjNumber":"10001236420268260100","cnjFormatted":"1000123-64.2026.8.26.0100",
     "court":{"id":"ct1","code":"TJSP","name":"Tribunal de Justiça de São Paulo"},"courtId":"ct1",
     "courtDivision":"3ª Vara Cível de São Paulo/SP","courtBranch":null,"courtForum":"Foro Central","actionType":"Procedimento Comum Cível",
     "tribunalUrl":"https://esaj.tjsp.jus.br/cpopg/x","subject":"Indenização","notes":null,"claimValue":"15800","convictionValue":null,
     "distributedAt":"2026-09-15T00:00:00.000Z","responsibleId":"u1","responsibleName":"Carla Mendes","responsibleTeamId":null,
     "responsibleTeam":null,"createdById":"u1","createdByName":"Carla Mendes","visibility":"PUBLIC","judicialSecrecy":false,
     "teamId":null,"team":null,"isImportant":true,"isMonitored":true,"monitorStatus":"LINKED","lastMovementAt":"2026-11-20T15:31:00.000Z",
     "closedAt":null,"folder":{"id":"f1","name":"Contencioso cível","number":"100"},"folderId":"f1",
     "parentMatter":null,"attached":[{"id":"cm2","title":"Apenso","type":"LAWSUIT","status":"ACTIVE","cnjNumber":null}],
     "instances":[{"id":"in1","tenantId":"t1","matterId":"cm1matter","kind":"APPEAL","parentId":null,"instance":"SECOND","courtId":"ct2",
       "cnjNumber":null,"searchType":null,"status":"ACTIVE","isMonitored":false,"createdAt":"2026-10-01T12:00:00.000Z"}],
     "honoraryBannerDismissed":false,"fromConsultation":{"id":"cs1","subject":"Primeira conversa"},
     "parties":[
       {"id":"p1","contactId":"c1","contactName":"Ana Silva","contactKind":"PERSON","roleId":"r1","roleName":"Autor","roleOppositeId":"r2","pole":"ACTIVE","isClient":true,"isMainClient":true},
       {"id":"p2","contactId":"c2","contactName":"Banco Alfa","contactKind":"COMPANY","roleId":"r2","roleName":"Réu","roleOppositeId":"r1","pole":null,"isClient":false,"isMainClient":false}
     ],
     "clientNames":["Ana Silva"],"version":3,"createdAt":"2026-09-20T13:00:00.000Z","updatedAt":"2026-11-20T15:31:00.000Z",
     "permissions":{"canEdit":true,"canDelete":false}}
    """.trimIndent()

    val listPage = """
    {"items":[{"id":"cm1","recordNumber":"0001","title":"Ana x Banco","type":"LAWSUIT","status":"ACTIVE","instance":"FIRST",
      "cnjNumber":"10001236420268260100","clientNames":["Ana"],"clientIds":["c1"],"subject":"Cobrança",
      "folder":{"id":"f1","name":"Cível","number":null},"actionType":"Ação de Cobrança","forum":"1ª Vara Cível / Foro Central",
      "lastMovementAt":"2026-11-27T12:00:00.000Z","isImportant":false,"isMonitored":false,"monitorStatus":null,"responsibleId":"u1",
      "responsibleTeamId":null,"responsibleTeamName":null,"createdById":"u1","parentMatterId":null,"attachedCount":0,
      "createdAt":"2026-01-10T10:00:00.000Z","distributedAt":"2026-01-01T00:00:00.000Z","closedAt":null},
     {"id":"cm9","recordNumber":"0009","title":"Inventário","type":"CASE","status":"CLOSED","instance":null,"cnjNumber":null,
      "clientNames":[],"clientIds":[],"subject":null,"folder":null,"actionType":null,"forum":null,"lastMovementAt":null,"isImportant":true,
      "isMonitored":false,"monitorStatus":null,"responsibleId":null,"responsibleTeamId":"tm1","responsibleTeamName":"Cível",
      "createdById":"u2","parentMatterId":"cm1","attachedCount":2,"createdAt":"2026-02-10T10:00:00.000Z","distributedAt":null,
      "closedAt":"2026-03-01T10:00:00.000Z"}],
     "nextCursor":"MzA=","total":2,"grandTotal":57}
    """.trimIndent()

    val movement = """
    {"sourceKey":"k","provenance":{"source":"datajud","provisional":false},"id":"mv1","tenantId":"t1","matterId":"cm1matter","instanceId":null,
     "source":"AUTOMATIC","occurredAt":"2026-11-20T15:31:00.000Z",
     "contentHtml":"<p><strong>Audiência de conciliação designada</strong><br>Para 10/12/2026 às 14:00.<br>Movimentado por: Cartório da 3ª Vara</p>",
     "shareWithClient":false,"responsibleId":null,"createdById":null,"createdAt":"2026-11-20T16:00:00.000Z","responsibleName":null,
     "createdByName":null,"permissions":{"canEdit":false,"canDelete":false},
     "linkedActivities":[{"id":"a1","title":"Audiência de conciliação","status":"OPEN","startAt":"2026-12-10T17:00:00.000Z","sourceMovementId":"mv1"}]}
    """.trimIndent()

    val demand = """
    {"id":"d1","tenantId":"t1","matterId":"cm1matter","subject":"Danos morais","originalValue":"1000","baseDate":"2025-01-01T00:00:00.000Z",
     "indexCode":"IPCA","interestType":1,"interestPct":"1","penaltyType":null,"penaltyPct":null,"risk":2,"provisionPct":"50",
     "correctedValue":"1250.4","correctedAt":"2026-11-01T10:00:00.000Z","riskLabel":"Possível","provisionValue":"500.00",
     "correctedProvisionValue":"625.20","indexMissing":false}
    """.trimIndent()

    val overview: String
        get() = """
        {"matter":$detail,"honoraryBanner":true,
         "movements":{"total":12,"items":[$movement]},
         "instances":{"root":{"id":null,"kind":"ROOT","instance":"FIRST","status":"ACTIVE","isMonitored":true,"monitorStatus":"LINKED","cnjNumber":"10001236420268260100"},
           "items":[{"id":"in1","kind":"APPEAL","parentId":null,"instance":"SECOND","courtId":"ct2","cnjNumber":null,"searchType":null,"status":"ACTIVE",
             "isMonitored":false,"createdAt":"2026-10-01T12:00:00.000Z","court":{"id":"ct2","code":"TJSP","name":"TJSP"}}]},
         "demands":{"count":1,"totals":{"original":"1000.00","corrected":"1250.40","provision":"500.00","correctedProvision":"625.20"},
           "items":[$demand],"lastCorrectedAt":"2026-11-01T10:00:00.000Z"},
         "attachments":{"parent":null,"children":[{"id":"cm2","title":"Apenso","type":"LAWSUIT","status":"ACTIVE","cnjNumber":null}]},
         "nextActivities":{"open":3,"done":5,"overdue":1,"canceled":0,"items":[
           {"id":"a2","type":"DEADLINE","title":"Contestação","dueDate":"2026-11-25T00:00:00.000Z","startAt":null,"allDay":false,"status":"OPEN",
            "priority":2,"responsibleId":"u1","responsibleTeamId":null,"responsibleName":"Carla Mendes"}]},
         "documents":{"total":1,"items":[{"id":"doc1","kind":"FILE","description":"Procuração","fileName":"procuracao.pdf","url":null,
           "mimeType":"application/pdf","createdAt":"2026-10-02T10:00:00.000Z"}]},
         "consultations":{"total":1,"items":[{"id":"cs1","subject":"Primeira conversa","status":"ACTIVE","lastNoteAt":null,"createdAt":"2026-09-01T10:00:00.000Z"}]},
         "honoraries":{"billed":"0.00","toBill":"3000.00","total":"3000.00","count":1,"items":[{"id":"h1","kind":"FIXED","description":"Entrada",
           "value":"3000","successPct":null,"dueDate":"2026-12-05T00:00:00.000Z","status":"TO_BILL"}]},
         "expenses":null}
        """.trimIndent()
}

/** Porte de `MattersDecodingTests.swift`. */
class MattersDecodingTest {
    private inline fun <reified T> decode(json: String): T = OrvyaJson.decodeFromString(json)

    @Test
    fun decodesMatterDetail() {
        val m = decode<MatterDetail>(MatterFixtures.detail)
        assertEquals("0042", m.recordNumber)
        assertEquals("data pura não recua um dia", "2026-09-15", m.distributedAt?.toString())
        assertEquals("TJSP", m.court?.code)
        assertEquals(2, m.parties.size)
        assertEquals("Ana Silva", m.mainClient?.contactName)
        assertEquals("registro antigo sem polo segue a qualificação", "PASSIVE", m.parties[1].effectivePole)
        assertEquals("Recurso · 2º Grau", m.instances.first().label)
        assertEquals(3, m.version)
        assertTrue(m.permissions.canEdit)
        assertFalse(m.permissions.canDelete)
        assertEquals("3ª Vara Cível de São Paulo/SP / Foro Central", m.courtText)
        assertEquals("Primeira conversa", m.fromConsultation?.subject)
        assertNull(m.quota)
    }

    @Test
    fun decodesSearchPageWithGrandTotal() {
        val p = decode<MatterSearchPage>(MatterFixtures.listPage)
        assertEquals(2, p.items.size)
        assertEquals(57, p.grandTotal)
        assertEquals("MzA=", p.page.nextCursor)
        assertEquals("1000123-64.2026.8.26.0100", p.items[0].displayNumber)
        assertEquals("Ficha 0009", p.items[1].displayNumber)
        assertTrue(p.items[1].isCase)
        assertEquals("2026-01-01", p.items[0].distributedAt?.toString())
        assertEquals("Cível", p.items[1].responsibleTeamName)
    }

    @Test
    fun decodesOverview() {
        val o = decode<MatterOverview>(MatterFixtures.overview)
        assertTrue(o.honoraryBanner)
        assertEquals(12, o.movements.total)
        assertEquals("FIRST", o.instances.root.instance)
        assertEquals("TJSP", o.instances.items.first().court?.code)
        assertEquals("1250.40", o.demands.totals.corrected)
        assertEquals(1, o.nextActivities.overdue)
        assertEquals("2026-11-25", o.nextActivities.items.first().dueDate?.toString())
        assertEquals("procuracao.pdf", o.documents.items.first().fileName)
        assertEquals("3000.00", o.honoraries?.toBill)
        assertNull(o.expenses)
        assertEquals(1, o.attachments.children.size)
        assertEquals(o, o.replacing(o.matter))
    }

    @Test
    fun decodesMovementAndParsesCourtText() {
        val mv = decode<MatterMovement>(MatterFixtures.movement)
        assertFalse(mv.isManual)
        assertEquals("Audiência de conciliação designada", mv.parsed.title)
        assertEquals("Para 10/12/2026 às 14:00.", mv.parsed.body)
        assertEquals("Cartório da 3ª Vara", mv.movedBy)
        assertEquals(MatterMovementKind.HEARING, mv.parsed.kind)
        assertEquals("Audiência de conciliação", mv.linkedActivities?.first()?.title)
        assertEquals("datajud", mv.provenance["source"].stringValue)
    }

    @Test
    fun decodesGlobalMovementWithMatter() {
        val json = """{"items":[{"id":"mv2","matterId":"cm1","instanceId":"in1","source":"PUBLICATION","occurredAt":"2026-11-01T03:00:00.000Z","contentHtml":"<p>Intimação</p>","responsibleId":"u1","createdById":"u1","shareWithClient":true,"responsibleName":"Carla","createdByName":"Carla","permissions":{"canEdit":false,"canDelete":false},"matter":{"id":"cm1","title":"Ana x Banco","type":"LAWSUIT","cnjNumber":null}}],"nextCursor":null,"total":1}"""
        val page = decode<Page<MatterMovement>>(json)
        val mv = page.items.first()
        assertEquals("Ana x Banco", mv.matter?.title)
        assertFalse("andamento de publicação não é editável", mv.isManual)
        assertEquals("Carla", mv.movedBy)
        assertNull(mv.linkedActivities)
    }

    @Test
    fun decodesDemandsAndReferenceTypes() {
        val json = """{"matter":{"id":"cm1","title":"Ana x Banco","type":"LAWSUIT","canEdit":true},"items":[${MatterFixtures.demand}],"totals":{"original":"1000.00","corrected":"1250.40","provision":"500.00","correctedProvision":"625.20"},"lastCorrectedAt":null}"""
        val r = decode<MatterDemandsResponse>(json)
        assertEquals("2025-01-01", r.items.first().baseDate.toString())
        assertEquals("Possível", r.items.first().riskLabel)
        assertEquals(true, r.matter.canEdit)
        val types = """{"economicIndexes":[{"value":"IPCA","label":"IPCA","hasSeries":true,"lastMonth":"2026-10"},{"value":"INPC","label":"INPC","hasSeries":false,"lastMonth":null}],"chargeTypes":[{"value":1,"label":"Original"},{"value":2,"label":"Corrigido"}],"interestTypes":[],"penaltyTypes":[],"riskTypes":[{"value":1,"label":"Provável"},{"value":2,"label":"Possível"},{"value":3,"label":"Remoto"}]}"""
        val t = decode<MatterDemandTypes>(types)
        assertEquals("IPCA (até 10/2026)", t.economicIndexes[0].display)
        assertEquals("INPC", t.economicIndexes[1].display)
        assertEquals(3, t.riskTypes.size)
        val recalc = """{"items":[],"totals":{"original":"0.00","corrected":"0.00","provision":"0.00","correctedProvision":"0.00"},"lastCorrectedAt":"2026-11-28T17:00:00.000Z","indexMissing":true}"""
        assertTrue(decode<MatterDemandRecalc>(recalc).indexMissing)
    }

    @Test
    fun decodesLookupJobAndQuota() {
        val lookup = """{"cnjNumber":"10001236420268260100","court":{"id":"ct1","code":"TJSP","name":"TJSP"},"instance":"FIRST","courtDivision":"1ª Vara Cível de São Paulo/SP","actionType":"Usucapião","subject":null,"claimValue":"12000.50","distributedAt":"2024-03-02","parties":[{"contactId":null,"contactName":"Ana Ribeiro Prado","roleId":"r1","roleName":"Autor","pole":"ACTIVE","isClient":false},{"contactId":"c9","contactName":"Comercial Horizonte Ltda.","roleId":null,"roleName":"Requerido","pole":"PASSIVE","isClient":true}]}"""
        val l = decode<MatterLookupResult>(lookup)
        assertEquals("2024-03-02", l.distributedAt?.toString())
        assertEquals(2, l.parties.size)
        val merged = l.mergedParties(listOf(MatterPartyInput(pole = "ACTIVE"), MatterPartyInput(pole = "PASSIVE")))
        assertEquals(2, merged.size)
        assertEquals("Ana Ribeiro Prado", merged[0].contactName)
        assertNull(merged[0].contactId)
        assertEquals("c9", merged[1].contactId)
        assertEquals("qualificação nova vai por nome", "Requerido", merged[1].roleName)

        val job = """{"id":"j1","name":"matters.bulk","state":"completed","progress":100,"result":{"action":"CLOSE","total":3,"done":2,"failed":1,"errors":[{"id":"cm3","title":"Ana x Banco","message":"Acesso negado."}]},"failedReason":null}"""
        val st = decode<MatterJobStatus>(job)
        assertTrue(st.isFinished)
        assertEquals(100.0, st.progressPercent, 0.0)
        assertEquals("cm3", st.result?.errors?.first()?.id)

        val quota = """{"limit":50,"active":12,"suspended":0,"available":38,"used":12,"remaining":38,"provider":"mock","sandbox":true}"""
        assertEquals(38.0, decode<MatterMonitoringQuota>(quota).available, 0.0)
        val linked = MatterFixtures.detail.trim().dropLast(1) + ""","quota":{"limit":5,"active":5,"suspended":1,"available":0}}"""
        assertEquals(1.0, decode<MatterDetail>(linked).quota?.suspended ?: -1.0, 0.0)
    }

    @Test
    fun decodesLinkedRows() {
        val activities = """{"items":[{"id":"a1","type":"HEARING","title":"Audiência de instrução","titleItemId":"ti1","description":null,"status":"OPEN","priority":0,"startAt":"2026-12-10T17:00:00.000Z","endAt":null,"allDay":false,"dueDate":"2026-12-10T00:00:00.000Z","location":null,"modality":"VIRTUAL","responsibleId":"u1","responsibleTeamId":null,"responsibleTeam":null,"createdById":"u1","participantIds":["u2"],"matterId":"cm1","overdue":false,"completedAt":null,"sourceMovementId":"mv1","version":1},{"id":"a2","type":"RECORD","title":"Registro","status":"OPEN","startAt":"2026-11-01T03:00:00.000Z","allDay":true,"dueDate":null,"responsibleId":"u1","createdById":"u1","participantIds":[]}],"nextCursor":null,"total":2}"""
        val a = decode<Page<MatterActivityRow>>(activities)
        assertEquals(ActivityType.HEARING, a.items[0].activityType)
        assertEquals("2026-12-10", a.items[0].dueDate?.toString())
        assertEquals(ActivityType.RECORD, a.items[1].activityType)
        assertEquals(listOf("u2"), a.items[0].ref?.participantIds)

        val docs = """{"items":[{"id":"d1","kind":"LINK","description":"Petição no e-SAJ","url":"https://esaj.example/x","fileName":null,"mimeType":null,"sizeBytes":null,"templateId":null,"template":null,"matterId":"cm1","matter":{"id":"cm1","title":"Ana x Banco","type":"LAWSUIT"},"consultationId":null,"consultation":null,"contactId":null,"contact":null,"responsibleId":"u1","createdById":"u1","shareWithClient":false,"canEdit":true,"createdAt":"2026-10-01T10:00:00.000Z","updatedAt":"2026-10-01T10:00:00.000Z"}],"nextCursor":null,"total":1}"""
        val d = decode<Page<MatterDocumentRow>>(docs)
        assertTrue(d.items[0].isLink)
        assertEquals(true, d.items[0].canEdit)

        val templates = """[{"id":"tp1","title":"Procuração","contentHtml":"<p>x</p>","fileName":"Procuração - {{cliente.nome}}","storageKey":null,"customVariables":null,"position":0,"authorId":null,"authorName":"Orvya"},{"id":"tp2","title":"Contrato","storageKey":"t/k.docx","customVariables":[{"name":"Valor","label":"Valor do contrato"}],"authorName":"Carla"}]"""
        val t = decode<List<MatterDocumentTemplate>>(templates)
        assertFalse(t[0].isWord)
        assertTrue(t[1].isWord)
        assertEquals("Valor do contrato", t[1].customVariables?.first()?.label)

        val hons = """{"items":[{"id":"h1","kind":"SUCCESS_PERCENTAGE","description":"Êxito","value":null,"successPct":"20","dueDate":null,"status":"PENDING_SUCCESS","billId":null,"clientId":"c1","responsibleId":"u1","alertOnClose":true,"client":{"id":"c1","name":"Ana"}}],"nextCursor":null,"total":1}"""
        assertTrue(decode<Page<MatterHonoraryRow>>(hons).items[0].isEditable)
        val exps = """{"items":[{"id":"e1","kind":"CLIENT_EXPENSE","description":"Custas","value":"150.5","date":"2026-10-10T00:00:00.000Z","status":"REIMBURSED","billId":"b1","clientId":"c1","responsibleId":"u1","attachments":[]}],"nextCursor":null,"total":1}"""
        val e = decode<Page<MatterExpenseRow>>(exps)
        assertFalse(e.items[0].isEditable)
        assertEquals("2026-10-10", e.items[0].date?.toString())

        val suggestions = """{"items":[{"movementId":"mv1","excerpt":"Audiência designada","action":"CREATE","activities":[],"canApply":true,"feedback":null,"event":"SCHEDULED","title":"Audiência de conciliação","date":"2026-12-10","time":"14:00","previousDate":null,"modality":"VIRTUAL","location":null,"courthouse":null,"courtRoom":null,"meetingUrl":"https://meet.example/x","rule":"SCHEDULED/AGENDADA_PARA","confidence":0.4}]}"""
        val s = decode<MatterHearingSuggestions>(suggestions)
        assertEquals("Criar audiência · 10/12/2026 · 14:00 · Virtual", s.items[0].label)
        assertTrue(s.items[0].isLowConfidence)

        val contacts = """{"items":[{"id":"c1","name":"Ana","documents":{"cpf":"12345678909"}},{"id":"c2","name":"Banco","documents":{"cnpj":"11222333000181"}},{"id":"c3","name":"X","documents":null}],"nextCursor":null}"""
        val c = decode<Page<MatterContactDocuments>>(contacts)
        assertEquals(listOf("123.456.789-09", "11.222.333/0001-81", ""), c.items.map { it.label })

        val consults = """{"items":[{"id":"cs1","subject":"Consulta","status":"ACTIVE","clientIds":["c1"],"clients":[{"id":"c1","name":"Ana"}],"matter":null,"responsibleId":"u1","responsibleName":"Carla","lastNoteAt":"2026-11-01T10:00:00.000Z","notesCount":2,"closedAt":null,"createdAt":"2026-10-01T10:00:00.000Z","permissions":{"canEdit":true,"canDelete":true}}],"nextCursor":null,"total":1,"grandTotal":4}"""
        assertEquals(2, decode<Page<MatterConsultationRow>>(consults).items.first().notesCount)
    }
}

/** Porte de `MattersRulesTests` (e das regras de processos de `CoreTests.swift`: CNJ e visibilidade). */
class MattersRulesTest {
    @Test
    fun titleFromPoles() {
        val t = MatterTitle.make(
            listOf(
                MatterTitlePart("Banco Alfa", "Réu", "PASSIVE"), MatterTitlePart("Ana Silva", "Autor", "ACTIVE"),
                MatterTitlePart("Bruna Souza", "Autor", null), MatterTitlePart("Banco Beta", "Réu", null),
            ),
        )
        assertEquals("Ana Silva e Outro x Banco Alfa e Outro", t)
        assertEquals("Ana", MatterTitle.make(listOf(MatterTitlePart("Ana", "", null))))
        assertEquals("Processo sem partes", MatterTitle.make(emptyList()))
        assertEquals("Ana", MatterTitle.make(listOf(MatterTitlePart("Terceiro", "Assistente", "THIRD"), MatterTitlePart("Ana", "Requerente", null))))
    }

    @Test
    fun polesAndOpposites() {
        assertEquals("PASSIVE", MatterPoles.pole("réu"))
        assertEquals("ACTIVE", MatterPoles.pole(" Exequente "))
        assertEquals("PASSIVE", MatterPoles.pole("Reclamada"))
        assertNull(MatterPoles.pole("Perito"))
        assertEquals("Réu", MatterPoles.oppositeRole("Autor"))
        assertEquals("Exequente", MatterPoles.oppositeRole("Executado"))
        assertEquals("ACTIVE", MatterPoles.editablePole(null, null, true))
        assertEquals(listOf("ACTIVE", "PASSIVE"), MatterPoles.withEmptyPoles(listOf(MatterPartyInput(pole = "ACTIVE"))).map { it.pole })
    }

    @Test
    fun cnjValidationAndMask() {
        assertTrue(MatterCNJ.isValid("1000123-64.2026.8.26.0100"))
        assertTrue(MatterCNJ.isValid("10001236420268260100"))
        assertFalse(MatterCNJ.isValid("1000123-00.2026.8.26.0100"))
        assertFalse(MatterCNJ.isValid("123"))
        val made = MatterCNJ.make("1200000", "2026", "8", "26", "9999")
        assertTrue(MatterCNJ.isValid(made))
        assertEquals("1000123-64.2026", MatterCNJ.mask("1000123642026"))
        assertEquals("1000123-64.2026.8.26.0100", MatterCNJ.mask("10001236420268260100"))
        // Máscara do número exibido (`FormattingTests.testMasks` do iOS).
        assertEquals("0001234-56.2026.8.16.0001", BR.cnj("00012345620268160001"))
    }

    @Test
    fun courtDedupe() {
        assertEquals("3º Juizado Especial Cível de Cascavel/PR", MatterCourtText.format(listOf("3º Juizado Especial Cível de Cascavel/PR", "3° JUIZADO ESPECIAL CÍVEL", null)))
        assertEquals("1ª Vara Cível / Foro Central", MatterCourtText.format(listOf("1ª Vara Cível", "Foro Central")))
        assertEquals("1ª Vara Cível", MatterCourtText.format(listOf("Vara", "1ª Vara Cível")))
        assertEquals("", MatterCourtText.format(listOf(" ", null)))
    }

    @Test
    fun movementParsingAndKinds() {
        val manual = MatterMovementText("<p>Juntada de petição</p><p>Protocolo 123 &amp; anexos</p>")
        assertEquals("", manual.title)
        assertEquals("Juntada de petição\nProtocolo 123 & anexos", manual.body)
        assertNull(manual.by)
        assertNull(MatterMovementKind.classify("Conclusos para despacho"))
        assertEquals(MatterMovementKind.DECISION, MatterMovementKind.classify("Despacho proferido"))
        assertEquals(MatterMovementKind.SUMMONS, MatterMovementKind.classify("Expedição de intimação"))
        assertEquals(MatterMovementKind.DEADLINE, MatterMovementKind.classify("Decurso de prazo"))
        assertEquals("Sentença", MatterHTML.firstStrong("<p><b class=\"x\">Sentença</b> publicada</p>"))
    }

    @Test
    fun htmlRoundTrip() {
        val html = MatterHTML.fromPlainText("Primeira linha\nsegunda <b>\n\nOutro parágrafo")
        assertEquals("<p>Primeira linha<br>segunda &lt;b&gt;</p><p>Outro parágrafo</p>", html)
        assertEquals("Primeira linha\nsegunda <b>\n\nOutro parágrafo", MatterHTML.toEditableText(html))
        assertEquals("• Um\n• Dois", MatterHTML.plainText("<ul><li>Um</li><li>Dois</li></ul>"))
        assertEquals("çA \"", MatterHTML.decodeEntities("&#231;&#x41;&nbsp;&quot;"))
    }

    @Test
    fun elapsedAndPercent() {
        val today = LocalDate.of(2026, 11, 28)
        assertEquals("há 9 anos e 2 meses", MatterElapsed.since(LocalDate.of(2017, 9, 1), today))
        assertEquals("há menos de 1 mês", MatterElapsed.since(LocalDate.of(2026, 11, 10), today))
        assertNull(MatterElapsed.since(LocalDate.of(2027, 1, 1), today))
        assertEquals("1,5%", MatterPercent.format("1.5"))
        assertEquals("12,3456", MatterPercent.editable("12.3456"))
        assertEquals("", MatterPercent.format(null))
    }

    @Test
    fun bulkMessages() {
        assertEquals("Encerrando 3 processos", MatterBulkAction.CLOSE.runningMessage(3))
        assertEquals("Marcando 1 processo como importante", MatterBulkAction.MARK_IMPORTANT.runningMessage(1))
        assertEquals("3 processos encerrados com sucesso.", MatterBulkAction.CLOSE.doneMessage(3, 0))
        assertEquals("1 processo excluído com sucesso.", MatterBulkAction.DELETE.doneMessage(1, 0))
        assertEquals("2 de 3 processos encerrados; 1 falhou.", MatterBulkAction.CLOSE.doneMessage(2, 1))
    }

    @Test
    fun filtersCountAndJson() {
        var f = MatterFilters.DEFAULT
        assertEquals("a situação padrão conta", 1, f.activeCount)
        assertFalse(f.isFiltering)
        f = f.copy(important = true, lastMovement = MatterPeriodFilter("NO_MOVEMENT"), monitorStatus = listOf("LINKED", "FAILED"))
        assertEquals(5, f.activeCount)
        assertTrue(f.isFiltering)
        val obj = OrvyaJson.parseToJsonElement(f.json).jsonObject
        assertEquals("ACTIVE", obj["status"]?.jsonPrimitive?.content)
        assertEquals("NO_MOVEMENT", obj["lastMovement"]?.jsonObject?.get("kind")?.jsonPrimitive?.content)
        assertTrue(obj["lastMovement"]?.jsonObject?.get("from") is JsonNull)
    }

    @Test
    fun matterVisibility() {
        val collaborator = MemberContext(userId = "c", profile = AccessProfile.COLLABORATOR, isAdmin = false, teamIds = listOf("t1"))
        val coordinator = MemberContext(userId = "k", profile = AccessProfile.COORDINATOR, isAdmin = true, canAccessFinancial = true, canAccessHonoraries = true, teamIds = emptyList())
        assertTrue(collaborator.canViewMatter(MatterRef("x", "y", "TEAM", "t1", emptyList())))
        assertFalse(collaborator.canViewMatter(MatterRef("x", "y", "PRIVATE", "t1", emptyList())))
        assertTrue(coordinator.canViewMatter(MatterRef("x", "y", "PRIVATE", null, emptyList())))
        val detail = OrvyaJson.decodeFromString<MatterDetail>(MatterFixtures.detail)
        assertTrue("processo público é visível", collaborator.canViewMatter(detail.accessRef))
    }
}

/** Porte de `MattersEncodingTests`. */
class MattersEncodingTest {
    @Test
    fun matterInputSendsNullsAndDerivedTitle() {
        val input = MatterInput(
            type = "LAWSUIT",
            parties = listOf(
                MatterPartyInput(contactId = "c1", contactLabel = "Ana", roleId = "r1", roleLabel = "Autor", pole = "ACTIVE", isClient = true),
                MatterPartyInput(contactName = "Banco Novo", roleName = "Réu", pole = "PASSIVE"),
                MatterPartyInput(pole = "PASSIVE"),
            ),
            cnjNumber = "1000123-64.2026.8.26.0100", claimValue = null, responsibleId = "u1",
        ).copy(tribunalUrl = "  ")
        val body = input.normalized().toJson()
        assertEquals("Ana x Banco Novo", body["title"]?.jsonPrimitive?.content)
        assertEquals("10001236420268260100", body["cnjNumber"]?.jsonPrimitive?.content)
        assertTrue("valor nulo limpa a coluna", body["claimValue"] is JsonNull)
        assertTrue(body["tribunalUrl"] is JsonNull)
        assertNull(body["fromConsultationId"])
        val parties = body["parties"]!!.jsonArray.map { it.jsonObject }
        assertEquals("linha vazia não vai", 2, parties.size)
        assertTrue("contato existente vai só pelo id", parties[0]["contactName"] is JsonNull)
        assertEquals("Banco Novo", parties[1]["contactName"]?.jsonPrimitive?.content)
        assertEquals("Réu", parties[1]["roleName"]?.jsonPrimitive?.content)
        assertEquals(JsonPrimitive(false), parties[0]["isMainClient"])
    }

    @Test
    fun caseClearsJudicialFields() {
        val input = MatterInput(
            type = "CASE",
            parties = listOf(MatterPartyInput(contactId = "c1", contactLabel = "Ana", roleId = "r1", pole = "ACTIVE", isClient = true)),
            cnjNumber = "10001236420268260100", tribunalUrl = "https://x", claimValue = "10", distributedAt = LocalDate.of(2026, 1, 1),
            responsibleId = "u1", visibility = "TEAM", teamId = null,
        )
        val body = input.normalized().toJson()
        assertTrue(body["cnjNumber"] is JsonNull)
        assertTrue(body["claimValue"] is JsonNull)
        assertTrue(body["distributedAt"] is JsonNull)
        assertEquals("TEAM", body["visibility"]?.jsonPrimitive?.content)
    }

    @Test
    fun editGroupMergeKeepsOtherFields() {
        val m = OrvyaJson.decodeFromString<MatterDetail>(MatterFixtures.detail)
        val edited = MatterInput.from(m).copy(subject = "Novo assunto", claimValue = "1")
        val merged = MatterEditGroup.NOTES.merge(m, edited)
        assertEquals("Novo assunto", merged.subject)
        assertEquals("fora do grupo fica como está", "15800", merged.claimValue)
        assertEquals(m.title, merged.title)
        assertEquals(2, merged.parties.size)
        assertNull(merged.parties[0].contactName)

        var process = MatterInput.from(m).copy(courtDivision = m.courtText)
        val unchanged = MatterEditGroup.PROCESS.merge(m, process)
        assertEquals("juízo inalterado mantém os campos legados", "Foro Central", unchanged.courtForum)
        process = process.copy(courtDivision = "5ª Vara Cível")
        val changed = MatterEditGroup.PROCESS.merge(m, process)
        assertEquals("5ª Vara Cível", changed.courtDivision)
        assertNull(changed.courtForum)

        val base = MatterInput.from(m)
        val parties = base.copy(parties = base.parties + MatterPartyInput(contactName = "Carlos", roleName = "Réu", pole = "PASSIVE"))
        assertEquals("Ana Silva x Banco Alfa e Outro", MatterEditGroup.PARTIES.merge(m, parties).title)
    }

    @Test
    fun movementDemandAndInstanceBodies() {
        val mv = MatterMovementInput("<p>x</p>", null, LocalDate.of(2026, 11, 28), null, null, false).toJson()
        assertEquals("2026-11-28", mv["date"]?.jsonPrimitive?.content)
        assertTrue(mv["time"] is JsonNull)
        val d = MatterDemandInput(
            subject = " Danos ", originalValue = "10.00", baseDate = LocalDate.of(2025, 1, 1), indexCode = "",
            interestPct = "1,5", penaltyPct = null, risk = null, provisionPct = "",
        ).toJson()
        assertEquals("Danos", d["subject"]?.jsonPrimitive?.content)
        assertTrue(d["indexCode"] is JsonNull)
        assertEquals("1,5", d["interestPct"]?.jsonPrimitive?.content)
        assertTrue(d["provisionPct"] is JsonNull)
        val inst = MatterInstanceInput("APPEAL", "MANUAL", null, "SECOND", "ct1", "CNJ", "1000123-64.2026.8.26.0100", false).toJson()
        assertTrue("tipo de pesquisa só no modo AUTO", inst["searchType"] is JsonNull)
        assertEquals("10001236420268260100", inst["cnjNumber"]?.jsonPrimitive?.content)
    }

    @Test
    fun partyInputFromDetailUsesEditablePole() {
        val m = OrvyaJson.decodeFromString<MatterDetail>(MatterFixtures.detail)
        val rows = MatterInput.from(m).parties
        assertEquals("PASSIVE", rows[1].pole)
        assertEquals("Banco Alfa", rows[1].displayName)
        assertNotNull(rows[0].contactId)
        assertTrue(rows.all { it.toJson() is JsonObject })
    }
}
