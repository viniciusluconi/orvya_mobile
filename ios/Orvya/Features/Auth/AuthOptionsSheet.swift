import AuthenticationServices
import OrvyaKit
import SwiftUI

/// Folha Entrar, que sobe do "Já tenho uma conta" das boas-vindas: Google, Apple e e-mail, como no web. Pelo Google e
/// pela Apple, a conta já ligada entra direto; sem conta, segue para a última etapa do cadastro (nome e celular
/// opcional), como o web faz no login pelo Google. O e-mail abre a entrada por e-mail e senha, que tem o cadastro por
/// e-mail no rodapé. A forma usada da última vez aparece marcada com "Último acesso".
/// No modo `.signup` ("Primeiros passos", das boas-vindas, como o do ODSign), as mesmas opções levam ao cadastro: o
/// Google e a Apple seguem para a última etapa (a conta já ligada entra direto) e o e-mail abre o cadastro por e-mail.
struct AuthOptionsSheet: View {
    enum Mode: String, Identifiable {
        case signIn, signup
        var id: String { rawValue }
    }

    var mode: Mode = .signIn
    var showGoogle = true
    var lastMethod: SignInMethod?
    /// Fecha a folha e abre a tela cheia seguinte (entrada ou cadastro por e-mail, última etapa com o Google ou a Apple).
    let proceed: (AuthFlowView.Screen) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(\.webAuthenticationSession) private var webAuth
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss
    @State private var busy: SignInMethod?
    @State private var error: String?
    @State private var appleSignIn = AppleSignIn()
    @State private var contentHeight: CGFloat = 460
    @ScaledMetric(relativeTo: .body) private var optionHeight: CGFloat = 52

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Text(mode == .signup ? "Primeiros passos" : "Entrar")
                    .font(.orvya(.title2, weight: .bold))
                    .foregroundStyle(Color.orvyaInk)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 28)
                VStack(spacing: 14) {
                    if showGoogle { googleButton }
                    appleButton
                    emailButton
                }
                .padding(.top, 24)
                if let error {
                    BannerView(text: error, tone: .danger)
                        .padding(.top, 16)
                        .accessibilityIdentifier("authSheet.error")
                }
                LegalNotice()
                    .padding(.top, 20)
                Button { dismiss() } label: {
                    Text("Cancelar")
                        .font(.orvya(.body, weight: .semibold))
                        .foregroundStyle(Color.orvyaInk)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.vertical, 12)
                .accessibilityIdentifier("authSheet.cancel")
            }
            .padding(.horizontal, OrvyaLayout.margin)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.height
            } action: { height in
                contentHeight = height
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .disabled(busy != nil)
        .interactiveDismissDisabled(busy != nil)
        .presentationDetents([.height(contentHeight + 8)])
        .presentationDragIndicator(.hidden)
        .presentationCornerRadius(OrvyaRadius.sheet)
        .presentationBackground(Color.orvyaCard)
    }

    // MARK: - Opções

    private var googleButton: some View {
        Button { Task { await continueWithGoogle() } } label: {
            AuthOptionLabel(title: "Continuar com o Google", busy: busy == .google) {
                Image("GoogleG").resizable().scaledToFit().frame(width: 20, height: 20).accessibilityHidden(true)
            }
        }
        .buttonStyle(AuthOptionButtonStyle())
        .overlay(alignment: .topTrailing) { badge(.google) }
        .accessibilityValue(isLast(.google) ? "Último acesso" : "")
        .accessibilityIdentifier("login.google")
    }

    /// O botão oficial da Apple ("Continuar com a Apple"), com contorno no tema claro como os demais.
    private var appleButton: some View {
        AppleSignInButton(type: .continue, identifier: "login.apple", cornerRadius: optionHeight / 2, outline: true) {
            Task { await continueWithApple() }
        }
        .frame(height: optionHeight)
        .clipShape(Capsule())
        .id(colorScheme)
        .overlay {
            if busy == .apple {
                Capsule().fill(Color.orvyaCard.opacity(0.6))
                ProgressView().tint(Color.gray)
            }
        }
        .overlay(alignment: .topTrailing) { badge(.apple) }
        .accessibilityLabel("Continuar com a Apple")
        .accessibilityValue(isLast(.apple) ? "Último acesso" : "")
    }

    private var emailButton: some View {
        Button {
            proceed(mode == .signup ? .signup : .emailLogin)
        } label: {
            AuthOptionLabel(title: mode == .signup ? "Continuar com um e-mail" : "Usar e-mail e senha") {
                Image(systemName: "envelope")
                    .font(.orvya(.body, weight: .medium))
                    .accessibilityHidden(true)
            }
        }
        .buttonStyle(AuthOptionButtonStyle())
        .overlay(alignment: .topTrailing) { badge(.email) }
        .accessibilityValue(isLast(.email) ? "Último acesso" : "")
        .accessibilityIdentifier(mode == .signup ? "authSheet.signupEmail" : "authSheet.email")
    }

    /// "Último acesso" só na folha Entrar.
    private func isLast(_ method: SignInMethod) -> Bool {
        mode == .signIn && lastMethod == method
    }

    @ViewBuilder private func badge(_ method: SignInMethod) -> some View {
        if isLast(method) {
            LastUsedBadge()
                .padding(.trailing, 18)
                .offset(y: -10)
        }
    }

    // MARK: - Google e Apple

    /// Abre o Google no navegador do sistema (cliente iOS, PKCE) e envia o ID token: a conta ligada entra; sem conta,
    /// segue para a última etapa do cadastro. Cancelar a janela não mostra erro.
    private func continueWithGoogle() async {
        guard busy == nil else { return }
        error = nil
        busy = .google
        defer { busy = nil }
        do {
            let start = try await session.auth.googleAppStart()
            let request = GoogleSignIn.Request(clientId: start.clientId, nonce: start.nonce)
            guard let url = request.authorizationURL else { throw GoogleSignIn.Failure(code: "falhou") }
            let callback = try await webAuth.authenticate(using: url, callbackURLScheme: request.callbackScheme, preferredBrowserSession: .shared)
            let code = try request.code(from: callback)
            let idToken = try await request.idToken(exchanging: code)
            try await finish(try await session.auth.googleAppSignupStart(idToken: idToken), provider: .google)
        } catch let e as ASWebAuthenticationSessionError where e.code == .canceledLogin {
        } catch let e as GoogleSignIn.Failure where e.code == "cancelado" {
        } catch let e as GoogleSignIn.Failure {
            error = e.errorDescription
        } catch let e as APIError {
            error = e.userMessage
        } catch {
            self.error = GoogleSignIn.message(for: "falhou")
        }
    }

    /// Pede o ID Apple (folha do sistema, com o nome para o cadastro) e envia o identity token: a conta ligada entra; sem
    /// conta, segue para a última etapa do cadastro. Cancelar não mostra erro.
    private func continueWithApple() async {
        guard busy == nil else { return }
        error = nil
        busy = .apple
        defer { busy = nil }
        do {
            let start = try await session.auth.appleAppStart()
            guard let credential = try await appleSignIn.request(nonce: start.nonce, includeName: true) else { return }
            let result = try await session.auth.appleAppSignupStart(identityToken: credential.identityToken, name: credential.fullName)
            try await finish(result, provider: .apple)
        } catch let e as AppleSignIn.Failure {
            error = e.errorDescription
        } catch let e as APIError {
            error = e.userMessage
        } catch {
            self.error = AppleSignIn.Failure(code: "falhou").errorDescription
        }
    }

    /// Conta ligada: a sessão já foi aberta pelo servidor. Sem conta: a última etapa do cadastro.
    private func finish(_ result: ProviderSignupStart, provider: SignupProvider) async throws {
        if let pending = result.signup {
            proceed(.providerSignup(ProviderSignup(provider: provider, pending: pending)))
        } else {
            try await session.didOpenSession(method: provider == .google ? .google : .apple)
        }
    }
}
