package net.orvya.feature.account

import java.time.LocalDate
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonObject
import net.orvya.feature.account.data.AccountDeletionPreview
import net.orvya.feature.account.data.AccountPreferences
import net.orvya.feature.account.data.AccountProfileService
import net.orvya.feature.account.data.AccountPublicSettings
import net.orvya.feature.account.data.GlobalSearchResult
import net.orvya.feature.account.data.GlobalSearchRules
import net.orvya.feature.account.data.GlobalSearchService
import net.orvya.feature.account.data.GlobalSearchType
import net.orvya.feature.account.data.IntegrationChargeProvider
import net.orvya.feature.account.data.IntegrationFinancialAccount
import net.orvya.feature.account.data.IntegrationOdsignAttempt
import net.orvya.feature.account.data.IntegrationOdsignConnection
import net.orvya.feature.account.data.IntegrationOdsignStart
import net.orvya.feature.account.data.IntegrationSyncResult
import net.orvya.feature.account.data.InvoiceFilter
import net.orvya.feature.account.data.MemberInvite
import net.orvya.feature.account.data.MyProfile
import net.orvya.feature.account.data.NotificationPreferences
import net.orvya.feature.account.data.OfficeAdminService
import net.orvya.feature.account.data.OfficeAiCredits
import net.orvya.feature.account.data.OfficeAiSettings
import net.orvya.feature.account.data.OfficeData
import net.orvya.feature.account.data.OfficeHoliday
import net.orvya.feature.account.data.OfficeMember
import net.orvya.feature.account.data.OfficeSession
import net.orvya.feature.account.data.OfficeTeam
import net.orvya.feature.account.data.OfficeTitleItem
import net.orvya.feature.account.data.OfficeUpdate
import net.orvya.feature.account.data.OfficeUsage
import net.orvya.feature.account.data.PlanService
import net.orvya.feature.account.data.PrivacySettings
import net.orvya.feature.account.data.ProfileRules
import net.orvya.feature.account.data.SubscriptionInvoice
import net.orvya.feature.account.data.SubscriptionOverview
import net.orvya.feature.account.data.SupportChatRules
import net.orvya.feature.account.data.SupportChatSent
import net.orvya.feature.account.data.SupportChatStatus
import net.orvya.feature.account.data.SupportChatThread
import net.orvya.feature.account.data.TimeZoneOptions
import net.orvya.feature.account.data.WhatsAppConsent
import net.orvya.kit.AccessProfile
import net.orvya.kit.ApiClient
import net.orvya.kit.ApiConfiguration
import net.orvya.kit.MemoryCredentialStore
import net.orvya.kit.OrvyaJson
import net.orvya.kit.SessionInfo
import net.orvya.kit.boolValue
import net.orvya.kit.get
import net.orvya.kit.iso
import net.orvya.kit.stringValue
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Porte de `AccountDecodingTests.swift`: respostas reais do backend (formatos de `MeService`, `OfficeService`,
 * `MembersService`, `TeamsService`, `HolidaysService`, `SubscriptionService::current/invoiceView`, `SiteChatService::app*`,
 * `SearchService`, `OdsignConnectionService` e `TenantAsaasService`) e as regras locais do grupo Conta.
 */
class AccountDecodingTest {
    private inline fun <reified T> decode(json: String): T = OrvyaJson.decodeFromString(json)

    // MARK: Meu perfil

