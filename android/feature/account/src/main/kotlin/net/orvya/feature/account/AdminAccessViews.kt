package net.orvya.feature.account

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.HideTabBar
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.nav.ScreenSearch
import net.orvya.core.nav.TopBarIconButton
import net.orvya.core.nav.TopBarTextButton
import net.orvya.core.nav.rememberDismiss
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.session.ToastCenter
import net.orvya.core.state.rememberActionRunner
import net.orvya.core.state.rememberLoader
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.theme.w
import net.orvya.core.ui.AvatarView
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.DialogButton
import net.orvya.core.ui.DialogRole
import net.orvya.core.ui.EmptyStateView
import net.orvya.core.ui.EntityPicker
import net.orvya.core.ui.FieldErrorText
import net.orvya.core.ui.FormRow
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.FormTextField
import net.orvya.core.ui.FormToggle
import net.orvya.core.ui.LabeledRow
import net.orvya.core.ui.ListRow
import net.orvya.core.ui.LoaderView
import net.orvya.core.ui.MenuButton
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.OrvyaDialog
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.OrvyaIcon
import net.orvya.core.ui.OrvyaTextInput
import net.orvya.core.ui.PillButton
import net.orvya.core.ui.ProgressSpinner
import net.orvya.core.ui.RowDivider
import net.orvya.core.ui.SegmentedControl
import net.orvya.core.ui.SelectionMark
import net.orvya.core.ui.StatusBadge
import net.orvya.core.ui.sfIcon
import net.orvya.feature.account.data.AccessProfileInfo
import net.orvya.feature.account.data.MemberInvite
import net.orvya.feature.account.data.MemberStatus
import net.orvya.feature.account.data.MemberUpdate
import net.orvya.feature.account.data.OfficeAdminService
import net.orvya.feature.account.data.OfficeMember
import net.orvya.feature.account.data.OfficeUsage
import net.orvya.kit.AccessProfile
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.SaoPaulo
import net.orvya.kit.SuggestOption
import net.orvya.kit.SuggestType
import net.orvya.kit.userMessage

/** Configurações › Acesso: Usuários e Clientes (portal, com o plano `customerPortal`). */
@Composable
internal fun AdminAccessView() {
    val session = LocalSession.current
    val portal = session.me?.feature("customerPortal") != false
    var section by remember { mutableIntStateOf(0) }
    val header: @Composable () -> Unit = {
        if (portal) {
            SegmentedControl(
                listOf(ChoiceOption(0, "Usuários"), ChoiceOption(1, "Clientes")),
                section,
                { section = it },
                Modifier.padding(horizontal = OrvyaLayout.margin).padding(bottom = 8.dp).testTag("admin.access.section"),
            )
        }
    }
    if (portal && section == 1) AdminPortalClientsList(header) else AdminMembersList(header)
}

/** Ação em lote sobre os itens marcados (só nos que a aceitam, como o `BulkTable` do web). */
internal class AccountBulkAction<T>(
    val id: String,
    val label: String,
    val destructive: Boolean,
    val confirmation: String?,
    val applies: (T) -> Boolean,
)

internal fun accountBulkToast(toasts: ToastCenter, done: Int, total: Int, failure: String?) {
    when {
        failure == null -> toasts.success(if (done == 1) "1 item atualizado." else "$done itens atualizados.")
        done > 0 -> toasts.info("$done de $total concluídos. $failure")
        else -> toasts.error(failure)
    }
}

/** Botão "Ações (n)" da barra de baixo na seleção, com as ações em lote (o `Menu` da barra do iOS). */
@Composable
internal fun <T> RowScope.BulkActionsButton(
    actions: List<AccountBulkAction<T>>,
    selected: List<T>,
    count: Int,
    enabled: Boolean,
    onChoose: (AccountBulkAction<T>) -> Unit,
) {
    MenuButton(
        actions.map { a ->
            val n = selected.count(a.applies)
            MenuItem("${a.label} ($n)", destructive = a.destructive, enabled = n > 0) { onChoose(a) }
        },
        Modifier.weight(1f),
    ) { open -> PillButton("Ações ($count)", enabled = enabled && count > 0, onClick = open) }
}

