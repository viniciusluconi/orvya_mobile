import OrvyaKit
import SwiftUI
import UniformTypeIdentifiers

/// Credenciamento do provedor de cobrança da conta (Asaas: chave de API e webhook; Efí: Client_Id/Client_Secret),
/// padrões de cobrança, certificado da API Pix da Efí e o saldo/extrato. Leitura com o financeiro; escrita só administrador.
struct FinChargeProviderView: View {
    let accountId: String

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var state = FinState<FinChargeProvider>()
    @State private var runner = ActionRunner()
    @State private var provider = "ASAAS"
    @State private var env = "SANDBOX"
    @State private var apiKey = ""
    @State private var clientId = ""
    @State private var clientSecret = ""
    @State private var test: FinChargeTestResult?
    @State private var replacing = false
    @State private var manual: FinChargeProvider.Webhook.Manual?
    @State private var confirmDisconnect = false
    @State private var hydrated = false
    /// Salvando o credenciamento ou os padrões (o indicador vai só no botão de baixo, e não no "Testar conexão").
    @State private var saving = false
    // Padrões de cobrança
    @State private var fine = "2"
    @State private var interest = "1"
    @State private var hasDiscount = false
    @State private var discountValue = "5"
    @State private var discountType = "PERCENTAGE"
    @State private var discountDays = "0"
    @State private var instructions = ""
    @State private var notifyPayer = false
    @State private var registerFees = true
    @State private var daysToWriteOff = ""

    private var canEdit: Bool { session.finAccess.financial && session.finAccess.admin && !session.finAccess.readOnly }
    private var efi: Bool { provider == "EFI" }
    private var label: String { FinChargeLabels.provider(provider) }

