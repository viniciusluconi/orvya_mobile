package net.orvya.feature.account

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import androidx.fragment.app.FragmentActivity
import androidx.lifecycle.compose.LifecycleResumeEffect
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import net.orvya.core.files.openUrl
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.LocalNavigator
import net.orvya.core.nav.LocalRouter
import net.orvya.core.nav.NavIcon
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.nav.TopBarTextButton
import net.orvya.core.nav.rememberDismiss
import net.orvya.core.session.AppLock
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.state.rememberActionRunner
import net.orvya.core.state.rememberLoader
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.ui.FormButton
import net.orvya.core.ui.FormNavRow
import net.orvya.core.ui.FormRow
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.FormTextField
import net.orvya.core.ui.FormToggle
import net.orvya.core.ui.LabeledRow
import net.orvya.core.ui.ListRow
import net.orvya.core.ui.LoaderView
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.OrvyaDialog
import net.orvya.core.ui.DialogButton
import net.orvya.core.ui.DialogRole
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.ProgressSpinner
import net.orvya.core.ui.PromptDialog
import net.orvya.core.ui.RefreshBox
import net.orvya.core.ui.RowDivider
import net.orvya.core.ui.StatusBadge
import net.orvya.core.ui.TextLinkButton
import net.orvya.core.ui.accountLine
import net.orvya.core.ui.sfIcon
import net.orvya.feature.account.data.AccountProfileService
import net.orvya.feature.account.data.AccountPublicSettings
import net.orvya.feature.account.data.NotificationPreferences
import net.orvya.feature.account.data.ProfileRules
import net.orvya.feature.account.data.TimeZoneOptions
import net.orvya.feature.account.data.WhatsAppConsent
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.OfficeAction
import net.orvya.kit.SaoPaulo
import net.orvya.kit.SessionInfo
import net.orvya.kit.can
import net.orvya.kit.nilIfBlank
import net.orvya.kit.userMessage

/**
 * Conta, aberta pela pessoa no topo da aba Menu: o cartão da pessoa (com a troca de escritório), as preferências do perfil
 * (abas de `/app/profile/:tab`), as configurações do escritório, sair e excluir a conta.
 */