/** Carrega a lista sem perder a anterior durante a busca (espera 300 ms entre as teclas). */
internal suspend fun <T> loadDebounced(hasValue: Boolean, load: suspend () -> T) {
    if (hasValue) delay(300)
    load()
}

// MARK: - Usuários

private sealed class MemberFormTarget {
    data object New : MemberFormTarget()
    data class Edit(val member: OfficeMember) : MemberFormTarget()
}

@Composable
internal fun AdminMembersList(header: @Composable () -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val scope = rememberCoroutineScope()
    val service = remember(session.client) { OfficeAdminService(session.client) }
    val readOnly = session.me?.isReadOnly == true
    val tz = session.me?.timeZone ?: SaoPaulo
    var query by remember { mutableStateOf("") }
    var activeOnly by remember { mutableStateOf(false) }
    var usage by remember { mutableStateOf<OfficeUsage?>(null) }
    var form by remember { mutableStateOf<MemberFormTarget?>(null) }
    var confirmDeactivate by remember { mutableStateOf<OfficeMember?>(null) }
    var confirmDelete by remember { mutableStateOf<OfficeMember?>(null) }
    var selecting by remember { mutableStateOf(false) }
    var selection by remember { mutableStateOf(setOf<String>()) }
    var pendingBulk by remember { mutableStateOf<AccountBulkAction<OfficeMember>?>(null) }
    val runner = rememberActionRunner()
    val loader = rememberLoader(autoLoad = false) { service.members(query, activeOnly) }

    suspend fun load() {
        loader.load()
        usage = try {
            service.usage()
        } catch (e: CancellationException) {
            throw e
        } catch (_: Throwable) {
            usage
        }
    }
    LaunchedEffect(query, activeOnly) { loadDebounced(loader.value != null) { load() } }

    val bulkActions = remember {
        listOf(
            AccountBulkAction<OfficeMember>("resend", "Reenviar convites", false, null) { it.canResend },
            AccountBulkAction<OfficeMember>("deactivate", "Desativar usuários", true, "O acesso ao escritório e as sessões dos usuários selecionados serão encerrados.") { it.canDeactivate },
            AccountBulkAction<OfficeMember>("reactivate", "Reativar usuários", false, null) { it.canReactivate },
            AccountBulkAction<OfficeMember>("delete", "Excluir usuários", true, "Os vínculos com o escritório serão removidos. Registros serão mantidos e responsabilidades transferidas para um administrador.") { it.canDelete },
        )
    }
    val selected = (loader.value ?: emptyList()).filter { it.id in selection }

    fun setStatus(m: OfficeMember, status: MemberStatus) {
        scope.launch {
            val ok = runner.perform(toasts, if (status == MemberStatus.ACTIVE) "Acesso reativado." else "Acesso desativado. As sessões do usuário foram encerradas.") {
                service.updateMember(m.id, MemberUpdate.of(status = status))
            }
            if (ok) {
                load()
                session.refresh()
            }
        }
    }

    fun resend(m: OfficeMember) {
        scope.launch {
            runner.perform(toasts, "Convite reenviado.") { service.resendInvite(m.id) }
            load()
        }
    }

    fun remove(m: OfficeMember) {
        scope.launch {
            val ok = runner.perform(toasts, "Usuário excluído do escritório.") { service.removeMember(m.id) }
            if (ok) load()
        }
    }

    fun runBulk(action: AccountBulkAction<OfficeMember>) {
        val targets = selected.filter(action.applies)
        scope.launch {
            val failures = mutableListOf<String>()
            for (m in targets) {
                val ok = runner.run {
                    when (action.id) {
                        "resend" -> service.resendInvite(m.id)
                        "deactivate" -> service.updateMember(m.id, MemberUpdate.of(status = MemberStatus.INACTIVE))
                        "reactivate" -> service.updateMember(m.id, MemberUpdate.of(status = MemberStatus.ACTIVE))
                        else -> service.removeMember(m.id)
                    }
                }
                if (!ok) failures += runner.error?.userMessage ?: ApiError.GENERIC_MESSAGE
            }
            accountBulkToast(toasts, targets.size - failures.size, targets.size, failures.firstOrNull())
            selection = emptySet()
            selecting = false
            load()
        }
    }

    fun menu(m: OfficeMember): List<MenuItem> = if (readOnly) emptyList() else buildList {
        add(MenuItem("Editar", OrvyaIcon.edit) { form = MemberFormTarget.Edit(m) })
        if (m.canResend) add(MenuItem("Reenviar convite", "paperplane") { resend(m) })
        if (m.canDeactivate) add(MenuItem("Desativar", "person.fill.xmark", destructive = true) { confirmDeactivate = m })
        if (m.canReactivate) add(MenuItem("Reativar", "person.fill.checkmark") { setStatus(m, MemberStatus.ACTIVE) })
        if (m.canDelete) add(MenuItem("Excluir usuário", OrvyaIcon.delete, destructive = true) { confirmDelete = m })
    }

    HideTabBar(selecting)
    val seats = usage?.seats
    OrvyaScreen(
        title = "Acesso",
        search = ScreenSearch(query, { query = it }, "Buscar usuário"),
        leading = if (!readOnly) ({
            TopBarTextButton(if (selecting) "OK" else "Selecionar") {
                selecting = !selecting
                selection = emptySet()
            }
        }) else null,
        actions = {
            TopBarIconButton("person.badge.plus", "Adicionar usuário", Modifier.testTag("account.novo"), enabled = !readOnly && seats?.hasAvailable != false) {
                form = MemberFormTarget.New
            }
        },
        bottomBar = if (selecting) ({
            BulkActionsButton(bulkActions, selected, selection.size, !runner.isRunning) { a ->
                if (a.confirmation != null) pendingBulk = a else runBulk(a)
            }
        }) else null,
    ) {
        Column(Modifier.fillMaxSize().background(Orvya.colors.canvas)) {
            header()
            LoaderView(loader) { members ->
                LazyColumn(Modifier.fillMaxSize().background(Orvya.colors.canvas)) {
                    item {
                        FormSection {
                            FormToggle("Apenas ativos", activeOnly, { activeOnly = it })
                            if (seats != null) {
                                LabeledRow("Vagas", "${seats.used} de ${seats.max.toInt()} ${if (seats.max == 1.0) "usuário" else "usuários"}")
                                if (!seats.hasAvailable) {
                                    FormText(
                                        "Para adicionar mais usuários, é preciso um plano com mais vagas. Fale com o administrador da assinatura.",
                                        style = Orvya.type.footnote,
                                        color = Orvya.colors.graphite,
                                    )
                                }
                            }
                        }
                    }
                    item { Spacer(Modifier.padding(top = 16.dp)) }
                    if (members.isEmpty()) {
                        item { FormText("Nenhum usuário encontrado", color = Orvya.colors.graphite) }
                    }
                    items(members, key = { it.id }) { m ->
                        val isSelected = m.id in selection
                        ListRow(
                            Modifier.testTag("admin.member.${m.email}"),
                            onClick = when {
                                selecting -> ({ selection = if (isSelected) selection - m.id else selection + m.id })
                                readOnly -> null
                                else -> ({ form = MemberFormTarget.Edit(m) })
                            },
                            actions = if (selecting) emptyList() else menu(m),
                        ) {
                            if (selecting) {
                                SelectionMark(isSelected)
                                Spacer(Modifier.width(12.dp))
                            }
                            MemberRowContent(m, tz)
                        }
                        RowDivider()
                    }
                }
            }
        }
    }

    OrvyaSheet(item = form, onDismiss = { form = null }) { target ->
        AdminMemberFormSheet((target as? MemberFormTarget.Edit)?.member) { scope.launch { load() } }
    }
    OrvyaDialog(
        visible = confirmDeactivate != null,
        onDismiss = { confirmDeactivate = null },
        title = "Desativar usuário",
        message = confirmDeactivate?.let { "${it.name} perderá o acesso ao escritório imediatamente e suas sessões serão encerradas. Os registros dele serão mantidos." },
        buttons = listOf(
            DialogButton("Desativar", DialogRole.DESTRUCTIVE) { confirmDeactivate?.let { setStatus(it, MemberStatus.INACTIVE) } },
            DialogButton("Cancelar", DialogRole.CANCEL),
        ),
    )
    OrvyaDialog(
        visible = confirmDelete != null,
        onDismiss = { confirmDelete = null },
        title = "Excluir usuário do escritório",
        message = confirmDelete?.let {
            "Excluir o vínculo de ${it.name} agora? O acesso será encerrado imediatamente. Os registros serão mantidos e as responsabilidades serão transferidas para um administrador. O acesso a outros escritórios será preservado."
        },
        buttons = listOf(
            DialogButton("Excluir usuário", DialogRole.DESTRUCTIVE) { confirmDelete?.let { remove(it) } },
            DialogButton("Cancelar", DialogRole.CANCEL),
        ),
    )
    BulkConfirmDialog(pendingBulk, { pendingBulk = null }) { runBulk(it) }
}

