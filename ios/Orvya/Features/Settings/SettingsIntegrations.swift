import OrvyaKit
import SwiftUI

/// Configurações › Integrações (`/app/integrations` do web): do escritório, a conexão com o ODSign e o credenciamento
/// de cobranças por conta financeira; pessoais, a agenda no calendário e a conta Google.
struct CfgIntegrationsScreen: View {
    @Environment(SessionStore.self) private var session

    var body: some View {
        AcctScroll {
            Text("Do escritório").font(.oFootnote).foregroundStyle(Color.oTextMuted).accessibilityAddTraits(.isHeader)
            if session.me?.flag("odsign") == true {
                CfgOdsignCard()
            }
            if session.member?.can(.financialAccess) == true {
                CfgChargesCard()
            }
            if session.me?.flag("odsign") != true && session.member?.can(.financialAccess) != true {
                AcctFootnote("Nenhuma integração do escritório disponível para o seu acesso.")
            }
            Text("Pessoais").font(.oFootnote).foregroundStyle(Color.oTextMuted).accessibilityAddTraits(.isHeader).padding(.top, OSpace.sm)
            ORowGroup {
                AcctNavLink("Agenda no calendário", subtitle: "Apple Calendar, Google Agenda e Outlook", icon: .calendarAlt) {
                    ProfCalendarScreen()
                }
                ODivider()
                AcctNavLink("Conta Google e ID Apple", subtitle: "Entre no Orvya com um toque", icon: .user,
                            value: session.me?.user.google != nil ? "Conectada" : nil) {
                    ProfSecurityScreen()
                }
            }
        }
        .navigationTitle("Integrações")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - ODSign

private struct CfgOdsignCard: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts

    @State private var connection: LoadState<IntegrationOdsignConnection> = .idle
    @State private var runner = ActionRunner()
    @State private var confirmDisconnect = false
    @State private var page: AcctWebPage?
    @State private var attemptId: String?
    @State private var pendingConfirm: IntegrationOdsignAttempt?

    private var service: IntegrationsService { IntegrationsService(client: session.client) }

    var body: some View {
        OSectionCard("ODSign (assinatura eletrônica)", icon: .fileSignature, trailing: { statusBadge }) {
            content
        }
        .task { if case .idle = connection { await load(refresh: false) } }
        .task(id: attemptId) { await pollAttempt() }
        .acctSafariSheet($page)
        .confirmationDialog("Desconectar o ODSign?", isPresented: $confirmDisconnect, titleVisibility: .visible) {
            Button("Desconectar", role: .destructive) { Task { await disconnect() } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Os envelopes já enviados continuam no ODSign. O Orvya deixa de enviar e acompanhar novos envelopes até uma nova conexão.")
        }
        .confirmationDialog("Trocar a conta do ODSign?", isPresented: isPresent($pendingConfirm), titleVisibility: .visible, presenting: pendingConfirm) { a in
            Button("Conectar \(a.result?.accountName ?? "esta conta")") { Task { await confirmAttempt(a) } }
            Button("Cancelar", role: .cancel) { Task { await cancelAttempt(a.id) } }
        } message: { a in
            Text(a.message ?? "A conta \(a.result?.previousAccountName ?? "atual") será substituída por \(a.result?.accountName ?? "outra conta").")
        }
    }

    @ViewBuilder
    private var statusBadge: some View {
        if let c = connection.value, let status = c.status {
            switch status {
            case "ACTIVE": OBadge("Conectada", tone: .success)
            case "ACCOUNT_INACTIVE": OBadge("Conta parada", tone: .warning)
            default: OBadge(c.statusLabel ?? "Reconexão necessária", tone: .danger)
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch connection {
        case .idle, .loading:
            ProgressView().frame(maxWidth: .infinity)
        case let .failed(error):
            VStack(alignment: .leading, spacing: OSpace.sm) {
                OBanner((error as? APIError)?.userMessage ?? APIError.genericMessage, tone: .danger)
                OButton("Tentar novamente", variant: .ghost, size: .small) { Task { await load(refresh: false) } }
            }
        case let .loaded(c):
            VStack(alignment: .leading, spacing: OSpace.md) {
                if attemptId != nil {
                    HStack(spacing: OSpace.sm) {
                        ProgressView()
                        Text("Aguardando a autorização no ODSign…").font(.oSubheadline).foregroundStyle(Color.oText)
                        Spacer()
                        OButton("Cancelar", variant: .cancel, size: .small) { if let id = attemptId { Task { await cancelAttempt(id) } } }
                    }
                }
                if c.connected { connectedBody(c) } else { disconnectedBody(c) }
            }
        }
    }

    @ViewBuilder
    private func connectedBody(_ c: IntegrationOdsignConnection) -> some View {
        let tz = session.acctTimeZone
        if let message = c.message ?? c.lastError, c.stopped {
            OBanner(message, tone: c.needsReconnect ? .danger : .warning)
        }
        VStack(alignment: .leading, spacing: 0) {
            AcctValueRow("Conta", value: c.account?.name ?? "—")
            if let plan = c.planName {
                ODivider()
                AcctValueRow("Plano no ODSign", value: [plan, c.planStatusLabel].compactMap { $0 }.joined(separator: " · "))
            }
            if let person = c.connectedAs {
                ODivider()
                AcctValueRow("Conectado como", value: [person.name, person.roleLabel].compactMap { $0 }.joined(separator: " · "))
            }
            if let by = c.connectedBy {
                ODivider()
                AcctValueRow("Conectado por", value: "\(by.name)\(c.connectedAt.map { " em \(BR.date($0, timeZone: tz))" } ?? "")")
            }
            if let sync = c.lastSyncAt {
                ODivider()
                AcctValueRow("Última sincronização", value: BR.dateTime(sync, timeZone: tz))
            }
        }
        if !c.planUsage.isEmpty {
            VStack(alignment: .leading, spacing: OSpace.sm) {
                ForEach(Array(c.planUsage.enumerated()), id: \.offset) { _, line in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(line.label).font(.oSubheadline).foregroundStyle(Color.oText)
                            Spacer()
                            Text(line.text).font(.oFootnoteMedium).foregroundStyle(Color.oTextMuted)
                        }
                        if let f = line.fraction { OProgressBar(value: f, tone: f >= 0.9 ? .warning : .primary) }
                    }
                }
            }
        }
        if c.canManage {
            OToggleRow("Arquivar envelopes concluídos", subtitle: "Arquiva no ODSign os envelopes concluídos depois de baixar os documentos.",
                       isOn: Binding(get: { c.autoArchive == true }, set: { v in Task { await setAutoArchive(v) } }))
                .disabled(runner.isRunning)
            actions(c)
        }
    }

    private func actions(_ c: IntegrationOdsignConnection) -> some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            HStack(spacing: OSpace.sm) {
                OButton("Atualizar dados", icon: .syncAlt, variant: .secondary, size: .small) { Task { await test() } }
                OButton("Sincronizar", icon: .cloudDownload, variant: .secondary, size: .small) { Task { await sync() } }
            }
            .disabled(runner.isRunning)
            HStack(spacing: OSpace.sm) {
                if c.needsReconnect && c.oauthAvailable != false {
                    OButton("Reconectar", icon: .plug, size: .small) { Task { await startOAuth(.connect) } }
                } else if c.oauthAvailable != false {
                    OButton("Trocar conta", icon: .exchange, variant: .ghost, size: .small) { Task { await startOAuth(.`switch`) } }
                }
                OButton("Desconectar", variant: .dangerGhost, size: .small) { confirmDisconnect = true }
            }
            .disabled(runner.isRunning || attemptId != nil)
        }
    }