@Composable
internal fun ProfileScreen() {
    val session = LocalSession.current
    val navigator = LocalNavigator.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val me = session.me
    val member = me?.membership
    OrvyaScreen(title = "Conta") {
        RefreshBox(onRefresh = { session.refresh() }) {
            OrvyaForm(Modifier.testTag("account.lista")) {
                FormSection {
                    FormRow(Modifier.semantics(mergeDescendants = true) {}) {
                        AccountAvatarImage(me?.user?.name ?: "", me?.user?.hasPhoto == true, 48.dp)
                        Spacer(Modifier.width(14.dp))
                        Column(Modifier.weight(1f)) {
                            Text(me?.user?.displayName ?: "", style = Orvya.type.headline, color = Orvya.colors.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            Text(accountLine(me?.user?.email, me?.tenant?.name), style = Orvya.type.subheadline, color = Orvya.colors.graphite, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        }
                    }
                    if ((me?.memberships?.size ?: 0) > 1) {
                        FormRow(Modifier.testTag("more.switchTenant"), onClick = { navigator.push { SwitchTenantScreen() } }) {
                            Icon(sfIcon("arrow.left.arrow.right"), contentDescription = null, tint = Orvya.colors.brandPrimary, modifier = Modifier.size(22.dp))
                            Spacer(Modifier.width(16.dp))
                            Text("Trocar de escritório", style = Orvya.type.body, color = Orvya.colors.brandPrimary, modifier = Modifier.weight(1f))
                            Icon(sfIcon("chevron.right"), contentDescription = null, tint = Orvya.colors.graphite.copy(alpha = 0.6f), modifier = Modifier.size(18.dp))
                        }
                    }
                }
                FormSection("Conta") {
                    FormNavRow("Perfil", Modifier.testTag("profile.identification"), icon = "person") { navigator.push { ProfileIdentificationView() } }
                    FormNavRow("Notificações", Modifier.testTag("profile.notifications"), icon = "bell") { navigator.push { ProfileNotificationsView() } }
                    FormNavRow(
                        "Fuso horário",
                        Modifier.testTag("profile.timezone"),
                        value = TimeZoneOptions.shortLabel(me?.preferences?.timezone),
                        icon = "globe.americas",
                    ) { navigator.push { ProfileTimeZoneView() } }
                    FormNavRow("Segurança", Modifier.testTag("profile.security"), icon = "lock") { navigator.push { ProfileSecurityView() } }
                    FormNavRow("Privacidade", Modifier.testTag("profile.privacy"), icon = "hand.raised") { navigator.push { ProfilePrivacyView() } }
                }
                if (member?.can(OfficeAction.ADMIN_ACCESS) == true) {
                    FormSection("Escritório") {
                        FormNavRow("Configurações do escritório", Modifier.testTag("account.admin"), icon = "gearshape") { navigator.push { AdminHomeScreen() } }
                    }
                }
                FormSection {
                    FormButton("Sair", Modifier.testTag("more.logout"), destructive = true, icon = "rectangle.portrait.and.arrow.right") {
                        scope.launch { session.logout() }
                    }
                    DestructiveNavRow("Excluir minha conta", "person.crop.circle.badge.xmark", Modifier.testTag("profile.deleteAccount")) {
                        navigator.push { AccountDeletionScreen() }
                    }
                }
                Text(
                    appVersionText(context),
                    style = Orvya.type.footnote,
                    color = Orvya.colors.graphite,
                    textAlign = TextAlign.Center,
                    modifier = Modifier.fillMaxWidth().padding(top = 20.dp, start = OrvyaLayout.margin, end = OrvyaLayout.margin),
                )
            }
        }
    }
}

/** Linha destrutiva que abre outra tela: ícone e texto em vermelho e a seta. */
@Composable
internal fun DestructiveNavRow(title: String, icon: String, modifier: Modifier = Modifier, onClick: () -> Unit) {
    FormRow(modifier, onClick = onClick) {
        Icon(sfIcon(icon), contentDescription = null, tint = Orvya.colors.statusDanger, modifier = Modifier.size(22.dp))
        Spacer(Modifier.width(16.dp))
        Text(title, style = Orvya.type.body, color = Orvya.colors.statusDanger, modifier = Modifier.weight(1f))
        Icon(sfIcon("chevron.right"), contentDescription = null, tint = Orvya.colors.graphite.copy(alpha = 0.6f), modifier = Modifier.size(18.dp))
    }
}

// MARK: - Identificação

@Composable
internal fun ProfileIdentificationView() {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val me = session.me
    val service = remember(session.client) { AccountProfileService(session.client) }
    var name by remember { mutableStateOf(me?.user?.name ?: "") }
    var nickname by remember { mutableStateOf(me?.user?.nickname ?: "") }
    var errors by remember { mutableStateOf<Map<String, String>>(emptyMap()) }
    val runner = rememberActionRunner()
    val photoRunner = rememberActionRunner()
    var confirmRemovePhoto by remember { mutableStateOf(false) }
    var showPhone by remember { mutableStateOf(false) }
    var showPassword by remember { mutableStateOf(false) }
    var passwordDirty by remember { mutableStateOf(false) }
    val dirty = name != (me?.user?.name ?: "") || nickname != (me?.user?.nickname ?: "")

    fun reset() {
        name = session.me?.user?.name ?: ""
        nickname = session.me?.user?.nickname ?: ""
        errors = emptyMap()
    }

    val picker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
        if (uri == null) return@rememberLauncherForActivityResult
        scope.launch {
            val data = jpegFromUri(context, uri, 5 * 1024 * 1024)
            if (data == null) {
                toasts.error("Escolha uma imagem de até 5 MB.")
                return@launch
            }
            val ok = photoRunner.perform(toasts, "Foto atualizada.") { service.uploadPhoto(data, "foto.jpg", "image/jpeg") }
            if (ok) {
                AccountImages.photoChanged()
                session.refresh()
            }
        }
    }

    OrvyaScreen(
        title = "Identificação",
        // Tela empilhada (não é folha): "Descartar" desfaz as edições do nome e do apelido.
        leading = if (dirty) ({ TopBarTextButton("Descartar", Modifier.semantics { contentDescription = "Descartar as alterações do nome e do apelido" }) { reset() } }) else null,
        bottomBar = {
            BottomAction("Salvar", enabled = dirty, loading = runner.isRunning, testTag = "account.salvar") {
                scope.launch {
                    errors = ProfileRules.profileErrors(name, nickname)
                    if (errors.isNotEmpty()) return@launch
                    val ok = runner.perform(toasts, "Perfil atualizado.") { service.updateProfile(name, nickname) }
                    if (ok) {
                        session.refresh()
                        reset()
                    } else {
                        errors = runner.error?.fieldMessages ?: emptyMap()
                    }
                }
            }
        },
    ) {
        OrvyaForm {
            FormSection {
                Column(
                    Modifier.fillMaxWidth().padding(vertical = 12.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    Box(contentAlignment = Alignment.Center) {
                        AccountAvatarImage(me?.user?.name ?: "", me?.user?.hasPhoto == true, 96.dp)
                        if (photoRunner.isRunning) ProgressSpinner(size = 36.dp)
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
                        TextLinkButton(
                            if (me?.user?.hasPhoto == true) "Alterar foto" else "Enviar foto",
                            Modifier.testTag("profile.photo"),
                            enabled = !photoRunner.isRunning,
                        ) { picker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) }
                        if (me?.user?.hasPhoto == true) {
                            TextLinkButton("Remover foto", enabled = !photoRunner.isRunning, color = Orvya.colors.statusDanger) { confirmRemovePhoto = true }
                        }
                    }
                    Text("JPG, PNG ou WEBP de até 5 MB.", style = Orvya.type.caption, color = Orvya.colors.graphite)
                }
                RowDivider()
            }
            FormSection("Dados pessoais", footer = "O apelido aparece no lugar do nome nas saudações.") {
                FormTextField("Nome", name, { name = it }, Modifier.testTag("profile.name"), capitalization = KeyboardCapitalization.Words, error = errors["name"])
                FormTextField("Apelido", nickname, { nickname = it }, Modifier.testTag("profile.nickname"), error = errors["nickname"])
            }
            FormSection("Acesso", footer = "Para alterar o e-mail, procure o suporte.") {
                LabeledRow("E-mail", me?.user?.email ?: "")
                val phone = me?.user?.phone.nilIfBlank
                if (me?.impersonation == null) {
                    LabeledRow(
                        "Celular",
                        phone?.let { BR.phone(it) } ?: "Informar",
                        Modifier.testTag("profile.phone").semantics { contentDescription = if (phone == null) "Informar celular" else "Alterar celular" },
                        onClick = { showPhone = true },
                    )
                } else {
                    LabeledRow("Celular", phone?.let { BR.phone(it) } ?: "—")
                }
                FormButton("Alterar senha", Modifier.testTag("profile.password")) { showPassword = true }
            }
        }
    }
    OrvyaDialog(
        visible = confirmRemovePhoto,
        onDismiss = { confirmRemovePhoto = false },
        title = "Remover foto",
        message = "Deseja remover a foto do perfil?",
        buttons = listOf(
            DialogButton("Remover", DialogRole.DESTRUCTIVE) {
                scope.launch {
                    val ok = photoRunner.perform(toasts, "Foto removida.") { service.removePhoto() }
                    if (ok) {
                        AccountImages.photoChanged()
                        session.refresh()
                    }
                }
            },
            DialogButton("Cancelar", DialogRole.CANCEL),
        ),
    )
    OrvyaSheet(visible = showPhone, onDismiss = { showPhone = false }) { ProfilePhoneSheet() }
    OrvyaSheet(visible = showPassword, onDismiss = { showPassword = false }, dismissEnabled = !passwordDirty) {
        ProfilePasswordSheet(onDirtyChange = { passwordDirty = it }) { showPassword = false; passwordDirty = false }
    }
}

/** Informar ou trocar o celular (`PUT /auth/phone`), sem código. */
@Composable
internal fun ProfilePhoneSheet() {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val current = session.me?.user?.phone.nilIfBlank
    var phone by remember { mutableStateOf(current?.let { BR.phone(it) } ?: "") }
    var error by remember { mutableStateOf<String?>(null) }
    val runner = rememberActionRunner()
    OrvyaScreen(
        title = if (current == null) "Informar celular" else "Alterar celular",
        bottomBar = {
            BottomAction("Salvar", loading = runner.isRunning, testTag = "account.salvar") {
                val result = ProfileRules.validateMobile(phone)
                val digits = result.getOrNull()
                if (digits == null) {
                    error = result.exceptionOrNull()?.message
                    return@BottomAction
                }
                error = null
                scope.launch {
                    val ok = runner.run { session.auth.updatePhone(digits) }
                    if (ok) {
                        session.refresh()
                        toasts.success("Celular salvo.")
                        dismiss()
                    } else {
                        error = runner.message("phone") ?: runner.error?.userMessage
                    }
                }
            }
        },
    ) {
        OrvyaForm {
            if (current != null) {
                FormSection { LabeledRow("Celular atual", BR.phone(current)) }
            }
            FormSection(if (current == null) "Celular" else "Novo celular", footer = "Com DDD.") {
                FormTextField("(45) 99999-9999", phone, { phone = it }, Modifier.testTag("profile.phoneField"), keyboardType = KeyboardType.Phone, error = error)
            }
        }
    }
}

/** Alterar a senha atual (`PUT /auth/password`): as demais sessões são encerradas e o link da agenda muda. */
@Composable
internal fun ProfilePasswordSheet(onDirtyChange: (Boolean) -> Unit = {}, onClose: () -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val scope = rememberCoroutineScope()
    var current by remember { mutableStateOf("") }
    var new by remember { mutableStateOf("") }
    var confirm by remember { mutableStateOf("") }
    var errors by remember { mutableStateOf<Map<String, String>>(emptyMap()) }
    val runner = rememberActionRunner()
    LaunchedEffect(current.isEmpty() && new.isEmpty()) { onDirtyChange(current.isNotEmpty() || new.isNotEmpty()) }
    OrvyaScreen(
        title = "Alterar senha",
        navigationIcon = NavIcon.Close("Cancelar") { onClose() },
        bottomBar = {
            BottomAction("Alterar senha", loading = runner.isRunning, testTag = "account.salvar") {
                errors = ProfileRules.passwordErrors(current, new, confirm)
                if (errors.isNotEmpty()) return@BottomAction
                scope.launch {
                    val ok = runner.run { session.auth.changePassword(current, new, confirm) }
                    if (ok) {
                        toasts.success("Senha alterada. As outras sessões foram encerradas e o link da agenda mudou: atualize a assinatura nos seus calendários.")
                        onClose()
                    } else {
                        errors = runner.error?.fieldMessages ?: emptyMap()
                        val e = runner.error
                        if (errors.isEmpty() && e != null) toasts.error(e.userMessage)
                    }
                }
            }
        },
    ) {
        OrvyaForm {
            FormSection {
                FormTextField("Senha atual", current, { current = it }, Modifier.testTag("profile.currentPassword"), secure = true, error = errors["currentPassword"])
            }
            FormSection(footer = "Mínimo de 6 caracteres. Ao alterar a senha, as demais sessões são encerradas.") {
                FormTextField("Nova senha", new, { new = it }, Modifier.testTag("profile.newPassword"), secure = true, error = errors["newPassword"])
                FormTextField("Confirmação da nova senha", confirm, { confirm = it }, Modifier.testTag("profile.confirmPassword"), secure = true, error = errors["confirm"])
            }
        }
    }
}

// MARK: - Notificações

@Composable
internal fun ProfileNotificationsView() {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val scope = rememberCoroutineScope()
    val service = remember(session.client) { AccountProfileService(session.client) }
    var original by remember { mutableStateOf(NotificationPreferences(null)) }
    var draft by remember { mutableStateOf(NotificationPreferences(null)) }
    val runner = rememberActionRunner()
    val loader = rememberLoader(Unit) {
        service.preferences().also { p ->
            original = NotificationPreferences(p.notificationPrefs)
            draft = original.copy()
        }
    }
    val changed = draft != original
    OrvyaScreen(
        title = "Notificações",
        // Tela empilhada (não é folha): "Descartar" desfaz as escolhas.
        leading = if (changed) ({ TopBarTextButton("Descartar", Modifier.semantics { contentDescription = "Descartar as alterações das preferências" }) { draft = original.copy() } }) else null,
        // "Salvar" fixo embaixo, só com as preferências carregadas.
        bottomBar = if (loader.value != null) ({
            BottomAction("Salvar", enabled = changed, loading = runner.isRunning, testTag = "account.salvar") {
                scope.launch {
                    val ok = runner.perform(toasts, "Preferências de notificação salvas.") {
                        val saved = service.updatePreferences(notificationPrefs = draft.json)
                        loader.set(saved)
                        original = NotificationPreferences(saved.notificationPrefs)
                        draft = original.copy()
                    }
                    if (ok) session.refresh()
                }
            }
        }) else null,
    ) {
        LoaderView(loader, refreshable = false) {
            OrvyaForm {
                FormSection("Celular", footer = "A coluna Celular envia o aviso como notificação neste aparelho. Ele só sai quando o aviso também vai para a área de notificações.") {
                    PushPermissionRow()
                }
                NotificationPreferences.rows(odsign = session.me?.flag("odsign") == true).forEach { row ->
                    val footer = if (row.id == "movements") "Além dos meus processos, incluir os marcados acima. ${row.hint ?: ""}" else row.hint
                    FormSection(row.label, footer = footer) {
                        val value = draft.value(row)
                        row.options.forEach { option ->
                            RadioRow(option.label, value == option.value) { draft = draft.copy().also { it.set(option.value, row) } }
                        }
                        if (row.id == "movements") {
                            FormToggle("Processos que sou envolvido", draft.movementsInvolved, { v -> draft = draft.copy().also { it.setMovementsScope(involved = v) } })
                            FormToggle("Todos os processos públicos do escritório", draft.movementsAllPublic, { v -> draft = draft.copy().also { it.setMovementsScope(allPublic = v) } })
                        }
                        if (row.pushKeys != null) {
                            FormToggle(
                                "Receber no celular",
                                draft.pushOn(row),
                                { v -> draft = draft.copy().also { it.setPush(v, row) } },
                                Modifier.testTag("profile.push.${row.id}").semantics { contentDescription = "${row.label}: receber no celular" },
                                icon = "iphone",
                                enabled = !draft.pushDisabled(row),
                            )
                        }
                    }
                }
                ProfileWhatsAppSection()
            }
        }
    }
}

/** Permissão de notificações do aparelho (o Android 13+ pede a permissão; antes, só os Ajustes desligam). */
@Composable
private fun PushPermissionRow() {
    val context = LocalContext.current
    val toasts = LocalToasts.current
    val prefs = remember { context.getSharedPreferences("orvya.account", Context.MODE_PRIVATE) }
    var allowed by remember { mutableStateOf(notificationsAllowed(context)) }
    var asked by remember { mutableStateOf(prefs.getBoolean("pushAsked", false)) }
    LifecycleResumeEffect(Unit) {
        allowed = notificationsAllowed(context)
        onPauseOrDispose { }
    }
    val registerPush = net.orvya.core.session.LocalPushRegistration.current
    val launcher = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        prefs.edit().putBoolean("pushAsked", true).apply()
        asked = true
        allowed = notificationsAllowed(context)
        if (granted && allowed) {
            registerPush()
            toasts.success("Notificações permitidas neste aparelho.")
        }
    }
    val activity = context.findActivity()
    val canAsk = Build.VERSION.SDK_INT >= 33 &&
        (!asked || (activity != null && ActivityCompat.shouldShowRequestPermissionRationale(activity, Manifest.permission.POST_NOTIFICATIONS)))
    when {
        allowed -> FormRow {
            Icon(sfIcon("checkmark"), contentDescription = null, tint = Orvya.colors.statusSuccess, modifier = Modifier.size(20.dp))
            Spacer(Modifier.width(12.dp))
            Text("Notificações permitidas neste aparelho", style = Orvya.type.body, color = Orvya.colors.statusSuccess, modifier = Modifier.weight(1f))
        }
        canAsk -> FormButton("Permitir notificações neste aparelho", Modifier.testTag("profile.pushAuthorize"), icon = "bell.badge") {
            launcher.launch(Manifest.permission.POST_NOTIFICATIONS)
        }
        else -> {
            FormRow {
                Icon(sfIcon("bell.slash"), contentDescription = null, tint = Orvya.colors.icon, modifier = Modifier.size(20.dp))
                Spacer(Modifier.width(12.dp))
                Text("Notificações desligadas nos Ajustes do aparelho", style = Orvya.type.body, color = Orvya.colors.ink, modifier = Modifier.weight(1f))
            }
            FormButton("Abrir os Ajustes") {
                val intent = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                runCatching { context.startActivity(intent) }
            }
        }
    }
}