    @Test
    fun profilePreferencesPrivacyAndWhatsApp() {
        val p = decode<MyProfile>("""{"id":"u1","name":"Carla Mendes","nickname":null,"email":"coordenador@silva.demo","hasPhoto":false}""")
        assertEquals("Carla Mendes", p.name)
        assertNull(p.nickname)

        val prefs = decode<AccountPreferences>(
            """
            {"userId":"u1","timezone":"America/Sao_Paulo","icalToken":"abc","notificationPrefs":{"dailyDigest":"BUSINESS_DAYS","dailyReport":"BUSINESS_DAYS","email":{"tasks":true,"deadlines":true,"hearings":true,"events":true,"publications":true,"movements":false,"financial":true,"comments":true},"inApp":{"tasks":true,"deadlines":true,"hearings":true,"events":true,"publications":true,"movements":true,"financial":true,"comments":true}},"widgetsConfig":{"showActivitiesWidget":true},"createdAt":"2026-11-01T10:00:00.000Z","updatedAt":"2026-11-28T10:00:00.000Z"}
            """,
        )
        assertEquals("America/Sao_Paulo", prefs.timezone)
        assertEquals(false, prefs.notificationPrefs["email"]["movements"].boolValue)

        val impersonated = decode<AccountPreferences>("""{"userId":"u1","timezone":"America/Manaus","notificationPrefs":{},"widgetsConfig":{}}""")
        assertNull(impersonated.icalToken)

        val privacy = decode<PrivacySettings>("""{"adMeasurementOptOut":true,"since":"2026-11-20T12:00:00.000Z"}""")
        assertTrue(privacy.adMeasurementOptOut)
        assertNotNull(privacy.since)
        assertNull(decode<PrivacySettings>("""{"adMeasurementOptOut":false,"since":null}""").since)

        val wa = decode<WhatsAppConsent>(
            """
            {"available":true,"phone":"+55 45 99182-7364","hasPhone":true,"account":null,"marketing":false,"texts":{"account":{"label":"Avisos da conta","text":"Boas-vindas, faturas e acesso."},"marketing":{"label":"Novidades e ofertas","text":"Dicas e promoções."}}}
            """,
        )
        assertNull(wa.account)
        assertEquals(false, wa.marketing)
        assertEquals("Avisos da conta", wa.accountText?.label)

        val settings = decode<AccountPublicSettings>(
            """
            {"signupEnabled":true,"googleLoginEnabled":false,"offer":{"trialDays":7},"support":{"videos":[{"title":"Primeiros passos","url":"https://youtu.be/x","thumbnail":null},{"title":"Sem link","url":""}]}}
            """,
        )
        assertEquals(listOf("Primeiros passos"), settings.videos.map { it.title })
        assertEquals(0, decode<AccountPublicSettings>("""{"signupEnabled":true,"googleLoginEnabled":true,"support":{}}""").videos.size)
    }

    @Test
    fun notificationPreferencesReadAndWriteLikeTheWeb() {
        val defaults = decode<JsonElement>(
            """
            {"dailyDigest":"BUSINESS_DAYS","email":{"tasks":true,"deadlines":true,"hearings":true,"events":true,"publications":true,"movements":false},"inApp":{"tasks":true,"publications":true,"movements":true}}
            """,
        )
        val prefs = NotificationPreferences(defaults)
        val rows = NotificationPreferences.rows(odsign = false)
        assertFalse(rows.any { it.id == "odsign" })
        assertTrue(NotificationPreferences.rows(odsign = true).any { it.id == "odsign" })
        fun row(id: String) = rows.first { it.id == id }

        // Andamentos e tarefas atrasadas só vão por e-mail com opção explícita.
        assertEquals("ALERTS_ONLY", prefs.value(row("movements")))
        assertEquals("ALERTS_ONLY", prefs.value(row("overdueTasks")))
        assertEquals("EMAIL_AND_ALERTS", prefs.value(row("events")))
        assertEquals("BUSINESS_DAYS", prefs.value(row("dailyReport")))
        assertEquals("ON", prefs.value(row("financial")))
        assertEquals(3, row("publications").options.size)
        assertNull(row("dailyDigest").pushKeys)

        prefs.set("NONE", row("publications"))
        assertEquals("NONE", prefs.value(row("publications")))
        assertTrue(prefs.pushDisabled(row("publications")))
        assertFalse(prefs.pushOn(row("publications")))
        // O resto do objeto `email` continua lá (mescla profunda).
        assertEquals(true, prefs.raw["email"]["tasks"].boolValue)

        assertTrue(prefs.pushOn(row("events")))
        prefs.setPush(false, row("events"))
        assertFalse(prefs.pushOn(row("events")))
        assertEquals(false, prefs.raw["push"]["hearings"].boolValue)

        prefs.set("OFF", row("comments"))
        assertEquals(false, prefs.raw["inApp"]["comments"].boolValue)
        prefs.set("EVERY_DAY", row("dailyDigest"))
        assertEquals("EVERY_DAY", prefs.raw["dailyDigest"].stringValue)

        prefs.setMovementsScope(involved = true)
        prefs.setMovementsScope(allPublic = true)
        assertTrue(prefs.movementsInvolved)
        assertTrue(prefs.movementsAllPublic)

        // A cópia é independente e compara pelo conteúdo (o "Salvar" só liga com mudança).
        val copy = prefs.copy()
        assertEquals(prefs, copy)
        copy.set("ALERTS_ONLY", row("events"))
        assertFalse(prefs == copy)
    }

