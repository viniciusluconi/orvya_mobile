import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import OrvyaKit

/// Financeiro, honorários/despesas e cobranças contra o backend do CI (seed de demonstração: escritório Silva no plano
/// Interno, coordenadora e autônomo com acesso ao financeiro; supervisionado e colaborador sem). Cada teste cria e apaga
/// os próprios registros, com o sufixo `IT.uniqueSuffix()` na descrição.
final class FinancialIntegrationTests: XCTestCase {
    private struct Fixture {
        let session: IT.Session
        let fin: FinancialService
        let account: FinAccount
        let category: FinCategory
        let contact: SuggestOption
    }

    private func fixture(_ account: IT.Account = .coordinator) async throws -> Fixture {
        let session = try await IT.login(account)
        let fin = FinancialService(client: session.client)
        let accounts = try await fin.accounts()
        let acc = try XCTUnwrap(accounts.first { $0.isDefault && $0.isActive } ?? accounts.first { $0.isActive }, "seed sem conta financeira ativa")
        let cats = try await fin.categories()
        let cat = try XCTUnwrap(cats.entryOptions().first?.category, "seed sem categoria que aceite lançamento")
        let clients = try await LookupService(client: session.client).suggest(.client, query: "", limit: 5)
        let contact = try XCTUnwrap(clients.first, "seed sem clientes")
        return Fixture(session: session, fin: fin, account: acc, category: cat, contact: contact)
    }

    private func entryInput(_ f: Fixture, direction: String = "IN", description: String, value: String, recurring: Bool = false, accountId: String? = nil) -> FinEntryInput {
        FinEntryInput(direction: direction, kind: "STANDALONE", settled: false, dueDate: .today, settledAt: nil, counterpartId: f.contact.id,
                      description: description, value: value, documentNumber: nil, categoryId: f.category.id, costCenterId: nil,
                      accountId: accountId ?? f.account.id, matterId: nil, recurringMonthly: recurring)
    }

    // MARK: - Lançamentos

    func testEntryFullFlowWithSettleAndAttachments() async throws {
        let f = try await fixture()
        let name = "Lançamento iOS \(IT.uniqueSuffix())"
        let created = try await f.fin.createEntry(entryInput(f, description: name, value: "123.45"))
        do {
            XCTAssertEqual(created.description, name)
            XCTAssertEqual(Decimal(finAPI: created.value), Decimal(string: "123.45"))
            XCTAssertEqual(created.status, "pending")
            XCTAssertEqual(created.dueDate, LocalDate.today)

            let page = try await f.fin.entries(FinEntryFilters(q: name), limit: 10)
            XCTAssertTrue(page.items.contains { $0.id == created.id })
            XCTAssertNotNil(page.totals)

            var edit = entryInput(f, description: name + " (editado)", value: "200")
            edit.documentNumber = "NF-IOS"
            let updated = try await f.fin.updateEntry(created.id, edit)
            XCTAssertEqual(updated.description, name + " (editado)")
            XCTAssertEqual(updated.documentNumber, "NF-IOS")

            let settled = try await f.fin.settleEntry(created.id, date: .today)
            XCTAssertTrue(settled.settled)
            XCTAssertEqual(settled.status, "settled")
            let reopened = try await f.fin.unsettleEntry(created.id)
            XCTAssertFalse(reopened.settled)

            let content = Data("comprovante \(name)".utf8)
            let withFile = try await f.fin.addEntryAttachments(created.id, files: [FinUpload(name: "comprovante-ios.txt", data: content, mimeType: "text/plain")])
            let att = try XCTUnwrap(withFile.attachments?.first)
            XCTAssertEqual(att.name, "comprovante-ios.txt")
            let downloaded = try await f.fin.downloadEntryAttachment(created.id, index: att.index, name: att.name)
            XCTAssertEqual(downloaded.data, content)
            let without = try await f.fin.deleteEntryAttachment(created.id, attachmentId: try XCTUnwrap(att.id))
            XCTAssertEqual(without.attachments?.count ?? 0, 0)

            let summary = try await f.fin.entriesSummary(FinEntryFilters(from: .today, to: .today))
            XCTAssertNotNil(summary.groups["pending"])
        } catch {
            try? await f.fin.deleteEntry(created.id)
            throw error
        }
        try await f.fin.deleteEntry(created.id)
        await XCTAssertAPIError(try await f.fin.entry(created.id), status: 404)
    }

