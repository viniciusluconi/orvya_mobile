package net.orvya.android

import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollToNode
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import net.orvya.android.auth.GoogleAuthState
import net.orvya.core.nav.AppRouter
import net.orvya.core.session.SessionStore
import net.orvya.core.session.ToastCenter
import net.orvya.core.theme.OrvyaTheme
import net.orvya.kit.ApiClient
import net.orvya.kit.ApiConfiguration
import net.orvya.kit.Me
import net.orvya.kit.MemoryCredentialStore
import net.orvya.kit.OrvyaJson
import net.orvya.kit.todayIn
import okhttp3.Interceptor
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import java.time.LocalDate
import java.time.temporal.ChronoUnit

/**
 * Capturas da Play Store: o app real, no tema claro, com dados fictícios do escritório "Duarte & Associados" servidos
 * por um interceptor (os JSON em `assets/store`), sem rede e sem tocar na produção.
 */
@RunWith(AndroidJUnit4::class)
class StoreScreenshotsTest {
    @get:Rule
    val rule = createAndroidComposeRule<androidx.activity.ComponentActivity>()

    /**
     * Os JSON foram escritos com [FIXTURE_TODAY] como "hoje". A agenda abre rolada no dia de hoje e só compõe os dias perto
     * da tela, então as datas `AAAA-MM-DD` são deslocadas para que esse dia caia em hoje (no fuso do app): as capturas
     * continuam atuais e o teste não quebra com a passagem do tempo. Números sem hífen (CNJ) não são tocados.
     */
    private val shiftDays = ChronoUnit.DAYS.between(FIXTURE_TODAY, todayIn())

    private fun asset(name: String): String {
        val raw = InstrumentationRegistry.getInstrumentation().context.assets.open("store/$name.json").bufferedReader().use { it.readText() }
        return if (shiftDays == 0L) raw else ISO_DATE.replace(raw) { LocalDate.parse(it.value).plusDays(shiftDays).toString() }
    }

    private companion object {
        val FIXTURE_TODAY: LocalDate = LocalDate.of(2026, 12, 2)
        val ISO_DATE = Regex("""(?<!\d)\d{4}-\d{2}-\d{2}(?!\d)""")
    }

    private val routes = mapOf(
        "auth/csrf" to "auth_csrf",
        "lookups/members" to "lookups_members",
        "lookups/teams" to "lookups_teams",
        "activities" to "activities",
        "alerts/counts" to "alerts_counts",
        "alerts" to "alerts_unread",
        "publications/counts" to "publications_counts",
        "publications" to "publications_received",
        "matters/search" to "matters_search",
        "contacts" to "contacts",
        "financial/accounts" to "financial_accounts",
        "financial/categories" to "financial_categories",
        "financial/cost-centers" to "financial_cost_centers",
        "financial/entries" to "financial_entries",
        // Captain (status, habilidades, conversas e uma conversa com consultas, cartão de itens e proposta).
        "captain/status" to "captain_status",
        "captain/chat/config" to "captain_chat_config",
        "captain/chats" to "captain_chats",
        "captain/chats/preview-1" to "captain_chat_detail",
        "captain/account" to "captain_account",
        // Triagem guardada da lista das Publicações (a caixinha roxa do Captain nas linhas).
        "captain/publications/triage" to "captain_publications_triage",
    )

    private val fixtures = Interceptor { chain ->
        val request = chain.request()
        val path = request.url.encodedPath.substringAfter("/api/v1/").trimEnd('/')
        val file = routes[path]
        val (code, body) = if (file != null) 200 to asset(file)
        else 404 to """{"error":{"code":"NOT_FOUND","message":"Não encontrado"}}"""
        Response.Builder()
            .request(request)
            .protocol(Protocol.HTTP_1_1)
            .code(code)
            .message(if (code == 200) "OK" else "Not Found")
            .body(body.toResponseBody("application/json; charset=utf-8".toMediaType()))
            .build()
    }

    private fun start() {
        val http = OkHttpClient.Builder().addInterceptor(fixtures).build()
        val client = ApiClient(ApiConfiguration("https://demo.orvya.test"), MemoryCredentialStore(), http)
        val session = SessionStore(client)
        session.openPreview(OrvyaJson.decodeFromString(Me.serializer(), asset("me")))
        rule.setContent {
            OrvyaTheme(dark = false) {
                OrvyaRoot(session, AppRouter(), ToastCenter(), GoogleAuthState(), null) {}
            }
        }
    }

    private fun settle(text: String) {
        rule.waitForText(text)
        Thread.sleep(800)
    }

    @Test
    fun captureStoreScreens() {
        start()
        rule.waitForTag("tab.agenda")
        settle("Audiência de conciliação")
        rule.screenshot("store-01-agenda")

        rule.onNodeWithTag("tab.matters").performClick()
        settle("Ana Paula Ribeiro")
        rule.screenshot("store-02-processos")

        rule.onNodeWithTag("tab.publications").performClick()
        settle("contrarrazões")
        rule.screenshot("store-03-publicacoes")

        // Notificações ficam no Menu desde 11/12/2026 e abrem em folha.
        rule.onNodeWithTag("tab.menu").performClick()
        rule.waitForTag("menu.lista")
        rule.onNodeWithTag("more.alerts").performClick()
        settle("Nova publicação no DJEN")
        rule.screenshot("store-04-notificacoes")
        rule.onNodeWithTag("sheet.close").performClick()
        rule.waitUntil(5_000) { !rule.exists("sheet.close") }
        rule.waitForTag("menu.lista")
        rule.onNodeWithTag("more.contacts").performClick()
        rule.waitForTag("sheet.close")
        settle("Construtora Horizonte")
        rule.screenshot("store-05-contatos")
        rule.onNodeWithTag("sheet.close").performClick()
        rule.waitUntil(5_000) { !rule.exists("sheet.close") }

        rule.onNodeWithTag("menu.lista").performScrollToNode(hasTestTag("more.financial"))
        rule.onNodeWithTag("more.financial").performClick()
        settle("Honorários")
        rule.screenshot("store-06-financeiro")
    }

    /** O Captain: a conversa nova (aberta pela barra de baixo), a folha Conversas e uma conversa guardada. */
    @Test
    fun captureCaptainScreens() {
        start()
        rule.waitForTag("tab.agenda")
        rule.waitForTag("tab.captain", 20_000)
        rule.onNodeWithTag("tab.captain").performClick()
        settle("Comece a usar o Captain")
        rule.screenshot("store-captain-01-nova")
        rule.onNodeWithTag("captain.historico").performClick()
        settle("Prazos da semana")
        rule.screenshot("store-captain-02-conversas")
        rule.onAllNodesWithTag("captain.conversa")[0].performClick()
        settle("Próximo passo")
        rule.screenshot("store-captain-03-conversa")
    }
}
