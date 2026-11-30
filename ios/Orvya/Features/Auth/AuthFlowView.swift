import AuthenticationServices
import OrvyaKit
import SwiftUI

/// Telas públicas: entrar (e-mail e senha ou Google), recuperar a senha e aceitar convite. O cadastro de escritório fica na web.
struct AuthFlowView: View {
    enum Route: Hashable { case forgot, invite(String) }
    @State private var path = NavigationPath()
    @Environment(AppRouter.self) private var router

    var body: some View {
        NavigationStack(path: $path) {
            LoginView(onForgot: { path.append(Route.forgot) }, onInvite: { path.append(Route.invite($0)) })
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .forgot: ForgotPasswordView()
                    case let .invite(token): AcceptInviteView(token: token)
                    }
                }
        }
    }
}

struct LoginView: View {
    let onForgot: () -> Void
    let onInvite: (String) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(\.webAuthenticationSession) private var webAuth
    @State private var googleBusy = false
    @State private var appleBusy = false
    @State private var appleSignIn = AppleSignIn()
    @Environment(\.colorScheme) private var colorScheme
    @State private var externalError: String?
    @State private var email = ""
    @State private var password = ""
    @State private var runner = ActionRunner()
    @State private var inviteToken = ""
    @State private var showInvite = false
    @State private var showPassword = false
    @FocusState private var focus: Field?

