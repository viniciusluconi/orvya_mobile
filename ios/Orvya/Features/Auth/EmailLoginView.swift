import OrvyaKit
import SwiftUI

/// Entrar com e-mail e senha (folha Entrar › "Usar e-mail e senha"), em tela cheia com o X para fechar: o símbolo e o
/// título centralizados, os campos em pílula, "Esqueceu a senha?" e "Abrir um convite" logo abaixo e o link para criar
/// uma conta no rodapé.
struct EmailLoginView: View {
    var signupEnabled = true
    let onSignup: () -> Void

    enum Route: Hashable { case forgot, invite(String) }
    enum Field { case email, password }

    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var path = NavigationPath()
    @State private var email = ""
    @State private var password = ""
    @State private var runner = ActionRunner()
    @State private var inviteToken = ""
    @State private var showInvite = false
    @FocusState private var focus: Field?

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 0) {
                    AuthScreenHeader(title: "Entre na sua conta do Orvya")
                        .padding(.top, 24)
                    if let notice = session.notice {
                        BannerView(text: notice, tone: .info, systemImage: "info")
                            .padding(.top, 24)
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        TextField("E-mail", text: $email)
                            .font(.orvya(.body))
                            .textContentType(.username)
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .submitLabel(.next)
                            .focused($focus, equals: .email)
                            .onSubmit { focus = .password }
                            .orvyaFieldBackground(error: runner.message(for: "email") != nil, pill: true)
                            .accessibilityLabel("E-mail")
                            .accessibilityIdentifier("login.email")
                        FieldErrorText(message: runner.message(for: "email"))
                        PasswordField(placeholder: "Senha", text: $password, focus: $focus, field: .password,
                                      error: runner.message(for: "password") != nil, identifier: "login.password",
                                      toggleIdentifier: "login.showPassword") { Task { await submit() } }
                        FieldErrorText(message: runner.message(for: "password"))
                    }
                    .padding(.top, 32)
                    if let error = runner.error, error.fieldMessages.isEmpty {
                        BannerView(text: error.userMessage, tone: .danger)
                            .padding(.top, 16)
                            .accessibilityIdentifier("login.error")
                    }
                    Button {
                        Task { await submit() }
                    } label: {
                        // Enquanto entra, o botão fica desabilitado (cinza): o indicador no tom padrão aparece sobre ele.
                        if runner.isRunning { ProgressView() } else { Text("Entrar") }
                    }
                    .buttonStyle(.orvyaPrimary)
                    .disabled(email.isEmpty || password.isEmpty || runner.isRunning)
                    .padding(.top, 24)
                    .accessibilityIdentifier("login.submit")
                    VStack(alignment: .leading, spacing: 0) {
                        link("Esqueceu a senha?", identifier: "login.forgot") { path.append(Route.forgot) }
                        link("Abrir um convite", identifier: "login.invite") { showInvite = true }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 16)
                }
                .padding(.horizontal, OrvyaLayout.margin)
                .padding(.bottom, 24)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.orvyaCanvas)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if signupEnabled {
                    AuthFooterLink(title: "Crie uma conta nova", identifier: "login.signup", action: onSignup)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    SheetCloseButton("Fechar") { dismiss() }
                        .accessibilityIdentifier("login.close")
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .forgot: ForgotPasswordView()
                case let .invite(token): AcceptInviteView(token: token)
                }
            }
            .alert("Abrir convite", isPresented: $showInvite) {
                TextField("Código ou link do convite", text: $inviteToken)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Continuar") {
                    let token = Self.inviteToken(from: inviteToken)
                    if !token.isEmpty { path.append(Route.invite(token)) }
                }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Cole o link recebido no e-mail de convite.")
            }
        }
    }

    private func link(_ title: String, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.orvya(.subheadline, weight: .medium))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .foregroundStyle(Color.brandPrimary)
        .accessibilityIdentifier(identifier)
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
