package net.orvya.kit

import java.time.Instant
import java.time.LocalDate
import kotlinx.serialization.Serializable

import kotlinx.serialization.json.JsonElement
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Porte de `CoreTests.swift`: JSON, datas, identidade, permissões, formatos e multipart. */
class JsonTest {
    @Serializable
    data class Sample(
        @Serializable(with = InstantSerializer::class) val at: Instant,
        @Serializable(with = LocalDateSerializer::class) val due: LocalDate,
        val raw: JsonElement,
    )

    @Test
    fun decodesInstantsAndLocalDates() {
        val s = OrvyaJson.decodeFromString(Sample.serializer(), """{"at":"2026-11-28T17:00:00.123Z","due":"2026-12-01","raw":{"a":[1,true,null,"x"]}}""")
        assertEquals(1_795_885_200_123L, s.at.toEpochMilli())
        assertEquals("2026-12-01", s.due.iso)
        assertEquals(4, s.raw["a"].arrayValue?.size)
        assertNotNull(OrvyaInstant.parse("2026-11-28T17:00:00Z"))
        assertNotNull(OrvyaInstant.parse("2026-11-28 17:00:00"))
        assertEquals("2026-11-28T17:00:00.123Z", OrvyaInstant.format(s.at))
    }

    @Test
    fun localDateValidation() {
        assertNull(parseLocalDate("2026-02-30"))
        assertNotNull(parseLocalDate("2028-02-29"))
        assertEquals("2027-01-01", parseLocalDate("2026-12-31")!!.plusDays(1).iso)
        assertEquals("2026-11-28", parseLocalDate("2026-11-28T03:00:00.000Z")!!.iso)
    }

    @Test
    fun identityMatchesWebFormat() {
        val json = """{"sessionKind":"APP","user":{"id":"u1","name":"Ana","nickname":null,"email":"a@b.c","platformRole":"NONE","platformAreas":[],"isPrimarySuperAdmin":false,"hasPhoto":false},"tenant":{"id":"t1","name":"Silva","status":"ACTIVE","trialEndsAt":null,"trialDaysLeft":null,"readOnly":false,"subscriptionStatus":"ACTIVE"},"membership":{"userId":"u1","profile":"COORDINATOR","isAdmin":true,"canAccessFinancial":true,"canAccessHonoraries":true,"teamIds":[]},"memberships":[{"tenantId":"t1","tenantName":"Silva","tenantStatus":"ACTIVE"}],"impersonation":null,"plan":null,"features":{},"preferences":null,"appVersion":"2.0.6"}"""
        val me = OrvyaJson.decodeFromString(Me.serializer(), json)
        assertEquals("""["u1","t1","APP",null]""", me.contextIdentity)
        assertTrue(me.membership!!.can(OfficeAction.FINANCIAL_ACCESS))
        assertEquals("America/Sao_Paulo", me.timeZone.id)
        assertTrue(me.feature("qualquer"))
        assertFalse(me.flag("qualquer"))
    }

    @Test
    fun unknownFieldsAndNullsDoNotBreak() {
        val me = OrvyaJson.decodeFromString(Me.serializer(), """{"user":{"id":"u","novo":1,"platformRole":"NONE"},"tenant":null,"features":{"publications":false}}""")
        assertFalse(me.feature("publications"))
        assertNull(me.tenant)
    }
}

class PermissionsTest {
    private val collaborator = MemberContext("c", AccessProfile.COLLABORATOR, false, false, false, listOf("t1"))
    private val supervised = MemberContext("s", AccessProfile.SUPERVISED_LAWYER, false, false, true, emptyList())
    private val coordinator = MemberContext("k", AccessProfile.COORDINATOR, true, true, true, emptyList())

    @Test
    fun officeActions() {
        assertFalse(collaborator.can(OfficeAction.PUBLICATIONS_ACCESS))
        assertFalse(collaborator.can(OfficeAction.FINANCIAL_ACCESS))
        assertTrue(supervised.can(OfficeAction.HONORARIES_ACCESS))
        assertTrue(coordinator.can(OfficeAction.ADMIN_ACCESS))
    }