    func testRecurringSeriesAndDeleteFollowing() async throws {
        let f = try await fixture()
        let name = "Série iOS \(IT.uniqueSuffix())"
        let created = try await f.fin.createEntry(entryInput(f, direction: "OUT", description: name, value: "10", recurring: true))
        let ids = created.createdIds ?? [created.id]
        XCTAssertEqual(ids.count, 12, "Repetir mensalmente cria 12 ocorrências")
        let detail = try await f.fin.entry(created.id)
        XCTAssertEqual(detail.recurrenceCount, 12)
        XCTAssertTrue(detail.isRecurringSeries)
        try await f.fin.deleteEntry(created.id, scope: "following")
        await XCTAssertAPIError(try await f.fin.entry(ids[ids.count - 1]), status: 404)
    }

    func testTransferCreatesBothSidesAndIsNotEditable() async throws {
        let f = try await fixture()
        let accounts = try await f.fin.accounts().filter(\.isActive)
        guard accounts.count >= 2 else { throw XCTSkip("seed com uma conta só") }
        let me = f.session.me.user.id
        let name = "Transferência iOS \(IT.uniqueSuffix())"
        let t = try await f.fin.createTransfer(FinTransferInput(fromAccountId: accounts[0].id, toAccountId: accounts[1].id, date: .today, value: "1.50",
                                                                documentNumber: nil, description: name, responsibleId: me))
        let entries = try XCTUnwrap(t.entries)
        XCTAssertEqual(Set(entries.map(\.direction)), ["IN", "OUT"])
        XCTAssertTrue(entries.allSatisfy { $0.settled && $0.transfer })
        await XCTAssertAPIError(try await f.fin.settleEntry(entries[0].id, date: .today), status: 422, code: "ENTRY_IS_TRANSFER")
        let read = try await f.fin.transfer(t.id)
        XCTAssertEqual(read.description, name)
        // Excluir um dos lados apaga a transferência inteira.
        try await f.fin.deleteEntry(entries[0].id)
        await XCTAssertAPIError(try await f.fin.entry(entries[1].id), status: 404)
        await XCTAssertAPIError(try await f.fin.transfer(t.id), status: 404)
    }

    func testTransferToSameAccountIsRejected() async throws {
        let f = try await fixture()
        await XCTAssertAPIError(try await f.fin.createTransfer(FinTransferInput(fromAccountId: f.account.id, toAccountId: f.account.id, date: .today, value: "1",
                                                                                 documentNumber: nil, description: "x", responsibleId: f.session.me.user.id)),
                                status: 422, code: "VALIDATION_ERROR")
    }

    // MARK: - Configurações

    func testAccountsCategoriesAndCostCentersCrud() async throws {
        let f = try await fixture()
        let suffix = IT.uniqueSuffix()

        let acc = try await f.fin.createAccount(FinAccountInput(name: "Conta \(suffix)", kind: "CHECKING", startDate: .today, openingBalance: "-10.5", bankCode: "001", agency: "1234", accountNumber: "5678-9"))
        XCTAssertEqual(Decimal(finAPI: acc.openingBalance), Decimal(string: "-10.5"))
        XCTAssertEqual(acc.bankCode, "001")
        let accEdited = try await f.fin.updateAccount(acc.id, FinAccountInput(name: "Conta \(suffix) editada", kind: "OTHER", isActive: false, openingBalance: "0", bankCode: "001"))
        XCTAssertEqual(accEdited.kind, "OTHER")
        XCTAssertNil(accEdited.bankCode, "conta Outros não guarda dados bancários")
        XCTAssertFalse(accEdited.isActive)
        try await f.fin.deleteAccount(acc.id)
        await XCTAssertAPIError(try await f.fin.account(acc.id), status: 404)

        let parent = try await f.fin.createCategory(FinCategoryInput(name: "Categoria \(suffix)", color: "#336699", allowsEntries: false))
        let child = try await f.fin.createCategory(FinCategoryInput(name: "Sub \(suffix)", color: "#336699", parentId: parent.id))
        XCTAssertEqual(child.parentId, parent.id)
        await XCTAssertAPIError(try await f.fin.deleteCategory(parent.id), status: 409, code: "CATEGORY_HAS_CHILDREN")
        let renamed = try await f.fin.updateCategory(child.id, FinCategoryInput(name: "Sub \(suffix) editada", color: "#112233", parentId: parent.id, status: "INACTIVE"))
        XCTAssertEqual(renamed.status, "INACTIVE")
        let tree = try await f.fin.categories()
        XCTAssertTrue(tree.items.first { $0.id == parent.id }?.children?.contains { $0.id == child.id } == true)
        try await f.fin.deleteCategory(child.id)
        try await f.fin.deleteCategory(parent.id)

        let cc = try await f.fin.createCostCenter(FinCostCenterInput(name: "Centro \(suffix)"))
        let ccEdited = try await f.fin.updateCostCenter(cc.id, FinCostCenterInput(name: "Centro \(suffix) editado", status: "INACTIVE"))
        XCTAssertFalse(ccEdited.isActive)
        try await f.fin.deleteCostCenter(cc.id)
        let centers = try await f.fin.costCenters()
        XCTAssertFalse(centers.contains { $0.id == cc.id })
    }

