package net.orvya.feature.platform

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch
import net.orvya.core.files.copyToClipboard
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.NavIcon
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.session.LocalToasts
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.theme.w
import net.orvya.core.ui.BannerView
import net.orvya.core.ui.FieldErrorText
import net.orvya.core.ui.FormMultilineField
import net.orvya.core.ui.FormRow
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.OrvyaIcon
import net.orvya.core.ui.pressDim
import net.orvya.core.ui.sfIcon
import net.orvya.kit.ApiClient

// Componentes do grupo Platform (Portal do Cliente e ODSign), sem alterar a base compartilhada (o `PlatformComponents.swift`).

/** Texto secundário numa linha de lista/formulário ("Nenhum telefone", avisos e explicações). */
@Composable
internal fun FormNote(text: String, modifier: Modifier = Modifier, style: TextStyle = Orvya.type.body, color: Color = Orvya.colors.graphite) {
    FormRow(modifier) { Text(text, style = style, color = color, modifier = Modifier.weight(1f)) }
}

/** Faixa de aviso dentro de uma seção (na margem do app). */
@Composable
internal fun BannerSection(text: String, tone: StatusTone, icon: String, content: (@Composable () -> Unit)? = null) {
    FormSection {
        BannerView(text, tone = tone, icon = icon, modifier = Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 4.dp))
        content?.invoke()
    }
}