    @ViewBuilder
    private func disconnectedBody(_ c: IntegrationOdsignConnection) -> some View {
        Text(c.reason ?? "Conecte a conta do escritório no ODSign para enviar documentos para assinatura eletrônica e acompanhar os envelopes no Orvya.")
            .font(.oSubheadline).foregroundStyle(Color.oTextMuted).fixedSize(horizontal: false, vertical: true)
        if c.revokedOnOdsign == true {
            OBanner("O acesso do Orvya foi revogado no ODSign. Conecte de novo para voltar a enviar envelopes.", tone: .warning)
        }
        if c.canManage && c.oauthAvailable != false {
            OButton("Conectar conta ODSign", icon: .plug, size: .small) { Task { await startOAuth(.connect) } }
                .disabled(runner.isRunning || attemptId != nil)
                .accessibilityIdentifier("settings.odsign.connect")
        } else if !c.canManage {
            AcctFootnote("Somente quem administra a integração conecta a conta do escritório.")
        }
    }

    // MARK: Ações

    private func load(refresh: Bool) async {
        do {
            connection = .loaded(try await service.odsignConnection(refresh: refresh))
        } catch APIError.cancelled {
        } catch {
            if case .loaded = connection, (error as? APIError)?.isNetwork == true { return }
            connection = .failed(error)
        }
    }

