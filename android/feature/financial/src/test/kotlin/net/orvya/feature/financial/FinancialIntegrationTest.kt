package net.orvya.feature.financial

import java.math.BigDecimal
import java.time.LocalDate
import net.orvya.feature.financial.data.FinAccount
import net.orvya.feature.financial.data.FinAccountInput
import net.orvya.feature.financial.data.FinBillingFilters
import net.orvya.feature.financial.data.FinBillingLinks
import net.orvya.feature.financial.data.FinCategory
import net.orvya.feature.financial.data.FinCategoryInput
import net.orvya.feature.financial.data.FinChargeAdjustInput
import net.orvya.feature.financial.data.FinChargeCredentials
import net.orvya.feature.financial.data.FinChargeFilters
import net.orvya.feature.financial.data.FinChargeInput
import net.orvya.feature.financial.data.FinChargeLabels
import net.orvya.feature.financial.data.FinChargeSettings
import net.orvya.feature.financial.data.FinEntryFilters
import net.orvya.feature.financial.data.FinEntryInput
import net.orvya.feature.financial.data.FinExpenseCreateInput
import net.orvya.feature.financial.data.FinExpenseRowInput
import net.orvya.feature.financial.data.FinExpenseUpdateInput
import net.orvya.feature.financial.data.FinFlex
import net.orvya.feature.financial.data.FinHonoraryCreateInput
import net.orvya.feature.financial.data.FinHonoraryRowInput
import net.orvya.feature.financial.data.FinHonoraryUpdateInput
import net.orvya.feature.financial.data.FinTransferInput
import net.orvya.feature.financial.data.FinUpload
import net.orvya.feature.financial.data.FinancialBillingService
import net.orvya.feature.financial.data.FinancialChargesService
import net.orvya.feature.financial.data.FinancialService
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.LookupService
import net.orvya.kit.SaoPaulo
import net.orvya.kit.SuggestOption
import net.orvya.kit.SuggestType
import net.orvya.kit.todayIn
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Assume.assumeTrue
import org.junit.Test

/**
 * Financeiro, honorários/despesas e cobranças contra a pilha de testes (seed sintético: escritório Silva, coordenadora e
 * autônomo com acesso ao financeiro; supervisionado e colaborador sem). Cada teste cria e apaga os próprios registros, com
 * o sufixo `IT.uniqueSuffix()`. Cobranças só no provedor simulado (sem credencial real de Asaas ou Efí). Porte de
 * `FinancialIntegrationTests.swift`.
 */
class FinancialIntegrationTest {
    private class Fixture(val session: IT.Session, val fin: FinancialService, val account: FinAccount, val category: FinCategory, val contact: SuggestOption)

    private val today: LocalDate get() = todayIn(SaoPaulo)

    private suspend fun fixture(): Fixture {
        val session = IT.login(IT.Account.COORDINATOR)
        val fin = FinancialService(session.client)
        val accounts = fin.accounts()
        val acc = accounts.firstOrNull { it.isDefault && it.isActive } ?: accounts.firstOrNull { it.isActive }
        assertNotNull("seed sem conta financeira ativa", acc)
        val cat = fin.categories().entryOptions().firstOrNull()?.category
        assertNotNull("seed sem categoria que aceite lançamento", cat)
        val contact = LookupService(session.client).suggest(SuggestType.CLIENT, "", 5).firstOrNull()
        assertNotNull("seed sem clientes", contact)
        return Fixture(session, fin, acc!!, cat!!, contact!!)
    }

    private fun entryInput(f: Fixture, direction: String = "IN", description: String, value: String, recurring: Boolean = false, accountId: String? = null, documentNumber: String? = null) =
        FinEntryInput(
            direction, "STANDALONE", false, today, null, f.contact.id, description, value, documentNumber, f.category.id, null,
            accountId ?: f.account.id, null, recurringMonthly = recurring,
        )

    private suspend fun matter(f: Fixture): SuggestOption? = LookupService(f.session.client).suggest(SuggestType.MATTER, "", 1).firstOrNull()

    // MARK: - Lançamentos