private fun notificationsAllowed(context: Context): Boolean =
    NotificationManagerCompat.from(context).areNotificationsEnabled() &&
        (Build.VERSION.SDK_INT < 33 || ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED)

internal fun Context.findActivity(): Activity? {
    var c: Context? = this
    while (c is ContextWrapper) {
        if (c is Activity) return c
        c = c.baseContext
    }
    return null
}

/** Avisos pelo WhatsApp do Orvya (só com `features.whatsappNotices` e o canal disponível). Cada chave grava na hora. */
@Composable
private fun ProfileWhatsAppSection() {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val scope = rememberCoroutineScope()
    var consent by remember { mutableStateOf<WhatsAppConsent?>(null) }
    val runner = rememberActionRunner()
    val enabled = session.me?.flag("whatsappNotices") == true
    LaunchedEffect(enabled) {
        if (!enabled) return@LaunchedEffect
        consent = try {
            AccountProfileService(session.client).whatsApp()
        } catch (e: CancellationException) {
            throw e
        } catch (_: Throwable) {
            null
        }
    }
    val c = consent
    if (!enabled || c == null || !c.available) return

    fun change(account: Boolean? = null, marketing: Boolean? = null) {
        val message = if (account != null) {
            if (account) "Pronto: os avisos da conta vão chegar no seu WhatsApp." else "Avisos da conta pelo WhatsApp desligados."
        } else {
            if (marketing == true) "Pronto: você vai receber novidades e dicas no WhatsApp." else "Novidades pelo WhatsApp desligadas."
        }
        scope.launch {
            runner.perform(toasts, message) { consent = AccountProfileService(session.client).updateWhatsApp(account, marketing) }
        }
    }

    FormSection(
        "WhatsApp do Orvya",
        footer = "Avisos pelo WhatsApp oficial do Orvya${c.phone?.let { " no seu celular $it" } ?: ""}. Para parar, desligue aqui ou responda PARAR na conversa.",
    ) {
        if (!c.hasPhone) {
            FormText("Informe o seu celular em Identificação para receber pelo WhatsApp.", style = Orvya.type.footnote, color = Orvya.colors.graphite)
        }
        FormToggle(
            c.accountText?.label ?: "Avisos da conta",
            c.account == true,
            { change(account = it) },
            subtitle = c.accountText?.text,
            enabled = c.hasPhone && !runner.isRunning,
        )
        FormToggle(
            c.marketingText?.label ?: "Novidades e ofertas",
            c.marketing == true,
            { change(marketing = it) },
            subtitle = c.marketingText?.text,
            enabled = c.hasPhone && !runner.isRunning,
        )
    }
}

