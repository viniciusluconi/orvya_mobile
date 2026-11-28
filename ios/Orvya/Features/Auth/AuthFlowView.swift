import OrvyaKit
import SwiftUI

/// Telas públicas: entrar, recuperar a senha, cadastrar o escritório e aceitar convite.
struct AuthFlowView: View {
    enum Route: Hashable { case forgot, signup, invite(String) }
    @State private var path = NavigationPath()
    @Environment(AppRouter.self) private var router

    var body: some View {
        NavigationStack(path: $path) {
            LoginView(onForgot: { path.append(Route.forgot) }, onSignup: { path.append(Route.signup) }, onInvite: { path.append(Route.invite($0)) })
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .forgot: ForgotPasswordView()
                    case .signup: SignupView()
                    case let .invite(token): AcceptInviteView(token: token)
                    }
                }
        }
    }
}

struct LoginView: View {
    let onForgot: () -> Void
    let onSignup: () -> Void
    let onInvite: (String) -> Void

    @Environment(SessionStore.self) private var session
    @State private var email = ""
    @State private var password = ""
    @State private var runner = ActionRunner()
    @State private var inviteToken = ""
    @State private var showInvite = false
    @FocusState private var focus: Field?

    enum Field { case email, password }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                OrvyaLogo(height: 40)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 32)
                    .padding(.bottom, 8)
                Text("Entrar")
                    .font(.largeTitle.bold())
                    .accessibilityAddTraits(.isHeader)
                if let notice = session.notice {
                    BannerView(text: notice, tone: .info, systemImage: "info.circle")
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("E-mail").font(.subheadline.weight(.medium)).foregroundStyle(.primary)
                    TextField("nome@escritorio.com.br", text: $email)
                        .textContentType(.username)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.next)
                        .focused($focus, equals: .email)
                        .onSubmit { focus = .password }
                        .padding(12)
                        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
                        .accessibilityIdentifier("login.email")
                    FieldErrorText(message: runner.message(for: "email"))
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Senha").font(.subheadline.weight(.medium)).foregroundStyle(.primary)
                    SecureField("Sua senha", text: $password)
                        .textContentType(.password)
                        .submitLabel(.go)
                        .focused($focus, equals: .password)
                        .onSubmit { Task { await submit() } }
                        .padding(12)
                        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
                        .accessibilityIdentifier("login.password")
                    FieldErrorText(message: runner.message(for: "password"))
                }
                if let error = runner.error, error.fieldMessages.isEmpty {
                    BannerView(text: error.userMessage, tone: .danger)
                        .accessibilityIdentifier("login.error")
                }
                Button {
                    Task { await submit() }
                } label: {
                    if runner.isRunning { ProgressView().tint(.white) } else { Text("Entrar") }
                }
                .buttonStyle(.orvyaPrimary)
                .disabled(email.isEmpty || password.isEmpty || runner.isRunning)
                .accessibilityIdentifier("login.submit")

                Button(action: onForgot) {
                    Text("Esqueci minha senha").frame(maxWidth: .infinity, minHeight: 44)
                }
                    .accessibilityIdentifier("login.forgot")
                Divider().padding(.vertical, 4)
                VStack(spacing: 12) {
                    Text("Ainda não usa o Orvya?").font(.subheadline).foregroundStyle(.secondary)
                    Button("Criar conta do escritório", action: onSignup)
                        .buttonStyle(.orvyaSecondary)
                        .accessibilityIdentifier("login.signup")
                    Button { showInvite = true } label: {
                        Text("Tenho um convite").frame(maxWidth: .infinity, minHeight: 44)
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .padding(24)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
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

    private func submit() async {
        focus = nil
        await runner.run { _ in try await session.login(email: email, password: password) }
    }
}
