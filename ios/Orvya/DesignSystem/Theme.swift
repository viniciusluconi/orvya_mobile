import SwiftUI
import UIKit

/// Paleta do Orvya (docs/identidade-visual e os tokens do web): Azul Profundo nos botões e na marca, Céu como destaque no
/// tema escuro, neutros do web nas superfícies.
extension Color {
    static let brandPrimary = Color("BrandPrimary")
    static let buttonPrimary = Color("ButtonPrimary")
    static let brandNavy = Color("BrandNavy")
    static let statusSuccess = Color("StatusSuccess")
    static let statusWarning = Color("StatusWarning")
    static let statusDanger = Color("StatusDanger")
    static let aiViolet = Color("AIViolet")
    static let graphite = Color("Graphite")

    /// Fundo das telas e das barras: branco, como as telas do Astrea (preto no tema escuro).
    static let orvyaCanvas = Color(uiColor: .orvyaCanvas)
    /// Painéis flutuantes, folhas e toasts.
    static let orvyaCard = Color(uiColor: .orvyaCard)
    /// Superfície suave (o `primary-soft` do web, cinza névoa): campos preenchidos, cartões de filtro e botões secundários.
    static let orvyaSoft = Color(uiColor: .orvyaSoft)
    /// Azul 50 da marca (#ECF4FC): fundos de destaque leves.
    static let orvyaBlue50 = Color(uiColor: .orvyaBlue50)
    /// Azul 100 da marca (#D9E9F8): dia escolhido na agenda e itens selecionados.
    static let orvyaBlue100 = Color(uiColor: .orvyaBlue100)
    /// Bordas e separadores das listas (o cinza 200 do web).
    static let orvyaLine = Color(uiColor: .orvyaLine)
    /// Divisória grossa entre blocos (menu e formulários), no cinza 100 do web.
    static let orvyaDivider = Color(uiColor: .orvyaDivider)
    /// Texto principal do design system (#212121).
    static let orvyaInk = Color(uiColor: .orvyaInk)
    /// Ícones das linhas do menu e dos detalhes (o cinza 700 do web).
    static let orvyaIcon = Color(uiColor: .orvyaIcon)
    /// Estrela de importante (o `priority-gold` do web).
    static let orvyaGold = Color(uiColor: .orvyaGold)
}

/// As mesmas cores para o UIKit (barras de navegação, de ferramentas e de abas), com o par do tema escuro.
extension UIColor {
    static var orvyaCanvas: UIColor { orvyaDynamic(light: 0xFFFFFF, dark: 0x000000) }
    static var orvyaCard: UIColor { orvyaDynamic(light: 0xFFFFFF, dark: 0x1C1C1E) }
    static var orvyaSoft: UIColor { orvyaDynamic(light: 0xF3F3F3, dark: 0x1C1C1E) }
    static var orvyaBlue50: UIColor { orvyaDynamic(light: 0xECF4FC, dark: 0x101418) }
    static var orvyaBlue100: UIColor { orvyaDynamic(light: 0xD9E9F8, dark: 0x1E2A37) }
    static var orvyaLine: UIColor { orvyaDynamic(light: 0xE1E1E1, dark: 0x38383A) }
    static var orvyaDivider: UIColor { orvyaDynamic(light: 0xF3F3F3, dark: 0x1C1C1E) }
    static var orvyaInk: UIColor { orvyaDynamic(light: 0x212121, dark: 0xF3F3F3) }
    static var orvyaIcon: UIColor { orvyaDynamic(light: 0x565656, dark: 0xB4B4B4) }
    static var orvyaGold: UIColor { orvyaDynamic(light: 0xF5B000, dark: 0xFFC21A) }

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

/// Raios do layout no padrão do Astrea: campos e botões em retângulos de cantos suaves, cartões mais arredondados.
enum OrvyaRadius {
    /// Campos preenchidos, botões e selos de data.
    static let control: CGFloat = 10
    /// Cartões de filtro, cartões da agenda e painéis.
    static let card: CGFloat = 16
    /// Cantos de cima das folhas de ações.
    static let sheet: CGFloat = 28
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

extension View {
    /// Fundo das listas e formulários: tira o fundo agrupado do sistema e põe o branco do Orvya (preto no escuro).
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