// MARK: - Fuso horário

@Composable
internal fun ProfileTimeZoneView() {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val scope = rememberCoroutineScope()
    val current = session.me?.preferences?.timezone ?: "America/Sao_Paulo"
    var selected by remember { mutableStateOf(current) }
    val runner = rememberActionRunner()
    OrvyaScreen(
        title = "Fuso horário",
        bottomBar = {
            BottomAction("Salvar", enabled = selected.isNotEmpty() && selected != current, loading = runner.isRunning, testTag = "account.salvar") {
                scope.launch {
                    val ok = runner.perform(toasts, "Fuso horário atualizado.") { AccountProfileService(session.client).updatePreferences(timezone = selected) }
                    if (ok) session.refresh()
                }
            }
        },
    ) {
        OrvyaForm {
            FormSection(footer = "As datas e horas da agenda aparecem neste fuso.") {
                TimeZoneOptions.options(current).forEach { (value, label) ->
                    RadioRow(label, selected == value) { selected = value }
                }
            }
        }
    }
}

// MARK: - Segurança

@Composable
internal fun ProfileSecurityView() {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    var showPassword by remember { mutableStateOf(false) }
    var passwordDirty by remember { mutableStateOf(false) }
    var confirmOthers by remember { mutableStateOf(false) }
    var showGoogleUnlink by remember { mutableStateOf(false) }
    var showAppleUnlink by remember { mutableStateOf(false) }
    var settings by remember { mutableStateOf<AccountPublicSettings?>(null) }
    val loader = rememberLoader(Unit) { session.auth.sessions() }
    LaunchedEffect(Unit) {
        settings = try {
            AccountProfileService(session.client).publicSettings()
        } catch (e: CancellationException) {
            throw e
        } catch (_: Throwable) {
            null
        }
    }
    val tz = session.me?.timeZone ?: SaoPaulo

    fun revoke(ids: List<String>) {
        if (ids.isEmpty()) return
        scope.launch {
            val failed = mutableListOf<ApiError>()
            for (id in ids) {
                val ok = runner.run { session.auth.revokeSession(id) }
                val e = runner.error
                if (!ok && e != null) failed += e
            }
            when {
                failed.isEmpty() -> toasts.success(if (ids.size > 1) "As outras sessões foram encerradas." else "Sessão encerrada.")
                failed.size < ids.size -> toasts.info(
                    "${ids.size - failed.size} de ${ids.size} sessões encerradas; ${if (failed.size == 1) "1 continua ativa" else "${failed.size} continuam ativas"}.",
                )
                else -> toasts.error(failed[0].userMessage)
            }
            loader.load()
        }
    }

    fun unlink(password: String, apple: Boolean) {
        if (password.isEmpty()) {
            toasts.error("Informe sua senha atual.")
            return
        }
        scope.launch {
            val service = AccountProfileService(session.client)
            val ok = runner.run { if (apple) service.unlinkApple(password) else service.unlinkGoogle(password) }
            if (ok) {
                toasts.success(if (apple) "ID Apple desconectado." else "Conta Google desconectada.")
                session.refresh()
            } else {
                runner.error?.let { e -> toasts.error(e.fieldMessages["password"] ?: e.userMessage) }
            }
        }
    }

    OrvyaScreen(title = "Segurança") {
        RefreshBox(onRefresh = { loader.load() }) {
            OrvyaForm {
                FormSection("Acesso", footer = "Ao alterar a senha, as demais sessões são encerradas.") {
                    FormButton("Alterar senha", Modifier.testTag("profile.password")) { showPassword = true }
                    AppLockToggle()
                }
                // ID Apple: o vínculo é feito no iPhone (Iniciar sessão com a Apple); aqui só aparece o vínculo existente.
                val apple = session.me?.user?.apple
                if (session.me?.isPortal == false && session.me?.impersonation == null && apple != null) {
                    FormSection("ID Apple") {
                        LabeledRow("Conectado", apple.email ?: "ID Apple")
                        apple.linkedAt?.let { LabeledRow("Conectado em", BR.dateTime(it, tz)) }
                        FormButton("Desconectar", Modifier.testTag("profile.appleUnlink"), destructive = true) { showAppleUnlink = true }
                    }
                }
                val google = session.me?.user?.google
                if (google != null || settings?.googleLoginEnabled == true) {
                    FormSection("Conta Google") {
                        if (google != null) {
                            LabeledRow("Conectada", google.email ?: "Conta Google")
                            google.linkedAt?.let { LabeledRow("Conectada em", BR.dateTime(it, tz)) }
                            FormButton("Desconectar", Modifier.testTag("profile.googleUnlink"), destructive = true) { showGoogleUnlink = true }
                        } else {
                            // O vínculo com o Google usa o cookie da sessão no navegador: só pelo Orvya no navegador.
                            FormText(
                                "Para conectar a conta Google usada no \"Entrar com o Google\", acesse Meu perfil › Segurança no Orvya pelo navegador.",
                                style = Orvya.type.footnote,
                                color = Orvya.colors.graphite,
                            )
                            FormButton("Abrir no navegador", Modifier.testTag("profile.googleLink"), icon = "safari") {
                                openUrl(context, session.client.configuration.baseUrl.trimEnd('/') + "/app/profile/security")
                            }
                        }
                    }
                }
                FormSection("Sessões ativas") {
                    val error = loader.error
                    val sessions = loader.value
                    when {
                        sessions != null -> {
                            sessions.forEach { s -> SessionRow(s, tz, enabled = !runner.isRunning) { revoke(listOf(s.id)) } }
                            if (sessions.any { !it.current }) {
                                FormButton("Encerrar outras sessões", Modifier.testTag("profile.revokeOthers"), destructive = true, enabled = !runner.isRunning) {
                                    confirmOthers = true
                                }
                            }
                        }
                        // Erro em linha, dentro da seção (o estado de tela inteira ficava enorme no meio da lista).
                        error != null -> InlineRetryRow(error) { loader.load() }
                        else -> LoadingRow()
                    }
                }
            }
        }
    }
    OrvyaSheet(visible = showPassword, onDismiss = { showPassword = false }, dismissEnabled = !passwordDirty) {
        ProfilePasswordSheet(onDirtyChange = { passwordDirty = it }) { showPassword = false; passwordDirty = false }
    }
    val others = loader.value?.filter { !it.current } ?: emptyList()
    OrvyaDialog(
        visible = confirmOthers,
        onDismiss = { confirmOthers = false },
        title = "Encerrar outras sessões",
        message = if (others.size == 1) "Encerrar 1 sessão em outro aparelho?" else "Encerrar ${others.size} sessões em outros aparelhos?",
        buttons = listOf(
            DialogButton("Encerrar", DialogRole.DESTRUCTIVE) { revoke(others.map { it.id }) },
            DialogButton("Cancelar", DialogRole.CANCEL),
        ),
    )
    PromptDialog(
        visible = showGoogleUnlink,
        onDismiss = { showGoogleUnlink = false },
        title = "Desconectar conta Google",
        message = "Confirme sua senha. Depois, o login será só por e-mail e senha.",
        placeholder = "Senha atual",
        confirmTitle = "Desconectar",
        destructive = true,
        secure = true,
    ) { unlink(it, apple = false) }
    PromptDialog(
        visible = showAppleUnlink,
        onDismiss = { showAppleUnlink = false },
        title = "Desconectar ID Apple",
        message = "Confirme sua senha. O acesso do Orvya ao seu ID Apple será revogado.",
        placeholder = "Senha atual",
        confirmTitle = "Desconectar",
        destructive = true,
        secure = true,
    ) { unlink(it, apple = true) }
}