    @Test
    fun activityRules() {
        val deadline = ActivityRef(ActivityType.DEADLINE, "x", "c")
        assertFalse(collaborator.canCreateActivity(ActivityType.DEADLINE))
        assertFalse(collaborator.canCompleteActivity(deadline))
        val teamTask = ActivityRef(ActivityType.TASK, "x", null, "t1")
        assertTrue(collaborator.canCompleteActivity(teamTask))
        assertFalse(coordinator.canCompleteActivity(ActivityRef(ActivityType.RECORD, "k", "k")))
        assertFalse(supervised.canEditActivity(ActivityRef(ActivityType.HEARING, "x", "s")))
    }

    @Test
    fun matterVisibility() {
        assertTrue(collaborator.canViewMatter(MatterRef("x", "y", "TEAM", "t1", emptyList())))
        assertFalse(collaborator.canViewMatter(MatterRef("x", "y", "PRIVATE", "t1", emptyList())))
        assertTrue(coordinator.canViewMatter(MatterRef("x", "y", "PRIVATE", null, emptyList())))
    }
}

class FormattingTest {
    @Test
    fun money() {
        assertEquals("1234.56", BR.parseMoney("1.234,56"))
        assertEquals("10.00", BR.parseMoney("R$ 10"))
        assertEquals("1234.50", BR.parseMoney("1234.5"))
        assertEquals("0.00", BR.parseMoney(""))
        assertEquals("R$ 1.234,56", BR.money("1234.56").replace(' ', ' '))
        assertEquals("1.234,50", BR.moneyInput("1234.5"))
    }

    @Test
    fun masks() {
        assertEquals("123.456.789-09", BR.document("12345678909"))
        assertEquals("12.345.678/0001-95", BR.document("12345678000195"))
        assertEquals("(45) 99999-9999", BR.phone("45999999999"))
        assertEquals("0001234-56.2026.8.16.0001", BR.cnj("00012345620268160001"))
        assertEquals("28/11/2026", BR.date(parseLocalDate("2026-11-28")))
        assertEquals("MS", "Maria da Silva".initials)
    }

    @Test
    fun dates() {
        val i = Instant.parse("2026-11-28T17:30:00Z")
        assertEquals("28/11/2026", BR.date(i))
        assertEquals("14:30", BR.time(i))
        assertEquals("28/11/2026 às 14:30", BR.dateTime(i))
        assertEquals("Novembro de 2026", BR.monthYear(LocalDate.of(2026, 11, 1)))
        assertEquals("agora", BR.relative(Instant.now()))
    }

    @Test
    fun multipartRepeatsFieldsAsArrays() {
        val form = MultipartForm("B").add("title", "Ata")
            .addFile("files", "1".toByteArray(), "a.pdf", "application/pdf")
            .addFile("files", "2".toByteArray(), "b\".pdf", "application/pdf")
        val body = form.encoded().toString(Charsets.UTF_8)
        assertTrue(body.contains("name=\"title\"\r\n\r\nAta"))
        assertEquals(2, body.split("name=\"files[]\"").size - 1)
        assertTrue(body.contains("filename=\"b%22.pdf\""))
        assertTrue(body.endsWith("--B--\r\n"))
    }

    @Test
    fun endpointContextualRules() {
        assertFalse(Endpoint.isContextual("/auth/login"))
        assertFalse(Endpoint.isContextual("/auth/me"))
        assertTrue(Endpoint.isContextual("/auth/switch-tenant"))
        assertTrue(Endpoint.isContextual("/auth/sessions"))
        assertFalse(Endpoint.isContextual("/public/news"))
        assertFalse(Endpoint.isContextual("/auth/google/app/exchange"))
        assertTrue(Endpoint.isContextual("/matters"))
    }

    @Test
    fun jsonObjectOfOmitsNulls() {
        val o = jsonObjectOf("a" to 1, "b" to null, "c" to kotlinx.serialization.json.JsonNull, "d" to listOf("x"))
        assertEquals("""{"a":1,"c":null,"d":["x"]}""", o.toString())
    }
}
