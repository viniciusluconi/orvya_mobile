import Foundation
import Observation
import SwiftUI

/// Retorno visual das operações ("Processo salvo", erros de ações rápidas).
@MainActor
@Observable
final class ToastCenter {
    struct Toast: Identifiable, Equatable {
        enum Kind { case success, error, info }
        let id = UUID()
        let message: String
        let kind: Kind
    }

    private(set) var current: Toast?

    func success(_ message: String) { show(Toast(message: message, kind: .success)) }
    func error(_ message: String) { show(Toast(message: message, kind: .error)) }
    func info(_ message: String) { show(Toast(message: message, kind: .info)) }

    func error(_ error: Error) {
        self.error((error as? LocalizedError)?.errorDescription ?? "Não foi possível concluir a operação. Tente novamente.")
    }

    private func show(_ toast: Toast) {
        current = toast
        UIAccessibility.post(notification: .announcement, argument: toast.message)
        let id = toast.id
        Task {
            try? await Task.sleep(nanoseconds: toast.kind == .error ? 5_000_000_000 : 3_000_000_000)
            if current?.id == id { current = nil }
        }
    }

    func dismiss() { current = nil }
}

struct ToastOverlay: View {
    @Environment(ToastCenter.self) private var toasts

    var body: some View {
        VStack {
            Spacer()
            if let toast = toasts.current {
                HStack(spacing: 10) {
                    Image(systemName: icon(toast.kind))
                        .foregroundStyle(color(toast.kind))
                        .accessibilityHidden(true)
                    Text(toast.message)
                        .font(.orvya(.subheadline))
                        .foregroundStyle(Color.orvyaInk)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .orvyaSurface(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .padding(.horizontal, 16)
                .padding(.bottom, 64)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .onTapGesture { toasts.dismiss() }
                .accessibilityIdentifier("toast")
            }
        }
        .animation(.spring(duration: 0.3), value: toasts.current)
        // Retorno tátil do resultado (sucesso ou erro), como os apps do sistema; o aviso informativo fica sem vibração.
        .sensoryFeedback(trigger: toasts.current) { _, toast in
            switch toast?.kind {
            case .success: .success
            case .error: .error
            default: nil
            }
        }
        .allowsHitTesting(toasts.current != nil)
    }

    private func icon(_ kind: ToastCenter.Toast.Kind) -> String {
        switch kind {
        case .success: "checkmark.circle.fill"
        case .error: "exclamationmark.triangle.fill"
        case .info: "info.circle.fill"
        }
    }

    private func color(_ kind: ToastCenter.Toast.Kind) -> Color {
        switch kind {
        case .success: .statusSuccess
        case .error: .statusDanger
        case .info: .brandPrimary
        }
    }
}
