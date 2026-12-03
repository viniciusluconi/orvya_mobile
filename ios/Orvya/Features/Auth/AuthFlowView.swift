import OrvyaKit
import SwiftUI

/// Telas sem sessão, no fluxo aprovado pelo dono do produto em 30/11/2026: a tela de boas-vindas embaixo, com o
/// "Primeiros passos" (folha de cadastro com Google, Apple ou e-mail, pedido do dono em 03/12/2026, como o do ODSign) e o
/// "Já tenho uma conta", que abre a folha Entrar (Google, Apple ou e-mail). As telas de e-mail (entrar e, pelo rodapé
/// dela, criar conta) e a última etapa do cadastro com o Google ou a Apple abrem em tela cheia, com o X para voltar às
/// boas-vindas. Recuperar a senha e aceitar convite seguem dentro da entrada por e-mail.
struct AuthFlowView: View {
    /// Tela cheia sobre as boas-vindas.
    enum Screen: Identifiable {
        case emailLogin
        case signup
        case providerSignup(ProviderSignup)

        var id: String {
            switch self {
            case .emailLogin: "emailLogin"
            case .signup: "signup"
            case let .providerSignup(p): "providerSignup-\(p.provider.rawValue)-\(p.pending.email)"
            }
        }
    }

    @Environment(SessionStore.self) private var session
    @State private var options: AuthOptionsSheet.Mode?
    @State private var screen: Screen?
    /// Tela escolhida na folha: abre depois que a folha termina de fechar (duas apresentações não sobem juntas).
    @State private var afterSheet: Screen?
    @State private var signupEnabled = true
    @State private var googleEnabled = true

    var body: some View {
        NavigationStack {
            WelcomeView(notice: session.notice, onStart: startAction) { options = .signIn }
        }
        .sheet(item: $options, onDismiss: openAfterSheet) { mode in
            AuthOptionsSheet(mode: mode, showGoogle: googleEnabled, lastMethod: SignInMethod.last) { next in
                afterSheet = next
                options = nil
            }
        }
        .fullScreenCover(item: $screen) { current in
            switch current {
            case .emailLogin:
                EmailLoginView(signupEnabled: signupEnabled) { screen = .signup }
            case .signup:
                SignupView { screen = .emailLogin }
            case let .providerSignup(pending):
                ProviderSignupView(signup: pending)
            }
        }
        .task { await loadSettings() }
    }

    /// "Primeiros passos" só com o cadastro aberto (`signupEnabled` das configurações públicas).
    private var startAction: (() -> Void)? {
        guard signupEnabled else { return nil }
        return { options = .signup }
    }

    private func openAfterSheet() {
        guard let next = afterSheet else { return }
        afterSheet = nil
        screen = next
    }

    /// Cadastro aberto e Google configurado (`GET /public/settings`). Sem resposta, as opções continuam à vista e o
    /// servidor responde na hora do pedido.
    private func loadSettings() async {
        guard let settings = try? await AccountProfileService(client: session.client).publicSettings() else { return }
        signupEnabled = settings.signupEnabled ?? true
        googleEnabled = settings.googleLoginEnabled ?? true
    }
}