    @Test
    fun profileRules() {
        assertEquals("45999991234", ProfileRules.validateMobile("(45) 99999-1234").getOrNull())
        assertEquals("45999991234", ProfileRules.validateMobile("+55 45 99999-1234").getOrNull())
        assertNotNull(ProfileRules.validateMobile("045999991234").getOrNull())
        assertTrue(ProfileRules.validateMobile("(45) 3333-1234").exceptionOrNull()!!.message!!.contains("celular válido"))
        assertEquals("Informe seu celular.", ProfileRules.validateMobile("  ").exceptionOrNull()?.message)
        assertEquals(listOf("confirm", "currentPassword", "newPassword"), ProfileRules.passwordErrors("", "123", "12").keys.sorted())
        assertTrue(ProfileRules.passwordErrors("a", "123456", "123456").isEmpty())
        assertEquals(listOf("name"), ProfileRules.profileErrors("A", "").keys.sorted())
        assertEquals("Chrome em Windows", ProfileRules.describeUserAgent("Mozilla/5.0 (Windows NT 10.0) AppleWebKit Chrome/120 Safari/537"))
        assertEquals("Safari em iOS", ProfileRules.describeUserAgent("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0) Version/18 Mobile Safari/604"))
        assertEquals("App do Orvya no iPhone", ProfileRules.describeUserAgent("Orvya-iOS/1.0(1) (iPhone; iOS 18)"))
        assertEquals("App do Orvya no Android", ProfileRules.describeUserAgent("Orvya-Android"))
        assertEquals("Navegador desconhecido", ProfileRules.describeUserAgent(null))
        assertEquals("Europe/Lisbon", TimeZoneOptions.options("Europe/Lisbon").last().first)
        assertEquals(TimeZoneOptions.all.size, TimeZoneOptions.options("America/Manaus").size)
        assertEquals("São Paulo", TimeZoneOptions.shortLabel(null))
    }

    // MARK: Escritório

    @Test
    fun officeUsageMembersTeamsSessions() {
        val o = decode<OfficeData>(
            """
            {"id":"t1","name":"Silva & Associados","document":"11222333000181","oabNumber":null,"ccm":null,"email":"contato@silva.demo","phone":null,"website":null,"address":{"type":"BUSINESS","zipCode":"85800-000","street":"Rua Paraná","number":"100","district":"Centro","complement":null,"city":"Cascavel","state":"PR","country":"Brasil"},"practiceAreas":["Cível","Trabalhista"],"deadlineRecessSuspension":true,"timezone":"America/Sao_Paulo","status":"ACTIVE","createdAt":"2026-10-26T12:00:00.000Z","hasLogo":false}
            """,
        )
        assertEquals("Rua Paraná, 100 · Centro · Cascavel/PR · CEP 85800-000", o.address?.summary)
        assertEquals(listOf("Cível", "Trabalhista"), OfficeUpdate.of(o).practiceAreas)
        val bare = decode<OfficeData>("""{"id":"t2","name":"Oliveira","document":null,"oabNumber":null,"ccm":null,"email":null,"phone":null,"website":null,"address":null,"practiceAreas":null}""")
        assertNull(bare.hasLogo)
        assertNull(OfficeUpdate.of(bare).address)
        assertEquals(listOf("Cível", "Família"), OfficeUpdate.areas(" Cível , ,Família"))

        val usage = decode<OfficeUsage>(
            """
            {"limits":{"planCode":"INTERNO","planName":"Interno","features":{"financial":true},"maxUsers":30,"monitoredLawsuits":3000,"publicationNames":15},"usage":{"users":5,"monitoredLawsuits":12,"suspendedMonitorings":0,"publicationNames":2},"seats":{"max":30,"used":5,"available":25}}
            """,
        )
        assertTrue(usage.seats.hasAvailable)
        assertEquals("Interno", usage.limits.planName)

        val members = decode<List<OfficeMember>>(
            """
            [{"id":"m1","userId":"u1","name":"Carla Mendes","email":"coordenador@silva.demo","profile":"COORDINATOR","isAdmin":true,"canAccessFinancial":true,"canAccessHonoraries":true,"status":"ACTIVE","isCustomerPortal":false,"contactId":null,"inviteExpiresAt":null,"inviteCancelled":false,"lastLoginAt":"2026-11-28T10:00:00.000Z","createdAt":"2026-10-26T12:00:00.000Z","isMe":true},
             {"id":"m2","userId":"u9","name":"Nova Pessoa","email":"nova@exemplo.com.br","profile":"COLLABORATOR","isAdmin":false,"canAccessFinancial":false,"canAccessHonoraries":true,"status":"INVITED","isCustomerPortal":false,"contactId":null,"inviteExpiresAt":"2026-01-01T00:00:00.000Z","inviteCancelled":false,"lastLoginAt":null,"createdAt":"2026-11-28T10:00:00.000Z","isMe":false},
             {"id":"m3","userId":"u10","name":"Ex","email":"ex@exemplo.com.br","profile":"SUPERVISED_LAWYER","isAdmin":false,"canAccessFinancial":false,"canAccessHonoraries":false,"status":"INACTIVE","inviteExpiresAt":null,"inviteCancelled":true,"lastLoginAt":null,"createdAt":"2026-11-28T10:00:00.000Z","isMe":false}]
            """,
        )
        assertEquals(AccessProfile.COORDINATOR, members[0].accessProfile)
        assertEquals("Admin · Financeiro · Honorários", members[0].extraAccess)
        assertFalse(members[0].canDelete)
        assertFalse(members[0].canDeactivate)
        assertTrue(members[1].canResend)
        assertTrue(members[1].inviteExpired())
        assertEquals("Honorários", members[1].extraAccess)
        assertTrue(members[2].canResend)
        assertFalse("convite cancelado só volta com novo convite", members[2].canReactivate)

        val portal = decode<List<OfficeMember>>(
            """[{"id":"p1","userId":"u20","name":"Cliente","email":"cliente@silva.demo","profile":"COLLABORATOR","isAdmin":false,"canAccessFinancial":false,"canAccessHonoraries":false,"status":"ACTIVE","isCustomerPortal":true,"contactId":"c1","inviteExpiresAt":null,"inviteCancelled":false,"lastLoginAt":null,"createdAt":"2026-11-01T00:00:00.000Z","isMe":false,"contactName":"Maria Cliente"}]""",
        )
        assertEquals("Maria Cliente", portal[0].displayName)

        val teams = decode<List<OfficeTeam>>("""[{"id":"tm1","name":"Equipe Trabalhista","createdAt":"2026-11-01T00:00:00.000Z","members":[{"userId":"u1","name":"Carla Mendes"}]}]""")
        assertEquals("Carla Mendes", teams[0].members.first().name)

        val sessions = decode<List<OfficeSession>>(
            """[{"id":"0123456789abcdef","userId":"u1","userName":"Carla Mendes","email":"coordenador@silva.demo","ip":"10.0.0.1","userAgent":"Orvya-iOS/1.0","createdAt":"2026-11-28T10:00:00.000Z","lastSeenAt":"2026-11-28T11:00:00.000Z","current":true}]""",
        )
        assertTrue(sessions[0].current)

        val auth = decode<List<SessionInfo>>("""[{"id":"0123456789abcdef","ip":null,"userAgent":null,"createdAt":"2026-11-28T10:00:00.000Z","lastSeenAt":"2026-11-28T11:00:00.000Z","current":false}]""")
        assertFalse(auth[0].current)
    }