    func testSystemCategoryCannotBeDeleted() async throws {
        let f = try await fixture()
        let cats = try await f.fin.categories()
        guard let system = cats.flattened.first(where: { $0.isSystem == true }) else { throw XCTSkip("seed sem categoria do sistema") }
        await XCTAssertAPIError(try await f.fin.deleteCategory(system.id), status: 422, code: "CATEGORY_SYSTEM")
    }

    func testCashFlowAndExport() async throws {
        let f = try await fixture()
        let year = LocalDate.today.year
        let cf = try await f.fin.cashFlow(year: year)
        XCTAssertEqual(cf.year, year)
        XCTAssertEqual(cf.months.count, 12)
        XCTAssertEqual(cf.closingBalance.count, 12)
        XCTAssertNil(cf.transfers, "transferências só com conta filtrada")
        let byAccount = try await f.fin.cashFlow(year: year, accountIds: [f.account.id])
        XCTAssertNotNil(byAccount.transfers)
        let xlsx = try await f.fin.exportCashFlow(year: year)
        XCTAssertEqual(xlsx.data.prefix(2), Data("PK".utf8), "XLSX é um zip")
    }

    func testBillingSettingsRoundTripIsAdminOnly() async throws {
        let f = try await fixture()
        let s = try await f.fin.billingSettings()
        XCTAssertGreaterThanOrEqual(s.nextInvoiceNumber, 1)
        let saved = try await f.fin.updateBillingSettings(nextInvoiceNumber: s.nextInvoiceNumber, taxes: s.taxes, simplesNacional: s.simplesNacional)
        XCTAssertEqual(saved.nextInvoiceNumber, s.nextInvoiceNumber)
        let autonomous = try await IT.login(.autonomous)
        await XCTAssertAPIError(try await FinancialService(client: autonomous.client).billingSettings(), status: 403)
    }

    // MARK: - Honorários, faturas e despesas

