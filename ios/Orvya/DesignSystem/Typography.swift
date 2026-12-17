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

    /// Título grande das páginas (heading-sm do web).
    static let oLargeTitle = inter(28, .bold, relativeTo: .largeTitle)
    /// Título de página e de folha.
    static let oTitle = inter(22, .bold, relativeTo: .title2)
    /// Título de seção ou cartão.
    static let oTitle3 = inter(18, .semibold, relativeTo: .title3)
    /// Título de linha de lista, rótulos fortes.
    static let oHeadline = inter(16, .semibold, relativeTo: .headline)
    /// Texto corrido.
    static let oBody = inter(16, .regular, relativeTo: .body)
    static let oBodyMedium = inter(16, .medium, relativeTo: .body)
    /// Texto secundário e campos (text-md do web).
    static let oCallout = inter(15, .regular, relativeTo: .callout)
    static let oCalloutMedium = inter(15, .medium, relativeTo: .callout)
    /// Metadados de linhas.
    static let oSubheadline = inter(14, .regular, relativeTo: .subheadline)
    static let oSubheadlineMedium = inter(14, .medium, relativeTo: .subheadline)
    static let oFootnote = inter(13, .regular, relativeTo: .footnote)
    static let oFootnoteMedium = inter(13, .medium, relativeTo: .footnote)
    static let oCaption = inter(12, .regular, relativeTo: .caption)
    static let oCaptionMedium = inter(12, .medium, relativeTo: .caption)
    /// Selos (11 px em caixa alta).
    static let oMicro = inter(11, .medium, relativeTo: .caption2)
    /// Botões: 12–13 px no peso 600, em caixa alta (com `tracking` de 0,6).
    static let oButton = inter(13, .semibold, relativeTo: .subheadline)
    /// Rótulos de seção em caixa alta (cabeçalhos de grupo do menu e das listas).
    static let oOverline = inter(12, .semibold, relativeTo: .caption)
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
        font(.oButton).textCase(.uppercase).tracking(0.6)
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
        UINavigationBar.appearance().standardAppearance = navigationAppearance(shadow: .oBorderSubtle)
        UINavigationBar.appearance().compactAppearance = navigationAppearance(shadow: .oBorderSubtle)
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
        nav.backgroundColor = .oBackground
        nav.shadowColor = shadow
        nav.titleTextAttributes = [.font: UIFont.inter(17, .semibold, style: .headline), .foregroundColor: UIColor.oText]
        nav.largeTitleTextAttributes = [.font: UIFont.inter(30, .bold, style: .largeTitle), .foregroundColor: UIColor.oText]
        let button = UIBarButtonItemAppearance()
        button.normal.titleTextAttributes = [.font: UIFont.inter(16, .medium, style: .body)]
        nav.buttonAppearance = button
        nav.doneButtonAppearance = button
        nav.backButtonAppearance = button
        return nav
    }
}
