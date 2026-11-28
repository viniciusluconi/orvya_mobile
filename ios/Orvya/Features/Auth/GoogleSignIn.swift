import AuthenticationServices
import CryptoKit
import Foundation
import Security

/// Entrar com o Google no app: abre `/auth/google/start?app=ios` numa `ASWebAuthenticationSession`, recebe
/// `orvya://auth/google?code=` (ou `?erro=`) e troca o código pela sessão com o verificador PKCE, que nunca sai do aparelho.
/// Só entra em conta já ligada ao Google: o app não cadastra escritório.
enum GoogleSignIn {
    static let callbackScheme = "orvya"

    struct Failure: LocalizedError {
        let code: String
        var errorDescription: String? { GoogleSignIn.message(for: code) }
    }

    /// Verificador PKCE (43 a 128 caracteres base64url) e o desafio S256 enviado ao servidor.
    static func makeVerifier() -> (verifier: String, challenge: String) {
        var bytes = [UInt8](repeating: 0, count: 48)
        if SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) != errSecSuccess {
            bytes = (0 ..< 48).map { _ in UInt8.random(in: .min ... .max) }
        }
        let verifier = base64URL(Data(bytes))
        let challenge = base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
        return (verifier, challenge)
    }

    static func startURL(baseURL: URL, challenge: String) -> URL? {
        var c = URLComponents(url: baseURL.appendingPathComponent("api/v1/auth/google/start"), resolvingAgainstBaseURL: false)
        c?.queryItems = [
            URLQueryItem(name: "purpose", value: "LOGIN"),
            URLQueryItem(name: "app", value: "ios"),
            URLQueryItem(name: "challenge", value: challenge),
        ]
        return c?.url
    }

    /// Lê o retorno do servidor: devolve o código ou lança o erro com a mensagem da web.
    static func code(from callback: URL) throws -> String {
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        if let code = items.first(where: { $0.name == "code" })?.value, !code.isEmpty { return code }
        throw Failure(code: items.first(where: { $0.name == "erro" })?.value ?? "falhou")
    }

    /// Mesmas mensagens do botão da web (`GoogleSignIn.tsx`), sem os fluxos que não existem no app.
    static func message(for code: String) -> String {
        switch code {
        case "indisponivel": "O login com Google não está disponível no momento."
        case "cancelado": "O login com Google foi cancelado."
        case "sessao-expirada": "A tentativa de login com Google expirou. Tente novamente."
        case "email-nao-verificado": "O e-mail da sua conta Google não está verificado."
        case "vinculo-necessario": "Já existe uma conta Orvya com este e-mail. Entre com e-mail e senha e conecte o Google em Meu perfil › Segurança."
        case "sem-conta": "Não há conta Orvya ligada a esta conta Google. Peça um convite ao administrador do seu escritório."
        case "sem-acesso": "Seu acesso está desativado. Procure o administrador do escritório."
        case "desativado": "Sua conta está desativada. Procure o administrador do escritório."
        case "limite": "Muitas tentativas. Aguarde alguns minutos e tente novamente."
        case "manutencao": "A plataforma está em manutenção. Tente novamente em instantes."
        default: "Não foi possível entrar com o Google. Tente novamente."
        }
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
