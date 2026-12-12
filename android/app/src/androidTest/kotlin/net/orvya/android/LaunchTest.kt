package net.orvya.android

import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTextClearance
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTextReplacement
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

    /**
     * Criar conta: as quatro primeiras etapas com as regras do web (sem enviar: o envio cria um pré-cadastro de verdade e
     * manda o código por e-mail). O X volta à tela inicial.
     */
    @Test
    fun signupStepsValidateAndAdvance() {
        rule.waitForTag("welcome.start")
        rule.onNodeWithTag("welcome.start").performClick()
        rule.waitForTag("signup.name")
        rule.screenshot("04-cadastro-nome-email")
        // O texto entra direto no campo (sem depender do foco e do teclado, que no Android 15 às vezes chegam depois da
        // folha abrir e perdiam o que era digitado). Depois de digitar, os botões vão pela ação de clique (`tapAfterTyping`):
        // o teclado sobe a tela no meio do toque e o clique de dedo era cancelado. Com os campos vazios o "Continuar" fica
        // desabilitado, por isso o helper espera ele habilitar.
        rule.onNodeWithTag("signup.name").performTextReplacement("Ana Lima")
        rule.onNodeWithTag("signup.email").performTextReplacement("ana@")
        rule.tapAfterTyping("signup.next")
        rule.waitForText("Confira o e-mail digitado.")
        // O e-mail inteiro de novo, sem depender de onde o cursor fica ao voltar ao campo.
        rule.onNodeWithTag("signup.email").performTextReplacement("ana@escritorio.com.br")
        rule.tapAfterTyping("signup.next")

        rule.waitForTag("signup.volume.FROM_51_TO_150")
        rule.screenshot("05-cadastro-carteira")
        rule.onNodeWithTag("signup.volume.FROM_51_TO_150").performClick()

        rule.waitForTag("signup.phone")
        rule.onNodeWithTag("signup.phone").performTextInput("4533334444")
        rule.tapAfterTyping("signup.next")
        rule.waitForText("Informe um celular válido com DDD")
        rule.onNodeWithTag("signup.phone").performTextClearance()
        rule.onNodeWithTag("signup.phone").performTextInput("45999998888")
        rule.onNodeWithText("(45) 99999-8888").assertIsDisplayed()
        rule.screenshot("06-cadastro-celular")
        rule.tapAfterTyping("signup.next")

        rule.waitForTag("signup.password")
        rule.onNodeWithTag("signup.password").performTextInput("12345")
        rule.tapAfterTyping("signup.submit")
        // A dica fica sempre embaixo do campo; o erro é a segunda ocorrência do texto.
        rule.waitUntil(5_000) { rule.onAllNodesWithText("Use pelo menos 6 caracteres.", useUnmergedTree = true).fetchSemanticsNodes().size >= 2 }
        rule.screenshot("07-cadastro-senha")

        // Voltar refaz o caminho com os dados guardados; o X da primeira etapa volta à tela inicial.
        rule.onNodeWithTag("signup.back").performClick()
        rule.waitForTag("signup.phone")
        rule.onNodeWithTag("signup.back").performClick()
        rule.onNodeWithTag("signup.back").performClick()
        rule.waitForTag("signup.name")
        rule.onNodeWithText("Ana Lima").assertIsDisplayed()
        rule.onNodeWithTag("signup.close").performClick()
        rule.waitForTag("welcome.start")
    }
}