    @Test
    fun titleItemsHolidaysAndAi() {
        val items = decode<List<OfficeTitleItem>>(
            """[{"id":"ti1","tenantId":"t1","type":"EVENT","name":"Reunião com cliente","defaultDescription":null,"createdAt":"2026-11-01T00:00:00.000Z","updatedAt":"2026-11-01T00:00:00.000Z"}]""",
        )
        assertEquals("Reunião com cliente", items[0].name)

        val holidays = decode<List<OfficeHoliday>>(
            """
            [{"id":"nat-2026-01-01","date":"2026-01-01","name":"Confraternização Universal","scope":"NACIONAL","uf":null,"city":null,"isNational":true},
             {"id":"h1","date":"2026-03-14","name":"Aniversário da cidade","scope":"MUNICIPAL","uf":"PR","city":"Cascavel","isNational":false}]
            """,
        )
        assertTrue(holidays[0].national)
        assertEquals("Nacional", holidays[0].scopeLabel)
        assertEquals("Cascavel/PR", holidays[1].place)
        assertEquals("2026-03-14", holidays[1].date?.iso)

        val ai = decode<OfficeAiSettings>("""{"offered":true,"providers":["Anthropic","OpenAI"]}""")
        assertEquals("os provedores de IA contratados pelo Orvya (Anthropic e OpenAI)", ai.providerText)

        val credits = decode<OfficeAiCredits>(
            """
            {"active":true,"balance":42,"buckets":[{"id":"b1","source":"PLAN","sourceLabel":"Franquia do plano","amount":50,"remaining":42,"expiresAt":"2026-12-01T03:00:00.000Z","note":null}],"monthly":50,"planName":"Profissional","renewsAt":"2026-12-01T03:00:00.000Z","usedThisMonth":8,
             "costs":[{"kind":"PUBLICATION","label":"Publicação","base":1,"perStep":0,"pageStep":10,"includedPages":0},{"kind":"DOCUMENT","label":"Leitura de documento","base":2,"perStep":2,"pageStep":10,"includedPages":10}],
             "packs":[{"id":"p100","credits":100,"price":"59.00","active":true}],"packValidityMonths":12,"openPurchases":[],
             "movements":[{"id":"mv1","kind":"DEBIT","amount":-2,"balanceAfter":42,"source":"PLAN","analysisKind":"MATTER_SUMMARY","taskLabel":"Resumo do processo","note":null,"userName":"Carla Mendes","createdAt":"2026-11-28T10:00:00.000Z"}],"canBuy":true}
            """,
        )
        assertEquals(42, credits.balance)
        assertEquals("1 crédito", credits.costs?.get(0)?.text)
        assertEquals("2 créditos + 2 a cada 10 páginas além de 10", credits.costs?.get(1)?.text)
        assertEquals("Uso", credits.movements?.get(0)?.kindLabel)
        assertFalse(decode<OfficeAiCredits>("""{"active":false}""").active)
    }

