package net.orvya.feature.financial

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import java.util.UUID
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.LocalNavigator
import net.orvya.core.nav.NavIcon
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.PreventSheetDismiss
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.nav.TopBarIconButton
import net.orvya.core.nav.rememberDismiss
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.state.LoadState
import net.orvya.core.state.rememberActionRunner
import net.orvya.core.state.rememberLoader
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.StatusTone
import net.orvya.core.theme.monospacedDigits
import net.orvya.core.theme.w
import net.orvya.core.ui.AddFieldButton
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.ConfirmDeleteDialog
import net.orvya.core.ui.EmptyStateView
import net.orvya.core.ui.EntityPicker
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.FormButton
import net.orvya.core.ui.FormDateField
import net.orvya.core.ui.FormNavRow
import net.orvya.core.ui.FormPicker
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.FormToggle
import net.orvya.core.ui.InfoRow
import net.orvya.core.ui.ListRow
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.OrvyaIcon
import net.orvya.core.ui.RefreshBox
import net.orvya.core.ui.RowDivider
import net.orvya.core.ui.SectionHeader
import net.orvya.core.ui.StatusBadge
import net.orvya.core.ui.sfIcon
import net.orvya.feature.financial.data.FinAccount
import net.orvya.feature.financial.data.FinAccountInput
import net.orvya.feature.financial.data.FinBillingSettings
import net.orvya.feature.financial.data.FinBillingTaxRule
import net.orvya.feature.financial.data.FinCategory
import net.orvya.feature.financial.data.FinCategoryInput
import net.orvya.feature.financial.data.FinChargeLabels
import net.orvya.feature.financial.data.FinCostCenter
import net.orvya.feature.financial.data.FinFlex
import net.orvya.kit.BR
import net.orvya.kit.SuggestOption
import net.orvya.kit.SuggestType

/** Configurações do financeiro: Contas | Categorias | Centros de custo | Faturamento (administrador). */
@Composable
internal fun FinSettingsSection(lookups: FinLookups, chrome: FinChrome) {
    val access = rememberFinAccess()
    val navigator = LocalNavigator.current
    FinPage(chrome) {
        OrvyaForm {
            FormSection(footer = if (!access.planFinancial) "Criar e alterar contas, categorias e centros de custo não está incluído no plano do escritório." else null) {
                FormNavRow("Contas", Modifier.testTag("financial.config.contas"), icon = "banknote") { navigator.push { FinAccountsScreen(lookups) } }
                FormNavRow("Categorias", Modifier.testTag("financial.config.categorias"), icon = "tag") { navigator.push { FinCategoriesScreen(lookups) } }
                FormNavRow("Centros de custo", Modifier.testTag("financial.config.centros"), icon = "square.stack.3d.up") { navigator.push { FinCostCentersScreen(lookups) } }
                if (access.admin) {
                    FormNavRow("Faturamento", Modifier.testTag("financial.config.faturamento"), icon = "doc.text") { navigator.push { FinBillingSettingsScreen() } }
                }
            }
        }
    }
}

// MARK: - Contas