/** Bloqueio do app pela biometria ou pelo bloqueio de tela do aparelho (o Face ID do iPhone). */
@Composable
private fun AppLockToggle() {
    val context = LocalContext.current
    val toasts = LocalToasts.current
    val scope = rememberCoroutineScope()
    val available = remember { AppLock.isAvailable(context) }
    FormToggle(
        "Bloquear com ${AppLock.methodName}",
        AppLock.isEnabled,
        { on ->
            if (on) {
                val activity = context.findActivity() as? FragmentActivity
                scope.launch {
                    if (activity == null || !AppLock.enable(activity)) toasts.error("Não foi possível ativar o bloqueio neste aparelho.")
                }
            } else {
                AppLock.disable()
            }
        },
        Modifier.testTag("profile.appLock"),
        subtitle = "Pede a autenticação do aparelho ao abrir o app.",
        // Sem biometria nem bloqueio de tela, só não deixa ligar: quem já está com o bloqueio ligado ainda pode desligá-lo.
        enabled = available || AppLock.isEnabled,
    )
}

@Composable
private fun SessionRow(s: SessionInfo, tz: java.time.ZoneId, enabled: Boolean, onRevoke: () -> Unit) {
    val ua = s.userAgent ?: ""
    ListRow(actions = if (s.current) emptyList() else listOf(MenuItem("Encerrar", OrvyaIcon_logout, destructive = true, onClick = onRevoke))) {
        Icon(
            sfIcon(if (ua.contains("iPhone") || ua.contains("Android")) "iphone" else "desktopcomputer"),
            contentDescription = null,
            tint = Orvya.colors.icon,
            modifier = Modifier.size(24.dp),
        )
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(ProfileRules.describeUserAgent(s.userAgent), style = Orvya.type.body, color = Orvya.colors.ink, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false))
                if (s.current) {
                    Spacer(Modifier.width(8.dp))
                    StatusBadge("Sessão atual", StatusTone.SUCCESS)
                }
            }
            Text(
                "${s.ip ?: "IP desconhecido"} · último acesso ${BR.relative(s.lastSeenAt)} · iniciada em ${BR.dateTime(s.createdAt, tz)}",
                style = Orvya.type.caption,
                color = Orvya.colors.graphite,
            )
        }
        if (!s.current) {
            Spacer(Modifier.width(8.dp))
            TextLinkButton("Encerrar", enabled = enabled, style = Orvya.type.subheadline) { onRevoke() }
        }
    }
    RowDivider()
}

