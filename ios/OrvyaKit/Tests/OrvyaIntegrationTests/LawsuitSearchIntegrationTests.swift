import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import OrvyaKit

/// Monitor de buscas contra o backend real. O seed do escritório Silva cria, pela coordenadora, uma busca por CNJ
/// encontrada (ou não), uma por CNJ não encontrada e um lote pela OAB. As buscas criadas aqui são removidas no fim.
final class LawsuitSearchIntegrationTests: XCTestCase {
    /// Número CNJ válido e único (justiça estadual, TJSP).
    private func randomCnj() -> String {
        let n7 = String(format: "%07d", Int.random(in: 1_000_000...9_999_999))
        let year = "2024", j = "8", tr = "26", origin = "0001"
        return n7 + LawsuitSearchCNJ.checkDigits(n7: n7, year: year, j: j, tr: tr, origin: origin) + year + j + tr + origin
    }

    private func seededFinishedSearch(_ svc: LawsuitSearchService) async throws -> LawsuitSearch {
        let page = try await svc.list(group: .individual, status: .notFound, limit: 100)
        return try XCTUnwrap(page.items.first { $0.mode == "CNJ" && !$0.isPaused }, "o seed cria uma busca por CNJ não encontrada")
    }

    func testQuotaListsAndDetailsDecode() async throws {
        let s = try await IT.login(.coordinator)
        let svc = LawsuitSearchService(client: s.client)
        let quota = try await svc.quota()
        XCTAssertGreaterThan(quota.limitCount, 0, "o plano Interno tem vagas de monitoramento")
        XCTAssertEqual(quota.remainingCount, Int(quota.available))
        for group in LawsuitSearchGroup.allCases {
            let page = try await svc.list(group: group, limit: 100)
            XCTAssertEqual(page.items.count, min(page.total ?? 0, 100))
            for item in page.items where group != .links { XCTAssertTrue(item.result.isEmpty, "a lista não traz os resultados") }
            if group == .links { XCTAssertTrue(page.items.allSatisfy(\.isLink)) }
        }
        let batch = try await svc.list(group: .batch, limit: 10)
        let oab = try XCTUnwrap(batch.items.first { $0.mode == "OAB_BATCH" }, "o seed cria uma busca pela OAB")
        XCTAssertEqual(oab.kind, .oab)
        XCTAssertNotNil(oab.oabNumber)
        let detail = try await svc.detail(id: oab.id, limit: 30)
        XCTAssertEqual(detail.id, oab.id)
        XCTAssertLessThanOrEqual(detail.result.count, detail.resultCount)
        XCTAssertEqual(detail.result.map(\.resultIndex), Array(0..<detail.result.count))
        let filtered = try await svc.list(group: .batch, query: oab.oabNumber)
        XCTAssertTrue(filtered.items.contains { $0.id == oab.id })
    }

    func testCnjSearchIsIdempotentPausableAndRemovable() async throws {
        let s = try await IT.login(.coordinator)
        let svc = LawsuitSearchService(client: s.client)
        let cnj = randomCnj()
        let key = UUID().uuidString
        let created = try await svc.create(.cnj([cnj]), idempotencyKey: key)
        XCTAssertEqual(created.items.count, 1)
        XCTAssertEqual(created.resultsGroup, .individual)
        let id = try XCTUnwrap(created.items.first?.id)
        let replay = try await svc.create(.cnj([cnj]), idempotencyKey: key)
        XCTAssertEqual(replay.items.map(\.id), [id], "a mesma chave devolve a mesma busca")

        let detail = try await svc.detail(id: id)
        XCTAssertEqual(detail.mode, "CNJ")
        XCTAssertEqual(detail.cnjNumber, cnj)
        XCTAssertEqual(detail.title, BR.cnj(cnj))
        XCTAssertEqual(detail.canManage, true)
        let listed = try await svc.list(group: .individual, query: String(cnj.prefix(12)))
        XCTAssertTrue(listed.items.contains { $0.id == id })

        // A busca pode terminar antes do pedido de pausa: as duas respostas são as do servidor.
        do {
            let paused = try await svc.pause(id: id)
            XCTAssertTrue(paused.isPaused)
            XCTAssertTrue(paused.canResumeSearch)
            let pausedList = try await svc.list(group: .individual, status: .paused, query: String(cnj.prefix(12)))
            XCTAssertTrue(pausedList.items.contains { $0.id == id })
            await XCTAssertAPIError(try await svc.importResult(id: id, resultIndex: 0, monitor: false), status: 409, code: "SEARCH_PAUSED")
            let resumed = try await svc.resume(id: id)
            XCTAssertFalse(resumed.isPaused)
        } catch let e as APIError {
            XCTAssertEqual(e.code, "SEARCH_ALREADY_FINISHED", "\(e)")
        }

        try await svc.remove(id: id)
        await XCTAssertAPIError(try await svc.detail(id: id), status: 404)
        await XCTAssertAPIError(try await svc.remove(id: id), status: 404)
        await XCTAssertAPIError(try await svc.create(.cnj([cnj]), idempotencyKey: key), status: 409, code: "REQUEST_RESOURCE_REMOVED")
    }