@Composable
internal fun FinAccountsScreen(lookups: FinLookups) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val access = rememberFinAccess()
    val navigator = LocalNavigator.current
    val scope = rememberCoroutineScope()
    val canWrite = access.canWrite && access.planFinancial
    var editing by remember { mutableStateOf<FinAccount?>(null) }
    var creating by remember { mutableStateOf(false) }
    var deleting by remember { mutableStateOf<FinAccount?>(null) }
    LaunchedEffect(Unit) { lookups.load(session) }

    fun credential(id: String) = navigator.push { FinChargeProviderScreen(id) }

    suspend fun remove(a: FinAccount) {
        try {
            session.finService.deleteAccount(a.id)
            toasts.success("A conta foi excluída.")
            lookups.load(session, force = true)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            toasts.error(e)
        }
    }

    OrvyaScreen(
        title = "Contas",
        actions = { if (canWrite) TopBarIconButton("plus", "Adicionar conta", Modifier.testTag("financial.novo")) { creating = true } },
    ) {
        RefreshBox(onRefresh = { lookups.load(session, force = true) }) {
            LazyColumn(Modifier.fillMaxSize().background(Orvya.colors.canvas).testTag("financial.contas")) {
                val error = lookups.error
                if (error != null && lookups.accounts.isEmpty()) {
                    item(key = "error") { ErrorStateView(error) { lookups.load(session, force = true) } }
                } else if (lookups.accounts.isEmpty() && lookups.loaded) {
                    item(key = "empty") { EmptyStateView("Nenhuma conta cadastrada", icon = "banknote") }
                }
                items(lookups.accounts, key = { "a:" + it.id }) { a ->
                    val actions = buildList {
                        val label = if (a.isChargeEnabled) "Ver credenciamento" else if (a.chargeStatus == "WEBHOOK_PENDING") "Concluir credenciamento" else "Credenciar"
                        add(MenuItem(label, icon = "creditcard") { credential(a.id) })
                        if (canWrite) {
                            add(MenuItem("Editar", icon = OrvyaIcon.edit) { editing = a })
                            if (!a.isDefault) add(MenuItem("Excluir", icon = OrvyaIcon.delete, destructive = true) { deleting = a })
                        }
                    }
                    ListRow(onClick = if (canWrite) ({ editing = a }) else null, actions = actions) { FinAccountRow(a) }
                    RowDivider()
                }
                item(key = "chargesHeader") { SectionHeader("Cobranças (Asaas ou Efí)") }
                items(lookups.accounts, key = { "c:" + it.id }) { a ->
                    FinPushRow({ credential(a.id) }) {
                        Text(a.name, style = Orvya.type.body, color = Orvya.colors.ink, modifier = Modifier.weight(1f))
                        Spacer(Modifier.width(8.dp))
                        if (a.isChargeEnabled) {
                            StatusBadge("Credenciada · ${FinChargeLabels.provider(a.chargeProvider)}", StatusTone.SUCCESS)
                        } else {
                            Text(
                                if (a.chargeStatus == "WEBHOOK_PENDING") "Concluir credenciamento" else "Credenciar",
                                style = Orvya.type.footnote, color = Orvya.colors.brandPrimary,
                            )
                        }
                    }
                    RowDivider()
                }
            }
        }
    }
    OrvyaSheet(visible = creating, onDismiss = { creating = false }) { FinAccountFormScreen(null, lookups) { credential(it) } }
    OrvyaSheet(item = editing, onDismiss = { editing = null }) { a -> FinAccountFormScreen(a, lookups) { credential(it) } }
    ConfirmDeleteDialog(
        visible = deleting != null, onDismiss = { deleting = null },
        title = deleting?.let { "Excluir a conta \"${it.name}\"?" } ?: "Excluir a conta?",
        message = "Contas com lançamentos não podem ser excluídas; desative-as.",
    ) { deleting?.let { a -> scope.launch { remove(a) } } }
}

@Composable
private fun RowScope.FinAccountRow(account: FinAccount) {
    val c = Orvya.colors
    val sub = if (account.kind != "CHECKING") {
        "Outros"
    } else {
        listOfNotNull(account.bankCode, account.agency?.let { "Ag. $it" }, account.accountNumber?.let { "C/C $it" })
            .filter { it.isNotEmpty() }.joinToString(" · ").ifEmpty { "Conta corrente" }
    }
    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(account.name, style = Orvya.type.body.w(FontWeight.Medium), color = c.ink, modifier = Modifier.weight(1f, fill = false))
            if (account.isDefault) StatusBadge("Padrão", StatusTone.INFO)
            if (!account.isActive) StatusBadge("Inativa", StatusTone.NEUTRAL)
        }
        Text(sub, style = Orvya.type.caption, color = c.graphite)
    }
    Spacer(Modifier.width(8.dp))
    Column(horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Text(BR.money(account.balance), style = Orvya.type.body.monospacedDigits(), color = if (FinFormat.isNegative(account.balance)) c.statusDanger else c.ink)
        Text("previsto ${BR.money(account.forecastBalance)}", style = Orvya.type.caption2, color = c.graphite)
    }
}

