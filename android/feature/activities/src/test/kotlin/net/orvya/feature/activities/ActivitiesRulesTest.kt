package net.orvya.feature.activities

import java.time.Instant
import java.time.LocalDate
import net.orvya.feature.activities.data.Activity
import net.orvya.feature.activities.data.ActivityPriority
import net.orvya.kit.ActivityType
import net.orvya.kit.SaoPaulo
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Regras puras da agenda e dos textos (datas, semanas, HTML dos registros, rótulos). */
class ActivitiesRulesTest {
    @Test
    fun weekStartsOnSunday() {
        val sat = LocalDate.of(2026, 11, 28)
        assertEquals(7, ActivityClock.weekday(sat))
        assertEquals(LocalDate.of(2026, 11, 22), ActivityClock.startOfWeek(sat))
        assertEquals(1, ActivityClock.weekday(LocalDate.of(2026, 11, 29)))
        assertEquals(LocalDate.of(2026, 11, 30), ActivityClock.endOfMonth(sat))
        assertEquals(LocalDate.of(2027, 1, 1), ActivityClock.addingMonths(LocalDate.of(2026, 12, 31), 1))
    }

    @Test
    fun nextHalfHourRoundsUp() {
        val now = Instant.parse("2026-11-28T13:10:00Z") // 10:10 em São Paulo
        assertEquals(Instant.parse("2026-11-28T13:30:00Z"), ActivityClock.nextHalfHour(SaoPaulo, now))
        val late = Instant.parse("2026-11-28T13:45:00Z")
        assertEquals(Instant.parse("2026-11-28T14:00:00Z"), ActivityClock.nextHalfHour(SaoPaulo, late))
    }

    @Test
    fun whenTextAndAlert() {
        val hearing = Activity(
            id = "a", type = ActivityType.HEARING, startAt = Instant.parse("2026-12-10T17:00:00Z"),
            endAt = Instant.parse("2026-12-10T18:30:00Z"), alertAmount = 2, alertUnit = "HOURS",
        )
        assertEquals("10/12/2026 14:00 – 15:30", ActivityText.`when`(hearing, SaoPaulo))
        assertEquals("14:00 – 15:30", ActivityText.timeOnly(hearing, SaoPaulo))
        assertEquals("2 horas antes", ActivityText.alert(hearing))
        val task = Activity(id = "t", type = ActivityType.TASK, dueDate = LocalDate.of(2026, 11, 27), status = "DONE")
        assertEquals("27/11/2026", ActivityText.`when`(task, SaoPaulo))
        assertEquals("Marcar como não concluída", ActivityText.completionLabel(task))
        assertEquals("Prioridade alta", ActivityPriority.text(3))
        assertEquals("Sem prioridade", ActivityPriority.text(0))
    }

    @Test
    fun recordHtmlRoundTrip() {
        val html = ActivityText.html("Primeira linha\nsegunda\n\nOutro <parágrafo> & fim")
        assertEquals("<p>Primeira linha<br>segunda</p><p>Outro &lt;parágrafo&gt; &amp; fim</p>", html)
        // Como no iOS: cada parágrafo vira uma linha.
        assertEquals("Primeira linha\nsegunda\nOutro <parágrafo> & fim", ActivityText.plainText(html))
        assertFalse(ActivityText.hasRichFormatting(html))
        assertTrue(ActivityText.hasRichFormatting("<p><strong>x</strong></p>"))
    }

    @Test
    fun dayTitles() {
        val today = LocalDate.of(2026, 11, 30)
        assertEquals("Segunda-feira – 7 de dez.", AgendaDayText.dayTitle(LocalDate.of(2026, 12, 7), today))
        assertEquals("Terça-feira – 5 de jan. de 2027", AgendaDayText.dayTitle(LocalDate.of(2027, 1, 5), today))
        assertEquals("SÁB", AgendaDayText.weekday(LocalDate.of(2026, 11, 28)))
        assertEquals("Novembro", AgendaDayText.month(today))
    }

    @Test
    fun groupsByDayWithUndatedLast() {
        val items = listOf(
            Activity(id = "1", type = ActivityType.TASK),
            Activity(id = "2", type = ActivityType.DEADLINE, dueDate = LocalDate.of(2026, 12, 2)),
            Activity(id = "3", type = ActivityType.TASK, dueDate = LocalDate.of(2026, 12, 1)),
        )
        val groups = ActivityDayGroup.group(items, SaoPaulo)
        assertEquals(listOf(LocalDate.of(2026, 12, 1), LocalDate.of(2026, 12, 2), null), groups.map { it.day })
    }
}
