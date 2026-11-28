import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import OrvyaKit

/// Respostas reais do backend (formatos de `MeService`, `OfficeService`, `MembersService`, `TeamsService`,
/// `HolidaysService`, `SubscriptionService::current/invoiceView`, `SiteChatService::app*`, `SearchService`,
/// `OdsignConnectionService` e `TenantAsaasService`).
final class AccountDecodingTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try OrvyaJSON.decoder().decode(T.self, from: Data(json.utf8))
    }

    // MARK: Meu perfil

    func testProfilePreferencesPrivacyAndWhatsApp() throws {
        let p = try decode(MyProfile.self, #"{"id":"u1","name":"Carla Mendes","nickname":null,"email":"coordenador@silva.demo","hasPhoto":false}"#)
        XCTAssertEqual(p.name, "Carla Mendes")
        XCTAssertNil(p.nickname)

        let prefs = try decode(AccountPreferences.self, #"""
        {"userId":"u1","timezone":"America/Sao_Paulo","icalToken":"abc","notificationPrefs":{"dailyDigest":"BUSINESS_DAYS","dailyReport":"BUSINESS_DAYS","email":{"tasks":true,"deadlines":true,"hearings":true,"events":true,"publications":true,"movements":false,"financial":true,"comments":true},"inApp":{"tasks":true,"deadlines":true,"hearings":true,"events":true,"publications":true,"movements":true,"financial":true,"comments":true}},"widgetsConfig":{"showActivitiesWidget":true},"createdAt":"2026-11-01T10:00:00.000Z","updatedAt":"2026-11-28T10:00:00.000Z"}
        """#)
        XCTAssertEqual(prefs.timezone, "America/Sao_Paulo")
        XCTAssertEqual(prefs.notificationPrefs?["email"]?["movements"]?.boolValue, false)

        let impersonated = try decode(AccountPreferences.self, #"{"userId":"u1","timezone":"America/Manaus","notificationPrefs":{},"widgetsConfig":{}}"#)
        XCTAssertNil(impersonated.icalToken)

        let privacy = try decode(PrivacySettings.self, #"{"adMeasurementOptOut":true,"since":"2026-11-20T12:00:00.000Z"}"#)
        XCTAssertTrue(privacy.adMeasurementOptOut)
        XCTAssertNotNil(privacy.since)
        XCTAssertNil(try decode(PrivacySettings.self, #"{"adMeasurementOptOut":false,"since":null}"#).since)

        let wa = try decode(WhatsAppConsent.self, #"""
        {"available":true,"phone":"+55 45 99182-7364","hasPhone":true,"account":null,"marketing":false,"texts":{"account":{"label":"Avisos da conta","text":"Boas-vindas, faturas e acesso."},"marketing":{"label":"Novidades e ofertas","text":"Dicas e promoções."}}}
        """#)
        XCTAssertNil(wa.account)
        XCTAssertEqual(wa.marketing, false)
        XCTAssertEqual(wa.accountText?.label, "Avisos da conta")

        let settings = try decode(PublicSettings.self, #"""
        {"signupEnabled":true,"googleLoginEnabled":false,"offer":{"trialDays":7},"support":{"videos":[{"title":"Primeiros passos","url":"https://youtu.be/x","thumbnail":null},{"title":"Sem link","url":""}]}}
        """#)
        XCTAssertEqual(settings.videos.map(\.title), ["Primeiros passos"])
        XCTAssertEqual(try decode(PublicSettings.self, #"{"signupEnabled":true,"googleLoginEnabled":true,"support":{}}"#).videos.count, 0)
    }

    func testNotificationPreferencesReadAndWriteLikeTheWeb() throws {
        let defaults = try decode(JSONValue.self, #"""
        {"dailyDigest":"BUSINESS_DAYS","email":{"tasks":true,"deadlines":true,"hearings":true,"events":true,"publications":true,"movements":false},"inApp":{"tasks":true,"publications":true,"movements":true}}
        """#)
        var prefs = NotificationPreferences(defaults)
        let rows = NotificationPreferences.rows(odsign: false)
        XCTAssertFalse(rows.contains { $0.id == "odsign" })
        XCTAssertTrue(NotificationPreferences.rows(odsign: true).contains { $0.id == "odsign" })
        let row = { (id: String) in rows.first { $0.id == id }! }

        // Andamentos e tarefas atrasadas só vão por e-mail com opção explícita.
        XCTAssertEqual(prefs.value(of: row("movements")), "ALERTS_ONLY")
        XCTAssertEqual(prefs.value(of: row("overdueTasks")), "ALERTS_ONLY")
        XCTAssertEqual(prefs.value(of: row("events")), "EMAIL_AND_ALERTS")
        XCTAssertEqual(prefs.value(of: row("dailyReport")), "BUSINESS_DAYS")
        XCTAssertEqual(prefs.value(of: row("financial")), "ON")
        XCTAssertEqual(row("publications").options.count, 3)
        XCTAssertNil(row("dailyDigest").pushKeys)

        prefs.set("NONE", for: row("publications"))
        XCTAssertEqual(prefs.value(of: row("publications")), "NONE")
        XCTAssertTrue(prefs.pushDisabled(row("publications")))
        XCTAssertFalse(prefs.pushOn(row("publications")))
        // O resto do objeto `email` continua lá (mescla profunda).
        XCTAssertEqual(prefs.raw["email"]?["tasks"]?.boolValue, true)

        XCTAssertTrue(prefs.pushOn(row("events")))
        prefs.setPush(false, for: row("events"))
        XCTAssertFalse(prefs.pushOn(row("events")))
        XCTAssertEqual(prefs.raw["push"]?["hearings"]?.boolValue, false)

        prefs.set("OFF", for: row("comments"))
        XCTAssertEqual(prefs.raw["inApp"]?["comments"]?.boolValue, false)
        prefs.set("EVERY_DAY", for: row("dailyDigest"))
        XCTAssertEqual(prefs.raw["dailyDigest"]?.stringValue, "EVERY_DAY")

        prefs.setMovementsScope(involved: true)
        prefs.setMovementsScope(allPublic: true)
        XCTAssertTrue(prefs.movementsInvolved)
        XCTAssertTrue(prefs.movementsAllPublic)
    }

    func testProfileRules() {
        XCTAssertEqual(try ProfileRules.validateMobile("(45) 99999-1234").get(), "45999991234")
        XCTAssertEqual(try ProfileRules.validateMobile("+55 45 99999-1234").get(), "45999991234")
        XCTAssertNotNil(try? ProfileRules.validateMobile("045999991234").get())
        if case let .failure(e) = ProfileRules.validateMobile("(45) 3333-1234") { XCTAssertTrue(e.message.contains("celular válido")) } else { XCTFail() }
        if case let .failure(e) = ProfileRules.validateMobile("  ") { XCTAssertEqual(e.message, "Informe seu celular.") } else { XCTFail() }
        XCTAssertEqual(ProfileRules.passwordErrors(current: "", new: "123", confirm: "12").keys.sorted(), ["confirm", "currentPassword", "newPassword"])
        XCTAssertTrue(ProfileRules.passwordErrors(current: "a", new: "123456", confirm: "123456").isEmpty)
        XCTAssertEqual(ProfileRules.profileErrors(name: "A", nickname: "").keys.sorted(), ["name"])
        XCTAssertEqual(ProfileRules.describeUserAgent("Mozilla/5.0 (Windows NT 10.0) AppleWebKit Chrome/120 Safari/537"), "Chrome em Windows")
        XCTAssertEqual(ProfileRules.describeUserAgent("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0) Version/18 Mobile Safari/604"), "Safari em iOS")
        XCTAssertEqual(ProfileRules.describeUserAgent("Orvya-iOS/1.0(1) (iPhone; iOS 18)"), "App do Orvya no iPhone")
        XCTAssertEqual(ProfileRules.describeUserAgent(nil), "Navegador desconhecido")
        XCTAssertEqual(TimeZoneOptions.options(including: "Europe/Lisbon").last?.value, "Europe/Lisbon")
        XCTAssertEqual(TimeZoneOptions.options(including: "America/Manaus").count, TimeZoneOptions.all.count)
    }

    // MARK: Escritório

    func testOfficeUsageMembersTeamsSessions() throws {
        let o = try decode(OfficeData.self, #"""
        {"id":"t1","name":"Silva & Associados","document":"11222333000181","oabNumber":null,"ccm":null,"email":"contato@silva.demo","phone":null,"website":null,"address":{"type":"BUSINESS","zipCode":"85800-000","street":"Rua Paraná","number":"100","district":"Centro","complement":null,"city":"Cascavel","state":"PR","country":"Brasil"},"practiceAreas":["Cível","Trabalhista"],"deadlineRecessSuspension":true,"timezone":"America/Sao_Paulo","status":"ACTIVE","createdAt":"2026-10-26T12:00:00.000Z","hasLogo":false}
        """#)
        XCTAssertEqual(o.address?.summary, "Rua Paraná, 100 · Centro · Cascavel/PR · CEP 85800-000")
        XCTAssertEqual(OfficeUpdate(o).practiceAreas, ["Cível", "Trabalhista"])
        let bare = try decode(OfficeData.self, #"{"id":"t2","name":"Oliveira","document":null,"oabNumber":null,"ccm":null,"email":null,"phone":null,"website":null,"address":null,"practiceAreas":null}"#)
        XCTAssertNil(bare.hasLogo)
        XCTAssertNil(OfficeUpdate(bare).address)
        XCTAssertEqual(OfficeUpdate.areas(from: " Cível , ,Família"), ["Cível", "Família"])

        let usage = try decode(OfficeUsage.self, #"""
        {"limits":{"planCode":"INTERNO","planName":"Interno","features":{"financial":true},"maxUsers":30,"monitoredLawsuits":3000,"publicationNames":15},"usage":{"users":5,"monitoredLawsuits":12,"suspendedMonitorings":0,"publicationNames":2},"seats":{"max":30,"used":5,"available":25}}
        """#)
        XCTAssertTrue(usage.seats.hasAvailable)
        XCTAssertEqual(usage.limits.planName, "Interno")

        let members = try decode([OfficeMember].self, #"""
        [{"id":"m1","userId":"u1","name":"Carla Mendes","email":"coordenador@silva.demo","profile":"COORDINATOR","isAdmin":true,"canAccessFinancial":true,"canAccessHonoraries":true,"status":"ACTIVE","isCustomerPortal":false,"contactId":null,"inviteExpiresAt":null,"inviteCancelled":false,"lastLoginAt":"2026-11-28T10:00:00.000Z","createdAt":"2026-10-26T12:00:00.000Z","isMe":true},
         {"id":"m2","userId":"u9","name":"Nova Pessoa","email":"nova@exemplo.com.br","profile":"COLLABORATOR","isAdmin":false,"canAccessFinancial":false,"canAccessHonoraries":true,"status":"INVITED","isCustomerPortal":false,"contactId":null,"inviteExpiresAt":"2026-01-01T00:00:00.000Z","inviteCancelled":false,"lastLoginAt":null,"createdAt":"2026-11-28T10:00:00.000Z","isMe":false},
         {"id":"m3","userId":"u10","name":"Ex","email":"ex@exemplo.com.br","profile":"SUPERVISED_LAWYER","isAdmin":false,"canAccessFinancial":false,"canAccessHonoraries":false,"status":"INACTIVE","inviteExpiresAt":null,"inviteCancelled":true,"lastLoginAt":null,"createdAt":"2026-11-28T10:00:00.000Z","isMe":false}]
        """#)
        XCTAssertEqual(members[0].accessProfile, .coordinator)
        XCTAssertEqual(members[0].extraAccess, "Admin · Financeiro · Honorários")
        XCTAssertFalse(members[0].canDelete)
        XCTAssertFalse(members[0].canDeactivate)
        XCTAssertTrue(members[1].canResend)
        XCTAssertTrue(members[1].inviteExpired())
        XCTAssertEqual(members[1].extraAccess, "Honorários")
        XCTAssertTrue(members[2].canResend)
        XCTAssertFalse(members[2].canReactivate, "convite cancelado só volta com novo convite")

        let portal = try decode([OfficeMember].self, #"[{"id":"p1","userId":"u20","name":"Cliente","email":"cliente@silva.demo","profile":"COLLABORATOR","isAdmin":false,"canAccessFinancial":false,"canAccessHonoraries":false,"status":"ACTIVE","isCustomerPortal":true,"contactId":"c1","inviteExpiresAt":null,"inviteCancelled":false,"lastLoginAt":null,"createdAt":"2026-11-01T00:00:00.000Z","isMe":false,"contactName":"Maria Cliente"}]"#)
        XCTAssertEqual(portal[0].displayName, "Maria Cliente")

        let teams = try decode([OfficeTeam].self, #"[{"id":"tm1","name":"Equipe Trabalhista","createdAt":"2026-11-01T00:00:00.000Z","members":[{"userId":"u1","name":"Carla Mendes"}]}]"#)
        XCTAssertEqual(teams[0].members.first?.name, "Carla Mendes")

        let sessions = try decode([OfficeSession].self, #"[{"id":"0123456789abcdef","userId":"u1","userName":"Carla Mendes","email":"coordenador@silva.demo","ip":"10.0.0.1","userAgent":"Orvya-iOS/1.0","createdAt":"2026-11-28T10:00:00.000Z","lastSeenAt":"2026-11-28T11:00:00.000Z","current":true}]"#)
        XCTAssertTrue(sessions[0].current)

        let auth = try decode([SessionInfo].self, #"[{"id":"0123456789abcdef","ip":null,"userAgent":null,"createdAt":"2026-11-28T10:00:00.000Z","lastSeenAt":"2026-11-28T11:00:00.000Z","current":false}]"#)
        XCTAssertFalse(auth[0].current)
    }

    func testTitleItemsHolidaysAndAi() throws {
        let items = try decode([OfficeTitleItem].self, #"[{"id":"ti1","tenantId":"t1","type":"EVENT","name":"Reunião com cliente","defaultDescription":null,"createdAt":"2026-11-01T00:00:00.000Z","updatedAt":"2026-11-01T00:00:00.000Z"}]"#)
        XCTAssertEqual(items[0].name, "Reunião com cliente")

        let holidays = try decode([OfficeHoliday].self, #"""
        [{"id":"nat-2026-01-01","date":"2026-01-01","name":"Confraternização Universal","scope":"NACIONAL","uf":null,"city":null,"isNational":true},
         {"id":"h1","date":"2026-03-14","name":"Aniversário da cidade","scope":"MUNICIPAL","uf":"PR","city":"Cascavel","isNational":false}]
        """#)
        XCTAssertTrue(holidays[0].national)
        XCTAssertEqual(holidays[0].scopeLabel, "Nacional")
        XCTAssertEqual(holidays[1].place, "Cascavel/PR")
        XCTAssertEqual(holidays[1].date.iso, "2026-03-14")

        let ai = try decode(OfficeAiSettings.self, #"{"offered":true,"providers":["Anthropic","OpenAI"]}"#)
        XCTAssertEqual(ai.providerText, "os provedores de IA contratados pelo Orvya (Anthropic e OpenAI)")

        let credits = try decode(OfficeAiCredits.self, #"""
        {"active":true,"balance":42,"buckets":[{"id":"b1","source":"PLAN","sourceLabel":"Franquia do plano","amount":50,"remaining":42,"expiresAt":"2026-12-01T03:00:00.000Z","note":null}],"monthly":50,"planName":"Profissional","renewsAt":"2026-12-01T03:00:00.000Z","usedThisMonth":8,
         "costs":[{"kind":"PUBLICATION","label":"Publicação","base":1,"perStep":0,"pageStep":10,"includedPages":0},{"kind":"DOCUMENT","label":"Leitura de documento","base":2,"perStep":2,"pageStep":10,"includedPages":10}],
         "packs":[{"id":"p100","credits":100,"price":"59.00","active":true}],"packValidityMonths":12,"openPurchases":[],
         "movements":[{"id":"mv1","kind":"DEBIT","amount":-2,"balanceAfter":42,"source":"PLAN","analysisKind":"MATTER_SUMMARY","taskLabel":"Resumo do processo","note":null,"userName":"Carla Mendes","createdAt":"2026-11-28T10:00:00.000Z"}],"canBuy":true}
        """#)
        XCTAssertEqual(credits.balance, 42)
        XCTAssertEqual(credits.costs?[0].text, "1 crédito")
        XCTAssertEqual(credits.costs?[1].text, "2 créditos + 2 a cada 10 páginas além de 10")
        XCTAssertEqual(credits.movements?[0].kindLabel, "Uso")
        XCTAssertFalse(try decode(OfficeAiCredits.self, #"{"active":false}"#).active)
    }

    // MARK: Plano de uso

    func testSubscriptionOverviewAndInvoices() throws {
        let invoice = #"""
        {"id":"inv1","tenant":null,"tenantId":"t1","subscriptionId":"s1","kind":"SUBSCRIPTION","description":null,"value":"219.00","netValue":"215.00","refundedValue":null,"dueDate":"2026-12-05T03:00:00.000Z","status":"PENDING","billingType":"PIX","paidAt":null,"asaasPaymentId":"pay_1","invoiceUrl":"https://sandbox.asaas.com/i/1","bankSlipUrl":null,"identificationField":null,"failureReason":null,"viewedAt":null,"canceledAt":null,"createdAt":"2026-11-28T10:00:00.000Z","simulated":false,"issuanceStatus":"ISSUED"}
        """#
        let overview = try decode(SubscriptionOverview.self, #"""
        {"mode":"SANDBOX","cardInApp":true,"tenant":{"id":"t1","name":"Silva & Associados","document":"11222333000181","email":null,"status":"ACTIVE","trialEndsAt":null,"trialDaysLeft":null,"readOnly":false,"suspendedReason":null},
         "subscription":{"id":"s1","tenantId":"t1","status":"ACTIVE","cycle":"MONTHLY","billingType":"PIX","isComplimentary":false,"customPrice":null,"contractedPrice":"219.00","value":"219.00","monthlyValue":"219.00","currentPeriodStart":"2026-11-05T03:00:00.000Z","currentPeriodEnd":"2026-12-05T03:00:00.000Z","cancelAt":null,"canceledAt":null,"cancelReason":null,"pendingPlan":{"code":"ESSENCIAL","name":"Essencial"},"pendingCycle":null,"pendingChangeAt":"2026-12-05T03:00:00.000Z","pendingPrice":"119.00","asaasCustomerId":"cus_1","asaasSubscriptionId":"sub_1","asaasStatus":"ACTIVE","dunningStage":null,"pastDueSince":null,"billingCustomer":{"name":"Silva"},"plan":{"id":"pl2","code":"PROFISSIONAL","name":"Profissional"}},
         "limits":{"planCode":"PROFISSIONAL","planName":"Profissional","features":{},"maxUsers":3,"monitoredLawsuits":400,"publicationNames":2},"usage":{"users":3,"monitoredLawsuits":350,"suspendedMonitorings":0,"publicationNames":1},
         "openInvoice":\#(invoice),"overdueInvoice":null}
        """#)
        let s = try XCTUnwrap(overview.subscription)
        XCTAssertEqual(s.statusLabel, "Ativa")
        XCTAssertEqual(s.cycleLabel, "Mensal")
        XCTAssertTrue(s.hasScheduledChange)
        XCTAssertTrue(s.canCancel)
        XCTAssertEqual(overview.openInvoice?.title, "Assinatura")
        XCTAssertEqual(SubscriptionOverview.ratio(used: 350, max: overview.limits.monitoredLawsuits) ?? 0, 0.875, accuracy: 0.001)

        let list = try decode([SubscriptionInvoice].self, "[\(invoice),\(invoice.replacingOccurrences(of: "\"inv1\"", with: "\"inv2\"").replacingOccurrences(of: "\"PENDING\"", with: "\"RECEIVED\""))]")
        XCTAssertEqual(InvoiceFilter.open.apply(list, search: "").map(\.id), ["inv1"])
        XCTAssertEqual(InvoiceFilter.paid.apply(list, search: "").map(\.id), ["inv2"])
        XCTAssertEqual(InvoiceFilter.all.apply(list, search: "recebida").map(\.id), ["inv2"])
        XCTAssertEqual(list[1].statusLabel, "Recebida")
        XCTAssertEqual(list[0].billingTypeLabel, "PIX")

        let trial = try decode(SubscriptionOverview.self, #"{"mode":"SIMULATED","tenant":{"id":"t2","name":"Oliveira","status":"TRIAL","trialEndsAt":"2026-12-05T03:00:00.000Z","trialDaysLeft":7,"readOnly":false,"suspendedReason":null},"subscription":null,"limits":{"planCode":null,"planName":null,"features":{},"maxUsers":1,"monitoredLawsuits":0,"publicationNames":0},"usage":{"users":1,"monitoredLawsuits":0,"suspendedMonitorings":0,"publicationNames":0},"openInvoice":null,"overdueInvoice":null}"#)
        XCTAssertNil(trial.subscription)
        XCTAssertEqual(trial.tenant.trialDaysLeft, 7)
    }

    // MARK: Suporte

    func testSupportChatPayloadsAndRules() throws {
        let status = try decode(SupportChatStatus.self, #"{"enabled":true,"online":false,"hours":"seg. a sex., 8h às 18h","assistant":false,"open":false,"phone":"5545999991234","preview":false}"#)
        XCTAssertEqual(status.line.text, "Fora do horário · seg. a sex., 8h às 18h")
        XCTAssertFalse(try decode(SupportChatStatus.self, "{}").enabled, "campos ausentes valem como desligados")
        XCTAssertEqual(try decode(SupportChatStatus.self, #"{"enabled":false}"#).line.text, "Atendimento por e-mail")

        let thread = try decode(SupportChatThread.self, #"""
        {"status":"open","online":true,"typing":true,"messages":[{"id":"m2","seq":2,"author":"TEAM","text":"Olá!","at":"2026-11-28T10:01:00.000Z"},{"id":"m1","seq":1,"author":"VISITOR","text":"Oi","at":"2026-11-28T10:00:00.000Z"},{"id":"x","author":"?"}]}
        """#)
        XCTAssertEqual(thread.messages.count, 2, "mensagem fora do formato é descartada")
        XCTAssertEqual(thread.typing, true)
        XCTAssertFalse(thread.closed)
        XCTAssertEqual(SupportChatRules.merge([], thread.messages).map(\.seq), [1, 2])
        XCTAssertEqual(thread.messages[0].authorLabel, "Equipe Orvya")
        let sent = try decode(SupportChatSent.self, #"{"message":{"id":"m3","seq":3,"author":"VISITOR","text":"Obrigado","at":"2026-11-28T10:02:00.000Z"}}"#)
        XCTAssertTrue(sent.message.isMine)

        XCTAssertEqual(SupportChatRules.phoneE164("(45) 99999-1234"), "5545999991234")
        XCTAssertEqual(SupportChatRules.phoneE164("+351 912 345 678"), "351912345678")
        XCTAssertNil(SupportChatRules.phoneE164("123"))
        XCTAssertEqual(SupportChatRules.formatPhone("5545999991234"), "(45) 99999-1234")
        XCTAssertEqual(SupportChatRules.knownPhone("45999991234"), "5545999991234")
        XCTAssertEqual(SupportChatRules.textError("   "), "Escreva a mensagem.")
        XCTAssertNotNil(SupportChatRules.textError(String(repeating: "a", count: 1001)))
        XCTAssertNotNil(SupportChatRules.textError("http://a.com http://b.com http://c.com http://d.com"))
        XCTAssertEqual(SupportChatRules.cleanText("a\r\n\n\n\nb\u{0007}"), "a\n\nb")
        let now = Date()
        XCTAssertNotNil(SupportChatRules.sendGate(history: [now.addingTimeInterval(-1)], now: now))
        XCTAssertNil(SupportChatRules.sendGate(history: [now.addingTimeInterval(-5)], now: now))
        let parts = SupportChatRules.linkParts("Veja www.orvya.net/ajuda. E javascript:alert(1)")
        XCTAssertEqual(parts.compactMap(\.url?.absoluteString), ["https://www.orvya.net/ajuda"])
        XCTAssertEqual(parts.map(\.text).joined(), "Veja www.orvya.net/ajuda. E javascript:alert(1)")
        XCTAssertEqual(SupportChatRules.callName(name: "Carla Mendes", nickname: nil), "Carla")
    }

    // MARK: Pesquisa

    func testSearchResultsAndRecents() throws {
        let results = try decode([GlobalSearchResult].self, #"""
        [{"id":"m1","title":"Ação de cobrança","type":"lawsuit","typeLabel":"Judicial","subtitle":"0000001-00.2026.8.16.0001","link":"/app/matters/m1"},
         {"id":"a1","title":"Protocolar petição","type":"task","typeLabel":"Tarefa","subtitle":null,"link":"/app/workspace?activity=a1"},
         {"id":"c1","title":"Maria","type":"contact","typeLabel":"Contato","subtitle":"Cliente","link":"/app/contacts/c1/data"}]
        """#)
        XCTAssertEqual(results[1].searchType, .task)
        XCTAssertEqual(results[0].key, "lawsuit:m1")
        var recents: [GlobalSearchResult] = []
        for r in results + [results[0]] { recents = GlobalSearchRules.remember(r, in: recents) }
        XCTAssertEqual(recents.map(\.id), ["m1", "c1", "a1"])
        XCTAssertTrue(GlobalSearchRules.canSearch("ab"))
        XCTAssertTrue(GlobalSearchRules.canSearch("7"))
        XCTAssertTrue(GlobalSearchRules.canSearch("ficha nº 12"))
        XCTAssertFalse(GlobalSearchRules.canSearch("a"))
        XCTAssertNil(GlobalSearchRules.recordNumber("0"))
    }

    // MARK: Integrações

    func testIntegrationsPayloads() throws {
        let c = try decode(IntegrationOdsignConnection.self, #"""
        {"connected":true,"status":"ACTIVE","statusLabel":"Conectada","canManage":true,"oauthAvailable":true,"appUrl":"https://app.odsign.com.br","autoArchive":true,"lastSyncAt":"2026-11-28T10:00:00.000Z","lastWebhookAt":null,"account":{"id":"9","name":"Silva Advocacia"},
         "plan":{"plan":{"id":1,"name":"Pro","cycle":"monthly","free":false,"status":"active","status_label":"Ativo","until":"2026-12-28"},"usage":{"envelopes":{"used":3,"limit":50,"remaining":47},"whatsapp":{"used":0,"limit":0,"remaining":0},"sms":{"used":2,"limit":null,"remaining":null}},"capabilities":{},"features":{},"links":{"plan":"https://app.odsign.com.br/plano"},"fetchedAt":null},
         "reason":null,"connectedAs":{"name":"Carla","email":"c@silva.demo","role":"owner","roleLabel":"Proprietária"},"connectedBy":{"id":"u1","name":"Carla Mendes"},"connectedAt":"2026-11-01T10:00:00.000Z","lastCheckedAt":"2026-11-28T10:00:00.000Z","lastError":null,"scopes":["envelopes"]}
        """#)
        XCTAssertEqual(c.planName, "Pro")
        XCTAssertEqual(c.planUsage.map(\.text), ["3 de 50 no mês", "Não incluído no plano", "2 no mês · ilimitado"])
        XCTAssertNotNil(c.planLink)
        XCTAssertFalse(c.stopped)
        let off = try decode(IntegrationOdsignConnection.self, #"{"connected":false,"status":null,"statusLabel":null,"canManage":false,"oauthAvailable":false,"appUrl":"","autoArchive":true,"lastSyncAt":null,"account":null,"plan":null,"reason":null}"#)
        XCTAssertTrue(off.planUsage.isEmpty)

        let attempt = try decode(IntegrationOdsignAttempt.self, #"{"id":"att1","status":"CONFIRM","mode":"SWITCH","code":null,"message":"Trocar de conta?","result":{"accountName":"Nova","planName":null,"userName":"Carla","previousAccountName":"Antiga"}}"#)
        XCTAssertEqual(attempt.result?.previousAccountName, "Antiga")
        XCTAssertEqual(try decode(IntegrationOdsignStart.self, #"{"attemptId":"att1","authorizeUrl":"https://app.odsign.com.br/oauth/authorize?x=1"}"#).attemptId, "att1")
        XCTAssertEqual(try decode(IntegrationSyncResult.self, #"{"imported":2,"updated":5}"#).updated, 5)

        let accounts = try decode([IntegrationFinancialAccount].self, #"[{"id":"a1","name":"Caixa","isActive":true,"chargeEnabled":false,"chargeStatus":null,"chargeProvider":null,"type":"CASH"},{"id":"a2","name":"Banco","isActive":true,"chargeEnabled":true,"chargeStatus":"ACTIVE","chargeProvider":"ASAAS"}]"#)
        XCTAssertEqual(IntegrationFinancialAccount.preferred(accounts)?.id, "a2")
        XCTAssertEqual(accounts[1].label, "Banco · credenciada")

        let provider = try decode(IntegrationChargeProvider.self, #"{"accountId":"a2","accountName":"Banco","provider":"ASAAS","enabled":true,"environment":"SANDBOX","keyMasked":"…a1b2","walletId":"w1","status":"WEBHOOK_PENDING","webhookUrl":"https://app.orvya.net/api/v1/webhooks/asaas/tenant/t1","webhookId":null,"lastEventAt":null,"credentialedAt":"2026-11-01T10:00:00.000Z","settings":null,"simulatedAvailable":false}"#)
        XCTAssertEqual(provider.statusLabel, "Webhook pendente de cadastro manual")
        XCTAssertEqual(provider.environmentLabel, "Sandbox")
    }

    // MARK: Pedidos

    func testRequestsSendTheWebBodies() async throws {
        let t = MockTransport()
        t.on("GET", "/auth/csrf") { _ in .init(status: 200, body: #"{"csrfToken":"tok"}"#, headers: ["Set-Cookie": "orvya_csrf=tok; path=/"]) }
        t.on("POST", "/subscription/cancel") { _ in .init(status: 200, body: #"{"status":"ACTIVE","cancelAt":"2026-12-05T03:00:00.000Z"}"#) }
        t.on("DELETE", "/auth/google/link") { _ in .init(status: 204, body: "") }
        t.on("POST", "/holidays") { _ in .init(status: 201, body: #"{"id":"h1"}"#) }
        t.on("PUT", "/me/profile") { _ in .init(status: 200, body: #"{"id":"u1","name":"Ana","nickname":null,"email":"a@b.c","hasPhoto":false}"#) }
        t.on("GET", "/search") { _ in .init(status: 200, body: "[]") }
        let client = makeClient(t)

        let r = try await PlanService(client: client).cancel(reason: "Preço", detail: "  ")
        XCTAssertNotNil(r.cancelAt)
        try await AccountProfileService(client: client).unlinkGoogle(password: "segredo")
        try await OfficeAdminService(client: client).createHoliday(HolidayInput(date: LocalDate(year: 2026, month: 3, day: 14), name: " Aniversário ", scope: "MUNICIPAL", uf: "", city: nil))
        _ = try await AccountProfileService(client: client).updateProfile(name: " Ana ", nickname: "")
        _ = try await GlobalSearchService(client: client).search("ab", type: .case, limit: 50)

        func body(_ method: String, _ path: String) throws -> [String: JSONValue] {
            let req = try XCTUnwrap(t.sent.last { $0.httpMethod == method && $0.url?.path == "/api/v1" + path })
            return try XCTUnwrap(try JSONDecoder().decode(JSONValue.self, from: req.httpBody ?? Data()).objectValue)
        }
        XCTAssertEqual(try body("POST", "/subscription/cancel")["reason"], .string("Preço"))
        XCTAssertNil(try body("POST", "/subscription/cancel")["detail"])
        XCTAssertEqual(try body("DELETE", "/auth/google/link")["password"], .string("segredo"))
        let holiday = try body("POST", "/holidays")
        XCTAssertEqual(holiday["date"], .string("2026-03-14"))
        XCTAssertEqual(holiday["name"], .string("Aniversário"))
        XCTAssertEqual(holiday["uf"], .null)
        let profile = try body("PUT", "/me/profile")
        XCTAssertEqual(profile["name"], .string("Ana"))
        XCTAssertEqual(profile["nickname"], .null)
        let search = try XCTUnwrap(t.sent.last { $0.url?.path == "/api/v1/search" }?.url?.query)
        XCTAssertTrue(search.contains("type=case"))
        XCTAssertTrue(search.contains("limit=20"))
        XCTAssertEqual(MemberInvite(name: "X", email: "x@y.z", profile: .collaborator, isAdmin: true, canAccessFinancial: false, canAccessHonoraries: false).isAdmin, false)
    }
}