@Composable
internal fun <T> BulkConfirmDialog(action: AccountBulkAction<T>?, onDismiss: () -> Unit, onConfirm: (AccountBulkAction<T>) -> Unit) {
    OrvyaDialog(
        visible = action != null,
        onDismiss = onDismiss,
        title = action?.label ?: "",
        message = action?.confirmation,
        buttons = listOf(
            DialogButton(action?.label ?: "", if (action?.destructive == true) DialogRole.DESTRUCTIVE else DialogRole.DEFAULT) { action?.let(onConfirm) },
            DialogButton("Cancelar", DialogRole.CANCEL),
        ),
    )
}

@Composable
private fun RowScope.MemberRowContent(m: OfficeMember, tz: java.time.ZoneId) {
    Row(Modifier.weight(1f).semantics(mergeDescendants = true) {}, verticalAlignment = Alignment.CenterVertically) {
        AvatarView(m.name, 36.dp)
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(m.name, style = Orvya.type.body.w(FontWeight.SemiBold), color = Orvya.colors.ink, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false))
                if (m.isMe) {
                    Spacer(Modifier.width(4.dp))
                    Text("(você)", style = Orvya.type.body, color = Orvya.colors.graphite)
                }
            }
            Text(m.email, style = Orvya.type.caption, color = Orvya.colors.graphite, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(listOfNotNull(m.accessProfile?.label ?: m.profile, m.extraAccess.ifEmpty { null }).joinToString(" · "), style = Orvya.type.caption, color = Orvya.colors.ink)
            val exp = m.inviteExpiresAt
            if (m.memberStatus == MemberStatus.INVITED && exp != null) {
                Text(if (m.inviteExpired()) "Convite expirado" else "Válido até ${BR.date(exp, tz)}", style = Orvya.type.caption2, color = Orvya.colors.graphite)
            }
        }
        Spacer(Modifier.width(8.dp))
        StatusBadge(m.memberStatus?.label ?: m.status, memberTone(m))
    }
}

