import Foundation
import Observation
import OrvyaKit

/// Estado da sessão do app: carrega `/auth/me`, aplica a identidade (`X-Orvya-Context`) e reage à expiração.
@MainActor
@Observable
final class SessionStore {
    enum State: Equatable {
        case launching
        case signedOut
        case signedIn(Me)
        case failed(String)
    }

    private(set) var state: State = .launching
    /// Mensagem exibida na tela de login depois de uma expiração ("Sua sessão expirou...").
    var notice: String?
    /// Muda a cada troca de conta/escritório: as telas usam como `id` para descartar dados do contexto anterior.
    private(set) var contextVersion = 0

    let client: APIClient
    let auth: AuthService
    var onSignedIn: ((Me) -> Void)?
    var onSignedOut: (() -> Void)?

    init(client: APIClient) {
        self.client = client
        auth = AuthService(client: client)
    }

    var me: Me? {
        if case let .signedIn(me) = state { return me }
        return nil
    }

    var member: MemberContext? { me?.membership }

    func start() async {
        await client.setEventHandler { [weak self] event in
            Task { @MainActor in self?.handle(event) }
        }
        guard await client.hasSession else {
            state = .signedOut
            return
        }
        await refresh()
    }

    /// Relê a sessão; troca de identidade descarta os dados do contexto anterior.
    func refresh() async {
        do {
            let me = try await auth.me()
            await apply(me)
        } catch let error as APIError {
            if error.isUnauthenticated {
                await signOutLocally(notice: nil)
            } else if case .signedIn = state {
                // Mantém a sessão em uso; a tela mostra o erro da ação.
            } else {
                state = .failed(error.userMessage)
            }
        } catch {
            state = .failed(APIError.genericMessage)
        }
    }

    /// Grava a identidade no cliente antes de abrir as telas: gravada depois (num `Task` solto), a troca de identidade
    /// descartava como cancelados os pedidos que as telas faziam ao abrir (a Agenda, a tela de abertura, ficava sem
    /// atividades até sair e voltar para ela).
    private func apply(_ me: Me) async {
        let previous = self.me
        await client.setContextIdentity(me.contextIdentity)
        if previous?.contextIdentity != me.contextIdentity { contextVersion += 1 }
        state = .signedIn(me)
        notice = nil
        if previous?.contextIdentity != me.contextIdentity { onSignedIn?(me) }
    }

    func login(email: String, password: String) async throws {
        _ = try await auth.login(email: email, password: password, remember: true)
        let me = try await auth.me()
        await apply(me)
        SignInMethod.last = .email
    }

    /// Iniciar sessão com a Apple: o identity token de conta já ligada vira a sessão (cookies guardados no Keychain).
    func loginWithApple(identityToken: String) async throws {
        _ = try await auth.appleAppSignIn(identityToken: identityToken)
        let me = try await auth.me()
        await apply(me)
        SignInMethod.last = .apple
    }

    /// Entrar com o Google: o ID token do cliente iOS vira a sessão (cookies guardados no Keychain).
    func loginWithGoogle(idToken: String) async throws {
        _ = try await auth.googleAppSignIn(idToken: idToken)
        let me = try await auth.me()
        await apply(me)
        SignInMethod.last = .google
    }

    /// Depois de um fluxo que já abriu a sessão no servidor: cadastro (por e-mail, Google ou Apple), convite aceito ou
    /// "Continuar com o Google/Apple" numa conta já ligada.
    func didOpenSession(method: SignInMethod = .email) async throws {
        let me = try await auth.me()
        await apply(me)
        SignInMethod.last = method
    }

    func switchTenant(_ tenantId: String) async throws {
        try await auth.switchTenant(tenantId)
        TemporaryFiles.purge()
        await client.setContextIdentity(nil)
        let me = try await auth.me()
        await apply(me)
    }

    func logout() async {
        TemporaryFiles.purge()
        AppLock.shared.reset()
        onSignedOut?()
        await auth.logout()
        contextVersion += 1
        state = .signedOut
    }

    /// A conta saiu no servidor (as sessões junto): só limpa o aparelho.
    func didDeleteAccount() async {
        SignInMethod.last = nil
        await signOutLocally(notice: "Sua conta foi excluída.")
    }

    private func signOutLocally(notice: String?) async {
        TemporaryFiles.purge()
        onSignedOut?()
        await client.resetSession()
        contextVersion += 1
        self.notice = notice
        state = .signedOut
    }

    #if DEBUG
    /// Prévia do layout nos testes de interface sem servidor (`-ui-layout-preview`, só em Debug): abre uma sessão local
    /// de demonstração, com dados fictícios e sem rede (os módulos mostram "Sem conexão").
    func openLayoutPreview() {
        let json = #"""
        {"sessionKind":"APP",
         "user":{"id":"preview-user","name":"Marina Duarte","nickname":"Marina","email":"marina@duarte.adv.br","platformRole":"NONE","platformAreas":[],"isPrimarySuperAdmin":false,"hasPhoto":false},
         "tenant":{"id":"preview-tenant","name":"Duarte & Associados","status":"ACTIVE","readOnly":false},
         "membership":{"userId":"preview-user","profile":"COORDINATOR","isAdmin":true,"canAccessFinancial":true,"canAccessHonoraries":true,"teamIds":[]},
         "memberships":[{"tenantId":"preview-tenant","tenantName":"Duarte & Associados","tenantStatus":"ACTIVE"},
                        {"tenantId":"preview-partner","tenantName":"Escritório Parceiro","tenantStatus":"ACTIVE"}],
         "features":{},"preferences":{"timezone":"America/Sao_Paulo"}}
        """#
        guard let me = try? OrvyaJSON.decoder().decode(Me.self, from: Data(json.utf8)) else { return }
        state = .signedIn(me)
    }
    #endif

    private func handle(_ event: SessionEvent) {
        switch event {
        case .unauthenticated:
            guard case .signedIn = state else { return }
            Task { await signOutLocally(notice: "Sua sessão expirou. Entre novamente.") }
        case .contextChanged:
            Task { await refresh() }
        case .installRequired:
            state = .failed("A instalação do Orvya ainda não foi concluída.")
        case let .maintenance(message):
            notice = message
        }
    }
}

/// Forma de entrar usada por último neste iPhone: a folha "Entrar" marca essa opção com "Último acesso". Fica só no
/// aparelho (sem nada da conta) e sai com a exclusão da conta.
enum SignInMethod: String {
    case email, google, apple

    private static let key = "orvya.auth.lastMethod"

    static var last: SignInMethod? {
        get { UserDefaults.standard.string(forKey: key).flatMap(SignInMethod.init(rawValue:)) }
        set { UserDefaults.standard.set(newValue?.rawValue, forKey: key) }
    }
}
