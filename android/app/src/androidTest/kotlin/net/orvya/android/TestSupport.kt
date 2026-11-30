package net.orvya.android

import android.graphics.Bitmap
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.test.SemanticsNodeInteractionsProvider
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.junit4.ComposeTestRule
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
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

/** Captura da tela inteira, gravada pelo TestStorage (o CI publica como artefato). */
fun ComposeTestRule.screenshot(name: String) {
    waitForIdle()
    // Dá tempo de o quadro chegar à tela (a captura do sistema lê o que já foi desenhado).
    Thread.sleep(1200)
    waitForIdle()
    // A tela do aparelho inteira (com diálogos, folhas e a barra de status), pela automação de interface do sistema.
    val bitmap = InstrumentationRegistry.getInstrumentation().uiAutomation.takeScreenshot() ?: return
    runCatching {
        TestStorage().openOutputFile("screenshots/$name.png").use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
    }
}

fun ComposeTestRule.waitForTag(tag: String, timeoutMs: Long = 15_000) {
    waitUntil(timeoutMs) { onAllNodesWithTag(tag, useUnmergedTree = true).fetchSemanticsNodes().isNotEmpty() }
}

fun ComposeTestRule.waitForText(text: String, timeoutMs: Long = 15_000) {
    waitUntil(timeoutMs) { onAllNodesWithText(text, substring = true, useUnmergedTree = true).fetchSemanticsNodes().isNotEmpty() }
}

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
