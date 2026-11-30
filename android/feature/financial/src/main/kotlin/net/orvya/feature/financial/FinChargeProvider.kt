package net.orvya.feature.financial

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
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
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import net.orvya.core.files.FilePreviewOverlay
import net.orvya.core.files.readPickedFile
import net.orvya.core.files.rememberFilePreviewer
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.BottomSecondaryAction
import net.orvya.core.nav.LocalNavigator
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.PreventSheetDismiss
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.nav.ScreenSearch
import net.orvya.core.nav.TopBarMenuButton
import net.orvya.core.nav.rememberDismiss
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.state.LoadState
import net.orvya.core.state.rememberActionRunner
import net.orvya.core.state.rememberLoader
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.theme.monospacedDigits
import net.orvya.core.ui.AddFieldButton
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.DialogButton
import net.orvya.core.ui.DialogRole
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.FormButton
import net.orvya.core.ui.FormNavRow
import net.orvya.core.ui.FormPicker
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.FormToggle
import net.orvya.core.ui.InfoRow
import net.orvya.core.ui.ListRow
import net.orvya.core.ui.LoadingStateView
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.OrvyaDialog
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.RefreshBox
import net.orvya.core.ui.RowDivider
import net.orvya.core.ui.SectionHeader
import net.orvya.core.ui.sfIcon
import net.orvya.feature.financial.data.FinChargeCredentials
import net.orvya.feature.financial.data.FinChargeDiscount
import net.orvya.feature.financial.data.FinChargeLabels
import net.orvya.feature.financial.data.FinChargePeriod
import net.orvya.feature.financial.data.FinChargeProvider
import net.orvya.feature.financial.data.FinChargeSettings
import net.orvya.feature.financial.data.FinChargeTestResult
import net.orvya.feature.financial.data.FinEfiCertificate
import net.orvya.feature.financial.data.FinEfiProbe
import net.orvya.feature.financial.data.FinEfiStatement
import net.orvya.feature.financial.data.FinEfiStatementLine
import net.orvya.feature.financial.data.FinFlex
import net.orvya.feature.financial.data.FinUpload
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.SaoPaulo
import net.orvya.kit.parseLocalDate
import net.orvya.kit.userMessage

/** Linha com ícone de resultado (verde ou vermelho). */
@Composable
internal fun FinResultLine(text: String, ok: Boolean, description: String? = null) {
    val color = if (ok) Orvya.colors.statusSuccess else Orvya.colors.statusDanger
    Row(
        Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 10.dp)
            .then(if (description != null) Modifier.semantics { contentDescription = description } else Modifier),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(sfIcon(if (ok) "checkmark" else "xmark"), contentDescription = null, tint = color, modifier = Modifier.size(18.dp))
        Spacer(Modifier.width(8.dp))
        Text(text, style = Orvya.type.body, color = color)
    }
    RowDivider()
}

/**
 * Credenciamento do provedor de cobrança da conta (Asaas: chave de API e webhook; Efí: Client_Id/Client_Secret), padrões
 * de cobrança, certificado da API Pix da Efí e o saldo/extrato. Leitura com o financeiro; escrita só administrador.
 */
