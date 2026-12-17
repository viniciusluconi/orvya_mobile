import OrvyaKit
import SwiftUI

/// Meu perfil › Segurança: senha, bloqueio com Face ID, ID Apple e conta Google, e as sessões ativas.
struct ProfSecurityScreen: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts

    @State private var sessions: LoadState<[SessionInfo]> = .idle
    @State private var runner = ActionRunner()
    @State private var showPassword = false
    @State private var confirmOthers = false
    @State private var revoking: SessionInfo?
    @State private var settings: PublicSettings?
    @State private var appleSignIn = AppleSignIn()
    @State private var prompt: ProfPasswordPrompt?
    @State private var promptPassword = ""
    @State private var busyProvider: String?

    /// Pedido da senha atual para vincular ou desvincular uma conta externa.
    enum ProfPasswordPrompt: String, Identifiable {
        case linkApple, unlinkApple, unlinkGoogle
        var id: String { rawValue }

        var title: String {
            switch self {
            case .linkApple: "Conectar ID Apple"
            case .unlinkApple: "Desconectar ID Apple"
            case .unlinkGoogle: "Desconectar conta Google"
            }
        }

        var message: String {
            switch self {
            case .linkApple: "Confirme sua senha. Em seguida, escolha o ID Apple que vai usar para entrar."
            case .unlinkApple: "Confirme sua senha. O acesso do Orvya ao seu ID Apple será revogado."
            case .unlinkGoogle: "Confirme sua senha. Depois, o login será só por e-mail e senha."
            }
        }

        var action: String {
            switch self {
            case .linkApple: "Continuar"
            case .unlinkApple, .unlinkGoogle: "Desconectar"
            }
        }
    }

    private var canLink: Bool { session.me?.impersonation == nil && session.me?.isPortal != true }

    var body: some View {
        AcctScroll {
            accessCard
            if canLink {
                appleCard
                googleCard
            }
            sessionsCard
        }
        .refreshable { await loadSessions() }
        .navigationTitle("Segurança")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if case .idle = sessions { await loadSessions() }
            settings = try? await AccountProfileService(client: session.client).publicSettings()
        }
        .sheet(isPresented: $showPassword) { ProfPasswordSheet() }
        .alert(prompt?.title ?? "", isPresented: isPresent($prompt), presenting: prompt) { p in
            SecureField("Senha atual", text: $promptPassword)
            Button(p.action, role: p == .linkApple ? nil : .destructive) { Task { await run(p) } }
            Button("Cancelar", role: .cancel) { promptPassword = "" }
        } message: { p in
            Text(p.message)
        }
        .confirmationDialog("Encerrar outras sessões", isPresented: $confirmOthers, titleVisibility: .visible) {
            Button("Encerrar", role: .destructive) {
                Task { await revoke(sessions.value?.filter { !$0.current }.map(\.id) ?? []) }
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            let count = sessions.value?.filter { !$0.current }.count ?? 0
            Text(count == 1 ? "Encerrar 1 sessão em outro aparelho?" : "Encerrar \(count) sessões em outros aparelhos?")
        }
        .confirmationDialog("Encerrar sessão", isPresented: isPresent($revoking), titleVisibility: .visible, presenting: revoking) { s in
            Button("Encerrar", role: .destructive) { Task { await revoke([s.id]) } }
            Button("Cancelar", role: .cancel) {}
        } message: { s in
            Text("Encerrar a sessão de \(ProfileRules.describeUserAgent(s.userAgent))? O aparelho precisará entrar de novo.")
        }
    }

    // MARK: Cartões

    private var accessCard: some View {
        OSectionCard("Acesso", icon: .lock) {
            VStack(alignment: .leading, spacing: OSpace.sm) {
                if session.me?.user.hasPassword != false {
                    HStack {
                        OInfoRow("Senha", "••••••••", icon: .key)
                        OButton("Alterar senha", variant: .ghost, size: .small) { showPassword = true }
                            .accessibilityIdentifier("profile.security.password")
                    }
                    ODivider()
                }
                AppLockToggle()
                AcctFootnote("Ao alterar a senha, as demais sessões são encerradas.")
            }
        }
    }

    private var appleCard: some View {
        let linked = session.me?.user.apple
        return OSectionCard("ID Apple", icon: .user, trailing: {
            if linked != nil { OBadge("Conectado", tone: .success) }
        }) {
            VStack(alignment: .leading, spacing: OSpace.md) {
                if let linked {
                    OInfoRow("Conta", linked.email ?? "ID Apple", icon: .envelope)
                    if let at = linked.linkedAt {
                        OInfoRow("Conectado em", BR.dateTime(at, timeZone: session.acctTimeZone), icon: .clock)
                    }
                    OButton("Desconectar", variant: .dangerGhost, size: .small) { open(.unlinkApple) }
                        .accessibilityIdentifier("profile.appleUnlink")
                } else {
                    Text("Conecte o seu ID Apple para entrar no app com \"Iniciar sessão com a Apple\". As outras sessões são encerradas.")
                        .font(.oSubheadline).foregroundStyle(Color.oTextMuted).fixedSize(horizontal: false, vertical: true)
                    if session.me?.user.hasPassword == false {
                        AcctFootnote("Para conectar, a conta precisa de uma senha própria.")
                    } else {
                        OButton("Conectar ID Apple", icon: .link, variant: .secondary, size: .small, isLoading: busyProvider == "apple") {
                            open(.linkApple)
                        }
                        .accessibilityIdentifier("profile.appleLink")
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var googleCard: some View {
        let linked = session.me?.user.google
        if linked != nil || settings?.googleLoginEnabled == true {
            OSectionCard("Conta Google", icon: .globe, trailing: {
                if linked != nil { OBadge("Conectada", tone: .success) }
            }) {
                VStack(alignment: .leading, spacing: OSpace.md) {
                    if let linked {
                        OInfoRow("Conta", linked.email ?? "Conta Google", icon: .envelope)
                        if let at = linked.linkedAt {
                            OInfoRow("Conectada em", BR.dateTime(at, timeZone: session.acctTimeZone), icon: .clock)
                        }
                        if session.me?.user.hasPassword != false {
                            OButton("Desconectar", variant: .dangerGhost, size: .small) { open(.unlinkGoogle) }
                                .accessibilityIdentifier("profile.googleUnlink")
                        }
                    } else {
                        Text("Para conectar a conta Google usada em \"Continuar com o Google\", acesse Meu perfil › Segurança no Orvya pelo navegador do computador.")
                            .font(.oSubheadline).foregroundStyle(Color.oTextMuted).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private var sessionsCard: some View {
        OSectionCard("Sessões ativas", icon: .desktop, trailing: {
            if (sessions.value?.filter { !$0.current }.count ?? 0) > 0 {
                OButton("Encerrar outras", variant: .dangerGhost, size: .small) { confirmOthers = true }
                    .disabled(runner.isRunning)
                    .accessibilityIdentifier("profile.revokeOthers")
            }
        }) {
            switch sessions {
            case .idle, .loading:
                ProgressView().frame(maxWidth: .infinity)
            case let .failed(error):
                VStack(alignment: .leading, spacing: OSpace.sm) {
                    OBanner((error as? APIError)?.userMessage ?? APIError.genericMessage, tone: .danger)
                    OButton("Tentar novamente", variant: .ghost, size: .small) { Task { await loadSessions() } }
                }
            case let .loaded(list):
                VStack(spacing: 0) {
                    ForEach(Array(list.enumerated()), id: \.element.id) { index, s in
                        if index > 0 { ODivider() }
                        ProfSessionRow(info: s, timeZone: session.acctTimeZone, disabled: runner.isRunning) { revoking = s }
                    }
                }
            }
        }
    }

    // MARK: Ações

    private func open(_ p: ProfPasswordPrompt) {
        promptPassword = ""
        prompt = p
    }

    private func loadSessions() async {
        do {
            let list = try await session.auth.sessions()
            sessions = .loaded(list.sorted { a, b in a.current && !b.current })
        } catch APIError.cancelled {
        } catch {
            if case .loaded = sessions, (error as? APIError)?.isNetwork == true { return }
            sessions = .failed(error)
        }
    }

    private func revoke(_ ids: [String]) async {
        guard !ids.isEmpty else { return }
        let auth = session.auth
        var failed: [APIError] = []
        for id in ids {
            let ok = await runner.run { _ in try await auth.revokeSession(id: id) }
            if !ok, let e = runner.error { failed.append(e) }
        }
        if failed.isEmpty {
            toasts.success(ids.count > 1 ? "As outras sessões foram encerradas." : "Sessão encerrada.")
        } else if failed.count < ids.count {
            toasts.info("\(ids.count - failed.count) de \(ids.count) sessões encerradas.")
        } else {
            toasts.error(failed[0].userMessage)
        }
        await loadSessions()
    }

    private func run(_ p: ProfPasswordPrompt) async {
        let password = promptPassword
        promptPassword = ""
        guard !password.isEmpty else {
            toasts.error("Informe sua senha atual.")
            return
        }
        switch p {
        case .linkApple: await linkApple(password: password)
        case .unlinkApple: await unlink(apple: true, password: password)
        case .unlinkGoogle: await unlink(apple: false, password: password)
        }
    }

    private func linkApple(password: String) async {
        busyProvider = "apple"
        defer { busyProvider = nil }
        let service = AccountProfileService(client: session.client)
        do {
            let start = try await session.auth.appleAppStart()
            guard let credential = try await appleSignIn.request(nonce: start.nonce) else { return }
            let ok = await runner.run { _ in
                try await service.linkApple(identityToken: credential.identityToken, authorizationCode: credential.authorizationCode, password: password)
            }
            if ok {
                toasts.success("ID Apple conectado.")
                await session.refresh()
                await loadSessions()
            } else if let e = runner.error {
                toasts.error(e.fieldMessages["password"] ?? e.userMessage)
            }
        } catch let e as AppleSignIn.Failure {
            toasts.error(e.errorDescription ?? APIError.genericMessage)
        } catch let e as APIError {
            toasts.error(e.userMessage)
        } catch {
            toasts.error(error)
        }
    }

    private func unlink(apple: Bool, password: String) async {
        let service = AccountProfileService(client: session.client)
        let ok = await runner.run { _ in
            if apple {
                try await service.unlinkApple(password: password)
            } else {
                try await service.unlinkGoogle(password: password)
            }
        }
        if ok {
            toasts.success(apple ? "ID Apple desconectado." : "Conta Google desconectada.")
            await session.refresh()
        } else if let e = runner.error {
            toasts.error(e.fieldMessages["password"] ?? e.userMessage)
        }
    }
}

/// Uma sessão: aparelho, IP, último acesso, início e "Encerrar".
private struct ProfSessionRow: View {
    let info: SessionInfo
    let timeZone: TimeZone
    let disabled: Bool
    let onRevoke: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: OSpace.md) {
            IconView((info.userAgent ?? "").contains("iPhone") || (info.userAgent ?? "").hasPrefix("Orvya-iOS") ? .mobile : .desktop, size: 20)
                .foregroundStyle(Color.oTextMuted)
                .frame(width: 24)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(ProfileRules.describeUserAgent(info.userAgent)).font(.oSubheadlineMedium).foregroundStyle(Color.oText).lineLimit(1)
                    if info.current { OBadge("Sessão atual", tone: .success) }
                }
                Text("\(info.ip ?? "IP desconhecido") · último acesso \(BR.relative(info.lastSeenAt))")
                    .font(.oCaption).foregroundStyle(Color.oTextMuted)
                Text("Iniciada em \(BR.dateTime(info.createdAt, timeZone: timeZone))")
                    .font(.oCaption).foregroundStyle(Color.oTextSubtle)
            }
            Spacer(minLength: 0)
            if !info.current {
                OButton("Encerrar", variant: .dangerGhost, size: .small, action: onRevoke)
                    .disabled(disabled)
            }
        }
        .padding(.vertical, OSpace.md)
        .accessibilityElement(children: .contain)
    }
}