private fun memberTone(m: OfficeMember): StatusTone = when (m.memberStatus) {
    MemberStatus.ACTIVE -> StatusTone.SUCCESS
    MemberStatus.INVITED -> StatusTone.WARNING
    else -> StatusTone.NEUTRAL
}

/** Adicionar usuário (convite) ou editar perfil e acessos. */
@Composable
private fun AdminMemberFormSheet(member: OfficeMember?, onSaved: () -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    var name by remember { mutableStateOf(member?.name ?: "") }
    var email by remember { mutableStateOf(member?.email ?: "") }
    var profile by remember { mutableStateOf(member?.accessProfile ?: AccessProfile.COLLABORATOR) }
    var isAdmin by remember { mutableStateOf(member?.isAdmin ?: false) }
    var financial by remember { mutableStateOf(member?.canAccessFinancial ?: false) }
    var honoraries by remember { mutableStateOf(member?.canAccessHonoraries ?: false) }
    val info = AccessProfileInfo.of(profile)
    OrvyaScreen(
        title = if (member == null) "Adicionar usuário" else "Editar usuário",
        bottomBar = {
            BottomAction(
                if (member == null) "Enviar convite" else "Salvar",
                enabled = !(member == null && (name.trim().length < 2 || email.isEmpty())),
                loading = runner.isRunning,
                testTag = "account.salvar",
            ) {
                val svc = OfficeAdminService(session.client)
                val success = if (member == null) "Convite enviado para ${email.trim()}." else "Usuário atualizado."
                scope.launch {
                    val ok = runner.perform(toasts, success) {
                        if (member != null) {
                            svc.updateMember(member.id, MemberUpdate.of(profile, isAdmin, financial, honoraries))
                        } else {
                            svc.invite(MemberInvite.of(name, email, profile, isAdmin, financial, honoraries))
                        }
                    }
                    if (ok) {
                        if (member?.userId == session.me?.user?.id) session.refresh()
                        onSaved()
                        dismiss()
                    }
                }
            }
        },
    ) {
        OrvyaForm {
            FormSection(footer = if (member != null) "O próprio usuário altera o nome no perfil." else null) {
                FormTextField(
                    "Nome", name, { name = it }, Modifier.testTag("admin.member.name"),
                    capitalization = KeyboardCapitalization.Words, enabled = member == null, error = runner.message("name"),
                )
                FormTextField(
                    "E-mail", email, { email = it }, Modifier.testTag("admin.member.email"),
                    keyboardType = KeyboardType.Email, capitalization = KeyboardCapitalization.None, enabled = member == null, error = runner.message("email"),
                )
            }
            FormSection("Perfil de acesso") {
                AccessProfile.entries.forEach { p -> RadioRow(p.label, profile == p) { profile = p } }
                runner.message("profile")?.let { FieldErrorText(it, Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 4.dp)) }
            }
            FormSection {
                FormText("${profile.label} — ${info.usage}", style = Orvya.type.footnote)
                LabeledRow("Nível de permissões", info.level)
                info.can.forEach { IconTextRow("checkmark", it, Orvya.colors.ink) }
                info.cannot.forEach { IconTextRow("xmark", it, Orvya.colors.statusDanger) }
            }
            FormSection(footer = if (member == null) "O convite chega por e-mail e vale por 7 dias." else null) {
                if (profile != AccessProfile.COLLABORATOR) {
                    FormToggle("Administrador do escritório", isAdmin, { isAdmin = it }, subtitle = "Pode configurar o Orvya, criar usuários e editar perfis de acesso.")
                }
                runner.message("isAdmin")?.let { FieldErrorText(it, Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 4.dp)) }
                FormToggle("Acesso ao módulo financeiro", financial, { financial = it }, subtitle = "Lançamentos, faturas, fluxo de caixa, contas e centros de custo.")
                FormToggle("Acesso aos honorários fora do módulo financeiro", honoraries, { honoraries = it }, subtitle = "Honorários nos contatos e na aba Honorários do Financeiro.")
            }
        }
    }
}

