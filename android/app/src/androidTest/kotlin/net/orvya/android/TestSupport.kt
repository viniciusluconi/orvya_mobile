package net.orvya.android

import android.graphics.Bitmap
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.ComposeTimeoutException
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.SemanticsNodeInteractionsProvider
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.isRoot
import androidx.compose.ui.test.junit4.ComposeTestRule
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performSemanticsAction
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.services.storage.TestStorage

/** Argumentos dos testes de ponta a ponta (`-Porvya.e2eUrl=... -Porvya.e2ePassword=...`); vazios pulam esses testes. */
object E2E {
    private val args get() = InstrumentationRegistry.getArguments()
    val url: String get() = args.getString("orvyaE2EUrl").orEmpty()
    val password: String get() = args.getString("orvyaE2EPassword").orEmpty()
    val email: String get() = args.getString("orvyaE2EEmail").orEmpty().ifEmpty { "coordenador@silva.demo" }
    val enabled: Boolean get() = url.isNotEmpty() && password.isNotEmpty()
}

/** Captura preta ou vazia (janela com FLAG_SECURE): confere uma grade de pontos. */
private fun Bitmap.isBlank(): Boolean {
    val first = getPixel(0, 0)
    for (y in 0 until height step maxOf(1, height / 24)) {
        for (x in 0 until width step maxOf(1, width / 12)) {
            if (getPixel(x, y) != first) return false
        }
    }
    return true
}

/** Captura da tela inteira, gravada pelo TestStorage (o CI publica como artefato). */
fun ComposeTestRule.screenshot(name: String) {
    waitForIdle()
    // Dá tempo de o quadro chegar à tela (a captura do sistema lê o que já foi desenhado).
    Thread.sleep(1200)
    waitForIdle()
    // A tela do aparelho inteira (com diálogos, folhas e a barra de status), pela automação de interface do sistema. Telas
    // com FLAG_SECURE (o Captain, por sigilo) não saem na captura do sistema: aí vai o desenho da camada de cima do app.
    val bitmap = InstrumentationRegistry.getInstrumentation().uiAutomation.takeScreenshot()?.takeUnless { it.isBlank() }
        ?: runCatching {
            val roots = onAllNodes(isRoot())
            roots[roots.fetchSemanticsNodes().size - 1].captureToImage().asAndroidBitmap()
        }.getOrNull()
        ?: return
    runCatching {
        TestStorage().openOutputFile("screenshots/$name.png").use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
    }
}

fun ComposeTestRule.waitForTag(tag: String, timeoutMs: Long = 15_000) {
    waitOrExplain("a tag \"$tag\"", timeoutMs) { onAllNodesWithTag(tag, useUnmergedTree = true).fetchSemanticsNodes().isNotEmpty() }
}

fun ComposeTestRule.waitForText(text: String, timeoutMs: Long = 15_000) {
    waitOrExplain("o texto \"$text\"", timeoutMs) {
        onAllNodesWithText(text, substring = true, useUnmergedTree = true).fetchSemanticsNodes().isNotEmpty()
    }
}

/** Espera o botão com a tag ficar habilitado (o estado da tela já recebeu o que foi digitado). */
fun ComposeTestRule.waitForEnabled(tag: String, timeoutMs: Long = 15_000) {
    waitOrExplain("a tag \"$tag\" habilitada", timeoutMs) {
        onAllNodesWithTag(tag, useUnmergedTree = true).fetchSemanticsNodes().any { SemanticsProperties.Disabled !in it.config }
    }
}

/**
 * Toca no botão pela ação de clique (a mesma do leitor de tela), sem gesto de dedo, depois de digitar num campo. O teclado
 * abre com a animação do sistema, fora do relógio do teste, e as telas que sobem com o teclado (`WindowInsets.ime`, como
 * o cadastro) movem o botão entre o toque e a soltura: o `clickable` entendia que o dedo saiu do botão e cancelava o
 * clique (no Android 15, o "Continuar" do cadastro não mostrava o erro do e-mail).
 */
fun ComposeTestRule.tapAfterTyping(tag: String) {
    waitForEnabled(tag)
    onNodeWithTag(tag).assertIsEnabled().performSemanticsAction(SemanticsActions.OnClick)
    waitForIdle()
}

/** Espera a condição; se o tempo acabar, a falha diz o que se esperava e os textos que estavam na tela. */
private fun ComposeTestRule.waitOrExplain(what: String, timeoutMs: Long, condition: () -> Boolean) {
    try {
        waitUntil(timeoutMs, condition)
    } catch (e: ComposeTimeoutException) {
        throw AssertionError("Sem $what depois de $timeoutMs ms. Na tela: ${screenTexts()}", e)
    }
}

private fun ComposeTestRule.screenTexts(): String = runCatching {
    onAllNodes(SemanticsMatcher.keyIsDefined(SemanticsProperties.Text), useUnmergedTree = true).fetchSemanticsNodes()
        .flatMap { node -> node.config[SemanticsProperties.Text].map { it.text } }
        .filter { it.isNotBlank() }.take(40).joinToString(" | ")
}.getOrElse { "(não foi possível ler: ${it.message})" }

fun SemanticsNodeInteractionsProvider.exists(tag: String): Boolean =
    onAllNodesWithTag(tag, useUnmergedTree = true).fetchSemanticsNodes().isNotEmpty()

/** Sem sessão o app abre na tela inicial: "Já tenho uma conta" leva à entrada. */
fun ComposeTestRule.openLogin(timeoutMs: Long = 15_000) {
    waitUntil(timeoutMs) {
        onAllNodesWithTag("welcome.login", useUnmergedTree = true).fetchSemanticsNodes().isNotEmpty() ||
            onAllNodesWithTag("login.email", useUnmergedTree = true).fetchSemanticsNodes().isNotEmpty()
    }
    if (onAllNodesWithTag("login.email", useUnmergedTree = true).fetchSemanticsNodes().isEmpty()) {
        onNodeWithTag("welcome.login").performClick()
    }
    waitForTag("login.email", timeoutMs)
}