@Composable
internal fun FinChargeProviderScreen(accountId: String) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val access = rememberFinAccess()
    val navigator = LocalNavigator.current
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    val loader = rememberLoader(accountId, autoLoad = false) { session.finCharges.provider(accountId) }
    var provider by remember { mutableStateOf("ASAAS") }
    var env by remember { mutableStateOf("SANDBOX") }
    var apiKey by remember { mutableStateOf("") }
    var clientId by remember { mutableStateOf("") }
    var clientSecret by remember { mutableStateOf("") }
    var test by remember { mutableStateOf<FinChargeTestResult?>(null) }
    var replacing by remember { mutableStateOf(false) }
    var manual by remember { mutableStateOf<FinChargeProvider.Webhook.Manual?>(null) }
    var confirmDisconnect by remember { mutableStateOf(false) }
    var hydrated by remember { mutableStateOf(false) }
    // Salvando o credenciamento ou os padrões (o indicador vai só no botão de baixo, e não no "Testar conexão").
    var saving by remember { mutableStateOf(false) }
    var fine by remember { mutableStateOf("2") }
    var interest by remember { mutableStateOf("1") }
    var hasDiscount by remember { mutableStateOf(false) }
    var discountValue by remember { mutableStateOf("5") }
    var discountType by remember { mutableStateOf("PERCENTAGE") }
    var discountDays by remember { mutableStateOf("0") }
    var instructions by remember { mutableStateOf("") }
    var notifyPayer by remember { mutableStateOf(false) }
    var registerFees by remember { mutableStateOf(true) }
    var daysToWriteOff by remember { mutableStateOf("") }

    val canEdit = access.financial && access.admin && !access.readOnly
    val efi = provider == "EFI"
    val label = FinChargeLabels.provider(provider)

    val keyProblem: String? = when {
        apiKey.isEmpty() -> null
        apiKey.contains(" ") -> "A chave não pode conter espaços."
        env == "SANDBOX" && apiKey.startsWith("\$aact_prod_") -> "Chave de produção usada no ambiente Sandbox."
        env == "PRODUCTION" && apiKey.startsWith("\$aact_hmlg_") -> "Chave de Sandbox usada no ambiente de Produção."
        else -> null
    }
    val credentialsFilled = when {
        env == "SIMULATED" -> true
        efi -> clientId.isNotEmpty() && clientSecret.isNotEmpty() && !clientId.contains(" ") && !clientSecret.contains(" ")
        else -> apiKey.isNotEmpty() && keyProblem == null
    }

    fun statusLabel(s: String?): String {
        if (s == null) return "—"
        if (efi) return mapOf("ACTIVE" to "Ativa", "ERROR" to "Erro na integração")[s] ?: s
        return mapOf("ACTIVE" to "Webhook ativo", "WEBHOOK_PENDING" to "Webhook pendente de cadastro manual", "ERROR" to "Erro na integração")[s] ?: s
    }

    fun clearSecrets() {
        apiKey = ""
        clientId = ""
        clientSecret = ""
        test = null
    }

    fun currentSettings(): FinChargeSettings {
        val discount = if (hasDiscount) {
            FinChargeDiscount(
                FinFlex(if (discountType == "FIXED") BR.decimal(FinFormat.api(discountValue) ?: "0").toDouble() else FinFormat.number(discountValue)),
                discountType, discountDays.toIntOrNull() ?: 0,
            )
        } else {
            null
        }
        return FinChargeSettings(
            FinFlex(FinFormat.number(fine)), FinFlex(FinFormat.number(interest)), discount, instructions.trim().ifEmpty { null },
            notifyPayer, registerFees, if (daysToWriteOff.isEmpty()) null else daysToWriteOff.toIntOrNull(),
        )
    }

    fun credentials(withSettings: Boolean): FinChargeCredentials {
        val settings = if (withSettings) currentSettings() else null
        return when {
            env == "SIMULATED" -> FinChargeCredentials(provider, env, settings = settings)
            efi -> FinChargeCredentials(provider, env, clientId = clientId.trim(), clientSecret = clientSecret.trim(), settings = settings)
            else -> FinChargeCredentials(provider, env, apiKey = apiKey.trim(), settings = settings)
        }
    }

    fun hydrate(data: FinChargeProvider) {
        data.provider?.let { provider = it }
        val e = data.environment
        if (e != null) env = e else if (data.simulatedAvailable == true) env = "SIMULATED"
        data.settings?.let { s ->
            fine = FinFormat.numberInput(s.finePct?.double ?: 2.0)
            interest = FinFormat.numberInput(s.interestPct?.double ?: 1.0)
            hasDiscount = s.discount != null
            s.discount?.let { d ->
                discountType = d.type ?: "PERCENTAGE"
                discountValue = if (discountType == "FIXED") FinFormat.input(d.value?.raw) else FinFormat.numberInput(d.value?.double)
                discountDays = (d.dueDateLimitDays ?: 0).toString()
            }
            instructions = s.instructions ?: ""
            notifyPayer = s.notifyPayer ?: false
            registerFees = s.registerFees ?: true
            daysToWriteOff = s.daysToWriteOff?.toString() ?: ""
        }
    }

    suspend fun load() {
        loader.load()
        val data = loader.value
        if (data != null && !hydrated) {
            hydrated = true
            hydrate(data)
        }
    }
    LaunchedEffect(Unit) { load() }

    suspend fun runTest() {
        val creds = credentials(false)
        var result: FinChargeTestResult? = null
        val ok = runner.run { result = session.finCharges.testProvider(accountId, creds) }
        val r = result
        if (ok && r != null) {
            test = r
            if (r.ok) toasts.success("Conexão validada.") else toasts.error(r.error ?: "Não foi possível validar a conexão.")
        } else {
            runner.error?.let { e -> test = FinChargeTestResult(false, error = e.userMessage, code = e.code) }
        }
    }

    suspend fun connect() {
        saving = true
        try {
            val creds = credentials(true)
            var result: FinChargeProvider? = null
            val ok = runner.run { result = session.finCharges.connectProvider(accountId, creds) }
            val r = result
            if (!ok || r == null) return
            loader.set(r)
            clearSecrets()
            replacing = false
            r.webhook?.manualSetup?.let { manual = it }
            when {
                r.provider == "EFI" -> toasts.success("Credencial salva. As cobranças da Efí já podem ser emitidas.")
                r.status == "ACTIVE" -> toasts.success("Credencial salva e webhook ativo.")
                else -> toasts.info("Credencial salva. O webhook ainda precisa ser ativado.")
            }
        } finally {
            saving = false
        }
    }

    suspend fun saveSettings() {
        saving = true
        try {
            val settings = currentSettings()
            var result: FinChargeProvider? = null
            val ok = runner.run { result = session.finCharges.updateProviderSettings(accountId, settings) }
            val r = result
            if (!ok || r == null) return
            loader.set(r)
            toasts.success("Padrões de cobrança salvos.")
        } finally {
            saving = false
        }
    }

    suspend fun verify() {
        var status: String? = null
        val ok = runner.run { status = session.finCharges.verifyWebhook(accountId) }
        if (!ok) return
        if (status == "ACTIVE") toasts.success("Webhook encontrado e ativo.") else toasts.info("Webhook ainda não encontrado no Asaas.")
        load()
    }

    suspend fun disconnect() {
        val ok = runner.run { session.finCharges.disconnectProvider(accountId) }
        if (!ok) return
        toasts.success("Credenciamento removido.")
        hydrated = false
        load()
    }

    val data = loader.value
    val showWizard = data != null && (!data.enabled || replacing)
    PreventSheetDismiss(runner.isRunning || saving || apiKey.isNotEmpty() || clientId.isNotEmpty() || clientSecret.isNotEmpty())
    OrvyaScreen(
        title = "Credenciamento",
        bottomBar = if (data != null && canEdit) {
            {
                // Ação principal fixa embaixo: no credenciamento, "Salvar credenciamento" (e "Cancelar troca" ao trocar a
                // credencial); com a conta credenciada, "Salvar padrões".
                if (showWizard) {
                    if (replacing) {
                        BottomSecondaryAction("Cancelar troca") {
                            replacing = false
                            clearSecrets()
                        }
                    }
                    BottomAction(
                        "Salvar credenciamento",
                        enabled = (env == "SIMULATED" || (test?.ok == true && credentialsFilled)) && !runner.isRunning,
                        loading = saving, testTag = "financial.credenciar",
                    ) { scope.launch { connect() } }
                } else {
                    BottomAction("Salvar padrões", enabled = !runner.isRunning, loading = saving, testTag = "financial.salvar") { scope.launch { saveSettings() } }
                }
            }
        } else {
            null
        },
    ) {
        when (val s = loader.state) {
            is LoadState.Loaded -> RefreshBox(onRefresh = { load() }) {
                val d = s.value
                OrvyaForm {
                    d.accountName?.let { FormSection { InfoRow("Conta financeira", it) } }
                    FinFormError(runner)
                    if (d.enabled && !replacing) {
                        FormSection("Conta credenciada no $label") {
                            InfoRow("Provedor", label)
                            InfoRow("Ambiente", FinChargeLabels.environment(provider, d.environment))
                            InfoRow(if (efi) "Client_Id" else "Chave de API", if (d.environment == "SIMULATED") "Não se aplica (modo simulado)" else d.keyMasked)
                            if (!efi) InfoRow("Wallet", d.walletId)
                            InfoRow("Situação", statusLabel(d.status))
                            InfoRow("Credenciada em", BR.dateTime(d.credentialedAt, access.timeZone))
                            InfoRow("Último evento recebido", d.lastEventAt?.let { BR.dateTime(it, access.timeZone) } ?: "Nenhum evento recebido ainda")
                            if (d.environment == "SIMULATED") {
                                FinBanner("Modo simulado: os boletos e Pix emitidos são fictícios e o pagamento pode ser simulado na própria cobrança.", StatusTone.INFO, "info")
                            }
                            if (canEdit) {
                                FormButton(if (efi) "Trocar credenciais" else "Trocar chave") {
                                    replacing = true
                                    test = null
                                }
                                FormButton("Remover credenciamento", destructive = true) { confirmDisconnect = true }
                            }
                        }
                        if (efi && d.environment != "SIMULATED") FinEfiCertificateSection(accountId, canEdit)
                        if (efi) {
                            FormSection {
                                FormNavRow("Saldo e extrato da conta Efí", icon = "list.bullet.rectangle.portrait") { navigator.push { FinEfiStatementScreen(accountId) } }
                            }
                        }
                    }
                    if (showWizard) {
                        FormSection("1. Conta $label") {
                            if (!d.enabled) {
                                FinSegmented(listOf(ChoiceOption("ASAAS", "Asaas"), ChoiceOption("EFI", "Efí Bank")), provider, enabled = canEdit) {
                                    if (it != provider) {
                                        provider = it
                                        clearSecrets()
                                    }
                                }
                            }
                            val envs = buildList {
                                add(ChoiceOption("PRODUCTION", "Produção"))
                                add(ChoiceOption("SANDBOX", if (efi) "Homologação (testes)" else "Sandbox (testes)"))
                                if (d.simulatedAvailable == true) add(ChoiceOption("SIMULATED", "Simulado (demonstração)"))
                            }
                            FormPicker("Ambiente", envs, env, {
                                env = it
                                test = null
                            }, enabled = canEdit)
                            when {
                                env == "SIMULATED" -> FinNote("A plataforma está em modo de demonstração: cobranças fictícias, sem credencial do $label.")
                                efi -> {
                                    FinTextField("Client_Id", clientId, {
                                        clientId = it
                                        test = null
                                    }, enabled = canEdit, autoCorrect = false, keyboardType = androidx.compose.ui.text.input.KeyboardType.Ascii)
                                    FinFieldError(runner.message("clientId") ?: if (clientId.contains(" ")) "Não pode conter espaços." else null)
                                    FinTextField("Client_Secret", clientSecret, {
                                        clientSecret = it
                                        test = null
                                    }, enabled = canEdit, secure = true)
                                    FinFieldError(runner.message("clientSecret"))
                                    FinNote(
                                        "Na conta Efí: API › Aplicações › sua aplicação (credenciais de ${if (env == "PRODUCTION") "produção" else "homologação"}), " +
                                            "com os escopos da API Cobranças. Para o boleto sair com QR Code Pix (Bolix), ative o Bolix nas configurações de boletos da conta Efí.",
                                    )
                                }
                                else -> {
                                    FinTextField("Chave de API", apiKey, {
                                        apiKey = it
                                        test = null
                                    }, enabled = canEdit, secure = true)
                                    FinFieldError(runner.message("apiKey") ?: keyProblem)
                                    FinNote("No Asaas: Integrações › Chaves de API. A chave começa com ${if (env == "PRODUCTION") "\$aact_prod_" else "\$aact_hmlg_"}.")
                                }
                            }
                        }
                        if (env != "SIMULATED") {
                            // O "Salvar credenciamento" fica embaixo e só libera depois do teste.
                            FormSection("2. Testar conexão", footer = if (canEdit && test?.ok != true) "Teste a conexão antes de salvar." else null) {
                                FormButton("Testar conexão", enabled = canEdit && credentialsFilled && !runner.isRunning) { scope.launch { runTest() } }
                                test?.let { t ->
                                    if (t.ok) {
                                        FinResultLine(if (efi) "Conectado — credenciais válidas" else "Conectado — Wallet ${t.walletId ?: "—"}", true)
                                        t.balance?.let { FinNote("Saldo disponível ${BR.money(it)}") }
                                    } else {
                                        FinResultLine(t.error ?: "Falha na conexão.", false)
                                    }
                                }
                            }
                        }
                    }
                    FormSection(
                        if (showWizard) "3. Padrões de cobrança" else "Padrões de cobrança",
                        footer = if (efi) "A Efí aplica juros diários: o valor é convertido (1% ao mês ≈ 0,033% ao dia)." else null,
                    ) {
                        FinPercentField("Multa por atraso", fine, { fine = it }, runner.message("finePct") ?: runner.message("settings.finePct"), enabled = canEdit)
                        FinPercentField("Juros ao mês", interest, { interest = it }, runner.message("interestPct") ?: runner.message("settings.interestPct"), enabled = canEdit)
                        if (efi) {
                            FinNumberField("Dias para pagar após o vencimento", daysToWriteOff, { daysToWriteOff = it }, "Padrão da Efí", runner.message("daysToWriteOff"), canEdit)
                        }
                        FormToggle("Desconto para pagamento antecipado", hasDiscount, { hasDiscount = it }, enabled = canEdit)
                        if (hasDiscount) {
                            FormPicker(
                                "Tipo de desconto", listOf(ChoiceOption("PERCENTAGE", "Percentual (%)"), ChoiceOption("FIXED", "Valor fixo (R$)")),
                                discountType, { discountType = it }, enabled = canEdit,
                            )
                            if (discountType == "FIXED") {
                                FinMoneyField("Valor do desconto", discountValue, { discountValue = it }, enabled = canEdit, testTag = "financial.desconto")
                            } else {
                                FinPercentField("Valor do desconto", discountValue, { discountValue = it }, enabled = canEdit)
                            }
                            FinNumberField("Dias antes do vencimento", discountDays, { discountDays = it }, "0", enabled = canEdit)
                        }
                        FinTextField(
                            if (efi) "Instruções (vão na descrição e nas linhas do boleto)" else "Instruções (vão na descrição da cobrança)",
                            instructions, { instructions = it }, multiline = true, enabled = canEdit,
                        )
                        if (!efi) {
                            FormToggle("Asaas envia notificações ao cliente", notifyPayer, { notifyPayer = it }, enabled = canEdit)
                            FormToggle("Registrar tarifa do Asaas como saída (\"Tarifas Bancárias\")", registerFees, { registerFees = it }, enabled = canEdit)
                        }
                    }
                    FormSection(if (efi) "Notificações" else "Webhook") {
                        if (efi) {
                            FinNote(
                                "A Efí não usa webhook cadastrado na conta: cada cobrança emitida pelo Orvya informa a URL de notificação, e o Orvya consulta a Efí " +
                                    "a cada aviso para dar baixa nos boletos pagos. Não há nada a cadastrar no painel da Efí.",
                                Orvya.colors.ink,
                            )
                        } else {
                            FinNote("O Orvya cadastra automaticamente o webhook na sua conta Asaas para receber as baixas de boletos e Pix.", Orvya.colors.ink)
                            d.webhookUrl?.let { FinCopyRow("Endereço do webhook", it, "Endereço copiado.", "financial.webhook") }
                            if (d.enabled) {
                                InfoRow("Status", statusLabel(d.status))
                                if (d.status == "WEBHOOK_PENDING" && canEdit) {
                                    FormButton("Já cadastrei — verificar", enabled = !runner.isRunning) { scope.launch { verify() } }
                                }
                            }
                        }
                    }
                    if (!canEdit) {
                        FormSection { FinBanner("Somente administradores com acesso ao financeiro podem alterar o credenciamento.", StatusTone.NEUTRAL, "lock") }
                    }
                }
            }
            is LoadState.Failed -> ErrorStateView(s.error) { load() }
            else -> LoadingStateView()
        }
    }

    OrvyaDialog(
        visible = confirmDisconnect, onDismiss = { confirmDisconnect = false }, title = "Remover credenciamento?",
        message = "Cobranças já emitidas continuarão válidas no $label, mas o Orvya deixará de receber as baixas automáticas.",
        buttons = listOf(
            DialogButton("Remover credenciamento", DialogRole.DESTRUCTIVE) { scope.launch { disconnect() } },
            DialogButton("Cancelar", DialogRole.CANCEL),
        ),
    )
    OrvyaSheet(item = manual, onDismiss = { manual = null }) { m -> FinWebhookManualScreen(m) { scope.launch { verify() } } }
}