    func testValidationAndRulesOnFinishedSearch() async throws {
        let s = try await IT.login(.coordinator)
        let svc = LawsuitSearchService(client: s.client)
        await XCTAssertAPIError(try await svc.create(.cnj(["123"])), status: 422)
        await XCTAssertAPIError(try await svc.create(.cnj([])), status: 422)
        await XCTAssertAPIError(try await svc.create(.oab(number: "1", uf: "SP", courtIds: [])), status: 422)
        await XCTAssertAPIError(try await svc.create(.cnj((0..<41).map { _ in randomCnj() })), status: 422)

        let finished = try await seededFinishedSearch(svc)
        XCTAssertFalse(finished.isPending)
        await XCTAssertAPIError(try await svc.retry(id: finished.id), status: 409, code: "SEARCH_ALREADY_FINISHED")
        await XCTAssertAPIError(try await svc.pause(id: finished.id), status: 409, code: "SEARCH_ALREADY_FINISHED")
        await XCTAssertAPIError(try await svc.importResult(id: finished.id, resultIndex: 9_999, monitor: false), status: 422, code: "MONITOR_RESULT_NOT_FOUND")
        await XCTAssertAPIError(try await svc.importBatch(id: finished.id, all: false, resultIndexes: [9_999], exclude: [], monitor: false),
                                status: 422, code: "MONITOR_NOTHING_TO_IMPORT")
        await XCTAssertAPIError(try await svc.importBatch(id: finished.id, all: false, resultIndexes: [], exclude: [], monitor: false), status: 422)
        // Resumir uma busca que não está pausada não muda nada.
        let same = try await svc.resume(id: finished.id)
        XCTAssertEqual(same.status, finished.status)
        await XCTAssertAPIError(try await svc.remove(id: "monitoring:inexistente"), status: 422, code: "MONITORING_SEPARATE")
        await XCTAssertAPIError(try await svc.job(id: "inexistente-\(UUID().uuidString)"), status: 404)
    }

    func testCollaboratorSeesButCannotManageCoordinatorSearches() async throws {
        let coordinator = try await IT.login(.coordinator)
        let target = try await seededFinishedSearch(LawsuitSearchService(client: coordinator.client))
        let s = try await IT.login(.collaborator)
        let svc = LawsuitSearchService(client: s.client)
        let page = try await svc.list(group: .individual, limit: 100)
        let mine = try XCTUnwrap(page.items.first { $0.id == target.id }, "a lista é do escritório inteiro")
        XCTAssertEqual(mine.canManage, false)
        XCTAssertFalse(mine.canManageSearch)
        await XCTAssertAPIError(try await svc.pause(id: target.id), status: 403)
        await XCTAssertAPIError(try await svc.resume(id: target.id), status: 403)
        await XCTAssertAPIError(try await svc.retry(id: target.id), status: 403)
        await XCTAssertAPIError(try await svc.remove(id: target.id), status: 403)
        let still = try await LawsuitSearchService(client: coordinator.client).detail(id: target.id)
        XCTAssertEqual(still.id, target.id)
    }

    func testOtherOfficeCannotReachSilvaSearches() async throws {
        let silva = try await IT.login(.coordinator)
        let target = try await seededFinishedSearch(LawsuitSearchService(client: silva.client))
        let other = try await IT.login(.otherOffice)
        let svc = LawsuitSearchService(client: other.client)
        await XCTAssertAPIError(try await svc.detail(id: target.id), status: 404)
        await XCTAssertAPIError(try await svc.pause(id: target.id), status: 404)
        await XCTAssertAPIError(try await svc.retry(id: target.id), status: 404)
        await XCTAssertAPIError(try await svc.remove(id: target.id), status: 404)
        await XCTAssertAPIError(try await svc.importResult(id: target.id, resultIndex: 0, monitor: false), status: 404)
        let theirs = try await svc.list(group: .individual, limit: 100)
        XCTAssertFalse(theirs.items.contains { $0.id == target.id })
    }

    func testCatalogDecodesWhenTheSearchEngineAnswers() async throws {
        let s = try await IT.login(.coordinator)
        let svc = LawsuitSearchService(client: s.client)
        do {
            let catalog = try await svc.catalog()
            for m in catalog.items {
                XCTAssertFalse(m.id.isEmpty)
                XCTAssertTrue(m.fields.allSatisfy { !$0.name.isEmpty })
            }
            _ = catalog.sourceGroups
        } catch let e as APIError {
            // O catálogo vem do serviço de buscas (engine): fora do ar, o backend responde com erro do servidor.
            XCTAssertGreaterThanOrEqual(e.status ?? 0, 500, "\(e)")
        }
        // O colaborador também consulta o catálogo (records.create vale para todos os perfis).
        let collaborator = try await IT.login(.collaborator)
        do {
            _ = try await LawsuitSearchService(client: collaborator.client).catalog()
        } catch let e as APIError {
            XCTAssertNotEqual(e.status, 403, "\(e)")
        }
    }
}