    // MARK: Plano de uso

    private val invoiceJson = """
        {"id":"inv1","tenant":null,"tenantId":"t1","subscriptionId":"s1","kind":"SUBSCRIPTION","description":null,"value":"219.00","netValue":"215.00","refundedValue":null,"dueDate":"2026-12-05T03:00:00.000Z","status":"PENDING","billingType":"PIX","paidAt":null,"asaasPaymentId":"pay_1","invoiceUrl":"https://sandbox.asaas.com/i/1","bankSlipUrl":null,"identificationField":null,"failureReason":null,"viewedAt":null,"canceledAt":null,"createdAt":"2026-11-28T10:00:00.000Z","simulated":false,"issuanceStatus":"ISSUED"}
    """.trimIndent()

    @Test
    fun subscriptionOverviewAndInvoices() {
        val overview = decode<SubscriptionOverview>(
            """
            {"mode":"SANDBOX","cardInApp":true,"tenant":{"id":"t1","name":"Silva & Associados","document":"11222333000181","email":null,"status":"ACTIVE","trialEndsAt":null,"trialDaysLeft":null,"readOnly":false,"suspendedReason":null},
             "subscription":{"id":"s1","tenantId":"t1","status":"ACTIVE","cycle":"MONTHLY","billingType":"PIX","isComplimentary":false,"customPrice":null,"contractedPrice":"219.00","value":"219.00","monthlyValue":"219.00","currentPeriodStart":"2026-11-05T03:00:00.000Z","currentPeriodEnd":"2026-12-05T03:00:00.000Z","cancelAt":null,"canceledAt":null,"cancelReason":null,"pendingPlan":{"code":"ESSENCIAL","name":"Essencial"},"pendingCycle":null,"pendingChangeAt":"2026-12-05T03:00:00.000Z","pendingPrice":"119.00","asaasCustomerId":"cus_1","asaasSubscriptionId":"sub_1","asaasStatus":"ACTIVE","dunningStage":null,"pastDueSince":null,"billingCustomer":{"name":"Silva"},"plan":{"id":"pl2","code":"PROFISSIONAL","name":"Profissional"}},
             "limits":{"planCode":"PROFISSIONAL","planName":"Profissional","features":{},"maxUsers":3,"monitoredLawsuits":400,"publicationNames":2},"usage":{"users":3,"monitoredLawsuits":350,"suspendedMonitorings":0,"publicationNames":1},
             "openInvoice":$invoiceJson,"overdueInvoice":null}
            """,
        )
        val s = overview.subscription!!
        assertEquals("Ativa", s.statusLabel)
        assertEquals("Mensal", s.cycleLabel)
        assertTrue(s.hasScheduledChange)
        assertTrue(s.canCancel)
        assertEquals("Assinatura", overview.openInvoice?.title)
        assertEquals(0.875, SubscriptionOverview.ratio(350, overview.limits.monitoredLawsuits) ?: 0.0, 0.001)

        val second = invoiceJson.replace("\"inv1\"", "\"inv2\"").replace("\"PENDING\"", "\"RECEIVED\"")
        val list = decode<List<SubscriptionInvoice>>("[$invoiceJson,$second]")
        assertEquals(listOf("inv1"), InvoiceFilter.OPEN.apply(list, "").map { it.id })
        assertEquals(listOf("inv2"), InvoiceFilter.PAID.apply(list, "").map { it.id })
        assertEquals(listOf("inv2"), InvoiceFilter.ALL.apply(list, "recebida").map { it.id })
        assertEquals(listOf("inv2"), InvoiceFilter.ALL.apply(list, "RECEBÍDA").map { it.id })
        assertEquals("Recebida", list[1].statusLabel)
        assertEquals("PIX", list[0].billingTypeLabel)

        val trial = decode<SubscriptionOverview>(
            """{"mode":"SIMULATED","tenant":{"id":"t2","name":"Oliveira","status":"TRIAL","trialEndsAt":"2026-12-05T03:00:00.000Z","trialDaysLeft":7,"readOnly":false,"suspendedReason":null},"subscription":null,"limits":{"planCode":null,"planName":null,"features":{},"maxUsers":1,"monitoredLawsuits":0,"publicationNames":0},"usage":{"users":1,"monitoredLawsuits":0,"suspendedMonitorings":0,"publicationNames":0},"openInvoice":null,"overdueInvoice":null}""",
        )
        assertNull(trial.subscription)
        assertEquals(7, trial.tenant.trialDaysLeft)
    }

