package net.orvya.feature.calculations

import java.time.LocalDate
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import net.orvya.feature.calculations.data.DashboardActivities
import net.orvya.feature.calculations.data.DashboardActivityType
import net.orvya.feature.calculations.data.DashboardOverview
import net.orvya.feature.calculations.data.DashboardPeriod
import net.orvya.feature.calculations.data.DashboardPersonal
import net.orvya.feature.calculations.data.DashboardStrategic
import net.orvya.feature.calculations.data.DashboardsService
import net.orvya.feature.calculations.data.ReportCatalog
import net.orvya.feature.calculations.data.ReportCount
import net.orvya.feature.calculations.data.ReportExportTarget
import net.orvya.feature.calculations.data.ReportFilters
import net.orvya.feature.calculations.data.ReportType
import net.orvya.feature.calculations.data.ReportsService
import net.orvya.kit.OrvyaJson
import net.orvya.kit.iso
import net.orvya.kit.stringValue
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Porte de `ReportsDecodingTests.swift` (contratos de `ReportsService` e `exportTarget` do web). */
class ReportsDecodingTest {
    @Test
    fun decodesCount() {
        val c = decode<ReportCount>("""{"count":12,"unit":"meses"}""")
        assertEquals(12, c.count)
        assertEquals("meses no relatório", c.text)
        assertEquals("registro no relatório", decode<ReportCount>("""{"count":1,"unit":"registros"}""").text)
    }

    @Test
    fun defaultsSelectionAndEffectiveFilters() {
        val today = LocalDate.of(2026, 11, 28)
        assertEquals("OPEN", ReportFilters.defaults(ReportType.ACTIVITIES).string("status"))
        assertEquals("2026", ReportFilters.defaults(ReportType.CASH_FLOW, today).string("year"))
        assertEquals("2026-10-30", ReportFilters.defaults(ReportType.STATEMENT, today).string("from"))
        var matters = ReportFilters.defaults(ReportType.MATTERS).set("model", "DETAIL")
        assertEquals("Selecione um processo.", matters.missingSelection(ReportType.MATTERS))
        matters = matters.set("matterId", "m1")
        assertNull(matters.missingSelection(ReportType.MATTERS))
        assertEquals(listOf("matterId", "model"), matters.effective(ReportType.MATTERS).values.keys.sorted())
        assertEquals("Selecione uma conta.", ReportFilters().missingSelection(ReportType.CHARGES))
        var period = ReportFilters().set("from", "2026-12-01").set("to", "2026-11-01")
        assertTrue(period.hasInvertedPeriod(ReportType.ACTIVITIES))
        period = period.set("q", "")
        assertNull("vazio sai do filtro", period["q"])
    }

    @Test
    fun jsonAndFlatQueryAndExportTargets() {
        val f = ReportFilters.defaults(ReportType.ACTIVITIES).set("types", listOf("DEADLINE", "HEARING")).setBool("includeOverdue", true)
        val obj = OrvyaJson.parseToJsonElement(f.json).jsonObject
        assertEquals(listOf("DEADLINE", "HEARING"), (obj["types"] as JsonArray).map { it.stringValue })
        assertEquals(true, obj["includeOverdue"]!!.jsonPrimitive.boolean)
        val flat = f.flatQuery
        assertEquals(listOf("DEADLINE", "HEARING"), flat.filter { it.first == "types" }.map { it.second })
        assertEquals("true", flat.firstOrNull { it.first == "includeOverdue" }?.second)
        assertEquals("/activities/export", ReportExportTarget.target(ReportType.ACTIVITIES, f)?.path)
        var m = ReportFilters.defaults(ReportType.MATTERS)
        assertEquals("title:asc", ReportExportTarget.target(ReportType.MATTERS, m)?.query?.firstOrNull { it.first == "sort" }?.second)
        m = m.set("model", "DETAIL")
        assertNull("relatório de um processo não tem planilha", ReportExportTarget.target(ReportType.MATTERS, m))
        val p = ReportFilters().set("matterId", "m9")
        assertEquals("/matters/m9/demands/export", ReportExportTarget.target(ReportType.VALUES, p)?.path)
        val s = ReportFilters().set("accountId", "acc1")
        assertEquals("/financial/efi/acc1/statement/export", ReportExportTarget.target(ReportType.STATEMENT, s)?.path)
        assertEquals(true, ReportExportTarget.target(ReportType.CHARGES, s)?.isCSV)
    }

    @Test
    fun presets() {
        val today = LocalDate.of(2026, 11, 28) // sábado
        val week = ReportCatalog.range(ReportCatalog.Preset.WEEK, today)
        assertEquals("2026-11-23", week.first?.iso)
        assertEquals("2026-11-29", week.second?.iso)
        assertEquals("2026-11-30", ReportCatalog.range(ReportCatalog.Preset.MONTH, today).second?.iso)
        assertEquals(ReportCatalog.Preset.LAST30, ReportCatalog.matchingPreset(today.minusDays(29), today, today))
        assertEquals(ReportCatalog.Preset.ALL, ReportCatalog.matchingPreset(null, null, today))
        assertEquals(ReportCatalog.Preset.CUSTOM, ReportCatalog.matchingPreset(LocalDate.of(2026, 1, 2), today, today))
    }

