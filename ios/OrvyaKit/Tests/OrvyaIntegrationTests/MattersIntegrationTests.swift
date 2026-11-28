import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import OrvyaKit

/// Processos contra o backend real (seed de demonstração: escritórios Silva e Oliveira). Cada teste cria o que usa,
/// com nomes `IT.uniqueSuffix()`, e apaga no fim (tearDown), mesmo quando uma verificação falha.
final class MattersIntegrationTests: XCTestCase {
    private var cleanups: [@Sendable () async -> Void] = []

    override func tearDown() async throws {
        for cleanup in cleanups.reversed() { await cleanup() }
        cleanups = []
        try await super.tearDown()
    }

    private func onTeardown(_ block: @escaping @Sendable () async -> Void) { cleanups.append(block) }

    // MARK: - Apoio

    /// Número CNJ válido e único (origem 0100; a origem 9999 simula "não encontrado" no provedor fictício).
    private static func uniqueCnj() -> String {
        let n7 = String(format: "%07d", Int.random(in: 1_000_000...9_999_999))
        return MatterCNJ.make(n7: n7, year: "2026", j: "8", tr: "26", origin: "0100")
    }

    private struct Fixture {
        let clientId: String
        let otherId: String
        let roleAutor: SuggestOption
        let roleReu: SuggestOption
    }

    /// Dois contatos do seed e as qualificações Autor/Réu (globais).
    private func fixture(_ s: IT.Session) async throws -> Fixture {
        // Um cliente do seed (não muda o cadastro ao virar cliente do processo) e outro contato para a parte contrária.
        let clients: Page<JSONValue> = try await s.client.send(.get("/contacts", query: [URLQueryItem(name: "isClient", value: "true"), URLQueryItem(name: "limit", value: "5")]))
        let any: Page<JSONValue> = try await s.client.send(.get("/contacts", query: [URLQueryItem(name: "limit", value: "20")]))
        let clientIds = clients.items.filter { $0["isClient"]?.boolValue != false }.compactMap { $0["id"]?.stringValue }
        let allIds = any.items.compactMap { $0["id"]?.stringValue }
        guard let clientId = clientIds.first ?? allIds.first, let otherId = allIds.first(where: { $0 != clientId }) else {
            throw XCTSkip("seed sem contatos suficientes")
        }
        let ids = [clientId, otherId]
        let lookup = LookupService(client: s.client)
        let autor = try await lookup.suggest(.stakeholderRole, query: "Autor", limit: 50).first { $0.label == "Autor" }
        let reu = try await lookup.suggest(.stakeholderRole, query: "Réu", limit: 50).first { $0.label == "Réu" }
        guard let autor, let reu else { throw XCTSkip("qualificações Autor/Réu ausentes no seed") }
        return Fixture(clientId: ids[0], otherId: ids[1], roleAutor: autor, roleReu: reu)
    }

    private func newMatter(_ s: IT.Session, _ f: Fixture, type: String = "LAWSUIT", visibility: String = "PUBLIC", subject: String) async throws -> MatterDetail {
        let input = MatterInput(type: type, parties: [
            MatterPartyInput(contactId: f.clientId, contactLabel: "Cliente", roleId: f.roleAutor.id, roleLabel: "Autor", pole: "ACTIVE", isClient: true, isMainClient: true),
            MatterPartyInput(contactId: f.otherId, contactLabel: "Contrária", roleId: f.roleReu.id, roleLabel: "Réu", pole: "PASSIVE"),
        ], instance: "FIRST", cnjNumber: type == "LAWSUIT" ? Self.uniqueCnj() : nil, subject: subject, claimValue: type == "LAWSUIT" ? "15800.50" : nil,
           distributedAt: LocalDate(year: 2026, month: 9, day: 15), responsibleId: s.me.user.id, visibility: visibility)
        let svc = MattersService(client: s.client)
        let m = try await svc.create(input)
        let client = s.client
        onTeardown { try? await MattersService(client: client).delete(m.id) }
        return m
    }

