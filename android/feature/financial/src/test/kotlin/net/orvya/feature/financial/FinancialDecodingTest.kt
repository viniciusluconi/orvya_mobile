package net.orvya.feature.financial

import java.math.BigDecimal
import java.time.LocalDate
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import net.orvya.feature.financial.data.FinBillList
import net.orvya.feature.financial.data.FinBillPreview
import net.orvya.feature.financial.data.FinBillingLinks
import net.orvya.feature.financial.data.FinBillingSettings
import net.orvya.feature.financial.data.FinBillingSummary
import net.orvya.feature.financial.data.FinBillingTaxRule
import net.orvya.feature.financial.data.FinCarnetDetail
import net.orvya.feature.financial.data.FinCashFlow
import net.orvya.feature.financial.data.FinCategory
import net.orvya.feature.financial.data.FinCategoryList
import net.orvya.feature.financial.data.FinChargeAdjustInput
import net.orvya.feature.financial.data.FinChargeCapabilities
import net.orvya.feature.financial.data.FinChargeContactCandidates
import net.orvya.feature.financial.data.FinChargeDetail
import net.orvya.feature.financial.data.FinChargeFilters
import net.orvya.feature.financial.data.FinChargeInput
import net.orvya.feature.financial.data.FinChargeInvoiceView
import net.orvya.feature.financial.data.FinChargeLabels
import net.orvya.feature.financial.data.FinChargePeriod
import net.orvya.feature.financial.data.FinChargeProvider
import net.orvya.feature.financial.data.FinChargeResult
import net.orvya.feature.financial.data.FinChargeSettings
import net.orvya.feature.financial.data.FinChargeSummary
import net.orvya.feature.financial.data.FinChargesPage
import net.orvya.feature.financial.data.FinCostCenter
import net.orvya.feature.financial.data.FinEfiCertificate
import net.orvya.feature.financial.data.FinEfiStatement
import net.orvya.feature.financial.data.FinEntriesPage
import net.orvya.feature.financial.data.FinEntry
import net.orvya.feature.financial.data.FinEntryFilters
import net.orvya.feature.financial.data.FinEntryInput
import net.orvya.feature.financial.data.FinExpense
import net.orvya.feature.financial.data.FinExpenseCreateInput
import net.orvya.feature.financial.data.FinExpenseRowInput
import net.orvya.feature.financial.data.FinFlex
import net.orvya.feature.financial.data.FinHonorary
import net.orvya.feature.financial.data.FinMunicipalService
import net.orvya.feature.financial.data.FinToBillClient
import net.orvya.feature.financial.data.FinUpload
import net.orvya.feature.financial.data.FinancialBillingService
import net.orvya.feature.financial.data.FinancialChargesService
import net.orvya.feature.financial.data.FinancialService
import net.orvya.feature.financial.data.FinAccount
import net.orvya.kit.ApiClient
import net.orvya.kit.ApiConfiguration
import net.orvya.kit.BR
import net.orvya.kit.MemoryCredentialStore
import net.orvya.kit.OrvyaJson
import net.orvya.kit.Page
import net.orvya.kit.SessionCredentials
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Respostas no formato exato do backend (Model::serializeDate com milissegundos, DecimalValue sem zeros à direita,
 * Money::fromCents com 2 casas, datas civis como "AAAA-MM-DDT00:00:00.000Z"). Porte de `FinancialDecodingTests.swift`.
 */
class FinancialDecodingTest {
    private inline fun <reified T> decode(json: String): T = OrvyaJson.decodeFromString(json)

