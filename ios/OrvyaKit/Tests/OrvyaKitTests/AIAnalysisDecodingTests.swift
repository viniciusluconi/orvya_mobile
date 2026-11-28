import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import OrvyaKit

private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
    try OrvyaJSON.decoder().decode(T.self, from: Data(json.utf8))
}

/// Formatos de `AiAnalysisService::view`, `latest` e `AiCreditsService::summary`.
final class AIAnalysisDecodingTests: XCTestCase {
    func testDecodesPublicationAnalysisDone() throws {
        let a = try decode(AIAnalysis.self, #"""
        {"id":"ai1","kind":"PUBLICATION","status":"DONE","result":{"summary":"Intimação para contestar.","act":"INTIMACAO","actLabel":"Intimação","actDescription":"Prazo para contestação.",
          "action":"Apresentar contestação.","deadline":{"days":15,"business":true,"purpose":"Contestação","basis":"CPC, art. 335"},"hearing":null,"urgency":"ALTA",
          "attention":["Conferir a data da juntada."],"confidence":"MEDIA","suggestions":[{"type":"DEADLINE","title":"Contestação","dueDate":"2026-12-18","reason":"15 dias úteis","source":"AI"}],"notes":[]},
         "errorMessage":null,"model":"claude-opus-5-5","modelLabel":"Claude Opus 5.5","stale":false,"options":null,"feedback":"UP","creditsCharged":1,
         "requestedByName":"Carla Mendes","createdAt":"2026-11-28T12:00:00.000Z","finishedAt":"2026-11-28T12:00:20.000Z"}
        """#)
        XCTAssertEqual(a.kind, .publication)
        XCTAssertEqual(a.status, .done)
        XCTAssertFalse(a.isPending)
        XCTAssertEqual(a.creditsCharged, 1)
        let r = try XCTUnwrap(a.publication)
        XCTAssertEqual(r.urgency, "ALTA")
        XCTAssertEqual(AILevel.label(r.confidence), "Média")
        XCTAssertEqual(r.deadlineText, "15 dias úteis — Contestação")
        XCTAssertEqual(r.suggestions.first?.dueDate?.iso, "2026-12-18")
        XCTAssertNil(a.matterSummary)
    }

    func testDecodesLatestPendingAndBlocked() throws {
        let latest = try decode(AILatest.self, #"{"analysis":{"id":"ai2","kind":"MATTER_SUMMARY","status":"RUNNING","result":null,"errorMessage":null,"model":"m","modelLabel":"M","stale":false,"options":null,"feedback":null,"creditsCharged":0,"requestedByName":null,"createdAt":"2026-11-28T12:00:00.000Z","finishedAt":null},"blockedReason":null}"#)
        XCTAssertEqual(latest.analysis?.isPending, true)
        XCTAssertNil(latest.analysis?.result)
        let blocked = try decode(AILatest.self, #"{"analysis":null,"blockedReason":"Processo em segredo de justiça: a análise com IA não está disponível."}"#)
        XCTAssertNil(blocked.analysis)
        XCTAssertNotNil(blocked.blockedReason)
    }

    func testDecodesResultsOfEachKind() throws {
        let summary = try decode(AIAnalysis.self, #"{"id":"a","kind":"MATTER_SUMMARY","status":"DONE","result":{"summary":"S","current":"Aguarda sentença","timeline":[{"date":"2026-01-10","event":"Distribuição"},{"date":null,"event":"Citação"}],"nextSteps":["Réplica"],"attention":[],"notes":["Só os 200 andamentos mais recentes."]},"stale":true,"creditsCharged":2,"createdAt":"2026-11-28T12:00:00.000Z","finishedAt":null}"#)
        XCTAssertEqual(summary.matterSummary?.timeline.map { $0.date?.iso }, ["2026-01-10", nil])
        XCTAssertTrue(summary.stale)

        let movement = try decode(AIAnalysis.self, #"{"id":"b","kind":"MOVEMENT_CLIENT","status":"DONE","result":{"texto":"O juiz marcou audiência.","internalNote":"Confirmar a data.","notes":[]},"stale":false,"creditsCharged":1,"clientText":"Texto revisado","publishedAt":"2026-11-28T13:00:00.000Z","publishedByName":"Carla","canPublish":true,"createdAt":"2026-11-28T12:00:00.000Z","finishedAt":"2026-11-28T12:00:10.000Z"}"#)
        XCTAssertEqual(movement.movement?.text, "O juiz marcou audiência.")
        XCTAssertEqual(movement.clientText, "Texto revisado")
        XCTAssertTrue(movement.canPublish)
        XCTAssertNotNil(movement.publishedAt)

        let document = try decode(AIAnalysis.self, #"{"id":"c","kind":"DOCUMENT_REVIEW","status":"DONE","result":{"sections":[{"title":"Pontos a corrigir","parts":[{"text":"O valor da causa diverge.","citations":[{"quote":"R$ 10.000,00","page":2,"endPage":null},{"quote":"x","page":3,"endPage":4}]}]}],"citedParts":1,"flags":[{"text":"Súmula 7/STJ","kind":"SUMULA","court":"STJ","searchUrl":"https://scon.stj.jus.br/x"}],"notes":[]},"stale":false,"creditsCharged":5,"createdAt":"2026-11-28T12:00:00.000Z","finishedAt":null}"#)
        let sections = try XCTUnwrap(document.documentResult)
        XCTAssertEqual(sections.sections.first?.parts.first?.citations.map(\.label), ["p. 2", "p. 3–4"])
        XCTAssertEqual(sections.flags.first?.kindLabel, "Súmula")

        let caseLaw = try decode(AIAnalysis.self, #"{"id":"d","kind":"CASE_LAW","status":"DONE","result":{"sections":[{"title":"Entendimento","parts":[{"text":"O STJ entende...","citations":[{"quote":"q","page":null,"endPage":null,"url":"https://www.stj.jus.br/a","title":"REsp 1"}]}]}],"citedParts":1,"sources":[{"url":"https://www.stj.jus.br/a","title":"REsp 1"}],"searches":2,"notes":[]},"options":{"question":"Prescrição intercorrente na execução fiscal"},"stale":false,"creditsCharged":5,"createdAt":"2026-11-28T12:00:00.000Z","finishedAt":null}"#)
        XCTAssertEqual(caseLaw.question, "Prescrição intercorrente na execução fiscal")
        XCTAssertEqual(caseLaw.documentResult?.sources.first?.title, "REsp 1")
        XCTAssertEqual(caseLaw.documentResult?.sections.first?.parts.first?.citations.first?.label, "stj.jus.br")

        let draft = try decode(AIAnalysis.self, #"{"id":"e","kind":"DRAFT","status":"DONE","result":{"title":"Contestação","html":"<p>Excelentíssimo</p><p>[preencher]</p>","pending":["[preencher] qualificação"],"flags":[],"remarks":"Conferir prazos.","typeLabel":"Contestação","savedDocumentId":null,"notes":[]},"options":{"type":"CONTESTACAO","instructions":"","documentIds":[],"templateId":null},"stale":false,"creditsCharged":15,"createdAt":"2026-11-28T12:00:00.000Z","finishedAt":null}"#)
        XCTAssertEqual(draft.draft?.title, "Contestação")
        XCTAssertNil(draft.draft?.savedDocumentId)
        XCTAssertEqual(AIText.plain(draft.draft?.html ?? ""), "Excelentíssimo\n[preencher]")

        let failed = try decode(AIAnalysis.self, #"{"id":"f","kind":"DOCUMENT","status":"FAILED","result":null,"errorMessage":"Não foi possível ler o documento.","stale":false,"creditsCharged":0,"createdAt":"2026-11-28T12:00:00.000Z","finishedAt":null}"#)
        XCTAssertEqual(failed.status, .failed)
        XCTAssertEqual(failed.errorMessage, "Não foi possível ler o documento.")
    }

    func testDecodesCreditsReadOnlyAndInactive() throws {
        let off = try decode(AICreditsSummary.self, #"{"active":false}"#)
        XCTAssertFalse(off.active)
        let s = try decode(AICreditsSummary.self, #"""
        {"active":true,"balance":42,"buckets":[{"id":"b1","source":"PLAN","sourceLabel":"Franquia do plano","amount":800,"remaining":40,"expiresAt":"2026-12-01T03:00:00.000Z","note":null}],
         "monthly":800,"planName":"Interno","renewsAt":"2026-12-01T03:00:00.000Z","usedThisMonth":760,
         "costs":[{"kind":"DOCUMENT","label":"Leitura de documento","base":2,"perStep":2,"pageStep":10,"includedPages":10},{"kind":"PUBLICATION","label":"Publicação","base":1,"perStep":0,"pageStep":0,"includedPages":0}],
         "packs":[{"id":"p100","credits":100,"price":"59.00","active":true}],"packValidityMonths":12,"openPurchases":[],
         "movements":[{"id":"mv1","kind":"DEBIT","amount":-2,"balanceAfter":42,"source":"PLAN","analysisKind":"DOCUMENT","taskLabel":"Leitura de documento","note":null,"userName":"Carla","createdAt":"2026-11-28T12:00:00.000Z"}],"canBuy":true}
        """#)
        XCTAssertEqual(s.balance, 42)
        XCTAssertEqual(s.buckets.first?.remaining, 40)
        XCTAssertEqual(s.cost(for: .document)?.text, "2 créditos até 10 páginas, +2 a cada 10 páginas")
        XCTAssertEqual(s.cost(for: .publication)?.text, "1 crédito")
        XCTAssertEqual(s.movements.first?.kindLabel, "Uso")
        XCTAssertEqual(AICredits.text(1000), "1.000 créditos")
    }

    func testOfficeSettingsProviderText() throws {
        XCTAssertEqual(try decode(AIOfficeSettings.self, #"{"offered":true,"providers":["Anthropic"]}"#).providerText, "o provedor de IA contratado pelo Orvya (Anthropic)")
        XCTAssertEqual(try decode(AIOfficeSettings.self, #"{"offered":true,"providers":["Anthropic","OpenAI"]}"#).providerText, "os provedores de IA contratados pelo Orvya (Anthropic e OpenAI)")
    }

    func testReadableDocuments() {
        XCTAssertTrue(AISubjectItem.isReadable(kind: "FILE", fileName: "peticao.pdf", mimeType: "application/pdf"))
        XCTAssertTrue(AISubjectItem.isReadable(kind: "STANDARD", fileName: nil, mimeType: nil))
        XCTAssertFalse(AISubjectItem.isReadable(kind: "LINK", fileName: nil, mimeType: nil))
        XCTAssertFalse(AISubjectItem.isReadable(kind: "FILE", fileName: "foto.jpg", mimeType: "image/jpeg"))
    }

    func testRequestBodyAndFeedbackNull() async throws {
        let t = MockTransport()
        t.on("GET", "/auth/csrf") { _ in .init(status: 200, body: #"{"csrfToken":"x"}"#) }
        let done = #"{"id":"ai9","kind":"DRAFT","status":"QUEUED","result":null,"stale":false,"creditsCharged":15,"createdAt":"2026-11-28T12:00:00.000Z","finishedAt":null}"#
        t.on("POST", "/ai-analyses") { _ in .init(status: 200, body: done) }
        t.on("PUT", "/ai-analyses/ai9/feedback") { _ in .init(status: 200, body: done) }
        let s = AIAnalysisService(client: makeClient(t))
        _ = try await s.request(kind: .draft, subjectId: "m1", refresh: true, options: .init(type: "CONTESTACAO", instructions: "Teses", documentIds: ["d1"]))
        let body = try XCTUnwrap(t.sent.last { $0.httpMethod == "POST" && $0.url?.path == "/api/v1/ai-analyses" }?.httpBody)
        let obj = try XCTUnwrap(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(obj["kind"] as? String, "DRAFT")
        XCTAssertEqual(obj["refresh"] as? Bool, true)
        let options = try XCTUnwrap(obj["options"] as? [String: Any])
        XCTAssertTrue(options["templateId"] is NSNull)
        XCTAssertEqual(options["documentIds"] as? [String], ["d1"])
        _ = try await s.feedback("ai9", value: nil)
        let fb = try XCTUnwrap(t.sent.last?.httpBody)
        XCTAssertEqual(String(decoding: fb, as: UTF8.self), #"{"value":null}"#)
    }
}