private const val OrvyaIcon_logout = "rectangle.portrait.and.arrow.right"

// MARK: - Privacidade

@Composable
internal fun ProfilePrivacyView() {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    val loader = rememberLoader(Unit) { AccountProfileService(session.client).privacy() }
    OrvyaScreen(title = "Privacidade") {
        LoaderView(loader, refreshable = false) { p ->
            OrvyaForm {
                FormSection {
                    FormText(
                        "O Orvya mede, sem cookie e sem pixel, quais campanhas trazem escritórios: guarda a origem do link pelo qual você chegou e, quando a medição estiver ligada, informa às plataformas de anúncio (Google, Meta e Microsoft) eventos como o cadastro e o pagamento, com o e-mail e o celular transformados em código irreversível.",
                        style = Orvya.type.footnote,
                        color = Orvya.colors.graphite,
                    )
                    FormButton("Política de Privacidade") { openUrl(context, "https://orvya.net/privacidade") }
                }
                val since = p.since
                FormSection(
                    footer = if (p.adMeasurementOptOut && since != null)
                        "Escolha registrada em ${BR.dateTime(since, session.me?.timeZone ?: SaoPaulo)}. Vale para os envios a partir de agora." else null,
                ) {
                    FormToggle(
                        "Não usar meus dados na medição de anúncios",
                        p.adMeasurementOptOut,
                        { v ->
                            scope.launch {
                                runner.perform(toasts, if (v) "Seus dados não serão usados na medição de anúncios." else "Escolha salva.") {
                                    loader.set(AccountProfileService(session.client).updatePrivacy(v))
                                }
                            }
                        },
                        Modifier.testTag("profile.adOptOut"),
                        enabled = !runner.isRunning,
                    )
                }
            }
        }
    }
}