    @Test
    fun entryFullFlowWithSettleAndAttachments() = integration {
        val f = fixture()
        val name = "Lançamento Android ${IT.uniqueSuffix()}"
        val created = f.fin.createEntry(entryInput(f, description = name, value = "123.45"))
        try {
            assertEquals(name, created.description)
            assertEquals(0, BR.decimal(created.value).compareTo(BigDecimal("123.45")))
            assertEquals("pending", created.status)
            assertEquals(today, created.dueDate)

            val page = f.fin.entries(FinEntryFilters(q = name), limit = 10)
            assertTrue(page.items.any { it.id == created.id })
            assertNotNull(page.totals)

            val updated = f.fin.updateEntry(created.id, entryInput(f, description = "$name (editado)", value = "200", documentNumber = "NF-AND"))
            assertEquals("$name (editado)", updated.description)
            assertEquals("NF-AND", updated.documentNumber)

            val settled = f.fin.settleEntry(created.id, today)
            assertTrue(settled.settled)
            assertEquals("settled", settled.status)
            val reopened = f.fin.unsettleEntry(created.id)
            assertFalse(reopened.settled)

            val content = "comprovante $name".toByteArray()
            val withFile = f.fin.addEntryAttachments(created.id, listOf(FinUpload("comprovante-android.txt", content, "text/plain")))
            val att = withFile.attachments?.firstOrNull()
            assertNotNull(att)
            assertEquals("comprovante-android.txt", att!!.name)
            val downloaded = f.fin.downloadEntryAttachment(created.id, att.index, att.name)
            assertArrayEquals(content, downloaded.data)
            val without = f.fin.deleteEntryAttachment(created.id, att.id!!)
            assertEquals(0, without.attachments?.size ?: 0)

            val summary = f.fin.entriesSummary(FinEntryFilters(from = today, to = today))
            assertNotNull(summary.groups["pending"])
        } catch (e: Throwable) {
            runCatching { f.fin.deleteEntry(created.id) }
            throw e
        }
        f.fin.deleteEntry(created.id)
        assertApiError(404) { f.fin.entry(created.id) }
    }

    @Test
    fun recurringSeriesAndDeleteFollowing() = integration {
        val f = fixture()
        val created = f.fin.createEntry(entryInput(f, "OUT", "Série Android ${IT.uniqueSuffix()}", "10", recurring = true))
        val ids = created.createdIds ?: listOf(created.id)
        try {
            assertEquals("Repetir mensalmente cria 12 ocorrências", 12, ids.size)
            val detail = f.fin.entry(created.id)
            assertEquals(12, detail.recurrenceCount)
            assertTrue(detail.isRecurringSeries)
        } catch (e: Throwable) {
            runCatching { f.fin.deleteEntry(created.id, "following") }
            throw e
        }
        f.fin.deleteEntry(created.id, "following")
        assertApiError(404) { f.fin.entry(ids.last()) }
    }

    @Test
    fun transferCreatesBothSidesAndIsNotEditable() = integration {
        val f = fixture()
        val accounts = f.fin.accounts().filter { it.isActive }
        assumeTrue("seed com uma conta só", accounts.size >= 2)
        val name = "Transferência Android ${IT.uniqueSuffix()}"
        val t = f.fin.createTransfer(FinTransferInput(accounts[0].id, accounts[1].id, today, "1.50", null, name, f.session.me.user.id))
        val entries = t.entries ?: emptyList()
        try {
            assertEquals(setOf("IN", "OUT"), entries.map { it.direction }.toSet())
            assertTrue(entries.all { it.settled && it.transfer })
            assertApiError(422, "ENTRY_IS_TRANSFER") { f.fin.settleEntry(entries[0].id, today) }
            assertEquals(name, f.fin.transfer(t.id).description)
        } catch (e: Throwable) {
            runCatching { f.fin.deleteTransfer(t.id) }
            throw e
        }
        // Excluir um dos lados apaga a transferência inteira.
        f.fin.deleteEntry(entries[0].id)
        assertApiError(404) { f.fin.entry(entries[1].id) }
        assertApiError(404) { f.fin.transfer(t.id) }
    }

    @Test
    fun transferToSameAccountIsRejected() = integration {
        val f = fixture()
        assertApiError(422, "VALIDATION_ERROR") {
            f.fin.createTransfer(FinTransferInput(f.account.id, f.account.id, today, "1", null, "x", f.session.me.user.id))
        }
    }