/** Linha com valor longo (Pix, linha digitável, identificador) e o botão Copiar. */
@Composable
internal fun PlatformCopyRow(label: String, value: String, copiedMessage: String = "Copiado.", testTag: String? = null) {
    val context = LocalContext.current
    val toasts = LocalToasts.current
    FormRow {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(label, style = Orvya.type.subheadline, color = Orvya.colors.graphite)
            SelectionContainer {
                Text(
                    value,
                    style = Orvya.type.footnote.copy(fontFamily = FontFamily.Monospace),
                    color = Orvya.colors.ink,
                    maxLines = 4,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            Row(
                Modifier.heightIn(min = 44.dp).testTag(testTag ?: "copy.$label").pressDim {
                    copyToClipboard(context, value)
                    toasts.success(copiedMessage)
                },
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Icon(sfIcon(OrvyaIcon.copy), contentDescription = null, tint = Orvya.colors.brandPrimary, modifier = Modifier.size(18.dp))
                Spacer(Modifier.width(6.dp))
                Text("Copiar", style = Orvya.type.subheadline, color = Orvya.colors.brandPrimary)
            }
        }
    }
}

/** Configuração da folha de motivo (anular, anular e excluir). */
internal data class ReasonConfig(
    val title: String,
    val message: String? = null,
    val presets: List<String> = emptyList(),
    val confirmLabel: String = "Confirmar",
    val destructive: Boolean = false,
    val maxLength: Int = 500,
    val required: Boolean = true,
)

/**
 * Folha de motivo para ações que pedem justificativa (o `PlatformReasonSheet` do iOS): motivos prontos, "Outro motivo" com
 * o texto livre e a confirmação fixa embaixo (a destrutiva em vermelho). Fecha sozinha quando `onConfirm` dá certo.
 */
@Composable
internal fun <T : Any> PlatformReasonSheet(
    item: T?,
    onDismiss: () -> Unit,
    config: (T) -> ReasonConfig,
    onConfirm: suspend (T, String) -> Boolean,
) {
    var running by remember { mutableStateOf(false) }
    OrvyaSheet(item = item, onDismiss = { if (!running) onDismiss() }, dismissEnabled = !running) { value ->
        key(value) {
            PlatformReasonForm(config(value), onRunningChange = { running = it }, onClose = { running = false; onDismiss() }) { reason ->
                onConfirm(value, reason)
            }
        }
    }
}

private const val OTHER_REASON = "__other"

@Composable
private fun PlatformReasonForm(
    config: ReasonConfig,
    onRunningChange: (Boolean) -> Unit,
    onClose: () -> Unit,
    onConfirm: suspend (String) -> Boolean,
) {
    val scope = rememberCoroutineScope()
    var choice by remember { mutableStateOf(config.presets.firstOrNull() ?: "") }
    var other by remember { mutableStateOf("") }
    var running by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val reason = (if (config.presets.isEmpty() || choice == OTHER_REASON) other else choice).trim()
    val c = Orvya.colors

    OrvyaScreen(
        title = config.title,
        navigationIcon = NavIcon.Close("Cancelar") { if (!running) onClose() },
        // A confirmação ("Anular envelope"...) fixa embaixo; a destrutiva em vermelho.
        bottomBar = {
            BottomAction(config.confirmLabel, loading = running, destructive = config.destructive, testTag = "platform.confirmar") {
                if (config.required && reason.isEmpty()) {
                    error = "Descreva o motivo."
                    return@BottomAction
                }
                if (reason.length > config.maxLength) {
                    error = "Use até ${config.maxLength} caracteres."
                    return@BottomAction
                }
                running = true
                onRunningChange(true)
                scope.launch {
                    val ok = onConfirm(reason)
                    running = false
                    onRunningChange(false)
                    if (ok) onClose()
                }
            }
        },
    ) {
        OrvyaForm(enabled = !running) {
            if (config.message != null) {
                FormSection { FormNote(config.message, style = Orvya.type.subheadline) }
            }
            if (config.presets.isNotEmpty()) {
                FormSection("Motivo") {
                    (config.presets + OTHER_REASON).forEach { option ->
                        val selected = choice == option
                        FormRow(
                            Modifier.semantics { if (selected) contentDescription = "Selecionado" },
                            onClick = {
                                if (!running) {
                                    choice = option
                                    error = null
                                }
                            },
                        ) {
                            Text(
                                if (option == OTHER_REASON) "Outro motivo" else option,
                                style = Orvya.type.body,
                                color = c.ink,
                                modifier = Modifier.weight(1f),
                            )
                            if (selected) Icon(sfIcon("checkmark"), contentDescription = null, tint = c.brandPrimary, modifier = Modifier.size(20.dp))
                        }
                    }
                }
            }
            if (config.presets.isEmpty() || choice == OTHER_REASON) {
                FormSection(footer = "${other.length}/${config.maxLength}") {
                    FormMultilineField(
                        "Descreva o motivo",
                        other,
                        {
                            other = it
                            error = null
                        },
                        modifier = Modifier.testTag("platform.reason"),
                        enabled = !running,
                    )
                }
            }
            if (error != null) {
                FormSection { FieldErrorText(error, Modifier.padding(horizontal = OrvyaLayout.margin)) }
            }
        }
    }
}

/** Selo de situação com o tom pelo código. */
internal object PlatformTone {
    fun envelope(status: String): StatusTone = when (status) {
        "sent", "delivered" -> StatusTone.INFO
        "correct", "expired" -> StatusTone.WARNING
        "completed" -> StatusTone.SUCCESS
        "declined" -> StatusTone.DANGER
        else -> StatusTone.NEUTRAL
    }
}

/** URL absoluta do Orvya web para as telas que ficam no navegador (ex.: Conectar com ODSign). */
internal object PlatformWeb {
    fun url(client: ApiClient, path: String): String = client.configuration.baseUrl.trimEnd('/') + path
}

/**
 * Botão do topo em cápsula azul com o texto branco (o "Novo" das Assinaturas: no iPhone, o `.borderedProminent` em
 * cápsula). Desabilitado: cinza.
 */
@Composable
internal fun TopBarCapsuleButton(title: String, contentDescription: String, modifier: Modifier = Modifier, enabled: Boolean = true, onClick: () -> Unit) {
    val c = Orvya.colors
    Box(
        modifier.heightIn(min = 44.dp).padding(horizontal = 8.dp)
            .semantics { this.contentDescription = contentDescription }
            .pressDim(enabled, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Box(
            Modifier.clip(CircleShape).background(if (enabled) c.buttonPrimary else c.disabled).padding(horizontal = 16.dp, vertical = 7.dp),
        ) {
            Text(title, style = Orvya.type.subheadline.w(FontWeight.SemiBold), color = if (enabled) Color.White else c.disabledText, maxLines = 1)
        }
    }
}

/** Linha de rótulo com ícone pequeno (e-mail, celular e autenticação dos destinatários). */
@Composable
internal fun IconLine(icon: String, text: String, modifier: Modifier = Modifier, style: TextStyle = Orvya.type.subheadline, color: Color = Orvya.colors.ink) {
    Row(modifier, verticalAlignment = Alignment.CenterVertically) {
        Icon(sfIcon(icon), contentDescription = null, tint = Orvya.colors.icon, modifier = Modifier.size(16.dp))
        Spacer(Modifier.width(6.dp))
        Text(text, style = style, color = color)
    }
}

/** Espaço da margem do app para conteúdo solto dentro de seções. */
internal val MarginModifier: Modifier = Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 8.dp)