/** Adicionar/editar conta, com "Salvar e credenciar". */
@Composable
private fun FinAccountFormScreen(account: FinAccount?, lookups: FinLookups, onCredential: (String) -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val access = rememberFinAccess()
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    var kind by remember { mutableStateOf(account?.kind ?: "CHECKING") }
    var name by remember { mutableStateOf(account?.name ?: "") }
    var hasStart by remember { mutableStateOf(account?.startDate != null) }
    var startDate by remember { mutableStateOf(account?.startDate ?: access.today) }
    var opening by remember { mutableStateOf(account?.openingBalance?.let { FinFormat.input(it) } ?: "") }
    var bankCode by remember { mutableStateOf(account?.bankCode ?: "") }
    var agency by remember { mutableStateOf(account?.agency ?: "") }
    var accountNumber by remember { mutableStateOf(account?.accountNumber ?: "") }
    var manager by remember { mutableStateOf(account?.manager?.let { SuggestOption(it.id, it.name) }) }
    var isDefault by remember { mutableStateOf(account?.isDefault ?: false) }
    var isActive by remember { mutableStateOf(account?.isActive ?: true) }

    suspend fun save(credential: Boolean) {
        val svc = session.finService
        val input = FinAccountInput(
            name, kind, isDefault, isActive, if (hasStart) startDate else null, FinFormat.api(opening) ?: "0",
            bankCode.trim().ifEmpty { null }, agency.trim().ifEmpty { null }, accountNumber.trim().ifEmpty { null }, manager?.id,
        )
        var saved: FinAccount? = null
        val ok = runner.run { saved = if (account != null) svc.updateAccount(account.id, input) else svc.createAccount(input) }
        val s = saved
        if (!ok || s == null) return
        toasts.success(if (account == null) "A conta foi adicionada." else "A conta foi alterada.")
        lookups.load(session, force = true)
        dismiss()
        if (credential) onCredential(s.id)
    }

    PreventSheetDismiss(rememberFinDirty(kind, name, hasStart, startDate, opening, bankCode, agency, accountNumber, manager?.id, isDefault, isActive) || runner.isRunning)
    OrvyaScreen(
        title = if (account == null) "Adicionar conta" else "Editar conta",
        navigationIcon = NavIcon.Close("Cancelar") { if (!runner.isRunning) dismiss() },
        bottomBar = {
            BottomAction(if (account == null) "Adicionar conta" else "Salvar", loading = runner.isRunning, testTag = "financial.salvar") { scope.launch { save(false) } }
        },
    ) {
        OrvyaForm {
            FinFormError(runner)
            FormSection {
                FinSegmented(listOf(ChoiceOption("CHECKING", "Conta corrente"), ChoiceOption("OTHER", "Outros")), kind) { kind = it }
                FinTextField("Ex.: Banco do Brasil — Conta corrente", name, { name = it }, testTag = "financial.nome", error = runner.message("name"))
            }
            FormSection(footer = "Para saldo negativo, digite “-” antes do valor.") {
                FormToggle("Informar início", hasStart, { hasStart = it })
                if (hasStart) FormDateField("Início", startDate, { d -> if (d != null) startDate = d })
                FinMoneyField("Saldo inicial", opening, { opening = it }, runner.message("openingBalance"), allowsNegative = true)
            }
            if (kind == "CHECKING") {
                FormSection {
                    FinTextField("Banco (ex.: 001 - Banco do Brasil)", bankCode, { bankCode = it })
                    // Números com o dígito (1234-5); o teclado ainda troca para letras no dígito "X".
                    FinTextField("Agência", agency, { agency = it }, keyboardType = KeyboardType.Ascii, autoCorrect = false)
                    FinTextField("Conta", accountNumber, { accountNumber = it }, keyboardType = KeyboardType.Ascii, autoCorrect = false)
                    EntityPicker("Gerente", SuggestType.CONTACT, manager, { manager = it }, placeholder = "Contato do gerente da conta")
                    FinFieldError(runner.message("managerContactId"))
                }
            }
            FormSection(footer = if (account?.isChargeEnabled == true) "Credenciada para cobranças." else null) {
                FormToggle("Conta padrão", isDefault, {
                    isDefault = it
                    if (it) isActive = true
                }, enabled = account?.isDefault != true)
                FormToggle("Ativa", isActive, { isActive = it }, enabled = !isDefault)
            }
            if (account?.isChargeEnabled != true) {
                FormSection {
                    FormButton("Salvar e credenciar", enabled = !runner.isRunning) { scope.launch { save(true) } }
                }
            }
        }
    }
}

