import CryptoKit
import Foundation
import Security

/// Entrar com o Google no app, com o cliente OAuth do tipo iOS (bundle net.orvya.ios): o app abre o Google numa
/// `ASWebAuthenticationSession` com PKCE e o nonce emitido pelo servidor, troca o código pelo ID token direto no Google
/// (cliente iOS não tem segredo) e entrega o token ao servidor, que confere tudo e abre a sessão. Só entra em conta já
/// ligada ao Google: o app não cadastra escritório.
enum GoogleSignIn {
    static let authorizationEndpoint = URL(string: "https://accounts.google.com/o/oauth2/v2/auth")!
    static let tokenEndpoint = URL(string: "https://oauth2.googleapis.com/token")!

    struct Failure: LocalizedError {
        let code: String
        var errorDescription: String? { GoogleSignIn.message(for: code) }
    }

    /// Uma tentativa: verificador PKCE, `state` e o nonce do servidor ficam só na memória do app.
    struct Request {
        let clientId: String
        let nonce: String
        let verifier: String
        let state: String

        init(clientId: String, nonce: String) {
            self.clientId = clientId
            self.nonce = nonce
            verifier = GoogleSignIn.randomToken(48)
            state = GoogleSignIn.randomToken(24)
        }

        /// Esquema invertido do client ID (`com.googleusercontent.apps.<id>`), o retorno aceito pelo Google para clientes iOS.
        var callbackScheme: String {
            let id = clientId.replacingOccurrences(of: ".apps.googleusercontent.com", with: "")
            return "com.googleusercontent.apps.\(id)"
        }

        var redirectURI: String { "\(callbackScheme):/oauth2redirect" }

        var authorizationURL: URL? {
            var c = URLComponents(url: GoogleSignIn.authorizationEndpoint, resolvingAgainstBaseURL: false)
            c?.queryItems = [
                URLQueryItem(name: "client_id", value: clientId),
                URLQueryItem(name: "redirect_uri", value: redirectURI),
                URLQueryItem(name: "response_type", value: "code"),
                URLQueryItem(name: "scope", value: "openid email profile"),
                URLQueryItem(name: "code_challenge", value: GoogleSignIn.challenge(for: verifier)),
                URLQueryItem(name: "code_challenge_method", value: "S256"),
                URLQueryItem(name: "state", value: state),
                URLQueryItem(name: "nonce", value: nonce),
                URLQueryItem(name: "prompt", value: "select_account"),
            ]
            return c?.url
        }

        /// Lê o retorno do Google: confere o `state` e devolve o código.
        func code(from callback: URL) throws -> String {
            let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
            func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
            if let error = value("error") { throw Failure(code: error == "access_denied" ? "cancelado" : "falhou") }
            guard value("state") == state, let code = value("code"), !code.isEmpty else { throw Failure(code: "falhou") }
            return code
        }

        /// Troca o código pelo ID token no Google (PKCE, sem segredo).
        func idToken(exchanging code: String) async throws -> String {
            var req = URLRequest(url: GoogleSignIn.tokenEndpoint)
            req.httpMethod = "POST"
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            var form = URLComponents()
            form.queryItems = [
                URLQueryItem(name: "client_id", value: clientId),
                URLQueryItem(name: "code", value: code),
                URLQueryItem(name: "code_verifier", value: verifier),
                URLQueryItem(name: "redirect_uri", value: redirectURI),
                URLQueryItem(name: "grant_type", value: "authorization_code"),
            ]
            req.httpBody = form.percentEncodedQuery?
                .replacingOccurrences(of: "+", with: "%2B")
                .data(using: .utf8)
            struct TokenResponse: Decodable { let id_token: String? }
            let (data, response) = try await URLSession.shared.data(for: req)
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  let token = try? JSONDecoder().decode(TokenResponse.self, from: data).id_token, !token.isEmpty
            else { throw Failure(code: "falhou") }
            return token
        }
    }

    /// Mesmas mensagens do botão da web (`GoogleSignIn.tsx`), para os erros que acontecem antes de chegar ao servidor.
    static func message(for code: String) -> String {
        switch code {
        case "cancelado": "O login com Google foi cancelado."
        case "indisponivel": "O login com Google não está disponível no momento."
        default: "Não foi possível entrar com o Google. Tente novamente."
        }
    }

    static func challenge(for verifier: String) -> String {
        base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    static func randomToken(_ count: Int) -> String {
        var bytes = [UInt8](repeating: 0, count: count)
        if SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) != errSecSuccess {
            bytes = (0 ..< count).map { _ in UInt8.random(in: .min ... .max) }
        }
        return base64URL(Data(bytes))
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