    @Test
    fun serviceSendsFiltersAsJsonAndReadsLookups() = runBlocking {
        val t = FakeServer()
        try {
            t.on("GET", "/reports/activities/count", body = """{"count":3,"unit":"registros"}""")
            t.on("GET", "/financial/accounts", body = """[{"id":"a1","name":"Banco","chargeEnabled":true,"chargeProvider":"EFI"},{"id":"a2","name":"Caixa","chargeEnabled":false,"chargeProvider":null}]""")
            val s = ReportsService(t.client())
            assertEquals(3, s.count(ReportType.ACTIVITIES, ReportFilters.defaults(ReportType.ACTIVITIES)).count)
            val filters = t.sent.last().requestUrl!!.queryParameter("filters")
            assertEquals("""{"sort":"dueDate:asc","status":"OPEN"}""", filters)
            assertEquals(listOf("a1"), s.accounts().filter { it.chargeEnabled }.map { it.id })
        } finally {
            t.shutdown()
        }
    }
}

/** Porte de `DashboardsDecodingTests.swift` (formatos de `DashboardsService`, DashboardsTest). */
class DashboardsDecodingTest {
    @Test
    fun decodesOverview() {
        val o = decode<DashboardOverview>(
            """
            {"updatedAt":"2026-11-28T12:00:00.000Z",
             "overdue":{"totals":{"TASK":1,"EVENT":0,"DEADLINE":2,"HEARING":0,"total":3},"byResponsible":[{"userId":"u1","name":"Carla Mendes","TASK":1,"EVENT":0,"DEADLINE":2,"HEARING":0,"total":3},{"userId":"team:t1","name":"Equipe removida","TASK":0,"EVENT":0,"DEADLINE":0,"HEARING":0,"total":0}]},
             "movement":{"periodDays":30,"active":3,"withMovement":1,"withoutMovement":2,"weekly":[{"key":"2026-W47","label":"17/11","count":4}],"monthly":[{"key":"2026-11","label":"nov.","count":4}]},
             "matters":{"months":[{"key":"2026-09","label":"set.","count":2,"variation":0},{"key":"2026-10","label":"out.","count":3,"variation":50},{"key":"2026-11","label":"nov.","count":3,"variation":-12.5}],"current":3,"variation":0,"lawsuits":2,"cases":1}}
            """,
        )
        assertEquals(2, o.overdue.totals.deadline)
        assertEquals(2, o.overdue.totals.value(DashboardActivityType.DEADLINE))
        assertEquals(3, o.overdue.byResponsible.firstOrNull()?.totals?.total)
        assertEquals(2, o.movement.withoutMovement)
        assertEquals(listOf(0.0, 50.0, -12.5), o.matters.months.map { it.variation })
        assertNotNull(o.updatedAt)
    }

    @Test
    fun decodesStrategicPersonalAndActivities() {
        val s = decode<DashboardStrategic>(
            """
            {"updatedAt":"2026-11-28T12:00:00.000Z","period":{"key":"month","label":"Este mês","from":"2026-11-01T03:00:00.000Z","to":"2026-12-01T03:00:00.000Z"},
             "movementByResponsible":{"insufficient":true,"minimum":3,"items":[{"userId":"u1","name":"Carla","count":5}]},
             "toDoByResponsible":{"totals":{"TASK":1,"EVENT":1,"DEADLINE":0,"HEARING":0,"total":2},"items":[]},
             "activeMattersByResponsible":{"total":3,"items":[{"userId":"u1","name":"Carla","count":2,"pct":66.7},{"userId":"t1","name":"Equipe Cível","count":1,"pct":33.3}]},
             "doneByResponsible":{"totals":{"TASK":0,"EVENT":0,"DEADLINE":1,"HEARING":0,"total":1},"items":[]},
             "mattersCreatedClosed":[{"key":"2026-11","label":"nov.","created":4,"closed":1}]}
            """,
        )
        assertTrue(s.movementByResponsible.insufficient)
        assertEquals("Este mês", s.period.label)
        assertEquals(listOf(66.7, 33.3), s.activeMattersByResponsible.items.map { it.pct })
        assertEquals(4, s.mattersCreatedClosed.last().created)

        val p = decode<DashboardPersonal>("""{"updatedAt":"2026-11-28T12:00:00.000Z","months":[{"key":"2026-11","label":"nov.","TASK":3,"EVENT":0,"DEADLINE":0,"HEARING":0,"total":3}],"totals":{"TASK":3,"EVENT":0,"DEADLINE":0,"HEARING":0,"total":3}}""")
        assertEquals(3, p.months.firstOrNull()?.totals?.task)
        assertEquals(3, p.totals.total)

        val a = decode<DashboardActivities>("""{"updatedAt":"2026-11-28T12:00:00.000Z","period":{"key":"week","label":"Esta semana"},"toDo":{"totals":{"TASK":1,"EVENT":0,"DEADLINE":0,"HEARING":0,"total":1},"byResponsible":[{"userId":"u1","name":"Carla","TASK":1,"EVENT":0,"DEADLINE":0,"HEARING":0,"total":1}]},"done":{"from":"2026-08-28T03:00:00.000Z","totals":{"TASK":4,"EVENT":0,"DEADLINE":0,"HEARING":0,"total":4},"byResponsible":[]}}""")
        assertEquals(4, a.done.totals.total)
        assertEquals("Carla", a.toDo.byResponsible.firstOrNull()?.name)
    }

    @Test
    fun serviceQueries() = runBlocking {
        val t = FakeServer()
        try {
            t.on("GET", "/dashboards/strategic", status = 404, body = """{"error":{"code":"NOT_FOUND","message":"x"}}""")
            val s = DashboardsService(t.client())
            runCatching { s.strategic(DashboardPeriod.LAST90, listOf("u1", "u2")) }
            val url = t.sent.last().requestUrl!!
            assertEquals("last90", url.queryParameter("period"))
            assertEquals("u1,u2", url.queryParameter("responsibleIds"))
        } finally {
            t.shutdown()
        }
    }
}