    var body: some View {
        Group {
            if let data = state.value {
                form(data)
            } else if let error = state.error {
                ErrorStateView(error: error) { await load() }
            } else {
                LoadingStateView()
            }
        }
        .navigationTitle("Credenciamento")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
        .confirmationDialog("Remover credenciamento?", isPresented: $confirmDisconnect, titleVisibility: .visible) {
            Button("Remover credenciamento", role: .destructive) { Task { await disconnect() } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Cobranças já emitidas continuarão válidas no \(label), mas o Orvya deixará de receber as baixas automáticas.")
        }
        .sheet(item: $manual) { m in FinWebhookManualSheet(manual: m) { Task { await verify() } } }
    }

    @ViewBuilder
    private func form(_ data: FinChargeProvider) -> some View {
        let showWizard = !data.enabled || replacing
        formBody(data, showWizard: showWizard)
            .scrollDismissesKeyboard(.interactively)
            .orvyaBottomInset { actionBar(showWizard: showWizard) }
    }

    /// Ação principal fixa embaixo (só para quem pode alterar): no credenciamento, "Salvar credenciamento" (e "Cancelar
    /// troca" ao trocar a credencial); com a conta credenciada, "Salvar padrões".
    @ViewBuilder
    private func actionBar(showWizard: Bool) -> some View {
        if canEdit {
            BottomActionBar {
                if showWizard {
                    if replacing {
                        Button("Cancelar troca", role: .cancel) { replacing = false; clearSecrets() }
                            .buttonStyle(.orvyaSecondary)
                    }
                    Button { Task { await connect() } } label: {
                        if saving { ProgressView().accessibilityLabel("Salvar credenciamento") } else { Text("Salvar credenciamento") }
                    }
                    .buttonStyle(.orvyaPrimary)
                    .disabled(!(env == "SIMULATED" || (test?.ok == true && credentialsFilled)) || runner.isRunning)
                    .accessibilityIdentifier("financial.credenciar")
                } else {
                    Button { Task { await saveSettings() } } label: {
                        if saving { ProgressView().accessibilityLabel("Salvar padrões") } else { Text("Salvar padrões") }
                    }
                    .buttonStyle(.orvyaPrimary)
                    .disabled(runner.isRunning)
                    .accessibilityIdentifier("financial.salvar")
                }
            }
        }
    }

    private func formBody(_ data: FinChargeProvider, showWizard: Bool) -> some View {
        Form {
            Group {
                if let name = data.accountName { Section { InfoRow(label: "Conta financeira", value: name) } }
                FinFormError(runner: runner)
                if data.enabled && !replacing {
                    Section("Conta credenciada no \(label)") {
                        InfoRow(label: "Provedor", value: label)
                        InfoRow(label: "Ambiente", value: FinChargeLabels.environment(provider: provider, data.environment))
                        InfoRow(label: efi ? "Client_Id" : "Chave de API", value: data.environment == "SIMULATED" ? "Não se aplica (modo simulado)" : data.keyMasked)
                        if !efi { InfoRow(label: "Wallet", value: data.walletId) }
                        InfoRow(label: "Situação", value: statusLabel(data.status))
                        InfoRow(label: "Credenciada em", value: BR.dateTime(data.credentialedAt, timeZone: session.finAccess.timeZone))
                        InfoRow(label: "Último evento recebido", value: data.lastEventAt.map { BR.dateTime($0, timeZone: session.finAccess.timeZone) } ?? "Nenhum evento recebido ainda")
                        if data.environment == "SIMULATED" {
                            BannerView(text: "Modo simulado: os boletos e Pix emitidos são fictícios e o pagamento pode ser simulado na própria cobrança.", tone: .info, systemImage: "info")
                        }
                        if canEdit {
                            Button(efi ? "Trocar credenciais" : "Trocar chave") { replacing = true; test = nil }
                            Button("Remover credenciamento", role: .destructive) { confirmDisconnect = true }
                        }
                    }
                    if efi && data.environment != "SIMULATED" {
                        FinEfiCertificateSection(accountId: accountId, canEdit: canEdit)
                    }
                    if efi {
                        Section {
                            NavigationLink { FinEfiStatementView(accountId: accountId) } label: { Label("Saldo e extrato da conta Efí", systemImage: "list.bullet.rectangle.portrait") }
                        }
                    }
                }
                if showWizard {
                    Section("1. Conta \(label)") {
                        if !data.enabled {
                            Picker("Provedor", selection: $provider) {
                                Text("Asaas").tag("ASAAS")
                                Text("Efí Bank").tag("EFI")
                            }
                            .pickerStyle(.segmented)
                            .disabled(!canEdit)
                            .onChange(of: provider) { _, _ in clearSecrets() }
                        }
                        Picker("Ambiente", selection: $env) {
                            Text("Produção").tag("PRODUCTION")
                            Text(efi ? "Homologação (testes)" : "Sandbox (testes)").tag("SANDBOX")
                            if data.simulatedAvailable == true { Text("Simulado (demonstração)").tag("SIMULATED") }
                        }
                        .disabled(!canEdit)
                        .onChange(of: env) { _, _ in test = nil }
                        if env == "SIMULATED" {
                            Text("A plataforma está em modo de demonstração: cobranças fictícias, sem credencial do \(label).").font(.orvya(.footnote)).foregroundStyle(.secondary)
                        } else if efi {
                            TextField("Client_Id", text: $clientId).textInputAutocapitalization(.never).autocorrectionDisabled().disabled(!canEdit)
                                .onChange(of: clientId) { _, _ in test = nil }
                            FieldErrorText(message: runner.message(for: "clientId") ?? (clientId.contains(" ") ? "Não pode conter espaços." : nil))
                            SecureField("Client_Secret", text: $clientSecret).disabled(!canEdit)
                                .onChange(of: clientSecret) { _, _ in test = nil }
                            FieldErrorText(message: runner.message(for: "clientSecret"))
                            Text("Na conta Efí: API › Aplicações › sua aplicação (credenciais de \(env == "PRODUCTION" ? "produção" : "homologação")), com os escopos da API Cobranças. Para o boleto sair com QR Code Pix (Bolix), ative o Bolix nas configurações de boletos da conta Efí.")
                                .font(.orvya(.footnote)).foregroundStyle(.secondary)
                        } else {
                            SecureField("Chave de API", text: $apiKey).disabled(!canEdit)
                                .onChange(of: apiKey) { _, _ in test = nil }
                            FieldErrorText(message: runner.message(for: "apiKey") ?? keyProblem)
                            Text("No Asaas: Integrações › Chaves de API. A chave começa com \(env == "PRODUCTION" ? "$aact_prod_" : "$aact_hmlg_").").font(.orvya(.footnote)).foregroundStyle(.secondary)
                        }
                    }
                    if env != "SIMULATED" {
                        Section {
                            Button("Testar conexão") { Task { await runTest() } }
                                .disabled(!canEdit || !credentialsFilled || runner.isRunning)
                            if let t = test {
                                if t.ok {
                                    Label(efi ? "Conectado — credenciais válidas" : "Conectado — Wallet \(t.walletId ?? "—")", systemImage: "checkmark").foregroundStyle(Color.statusSuccess)
                                    if let b = t.balance { Text("Saldo disponível \(BR.money(b))").font(.orvya(.footnote)).foregroundStyle(.secondary) }
                                } else {
                                    Label(t.error ?? "Falha na conexão.", systemImage: "xmark").foregroundStyle(Color.statusDanger)
                                }
                            }
                        } header: {
                            Text("2. Testar conexão")
                        } footer: {
                            // O "Salvar credenciamento" fica embaixo e só libera depois do teste.
                            if canEdit && test?.ok != true { Text("Teste a conexão antes de salvar.") }
                        }
                    }
                }
                settingsSection(wizard: showWizard)
                Section(efi ? "Notificações" : "Webhook") {
                    if efi {
                        Text("A Efí não usa webhook cadastrado na conta: cada cobrança emitida pelo Orvya informa a URL de notificação, e o Orvya consulta a Efí a cada aviso para dar baixa nos boletos pagos. Não há nada a cadastrar no painel da Efí.")
                            .font(.orvya(.footnote))
                    } else {
                        Text("O Orvya cadastra automaticamente o webhook na sua conta Asaas para receber as baixas de boletos e Pix.").font(.orvya(.footnote))
                        if let url = data.webhookUrl {
                            FinCopyRow(label: "Endereço do webhook", value: url, copiedMessage: "Endereço copiado.", identifier: "financial.webhook")
                        }
                        if data.enabled {
                            InfoRow(label: "Status", value: statusLabel(data.status))
                            if data.status == "WEBHOOK_PENDING" && canEdit {
                                Button("Já cadastrei — verificar") { Task { await verify() } }.disabled(runner.isRunning)
                            }
                        }
                    }
                }
                if !canEdit {
                    Section { BannerView(text: "Somente administradores com acesso ao financeiro podem alterar o credenciamento.", tone: .neutral, systemImage: "lock") }
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
    }

    @ViewBuilder
    private func settingsSection(wizard: Bool) -> some View {
        Section {
            FinPercentField(title: "Multa por atraso", text: $fine, error: runner.message(for: "finePct") ?? runner.message(for: "settings.finePct"))
            FinPercentField(title: "Juros ao mês", text: $interest, error: runner.message(for: "interestPct") ?? runner.message(for: "settings.interestPct"))
            if efi {
                // Com o rótulo ao lado, como no Android: preenchido, o campo mostrava só o número.
                LabeledContent("Dias para pagar após o vencimento") {
                    TextField("Padrão da Efí", text: $daysToWriteOff).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                }
                FieldErrorText(message: runner.message(for: "daysToWriteOff"))
            }
            Toggle("Desconto para pagamento antecipado", isOn: $hasDiscount)
            if hasDiscount {
                Picker("Tipo de desconto", selection: $discountType) {
                    Text("Percentual (%)").tag("PERCENTAGE")
                    Text("Valor fixo (R$)").tag("FIXED")
                }
                if discountType == "FIXED" {
                    FinMoneyField(title: "Valor do desconto", text: $discountValue, identifier: "financial.desconto")
                } else {
                    FinPercentField(title: "Valor do desconto", text: $discountValue)
                }
                LabeledContent("Dias antes do vencimento") {
                    TextField("0", text: $discountDays).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                }
            }
            TextField(efi ? "Instruções (vão na descrição e nas linhas do boleto)" : "Instruções (vão na descrição da cobrança)", text: $instructions, axis: .vertical)
                .lineLimit(2...5)
            if !efi {
                Toggle("Asaas envia notificações ao cliente", isOn: $notifyPayer)
                Toggle("Registrar tarifa do Asaas como saída (\"Tarifas Bancárias\")", isOn: $registerFees)
            }
        } header: {
            Text(wizard ? "3. Padrões de cobrança" : "Padrões de cobrança")
        } footer: {
            if efi { Text("A Efí aplica juros diários: o valor é convertido (1% ao mês ≈ 0,033% ao dia).") }
        }
        .disabled(!canEdit)
    }

    private var keyProblem: String? {
        if apiKey.isEmpty { return nil }
        if apiKey.contains(" ") { return "A chave não pode conter espaços." }
        if env == "SANDBOX" && apiKey.hasPrefix("$aact_prod_") { return "Chave de produção usada no ambiente Sandbox." }
        if env == "PRODUCTION" && apiKey.hasPrefix("$aact_hmlg_") { return "Chave de Sandbox usada no ambiente de Produção." }
        return nil
    }

    private var credentialsFilled: Bool {
        if env == "SIMULATED" { return true }
        if efi { return !clientId.isEmpty && !clientSecret.isEmpty && !clientId.contains(" ") && !clientSecret.contains(" ") }
        return !apiKey.isEmpty && keyProblem == nil
    }

    private func statusLabel(_ s: String?) -> String {
        guard let s else { return "—" }
        if efi { return ["ACTIVE": "Ativa", "ERROR": "Erro na integração"][s] ?? s }
        return ["ACTIVE": "Webhook ativo", "WEBHOOK_PENDING": "Webhook pendente de cadastro manual", "ERROR": "Erro na integração"][s] ?? s
    }

    private func clearSecrets() {
        apiKey = ""
        clientId = ""
        clientSecret = ""
        test = nil
    }

    private func credentials(withSettings: Bool) -> FinChargeCredentials {
        let settings = withSettings ? currentSettings() : nil
        if env == "SIMULATED" { return FinChargeCredentials(provider: provider, environment: env, settings: settings) }
        if efi { return FinChargeCredentials(provider: provider, environment: env, clientId: clientId.trimmingCharacters(in: .whitespaces), clientSecret: clientSecret.trimmingCharacters(in: .whitespaces), settings: settings) }
        return FinChargeCredentials(provider: provider, environment: env, apiKey: apiKey.trimmingCharacters(in: .whitespaces), settings: settings)
    }

    private func currentSettings() -> FinChargeSettings {
        let discount = hasDiscount ? FinChargeDiscount(value: FinFlex(discountType == "FIXED" ? Decimal(finAPI: FinFormat.api(discountValue) ?? "0").finDouble : FinFormat.number(discountValue)),
                                                       type: discountType, dueDateLimitDays: Int(discountDays) ?? 0) : nil
        return FinChargeSettings(finePct: FinFlex(FinFormat.number(fine)), interestPct: FinFlex(FinFormat.number(interest)), discount: discount,
                                 instructions: instructions.nilIfBlank, notifyPayer: notifyPayer, registerFees: registerFees,
                                 daysToWriteOff: daysToWriteOff.isEmpty ? nil : Int(daysToWriteOff))
    }

    private func hydrate(_ data: FinChargeProvider) {
        if let p = data.provider { provider = p }
        if let e = data.environment { env = e } else if data.simulatedAvailable == true { env = "SIMULATED" }
        if let s = data.settings {
            fine = FinFormat.numberInput(s.finePct?.double ?? 2)
            interest = FinFormat.numberInput(s.interestPct?.double ?? 1)
            hasDiscount = s.discount != nil
            if let d = s.discount {
                discountType = d.type ?? "PERCENTAGE"
                discountValue = discountType == "FIXED" ? FinFormat.input(d.value?.raw) : FinFormat.numberInput(d.value?.double)
                discountDays = String(d.dueDateLimitDays ?? 0)
            }
            instructions = s.instructions ?? ""
            notifyPayer = s.notifyPayer ?? false
            registerFees = s.registerFees ?? true
            daysToWriteOff = s.daysToWriteOff.map(String.init) ?? ""
        }
    }

    private func load() async {
        await state.load { try await session.finCharges.provider(accountId: accountId) }
        if let data = state.value, !hydrated {
            hydrated = true
            hydrate(data)
        }
    }

    private func runTest() async {
        let svc = session.finCharges
        let creds = credentials(withSettings: false)
        var result: FinChargeTestResult?
        let ok = await runner.run { _ in result = try await svc.testProvider(accountId: accountId, creds) }
        if ok, let result {
            test = result
            if result.ok { toasts.success("Conexão validada.") } else { toasts.error(result.error ?? "Não foi possível validar a conexão.") }
        } else if let e = runner.error {
            test = FinChargeTestResult(ok: false, walletId: nil, balance: nil, error: e.userMessage, code: e.code)
        }
    }

    private func connect() async {
        saving = true
        defer { saving = false }
        let svc = session.finCharges
        let creds = credentials(withSettings: true)
        var result: FinChargeProvider?
        let ok = await runner.run { _ in result = try await svc.connectProvider(accountId: accountId, creds) }
        guard ok, let r = result else { return }
        state.set(r)
        clearSecrets()
        replacing = false
        if let m = r.webhook?.manualSetup { manual = m }
        if r.provider == "EFI" { toasts.success("Credencial salva. As cobranças da Efí já podem ser emitidas.") }
        else if r.status == "ACTIVE" { toasts.success("Credencial salva e webhook ativo.") }
        else { toasts.info("Credencial salva. O webhook ainda precisa ser ativado.") }
    }

    private func saveSettings() async {
        saving = true
        defer { saving = false }
        let svc = session.finCharges
        let settings = currentSettings()
        var result: FinChargeProvider?
        let ok = await runner.run { _ in result = try await svc.updateProviderSettings(accountId: accountId, settings) }
        guard ok, let r = result else { return }
        state.set(r)
        toasts.success("Padrões de cobrança salvos.")
    }

    private func verify() async {
        let svc = session.finCharges
        var status: String?
        let ok = await runner.run { _ in status = try await svc.verifyWebhook(accountId: accountId) }
        guard ok else { return }
        if status == "ACTIVE" { toasts.success("Webhook encontrado e ativo.") } else { toasts.info("Webhook ainda não encontrado no Asaas.") }
        await load()
    }

    private func disconnect() async {
        let svc = session.finCharges
        let ok = await runner.run { _ in try await svc.disconnectProvider(accountId: accountId) }
        guard ok else { return }
        toasts.success("Credenciamento removido.")
        hydrated = false
        await load()
    }
}

/// Webhook a cadastrar manualmente no painel do Asaas (o token só aparece agora).
struct FinWebhookManualSheet: View {
    let manual: FinChargeProvider.Webhook.Manual
    var onVerify: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        Text("Não foi possível cadastrar o webhook automaticamente (por exemplo, limite de 10 webhooks na conta). No painel do Asaas, em Integrações › Webhooks, crie um webhook com os dados abaixo. O token é exibido somente agora.")
                            .font(.orvya(.footnote))
                    }
                    Section {
                        FinCopyRow(label: "URL", value: manual.url, copiedMessage: "Endereço copiado.", identifier: "financial.webhook.url")
                        FinCopyRow(label: "Token de autenticação", value: manual.token, copiedMessage: "Token copiado.", identifier: "financial.webhook.token")
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .navigationTitle("Cadastrar webhook")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Fechar") { dismiss() } }.orvyaHeaderTint() }
            }
            .orvyaBottomAction("Verificar webhook", identifier: "financial.webhook.verificar") {
                dismiss()
                onVerify()
            }
        }
    }
}

/// Certificado .p12 da API Pix da Efí (extrato): envio pelo seletor de arquivos, teste dos escopos e remoção.
struct FinEfiCertificateSection: View {
    let accountId: String
    let canEdit: Bool

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var state = FinState<FinEfiCertificate>()
    @State private var probes: [FinEfiProbe]?
    @State private var importing = false
    @State private var confirmRemove = false
    @State private var running = false