    companion object {
        // EntriesService::entryOut + list(): Pagination::toPage + totals.
        val entriesPage = """
        {"items":[{"id":"clx1","tenantId":"t1","direction":"IN","kind":"HONORARY","settled":false,"dueDate":"2026-11-03T00:00:00.000Z","settledAt":null,
        "counterpartId":"c1","description":"Honorários advocatícios","value":"2500","documentNumber":null,"categoryId":"cat1","costCenterId":null,
        "accountId":"acc1","matterId":null,"recurringMonthly":false,"recurrenceGroupId":null,"transferId":null,"billId":null,"chargeProvider":null,
        "chargeExternalId":null,"boletoUrl":null,"pixPayload":null,"chargeStatus":null,"chargeBillingType":null,"chargeUrl":null,"identificationField":null,
        "pixExpiresAt":null,"chargePaidValue":null,"chargeNetValue":null,"chargeLastEventAt":null,"createdById":"u1","createdAt":"2026-11-01T12:00:00.000Z",
        "deletedAt":null,"category":{"id":"cat1","name":"Honorários","color":"#1F7A4D","parentId":null},
        "account":{"id":"acc1","name":"Banco do Brasil — Conta corrente","chargeProvider":null,"chargeEnabled":false},"costCenter":null,
        "counterpart":{"id":"c1","name":"Maria Souza"},"attachments":[{"id":"9f86d081884c7d659a2feaa0c55ad015a3bf4f1b2b0b822cd15d6c15b0f00a08","index":0,"name":"recibo.pdf"}],
        "matter":null,"status":"overdue","isTransfer":false},
        {"id":"clx2","direction":"OUT","kind":"TRANSFER","settled":true,"dueDate":"2026-09-15T00:00:00.000Z","settledAt":"2026-09-15T00:00:00.000Z",
        "counterpartId":null,"description":"Reforço do caixa (para Caixa)","value":"3000","documentNumber":null,"categoryId":"tr","costCenterId":null,
        "accountId":"acc1","matterId":null,"recurringMonthly":false,"recurrenceGroupId":null,"transferId":"tr1","billId":null,
        "category":{"id":"tr","name":"Transferências","color":"#626E85","parentId":null},"account":{"id":"acc1","name":"BB","chargeProvider":"ASAAS","chargeEnabled":true},
        "costCenter":null,"counterpart":null,"attachments":[],"matter":null,"status":"settled","isTransfer":true}],
        "nextCursor":"MTAw","total":2,
        "totals":{"settledCount":1,"inPendingCount":1,"outPendingCount":0,"in":"2500.00","out":"0.00","balance":"2500.00","inSettled":"0.00","outSettled":"0.00",
        "settledBalance":"0.00","inPending":"2500.00","outPending":"0.00"}}
        """

        // TenantChargesService::view (Asaas) e groupCarnets (Efí).
        val chargesPage = """
        {"items":[{"id":"pay_abc","customerId":"cus_1","customerName":"Maria Souza","customerEmail":"maria@exemplo.com.br","contactId":"c1","value":"150.00",
        "netValue":"148.01","description":"Honorários de outubro","billingType":"BOLETO","billingTypeLabel":"Boleto Bancário","status":"PENDING",
        "statusLabel":"Aguardando pagamento","group":"PENDING","dueDate":"2026-12-05","paymentDate":null,"dateCreated":"2026-11-28","invoiceUrl":"https://sandbox.asaas.com/i/abc",
        "bankSlipUrl":"https://sandbox.asaas.com/b/pdf/abc","installment":null,"installmentNumber":null,"postalService":false,"fine":{"value":2,"type":"PERCENTAGE"},
        "interestPct":1,"discount":{"value":0,"type":"PERCENTAGE","dueDateLimitDays":0},"origin":null,"source":"ORVYA","editable":true,"removable":true,"printable":true,
        "invoice":{"id":"inv_1","status":"SCHEDULED","number":null,"pdfUrl":null},"kind":"CHARGE","carnet":null},
        {"id":"carnet:9988","customerId":null,"customerName":"João Lima","customerEmail":null,"contactId":null,"value":"600.00","netValue":null,"description":"Contrato",
        "billingType":"CARNET","billingTypeLabel":"Carnê","status":"UP_TO_DATE","statusLabel":"Em dia","group":"PENDING","dueDate":"2026-12-10","paymentDate":null,
        "dateCreated":"2026-11-10","invoiceUrl":"https://efi.example/c/1","bankSlipUrl":null,"installment":9988,"installmentNumber":null,"postalService":false,
        "fine":null,"interestPct":null,"discount":null,"origin":null,"source":"PROVIDER","editable":false,"removable":true,"printable":true,"invoice":null,
        "kind":"CARNET","carnet":{"id":"9988","parcels":6,"paid":1,"nextDueDate":"2026-12-10"}}],
        "total":2,"totalValue":"750.00","existing":2,"page":1,"pageSize":30}
        """
    }

    @Test
    fun entriesPageDecodesDatesMoneyAndTotals() {
        val page = decode<FinEntriesPage>(entriesPage)
        assertEquals(2, page.items.size)
        val e = page.items[0]
        assertEquals("data civil não recua um dia", LocalDate.of(2026, 11, 3), e.dueDate)
        assertNull(e.settledAt)
        assertEquals("2500", e.value)
        assertEquals(BR.money("2500.00"), BR.money(e.value))
        assertEquals("Vencida", e.statusLabel)
        assertEquals("Honorário", e.kindLabel)
        assertEquals(0, e.attachments?.first()?.index)
        assertNull(e.charge)
        assertTrue(page.items[1].transfer)
        assertEquals("Transferência", page.items[1].kindLabel)
        assertEquals("Paga", page.items[1].statusLabel)
        assertEquals("2500.00", page.totals?.inPending)
        assertEquals(1, page.totals?.inPendingCount)
        assertEquals("MTAw", page.nextCursor)
    }

    @Test
    fun entryDetailWithChargeAndBill() {
        val e = decode<FinEntry>(
            """
            {"id":"e9","direction":"IN","kind":"HONORARY","settled":false,"dueDate":"2026-12-10T00:00:00.000Z","settledAt":null,"counterpartId":"c1",
            "description":"Fatura nº 12 — Maria","value":"1802.5","documentNumber":"NF 10","categoryId":"cat1","accountId":"acc1","billId":"b12",
            "recurringMonthly":true,"recurrenceGroupId":"g1","transferId":null,"chargeExternalId":"pay_123","chargeStatus":"PENDING",
            "chargeUrl":"https://sandbox.asaas.com/i/123","boletoUrl":"https://sandbox.asaas.com/b/pdf/123","identificationField":"23793381286000000000300000000400000000000000",
            "pixPayload":"00020101021226820014br.gov.bcb.pix","status":"pending","isTransfer":false,"attachments":[],"matter":{"id":"m1","title":"Ação de cobrança"},
            "transfer":null,"bill":{"id":"b12","number":12,"status":"OPEN"},"recurrenceCount":12}
            """,
        )
        assertEquals(12, e.bill?.number)
        assertEquals(12, e.recurrenceCount)
        assertTrue(e.isRecurringSeries)
        val c = e.charge
        assertNotNull(c)
        assertEquals("Aguardando pagamento", c!!.statusLabel)
        assertEquals("00020101021226820014br.gov.bcb.pix", c.pix?.payload)
        assertEquals(44, c.identificationField?.length)
    }