// MARK: - Categorias

@Composable
internal fun FinCategoriesScreen(lookups: FinLookups) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val access = rememberFinAccess()
    val scope = rememberCoroutineScope()
    val canWrite = access.canWrite && access.planFinancial
    var editing by remember { mutableStateOf<FinCategory?>(null) }
    var creating by remember { mutableStateOf(false) }
    var deleting by remember { mutableStateOf<FinCategory?>(null) }
    LaunchedEffect(Unit) { lookups.load(session) }

    suspend fun remove(c: FinCategory) {
        try {
            session.finService.deleteCategory(c.id)
            toasts.success("A categoria foi excluída.")
            lookups.load(session, force = true)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            toasts.error(e)
        }
    }

    @Composable
    fun CategoryRow(c: FinCategory, child: Boolean) {
        ListRow(
            onClick = if (canWrite) ({ editing = c }) else null,
            actions = if (canWrite && c.isSystem != true) listOf(MenuItem("Excluir", icon = OrvyaIcon.delete, destructive = true) { deleting = c }) else emptyList(),
        ) {
            Box(Modifier.size(12.dp).clip(CircleShape).background(finColor(c.color)))
            Spacer(Modifier.width(if (child) 24.dp else 8.dp))
            Text(c.name, style = Orvya.type.body.w(if (child) FontWeight.Normal else FontWeight.Medium), color = Orvya.colors.ink)
            if (c.isSystem == true) {
                Spacer(Modifier.width(6.dp))
                Icon(sfIcon("lock.fill"), contentDescription = "Categoria do sistema", tint = Orvya.colors.graphite, modifier = Modifier.size(14.dp))
            }
            Spacer(Modifier.weight(1f))
            if (!c.allowsEntries) Text("Sem lançamento", style = Orvya.type.caption, color = Orvya.colors.graphite)
            if (!c.isActive) {
                Spacer(Modifier.width(6.dp))
                StatusBadge("Inativa", StatusTone.NEUTRAL)
            }
        }
        RowDivider()
    }

    OrvyaScreen(
        title = "Categorias",
        actions = { if (canWrite) TopBarIconButton("plus", "Adicionar categoria", Modifier.testTag("financial.novo")) { creating = true } },
    ) {
        RefreshBox(onRefresh = { lookups.load(session, force = true) }) {
            LazyColumn(Modifier.fillMaxSize().background(Orvya.colors.canvas).testTag("financial.categorias")) {
                val error = lookups.error
                if (error != null && lookups.categories == null) item(key = "error") { ErrorStateView(error) { lookups.load(session, force = true) } }
                (lookups.categories?.items ?: emptyList()).forEach { c ->
                    item(key = "s:" + c.id) { Spacer(Modifier.heightIn(min = 16.dp)) }
                    item(key = c.id) { CategoryRow(c, false) }
                    items(c.children ?: emptyList(), key = { it.id }) { k -> CategoryRow(k, true) }
                }
            }
        }
    }
    OrvyaSheet(visible = creating, onDismiss = { creating = false }) { FinCategoryFormScreen(null, lookups) }
    OrvyaSheet(item = editing, onDismiss = { editing = null }) { FinCategoryFormScreen(it, lookups) }
    ConfirmDeleteDialog(
        visible = deleting != null, onDismiss = { deleting = null },
        title = deleting?.let { "Excluir a categoria \"${it.name}\"?" } ?: "Excluir a categoria?",
        message = "Categorias com lançamentos não podem ser excluídas; desative-as.",
    ) { deleting?.let { c -> scope.launch { remove(c) } } }
}

