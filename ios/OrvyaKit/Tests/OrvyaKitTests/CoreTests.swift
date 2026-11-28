import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import OrvyaKit

final class CookieParsingTests: XCTestCase {
    func testSplitsCombinedSetCookieWithExpiresCommas() {
        let header = "orvya_sid=abc; expires=Mon, 28 Dec 2026 17:00:00 GMT; Max-Age=2592000; path=/; httponly, orvya_csrf=xyz; path=/; samesite=strict"
        let parts = APIClient.splitCookieHeader(header)
        XCTAssertEqual(parts.count, 2)
        let parsed = parts.compactMap(APIClient.parseCookie)
        XCTAssertEqual(parsed.map(\.name), ["orvya_sid", "orvya_csrf"])
        XCTAssertEqual(parsed.map(\.value), ["abc", "xyz"])
        XCTAssertNotNil(parsed[0].expires)
        XCTAssertNil(parsed[1].expires)
    }

    func testExpiredCookie() {
        let c = APIClient.parseCookie("orvya_sid=deleted; expires=Thu, 01 Jan 1970 00:00:01 GMT; Max-Age=0; path=/")
        XCTAssertNotNil(c?.expires)
        XCTAssertLessThan(c!.expires!, Date())
    }
}

final class JSONTests: XCTestCase {
    struct Sample: Decodable { let at: Date; let due: LocalDate; let raw: JSONValue }

    func testDecodesInstantsAndLocalDates() throws {
        let json = #"{"at":"2026-11-28T17:00:00.123Z","due":"2026-12-01","raw":{"a":[1,true,null,"x"]}}"#
        let s = try OrvyaJSON.decoder().decode(Sample.self, from: Data(json.utf8))
        XCTAssertEqual(s.at.timeIntervalSince1970, 1_795_885_200.123, accuracy: 0.001)
        XCTAssertEqual(s.due.iso, "2026-12-01")
        XCTAssertEqual(s.raw["a"]?.arrayValue?.count, 4)
        XCTAssertNotNil(OrvyaJSON.parseInstant("2026-11-28T17:00:00Z"))
        XCTAssertNotNil(OrvyaJSON.parseInstant("2026-11-28 17:00:00"))
    }

    func testLocalDateValidation() {
        XCTAssertNil(LocalDate(iso: "2026-02-30"))
        XCTAssertNotNil(LocalDate(iso: "2028-02-29"))
        XCTAssertEqual(LocalDate(iso: "2026-12-31")?.adding(days: 1).iso, "2027-01-01")
        XCTAssertEqual(LocalDate(iso: "2026-11-28T03:00:00.000Z")?.iso, "2026-11-28")
    }

    func testIdentityMatchesWebFormat() throws {
        let json = #"{"sessionKind":"APP","user":{"id":"u1","name":"Ana","nickname":null,"email":"a@b.c","platformRole":"NONE","platformAreas":[],"isPrimarySuperAdmin":false,"hasPhoto":false},"tenant":{"id":"t1","name":"Silva","status":"ACTIVE","trialEndsAt":null,"trialDaysLeft":null,"readOnly":false,"subscriptionStatus":"ACTIVE"},"membership":{"userId":"u1","profile":"COORDINATOR","isAdmin":true,"canAccessFinancial":true,"canAccessHonoraries":true,"teamIds":[]},"memberships":[{"tenantId":"t1","tenantName":"Silva","tenantStatus":"ACTIVE"}],"impersonation":null,"plan":null,"features":{},"preferences":null,"appVersion":"2.0.6"}"#
        let me = try OrvyaJSON.decoder().decode(Me.self, from: Data(json.utf8))
        XCTAssertEqual(me.contextIdentity, #"["u1","t1","APP",null]"#)
        XCTAssertTrue(me.membership!.can(.financialAccess))
        XCTAssertEqual(me.timeZone.identifier, "America/Sao_Paulo")
    }
}

final class PermissionsTests: XCTestCase {
    let collaborator = MemberContext(userId: "c", profile: .collaborator, isAdmin: false, canAccessFinancial: false, canAccessHonoraries: false, teamIds: ["t1"])
    let supervised = MemberContext(userId: "s", profile: .supervisedLawyer, isAdmin: false, canAccessFinancial: false, canAccessHonoraries: true, teamIds: [])
    let coordinator = MemberContext(userId: "k", profile: .coordinator, isAdmin: true, canAccessFinancial: true, canAccessHonoraries: true, teamIds: [])