    @Test
    fun accountsCategoriesAndCostCenters() {
        val accounts = decode<List<FinAccount>>(
            """
            [{"id":"acc1","name":"Caixa","kind":"OTHER","isDefault":true,"isActive":true,"startDate":null,"openingBalance":"2500","bankCode":null,"agency":null,
            "accountNumber":null,"managerContactId":null,"chargeProvider":null,"chargeEnabled":false,"chargeWalletId":null,"chargeEnvironment":null,"chargeKeyLast4":null,
            "chargeStatus":null,"chargeCredentialedAt":null,"chargeLastCheckAt":null,"chargeLastEventAt":null,"manager":null,"balance":"-120.50","pendingIn":"0.00",
            "pendingOut":"59.90","forecastBalance":"-180.40"},
            {"id":"acc2","name":"Banco do Brasil — Conta corrente","kind":"CHECKING","isDefault":false,"isActive":true,"startDate":"2026-04-01T00:00:00.000Z",
            "openingBalance":"15000","bankCode":"001 - Banco do Brasil","agency":"1234","accountNumber":"99999-9","managerContactId":"c7","chargeProvider":"EFI",
            "chargeEnabled":true,"chargeEnvironment":"SANDBOX","chargeKeyLast4":"a1b2","chargeStatus":"ACTIVE","manager":{"id":"c7","name":"Gerente BB"},
            "balance":"18320.00","pendingIn":"4200.00","pendingOut":"9000.00","forecastBalance":"13520.00"}]
            """,
        )
        assertEquals("Outros", accounts[0].kindLabel)
        assertFalse(accounts[0].isChargeAccount)
        assertEquals(0, BR.decimal(accounts[0].balance).compareTo(BigDecimal("-120.5")))
        assertEquals(LocalDate.of(2026, 4, 1), accounts[1].startDate)
        assertTrue(accounts[1].isChargeAccount)
        assertEquals("Gerente BB", accounts[1].manager?.name)
        assertEquals("Homologação", FinChargeLabels.environment(accounts[1].chargeProvider, accounts[1].chargeEnvironment))

        val cats = decode<FinCategoryList>(
            """
            {"count":4,"items":[{"id":"r1","tenantId":"t1","name":"Despesas gerais","color":"#626E85","parentId":null,"allowsEntries":false,"isSystem":false,
            "defaultFor":null,"status":"ACTIVE","entriesCount":0,"children":[{"id":"k1","name":"Aluguel","color":"#AA3333","parentId":"r1","allowsEntries":true,
            "isSystem":false,"defaultFor":null,"status":"ACTIVE","entriesCount":12},{"id":"k2","name":"Antiga","color":"#AA3333","parentId":"r1","allowsEntries":true,
            "isSystem":false,"defaultFor":null,"status":"INACTIVE","entriesCount":0}]},
            {"id":"r2","name":"Honorários","color":"#1F7A4D","parentId":null,"allowsEntries":true,"isSystem":true,"defaultFor":"HONORARY","status":"ACTIVE","entriesCount":40,"children":[]}]}
            """,
        )
        assertEquals(4, cats.flattened.size)
        assertEquals("raiz sem lançamento e filha inativa ficam fora", listOf("k1", "r2"), cats.entryOptions().map { it.category.id })
        assertEquals("a categoria atual continua visível", listOf("k1", "k2", "r2"), cats.entryOptions("k2").map { it.category.id })

        // createCategory devolve o modelo sem entriesCount/children.
        val created = decode<FinCategory>(
            """{"id":"n1","tenantId":"t1","name":"Nova","color":"#123456","parentId":null,"allowsEntries":true,"isSystem":false,"defaultFor":null,"status":"ACTIVE"}""",
        )
        assertNull(created.entriesCount)

        val centers = decode<List<FinCostCenter>>(
            """[{"id":"cc1","tenantId":"t1","name":"Trabalhista","status":"ACTIVE","entriesCount":3},{"id":"cc2","name":"Cível","status":"INACTIVE","entriesCount":0}]""",
        )
        assertEquals(1, centers.count { it.isActive })
    }

    @Test
    fun cashFlow() {
        val cell = """{"realized":"100.00","forecast":"150.00"}"""
        val cells = "[" + List(12) { cell }.joinToString(",") + "]"
        val months = (0 until 12).joinToString(",") { i ->
            """{"index":$i,"label":"M$i","kind":"${if (i < 10) "past" else if (i == 10) "current" else "future"}"}"""
        }
        val json = """{"year":2026,"currentMonth":10,"months":[$months],"openingBalance":$cells,"inflows":[{"categoryId":"r2","name":"Honorários","color":"#1F7A4D","parentName":null,"values":$cells}],"inflowTotal":$cells,"outflows":[{"categoryId":"k1","name":"Aluguel","color":"#AA3333","parentName":"Despesas gerais","values":$cells}],"outflowTotal":$cells,"transfers":null,"periodBalance":$cells,"closingBalance":$cells}"""
        val cf = decode<FinCashFlow>(json)
        assertEquals("current", cf.months[10].kind)
        assertEquals("Despesas gerais", cf.outflows.first().parentName)
        assertNull(cf.transfers)
        assertEquals("150.00", cf.closingBalance[11].value(useForecast = true))
    }