@Composable
private fun FinCategoryFormScreen(category: FinCategory?, lookups: FinLookups) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    var name by remember { mutableStateOf(category?.name ?: "") }
    var color by remember { mutableStateOf(category?.color ?: "#006ED5") }
    var parentId by remember { mutableStateOf(category?.parentId ?: "") }
    var allowsEntries by remember { mutableStateOf(category?.allowsEntries ?: true) }
    var active by remember { mutableStateOf(category?.isActive ?: true) }
    val hasChildren = !(category?.children ?: emptyList()).isEmpty()
    val roots = (lookups.categories?.items ?: emptyList()).filter { it.id != category?.id && it.parentId == null }

    suspend fun save() {
        val input = FinCategoryInput(name, color, parentId.ifEmpty { null }, allowsEntries, if (active) "ACTIVE" else "INACTIVE")
        val ok = runner.run {
            if (category != null) session.finService.updateCategory(category.id, input) else session.finService.createCategory(input)
        }
        if (!ok) return
        toasts.success(if (category == null) "A categoria foi adicionada." else "A categoria foi alterada.")
        lookups.load(session, force = true)
        dismiss()
    }

    PreventSheetDismiss(rememberFinDirty(name, color, parentId, allowsEntries, active) || runner.isRunning)
    OrvyaScreen(
        title = if (category == null) "Adicionar categoria" else "Editar categoria",
        navigationIcon = NavIcon.Close("Cancelar") { if (!runner.isRunning) dismiss() },
        bottomBar = {
            BottomAction(if (category == null) "Adicionar categoria" else "Salvar", loading = runner.isRunning, testTag = "financial.salvar") { scope.launch { save() } }
        },
    ) {
        OrvyaForm {
            FinFormError(runner)
            FormSection(footer = if (hasChildren) "Categorias com subcategorias não podem ter categoria pai." else null) {
                FinTextField("Nome", name, { name = it }, testTag = "financial.nome", error = runner.message("name"))
                FinColorRow("Cor", color, { color = it }, runner.message("color"))
                FormPicker(
                    "Categoria pai", listOf(ChoiceOption("", "Nenhuma (categoria principal)")) + roots.map { ChoiceOption(it.id, it.name) },
                    parentId, { parentId = it }, enabled = !hasChildren && category?.isSystem != true,
                )
                FinFieldError(runner.message("parentId"))
            }
            val systemFooter = if (category?.isSystem == true) {
                "Categoria do sistema: não pode ser excluída${if (category.defaultFor != null) " nem desativada, por ser padrão" else ""}."
            } else {
                null
            }
            FormSection(footer = systemFooter) {
                FormToggle("Permite lançamento", allowsEntries, { allowsEntries = it }, enabled = category?.defaultFor == null)
                FormToggle("Ativa", active, { active = it }, enabled = category?.defaultFor == null)
            }
        }
    }
}

// MARK: - Centros de custo