    // MARK: - Fluxo completo do coordenador

    func testCreateReadEditActionsAndDelete() async throws {
        let s = try await IT.login(.coordinator)
        let f = try await fixture(s)
        let svc = MattersService(client: s.client)
        let tag = IT.uniqueSuffix()
        let m = try await newMatter(s, f, subject: "Assunto \(tag)")
        XCTAssertEqual(m.type, "LAWSUIT")
        XCTAssertEqual(m.parties.count, 2)
        XCTAssertEqual(m.mainClient?.contactId, f.clientId)
        XCTAssertEqual(m.claimValue, "15800.5")
        XCTAssertEqual(m.distributedAt?.iso, "2026-09-15")
        XCTAssertTrue(m.permissions.canEdit)
        XCTAssertTrue(m.permissions.canDelete)
        XCTAssertFalse(m.title.isEmpty)

        // Lista com busca pelo assunto e pelo número.
        var filters = MatterFilters.default
        filters.q = tag
        let found = try await svc.search(filters)
        XCTAssertEqual(found.items.map(\.id), [m.id])
        XCTAssertGreaterThanOrEqual(found.grandTotal, found.total)
        filters.q = m.cnjNumber
        let value1 = try await svc.search(filters).items.contains { $0.id == m.id }
        XCTAssertTrue(value1)
        filters.q = tag
        filters.status = "CLOSED"
        let value2 = try await svc.search(filters).items.isEmpty
        XCTAssertTrue(value2, "processo ativo não aparece entre os encerrados")

        // Detalhe e visão geral.
        let detail = try await svc.get(m.id)
        XCTAssertEqual(detail.version, m.version)
        let ov = try await svc.overview(m.id)
        XCTAssertEqual(ov.matter.id, m.id)
        XCTAssertEqual(ov.movements.total, 0)
        XCTAssertEqual(ov.demands.count, 0)

        // Edição por grupo com If-Match; versão antiga conflita.
        var edited = MatterInput(detail)
        edited.notes = "Observação \(tag)"
        let saved = try await svc.update(m.id, MatterEditGroup.notes.merge(current: detail, edited: edited), version: detail.version)
        XCTAssertEqual(saved.notes, "Observação \(tag)")
        XCTAssertEqual(saved.claimValue, "15800.5", "fora do grupo continua igual")
        XCTAssertGreaterThan(saved.version, detail.version)
        await XCTAssertAPIError(try await svc.update(m.id, MatterInput(detail).normalized(), version: detail.version), status: 409, code: "VERSION_CONFLICT")

        // Importante, encerrar e ativar.
        try await svc.setImportant(m.id, true)
        let value3 = try await svc.get(m.id).isImportant
        XCTAssertTrue(value3)
        let closed = try await svc.close(m.id)
        XCTAssertEqual(closed.status, "CLOSED")
        XCTAssertNotNil(closed.closedAt)
        let reopened = try await svc.reopen(m.id)
        XCTAssertEqual(reopened.status, "ACTIVE")

        // Instância atual, recurso manual e monitoramento desligado.
        let current = try await svc.setCurrentInstance(m.id, "SECOND")
        XCTAssertEqual(current.instance, "SECOND")
        let courts = try await LookupService(client: s.client).suggest(.court, query: "TJ", limit: 5)
        if let court = courts.first {
            let row = try await svc.addInstance(m.id, MatterInstanceInput(kind: "APPEAL", mode: "MANUAL", parentId: nil, instance: "SECOND", courtId: court.id,
                                                                         searchType: nil, cnjNumber: nil, monitor: false))
            XCTAssertEqual(row.kind, "APPEAL")
            XCTAssertFalse(row.isMonitored)
            let list = try await svc.instances(m.id)
            XCTAssertTrue(list.items.contains { $0.id == row.id })
            await XCTAssertAPIError(try await svc.addInstance(m.id, MatterInstanceInput(kind: "APPEAL", mode: "MANUAL", parentId: nil, instance: "FIRST",
                                                                                         courtId: court.id, searchType: nil, cnjNumber: nil, monitor: false)), status: 422)
        }

        // Partes avulsas: incluir e remover um envolvido.
        let withParty = try await svc.addParty(m.id, MatterPartyInput(contactName: "Envolvido \(tag)", pole: "THIRD"))
        // O backend padroniza a capitalização de nomes próprios.
        let added = try XCTUnwrap(withParty.first { $0.contactName.lowercased() == "envolvido \(tag)".lowercased() })
        let without = try await svc.removeParty(m.id, partyId: added.id)
        XCTAssertFalse(without.contains { $0.id == added.id })
        let createdContact = added.contactId
        let contactsClient = s.client
        onTeardown { try? await contactsClient.execute(.delete("/contacts/\(createdContact)")) }
        let parties = try await svc.parties(m.id)
        let onlyClient = try XCTUnwrap(parties.first { $0.isClient })
        await XCTAssertAPIError(try await svc.removeParty(m.id, partyId: onlyClient.id), status: 422, code: "MATTER_NEEDS_CLIENT")

        // Exclusão: some da lista e do detalhe.
        try await svc.delete(m.id)
        await XCTAssertAPIError(try await svc.get(m.id), status: 404)
        filters.status = "ALL"
        let value4 = try await svc.search(filters).items.isEmpty
        XCTAssertTrue(value4)
    }