    @Test
    fun billsPreviewAndToBill() {
        val list = decode<FinBillList>(
            """
            {"items":[{"id":"b1","tenantId":"t1","number":7,"clientId":"c1","issueDate":"2026-10-01T00:00:00.000Z","dueDate":"2026-10-15T00:00:00.000Z",
            "grossValue":"5000","taxes":{"taxableBase":"5000.00","expensesTotal":"0.00","totalRetained":"307.50","simplesNacional":false,
            "items":[{"name":"PCC","pct":4.65,"base":"5000.00","value":"232.50","applied":true},{"name":"IRRF","pct":1.5,"base":"5000.00","value":"75.00","applied":true}]},
            "netValue":"4692.5","status":"PAID","paidAt":"2026-10-15T00:00:00.000Z","entryId":"e1","chargeProvider":null,"chargeExternalId":null,"chargeStatus":null,
            "chargeLastEventAt":null,"chargeUrl":null,"boletoUrl":null,"identificationField":null,"pixPayload":null,"notes":null,"createdAt":"2026-10-01T12:00:00.000Z",
            "client":{"id":"c1","name":"Maria Souza"},"entry":{"id":"e1","settled":true,"settledAt":"2026-10-15T00:00:00.000Z","accountId":"acc2"},"statusLabel":"Paga"}],
            "count":1,"totals":{"gross":"5000.00","net":"4692.50","paid":"4692.50"}}
            """,
        )
        val b = list.items[0]
        assertEquals(7, b.number)
        assertEquals("4.65", b.taxes?.items?.first()?.pct?.raw)
        assertEquals(1.5, b.taxes?.items?.last()?.pct?.double ?: 0.0, 0.0)
        assertEquals(LocalDate.of(2026, 10, 15), b.paidAt)
        assertFalse(b.isOpen)
        assertEquals("Paga", b.label)
        assertEquals("4692.50", list.totals.paid)

        val preview = decode<FinBillPreview>(
            """
            {"honoraries":"3000.00","expenses":"250.00","gross":"3250.00","net":"3065.50","taxes":{"taxableBase":"3000.00","expensesTotal":"250.00",
            "totalRetained":"184.50","simplesNacional":false,"items":[{"name":"PCC","pct":4.65,"base":"3000.00","value":"139.50","applied":true},
            {"name":"IRRF","pct":1.5,"base":"3000.00","value":"45.00","applied":true}]},"retainedCents":18450,"taxableCents":300000}
            """,
        )
        assertEquals(2, preview.taxes.items?.size)

        val client = decode<FinToBillClient>(
            """
            {"client":{"id":"c1","name":"Maria Souza","kind":"PERSON","simplesNacional":false},
            "honoraries":[{"id":"h1","tenantId":"t1","kind":"FIXED","description":"Honorários iniciais","dueDate":"2026-11-01T00:00:00.000Z","value":"1500",
            "successPct":null,"alertOnClose":false,"recurringMonthly":false,"status":"TO_BILL","receivedValue":null,"matterId":"m1","consultationId":null,
            "clientId":"c1","responsibleId":"u1","billId":null,"createdAt":"2026-10-01T12:00:00.000Z","deletedAt":null,"matter":{"id":"m1","title":"Ação trabalhista"}}],
            "expenses":[{"id":"x1","kind":"CLIENT_EXPENSE","date":"2026-10-20T00:00:00.000Z","value":"80.5","description":"Custas iniciais","attachmentKeys":[],
            "status":"TO_REIMBURSE","matterId":"m1","consultationId":null,"clientId":"c1","responsibleId":"u1","billId":null,"matter":null}],
            "taxRules":[{"name":"PCC","pct":4.65,"minRetention":10}],"simplesNacional":false}
            """,
        )
        assertEquals("Ação trabalhista", client.honoraries.first().matter?.label)
        assertEquals(LocalDate.of(2026, 10, 20), client.expenses.first().date)
    }

    @Test
    fun billingSettingsRoundTrip() {
        val s = decode<FinBillingSettings>(
            """{"tenantId":"t1","nextInvoiceNumber":13,"serviceType":null,"notes":null,"taxes":[{"name":"PCC","pct":4.65,"minRetention":10},{"name":"IRRF","pct":"1.5","minRetention":"10"}],"simplesNacional":false}""",
        )
        assertEquals(13, s.nextInvoiceNumber)
        assertEquals(1.5, s.taxes[1].pct.double, 0.0)
        val encoded = OrvyaJson.parseToJsonElement(OrvyaJson.encodeToString(ListSerializer(FinBillingTaxRule.serializer()), s.taxes))
        val expected = OrvyaJson.parseToJsonElement("""[{"minRetention":10,"name":"PCC","pct":4.65},{"minRetention":10,"name":"IRRF","pct":1.5}]""")
        assertEquals(expected, encoded)
    }

    @Test
    fun honorariesExpensesAndSummary() {
        val page = decode<Page<FinHonorary>>(
            """
            {"items":[{"id":"h2","kind":"SUCCESS_PERCENTAGE","description":"20% do proveito econômico","dueDate":null,"value":null,"successPct":"20",
            "alertOnClose":true,"recurringMonthly":false,"status":"PENDING_SUCCESS","receivedValue":null,"matterId":null,"consultationId":"q1","clientId":"c1",
            "responsibleId":"u1","billId":null,"client":{"id":"c1","name":"Maria Souza"},"matter":null,"consultation":{"id":"q1","subject":"Revisão de contrato"}}],
            "nextCursor":null,"total":1}
            """,
        )
        val h = page.items[0]
        assertTrue(h.isSuccess)
        assertTrue(h.isEditable)
        assertNull(h.dueDate)
        assertEquals("Revisão de contrato", h.consultation?.label)
        assertEquals("Aguardando êxito", h.statusLabel)

        val exp = decode<FinExpense>(
            """
            {"id":"x2","kind":"ADVANCE","date":"2026-11-02T00:00:00.000Z","value":"500","description":"Adiantamento para custas","status":"ADVANCED",
            "attachments":[{"id":"abc","index":0,"name":"comprovante.jpg"}],"matterId":"m1","consultationId":null,"clientId":"c1","responsibleId":"u1",
            "billId":null,"client":{"id":"c1","name":"Maria Souza"},"matter":{"id":"m1","title":"Ação trabalhista","type":"LAWSUIT"},"consultation":null}
            """,
        )
        assertTrue(exp.isAdvance)
        assertEquals("comprovante.jpg", exp.attachments?.first()?.name)

        val summary = decode<FinBillingSummary>(
            """
            {"honoraries":{"count":5,"gross":"9000.00","billedReceivedNet":"4692.50","toBillNet":"2815.50","toBillGross":"3000.00"},
            "expenses":{"count":2,"reimbursed":"0.00","toReimburse":"330.50"},"advances":{"count":1,"advanced":"500.00","used":"330.50","balance":"169.50"}}
            """,
        )
        assertFalse(summary.isEmpty)
        assertEquals("169.50", summary.advances.balance)
    }

