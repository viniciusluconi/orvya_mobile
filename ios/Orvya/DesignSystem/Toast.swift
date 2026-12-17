import Observation
import SwiftUI
import UIKit

/// Retorno das operações ("Processo salvo", erros), no desenho dos toasts do web: faixa sólida verde, vermelha ou azul
/// com texto branco, no topo da tela.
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
            if let toast = toasts.current {
                HStack(spacing: 10) {
                    IconView(icon(toast.kind), size: 18)
                    Text(toast.message)
                        .font(.oSubheadlineMedium)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    IconView(.times, size: 14).opacity(0.8)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(color(toast.kind), in: RoundedRectangle(cornerRadius: ORadius.control, style: .continuous))
                .shadow(color: .black.opacity(0.15), radius: 10, y: 4)
                .frame(maxWidth: 520)
                .padding(.horizontal, OSpace.page)
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
                .onTapGesture { toasts.dismiss() }
                .accessibilityIdentifier("toast")
                .accessibilityElement(children: .combine)
            }
            Spacer()
        }
        .animation(.spring(duration: 0.3), value: toasts.current)
        .sensoryFeedback(trigger: toasts.current) { _, toast in
            switch toast?.kind {
            case .success: .success
            case .error: .error
            default: nil
            }
        }
        .allowsHitTesting(toasts.current != nil)
    }

    private func icon(_ kind: ToastCenter.Toast.Kind) -> OIcon {
        switch kind {
        case .success: .checkCircle
        case .error: .exclamationCircle
        case .info: .infoCircle
        }
    }

    private func color(_ kind: ToastCenter.Toast.Kind) -> Color {
        switch kind {
        case .success: Color(uiColor: .dynamic(0x067D4D, 0x067D4D))
        case .error: Color(uiColor: .dynamic(0xBA3630, 0xBA3630))
        case .info: Color(uiColor: .dynamic(0x006ED5, 0x006ED5))
        }
    }
}
