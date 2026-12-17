import SwiftUI
import UIKit

/// Pesos da Inter empacotada no app (Resources/Fonts, instâncias estáticas da Inter 4.1 variável do web).
enum OWeight: Sendable {
    case regular, medium, semibold, bold

    var postScriptName: String {
        switch self {
        case .regular: "Inter-Regular"
        case .medium: "Inter-Medium"
        case .semibold: "Inter-SemiBold"
        case .bold: "Inter-Bold"
        }
    }
}

extension Font {
    /// Inter no tamanho dado, acompanhando o tamanho de texto do sistema (Dynamic Type) pelo estilo de referência.
    static func inter(_ size: CGFloat, _ weight: OWeight = .regular, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom(weight.postScriptName, size: size, relativeTo: style)
    }

    // Escala do web (tokens `text`/`heading`): texto de 14 px, rótulos do menu de 15 px, títulos de página de 24 px no
    // peso 500 e de seção de 16–20 px; um degrau a mais onde o iOS pede leitura confortável.
    /// Título grande das páginas (PageTitle: 24 px, peso 500).
    static let oLargeTitle = inter(24, .medium, relativeTo: .title)
    /// Título de folha, detalhe e cartão de destaque (heading-xs 20 px).
    static let oTitle = inter(20, .semibold, relativeTo: .title2)
    /// Título de seção.
    static let oTitle3 = inter(16, .semibold, relativeTo: .title3)
    /// Título de linha de lista e rótulos fortes.
    static let oHeadline = inter(15, .medium, relativeTo: .headline)
    /// Texto corrido.
    static let oBody = inter(15, .regular, relativeTo: .body)
    static let oBodyMedium = inter(15, .medium, relativeTo: .body)
    /// Texto padrão do web (text-sm 14 px): campos, menus e linhas.
    static let oCallout = inter(14, .regular, relativeTo: .callout)
    static let oCalloutMedium = inter(14, .medium, relativeTo: .callout)
    /// Metadados de linhas (14 px no cinza).
    static let oSubheadline = inter(14, .regular, relativeTo: .subheadline)
    static let oSubheadlineMedium = inter(14, .medium, relativeTo: .subheadline)
    static let oFootnote = inter(13, .regular, relativeTo: .footnote)
    static let oFootnoteMedium = inter(13, .medium, relativeTo: .footnote)
    static let oCaption = inter(12, .regular, relativeTo: .caption)
    static let oCaptionMedium = inter(12, .medium, relativeTo: .caption)
    /// Selos e contadores (11 px).
    static let oMicro = inter(11, .regular, relativeTo: .caption2)
    /// Botões: 12 px no peso 600, em caixa alta, com 0,7 px entre as letras.
    static let oButton = inter(12, .semibold, relativeTo: .footnote)
    /// Rótulos de seção em caixa alta.
    static let oOverline = inter(12, .medium, relativeTo: .caption)
}

extension UIFont {
    static func inter(_ size: CGFloat, _ weight: OWeight = .regular, style: UIFont.TextStyle = .body) -> UIFont {
        let base = UIFont(name: weight.postScriptName, size: size) ?? .systemFont(ofSize: size)
        return UIFontMetrics(forTextStyle: style).scaledFont(for: base)
    }
}

extension View {
    /// Texto de botão do web: caixa alta com 0,6 pt entre as letras.
    func oButtonText() -> some View {
        font(.oButton).textCase(.uppercase).tracking(0.7)
    }

    /// Rótulo de seção em caixa alta, no cinza.
    func oOverlineText() -> some View {
        font(.oOverline).textCase(.uppercase).tracking(0.5).foregroundStyle(Color.oTextMuted)
    }
}

/// Aparência das barras do UIKit (navegação), com a Inter e as cores do web, sem a linha do sistema.
@MainActor
enum OChrome {
    static func configure() {
        // Barra no mesmo cinza da tela, sem linha: os botões redondos do topo (vidro no iOS 26) ficam soltos sobre ela.
        UINavigationBar.appearance().standardAppearance = navigationAppearance(shadow: .clear)
        UINavigationBar.appearance().compactAppearance = navigationAppearance(shadow: .clear)
        UINavigationBar.appearance().scrollEdgeAppearance = navigationAppearance(shadow: .clear)
        UINavigationBar.appearance().tintColor = .oPrimary

        UISegmentedControl.appearance().setTitleTextAttributes([.font: UIFont.inter(13, .medium, style: .footnote)], for: .normal)
        UISegmentedControl.appearance().setTitleTextAttributes([.font: UIFont.inter(13, .semibold, style: .footnote)], for: .selected)
        UITextField.appearance().tintColor = .oPrimary
        UITextView.appearance().tintColor = .oPrimary
    }

    private static func navigationAppearance(shadow: UIColor) -> UINavigationBarAppearance {
        let nav = UINavigationBarAppearance()
        nav.configureWithOpaqueBackground()
        nav.backgroundColor = .dynamic(0xF5F5F5, 0x141414)
        nav.shadowColor = shadow
        nav.titleTextAttributes = [.font: UIFont.inter(16, .semibold, style: .headline), .foregroundColor: UIColor.oText]
        nav.largeTitleTextAttributes = [.font: UIFont.inter(24, .medium, style: .largeTitle), .foregroundColor: UIColor.oText]
        let button = UIBarButtonItemAppearance()
        button.normal.titleTextAttributes = [.font: UIFont.inter(15, .medium, style: .body)]
        nav.buttonAppearance = button
        nav.doneButtonAppearance = button
        nav.backButtonAppearance = button
        return nav
    }
}