@Composable
internal fun FinCostCentersScreen(lookups: FinLookups) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val access = rememberFinAccess()
    val scope = rememberCoroutineScope()
    val canWrite = access.canWrite && access.planFinancial
    var editing by remember { mutableStateOf<FinCostCenter?>(null) }
    var creating by remember { mutableStateOf(false) }
    var deleting by remember { mutableStateOf<FinCostCenter?>(null) }
    LaunchedEffect(Unit) { lookups.load(session) }

    suspend fun remove(c: FinCostCenter) {
        try {
            session.finService.deleteCostCenter(c.id)
            toasts.success("O centro de custo foi excluído.")
            lookups.load(session, force = true)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            toasts.error(e)
        }
    }

    OrvyaScreen(
        title = "Centros de custo",
        actions = { if (canWrite) TopBarIconButton("plus", "Adicionar centro de custo", Modifier.testTag("financial.novo")) { creating = true } },
    ) {
        RefreshBox(onRefresh = { lookups.load(session, force = true) }) {
            LazyColumn(Modifier.fillMaxSize().background(Orvya.colors.canvas).testTag("financial.centros")) {
                val error = lookups.error
                if (error != null && lookups.costCenters.isEmpty()) {
                    item(key = "error") { ErrorStateView(error) { lookups.load(session, force = true) } }
                } else if (lookups.costCenters.isEmpty() && lookups.loaded) {
                    item(key = "empty") { EmptyStateView("Nenhum centro de custo cadastrado", icon = "square.stack.3d.up") }
                }
                items(lookups.costCenters, key = { it.id }) { c ->
                    ListRow(
                        onClick = if (canWrite) ({ editing = c }) else null,
                        actions = if (canWrite) listOf(MenuItem("Excluir", icon = OrvyaIcon.delete, destructive = true) { deleting = c }) else emptyList(),
                    ) {
                        Text(c.name, style = Orvya.type.body, color = Orvya.colors.ink, modifier = Modifier.weight(1f))
                        StatusBadge(if (c.isActive) "Ativo" else "Inativo", if (c.isActive) StatusTone.SUCCESS else StatusTone.NEUTRAL)
                    }
                    RowDivider()
                }
            }
        }
    }
    OrvyaSheet(visible = creating, onDismiss = { creating = false }) { FinCostCenterFormScreen(null, lookups) }
    OrvyaSheet(item = editing, onDismiss = { editing = null }) { FinCostCenterFormScreen(it, lookups) }
    ConfirmDeleteDialog(
        visible = deleting != null, onDismiss = { deleting = null },
        title = deleting?.let { "Excluir o centro de custo \"${it.name}\"?" } ?: "Excluir o centro de custo?",
    ) { deleting?.let { c -> scope.launch { remove(c) } } }
}

@Composable
private fun FinCostCenterFormScreen(center: FinCostCenter?, lookups: FinLookups) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    var name by remember { mutableStateOf(center?.name ?: "") }
    var active by remember { mutableStateOf(center?.isActive ?: true) }

    suspend fun save() {
        val status = if (active) "ACTIVE" else "INACTIVE"
        val ok = runner.run {
            if (center != null) session.finService.updateCostCenter(center.id, name, status) else session.finService.createCostCenter(name, status)
        }
        if (!ok) return
        toasts.success(if (center == null) "O centro de custo foi adicionado." else "O centro de custo foi alterado.")
        lookups.load(session, force = true)
        dismiss()
    }

    PreventSheetDismiss(rememberFinDirty(name, active) || runner.isRunning)
    OrvyaScreen(
        title = if (center == null) "Adicionar centro de custo" else "Editar centro de custo",
        navigationIcon = NavIcon.Close("Cancelar") { if (!runner.isRunning) dismiss() },
        bottomBar = {
            BottomAction(if (center == null) "Adicionar centro de custo" else "Salvar", loading = runner.isRunning, testTag = "financial.salvar") { scope.launch { save() } }
        },
    ) {
        OrvyaForm {
            FinFormError(runner)
            FormSection {
                FinTextField("Nome", name, { name = it }, testTag = "financial.nome", error = runner.message("name"))
                FormToggle("Ativo", active, { active = it })
            }
        }
    }
}

// MARK: - Faturamento (administrador)

