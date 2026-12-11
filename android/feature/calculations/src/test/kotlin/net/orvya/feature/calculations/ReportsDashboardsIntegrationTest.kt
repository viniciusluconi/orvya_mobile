package net.orvya.feature.calculations

import net.orvya.feature.calculations.data.AIAnalysisService
import net.orvya.feature.calculations.data.AIKind
import net.orvya.feature.calculations.data.DashboardActivityType
import net.orvya.feature.calculations.data.DashboardPeriod
import net.orvya.feature.calculations.data.DashboardsService
import net.orvya.feature.calculations.data.ReportExportTarget
import net.orvya.feature.calculations.data.ReportFilters
import net.orvya.feature.calculations.data.ReportType
import net.orvya.feature.calculations.data.ReportsService
import net.orvya.kit.DownloadedFile
import net.orvya.kit.LookupService
import net.orvya.kit.OfficeAction
import net.orvya.kit.SuggestType
import net.orvya.kit.can
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test

/**
 * Porte de `AIAnalysisIntegrationTests.swift`. A análise com IA depende da integração da plataforma (chave do provedor):
 * sem ela, o servidor recusa com 403 `FEATURE_DISABLED`. Nenhum pedido novo é feito com a análise ligada (sem gastar
 * créditos).
 */
class AIAnalysisIntegrationTest {
    @Test
    fun availabilityMatchesTheSessionFeatures() = integration {
        val s = IT.login(IT.Account.COORDINATOR)
        val svc = AIAnalysisService(s.client)
        val enabled = s.me.flag("aiAnalysis")
        assertEquals(enabled, svc.officeSettings().offered)
        val matterId = firstMatterId(s.client)
        if (enabled) {
            svc.latest(AIKind.MATTER_SUMMARY, matterId).analysis?.let { a ->
                val same = svc.get(a.id)
                assertEquals(a.id, same.id)
                assertEquals(AIKind.MATTER_SUMMARY, same.kind)
            }
            assertApiError(404) { svc.latest(AIKind.MATTER_SUMMARY, "nao-existe-${IT.uniqueSuffix()}") }
        } else {
            assertApiError(403, "FEATURE_DISABLED") { svc.request(AIKind.MATTER_SUMMARY, matterId) }
            assertApiError(403, "FEATURE_DISABLED") { svc.latest(AIKind.MATTER_SUMMARY, matterId) }
        }
    }

    @Test
    fun creditsAreReadableByEveryMemberWithoutPurchaseData() = integration {
        for (account in listOf(IT.Account.COORDINATOR, IT.Account.COLLABORATOR)) {
            val s = IT.login(account)
            val credits = AIAnalysisService(s.client).credits()
            assertEquals(account.email, s.me.flag("aiCredits"), credits.active)
            if (credits.active) assertTrue(credits.balance >= 0)
        }
    }

    @Test
    fun otherOfficeCannotAnalyseOrReadSilvaItems() = integration {
        val matterId = firstMatterId(IT.login(IT.Account.COORDINATOR).client)
        val oliveira = IT.login(IT.Account.OTHER_OFFICE)
        val svc = AIAnalysisService(oliveira.client)
        if (oliveira.me.flag("aiAnalysis")) {
            assertApiError(404) { svc.latest(AIKind.MATTER_SUMMARY, matterId) }
            assertApiError(404) { svc.request(AIKind.MATTER_SUMMARY, matterId) }
        } else {
            assertApiError(403, "FEATURE_DISABLED") { svc.latest(AIKind.MATTER_SUMMARY, matterId) }
        }
        // As buscas de itens para analisar não trazem nada do outro escritório.
        assertTrue(svc.documents(null, matterId).isEmpty())
    }

    @Test
    fun collaboratorCannotPickPublications() = integration {
        val s = IT.login(IT.Account.COLLABORATOR)
        assertFalse(s.me.membership?.can(OfficeAction.PUBLICATIONS_ACCESS) ?: true)
        assertApiError(403) { AIAnalysisService(s.client).publications(null) }
    }
}