    private func setAutoArchive(_ on: Bool) async {
        let svc = service
        var updated: IntegrationOdsignConnection?
        let ok = await runner.acctPerform(toasts, success: on ? "Envelopes concluídos serão arquivados." : "Arquivamento automático desligado.") { _ in
            updated = try await svc.setOdsignAutoArchive(on)
        }
        if ok, let updated { connection = .loaded(updated) }
    }

    private func test() async {
        let svc = service
        var updated: IntegrationOdsignConnection?
        let ok = await runner.acctPerform(toasts, success: "Dados do ODSign atualizados.") { _ in updated = try await svc.testOdsign() }
        if ok, let updated { connection = .loaded(updated) }
    }

    private func sync() async {
        let svc = service
        var result: IntegrationSyncResult?
        let ok = await runner.run { _ in result = try await svc.syncOdsign() }
        if ok, let result {
            toasts.success("Sincronização concluída: \(result.imported) \(result.imported == 1 ? "envelope importado" : "envelopes importados") e \(result.updated) \(result.updated == 1 ? "atualizado" : "atualizados").")
            ChangeFeed.shared.bump(.envelopes)
            await load(refresh: false)
        } else if let e = runner.error {
            toasts.error(e.userMessage)
        }
    }

    private func disconnect() async {
        let svc = service
        var updated: IntegrationOdsignConnection?
        let ok = await runner.acctPerform(toasts, success: "ODSign desconectado.") { _ in updated = try await svc.disconnectOdsign() }
        if ok, let updated { connection = .loaded(updated) }
    }

    private func startOAuth(_ mode: IntegrationsService.OdsignConnectMode) async {
        let svc = service
        var start: IntegrationOdsignStart?
        let ok = await runner.run { _ in start = try await svc.startOdsignOAuth(mode: mode) }
        guard ok, let start, let url = URL(string: start.authorizeUrl) else {
            if let e = runner.error { toasts.error(e.userMessage) }
            return
        }
        attemptId = start.attemptId
        page = AcctWebPage(url: url)
    }

    /// Acompanha a tentativa no servidor (a cada 2 s, por até 10 minutos) enquanto a autorização acontece no navegador.
    private func pollAttempt() async {
        guard let id = attemptId else { return }
        let svc = service
        let deadline = Date().addingTimeInterval(600)
        while !Task.isCancelled, attemptId == id, Date() < deadline {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled, attemptId == id else { return }
            guard let attempt = try? await svc.odsignAttempt(id: id) else { continue }
            if attempt.isPending { continue }
            await finish(attempt)
            return
        }
        if attemptId == id { attemptId = nil }
    }

