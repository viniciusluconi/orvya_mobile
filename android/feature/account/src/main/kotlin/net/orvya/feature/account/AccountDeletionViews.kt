package net.orvya.feature.account

import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.state.rememberActionRunner
import net.orvya.core.state.rememberLoader
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.w
import net.orvya.core.ui.DialogButton
import net.orvya.core.ui.DialogRole
import net.orvya.core.ui.FormMultilineField
import net.orvya.core.ui.FormRow
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.FormTextField
import net.orvya.core.ui.LoaderView
import net.orvya.core.ui.OrvyaDialog
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.sfIcon
import net.orvya.feature.account.data.AccountDeletionPreview
import net.orvya.feature.account.data.AccountDeletionResult
import net.orvya.feature.account.data.AccountDeletionService
import net.orvya.kit.nilIfBlank

/** Excluir minha conta (Meu perfil e Perfil do portal). Explica o que acontece antes de pedir a senha. */
@Composable
internal fun AccountDeletionScreen() {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val scope = rememberCoroutineScope()
    val loader = rememberLoader(Unit) { AccountDeletionService(session.client).preview() }
    var password by remember { mutableStateOf("") }
    var confirmEmail by remember { mutableStateOf("") }
    var reason by remember { mutableStateOf("") }
    var confirming by remember { mutableStateOf(false) }
    var requested by remember { mutableStateOf(false) }
    val runner = rememberActionRunner()
    val p = loader.value

    fun submit(p: AccountDeletionPreview) {
        scope.launch {
            var result: AccountDeletionResult? = null
            val ok = runner.run {
                result = AccountDeletionService(session.client).execute(
                    password = if (p.requiresPassword) password else null,
                    confirmEmail = if (p.requiresPassword) null else confirmEmail,
                    reason = reason.nilIfBlank,
                )
            }
            val r = result
            if (!ok || r == null) return@launch
            if (r.status == "DELETED") {
                toasts.success("Sua conta foi excluída.")
                session.didDeleteAccount()
            } else {
                requested = true
            }
        }
    }

    OrvyaScreen(
        title = "Excluir minha conta",
        // O pedido fica fixo embaixo, em vermelho, como nas demais folhas; o diálogo confirma antes de excluir.
        bottomBar = if (p != null && !requested && !p.isBlocked) ({
            BottomAction(
                if (p.isImmediate) "Excluir minha conta" else "Pedir a exclusão da conta",
                destructive = true,
                enabled = !(if (p.requiresPassword) password.isEmpty() else confirmEmail.isEmpty()),
                loading = runner.isRunning,
                testTag = "accountDeletion.submit",
            ) { confirming = true }
        }) else null,
    ) {
        LoaderView(loader, refreshable = false) { preview ->
            OrvyaForm {
                if (requested) {
                    FormSection {
                        FormRow {
                            Icon(sfIcon("checkmark.circle.fill"), contentDescription = null, tint = Orvya.colors.statusSuccess, modifier = Modifier.size(22.dp))
                            Spacer(Modifier.width(12.dp))
                            Text("Pedido enviado", style = Orvya.type.body, color = Orvya.colors.statusSuccess)
                        }
                        FormText(
                            "Enviamos a confirmação para ${session.me?.user?.email ?: "o seu e-mail"}. A equipe de suporte vai combinar com você o destino dos dados do escritório e concluir a exclusão em até 15 dias.",
                        )
                    }
                } else {
                    when {
                        preview.isImmediate -> FormSection {
                            FormText("A sua conta e os seus vínculos com escritórios serão excluídos e você sairá de todos os aparelhos. Os registros que pertencem aos escritórios (processos, atividades e documentos) continuam com eles; as suas responsabilidades passam a um administrador.")
                            FormText("Esta ação não pode ser desfeita.", style = Orvya.type.body.w(FontWeight.SemiBold))
                        }
                        !preview.isBlocked -> FormSection {
                            FormText("Você é titular de ${preview.ownedOffices.joinToString(", ") { it.name }}. Como o escritório tem dados de clientes e uma assinatura, a exclusão é concluída pela equipe de suporte, que vai combinar com você a exportação, a transferência da titularidade ou o encerramento do escritório, em até 15 dias.")
                        }
                        else -> FormSection("Antes de excluir") {
                            preview.reasons.forEach { r ->
                                FormRow {
                                    Icon(sfIcon("exclamationmark.triangle"), contentDescription = null, tint = Orvya.colors.statusWarning, modifier = Modifier.size(20.dp))
                                    Spacer(Modifier.width(12.dp))
                                    Text(r.message, style = Orvya.type.body, color = Orvya.colors.statusWarning, modifier = Modifier.weight(1f))
                                }
                            }
                        }
                    }
                    if (!preview.isBlocked) {
                        FormSection("Confirmação") {
                            if (preview.requiresPassword) {
                                FormTextField(
                                    "Sua senha", password, { password = it },
                                    Modifier.testTag("accountDeletion.password"),
                                    secure = true,
                                    error = runner.message("password"),
                                )
                            } else {
                                FormTextField(
                                    "Digite o e-mail da conta", confirmEmail, { confirmEmail = it },
                                    keyboardType = KeyboardType.Email,
                                    capitalization = KeyboardCapitalization.None,
                                    error = runner.message("confirmEmail"),
                                )
                            }
                            FormMultilineField("Motivo (opcional)", reason, { reason = it }, minLines = 2)
                        }
                        runner.generalMessage?.let { message ->
                            FormSection { FormText(message, color = Orvya.colors.statusDanger) }
                        }
                    }
                }
            }
        }
    }
    if (p != null) {
        OrvyaDialog(
            visible = confirming,
            onDismiss = { confirming = false },
            title = if (p.isImmediate) "Excluir a conta definitivamente?" else "Enviar o pedido de exclusão?",
            buttons = listOf(
                DialogButton(if (p.isImmediate) "Excluir" else "Enviar pedido", DialogRole.DESTRUCTIVE) { submit(p) },
                DialogButton("Cancelar", DialogRole.CANCEL),
            ),
        )
    }
}