    func testMovementsPositionAndGlobalList() async throws {
        let s = try await IT.login(.coordinator)
        let f = try await fixture(s)
        let svc = MattersService(client: s.client)
        let tag = IT.uniqueSuffix()
        let m = try await newMatter(s, f, subject: "Andamentos \(tag)")

        let older = try await svc.createMovement(m.id, MatterMovementInput(contentHtml: MatterHTML.fromPlainText("Juntada \(tag)"), responsibleId: s.me.user.id,
                                                                           date: LocalDate(year: 2026, month: 10, day: 1), time: "10:00", instanceId: nil, shareWithClient: false))
        let newer = try await svc.createMovement(m.id, MatterMovementInput(contentHtml: "<p>Despacho \(tag)</p>", responsibleId: nil,
                                                                           date: LocalDate(year: 2026, month: 10, day: 5), time: nil, instanceId: nil, shareWithClient: true))
        XCTAssertTrue(older.isManual)
        XCTAssertEqual(older.permissions?.canEdit, true)
        XCTAssertEqual(newer.shareWithClient, true)
        XCTAssertEqual(newer.responsibleId, s.me.user.id, "sem responsável, fica o usuário")

        let page = try await svc.movements(m.id)
        XCTAssertEqual(page.total, 2)
        XCTAssertEqual(page.items.map(\.id), [newer.id, older.id], "do mais recente ao mais antigo")
        let value5 = try await svc.movementPosition(m.id, movementId: older.id)
        XCTAssertEqual(value5, 1)
        let value6 = try await svc.movementPosition(m.id, movementId: older.id, source: "MANUAL", instanceId: "ROOT")
        XCTAssertEqual(value6, 1)
        await XCTAssertAPIError(try await svc.movementPosition(m.id, movementId: "inexistente"), status: 404)
        let value7 = try await svc.movements(m.id, q: "Despacho \(tag)").items.map(\.id)
        XCTAssertEqual(value7, [newer.id])
        let value8 = try await svc.movements(m.id, source: "AUTOMATIC").items.isEmpty
        XCTAssertTrue(value8)

        let updated = try await svc.updateMovement(m.id, movementId: older.id, MatterMovementInput(contentHtml: "<p>Juntada corrigida \(tag)</p>", responsibleId: s.me.user.id,
                                                                                                   date: LocalDate(year: 2026, month: 10, day: 2), time: "09:30", instanceId: nil, shareWithClient: false))
        XCTAssertTrue(MatterHTML.plainText(updated.contentHtml).contains("corrigida"))

        // A última movimentação do processo acompanha os andamentos.
        let detail = try await svc.get(m.id)
        XCTAssertNotNil(detail.lastMovementAt)

        let global = try await svc.allMovements(q: tag)
        XCTAssertEqual(Set(global.items.map(\.id)), [older.id, newer.id])
        XCTAssertEqual(global.items.first?.matter?.id, m.id)

        await XCTAssertAPIError(try await svc.createMovement(m.id, MatterMovementInput(contentHtml: "<p> </p>", responsibleId: nil, date: .today, time: nil,
                                                                                        instanceId: nil, shareWithClient: false)), status: 422)
        _ = try await svc.hearingSuggestions(m.id)

        try await svc.deleteMovement(m.id, movementId: older.id)
        try await svc.deleteMovement(m.id, movementId: newer.id)
        let value9 = try await svc.movements(m.id).total
        XCTAssertEqual(value9, 0)
    }