/** Porte de `ReportsIntegrationTests.swift`. */
class ReportsIntegrationTest {
    /** XLSX é um ZIP ("PK"). */
    private fun isZip(file: DownloadedFile) = file.data.size >= 2 && file.data[0] == 'P'.code.toByte() && file.data[1] == 'K'.code.toByte()

    @Test
    fun officeReportsCountPrintAndExport() = integration {
        val s = IT.login(IT.Account.COORDINATOR)
        assumeTrue("plano sem relatórios", s.me.feature("reports"))
        val svc = ReportsService(s.client)

        val activities = ReportFilters.defaults(ReportType.ACTIVITIES)
        val count = svc.count(ReportType.ACTIVITIES, activities)
        assertEquals("registros", count.unit)
        assertTrue(count.count >= 0)
        assertTrue(svc.pdf(ReportType.ACTIVITIES, activities).isPDF)
        val sheet = svc.export(ReportExportTarget.target(ReportType.ACTIVITIES, activities)!!)
        assertTrue(sheet.mimeType, isZip(sheet))

        assertTrue("o seed tem contatos", svc.count(ReportType.CONTACTS, ReportFilters()).count > 0)
        assertTrue(isZip(svc.export(ReportExportTarget.target(ReportType.CONTACTS, ReportFilters())!!)))

        val consultations = ReportFilters.defaults(ReportType.CONSULTATIONS)
        svc.count(ReportType.CONSULTATIONS, consultations)
        assertTrue(isZip(svc.exportConsultations(consultations)))

        val matters = ReportFilters.defaults(ReportType.MATTERS)
        assertTrue(svc.count(ReportType.MATTERS, matters).count > 0)
        assertTrue(svc.pdf(ReportType.MATTERS, matters).isPDF)
        assertTrue(isZip(svc.export(ReportExportTarget.target(ReportType.MATTERS, matters)!!)))

        val detail = ReportFilters().set("model", "DETAIL").set("matterId", firstMatterId(s.client))
        assertEquals(1, svc.count(ReportType.MATTERS, detail.effective(ReportType.MATTERS)).count)
        val parties = ReportFilters().set("matterId", detail.string("matterId"))
        svc.count(ReportType.PARTIES, parties)
        assertTrue(isZip(svc.export(ReportExportTarget.target(ReportType.PARTIES, parties)!!)))
    }

    @Test
    fun validationOfFilters() = integration {
        val s = IT.login(IT.Account.COORDINATOR)
        assumeTrue("plano sem relatórios", s.me.feature("reports"))
        val svc = ReportsService(s.client)
        val inverted = ReportFilters.defaults(ReportType.ACTIVITIES).set("from", "2026-12-31").set("to", "2026-01-01")
        assertApiError(422) { svc.count(ReportType.ACTIVITIES, inverted) }
        assertApiError(422) { svc.count(ReportType.PARTIES, ReportFilters()) }
    }

    @Test
    fun financialReportsNeedFinancialAccess() = integration {
        val coordinator = IT.login(IT.Account.COORDINATOR)
        assumeTrue("plano sem relatórios", coordinator.me.feature("reports"))
        val svc = ReportsService(coordinator.client)
        if (coordinator.me.feature("financial")) {
            assertEquals("meses", svc.count(ReportType.CASH_FLOW, ReportFilters.defaults(ReportType.CASH_FLOW)).unit)
            assertTrue(svc.pdf(ReportType.CASH_FLOW, ReportFilters.defaults(ReportType.CASH_FLOW)).isPDF)
        }
        assertFalse("o seed tem contas financeiras", svc.accounts().isEmpty())

        val collaborator = IT.login(IT.Account.COLLABORATOR)
        assertEquals(false, collaborator.me.membership?.canAccessFinancial)
        val other = ReportsService(collaborator.client)
        assertApiError(403) { other.count(ReportType.CASH_FLOW, ReportFilters.defaults(ReportType.CASH_FLOW)) }
        assertApiError(403) { other.count(ReportType.CHARGES, ReportFilters.defaults(ReportType.CHARGES)) }
        assertApiError(403) { other.pdf(ReportType.STATEMENT, ReportFilters.defaults(ReportType.STATEMENT)) }
    }

