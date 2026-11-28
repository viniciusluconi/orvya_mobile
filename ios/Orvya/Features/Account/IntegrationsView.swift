import OrvyaKit
import SwiftUI

/// Configurações › Integrações: do escritório (ODSign e Cobranças) e pessoais (Agenda no calendário e Conta Google).
struct IntegrationsView: View {
    @Environment(SessionStore.self) private var session
    @State private var settings: PublicSettings?

    init() {}

    var body: some View {
        let me = session.me
        List {
            Section("Do escritório") {
                if me?.flag("odsign") == true {
                    NavigationLink { IntegrationOdsignView() } label: { Label("ODSign", systemImage: "signature") }
                        .accessibilityIdentifier("integrations.odsign")
                }
                if me?.membership?.can(.financialAccess) == true {
                    NavigationLink { IntegrationChargesView() } label: { Label("Cobranças", systemImage: "banknote") }
                        .accessibilityIdentifier("integrations.charges")
                }
                if me?.flag("odsign") != true && me?.membership?.can(.financialAccess) != true {
                    Text("Nenhuma integração do escritório disponível para o seu acesso.").font(.footnote).foregroundStyle(.secondary)
                }
            }
            Section("Pessoais") {
                NavigationLink { ProfileTimeZoneView() } label: {
                    LabeledContent {
                        Text(ProfileView.timeZoneLabel(me?.preferences?.timezone))
                    } label: {
                        Label("Agenda no calendário", systemImage: "calendar")
                    }
                }
                .accessibilityIdentifier("integrations.agenda")
                if me?.user.google != nil || settings?.googleLoginEnabled == true {
                    NavigationLink { ProfileSecurityView() } label: {
                        LabeledContent {
                            if me?.user.google != nil { StatusBadge(text: "Conectada", tone: .success) }
                        } label: {
                            Label("Conta Google", systemImage: "person.crop.circle")
                        }
                    }
                    .accessibilityIdentifier("integrations.google")
                }
            }
            Section {
                NavigationLink(value: AppRoute.module("support")) {
                    Label("Precisa de ajuda com alguma integração? Acesse o Suporte.", systemImage: "questionmark.circle")
                }
            }
        }
        .navigationTitle("Integrações")
        .task { settings = try? await AccountProfileService(client: session.client).publicSettings() }
        .accessibilityIdentifier("account.lista")
    }
}

// MARK: - ODSign