    func testHonoraryBillLifecycle() async throws {
        let f = try await fixture()
        let billing = FinancialBillingService(client: f.session.client)
        guard let matter = try await LookupService(client: f.session.client).suggest(.matter, query: "", limit: 1).first else { throw XCTSkip("seed sem processos") }
        let name = "Honorário iOS \(IT.uniqueSuffix())"
        let links = FinBillingLinks(matterId: matter.id, consultationId: nil, clientId: f.contact.id, responsibleId: f.session.me.user.id)
        let created = try await billing.createHonoraries(FinHonoraryCreateInput(kind: "FIXED", items: [FinHonoraryRowInput(dueDate: .today, value: "1000", description: name)], links: links))
        let h = try XCTUnwrap(created.first)
        XCTAssertEqual(h.status, "TO_BILL")

        let toBill = try await f.fin.toBillClient(f.contact.id)
        XCTAssertTrue(toBill.honoraries.contains { $0.id == h.id })
        let preview = try await f.fin.previewBill(clientId: f.contact.id, honoraryIds: [h.id], expenseIds: [])
        XCTAssertEqual(Decimal(finAPI: preview.gross), 1000)

        let bill = try await f.fin.createBill(clientId: f.contact.id, honoraryIds: [h.id], expenseIds: [], dueDate: LocalDate.today.adding(days: 10), notes: "Fatura de teste do iOS")
        do {
            XCTAssertEqual(bill.status, "OPEN")
            XCTAssertEqual(bill.honoraries?.map(\.id), [h.id])
            await XCTAssertAPIError(try await billing.deleteHonorary(h.id), status: 409, code: "HONORARY_BILLED")

            let month = String(format: "%04d-%02d", bill.issueDate.year, bill.issueDate.month)
            let list = try await f.fin.bills(month: month, status: ["OPEN", "OVERDUE"])
            XCTAssertTrue(list.items.contains { $0.id == bill.id })

            let paid = try await f.fin.markBillPaid(bill.id, date: .today)
            XCTAssertEqual(paid.status, "PAID")
            await XCTAssertAPIError(try await f.fin.cancelBill(bill.id), status: 409, code: "BILL_PAID")
            let reopened = try await f.fin.reopenBill(bill.id)
            XCTAssertTrue(reopened.isOpen)

            do {
                let pdf = try await f.fin.billPDF(bill.id, layout: "separated", number: bill.number)
                XCTAssertTrue(pdf.isPDF)
            } catch let e as APIError where (e.status ?? 0) >= 500 {
                // O PDF depende do motor de relatórios; sem ele na pilha, o restante do fluxo continua valendo.
            }
        } catch {
            _ = try? await f.fin.cancelBill(bill.id)
            try? await billing.deleteHonorary(h.id)
            throw error
        }
        let canceled = try await f.fin.cancelBill(bill.id)
        XCTAssertEqual(canceled.status, "CANCELED")
        let back = try await billing.honorary(h.id)
        XCTAssertEqual(back.status, "TO_BILL", "cancelar a fatura devolve o item para A faturar")
        try await billing.deleteHonorary(h.id)
        await XCTAssertAPIError(try await billing.honorary(h.id), status: 404)
    }

    func testHonorariesSuccessAndExpensesWithAttachments() async throws {
        let f = try await fixture()
        let billing = FinancialBillingService(client: f.session.client)
        guard let matter = try await LookupService(client: f.session.client).suggest(.matter, query: "", limit: 1).first else { throw XCTSkip("seed sem processos") }
        let suffix = IT.uniqueSuffix()
        let links = FinBillingLinks(matterId: matter.id, consultationId: nil, clientId: f.contact.id, responsibleId: f.session.me.user.id)

        let success = try await billing.createHonoraries(FinHonoraryCreateInput(kind: "SUCCESS_PERCENTAGE", successPct: 20, alertOnClose: true, description: "Êxito \(suffix)", links: links))
        let s = try XCTUnwrap(success.first)
        XCTAssertEqual(s.status, "PENDING_SUCCESS")
        let sEdited = try await billing.updateHonorary(s.id, FinHonoraryUpdateInput(description: "Êxito \(suffix) editado", successPct: 25, alertOnClose: false, links: links))
        XCTAssertEqual(Decimal(finAPI: sEdited.successPct), 25)
        let found = try await billing.honoraries(FinBillingFilters(q: suffix, status: ["PENDING_SUCCESS"]))
        XCTAssertTrue(found.items.contains { $0.id == s.id })
        try await billing.deleteHonorary(s.id)

        let rows = [FinExpenseRowInput(date: .today, value: "12.34", description: "Custas \(suffix)"), FinExpenseRowInput(date: .today, value: "5", description: "Correio \(suffix)")]
        let file = FinUpload(name: "guia-ios.txt", data: Data("guia \(suffix)".utf8), mimeType: "text/plain")
        let expenses = try await billing.createExpenses(FinExpenseCreateInput(kind: "CLIENT_EXPENSE", items: rows, links: links), filesByRow: [0: [file]])
        XCTAssertEqual(expenses.count, 2)
        let withFile = try XCTUnwrap(expenses.first { $0.description.hasPrefix("Custas") })
        XCTAssertEqual(withFile.attachments?.first?.name, "guia-ios.txt")
        let other = try XCTUnwrap(expenses.first { $0.description.hasPrefix("Correio") })
        XCTAssertEqual(other.attachments?.count ?? 0, 0, "o anexo fica só na linha dele")

        let more = try await billing.addExpenseAttachments(other.id, files: [file])
        let att = try XCTUnwrap(more.attachments?.first)
        let downloaded = try await billing.downloadExpenseAttachment(other.id, index: att.index, name: att.name)
        XCTAssertEqual(downloaded.data, file.data)
        await XCTAssertAPIError(try await billing.deleteExpenseAttachment(other.id, index: att.index, attachmentId: "outro"), status: 409, code: "ATTACHMENTS_CHANGED")
        let cleared = try await billing.deleteExpenseAttachment(other.id, index: att.index, attachmentId: att.id)
        XCTAssertEqual(cleared.attachments?.count ?? 0, 0)

        let edited = try await billing.updateExpense(other.id, FinExpenseUpdateInput(kind: "ADVANCE", date: .today, value: "7", description: "Adiantamento \(suffix)", links: links))
        XCTAssertEqual(edited.status, "ADVANCED")
        let summary = try await billing.summary()
        XCTAssertGreaterThanOrEqual(summary.advances.count, 1)

        for e in expenses { try await billing.deleteExpense(e.id) }
        await XCTAssertAPIError(try await billing.expense(other.id), status: 404)
    }

