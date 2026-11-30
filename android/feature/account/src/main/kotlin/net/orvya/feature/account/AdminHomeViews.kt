package net.orvya.feature.account

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.RoundedCornerShape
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import net.orvya.core.nav.AppRoute
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.LocalNavigator
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.nav.TopBarIconButton
import net.orvya.core.nav.rememberDismiss
import net.orvya.core.nav.rememberRouteOpener
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.state.rememberActionRunner
import net.orvya.core.state.rememberLoader
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.theme.monospacedDigits
import net.orvya.core.theme.w
import net.orvya.core.ui.AddFieldButton
import net.orvya.core.ui.BannerView
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.DialogButton
import net.orvya.core.ui.DialogRole
import net.orvya.core.ui.EmptyStateView
import net.orvya.core.ui.FormButton
import net.orvya.core.ui.FormNavRow
import net.orvya.core.ui.FormPicker
import net.orvya.core.ui.FormRow
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.FormTextField
import net.orvya.core.ui.FormToggle
import net.orvya.core.ui.InfoRow
import net.orvya.core.ui.LabeledRow
import net.orvya.core.ui.LoaderView
import net.orvya.core.ui.MenuRow
import net.orvya.core.ui.OrvyaDialog
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.OrvyaIcon
import net.orvya.core.ui.ProgressSpinner
import net.orvya.core.ui.StatusBadge
import net.orvya.core.ui.sfIcon
import net.orvya.feature.account.data.AccountUF
import net.orvya.feature.account.data.OfficeAddress
import net.orvya.feature.account.data.OfficeAdminService
import net.orvya.feature.account.data.OfficeAiCredits
import net.orvya.feature.account.data.OfficeAiSettings
import net.orvya.feature.account.data.OfficeData
import net.orvya.feature.account.data.OfficeUpdate
import net.orvya.feature.account.data.ProfileRules
import net.orvya.kit.BR
import net.orvya.kit.OfficeAction
import net.orvya.kit.SaoPaulo
import net.orvya.kit.can
import net.orvya.kit.nilIfBlank

/**
 * Configurações do escritório (`/app/config/...`, só `admin.access`): Escritório, Acesso e o atalho para as Publicações, nas
 * mesmas linhas do Menu. Equipe, Tabelas, Feriados, Segurança e Modelos de documento saíram do app (decisão do dono do
 * produto); as telas continuam no código.
 */
@Composable
internal fun AdminHomeScreen() {
    val session = LocalSession.current
    val navigator = LocalNavigator.current
    val openRoute = rememberRouteOpener()
    val me = session.me
    OrvyaScreen(title = "Configurações") {
        if (me?.membership?.can(OfficeAction.ADMIN_ACCESS) != true) {
            EmptyStateView("Acesso restrito", "Somente administradores do escritório acessam esta área.", icon = "lock")
        } else {
            // Mesmas linhas do Menu: ícone cinza de 28 dp e o nome em peso médio.
            LazyColumn(Modifier.fillMaxSize().background(Orvya.colors.canvas).padding(horizontal = OrvyaLayout.margin).testTag("account.lista")) {
                if (me.isReadOnly) {
                    item {
                        BannerView(
                            "O escritório está em modo somente leitura: as alterações ficam bloqueadas até a regularização.",
                            tone = StatusTone.WARNING,
                            icon = "lock",
                            modifier = Modifier.padding(vertical = 8.dp),
                        )
                    }
                }
                item { MenuRow("Escritório", "building.2", Modifier.testTag("admin.office")) { navigator.push { AdminOfficeView() } } }
                item { MenuRow("Acesso", "person.badge.key", Modifier.testTag("admin.access")) { navigator.push { AdminAccessView() } } }
                if (me.feature("publications")) {
                    item { MenuSectionTitle("Outras configurações") }
                    item { MenuRow("Publicações", "newspaper", Modifier.testTag("admin.publications")) { openRoute(AppRoute.Module("publications")) } }
                }
                item { Spacer(Modifier.padding(bottom = 24.dp)) }
            }
        }
    }
}

