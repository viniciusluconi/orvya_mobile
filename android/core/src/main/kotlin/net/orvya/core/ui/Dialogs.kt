package net.orvya.core.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MenuDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.w

// MARK: - Menus suspensos (o `Menu { ... }` do iOS)

/** Item de menu suspenso: ícone e título; o destrutivo fica em vermelho. `dividerBefore` separa grupos. */
data class MenuItem(
    val title: String,
    val icon: String? = null,
    val destructive: Boolean = false,
    val enabled: Boolean = true,
    val checked: Boolean = false,
    val dividerBefore: Boolean = false,
    val subtitle: String? = null,
    val testTag: String? = null,
    val onClick: () -> Unit,
)

/** Menu suspenso com os itens (ancorado no componente pai, como o `Menu` do iOS). */
@Composable
fun OrvyaDropdown(expanded: Boolean, onDismiss: () -> Unit, items: List<MenuItem>, modifier: Modifier = Modifier) {
    val c = Orvya.colors
    DropdownMenu(
        expanded = expanded,
        onDismissRequest = onDismiss,
        modifier = modifier.background(c.card).widthIn(min = 220.dp),
        shape = RoundedCornerShape(14.dp),
        containerColor = c.card,
    ) {
        items.forEachIndexed { index, item ->
            if (item.dividerBefore && index > 0) HorizontalDivider(thickness = 6.dp, color = c.soft)
            val color = when {
                !item.enabled -> c.graphite
                item.destructive -> c.statusDanger
                else -> c.ink
            }
            DropdownMenuItem(
                text = {
                    Column {
                        Text(item.title, style = Orvya.type.body, color = color)
                        if (item.subtitle != null) Text(item.subtitle, style = Orvya.type.footnote, color = c.graphite)
                    }
                },
                onClick = {
                    onDismiss()
                    item.onClick()
                },
                enabled = item.enabled,
                leadingIcon = if (item.checked) {
                    { Icon(sfIcon("checkmark"), contentDescription = "Selecionado", tint = c.ink, modifier = Modifier.size(18.dp)) }
                } else null,
                trailingIcon = item.icon?.let { name -> { Icon(sfIcon(name), contentDescription = null, tint = color, modifier = Modifier.size(20.dp)) } },
                colors = MenuDefaults.itemColors(textColor = color),
                modifier = if (item.testTag != null) Modifier.testId(item.testTag) else Modifier,
            )
        }
    }
}

/** Botão que abre um menu suspenso (o `Menu { } label: { }` do iOS). */
@Composable
fun MenuButton(items: List<MenuItem>, modifier: Modifier = Modifier, label: @Composable (open: () -> Unit) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Box(modifier) {
        label { open = true }
        OrvyaDropdown(open, { open = false }, items)
    }
}

/** Botão de ícone que abre um menu suspenso (o "…" e os filtros dentro das páginas). */
@Composable
fun MenuIconButton(icon: String, contentDescription: String, items: List<MenuItem>, modifier: Modifier = Modifier, tint: androidx.compose.ui.graphics.Color = Orvya.colors.brandPrimary) {
    MenuButton(items, modifier) { open -> ActionIconButton(icon, contentDescription, tint = tint, onClick = open) }
}

// MARK: - Diálogos (o `confirmationDialog` e o `alert` do iOS)

enum class DialogRole { DEFAULT, DESTRUCTIVE, CANCEL }

data class DialogButton(val title: String, val role: DialogRole = DialogRole.DEFAULT, val testTag: String? = null, val onClick: () -> Unit = {})

/**
 * Diálogo de confirmação (o `confirmationDialog`/`alert` do iOS, no diálogo do Android): título, mensagem e os botões
 * empilhados, o destrutivo em vermelho e o "Cancelar" por último.
 */
