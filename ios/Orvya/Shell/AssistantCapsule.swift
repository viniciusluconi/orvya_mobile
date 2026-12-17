import OrvyaKit
import SwiftUI

/// Cápsula do Assistente flutuando no rodapé, à direita (como a do app de referência e a barra do web): pílula branca
/// com sombra, a marca do Assistente em degradê, o nome e o botão escuro de abrir. O toque abre o Assistente em tela
/// cheia (fecha no "x"). O ⋮ da conta pode ocultá-la ("Ocultar barra do Assistente").
struct AssistantCapsule: View {
    @Environment(AppRouter.self) private var router
    @AppStorage(AssistantCapsule.hiddenKey) private var hidden = false

    static let hiddenKey = "orvya.assistantPill.hidden"

    var body: some View {
        if Badges.shared.assistantVisible && !hidden {
            HStack {
                Spacer(minLength: 0)
                Button { router.isAssistantOpen = true } label: {
                    HStack(spacing: 8) {
                        AssistantGradientMark(size: 18)
                        Text("Assistente")
                            .font(.inter(15, .medium, relativeTo: .callout))
                            .foregroundStyle(Color.oText)
                        IconView(.sparkles, size: 16)
                            .foregroundStyle(Color.oBackground)
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(Color.oText))
                    }
                    .padding(.leading, 14)
                    .padding(.trailing, 6)
                    .frame(height: 44)
                    .background(Capsule().fill(Color.oSurface))
                    .overlay(Capsule().strokeBorder(AssistantGradientMark.gradient, lineWidth: 1))
                    .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Abrir o Assistente")
                .accessibilityIdentifier("assistant.capsule")
                .contextMenu {
                    Button { hidden = true } label: { Label("Ocultar barra do Assistente", icon: .eyeSlash) }
                }
            }
            .padding(.horizontal, OSpace.lg)
            .padding(.bottom, OSpace.sm)
        }
    }
}

/// A marca do Assistente em degradê (a `GradientMark` do web: captain-600 → captain-glow).
struct AssistantGradientMark: View {
    var size: CGFloat = 18

    static var gradient: LinearGradient {
        LinearGradient(colors: [Color(uiColor: .dynamic(0x2781F6, 0x579DF8)), Color(uiColor: .dynamic(0x7FD4FF, 0x9EDFFF))],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    var body: some View {
        Image(OIcon.captain)
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .foregroundStyle(Self.gradient)
            .accessibilityHidden(true)
    }
}

/// O Assistente em tela cheia, aberto pela cápsula: "x" para fechar e "⋮" com as conversas (da própria tela).
struct AssistantFullScreen: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            AssistantChatScreen(chatId: nil, draft: nil)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        OCloseButton { dismiss() }.accessibilityIdentifier("assistant.close")
                    }
                }
                .navigationDestination(for: AppRoute.self) { route in
                    RouteDestination(route: route)
                }
        }
    }
}