    @Test
    fun chargeEmissionResult() {
        val r = decode<FinChargeResult>(
            """
            {"entryId":"e9","billId":null,"accountId":"acc2","chargeExternalId":"pay_123","status":"PENDING","billingType":"UNDEFINED","value":"1802.5",
            "dueDate":"2026-12-10","invoiceUrl":"https://sandbox.asaas.com/i/123","bankSlipUrl":"https://sandbox.asaas.com/b/pdf/123",
            "identificationField":"23793381286000000000300000000400000000000000","pix":{"payload":"000201010212","expiresAt":"2026-12-11T02:59:59.000Z"},
            "simulated":true,"environment":"SIMULATED"}
            """,
        )
        assertEquals(LocalDate.of(2026, 12, 10), r.dueDate)
        assertNotNull(r.pix?.expiresAt)
        assertEquals(true, r.simulated)
    }

    @Test
    fun chargesPageAsaasAndEfiCarnet() {
        val page = decode<FinChargesPage>(chargesPage)
        assertFalse(page.hasMore)
        val a = page.items[0]
        assertEquals(LocalDate.of(2026, 12, 5), a.due)
        assertEquals(2.0, a.fine?.value?.double ?: 0.0, 0.0)
        assertTrue(a.isEditable && a.isRemovable && a.isPrintable)
        assertEquals("https://sandbox.asaas.com/i/abc", a.paymentLink)
        val c = page.items[1]
        assertTrue(c.isCarnet)
        assertEquals("a Efí manda o carnê como número", "9988", c.installment?.raw)
        assertEquals("9988", c.carnet?.id?.raw)
        assertEquals(1, c.carnet?.paid)
    }

    @Test
    fun chargeSummaryProviderAndDetail() {
        val s = decode<FinChargeSummary>(
            """
            {"accountId":"acc2","provider":"ASAAS","environment":"SIMULATED","capabilities":{"customers":true,"invoices":true,"installments":true,
            "webhookAutoSetup":true,"billingTypes":["UNDEFINED","BOLETO","CREDIT_CARD","PIX"],"installmentBillingTypes":null,
            "editableFields":["value","dueDate","billingType","description","fine","interest","discount","postalService"],"fixedFine":true,"postalService":true,
            "feeReporting":true,"sandboxOverdue":true,"pixOnBoleto":false},"total":"450.00",
            "groups":{"RECEIVED":{"value":"300.00","netValue":"296.02","count":2,"customers":1,"share":0.6667},"CONFIRMED":{"value":"0.00","netValue":"0.00","count":0,"customers":0,"share":0},
            "PENDING":{"value":"150.00","netValue":"150.00","count":1,"customers":1,"share":0.3333},"OVERDUE":{"value":"0.00","netValue":"0.00","count":0,"customers":0,"share":0}}}
            """,
        )
        assertEquals(2, s.groups["RECEIVED"]?.count)
        assertEquals(0.0, s.groups["OVERDUE"]?.share ?: -1.0, 0.0)
        assertTrue(s.capabilities?.parcelable("BOLETO") == true)

        val efiCaps = decode<FinChargeCapabilities>(
            """{"customers":false,"invoices":false,"installments":true,"webhookAutoSetup":false,"billingTypes":["UNDEFINED","BOLETO","PIX","CREDIT_CARD","CARNET"],"installmentBillingTypes":["CARNET"],"editableFields":["dueDate"],"fixedFine":false,"postalService":false,"feeReporting":false,"sandboxOverdue":false,"pixOnBoleto":true}""",
        )
        assertFalse(efiCaps.parcelable("BOLETO"))
        assertTrue(efiCaps.parcelable("CARNET"))
        assertFalse(efiCaps.allowsInvoices)

        val view = decode<FinChargeProvider>(
            """
            {"accountId":"acc2","accountName":"BB","provider":"ASAAS","enabled":true,"environment":"SANDBOX","keyMasked":"${'$'}aact_hmlg_••••••••a1b2","walletId":"w1",
            "status":"WEBHOOK_PENDING","webhookUrl":"https://app.orvya.net/api/v1/webhooks/asaas/tenant/t1","webhookId":null,"lastEventAt":null,
            "credentialedAt":"2026-11-20T10:00:00.000Z","lastCheckAt":null,"settings":{"finePct":2,"interestPct":1,"discount":null,"instructions":null,
            "notifyPayer":false,"registerFees":true,"daysToWriteOff":null},"capabilities":null,"listSorts":["name","value","description","billingType","dueDate","created"],
            "contactLinks":true,"providers":["ASAAS","EFI"],"simulatedAvailable":true,"platformMode":"SIMULATED",
            "webhook":{"status":"WEBHOOK_PENDING","manualSetup":{"url":"https://app.orvya.net/api/v1/webhooks/asaas/tenant/t1","token":"tok"}}}
            """,
        )
        assertEquals(2.0, view.settings?.finePct?.double ?: 0.0, 0.0)
        assertEquals("tok", view.webhook?.manualSetup?.token)
        assertNotNull(view.credentialedAt)

        val detail = decode<FinChargeDetail>(
            """
            {"provider":"EFI","charge":{"id":"4455","customerId":null,"customerName":"João Lima","customerEmail":null,"contactId":null,"value":"100.00","netValue":null,
            "description":"Parcela 2 de 6. Contrato","billingType":"CARNET","billingTypeLabel":"Carnê","status":"PENDING","statusLabel":"Aguardando pagamento",
            "group":"PENDING","dueDate":"2027-01-10","paymentDate":null,"dateCreated":"2026-11-10","invoiceUrl":null,"bankSlipUrl":null,"installment":9988,
            "installmentNumber":2,"postalService":false,"fine":null,"interestPct":null,"discount":null,"origin":null,"source":"PROVIDER","editable":true,"removable":true,
            "printable":false,"invoice":null,"kind":"CHARGE","carnet":null},"customer":{"name":"João Lima","document":"12345678909","email":null,"phone":"45999990000",
            "address":null},"history":[{"at":"2026-11-10 15:16:52","message":"Cobrança criada"}],"items":[{"name":"Contrato","value":10000,"amount":1}],
            "links":{"view":"https://efi.example/v/4455","pdf":"https://efi.example/p/4455"},"carnet":{"id":9988,"parcel":2,"parcels":6},"createdAt":"2026-11-10 15:16:52"}
            """,
        )
        assertEquals(2, detail.charge.installmentNumber?.int)
        assertEquals(6, detail.carnet?.parcels)
        assertEquals(10000.0, detail.items?.first()?.value?.double ?: 0.0, 0.0)
        assertEquals("123.456.789-09", BR.document(detail.customer?.document))
        assertEquals("10/11/2026 15:16", FinFormat.providerDateTime(detail.createdAt))
    }