    func testDemandsCrudRecalculateAndExport() async throws {
        let s = try await IT.login(.coordinator)
        let f = try await fixture(s)
        let svc = MattersService(client: s.client)
        let m = try await newMatter(s, f, subject: "Valores \(IT.uniqueSuffix())")
        let types = try await svc.demandTypes()
        XCTAssertFalse(types.economicIndexes.isEmpty)
        XCTAssertEqual(types.riskTypes.map(\.value), [1, 2, 3])

        let d = try await svc.createDemand(m.id, MatterDemandInput(subject: "Danos morais", originalValue: "1000.00", baseDate: LocalDate(year: 2025, month: 1, day: 1),
                                                                   indexCode: nil, interestPct: "1,5", penaltyPct: nil, risk: 2, provisionPct: "50"))
        XCTAssertEqual(d.interestPct, "1.5")
        XCTAssertEqual(d.provisionValue, "500.00")
        XCTAssertEqual(d.riskLabel, "Possível")
        let list = try await svc.demands(m.id)
        XCTAssertEqual(list.items.map(\.id), [d.id])
        XCTAssertEqual(list.totals.original, "1000.00")
        XCTAssertEqual(list.matter.canEdit, true)

        let changed = try await svc.updateDemand(m.id, demandId: d.id, MatterDemandInput(subject: "Danos materiais", originalValue: "600", baseDate: LocalDate(year: 2025, month: 1, day: 1),
                                                                                       indexCode: nil, interestPct: nil, penaltyPct: nil, risk: nil, provisionPct: nil))
        XCTAssertEqual(changed.subject, "Danos materiais")
        XCTAssertEqual(changed.correctedValue, "600")
        let recalc = try await svc.recalculateDemands(m.id)
        XCTAssertEqual(recalc.items.count, 1)
        XCTAssertNotNil(recalc.lastCorrectedAt)

        let xlsx = try await svc.exportDemands(m.id)
        XCTAssertTrue(xlsx.fileName.hasSuffix(".xlsx"))
        XCTAssertGreaterThan(xlsx.data.count, 100)
        let parties = try await svc.exportParties(m.id)
        XCTAssertTrue(parties.fileName.hasSuffix(".xlsx"))

        await XCTAssertAPIError(try await svc.createDemand(m.id, MatterDemandInput(subject: "x", originalValue: "1.00", baseDate: .today, indexCode: "Inexistente",
                                                                                   interestPct: nil, penaltyPct: nil, risk: nil, provisionPct: nil)), status: 422)
        try await svc.deleteDemand(m.id, demandId: d.id)
        let value10 = try await svc.demands(m.id).items.isEmpty
        XCTAssertTrue(value10)
    }

