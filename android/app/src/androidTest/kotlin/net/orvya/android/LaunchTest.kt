package net.orvya.android

import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTextInput
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

/**
 * Sem servidor: o app abre na tela inicial (sem sessão salva); "Já tenho uma conta" leva à entrada, com os campos, o
 * Google, a recuperação de senha e o X que volta à tela inicial.
 */
@RunWith(AndroidJUnit4::class)
class LaunchTest {
    @get:Rule
    val rule = createAndroidComposeRule<MainActivity>()

    @Test
    fun opensOnWelcomeScreen() {
        rule.waitForTag("welcome")
        rule.onNodeWithTag("welcome.start").assertIsDisplayed()
        rule.onNodeWithTag("welcome.login").assertIsDisplayed()
        rule.onNodeWithText("na palma da mão", substring = true).assertIsDisplayed()
        rule.screenshot("00-boas-vindas")
        rule.onNodeWithTag("welcome.login").performClick()
        rule.waitForTag("login.close")
        rule.onNodeWithTag("login.close").performClick()
        rule.waitForTag("welcome.login")
    }

    @Test
    fun opensOnLoginScreen() {
        rule.openLogin()
        rule.onNodeWithTag("login.email").assertIsDisplayed()
        rule.onNodeWithTag("login.password").assertIsDisplayed()
        rule.onNodeWithTag("login.submit").assertIsNotEnabled()
        rule.onNodeWithTag("login.google").assertIsDisplayed()
        rule.onNodeWithText("Esqueceu a senha?").assertIsDisplayed()
        rule.screenshot("01-entrar")
    }

    @Test
    fun forgotPasswordOpensAndGoesBack() {
        rule.openLogin()
        rule.onNodeWithTag("login.forgot").performClick()
        rule.waitForTag("forgot.email")
        rule.onNodeWithText("Recuperar senha").assertIsDisplayed()
        rule.onNodeWithTag("forgot.email").performTextInput("ana@escritorio.com.br")
        rule.screenshot("02-recuperar-senha")
        rule.onNodeWithTag("nav.back").performClick()
        rule.waitForTag("login.email")
    }

    @Test
    fun inviteDialogOpens() {
        rule.openLogin()
        rule.onNodeWithTag("login.invite").performClick()
        rule.waitForText("Abrir convite")
        rule.screenshot("03-convite")
    }
}