    // MARK: - Configurações

    @Test
    fun accountsCategoriesAndCostCentersCrud() = integration {
        val f = fixture()
        val suffix = IT.uniqueSuffix()

        val acc = f.fin.createAccount(FinAccountInput("Conta $suffix", "CHECKING", startDate = today, openingBalance = "-10.5", bankCode = "001", agency = "1234", accountNumber = "5678-9"))
        try {
            assertEquals(0, BR.decimal(acc.openingBalance).compareTo(BigDecimal("-10.5")))
            assertEquals("001", acc.bankCode)
            val edited = f.fin.updateAccount(acc.id, FinAccountInput("Conta $suffix editada", "OTHER", isActive = false, openingBalance = "0", bankCode = "001"))
            assertEquals("OTHER", edited.kind)
            assertNull("conta Outros não guarda dados bancários", edited.bankCode)
            assertFalse(edited.isActive)
        } finally {
            runCatching { f.fin.deleteAccount(acc.id) }
        }
        assertApiError(404) { f.fin.account(acc.id) }

        val parent = f.fin.createCategory(FinCategoryInput("Categoria $suffix", "#336699", allowsEntries = false))
        val child = f.fin.createCategory(FinCategoryInput("Sub $suffix", "#336699", parentId = parent.id))
        try {
            assertEquals(parent.id, child.parentId)
            assertApiError(409, "CATEGORY_HAS_CHILDREN") { f.fin.deleteCategory(parent.id) }
            val renamed = f.fin.updateCategory(child.id, FinCategoryInput("Sub $suffix editada", "#112233", parentId = parent.id, status = "INACTIVE"))
            assertEquals("INACTIVE", renamed.status)
            val tree = f.fin.categories()
            assertTrue(tree.items.firstOrNull { it.id == parent.id }?.children?.any { it.id == child.id } == true)
        } finally {
            runCatching { f.fin.deleteCategory(child.id) }
            runCatching { f.fin.deleteCategory(parent.id) }
        }
        assertFalse(f.fin.categories().flattened.any { it.id == parent.id || it.id == child.id })

        val cc = f.fin.createCostCenter("Centro $suffix")
        try {
            val ccEdited = f.fin.updateCostCenter(cc.id, "Centro $suffix editado", "INACTIVE")
            assertFalse(ccEdited.isActive)
        } finally {
            runCatching { f.fin.deleteCostCenter(cc.id) }
        }
        assertFalse(f.fin.costCenters().any { it.id == cc.id })
    }

    @Test
    fun systemCategoryCannotBeDeleted() = integration {
        val f = fixture()
        val system = f.fin.categories().flattened.firstOrNull { it.isSystem == true }
        assumeTrue("seed sem categoria do sistema", system != null)
        assertApiError(422, "CATEGORY_SYSTEM") { f.fin.deleteCategory(system!!.id) }
    }

    @Test
    fun cashFlowAndExport() = integration {
        val f = fixture()
        val year = today.year
        val cf = f.fin.cashFlow(year)
        assertEquals(year, cf.year)
        assertEquals(12, cf.months.size)
        assertEquals(12, cf.closingBalance.size)
        assertNull("transferências só com conta filtrada", cf.transfers)
        assertNotNull(f.fin.cashFlow(year, listOf(f.account.id)).transfers)
        val xlsx = f.fin.exportCashFlow(year)
        assertEquals("XLSX é um zip", "PK", String(xlsx.data.copyOf(2), Charsets.ISO_8859_1))
    }

    @Test
    fun billingSettingsRoundTripIsAdminOnly() = integration {
        val f = fixture()
        val s = f.fin.billingSettings()
        assertTrue(s.nextInvoiceNumber >= 1)
        val saved = f.fin.updateBillingSettings(s.nextInvoiceNumber, s.taxes, s.simplesNacional)
        assertEquals(s.nextInvoiceNumber, saved.nextInvoiceNumber)
        assertEquals(s.taxes.map { it.name to it.pct.decimal.stripTrailingZeros() }, saved.taxes.map { it.name to it.pct.decimal.stripTrailingZeros() })
        val autonomous = IT.login(IT.Account.AUTONOMOUS)
        assertApiError(403) { FinancialService(autonomous.client).billingSettings() }
    }

