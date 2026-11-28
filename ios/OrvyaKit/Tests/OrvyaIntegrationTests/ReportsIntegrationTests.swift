import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import OrvyaKit

final class ReportsIntegrationTests: XCTestCase {
    private func firstMatterId(_ client: APIClient) async throws -> String {
        let page: Page<JSONValue> = try await client.send(.post("/matters/search", ["status": "ALL"]))
        guard let id = page.items.first?["id"]?.stringValue else { throw XCTSkip("seed sem processos") }
        return id
    }

    /// XLSX é um ZIP ("PK").
    private func isZip(_ file: DownloadedFile) -> Bool { file.data.prefix(2) == Data("PK".utf8) }

    func testOfficeReportsCountPrintAndExport() async throws {
        let s = try await IT.login(.coordinator)
        guard s.me.feature("reports") else { throw XCTSkip("plano sem relatórios") }
        let svc = ReportsService(client: s.client)

        let activities = ReportFilters.defaults(.activities)
        let count = try await svc.count(.activities, filters: activities)
        XCTAssertEqual(count.unit, "registros")
        XCTAssertGreaterThanOrEqual(count.count, 0)
        let pdf = try await svc.pdf(.activities, filters: activities)
        XCTAssertTrue(pdf.isPDF)
        let sheet = try await svc.export(try XCTUnwrap(ReportExportTarget.target(.activities, activities)))
        XCTAssertTrue(isZip(sheet), sheet.mimeType)

        let contacts = try await svc.count(.contacts, filters: ReportFilters())
        XCTAssertGreaterThan(contacts.count, 0, "o seed tem contatos")
        let contactsSheet = try await svc.export(try XCTUnwrap(ReportExportTarget.target(.contacts, ReportFilters())))
        XCTAssertTrue(isZip(contactsSheet))

        let consultations = ReportFilters.defaults(.consultations)
        _ = try await svc.count(.consultations, filters: consultations)
        let consultationsSheet = try await svc.exportConsultations(filters: consultations)
        XCTAssertTrue(isZip(consultationsSheet))

        let matters = ReportFilters.defaults(.matters)
        let matterCount = try await svc.count(.matters, filters: matters)
        XCTAssertGreaterThan(matterCount.count, 0)
        let mattersPdf = try await svc.pdf(.matters, filters: matters)
        XCTAssertTrue(mattersPdf.isPDF)
        let mattersSheet = try await svc.export(try XCTUnwrap(ReportExportTarget.target(.matters, matters)))
        XCTAssertTrue(isZip(mattersSheet))

        var detail = ReportFilters()
        detail.set("model", "DETAIL")
        detail.set("matterId", try await firstMatterId(s.client))
        let detailCount = try await svc.count(.matters, filters: detail.effective(for: .matters))
        XCTAssertEqual(detailCount.count, 1)
        var parties = ReportFilters()
        parties.set("matterId", detail.string("matterId"))
        _ = try await svc.count(.parties, filters: parties)
        let partiesSheet = try await svc.export(try XCTUnwrap(ReportExportTarget.target(.parties, parties)))
        XCTAssertTrue(isZip(partiesSheet))
    }

    func testValidationOfFilters() async throws {
        let s = try await IT.login(.coordinator)
        guard s.me.feature("reports") else { throw XCTSkip("plano sem relatórios") }
        let svc = ReportsService(client: s.client)
        var inverted = ReportFilters.defaults(.activities)
        inverted.set("from", "2026-12-31")
        inverted.set("to", "2026-01-01")
        await XCTAssertAPIError(try await svc.count(.activities, filters: inverted), status: 422)
        await XCTAssertAPIError(try await svc.count(.parties, filters: ReportFilters()), status: 422)
    }

    func testFinancialReportsNeedFinancialAccess() async throws {
        let coordinator = try await IT.login(.coordinator)
        guard coordinator.me.feature("reports") else { throw XCTSkip("plano sem relatórios") }
        let svc = ReportsService(client: coordinator.client)
        if coordinator.me.feature("financial") {
            let flow = try await svc.count(.cashFlow, filters: .defaults(.cashFlow))
            XCTAssertEqual(flow.unit, "meses")
            let flowPdf = try await svc.pdf(.cashFlow, filters: .defaults(.cashFlow))
            XCTAssertTrue(flowPdf.isPDF)
        }
        let accounts = try await svc.accounts()
        XCTAssertFalse(accounts.isEmpty, "o seed tem contas financeiras")

        let collaborator = try await IT.login(.collaborator)
        XCTAssertEqual(collaborator.me.membership?.canAccessFinancial, false)
        let other = ReportsService(client: collaborator.client)
        await XCTAssertAPIError(try await other.count(.cashFlow, filters: .defaults(.cashFlow)), status: 403)
        await XCTAssertAPIError(try await other.count(.charges, filters: .defaults(.charges)), status: 403)
        await XCTAssertAPIError(try await other.pdf(.statement, filters: .defaults(.statement)), status: 403)
    }

    func testOtherOfficeCannotReportOnSilvaMatter() async throws {
        let silva = try await IT.login(.coordinator)
        let matterId = try await firstMatterId(silva.client)
        let oliveira = try await IT.login(.otherOffice)
        guard oliveira.me.feature("reports") else { throw XCTSkip("plano do outro escritório sem relatórios") }
        let svc = ReportsService(client: oliveira.client)
        var parties = ReportFilters()
        parties.set("matterId", matterId)
        await XCTAssertAPIError(try await svc.count(.parties, filters: parties), status: 404)
        await XCTAssertAPIError(try await svc.export(try XCTUnwrap(ReportExportTarget.target(.parties, parties))), status: 404)
    }
}
