import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import OrvyaKit

/// Publicações contra o backend real (seed de demonstração: escritório Silva no plano Interno, com publicações e 2 pesquisas).
/// Cada teste importa as próprias publicações (conteúdo com sufixo único) e as retira do app no fim.
final class PublicationsIntegrationTests: XCTestCase {
    private func today() -> String { LocalDate(Date(), timeZone: .saoPaulo).iso }

    /// Importa publicações com o sufixo no texto e devolve-as na ordem da lista (mais recente primeiro).
    private func importOwn(_ svc: PublicationsService, suffix: String, count: Int) async throws -> [Publication] {
        let items = (0..<count).map { i in
            PublicationImportItem(publishedAt: today(), journal: "DJE-IT",
                                  content: "Intimação \(suffix)-\(i): fica a parte autora intimada para, no prazo de 15 (quinze) dias, apresentar réplica à contestação.")
        }
        let result = try await svc.importItems(items)
        XCTAssertEqual(result.imported, count)
        XCTAssertEqual(result.rejected, 0)
        let page = try await svc.list(status: .received, query: suffix, limit: 100)
        XCTAssertEqual(page.items.count, count, "as importadas aparecem em Recebidas pela busca do texto")
        return page.items
    }

    private func firstMatterId(_ client: APIClient) async throws -> String {
        // Lista de processos do módulo Matters (filtros no corpo): os ativos, do último andamento.
        let page: Page<JSONValue> = try await client.send(.post("/matters/search", JSONValue.object(["limit": .number(5)])))
        return try XCTUnwrap(page.items.first?["id"]?.stringValue, "o seed tem processos")
    }

    func testCountsAndListsDecodeForEveryTabAndPeriod() async throws {
        let s = try await IT.login(.coordinator)
        let svc = PublicationsService(client: s.client)
        let counts = try await svc.counts()
        XCTAssertGreaterThan(counts.searches, 0, "o seed cadastra pesquisas")
        for status in PublicationStatus.allCases {
            let page = try await svc.list(status: status, limit: 100)
            // Os testes de interface usam a mesma pilha: só compara quando nada mudou entre as duas leituras.
            let again = try await svc.counts()
            if again.count(for: status) == counts.count(for: status) {
                XCTAssertEqual(page.total, counts.count(for: status), "contador da aba \(status.rawValue)")
            }
            XCTAssertTrue(page.items.allSatisfy { $0.status == status.rawValue })
            if let first = page.items.first {
                let detail = try await svc.detail(id: first.id)
                XCTAssertEqual(detail.id, first.id)
                XCTAssertNotNil(detail.activities, "a página traz as atividades")
            }
        }
        for period in PublicationPeriod.allCases {
            let page = try await svc.list(status: .received, period: period, limit: 5)
            XCTAssertLessThanOrEqual(page.items.count, 5)
        }
    }