    private func finish(_ attempt: IntegrationOdsignAttempt) async {
        switch attempt.status {
        case "CONFIRM":
            page = nil
            pendingConfirm = attempt
        case "CONNECTED":
            page = nil
            attemptId = nil
            toasts.success("ODSign conectado\(attempt.result?.accountName.map { ": \($0)" } ?? "").")
            await load(refresh: true)
        default:
            page = nil
            attemptId = nil
            if attempt.status != "CANCELED" { toasts.error(attempt.message ?? "Não foi possível conectar o ODSign.") }
            await load(refresh: false)
        }
    }

    private func confirmAttempt(_ a: IntegrationOdsignAttempt) async {
        let svc = service
        var result: IntegrationOdsignAttempt?
        let ok = await runner.run { _ in result = try await svc.confirmOdsignAttempt(id: a.id) }
        attemptId = nil
        if ok, let result, result.status == "CONNECTED" {
            toasts.success("ODSign conectado\(result.result?.accountName.map { ": \($0)" } ?? "").")
        } else if let e = runner.error {
            toasts.error(e.userMessage)
        } else if let result {
            toasts.error(result.message ?? "Não foi possível conectar o ODSign.")
        }
        await load(refresh: true)
    }

    private func cancelAttempt(_ id: String) async {
        attemptId = nil
        page = nil
        _ = try? await service.cancelOdsignAttempt(id: id)
        await load(refresh: false)
    }
}

// MARK: - Cobranças

