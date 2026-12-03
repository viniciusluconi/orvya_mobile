package net.orvya.feature.account

import java.util.UUID
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonElement
import net.orvya.kit.AccessProfile
import net.orvya.kit.AuthService
import net.orvya.kit.Endpoint
import net.orvya.kit.MemoryCredentialStore
import net.orvya.kit.Page
import net.orvya.kit.get
import net.orvya.kit.jsonObjectOf
import net.orvya.kit.stringValue
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test

/** Porte de `AuthIntegrationTests.swift`: login, perfis, CSRF, sessões, contexto e isolamento entre escritórios. */
class AuthIntegrationTest {
    @Test
    fun loginMeAndProfilesOfEachRole() = runBlocking<Unit> {
        val coordinator = IT.login(IT.Account.COORDINATOR)
        assertEquals("APP", coordinator.me.sessionKind)
        assertNotNull(coordinator.me.tenant)
        assertEquals(AccessProfile.COORDINATOR, coordinator.me.membership?.profile)
        assertNotNull(coordinator.credentials.sessionToken)
        assertNotNull(coordinator.credentials.csrfToken)

        val collaborator = IT.login(IT.Account.COLLABORATOR)
        assertEquals(AccessProfile.COLLABORATOR, collaborator.me.membership?.profile)
        assertEquals(coordinator.me.tenant?.id, collaborator.me.tenant?.id)

        val supervised = IT.login(IT.Account.SUPERVISED)
        assertEquals(AccessProfile.SUPERVISED_LAWYER, supervised.me.membership?.profile)
    }

    @Test
    fun wrongPasswordIsRejectedWithoutSessionExpiry() = runBlocking<Unit> {
        val client = IT.client()
        assertApiError(401, "INVALID_CREDENTIALS") { IT.withLoginRetry { AuthService(client).login(IT.email(IT.Account.COORDINATOR), "senha-errada-${UUID.randomUUID()}") } }
    }

    @Test
    fun logoutRevokesTheSessionOnTheServer() = runBlocking<Unit> {
        // Sessão própria deste teste (outra conta), encerrada por ele mesmo.
        val session = IT.freshLogin(IT.Account.AUTONOMOUS)
        val saved = session.credentials
        AuthService(session.client).logout()
        assertNull(session.credentials.sessionToken)
        // O mesmo cookie, reaproveitado depois do logout, não abre mais nada.
        val replay = IT.client(MemoryCredentialStore(saved))
        assertApiError(401, "UNAUTHENTICATED") { AuthService(replay).me() }
    }

    @Test
    fun mutationWithoutCsrfIsRefused() {
        val session = runBlocking { IT.login(IT.Account.COORDINATOR) }
        val request = Request.Builder()
            .url(IT.baseUrl.trimEnd('/') + "/api/v1/auth/switch-tenant")
            .header("Accept", "application/json")
            .header("Cookie", "orvya_sid=${session.credentials.sessionToken.orEmpty()}")
            .post("""{"tenantId":"x"}""".toRequestBody("application/json".toMediaType()))
            .build()
        OkHttpClient().newCall(request).execute().use { response ->
            assertEquals(403, response.code)
            assertTrue(response.body?.string().orEmpty().contains("CSRF_INVALID"))
        }
    }

    @Test
    fun sessionsListMarksCurrent() = runBlocking<Unit> {
        val session = IT.login(IT.Account.COORDINATOR)
        val sessions = AuthService(session.client).sessions()
        assertTrue(sessions.any { it.current })
        assertTrue(sessions.any { (it.userAgent ?: "").contains("Orvya-Android") })
    }

    @Test
    fun staleContextIsRejected() = runBlocking<Unit> {
        val session = IT.login(IT.Account.COORDINATOR)
        session.client.setContextIdentity("""["outro","x","APP",null]""")
        try {
            assertApiError(409, "SESSION_CONTEXT_CHANGED") { session.client.send<JsonElement>(Endpoint.get("/auth/sessions")) }
        } finally {
            // A sessão é compartilhada com os outros testes: volta à identidade certa.
            session.client.setContextIdentity(session.me.contextIdentity)
        }
    }

    @Test
    fun portalClientGetsPortalSessionAndNoOfficeRoutes() = runBlocking<Unit> {
        val portal = IT.loginIfSeeded(IT.Account.PORTAL_CLIENT)
        assertEquals("PORTAL", portal.me.sessionKind)
        assertNull("o cliente não vê o plano do escritório", portal.me.plan)
        assertApiError(404) { portal.client.send<JsonElement>(Endpoint.post("/matters/search", jsonObjectOf())) }
    }

    @Test
    fun otherOfficeCannotReadMatterById() = runBlocking<Unit> {
        val silva = IT.login(IT.Account.COORDINATOR)
        val page = silva.client.send<Page<JsonElement>>(Endpoint.post("/matters/search", jsonObjectOf("status" to "ALL")))
        val id = page.items.firstOrNull()?.get("id").stringValue
        assumeTrue("seed sem processos", id != null)
        val oliveira = IT.login(IT.Account.OTHER_OFFICE)
        assertNotEquals(silva.me.tenant?.id, oliveira.me.tenant?.id)
        assertApiError(404) { oliveira.client.send<JsonElement>(Endpoint.get("/matters/$id")) }
        val theirs = oliveira.client.send<Page<JsonElement>>(Endpoint.post("/matters/search", jsonObjectOf("status" to "ALL")))
        assertFalse(theirs.items.any { it["id"].stringValue == id })
    }
}