    // MARK: - Honorários, faturas e despesas

    @Test
    fun honoraryBillLifecycle() = integration {
        val f = fixture()
        val billing = FinancialBillingService(f.session.client)
        val matter = matter(f)
        assumeTrue("seed sem processos", matter != null)
        val name = "Honorário Android ${IT.uniqueSuffix()}"
        val links = FinBillingLinks(matter!!.id, null, f.contact.id, f.session.me.user.id)
        val h = billing.createHonoraries(FinHonoraryCreateInput("FIXED", listOf(FinHonoraryRowInput(today, "1000", name)), links = links)).first()
        assertEquals("TO_BILL", h.status)

        val bill = try {
            assertTrue(f.fin.toBillClient(f.contact.id).honoraries.any { it.id == h.id })
            assertTrue(f.fin.toBill().items.any { it.clientId == f.contact.id })
            val preview = f.fin.previewBill(f.contact.id, listOf(h.id), emptyList())
            assertEquals(0, BR.decimal(preview.gross).compareTo(BigDecimal(1000)))
            f.fin.createBill(f.contact.id, listOf(h.id), emptyList(), today.plusDays(10), "Fatura de teste do Android")
        } catch (e: Throwable) {
            runCatching { billing.deleteHonorary(h.id) }
            throw e
        }
        try {
            assertEquals("OPEN", bill.status)
            assertEquals(listOf(h.id), bill.honoraries?.map { it.id })
            assertApiError(409, "HONORARY_BILLED") { billing.deleteHonorary(h.id) }

            val issue = bill.issueDate!!
            val list = f.fin.bills(String.format(java.util.Locale.ROOT, "%04d-%02d", issue.year, issue.monthValue), listOf("OPEN", "OVERDUE"))
            assertTrue(list.items.any { it.id == bill.id })
            assertEquals(bill.id, f.fin.bill(bill.id).id)

            val paid = f.fin.markBillPaid(bill.id, today)
            assertEquals("PAID", paid.status)
            assertApiError(409, "BILL_PAID") { f.fin.cancelBill(bill.id) }
            assertTrue(f.fin.reopenBill(bill.id).isOpen)

            try {
                assertTrue(f.fin.billPDF(bill.id, "separated", bill.number).isPDF)
            } catch (e: ApiError) {
                // O PDF depende do motor de relatórios; sem ele na pilha, o restante do fluxo continua valendo.
                if ((e.status ?: 0) < 500) throw e
            }
        } catch (e: Throwable) {
            runCatching { f.fin.cancelBill(bill.id) }
            runCatching { billing.deleteHonorary(h.id) }
            throw e
        }
        assertEquals("CANCELED", f.fin.cancelBill(bill.id).status)
        assertEquals("cancelar a fatura devolve o item para A faturar", "TO_BILL", billing.honorary(h.id).status)
        billing.deleteHonorary(h.id)
        assertApiError(404) { billing.honorary(h.id) }
    }

