import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import OrvyaKit

/// Executa `body` e, aconteça o que acontecer, a limpeza; o erro do corpo (se houver) volta depois dela.
func calcWithCleanup(_ body: () async throws -> Void, cleanup: () async -> Void) async throws {
    var failure: Error?
    do { try await body() } catch { failure = error }
    await cleanup()
    if let failure { throw failure }
}

/// Entrada mínima que o motor calcula sem séries: sem correção, sem juros, uma parcela de R$ 1.000,00.
func calcSampleInput(_ description: String) -> CalcInput {
    var input = CalcInput.defaults(today: LocalDate(year: 2026, month: 10, day: 1))
    input.description = description
    input.index = "NONE"
    input.interest = CalcInterestRule(kind: "NONE")
    input.items = [CalcItemInput(seq: 1, date: LocalDate(year: 2026, month: 1, day: 1), value: "1000.00", description: "Principal")]
    return input
}

final class CalculationsIntegrationTests: XCTestCase {
    func testDebtCalculationFullFlow() async throws {
        let s = try await IT.login(.coordinator)
        let svc = CalculationsService(client: s.client)
        let name = "Cálculo \(IT.uniqueSuffix())"

        let indices = try await svc.indices()
        XCTAssertEqual(indices.count, 13)
        XCTAssertEqual(indices.last?.code, "NONE")

        let id = try await svc.create(CalcEnvelope(input: calcSampleInput(name), matterId: nil, contactId: nil))
        var created: [String] = [id]
        var documentId: String?
        try await calcWithCleanup({
            let draft = try await svc.get(id)
            XCTAssertEqual(draft.status, "DRAFT")
            XCTAssertNil(draft.lastResult)
            XCTAssertTrue(draft.canManage)
            await XCTAssertAPIError(try await svc.pdf(id), status: 409, code: "CALCULATION_DRAFT")

            let run = try await svc.run(id)
            XCTAssertEqual(run.result.summary.grandTotalDisplay, "1000.00")
            XCTAssertNotNil(run.resultId)
            let computed = try await svc.get(id)
            XCTAssertEqual(computed.status, "COMPUTED")
            let last = try XCTUnwrap(computed.lastResult)
            let sheet = CalcSheetBuilder.build(input: last.input, result: last.result, computedAt: last.computedAt)
            XCTAssertEqual(sheet.summary.last?.value, "R$ 1.000,00")

            let pdf = try await svc.pdf(id)
            XCTAssertTrue(pdf.isPDF)
            XCTAssertTrue(pdf.fileName.hasSuffix(".pdf"), pdf.fileName)

            // Lista com busca e filtro, e a biblioteca "Meus cálculos".
            let found = try await svc.list(.init(q: name))
            XCTAssertEqual(found.items.map(\.id), [id])
            XCTAssertEqual(found.items.first?.grandTotalDisplay, "1000.00")
            let drafts = try await svc.list(.init(q: name, status: "DRAFT"))
            XCTAssertEqual(drafts.total, 0)

            // Duplicar, editar com a versão e recusar versão antiga.
            let copy = try await svc.duplicate(id)
            created.append(copy)
            let copyDetail = try await svc.get(copy)
            XCTAssertEqual(copyDetail.status, "DRAFT")
            XCTAssertEqual(copyDetail.input.description, "\(name) (cópia)")
            var edited = copyDetail.input
            edited.description = "\(name) editado"
            edited.items.append(CalcItemInput(date: LocalDate(year: 2026, month: 2, day: 1), value: "-100.00", description: "Pagamento"))
            _ = try await svc.update(copy, CalcEnvelope(input: edited, matterId: nil, contactId: nil, expectedUpdatedAt: copyDetail.updatedAt))
            let afterEdit = try await svc.get(copy)
            XCTAssertEqual(afterEdit.input.items.count, 2)
            XCTAssertEqual(afterEdit.input.items[1].value, "-100.00")
            await XCTAssertAPIError(try await svc.update(copy, CalcEnvelope(input: edited, matterId: nil, contactId: nil, expectedUpdatedAt: copyDetail.updatedAt)),
                                    status: 409, code: "CALCULATION_CHANGED")
            let recalculated = try await svc.run(copy)
            XCTAssertEqual(recalculated.result.summary.grandTotalDisplay, "900.00")

            // Erros do motor chegam como mensagens por parcela.
            var invalid = calcSampleInput(name)
            invalid.items = [CalcItemInput(seq: 1, date: nil, value: "10.00")]
            do {
                _ = try await svc.create(CalcEnvelope(input: invalid, matterId: nil, contactId: nil))
                XCTFail("o motor deveria recusar")
            } catch let e as APIError {
                XCTAssertEqual(e.code, "CALCULATION_INVALID")
                XCTAssertFalse(e.fieldMessages.isEmpty)
            }

            // Salvar em Documentos.
            documentId = try await svc.savePdf(id)
            XCTAssertNotNil(documentId)
        }, cleanup: {
            if let documentId { try? await s.client.execute(.delete("/documents/\(documentId)")) }
            for c in created { try? await svc.delete(c) }
        })
        for c in created { await XCTAssertAPIError(try await svc.get(c), status: 404) }
    }