    private static var types: [UTType] {
        [UTType.pkcs12] + ["p12", "pfx"].compactMap { UTType(filenameExtension: $0) }
    }

    var body: some View {
        Section {
            if let c = state.value {
                if !c.present {
                    Text("Para gerar o extrato da conta Efí, envie o certificado da sua aplicação. Na Efí: API › Meus certificados, gere o certificado do mesmo ambiente desta conta (\(c.environment == "PRODUCTION" ? "produção" : "homologação")) e baixe o arquivo .p12.")
                        .font(.orvya(.footnote))
                    if canEdit {
                        Button { importing = true } label: { Label("Enviar certificado (.p12)", systemImage: "doc.badge.plus") }
                            .orvyaAddField()
                            .disabled(running)
                            .accessibilityIdentifier("financial.certificado.enviar")
                    } else {
                        Text("Somente administradores podem enviar o certificado.").font(.orvya(.footnote)).foregroundStyle(.secondary)
                    }
                } else {
                    InfoRow(label: "Impressão digital", value: c.fingerprint)
                    InfoRow(label: "Válido até", value: c.expiresAt.map { BR.date($0, timeZone: .saoPaulo) } ?? "Não informado no arquivo")
                    InfoRow(label: "Extrato sincronizado", value: c.statementSyncedAt.map { BR.dateTime($0, timeZone: .saoPaulo) } ?? "Aguardando a primeira sincronização")
                    if c.expired == true {
                        BannerView(text: "O certificado venceu. Gere um novo na Efí e envie aqui para voltar a atualizar saldo e extrato.", tone: .danger)
                    } else if c.expiringSoon == true {
                        BannerView(text: "O certificado vence em \(c.expiresAt.map { BR.date($0, timeZone: .saoPaulo) } ?? "breve"). Gere um novo na Efí antes do vencimento.")
                    }
                    if canEdit {
                        Button("Testar") { Task { await runTest() } }.disabled(running)
                        Button("Trocar certificado") { importing = true }.disabled(running)
                        Button("Remover", role: .destructive) { confirmRemove = true }.disabled(running)
                    }
                }
                if let probes {
                    ForEach(probes, id: \.scope) { p in
                        Label(p.label, systemImage: p.ok ? "checkmark" : "xmark")
                            .foregroundStyle(p.ok ? Color.statusSuccess : Color.statusDanger)
                            .accessibilityLabel("\(p.label): \(p.ok ? "autorizado" : "recusado")")
                    }
                    if probes.contains(where: { !$0.ok }) {
                        Text("Escopos recusados: ative-os na aplicação da Efí (API › Aplicações › editar escopos) e toque em Testar.").font(.orvya(.footnote)).foregroundStyle(.secondary)
                    }
                }
                if running { ProgressView() }
            } else if let error = state.error {
                ErrorStateView(error: error) { await load() }
            } else {
                ProgressView()
            }
        } header: {
            Text("Certificado da API Pix (extrato)")
        }
        .task { await load() }
        .fileImporter(isPresented: $importing, allowedContentTypes: Self.types) { result in
            switch result {
            case let .success(url):
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                guard let data = try? Data(contentsOf: url) else {
                    toasts.error("Não foi possível ler o arquivo do certificado.")
                    return
                }
                let file = FinUpload(name: url.lastPathComponent, data: data, mimeType: "application/x-pkcs12")
                Task { await upload(file) }
            case let .failure(error):
                toasts.error(error)
            }
        }
        .confirmationDialog("Remover certificado?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remover", role: .destructive) { Task { await remove() } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("O saldo e o extrato da conta deixam de ser atualizados. As cobranças não são afetadas.")
        }
    }