@Composable
private fun FinBillingSettingsScreen() {
    val session = LocalSession.current
    val access = rememberFinAccess()
    val loader = rememberLoader(Unit) { session.finService.billingSettings() }
    var editing by remember { mutableStateOf(false) }
    OrvyaScreen(
        title = "Faturamento",
        actions = {
            // Só para quem pode alterar (no somente leitura, o botão desabilitado não dizia o motivo).
            if (!access.readOnly) {
                TopBarIconButton(OrvyaIcon.edit, "Editar", Modifier.testTag("financial.editar"), enabled = loader.value != null) { editing = true }
            }
        },
    ) {
        RefreshBox(onRefresh = { loader.load() }) {
            OrvyaForm {
                when (val s = loader.state) {
                    is LoadState.Loaded -> {
                        val b = s.value
                        FormSection("Dados do faturamento") {
                            InfoRow("Próxima fatura", b.nextInvoiceNumber.toString())
                            b.taxes.forEach { t ->
                                InfoRow(t.name, "${FinFormat.pct(t.pct.raw)}% do valor bruto, mínimo de ${BR.money(t.minRetention.raw)}")
                            }
                            InfoRow("Simples Nacional", if (b.simplesNacional) "Sim, sem retenções" else "Não")
                        }
                    }
                    is LoadState.Failed -> Box(Modifier.fillMaxWidth().heightIn(min = 280.dp)) { ErrorStateView(s.error) { loader.load() } }
                    else -> FinLoadingRow()
                }
            }
        }
    }
    OrvyaSheet(visible = editing && loader.value != null, onDismiss = { editing = false }) {
        loader.value?.let { b -> FinBillingSettingsForm(b) { loader.set(it) } }
    }
}

private class TaxRow(val id: String = UUID.randomUUID().toString(), name: String, pct: String, min: String) {
    var name by mutableStateOf(name)
    var pct by mutableStateOf(pct)
    var min by mutableStateOf(min)
}

@Composable
private fun FinBillingSettingsForm(settings: FinBillingSettings, onSaved: (FinBillingSettings) -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    var next by remember { mutableStateOf(settings.nextInvoiceNumber.toString()) }
    val taxes = remember {
        mutableStateListOf<TaxRow>().apply {
            addAll(settings.taxes.map { TaxRow(name = it.name, pct = FinFormat.numberInput(it.pct.double), min = FinFormat.input(it.minRetention.raw)) })
        }
    }
    var simples by remember { mutableStateOf(settings.simplesNacional) }

    suspend fun save() {
        val rules = taxes.map {
            FinBillingTaxRule(it.name, FinFlex(FinFormat.number(it.pct)), FinFlex(BR.decimal(FinFormat.api(it.min) ?: "0").toDouble()))
        }
        val number = next.trim().toIntOrNull() ?: 0
        var saved: FinBillingSettings? = null
        val ok = runner.run { saved = session.finService.updateBillingSettings(number, rules, simples) }
        val s = saved
        if (!ok || s == null) return
        toasts.success("Dados do faturamento atualizados.")
        onSaved(s)
        dismiss()
    }

    PreventSheetDismiss(rememberFinDirty(next, simples, taxes.map { listOf(it.name, it.pct, it.min) }) || runner.isRunning)
    OrvyaScreen(
        title = "Faturamento",
        navigationIcon = NavIcon.Close("Cancelar") { if (!runner.isRunning) dismiss() },
        bottomBar = { BottomAction("Salvar", loading = runner.isRunning, testTag = "financial.salvar") { scope.launch { save() } } },
    ) {
        OrvyaForm {
            FinFormError(runner)
            FormSection {
                // Com o rótulo ao lado: preenchido, o campo mostrava só o número, sem dizer o que era.
                FinNumberField("Próxima fatura", next, { next = it }, "Próxima fatura", runner.message("nextInvoiceNumber"))
            }
            // Sem o deslizar do iPhone: cada retenção tem o seu "Remover retenção".
            FormSection("Retenções", footer = "Até 10 retenções.") {
                taxes.forEach { t ->
                    FinTextField("Nome (ex.: IRRF)", t.name, { t.name = it })
                    FinPercentField("Percentual", t.pct, { t.pct = it })
                    FinMoneyField("Retenção mínima", t.min, { t.min = it }, testTag = "financial.retencao")
                    FormButton("Remover retenção", destructive = true, icon = OrvyaIcon.delete) { taxes.remove(t) }
                }
                if (taxes.size < 10) {
                    Box(Modifier.padding(horizontal = 16.dp, vertical = 8.dp)) {
                        AddFieldButton("Adicionar retenção", icon = "plus") { taxes.add(TaxRow(name = "", pct = "", min = "")) }
                    }
                }
            }
            FormSection {
                FormToggle("Simples Nacional (sem retenções)", simples, { simples = it })
            }
        }
    }
}