    func testAttachmentsAndBulkJob() async throws {
        let s = try await IT.login(.coordinator)
        let f = try await fixture(s)
        let svc = MattersService(client: s.client)
        let tag = IT.uniqueSuffix()
        let parent = try await newMatter(s, f, subject: "Principal \(tag)")
        let child = try await newMatter(s, f, type: "CASE", subject: "Apenso \(tag)")

        let afterAttach = try await svc.attach(parent.id, childId: child.id)
        XCTAssertTrue(afterAttach.attached.contains { $0.id == child.id })
        await XCTAssertAPIError(try await svc.attach(parent.id, childId: parent.id), status: 422, code: "MATTER_ATTACH_SELF")
        await XCTAssertAPIError(try await svc.attachTo(parent.id, parentId: child.id), status: 422, code: "MATTER_ATTACH_CYCLE")
        let detached = try await svc.detach(child.id)
        XCTAssertNil(detached.parentMatter)
        await XCTAssertAPIError(try await svc.detach(child.id), status: 422, code: "MATTER_NOT_ATTACHED")
        let attachedTo = try await svc.attachTo(child.id, parentId: parent.id)
        XCTAssertEqual(attachedTo.parentMatter?.id, parent.id)

        // Lote assíncrono: marca as duas como importantes e acompanha a tarefa em /jobs/{id}.
        let result = try await svc.runBulk(.markImportant, ids: [parent.id, child.id], pollInterval: 500_000_000, maxWait: 120)
        XCTAssertEqual(result.done, 2)
        XCTAssertTrue(result.failed.isEmpty)
        let value11 = try await svc.get(parent.id).isImportant
        XCTAssertTrue(value11)
        let value12 = try await svc.get(child.id).isImportant
        XCTAssertTrue(value12)
        await XCTAssertAPIError(try await svc.bulk(.changeResponsible, ids: [parent.id]), status: 422)

        // "Selecionar todos os resultados" e exportação com os mesmos filtros.
        var filters = MatterFilters(status: "ALL")
        filters.q = tag
        let allSelected = try await svc.allIds(filters)
        XCTAssertEqual(Set(allSelected), [parent.id, child.id])
        let xlsx = try await svc.exportList(filters)
        XCTAssertTrue(xlsx.fileName.hasSuffix(".xlsx"))
    }