private struct CfgChargesCard: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts

    @State private var accounts: LoadState<[IntegrationFinancialAccount]> = .idle
    @State private var selectedId = ""
    @State private var provider: LoadState<IntegrationChargeProvider> = .idle
    @State private var runner = ActionRunner()
    @State private var confirmDisconnect = false

    private var service: IntegrationsService { IntegrationsService(client: session.client) }
    private var isAdmin: Bool { session.member?.can(.adminAccess) == true && session.me?.isReadOnly != true }

    var body: some View {
        OSectionCard("Cobranças (Asaas ou Efí Bank)", icon: .handHoldingUsd, trailing: { badge }) {
            content
        }
        .task { if case .idle = accounts { await loadAccounts() } }
        .task(id: selectedId) { if !selectedId.isEmpty { await loadProvider() } }
        .confirmationDialog("Descredenciar a conta?", isPresented: $confirmDisconnect, titleVisibility: .visible) {
            Button("Descredenciar", role: .destructive) { Task { await disconnect() } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("As cobranças já emitidas continuam no provedor. Novas cobranças por esta conta ficam bloqueadas até um novo credenciamento.")
        }
    }

    @ViewBuilder
    private var badge: some View {
        if let list = accounts.value {
            if list.contains(where: { $0.chargeEnabled == true }) {
                OBadge("Conta credenciada", tone: .success)
            } else if list.contains(where: { $0.chargeStatus == "WEBHOOK_PENDING" }) {
                OBadge("Pendente", tone: .warning)
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch accounts {
        case .idle, .loading:
            ProgressView().frame(maxWidth: .infinity)
        case let .failed(error):
            VStack(alignment: .leading, spacing: OSpace.sm) {
                OBanner((error as? APIError)?.userMessage ?? APIError.genericMessage, tone: .danger)
                OButton("Tentar novamente", variant: .ghost, size: .small) { Task { await loadAccounts() } }
            }
        case let .loaded(list):
            if list.isEmpty {
                Text("Nenhuma conta financeira. Cadastre uma conta no Financeiro para emitir cobranças.")
                    .font(.oSubheadline).foregroundStyle(Color.oTextMuted)
            } else {
                VStack(alignment: .leading, spacing: OSpace.md) {
                    if list.count > 1 {
                        OSelectField("Conta financeira", selection: $selectedId, options: list.map { ($0.id, $0.label) })
                    } else if let only = list.first {
                        AcctValueRow("Conta financeira", value: only.name)
                    }
                    providerBody
                }
            }
        }
    }

    @ViewBuilder
    private var providerBody: some View {
        switch provider {
        case .idle, .loading:
            ProgressView().frame(maxWidth: .infinity)
        case let .failed(error):
            OBanner((error as? APIError)?.userMessage ?? APIError.genericMessage, tone: .danger)
        case let .loaded(p):
            if p.provider == nil || (!p.enabled && p.status == nil) {
                Text("Esta conta ainda não está credenciada para emitir boletos e Pix. O credenciamento (chave da API do provedor) é feito pelo Orvya no navegador.")
                    .font(.oSubheadline).foregroundStyle(Color.oTextMuted).fixedSize(horizontal: false, vertical: true)
            } else {
                credentialed(p)
            }
        }
    }

    @ViewBuilder
    private func credentialed(_ p: IntegrationChargeProvider) -> some View {
        let tz = session.acctTimeZone
        VStack(alignment: .leading, spacing: 0) {
            AcctValueRow("Provedor", value: p.providerLabel ?? "—")
            ODivider()
            AcctValueRow("Ambiente", value: p.environmentLabel ?? "—")
            ODivider()
            AcctValueRow("Situação") {
                OBadge(p.statusLabel ?? (p.enabled ? "Ativa" : "Inativa"), tone: p.status == "ACTIVE" ? .success : p.status == "ERROR" ? .danger : .warning)
            }
            if let key = p.keyMasked {
                ODivider()
                AcctValueRow("Chave da API", value: key)
            }
            if let wallet = p.walletId {
                ODivider()
                AcctValueRow("Carteira", value: wallet)
            }
            if let at = p.credentialedAt {
                ODivider()
                AcctValueRow("Credenciada em", value: BR.date(at, timeZone: tz))
            }
            if let last = p.lastEventAt {
                ODivider()
                AcctValueRow("Último aviso do provedor", value: BR.dateTime(last, timeZone: tz))
            }
        }
        if let hook = p.webhookUrl, p.provider == "ASAAS" {
            OInfoRow("Endereço do webhook", hook, icon: .link, copyable: true)
        }
        if p.status == "WEBHOOK_PENDING" {
            OBanner("Cadastre o endereço do webhook no painel do Asaas e toque em \"Verificar webhook\".", tone: .warning)
        }
        if isAdmin {
            HStack(spacing: OSpace.sm) {
                if p.provider == "ASAAS" {
                    OButton("Verificar webhook", icon: .syncAlt, variant: .secondary, size: .small, isLoading: runner.isRunning) {
                        Task { await verify() }
                    }
                }
                OButton("Descredenciar", variant: .dangerGhost, size: .small) { confirmDisconnect = true }
            }
            .disabled(runner.isRunning)
        }
    }

    private func loadAccounts() async {
        do {
            let list = try await service.financialAccounts()
            accounts = .loaded(list)
            if selectedId.isEmpty || !list.contains(where: { $0.id == selectedId }) {
                selectedId = IntegrationFinancialAccount.preferred(list)?.id ?? ""
            }
        } catch APIError.cancelled {
        } catch {
            accounts = .failed(error)
        }
    }

    private func loadProvider() async {
        let id = selectedId
        provider = .loading
        do {
            let p = try await service.chargeProvider(accountId: id)
            if id == selectedId { provider = .loaded(p) }
        } catch APIError.cancelled {
        } catch {
            provider = .failed(error)
        }
    }

    private func verify() async {
        let svc = service
        let id = selectedId
        var status: IntegrationWebhookStatus?
        let ok = await runner.run { _ in status = try await svc.verifyChargeWebhook(accountId: id) }
        if ok, let status {
            if status.status == "ACTIVE" { toasts.success("Webhook ativo.") } else { toasts.info("O webhook ainda não foi encontrado no provedor.") }
            await loadAccounts()
            await loadProvider()
        } else if let e = runner.error {
            toasts.error(e.userMessage)
        }
    }

    private func disconnect() async {
        let svc = service
        let id = selectedId
        let ok = await runner.acctPerform(toasts, success: "Conta descredenciada.") { _ in try await svc.disconnectChargeProvider(accountId: id) }
        if ok {
            ChangeFeed.shared.bump(.charges)
            await loadAccounts()
            await loadProvider()
        }
    }
}
