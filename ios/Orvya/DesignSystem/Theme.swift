import SwiftUI
import UIKit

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

    /// Fundo opaco das telas e das barras (cinza puro quase branco), atrás dos cartões brancos.
    static let orvyaCanvas = Color(uiColor: .orvyaCanvas)
    /// Cartões, campos e painéis flutuantes.
    static let orvyaCard = Color(uiColor: .orvyaCard)
    /// Fundo do menu lateral: o azul 50 da marca (#ECF4FC).
    static let orvyaMenu = Color(uiColor: .orvyaMenu)
    /// Destino atual no menu lateral: o azul 100 da marca (#D9E9F8).
    static let orvyaMenuSelection = Color(uiColor: .orvyaMenuSelection)
    /// Bordas e divisórias (o cinza 200 do web).
    static let orvyaLine = Color(uiColor: .orvyaLine)
    /// Texto principal do design system (#212121).
    static let orvyaInk = Color(uiColor: .orvyaInk)
}

/// As mesmas cores para o UIKit (barras de navegação e de ferramentas), com o par do tema escuro.
extension UIColor {
    static var orvyaCanvas: UIColor { orvyaDynamic(light: 0xF7F7F7, dark: 0x000000) }
    static var orvyaCard: UIColor { orvyaDynamic(light: 0xFFFFFF, dark: 0x1C1C1E) }
    static var orvyaMenu: UIColor { orvyaDynamic(light: 0xECF4FC, dark: 0x101418) }
    static var orvyaMenuSelection: UIColor { orvyaDynamic(light: 0xD9E9F8, dark: 0x1E2A37) }
    static var orvyaLine: UIColor { orvyaDynamic(light: 0xE1E1E1, dark: 0x38383A) }
    static var orvyaInk: UIColor { orvyaDynamic(light: 0x212121, dark: 0xF3F3F3) }

    private static func orvyaDynamic(light: UInt32, dark: UInt32) -> UIColor {
        UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        }
    }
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

/// Ícones mais leves e um pouco menores em todos os rótulos, como no app do Claude: o SF Symbol fica no peso Light e
/// na escala pequena; título, cor e disposição continuam os do estilo automático de cada lugar (lista, menu, barra).
struct OrvyaLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        Label {
            configuration.title
        } icon: {
            configuration.icon
                .fontWeight(.light)
                .imageScale(.small)
        }
        .labelStyle(.automatic)
    }
}

extension View {
    /// Fundo opaco das listas e formulários: tira o fundo agrupado do sistema e põe o do Orvya atrás dos cartões.
    func orvyaCanvas() -> some View {
        scrollContentBackground(.hidden)
            .background(Color.orvyaCanvas)
    }

    /// Painel flutuante opaco (indicadores de progresso, barras de desfazer, toasts) no lugar do material translúcido.
    func orvyaSurface<S: Shape>(_ shape: S) -> some View {
        background {
            shape
                .fill(Color.orvyaCard)
                .shadow(color: .black.opacity(0.10), radius: 12, x: 0, y: 4)
        }
        .overlay { shape.stroke(Color.orvyaLine, lineWidth: 0.5) }
    }
}

/// Aparência das barras do UIKit: opacas, na cor do fundo das telas e sem a linha inferior (menos transparência).
@MainActor
enum OrvyaChrome {
    static func configure() {
        let nav = UINavigationBarAppearance()
        nav.configureWithOpaqueBackground()
        nav.backgroundColor = .orvyaCanvas
        nav.shadowColor = .clear
        nav.titleTextAttributes = [.foregroundColor: UIColor.orvyaInk]
        nav.largeTitleTextAttributes = [.foregroundColor: UIColor.orvyaInk]
        let navigationBar = UINavigationBar.appearance()
        navigationBar.standardAppearance = nav
        navigationBar.scrollEdgeAppearance = nav
        navigationBar.compactAppearance = nav
        navigationBar.compactScrollEdgeAppearance = nav

        let tools = UIToolbarAppearance()
        tools.configureWithOpaqueBackground()
        tools.backgroundColor = .orvyaCanvas
        tools.shadowColor = .clear
        let toolbar = UIToolbar.appearance()
        toolbar.standardAppearance = tools
        toolbar.scrollEdgeAppearance = tools
        toolbar.compactAppearance = tools
        toolbar.compactScrollEdgeAppearance = tools
    }
}

/// Botão principal: fundo Azul Profundo e texto branco nos dois temas (5,0:1), em cápsula como os botões do Claude.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            // Desabilitado: cinza com texto escuro (cerca de 6:1), em vez do azul translúcido com texto branco.
            .foregroundStyle(isEnabled ? Color.white : Self.disabledText)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(isEnabled ? Color.buttonPrimary.opacity(configuration.isPressed ? 0.8 : 1) : Color(.systemGray5), in: Capsule())
            .contentShape(Capsule())
    }

    private static let disabledText = Color(UIColor { $0.userInterfaceStyle == .dark ? .lightGray : .darkGray })
}

/// Botão secundário: cápsula branca com contorno fino e texto azul.
struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.medium))
            .foregroundStyle(Color.brandPrimary)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(Color.orvyaCard.opacity(configuration.isPressed ? 0.6 : 1), in: Capsule())
            .overlay { Capsule().strokeBorder(Color.orvyaLine, lineWidth: 1) }
            .contentShape(Capsule())
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var orvyaPrimary: PrimaryButtonStyle { PrimaryButtonStyle() }
}

extension ButtonStyle where Self == SecondaryButtonStyle {
    static var orvyaSecondary: SecondaryButtonStyle { SecondaryButtonStyle() }
}