/** Título de grupo das linhas do Menu e das Configurações. */
@Composable
internal fun MenuSectionTitle(title: String) {
    Text(
        title,
        style = Orvya.type.footnote.w(FontWeight.Medium),
        color = Orvya.colors.graphite,
        modifier = Modifier.fillMaxWidth().padding(top = 24.dp, bottom = 4.dp).semantics { heading() },
    )
}

// MARK: - Escritório

private enum class Danger { FINANCIAL, ACCOUNT }

@Composable
internal fun AdminOfficeView() {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val context = LocalContext.current
    val navigator = LocalNavigator.current
    val scope = rememberCoroutineScope()
    val service = remember(session.client) { OfficeAdminService(session.client) }
    val readOnly = session.me?.isReadOnly == true
    val runner = rememberActionRunner()
    var editing by remember { mutableStateOf(false) }
    var danger by remember { mutableStateOf<Danger?>(null) }
    var confirmRemoveLogo by remember { mutableStateOf(false) }
    var logoVersion by remember { mutableIntStateOf(0) }
    var ai by remember { mutableStateOf<OfficeAiSettings?>(null) }
    val loader = rememberLoader(Unit) { service.office() }
    LaunchedEffect(Unit) {
        if (session.me?.flag("aiAnalysisSetup") == true) {
            ai = try {
                service.aiSettings()
            } catch (e: CancellationException) {
                throw e
            } catch (_: Throwable) {
                null
            }
        }
    }
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
        if (uri == null) return@rememberLauncherForActivityResult
        scope.launch {
            val data = jpegFromUri(context, uri, 1024 * 1024, maxSide = 1200)
            if (data == null) {
                toasts.error("Escolha uma imagem PNG, JPG ou GIF de até 1 MB.")
                return@launch
            }
            val ok = runner.perform(toasts, "Logotipo atualizado.") { service.uploadLogo(data, "logotipo.jpg", "image/jpeg") }
            if (ok) {
                logoVersion += 1
                loader.load()
            }
        }
    }

    OrvyaScreen(
        title = "Escritório",
        actions = if (loader.value != null) ({
            TopBarIconButton(OrvyaIcon.edit, "Editar", Modifier.testTag("admin.office.edit"), enabled = !readOnly) { editing = true }
        }) else null,
    ) {
        LoaderView(loader) { o ->
            OrvyaForm {
                FormSection("Dados do escritório") {
                    InfoRow("Nome", o.name)
                    InfoRow("E-mail", o.email)
                    InfoRow("Telefone", o.phone?.let { BR.phone(it) })
                    InfoRow("Endereço", o.address?.summary)
                    InfoRow("Site", o.website)
                    InfoRow("CPF/CNPJ", o.document?.let { BR.document(it) })
                    InfoRow("CCM", o.ccm)
                    InfoRow("OAB", o.oabNumber)
                    InfoRow("Área de atuação", (o.practiceAreas ?: emptyList()).joinToString(", "))
                    o.deadlineRecessSuspension?.let { s ->
                        InfoRow("Prazos no fim do ano", if (s) "Suspensos de 20/12 a 20/01" else "Correm normalmente")
                    }
                }
                o.hasLogo?.let { hasLogo ->
                    FormSection("Logotipo", footer = "Entra no lugar de \${Logo_escritório} nos modelos em Word. PNG, JPG ou GIF de até 1 MB.") {
                        FormRow {
                            Box(Modifier.weight(1f), contentAlignment = Alignment.Center) {
                                if (hasLogo) {
                                    val image = rememberApiImage("logo:${o.id}:$logoVersion") { service.logo() }
                                    if (image != null) {
                                        Image(
                                            image,
                                            contentDescription = "Logotipo do escritório",
                                            contentScale = ContentScale.Fit,
                                            modifier = Modifier.heightIn(max = 96.dp).background(Color.White, RoundedCornerShape(6.dp)),
                                        )
                                    } else {
                                        ProgressSpinner()
                                    }
                                } else {
                                    Icon(sfIcon("photo"), contentDescription = "Sem logotipo", tint = Orvya.colors.graphite, modifier = Modifier.size(32.dp))
                                }
                            }
                        }
                        Box(Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 8.dp)) {
                            AddFieldButton(
                                if (hasLogo) "Trocar logotipo" else "Enviar logotipo",
                                icon = "square.and.arrow.up",
                                enabled = !readOnly && !runner.isRunning,
                            ) { picker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) }
                        }
                        if (hasLogo) {
                            FormButton("Remover", destructive = true, icon = OrvyaIcon.delete, enabled = !readOnly && !runner.isRunning) { confirmRemoveLogo = true }
                        }
                    }
                }
                val aiSettings = ai
                if (session.me?.flag("aiAnalysisSetup") == true && aiSettings != null) {
                    FormSection("Análise com IA") {
                        FormText(
                            "Incluída no plano. Ao pedir uma análise, os dados são enviados para ${aiSettings.providerText}. Confira o resultado antes de usá-lo.",
                            style = Orvya.type.footnote,
                        )
                    }
                }
                if (session.me?.flag("aiCredits") == true) {
                    FormSection {
                        FormNavRow("Créditos de IA", icon = "sparkles") { navigator.push { AdminAiCreditsView() } }
                    }
                }
                FormSection("Zona de perigo") {
                    DangerRow("Limpar dados do financeiro", "Exclui lançamentos, transferências e faturas. Contas e categorias ficam.", !readOnly && !runner.isRunning) {
                        danger = Danger.FINANCIAL
                    }
                    DangerRow("Limpar toda a conta", "Exclui processos, contatos, atividades, documentos e financeiro. Usuários e configurações ficam.", !readOnly && !runner.isRunning) {
                        danger = Danger.ACCOUNT
                    }
                }
            }
        }
    }
    loader.value?.let { o ->
        OrvyaSheet(visible = editing, onDismiss = { editing = false }) {
            AdminOfficeFormSheet(o) { loader.set(it) }
        }
        OrvyaSheet(item = danger, onDismiss = { danger = null }) { d ->
            when (d) {
                Danger.FINANCIAL -> AccountTypeToConfirmSheet(
                    title = "Limpar dados do financeiro",
                    message = "Esta ação é irreversível e será registrada na auditoria.",
                    warning = "Todos os lançamentos, transferências e faturas serão excluídos.",
                    expected = "LIMPAR",
                    confirmLabel = "Limpar dados",
                    onDone = { danger = null },
                ) { runner.perform(toasts, "Os dados do financeiro foram removidos.") { service.cleanupFinancial() } }
                Danger.ACCOUNT -> AccountTypeToConfirmSheet(
                    title = "Limpeza de conta",
                    message = "Todas as informações do escritório serão excluídas definitivamente. Esta ação é irreversível e será registrada na auditoria.",
                    warning = "Recomendamos exportar seus dados antes de continuar.",
                    expected = o.name,
                    confirmLabel = "Excluir todas as informações",
                    onDone = { danger = null },
                ) { runner.perform(toasts, "A limpeza da conta foi concluída.") { service.cleanupAccount(o.name) } }
            }
        }
    }
    OrvyaDialog(
        visible = confirmRemoveLogo,
        onDismiss = { confirmRemoveLogo = false },
        title = "Remover logotipo",
        message = "Os próximos documentos saem sem o logotipo. Os já gerados não mudam.",
        buttons = listOf(
            DialogButton("Remover", DialogRole.DESTRUCTIVE) {
                scope.launch {
                    val ok = runner.perform(toasts, "Logotipo removido.") { service.removeLogo() }
                    if (ok) loader.load()
                }
            },
            DialogButton("Cancelar", DialogRole.CANCEL),
        ),
    )
}

