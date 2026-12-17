import AuthenticationServices
import OrvyaKit
import SwiftUI

/// Entrada no Orvya, no desenho da página de login do web: Google e Apple em cima, "ou", e-mail e senha, recuperar a
/// senha e abrir um convite. O app não cadastra escritório: Google e Apple só entram em contas já ligadas.
struct LoginScreen: View {
    enum Route: Hashable { case forgot, invite(String) }

    @Environment(SessionStore.self) private var session
    @Environment(\.webAuthenticationSession) private var webAuth
    @Environment(\.colorScheme) private var colorScheme
    @State private var path: [Route] = []
    @State private var email = ""
    @State private var password = ""
    @State private var runner = ActionRunner()
    @State private var busy: SignInMethod?
    @State private var providerError: String?
    @State private var appleSignIn = AppleSignIn()
    @State private var googleEnabled = true
    @State private var showInvite = false
    @State private var inviteInput = ""

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: OSpace.xl) {
                    VStack(spacing: OSpace.md) {
                        OrvyaLogo(height: 32)
                            .padding(.bottom, OSpace.sm)
                        Text("Entrar no Orvya")
                            .font(.oTitle)
                            .foregroundStyle(Color.oText)
                            .accessibilityAddTraits(.isHeader)
                        Text("Use a mesma conta do Orvya na web.")
                            .font(.oSubheadline)
                            .foregroundStyle(Color.oTextMuted)
                    }
                    .padding(.top, OSpace.xxxl)

                    if let notice = session.notice {
                        OBanner(notice, tone: .warning).accessibilityIdentifier("login.notice")
                    }

                    VStack(spacing: OSpace.md) {
                        if googleEnabled { googleButton }
                        appleButton
                        if let providerError {
                            OBanner(providerError, tone: .danger).accessibilityIdentifier("login.providerError")
                        }
                    }

                    HStack(spacing: OSpace.md) {
                        ODivider()
                        Text("ou").font(.oFootnote).foregroundStyle(Color.oTextMuted)
                        ODivider()
                    }

                    VStack(spacing: OSpace.lg) {
                        OTextField("E-mail", text: $email, placeholder: "seu@email.com.br", error: runner.message(for: "email"),
                                   keyboard: .emailAddress, contentType: .username, autocapitalization: .never, identifier: "login.email")
                        OSecureField("Senha", text: $password, error: runner.message(for: "password"), identifier: "login.password")
                        HStack {
                            Spacer()
                            OTextLink("Esqueceu a senha?") { path.append(.forgot) }
                                .font(.oSubheadlineMedium)
                                .accessibilityIdentifier("login.forgot")
                        }
                        if let error = runner.error, error.fieldMessages.isEmpty {
                            Text(error.userMessage)
                                .font(.oSubheadline)
                                .foregroundStyle(Color.oDanger)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .accessibilityIdentifier("login.error")
                        }
                        OButton("Entrar", variant: .primary, size: .large, fullWidth: true, isLoading: runner.isRunning) {
                            Task { await login() }
                        }
                        .disabled(!canLogin)
                        .accessibilityIdentifier("login.submit")
                    }

                    VStack(spacing: OSpace.sm) {
                        Text("Recebeu um convite de um escritório?").font(.oSubheadline).foregroundStyle(Color.oTextMuted)
                        OTextLink("Abrir convite", icon: .envelopeOpen) { showInvite = true }
                            .font(.oSubheadlineMedium)
                            .accessibilityIdentifier("login.invite")
                    }
                    .padding(.top, OSpace.sm)

                    legal
                }
                .padding(.horizontal, OSpace.xxl)
                .padding(.bottom, OSpace.xxxl)
                .frame(maxWidth: 440)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .disabled(busy != nil)
            .oScreenBackground(.oBackground)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .forgot: ForgotPasswordScreen(initialEmail: email)
                case let .invite(token): AcceptInviteScreen(token: token)
                }
            }
            .alert("Abrir convite", isPresented: $showInvite) {
                TextField("Código ou link do convite", text: $inviteInput)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Abrir") {
                    let token = Self.inviteToken(from: inviteInput)
                    if !token.isEmpty { path.append(.invite(token)) }
                    inviteInput = ""
                }
                Button("Cancelar", role: .cancel) { inviteInput = "" }
            } message: {
                Text("Cole o link recebido por e-mail.")
            }
        }
        .task { await loadSettings() }
    }

    private var canLogin: Bool {
        SignupRequest.isPlausibleEmail(email) && !password.isEmpty && !runner.isRunning
    }

    private var googleButton: some View {
        Button { Task { await continueWithGoogle() } } label: {
            HStack(spacing: 10) {
                if busy == .google {
                    ProgressView().controlSize(.small)
                } else {
                    Image("GoogleG").resizable().scaledToFit().frame(width: 18, height: 18).accessibilityHidden(true)
                }
                Text("Continuar com o Google").font(.oCalloutMedium).foregroundStyle(Color.oText)
            }
            .frame(maxWidth: .infinity, minHeight: OSize.controlLarge)
            .background(Capsule().fill(Color.oSurface))
            .overlay(Capsule().strokeBorder(Color.oBorder, lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("login.google")
    }

    private var appleButton: some View {
        AppleSignInButton(type: .continue, identifier: "login.apple", cornerRadius: OSize.controlLarge / 2, outline: true) {
            Task { await continueWithApple() }
        }
        .frame(height: OSize.controlLarge)
        .clipShape(Capsule())
        .id(colorScheme)
        .overlay {
            if busy == .apple {
                Capsule().fill(Color.oSurface.opacity(0.6))
                ProgressView()
            }
        }
        .accessibilityLabel("Continuar com a Apple")
    }

    private var legal: some View {
        VStack(spacing: 4) {
            Text("Ao entrar, você concorda com os")
            HStack(spacing: 4) {
                Link("Termos de uso", destination: URL(string: "https://orvya.net/termos")!)
                Text("e a")
                Link("Política de privacidade", destination: URL(string: "https://orvya.net/privacidade")!)
            }
        }
        .font(.oFootnote)
        .foregroundStyle(Color.oTextMuted)
        .tint(Color.oPrimaryText)
        .multilineTextAlignment(.center)
        .padding(.top, OSpace.lg)
    }

    private func login() async {
        providerError = nil
        await runner.run { _ in
            try await session.login(email: SignupRequest.normalizedEmail(email), password: password)
        }
    }

    private func loadSettings() async {
        guard let settings = try? await AccountProfileService(client: session.client).publicSettings() else { return }
        googleEnabled = settings.googleLoginEnabled ?? true
    }

    private func continueWithGoogle() async {
        guard busy == nil else { return }
        providerError = nil
        busy = .google
        defer { busy = nil }
        do {
            let start = try await session.auth.googleAppStart()
            let request = GoogleSignIn.Request(clientId: start.clientId, nonce: start.nonce)
            guard let url = request.authorizationURL else { throw GoogleSignIn.Failure(code: "falhou") }
            let callback = try await webAuth.authenticate(using: url, callbackURLScheme: request.callbackScheme, preferredBrowserSession: .shared)
            let code = try request.code(from: callback)
            let idToken = try await request.idToken(exchanging: code)
            try await session.loginWithGoogle(idToken: idToken)
        } catch let e as ASWebAuthenticationSessionError where e.code == .canceledLogin {
        } catch let e as GoogleSignIn.Failure where e.code == "cancelado" {
        } catch let e as GoogleSignIn.Failure {
            providerError = e.errorDescription
        } catch let e as APIError {
            providerError = e.userMessage
        } catch {
            providerError = GoogleSignIn.message(for: "falhou")
        }
    }

    private func continueWithApple() async {
        guard busy == nil else { return }
        providerError = nil
        busy = .apple
        defer { busy = nil }
        do {
            let start = try await session.auth.appleAppStart()
            guard let credential = try await appleSignIn.request(nonce: start.nonce) else { return }
            try await session.loginWithApple(identityToken: credential.identityToken)
        } catch let e as AppleSignIn.Failure {
            providerError = e.errorDescription
        } catch let e as APIError {
            providerError = e.userMessage
        } catch {
            providerError = AppleSignIn.Failure(code: "falhou").errorDescription
        }
    }

    /// Aceita o link do e-mail (`.../invite/<token>` ou `?token=`) ou só o token.
    static func inviteToken(from input: String) -> String {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if let comps = URLComponents(string: trimmed), comps.host != nil {
            if let q = comps.queryItems?.first(where: { $0.name == "token" })?.value { return q }
            let parts = comps.path.split(separator: "/").map(String.init)
            if let i = parts.firstIndex(of: "invite"), i + 1 < parts.count { return parts[i + 1] }
            return parts.last ?? ""
        }
        return trimmed
    }
}

/// Recuperação de senha: e-mail → código de seis dígitos enviado ao e-mail + nova senha.
struct ForgotPasswordScreen: View {
    var initialEmail = ""
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(ToastCenter.self) private var toasts
    @State private var email = ""
    @State private var challenge: ResetChallenge?
    @State private var code = ""
    @State private var password = ""
    @State private var runner = ActionRunner()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: OSpace.lg) {
                Text(challenge == nil ? "Informe o e-mail da sua conta. Enviaremos um código para criar uma nova senha."
                                      : "Digite o código de seis dígitos enviado para \(email) e a nova senha.")
                    .font(.oCallout)
                    .foregroundStyle(Color.oTextMuted)
                if challenge == nil {
                    OTextField("E-mail", text: $email, keyboard: .emailAddress, contentType: .username,
                               autocapitalization: .never, identifier: "forgot.email")
                    errorText
                    OButton("Enviar código", size: .large, fullWidth: true, isLoading: runner.isRunning) { Task { await send() } }
                        .disabled(!SignupRequest.isPlausibleEmail(email))
                        .accessibilityIdentifier("forgot.send")
                } else {
                    OTextField("Código", text: $code, placeholder: "000000", error: runner.message(for: "code"),
                               keyboard: .numberPad, contentType: .oneTimeCode, identifier: "forgot.code")
                    OSecureField("Nova senha", text: $password, error: runner.message(for: "password"), contentType: .newPassword, identifier: "forgot.password")
                    Text("Use pelo menos 6 caracteres.").font(.oFootnote).foregroundStyle(Color.oTextMuted)
                    errorText
                    OButton("Salvar nova senha", size: .large, fullWidth: true, isLoading: runner.isRunning) { Task { await reset() } }
                        .disabled(code.count < 6 || password.count < 6)
                        .accessibilityIdentifier("forgot.reset")
                    OButton("Reenviar código", variant: .ghost, fullWidth: true) { Task { await send() } }
                }
            }
            .padding(OSpace.xxl)
            .frame(maxWidth: 440)
            .frame(maxWidth: .infinity)
        }
        .oScreenBackground(.oBackground)
        .toolbarBackground(Color.oBackground, for: .navigationBar)
        .navigationTitle("Recuperar senha")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .onAppear { if email.isEmpty { email = initialEmail } }
    }

    @ViewBuilder private var errorText: some View {
        if let e = runner.error, e.fieldMessages.isEmpty {
            Text(e.userMessage).font(.oSubheadline).foregroundStyle(Color.oDanger)
        }
    }

    private func send() async {
        await runner.run { _ in challenge = try await session.auth.forgotPassword(email: SignupRequest.normalizedEmail(email)) }
    }

    private func reset() async {
        guard let token = challenge?.token else { return }
        let ok = await runner.run { _ in try await session.auth.resetPassword(token: token, code: code, password: password) }
        if ok {
            toasts.success("Senha alterada. Entre com a nova senha.")
            dismiss()
        }
    }
}