    enum Field { case email, password }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Como a entrada do Astrea: o logo centralizado no alto e os campos preenchidos logo abaixo. O logo tem
                // 56 pt de altura (antes 44), a pedido do dono do produto em 30/11/2026.
                OrvyaLogo(height: 56)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 72)
                    .padding(.bottom, 28)
                    .accessibilityAddTraits(.isHeader)
                if let notice = session.notice {
                    BannerView(text: notice, tone: .info, systemImage: "info")
                }
                FieldBlock(label: "E-mail", error: runner.message(for: "email")) {
                    TextField("nome@escritorio.com.br", text: $email)
                        .font(.orvya(.body))
                        .textContentType(.username)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.next)
                        .focused($focus, equals: .email)
                        .onSubmit { focus = .password }
                        .orvyaFieldBackground(error: runner.message(for: "email") != nil, pill: true)
                        .accessibilityIdentifier("login.email")
                }
                FieldBlock(label: "Senha", error: runner.message(for: "password")) {
                    HStack(spacing: 8) {
                        Group {
                            if showPassword {
                                TextField("Sua senha", text: $password)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                            } else {
                                SecureField("Sua senha", text: $password)
                            }
                        }
                        .font(.orvya(.body))
                        .textContentType(.password)
                        .submitLabel(.go)
                        .focused($focus, equals: .password)
                        .onSubmit { Task { await submit() } }
                        .accessibilityIdentifier("login.password")
                        Button { showPassword.toggle() } label: {
                            Image(systemName: showPassword ? "eye.slash" : "eye").orvyaActionIcon()
                                .foregroundStyle(Color.orvyaIcon)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(showPassword ? "Ocultar senha" : "Mostrar senha")
                        .accessibilityIdentifier("login.showPassword")
                    }
                    .padding(.trailing, -10)
                    .orvyaFieldBackground(error: runner.message(for: "password") != nil, pill: true)
                }
                if let error = runner.error, error.fieldMessages.isEmpty {
                    BannerView(text: error.userMessage, tone: .danger)
                        .accessibilityIdentifier("login.error")
                } else if let externalError {
                    BannerView(text: externalError, tone: .danger)
                        .accessibilityIdentifier("login.external.error")
                }
                Button {
                    Task { await submit() }
                } label: {
                    // Enquanto entra, o botão fica desabilitado (cinza): o indicador no tom padrão aparece sobre ele; o
                    // branco sumia no cinza claro.
                    if runner.isRunning { ProgressView() } else { Text("Entrar") }
                }
                .buttonStyle(.orvyaPrimary)
                .disabled(email.isEmpty || password.isEmpty || runner.isRunning || googleBusy || appleBusy)
                .padding(.top, 4)
                .accessibilityIdentifier("login.submit")

                HStack(spacing: 12) {
                    VStack { OrvyaDivider() }
                    Text("ou").font(.orvya(.footnote)).foregroundStyle(Color.graphite)
                    VStack { OrvyaDivider() }
                }
                .accessibilityHidden(true)

                // Em pílula (raio de metade da altura), como o "Entrar" e o botão do Google.
                AppleSignInButton(identifier: "login.apple", cornerRadius: 26) { Task { await signInWithApple() } }
                    .frame(height: 52)
                    .clipShape(Capsule())
                    .id(colorScheme)
                    .disabled(runner.isRunning || googleBusy || appleBusy)
                    .opacity(appleBusy ? 0.6 : 1)
                    .accessibilityLabel("Iniciar sessão com a Apple")

                Button {
                    Task { await signInWithGoogle() }
                } label: {
                    HStack(spacing: 10) {
                        if googleBusy {
                            ProgressView()
                        } else {
                            Image("GoogleG").resizable().scaledToFit().frame(width: 18, height: 18).accessibilityHidden(true)
                        }
                        // Texto escuro, como pede a identidade do botão do Google (e com contraste AA no tema claro e no
                        // escuro), no cinza escuro do app no lugar do preto do sistema.
                        Text("Entrar com o Google").foregroundStyle(Color.orvyaInk)
                    }
                }
                .buttonStyle(.orvyaSecondary)
                .disabled(runner.isRunning || googleBusy || appleBusy)
                .accessibilityIdentifier("login.google")

                VStack(spacing: 4) {
                    HStack(spacing: 4) {
                        Text("Esqueceu a senha?").foregroundStyle(Color.graphite)
                        Button(action: onForgot) {
                            Text("Recupere aqui.").frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .foregroundStyle(Color.brandPrimary)
                        .accessibilityIdentifier("login.forgot")
                    }
                    HStack(spacing: 4) {
                        Text("Recebeu um convite?").foregroundStyle(Color.graphite)
                        Button { showInvite = true } label: {
                            Text("Abrir convite").frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .foregroundStyle(Color.brandPrimary)
                        .accessibilityIdentifier("login.invite")
                    }
                }
                .font(.orvya(.subheadline))
                .frame(maxWidth: .infinity)
                .padding(.top, 12)
            }
            .padding(.horizontal, OrvyaLayout.margin)
            .padding(.vertical, 24)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.orvyaCanvas)
        .navigationBarHidden(true)
        .alert("Abrir convite", isPresented: $showInvite) {
            TextField("Código ou link do convite", text: $inviteToken)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Continuar") {
                let token = Self.inviteToken(from: inviteToken)
                if !token.isEmpty { onInvite(token) }
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Cole o link recebido no e-mail de convite.")
        }
    }

    /// Aceita o link do e-mail (`.../invite/<token>` ou `?token=`) ou só o token.
    static func inviteToken(from input: String) -> String {
        let t = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if let comps = URLComponents(string: t), comps.host != nil {
            if let q = comps.queryItems?.first(where: { $0.name == "token" })?.value { return q }
            return comps.path.split(separator: "/").last.map(String.init) ?? ""
        }
        return t
    }

    /// Pede o ID Apple (folha do sistema) com o nonce do servidor e entra na conta ligada. Cancelar não mostra erro.
    private func signInWithApple() async {
        guard !appleBusy else { return }
        focus = nil
        runner.error = nil
        externalError = nil
        appleBusy = true
        defer { appleBusy = false }
        do {
            let start = try await session.auth.appleAppStart()
            guard let credential = try await appleSignIn.request(nonce: start.nonce) else { return }
            try await session.loginWithApple(identityToken: credential.identityToken)
        } catch let e as AppleSignIn.Failure {
            externalError = e.errorDescription
        } catch let e as APIError {
            externalError = e.userMessage
        } catch {
            externalError = AppleSignIn.Failure(code: "falhou").errorDescription
        }
    }

    /// Abre o Google no navegador do sistema e troca o retorno pela sessão. Cancelar a janela não mostra erro.
    private func signInWithGoogle() async {
        focus = nil
        runner.error = nil
        externalError = nil
        googleBusy = true
        defer { googleBusy = false }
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
            externalError = e.errorDescription
        } catch let e as APIError {
            externalError = e.userMessage
        } catch {
            externalError = GoogleSignIn.message(for: "falhou")
        }
    }

    private func submit() async {
        focus = nil
        externalError = nil
        await runner.run { _ in try await session.login(email: email, password: password) }
    }
}