    // MARK: Suporte

    @Test
    fun supportChatPayloadsAndRules() {
        val status = decode<SupportChatStatus>("""{"enabled":true,"online":false,"hours":"seg. a sex., 8h às 18h","assistant":false,"open":false,"phone":"5545999991234","preview":false}""")
        assertEquals("Fora do horário · seg. a sex., 8h às 18h", status.line.first)
        assertFalse("campos ausentes valem como desligados", decode<SupportChatStatus>("{}").enabled)
        assertEquals("Atendimento por e-mail", decode<SupportChatStatus>("""{"enabled":false}""").line.first)

        val thread = decode<SupportChatThread>(
            """
            {"status":"open","online":true,"typing":true,"messages":[{"id":"m2","seq":2,"author":"TEAM","text":"Olá!","at":"2026-11-28T10:01:00.000Z"},{"id":"m1","seq":1,"author":"VISITOR","text":"Oi","at":"2026-11-28T10:00:00.000Z"},{"id":"x","author":"?"}]}
            """,
        )
        assertEquals("mensagem fora do formato é descartada", 2, thread.messages.size)
        assertEquals(true, thread.typing)
        assertFalse(thread.closed)
        assertEquals(listOf(1, 2), SupportChatRules.merge(emptyList(), thread.messages).map { it.seq })
        assertEquals("Equipe Orvya", thread.messages[0].authorLabel)
        val sent = decode<SupportChatSent>("""{"message":{"id":"m3","seq":3,"author":"VISITOR","text":"Obrigado","at":"2026-11-28T10:02:00.000Z"}}""")
        assertTrue(sent.message.isMine)

        assertEquals("5545999991234", SupportChatRules.phoneE164("(45) 99999-1234"))
        assertEquals("351912345678", SupportChatRules.phoneE164("+351 912 345 678"))
        assertNull(SupportChatRules.phoneE164("123"))
        assertEquals("(45) 99999-1234", SupportChatRules.formatPhone("5545999991234"))
        assertEquals("5545999991234", SupportChatRules.knownPhone("45999991234"))
        assertEquals("Escreva a mensagem.", SupportChatRules.textError("   "))
        assertNotNull(SupportChatRules.textError("a".repeat(1001)))
        assertNotNull(SupportChatRules.textError("http://a.com http://b.com http://c.com http://d.com"))
        assertEquals("a\n\nb", SupportChatRules.cleanText("a\r\n\n\n\nb\u0007"))
        val now = System.currentTimeMillis()
        assertNotNull(SupportChatRules.sendGate(listOf(now - 1_000), now))
        assertNull(SupportChatRules.sendGate(listOf(now - 5_000), now))
        val parts = SupportChatRules.linkParts("Veja www.orvya.net/ajuda. E javascript:alert(1)")
        assertEquals(listOf("https://www.orvya.net/ajuda"), parts.mapNotNull { it.url })
        assertEquals("Veja www.orvya.net/ajuda. E javascript:alert(1)", parts.joinToString("") { it.text })
        assertEquals("Carla", SupportChatRules.callName("Carla Mendes", null))
    }

    // MARK: Pesquisa

