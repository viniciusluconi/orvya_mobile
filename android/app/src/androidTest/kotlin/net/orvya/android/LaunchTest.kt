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

/** Sem servidor: o app abre na entrada (sem sessão salva) com os campos, o Google e a recuperação de senha. */
@RunWith(AndroidJUnit4::class)
class LaunchTest {
    @get:Rule
    val rule = createAndroidComposeRule<MainActivity>()

    @Test
    fun opensOnLoginScreen() {
        rule.waitForTag("login.email")
        rule.onNodeWithTag("login.email").assertIsDisplayed()
        rule.onNodeWithTag("login.password").assertIsDisplayed()
        rule.onNodeWithTag("login.submit").assertIsNotEnabled()
        rule.onNodeWithTag("login.google").assertIsDisplayed()
        rule.onNodeWithText("Esqueceu a senha?").assertIsDisplayed()
        rule.screenshot("01-entrar")
    }

    @Test
    fun forgotPasswordOpensAndGoesBack() {
        rule.waitForTag("login.forgot")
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
        rule.waitForTag("login.invite")
        rule.onNodeWithTag("login.invite").performClick()
        rule.waitForText("Abrir convite")
        rule.screenshot("03-convite")
    }
}
