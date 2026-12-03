import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import OrvyaKit

/// Respostas reais do Monitor de buscas (`MonitorsService::list/monitoringList/createdSearches/credits` e catálogo do SearchApi).
final class LawsuitSearchDecodingTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try OrvyaJSON.decoder().decode(T.self, from: Data(json.utf8))
    }

    static let oabDetail = #"""
    {"id":"cmmon1","tenantId":"t1","matterId":null,"mode":"OAB_BATCH","courtId":null,"cnjNumber":null,"oabNumber":"100000","oabUf":"SP",
     "status":"FOUND","lastSyncAt":"2026-11-28T10:00:00.000Z","creditsUsed":0,"createdById":"u1","createdAt":"2026-11-28T09:59:00.000Z",
     "updatedAt":"2026-11-28T10:00:00.000Z","pausedAt":null,"autoImport":false,"autoImportPending":false,"modalityId":"djen.oab","searchGroupId":null,
     "searchAttempt":1,"startedAt":"2026-11-28T09:59:01.000Z","finishedAt":"2026-11-28T10:00:00.000Z","errorCode":null,"errorMessage":null,
     "canManage":true,"canPause":false,"canResume":false,"cnjFormatted":null,"court":null,"sourceLabel":"DJEN · Todos os tribunais",
     "matterTitle":null,"resultCount":3,"importedCount":1,"importFailedCount":0,"importableCount":2,"resultNextCursor":"Mg==",
     "result":[
      {"cnjNumber":"10001236420268260100","title":"MARIA DA SILVA x BANCO EXEMPLO S.A.","actionType":"Procedimento Comum Cível","courtCode":"TJSP",
       "courtBranch":"1ª Vara Cível · Foro Central","courtForum":"","distributedAt":"2026-01-10","parties":[{"name":"Maria"}],
       "provenance":{"source":"DJEN","system":"Comunica","collectedAt":"2026-11-28T10:00:00.000Z","complete":false,"enrichment":[{"source":"DataJud","provisional":true,"fields":["subject"]}]},
       "resultIndex":0,"cnjFormatted":"1000123-64.2026.8.26.0100","importedMatterId":null,"importedMatterTitle":null},
      {"cnjNumber":"50000017720258240001","title":"JOÃO x ESTADO","courtCode":null,"courtBranch":"","courtForum":"","resultIndex":1,
       "cnjFormatted":"5000001-77.2025.8.24.0001","importedMatterId":"cmm9","importedMatterTitle":"João x Estado","importError":null}
     ]}
    """#

    func testDetailOfOabSearch() throws {
        let s = try decode(LawsuitSearch.self, Self.oabDetail)
        XCTAssertEqual(s.kind, .oab)
        XCTAssertFalse(s.isPending)
        XCTAssertFalse(s.monitorsOnImport)
        XCTAssertEqual(s.title, "OAB 100000/SP")
        XCTAssertEqual(s.situation.label, "Encontrado")
        XCTAssertEqual(s.situation.tone, .info)
        XCTAssertEqual(s.resultSummary, "3 processo(s) · 1 importado(s)")
        XCTAssertEqual(s.result.count, 2)
        XCTAssertEqual(s.result[0].courtLabel, "1ª Vara Cível · Foro Central")
        XCTAssertEqual(s.result[0].distributedOn?.iso, "2026-01-10")
        XCTAssertEqual(s.result[0].provenance?.complete, false)
        XCTAssertEqual(s.result[0].provenance?.enrichment?.first?.provisional, true)
        XCTAssertFalse(s.result[0].isImported)
        XCTAssertTrue(s.result[1].isImported)
        XCTAssertNil(s.result[1].courtLabel)
        XCTAssertFalse(s.canPauseSearch)
        XCTAssertTrue(s.canManageSearch)
    }

    func testListItemsPendingPausedAndLinks() throws {
        let json = #"""
        {"items":[
          {"id":"cmmon2","mode":"CNJ","status":"RUNNING","pausedAt":null,"canManage":true,"canPause":true,"canResume":false,"cnjNumber":"10001236420268260100",
           "cnjFormatted":"1000123-64.2026.8.26.0100","oabNumber":null,"oabUf":null,"court":null,"sourceLabel":"Automática pela número","matterId":null,
           "matterTitle":null,"resultCount":0,"importedCount":0,"importFailedCount":0,"importableCount":0,"resultNextCursor":null,"result":[],
           "createdAt":"2026-11-28T09:59:00.000Z","autoImport":false,"autoImportPending":false},
          {"id":"cmmon3","mode":"MODALITY","status":"PAUSED","pausedAt":"2026-11-28T10:01:00.000Z","canManage":false,"canPause":false,"canResume":true,
           "cnjNumber":"10001236420268260100","cnjFormatted":"1000123-64.2026.8.26.0100","court":{"id":"c1","code":"TJSP","name":"Tribunal de Justiça - SP"},
           "resultCount":0,"result":[],"createdAt":"2026-11-28T09:59:00.000Z"},
          {"id":"monitoring:pm1","mode":"LINK","status":"QUEUED","monitoringStatus":"SUSPENDED","canRetry":false,"cnjNumber":"10001236420268260100",
           "cnjFormatted":"1000123-64.2026.8.26.0100","oabNumber":null,"oabUf":null,"court":null,"sourceLabel":"Monitoramento automático","matterId":"cmm1",
           "matterTitle":"Ana x Banco","createdAt":"2026-11-01T10:00:00.000Z","lastSyncAt":null,"nextAttemptAt":"2026-11-29T10:00:00.000Z",
           "errorMessage":null,"resultCount":1,"importableCount":0,"resultNextCursor":null,
           "result":[{"resultIndex":0,"cnjNumber":"10001236420268260100","cnjFormatted":"1000123-64.2026.8.26.0100","title":"Ana x Banco","importedMatterId":"cmm1","importedMatterTitle":"Ana x Banco","parties":[]}]}
        ],"nextCursor":null,"total":3}
        """#
        let page = try decode(Page<LawsuitSearch>.self, json)
        XCTAssertEqual(page.items.count, 3)
        let running = page.items[0]
        XCTAssertTrue(running.isPending)
        XCTAssertTrue(running.canPauseSearch)
        XCTAssertEqual(running.situation.tone, .warning)
        XCTAssertEqual(running.resultSummary, "—")
        XCTAssertTrue(running.monitorsOnImport)
        let paused = page.items[1]
        XCTAssertTrue(paused.isPaused)
        XCTAssertFalse(paused.isPending)
        XCTAssertFalse(paused.canResumeSearch, "sem canManage não retoma")
        XCTAssertEqual(paused.situation.label, "Pausada")
        XCTAssertEqual(paused.kind, .source)
        let link = page.items[2]
        XCTAssertTrue(link.isLink)
        XCTAssertTrue(link.isSuspended)
        XCTAssertFalse(link.isPending)
        XCTAssertFalse(link.canManageSearch)
        XCTAssertEqual(link.situation.label, "Suspenso pela cota")
        XCTAssertEqual(link.resultSummary, "1 vínculo(s)")
        XCTAssertEqual(link.kindLabel, "Monitoramento")
        XCTAssertEqual(link.result.first?.importedMatterId, "cmm1")
    }

    func testAutoImportStatusAndRerunNotice() throws {
        var json = Self.oabDetail
        json = json.replacingOccurrences(of: #""status":"FOUND""#, with: #""status":"LINKED""#)
            .replacingOccurrences(of: #""autoImport":false"#, with: #""autoImport":true"#)
            .replacingOccurrences(of: #""errorCode":null"#, with: #""errorCode":"OAB_RERUN_FAILED""#)
        let s = try decode(LawsuitSearch.self, json)
        XCTAssertEqual(s.situation.label, "Adicionados ao escritório")
        XCTAssertEqual(s.resultSummary, "1 adicionado(s) · 3 encontrado(s)")
        XCTAssertTrue(s.oabRerunFailed)
    }

    func testQuotaCreateImportAndJob() throws {
        let q = try decode(LawsuitMonitorQuota.self, #"{"limit":3000,"active":12,"suspended":0,"available":2988,"used":12,"remaining":2988,"provider":"mock","sandbox":true}"#)
        XCTAssertEqual(q.remainingCount, 2988)
        XCTAssertEqual(q.usage, 12.0 / 3000.0, accuracy: 0.0001)
        XCTAssertTrue(q.isDemo)
        let created = try decode(LawsuitSearchCreateResult.self, #"""
        {"items":[{"id":"cmmon5","tenantId":"t1","mode":"OAB_BATCH","status":"QUEUED","result":[],"parameters":{"numero":"123456","uf":"SP"},"searchAttempt":0,
                   "createdAt":"2026-11-28T10:00:00.000Z"}],
         "creditsUsed":0,"credits":{"limit":3000,"active":12,"suspended":0,"available":2988,"used":12,"remaining":2988,"provider":"engine","sandbox":false}}
        """#)
        XCTAssertEqual(created.items.map(\.id), ["cmmon5"])
        XCTAssertEqual(created.resultsGroup, .batch)
        XCTAssertEqual(created.credits?.isDemo, false)
        let imported = try decode(LawsuitSearchImportResult.self, #"{"id":"cmm7","created":true,"movements":4,"movementsPending":false,"monitoring":true}"#)
        XCTAssertTrue(imported.created)
        let batch = try decode(LawsuitSearchBatchImport.self, #"{"jobId":"job-1","total":2}"#)
        XCTAssertEqual(batch.total, 2)
        let job = try decode(LawsuitImportJob.self, #"{"id":"job-1","name":"monitors.importBatch","state":"completed","progress":100,"result":{"total":2,"done":2,"failed":0,"errors":[],"pendingMovements":1},"failedReason":null}"#)
        XCTAssertTrue(job.isFinished)
        XCTAssertEqual(job.result?.done, 2)
        XCTAssertEqual(job.result?.pendingMovements, 1)
        XCTAssertEqual(job.percent, 100)
        let active = try decode(LawsuitImportJob.self, #"{"id":"job-2","state":"active","progress":{"done":1,"total":3}}"#)
        XCTAssertFalse(active.isFinished)
        XCTAssertNil(active.percent)
    }

    func testCatalogGroupsAndFieldValidation() throws {
        let json = #"""
        {"version":"7","checkedAt":"2026-11-28T10:00:00.000Z","items":[
          {"id":"djen.oab","version":"1","group":"NACIONAL","groupLabel":"Nacional","segment":"NATIONAL","label":"OAB no DJEN","source":"OAB","court":null,"grade":null,
           "systems":["DJEN"],"fields":[{"name":"numero","label":"Inscrição","type":"text","required":true,"pattern":"^\\d{2,8}[A-Z]?$","patternMessage":"Inválido.","maxLength":9,"uppercase":true}],
           "notices":[],"available":true,"availability":{"state":"available","message":null}},
          {"id":"jusbr.cnj","version":"1","group":"NACIONAL","groupLabel":"Nacional","segment":"NATIONAL","label":"JUS.BR","source":"JUSBR","court":null,"grade":null,
           "systems":["JUS.BR"],"fields":[{"name":"numero","label":"Número do processo","type":"cnj","required":true,"acceptsMessage":"Só processos do PJe."}],
           "notices":[{"code":"slow","text":"Pode demorar alguns minutos.","tone":"info"}],"available":true,"availability":{"state":"degraded","message":"Lento"}},
          {"id":"tjsp.esaj.g1","version":"1","group":"TJSP","groupLabel":"TJSP — Tribunal de Justiça de São Paulo","segment":"STATE","label":"1º grau · e-SAJ","source":"COURT",
           "court":"TJSP","grade":"G1","systems":["e-SAJ"],
           "fields":[{"name":"numero","label":"Número","type":"cnj","required":true},
                     {"name":"foro","label":"Foro","type":"select","required":true,"options":[{"value":"100","label":"Central"},{"value":"224","label":"Guarulhos"}],"default":"100"}],
           "notices":[{"code":"captcha","text":"O tribunal pode pedir verificação.","tone":"warning"}],"available":false,"availability":{"state":"disabled","message":"Fora do ar."}}
        ]}
        """#
        let c = try decode(SearchCatalog.self, json)
        XCTAssertEqual(c.items.count, 3)
        XCTAssertEqual(c.oabModality?.id, "djen.oab")
        let groups = c.sourceGroups
        XCTAssertEqual(groups.map(\.value), ["NACIONAL", "TJSP"])
        XCTAssertEqual(groups[0].label, "Fontes nacionais — JUS.BR")
        XCTAssertEqual(groups[0].items.map(\.id), ["jusbr.cnj"], "a OAB tem tipo próprio")
        XCTAssertEqual(groups[1].label, "TJSP — Tribunal de Justiça de São Paulo (desativado)")
        XCTAssertTrue(groups[1].isDisabled)
        let tj = groups[1].items[0]
        XCTAssertTrue(tj.isDisabled)
        XCTAssertEqual(tj.initialParameters, ["foro": "100"])
        XCTAssertEqual(tj.fields[1].defaultValue, "100")
        XCTAssertEqual(tj.fields[0].validationMessage(for: ""), "Obrigatório")
        XCTAssertEqual(tj.fields[0].validationMessage(for: "1000123-64.2026.8.26.0101"), "Número CNJ inválido")
        XCTAssertNil(tj.fields[0].validationMessage(for: "1000123-64.2026.8.26.0100"))
        XCTAssertNil(tj.fields[1].validationMessage(for: ""), "select com padrão")
        // Item mínimo, como o catálogo dublado dos testes do backend.
        let minimal = try decode(SearchModality.self, #"{"id":"djen.oab","group":"NACIONAL","label":"OAB","source":"OAB","availability":{"state":"disabled","message":"Desligado"},"fields":[]}"#)
        XCTAssertFalse(minimal.available)
        XCTAssertTrue(minimal.systems.isEmpty)
    }

    func testCnjRulesAndCreateBodies() throws {
        XCTAssertTrue(LawsuitSearchCNJ.isValid("1000123-64.2026.8.26.0100"))
        XCTAssertFalse(LawsuitSearchCNJ.isValid("1000123-46.2026.8.26.0100"))
        XCTAssertFalse(LawsuitSearchCNJ.isValid("123"))
        XCTAssertEqual(LawsuitSearchCNJ.checkDigits(n7: "1000123", year: "2026", j: "8", tr: "26", origin: "0100"), "64")
        XCTAssertEqual(LawsuitSearchCNJ.split("1000123-64.2026.8.26.0100, 1000123-64.2026.8.26.0100;\n5000001-77.2025.8.24.0001\n\n"),
                       ["10001236420268260100", "50000017720258240001"])
        XCTAssertTrue(LawsuitSearchCNJ.isValidOab("123.456 a"))
        XCTAssertEqual(LawsuitSearchCNJ.normalizeOab("12.345-b"), "12345B")
        XCTAssertFalse(LawsuitSearchCNJ.isValidOab("1"))

        func json(_ input: LawsuitSearchCreateInput) throws -> String { String(decoding: try OrvyaJSON.encoder().encode(input), as: UTF8.self) }
        XCTAssertEqual(try json(.cnj(["10001236420268260100"])), #"{"cnjNumbers":["10001236420268260100"],"mode":"CNJ"}"#)
        XCTAssertEqual(try json(.oab(number: "123.456a", uf: "SP", courtIds: [])), #"{"courtIds":[],"mode":"OAB_BATCH","oabNumber":"123456A","oabUf":"SP"}"#)
        XCTAssertEqual(try json(.modality(id: "tjsp.esaj.g1", parameters: ["numero": "1", "foro": "100"])),
                       #"{"modalityId":"tjsp.esaj.g1","mode":"MODALITY","parameters":{"foro":"100","numero":"1"}}"#)
        XCTAssertEqual(LawsuitSearchKind.of(mode: "COURT_SELECTION"), .source)
        XCTAssertEqual(LawsuitSearchKind.of(mode: "OAB_BATCH")?.group, .batch)
    }

    func testCreateSendsIdempotencyKeyAndListQuery() async throws {
        let t = MockTransport()
        t.on("GET", "/auth/csrf") { _ in .init(status: 200, body: #"{"csrfToken":"c1"}"#, headers: ["Set-Cookie": "orvya_csrf=c1; path=/"]) }
        t.on("POST", "/lawsuit-monitors") { req in
            XCTAssertEqual(req.value(forHTTPHeaderField: "Idempotency-Key"), "chave-1")
            return .init(status: 202, body: #"{"items":[{"id":"m1","mode":"CNJ","status":"QUEUED"}],"creditsUsed":0,"credits":null}"#)
        }
        t.on("GET", "/lawsuit-monitors") { req in
            XCTAssertEqual(req.url?.query, "mode=LINKS&q=1000123&limit=25")
            return .init(status: 200, body: #"{"items":[],"nextCursor":null,"total":0}"#)
        }
        t.on("GET", "/lawsuit-monitors/monitoring:pm1") { req in
            XCTAssertEqual(req.url?.query, "limit=60")
            return .init(status: 200, body: #"{"id":"monitoring:pm1","mode":"LINK","status":"LINKED","monitoringStatus":"LINKED","resultCount":0,"result":[]}"#)
        }
        let svc = LawsuitSearchService(client: makeClient(t, store: InMemoryCredentialStore(.init(sessionToken: "s1", csrfToken: nil))))
        let r = try await svc.create(.cnj(["10001236420268260100"]), idempotencyKey: "chave-1")
        XCTAssertEqual(r.items.first?.id, "m1")
        XCTAssertEqual(r.resultsGroup, .individual)
        let page = try await svc.list(group: .links, status: .failed, query: "1000123")
        XCTAssertEqual(page.total, 0)
        let link = try await svc.detail(id: "monitoring:pm1", limit: 60)
        XCTAssertEqual(link.situation.label, "Monitorando")
    }

    func testWelcomeOabNormalizeAndProgress() throws {
        XCTAssertEqual(WelcomeOab.normalize(" 123.456 "), "123456")
        XCTAssertEqual(WelcomeOab.normalize("12345-a"), "12345A")
        XCTAssertEqual(WelcomeOab.normalize("PR 98/765"), nil, "a UF vai no seletor, não no número")
        XCTAssertNil(WelcomeOab.normalize("1"))
        XCTAssertNil(WelcomeOab.normalize("123456789"))
        XCTAssertNil(WelcomeOab.normalize("12AB"))

        struct R: Decodable { let search: WelcomeOabProgress? }
        let running = try decode(R.self, #"{"search":{"id":"m1","status":"RUNNING","pending":true,"found":12,"imported":3,"monitored":3,"monitoringFull":false,"failed":0,"errorMessage":null}}"#).search
        XCTAssertEqual(running?.imported, 3)
        XCTAssertTrue(running?.searching == true)
        let done = try decode(R.self, #"{"search":{"id":"m1","status":"DONE","pending":false,"found":12,"imported":12,"failed":0}}"#).search
        XCTAssertFalse(done?.searching == true)
        XCTAssertNil(try decode(R.self, #"{"search":null}"#).search)
    }

}