    func testActivitiesDocumentsAndConsultationsLinkedToMatter() async throws {
        let s = try await IT.login(.coordinator)
        let f = try await fixture(s)
        let svc = MattersService(client: s.client)
        let linked = MattersLinkedService(client: s.client)
        let tag = IT.uniqueSuffix()
        let m = try await newMatter(s, f, subject: "Vínculos \(tag)")
        let client = s.client

        // Tarefa com título tabelado e a lista padrão do usuário.
        var items = try await linked.titleItems(type: "TASK")
        if items.isEmpty {
            let created = try await linked.createTitleItem(type: "TASK", name: "Tarefa \(tag)")
            onTeardown { try? await client.execute(.delete("/activity-title-items/TASK/\(created.id)")) }
            items = [created]
        }
        let lists = try await linked.taskLists()
        let list = try XCTUnwrap(lists.first { $0.isDefault == true } ?? lists.first)
        let task = try await linked.createActivity(MatterActivityInput(type: "TASK", title: items[0].name, titleItemId: items[0].id, dueDate: LocalDate.today.adding(days: 3),
                                                                       responsibleId: s.me.user.id, taskListId: list.id, matterId: m.id))
        onTeardown { try? await MattersLinkedService(client: client).deleteActivity(task.id) }
        XCTAssertEqual(task.type, "TASK")
        let record = try await linked.createRecord(MatterRecordInput(contentHtml: "<p>Registro \(tag)</p>", matterId: m.id, responsibleId: nil, date: .today, time: "08:15"))
        onTeardown { try? await MattersLinkedService(client: client).deleteActivity(record.id) }

        var q = MatterActivityQuery()
        let all = try await linked.activities(matterId: m.id, query: q)
        XCTAssertEqual(Set(all.items.map(\.id)), [task.id, record.id], "a aba inclui os registros")
        q.type = "TASK"
        let value13 = try await linked.activities(matterId: m.id, query: q).items.map(\.id)
        XCTAssertEqual(value13, [task.id])
        q.type = nil
        q.status = "DONE"
        let value14 = try await linked.activities(matterId: m.id, query: q).items.isEmpty
        XCTAssertTrue(value14)
        let ov = try await svc.overview(m.id)
        XCTAssertEqual(ov.nextActivities.open, 1, "registros não entram nos contadores do resumo")

        // Documento por link vinculado ao processo.
        let doc = try await linked.createLink(url: "https://example.com/\(tag)", description: "Link \(tag)", matterId: m.id, responsibleId: nil, shareWithClient: false)
        onTeardown { try? await MattersLinkedService(client: client).deleteDocument(doc.id) }
        let docs = try await linked.documents(matterId: m.id, q: tag, kind: nil)
        XCTAssertEqual(docs.items.map(\.id), [doc.id])
        let value15 = try await linked.documents(matterId: m.id, q: nil, kind: "FILE").items.isEmpty
        XCTAssertTrue(value15)

        // Envio de arquivo (multipart) vinculado ao processo.
        var form = MattersLinkedService.uploadForm(description: "Arquivo \(tag)", matterId: m.id, contactId: nil, responsibleId: nil, shareWithClient: false)
        form.addFile("files", data: Data("conteúdo \(tag)".utf8), fileName: "nota-\(tag).txt", mimeType: "text/plain")
        let uploaded = try await linked.uploadDocuments(form)
        for d in uploaded { onTeardown { try? await MattersLinkedService(client: client).deleteDocument(d.id) } }
        XCTAssertEqual(uploaded.count, 1)
        let file = try await linked.downloadDocument(try XCTUnwrap(uploaded.first).id)
        XCTAssertEqual(String(decoding: file.data, as: UTF8.self), "conteúdo \(tag)")

        // Atendimento vinculado ao processo.
        let cons = try await linked.createConsultation(MatterConsultationInput(clientIds: [f.clientId], subject: "Atendimento \(tag)", matterId: m.id,
                                                                               responsibleId: s.me.user.id, noteHtml: "<p>Primeiro registro</p>"))
        onTeardown { try? await MattersLinkedService(client: client).deleteConsultation(cons.id) }
        let value16 = try await linked.consultations(matterId: m.id).items.contains { $0.id == cons.id }
        XCTAssertTrue(value16)

        // Documentos (CPF/CNPJ) das partes numa consulta.
        let docsOfParties = try await linked.contactDocuments(ids: [f.clientId, f.otherId])
        XCTAssertEqual(Set(docsOfParties.map(\.id)), [f.clientId, f.otherId])
    }