/** Linha com ícone e texto pequeno (o `Label` em nota de rodapé). */
@Composable
internal fun IconTextRow(icon: String, text: String, color: androidx.compose.ui.graphics.Color) {
    FormRow {
        Icon(sfIcon(icon), contentDescription = null, tint = color, modifier = Modifier.size(18.dp))
        Spacer(Modifier.width(12.dp))
        Text(text, style = Orvya.type.footnote, color = color, modifier = Modifier.weight(1f))
    }
}

// MARK: - Clientes do portal

@Composable
internal fun AdminPortalClientsList(header: @Composable () -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val scope = rememberCoroutineScope()
    val service = remember(session.client) { OfficeAdminService(session.client) }
    val readOnly = session.me?.isReadOnly == true
    val tz = session.me?.timeZone ?: SaoPaulo
    var query by remember { mutableStateOf("") }
    var adding by remember { mutableStateOf(false) }
    var confirmDeactivate by remember { mutableStateOf<OfficeMember?>(null) }
    var selecting by remember { mutableStateOf(false) }
    var selection by remember { mutableStateOf(setOf<String>()) }
    var pendingBulk by remember { mutableStateOf<AccountBulkAction<OfficeMember>?>(null) }
    val runner = rememberActionRunner()
    val loader = rememberLoader(autoLoad = false) { service.portalClients(query) }
    LaunchedEffect(query) { loadDebounced(loader.value != null) { loader.load() } }

    val bulkActions = remember {
        listOf(
            AccountBulkAction<OfficeMember>("resend", "Reenviar convites", false, null) { it.canResend },
            AccountBulkAction<OfficeMember>("deactivate", "Desativar acessos", true, "Os clientes selecionados perderão o acesso ao Portal do Cliente.") { it.status != "INACTIVE" },
            AccountBulkAction<OfficeMember>("reactivate", "Reativar acessos", false, null) { it.canReactivate },
        )
    }
    val selected = (loader.value ?: emptyList()).filter { it.id in selection }

    fun setStatus(c: OfficeMember, status: MemberStatus) {
        scope.launch {
            runner.perform(toasts, if (status == MemberStatus.ACTIVE) "Acesso reativado." else "Acesso desativado.") { service.setPortalClientStatus(c.id, status) }
            loader.load()
        }
    }

    fun resend(c: OfficeMember) {
        scope.launch {
            runner.perform(toasts, "Convite reenviado.") { service.resendPortalInvite(c.id) }
            loader.load()
        }
    }

    fun runBulk(action: AccountBulkAction<OfficeMember>) {
        val targets = selected.filter(action.applies)
        scope.launch {
            val failures = mutableListOf<String>()
            for (c in targets) {
                val ok = runner.run {
                    when (action.id) {
                        "resend" -> service.resendPortalInvite(c.id)
                        "deactivate" -> service.setPortalClientStatus(c.id, MemberStatus.INACTIVE)
                        else -> service.setPortalClientStatus(c.id, MemberStatus.ACTIVE)
                    }
                }
                if (!ok) failures += runner.error?.userMessage ?: ApiError.GENERIC_MESSAGE
            }
            accountBulkToast(toasts, targets.size - failures.size, targets.size, failures.firstOrNull())
            selection = emptySet()
            selecting = false
            loader.load()
        }
    }

    fun menu(c: OfficeMember): List<MenuItem> = if (readOnly) emptyList() else buildList {
        if (c.canResend) add(MenuItem("Reenviar convite", "paperplane") { resend(c) })
        if (c.status != "INACTIVE") add(MenuItem("Desativar acesso", "person.fill.xmark", destructive = true) { confirmDeactivate = c })
        if (c.canReactivate) add(MenuItem("Reativar acesso", "person.fill.checkmark") { setStatus(c, MemberStatus.ACTIVE) })
    }

    HideTabBar(selecting)
    OrvyaScreen(
        title = "Acesso",
        search = ScreenSearch(query, { query = it }, "Buscar cliente"),
        leading = if (!readOnly) ({
            TopBarTextButton(if (selecting) "OK" else "Selecionar") {
                selecting = !selecting
                selection = emptySet()
            }
        }) else null,
        actions = {
            TopBarIconButton("plus", "Adicionar cliente", Modifier.testTag("account.novoCliente"), enabled = !readOnly) { adding = true }
        },
        bottomBar = if (selecting) ({
            BulkActionsButton(bulkActions, selected, selection.size, !runner.isRunning) { a ->
                if (a.confirmation != null) pendingBulk = a else runBulk(a)
            }
        }) else null,
    ) {
        Column(Modifier.fillMaxSize().background(Orvya.colors.canvas)) {
            header()
            LoaderView(loader) { clients ->
                LazyColumn(Modifier.fillMaxSize().background(Orvya.colors.canvas)) {
                    if (clients.isEmpty()) {
                        item {
                            EmptyStateView(
                                "Nenhum cliente no portal",
                                "Convide clientes para acompanharem processos, documentos e faturas pelo portal.",
                                icon = "person.crop.rectangle",
                            )
                        }
                    }
                    items(clients, key = { it.id }) { c ->
                        val isSelected = c.id in selection
                        ListRow(
                            onClick = if (selecting) ({ selection = if (isSelected) selection - c.id else selection + c.id }) else null,
                            actions = if (selecting) emptyList() else menu(c),
                        ) {
                            if (selecting) {
                                SelectionMark(isSelected)
                                Spacer(Modifier.width(12.dp))
                            }
                            Row(Modifier.weight(1f).semantics(mergeDescendants = true) {}, verticalAlignment = Alignment.CenterVertically) {
                                Column(Modifier.weight(1f)) {
                                    Text(c.displayName, style = Orvya.type.body.w(FontWeight.SemiBold), color = Orvya.colors.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                    Text(c.email, style = Orvya.type.caption, color = Orvya.colors.graphite, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                    Text(
                                        "Último acesso: ${c.lastLoginAt?.let { BR.date(it, tz) } ?: "—"} · Convidado em ${BR.date(c.createdAt, tz)}",
                                        style = Orvya.type.caption2,
                                        color = Orvya.colors.graphite,
                                    )
                                }
                                Spacer(Modifier.width(8.dp))
                                StatusBadge(c.memberStatus?.label ?: c.status, memberTone(c))
                            }
                        }
                        RowDivider()
                    }
                    item {
                        Text(
                            "Clientes do portal não ocupam vagas de usuário.",
                            style = Orvya.type.footnote,
                            color = Orvya.colors.graphite,
                            modifier = Modifier.padding(start = OrvyaLayout.margin, end = OrvyaLayout.margin, top = 8.dp, bottom = 24.dp),
                        )
                    }
                }
            }
        }
    }

    OrvyaSheet(visible = adding, onDismiss = { adding = false }) {
        AdminPortalClientSheet { scope.launch { loader.load() } }
    }
    OrvyaDialog(
        visible = confirmDeactivate != null,
        onDismiss = { confirmDeactivate = null },
        title = "Desativar acesso ao portal",
        message = confirmDeactivate?.let { "${it.displayName} perderá o acesso ao Portal do Cliente." },
        buttons = listOf(
            DialogButton("Desativar", DialogRole.DESTRUCTIVE) { confirmDeactivate?.let { setStatus(it, MemberStatus.INACTIVE) } },
            DialogButton("Cancelar", DialogRole.CANCEL),
        ),
    )
    BulkConfirmDialog(pendingBulk, { pendingBulk = null }) { runBulk(it) }
}

/** Convidar um cliente ao portal: escolhe o contato (o e-mail dele vem preenchido) e envia o convite. */
@Composable
private fun AdminPortalClientSheet(onSaved: () -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    var contact by remember { mutableStateOf<SuggestOption?>(null) }
    var email by remember { mutableStateOf("") }
    var manual by remember { mutableStateOf(false) }
    var looking by remember { mutableStateOf(false) }
    LaunchedEffect(contact?.id) {
        manual = false
        email = ""
        val c = contact ?: return@LaunchedEffect
        looking = true
        val found = try {
            OfficeAdminService(session.client).contactFirstEmail(c.id)
        } catch (e: CancellationException) {
            throw e
        } catch (_: Throwable) {
            null
        }
        looking = false
        if (contact?.id == c.id && !manual) email = found ?: ""
    }
    OrvyaScreen(
        title = "Convidar cliente",
        bottomBar = {
            BottomAction(
                "Enviar convite",
                enabled = !looking && contact != null && email.isNotBlank(),
                loading = runner.isRunning,
                testTag = "account.salvar",
            ) {
                val c = contact ?: return@BottomAction
                val address = email.trim()
                scope.launch {
                    val ok = runner.perform(toasts, "Convite enviado para $address.") { OfficeAdminService(session.client).invitePortalClient(c.id, address) }
                    if (ok) {
                        onSaved()
                        dismiss()
                    }
                }
            }
        },
    ) {
        OrvyaForm {
            FormSection(footer = "O cliente recebe por e-mail o link para criar a senha.") {
                EntityPicker("Cliente", SuggestType.CLIENT, contact, { contact = it }, placeholder = "Encontre um cliente")
                runner.message("contactId")?.let { FieldErrorText(it, Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 4.dp)) }
                FormRow {
                    OrvyaTextInput(
                        email,
                        { email = it; manual = true },
                        "E-mail",
                        Modifier.weight(1f).testTag("admin.portal.email"),
                        keyboardType = KeyboardType.Email,
                        capitalization = KeyboardCapitalization.None,
                    )
                    if (looking) ProgressSpinner()
                }
                runner.message("email")?.let { FieldErrorText(it, Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 4.dp)) }
            }
        }
    }
}