    @Test
    fun searchResultsAndRecents() {
        val results = decode<List<GlobalSearchResult>>(
            """
            [{"id":"m1","title":"Ação de cobrança","type":"lawsuit","typeLabel":"Judicial","subtitle":"0000001-00.2026.8.16.0001","link":"/app/matters/m1"},
             {"id":"a1","title":"Protocolar petição","type":"task","typeLabel":"Tarefa","subtitle":null,"link":"/app/workspace?activity=a1"},
             {"id":"c1","title":"Maria","type":"contact","typeLabel":"Contato","subtitle":"Cliente","link":"/app/contacts/c1/data"}]
            """,
        )
        assertEquals(GlobalSearchType.TASK, results[1].searchType)
        assertEquals("lawsuit:m1", results[0].key)
        var recents = emptyList<GlobalSearchResult>()
        for (r in results + results[0]) recents = GlobalSearchRules.remember(r, recents)
        assertEquals(listOf("m1", "c1", "a1"), recents.map { it.id })
        assertTrue(GlobalSearchRules.canSearch("ab"))
        assertTrue(GlobalSearchRules.canSearch("7"))
        assertTrue(GlobalSearchRules.canSearch("ficha nº 12"))
        assertFalse(GlobalSearchRules.canSearch("a"))
        assertNull(GlobalSearchRules.recordNumber("0"))
        assertEquals("orvya.recent-items.u1.-", GlobalSearchRules.recentsKey("u1", null))
    }

    // MARK: Integrações

    @Test
    fun integrationsPayloads() {
        val c = decode<IntegrationOdsignConnection>(
            """
            {"connected":true,"status":"ACTIVE","statusLabel":"Conectada","canManage":true,"oauthAvailable":true,"appUrl":"https://app.odsign.com.br","autoArchive":true,"lastSyncAt":"2026-11-28T10:00:00.000Z","lastWebhookAt":null,"account":{"id":"9","name":"Silva Advocacia"},
             "plan":{"plan":{"id":1,"name":"Pro","cycle":"monthly","free":false,"status":"active","status_label":"Ativo","until":"2026-12-28"},"usage":{"envelopes":{"used":3,"limit":50,"remaining":47},"whatsapp":{"used":0,"limit":0,"remaining":0},"sms":{"used":2,"limit":null,"remaining":null}},"capabilities":{},"features":{},"links":{"plan":"https://app.odsign.com.br/plano"},"fetchedAt":null},
             "reason":null,"connectedAs":{"name":"Carla","email":"c@silva.demo","role":"owner","roleLabel":"Proprietária"},"connectedBy":{"id":"u1","name":"Carla Mendes"},"connectedAt":"2026-11-01T10:00:00.000Z","lastCheckedAt":"2026-11-28T10:00:00.000Z","lastError":null,"scopes":["envelopes"]}
            """,
        )
        assertEquals("Pro", c.planName)
        assertEquals(listOf("3 de 50 no mês", "Não incluído no plano", "2 no mês · ilimitado"), c.planUsage.map { it.text })
        assertNotNull(c.planLink)
        assertNotNull(c.planUntil)
        assertFalse(c.stopped)
        val off = decode<IntegrationOdsignConnection>(
            """{"connected":false,"status":null,"statusLabel":null,"canManage":false,"oauthAvailable":false,"appUrl":"","autoArchive":true,"lastSyncAt":null,"account":null,"plan":null,"reason":null}""",
        )
        assertTrue(off.planUsage.isEmpty())

        val attempt = decode<IntegrationOdsignAttempt>(
            """{"id":"att1","status":"CONFIRM","mode":"SWITCH","code":null,"message":"Trocar de conta?","result":{"accountName":"Nova","planName":null,"userName":"Carla","previousAccountName":"Antiga"}}""",
        )
        assertEquals("Antiga", attempt.result?.previousAccountName)
        assertEquals("att1", decode<IntegrationOdsignStart>("""{"attemptId":"att1","authorizeUrl":"https://app.odsign.com.br/oauth/authorize?x=1"}""").attemptId)
        assertEquals(5, decode<IntegrationSyncResult>("""{"imported":2,"updated":5}""").updated)

        val accounts = decode<List<IntegrationFinancialAccount>>(
            """[{"id":"a1","name":"Caixa","isActive":true,"chargeEnabled":false,"chargeStatus":null,"chargeProvider":null,"type":"CASH"},{"id":"a2","name":"Banco","isActive":true,"chargeEnabled":true,"chargeStatus":"ACTIVE","chargeProvider":"ASAAS"}]""",
        )
        assertEquals("a2", IntegrationFinancialAccount.preferred(accounts)?.id)
        assertEquals("Banco · credenciada", accounts[1].label)

        val provider = decode<IntegrationChargeProvider>(
            """{"accountId":"a2","accountName":"Banco","provider":"ASAAS","enabled":true,"environment":"SANDBOX","keyMasked":"…a1b2","walletId":"w1","status":"WEBHOOK_PENDING","webhookUrl":"https://app.orvya.net/api/v1/webhooks/asaas/tenant/t1","webhookId":null,"lastEventAt":null,"credentialedAt":"2026-11-01T10:00:00.000Z","settings":null,"simulatedAvailable":false}""",
        )
        assertEquals("Webhook pendente de cadastro manual", provider.statusLabel)
        assertEquals("Sandbox", provider.environmentLabel)
    }

