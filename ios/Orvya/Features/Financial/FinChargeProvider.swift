import OrvyaKit
import SwiftUI

/// Credenciamento de cobranças de uma conta financeira (Asaas ou Efí): situação, troca de credenciais, teste de
/// conexão, padrões de emissão (multa, juros, desconto, instruções), webhook e remoção. Só administradores alteram.
struct FinChargeProviderView: View {
    let accountId: String
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var data: FinChargeProvider?
    @State private var loadError: Error?
    @State private var replacing = false
    @State private var confirmDisconnect = false
    @State private var manual: FinChargeProvider.Webhook.Manual?
    @State private var runner = ActionRunner()
    @State private var settingsRunner = ActionRunner()
    // Credenciamento
    @State private var providerCode = "ASAAS"
    @State private var environment = "PRODUCTION"
    @State private var apiKey = ""
    @State private var clientId = ""
    @State private var clientSecret = ""
    @State private var test: FinChargeTestResult?
    // Padrões
    @State private var finePct = ""
    @State private var interestPct = ""
    @State private var hasDiscount = false
    @State private var discountType = "PERCENTAGE"
    @State private var discountPct = ""
    @State private var discountMoney = ""
    @State private var discountDays = 0
    @State private var instructions = ""
    @State private var notifyPayer = false
    @State private var registerFees = true
    @State private var hydratedSettings = false

    private var perms: FinPerms { session.finPerms }
    private var canEdit: Bool { perms.financial && perms.admin && perms.canWrite }
    private var isEfi: Bool { (data?.provider ?? providerCode) == "EFI" }
    private var label: String { FinChargeLabels.provider(data?.provider ?? providerCode) }
    private var credentialed: Bool { data?.enabled == true }

    var body: some View {
        Group {
            if let data {
                content(data)
            } else if let loadError {
                OErrorState(error: loadError) { await load() }
            } else {
                OLoadingView()
            }
        }
        .oScreenBackground(.oCanvas)
        .navigationTitle("Cobranças da conta")
        .navigationBarTitleDisplayMode(.inline)
        .task { if data == nil { await load() } }
        .confirmationDialog("Remover credenciamento?", isPresented: $confirmDisconnect, titleVisibility: .visible) {
            Button("Remover credenciamento", role: .destructive) { Task { await disconnect() } }
            Button("Voltar", role: .cancel) {}
        } message: {
            Text("Cobranças já emitidas continuarão válidas no \(label), mas o Orvya deixará de receber as baixas automáticas.")
        }
        .sheet(item: $manual) { item in FinWebhookManualSheet(manual: item) { Task { await verify() } } }
    }