    @Test
    fun honorariesSuccessAndExpensesWithAttachments() = integration {
        val f = fixture()
        val billing = FinancialBillingService(f.session.client)
        val matter = matter(f)
        assumeTrue("seed sem processos", matter != null)
        val suffix = IT.uniqueSuffix()
        val links = FinBillingLinks(matter!!.id, null, f.contact.id, f.session.me.user.id)

        val s = billing.createHonoraries(FinHonoraryCreateInput("SUCCESS_PERCENTAGE", successPct = 20.0, alertOnClose = true, description = "Êxito $suffix", links = links)).first()
        try {
            assertEquals("PENDING_SUCCESS", s.status)
            val edited = billing.updateHonorary(s.id, FinHonoraryUpdateInput(description = "Êxito $suffix editado", successPct = 25.0, alertOnClose = false, links = links))
            assertEquals(0, BR.decimal(edited.successPct).compareTo(BigDecimal(25)))
            assertTrue(billing.honoraries(FinBillingFilters(q = suffix, status = listOf("PENDING_SUCCESS"))).items.any { it.id == s.id })
        } finally {
            runCatching { billing.deleteHonorary(s.id) }
        }

        val rows = listOf(FinExpenseRowInput(today, "12.34", "Custas $suffix"), FinExpenseRowInput(today, "5", "Correio $suffix"))
        val file = FinUpload("guia-android.txt", "guia $suffix".toByteArray(), "text/plain")
        val expenses = billing.createExpenses(FinExpenseCreateInput("CLIENT_EXPENSE", rows, links), mapOf(0 to listOf(file)))
        try {
            assertEquals(2, expenses.size)
            val withFile = expenses.first { it.description.startsWith("Custas") }
            assertEquals("guia-android.txt", withFile.attachments?.firstOrNull()?.name)
            val other = expenses.first { it.description.startsWith("Correio") }
            assertEquals("o anexo fica só na linha dele", 0, other.attachments?.size ?: 0)
            assertTrue(billing.expenses(FinBillingFilters(q = suffix, kind = "CLIENT_EXPENSE")).items.any { it.id == other.id })

            val more = billing.addExpenseAttachments(other.id, listOf(file))
            val att = more.attachments!!.first()
            assertArrayEquals(file.data, billing.downloadExpenseAttachment(other.id, att.index, att.name).data)
            assertApiError(409, "ATTACHMENTS_CHANGED") { billing.deleteExpenseAttachment(other.id, att.index, "outro") }
            assertEquals(0, billing.deleteExpenseAttachment(other.id, att.index, att.id).attachments?.size ?: 0)

            val edited = billing.updateExpense(other.id, FinExpenseUpdateInput("ADVANCE", today, "7", "Adiantamento $suffix", links))
            assertEquals("ADVANCED", edited.status)
            assertTrue(billing.summary().advances.count >= 1)
        } finally {
            for (e in expenses) runCatching { billing.deleteExpense(e.id) }
        }
        assertApiError(404) { billing.expense(expenses.last().id) }
    }

    // MARK: - Cobranças (provedor simulado: cobranças fictícias, sem credencial real)

    @Test
    fun chargesWithSimulatedProvider() = integration {
        val f = fixture()
        val charges = FinancialChargesService(f.session.client)
        val suffix = IT.uniqueSuffix()
        val account = f.fin.createAccount(FinAccountInput("Cobranças $suffix", "OTHER"))
        // Conta com lançamento (mesmo excluído) não se apaga: nesse caso fica inativa e sem credenciamento.
        suspend fun cleanup() {
            runCatching { charges.disconnectProvider(account.id) }
            try {
                f.fin.deleteAccount(account.id)
            } catch (_: Throwable) {
                runCatching { f.fin.updateAccount(account.id, FinAccountInput("Cobranças $suffix (encerrada)", "OTHER", isActive = false)) }
            }
        }
        try {
            val view = charges.provider(account.id)
            assertFalse(view.enabled)
            assertApiError(422, "ACCOUNT_NOT_CREDENTIALED") { charges.summary(account.id) }
            if (view.simulatedAvailable != true) {
                cleanup()
                assumeTrue("Pilha sem modo simulado de cobranças.", false)
            }
            val connected = charges.connectProvider(account.id, FinChargeCredentials("ASAAS", "SIMULATED", settings = FinChargeSettings()))
            assertTrue(connected.enabled)
            assertEquals("SIMULATED", connected.environment)
            val settings = charges.updateProviderSettings(account.id, FinChargeSettings(FinFlex(3.0), FinFlex(1.0), instructions = "Pagar até o vencimento"))
            assertEquals(3.0, settings.settings?.finePct?.double ?: 0.0, 0.0)

            val summary = charges.summary(account.id)
            assertEquals(FinChargeLabels.groups.toSet(), summary.groups.keys)

            val due = today.plusDays(5)
            val row = charges.create(
                FinChargeInput.of(
                    account.id, f.contact.id, "BOLETO", "50.00", due, 1.0, FinChargeAdjustInput(value = 2.0), FinChargeAdjustInput(value = 0.0, dueDateLimitDays = 0),
                    "Cobrança $suffix", false, 1,
                ),
            )
            assertEquals(0, BR.decimal(row.value).compareTo(BigDecimal(50)))
            assertEquals(due, row.due)
            assertTrue(charges.list(account.id, FinChargeFilters(q = suffix)).items.any { it.id == row.id })
            val updated = charges.update(
                row.id,
                FinChargeInput.of(
                    account.id, null, "BOLETO", "60.00", due.plusDays(1), 1.0, FinChargeAdjustInput(value = 2.0), FinChargeAdjustInput(value = 0.0, dueDateLimitDays = 0),
                    "Cobrança $suffix editada", false, null,
                ),
            )
            assertEquals(0, BR.decimal(updated.value).compareTo(BigDecimal(60)))
            assertTrue(charges.exportCSV(account.id).data.isNotEmpty())
            charges.remove(row.id, account.id)

            // Boleto/Pix (simulado) a partir de um lançamento de entrada na conta credenciada.
            val entry = f.fin.createEntry(entryInput(f, description = "Entrada com boleto $suffix", value = "75", accountId = account.id))
            try {
                val emitted = f.fin.chargeEntry(entry.id, "UNDEFINED")
                assertNotNull(emitted.chargeExternalId)
                assertEquals(entry.id, emitted.entryId)
                assertApiError(409) { f.fin.chargeEntry(entry.id) }
                assertEquals(emitted.chargeExternalId, f.fin.entryCharge(entry.id).chargeExternalId)
                assertNotNull(f.fin.entry(entry.id).charge)
                assertApiError(409, "ENTRY_HAS_CHARGE") { f.fin.deleteEntry(entry.id) }
                f.fin.cancelEntryCharge(entry.id)
            } finally {
                runCatching { f.fin.deleteEntry(entry.id) }
            }
        } catch (e: Throwable) {
            cleanup()
            throw e
        }
        cleanup()
        assertFalse("credenciamento removido no fim", charges.provider(account.id).enabled)
    }