    // MARK: Exclusão da conta

    @Test
    fun accountDeletionPreview() {
        val p = decode<AccountDeletionPreview>(
            """{"mode":"REQUEST","reasons":[],"ownedOffices":[{"id":"t1","name":"Silva & Associados"}],"requiresPassword":true}""",
        )
        assertFalse(p.isImmediate)
        assertFalse(p.isBlocked)
        assertEquals("Silva & Associados", p.ownedOffices.first().name)
        val blocked = decode<AccountDeletionPreview>(
            """{"mode":"BLOCKED","reasons":[{"code":"LAST_ADMIN","message":"Defina outro administrador.","tenantId":"t1","tenantName":"Silva"}],"ownedOffices":[],"requiresPassword":false}""",
        )
        assertTrue(blocked.isBlocked)
        assertEquals("LAST_ADMIN", blocked.reasons.first().code)
        assertTrue(decode<AccountDeletionPreview>("""{"mode":"IMMEDIATE","reasons":[],"ownedOffices":[],"requiresPassword":true}""").isImmediate)
    }

    // MARK: Pedidos

    @Test
    fun requestsSendTheWebBodies() = runBlocking {
        val server = MockWebServer()
        val sent = mutableListOf<Pair<RecordedRequest, String>>()
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                val path = request.requestUrl!!.encodedPath.removePrefix("/api/v1")
                sent += request to request.body.readUtf8()
                fun json(status: Int, body: String) = MockResponse().setResponseCode(status).setBody(body)
                return when ("${request.method} $path") {
                    "GET /auth/csrf" -> json(200, """{"csrfToken":"tok"}""").addHeader("Set-Cookie", "orvya_csrf=tok; path=/")
                    "POST /subscription/cancel" -> json(200, """{"status":"ACTIVE","cancelAt":"2026-12-05T03:00:00.000Z"}""")
                    "DELETE /auth/google/link" -> MockResponse().setResponseCode(204)
                    "DELETE /auth/apple/link" -> MockResponse().setResponseCode(204)
                    "POST /holidays" -> json(201, """{"id":"h1"}""")
                    "PUT /me/profile" -> json(200, """{"id":"u1","name":"Ana","nickname":null,"email":"a@b.c","hasPhoto":false}""")
                    "GET /search" -> json(200, "[]")
                    else -> MockResponse().setResponseCode(404)
                }
            }
        }
        server.start()
        try {
            val client = ApiClient(ApiConfiguration(server.url("/").toString()), MemoryCredentialStore())

            val r = PlanService(client).cancel("Preço", "  ")
            assertNotNull(r.cancelAt)
            AccountProfileService(client).unlinkGoogle("segredo")
            AccountProfileService(client).unlinkApple("segredo2")
            OfficeAdminService(client).createHoliday(LocalDate.of(2026, 3, 14), " Aniversário ", "MUNICIPAL", "", null)
            AccountProfileService(client).updateProfile(" Ana ", "")
            GlobalSearchService(client).search("ab", GlobalSearchType.CASE, limit = 50)

            fun body(method: String, path: String): JsonObject {
                val (_, text) = sent.last { it.first.method == method && it.first.requestUrl!!.encodedPath == "/api/v1$path" }
                return OrvyaJson.parseToJsonElement(text).jsonObject
            }
            assertEquals(JsonPrimitive("Preço"), body("POST", "/subscription/cancel")["reason"])
            assertNull(body("POST", "/subscription/cancel")["detail"])
            assertEquals(JsonPrimitive("segredo"), body("DELETE", "/auth/google/link")["password"])
            assertEquals(JsonPrimitive("segredo2"), body("DELETE", "/auth/apple/link")["password"])
            val holiday = body("POST", "/holidays")
            assertEquals(JsonPrimitive("2026-03-14"), holiday["date"])
            assertEquals(JsonPrimitive("Aniversário"), holiday["name"])
            assertEquals(JsonNull, holiday["uf"])
            val profile = body("PUT", "/me/profile")
            assertEquals(JsonPrimitive("Ana"), profile["name"])
            assertEquals(JsonNull, profile["nickname"])
            val search = sent.last { it.first.requestUrl!!.encodedPath == "/api/v1/search" }.first.requestUrl!!
            assertEquals("case", search.queryParameter("type"))
            assertEquals("20", search.queryParameter("limit"))
            assertEquals(false, MemberInvite.of("X", "x@y.z", AccessProfile.COLLABORATOR, true, false, false).isAdmin)
        } finally {
            server.shutdown()
        }
    }
}