    private func content(_ data: FinChargeProvider) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: OSpace.lg) {
                if let error = runner.error { OBanner(error.userMessage, tone: .danger) }
                if !canEdit {
                    OBanner("Somente administradores do escritório alteram o credenciamento de cobranças.", tone: .neutral)
                }
                if credentialed && !replacing {
                    statusCard(data)
                    settingsCard(data)
                } else if canEdit {
                    connectCard(data)
                } else {
                    OEmptyState(icon: .handHoldingUsd, title: "Conta não credenciada", message: "Peça a um administrador para credenciar esta conta no Asaas ou na Efí Bank.")
                }
            }
            .padding(OSpace.page)
            .oReadableWidth()
        }
        .refreshable { await load() }
        .accessibilityIdentifier("financial.chargeProvider")
    }

    // MARK: Situação

    private func statusCard(_ data: FinChargeProvider) -> some View {
        OSectionCard("Conta credenciada no \(label)", icon: .shieldCheck, trailing: {
            OBadge(statusLabel(data.status), tone: data.status == "ACTIVE" ? .success : (data.status == "ERROR" ? .danger : .warning))
        }) {
            VStack(alignment: .leading, spacing: OSpace.md) {
                if let name = data.accountName { OInfoRow("Conta financeira", name) }
                OInfoRow("Ambiente", FinChargeLabels.environment(provider: data.provider, data.environment))
                OInfoRow(isEfi ? "Client_Id" : "Chave de API", data.environment == "SIMULATED" ? "Não se aplica (modo simulado)" : data.keyMasked)
                if !isEfi, let wallet = data.walletId { OInfoRow("Wallet", wallet, copyable: true) }
                OInfoRow("Credenciada em", BR.dateTime(data.credentialedAt, timeZone: perms.timeZone))
                OInfoRow("Último evento recebido", data.lastEventAt.map { BR.dateTime($0, timeZone: perms.timeZone) } ?? "Nenhum evento recebido ainda")
                if data.environment == "SIMULATED" {
                    OBanner("Modo simulado: os boletos e Pix emitidos são fictícios.", tone: .primary)
                }
                if isEfi {
                    Text("A Efí não usa webhook cadastrado na conta: cada cobrança informa a URL de notificação, e o Orvya consulta a Efí para dar baixa nos boletos pagos.")
                        .font(.oFootnote).foregroundStyle(Color.oTextMuted)
                } else if data.status == "WEBHOOK_PENDING" {
                    OBanner("O webhook do Asaas ainda não está ativo: as baixas automáticas não chegam ao Orvya.", tone: .warning)
                }
                if canEdit {
                    HStack(spacing: OSpace.sm) {
                        if !isEfi {
                            OButton("Verificar webhook", icon: .syncAlt, variant: .secondary, size: .small, isLoading: runner.isRunning) {
                                Task { await verify() }
                            }
                        }
                        OButton(isEfi ? "Trocar credenciais" : "Trocar chave", icon: .key, variant: .ghost, size: .small) {
                            replacing = true
                            test = nil
                        }
                    }
                    OButton("Remover credenciamento", icon: .trashAlt, variant: .dangerGhost, size: .small) { confirmDisconnect = true }
                }
            }
        }
    }

    private func statusLabel(_ status: String?) -> String {
        switch status {
        case "ACTIVE": "Ativa"
        case "WEBHOOK_PENDING": "Webhook pendente"
        case "ERROR": "Com erro"
        default: status ?? "—"
        }
    }

    // MARK: Credenciamento

    private func connectCard(_ data: FinChargeProvider) -> some View {
        OSectionCard(credentialed ? "Trocar credenciais" : "Credenciar conta", icon: .key) {
            VStack(alignment: .leading, spacing: OSpace.md) {
                if !credentialed {
                    OSelectField("Provedor", selection: $providerCode, options: (data.providers ?? ["ASAAS", "EFI"]).map { ($0, FinChargeLabels.provider($0)) })
                        .onChange(of: providerCode) { _, _ in test = nil }
                }
                OSelectField("Ambiente", selection: $environment, options: environmentOptions(data))
                    .onChange(of: environment) { _, _ in test = nil }
                if environment != "SIMULATED" {
                    if isEfi {
                        OTextField("Client_Id", text: $clientId, autocapitalization: .never, identifier: "financial.provider.clientId")
                        OSecureField("Client_Secret", text: $clientSecret, contentType: .password, identifier: "financial.provider.clientSecret")
                        Text("Na conta Efí: API › Aplicações › sua aplicação (credenciais de \(environment == "PRODUCTION" ? "produção" : "homologação")), com os escopos da API Cobranças.")
                            .font(.oFootnote).foregroundStyle(Color.oTextMuted)
                    } else {
                        OSecureField("Chave de API", text: $apiKey, contentType: .password, identifier: "financial.provider.apiKey")
                        Text("No Asaas: Integrações › Chaves de API. A chave começa com \(environment == "PRODUCTION" ? "$aact_prod_" : "$aact_hmlg_").")
                            .font(.oFootnote).foregroundStyle(Color.oTextMuted)
                    }
                } else {
                    Text("Modo de demonstração: cobranças fictícias, sem credencial do provedor.").font(.oFootnote).foregroundStyle(Color.oTextMuted)
                }
                if let test {
                    if test.ok {
                        OBanner(test.balance.map { "Conexão validada. Saldo disponível \(BR.money($0))." } ?? "Conexão validada.", tone: .success)
                    } else {
                        OBanner(test.error ?? "Não foi possível validar a conexão.", tone: .danger)
                    }
                }
                HStack(spacing: OSpace.sm) {
                    OButton("Testar conexão", icon: .plug, variant: .secondary, size: .small, isLoading: runner.isRunning && test == nil) {
                        Task { await runTest() }
                    }
                    .disabled(!hasCredentials)
                    OButton("Salvar credenciamento", icon: .check, size: .small, isLoading: runner.isRunning && test != nil) {
                        Task { await connect() }
                    }
                    .disabled(test?.ok != true)
                }
                if credentialed {
                    OButton("Cancelar troca", variant: .cancel, size: .small) {
                        replacing = false
                        clearSecrets()
                    }
                }
            }
        }
    }

    private func environmentOptions(_ data: FinChargeProvider) -> [(String, String)] {
        var list: [(String, String)] = [("PRODUCTION", "Produção"), ("SANDBOX", isEfi ? "Homologação (testes)" : "Sandbox (testes)")]
        if data.simulatedAvailable == true { list.append(("SIMULATED", "Simulado (demonstração)")) }
        return list
    }

    private var hasCredentials: Bool {
        if environment == "SIMULATED" { return true }
        if isEfi { return !clientId.trimmingCharacters(in: .whitespaces).isEmpty && !clientSecret.isEmpty }
        return !apiKey.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private func credentials(withSettings: Bool) -> FinChargeCredentials {
        let provider = data?.provider ?? providerCode
        let simulated = environment == "SIMULATED"
        return FinChargeCredentials(provider: provider, environment: environment,
                                    apiKey: provider == "ASAAS" && !simulated ? apiKey.trimmingCharacters(in: .whitespaces) : nil,
                                    clientId: provider == "EFI" && !simulated ? clientId.trimmingCharacters(in: .whitespaces) : nil,
                                    clientSecret: provider == "EFI" && !simulated ? clientSecret : nil,
                                    settings: withSettings ? currentSettings() : nil)
    }

    private func clearSecrets() {
        apiKey = ""
        clientId = ""
        clientSecret = ""
        test = nil
    }

    // MARK: Padrões de emissão

    private func settingsCard(_ data: FinChargeProvider) -> some View {
        OSectionCard("Padrões das novas cobranças", icon: .slidersH) {
            VStack(alignment: .leading, spacing: OSpace.md) {
                if let error = settingsRunner.error { OBanner(error.userMessage, tone: .danger) }
                HStack(spacing: OSpace.sm) {
                    FinPercentField(label: "Multa", text: $finePct, error: settingsRunner.message(for: "finePct"))
                    FinPercentField(label: "Juros ao mês", text: $interestPct, error: settingsRunner.message(for: "interestPct"))
                }
                OToggleRow("Desconto para pagamento antecipado", isOn: $hasDiscount)
                if hasDiscount {
                    OSelectField("Tipo de desconto", selection: $discountType, options: [("PERCENTAGE", "Percentual (%)"), ("FIXED", "Valor fixo (R$)")])
                    if discountType == "FIXED" {
                        OMoneyField("Valor do desconto", value: $discountMoney)
                    } else {
                        FinPercentField(label: "Valor do desconto", text: $discountPct)
                    }
                    OSelectField("Prazo do desconto", selection: $discountDays, options: [0, 1, 2, 3, 5, 7, 10, 15, 30].map { d in
                        (d, d == 0 ? "Até o dia do vencimento" : "Até \(d) dia\(d > 1 ? "s" : "") antes")
                    })
                }
                OTextArea("Instruções do boleto", text: $instructions, placeholder: "Opcional", minHeight: 72)
                if !isEfi {
                    OToggleRow("Asaas envia notificações ao cliente", isOn: $notifyPayer)
                    OToggleRow("Registrar tarifa do Asaas como saída (\"Tarifas Bancárias\")", isOn: $registerFees)
                }
                if canEdit {
                    OButton("Salvar padrões", icon: .check, size: .small, isLoading: settingsRunner.isRunning) { Task { await saveSettings() } }
                        .accessibilityIdentifier("financial.provider.saveSettings")
                }
            }
            .disabled(!canEdit)
        }
    }

    private func hydrateSettings(_ s: FinChargeSettings?) {
        let settings = s ?? FinChargeSettings()
        finePct = FinFmt.numberText(settings.finePct?.double ?? 0)
        interestPct = FinFmt.numberText(settings.interestPct?.double ?? 0)
        if let d = settings.discount, (d.value?.double ?? 0) > 0 {
            hasDiscount = true
            discountType = d.type ?? "PERCENTAGE"
            discountPct = discountType == "FIXED" ? "" : FinFmt.numberText(d.value?.double ?? 0)
            discountMoney = discountType == "FIXED" ? BR.decimalString(Decimal(d.value?.double ?? 0)) : ""
            discountDays = d.dueDateLimitDays ?? 0
        } else {
            hasDiscount = false
        }
        instructions = settings.instructions ?? ""
        notifyPayer = settings.notifyPayer ?? false
        registerFees = settings.registerFees ?? true
    }

    private func currentSettings() -> FinChargeSettings {
        let discountValue = discountType == "FIXED" ? FinFmt.double(discountMoney) : FinFmt.number(discountPct)
        let discount = hasDiscount && discountValue > 0
            ? FinChargeDiscount(value: FinFlex(discountValue), type: discountType, dueDateLimitDays: discountDays)
            : nil
        return FinChargeSettings(finePct: FinFlex(FinFmt.number(finePct)), interestPct: FinFlex(FinFmt.number(interestPct)), discount: discount,
                                 instructions: instructions.nilIfBlank, notifyPayer: notifyPayer, registerFees: registerFees,
                                 daysToWriteOff: data?.settings?.daysToWriteOff)
    }

    // MARK: Ações

    private func load() async {
        do {
            let value = try await FinancialChargesService(client: session.client).provider(accountId: accountId)
            data = value
            loadError = nil
            if let p = value.provider { providerCode = p }
            if let env = value.environment { environment = env }
            if !hydratedSettings {
                hydratedSettings = true
                hydrateSettings(value.settings)
            }
        } catch APIError.cancelled {
        } catch {
            if data == nil { loadError = error } else { toasts.error(error) }
        }
    }

    private func runTest() async {
        let service = FinancialChargesService(client: session.client)
        let account = accountId
        let creds = credentials(withSettings: false)
        test = nil
        var result: FinChargeTestResult?
        let ok = await runner.run { _ in result = try await service.testProvider(accountId: account, creds) }
        if ok, let result {
            test = result
        } else if let error = runner.error {
            test = FinChargeTestResult(ok: false, error: error.userMessage, code: error.code)
            runner.error = nil
        }
    }

    private func connect() async {
        let service = FinancialChargesService(client: session.client)
        let account = accountId
        let creds = credentials(withSettings: true)
        var result: FinChargeProvider?
        let ok = await runner.run { _ in result = try await service.connectProvider(accountId: account, creds) }
        guard ok, let result else { return }
        data = result
        clearSecrets()
        replacing = false
        if let setup = result.webhook?.manualSetup { manual = setup }
        if result.provider == "EFI" {
            toasts.success("Credencial salva. As cobranças da Efí já podem ser emitidas.")
        } else if result.status == "ACTIVE" {
            toasts.success("Credencial salva e webhook ativo.")
        } else {
            toasts.info("Credencial salva. O webhook ainda precisa ser ativado.")
        }
        ChangeFeed.shared.bump(.financial)
        ChangeFeed.shared.bump(.charges)
    }

    private func saveSettings() async {
        let service = FinancialChargesService(client: session.client)
        let account = accountId
        let settings = currentSettings()
        var result: FinChargeProvider?
        let ok = await settingsRunner.run { _ in result = try await service.updateProviderSettings(accountId: account, settings) }
        guard ok, let result else { return }
        data = result
        toasts.success("Padrões de cobrança salvos.")
    }

    private func verify() async {
        let service = FinancialChargesService(client: session.client)
        let account = accountId
        var status: String?
        let ok = await runner.run { _ in status = try await service.verifyWebhook(accountId: account) }
        guard ok else { return }
        if status == "ACTIVE" { toasts.success("Webhook encontrado e ativo.") } else { toasts.info("Webhook ainda não encontrado no Asaas.") }
        await load()
    }

    private func disconnect() async {
        let service = FinancialChargesService(client: session.client)
        let account = accountId
        let ok = await runner.run { _ in try await service.disconnectProvider(accountId: account) }
        guard ok else { return }
        toasts.success("Credenciamento removido.")
        hydratedSettings = false
        await load()
        ChangeFeed.shared.bump(.financial)
        ChangeFeed.shared.bump(.charges)
    }
}

/// Webhook a cadastrar manualmente no painel do Asaas (o token só aparece agora).
private struct FinWebhookManualSheet: View {
    let manual: FinChargeProvider.Webhook.Manual
    var onVerify: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        OFormSheet("Cadastrar webhook", confirmTitle: "Verificar") {
            dismiss()
            onVerify()
        } content: {
            OBanner("Não foi possível cadastrar o webhook automaticamente. No painel do Asaas, em Integrações › Webhooks, crie um webhook com os dados abaixo. O token é exibido somente agora.",
                    tone: .warning)
            FinCopyBox(label: "URL", value: manual.url, copiedMessage: "Endereço copiado.", identifier: "financial.webhook.url")
            FinCopyBox(label: "Token de autenticação", value: manual.token, copiedMessage: "Token copiado.", identifier: "financial.webhook.token")
        }
    }
}