    func testCollaboratorReadsButCannotManageAnotherAuthorsCalculation() async throws {
        let coordinator = try await IT.login(.coordinator)
        let owner = CalculationsService(client: coordinator.client)
        let id = try await owner.create(CalcEnvelope(input: calcSampleInput("Permissão \(IT.uniqueSuffix())"), matterId: nil, contactId: nil))
        var copy: String?
        let collaborator = try await IT.login(.collaborator)
        let other = CalculationsService(client: collaborator.client)
        try await calcWithCleanup({
            let seen = try await other.get(id)
            XCTAssertFalse(seen.canManage)
            await XCTAssertAPIError(try await other.update(id, CalcEnvelope(input: seen.input, matterId: nil, contactId: nil)), status: 403)
            await XCTAssertAPIError(try await other.run(id), status: 403)
            await XCTAssertAPIError(try await other.delete(id), status: 403)
            // Duplicar cria uma cópia da própria pessoa, que ela pode gerenciar.
            copy = try await other.duplicate(id)
            let mine = try await other.get(try XCTUnwrap(copy))
            XCTAssertTrue(mine.canManage)
        }, cleanup: {
            if let copy { try? await other.delete(copy) }
            try? await owner.delete(id)
        })
    }

    func testOtherOfficeCannotSeeTheCalculation() async throws {
        let silva = try await IT.login(.coordinator)
        let svc = CalculationsService(client: silva.client)
        let name = "Isolamento \(IT.uniqueSuffix())"
        let id = try await svc.create(CalcEnvelope(input: calcSampleInput(name), matterId: nil, contactId: nil))
        try await calcWithCleanup({
            _ = try await svc.run(id)
            let oliveira = try await IT.login(.otherOffice)
            let theirs = CalculationsService(client: oliveira.client)
            await XCTAssertAPIError(try await theirs.get(id), status: 404)
            await XCTAssertAPIError(try await theirs.run(id), status: 404)
            await XCTAssertAPIError(try await theirs.duplicate(id), status: 404)
            await XCTAssertAPIError(try await theirs.pdf(id), status: 404)
            await XCTAssertAPIError(try await theirs.delete(id), status: 404)
            let list = try await theirs.list(.init(q: name))
            XCTAssertEqual(list.total, 0)
        }, cleanup: {
            try? await svc.delete(id)
        })
    }