    func testImportedPublicationIsTreatedDiscardedRestoredAndExcluded() async throws {
        let s = try await IT.login(.coordinator)
        let svc = PublicationsService(client: s.client)
        let suffix = IT.uniqueSuffix()
        let own = try await importOwn(svc, suffix: suffix, count: 2)
        let a = own[0]
        let b = own[1]
        XCTAssertEqual(a.source, "IMPORT")
        XCTAssertEqual(a.journal, "DJE-IT")

        // Página: anterior e próxima na mesma lista, sugestões pelo texto.
        let detail = try await svc.detail(id: a.id)
        XCTAssertEqual(detail.activities?.count, 0)
        XCTAssertNil(detail.search)
        let neighbors = try await svc.neighbors(id: a.id, status: .received, query: suffix)
        XCTAssertEqual(neighbors.total, 2)
        XCTAssertEqual(neighbors.position, 1)
        XCTAssertEqual(neighbors.nextId, b.id)
        let suggestions = try await svc.suggestions(id: a.id)
        XCTAssertTrue(suggestions.contains { $0.type == "DEADLINE" && $0.dueDate != nil }, "\"prazo de 15 dias\" vira prazo sugerido")

        // Dispensar → Dispensadas; restaurar → Recebidas; restaurar de novo é recusado.
        let discarded = try await svc.discard(id: a.id)
        XCTAssertEqual(discarded.statusValue, .rejected)
        XCTAssertEqual(discarded.treatedById, s.me.user.id)
        let rejectedPage = try await svc.list(status: .rejected, query: suffix)
        XCTAssertEqual(rejectedPage.items.map(\.id), [a.id])
        let restored = try await svc.restore(id: a.id)
        XCTAssertEqual(restored.statusValue, .received)
        await XCTAssertAPIError(try await svc.restore(id: a.id), status: 422, code: "PUBLICATION_NOT_REJECTED")

        // "Não é do escritório": some do app (página 404) e das listas.
        let excluded = try await svc.exclude(id: a.id)
        XCTAssertTrue(excluded.excluded)
        await XCTAssertAPIError(try await svc.detail(id: a.id), status: 404)
        await XCTAssertAPIError(try await svc.discard(id: a.id), status: 404)
        let excludedB = try await svc.exclude(id: b.id)
        XCTAssertTrue(excludedB.excluded)
        let after = try await svc.list(status: .received, query: suffix)
        XCTAssertEqual(after.total, 0)
    }

    func testLinkStandaloneActivityAssignAndComplete() async throws {
        let s = try await IT.login(.coordinator)
        let svc = PublicationsService(client: s.client)
        let suffix = IT.uniqueSuffix()
        let own = try await importOwn(svc, suffix: suffix, count: 2)
        let matterId = try await firstMatterId(s.client)
        let me = s.me.user.id

        // Vincular sem concluir: continua em Recebidas, agora com o processo.
        let linked = try await svc.link(id: own[0].id, matterId: matterId)
        XCTAssertEqual(linked.matter?.id, matterId)
        XCTAssertEqual(linked.statusValue, .received)
        await XCTAssertAPIError(try await svc.link(id: own[0].id, matterId: "inexistente"), status: 422)

        // Atividade avulsa ligada à publicação (sem concluí-la), depois excluída.
        // O título vem da tabela do tipo: sem item, o servidor recusa (como o formulário do web exige).
        await XCTAssertAPIError(try await svc.createActivity(PublicationStandaloneActivityInput(
            type: .deadline, title: "Réplica", titleItemId: "inexistente", description: nil, dueDate: LocalDate.today.adding(days: 20),
            startAt: nil, endAt: nil, responsibleId: me, taskListId: nil, matterId: matterId, sourcePublicationId: own[0].id)), status: 422)
        let titles = try await svc.titleItems(type: .deadline)
        var createdTitle: ActivityTitleCatalogItem?
        if titles.isEmpty {
            createdTitle = try await ActivitiesService(client: s.client).createTitleItem(type: .deadline, name: "Réplica \(suffix)", defaultDescription: nil)
        }
        let title = try XCTUnwrap(titles.first ?? createdTitle)
        XCTAssertEqual(title.type, "DEADLINE")
        let activity = try await svc.createActivity(PublicationStandaloneActivityInput(
            type: .deadline, title: title.name, titleItemId: title.id, description: "Criada a partir da publicação (teste).", dueDate: LocalDate.today.adding(days: 20),
            startAt: nil, endAt: nil, responsibleId: me, taskListId: nil, matterId: matterId, sourcePublicationId: own[0].id))
        var detail = try await svc.detail(id: own[0].id)
        XCTAssertEqual(detail.statusValue, .received)
        XCTAssertEqual(detail.activitiesCount, 1)
        XCTAssertEqual(detail.activities?.map(\.id), [activity.id])
        try await s.client.execute(.delete("/activities/\(activity.id)"))
        detail = try await svc.detail(id: own[0].id)
        XCTAssertEqual(detail.activitiesCount, 0)
        if let createdTitle { try await ActivitiesService(client: s.client).deleteTitleItem(type: .deadline, id: createdTitle.id) }

        // Tarefa avulsa usa a lista padrão da pessoa.
        let lists = try await svc.taskLists()
        XCTAssertTrue(lists.contains { $0.isDefault == true })

        // Validações da conclusão: prazo sem data e workflow inexistente.
        await XCTAssertAPIError(try await svc.assign(id: own[0].id, PublicationAssignInput(matterId: matterId, createActivities: [
            PublicationActivityInput(type: .deadline, title: "Sem data", dueDate: nil, startAt: nil, responsibleId: me),
        ])), status: 422)
        await XCTAssertAPIError(try await svc.assign(id: own[0].id, PublicationAssignInput(matterId: matterId, workflowId: "inexistente")), status: 422)

        // Concluir no processo com um prazo revisado.
        let due = LocalDate.today.adding(days: 15)
        let assigned = try await svc.assign(id: own[0].id, PublicationAssignInput(matterId: matterId, createActivities: [
            PublicationActivityInput(type: .deadline, title: "Réplica \(suffix)", dueDate: due, startAt: nil, responsibleId: me),
        ]))
        XCTAssertEqual(assigned.publication.statusValue, .assigned)
        XCTAssertEqual(assigned.publication.matter?.id, matterId)
        XCTAssertEqual(assigned.createdActivities.count, 1)
        XCTAssertEqual(assigned.createdActivities.first?.dueDate, due)
        await XCTAssertAPIError(try await svc.complete(id: own[0].id), status: 409, code: "PUBLICATION_ALREADY_ASSIGNED")
        await XCTAssertAPIError(try await svc.exclude(id: own[0].id), status: 409, code: "PUBLICATION_ALREADY_ASSIGNED")
        for created in assigned.createdActivities { try await s.client.execute(.delete("/activities/\(created.id)")) }

        // Concluir sem processo: só marca como tratada.
        let completed = try await svc.complete(id: own[1].id)
        XCTAssertEqual(completed.statusValue, .assigned)
        XCTAssertNil(completed.matter)
        XCTAssertEqual(completed.treatedByName, s.me.user.name)
        let done = try await svc.list(status: .assigned, query: suffix)
        XCTAssertEqual(Set(done.items.map(\.id)), Set(own.map(\.id)))
    }