    // MARK: - Cobranças (provedor simulado)

    func testChargesWithSimulatedProvider() async throws {
        let f = try await fixture()
        let charges = FinancialChargesService(client: f.session.client)
        let suffix = IT.uniqueSuffix()
        let account = try await f.fin.createAccount(FinAccountInput(name: "Cobranças \(suffix)", kind: "OTHER"))
        // Conta com lançamento (mesmo excluído) não se apaga: nesse caso fica inativa e sem credenciamento.
        func cleanup() async {
            try? await charges.disconnectProvider(accountId: account.id)
            do {
                try await f.fin.deleteAccount(account.id)
            } catch {
                _ = try? await f.fin.updateAccount(account.id, FinAccountInput(name: "Cobranças \(suffix) (encerrada)", kind: "OTHER", isActive: false))
            }
        }
        do {
            let view = try await charges.provider(accountId: account.id)
            XCTAssertFalse(view.enabled)
            await XCTAssertAPIError(try await charges.summary(accountId: account.id), status: 422, code: "ACCOUNT_NOT_CREDENTIALED")
            guard view.simulatedAvailable == true else {
                await cleanup()
                throw XCTSkip("Pilha sem modo simulado de cobranças.")
            }
            let connected = try await charges.connectProvider(accountId: account.id, FinChargeCredentials(provider: "ASAAS", environment: "SIMULATED", settings: FinChargeSettings()))
            XCTAssertTrue(connected.enabled)
            XCTAssertEqual(connected.environment, "SIMULATED")
            let settings = try await charges.updateProviderSettings(accountId: account.id, FinChargeSettings(finePct: FinFlex(3), interestPct: FinFlex(1), instructions: "Pagar até o vencimento"))
            XCTAssertEqual(settings.settings?.finePct?.double, 3)

            let summary = try await charges.summary(accountId: account.id)
            XCTAssertEqual(Set(summary.groups.keys), Set(FinChargeLabels.groups))

            let due = LocalDate.today.adding(days: 5)
            let row = try await charges.create(FinChargeInput(accountId: account.id, contactId: f.contact.id, billingType: "BOLETO", value: "50.00", dueDate: due,
                                                             interestPct: 1, fine: FinChargeAdjustInput(value: 2), discount: FinChargeAdjustInput(value: 0, dueDateLimitDays: 0),
                                                             description: "Cobrança \(suffix)", postalService: false, installmentCount: 1))
            XCTAssertEqual(Decimal(finAPI: row.value), 50)
            XCTAssertEqual(row.due, due)
            let list = try await charges.list(accountId: account.id, filters: FinChargeFilters(q: suffix))
            XCTAssertTrue(list.items.contains { $0.id == row.id })
            let updated = try await charges.update(row.id, FinChargeInput(accountId: account.id, contactId: nil, billingType: "BOLETO", value: "60.00", dueDate: due.adding(days: 1),
                                                                          interestPct: 1, fine: FinChargeAdjustInput(value: 2), discount: FinChargeAdjustInput(value: 0, dueDateLimitDays: 0),
                                                                          description: "Cobrança \(suffix) editada", postalService: false, installmentCount: nil))
            XCTAssertEqual(Decimal(finAPI: updated.value), 60)
            let csv = try await charges.exportCSV(accountId: account.id)
            XCTAssertFalse(csv.data.isEmpty)
            try await charges.remove(row.id, accountId: account.id)

            // Boleto/Pix a partir de um lançamento de entrada na conta credenciada.
            let entry = try await f.fin.createEntry(entryInput(f, description: "Entrada com boleto \(suffix)", value: "75", accountId: account.id))
            let emitted = try await f.fin.chargeEntry(entry.id, billingType: "UNDEFINED")
            XCTAssertNotNil(emitted.chargeExternalId)
            XCTAssertEqual(emitted.entryId, entry.id)
            await XCTAssertAPIError(try await f.fin.chargeEntry(entry.id), status: 409)
            let again = try await f.fin.entryCharge(entry.id)
            XCTAssertEqual(again.chargeExternalId, emitted.chargeExternalId)
            await XCTAssertAPIError(try await f.fin.deleteEntry(entry.id), status: 409, code: "ENTRY_HAS_CHARGE")
            try await f.fin.cancelEntryCharge(entry.id)
            try await f.fin.deleteEntry(entry.id)
        } catch let skip as XCTSkip {
            throw skip
        } catch {
            await cleanup()
            throw error
        }
        await cleanup()
        let after = try await charges.provider(accountId: account.id)
        XCTAssertFalse(after.enabled, "credenciamento removido no fim")
    }