    /// Campo preenchido do Astrea: fundo cinza névoa, sem borda, cantos de 10 pt e 52 pt de altura mínima.
    func orvyaFieldBackground(error: Bool = false) -> some View {
        padding(.horizontal, 16)
            .frame(minHeight: 52)
            .background(Color.orvyaSoft, in: RoundedRectangle(cornerRadius: OrvyaRadius.control, style: .continuous))
            .overlay {
                if error {
                    RoundedRectangle(cornerRadius: OrvyaRadius.control, style: .continuous).strokeBorder(Color.statusDanger, lineWidth: 1)
                }
            }
    }
}

/// Aparência das barras do UIKit: opacas e brancas, sem a linha inferior, com a Commissioner nos títulos (centralizados
/// e em negrito, como os do Astrea), nos botões de texto, nas abas e nos controles segmentados. No iOS 26, os botões
/// da barra e a barra de abas ganham o vidro do sistema (os círculos e a cápsula flutuante do Astrea).
@MainActor
enum OrvyaChrome {
    static func configure() {
        let ink = UIColor.orvyaInk
        let nav = UINavigationBarAppearance()
        nav.configureWithOpaqueBackground()
        nav.backgroundColor = .orvyaCanvas
        nav.shadowColor = .clear
        nav.titleTextAttributes = [.foregroundColor: ink, .font: OrvyaFont.uiFont(.headline, size: 18, weight: .bold)]
        nav.largeTitleTextAttributes = [.foregroundColor: ink, .font: OrvyaFont.uiFont(.largeTitle, size: 32, weight: .bold)]
        let plain = [NSAttributedString.Key.font: OrvyaFont.uiFont(.body, size: 17, weight: .regular)]
        let strong = [NSAttributedString.Key.font: OrvyaFont.uiFont(.body, size: 17, weight: .semibold)]
        nav.buttonAppearance.normal.titleTextAttributes = plain
        nav.backButtonAppearance.normal.titleTextAttributes = plain
        nav.doneButtonAppearance.normal.titleTextAttributes = strong
        let navigationBar = UINavigationBar.appearance()
        navigationBar.standardAppearance = nav
        navigationBar.scrollEdgeAppearance = nav
        navigationBar.compactAppearance = nav
        navigationBar.compactScrollEdgeAppearance = nav

        let tools = UIToolbarAppearance()
        tools.configureWithOpaqueBackground()
        tools.backgroundColor = .orvyaCanvas
        tools.shadowColor = .clear
        tools.buttonAppearance.normal.titleTextAttributes = plain
        tools.doneButtonAppearance.normal.titleTextAttributes = strong
        let toolbar = UIToolbar.appearance()
        toolbar.standardAppearance = tools
        toolbar.scrollEdgeAppearance = tools
        toolbar.compactAppearance = tools
        toolbar.compactScrollEdgeAppearance = tools

        let tabTitle = [NSAttributedString.Key.font: OrvyaFont.uiFont(.caption2, size: 10, weight: .medium)]
        UITabBarItem.appearance().setTitleTextAttributes(tabTitle, for: .normal)
        if #unavailable(iOS 26.0) {
            // Antes do vidro do iOS 26: barra de abas opaca e branca, com a linha fina do web por cima.
            let tabs = UITabBarAppearance()
            tabs.configureWithOpaqueBackground()
            tabs.backgroundColor = .orvyaCanvas
            tabs.shadowColor = .orvyaLine
            for layout in [tabs.stackedLayoutAppearance, tabs.inlineLayoutAppearance, tabs.compactInlineLayoutAppearance] {
                layout.normal.titleTextAttributes = tabTitle
                layout.selected.titleTextAttributes = tabTitle
            }
            UITabBar.appearance().standardAppearance = tabs
            UITabBar.appearance().scrollEdgeAppearance = tabs
        }

        let segmented = UISegmentedControl.appearance()
        segmented.setTitleTextAttributes([.font: OrvyaFont.uiFont(.footnote, size: 13, weight: .medium)], for: .normal)
        segmented.setTitleTextAttributes([.font: OrvyaFont.uiFont(.footnote, size: 13, weight: .semibold)], for: .selected)
    }
}

/// Botão principal do Astrea: retângulo de cantos suaves em largura total, Azul Profundo e texto branco em seminegrito
/// nos dois temas (5,0:1).
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.orvya(.body, weight: .semibold))
            // Desabilitado: cinza com texto escuro (cerca de 6:1), em vez do azul translúcido com texto branco.
            .foregroundStyle(isEnabled ? Color.white : Self.disabledText)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(isEnabled ? Color.buttonPrimary.opacity(configuration.isPressed ? 0.8 : 1) : Color(.systemGray5),
                        in: RoundedRectangle(cornerRadius: OrvyaRadius.control, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: OrvyaRadius.control, style: .continuous))
    }

    private static let disabledText = Color(UIColor { $0.userInterfaceStyle == .dark ? .lightGray : .darkGray })
}

/// Botão secundário: o mesmo formato, preenchido no cinza névoa, com texto azul.
struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.orvya(.body, weight: .medium))
            .foregroundStyle(Color.brandPrimary)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(Color.orvyaSoft.opacity(configuration.isPressed ? 0.6 : 1),
                        in: RoundedRectangle(cornerRadius: OrvyaRadius.control, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: OrvyaRadius.control, style: .continuous))
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var orvyaPrimary: PrimaryButtonStyle { PrimaryButtonStyle() }
}

extension ButtonStyle where Self == SecondaryButtonStyle {
    static var orvyaSecondary: SecondaryButtonStyle { SecondaryButtonStyle() }
}