    func testHonorariesAndExpensesOfMatter() async throws {
        let s = try await IT.login(.coordinator)
        guard s.me.feature("billing") else { throw XCTSkip("plano sem honorários") }
        let f = try await fixture(s)
        let linked = MattersLinkedService(client: s.client)
        let tag = IT.uniqueSuffix()
        let m = try await newMatter(s, f, subject: "Honorários \(tag)")
        let client = s.client

        let hons = try await linked.createHonorary(MatterHonoraryInput(kind: "FIXED", items: [.init(dueDate: LocalDate.today.adding(days: 10), value: "1500.00",
                                                                                               description: "Entrada \(tag)", recurringMonthly: false)],
                                                                      successPct: nil, alertOnClose: false, description: nil, matterId: m.id, clientId: f.clientId,
                                                                      responsibleId: s.me.user.id))
        let h = try XCTUnwrap(hons.first)
        onTeardown { try? await MattersLinkedService(client: client).deleteHonorary(h.id) }
        XCTAssertEqual(h.status, "TO_BILL")
        let updated = try await linked.updateHonorary(h.id, MatterHonoraryUpdate(dueDate: nil, value: "1600.00", description: "Entrada \(tag)", successPct: nil))
        XCTAssertEqual(updated.value, "1600")
        let value17 = try await linked.honoraries(matterId: m.id).items.map(\.id)
        XCTAssertEqual(value17, [h.id])

        let exps = try await linked.createExpense(MatterExpenseInput(kind: "CLIENT_EXPENSE", items: [.init(date: .today, value: "80.00", description: "Custas \(tag)")],
                                                                    matterId: m.id, clientId: f.clientId, responsibleId: s.me.user.id))
        let e = try XCTUnwrap(exps.first)
        onTeardown { try? await MattersLinkedService(client: client).deleteExpense(e.id) }
        let e2 = try await linked.updateExpense(e.id, MatterExpenseUpdate(kind: "CLIENT_EXPENSE", date: .today, value: "90.00", description: "Custas \(tag)"))
        XCTAssertEqual(e2.value, "90")
        let value18 = try await linked.expenses(matterId: m.id).items.map(\.id)
        XCTAssertEqual(value18, [e.id])
        let ov = try await MattersService(client: s.client).overview(m.id)
        XCTAssertEqual(ov.honoraries?.count, 1)
        XCTAssertEqual(ov.expenses?.count, 1)

        try await linked.deleteExpense(e.id)
        try await linked.deleteHonorary(h.id)
        let value19 = try await linked.honoraries(matterId: m.id).items.isEmpty
        XCTAssertTrue(value19)
    }

    func testLookupByNumberRespectsPlanAndSource() async throws {
        let s = try await IT.login(.coordinator)
        let svc = MattersService(client: s.client)
        let cnj = Self.uniqueCnj()
        do {
            let r = try await svc.lookup(cnjNumber: BR.cnj(cnj), courtId: nil)
            XCTAssertEqual(r.cnjNumber, cnj)
        } catch let e as APIError {
            // Sem o plano (403 FEATURE_DISABLED), não encontrado (404) ou fonte indisponível (502): nada é gravado.
            XCTAssertTrue([403, 404, 502].contains(e.status ?? 0), "\(e)")
        }
        await XCTAssertAPIError(try await svc.lookup(cnjNumber: "1000123-00.2026.8.26.0100", courtId: nil), status: 422)
    }

    // MARK: - Permissões por perfil

    func testCollaboratorCanReadButNotChangeOthersMatter() async throws {
        let coordinator = try await IT.login(.coordinator)
        let f = try await fixture(coordinator)
        let m = try await newMatter(coordinator, f, subject: "Permissão \(IT.uniqueSuffix())")

        let collaborator = try await IT.login(.collaborator)
        let svc = MattersService(client: collaborator.client)
        let seen = try await svc.get(m.id)
        XCTAssertFalse(seen.permissions.canEdit, "colaborador só edita o que criou")
        XCTAssertFalse(seen.permissions.canDelete)
        await XCTAssertAPIError(try await svc.update(m.id, MatterInput(seen).normalized(), version: seen.version), status: 403)
        await XCTAssertAPIError(try await svc.close(m.id), status: 403)
        await XCTAssertAPIError(try await svc.setImportant(m.id, true), status: 403)
        await XCTAssertAPIError(try await svc.delete(m.id), status: 403)
        await XCTAssertAPIError(try await svc.createDemand(m.id, MatterDemandInput(subject: "x", originalValue: "1.00", baseDate: .today, indexCode: nil,
                                                                                   interestPct: nil, penaltyPct: nil, risk: nil, provisionPct: nil)), status: 403)
        // Andamento interno é permitido; compartilhar com o cliente exige editar o processo.
        let mv = try await svc.createMovement(m.id, MatterMovementInput(contentHtml: "<p>Interno</p>", responsibleId: nil, date: .today, time: nil, instanceId: nil, shareWithClient: false))
        XCTAssertEqual(mv.permissions?.canDelete, true)
        await XCTAssertAPIError(try await svc.createMovement(m.id, MatterMovementInput(contentHtml: "<p>Ao cliente</p>", responsibleId: nil, date: .today, time: nil,
                                                                                        instanceId: nil, shareWithClient: true)), status: 403)
        try await svc.deleteMovement(m.id, movementId: mv.id)

        // Colaborador não cria prazo nem audiência.
        let linked = MattersLinkedService(client: collaborator.client)
        let deadlineTitles = try await MattersLinkedService(client: coordinator.client).titleItems(type: "DEADLINE")
        if let title = deadlineTitles.first {
            await XCTAssertAPIError(try await linked.createActivity(MatterActivityInput(type: "DEADLINE", title: title.name, titleItemId: title.id, dueDate: .today,
                                                                                      responsibleId: collaborator.me.user.id, matterId: m.id)), status: 403)
        }

        // Lote reaplica a regra individual: a tarefa termina com a falha do processo.
        let result = try await svc.runBulk(.close, ids: [m.id], pollInterval: 500_000_000, maxWait: 120)
        XCTAssertEqual(result.done, 0)
        XCTAssertEqual(result.failed, [m.id])
        let value20 = try await MattersService(client: coordinator.client).get(m.id).status
        XCTAssertEqual(value20, "ACTIVE")
    }

