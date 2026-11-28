import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import OrvyaKit

private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
    try OrvyaJSON.decoder().decode(T.self, from: Data(json.utf8))
}

private struct ExpectedSheet: Decodable {
    struct Column: Decodable { let key: String; let label: String; let numeric: Bool }
    struct Row: Decodable { let seq: Int; let isFuture: Bool; let isPayment: Bool; let cells: [String: String]; let memo: [String] }
    struct Summary: Decodable { let label: String; let sign: String; let value: String; let emphasis: String }
    struct Line: Decodable { let label: String; let sign: String; let value: String }
    struct Block: Decodable { let title: String; let lines: [Line] }
    let title: String
    let description: String
    let headerLines: [String]
    let columns: [Column]
    let rows: [Row]
    let totals: [String: String]
    let summary: [Summary]
    let vertical: [Block]
    let notes: [String]
}

final class CalculationsDecodingTests: XCTestCase {
    // Formato de `CalculationsService::list` (CalculationsTest::test_lista_com_filtros_paginacao_e_total_do_ultimo_resultado).
    func testDecodesListPage() throws {
        let json = #"""
        {"items":[{"id":"clc1","description":"Busca Única","updateDate":"2026-10-01T00:00:00.000Z","status":"COMPUTED","createdById":"u1",
          "updatedAt":"2026-11-28T12:00:00.123Z","matter":{"id":"m1","title":"Ação de cobrança"},"contact":null,
          "results":[{"grandTotalDisplay":"1000.00"}],"grandTotalDisplay":"1000.00","canManage":true},
         {"id":"clc2","description":"","updateDate":"2026-10-01T00:00:00.000Z","status":"DRAFT","createdById":"u2","updatedAt":"2026-11-28T11:00:00.000Z",
          "matter":null,"contact":{"id":"c1","name":"Maria Souza"},"results":[],"grandTotalDisplay":null,"canManage":false}],
         "total":2,"offset":0,"limit":25}
        """#
        let page = try decode(CalcOffsetPage<CalcListItem>.self, json)
        XCTAssertEqual(page.total, 2)
        XCTAssertFalse(page.hasMore)
        XCTAssertEqual(page.items[0].updateDate?.iso, "2026-10-01")
        XCTAssertEqual(page.items[0].grandTotalDisplay, "1000.00")
        XCTAssertEqual(page.items[0].statusLabel, "Calculado")
        XCTAssertEqual(page.items[0].links, "Ação de cobrança")
        XCTAssertEqual(page.items[1].title, "Cálculo sem descrição")
        XCTAssertNil(page.items[1].grandTotalDisplay)
        XCTAssertFalse(page.items[1].canManage)
    }

    func testDecodesIndicesAndDetailWithLastResult() throws {
        let indices = try decode(CalcIndexList.self, #"{"items":[{"code":"IPCA","label":"IPCA (IBGE)","firstDate":"1980-01-01","coveredThrough":"2026-09-01","available":true,"unavailableReason":null},{"code":"IPC_IBGE","label":"IPC-IBGE (extinto)","firstDate":null,"coveredThrough":null,"available":false,"unavailableReason":"Sem fonte pública."}]}"#)
        XCTAssertEqual(indices.items.count, 2)
        XCTAssertEqual(indices.items[0].coveredThrough?.iso, "2026-09-01")
        XCTAssertEqual(indices.items[1].available, false)

        let c = CalcFixtures.cases[0]
        let detailJSON = #"{"id":"clc1","status":"COMPUTED","updatedAt":"2026-11-28T12:00:00.123Z","input":"# + c.input
            + #","matter":null,"contact":{"id":"c1","name":"Maria"},"canManage":true,"lastResult":{"input":"# + c.input
            + #","result":"# + c.result + #","computedAt":"2026-10-15T17:30:45.123Z","indexVersions":{},"resultId":"r1"}}"#
        let detail = try decode(CalcDetail.self, detailJSON)
        XCTAssertEqual(detail.updatedAt, "2026-11-28T12:00:00.123Z", "texto exato para expectedUpdatedAt")
        XCTAssertEqual(detail.input.items.count, 4)
        XCTAssertEqual(detail.input.interest.kind, "COUNTING")
        XCTAssertEqual(detail.input.freeField?.value, "-12.34")
        XCTAssertEqual(detail.lastResult?.result.summary.grandTotalDisplay.isEmpty, false)
        XCTAssertEqual(detail.lastResult?.resultId, "r1")
        XCTAssertNotNil(detail.lastResult?.computedDate)
    }

    func testEncodesEnvelopeWithStringsAndExplicitNulls() throws {
        var input = CalcInput.defaults(today: LocalDate(year: 2026, month: 11, day: 28))
        input.items = [CalcItemInput(seq: 9, date: LocalDate(iso: "2026-01-01"), value: "1000.00", description: "Principal"), CalcItemInput()]
        input.interest = .switching(to: "COUNTING")
        let data = try OrvyaJSON.encoder().encode(CalcEnvelope(input: input, matterId: nil, contactId: "c1", expectedUpdatedAt: "2026-11-28T12:00:00.123Z"))
        let obj = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertTrue(obj["matterId"] is NSNull)
        XCTAssertEqual(obj["contactId"] as? String, "c1")
        XCTAssertEqual(obj["expectedUpdatedAt"] as? String, "2026-11-28T12:00:00.123Z")
        let i = try XCTUnwrap(obj["input"] as? [String: Any])
        XCTAssertEqual(i["index"] as? String, "IPCA_15")
        XCTAssertTrue(i["freeField"] is NSNull)
        let interest = try XCTUnwrap(i["interest"] as? [String: Any])
        XCTAssertEqual(interest["ratePct"] as? String, "1", "número como texto: o motor recusa número JSON")
        XCTAssertEqual(interest["period"] as? String, "MONTH")
        let items = try XCTUnwrap(i["items"] as? [[String: Any]])
        XCTAssertEqual(items.map { $0["seq"] as? Int }, [1, 2], "a posição define a parcela")
        XCTAssertEqual(items[0]["value"] as? String, "1000.00")
        XCTAssertTrue(items[1]["date"] is NSNull)
        XCTAssertTrue(items[1]["value"] is NSNull)
        XCTAssertNil(items[0]["id"], "a identidade local não vai para a API")
        XCTAssertNil((try JSONSerialization.jsonObject(with: OrvyaJSON.encoder().encode(CalcInterestRule(kind: "LEGAL_RATE_TEMA1368"))) as? [String: Any])?["ratePct"])
    }

    func testGeneratesMonthlyItemsLikeTheWeb() {
        var input = CalcInput.defaults(today: LocalDate(year: 2026, month: 11, day: 28))
        input.items = [CalcItemInput(date: LocalDate(iso: "2026-01-31"), value: "100", description: "Aluguel")]
        let out = input.generatingMonthlyItems(count: 3)
        XCTAssertEqual(out.items.map { $0.date?.iso }, ["2026-01-31", "2026-02-28", "2026-03-31"])
        XCTAssertEqual(out.items.map(\.value), ["100", "100", "100"])
        XCTAssertEqual(Set(out.items.map(\.id)).count, 3)
    }

    func testEngineErrorsBecomeFieldMessages() async throws {
        let t = MockTransport()
        t.on("GET", "/auth/csrf") { _ in .init(status: 200, body: #"{"csrfToken":"x"}"#) }
        t.on("POST", "/calculations") { _ in
            .init(status: 422, body: #"{"error":{"code":"CALCULATION_INVALID","message":"Confira os dados do cálculo.","details":{"errors":[{"code":"NO_ITEMS","message":"Informe ao menos uma parcela com data."},{"code":"INVALID_NUMBER","message":"Valor numérico inválido.","seq":2,"field":"items.value"}]}}}"#)
        }
        let service = CalculationsService(client: makeClient(t))
        do {
            _ = try await service.create(CalcEnvelope(input: .defaults(today: .today), matterId: nil, contactId: nil))
            XCTFail("esperava erro")
        } catch let e as APIError {
            XCTAssertEqual(e.code, "CALCULATION_INVALID")
            XCTAssertEqual(e.fieldMessages["errors.0"], "Informe ao menos uma parcela com data.")
            XCTAssertEqual(e.fieldMessages["errors.1"], "Parcela 2: Valor numérico inválido.")
        }
    }

    func testServiceBuildsQueriesAndDownloads() async throws {
        let t = MockTransport()
        t.on("GET", "/calculations") { _ in .init(status: 200, body: #"{"items":[],"total":0,"offset":25,"limit":25}"#) }
        t.on("GET", "/calculations/c1/pdf") { _ in
            .init(status: 200, body: "%PDF-1.4", headers: ["Content-Type": "application/pdf", "Content-Disposition": "attachment; filename*=UTF-8''C%C3%A1lculo%20-%2001-10-2026.pdf"])
        }
        let service = CalculationsService(client: makeClient(t))
        _ = try await service.list(.init(q: " ", status: "DRAFT", matterId: "m1"), offset: 25)
        let url = try XCTUnwrap(t.sent.last?.url?.absoluteString)
        XCTAssertTrue(url.contains("status=DRAFT") && url.contains("matterId=m1") && url.contains("offset=25") && !url.contains("q="), url)
        let pdf = try await service.pdf("c1")
        XCTAssertEqual(pdf.fileName, "Cálculo - 01-10-2026.pdf")
        XCTAssertTrue(pdf.isPDF)
    }

    // MARK: Planilha (memória de cálculo)

    func testSheetMatchesTheWebPresentation() throws {
        for c in CalcFixtures.cases {
            let input = try decode(CalcInput.self, c.input)
            let result = try decode(CalcResult.self, c.result)
            let expected = try decode(ExpectedSheet.self, c.sheet)
            let sheet = CalcSheetBuilder.build(input: input, result: result, computedAt: CalcFixtures.computedAt)
            XCTAssertEqual(sheet.title, expected.title, c.name)
            XCTAssertEqual(sheet.description, expected.description, c.name)
            XCTAssertEqual(sheet.headerLines, expected.headerLines, c.name)
            XCTAssertEqual(sheet.columns.map(\.key), expected.columns.map(\.key), c.name)
            XCTAssertEqual(sheet.columns.map(\.label), expected.columns.map(\.label), c.name)
            XCTAssertEqual(sheet.rows.map(\.cells), expected.rows.map(\.cells), c.name)
            XCTAssertEqual(sheet.rows.map(\.memo), expected.rows.map(\.memo), c.name)
            XCTAssertEqual(sheet.rows.map(\.isPayment), expected.rows.map(\.isPayment), c.name)
            XCTAssertEqual(sheet.totals, expected.totals, c.name)
            XCTAssertEqual(sheet.summary.map(\.label), expected.summary.map(\.label), c.name)
            XCTAssertEqual(sheet.summary.map(\.sign), expected.summary.map(\.sign), c.name)
            XCTAssertEqual(sheet.summary.map(\.value), expected.summary.map(\.value), c.name)
            XCTAssertEqual(sheet.summary.map(\.emphasis), expected.summary.map(\.emphasis), c.name)
            XCTAssertEqual(sheet.vertical.map(\.title), expected.vertical.map(\.title), c.name)
            XCTAssertEqual(sheet.vertical.map { $0.lines.map { "\($0.label)|\($0.sign)|\($0.value)" } }, expected.vertical.map { $0.lines.map { "\($0.label)|\($0.sign)|\($0.value)" } }, c.name)
            XCTAssertEqual(sheet.notes, expected.notes, c.name)
        }
    }

    /// Paridade completa com os 58 cenários, quando o repositório inteiro está disponível (CI).
    func testSheetMatchesAllFixturesWhenAvailable() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../../backend/tests/Fixtures/calc").standardizedFileURL
        guard let golden = try? Data(contentsOf: root.appendingPathComponent("golden.json")),
              let presentation = try? Data(contentsOf: root.appendingPathComponent("presentation.json")) else {
            throw XCTSkip("Fixtures do backend fora do pacote (só o pacote OrvyaKit está montado).")
        }
        let g = try JSONDecoder().decode(JSONValue.self, from: golden)
        let p = try JSONDecoder().decode(JSONValue.self, from: presentation)
        let computedAt = try XCTUnwrap(p["computedAt"]?.stringValue)
        let cases = try XCTUnwrap(g["cases"]?.arrayValue)
        let expected = try XCTUnwrap(p["cases"]?.arrayValue)
        var checked = 0
        for (i, c) in cases.enumerated() {
            guard let result = c["result"], let sheet = expected[i]["sheet"], let input = c["input"] else { continue }
            let enc = OrvyaJSON.encoder()
            let decodedInput = try OrvyaJSON.decoder().decode(CalcInput.self, from: enc.encode(input))
            // O PHP monta a planilha com a entrada validada: só os cenários cuja entrada já está normalizada.
            if decodedInput.interest.kind == "COUNTING", CalcDecimal.isZero(decodedInput.interest.ratePct ?? "0") { continue }
            if let ff = decodedInput.freeField, CalcDecimal.isZero(ff.value) { continue }
            let built = CalcSheetBuilder.build(input: decodedInput, result: try OrvyaJSON.decoder().decode(CalcResult.self, from: enc.encode(result)), computedAt: computedAt)
            let exp = try OrvyaJSON.decoder().decode(ExpectedSheet.self, from: enc.encode(sheet))
            let name = c["name"]?.stringValue ?? "\(i)"
            XCTAssertEqual(built.headerLines, exp.headerLines, name)
            XCTAssertEqual(built.rows.map(\.cells), exp.rows.map(\.cells), name)
            XCTAssertEqual(built.rows.map(\.memo), exp.rows.map(\.memo), name)
            XCTAssertEqual(built.summary.map(\.value), exp.summary.map(\.value), name)
            XCTAssertEqual(built.summary.map(\.label), exp.summary.map(\.label), name)
            XCTAssertEqual(built.notes, exp.notes, name)
            checked += 1
        }
        XCTAssertGreaterThan(checked, 40)
    }

    func testMoneyFactorAndDateFormats() {
        for (input, money, brl) in CalcFixtures.money {
            XCTAssertEqual(CalcDecimal.formatMoney(input), money, input)
            XCTAssertEqual(CalcDecimal.formatBRL(input), brl, input)
        }
        for (input, out) in CalcFixtures.factor { XCTAssertEqual(CalcDecimal.formatFactor(input), out, input) }
        for (input, out) in CalcFixtures.dateTime { XCTAssertEqual(CalcFormat.dateTimeBR(input), out, input) }
        XCTAssertEqual(CalcDecimal.parseInput("1.234,56"), "1234.56")
        XCTAssertEqual(CalcDecimal.parseInput("-0,50"), "-0.50")
        XCTAssertEqual(CalcDecimal.parseInput("1.234"), "1234")
        XCTAssertEqual(CalcDecimal.parseInput("1234.5"), "1234.5")
        XCTAssertEqual(CalcDecimal.parseInput("R$ 10"), "10")
        XCTAssertNil(CalcDecimal.parseInput("abc"))
        XCTAssertNil(CalcDecimal.parseInput("-5", allowNegative: false))
        XCTAssertEqual(CalcDecimal.inputText("1234.5"), "1.234,50")
        XCTAssertEqual(CalcDecimal.inputText("0.5", money: false), "0,5")
    }

    // MARK: RGPS

    // Formato de `RgpsCalculationsService::view` (RgpsCalculationsTest).
    func testDecodesRgpsDetailListAndLibrary() throws {
        let detail = try decode(RgpsDetail.self, #"""
        {"id":"rg1","kind":"BENEFICIOS","kindLabel":"RGPS Benefícios","description":"Aposentadoria — Maria","status":"COMPUTED",
         "input":{"dataApuracao":"2026-11-28","dadosSegurado":{"nascimento":"1966-03-10","sexo":"F","tipo":"COMUM"},"opcoesContagem":{"especie":42},"periodosContribuicao":[]},
         "options":{"calcularRmi":true},"result":{"tempo":{"totais":{"simples":10800,"convertido":10800,"carencia":360,"idade":60.7}}},
         "messages":["Cálculo concluído."],"error":null,"permalinks":{"tempo":"https://fabrica.example/p/1","rmi":"javascript:alert(1)"},
         "pdfs":[{"part":"tempo","label":"Demonstrativo de tempo de contribuição","name":"tempo.pdf","pages":3,"size":12345}],
         "summary":{"label":"Tempo de contribuição","value":null},"matter":{"id":"m1","title":"Aposentadoria"},"contact":null,"canManage":true,
         "createdAt":"2026-11-27T10:00:00.000Z","updatedAt":"2026-11-28T10:00:00.456Z","queuedAt":"2026-11-28T10:00:01.000Z","computedAt":"2026-11-28T10:00:40.000Z"}
        """#)
        XCTAssertEqual(detail.updatedAt, "2026-11-28T10:00:00.456Z")
        XCTAssertEqual(detail.input["opcoesContagem"]?["especie"]?.intValue, 42)
        XCTAssertEqual(detail.options.calcularRmi, true)
        XCTAssertEqual(detail.permalinks, ["tempo": "https://fabrica.example/p/1"], "só links https")
        XCTAssertEqual(detail.pdfs.first?.pages, 3)
        XCTAssertEqual(detail.statusLabel, "Calculado")
        XCTAssertFalse(detail.isRunning)

        let empty = try decode(RgpsDetail.self, #"{"id":"rg2","kind":"ATRASADOS","description":"","status":"QUEUED","input":[],"options":[],"result":null,"messages":[],"error":{"code":null,"message":"Na fila."},"permalinks":[],"pdfs":[],"summary":null,"matter":null,"contact":null,"canManage":false,"createdAt":"2026-11-27T10:00:00.000Z","updatedAt":"2026-11-28T10:00:00.000Z","queuedAt":null,"computedAt":null}"#)
        XCTAssertTrue(empty.input.isEmpty)
        XCTAssertTrue(empty.isRunning)
        XCTAssertEqual(empty.error?.message, "Na fila.")

        let list = try decode(CalcOffsetPage<RgpsListItem>.self, #"{"items":[{"id":"rg1","kind":"VALOR_CAUSA","kindLabel":"Valor da causa (RGPS)","description":"X","status":"COMPUTED","summaryLabel":"Valor da causa","summaryValue":"84320.15","matter":null,"contact":null,"updatedAt":"2026-11-28T10:00:00.000Z","computedAt":null,"canManage":true}],"total":1,"offset":0,"limit":30}"#)
        XCTAssertEqual(list.items[0].summaryValue, "84320.15")

        let lib = try decode(CalcOffsetPage<SavedCalcItem>.self, #"{"items":[{"id":"x1","type":"DEBT","typeLabel":"Atualização judicial","description":"Cobrança","status":"STALE","summaryLabel":"Total","summaryValue":"1000.00","matter":null,"contact":null,"updatedAt":"2026-11-28T10:00:00.000Z","canManage":true},{"id":"x1","type":"BENEFICIOS","typeLabel":"RGPS Benefícios","description":"","status":"FAILED","summaryLabel":null,"summaryValue":null,"matter":null,"contact":null,"updatedAt":"2026-11-28T09:00:00.000Z","canManage":false}],"total":2,"offset":0,"limit":30}"#)
        XCTAssertNotEqual(lib.items[0].id, lib.items[1].id, "mesmo id em tipos diferentes")
        XCTAssertEqual(lib.items[0].statusLabel, "Índices revisados — recalcule")
        XCTAssertEqual(lib.items[1].statusLabel, "Falhou")
        XCTAssertEqual(lib.items[1].typeName, "RGPS Benefícios")
    }

    func testDecodesReadingsSpecialTimeAndStatus() throws {
        let running = try decode(RgpsReading.self, #"{"state":"running"}"#)
        XCTAssertEqual(running.state, "running")
        let done = try decode(RgpsReading.self, #"{"state":"done","result":{"dadosSegurado":{"nome":"Maria","nascimento":"1966-03-10"},"periodosContribuicao":[]},"messages":["Lido."]}"#)
        XCTAssertEqual(done.result?["dadosSegurado"]?["nome"]?.stringValue, "Maria")
        let status = try decode(RgpsIntegrationStatus.self, #"{"active":false,"tables":true,"message":"A integração com a Fábrica de Cálculos está sem chave de API. Avise o administrador da plataforma."}"#)
        XCTAssertFalse(status.active)
        let page = try decode(RgpsSpecialTimePage.self, #"""
        {"items":[{"entrada":{"id":"e1","decreto":{"titulo":"Decreto 3.048/1999","anexo":"Anexo IV","tipo":"AGENTE_NOCIVO","fonte":{"nome":"Planalto","url":"https://www.planalto.gov.br/x"}},
          "item":{"codigo":"1.0.1","nome":[{"texto":"Arsênio"}],"descricao":[{"texto":"Extração","revogado":"2003"}],"tempoMinimo":[{"texto":"25 anos"}]}},"termoCorrigido":"arsenio"}],
         "page":{"current":1,"last":3,"size":20,"count":41}}
        """#)
        XCTAssertEqual(page.page.last, 3)
        let item = try XCTUnwrap(RgpsSpecialItem(page.items[0]))
        XCTAssertEqual(item.code, "1.0.1")
        XCTAssertEqual(item.decree, "Decreto 3.048/1999 · Anexo IV")
        XCTAssertEqual(item.typeLabel, "Agente nocivo")
        XCTAssertEqual(item.minimumTime, "25 anos")
        XCTAssertEqual(item.descriptions.first?.note, "Revogado: 2003")
        XCTAssertEqual(item.sourceURL, "https://www.planalto.gov.br/x")
    }

    func testRgpsSaveBodyEncodesObjectInput() throws {
        let body = RgpsSaveBody(kind: "ATRASADOS", description: "Teste", input: ["beneficiosDevidos": .array([])], options: RgpsOptions(), matterId: nil, contactId: nil)
        let obj = try XCTUnwrap(try JSONSerialization.jsonObject(with: OrvyaJSON.encoder().encode(body)) as? [String: Any])
        XCTAssertNotNil(obj["input"] as? [String: Any])
        XCTAssertNotNil(obj["options"] as? [String: Any])
        XCTAssertTrue(obj["matterId"] is NSNull)
    }

    // MARK: RGPS Utilidades (casos de time.test.ts e simulators.test.ts)

    private func d(_ s: String) -> LocalDate { LocalDate(iso: s)! }

    func testDays360AndIntervals() {
        XCTAssertEqual(RgpsTime.days360(d("1990-03-01"), d("1990-04-01")), 30)
        XCTAssertEqual(RgpsTime.days360(d("2000-01-01"), d("2000-12-31")), 360)
        XCTAssertEqual(RgpsTime.days360(d("2001-02-28"), d("2001-03-31")), 30)
        XCTAssertEqual(RgpsTime.days360(d("2001-02-01"), d("2001-02-28")), 27)
        XCTAssertEqual(RgpsTime.days360(d("2001-02-28"), d("2002-02-28")), 358)
        XCTAssertEqual(RgpsTime.days360(d("2001-02-28"), d("2002-02-28"), method: .us), 360)
        XCTAssertEqual(RgpsTime.days360(d("2001-02-28"), d("2002-02-28"), method: .european), 360)
        XCTAssertEqual(RgpsTime.days360(d("2001-02-28"), d("2002-02-28"), method: .actual), 365)
        XCTAssertEqual(RgpsTime.days360(d("2001-02-28"), d("2001-03-31"), method: .european), 32)
        XCTAssertEqual(RgpsTime.formatDuration(RgpsTime.days360(d("2001-02-28"), d("2002-02-28"), method: .actual), full: true), "1a 0m 5d")
        XCTAssertEqual(RgpsTime.formatDuration(RgpsTime.days360(d("2001-02-28"), d("2002-02-28")), full: true), "0a 11m 28d")
    }

    func testTimeExpression() {
        guard case let .ok(sum, _) = RgpsTime.parseExpression("3a 5m 3d + 10a 0m 4d") else { return XCTFail() }
        XCTAssertEqual(sum, 4837)
        XCTAssertEqual(RgpsTime.formatDuration(4837), "13a 5m 7d")
        XCTAssertEqual(RgpsTime.formatDayCount(4837), "4.837 dias")
        guard case let .ok(minus, _) = RgpsTime.parseExpression("1a - 1d") else { return XCTFail() }
        XCTAssertEqual(RgpsTime.formatDuration(minus), "11m 29d")
        guard case let .ok(negative, _) = RgpsTime.parseExpression("2m − 1a") else { return XCTFail() }
        XCTAssertEqual(negative, -300)
        XCTAssertEqual(RgpsTime.formatDuration(-300), "-10m 0d")
        XCTAssertEqual(RgpsTime.formatDayCount(-1), "-1 dia")
        guard case let .ok(normalized, terms) = RgpsTime.parseExpression("45d + 13m") else { return XCTFail() }
        XCTAssertEqual(terms.map(\.text), ["1m 15d", "1a 1m 0d"])
        XCTAssertEqual(RgpsTime.formatDuration(normalized), "1a 2m 15d")
        guard case let .ok(ranges, _) = RgpsTime.parseExpression("01/03/1990 a 01/04/1990 + 01/01/2000 a 31/12/2000") else { return XCTFail() }
        XCTAssertEqual(ranges, 390)
        for bad in ["3x", "1a +", "31/02/2000 a 01/03/2000"] {
            if case .ok = RgpsTime.parseExpression(bad) { XCTFail(bad) }
        }
        XCTAssertEqual(RgpsTime.parseDateBR("29/02/2024")?.iso, "2024-02-29")
    }

    func testSpecialConverter() {
        XCTAssertEqual(RgpsTime.specialFactorCents(.comum, .especial25, .male), 71)
        XCTAssertEqual(RgpsTime.specialFactorCents(.especial25, .comum, .male), 140)
        XCTAssertEqual(RgpsTime.specialFactorCents(.especial25, .comum, .female), 120)
        XCTAssertEqual(RgpsTime.specialFactorCents(.especial15, .comum, .male), 233)
        XCTAssertEqual(RgpsTime.specialFactorCents(.especial15, .especial25, .female), 167)
        XCTAssertEqual(RgpsTime.convertDays(360, factorCents: 71), 255)
        XCTAssertEqual(RgpsTime.convertDays(11, factorCents: 71), 7)
        XCTAssertEqual(RgpsTime.convertDays(10, factorCents: 71), 7)
        XCTAssertEqual(RgpsTime.convertDays(15, factorCents: 120), 18)
        XCTAssertEqual(RgpsTime.convertDays(3, factorCents: 140), 4)
        XCTAssertEqual(RgpsTime.factorText(140), "1,40")
    }

    func testPrescription() throws {
        let base = RgpsTime.PrescriptionInput(months: 60, firstDue: d("2015-01-10"), lastDue: d("2023-05-10"), filing: d("2023-06-15"))
        let r = try RgpsTime.prescription(base).get()
        XCTAssertEqual(r.status, .partial)
        XCTAssertEqual(r.cutoff.iso, "2018-06-15")
        XCTAssertEqual(r.memory, [
            "Prazo prescricional: 60 meses. Ajuizamento: 15/06/2023.",
            "Período prescrito: 10/01/2015 a 14/06/2018.",
            "Período não prescrito: 15/06/2018 a 10/05/2023.",
            "Data de corte na dívida: 15/06/2018.",
        ])
        var full = base
        full.interruption = d("2020-01-10")
        XCTAssertEqual(try RgpsTime.prescription(full).get().status, .none)
        XCTAssertEqual(try RgpsTime.prescription(full).get().cutoff.iso, "2015-01-10")
        full.interruptionHalf = true
        XCTAssertEqual(try RgpsTime.prescription(full).get().cutoff.iso, "2018-06-15")
        var suspended = base
        suspended.suspensionStart = d("2021-01-01")
        let s = try RgpsTime.prescription(suspended).get()
        XCTAssertEqual(s.cutoff.iso, "2016-01-01")
        XCTAssertEqual(s.memory.last, "Suspensão: 01/01/2021 até o ajuizamento (15/06/2023), 895 dias, com efeito sobre a dívida.")
        var late = base
        late.lastDue = d("2024-12-10")
        if case let .failure(e) = RgpsTime.prescription(late) { XCTAssertEqual(e.message, "A última parcela não pode ser posterior ao ajuizamento.") } else { XCTFail() }
        var total = base
        total.filing = d("2030-06-15")
        total.lastDue = d("2016-01-10")
        XCTAssertEqual(try RgpsTime.prescription(total).get().status, .total)
    }

    func testTcSimulator() throws {
        let r = try RgpsSimulators.simulateTc(sex: .male, birth: d("1960-05-10"), target: .comum, until: d("2026-11-24"), periods: [
            RgpsTcPeriod(start: d("2000-01-01"), end: d("2000-12-31"), description: "Empresa comum", kind: .comum),
            RgpsTcPeriod(start: d("2000-07-01"), end: d("2001-06-30"), description: "Empresa especial", kind: .especial25),
        ], today: d("2026-11-24")).get()
        XCTAssertEqual([r.simple, r.converted, r.grace], [540, 684, 18])
        XCTAssertEqual(r.rows.map { [$0.simple, $0.converted, $0.concurrent ? 1 : 0] }, [[360, 180, 1], [360, 504, 1]])
        XCTAssertEqual([r.age.years, r.age.months, r.age.days], [66, 6, 14])

        let ec103 = try RgpsSimulators.simulateTc(sex: .female, birth: d("1970-01-01"), target: .comum, until: d("2020-06-30"), periods: [
            RgpsTcPeriod(start: d("2019-01-01"), end: d("2021-12-31"), description: "Hospital", kind: .especial25, countsForGrace: false),
        ], today: d("2026-11-24")).get()
        XCTAssertEqual([ec103.simple, ec103.converted, ec103.grace], [540, 602, 0])
        XCTAssertTrue(ec103.notes.contains { $0.contains("13/11/2019") })

        if case let .failure(e) = RgpsSimulators.simulateTc(sex: .male, birth: d("1960-01-01"), target: .comum, until: nil, periods: [RgpsTcPeriod(start: d("2001-01-02"), end: d("2001-01-01"))], today: d("2026-11-24")) {
            XCTAssertEqual(e.message, "Período 1: o término é anterior ao início.")
        } else { XCTFail() }
        let age = RgpsSimulators.ageAt(d("2000-02-29"), d("2026-02-28"))
        XCTAssertEqual([age.years, age.months, age.days], [25, 11, 30])
    }

    func testRmaSimulator() throws {
        let readjustments = [
            RgpsSimulators.ReadjustmentRow(competencia: "2023-02", integral: nil, proporcional: 0.0323),
            RgpsSimulators.ReadjustmentRow(competencia: "2024-01", integral: 0.0371, proporcional: 0.0477, fonte: "PORTARIA INTERMINISTERIAL MPS/MF Nº 2/2024"),
            RgpsSimulators.ReadjustmentRow(competencia: "2025-01", integral: 0.0477, proporcional: 0.0477),
        ]
        let limits = [
            RgpsSimulators.LimitRow(competencia: "2023-01", salarioMinimo: 1302, maiorTetoBeneficio: 7507.49),
            RgpsSimulators.LimitRow(competencia: "2024-01", salarioMinimo: 1412, maiorTetoBeneficio: 7786.02),
            RgpsSimulators.LimitRow(competencia: "2025-01", salarioMinimo: 1518, maiorTetoBeneficio: 8157.41),
        ]
        let r = try RgpsSimulators.projectRma(dib: d("2023-02-15"), rmi: "2000.00", until: "2025-12", floor: true, ceiling: true, readjustments: readjustments, limits: limits).get()
        XCTAssertEqual(r.rows.map(\.competencia), ["2024-01", "2025-01"])
        XCTAssertEqual(r.rows.map(\.rate), ["3,23", "4,77"])
        XCTAssertEqual(r.rows.map(\.after), [Decimal(string: "2064.60")!, Decimal(string: "2163.08")!])
        XCTAssertEqual(r.rma, Decimal(string: "2163.08")!)
        let floor = try RgpsSimulators.projectRma(dib: d("2023-02-15"), rmi: "1302", until: "2024-06", floor: true, ceiling: true, readjustments: readjustments, limits: limits).get()
        XCTAssertEqual(floor.rows.count, 1)
        XCTAssertEqual(floor.rows[0].after, Decimal(1412))
        XCTAssertEqual(floor.rows[0].note, "Proporcional à DIB em 02/2023; elevada ao salário mínimo")
        if case .success = RgpsSimulators.projectRma(dib: d("1990-01-01"), rmi: "1", until: "", floor: true, ceiling: true, readjustments: readjustments, limits: limits) { XCTFail() }
        let row = RgpsSimulators.ReadjustmentRow(.object(["competencia": .string("2024-01"), "integral": .number(0.0371), "proporcional": .null]))
        XCTAssertEqual(row?.integral, 0.0371)
    }

    func testPatternsAndSalaries() {
        let text = "NB 123.456.789-0, CPF 123.456.789-09, competência 01/2020 e 13/2020, R$ 1.234,56"
        XCTAssertEqual(RgpsPatterns.matches(pattern: RgpsPatterns.all[1].regex, in: text, unique: true), ["123.456.789-09"])
        XCTAssertEqual(RgpsPatterns.matches(pattern: RgpsPatterns.all.first { $0.key == "competencia" }!.regex, in: text, unique: true), ["01/2020"])
        XCTAssertNil(RgpsPatterns.matches(pattern: "([", in: text, unique: true))
        let parsed = RgpsSalaries.parse("01/2020 2.500,00\n2020-02;2600.50\nlixo")
        XCTAssertEqual(parsed.salaries.count, 2)
        XCTAssertEqual(parsed.salaries[0]["competencia"]?.stringValue, "2020-01")
        XCTAssertEqual(parsed.salaries[1]["valor"]?.doubleValue, 2600.5)
        XCTAssertEqual(parsed.errors, ["Linha 3: use \"MM/AAAA valor\"."])
        XCTAssertEqual(RgpsSalaries.text(parsed.salaries), "01/2020 2.500,00\n02/2020 2.600,50")
    }
}