    private func load() async { await state.load { try await session.finCharges.efiCertificate(accountId: accountId) } }

    private func done(_ c: FinEfiCertificate) {
        state.set(c)
        probes = c.probes
    }

    private func upload(_ file: FinUpload) async {
        guard file.data.count <= 64 * 1024 else {
            toasts.error("O certificado deve ter no máximo 64 KB.")
            return
        }
        running = true
        defer { running = false }
        do {
            let c = try await session.finCharges.uploadEfiCertificate(accountId: accountId, file: file)
            done(c)
            if c.probes?.contains(where: { !$0.ok }) == true {
                toasts.info("Certificado salvo, mas a Efí recusou alguns escopos. Confira os escopos testados.")
            } else {
                toasts.success("Certificado salvo. O extrato será sincronizado em instantes.")
            }
        } catch {
            toasts.error(error)
        }
    }

    private func runTest() async {
        running = true
        defer { running = false }
        do {
            let c = try await session.finCharges.testEfiCertificate(accountId: accountId)
            done(c)
            if c.probes?.contains(where: { !$0.ok }) == true { toasts.info("A Efí recusou alguns escopos do certificado.") } else { toasts.success("Certificado testado com sucesso.") }
        } catch {
            toasts.error(error)
        }
    }

    private func remove() async {
        running = true
        defer { running = false }
        do {
            try await session.finCharges.deleteEfiCertificate(accountId: accountId)
            probes = nil
            toasts.success("Certificado removido.")
            await load()
        } catch {
            toasts.error(error)
        }
    }
}

/// Saldo e extrato Pix da conta Efí (no web, em Relatórios), com sincronização, exportação CSV e comprovante.
struct FinEfiStatementView: View {
    let accountId: String

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var balance = FinState<FinEfiBalance>()
    @State private var lines: [FinEfiStatementLine] = []
    @State private var statement: FinEfiStatement?
    @State private var error: Error?
    @State private var page = 1
    @State private var loadingMore = false
    @State private var direction = ""
    @State private var period = FinChargePeriod.thisMonth
    @State private var q = ""
    @State private var previewer = FilePreviewer()