// MARK: - Troca de escritório

@Composable
internal fun SwitchTenantScreen() {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val router = LocalRouter.current
    val scope = rememberCoroutineScope()
    var switching by remember { mutableStateOf<String?>(null) }
    val me = session.me
    OrvyaScreen(title = "Trocar de escritório") {
        OrvyaForm(Modifier.testTag("account.lista")) {
            FormSection(footer = if (me?.impersonation != null) "Encerre a impersonação antes de trocar de escritório." else null) {
                (me?.memberships ?: emptyList()).forEach { m ->
                    val isCurrent = m.tenantId == me?.tenant?.id
                    FormRow(
                        Modifier.testTag("switchTenant.${m.tenantId}").semantics { selected = isCurrent },
                        onClick = {
                            if (isCurrent) return@FormRow
                            scope.launch {
                                switching = m.tenantId
                                try {
                                    session.switchTenant(m.tenantId)
                                    router.reset()
                                    toasts.success("Você está em ${m.tenantName}.")
                                } catch (e: CancellationException) {
                                    throw e
                                } catch (e: Throwable) {
                                    toasts.error(e)
                                } finally {
                                    switching = null
                                }
                            }
                        },
                        enabled = switching == null && me?.impersonation == null,
                    ) {
                        Column(Modifier.weight(1f)) {
                            Text(m.tenantName, style = Orvya.type.body, color = Orvya.colors.ink)
                            if (m.tenantStatus != "ACTIVE") {
                                Text(tenantStatusLabel(m.tenantStatus), style = Orvya.type.caption, color = Orvya.colors.graphite)
                            }
                        }
                        when {
                            switching == m.tenantId -> ProgressSpinner()
                            isCurrent -> Icon(sfIcon("checkmark"), contentDescription = "Atual", tint = Orvya.colors.brandPrimary, modifier = Modifier.size(20.dp))
                        }
                    }
                }
            }
        }
    }
}

internal fun tenantStatusLabel(s: String): String =
    mapOf("TRIAL" to "Em teste", "SUSPENDED" to "Suspenso", "CANCELED" to "Cancelado", "PENDING_PAYMENT" to "Aguardando pagamento")[s] ?: s
