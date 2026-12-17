import SwiftUI

/// Variantes dos botões do web (shadcn/button.tsx): primário azul sólido, secundário cinza névoa, fantasma (texto
/// azul), cancelar (texto cinza) e destrutivo vermelho. Todos em pílula, com o texto em caixa alta no peso 600.
enum OButtonVariant: Sendable {
    case primary, secondary, ghost, cancel, danger, dangerGhost, outline
}

enum OButtonSize: Sendable {
    case small, regular, large

    var height: CGFloat {
        switch self {
        case .small: OSize.controlSmall
        case .regular: OSize.control
        case .large: OSize.controlLarge
        }
    }

    var padding: CGFloat {
        switch self {
        case .small: 16
        case .regular: 20
        case .large: 20
        }
    }
}

struct OButtonStyle: ButtonStyle {
    var variant: OButtonVariant = .primary
    var size: OButtonSize = .regular
    var fullWidth = false
    @Environment(\.isEnabled) private var isEnabled
    @ScaledMetric(relativeTo: .subheadline) private var scale: CGFloat = 1

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .oButtonText()
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .foregroundStyle(foreground)
            .padding(.horizontal, hasBackground ? size.padding : 6)
            .frame(minHeight: size.height * min(scale, 1.4))
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .background {
                if hasBackground {
                    Capsule(style: .continuous).fill(background)
                }
            }
            .contentShape(Capsule())
            .opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.45)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }

    private var hasBackground: Bool {
        switch variant {
        case .primary, .secondary, .danger, .outline: true
        case .ghost, .cancel, .dangerGhost: false
        }
    }

    private var background: Color {
        switch variant {
        case .primary: .oPrimary
        case .secondary: .oSubtle
        case .danger: .oDanger
        case .outline: .oSubtle
        default: .clear
        }
    }

    private var foreground: Color {
        switch variant {
        case .primary: .oOnPrimary
        case .secondary, .outline: .oTextSecondary
        case .ghost: .oPrimaryText
        case .cancel: .oTextMuted
        case .danger: .white
        case .dangerGhost: .oDanger
        }
    }
}

extension ButtonStyle where Self == OButtonStyle {
    static var oPrimary: OButtonStyle { OButtonStyle(variant: .primary) }
    static var oSecondary: OButtonStyle { OButtonStyle(variant: .secondary) }
    static var oGhost: OButtonStyle { OButtonStyle(variant: .ghost) }
    static var oCancel: OButtonStyle { OButtonStyle(variant: .cancel) }
    static var oDanger: OButtonStyle { OButtonStyle(variant: .danger) }
    static var oOutline: OButtonStyle { OButtonStyle(variant: .outline) }

    static func o(_ variant: OButtonVariant, size: OButtonSize = .regular, fullWidth: Bool = false) -> OButtonStyle {
        OButtonStyle(variant: variant, size: size, fullWidth: fullWidth)
    }
}

/// Botão com rótulo e ícone opcional, no estilo do web: `OButton("Salvar", icon: .check) { ... }`.
struct OButton: View {
    let title: String
    var icon: OIcon?
    var variant: OButtonVariant = .primary
    var size: OButtonSize = .regular
    var fullWidth = false
    var isLoading = false
    let action: () -> Void

    init(_ title: String, icon: OIcon? = nil, variant: OButtonVariant = .primary, size: OButtonSize = .regular,
         fullWidth: Bool = false, isLoading: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.variant = variant
        self.size = size
        self.fullWidth = fullWidth
        self.isLoading = isLoading
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if isLoading {
                    ProgressView().controlSize(.small).tint(variant == .primary || variant == .danger ? Color.oOnPrimary : Color.oTextMuted)
                } else if let icon {
                    IconView(icon, size: 16)
                }
                Text(title)
            }
        }
        .buttonStyle(.o(variant, size: size, fullWidth: fullWidth))
        .disabled(isLoading)
        .accessibilityLabel(title)
    }
}

/// Botão só de ícone (38 pt visíveis, 44 pt de toque), com rótulo para o VoiceOver.
struct OIconButton: View {
    let icon: OIcon
    let label: String
    var size: CGFloat = 20
    var tint: Color = .oText
    var filled = false
    let action: () -> Void

    init(_ icon: OIcon, label: String, size: CGFloat = 20, tint: Color = .oText, filled: Bool = false, action: @escaping () -> Void) {
        self.icon = icon
        self.label = label
        self.size = size
        self.tint = tint
        self.filled = filled
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            IconView(icon, size: size)
                .foregroundStyle(tint)
                .frame(width: 38, height: 38)
                .background {
                    if filled { Circle().fill(Color.oSubtle) }
                }
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Botão redondo primário "+" (o "Adicionar" do web), flutuante no canto das listas.
struct OFloatingAddButton: View {
    var label = "Adicionar"
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            IconView(.plus, size: 20)
                .foregroundStyle(Color.oOnPrimary)
                .frame(width: 56, height: 56)
                .background(Circle().fill(Color.oPrimary))
                .shadow(color: .black.opacity(0.18), radius: 8, y: 4)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .padding(.trailing, OSpace.xl)
        .padding(.bottom, OSpace.xl)
    }
}

/// Link em texto azul (o `link` do web) que segue a fonte em volta, sem caixa alta.
struct OTextLink: View {
    let title: String
    var icon: OIcon?
    let action: () -> Void

    init(_ title: String, icon: OIcon? = nil, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let icon { IconView(icon, size: 16) }
                Text(title)
            }
            .foregroundStyle(Color.oPrimaryText)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Fechar uma folha: o "x" no canto, no lugar do texto "Fechar" (padrão do app).
struct OCloseButton: View {
    var label = "Fechar"
    let action: () -> Void

    init(label: String = "Fechar", action: @escaping () -> Void) {
        self.label = label
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            IconView(.times, size: 20)
                .foregroundStyle(Color.oText)
                .frame(width: 32, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Voltar com a seta "<" (folhas que empilham telas sem a barra do sistema).
struct OBackButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            IconView(.angleLeft, size: 20)
                .foregroundStyle(Color.oText)
                .frame(width: 32, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Voltar")
    }
}
