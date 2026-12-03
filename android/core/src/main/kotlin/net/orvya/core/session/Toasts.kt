package net.orvya.core.session

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import net.orvya.core.theme.Orvya
import net.orvya.core.ui.sfIcon
import net.orvya.kit.userMessage

/** Retorno visual das operações ("Processo salvo", erros de ações rápidas), o `ToastCenter` do iOS. */
@Stable
class ToastCenter {
    enum class Kind { SUCCESS, ERROR, INFO }
    data class Toast(val id: Long, val message: String, val kind: Kind)

    var current by mutableStateOf<Toast?>(null)
        private set
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private var timer: Job? = null
    private var seq = 0L

    fun success(message: String) = show(message, Kind.SUCCESS)
    fun error(message: String) = show(message, Kind.ERROR)
    fun info(message: String) = show(message, Kind.INFO)
    fun error(error: Throwable) = show(error.userMessage, Kind.ERROR)

    private fun show(message: String, kind: Kind) {
        val toast = Toast(++seq, message, kind)
        current = toast
        timer?.cancel()
        timer = scope.launch {
            delay(if (kind == Kind.ERROR) 5000 else 3000)
            if (current?.id == toast.id) current = null
        }
    }

    fun dismiss() { current = null }
}

val LocalToasts = staticCompositionLocalOf<ToastCenter> { error("ToastCenter não fornecido") }

/** Toast flutuante embaixo, sobre tudo (inclusive as folhas). */
@Composable
fun ToastOverlay(toasts: ToastCenter) {
    val c = Orvya.colors
    Box(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.navigationBars), contentAlignment = Alignment.BottomCenter) {
        var last by androidx.compose.runtime.remember { mutableStateOf<ToastCenter.Toast?>(null) }
        toasts.current?.let { last = it }
        AnimatedVisibility(
            visible = toasts.current != null,
            enter = slideInVertically { it } + fadeIn(),
            exit = slideOutVertically { it } + fadeOut(),
        ) {
            val toast = last ?: return@AnimatedVisibility
            val shape = RoundedCornerShape(16.dp)
            Row(
                Modifier.padding(start = 16.dp, end = 16.dp, bottom = 64.dp).fillMaxWidth()
                    .shadow(12.dp, shape, ambientColor = Color.Black.copy(alpha = 0.1f))
                    .background(c.card, shape)
                    .border(0.5.dp, c.line, shape)
                    .clickable { toasts.dismiss() }
                    .padding(horizontal = 16.dp, vertical = 12.dp)
                    .semantics { liveRegion = LiveRegionMode.Polite }
                    .testTag("toast"),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                val (icon, color) = when (toast.kind) {
                    ToastCenter.Kind.SUCCESS -> "checkmark.circle.fill" to c.statusSuccess
                    ToastCenter.Kind.ERROR -> "exclamationmark.triangle.fill" to c.statusDanger
                    ToastCenter.Kind.INFO -> "info.circle.fill" to c.brandPrimary
                }
                Icon(sfIcon(icon), contentDescription = null, tint = color, modifier = Modifier.size(22.dp))
                Spacer(Modifier.width(10.dp))
                Text(toast.message, style = Orvya.type.subheadline, color = c.ink, modifier = Modifier.weight(1f))
            }
        }
    }
}