    func testPrivateMatterIsHiddenFromCollaborator() async throws {
        let coordinator = try await IT.login(.coordinator)
        let f = try await fixture(coordinator)
        let tag = IT.uniqueSuffix()
        let m = try await newMatter(coordinator, f, visibility: "PRIVATE", subject: "Privado \(tag)")
        let collaborator = try await IT.login(.collaborator)
        let svc = MattersService(client: collaborator.client)
        await XCTAssertAPIError(try await svc.get(m.id), status: 404)
        await XCTAssertAPIError(try await svc.overview(m.id), status: 404)
        var filters = MatterFilters(status: "ALL")
        filters.q = tag
        let value21 = try await svc.search(filters).items.isEmpty
        XCTAssertTrue(value21)
    }

    // MARK: - Isolamento entre escritórios

    func testOtherOfficeGetsNotFoundEverywhere() async throws {
        let silva = try await IT.login(.coordinator)
        let f = try await fixture(silva)
        let tag = IT.uniqueSuffix()
        let m = try await newMatter(silva, f, subject: "Isolamento \(tag)")
        let mv = try await MattersService(client: silva.client).createMovement(m.id, MatterMovementInput(contentHtml: "<p>x</p>", responsibleId: nil, date: .today,
                                                                                                         time: nil, instanceId: nil, shareWithClient: false))

        let oliveira = try await IT.login(.otherOffice)
        XCTAssertNotEqual(oliveira.me.tenant?.id, silva.me.tenant?.id)
        let svc = MattersService(client: oliveira.client)
        await XCTAssertAPIError(try await svc.get(m.id), status: 404)
        await XCTAssertAPIError(try await svc.overview(m.id), status: 404)
        await XCTAssertAPIError(try await svc.movements(m.id), status: 404)
        await XCTAssertAPIError(try await svc.demands(m.id), status: 404)
        await XCTAssertAPIError(try await svc.update(m.id, MatterInput(m).normalized(), version: m.version), status: 404)
        await XCTAssertAPIError(try await svc.deleteMovement(m.id, movementId: mv.id), status: 404)
        await XCTAssertAPIError(try await svc.delete(m.id), status: 404)
        await XCTAssertAPIError(try await svc.bulk(.markImportant, ids: [m.id]), status: 404)
        var filters = MatterFilters(status: "ALL")
        filters.q = tag
        let value22 = try await svc.search(filters).items.isEmpty
        XCTAssertTrue(value22)
        let value23 = try await svc.allMovements(q: "x", matterId: m.id).items.contains { $0.id == mv.id }
        XCTAssertFalse(value23)
        let value24 = try await MattersService(client: silva.client).get(m.id).id
        XCTAssertEqual(value24, m.id, "o processo continua intacto no escritório Silva")
    }
}
