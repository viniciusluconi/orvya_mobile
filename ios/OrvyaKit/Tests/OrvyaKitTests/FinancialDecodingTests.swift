import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import OrvyaKit

/// Respostas no formato exato do backend (Model::serializeDate com milissegundos, DecimalValue sem zeros à direita,
/// Money::fromCents com 2 casas, datas civis como "AAAA-MM-DDT00:00:00.000Z").
final class FinancialDecodingTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try OrvyaJSON.decoder().decode(T.self, from: Data(json.utf8))
    }

    // EntriesService::entryOut + list(): Pagination::toPage + totals.
    static let entriesPage = #"""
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
    """#

    func testEntriesPageDecodesDatesMoneyAndTotals() throws {
        let page = try decode(FinEntriesPage.self, Self.entriesPage)
        XCTAssertEqual(page.items.count, 2)
        let e = page.items[0]
        XCTAssertEqual(e.dueDate.iso, "2026-11-03", "data civil não recua um dia")
        XCTAssertNil(e.settledAt)
        XCTAssertEqual(e.value, "2500")
        XCTAssertEqual(BR.money(e.value), BR.money("2500.00"))
        XCTAssertEqual(e.statusLabel, "Vencida")
        XCTAssertEqual(e.kindLabel, "Honorário")
        XCTAssertEqual(e.attachments?.first?.index, 0)
        XCTAssertNil(e.charge)
        XCTAssertTrue(page.items[1].transfer)
        XCTAssertEqual(page.items[1].kindLabel, "Transferência")
        XCTAssertEqual(page.items[1].statusLabel, "Paga")
        XCTAssertEqual(page.totals?.inPending, "2500.00")
        XCTAssertEqual(page.totals?.inPendingCount, 1)
        XCTAssertEqual(page.page.nextCursor, "MTAw")
    }

    func testEntryDetailWithChargeAndBill() throws {
        let json = #"""
        {"id":"e9","direction":"IN","kind":"HONORARY","settled":false,"dueDate":"2026-12-10T00:00:00.000Z","settledAt":null,"counterpartId":"c1",
        "description":"Fatura nº 12 — Maria","value":"1802.5","documentNumber":"NF 10","categoryId":"cat1","accountId":"acc1","billId":"b12",
        "recurringMonthly":true,"recurrenceGroupId":"g1","transferId":null,"chargeExternalId":"pay_123","chargeStatus":"PENDING",
        "chargeUrl":"https://sandbox.asaas.com/i/123","boletoUrl":"https://sandbox.asaas.com/b/pdf/123","identificationField":"23793381286000000000300000000400000000000000",
        "pixPayload":"00020101021226820014br.gov.bcb.pix","status":"pending","isTransfer":false,"attachments":[],"matter":{"id":"m1","title":"Ação de cobrança"},
        "transfer":null,"bill":{"id":"b12","number":12,"status":"OPEN"},"recurrenceCount":12}
        """#
        let e = try decode(FinEntry.self, json)
        XCTAssertEqual(e.bill?.number, 12)
        XCTAssertEqual(e.recurrenceCount, 12)
        XCTAssertTrue(e.isRecurringSeries)
        let c = try XCTUnwrap(e.charge)
        XCTAssertEqual(c.statusLabel, "Aguardando pagamento")
        XCTAssertEqual(c.pix?.payload, "00020101021226820014br.gov.bcb.pix")
        XCTAssertEqual(c.identificationField?.count, 44)
    }

    func testAccountsCategoriesAndCostCenters() throws {
        let accounts = try decode([FinAccount].self, #"""
        [{"id":"acc1","name":"Caixa","kind":"OTHER","isDefault":true,"isActive":true,"startDate":null,"openingBalance":"2500","bankCode":null,"agency":null,
        "accountNumber":null,"managerContactId":null,"chargeProvider":null,"chargeEnabled":false,"chargeWalletId":null,"chargeEnvironment":null,"chargeKeyLast4":null,
        "chargeStatus":null,"chargeCredentialedAt":null,"chargeLastCheckAt":null,"chargeLastEventAt":null,"manager":null,"balance":"-120.50","pendingIn":"0.00",
        "pendingOut":"59.90","forecastBalance":"-180.40"},
        {"id":"acc2","name":"Banco do Brasil — Conta corrente","kind":"CHECKING","isDefault":false,"isActive":true,"startDate":"2026-04-01T00:00:00.000Z",
        "openingBalance":"15000","bankCode":"001 - Banco do Brasil","agency":"1234","accountNumber":"99999-9","managerContactId":"c7","chargeProvider":"EFI",
        "chargeEnabled":true,"chargeEnvironment":"SANDBOX","chargeKeyLast4":"a1b2","chargeStatus":"ACTIVE","manager":{"id":"c7","name":"Gerente BB"},
        "balance":"18320.00","pendingIn":"4200.00","pendingOut":"9000.00","forecastBalance":"13520.00"}]
        """#)
        XCTAssertEqual(accounts[0].kindLabel, "Outros")
        XCTAssertFalse(accounts[0].isChargeAccount)
        XCTAssertEqual(Decimal(finAPI: accounts[0].balance), Decimal(string: "-120.5"))
        XCTAssertEqual(accounts[1].startDate?.iso, "2026-04-01")
        XCTAssertTrue(accounts[1].isChargeAccount)
        XCTAssertEqual(accounts[1].manager?.name, "Gerente BB")
        XCTAssertEqual(FinChargeLabels.environment(provider: accounts[1].chargeProvider, accounts[1].chargeEnvironment), "Homologação")

        let cats = try decode(FinCategoryList.self, #"""
        {"count":4,"items":[{"id":"r1","tenantId":"t1","name":"Despesas gerais","color":"#626E85","parentId":null,"allowsEntries":false,"isSystem":false,
        "defaultFor":null,"status":"ACTIVE","entriesCount":0,"children":[{"id":"k1","name":"Aluguel","color":"#AA3333","parentId":"r1","allowsEntries":true,
        "isSystem":false,"defaultFor":null,"status":"ACTIVE","entriesCount":12},{"id":"k2","name":"Antiga","color":"#AA3333","parentId":"r1","allowsEntries":true,
        "isSystem":false,"defaultFor":null,"status":"INACTIVE","entriesCount":0}]},
        {"id":"r2","name":"Honorários","color":"#1F7A4D","parentId":null,"allowsEntries":true,"isSystem":true,"defaultFor":"HONORARY","status":"ACTIVE","entriesCount":40,"children":[]}]}
        """#)
        XCTAssertEqual(cats.flattened.count, 4)
        let options = cats.entryOptions()
        XCTAssertEqual(options.map(\.category.id), ["k1", "r2"], "raiz sem lançamento e filha inativa ficam fora")
        XCTAssertEqual(cats.entryOptions(current: "k2").map(\.category.id), ["k1", "k2", "r2"], "a categoria atual continua visível")

        // createCategory devolve o modelo sem entriesCount/children.
        let created = try decode(FinCategory.self, ##"{"id":"n1","tenantId":"t1","name":"Nova","color":"#123456","parentId":null,"allowsEntries":true,"isSystem":false,"defaultFor":null,"status":"ACTIVE"}"##)
        XCTAssertNil(created.entriesCount)

        let centers = try decode([FinCostCenter].self, #"[{"id":"cc1","tenantId":"t1","name":"Trabalhista","status":"ACTIVE","entriesCount":3},{"id":"cc2","name":"Cível","status":"INACTIVE","entriesCount":0}]"#)
        XCTAssertEqual(centers.filter(\.isActive).count, 1)
    }

    func testCashFlow() throws {
        let cell = #"{"realized":"100.00","forecast":"150.00"}"#
        let cells = "[" + Array(repeating: cell, count: 12).joined(separator: ",") + "]"
        let months = (0..<12).map { #"{"index":\#($0),"label":"M\#($0)","kind":"\#($0 < 10 ? "past" : $0 == 10 ? "current" : "future")"}"# }.joined(separator: ",")
        let json = ##"{"year":2026,"currentMonth":10,"months":[\##(months)],"openingBalance":\##(cells),"inflows":[{"categoryId":"r2","name":"Honorários","color":"#1F7A4D","parentName":null,"values":\##(cells)}],"inflowTotal":\##(cells),"outflows":[{"categoryId":"k1","name":"Aluguel","color":"#AA3333","parentName":"Despesas gerais","values":\##(cells)}],"outflowTotal":\##(cells),"transfers":null,"periodBalance":\##(cells),"closingBalance":\##(cells)}"##
        let cf = try decode(FinCashFlow.self, json)
        XCTAssertEqual(cf.months[10].kind, "current")
        XCTAssertEqual(cf.outflows.first?.parentName, "Despesas gerais")
        XCTAssertNil(cf.transfers)
        XCTAssertEqual(cf.closingBalance[11].value(forecast: true), "150.00")
    }

    func testBillsPreviewAndToBill() throws {
        let list = try decode(FinBillList.self, #"""
        {"items":[{"id":"b1","tenantId":"t1","number":7,"clientId":"c1","issueDate":"2026-10-01T00:00:00.000Z","dueDate":"2026-10-15T00:00:00.000Z",
        "grossValue":"5000","taxes":{"taxableBase":"5000.00","expensesTotal":"0.00","totalRetained":"307.50","simplesNacional":false,
        "items":[{"name":"PCC","pct":4.65,"base":"5000.00","value":"232.50","applied":true},{"name":"IRRF","pct":1.5,"base":"5000.00","value":"75.00","applied":true}]},
        "netValue":"4692.5","status":"PAID","paidAt":"2026-10-15T00:00:00.000Z","entryId":"e1","chargeProvider":null,"chargeExternalId":null,"chargeStatus":null,
        "chargeLastEventAt":null,"chargeUrl":null,"boletoUrl":null,"identificationField":null,"pixPayload":null,"notes":null,"createdAt":"2026-10-01T12:00:00.000Z",
        "client":{"id":"c1","name":"Maria Souza"},"entry":{"id":"e1","settled":true,"settledAt":"2026-10-15T00:00:00.000Z","accountId":"acc2"},"statusLabel":"Paga"}],
        "count":1,"totals":{"gross":"5000.00","net":"4692.50","paid":"4692.50"}}
        """#)
        let b = list.items[0]
        XCTAssertEqual(b.number, 7)
        XCTAssertEqual(b.taxes?.items?.first?.pct.raw, "4.65")
        XCTAssertEqual(b.taxes?.items?.last?.pct.double, 1.5)
        XCTAssertEqual(b.paidAt?.iso, "2026-10-15")
        XCTAssertFalse(b.isOpen)
        XCTAssertEqual(b.label, "Paga")
        XCTAssertEqual(list.totals.paid, "4692.50")

        let preview = try decode(FinBillPreview.self, #"""
        {"honoraries":"3000.00","expenses":"250.00","gross":"3250.00","net":"3065.50","taxes":{"taxableBase":"3000.00","expensesTotal":"250.00",
        "totalRetained":"184.50","simplesNacional":false,"items":[{"name":"PCC","pct":4.65,"base":"3000.00","value":"139.50","applied":true},
        {"name":"IRRF","pct":1.5,"base":"3000.00","value":"45.00","applied":true}]},"retainedCents":18450,"taxableCents":300000}
        """#)
        XCTAssertEqual(preview.taxes.items?.count, 2)

        let client = try decode(FinToBillClient.self, #"""
        {"client":{"id":"c1","name":"Maria Souza","kind":"PERSON","simplesNacional":false},
        "honoraries":[{"id":"h1","tenantId":"t1","kind":"FIXED","description":"Honorários iniciais","dueDate":"2026-11-01T00:00:00.000Z","value":"1500",
        "successPct":null,"alertOnClose":false,"recurringMonthly":false,"status":"TO_BILL","receivedValue":null,"matterId":"m1","consultationId":null,
        "clientId":"c1","responsibleId":"u1","billId":null,"createdAt":"2026-10-01T12:00:00.000Z","deletedAt":null,"matter":{"id":"m1","title":"Ação trabalhista"}}],
        "expenses":[{"id":"x1","kind":"CLIENT_EXPENSE","date":"2026-10-20T00:00:00.000Z","value":"80.5","description":"Custas iniciais","attachmentKeys":[],
        "status":"TO_REIMBURSE","matterId":"m1","consultationId":null,"clientId":"c1","responsibleId":"u1","billId":null,"matter":null}],
        "taxRules":[{"name":"PCC","pct":4.65,"minRetention":10}],"simplesNacional":false}
        """#)
        XCTAssertEqual(client.honoraries.first?.matter?.label, "Ação trabalhista")
        XCTAssertEqual(client.expenses.first?.date.iso, "2026-10-20")
    }

    func testBillingSettingsRoundTrip() throws {
        let s = try decode(FinBillingSettings.self, #"{"tenantId":"t1","nextInvoiceNumber":13,"serviceType":null,"notes":null,"taxes":[{"name":"PCC","pct":4.65,"minRetention":10},{"name":"IRRF","pct":"1.5","minRetention":"10"}],"simplesNacional":false}"#)
        XCTAssertEqual(s.nextInvoiceNumber, 13)
        XCTAssertEqual(s.taxes[1].pct.double, 1.5)
        let encoded = String(decoding: try OrvyaJSON.encoder().encode(s.taxes), as: UTF8.self)
        XCTAssertEqual(encoded, #"[{"minRetention":10,"name":"PCC","pct":4.65},{"minRetention":10,"name":"IRRF","pct":1.5}]"#)
    }

    func testHonorariesExpensesAndSummary() throws {
        let page = try decode(Page<FinHonorary>.self, #"""
        {"items":[{"id":"h2","kind":"SUCCESS_PERCENTAGE","description":"20% do proveito econômico","dueDate":null,"value":null,"successPct":"20",
        "alertOnClose":true,"recurringMonthly":false,"status":"PENDING_SUCCESS","receivedValue":null,"matterId":null,"consultationId":"q1","clientId":"c1",
        "responsibleId":"u1","billId":null,"client":{"id":"c1","name":"Maria Souza"},"matter":null,"consultation":{"id":"q1","subject":"Revisão de contrato"}}],
        "nextCursor":null,"total":1}
        """#)
        let h = page.items[0]
        XCTAssertTrue(h.isSuccess)
        XCTAssertTrue(h.isEditable)
        XCTAssertNil(h.dueDate)
        XCTAssertEqual(h.consultation?.label, "Revisão de contrato")
        XCTAssertEqual(h.statusLabel, "Aguardando êxito")

        let exp = try decode(FinExpense.self, #"""
        {"id":"x2","kind":"ADVANCE","date":"2026-11-02T00:00:00.000Z","value":"500","description":"Adiantamento para custas","status":"ADVANCED",
        "attachments":[{"id":"abc","index":0,"name":"comprovante.jpg"}],"matterId":"m1","consultationId":null,"clientId":"c1","responsibleId":"u1",
        "billId":null,"client":{"id":"c1","name":"Maria Souza"},"matter":{"id":"m1","title":"Ação trabalhista","type":"LAWSUIT"},"consultation":null}
        """#)
        XCTAssertTrue(exp.isAdvance)
        XCTAssertEqual(exp.attachments?.first?.name, "comprovante.jpg")

        let summary = try decode(FinBillingSummary.self, #"""
        {"honoraries":{"count":5,"gross":"9000.00","billedReceivedNet":"4692.50","toBillNet":"2815.50","toBillGross":"3000.00"},
        "expenses":{"count":2,"reimbursed":"0.00","toReimburse":"330.50"},"advances":{"count":1,"advanced":"500.00","used":"330.50","balance":"169.50"}}
        """#)
        XCTAssertFalse(summary.isEmpty)
        XCTAssertEqual(summary.advances.balance, "169.50")
    }

    func testChargeEmissionResult() throws {
        let r = try decode(FinChargeResult.self, #"""
        {"entryId":"e9","billId":null,"accountId":"acc2","chargeExternalId":"pay_123","status":"PENDING","billingType":"UNDEFINED","value":"1802.5",
        "dueDate":"2026-12-10","invoiceUrl":"https://sandbox.asaas.com/i/123","bankSlipUrl":"https://sandbox.asaas.com/b/pdf/123",
        "identificationField":"23793381286000000000300000000400000000000000","pix":{"payload":"000201010212","expiresAt":"2026-12-11T02:59:59.000Z"},
        "simulated":true,"environment":"SIMULATED"}
        """#)
        XCTAssertEqual(r.dueDate?.iso, "2026-12-10")
        XCTAssertNotNil(r.pix?.expiresAt)
        XCTAssertEqual(r.simulated, true)
    }

    // TenantChargesService::view (Asaas) e groupCarnets (Efí).
    static let chargesPage = #"""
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
    """#

    func testChargesPageAsaasAndEfiCarnet() throws {
        let page = try decode(FinChargesPage.self, Self.chargesPage)
        XCTAssertFalse(page.hasMore)
        let a = page.items[0]
        XCTAssertEqual(a.due?.iso, "2026-12-05")
        XCTAssertEqual(a.fine?.value?.double, 2)
        XCTAssertTrue(a.isEditable && a.isRemovable && a.isPrintable)
        XCTAssertEqual(a.paymentLink, "https://sandbox.asaas.com/i/abc")
        let c = page.items[1]
        XCTAssertTrue(c.isCarnet)
        XCTAssertEqual(c.installment?.raw, "9988", "a Efí manda o carnê como número")
        XCTAssertEqual(c.carnet?.id.raw, "9988")
        XCTAssertEqual(c.carnet?.paid, 1)
    }

    func testChargeSummaryProviderAndDetail() throws {
        let s = try decode(FinChargeSummary.self, #"""
        {"accountId":"acc2","provider":"ASAAS","environment":"SIMULATED","capabilities":{"customers":true,"invoices":true,"installments":true,
        "webhookAutoSetup":true,"billingTypes":["UNDEFINED","BOLETO","CREDIT_CARD","PIX"],"installmentBillingTypes":null,
        "editableFields":["value","dueDate","billingType","description","fine","interest","discount","postalService"],"fixedFine":true,"postalService":true,
        "feeReporting":true,"sandboxOverdue":true,"pixOnBoleto":false},"total":"450.00",
        "groups":{"RECEIVED":{"value":"300.00","netValue":"296.02","count":2,"customers":1,"share":0.6667},"CONFIRMED":{"value":"0.00","netValue":"0.00","count":0,"customers":0,"share":0},
        "PENDING":{"value":"150.00","netValue":"150.00","count":1,"customers":1,"share":0.3333},"OVERDUE":{"value":"0.00","netValue":"0.00","count":0,"customers":0,"share":0}}}
        """#)
        XCTAssertEqual(s.groups["RECEIVED"]?.count, 2)
        XCTAssertEqual(s.groups["OVERDUE"]?.share, 0)
        XCTAssertTrue(s.capabilities?.parcelable("BOLETO") == true)

        let efiCaps = try decode(FinChargeCapabilities.self, #"{"customers":false,"invoices":false,"installments":true,"webhookAutoSetup":false,"billingTypes":["UNDEFINED","BOLETO","PIX","CREDIT_CARD","CARNET"],"installmentBillingTypes":["CARNET"],"editableFields":["dueDate"],"fixedFine":false,"postalService":false,"feeReporting":false,"sandboxOverdue":false,"pixOnBoleto":true}"#)
        XCTAssertFalse(efiCaps.parcelable("BOLETO"))
        XCTAssertTrue(efiCaps.parcelable("CARNET"))
        XCTAssertFalse(efiCaps.allowsInvoices)

        let view = try decode(FinChargeProvider.self, #"""
        {"accountId":"acc2","accountName":"BB","provider":"ASAAS","enabled":true,"environment":"SANDBOX","keyMasked":"$aact_hmlg_••••••••a1b2","walletId":"w1",
        "status":"WEBHOOK_PENDING","webhookUrl":"https://app.orvya.net/api/v1/webhooks/asaas/tenant/t1","webhookId":null,"lastEventAt":null,
        "credentialedAt":"2026-11-20T10:00:00.000Z","lastCheckAt":null,"settings":{"finePct":2,"interestPct":1,"discount":null,"instructions":null,
        "notifyPayer":false,"registerFees":true,"daysToWriteOff":null},"capabilities":null,"listSorts":["name","value","description","billingType","dueDate","created"],
        "contactLinks":true,"providers":["ASAAS","EFI"],"simulatedAvailable":true,"platformMode":"SIMULATED",
        "webhook":{"status":"WEBHOOK_PENDING","manualSetup":{"url":"https://app.orvya.net/api/v1/webhooks/asaas/tenant/t1","token":"tok"}}}
        """#)
        XCTAssertEqual(view.settings?.finePct?.double, 2)
        XCTAssertEqual(view.webhook?.manualSetup?.token, "tok")
        XCTAssertNotNil(view.credentialedAt)

        let detail = try decode(FinChargeDetail.self, #"""
        {"provider":"EFI","charge":{"id":"4455","customerId":null,"customerName":"João Lima","customerEmail":null,"contactId":null,"value":"100.00","netValue":null,
        "description":"Parcela 2 de 6. Contrato","billingType":"CARNET","billingTypeLabel":"Carnê","status":"PENDING","statusLabel":"Aguardando pagamento",
        "group":"PENDING","dueDate":"2027-01-10","paymentDate":null,"dateCreated":"2026-11-10","invoiceUrl":null,"bankSlipUrl":null,"installment":9988,
        "installmentNumber":2,"postalService":false,"fine":null,"interestPct":null,"discount":null,"origin":null,"source":"PROVIDER","editable":true,"removable":true,
        "printable":false,"invoice":null,"kind":"CHARGE","carnet":null},"customer":{"name":"João Lima","document":"12345678909","email":null,"phone":"45999990000",
        "address":null},"history":[{"at":"2026-11-10 15:16:52","message":"Cobrança criada"}],"items":[{"name":"Contrato","value":10000,"amount":1}],
        "links":{"view":"https://efi.example/v/4455","pdf":"https://efi.example/p/4455"},"carnet":{"id":9988,"parcel":2,"parcels":6},"createdAt":"2026-11-10 15:16:52"}
        """#)
        XCTAssertEqual(detail.charge.installmentNumber?.int, 2)
        XCTAssertEqual(detail.carnet?.parcels, 6)
        XCTAssertEqual(detail.items?.first?.value.double, 10000)
        XCTAssertEqual(BR.document(detail.customer?.document), "123.456.789-09")
    }

    func testCarnetContactsInvoiceAndEfi() throws {
        let carnet = try decode(FinCarnetDetail.self, #"""
        {"provider":"EFI","id":9988,"status":"UP_TO_DATE","statusLabel":"Em dia","value":"600.00","createdAt":"2026-11-10","parcelsCount":6,"paid":1,
        "nextDueDate":"2026-12-10","customer":{"name":"João Lima","document":null,"email":"joao@exemplo.com.br","phone":null,"address":null},"history":[],"items":[],
        "links":{"view":"https://efi.example/c/1","pdf":null,"cover":null},
        "parcels":[{"id":"4454","customerName":"João Lima","value":"100.00","status":"RECEIVED","group":"RECEIVED","dueDate":"2026-11-10","installmentNumber":1,
        "links":{"view":null,"pdf":null},"canceled":false,"kind":"CHARGE"}]}
        """#)
        XCTAssertEqual(carnet.parcels.first?.canceled, false)
        XCTAssertEqual(carnet.id.raw, "9988")

        let cand = try decode(FinChargeContactCandidates.self, #"{"payer":{"name":"João Lima","document":"12345678909","email":null},"linked":null,"candidates":[{"id":"c1","name":"João Lima","kind":"PERSON","email":null},{"id":"c2","name":"João L.","kind":"PERSON","email":"j@x.com"}],"duplicate":true}"#)
        XCTAssertTrue(cand.duplicate)

        let inv = try decode(FinChargeInvoiceView.self, #"{"invoice":null,"canIssue":true,"defaults":{"serviceDescription":"Honorários","value":"150.00","effectiveDate":"2026-11-28","customerName":"Maria Souza"}}"#)
        XCTAssertTrue(inv.canIssue)

        let services = try decode([FinMunicipalService].self, #"[{"id":"123","description":"17.14 - Advocacia","issTax":5},{"id":456,"description":"Outros","issTax":null}]"#)
        XCTAssertEqual(services[1].id.raw, "456")

        let cert = try decode(FinEfiCertificate.self, #"{"accountId":"acc2","environment":"PRODUCTION","required":true,"present":true,"fingerprint":"AB:CD","expiresAt":"2027-05-01T00:00:00.000Z","expiringSoon":false,"expired":false,"available":true,"statementSyncedAt":null,"probes":[{"scope":"gn.balance.read","label":"Saldo","ok":true,"message":null}]}"#)
        XCTAssertTrue(cert.present)
        XCTAssertEqual(cert.probes?.count, 1)

        let st = try decode(FinEfiStatement.self, #"{"from":"2026-11-01","to":"2026-11-28","items":[{"id":"l:1","source":"PIX_IN","sourceLabel":"Pix recebido","direction":"IN","amount":"150.00","occurredAt":"2026-11-20T13:00:00.000Z","date":"2026-11-20","dateOnly":false,"status":"REALIZADO","statusLabel":"Realizado","counted":true,"counterpartName":"Maria","counterpartDoc":"***.456.789-**","counterpartBank":null,"description":null,"txid":"tx1","endToEndId":"E1","chargeId":null,"ref":null}],"total":1,"page":1,"pageSize":50,"totals":{"in":"150.00","out":"0.00","net":"150.00"},"syncedAt":null}"#)
        XCTAssertEqual(st.items.first?.sourceLabel, "Pix recebido")
        XCTAssertFalse(st.hasMore)
    }

    // MARK: - Pedidos

    func testEntryQueryAndUpdateBody() async throws {
        let t = MockTransport()
        t.on("GET", "/financial/entries") { _ in .init(status: 200, body: Self.entriesPage) }
        t.on("PUT", "/financial/entries/clx1") { _ in .init(status: 200, body: #"{"id":"clx1","direction":"IN","kind":"STANDALONE","settled":false,"dueDate":"2026-11-03T00:00:00.000Z","description":"x","value":"1","categoryId":"c","accountId":"a","status":"pending"}"#) }
        let client = makeClient(t, store: InMemoryCredentialStore(.init(sessionToken: "s", csrfToken: "c")))
        let svc = FinancialService(client: client)
        let month = FinEntryFilters.month(2026, 2)
        XCTAssertEqual(month.to.iso, "2026-02-28")
        _ = try await svc.entries(FinEntryFilters(q: "  ", from: month.from, to: month.to, accountIds: ["a1", "a2"], direction: "IN", status: "overdue"), cursor: "MTAw", limit: 100)
        let url = try XCTUnwrap(t.sent.first?.url?.absoluteString)
        XCTAssertTrue(url.contains("from=2026-02-01"))
        XCTAssertTrue(url.contains("to=2026-02-28"))
        XCTAssertTrue(url.contains("accountId=a1,a2"))
        XCTAssertTrue(url.contains("status=overdue"))
        XCTAssertTrue(url.contains("cursor=MTAw"))
        XCTAssertFalse(url.contains("q="), "busca vazia não vai")

        let input = FinEntryInput(direction: "IN", kind: "STANDALONE", settled: false, dueDate: LocalDate(year: 2026, month: 11, day: 3), settledAt: nil,
                                  counterpartId: "c1", description: "x", value: "1.00", documentNumber: nil, categoryId: "c", costCenterId: nil,
                                  accountId: "a", matterId: nil, recurringMonthly: true, scope: "following")
        _ = try await svc.updateEntry("clx1", input)
        let put = try XCTUnwrap(t.sent.last)
        let body = try XCTUnwrap(put.httpBody.flatMap { try JSONSerialization.jsonObject(with: $0) as? [String: Any] })
        XCTAssertNil(body["direction"], "a edição não manda direction")
        XCTAssertNil(body["recurringMonthly"])
        XCTAssertEqual(body["scope"] as? String, "following")
        XCTAssertTrue(body["costCenterId"] is NSNull, "opcional vazio vai como null para limpar")
        XCTAssertEqual(body["dueDate"] as? String, "2026-11-03")
    }

    func testExpenseMultipartUsesRowFieldNames() async throws {
        let t = MockTransport()
        t.on("POST", "/expenses") { _ in .init(status: 201, body: "[]") }
        let client = makeClient(t, store: InMemoryCredentialStore(.init(sessionToken: "s", csrfToken: "c")))
        let links = FinBillingLinks(matterId: "m1", consultationId: nil, clientId: "c1", responsibleId: "u1")
        let input = FinExpenseCreateInput(kind: "CLIENT_EXPENSE", items: [FinExpenseRowInput(date: .today, value: "10.00", description: "Custas"),
                                                                           FinExpenseRowInput(date: .today, value: "5.00", description: "Correio")], links: links)
        _ = try await FinancialBillingService(client: client).createExpenses(input, filesByRow: [1: [FinUpload(name: "a.pdf", data: Data("%PDF-1".utf8), mimeType: "application/pdf")]])
        let req = try XCTUnwrap(t.sent.last)
        XCTAssertTrue(req.value(forHTTPHeaderField: "Content-Type")?.hasPrefix("multipart/form-data") == true)
        let raw = String(decoding: req.httpBody ?? Data(), as: UTF8.self)
        XCTAssertTrue(raw.contains(#"name="data""#))
        XCTAssertTrue(raw.contains(#"name="files.1"; filename="a.pdf""#))
        XCTAssertTrue(raw.contains(#""consultationId":null"#), "vínculo vazio vai como null")
    }

    func testChargeListQueryAndPeriods() async throws {
        let t = MockTransport()
        t.on("GET", "/financial/charges") { _ in .init(status: 200, body: Self.chargesPage) }
        t.on("DELETE", "/financial/charges/carnet:9988") { _ in .init(status: 204, body: "") }
        let client = makeClient(t, store: InMemoryCredentialStore(.init(sessionToken: "s", csrfToken: "c")))
        let svc = FinancialChargesService(client: client)
        let today = LocalDate(year: 2026, month: 1, day: 15)
        let last = FinChargePeriod.lastMonth.range(today: today)
        XCTAssertEqual(last.from?.iso, "2025-12-01")
        XCTAssertEqual(last.to?.iso, "2025-12-31")
        XCTAssertEqual(FinChargePeriod.last30.range(today: today).from?.iso, "2025-12-17")
        XCTAssertNil(FinChargePeriod.all.range(today: today).from)
        let filters = FinChargeFilters(from: last.from, to: last.to, status: "OVERDUE", q: "maria", sort: "created", ascending: true, fresh: true)
        _ = try await svc.list(accountId: "acc2", filters: filters, page: 2, pageSize: 30)
        let url = try XCTUnwrap(t.sent.first?.url?.absoluteString)
        for part in ["accountId=acc2", "from=2025-12-01", "status=OVERDUE", "q=maria", "sort=created", "dir=asc", "page=2", "pageSize=30", "fresh=true"] {
            XCTAssertTrue(url.contains(part), "\(part) em \(url)")
        }
        try await svc.remove("carnet:9988", accountId: "acc2")
        XCTAssertTrue(t.sent.last?.url?.absoluteString.contains("accountId=acc2") == true)
    }

    func testChargeInputEncoding() throws {
        let input = FinChargeInput(accountId: "a", contactId: "c", billingType: "BOLETO", value: "150.00", dueDate: LocalDate(year: 2026, month: 12, day: 5),
                                   interestPct: 1, fine: FinChargeAdjustInput(type: "PERCENTAGE", value: 2), discount: FinChargeAdjustInput(type: "FIXED", value: 10, dueDateLimitDays: 5),
                                   description: nil, postalService: false, installmentCount: 3)
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: OrvyaJSON.encoder().encode(input)) as? [String: Any])
        XCTAssertEqual(json["dueDate"] as? String, "2026-12-05")
        XCTAssertEqual(json["installmentCount"] as? Int, 3)
        XCTAssertEqual((json["discount"] as? [String: Any])?["dueDateLimitDays"] as? Int, 5)
        XCTAssertNil((json["fine"] as? [String: Any])?["dueDateLimitDays"])
        let settings = FinChargeSettings(discount: nil, instructions: nil, daysToWriteOff: nil)
        let s = try XCTUnwrap(try JSONSerialization.jsonObject(with: OrvyaJSON.encoder().encode(settings)) as? [String: Any])
        XCTAssertTrue(s["discount"] is NSNull)
        XCTAssertEqual(s["finePct"] as? Int, 2)
    }

    func testFinFlex() throws {
        XCTAssertEqual(try decode([FinFlex].self, #"["1.50", 4.65, 10, true]"#).map(\.raw), ["1.50", "4.65", "10", "1"])
        XCTAssertEqual(FinFlex("4.65").decimal, Decimal(string: "4.65"))
        XCTAssertEqual(FinFlex(12).raw, "12")
    }
}