@Composable
fun OrvyaDialog(
    visible: Boolean,
    onDismiss: () -> Unit,
    title: String?,
    message: String? = null,
    buttons: List<DialogButton>,
    content: (@Composable () -> Unit)? = null,
) {
    if (!visible) return
    val c = Orvya.colors
    Dialog(onDismissRequest = onDismiss, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        Column(
            Modifier.padding(horizontal = 40.dp).widthIn(max = 340.dp).fillMaxWidth().clip(RoundedCornerShape(16.dp)).background(c.card),
        ) {
            Column(Modifier.fillMaxWidth().padding(start = 20.dp, end = 20.dp, top = 20.dp, bottom = 16.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                if (title != null) Text(title, style = Orvya.type.headline, color = c.ink, textAlign = TextAlign.Center)
                if (!message.isNullOrEmpty()) {
                    Spacer(Modifier.size(6.dp))
                    Text(message, style = Orvya.type.footnote, color = c.graphite, textAlign = TextAlign.Center)
                }
                if (content != null) {
                    Spacer(Modifier.size(12.dp))
                    content()
                }
            }
            val ordered = buttons.filter { it.role != DialogRole.CANCEL } + buttons.filter { it.role == DialogRole.CANCEL }
            ordered.forEach { b ->
                Box(Modifier.fillMaxWidth().heightIn(min = 1.dp).background(c.line.copy(alpha = 0.6f)).padding(top = 0.5.dp))
                Box(
                    Modifier.fillMaxWidth().heightIn(min = 48.dp)
                        .then(if (b.testTag != null) Modifier.testId(b.testTag) else Modifier)
                        .rowPress {
                            onDismiss()
                            b.onClick()
                        },
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        b.title,
                        style = Orvya.type.body.w(if (b.role == DialogRole.CANCEL) FontWeight.SemiBold else FontWeight.Normal),
                        color = if (b.role == DialogRole.DESTRUCTIVE) c.statusDanger else c.brandPrimary,
                    )
                }
            }
        }
    }
}

/** Confirmação destrutiva padrão ("Excluir…"), o `.confirmDelete` do iOS. */
@Composable
fun ConfirmDeleteDialog(
    visible: Boolean,
    onDismiss: () -> Unit,
    title: String,
    message: String? = null,
    confirmTitle: String = "Excluir",
    onConfirm: () -> Unit,
) {
    OrvyaDialog(
        visible, onDismiss, title, message,
        listOf(
            DialogButton(confirmTitle, DialogRole.DESTRUCTIVE, "confirm.delete", onConfirm),
            DialogButton("Cancelar", DialogRole.CANCEL),
        ),
    )
}

/** Aviso simples com "OK". */
@Composable
fun AlertMessageDialog(visible: Boolean, onDismiss: () -> Unit, title: String, message: String? = null) {
    OrvyaDialog(visible, onDismiss, title, message, listOf(DialogButton("OK", DialogRole.CANCEL)))
}

/** Pedido de texto num diálogo (o `.alert` com `TextField` do iOS). */
@Composable
fun PromptDialog(
    visible: Boolean,
    onDismiss: () -> Unit,
    title: String,
    message: String? = null,
    placeholder: String = "",
    initial: String = "",
    confirmTitle: String = "Continuar",
    destructive: Boolean = false,
    secure: Boolean = false,
    onConfirm: (String) -> Unit,
) {
    if (!visible) return
    var text by remember { mutableStateOf(initial) }
    OrvyaDialog(
        true, onDismiss, title, message,
        listOf(
            DialogButton(confirmTitle, if (destructive) DialogRole.DESTRUCTIVE else DialogRole.DEFAULT) { onConfirm(text) },
            DialogButton("Cancelar", DialogRole.CANCEL),
        ),
    ) {
        Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(8.dp)).background(Orvya.colors.soft).padding(horizontal = 12.dp, vertical = 10.dp)) {
            OrvyaTextInput(text, { text = it }, placeholder, Modifier.fillMaxWidth(), secure = secure, style = Orvya.type.subheadline)
        }
    }
}

@Composable
internal fun MenuSpacer() = Spacer(Modifier.width(8.dp))