    // MARK: - Permissões e isolamento

    @Test
    fun profilesWithoutFinancialAccessAreDenied() = integration {
        for (account in listOf(IT.Account.COLLABORATOR, IT.Account.SUPERVISED)) {
            val s = IT.login(account)
            assertEquals(false, s.me.membership?.canAccessFinancial)
            val fin = FinancialService(s.client)
            assertApiError(403) { fin.entries() }
            assertApiError(403) { fin.accounts() }
            assertApiError(403) { fin.cashFlow() }
            assertApiError(403) { FinancialBillingService(s.client).honoraries() }
            assertApiError(403) { FinancialChargesService(s.client).summary("qualquer") }
        }
    }

    @Test
    fun nonAdminCannotCredentialProvider() = integration {
        val coordinator = fixture()
        val s = IT.login(IT.Account.AUTONOMOUS)
        assertEquals(false, s.me.membership?.isAdmin)
        val charges = FinancialChargesService(s.client)
        // Leitura liberada com o financeiro; escrita só para administrador.
        charges.provider(coordinator.account.id)
        assertApiError(403) { charges.testProvider(coordinator.account.id, FinChargeCredentials("ASAAS", "SIMULATED")) }
        assertApiError(403) { charges.disconnectProvider(coordinator.account.id) }
        FinancialService(s.client).entries(limit = 1)
    }

    @Test
    fun otherOfficeCannotReadSilvaRecords() = integration {
        val f = fixture()
        val silvaEntry = f.fin.entries(limit = 1).items.firstOrNull()
        assertNotNull("seed sem lançamentos", silvaEntry)
        val bills = f.fin.bills()
        val other = IT.login(IT.Account.OTHER_OFFICE)
        assertNotEquals(f.session.me.tenant?.id, other.me.tenant?.id)
        val theirs = FinancialService(other.client)
        assertApiError(404) { theirs.entry(silvaEntry!!.id) }
        assertApiError(404) { theirs.account(f.account.id) }
        assertApiError(404) { FinancialChargesService(other.client).provider(f.account.id) }
        assertFalse(theirs.entries(limit = 100).items.any { it.id == silvaEntry!!.id })
        assertFalse(theirs.accounts().any { it.id == f.account.id })
        bills.items.firstOrNull()?.let { bill ->
            try {
                theirs.bill(bill.id)
                fail("fatura de outro escritório não pode ser lida")
            } catch (e: ApiError) {
                assertTrue("$e", e.status == 404 || e.code == "FEATURE_DISABLED")
            }
        }
    }
}