    @Test
    fun carnetContactsInvoiceAndEfi() {
        val carnet = decode<FinCarnetDetail>(
            """
            {"provider":"EFI","id":9988,"status":"UP_TO_DATE","statusLabel":"Em dia","value":"600.00","createdAt":"2026-11-10","parcelsCount":6,"paid":1,
            "nextDueDate":"2026-12-10","customer":{"name":"João Lima","document":null,"email":"joao@exemplo.com.br","phone":null,"address":null},"history":[],"items":[],
            "links":{"view":"https://efi.example/c/1","pdf":null,"cover":null},
            "parcels":[{"id":"4454","customerName":"João Lima","value":"100.00","status":"RECEIVED","group":"RECEIVED","dueDate":"2026-11-10","installmentNumber":1,
            "links":{"view":null,"pdf":null},"canceled":false,"kind":"CHARGE"}]}
            """,
        )
        assertEquals(false, carnet.parcels.first().canceled)
        assertEquals("9988", carnet.id.raw)

        val cand = decode<FinChargeContactCandidates>(
            """{"payer":{"name":"João Lima","document":"12345678909","email":null},"linked":null,"candidates":[{"id":"c1","name":"João Lima","kind":"PERSON","email":null},{"id":"c2","name":"João L.","kind":"PERSON","email":"j@x.com"}],"duplicate":true}""",
        )
        assertTrue(cand.duplicate)

        val inv = decode<FinChargeInvoiceView>(
            """{"invoice":null,"canIssue":true,"defaults":{"serviceDescription":"Honorários","value":"150.00","effectiveDate":"2026-11-28","customerName":"Maria Souza"}}""",
        )
        assertTrue(inv.canIssue)

        val services = decode<List<FinMunicipalService>>("""[{"id":"123","description":"17.14 - Advocacia","issTax":5},{"id":456,"description":"Outros","issTax":null}]""")
        assertEquals("456", services[1].id.raw)

        val cert = decode<FinEfiCertificate>(
            """{"accountId":"acc2","environment":"PRODUCTION","required":true,"present":true,"fingerprint":"AB:CD","expiresAt":"2027-05-01T00:00:00.000Z","expiringSoon":false,"expired":false,"available":true,"statementSyncedAt":null,"probes":[{"scope":"gn.balance.read","label":"Saldo","ok":true,"message":null}]}""",
        )
        assertTrue(cert.present)
        assertEquals(1, cert.probes?.size)

        val st = decode<FinEfiStatement>(
            """{"from":"2026-11-01","to":"2026-11-28","items":[{"id":"l:1","source":"PIX_IN","sourceLabel":"Pix recebido","direction":"IN","amount":"150.00","occurredAt":"2026-11-20T13:00:00.000Z","date":"2026-11-20","dateOnly":false,"status":"REALIZADO","statusLabel":"Realizado","counted":true,"counterpartName":"Maria","counterpartDoc":"***.456.789-**","counterpartBank":null,"description":null,"txid":"tx1","endToEndId":"E1","chargeId":null,"ref":null}],"total":1,"page":1,"pageSize":50,"totals":{"in":"150.00","out":"0.00","net":"150.00"},"syncedAt":null}""",
        )
        assertEquals("Pix recebido", st.items.first().sourceLabel)
        assertFalse(st.hasMore)
    }

    // MARK: - Pedidos

    private fun client(server: MockWebServer) =
        ApiClient(ApiConfiguration(server.url("/").toString()), MemoryCredentialStore(SessionCredentials(sessionToken = "s", csrfToken = "c")))

