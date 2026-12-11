import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import OrvyaKit

/// Formatos do Captain (`OfficeAccountService::status`, `OfficeChat::config/messageView`, `OfficeTasks::triageList` e
/// `storedPublication`) e a leitura dos eventos SSE do chat.
final class CaptainTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try OrvyaJSON.decoder().decode(T.self, from: Data(json.utf8))
    }

    // MARK: Situação e configuração

    func testStatusAvailableAndUnavailable() throws {
        let s = try decode(CaptainStatus.self, #"{"available":true,"ready":true,"canUse":true,"features":{"editor":true,"publications":true,"matters":false,"copilot":true,"knowledge":true,"research":false,"triage":true},"reason":null}"#)
        XCTAssertTrue(s.canChat)
        XCTAssertTrue(s.canAnalyzePublications)
        XCTAssertFalse(s.canSummarizeMatters)
        XCTAssertFalse(s.features.research)
        let off = try decode(CaptainStatus.self, #"{"available":false}"#)
        XCTAssertFalse(off.isVisible)
        XCTAssertFalse(off.canChat)
        let admins = try decode(CaptainStatus.self, #"{"available":true,"ready":true,"canUse":false,"features":{},"reason":"Só os administradores do escritório usam o Captain."}"#)
        XCTAssertFalse(admins.isVisible)
        XCTAssertEqual(admins.reason, "Só os administradores do escritório usam o Captain.")
        XCTAssertNil(admins.credits)
    }

    /// 2.6.0: os créditos do mês na situação; sem créditos, o Captain continua visível (com o aviso), mas não conversa.
    func testStatusCredits() throws {
        let low = try decode(CaptainStatus.self, #"{"available":true,"ready":true,"canUse":true,"features":{"copilot":true},"reason":null,"credits":{"total":100,"used":84.56,"left":15.44,"low":true,"blocked":false}}"#)
        let credits = try XCTUnwrap(low.credits)
        XCTAssertTrue(credits.low)
        XCTAssertFalse(credits.blocked)
        XCTAssertEqual(CaptainCredits.format(credits.left), "15,4")
        XCTAssertEqual(CaptainCredits.format(credits.used), "84,5")
        XCTAssertTrue(low.isVisible)
        XCTAssertTrue(low.canChat)
        let blocked = try decode(CaptainStatus.self, #"{"available":true,"ready":true,"canUse":false,"features":{"copilot":true},"reason":"Os créditos do Captain deste mês acabaram. Eles voltam no dia 1º do próximo mês.","credits":{"total":100,"used":100,"left":0,"low":true,"blocked":true}}"#)
        XCTAssertTrue(blocked.isVisible)
        XCTAssertFalse(blocked.canChat)
        XCTAssertEqual(blocked.credits?.blocked, true)
    }

    func testCreditsFormat() {
        XCTAssertEqual(CaptainCredits.format(12), "12")
        XCTAssertEqual(CaptainCredits.format(3.5), "3,5")
        XCTAssertEqual(CaptainCredits.format(2.3), "2,3")
        XCTAssertEqual(CaptainCredits.format(0.99), "0,9")
        XCTAssertEqual(CaptainCredits.format(1500), "1.500")
        XCTAssertEqual(CaptainCredits.label(1), "1 crédito")
        XCTAssertEqual(CaptainCredits.label(1.5), "1,5 créditos")
        XCTAssertEqual(CaptainCredits.label(0), "0 créditos")
    }

    func testChatConfig() throws {
        let c = try decode(CaptainChatConfig.self, #"""
        {"status":{"available":true,"ready":true,"canUse":true,"features":{"copilot":true}},
         "skills":[{"id":"resumo","label":"Resumir processo","group":"Processos e agenda","description":"Situação atual.","mention":"matter","placeholder":"Cite o processo com @"},
                   {"id":"email","label":"Escrever e-mail","group":"Redação","description":"E-mail profissional.","mention":null,"placeholder":"Para quem e sobre o quê?"}],
         "mentionTypes":["matter","contact","activity","document"]}
        """#)
        XCTAssertEqual(c.skills.map(\.id), ["resumo", "email"])
        XCTAssertEqual(c.skills.first?.mention, "matter")
        XCTAssertNil(c.skills.last?.mention)
        XCTAssertFalse(c.mentionTypes.contains("publication"))
    }

    // MARK: Conversa

    func testChatDetailWithPartsApprovalsAndProposals() throws {
        let d = try decode(CaptainChatDetail.self, #"""
        {"chat":{"id":"c1","title":"Prazos da semana","pinned":true,"lastMessageAt":"2026-12-10T12:00:00+00:00","createdAt":"2026-12-10T11:59:00+00:00"},
         "messages":[
          {"id":"m1","role":"USER","content":"Crie o prazo","parts":[{"type":"attachment","name":"inicial.pdf","mime":"application/pdf"}],
           "mentions":[{"type":"matter","id":"mx","label":"Ana x Banco"}],"skill":null,"proposals":[],"status":null,"error":null,"createdAt":"2026-12-10T11:59:00+00:00"},
          {"id":"m2","role":"ASSISTANT","content":"Preparei o prazo.","parts":[
             {"type":"tool","name":"buscar_processos","label":"Buscando processos","summary":"1 resultado"},
             {"type":"tool","name":"criar_atividade","label":"Criando a atividade","summary":"Aguardando a sua confirmação",
              "approval":{"state":"requested","title":"Criar prazo","item":"Réplica","changes":[{"label":"Data","before":null,"after":"23/03/2026"},{"label":"Situação","before":"Aberta","after":"Concluída"}],
                          "runId":"r1","callId":"call_1"}},
             {"type":"text","text":"Preparei o prazo."}],
           "mentions":[],"skill":"prazo",
           "proposals":[{"type":"DEADLINE","title":"Réplica","titleItemId":"ti1","date":"2026-03-23","time":null,"matterId":"mx","matterTitle":"Ana x Banco","description":"Conferir"},
                        {"type":"DOCUMENT","title":"Notificação","content":"Prezado...","matterId":null,"matterTitle":null,"contactId":"ct","contactName":"Ana"}],
           "status":"OK","error":null,"createdAt":"2026-12-10T12:00:00+00:00"}]}
        """#)
        XCTAssertTrue(d.chat.pinned)
        XCTAssertEqual(d.messages.count, 2)
        let user = d.messages[0]
        XCTAssertTrue(user.isUser)
        XCTAssertEqual(user.parts.first?.type, "attachment")
        XCTAssertEqual(user.mentions.first?.key, "matter:mx")
        let answer = d.messages[1]
        XCTAssertEqual(answer.parts.count, 3)
        XCTAssertEqual(answer.parts[0].summary, "1 resultado")
        let approval = try XCTUnwrap(answer.parts[1].approval)
        XCTAssertTrue(approval.isPending)
        XCTAssertFalse(approval.danger)
        XCTAssertEqual(approval.changes.count, 2)
        XCTAssertNil(approval.changes[0].before)
        XCTAssertEqual(approval.changes[1].before, "Aberta")
        XCTAssertEqual(answer.pendingApprovals.count, 1)
        XCTAssertEqual(answer.proposals.count, 2)
        XCTAssertEqual(answer.proposals[0].date?.iso, "2026-03-23")
        XCTAssertFalse(answer.proposals[0].isDocument)
        XCTAssertTrue(answer.proposals[1].isDocument)
        XCTAssertEqual(answer.proposals[1].content, "Prezado...")
    }

    func testApprovalDoneWithResultLink() throws {
        let a = try decode(CaptainApproval.self, #"{"state":"done","title":"Excluir tarefa","item":"Ligar","danger":true,"warning":"Vai para a lixeira.","changes":[],"result":{"href":"?activity=a1"}}"#)
        XCTAssertFalse(a.isPending)
        XCTAssertTrue(a.danger)
        XCTAssertEqual(a.resultHref, "?activity=a1")
        XCTAssertEqual(a.stateLabel, "Feito")
    }

    func testChatInputEncodesOnlyWhatIsSet() throws {
        let input = CaptainChatInput(chatId: nil, content: "Oi", mentions: [CaptainMention(type: "publication", id: "p1", label: "Publicação")], skill: "explicar")
        let json = String(decoding: try OrvyaJSON.encoder().encode(input), as: UTF8.self)
        XCTAssertEqual(json, #"{"content":"Oi","mentions":[{"id":"p1","type":"publication"}],"skill":"explicar"}"#)
        let redo = String(decoding: try OrvyaJSON.encoder().encode(CaptainChatInput(chatId: "c1", content: nil, regenerate: true)), as: UTF8.self)
        XCTAssertEqual(redo, #"{"chatId":"c1","regenerate":true}"#)
        // Análise profunda (2.6.0): só vai quando ligada.
        let deep = String(decoding: try OrvyaJSON.encoder().encode(CaptainChatInput(chatId: "c1", content: "Analise", deep: true)), as: UTF8.self)
        XCTAssertEqual(deep, #"{"chatId":"c1","content":"Analise","deep":true}"#)
    }

    // MARK: Triagem

    func testTriageListAndStored() throws {
        let list = try decode(CaptainTriageListResponse.self, #"""
        {"items":{"p1":{"urgency":"ALTA","actLabel":"Intimação","actDescription":"Intimação para réplica","summary":"Réplica em 15 dias.","deadline":{"title":"Réplica","dueDate":"2026-03-23"},"automatic":true},
                  "p2":{"urgency":"BAIXA","actLabel":"Despacho","actDescription":"","summary":"Mero expediente.","deadline":null,"automatic":false}}}
        """#)
        XCTAssertEqual(list.items["p1"]?.urgencyValue, .high)
        XCTAssertEqual(list.items["p1"]?.deadline?.dueDate?.iso, "2026-03-23")
        XCTAssertEqual(list.items["p2"]?.urgencyValue.label, "Baixa")
        XCTAssertTrue(try decode(CaptainTriageListResponse.self, #"{"items":{}}"#).items.isEmpty)
        XCTAssertTrue(try decode(CaptainTriageListResponse.self, #"{"items":[]}"#).items.isEmpty)

        let stored = try decode(CaptainTriageResponse.self, #"""
        {"triage":{"result":{"summary":"Intimação para réplica.","act":"INTIMACAO","actLabel":"Intimação","actDescription":"Intimação para réplica","action":"Apresentar réplica.",
          "deadline":{"days":15,"business":true,"purpose":"Réplica à contestação","basis":"prazo de 15 dias"},"hearing":null,"urgency":"MEDIA","attention":["Conferir documentos"],"confidence":"ALTA",
          "suggestions":[{"type":"DEADLINE","title":"Réplica à contestação","dueDate":"2026-03-23","reason":"Sugerido pelo Captain.","source":"AI"},
                         {"type":"HEARING","title":"Audiência","startAt":"2026-04-10T17:00:00.000Z","reason":"Sugerido.","source":"AI"},
                         {"type":"TASK","title":"Avisar o cliente","dueDate":null,"reason":"Sugerido.","source":"AI"}]},
          "notes":[],"model":"claude","automatic":true,"at":"2026-12-10T23:00:00.000000Z"}}
        """#)
        let t = try XCTUnwrap(stored.triage)
        XCTAssertTrue(t.automatic)
        XCTAssertEqual(t.result.deadline?.days, 15)
        XCTAssertEqual(t.result.suggestions.map(\.type), ["DEADLINE", "HEARING", "TASK"])
        XCTAssertEqual(t.result.suggestions[0].dueDate?.iso, "2026-03-23")
        XCTAssertNotNil(t.result.suggestions[1].startAt)
        XCTAssertNil(t.result.suggestions[2].dueDate)
        XCTAssertNil(try decode(CaptainTriageResponse.self, #"{"triage":null}"#).triage)
    }

    func testMatterSummary() throws {
        let s = try decode(CaptainMatterSummary.self, #"{"result":{"summary":"Ação de cobrança.","current":"Aguarda sentença","timeline":[{"date":"2026-01-10","event":"Distribuição"},{"date":null,"event":"Citação"}],"nextSteps":["Réplica"],"attention":[]},"notes":["Só os 200 andamentos mais recentes."],"model":"x"}"#)
        XCTAssertEqual(s.result.timeline.count, 2)
        XCTAssertEqual(s.result.timeline[0].date?.iso, "2026-01-10")
        XCTAssertNil(s.result.timeline[1].date)
        XCTAssertEqual(s.notes.count, 1)
    }

    func testTriageListRequestJoinsIds() async throws {
        let t = MockTransport()
        t.on("GET", "/captain/publications/triage") { _ in .init(status: 200, body: #"{"items":{"a":{"urgency":"ALTA","actLabel":"","actDescription":"","summary":"S","deadline":null,"automatic":true}}}"#) }
        let items = try await CaptainService(client: makeClient(t)).triageList(ids: ["a", "b", "a"])
        XCTAssertEqual(items.keys.sorted(), ["a"])
        let url = try XCTUnwrap(t.sent.last?.url)
        XCTAssertEqual(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first?.value, "a,b")
    }

    // MARK: Eventos SSE

    func testSSEParserJoinsDataAndIgnoresComments() {
        var p = SSEParser()
        XCTAssertNil(p.feed(": ping"))
        XCTAssertNil(p.feed("event: text"))
        XCTAssertNil(p.feed("data: {\"text\":"))
        XCTAssertNil(p.feed("data: \"Olá\"}\r"))
        XCTAssertEqual(p.feed(""), ServerSentEvent(event: "text", data: "{\"text\":\n\"Olá\"}"))
        XCTAssertNil(p.feed(""))
        XCTAssertNil(p.feed("data:sem espaço"))
        XCTAssertEqual(p.finish(), ServerSentEvent(event: "message", data: "sem espaço"))
    }

    func testLineSplitterKeepsUTF8AcrossChunks() {
        var s = LineSplitter()
        let bytes = Array("event: text\r\ndata: {\"text\":\"ação\"}\n\nresto".utf8)
        var lines: [String] = []
        // Um byte por vez: o "ç" e o "ã" chegam partidos.
        for b in bytes { if let l = s.append(b) { lines.append(l) } }
        XCTAssertEqual(lines, ["event: text", "data: {\"text\":\"ação\"}", ""])
        XCTAssertEqual(s.finish(), "resto")
        XCTAssertNil(s.finish())
    }

    func testStreamEventsFromBody() async throws {
        let body = """
        event: start
        data: {"chat":{"id":"c1","title":"Nova conversa","pinned":false,"lastMessageAt":null,"createdAt":null},"message":{"id":"u1","role":"USER","content":"Oi","parts":[],"mentions":[],"skill":null,"proposals":[],"status":null,"error":null,"createdAt":null}}

        event: tool
        data: {"index":0,"name":"listar_prazos","label":"Consultando prazos e audiências"}

        event: tool_done
        data: {"index":0,"summary":"3 resultados"}

        event: futuro
        data: {"x":1}

        event: text
        data: {"text":"Você tem "}

        event: text
        data: {"text":"3 prazos."}

        event: proposal
        data: {"proposal":{"type":"TASK","title":"Ligar","date":null}}

        event: done
        data: {"message":{"id":"a1","role":"ASSISTANT","content":"Você tem 3 prazos.","parts":[],"mentions":[],"skill":null,"proposals":[],"status":"OK","error":null,"createdAt":null},"chat":null}

        event: chat
        data: {"chat":{"id":"c1","title":"Prazos da semana","pinned":false,"lastMessageAt":null,"createdAt":null}}

        """
        let t = MockTransport()
        t.on("GET", "/auth/csrf") { _ in .init(status: 200, body: #"{"csrfToken":"tok"}"#) }
        t.on("POST", "/captain/chat/messages") { _ in .init(status: 200, body: body, headers: ["Content-Type": "text/event-stream"]) }
        var names: [String] = []
        var text = ""
        for try await ev in CaptainService(client: makeClient(t)).send(CaptainChatInput(chatId: nil, content: "Oi")) {
            switch ev {
            case .start: names.append("start")
            case .tool: names.append("tool")
            case let .toolDone(_, summary): names.append("tool_done:\(summary ?? "")")
            case let .text(chunk): text += chunk; names.append("text")
            case .proposal: names.append("proposal")
            case let .done(message, _): names.append("done:\(message.status ?? "")")
            case .approval: names.append("approval")
            case .failed: names.append("error")
            case let .chat(chat): names.append("chat:\(chat.title)")
            }
        }
        XCTAssertEqual(names, ["start", "tool", "tool_done:3 resultados", "text", "text", "proposal", "done:OK", "chat:Prazos da semana"])
        XCTAssertEqual(text, "Você tem 3 prazos.")
        let post = try XCTUnwrap(t.sent.last { $0.httpMethod == "POST" })
        XCTAssertEqual(post.value(forHTTPHeaderField: "X-CSRF-Token"), "tok")
    }

    func testStreamErrorBeforeStartIsAPIError() async {
        let t = MockTransport()
        t.on("GET", "/auth/csrf") { _ in .init(status: 200, body: #"{"csrfToken":"tok"}"#) }
        t.on("POST", "/captain/chat/messages") { _ in
            .init(status: 402, body: #"{"error":{"code":"PLAN_LIMIT_REACHED","message":"O escritório chegou ao teto de 100 respostas do Captain neste mês."}}"#)
        }
        do {
            for try await _ in CaptainService(client: makeClient(t)).send(CaptainChatInput(chatId: nil, content: "Oi")) {}
            XCTFail("deveria falhar")
        } catch let e as APIError {
            XCTAssertEqual(e.code, "PLAN_LIMIT_REACHED")
            XCTAssertEqual(e.userMessage, "O escritório chegou ao teto de 100 respostas do Captain neste mês.")
        } catch {
            XCTFail("erro inesperado: \(error)")
        }
    }

    func testStreamFailedEvent() throws {
        let ev = try CaptainStreamEvent(ServerSentEvent(event: "error", data: #"{"message":"Falhou.","code":"CAPTAIN_UNAVAILABLE","assistant":null}"#))
        guard case let .failed(message, code, assistant)? = ev else { return XCTFail("esperava erro") }
        XCTAssertEqual(message, "Falhou.")
        XCTAssertEqual(code, "CAPTAIN_UNAVAILABLE")
        XCTAssertNil(assistant)
        XCTAssertNil(try CaptainStreamEvent(ServerSentEvent(event: "desconhecido", data: "{}")))
    }
}