    @Test
    fun otherOfficeCannotReportOnSilvaMatter() = integration {
        val matterId = firstMatterId(IT.login(IT.Account.COORDINATOR).client)
        val oliveira = IT.login(IT.Account.OTHER_OFFICE)
        assumeTrue("plano do outro escritório sem relatórios", oliveira.me.feature("reports"))
        val svc = ReportsService(oliveira.client)
        val parties = ReportFilters().set("matterId", matterId)
        assertApiError(404) { svc.count(ReportType.PARTIES, parties) }
        assertApiError(404) { svc.export(ReportExportTarget.target(ReportType.PARTIES, parties)!!) }
    }
}

/** Porte de `DashboardsIntegrationTests.swift`. */
class DashboardsIntegrationTest {
    @Test
    fun everyDashboardDecodesForEachProfile() = integration {
        for (account in listOf(IT.Account.COORDINATOR, IT.Account.SUPERVISED, IT.Account.COLLABORATOR)) {
            val svc = DashboardsService(IT.login(account).client)
            for (days in listOf(30, 60, 90)) {
                val o = svc.overview(days)
                assertEquals(account.email, days, o.movement.periodDays)
                assertEquals(account.email, o.movement.active, o.movement.withMovement + o.movement.withoutMovement)
                assertEquals(account.email, DashboardActivityType.entries.sumOf { o.overdue.totals.value(it) }, o.overdue.totals.total)
            }
            for (period in DashboardPeriod.entries) {
                val st = svc.strategic(period)
                assertFalse(st.period.label.isEmpty())
                assertEquals(6, st.mattersCreatedClosed.size)
            }
            val p = svc.personal()
            assertEquals(12, p.months.size)
            assertEquals(p.totals.total, p.months.sumOf { it.totals.total })
            val a = svc.activities(DashboardPeriod.WEEK)
            assertEquals(a.toDo.totals.total, a.toDo.byResponsible.sumOf { it.totals.total })
        }
    }

    @Test
    fun filtersByPeopleAndClient() = integration {
        val s = IT.login(IT.Account.COORDINATOR)
        val svc = DashboardsService(s.client)
        val me = s.me.user.id
        val mine = svc.strategic(DashboardPeriod.YEAR, listOf(me))
        assertTrue(mine.toDoByResponsible.items.all { it.userId == me || it.userId.startsWith("team:") })
        LookupService(s.client).suggest(SuggestType.CLIENT, "", 1).firstOrNull()?.let { client ->
            val filtered = svc.overview(90, client.id)
            val all = svc.overview(90)
            assertTrue(filtered.matters.current <= all.matters.current)
        }
    }

    @Test
    fun otherOfficeSeesNoSilvaNumbers() = integration {
        val silva = IT.login(IT.Account.COORDINATOR)
        val client = LookupService(silva.client).suggest(SuggestType.CLIENT, "", 1).firstOrNull()
        assumeTrue("seed sem clientes", client != null)
        val oliveira = DashboardsService(IT.login(IT.Account.OTHER_OFFICE).client)
        val o = oliveira.overview(90, client!!.id)
        assertEquals(0, o.matters.current)
        assertEquals(0, o.movement.active)
        val st = oliveira.strategic(DashboardPeriod.YEAR, listOf(silva.me.user.id))
        assertEquals(0, st.toDoByResponsible.totals.total)
        assertEquals(0, st.doneByResponsible.totals.total)
    }
}