    @Test
    fun entryQueryAndUpdateBody() = runBlocking {
        val server = MockWebServer()
        server.enqueue(MockResponse().setBody(entriesPage))
        server.enqueue(
            MockResponse().setBody(
                """{"id":"clx1","direction":"IN","kind":"STANDALONE","settled":false,"dueDate":"2026-11-03T00:00:00.000Z","description":"x","value":"1","categoryId":"c","accountId":"a","status":"pending"}""",
            ),
        )
        server.start()
        try {
            val svc = FinancialService(client(server))
            val month = FinEntryFilters.month(2026, 2)
            assertEquals(LocalDate.of(2026, 2, 28), month.second)
            svc.entries(FinEntryFilters(q = "  ", from = month.first, to = month.second, accountIds = listOf("a1", "a2"), direction = "IN", status = "overdue"), "MTAw", 100)
            val get = server.takeRequest()
            val url = get.requestUrl!!
            assertEquals("/api/v1/financial/entries", url.encodedPath)
            assertEquals("2026-02-01", url.queryParameter("from"))
            assertEquals("2026-02-28", url.queryParameter("to"))
            assertEquals("a1,a2", url.queryParameter("accountId"))
            assertEquals("overdue", url.queryParameter("status"))
            assertEquals("MTAw", url.queryParameter("cursor"))
            assertNull("busca vazia não vai", url.queryParameter("q"))

            val input = FinEntryInput(
                "IN", "STANDALONE", false, LocalDate.of(2026, 11, 3), null, "c1", "x", "1.00", null, "c", null, "a", null,
                recurringMonthly = true, scope = "following",
            )
            svc.updateEntry("clx1", input)
            val put = server.takeRequest()
            assertEquals("PUT", put.method)
            val body = OrvyaJson.parseToJsonElement(put.body.readUtf8()).jsonObject
            assertFalse("a edição não manda direction", body.containsKey("direction"))
            assertFalse(body.containsKey("recurringMonthly"))
            assertEquals("following", body["scope"]?.jsonPrimitive?.content)
            assertEquals("opcional vazio vai como null para limpar", JsonNull, body["costCenterId"])
            assertEquals("2026-11-03", body["dueDate"]?.jsonPrimitive?.content)
        } finally {
            server.shutdown()
        }
    }

    @Test
    fun expenseMultipartUsesRowFieldNames() = runBlocking {
        val server = MockWebServer()
        server.enqueue(MockResponse().setResponseCode(201).setBody("[]"))
        server.start()
        try {
            val links = FinBillingLinks("m1", null, "c1", "u1")
            val today = LocalDate.of(2026, 11, 30)
            val input = FinExpenseCreateInput(
                "CLIENT_EXPENSE", listOf(FinExpenseRowInput(today, "10.00", "Custas"), FinExpenseRowInput(today, "5.00", "Correio")), links,
            )
            FinancialBillingService(client(server)).createExpenses(input, mapOf(1 to listOf(FinUpload("a.pdf", "%PDF-1".toByteArray(), "application/pdf"))))
            val req = server.takeRequest()
            assertTrue(req.getHeader("Content-Type")?.startsWith("multipart/form-data") == true)
            val raw = req.body.readUtf8()
            assertTrue(raw.contains("name=\"data\""))
            assertTrue(raw.contains("name=\"files.1\"; filename=\"a.pdf\""))
            assertTrue("vínculo vazio vai como null", raw.contains("\"consultationId\":null"))
        } finally {
            server.shutdown()
        }
    }

    @Test
    fun chargeListQueryAndPeriods() = runBlocking {
        val server = MockWebServer()
        server.enqueue(MockResponse().setBody(chargesPage))
        server.enqueue(MockResponse().setResponseCode(204))
        server.start()
        try {
            val svc = FinancialChargesService(client(server))
            val today = LocalDate.of(2026, 1, 15)
            val last = FinChargePeriod.LAST_MONTH.range(today)
            assertEquals(LocalDate.of(2025, 12, 1), last.first)
            assertEquals(LocalDate.of(2025, 12, 31), last.second)
            assertEquals(LocalDate.of(2025, 12, 17), FinChargePeriod.LAST_30.range(today).first)
            assertNull(FinChargePeriod.ALL.range(today).first)
            val filters = FinChargeFilters(last.first, last.second, status = "OVERDUE", q = "maria", sort = "created", ascending = true, fresh = true)
            svc.list("acc2", filters, 2, 30)
            val url = server.takeRequest().requestUrl!!
            val expected = mapOf(
                "accountId" to "acc2", "from" to "2025-12-01", "status" to "OVERDUE", "q" to "maria", "sort" to "created", "dir" to "asc",
                "page" to "2", "pageSize" to "30", "fresh" to "true",
            )
            expected.forEach { (k, v) -> assertEquals("$k em $url", v, url.queryParameter(k)) }
            svc.remove("carnet:9988", "acc2")
            val del = server.takeRequest()
            assertEquals("DELETE", del.method)
            assertEquals("carnet:9988", del.requestUrl!!.pathSegments.last())
            assertEquals("acc2", del.requestUrl!!.queryParameter("accountId"))
        } finally {
            server.shutdown()
        }
    }

    @Test
    fun chargeInputEncoding() {
        val input = FinChargeInput.of(
            "a", "c", "BOLETO", "150.00", LocalDate.of(2026, 12, 5), 1.0, FinChargeAdjustInput("PERCENTAGE", 2.0),
            FinChargeAdjustInput("FIXED", 10.0, 5), null, false, 3,
        )
        val json = OrvyaJson.encodeToJsonElement(FinChargeInput.serializer(), input).jsonObject
        assertEquals("2026-12-05", json["dueDate"]?.jsonPrimitive?.content)
        assertEquals("3", json["installmentCount"]?.jsonPrimitive?.content)
        assertEquals("5", (json["discount"] as JsonObject)["dueDateLimitDays"]?.jsonPrimitive?.content)
        assertNull((json["fine"] as JsonObject)["dueDateLimitDays"])
        val settings = FinChargeSettings(discount = null, instructions = null, daysToWriteOff = null).toJson()
        assertEquals(JsonNull, settings["discount"])
        assertEquals("2", settings["finePct"]?.jsonPrimitive?.content)
    }

