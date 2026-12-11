package net.orvya.android

import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.performTextInput
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assume.assumeTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

/**
 * Ponta a ponta contra um backend real de testes (seed sintético de demonstração): entra com a conta de demonstração e
 * percorre as abas e os módulos do Menu. Só roda com `-Porvya.e2eUrl` e `-Porvya.e2ePassword` (build apontado para esse
 * servidor com `-Porvya.baseUrl`).
 */
@RunWith(AndroidJUnit4::class)
class EndToEndTest {
    @get:Rule
    val rule = createAndroidComposeRule<MainActivity>()

    @Before
    fun requireBackend() = assumeTrue("Sem backend de integração", E2E.enabled)

    private fun login() {
        rule.openLogin(30_000)
        rule.onNodeWithTag("login.email").performTextInput(E2E.email)
        rule.onNodeWithTag("login.password").performTextInput(E2E.password)
        rule.onNodeWithTag("login.submit").performClick()
        rule.waitForTag("tab.agenda", 45_000)
    }

    @Test
    fun loginAndBrowseModules() {
        if (!rule.exists("tab.agenda")) login()
        rule.waitForIdle()
        Thread.sleep(2500)
        rule.screenshot("e2e-01-agenda")
        for ((tag, name) in listOf("tab.matters" to "e2e-02-processos", "tab.menu" to "e2e-04-menu")) {
            rule.onNodeWithTag(tag).performClick()
            Thread.sleep(2500)
            rule.screenshot(name)
        }
        if (rule.exists("tab.publications")) {
            rule.onNodeWithTag("tab.publications").performClick()
            Thread.sleep(2500)
            rule.screenshot("e2e-05-publicacoes")
            rule.onNodeWithTag("tab.menu").performClick()
        }
        // O Captain não fica no Menu (abre pelo botão da barra de baixo, desde 11/12/2026).
        val modules = listOf("alerts", "contacts", "documents", "lawsuitSearch", "odsign", "financial", "charges", "honoraries", "admin")
        modules.forEachIndexed { i, m ->
            val found = runCatching { rule.onNodeWithTag("menu.lista").performScrollToNode(hasTestTag("more.$m")) }.isSuccess
            if (found && rule.exists("more.$m")) {
                rule.onNodeWithTag("more.$m").performClick()
                rule.waitForTag("sheet.close")
                Thread.sleep(2500)
                rule.screenshot("e2e-1${i}-$m")
                rule.onNodeWithTag("sheet.close").performClick()
                rule.waitUntil(5_000) { !rule.exists("sheet.close") }
            }
        }
        rule.onNodeWithTag("menu.lista").performScrollToNode(hasTestTag("more.profile"))
        rule.onNodeWithTag("more.profile").performClick()
        rule.waitForTag("sheet.close")
        Thread.sleep(2000)
        rule.screenshot("e2e-20-conta")
    }
}
