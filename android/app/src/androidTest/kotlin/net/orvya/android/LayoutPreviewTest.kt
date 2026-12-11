package net.orvya.android

import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.hasTestTag
import androidx.test.ext.junit.runners.AndroidJUnit4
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
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

/**
 * Prévia do layout sem servidor (a `-ui-layout-preview` do iOS): uma sessão local de demonstração, sem rede (os módulos
 * mostram "Sem conexão"), para conferir a barra de abas, o Menu e as folhas.
 */
@RunWith(AndroidJUnit4::class)
class LayoutPreviewTest {
    @get:Rule
    val rule = createAndroidComposeRule<androidx.activity.ComponentActivity>()

    private val previewMe = """
        {"sessionKind":"APP",
         "user":{"id":"preview-user","name":"Marina Duarte","nickname":"Marina","email":"marina@duarte.adv.br","platformRole":"NONE","platformAreas":[],"isPrimarySuperAdmin":false,"hasPhoto":false},
         "tenant":{"id":"preview-tenant","name":"Duarte & Associados","status":"ACTIVE","readOnly":false},
         "membership":{"userId":"preview-user","profile":"COORDINATOR","isAdmin":true,"canAccessFinancial":true,"canAccessHonoraries":true,"teamIds":[]},
         "memberships":[{"tenantId":"preview-tenant","tenantName":"Duarte & Associados","tenantStatus":"ACTIVE"}],
         "features":{"publications":true,"lawsuitSearch":true,"odsign":true,"billing":true},"preferences":{"timezone":"America/Sao_Paulo"}}
    """.trimIndent()

    private fun start() {
        // Servidor inexistente: as consultas falham como "Sem conexão", sem tocar na produção.
        val client = ApiClient(ApiConfiguration("http://127.0.0.1:9"), MemoryCredentialStore())
        val session = SessionStore(client)
        session.openPreview(OrvyaJson.decodeFromString(Me.serializer(), previewMe))
        rule.setContent {
            OrvyaTheme(dark = false) {
                OrvyaRoot(session, AppRouter(), ToastCenter(), GoogleAuthState(), null) {}
            }
        }
    }

    @Test
    fun tabsAndMenu() {
        start()
        rule.waitForTag("tab.agenda")
        rule.screenshot("10-agenda")
        for ((tag, name) in listOf("tab.matters" to "11-processos", "tab.publications" to "12-publicacoes", "tab.menu" to "14-menu")) {
            rule.onNodeWithTag(tag).performClick()
            rule.waitForIdle()
            rule.screenshot(name)
        }
        rule.waitForTag("menu.lista")
        // Notificações ficam no Menu desde 11/12/2026 e abrem em folha.
        rule.onNodeWithTag("more.alerts").performClick()
        rule.waitForTag("sheet.close")
        rule.screenshot("13-notificacoes")
        rule.onNodeWithTag("sheet.close").performClick()
        rule.waitUntil(5_000) { !rule.exists("sheet.close") }
        rule.onNodeWithTag("more.contacts").performClick()
        rule.waitForTag("sheet.close")
        rule.screenshot("15-contatos-em-folha")
        rule.onNodeWithTag("sheet.close").performClick()
        rule.waitUntil(5_000) { !rule.exists("sheet.close") }
        rule.onNodeWithTag("more.profile").performClick()
        rule.waitForTag("sheet.close")
        rule.screenshot("16-conta")
    }

    @Test
    fun logoutAsksForConfirmation() {
        start()
        rule.waitForTag("tab.menu")
        rule.onNodeWithTag("tab.menu").performClick()
        rule.waitForTag("menu.lista")
        rule.onNodeWithTag("menu.lista").performScrollToNode(hasTestTag("menu.logout"))
        rule.onNodeWithTag("menu.logout").performClick()
        rule.waitForTag("menu.logout.confirmar")
        rule.screenshot("17-sair")
    }
}