    func testOfficeActions() {
        XCTAssertFalse(collaborator.can(.publicationsAccess))
        XCTAssertFalse(collaborator.can(.financialAccess))
        XCTAssertTrue(supervised.can(.honorariesAccess))
        XCTAssertTrue(coordinator.can(.adminAccess))
    }

    func testActivityRules() {
        let deadline = ActivityRef(type: .deadline, createdById: "x", responsibleId: "c")
        XCTAssertFalse(collaborator.canCreateActivity(.deadline))
        XCTAssertFalse(collaborator.canCompleteActivity(deadline))
        let teamTask = ActivityRef(type: .task, createdById: "x", responsibleId: nil, responsibleTeamId: "t1")
        XCTAssertTrue(collaborator.canCompleteActivity(teamTask))
        XCTAssertFalse(coordinator.canCompleteActivity(ActivityRef(type: .record, createdById: "k", responsibleId: "k")))
        XCTAssertFalse(supervised.canEditActivity(ActivityRef(type: .hearing, createdById: "x", responsibleId: "s")))
    }

    func testMatterVisibility() {
        XCTAssertTrue(collaborator.canViewMatter(MatterRef(createdById: "x", responsibleId: "y", visibility: "TEAM", teamId: "t1", participantIds: [])))
        XCTAssertFalse(collaborator.canViewMatter(MatterRef(createdById: "x", responsibleId: "y", visibility: "PRIVATE", teamId: "t1", participantIds: [])))
        XCTAssertTrue(coordinator.canViewMatter(MatterRef(createdById: "x", responsibleId: "y", visibility: "PRIVATE", teamId: nil, participantIds: [])))
    }
}

final class FormattingTests: XCTestCase {
    func testMoney() {
        XCTAssertEqual(BR.parseMoney("1.234,56"), "1234.56")
        XCTAssertEqual(BR.parseMoney("R$ 10"), "10.00")
        XCTAssertEqual(BR.parseMoney("1234.5"), "1234.50")
        XCTAssertEqual(BR.parseMoney(""), "0.00")
        XCTAssertEqual(BR.money("1234.56").replacingOccurrences(of: "\u{00A0}", with: " "), "R$ 1.234,56")
    }

    func testMasks() {
        XCTAssertEqual(BR.document("12345678909"), "123.456.789-09")
        XCTAssertEqual(BR.document("12345678000195"), "12.345.678/0001-95")
        XCTAssertEqual(BR.phone("45999999999"), "(45) 99999-9999")
        XCTAssertEqual(BR.cnj("00012345620268160001"), "0001234-56.2026.8.16.0001")
        XCTAssertEqual(BR.date(LocalDate(iso: "2026-11-28")), "28/11/2026")
        XCTAssertEqual("Maria da Silva".initials, "MS")
    }

    func testMultipartRepeatsFieldsAsArrays() {
        var form = MultipartForm(boundary: "B")
        form.add("title", "Ata")
        form.addFile("files", data: Data("1".utf8), fileName: "a.pdf", mimeType: "application/pdf")
        form.addFile("files", data: Data("2".utf8), fileName: "b\".pdf", mimeType: "application/pdf")
        let body = String(decoding: form.encoded(), as: UTF8.self)
        XCTAssertTrue(body.contains("name=\"title\"\r\n\r\nAta"))
        XCTAssertEqual(body.components(separatedBy: "name=\"files[]\"").count - 1, 2)
        XCTAssertTrue(body.contains("filename=\"b%22.pdf\""))
        XCTAssertTrue(body.hasSuffix("--B--\r\n"))
    }

    func testEndpointContextualRules() {
        XCTAssertFalse(Endpoint.isContextual("/auth/login"))
        XCTAssertFalse(Endpoint.isContextual("/auth/me"))
        XCTAssertTrue(Endpoint.isContextual("/auth/switch-tenant"))
        XCTAssertTrue(Endpoint.isContextual("/auth/sessions"))
        XCTAssertFalse(Endpoint.isContextual("/public/news"))
        XCTAssertTrue(Endpoint.isContextual("/matters"))
    }
}