/** Ação destrutiva como linha simples (texto vermelho), com a explicação logo abaixo. */
@Composable
private fun DangerRow(button: String, detail: String, enabled: Boolean, onClick: () -> Unit) {
    FormRow(onClick = onClick, enabled = enabled) {
        Column(Modifier.weight(1f)) {
            Text(button, style = Orvya.type.body, color = if (enabled) Orvya.colors.statusDanger else Orvya.colors.graphite)
            Text(detail, style = Orvya.type.footnote, color = Orvya.colors.graphite)
        }
    }
}

/** Editar dados do escritório (`PUT /office`), com o endereço pela ViaCEP. */
@Composable
internal fun AdminOfficeFormSheet(office: OfficeData, onSaved: (OfficeData) -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    val initial = office.address ?: OfficeAddress()
    var name by remember { mutableStateOf(office.name) }
    var document by remember { mutableStateOf(office.document?.let { BR.document(it) } ?: "") }
    var oab by remember { mutableStateOf(office.oabNumber ?: "") }
    var ccm by remember { mutableStateOf(office.ccm ?: "") }
    var phone by remember { mutableStateOf(office.phone ?: "") }
    var email by remember { mutableStateOf(office.email ?: "") }
    var website by remember { mutableStateOf(office.website ?: "") }
    var areas by remember { mutableStateOf((office.practiceAreas ?: emptyList()).joinToString(", ")) }
    var suspension by remember { mutableStateOf(office.deadlineRecessSuspension ?: true) }
    var zip by remember { mutableStateOf(initial.zipCode ?: "") }
    var street by remember { mutableStateOf(initial.street ?: "") }
    var number by remember { mutableStateOf(initial.number ?: "") }
    var district by remember { mutableStateOf(initial.district ?: "") }
    var complement by remember { mutableStateOf(initial.complement ?: "") }
    var city by remember { mutableStateOf(initial.city ?: "") }
    var state by remember { mutableStateOf(initial.state ?: "") }
    var country by remember { mutableStateOf(initial.country.nilIfBlank ?: "Brasil") }

    LaunchedEffect(zip) {
        val cep = zip
        val r = AccountViaCep.lookup(cep) ?: return@LaunchedEffect
        if (zip.filter { it.isDigit() } != cep.filter { it.isDigit() }) return@LaunchedEffect
        if (street.isBlank()) street = r.street
        if (district.isBlank()) district = r.district
        if (city.isBlank()) city = r.city
        if (state.isBlank()) state = r.state
    }

    OrvyaScreen(
        title = "Editar escritório",
        // Salvar fixo embaixo, sempre à mão (sobe com o teclado).
        bottomBar = {
            BottomAction("Salvar", enabled = name.trim().length >= 2, loading = runner.isRunning, testTag = "account.salvar") {
                val hasAddress = listOf(zip, street, number, district, complement, city, state).any { it.isNotBlank() }
                val address = OfficeAddress(
                    type = "BUSINESS", zipCode = zip.nilIfBlank, street = street.nilIfBlank, number = number.nilIfBlank, district = district.nilIfBlank,
                    complement = complement.nilIfBlank, city = city.nilIfBlank, state = state.nilIfBlank, country = country.nilIfBlank,
                )
                val input = OfficeUpdate(
                    name = name.trim(), document = document.filter { it.isDigit() }.nilIfBlank, oabNumber = oab.nilIfBlank, ccm = ccm.nilIfBlank,
                    email = email.nilIfBlank, phone = phone.nilIfBlank, website = website.nilIfBlank, address = if (hasAddress) address else null,
                    practiceAreas = OfficeUpdate.areas(areas),
                    deadlineRecessSuspension = if (office.deadlineRecessSuspension == null) null else suspension,
                )
                scope.launch {
                    val ok = runner.perform(toasts, "Dados do escritório atualizados.") {
                        onSaved(OfficeAdminService(session.client).updateOffice(input))
                    }
                    if (ok) {
                        session.refresh()
                        dismiss()
                    }
                }
            }
        },
    ) {
        OrvyaForm {
            FormSection {
                FormTextField("Nome", name, { name = it }, Modifier.testTag("admin.office.name"), error = runner.message("name"))
                FormTextField("CPF/CNPJ", document, { document = it }, keyboardType = KeyboardType.Number, error = runner.message("document"))
                FormTextField("OAB", oab, { oab = it }, error = runner.message("oabNumber"))
                FormTextField("CCM", ccm, { ccm = it }, error = runner.message("ccm"))
                FormTextField("Telefone", phone, { phone = it }, keyboardType = KeyboardType.Phone, error = runner.message("phone"))
                FormTextField("E-mail", email, { email = it }, keyboardType = KeyboardType.Email, capitalization = KeyboardCapitalization.None, error = runner.message("email"))
                FormTextField("Site", website, { website = it }, keyboardType = KeyboardType.Uri, capitalization = KeyboardCapitalization.None, error = runner.message("website"))
                FormTextField("Área de atuação (separadas por vírgula)", areas, { areas = it })
                if (office.deadlineRecessSuspension != null) {
                    FormToggle("Suspender prazos de 20/12 a 20/01 (CPC, art. 220)", suspension, { suspension = it })
                }
            }
            FormSection("Endereço") {
                FormTextField("CEP", zip, { zip = it }, keyboardType = KeyboardType.Number, error = runner.message("address.zipCode"))
                FormTextField("Rua", street, { street = it }, error = runner.message("address.street"))
                FormTextField("Número", number, { number = it }, error = runner.message("address.number"))
                FormTextField("Bairro", district, { district = it }, error = runner.message("address.district"))
                FormTextField("Complemento", complement, { complement = it }, error = runner.message("address.complement"))
                FormTextField("Cidade", city, { city = it }, error = runner.message("address.city"))
                FormPicker("Estado", listOf(ChoiceOption("", "UF")) + AccountUF.all.map { ChoiceOption(it, it) }, state, { state = it })
                runner.message("address.state")?.let { FormText(it, color = Orvya.colors.statusDanger, style = Orvya.type.footnote) }
                FormTextField("País", country, { country = it }, error = runner.message("address.country"))
            }
        }
    }
}