    func testRgpsCalculationFlowAndPermissions() async throws {
        let s = try await IT.login(.coordinator)
        let svc = CalculationsService(client: s.client)
        let status: RgpsIntegrationStatus
        do {
            status = try await svc.rgpsStatus()
        } catch let e as APIError where e.code == "FEATURE_DISABLED" {
            throw XCTSkip("Cálculos previdenciários desligados para o escritório de demonstração.")
        }
        let name = "RGPS \(IT.uniqueSuffix())"
        let input: [String: JSONValue] = [
            "dataApuracao": .string("2026-11-28"),
            "der": .null,
            "dadosSegurado": .object(["nascimento": .string("1966-03-10"), "sexo": .string("F"), "tipo": .string("COMUM")]),
            "opcoesContagem": .object(["especie": .number(42)]),
            "periodosContribuicao": .array([.object([
                "dataInicial": .string("1990-01-01"), "dataFinal": .string("2020-12-31"), "descricao": .string("Empresa"),
                "formaContagem": .string("COMUM"), "naturezaVinculo": .string("EMPREGADO"), "motivoContagem": .string("NAO_DEFINIDO"),
                "contarCarencia": .bool(true), "prioritario": .bool(false), "salarios": .array([]),
            ])]),
            "periodosPcd": .array([]),
            "processo": .object([:]),
        ]
        let id = try await svc.rgpsCreate(RgpsSaveBody(kind: "BENEFICIOS", description: name, input: input, options: RgpsOptions(calcularRmi: true), matterId: nil, contactId: nil))
        var created = [id]
        try await calcWithCleanup({
            let detail = try await svc.rgpsGet(id)
            XCTAssertEqual(detail.status, "DRAFT")
            XCTAssertEqual(detail.kind, "BENEFICIOS")
            XCTAssertEqual(detail.input["opcoesContagem"]?["especie"]?.intValue, 42)
            XCTAssertEqual(detail.options.calcularRmi, true)
            XCTAssertTrue(detail.canManage)

            var changed = detail.input
            changed["der"] = .string("2026-11-01")
            _ = try await svc.rgpsUpdate(id, RgpsSaveBody(kind: "BENEFICIOS", description: name, input: changed, options: detail.options, matterId: nil, contactId: nil, expectedUpdatedAt: detail.updatedAt))
            await XCTAssertAPIError(try await svc.rgpsUpdate(id, RgpsSaveBody(kind: "BENEFICIOS", description: name, input: changed, options: detail.options, matterId: nil, contactId: nil, expectedUpdatedAt: detail.updatedAt)),
                                    status: 409, code: "CALCULATION_CHANGED")
            await XCTAssertAPIError(try await svc.rgpsUpdate(id, RgpsSaveBody(kind: "ATRASADOS", description: name, input: changed, options: detail.options, matterId: nil, contactId: nil)), status: 422)

            let list = try await svc.rgpsList(.init(q: name, kind: "BENEFICIOS"))
            XCTAssertEqual(list.items.map(\.id), [id])
            let library = try await svc.library(.init(q: name))
            XCTAssertEqual(library.items.map(\.type), ["BENEFICIOS"])

            let copy = try await svc.rgpsDuplicate(id)
            created.append(copy)
            let copyDetail = try await svc.rgpsGet(copy)
            XCTAssertEqual(copyDetail.description, "\(name) (cópia)")
            XCTAssertEqual(copyDetail.status, "DRAFT")

            if !status.active {
                await XCTAssertAPIError(try await svc.rgpsRun(id), status: 422, code: "RGPS_INTEGRATION_OFF")
            }
            await XCTAssertAPIError(try await svc.rgpsPdf(id, part: "tempo"), status: 404)

            let collaborator = CalculationsService(client: try await IT.login(.collaborator).client)
            let seen = try await collaborator.rgpsGet(id)
            XCTAssertFalse(seen.canManage)
            await XCTAssertAPIError(try await collaborator.rgpsDelete(id), status: 403)

            let oliveira = CalculationsService(client: try await IT.login(.otherOffice).client)
            await XCTAssertAPIError(try await oliveira.rgpsGet(id), status: 404)
            await XCTAssertAPIError(try await oliveira.rgpsDelete(id), status: 404)
        }, cleanup: {
            for c in created { try? await svc.rgpsDelete(c) }
        })
        await XCTAssertAPIError(try await svc.rgpsGet(id), status: 404)
    }

    func testPdfSplitterReturnsTheRequestedPages() async throws {
        let s = try await IT.login(.coordinator)
        let svc = CalculationsService(client: s.client)
        do {
            _ = try await svc.rgpsStatus()
        } catch let e as APIError where e.code == "FEATURE_DISABLED" {
            throw XCTSkip("Utilidades RGPS desligadas para o escritório de demonstração.")
        }
        // Um PDF real do Orvya: a memória de um cálculo.
        let id = try await svc.create(CalcEnvelope(input: calcSampleInput("Segmentador \(IT.uniqueSuffix())"), matterId: nil, contactId: nil))
        try await calcWithCleanup({
            _ = try await svc.run(id)
            let pdf = try await svc.pdf(id)
            let part = try await svc.splitPdf(fileName: "calculo.pdf", data: pdf.data, ranges: "1")
            XCTAssertTrue(part.isPDF, part.mimeType)
            await XCTAssertAPIError(try await svc.splitPdf(fileName: "calculo.pdf", data: pdf.data, ranges: "abc"), status: 422)
        }, cleanup: {
            try? await svc.delete(id)
        })
    }
}
