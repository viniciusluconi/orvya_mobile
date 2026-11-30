import AuthenticationServices
import SwiftUI
import UIKit

/// Iniciar sessão com a Apple: pede ao ID Apple um identity token com o nonce emitido pelo servidor e devolve também o
/// authorization code (usado no vínculo para o servidor poder revogar o acesso). Login e vínculo usam o mesmo pedido.
@MainActor
final class AppleSignIn: NSObject, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
    struct Credential {
        let identityToken: String
        let authorizationCode: String?
    }

    struct Failure: LocalizedError {
        let code: String
        var errorDescription: String? {
            code == "indisponivel" ? "O login com a Apple não está disponível no momento." : "Não foi possível entrar com a Apple. Tente novamente."
        }
    }

    private var continuation: CheckedContinuation<Credential?, Error>?
    /// Mantém o pedido vivo até a resposta (o controller não retém o delegate).
    private var controller: ASAuthorizationController?

    /// Devolve `nil` quando a pessoa cancela.
    func request(nonce: String) async throws -> Credential? {
        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.requestedScopes = [.email]
        request.nonce = nonce
        let controller = ASAuthorizationController(authorizationRequests: [request])
        controller.delegate = self
        controller.presentationContextProvider = self
        self.controller = controller
        return try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            controller.performRequests()
        }
    }

    nonisolated func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        let apple = authorization.credential as? ASAuthorizationAppleIDCredential
        let token = apple?.identityToken.flatMap { String(data: $0, encoding: .utf8) }
        let code = apple?.authorizationCode.flatMap { String(data: $0, encoding: .utf8) }
        MainActor.assumeIsolated {
            if let token {
                finish(.success(Credential(identityToken: token, authorizationCode: code)))
            } else {
                finish(.failure(Failure(code: "falhou")))
            }
        }
    }

    nonisolated func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        let canceled = (error as? ASAuthorizationError)?.code == .canceled
        let unavailable = (error as? ASAuthorizationError)?.code == .notHandled
        MainActor.assumeIsolated {
            if canceled {
                finish(.success(nil))
            } else {
                finish(.failure(Failure(code: unavailable ? "indisponivel" : "falhou")))
            }
        }
    }

    nonisolated func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            return scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? ASPresentationAnchor()
        }
    }

    private func finish(_ result: Result<Credential?, Error>) {
        continuation?.resume(with: result)
        continuation = nil
        controller = nil
    }
}

/// Botão oficial "Iniciar sessão com a Apple" (exigência das diretrizes de interface), no estilo do tema atual.
struct AppleSignInButton: UIViewRepresentable {
    var type: ASAuthorizationAppleIDButton.ButtonType = .signIn
    var identifier: String?
    /// Raio dos cantos; na entrada, metade da altura (pílula, como os demais botões do app).
    var cornerRadius: CGFloat = 12
    let action: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    func makeCoordinator() -> Coordinator { Coordinator(action: action) }

    func makeUIView(context: Context) -> ASAuthorizationAppleIDButton {
        let button = ASAuthorizationAppleIDButton(authorizationButtonType: type, authorizationButtonStyle: colorScheme == .dark ? .white : .black)
        button.cornerRadius = cornerRadius
        button.accessibilityIdentifier = identifier
        button.addTarget(context.coordinator, action: #selector(Coordinator.tap), for: .touchUpInside)
        return button
    }

    func updateUIView(_ view: ASAuthorizationAppleIDButton, context: Context) {
        context.coordinator.action = action
        view.cornerRadius = cornerRadius
    }

    @MainActor
    final class Coordinator: NSObject {
        var action: () -> Void
        init(action: @escaping () -> Void) { self.action = action }
        @objc func tap() { action() }
    }
}
