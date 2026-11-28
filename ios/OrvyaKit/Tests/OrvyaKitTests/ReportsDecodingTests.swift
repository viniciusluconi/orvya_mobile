import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import OrvyaKit

/// Contratos de `ReportsService` (backend/app/Modules/Reports) e `exportTarget` do web.
final class ReportsDecodingTests: XCTestCase {
    func testDecodesCount() throws {
        let c = try OrvyaJSON.decoder().decode(ReportCount.self, from: Data(#"{"count":12,"unit":"meses"}"#.utf8))
        XCTAssertEqual(c.count, 12)
        XCTAssertEqual(c.text, "meses no relatório")
        let one = try OrvyaJSON.decoder().decode(ReportCount.self, from: Data(#"{"count":1,"unit":"registros"}"#.utf8))
        XCTAssertEqual(one.text, "registro no relatório")
    }

    func testDefaultsSelectionAndEffectiveFilters() {
        let today = LocalDate(year: 2026, month: 11, day: 28)
        XCTAssertEqual(ReportFilters.defaults(.activities).string("status"), "OPEN")
        XCTAssertEqual(ReportFilters.defaults(.cashFlow, today: today).string("year"), "2026")
        XCTAssertEqual(ReportFilters.defaults(.statement, today: today).string("from"), "2026-10-30")
        var matters = ReportFilters.defaults(.matters)
        matters.set("model", "DETAIL")
        XCTAssertEqual(matters.missingSelection(for: .matters), "Selecione um processo.")
        matters.set("matterId", "m1")
        XCTAssertNil(matters.missingSelection(for: .matters))
        XCTAssertEqual(matters.effective(for: .matters).values.keys.sorted(), ["matterId", "model"])
        XCTAssertEqual(ReportFilters().missingSelection(for: .charges), "Selecione uma conta.")
        var period = ReportFilters()
        period.set("from", "2026-12-01")
        period.set("to", "2026-11-01")
        XCTAssertTrue(period.hasInvertedPeriod(for: .activities))
        period.set("q", "")
        XCTAssertNil(period["q"], "vazio sai do filtro")
    }

    func testJsonAndFlatQueryAndExportTargets() throws {
        var f = ReportFilters.defaults(.activities)
        f.set("types", ["DEADLINE", "HEARING"])
        f.set("includeOverdue", bool: true)
        let obj = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(f.json.utf8)) as? [String: Any])
        XCTAssertEqual(obj["types"] as? [String], ["DEADLINE", "HEARING"])
        XCTAssertEqual(obj["includeOverdue"] as? Bool, true)
        let flat = f.flatQuery
        XCTAssertEqual(flat.filter { $0.name == "types" }.map(\.value), ["DEADLINE", "HEARING"])
        XCTAssertEqual(flat.first { $0.name == "includeOverdue" }?.value, "true")
        XCTAssertEqual(ReportExportTarget.target(.activities, f)?.path, "/activities/export")
        var m = ReportFilters.defaults(.matters)
        XCTAssertEqual(ReportExportTarget.target(.matters, m)?.query.first { $0.name == "sort" }?.value, "title:asc")
        m.set("model", "DETAIL")
        XCTAssertNil(ReportExportTarget.target(.matters, m), "relatório de um processo não tem planilha")
        var p = ReportFilters()
        p.set("matterId", "m9")
        XCTAssertEqual(ReportExportTarget.target(.values, p)?.path, "/matters/m9/demands/export")
        var s = ReportFilters()
        s.set("accountId", "acc1")
        XCTAssertEqual(ReportExportTarget.target(.statement, s)?.path, "/financial/efi/acc1/statement/export")
        XCTAssertEqual(ReportExportTarget.target(.charges, s)?.isCSV, true)
    }

    func testPresets() {
        let today = LocalDate(year: 2026, month: 11, day: 28) // sábado
        let week = ReportCatalog.range(.week, today: today)
        XCTAssertEqual(week.from?.iso, "2026-11-23")
        XCTAssertEqual(week.to?.iso, "2026-11-29")
        let month = ReportCatalog.range(.month, today: today)
        XCTAssertEqual(month.to?.iso, "2026-11-30")
        XCTAssertEqual(ReportCatalog.matchingPreset(from: today.adding(days: -29), to: today, today: today), .last30)
        XCTAssertEqual(ReportCatalog.matchingPreset(from: nil, to: nil, today: today), .all)
        XCTAssertEqual(ReportCatalog.matchingPreset(from: LocalDate(year: 2026, month: 1, day: 2), to: today, today: today), .custom)
    }

    func testServiceSendsFiltersAsJsonAndReadsLookups() async throws {
        let t = MockTransport()
        t.on("GET", "/reports/activities/count") { _ in .init(status: 200, body: #"{"count":3,"unit":"registros"}"#) }
        t.on("GET", "/financial/accounts") { _ in .init(status: 200, body: #"[{"id":"a1","name":"Banco","chargeEnabled":true,"chargeProvider":"EFI"},{"id":"a2","name":"Caixa","chargeEnabled":false,"chargeProvider":null}]"#) }
        let s = ReportsService(client: makeClient(t))
        let count = try await s.count(.activities, filters: .defaults(.activities))
        XCTAssertEqual(count.count, 3)
        let url = try XCTUnwrap(t.sent.last?.url)
        let filters = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "filters" }?.value
        XCTAssertEqual(filters, #"{"sort":"dueDate:asc","status":"OPEN"}"#)
        let accounts = try await s.accounts()
        XCTAssertEqual(accounts.filter(\.chargeEnabled).map(\.id), ["a1"])
    }
}
