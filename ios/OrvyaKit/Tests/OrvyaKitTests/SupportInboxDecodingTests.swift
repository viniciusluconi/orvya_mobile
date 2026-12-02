import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import OrvyaKit

/// Super Admin › Atendimento e as consultas do Super Admin: respostas no formato de `SupportTimelineService`,
/// `SupportController`, `OverviewService::dashboard`, `TenantsAdminService::listItems`, `UsersAdminService::rows` e
/// `SuperadminUtil::auditItems`.
final class SupportInboxDecodingTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try OrvyaJSON.decoder().decode(T.self, from: Data(json.utf8))
    }

    private static let detail = #"""
    {"id":"c1","channel":"WHATSAPP","title":"Maria Souza","phone":"+55 45 99182-7364","username":null,"email":null,"preview":"Preciso de ajuda","direction":"IN",
     "lastMessageAt":"2026-12-02T13:00:00.000Z","unread":2,"mode":"HUMAN","waiting":true,"assignee":null,"windowOpen":true,"tenants":["Silva Advogados"],"portal":[],
     "rating":null,"closed":false,"hasInbound":true,
     "contact":{"id":"k1","name":"Maria Souza","nameSource":"USER","saved":null,"profileName":"Maria S.","number":"5545991827364","phone":"+55 45 99182-7364","bsuid":null,"username":null,"email":null},
     "user":{"id":"u9","name":"Maria Souza","email":"maria@silva.demo","active":true,"phoneVerified":false,"link":"PHONE_MATCH","tenants":[{"id":"t1","name":"Silva Advogados","status":"ACTIVE","profile":"COORDINATOR","isAdmin":true,"portal":false}]},
     "windowEndsAt":"2026-12-03T13:00:00.000Z","handoffReason":"Nova mensagem","handoffAt":"2026-12-02T13:00:00.000Z","openedAt":"2026-12-02T12:00:00.000Z","closedAt":null,
     "awaitingRating":false,"ratingComment":null,"channelReady":true,"channelReason":null,"replyBlocked":null,
     "capabilities":{"windowHours":24,"templates":true,"buttons":true,"maxText":4096,"media":{"image":{"label":"Imagem","maxMb":5,"accept":".jpg,.jpeg,.png,.webp,image/jpeg,image/png,image/webp"},"audio":{"label":"Áudio","maxMb":16,"accept":".mp3,.m4a,.ogg,.aac,.amr,audio/mpeg,audio/mp4,audio/ogg,audio/aac,audio/amr"},"document":{"label":"Documento","maxMb":100,"accept":".pdf,.docx,application/pdf"}}}}
    """#

    private static func thread(items: String, hasMore: Bool = false, since: String = "2026-12-02T13:00:00.000Z", updates: String? = nil) -> String {
        #"{"conversation":\#(detail),"counts":{"waiting":1,"mine":0,"unread":2,"attention":1},"items":[\#(items)],"hasMore":\#(hasMore),"since":"\#(since)""#
            + (updates.map { #","updates":[\#($0)]"# } ?? "") + "}"
    }

    private static let incoming = #"{"key":"m-a","id":"a","seq":"10","at":"2026-12-02T12:59:00.000Z","type":"text","typeLabel":null,"text":"Oi","media":null,"kind":"in","interactive":null,"unsupported":null,"intent":null}"#
    private static let outgoing = #"{"key":"m-b","id":"b","seq":"11","at":"2026-12-02T13:00:00.000Z","type":"text","typeLabel":null,"text":"Olá, Maria!","media":null,"kind":"out","author":"TEAM","label":"Carla","template":null,"interactive":null,"status":"sent","statusLabel":"Enviada","error":null,"pricing":null}"#
    private static let event = #"{"key":"ev-1","kind":"event","at":"2026-12-02T13:00:00.000Z","seq":"0","action":"support.take","text":"Carla assumiu a conversa"}"#

    func testListRowsCountsAndChannel() throws {
        let list = try decode(SupportConversationList.self, #"""
        {"conversations":[{"id":"c1","channel":"WHATSAPP","title":"+55 45 99182-7364","phone":"+55 45 99182-7364","username":null,"preview":"Oi","direction":"OUT","lastMessageAt":"2026-12-02T13:00:00.000Z","unread":0,"mode":"AI","waiting":false,"assignee":null,"windowOpen":false,"tenants":[],"portal":["Escritório X"],"rating":4,"closed":true,"hasInbound":true},
                          {"id":"c2","title":"Carlos","mode":"HUMAN","assignee":{"id":"me","name":"Carla"},"unread":3}],
         "more":true,"counts":{"waiting":2,"mine":1,"unread":3,"attention":4},"quickReplies":[{"shortcut":"oi","text":"Olá, {nome}! Como posso ajudar?"}],
         "hours":"dias úteis, das 9h às 18h","channel":{"ready":false,"reason":"Conecte o WhatsApp em Atendimento › WhatsApp."},"outreach":{"enabled":true,"active":false}}
        """#)
        XCTAssertEqual(list.conversations.count, 2)
        XCTAssertTrue(list.more)
        XCTAssertEqual(list.counts.attention, 4)
        XCTAssertFalse(list.channel.ready)
        let first = list.conversations[0]
        XCTAssertEqual(first.modeLabel(me: "me"), "Automático")
        XCTAssertNil(first.firstName, "sem nome, nunca o número")
        XCTAssertEqual(first.portal, ["Escritório X"])
        let second = list.conversations[1]
        XCTAssertEqual(second.channel, "WHATSAPP", "campo ausente vira o padrão")
        XCTAssertEqual(second.modeLabel(me: "me"), "Com você")
        XCTAssertEqual(second.modeLabel(me: "outra"), "Equipe: Carla")
        XCTAssertEqual(list.quickReplies[0].filled(firstName: "Maria"), "Olá, Maria! Como posso ajudar?")
        XCTAssertEqual(list.quickReplies[0].filled(firstName: nil), "Olá, ! Como posso ajudar?")
    }

    func testThreadDetailCapabilitiesAndItems() throws {
        let t = try decode(SupportThread.self, Self.thread(items: [Self.incoming, Self.outgoing, Self.event].joined(separator: ",")))
        let d = t.conversation
        XCTAssertEqual(d.id, "c1")
        XCTAssertEqual(d.row.firstName, "Maria")
        XCTAssertTrue(d.canReplyFreely)
        XCTAssertEqual(d.user?.tenants?.first?.name, "Silva Advogados")
        XCTAssertEqual(d.capabilities.mediaType(fileName: "audio-1.m4a", mimeType: "audio/mp4"), "audio")
        XCTAssertEqual(d.capabilities.mediaType(fileName: "foto.JPG", mimeType: nil), "image")
        XCTAssertEqual(d.capabilities.mediaType(fileName: "contrato.pdf", mimeType: "application/pdf"), "document")
        XCTAssertNil(d.capabilities.mediaType(fileName: "video.mov", mimeType: "video/quicktime"), "o canal não aceita vídeo")
        XCTAssertEqual(t.items.map(\.kind), [.incoming, .outgoing, .event])
        XCTAssertEqual(t.items[1].label, "Carla")
        XCTAssertEqual(t.items[1].status, "sent")
        XCTAssertEqual(t.items[2].seq, "0")
        XCTAssertEqual(t.lastSeq, "11", "eventos não contam no cursor")
        XCTAssertEqual(t.firstSeq, "10")
    }

    func testMediaInteractiveAndUnsupported() throws {
        let t = try decode(SupportThread.self, Self.thread(items: #"""
        {"key":"m-c","id":"c","seq":"12","at":"2026-12-02T13:01:00.000Z","type":"audio","typeLabel":"Áudio","text":null,"kind":"in","intent":"Pediu a equipe",
         "media":{"type":"audio","mime":"audio/ogg","name":null,"size":5120,"voice":true,"url":"/superadmin/support/conversations/c1/files/c","error":null},
         "interactive":{"id":"team","title":"Falar com a equipe"},"unsupported":null},
        {"key":"m-d","id":"d","seq":"13","at":"2026-12-02T13:02:00.000Z","type":"unsupported","text":null,"kind":"in","media":null,"interactive":null,
         "unsupported":{"label":"Enquete","text":"O WhatsApp não repassa o conteúdo deste tipo de mensagem ao Atendimento."}},
        {"key":"m-e","id":"e","seq":"14","at":"2026-12-02T13:03:00.000Z","type":"template","text":"Sua fatura vence amanhã","kind":"out","author":"SYSTEM","label":"Resposta automática","template":"fatura_vencendo",
         "interactive":{"type":"template","buttons":[{"title":"Pagar","kind":"url","url":"https://orvya.net/f/1"},{"title":"Já paguei","kind":"reply"}],"media":"document","footer":"Orvya"},
         "media":{"type":"document","name":"fatura.pdf","size":2048,"url":null,"error":"A cópia do arquivo não foi guardada."},"status":"read","statusLabel":"Lida","error":null}
        """#))
        let audio = t.items[0]
        XCTAssertEqual(audio.media?.type, "audio")
        XCTAssertTrue(audio.media?.voice == true)
        XCTAssertEqual(audio.media?.url, "/superadmin/support/conversations/c1/files/c")
        XCTAssertEqual(audio.interactive?.title, "Falar com a equipe")
        XCTAssertEqual(audio.intent, "Pediu a equipe")
        XCTAssertEqual(t.items[1].unsupported?.label, "Enquete")
        let template = t.items[2]
        XCTAssertEqual(template.interactive?.buttons.map(\.title), ["Pagar", "Já paguei"])
        XCTAssertEqual(template.interactive?.buttons.first?.url, "https://orvya.net/f/1")
        XCTAssertEqual(template.interactive?.footer, "Orvya")
        XCTAssertNil(template.media?.url)
        XCTAssertEqual(template.media?.error, "A cópia do arquivo não foi guardada.")
    }

    func testMergeKeepsOlderAppliesUpdatesAndOrders() throws {
        let base = try decode(SupportThread.self, Self.thread(items: [Self.incoming, Self.outgoing].joined(separator: ","), hasMore: true))
        // Atualização: ✓✓ de lida na enviada e uma recebida nova no mesmo instante do evento.
        let read = Self.outgoing.replacingOccurrences(of: #""status":"sent""#, with: #""status":"read""#)
        let newer = #"{"key":"m-f","id":"f","seq":"15","at":"2026-12-02T13:00:00.000Z","type":"text","text":"Obrigada","kind":"in"}"#
        let after = try decode(SupportThread.self, Self.thread(items: [Self.event, newer].joined(separator: ","), since: "2026-12-02T13:00:10.000Z", updates: read))
        let merged = base.merged(with: after, mode: .after)
        XCTAssertEqual(merged.items.map(\.key), ["m-a", "m-f", "m-b", "ev-1"], "mesmo instante: recebida, enviada e evento")
        XCTAssertEqual(merged.items.first { $0.key == "m-b" }?.status, "read")
        XCTAssertTrue(merged.hasMore, "a atualização não apaga as anteriores")
        XCTAssertEqual(merged.since, "2026-12-02T13:00:10.000Z")
        XCTAssertNil(merged.updates)
        XCTAssertEqual(merged.lastSeq, "15")

        // seq em texto (bigint): compara pelo tamanho antes dos dígitos.
        XCTAssertLessThan(SupportThread.compareSeq("9", "10"), 0)
        XCTAssertGreaterThan(SupportThread.compareSeq("100", "99"), 0)

        let older = try decode(SupportThread.self, Self.thread(items: #"{"key":"m-0","id":"0","seq":"9","at":"2026-12-02T12:00:00.000Z","type":"text","text":"Antes","kind":"in"}"#))
        let full = merged.prepending(older)
        XCTAssertEqual(full.items.first?.key, "m-0")
        XCTAssertFalse(full.hasMore)
    }

    func testTemplatesFieldsSharedValuesAndPreview() throws {
        let t = try decode([SupportTemplate].self, #"""
        [{"id":"t1","name":"cupom_desconto","language":"pt_BR","category":"MARKETING","categoryLabel":"Marketing","blocked":null,
          "preview":{"header":"Olá, {{1}}","media":null,"body":"Use o cupom {{2}} até {{3}}.","footer":"Orvya","buttons":[{"type":"COPY_CODE","text":"Copiar código"}]},
          "fields":[{"key":"header.1","component":"header","label":"Nome","hint":"","value":"Maria","variable":"nome"},
                    {"key":"body.2","component":"body","label":"Cupom","hint":"","value":"","variable":"cupom"},
                    {"key":"body.3","component":"body","label":"Validade","hint":"","value":"10/12","variable":null},
                    {"key":"button.0","component":"button","label":"Cupom","hint":"Até 20 caracteres","value":"","variable":"cupom","kind":"copy_code"}]}]
        """#)[0]
        XCTAssertEqual(t.shownFields.map(\.key), ["header.1", "body.2", "body.3"], "o cupom repetido aparece uma vez")
        XCTAssertEqual(t.source(of: t.fields[3]).key, "body.2")
        let values = ["header.1": "Maria", "body.2": "", "body.3": "10/12"]
        XCTAssertEqual(t.filled(t.preview.header, component: "header", values: values), "Olá, Maria")
        XCTAssertEqual(t.filled(t.preview.body, component: "body", values: values), "Use o cupom [Cupom] até 10/12.")
        XCTAssertEqual(t.filled(t.preview.body, component: "body", values: ["body.2": "ORVYA10", "body.3": "10/12"]), "Use o cupom ORVYA10 até 10/12.")
    }

    func testAgendaAndTexts() throws {
        let a = try decode(SupportAgenda.self, #"""
        {"contacts":[{"number":"5545991827364","bsuid":null,"phone":"+55 45 99182-7364","name":"Maria Souza","detail":"Silva Advogados","source":"USER","conversationId":"c1"},
                     {"number":"5545988887777","phone":"+55 45 98888-7777","name":"João","detail":"","source":"SIGNUP","conversationId":null}],
         "more":false,"typed":{"number":"5545999990000","phone":"+55 45 99999-0000"}}
        """#)
        XCTAssertEqual(a.contacts.map(\.id), ["c1", "5545988887777"])
        XCTAssertEqual(a.typed?.phone, "+55 45 99999-0000")

        XCTAssertEqual(SupportText.initials("Maria da Silva"), "MS")
        XCTAssertEqual(SupportText.initials("Carlos"), "C")
        XCTAssertNil(SupportText.initials("+55 45 99182-7364"))
        XCTAssertNil(SupportText.firstName("maria@silva.demo"))
        let now = ISO8601DateFormatter().date(from: "2026-12-02T15:00:00Z")!
        XCTAssertEqual(SupportText.day(now.addingTimeInterval(-3600), now: now), "Hoje")
        XCTAssertEqual(SupportText.day(now.addingTimeInterval(-86_400), now: now), "Ontem")
        XCTAssertEqual(SupportText.day(now.addingTimeInterval(-3 * 86_400), now: now), "Domingo")
        XCTAssertEqual(SupportText.day(now.addingTimeInterval(-10 * 86_400), now: now), "22/11/2026")
        XCTAssertEqual(SupportText.listWhen(now.addingTimeInterval(-3600), now: now), "11:00")
    }

    func testSuperAdminDashboardOfficesUsersAndAudit() throws {
        let full = try decode(SADashboard.self, #"""
        {"kpis":{"activeTenants":12,"activeTenantsPrev":10,"trialTenants":3,"trialExpiring7d":1,"mrr":"1234.50","mrrPrev":null,"overdueValue":"0.00","delinquentPct":8.33,"churn30dPct":0,"receivedMonth":"990.00","receivedPrevMonth":"870.00"},
         "tenantsByStatus":[{"status":"TRIAL","count":3},{"status":"ACTIVE","count":12}],
         "pending":[{"kind":"jobs","label":"Tarefas em segundo plano com falha","count":2,"link":"/superadmin","action":"retryFailedJobs"}],
         "services":[{"key":"api","label":"Aplicativo e API","status":"ok","detail":"Respondendo","link":null}],
         "integrations":[{"key":"asaas","name":"Asaas","status":"error","message":"Chave inválida"}],
         "version":{"app":"2.1.4","release":"2.1.4","gitSha":"abc1234","environment":"production"},"maintenance":{"enabled":false,"message":null},
         "recentAudit":[{"id":"a1","createdAt":"2026-12-02T10:00:00.000Z","actor":{"id":"u1","name":"Vini","email":"v@o.net"},"actorName":"Vini","actorRole":"SUPER_ADMIN","action":"tenant.suspend","actionLabel":"Escritório suspenso","summary":"Vini suspendeu Silva Advogados","entity":"Tenant","entityId":"t1","tenant":{"id":"t1","name":"Silva Advogados"},"tenantName":"Silva Advogados","ip":"1.2.3.4","reason":"Pedido do cliente"}],
         "smtpConfigured":true,"billingMode":"production"}
        """#)
        XCTAssertFalse(full.scoped)
        XCTAssertEqual(full.kpis?.mrr?.value, 1234.5)
        XCTAssertEqual(full.kpis?.delinquentPct?.value, 8.33)
        XCTAssertEqual(full.pending.first?.value, "2")
        XCTAssertEqual(full.integrations.first?.label, "Asaas")
        XCTAssertEqual(full.integrations.first?.detail, "Chave inválida")
        XCTAssertEqual(full.recentAudit.first?.title, "Vini suspendeu Silva Advogados")

        let scoped = try decode(SADashboard.self, #"{"scoped":true,"cards":[{"label":"Escritórios ativos","value":12,"link":"/superadmin/accounts"},{"label":"Pagamentos vencidos","value":"R$ 10,00"}],"version":{"app":"2.1.4"},"maintenance":{"enabled":true,"message":"Atualizando"}}"#)
        XCTAssertTrue(scoped.scoped)
        XCTAssertEqual(scoped.cards.map(\.value), ["12", "R$ 10,00"])
        XCTAssertNil(scoped.kpis)
        XCTAssertEqual(scoped.maintenance?.enabled, true)

        let offices = try decode(NumberedPage<SAOffice>.self, #"""
        {"data":[{"id":"t1","name":"Silva Advogados","slug":"silva","document":"12.345.678/0001-90","owner":{"id":"u1","name":"Carla","email":"carla@silva.demo"},"plan":{"code":"PRO","name":"Profissional","cycle":"MONTHLY","isComplimentary":false},"status":"ACTIVE","suspendedReason":null,"subscriptionStatus":"ACTIVE","trialEndsAt":null,"currentPeriodEnd":"2026-12-30T03:00:00.000Z","usage":{"users":4,"maxUsers":5,"storageUsedBytes":"1048576"},"mrr":"199.00","deletedAt":null,"purgeScheduledAt":null,"createdAt":"2026-01-10T12:00:00.000Z"}],"page":1,"pageSize":30,"total":31}
        """#)
        XCTAssertTrue(offices.hasMore)
        XCTAssertEqual(offices.data[0].statusLabel, "Ativo")
        XCTAssertEqual(offices.data[0].usage?.storageUsedBytes?.value, 1_048_576)
        XCTAssertEqual(offices.data[0].mrr?.value, 199)

        let users = try decode(NumberedPage<SAUser>.self, #"""
        {"data":[{"id":"u1","name":"Carla","email":"carla@silva.demo","platformRole":"SUPPORT","isActive":true,"lockedUntil":"2026-12-02T20:00:00.000Z","lastLoginAt":null,"createdAt":"2026-01-10T12:00:00.000Z","tenants":[{"id":"t1","name":"Silva Advogados","status":"ACTIVE"}]}],"page":1,"pageSize":30,"total":1}
        """#)
        XCTAssertEqual(users.data[0].roleLabel, "Suporte")
        XCTAssertEqual(users.data[0].statusLabel, "Bloqueado")
        XCTAssertFalse(users.hasMore)
    }
}