    @Test
    fun finFlex() {
        assertEquals(listOf("1.50", "4.65", "10", "1"), decode<List<FinFlex>>("""["1.50", 4.65, 10, true]""").map { it.raw })
        assertEquals(0, FinFlex("4.65").decimal.compareTo(BigDecimal("4.65")))
        assertEquals("12", FinFlex(12.0).raw)
    }

    // MARK: - Regras locais (dinheiro, somas e filtros)

    @Test
    fun moneyInputAndApiRoundTrip() {
        assertEquals("1.234,50", FinFormat.input("1234.5"))
        assertEquals("", FinFormat.input(null))
        assertEquals("1234.56", FinFormat.api("1.234,56"))
        assertEquals("-120.50", FinFormat.api("-120,5"))
        assertNull(FinFormat.api("   "))
        assertEquals(2.5, FinFormat.number("2,5"), 0.0)
        assertEquals("ponto sem vírgula é a casa decimal", 2.5, FinFormat.number("2.5"), 0.0)
        assertEquals(1234.5, FinFormat.number("1.234,5"), 0.0)
        assertEquals("2,5", FinFormat.numberInput(2.5))
        assertEquals("4,65", FinFormat.pct("4.65"))
        assertEquals("− " + BR.money("10"), FinFormat.signedMoney("10", "OUT"))
        assertTrue(FinFormat.isNegative("-0.01"))
        assertFalse(FinFormat.isNegative("0"))
    }

    @Test
    fun balanceSumsUseDecimals() {
        // Saldo e previsão somam as contas ativas sem erro de ponto flutuante (0,1 + 0,2 = 0,30).
        val balances = listOf("0.10", "0.20", "-0.05", null)
        val sum = balances.fold(BigDecimal.ZERO) { acc, v -> acc + BR.decimal(v) }
        assertEquals(0, sum.compareTo(BigDecimal("0.25")))
        assertEquals(BR.money("0.25"), BR.money(sum))
        // Soma escolhida para a fatura (honorários e despesas).
        val chosen = listOf("1500", "80.5", "0.33").fold(BigDecimal.ZERO) { acc, v -> acc + BR.decimal(v) }
        assertEquals(BR.money("1580.83"), BR.money(chosen))
        // Parcelas: o valor de cada uma em centavos.
        assertEquals(BR.money("33.33"), BR.money(FinFormat.amount("100,00").divide(BigDecimal(3), 2, java.math.RoundingMode.HALF_EVEN)))
    }

    @Test
    fun entryListFiltersBuildMonthBounds() {
        val f = FinEntryListFilters(2024, 2, q = "x", accountId = "a1", status = "settled")
        val api = f.api
        assertEquals(LocalDate.of(2024, 2, 1), api.from)
        assertEquals("ano bissexto", LocalDate.of(2024, 2, 29), api.to)
        assertEquals(listOf("a1"), api.accountIds)
        assertEquals(emptyList<String>(), api.categoryIds)
        assertNull(api.direction)
        assertEquals("settled", api.status)
        assertEquals(2, f.activeCount)
    }

    @Test
    fun chargePeriodsAcrossYears() {
        val today = LocalDate.of(2026, 12, 20)
        val next = FinChargePeriod.NEXT_MONTH.range(today)
        assertEquals(LocalDate.of(2027, 1, 1), next.first)
        assertEquals(LocalDate.of(2027, 1, 31), next.second)
        val year = FinChargePeriod.THIS_YEAR.range(today)
        assertEquals(LocalDate.of(2026, 1, 1), year.first)
        assertEquals(LocalDate.of(2026, 12, 31), year.second)
    }

    @Test
    fun entryInputSendsExplicitNulls() {
        val json = FinEntryInput("OUT", "STANDALONE", true, LocalDate.of(2026, 5, 2), LocalDate.of(2026, 5, 3), "c1", "Aluguel", "1200.00", null, "k1", null, "a", null).toJson()
        assertEquals("OUT", json["direction"]?.jsonPrimitive?.content)
        assertEquals("2026-05-03", json["settledAt"]?.jsonPrimitive?.content)
        assertEquals(JsonNull, json["documentNumber"])
        assertEquals(JsonNull, json["matterId"])
        assertFalse(json.containsKey("scope"))
    }

    @Test
    fun honoraryAndExpenseBodiesKeepEmptyLinksAsNull() {
        val links = FinBillingLinks(null, "q1", "c1", "u1")
        val body = net.orvya.feature.financial.data.FinHonoraryCreateInput(
            "FIXED", listOf(net.orvya.feature.financial.data.FinHonoraryRowInput(LocalDate.of(2026, 1, 10), "100.00", "Inicial", true)), links = links,
        ).toJson()
        assertEquals(JsonNull, body["matterId"])
        assertEquals("q1", body["consultationId"]?.jsonPrimitive?.content)
        assertEquals("2026-01-10", body["items"]!!.jsonArray[0].jsonObject["dueDate"]?.jsonPrimitive?.content)
        assertFalse(body.containsKey("successPct"))
    }

    @Test
    fun qrCodeEncodesPixPayload() {
        val pix = "00020101021226820014br.gov.bcb.pix2560qrpix.example.com/v2/cobv/9d36b84fc70b478fb95c12729b90ca25520400005303986540510.005802BR5905Orvya6008Cascavel62070503***6304ABCD"
        val m = QrMatrix.encode(pix)
        assertNotNull(m)
        // Versão mínima que cabe (byte, correção M): tamanho 4·v + 17, com os padrões de localização nos cantos.
        assertTrue(m!!.size >= 21 && (m.size - 17) % 4 == 0)
        assertTrue(m[0, 0] && m[6, 0] && m[0, 6] && !m[1, 1])
        assertTrue(m[m.size - 1, 0] && m[0, m.size - 1])
    }
}
