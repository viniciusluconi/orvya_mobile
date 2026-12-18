import Foundation
import OrvyaKit

/// Dependências do app: cliente da API e serviços, montados uma vez por processo.
@MainActor
final class AppEnvironment {
    static let shared = AppEnvironment()

    let client: APIClient
    let baseURL: URL
    let credentialStore: CredentialStore
    let isUITesting: Bool

    private init() {
        let env = ProcessInfo.processInfo.environment
        let args = ProcessInfo.processInfo.arguments
        isUITesting = args.contains("-ui-testing")
        // Testes de interface apontam para a pilha de integração do CI (ORVYA_BASE_URL); o app publicado usa o Info.plist.
        let configured = (Bundle.main.object(forInfoDictionaryKey: "OrvyaBaseURL") as? String) ?? "https://app.orvya.net"
        let override = isUITesting ? env["ORVYA_BASE_URL"] : nil
        baseURL = URL(string: override ?? configured) ?? URL(string: "https://app.orvya.net")!
        let store: CredentialStore = KeychainCredentialStore(service: isUITesting ? "net.orvya.ios.session.uitests" : "net.orvya.ios.session")
        if args.contains("-reset-session") {
            store.clear()
            // Os testes começam sem "Último acesso" na folha Entrar.
            SignInMethod.last = nil
        }
        credentialStore = store
        #if DEBUG
        // Prévia do layout sem servidor: o Assistente responde com dados fictícios (o resto segue "Sem conexão").
        let transport: HTTPTransport = args.contains("-ui-layout-preview") ? CaptainPreviewTransport() : URLSessionTransport()
        #else
        let transport: HTTPTransport = URLSessionTransport()
        #endif
        client = APIClient(configuration: APIConfiguration(baseURL: baseURL, userAgent: Self.userAgent), transport: transport, store: store)
    }

    static var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }

    /// Identifica o app nos registros de sessão (Meu perfil › Sessões mostra o User-Agent).
    static var userAgent: String {
        "Orvya-iOS/\(appVersion.replacingOccurrences(of: " ", with: "")) (iPhone; iOS \(ProcessInfo.processInfo.operatingSystemVersionString))"
    }
}
