import SwiftUI

/// Paleta do Orvya (docs/identidade-visual): Azul Profundo nos botões e marca; Céu como destaque no tema escuro.
extension Color {
    static let brandPrimary = Color("BrandPrimary")
    static let buttonPrimary = Color("ButtonPrimary")
    static let brandNavy = Color("BrandNavy")
    static let statusSuccess = Color("StatusSuccess")
    static let statusWarning = Color("StatusWarning")
    static let statusDanger = Color("StatusDanger")
    static let aiViolet = Color("AIViolet")
    static let graphite = Color("Graphite")
}

extension ShapeStyle where Self == Color {
    static var brandPrimary: Color { .brandPrimary }
}

/// Tons de status das listas (em dia, atenção, atrasado) e neutros.
enum StatusTone {
    case success, warning, danger, info, neutral, ai

    var color: Color {
        switch self {
        case .success: .statusSuccess
        case .warning: .statusWarning
        case .danger: .statusDanger
        case .info: .brandPrimary
        case .neutral: .secondary
        case .ai: .aiViolet
        }
    }
}

/// Botão principal: fundo Azul Profundo e texto branco nos dois temas (5,0:1).
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            // Desabilitado: cinza com texto escuro (cerca de 6:1), em vez do azul translúcido com texto branco.
            .foregroundStyle(isEnabled ? Color.white : Self.disabledText)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(isEnabled ? Color.buttonPrimary.opacity(configuration.isPressed ? 0.8 : 1) : Color(.systemGray5), in: RoundedRectangle(cornerRadius: 12))
            .contentShape(RoundedRectangle(cornerRadius: 12))
    }

    private static let disabledText = Color(UIColor { $0.userInterfaceStyle == .dark ? .lightGray : .darkGray })
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.medium))
            .foregroundStyle(Color.brandPrimary)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(Color(.secondarySystemFill).opacity(configuration.isPressed ? 0.6 : 1), in: RoundedRectangle(cornerRadius: 12))
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var orvyaPrimary: PrimaryButtonStyle { PrimaryButtonStyle() }
}

extension ButtonStyle where Self == SecondaryButtonStyle {
    static var orvyaSecondary: SecondaryButtonStyle { SecondaryButtonStyle() }
}