    func testCsvImportReportsRejectedLinesAndJsonValidation() async throws {
        let s = try await IT.login(.coordinator)
        let svc = PublicationsService(client: s.client)
        let suffix = IT.uniqueSuffix()
        let csv = "data;diario;conteudo;cnj\n\(today());DJE-IT;\"Despacho \(suffix): manifestem-se as partes no prazo comum de 5 (cinco) dias.\";\n20/10/2026;DJE-IT;curto;\n"
        let result = try await svc.importPublications(try PublicationImportPayload.parse(csv))
        XCTAssertEqual(result.imported, 1)
        XCTAssertEqual(result.rejected, 1)
        XCTAssertEqual(result.errors.first?.line, 2)
        XCTAssertEqual(result.rejectedItems.count, 1)
        let page = try await svc.list(status: .received, query: suffix)
        XCTAssertEqual(page.items.count, 1)
        for p in page.items { _ = try await svc.exclude(id: p.id) }

        // Lista JSON com item inválido: nada é gravado e o erro vem por item.
        do {
            _ = try await svc.importPublications(.items([.object(["publishedAt": .string("data"), "content": .string("curto")])]))
            XCTFail("Era esperada a recusa")
        } catch let e as APIError {
            XCTAssertEqual(e.status, 422)
            XCTAssertFalse(PublicationImportPayload.lineErrors(from: e).isEmpty, "\(e)")
        }
        await XCTAssertAPIError(try await svc.importPublications(.csv("   \n")), status: 422)
    }