    // MARK: - Permissões e isolamento

    func testProfilesWithoutFinancialAccessAreDenied() async throws {
        for account in [IT.Account.collaborator, .supervised] {
            let s = try await IT.login(account)
            XCTAssertEqual(s.me.membership?.canAccessFinancial, false)
            let fin = FinancialService(client: s.client)
            await XCTAssertAPIError(try await fin.entries(), status: 403)
            await XCTAssertAPIError(try await fin.accounts(), status: 403)
            await XCTAssertAPIError(try await fin.cashFlow(), status: 403)
            await XCTAssertAPIError(try await FinancialBillingService(client: s.client).honoraries(), status: 403)
            await XCTAssertAPIError(try await FinancialChargesService(client: s.client).summary(accountId: "qualquer"), status: 403)
        }
    }

    func testNonAdminCannotCredentialProvider() async throws {
        let coordinator = try await fixture()
        let s = try await IT.login(.autonomous)
        XCTAssertEqual(s.me.membership?.isAdmin, false)
        let charges = FinancialChargesService(client: s.client)
        // Leitura liberada com o financeiro; escrita só para administrador.
        _ = try await charges.provider(accountId: coordinator.account.id)
        await XCTAssertAPIError(try await charges.testProvider(accountId: coordinator.account.id, FinChargeCredentials(provider: "ASAAS", environment: "SIMULATED")), status: 403)
        await XCTAssertAPIError(try await charges.disconnectProvider(accountId: coordinator.account.id), status: 403)
        _ = try await FinancialService(client: s.client).entries(limit: 1)
    }

    func testOtherOfficeCannotReadSilvaRecords() async throws {
        let f = try await fixture()
        let silvaPage = try await f.fin.entries(limit: 1)
        let silvaEntry = try XCTUnwrap(silvaPage.items.first, "seed sem lançamentos")
        let bills = try await f.fin.bills()
        let other = try await IT.login(.otherOffice)
        XCTAssertNotEqual(other.me.tenant?.id, f.session.me.tenant?.id)
        let theirs = FinancialService(client: other.client)
        await XCTAssertAPIError(try await theirs.entry(silvaEntry.id), status: 404)
        await XCTAssertAPIError(try await theirs.account(f.account.id), status: 404)
        await XCTAssertAPIError(try await FinancialChargesService(client: other.client).provider(accountId: f.account.id), status: 404)
        let theirEntries = try await theirs.entries(limit: 100)
        XCTAssertFalse(theirEntries.items.contains { $0.id == silvaEntry.id })
        let theirAccounts = try await theirs.accounts()
        XCTAssertFalse(theirAccounts.contains { $0.id == f.account.id })
        if let bill = bills.items.first {
            do {
                _ = try await theirs.bill(bill.id)
                XCTFail("fatura de outro escritório não pode ser lida")
            } catch let e as APIError {
                XCTAssertTrue(e.status == 404 || e.code == "FEATURE_DISABLED", "\(e)")
            }
        }
    }
}