/// Convite para um escritório ou para o portal do cliente.
struct AcceptInviteScreen: View {
    let token: String
    @Environment(SessionStore.self) private var session
    @State private var loader: Loader<InviteInfo>?
    @State private var name = ""
    @State private var password = ""
    @State private var runner = ActionRunner()

    var body: some View {
        Group {
            if let loader {
                OAsyncContent(loader) { invite in form(invite) }
            } else {
                OLoadingView()
            }
        }
        .oScreenBackground(.oBackground)
        .toolbarBackground(Color.oBackground, for: .navigationBar)
        .navigationTitle("Convite")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .onAppear {
            if loader == nil {
                let auth = session.auth
                let token = token
                loader = Loader { try await auth.inviteInfo(token: token) }
            }
        }
    }

    private func form(_ invite: InviteInfo) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: OSpace.lg) {
                Text(invite.portal ? "Portal do cliente de \(invite.tenantName)" : "Convite para \(invite.tenantName)")
                    .font(.oTitle)
                    .foregroundStyle(Color.oText)
                    .accessibilityAddTraits(.isHeader)
                Text(invite.email).font(.oCallout).foregroundStyle(Color.oTextMuted)
                if invite.requiresGoogle {
                    OBanner("Esta conta entra com o Google. Use \"Continuar com o Google\" na tela de entrada com o e-mail convidado.")
                } else {
                    OTextField("Seu nome", text: $name, error: runner.message(for: "name"), contentType: .name, autocapitalization: .words)
                    OSecureField(invite.hasPassword ? "Sua senha" : "Crie uma senha", text: $password, error: runner.message(for: "password"),
                                 contentType: invite.hasPassword ? .password : .newPassword)
                    if !invite.hasPassword { Text("Use pelo menos 6 caracteres.").font(.oFootnote).foregroundStyle(Color.oTextMuted) }
                    if let e = runner.error, e.fieldMessages.isEmpty { OBanner(e.userMessage, tone: .danger) }
                    OButton("Aceitar convite", size: .large, fullWidth: true, isLoading: runner.isRunning) { Task { await accept() } }
                        .disabled(name.count < 2 || password.count < 6)
                }
            }
            .padding(OSpace.xxl)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear { if name.isEmpty { name = invite.name ?? "" } }
    }

    private func accept() async {
        await runner.run { _ in
            _ = try await session.auth.acceptInvite(token: token, name: name, password: password)
            try await session.didOpenSession()
        }
    }
}
