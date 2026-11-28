import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import OrvyaKit

/// A análise com IA depende da integração da plataforma (chave do provedor). Sem ela, o servidor recusa com
/// 403 `FEATURE_DISABLED` e o `/auth/me` traz `features.aiAnalysis = false`: os testes conferem os dois lados sem gastar
/// créditos (nenhum pedido novo é feito quando a análise está ligada).
final class AIAnalysisIntegrationTests: XCTestCase {
    private func firstMatterId(_ client: APIClient) async throws -> String {
        let page: Page<JSONValue> = try await client.send(.post("/matters/search", ["status": "ALL"]))
        guard let id = page.items.first?["id"]?.stringValue else { throw XCTSkip("seed sem processos") }
        return id
    }

    func testAvailabilityMatchesTheSessionFeatures() async throws {
        let s = try await IT.login(.coordinator)
        let svc = AIAnalysisService(client: s.client)
        let settings = try await svc.officeSettings()
        let enabled = s.me.flag("aiAnalysis")
        XCTAssertEqual(settings.offered, enabled)
        let matterId = try await firstMatterId(s.client)
        if enabled {
            let latest = try await svc.latest(kind: .matterSummary, subjectId: matterId)
            if let a = latest.analysis {
                let same = try await svc.get(a.id)
                XCTAssertEqual(same.id, a.id)
                XCTAssertEqual(same.kind, .matterSummary)
            }
            await XCTAssertAPIError(try await svc.latest(kind: .matterSummary, subjectId: "nao-existe-\(IT.uniqueSuffix())"), status: 404)
        } else {
            await XCTAssertAPIError(try await svc.request(kind: .matterSummary, subjectId: matterId), status: 403, code: "FEATURE_DISABLED")
            await XCTAssertAPIError(try await svc.latest(kind: .matterSummary, subjectId: matterId), status: 403, code: "FEATURE_DISABLED")
        }
    }

    func testCreditsAreReadableByEveryMemberWithoutPurchaseData() async throws {
        for account in [IT.Account.coordinator, .collaborator] {
            let s = try await IT.login(account)
            let credits = try await AIAnalysisService(client: s.client).credits()
            XCTAssertEqual(credits.active, s.me.flag("aiCredits"), account.rawValue)
            if credits.active { XCTAssertGreaterThanOrEqual(credits.balance, 0) }
        }
    }

    func testOtherOfficeCannotAnalyseOrReadSilvaItems() async throws {
        let silva = try await IT.login(.coordinator)
        let matterId = try await firstMatterId(silva.client)
        let oliveira = try await IT.login(.otherOffice)
        let svc = AIAnalysisService(client: oliveira.client)
        if oliveira.me.flag("aiAnalysis") {
            await XCTAssertAPIError(try await svc.latest(kind: .matterSummary, subjectId: matterId), status: 404)
            await XCTAssertAPIError(try await svc.request(kind: .matterSummary, subjectId: matterId), status: 404)
        } else {
            await XCTAssertAPIError(try await svc.latest(kind: .matterSummary, subjectId: matterId), status: 403, code: "FEATURE_DISABLED")
        }
        // As buscas de itens para analisar não trazem nada do outro escritório.
        let theirDocs = try await svc.documents(query: nil, matterId: matterId)
        XCTAssertTrue(theirDocs.isEmpty)
    }

    func testCollaboratorCannotPickPublications() async throws {
        let s = try await IT.login(.collaborator)
        XCTAssertFalse(s.me.membership?.can(.publicationsAccess) ?? true)
        await XCTAssertAPIError(try await AIAnalysisService(client: s.client).publications(query: nil), status: 403)
    }
}