/** Webhook a cadastrar manualmente no painel do Asaas (o token só aparece agora). */
@Composable
private fun FinWebhookManualScreen(manual: FinChargeProvider.Webhook.Manual, onVerify: () -> Unit) {
    val dismiss = rememberDismiss()
    OrvyaScreen(
        title = "Cadastrar webhook",
        bottomBar = {
            BottomAction("Verificar webhook", testTag = "financial.webhook.verificar") {
                dismiss()
                onVerify()
            }
        },
    ) {
        OrvyaForm {
            FormSection {
                FinNote(
                    "Não foi possível cadastrar o webhook automaticamente (por exemplo, limite de 10 webhooks na conta). No painel do Asaas, em " +
                        "Integrações › Webhooks, crie um webhook com os dados abaixo. O token é exibido somente agora.",
                    Orvya.colors.ink,
                )
            }
            FormSection {
                FinCopyRow("URL", manual.url, "Endereço copiado.", "financial.webhook.url")
                FinCopyRow("Token de autenticação", manual.token, "Token copiado.", "financial.webhook.token")
            }
        }
    }
}

/** Certificado .p12 da API Pix da Efí (extrato): envio pelo seletor de arquivos, teste dos escopos e remoção. */
@Composable
private fun FinEfiCertificateSection(accountId: String, canEdit: Boolean) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val loader = rememberLoader(accountId) { session.finCharges.efiCertificate(accountId) }
    var probes by remember { mutableStateOf<List<FinEfiProbe>?>(null) }
    var confirmRemove by remember { mutableStateOf(false) }
    var running by remember { mutableStateOf(false) }

    fun done(c: FinEfiCertificate) {
        loader.set(c)
        probes = c.probes
    }

    suspend fun upload(file: FinUpload) {
        if (file.data.size > 64 * 1024) {
            toasts.error("O certificado deve ter no máximo 64 KB.")
            return
        }
        running = true
        try {
            val c = session.finCharges.uploadEfiCertificate(accountId, file)
            done(c)
            if (c.probes?.any { !it.ok } == true) {
                toasts.info("Certificado salvo, mas a Efí recusou alguns escopos. Confira os escopos testados.")
            } else {
                toasts.success("Certificado salvo. O extrato será sincronizado em instantes.")
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            toasts.error(e)
        } finally {
            running = false
        }
    }

    suspend fun runTest() {
        running = true
        try {
            val c = session.finCharges.testEfiCertificate(accountId)
            done(c)
            if (c.probes?.any { !it.ok } == true) toasts.info("A Efí recusou alguns escopos do certificado.") else toasts.success("Certificado testado com sucesso.")
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            toasts.error(e)
        } finally {
            running = false
        }
    }

    suspend fun remove() {
        running = true
        try {
            session.finCharges.deleteEfiCertificate(accountId)
            probes = null
            toasts.success("Certificado removido.")
            loader.load()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            toasts.error(e)
        } finally {
            running = false
        }
    }

    val importer = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri == null) return@rememberLauncherForActivityResult
        scope.launch {
            val picked = withContext(Dispatchers.IO) { runCatching { readPickedFile(context, uri, "certificado.p12") }.getOrNull() }
            if (picked == null) {
                toasts.error("Não foi possível ler o arquivo do certificado.")
            } else {
                upload(FinUpload(picked.name, picked.data, "application/x-pkcs12"))
            }
        }
    }
    val types = arrayOf("application/x-pkcs12", "application/pkcs12", "application/octet-stream")

    FormSection("Certificado da API Pix (extrato)") {
        when (val s = loader.state) {
            is LoadState.Loaded -> {
                val c = s.value
                if (!c.present) {
                    FinNote(
                        "Para gerar o extrato da conta Efí, envie o certificado da sua aplicação. Na Efí: API › Meus certificados, gere o certificado do mesmo " +
                            "ambiente desta conta (${if (c.environment == "PRODUCTION") "produção" else "homologação"}) e baixe o arquivo .p12.",
                        Orvya.colors.ink,
                    )
                    if (canEdit) {
                        Box(Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 8.dp)) {
                            AddFieldButton("Enviar certificado (.p12)", icon = "doc.badge.plus", modifier = Modifier.testTag("financial.certificado.enviar"), enabled = !running) {
                                importer.launch(types)
                            }
                        }
                    } else {
                        FinNote("Somente administradores podem enviar o certificado.")
                    }
                } else {
                    InfoRow("Impressão digital", c.fingerprint)
                    InfoRow("Válido até", c.expiresAt?.let { BR.date(it, SaoPaulo) } ?: "Não informado no arquivo")
                    InfoRow("Extrato sincronizado", c.statementSyncedAt?.let { BR.dateTime(it, SaoPaulo) } ?: "Aguardando a primeira sincronização")
                    if (c.expired == true) {
                        FinBanner("O certificado venceu. Gere um novo na Efí e envie aqui para voltar a atualizar saldo e extrato.", StatusTone.DANGER)
                    } else if (c.expiringSoon == true) {
                        FinBanner("O certificado vence em ${c.expiresAt?.let { BR.date(it, SaoPaulo) } ?: "breve"}. Gere um novo na Efí antes do vencimento.")
                    }
                    if (canEdit) {
                        FormButton("Testar", enabled = !running) { scope.launch { runTest() } }
                        FormButton("Trocar certificado", enabled = !running) { importer.launch(types) }
                        FormButton("Remover", destructive = true, enabled = !running) { confirmRemove = true }
                    }
                }
                probes?.let { list ->
                    list.forEach { p -> FinResultLine(p.label, p.ok, "${p.label}: ${if (p.ok) "autorizado" else "recusado"}") }
                    if (list.any { !it.ok }) {
                        FinNote("Escopos recusados: ative-os na aplicação da Efí (API › Aplicações › editar escopos) e toque em Testar.")
                    }
                }
                if (running) FinLoadingRow()
            }
            is LoadState.Failed -> Box(Modifier.fillMaxWidth().heightIn(min = 240.dp)) { ErrorStateView(s.error) { loader.load() } }
            else -> FinLoadingRow()
        }
    }
    OrvyaDialog(
        visible = confirmRemove, onDismiss = { confirmRemove = false }, title = "Remover certificado?",
        message = "O saldo e o extrato da conta deixam de ser atualizados. As cobranças não são afetadas.",
        buttons = listOf(DialogButton("Remover", DialogRole.DESTRUCTIVE) { scope.launch { remove() } }, DialogButton("Cancelar", DialogRole.CANCEL)),
    )
}

