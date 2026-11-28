import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import OrvyaKit

/// Respostas no formato de `MattersService::toDetail/toListItem`, `MatterOverviewService::overview`, `MovementsService::decorate`,
/// `DemandsService::view` e `JobsService::publicStatus` (datas como `Carbon::serializeUsing`, decimais como `DecimalValue`).
enum MatterFixtures {
    static let detail = #"""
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
    """#

    static let listPage = #"""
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
    """#

    static let movement = #"""
    {"sourceKey":"k","provenance":{"source":"datajud","provisional":false},"id":"mv1","tenantId":"t1","matterId":"cm1matter","instanceId":null,
     "source":"AUTOMATIC","occurredAt":"2026-11-20T15:31:00.000Z",
     "contentHtml":"<p><strong>Audiência de conciliação designada</strong><br>Para 10/12/2026 às 14:00.<br>Movimentado por: Cartório da 3ª Vara</p>",
     "shareWithClient":false,"responsibleId":null,"createdById":null,"createdAt":"2026-11-20T16:00:00.000Z","responsibleName":null,
     "createdByName":null,"permissions":{"canEdit":false,"canDelete":false},
     "linkedActivities":[{"id":"a1","title":"Audiência de conciliação","status":"OPEN","startAt":"2026-12-10T17:00:00.000Z","sourceMovementId":"mv1"}]}
    """#

    static let demand = #"""
    {"id":"d1","tenantId":"t1","matterId":"cm1matter","subject":"Danos morais","originalValue":"1000","baseDate":"2025-01-01T00:00:00.000Z",
     "indexCode":"IPCA","interestType":1,"interestPct":"1","penaltyType":null,"penaltyPct":null,"risk":2,"provisionPct":"50",
     "correctedValue":"1250.4","correctedAt":"2026-11-01T10:00:00.000Z","riskLabel":"Possível","provisionValue":"500.00",
     "correctedProvisionValue":"625.20","indexMissing":false}
    """#

    static var overview: String {
        """
        {"matter":\(detail),"honoraryBanner":true,
         "movements":{"total":12,"items":[\(movement)]},
         "instances":{"root":{"id":null,"kind":"ROOT","instance":"FIRST","status":"ACTIVE","isMonitored":true,"monitorStatus":"LINKED","cnjNumber":"10001236420268260100"},
           "items":[{"id":"in1","kind":"APPEAL","parentId":null,"instance":"SECOND","courtId":"ct2","cnjNumber":null,"searchType":null,"status":"ACTIVE",
             "isMonitored":false,"createdAt":"2026-10-01T12:00:00.000Z","court":{"id":"ct2","code":"TJSP","name":"TJSP"}}]},
         "demands":{"count":1,"totals":{"original":"1000.00","corrected":"1250.40","provision":"500.00","correctedProvision":"625.20"},
           "items":[\(demand)],"lastCorrectedAt":"2026-11-01T10:00:00.000Z"},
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
        """
    }
}

final class MattersDecodingTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try OrvyaJSON.decoder().decode(T.self, from: Data(json.utf8))
    }

    func testDecodesMatterDetail() throws {
        let m = try decode(MatterDetail.self, MatterFixtures.detail)
        XCTAssertEqual(m.recordNumber, "0042")
        XCTAssertEqual(m.distributedAt?.iso, "2026-09-15", "data pura não recua um dia")
        XCTAssertEqual(m.court?.code, "TJSP")
        XCTAssertEqual(m.parties.count, 2)
        XCTAssertEqual(m.mainClient?.contactName, "Ana Silva")
        XCTAssertEqual(m.parties[1].effectivePole, "PASSIVE", "registro antigo sem polo segue a qualificação")
        XCTAssertEqual(m.instances.first?.label, "Recurso · 2º Grau")
        XCTAssertEqual(m.version, 3)
        XCTAssertTrue(m.permissions.canEdit)
        XCTAssertFalse(m.permissions.canDelete)
        XCTAssertEqual(m.courtText, "3ª Vara Cível de São Paulo/SP / Foro Central")
        XCTAssertEqual(m.fromConsultation?.subject, "Primeira conversa")
        XCTAssertNil(m.quota)
    }

    func testDecodesSearchPageWithGrandTotal() throws {
        let p = try decode(MatterSearchPage.self, MatterFixtures.listPage)
        XCTAssertEqual(p.items.count, 2)
        XCTAssertEqual(p.grandTotal, 57)
        XCTAssertEqual(p.page.nextCursor, "MzA=")
        XCTAssertEqual(p.items[0].displayNumber, "1000123-64.2026.8.26.0100")
        XCTAssertEqual(p.items[1].displayNumber, "Ficha 0009")
        XCTAssertTrue(p.items[1].isCase)
        XCTAssertEqual(p.items[0].distributedAt?.iso, "2026-01-01")
        XCTAssertEqual(p.items[1].responsibleTeamName, "Cível")
    }

    func testDecodesOverview() throws {
        let o = try decode(MatterOverview.self, MatterFixtures.overview)
        XCTAssertTrue(o.honoraryBanner)
        XCTAssertEqual(o.movements.total, 12)
        XCTAssertEqual(o.instances.root.instance, "FIRST")
        XCTAssertEqual(o.instances.items.first?.court?.code, "TJSP")
        XCTAssertEqual(o.demands.totals.corrected, "1250.40")
        XCTAssertEqual(o.nextActivities.overdue, 1)
        XCTAssertEqual(o.nextActivities.items.first?.dueDate?.iso, "2026-11-25")
        XCTAssertEqual(o.documents.items.first?.fileName, "procuracao.pdf")
        XCTAssertEqual(o.honoraries?.toBill, "3000.00")
        XCTAssertNil(o.expenses)
        XCTAssertEqual(o.attachments.children.count, 1)
        let replaced = o.replacing(matter: o.matter)
        XCTAssertEqual(replaced, o)
    }

    func testDecodesMovementAndParsesCourtText() throws {
        let mv = try decode(MatterMovement.self, MatterFixtures.movement)
        XCTAssertFalse(mv.isManual)
        XCTAssertEqual(mv.parsed.title, "Audiência de conciliação designada")
        XCTAssertEqual(mv.parsed.body, "Para 10/12/2026 às 14:00.")
        XCTAssertEqual(mv.movedBy, "Cartório da 3ª Vara")
        XCTAssertEqual(mv.parsed.kind, .hearing)
        XCTAssertEqual(mv.linkedActivities?.first?.title, "Audiência de conciliação")
        XCTAssertEqual(mv.provenance?["source"]?.stringValue, "datajud")
    }

    func testDecodesGlobalMovementWithMatter() throws {
        let json = #"{"items":[{"id":"mv2","matterId":"cm1","instanceId":"in1","source":"PUBLICATION","occurredAt":"2026-11-01T03:00:00.000Z","contentHtml":"<p>Intimação</p>","responsibleId":"u1","createdById":"u1","shareWithClient":true,"responsibleName":"Carla","createdByName":"Carla","permissions":{"canEdit":false,"canDelete":false},"matter":{"id":"cm1","title":"Ana x Banco","type":"LAWSUIT","cnjNumber":null}}],"nextCursor":null,"total":1}"#
        let page = try decode(Page<MatterMovement>.self, json)
        let mv = try XCTUnwrap(page.items.first)
        XCTAssertEqual(mv.matter?.title, "Ana x Banco")
        XCTAssertFalse(mv.isManual, "andamento de publicação não é editável")
        XCTAssertEqual(mv.movedBy, "Carla")
        XCTAssertNil(mv.linkedActivities)
    }

    func testDecodesDemandsAndReferenceTypes() throws {
        let json = #"{"matter":{"id":"cm1","title":"Ana x Banco","type":"LAWSUIT","canEdit":true},"items":[\#(MatterFixtures.demand)],"totals":{"original":"1000.00","corrected":"1250.40","provision":"500.00","correctedProvision":"625.20"},"lastCorrectedAt":null}"#
        let r = try decode(MatterDemandsResponse.self, json)
        XCTAssertEqual(r.items.first?.baseDate.iso, "2025-01-01")
        XCTAssertEqual(r.items.first?.riskLabel, "Possível")
        XCTAssertEqual(r.matter.canEdit, true)
        let types = #"{"economicIndexes":[{"value":"IPCA","label":"IPCA","hasSeries":true,"lastMonth":"2026-10"},{"value":"INPC","label":"INPC","hasSeries":false,"lastMonth":null}],"chargeTypes":[{"value":1,"label":"Original"},{"value":2,"label":"Corrigido"}],"interestTypes":[],"penaltyTypes":[],"riskTypes":[{"value":1,"label":"Provável"},{"value":2,"label":"Possível"},{"value":3,"label":"Remoto"}]}"#
        let t = try decode(MatterDemandTypes.self, types)
        XCTAssertEqual(t.economicIndexes[0].display, "IPCA (até 10/2026)")
        XCTAssertEqual(t.economicIndexes[1].display, "INPC")
        XCTAssertEqual(t.riskTypes.count, 3)
        let recalc = #"{"items":[],"totals":{"original":"0.00","corrected":"0.00","provision":"0.00","correctedProvision":"0.00"},"lastCorrectedAt":"2026-11-28T17:00:00.000Z","indexMissing":true}"#
        XCTAssertTrue(try decode(MatterDemandRecalc.self, recalc).indexMissing)
    }

    func testDecodesLookupJobAndQuota() throws {
        let lookup = #"{"cnjNumber":"10001236420268260100","court":{"id":"ct1","code":"TJSP","name":"TJSP"},"instance":"FIRST","courtDivision":"1ª Vara Cível de São Paulo/SP","actionType":"Usucapião","subject":null,"claimValue":"12000.50","distributedAt":"2024-03-02","parties":[{"contactId":null,"contactName":"Ana Ribeiro Prado","roleId":"r1","roleName":"Autor","pole":"ACTIVE","isClient":false},{"contactId":"c9","contactName":"Comercial Horizonte Ltda.","roleId":null,"roleName":"Requerido","pole":"PASSIVE","isClient":true}]}"#
        let l = try decode(MatterLookupResult.self, lookup)
        XCTAssertEqual(l.distributedAt?.iso, "2024-03-02")
        XCTAssertEqual(l.parties.count, 2)
        let merged = l.mergedParties(into: [MatterPartyInput(pole: "ACTIVE"), MatterPartyInput(pole: "PASSIVE")])
        XCTAssertEqual(merged.count, 2)
        XCTAssertEqual(merged[0].contactName, "Ana Ribeiro Prado")
        XCTAssertNil(merged[0].contactId)
        XCTAssertEqual(merged[1].contactId, "c9")
        XCTAssertEqual(merged[1].roleName, "Requerido", "qualificação nova vai por nome")

        let job = #"{"id":"j1","name":"matters.bulk","state":"completed","progress":100,"result":{"action":"CLOSE","total":3,"done":2,"failed":1,"errors":[{"id":"cm3","title":"Ana x Banco","message":"Acesso negado."}]},"failedReason":null}"#
        let st = try decode(MatterJobStatus.self, job)
        XCTAssertTrue(st.isFinished)
        XCTAssertEqual(st.progressPercent, 100)
        XCTAssertEqual(st.result?.errors.first?.id, "cm3")

        let quota = #"{"limit":50,"active":12,"suspended":0,"available":38,"used":12,"remaining":38,"provider":"mock","sandbox":true}"#
        XCTAssertEqual(try decode(MatterMonitoringQuota.self, quota).available, 38)
        let linked = String(MatterFixtures.detail.trimmingCharacters(in: .whitespacesAndNewlines).dropLast()) + #","quota":{"limit":5,"active":5,"suspended":1,"available":0}}"#
        XCTAssertEqual(try decode(MatterDetail.self, linked).quota?.suspended, 1)
    }

    func testDecodesLinkedRows() throws {
        let activities = #"{"items":[{"id":"a1","type":"HEARING","title":"Audiência de instrução","titleItemId":"ti1","description":null,"status":"OPEN","priority":0,"startAt":"2026-12-10T17:00:00.000Z","endAt":null,"allDay":false,"dueDate":"2026-12-10T00:00:00.000Z","location":null,"modality":"VIRTUAL","responsibleId":"u1","responsibleTeamId":null,"responsibleTeam":null,"createdById":"u1","participantIds":["u2"],"matterId":"cm1","overdue":false,"completedAt":null,"sourceMovementId":"mv1","version":1},{"id":"a2","type":"RECORD","title":"Registro","status":"OPEN","startAt":"2026-11-01T03:00:00.000Z","allDay":true,"dueDate":null,"responsibleId":"u1","createdById":"u1","participantIds":[]}],"nextCursor":null,"total":2}"#
        let a = try decode(Page<MatterActivityRow>.self, activities)
        XCTAssertEqual(a.items[0].activityType, .hearing)
        XCTAssertEqual(a.items[0].dueDate?.iso, "2026-12-10")
        XCTAssertEqual(a.items[1].activityType, .record)
        XCTAssertEqual(a.items[0].ref?.participantIds, ["u2"])

        let docs = #"{"items":[{"id":"d1","kind":"LINK","description":"Petição no e-SAJ","url":"https://esaj.example/x","fileName":null,"mimeType":null,"sizeBytes":null,"templateId":null,"template":null,"matterId":"cm1","matter":{"id":"cm1","title":"Ana x Banco","type":"LAWSUIT"},"consultationId":null,"consultation":null,"contactId":null,"contact":null,"responsibleId":"u1","createdById":"u1","shareWithClient":false,"canEdit":true,"createdAt":"2026-10-01T10:00:00.000Z","updatedAt":"2026-10-01T10:00:00.000Z"}],"nextCursor":null,"total":1}"#
        let d = try decode(Page<MatterDocumentRow>.self, docs)
        XCTAssertTrue(d.items[0].isLink)
        XCTAssertEqual(d.items[0].canEdit, true)

        let templates = #"[{"id":"tp1","title":"Procuração","contentHtml":"<p>x</p>","fileName":"Procuração - {{cliente.nome}}","storageKey":null,"customVariables":null,"position":0,"authorId":null,"authorName":"Orvya"},{"id":"tp2","title":"Contrato","storageKey":"t/k.docx","customVariables":[{"name":"Valor","label":"Valor do contrato"}],"authorName":"Carla"}]"#
        let t = try decode([MatterDocumentTemplate].self, templates)
        XCTAssertFalse(t[0].isWord)
        XCTAssertTrue(t[1].isWord)
        XCTAssertEqual(t[1].customVariables?.first?.label, "Valor do contrato")

        let hons = #"{"items":[{"id":"h1","kind":"SUCCESS_PERCENTAGE","description":"Êxito","value":null,"successPct":"20","dueDate":null,"status":"PENDING_SUCCESS","billId":null,"clientId":"c1","responsibleId":"u1","alertOnClose":true,"client":{"id":"c1","name":"Ana"}}],"nextCursor":null,"total":1}"#
        let h = try decode(Page<MatterHonoraryRow>.self, hons)
        XCTAssertTrue(h.items[0].isEditable)
        let exps = #"{"items":[{"id":"e1","kind":"CLIENT_EXPENSE","description":"Custas","value":"150.5","date":"2026-10-10T00:00:00.000Z","status":"REIMBURSED","billId":"b1","clientId":"c1","responsibleId":"u1","attachments":[]}],"nextCursor":null,"total":1}"#
        let e = try decode(Page<MatterExpenseRow>.self, exps)
        XCTAssertFalse(e.items[0].isEditable)
        XCTAssertEqual(e.items[0].date?.iso, "2026-10-10")

        let suggestions = #"{"items":[{"movementId":"mv1","excerpt":"Audiência designada","action":"CREATE","activities":[],"canApply":true,"feedback":null,"event":"SCHEDULED","title":"Audiência de conciliação","date":"2026-12-10","time":"14:00","previousDate":null,"modality":"VIRTUAL","location":null,"courthouse":null,"courtRoom":null,"meetingUrl":"https://meet.example/x","rule":"SCHEDULED/AGENDADA_PARA","confidence":0.4}]}"#
        let s = try decode(MatterHearingSuggestions.self, suggestions)
        XCTAssertEqual(s.items[0].label, "Criar audiência · 10/12/2026 · 14:00 · Virtual")
        XCTAssertTrue(s.items[0].isLowConfidence)

        let contacts = #"{"items":[{"id":"c1","name":"Ana","documents":{"cpf":"12345678909"}},{"id":"c2","name":"Banco","documents":{"cnpj":"11222333000181"}},{"id":"c3","name":"X","documents":null}],"nextCursor":null}"#
        struct P: Decodable { let items: [MatterContactDocuments] }
        let c = try decode(P.self, contacts)
        XCTAssertEqual(c.items.map(\.label), ["123.456.789-09", "11.222.333/0001-81", ""])

        let consults = #"{"items":[{"id":"cs1","subject":"Consulta","status":"ACTIVE","clientIds":["c1"],"clients":[{"id":"c1","name":"Ana"}],"matter":null,"responsibleId":"u1","responsibleName":"Carla","lastNoteAt":"2026-11-01T10:00:00.000Z","notesCount":2,"closedAt":null,"createdAt":"2026-10-01T10:00:00.000Z","permissions":{"canEdit":true,"canDelete":true}}],"nextCursor":null,"total":1,"grandTotal":4}"#
        XCTAssertEqual(try decode(Page<MatterConsultationRow>.self, consults).items.first?.notesCount, 2)
    }
}

final class MattersRulesTests: XCTestCase {
    func testTitleFromPoles() {
        let t = MatterTitle.make([
            ("Banco Alfa", "Réu", "PASSIVE"), ("Ana Silva", "Autor", "ACTIVE"), ("Bruna Souza", "Autor", nil), ("Banco Beta", "Réu", nil),
        ])
        XCTAssertEqual(t, "Ana Silva e Outro x Banco Alfa e Outro")
        XCTAssertEqual(MatterTitle.make([("Ana", "", nil)]), "Ana")
        XCTAssertEqual(MatterTitle.make([]), "Processo sem partes")
        XCTAssertEqual(MatterTitle.make([("Terceiro", "Assistente", "THIRD"), ("Ana", "Requerente", nil)]), "Ana")
    }

    func testPolesAndOpposites() {
        XCTAssertEqual(MatterPoles.pole(forRole: "réu"), "PASSIVE")
        XCTAssertEqual(MatterPoles.pole(forRole: " Exequente "), "ACTIVE")
        XCTAssertEqual(MatterPoles.pole(forRole: "Reclamada"), "PASSIVE")
        XCTAssertNil(MatterPoles.pole(forRole: "Perito"))
        XCTAssertEqual(MatterPoles.oppositeRole(of: "Autor"), "Réu")
        XCTAssertEqual(MatterPoles.oppositeRole(of: "Executado"), "Exequente")
        XCTAssertEqual(MatterPoles.editablePole(nil, roleName: nil, isClient: true), "ACTIVE")
        XCTAssertEqual(MatterPoles.withEmptyPoles([MatterPartyInput(pole: "ACTIVE")]).map(\.pole), ["ACTIVE", "PASSIVE"])
    }

    func testCnjValidationAndMask() {
        XCTAssertTrue(MatterCNJ.isValid("1000123-64.2026.8.26.0100"))
        XCTAssertTrue(MatterCNJ.isValid("10001236420268260100"))
        XCTAssertFalse(MatterCNJ.isValid("1000123-00.2026.8.26.0100"))
        XCTAssertFalse(MatterCNJ.isValid("123"))
        let made = MatterCNJ.make(n7: "1200000", year: "2026", j: "8", tr: "26", origin: "9999")
        XCTAssertTrue(MatterCNJ.isValid(made))
        XCTAssertEqual(MatterCNJ.mask("1000123642026"), "1000123-64.2026")
        XCTAssertEqual(MatterCNJ.mask("10001236420268260100"), "1000123-64.2026.8.26.0100")
    }

    func testCourtDedupe() {
        XCTAssertEqual(MatterCourtText.format(["3º Juizado Especial Cível de Cascavel/PR", "3° JUIZADO ESPECIAL CÍVEL", nil]), "3º Juizado Especial Cível de Cascavel/PR")
        XCTAssertEqual(MatterCourtText.format(["1ª Vara Cível", "Foro Central"]), "1ª Vara Cível / Foro Central")
        XCTAssertEqual(MatterCourtText.format(["Vara", "1ª Vara Cível"]), "1ª Vara Cível")
        XCTAssertEqual(MatterCourtText.format([" ", nil]), "")
    }

    func testMovementParsingAndKinds() {
        let manual = MatterMovementText(html: "<p>Juntada de petição</p><p>Protocolo 123 &amp; anexos</p>")
        XCTAssertEqual(manual.title, "")
        XCTAssertEqual(manual.body, "Juntada de petição\nProtocolo 123 & anexos")
        XCTAssertNil(manual.by)
        XCTAssertEqual(MatterMovementKind.classify("Conclusos para despacho"), nil)
        XCTAssertEqual(MatterMovementKind.classify("Despacho proferido"), .decision)
        XCTAssertEqual(MatterMovementKind.classify("Expedição de intimação"), .summons)
        XCTAssertEqual(MatterMovementKind.classify("Decurso de prazo"), .deadline)
        XCTAssertEqual(MatterHTML.firstStrong("<p><b class=\"x\">Sentença</b> publicada</p>"), "Sentença")
    }

    func testHtmlRoundTrip() {
        let html = MatterHTML.fromPlainText("Primeira linha\nsegunda <b>\n\nOutro parágrafo")
        XCTAssertEqual(html, "<p>Primeira linha<br>segunda &lt;b&gt;</p><p>Outro parágrafo</p>")
        XCTAssertEqual(MatterHTML.toEditableText(html), "Primeira linha\nsegunda <b>\n\nOutro parágrafo")
        XCTAssertEqual(MatterHTML.plainText("<ul><li>Um</li><li>Dois</li></ul>"), "• Um\n• Dois")
        XCTAssertEqual(MatterHTML.decodeEntities("&#231;&#x41;&nbsp;&quot;"), "çA \"")
    }

    func testElapsedAndPercent() {
        let today = LocalDate(year: 2026, month: 11, day: 28)
        XCTAssertEqual(MatterElapsed.since(LocalDate(year: 2017, month: 9, day: 1), today: today), "há 9 anos e 2 meses")
        XCTAssertEqual(MatterElapsed.since(LocalDate(year: 2026, month: 11, day: 10), today: today), "há menos de 1 mês")
        XCTAssertNil(MatterElapsed.since(LocalDate(year: 2027, month: 1, day: 1), today: today))
        XCTAssertEqual(MatterPercent.format("1.5"), "1,5%")
        XCTAssertEqual(MatterPercent.editable("12.3456"), "12,3456")
        XCTAssertEqual(MatterPercent.format(nil), "")
    }

    func testBulkMessages() {
        XCTAssertEqual(MatterBulkAction.close.runningMessage(count: 3), "Encerrando 3 processos")
        XCTAssertEqual(MatterBulkAction.markImportant.runningMessage(count: 1), "Marcando 1 processo como importante")
        XCTAssertEqual(MatterBulkAction.close.doneMessage(done: 3, failed: 0), "3 processos encerrados com sucesso.")
        XCTAssertEqual(MatterBulkAction.delete.doneMessage(done: 1, failed: 0), "1 processo excluído com sucesso.")
        XCTAssertEqual(MatterBulkAction.close.doneMessage(done: 2, failed: 1), "2 de 3 processos encerrados; 1 falhou.")
    }

    func testFiltersCountAndJson() throws {
        var f = MatterFilters.default
        XCTAssertEqual(f.activeCount, 1, "a situação padrão conta")
        XCTAssertFalse(f.isFiltering)
        f.important = true
        f.lastMovement = MatterPeriodFilter(kind: "NO_MOVEMENT")
        f.monitorStatus = ["LINKED", "FAILED"]
        XCTAssertEqual(f.activeCount, 5)
        XCTAssertTrue(f.isFiltering)
        let obj = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(f.json.utf8)) as? [String: Any])
        XCTAssertEqual(obj["status"] as? String, "ACTIVE")
        XCTAssertEqual((obj["lastMovement"] as? [String: Any])?["kind"] as? String, "NO_MOVEMENT")
        XCTAssertTrue((obj["lastMovement"] as? [String: Any])?["from"] is NSNull)
    }
}

final class MattersEncodingTests: XCTestCase {
    private func json(_ value: some Encodable) throws -> [String: Any] {
        let data = try OrvyaJSON.encoder().encode(value)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    func testMatterInputSendsNullsAndDerivedTitle() throws {
        var input = MatterInput(type: "LAWSUIT", parties: [
            MatterPartyInput(contactId: "c1", contactLabel: "Ana", roleId: "r1", roleLabel: "Autor", pole: "ACTIVE", isClient: true),
            MatterPartyInput(contactName: "Banco Novo", roleName: "Réu", pole: "PASSIVE"),
            MatterPartyInput(pole: "PASSIVE"),
        ], cnjNumber: "1000123-64.2026.8.26.0100", claimValue: nil, responsibleId: "u1")
        input.tribunalUrl = "  "
        let body = try json(input.normalized())
        XCTAssertEqual(body["title"] as? String, "Ana x Banco Novo")
        XCTAssertEqual(body["cnjNumber"] as? String, "10001236420268260100")
        XCTAssertTrue(body["claimValue"] is NSNull, "valor nulo limpa a coluna")
        XCTAssertTrue(body["tribunalUrl"] is NSNull)
        XCTAssertNil(body["fromConsultationId"])
        let parties = try XCTUnwrap(body["parties"] as? [[String: Any]])
        XCTAssertEqual(parties.count, 2, "linha vazia não vai")
        XCTAssertTrue(parties[0]["contactName"] is NSNull, "contato existente vai só pelo id")
        XCTAssertEqual(parties[1]["contactName"] as? String, "Banco Novo")
        XCTAssertEqual(parties[1]["roleName"] as? String, "Réu")
        XCTAssertEqual(parties[0]["isMainClient"] as? Bool, false)
    }

    func testCaseClearsJudicialFields() throws {
        let input = MatterInput(type: "CASE", parties: [MatterPartyInput(contactId: "c1", contactLabel: "Ana", roleId: "r1", pole: "ACTIVE", isClient: true)],
                                cnjNumber: "10001236420268260100", tribunalUrl: "https://x", claimValue: "10", distributedAt: LocalDate(iso: "2026-01-01"),
                                responsibleId: "u1", visibility: "TEAM", teamId: nil)
        let body = try json(input.normalized())
        XCTAssertTrue(body["cnjNumber"] is NSNull)
        XCTAssertTrue(body["claimValue"] is NSNull)
        XCTAssertTrue(body["distributedAt"] is NSNull)
        XCTAssertEqual(body["visibility"] as? String, "TEAM")
    }

    func testEditGroupMergeKeepsOtherFields() throws {
        let m = try OrvyaJSON.decoder().decode(MatterDetail.self, from: Data(MatterFixtures.detail.utf8))
        var edited = MatterInput(m)
        edited.subject = "Novo assunto"
        edited.claimValue = "1"
        let merged = MatterEditGroup.notes.merge(current: m, edited: edited)
        XCTAssertEqual(merged.subject, "Novo assunto")
        XCTAssertEqual(merged.claimValue, "15800", "fora do grupo fica como está")
        XCTAssertEqual(merged.title, m.title)
        XCTAssertEqual(merged.parties.count, 2)
        XCTAssertNil(merged.parties[0].contactName)

        var process = MatterInput(m)
        process.courtDivision = m.courtText
        let unchanged = MatterEditGroup.process.merge(current: m, edited: process)
        XCTAssertEqual(unchanged.courtForum, "Foro Central", "juízo inalterado mantém os campos legados")
        process.courtDivision = "5ª Vara Cível"
        let changed = MatterEditGroup.process.merge(current: m, edited: process)
        XCTAssertEqual(changed.courtDivision, "5ª Vara Cível")
        XCTAssertNil(changed.courtForum)

        var parties = MatterInput(m)
        parties.parties.append(MatterPartyInput(contactName: "Carlos", roleName: "Réu", pole: "PASSIVE"))
        XCTAssertEqual(MatterEditGroup.parties.merge(current: m, edited: parties).title, "Ana Silva x Banco Alfa e Outro")
    }

    func testMovementDemandAndInstanceBodies() throws {
        let mv = try json(MatterMovementInput(contentHtml: "<p>x</p>", responsibleId: nil, date: LocalDate(year: 2026, month: 11, day: 28), time: nil, instanceId: nil, shareWithClient: false))
        XCTAssertEqual(mv["date"] as? String, "2026-11-28")
        XCTAssertTrue(mv["time"] is NSNull)
        let d = try json(MatterDemandInput(subject: " Danos ", originalValue: "10.00", baseDate: LocalDate(year: 2025, month: 1, day: 1), indexCode: "",
                                           interestPct: "1,5", penaltyPct: nil, risk: nil, provisionPct: ""))
        XCTAssertEqual(d["subject"] as? String, "Danos")
        XCTAssertTrue(d["indexCode"] is NSNull)
        XCTAssertEqual(d["interestPct"] as? String, "1,5")
        XCTAssertTrue(d["provisionPct"] is NSNull)
        let inst = try json(MatterInstanceInput(kind: "APPEAL", mode: "MANUAL", parentId: nil, instance: "SECOND", courtId: "ct1", searchType: "CNJ",
                                                cnjNumber: "1000123-64.2026.8.26.0100", monitor: false))
        XCTAssertTrue(inst["searchType"] is NSNull, "tipo de pesquisa só no modo AUTO")
        XCTAssertEqual(inst["cnjNumber"] as? String, "10001236420268260100")
    }
}

final class MattersServiceTests: XCTestCase {
    func testUpdateSendsIfMatchAndSearchBody() async throws {
        let t = MockTransport()
        t.on("GET", "/auth/csrf") { _ in .init(status: 200, body: #"{"csrfToken":"c1"}"#, headers: ["Set-Cookie": "orvya_csrf=c1; path=/"]) }
        t.on("PUT", "/matters/cm1matter") { req in
            XCTAssertEqual(req.value(forHTTPHeaderField: "If-Match"), "3")
            return .init(status: 200, body: MatterFixtures.detail)
        }
        t.on("POST", "/matters/search") { req in
            let body = (try? JSONSerialization.jsonObject(with: req.httpBody ?? Data())) as? [String: Any]
            XCTAssertEqual(body?["sort"] as? String, "title:asc")
            XCTAssertEqual(body?["limit"] as? Int, 30)
            XCTAssertEqual(body?["q"] as? String, "ana")
            return .init(status: 200, body: MatterFixtures.listPage)
        }
        let svc = MattersService(client: makeClient(t, store: InMemoryCredentialStore(.init(sessionToken: "s1", csrfToken: "c1"))))
        let m = try await svc.update("cm1matter", MatterInput(), version: 3)
        XCTAssertEqual(m.id, "cm1matter")
        var f = MatterFilters.default
        f.q = "ana"
        let page = try await svc.search(f, sort: .titleAsc)
        XCTAssertEqual(page.grandTotal, 57)
    }

    func testVersionConflictSurfacesCode() async throws {
        let t = MockTransport()
        t.on("PUT", "/matters/x") { _ in .init(status: 409, body: #"{"error":{"code":"VERSION_CONFLICT","message":"O registro foi alterado por outra pessoa."}}"#) }
        let svc = MattersService(client: makeClient(t, store: InMemoryCredentialStore(.init(sessionToken: "s1", csrfToken: "c1"))))
        do {
            _ = try await svc.update("x", MatterInput(), version: 1)
            XCTFail("esperava 409")
        } catch let e as APIError {
            XCTAssertEqual(e.code, "VERSION_CONFLICT")
            XCTAssertEqual(e.status, 409)
        }
    }

    func testRunBulkPollsJobsAndCollectsFailures() async throws {
        let t = MockTransport()
        let polls = MatterTestCounter()
        t.on("POST", "/matters/bulk") { req in
            let body = (try? JSONSerialization.jsonObject(with: req.httpBody ?? Data())) as? [String: Any]
            XCTAssertEqual(body?["action"] as? String, "CHANGE_RESPONSIBLE")
            XCTAssertEqual((body?["params"] as? [String: Any])?["responsibleId"] as? String, "u2")
            return .init(status: 202, body: #"{"jobId":"j1"}"#)
        }
        t.on("GET", "/jobs/j1") { _ in
            if polls.next() < 2 { return .init(status: 200, body: #"{"id":"j1","state":"active","progress":50,"result":null,"failedReason":null}"#) }
            return .init(status: 200, body: #"{"id":"j1","state":"completed","progress":100,"result":{"action":"CHANGE_RESPONSIBLE","total":2,"done":1,"failed":1,"errors":[{"id":"b","message":"Acesso negado."}]},"failedReason":null}"#)
        }
        let svc = MattersService(client: makeClient(t, store: InMemoryCredentialStore(.init(sessionToken: "s1", csrfToken: "c1"))))
        let r = try await svc.runBulk(.changeResponsible, ids: ["a", "b"], responsibleId: "u2", pollInterval: 1_000_000)
        XCTAssertEqual(r.done, 1)
        XCTAssertEqual(r.failed, ["b"])
        XCTAssertEqual(r.errors.first?.message, "Acesso negado.")
    }

    func testMovementsQueryAndExportFilters() async throws {
        let t = MockTransport()
        t.on("GET", "/matters/cm1/movements") { req in
            XCTAssertEqual(req.url?.query, "limit=30&instanceId=ROOT")
            return .init(status: 200, body: #"{"items":[],"nextCursor":null,"total":0}"#)
        }
        t.on("GET", "/matters/export") { req in
            let items = URLComponents(url: req.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let filters = items.first { $0.name == "filters" }?.value ?? ""
            XCTAssertTrue(filters.contains(#""status":"CLOSED""#), filters)
            return .init(status: 200, body: "PK", headers: ["Content-Disposition": #"attachment; filename="processos-20261128.xlsx""#, "Content-Type": "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"])
        }
        let svc = MattersService(client: makeClient(t, store: InMemoryCredentialStore(.init(sessionToken: "s1", csrfToken: "c1"))))
        let page = try await svc.movements("cm1", source: "ALL", instanceId: "ROOT")
        XCTAssertEqual(page.total, 0)
        let file = try await svc.exportList(MatterFilters(status: "CLOSED"))
        XCTAssertEqual(file.fileName, "processos-20261128.xlsx")
    }
}

/// Contador seguro entre tarefas (respostas do transporte de teste).
final class MatterTestCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    func next() -> Int {
        lock.lock()
        defer { lock.unlock() }
        value += 1
        return value
    }
}