    func testPublicationSearchesCrudAndValidation() async throws {
        let s = try await IT.login(.coordinator)
        let svc = PublicationsService(client: s.client)
        let before = try await svc.searches()
        XCTAssertGreaterThanOrEqual(before.items.count, 2)
        XCTAssertGreaterThan(before.limitCount, 0)
        let name = "Pesquisa \(IT.uniqueSuffix())"
        // Inativa: não consome o limite de nomes do plano.
        let input = PublicationSearchInput(name: name, homonymRisk: false, oabNumber: "123456", oabUf: "SP", cpf: nil, scope: .oneState,
                                           states: ["SP"], recipientIds: [s.me.user.id], isActive: false)
        let created = try await svc.createSearch(input)
        XCTAssertEqual(created.name, name)
        XCTAssertEqual(created.states, ["SP"])
        XCTAssertFalse(created.isActive)
        var edit = PublicationSearchInput(created)
        edit.name = name + " editada"
        edit.scope = PublicationSearchScope.manyStates.rawValue
        edit.states = ["SP", "RJ"]
        let updated = try await svc.updateSearch(id: created.id, edit)
        XCTAssertEqual(updated.name, name + " editada")
        XCTAssertEqual(Set(updated.states), ["SP", "RJ"])
        let listed = try await svc.searches()
        XCTAssertTrue(listed.items.contains { $0.id == created.id })
        try await svc.deleteSearch(id: created.id)
        await XCTAssertAPIError(try await svc.deleteSearch(id: created.id), status: 404)

        // Pessoa física sem OAB, um estado sem estado escolhido e sem destinatários.
        let invalid = PublicationSearchInput(name: "Ana", homonymRisk: true, oabNumber: nil, oabUf: nil, cpf: nil, scope: .oneState, states: [], recipientIds: [], isActive: false)
        do {
            _ = try await svc.createSearch(invalid)
            XCTFail("Era esperada a validação")
        } catch let e as APIError {
            XCTAssertEqual(e.status, 422)
            let fields = e.fieldMessages
            XCTAssertNotNil(fields["recipientIds"], "\(fields)")
        }
    }

    func testCollaboratorHasNoAccessToPublications() async throws {
        let s = try await IT.login(.collaborator)
        let svc = PublicationsService(client: s.client)
        await XCTAssertAPIError(try await svc.counts(), status: 403)
        await XCTAssertAPIError(try await svc.list(), status: 403)
        await XCTAssertAPIError(try await svc.searches(), status: 403)
        await XCTAssertAPIError(try await svc.importItems([PublicationImportItem(publishedAt: today(), content: "Conteúdo suficiente para importar.")]), status: 403)
    }

    func testOtherOfficeCannotReachSilvaPublications() async throws {
        let silva = try await IT.login(.coordinator)
        // Uma publicação do seed (as importadas pelos testes podem ser tratadas por eles ao mesmo tempo).
        let page = try await PublicationsService(client: silva.client).list(status: .received, limit: 100)
        let seeded = page.items.first { !($0.journal ?? "").hasPrefix("DJE-IT") && !($0.journal ?? "").hasPrefix("DJE-UI") }
        let id = try XCTUnwrap(seeded?.id, "o seed tem publicações recebidas")
        let other = try await IT.login(.otherOffice)
        let svc = PublicationsService(client: other.client)
        await XCTAssertAPIError(try await svc.detail(id: id), status: 404)
        await XCTAssertAPIError(try await svc.neighbors(id: id, status: .received), status: 404)
        await XCTAssertAPIError(try await svc.suggestions(id: id), status: 404)
        await XCTAssertAPIError(try await svc.discard(id: id), status: 404)
        await XCTAssertAPIError(try await svc.exclude(id: id), status: 404)
        let theirs = try await svc.list(status: .received, limit: 100)
        XCTAssertFalse(theirs.items.contains { $0.id == id })
        // Continua intacta no escritório de origem.
        let still = try await PublicationsService(client: silva.client).detail(id: id)
        XCTAssertEqual(still.statusValue, .received)
    }
}