struct IntegrationOdsignView: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(AppRouter.self) private var router

    @State private var state: LoadState<IntegrationOdsignConnection> = .idle
    @State private var runner = ActionRunner()
    @State private var browser: AccountWebPage?
    @State private var waitingAttempt: String?
    @State private var confirming: IntegrationOdsignAttempt?
    @State private var confirmDisconnect = false

    private var service: IntegrationsService { IntegrationsService(client: session.client) }

    var body: some View {
        AccountLoadView(state: state, retry: { await load(refresh: true) }) { c in
            content(c)
        }
        .navigationTitle("ODSign")
        .navigationBarTitleDisplayMode(.inline)
        .task { if state.value == nil { state = .loading; await load(refresh: true) } }
        .accountSafariSheet($browser)
        .task(id: waitingAttempt) { await pollAttempt() }
        .confirmationDialog("Desconectar o ODSign?", isPresented: $confirmDisconnect, titleVisibility: .visible) {
            Button("Desconectar", role: .destructive) { Task { await disconnect() } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("O Orvya para de enviar e de acompanhar envelopes, e a conexão é desfeita também no ODSign. Envelopes, vínculos e preferências continuam no Orvya.")
        }
        .confirmationDialog(confirmTitle, isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }), titleVisibility: .visible, presenting: confirming) { a in
            Button("Confirmar") { Task { await decide(a, confirm: true) } }
            Button("Cancelar", role: .cancel) { Task { await decide(a, confirm: false) } }
        } message: { a in
            Text(a.message ?? "Confirme a conta ODSign que será usada pelo escritório.")
        }
    }

    private var confirmTitle: String {
        guard let r = confirming?.result else { return "Confirmar conexão" }
        if let previous = r.previousAccountName, let next = r.accountName { return "Trocar \(previous) por \(next)?" }
        return r.accountName.map { "Conectar \($0)?" } ?? "Confirmar conexão"
    }

    @ViewBuilder
    private func content(_ c: IntegrationOdsignConnection) -> some View {
        let tz = session.me?.timeZone ?? .saoPaulo
        List {
            if !c.canManage {
                Section {
                    BannerView(text: c.connected ? "A conta ODSign \(c.account?.name ?? "") está conectada. Só administradores do escritório configuram a integração." : "Peça a um administrador para conectar a conta ODSign do escritório.", tone: .info, systemImage: "info.circle")
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            } else {
                Section {
                    if c.status == nil {
                        Text("Conecte a conta ODSign do escritório para enviar documentos para assinatura eletrônica.").font(.footnote)
                        Button { Task { await start(.connect) } } label: { Label("Conectar com ODSign", systemImage: "link") }
                            .disabled(runner.isRunning || c.oauthAvailable != true || waitingAttempt != nil)
                            .accessibilityIdentifier("integrations.odsign.connect")
                        Button { Task { await start(.signup) } } label: { Label("Criar conta no ODSign", systemImage: "person.badge.plus") }
                            .disabled(runner.isRunning || c.oauthAvailable != true || waitingAttempt != nil)
                    } else {
                        InfoRow(label: "Conta", value: c.account?.name ?? "—")
                        if let a = c.connectedAs { InfoRow(label: "Conectada como", value: a.name + (a.roleLabel.map { " · \($0)" } ?? "")) }
                        if let b = c.connectedBy { InfoRow(label: "Conectada por", value: b.name + (c.connectedAt.map { " em \(BR.dateTime($0, timeZone: tz))" } ?? "")) }
                        InfoRow(label: "Última conferência", value: c.lastCheckedAt.map { BR.dateTime($0, timeZone: tz) } ?? "—")
                    }
                    if waitingAttempt != nil {
                        HStack {
                            ProgressView()
                            Text("Aguardando a autorização no ODSign…").font(.footnote)
                            Spacer()
                            Button("Cancelar") { Task { await cancelWaiting() } }.buttonStyle(.borderless)
                        }
                    }
                } header: {
                    HStack {
                        Text("Conta ODSign")
                        Spacer()
                        StatusBadge(text: c.statusLabel ?? "Não conectada", tone: c.status == "ACTIVE" ? .success : c.status == "ACCOUNT_INACTIVE" ? .warning : c.status == nil ? .neutral : .danger)
                    }
                }
                if c.stopped {
                    Section {
                        BannerView(text: c.reason ?? c.lastError ?? (c.status == "ACCOUNT_INACTIVE" ? "Envios e downloads voltam sozinhos quando a conta for reativada no ODSign." : "Os envelopes e os vínculos continuam no Orvya."),
                                   tone: c.status == "ACCOUNT_INACTIVE" ? .warning : .danger)
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
                if c.status != nil {
                    Section {
                        if c.needsReconnect {
                            Button { Task { await start(.connect) } } label: { Label("Reconectar", systemImage: "link") }
                                .disabled(runner.isRunning || c.oauthAvailable != true || waitingAttempt != nil)
                        }
                        if c.connected {
                            Button { Task { await test() } } label: { Label("Atualizar dados", systemImage: "arrow.clockwise") }
                                .disabled(runner.isRunning)
                            Button { Task { await start(.switch) } } label: { Label("Trocar de conta", systemImage: "arrow.left.arrow.right") }
                                .disabled(runner.isRunning || c.oauthAvailable != true || waitingAttempt != nil)
                        }
                        Button(role: .destructive) { confirmDisconnect = true } label: { DestructiveLabel("Desconectar", systemImage: "xmark.circle") }
                            .disabled(runner.isRunning)
                    }
                    Section {
                        Toggle("Guardar o PDF assinado nos documentos do contato ou do processo vinculado", isOn: Binding(get: { c.autoArchive == true }, set: { v in Task { await setAutoArchive(v) } }))
                            .disabled(runner.isRunning)
                        InfoRow(label: "Última sincronização", value: c.lastSyncAt.map { "\(BR.dateTime($0, timeZone: tz)) (\(BR.relative($0)))" } ?? "Importando os envelopes da conta…")
                        Button { Task { await sync() } } label: { Label("Sincronizar agora", systemImage: "arrow.triangle.2.circlepath") }
                            .disabled(!c.connected || runner.isRunning)
                        NavigationLink(value: AppRoute.module("odsign")) { Label("Ver envelopes", systemImage: "tray.full") }
                    } header: {
                        Text("Documentos assinados e sincronização")
                    } footer: {
                        Text("Cada envelope pode mudar essa escolha.")
                    }
                    if c.plan != nil {
                        Section {
                            InfoRow(label: "Plano", value: c.planName ?? "—")
                            InfoRow(label: "Situação", value: [c.planStatusLabel, c.planUntil.map { "até \(BR.date($0, timeZone: .utc))" }].compactMap { $0 }.joined(separator: " "))
                            ForEach(c.planUsage, id: \.label) { u in
                                VStack(alignment: .leading, spacing: 4) {
                                    LabeledContent(u.label, value: u.text)
                                    if let f = u.fraction {
                                        ProgressView(value: f).tint(f >= 0.9 ? Color.statusWarning : Color.brandPrimary)
                                    }
                                }
                            }
                            if let link = c.planLink {
                                Button { browser = AccountWebPage(url: link) } label: { Label("Mudar de plano no ODSign", systemImage: "arrow.up.right.square") }
                            }
                        } header: {
                            Text("Plano no ODSign")
                        }
                    }
                }
            }
        }
        .refreshable { await load(refresh: true) }
    }

    private func load(refresh: Bool = false) async {
        state = await accountFetch(state) { try await service.odsignConnection(refresh: refresh) }
    }

    private func apply(_ c: IntegrationOdsignConnection) { state = .loaded(c) }

    private func start(_ mode: IntegrationsService.OdsignConnectMode) async {
        var started: IntegrationOdsignStart?
        let ok = await runner.run { _ in started = try await service.startOdsignOAuth(mode: mode) }
        guard ok, let started, let url = URL(string: started.authorizeUrl) else {
            if let e = runner.error { toasts.error(e.userMessage) }
            return
        }
        waitingAttempt = started.attemptId
        browser = AccountWebPage(url: url)
    }

    /// Consulta a tentativa a cada 2 s, por até 10 minutos, enquanto o ODSign autoriza no navegador.
    private func pollAttempt() async {
        guard let id = waitingAttempt else { return }
        let deadline = Date().addingTimeInterval(600)
        while !Task.isCancelled, waitingAttempt == id {
            if Date() > deadline {
                waitingAttempt = nil
                toasts.error("A tentativa de conexão venceu. Comece de novo pelo botão Conectar com ODSign.")
                return
            }
            if let attempt = try? await service.odsignAttempt(id: id), !attempt.isPending {
                waitingAttempt = nil
                browser = nil
                await finish(attempt)
                return
            }
            try? await Task.sleep(nanoseconds: 2_000_000_000)
        }
    }

    private func finish(_ attempt: IntegrationOdsignAttempt) async {
        switch attempt.status {
        case "CONFIRM":
            confirming = attempt
        case "CONNECTED":
            let r = attempt.result
            toasts.success(r?.accountName.map { "ODSign conectado: \($0)\(r?.planName.map { " (plano \($0))" } ?? "")" } ?? "ODSign conectado.")
            await load(refresh: true)
            await session.refresh()
        case "CANCELED":
            toasts.info(attempt.message ?? "A conexão foi cancelada.")
        default:
            toasts.error(attempt.message ?? "Não foi possível conectar o ODSign.")
        }
    }

    private func decide(_ attempt: IntegrationOdsignAttempt, confirm: Bool) async {
        confirming = nil
        var result: IntegrationOdsignAttempt?
        let ok = await runner.run { _ in
            result = confirm ? try await service.confirmOdsignAttempt(id: attempt.id) : try await service.cancelOdsignAttempt(id: attempt.id)
        }
        if ok, let result { await finish(result) } else if let e = runner.error { toasts.error(e.userMessage) }
    }

    private func cancelWaiting() async {
        guard let id = waitingAttempt else { return }
        waitingAttempt = nil
        browser = nil
        var result: IntegrationOdsignAttempt?
        let ok = await runner.run { _ in result = try await service.cancelOdsignAttempt(id: id) }
        if ok, let result { await finish(result) }
    }

    private func test() async {
        var updated: IntegrationOdsignConnection?
        let ok = await runner.run { _ in updated = try await service.testOdsign() }
        if ok, let updated {
            apply(updated)
            toasts.success(updated.message ?? "Dados atualizados.")
        } else {
            await load()
            if let e = runner.error { toasts.error(e.userMessage) }
        }
    }

    private func setAutoArchive(_ on: Bool) async {
        await runner.perform(toasts, success: "Preferência salva.") { _ in
            let updated = try await service.setOdsignAutoArchive(on)
            apply(updated)
        }
    }

    private func sync() async {
        var r: IntegrationSyncResult?
        let ok = await runner.run { _ in r = try await service.syncOdsign() }
        if ok, let r {
            toasts.success("Sincronizado: \(r.imported) novo(s) e \(r.updated) alterado(s).")
            await load()
        } else if let e = runner.error {
            toasts.error(e.userMessage)
        }
    }

    private func disconnect() async {
        var r: IntegrationOdsignConnection?
        let ok = await runner.run { _ in r = try await service.disconnectOdsign() }
        if ok {
            toasts.success(r?.revokedOnOdsign == false
                ? "ODSign desconectado no Orvya. O ODSign não respondeu: confira em Configurações › API › Aplicativos conectados, no ODSign."
                : "ODSign desconectado. Os envelopes e os vínculos continuam no Orvya.")
            await load()
            await session.refresh()
        } else if let e = runner.error {
            toasts.error(e.userMessage)
        }
    }
}

// MARK: - Cobranças

/// Situação do credenciamento de cobranças de cada conta financeira (Asaas ou Efí Bank), com a verificação do webhook
/// e o descredenciamento. O credenciamento (chaves de API e certificado .p12) fica no Orvya pelo navegador.
struct IntegrationChargesView: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts

    @State private var accounts: LoadState<[IntegrationFinancialAccount]> = .idle
    @State private var accountId: String?
    @State private var provider: LoadState<IntegrationChargeProvider> = .idle
    @State private var confirmDisconnect = false
    @State private var runner = ActionRunner()

    private var service: IntegrationsService { IntegrationsService(client: session.client) }
    private var canEdit: Bool {
        session.member?.can(.financialAccess) == true && session.member?.can(.adminAccess) == true && session.me?.isReadOnly != true
    }

    var body: some View {
        AccountLoadView(state: accounts, retry: loadAccounts) { list in
            if list.isEmpty {
                ContentUnavailableView {
                    Label("Nenhuma conta financeira", systemImage: "building.columns")
                } description: {
                    Text("O credenciamento é feito numa conta financeira.")
                } actions: {
                    NavigationLink(value: AppRoute.module("financial")) { Text("Abrir o Financeiro") }
                        .buttonStyle(.bordered)
                }
            } else {
                List {
                    Section {
                        if list.count > 1 {
                            Picker("Conta financeira", selection: Binding(get: { accountId ?? "" }, set: { accountId = $0 })) {
                                ForEach(list) { Text($0.label).tag($0.id) }
                            }
                        } else if let only = list.first {
                            LabeledContent("Conta financeira", value: only.name)
                        }
                    }
                    providerSection
                }
                .refreshable { await loadProvider() }
            }
        }
        .navigationTitle("Cobranças")
        .navigationBarTitleDisplayMode(.inline)
        .task { if accounts.value == nil { accounts = .loading; await loadAccounts() } }
        .task(id: accountId) { if accountId != nil { provider = .loading; await loadProvider() } }
        .confirmationDialog("Descredenciar a conta?", isPresented: $confirmDisconnect, titleVisibility: .visible) {
            Button("Descredenciar", role: .destructive) {
                Task {
                    guard let id = accountId else { return }
                    let ok = await runner.perform(toasts, success: "Conta descredenciada.") { _ in try await service.disconnectChargeProvider(accountId: id) }
                    if ok { await loadProvider(); await loadAccounts() }
                }
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("A conta deixa de emitir cobranças pelo provedor. As cobranças já emitidas continuam no provedor.")
        }
    }

    @ViewBuilder
    private var providerSection: some View {
        let tz = session.me?.timeZone ?? .saoPaulo
        switch provider {
        case .idle, .loading:
            Section { ProgressView() }
        case let .failed(error):
            Section { ErrorStateView(error: error) { await loadProvider() } }
        case let .loaded(p):
            Section {
                if p.provider == nil || !p.enabled && p.status == nil {
                    Text("Esta conta ainda não emite cobranças. O credenciamento com o Asaas ou o Efí Bank pede a chave de API (e, no Efí, o certificado .p12) e é feito no Orvya pelo navegador, em Configurações › Integrações › Cobranças.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    InfoRow(label: "Provedor", value: p.providerLabel)
                    InfoRow(label: "Ambiente", value: p.environmentLabel)
                    InfoRow(label: "Chave", value: p.keyMasked)
                    InfoRow(label: "Situação", value: p.statusLabel)
                    InfoRow(label: "Credenciada em", value: p.credentialedAt.map { BR.dateTime($0, timeZone: tz) })
                    InfoRow(label: "Último evento", value: p.lastEventAt.map { BR.dateTime($0, timeZone: tz) })
                    if let url = p.webhookUrl, p.status == "WEBHOOK_PENDING" {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Endereço do webhook").font(.caption).foregroundStyle(.secondary)
                            Text(url).font(.footnote).textSelection(.enabled)
                            ShareLink(item: url) { Label("Compartilhar endereço", systemImage: "square.and.arrow.up") }
                        }
                    }
                }
            } header: {
                HStack {
                    Text("Credenciamento")
                    Spacer()
                    if p.enabled { StatusBadge(text: "Conta credenciada", tone: .success) } else if p.status == "WEBHOOK_PENDING" { StatusBadge(text: "Pendente", tone: .warning) }
                }
            }
            if canEdit, p.provider != nil, p.enabled || p.status != nil {
                Section {
                    if p.provider == "ASAAS" {
                        Button { Task { await verify() } } label: { Label("Verificar webhook", systemImage: "checkmark.shield") }
                            .disabled(runner.isRunning)
                    }
                    Button(role: .destructive) { confirmDisconnect = true } label: { DestructiveLabel("Descredenciar", systemImage: "xmark.circle") }
                        .disabled(runner.isRunning)
                }
            }
        }
    }

    private func loadAccounts() async {
        accounts = await accountFetch(accounts) { try await service.financialAccounts() }
        if accountId == nil, let list = accounts.value { accountId = IntegrationFinancialAccount.preferred(list)?.id }
    }

    private func loadProvider() async {
        guard let id = accountId else { return }
        provider = await accountFetch(provider) { try await service.chargeProvider(accountId: id) }
    }

    private func verify() async {
        guard let id = accountId else { return }
        var status: IntegrationWebhookStatus?
        let ok = await runner.run { _ in status = try await service.verifyChargeWebhook(accountId: id) }
        if ok {
            toasts.success(status?.status == "ACTIVE" ? "Webhook ativo." : "Webhook ainda pendente. Confira o cadastro no painel do Asaas.")
            await loadProvider()
        } else if let e = runner.error {
            toasts.error(e.userMessage)
        }
    }
}