// MARK: - Créditos de IA (consulta)

/** Saldo, origem dos créditos, custo de cada tarefa e extrato. A compra de pacotes não entra no app (regra das lojas). */
@Composable
internal fun AdminAiCreditsView() {
    val session = LocalSession.current
    val loader = rememberLoader(Unit) { OfficeAdminService(session.client).aiCredits() }
    val tz = session.me?.timeZone ?: SaoPaulo
    OrvyaScreen(title = "Créditos de IA") {
        LoaderView(loader) { s ->
            if (!s.active) {
                OrvyaForm { EmptyStateView("Créditos de IA desligados", "A análise com IA do escritório não usa créditos.", icon = "sparkles") }
            } else {
                OrvyaForm {
                    FormSection(footer = if ((s.balance ?: 0) == 0) "O escritório está sem créditos. A franquia do plano renova na data indicada." else null) {
                        LabeledRow("Saldo", OfficeAiCredits.credits(s.balance ?: 0))
                        LabeledRow(
                            "Franquia do plano",
                            s.monthly?.let { "${OfficeAiCredits.credits(it)} por mês${s.planName?.let { n -> " ($n)" } ?: ""}, renova em ${BR.date(s.renewsAt, tz)}" }
                                ?: "Sem franquia mensal",
                        )
                        LabeledRow("Usados neste mês", OfficeAiCredits.credits(s.usedThisMonth ?: 0))
                    }
                    val buckets = s.buckets ?: emptyList()
                    if (buckets.isNotEmpty()) {
                        FormSection("De onde vêm os créditos", footer = "O uso começa pelos créditos que vencem antes. A franquia do mês não acumula.") {
                            buckets.forEach { b ->
                                FormRow {
                                    Column(Modifier.weight(1f)) {
                                        val note = b.note.nilIfBlank
                                        Text(b.sourceLabel + if (note != null && b.source != "PLAN") " · $note" else "", style = Orvya.type.body, color = Orvya.colors.ink)
                                        Text(
                                            "${BR.integer(b.remaining)} de ${OfficeAiCredits.credits(b.amount)}${b.expiresAt?.let { " · vence em ${BR.dateTime(it, tz)}" } ?: ""}",
                                            style = Orvya.type.caption,
                                            color = Orvya.colors.graphite,
                                        )
                                    }
                                }
                            }
                        }
                    }
                    val costs = s.costs ?: emptyList()
                    if (costs.isNotEmpty()) {
                        FormSection(
                            "Quanto cada tarefa usa",
                            footer = "A análise reaproveitada (o mesmo item, sem mudança) não usa créditos de novo. A que não termina devolve os créditos.",
                        ) {
                            costs.forEach { c -> LabeledRow(c.label, c.text) }
                        }
                    }
                    val movements = s.movements ?: emptyList()
                    if (movements.isNotEmpty()) {
                        FormSection("Extrato") {
                            movements.forEach { m ->
                                FormRow(Modifier.semantics(mergeDescendants = true) {}) {
                                    Column(Modifier.weight(1f)) {
                                        Text(m.kindLabel + (m.taskLabel?.let { " · $it" } ?: ""), style = Orvya.type.subheadline.w(FontWeight.SemiBold), color = Orvya.colors.ink)
                                        val sub = listOfNotNull(if (m.kind != "DEBIT") m.note.nilIfBlank else null, m.userName.nilIfBlank).joinToString(" · ")
                                        if (sub.isNotEmpty()) Text(sub, style = Orvya.type.caption, color = Orvya.colors.graphite)
                                        Text(BR.dateTime(m.createdAt, tz), style = Orvya.type.caption, color = Orvya.colors.graphite)
                                    }
                                    Text(
                                        if (m.amount > 0) "+${m.amount}" else "${m.amount}",
                                        style = Orvya.type.body.monospacedDigits(),
                                        color = if (m.amount < 0) Orvya.colors.statusDanger else Orvya.colors.statusSuccess,
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Segurança do escritório

/** Sessões abertas dos membros e "Encerrar as sessões de todos" (menos a sua). */
@Composable
internal fun AdminSecurityView() {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    var confirm by remember { mutableStateOf(false) }
    val loader = rememberLoader(Unit) { OfficeAdminService(session.client).officeSessions() }
    OrvyaScreen(title = "Segurança") {
        LoaderView(loader) { sessions ->
            OrvyaForm {
                FormSection(footer = "Encerra as sessões de todos os usuários do escritório, menos a sua. Cada pessoa precisa entrar de novo.") {
                    FormButton(
                        "Encerrar as sessões de todos",
                        Modifier.testTag("admin.logoutAll"),
                        destructive = true,
                        icon = "rectangle.portrait.and.arrow.right",
                        enabled = !runner.isRunning,
                    ) { confirm = true }
                }
                FormSection("Sessões ativas (${sessions.size})") {
                    if (sessions.isEmpty()) FormText("Nenhuma sessão ativa.", color = Orvya.colors.graphite)
                    sessions.forEach { s ->
                        FormRow(Modifier.semantics(mergeDescendants = true) {}) {
                            Column(Modifier.weight(1f)) {
                                Row(verticalAlignment = Alignment.CenterVertically) {
                                    Text(s.userName ?: s.email ?: "—", style = Orvya.type.subheadline.w(FontWeight.SemiBold), color = Orvya.colors.ink, maxLines = 1, modifier = Modifier.weight(1f, fill = false))
                                    if (s.current) {
                                        Spacer(Modifier.width(8.dp))
                                        StatusBadge("Sessão atual", StatusTone.SUCCESS)
                                    }
                                }
                                Text(ProfileRules.describeUserAgent(s.userAgent), style = Orvya.type.caption, color = Orvya.colors.ink)
                                Text("${s.ip ?: "IP desconhecido"} · último acesso ${BR.relative(s.lastSeenAt)}", style = Orvya.type.caption, color = Orvya.colors.graphite)
                            }
                        }
                    }
                }
            }
        }
    }
    OrvyaDialog(
        visible = confirm,
        onDismiss = { confirm = false },
        title = "Encerrar as sessões de todos?",
        message = "Os usuários precisarão entrar de novo em todos os aparelhos.",
        buttons = listOf(
            DialogButton("Encerrar sessões", DialogRole.DESTRUCTIVE) {
                scope.launch {
                    var revoked = 0
                    val ok = runner.run { revoked = OfficeAdminService(session.client).logoutAll() }
                    if (ok) toasts.success(if (revoked == 1) "1 sessão encerrada." else "$revoked sessões encerradas.") else runner.error?.let { toasts.error(it) }
                    loader.load()
                }
            },
            DialogButton("Cancelar", DialogRole.CANCEL),
        ),
    )
}