    private var key: String { "\(direction)|\(period.rawValue)|\(q)" }

    var body: some View {
        List {
            Group {
                Section {
                    if let b = balance.value {
                        InfoRow(label: "Saldo disponível", value: BR.money(b.available))
                        if let blocked = b.blocked { InfoRow(label: "Bloqueado", value: BR.money(blocked)) }
                        if let at = b.at { Text("Consultado \(BR.relative(at))").font(.orvya(.caption)).foregroundStyle(.secondary) }
                    } else if let e = balance.error {
                        Text((e as? APIError)?.userMessage ?? APIError.genericMessage).font(.orvya(.footnote)).foregroundStyle(.secondary)
                    } else {
                        ProgressView()
                    }
                } header: { Text("Saldo") }
                Section {
                    Picker("Período", selection: $period) { ForEach(FinChargePeriod.allCases, id: \.self) { Text($0.label).tag($0) } }
                    Picker("Tipo", selection: $direction) {
                        Text("Entradas e saídas").tag("")
                        Text("Entradas").tag("IN")
                        Text("Saídas").tag("OUT")
                    }
                    if let t = statement?.totals {
                        InfoRow(label: "Entradas", value: BR.money(t.in))
                        InfoRow(label: "Saídas", value: BR.money(t.out))
                        InfoRow(label: "Resultado", value: BR.money(t.net))
                    }
                }
                Section("Movimentações") {
                    if let error, lines.isEmpty {
                        ErrorStateView(error: error) { await reload() }
                    } else if lines.isEmpty && statement != nil {
                        Text("Nenhuma movimentação no período.").foregroundStyle(.secondary)
                    }
                    ForEach(lines) { l in
                        // Só as movimentações com comprovante (Pix e devoluções) são tocáveis: as demais eram botões sem ação.
                        Group {
                            if Self.hasReceipt(l) {
                                Button {
                                    Task { await previewer.open({ try await session.finCharges.efiReceipt(accountId: accountId, lineId: l.id) }, toasts: toasts) }
                                } label: {
                                    lineRow(l)
                                }
                            } else {
                                lineRow(l)
                            }
                        }
                        .task {
                            if l.id == lines.last?.id { await loadMore() }
                        }
                    }
                    if loadingMore { ProgressView() }
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .listStyle(.insetGrouped)
        .navigationTitle("Extrato da Efí")
        .navigationBarTitleDisplayMode(.inline)
        .orvyaSearch(text: $q, prompt: "Buscar no extrato")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { Group {
                Menu {
                    Button { Task { await sync() } } label: { Label("Sincronizar", systemImage: "arrow.clockwise") }
                    Button { Task { await export() } } label: { Label("Exportar CSV", systemImage: "square.and.arrow.down") }
                } label: { Label("Mais", systemImage: "ellipsis") }
            }.orvyaHeaderTint() }
        }
        .task { await balance.load { try await session.finCharges.efiBalance(accountId: accountId) } }
        .task(id: key) {
            // Espera a digitação na busca, como nas demais listas (antes, uma consulta por tecla).
            if !q.isEmpty { try? await Task.sleep(nanoseconds: 300_000_000) }
            guard !Task.isCancelled else { return }
            await reload()
        }
        .refreshable {
            await balance.load { try await session.finCharges.efiBalance(accountId: accountId, fresh: true) }
            await reload()
        }
        .filePreview(previewer)
    }

    private var range: (from: LocalDate?, to: LocalDate?) { period.range(today: session.finAccess.today) }

    /// Pix e devoluções têm comprovante na Efí.
    private static func hasReceipt(_ l: FinEfiStatementLine) -> Bool {
        ["PIX_IN", "PIX_OUT", "REFUND_IN", "REFUND_OUT"].contains { $0 == l.source }
    }

    private func lineRow(_ l: FinEfiStatementLine) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(l.counterpartName ?? l.sourceLabel ?? "Movimentação").foregroundStyle(Color.orvyaInk)
                Text([l.sourceLabel, l.date.flatMap { LocalDate(iso: $0) }.map { BR.date($0) }, l.statusLabel].compactMap { $0 }.joined(separator: " · "))
                    .font(.orvya(.caption)).foregroundStyle(.secondary)
            }
            Spacer()
            Text((l.direction == "OUT" ? "− " : "") + BR.money(l.amount))
                .font(.orvya(.body).monospacedDigit())
                .foregroundStyle(l.direction == "IN" ? Color.statusSuccess : Color.statusDanger)
        }
    }

    private func reload() async {
        page = 1
        do {
            let s = try await session.finCharges.efiStatement(accountId: accountId, from: range.from, to: range.to, direction: direction.isEmpty ? nil : direction, q: q, page: 1)
            statement = s
            lines = s.items
            error = nil
        } catch APIError.cancelled {
        } catch {
            self.error = error
        }
    }

    private func loadMore() async {
        guard let s = statement, s.hasMore, !loadingMore else { return }
        loadingMore = true
        defer { loadingMore = false }
        if let next = try? await session.finCharges.efiStatement(accountId: accountId, from: range.from, to: range.to, direction: direction.isEmpty ? nil : direction, q: q, page: page + 1) {
            page += 1
            statement = next
            lines += next.items
        }
    }

    private func sync() async {
        do {
            try await session.finCharges.syncEfiStatement(accountId: accountId)
            toasts.success("Sincronização do extrato solicitada.")
            await reload()
        } catch {
            toasts.error(error)
        }
    }

    private func export() async {
        let r = range
        let d = direction.isEmpty ? nil : direction
        let query = q
        await previewer.open({ try await session.finCharges.exportEfiStatement(accountId: accountId, from: r.from, to: r.to, direction: d, q: query) }, toasts: toasts)
    }
}