/** Saldo e extrato Pix da conta Efí (no web, em Relatórios), com sincronização, exportação CSV e comprovante. */
@Composable
private fun FinEfiStatementScreen(accountId: String) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val access = rememberFinAccess()
    val scope = rememberCoroutineScope()
    val previewer = rememberFilePreviewer()
    val balance = rememberLoader(accountId) { session.finCharges.efiBalance(accountId) }
    var lines by remember { mutableStateOf(emptyList<FinEfiStatementLine>()) }
    var statement by remember { mutableStateOf<FinEfiStatement?>(null) }
    var error by remember { mutableStateOf<Throwable?>(null) }
    var page by remember { mutableIntStateOf(1) }
    var loadingMore by remember { mutableStateOf(false) }
    var direction by remember { mutableStateOf("") }
    var period by remember { mutableStateOf(FinChargePeriod.THIS_MONTH) }
    var q by remember { mutableStateOf("") }
    val range = period.range(access.today)

    suspend fun reload() {
        page = 1
        try {
            val s = session.finCharges.efiStatement(accountId, range.first, range.second, direction.ifEmpty { null }, q, 1)
            statement = s
            lines = s.items
            error = null
        } catch (e: ApiError.Cancelled) {
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            error = e
        }
    }

    suspend fun loadMore() {
        val s = statement ?: return
        if (!s.hasMore || loadingMore) return
        loadingMore = true
        try {
            val next = session.finCharges.efiStatement(accountId, range.first, range.second, direction.ifEmpty { null }, q, page + 1)
            page += 1
            statement = next
            val known = lines.map { it.id }.toHashSet()
            lines = lines + next.items.filter { it.id !in known }
        } catch (e: CancellationException) {
            throw e
        } catch (_: Throwable) {
        } finally {
            loadingMore = false
        }
    }

    // Espera a digitação na busca, como nas demais listas.
    LaunchedEffect(direction, period, q) {
        if (q.isNotEmpty()) delay(300)
        reload()
    }

    fun hasReceipt(l: FinEfiStatementLine) = l.source in listOf("PIX_IN", "PIX_OUT", "REFUND_IN", "REFUND_OUT")

    OrvyaScreen(
        title = "Extrato da Efí",
        search = ScreenSearch(q, { q = it }, "Buscar no extrato"),
        actions = {
            TopBarMenuButton(
                "ellipsis", "Mais",
                listOf(
                    MenuItem("Sincronizar", icon = "arrow.clockwise") {
                        scope.launch {
                            try {
                                session.finCharges.syncEfiStatement(accountId)
                                toasts.success("Sincronização do extrato solicitada.")
                                reload()
                            } catch (e: CancellationException) {
                                throw e
                            } catch (e: Throwable) {
                                toasts.error(e)
                            }
                        }
                    },
                    MenuItem("Exportar CSV", icon = "square.and.arrow.down") {
                        val r = range
                        val d = direction.ifEmpty { null }
                        val query = q
                        scope.launch { previewer.open { session.finCharges.exportEfiStatement(accountId, r.first, r.second, d, query) } }
                    },
                ),
            )
        },
    ) {
        RefreshBox(onRefresh = {
            balance.fetchFresh(session, accountId)
            reload()
        }) {
            LazyColumn(Modifier.fillMaxSize().background(Orvya.colors.canvas)) {
                item(key = "balance") {
                    SectionHeader("Saldo")
                    when (val b = balance.state) {
                        is LoadState.Loaded -> {
                            InfoRow("Saldo disponível", BR.money(b.value.available))
                            b.value.blocked?.let { InfoRow("Bloqueado", BR.money(it)) }
                            b.value.at?.let { FinNote("Consultado ${BR.relative(it)}") }
                        }
                        is LoadState.Failed -> FinNote(b.error.userMessage)
                        else -> FinLoadingRow()
                    }
                }
                item(key = "filters") {
                    Spacer(Modifier.heightIn(min = 16.dp))
                    FormPicker("Período", FinChargePeriod.entries.map { ChoiceOption(it, it.label) }, period, { period = it })
                    FormPicker(
                        "Tipo", listOf(ChoiceOption("", "Entradas e saídas"), ChoiceOption("IN", "Entradas"), ChoiceOption("OUT", "Saídas")),
                        direction, { direction = it },
                    )
                    statement?.totals?.let { t ->
                        InfoRow("Entradas", BR.money(t.`in`))
                        InfoRow("Saídas", BR.money(t.out))
                        InfoRow("Resultado", BR.money(t.net))
                    }
                }
                item(key = "movHeader") { SectionHeader("Movimentações") }
                val err = error
                if (err != null && lines.isEmpty()) {
                    item(key = "error") { ErrorStateView(err) { reload() } }
                } else if (lines.isEmpty() && statement != null) {
                    item(key = "empty") { FinNote("Nenhuma movimentação no período.") }
                }
                items(lines, key = { it.id }) { l ->
                    // Só as movimentações com comprovante (Pix e devoluções) são tocáveis.
                    ListRow(onClick = if (hasReceipt(l)) ({ scope.launch { previewer.open { session.finCharges.efiReceipt(accountId, l.id) } } }) else null) {
                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                            Text(l.counterpartName ?: l.sourceLabel ?: "Movimentação", style = Orvya.type.body, color = Orvya.colors.ink, maxLines = 2, overflow = TextOverflow.Ellipsis)
                            Text(
                                listOfNotNull(l.sourceLabel, parseLocalDate(l.date)?.let { BR.date(it) }, l.statusLabel).joinToString(" · "),
                                style = Orvya.type.caption, color = Orvya.colors.graphite,
                            )
                        }
                        Spacer(Modifier.width(8.dp))
                        Text(
                            (if (l.direction == "OUT") "− " else "") + BR.money(l.amount),
                            style = Orvya.type.body.monospacedDigits(),
                            color = if (l.direction == "IN") Orvya.colors.statusSuccess else Orvya.colors.statusDanger,
                        )
                    }
                    RowDivider()
                    LaunchedEffect(l.id) { if (l.id == lines.lastOrNull()?.id) loadMore() }
                }
                if (loadingMore) item(key = "more") { FinLoadingRow() }
            }
        }
        FilePreviewOverlay(previewer)
    }
}

/** Saldo consultado de novo na Efí (puxar para atualizar). */
private suspend fun net.orvya.core.state.Loader<net.orvya.feature.financial.data.FinEfiBalance>.fetchFresh(
    session: net.orvya.core.session.SessionStore,
    accountId: String,
) {
    try {
        set(session.finCharges.efiBalance(accountId, fresh = true))
    } catch (e: CancellationException) {
        throw e
    } catch (_: Throwable) {
        load()
    }
}
