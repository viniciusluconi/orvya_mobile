import SwiftUI
import UIKit

/// Tipografia do Orvya no iPhone: a Commissioner 1.012.5, a mesma fonte do app web (a variante do Orvya, com algarismos
/// mais estreitos), nas faces estáticas Regular, Medium, SemiBold e Bold de `Resources/Fonts` (geradas da fonte variável
/// do web por `ios/scripts/commissioner-instances.py`). Os tamanhos são os dos estilos de texto do iOS e acompanham o
/// Dynamic Type (`relativeTo:`). Cada peso usa o nome PostScript da face, sem depender da busca por família.
enum OrvyaFont {
    static let regular = "Commissioner-Regular"
    static let medium = "Commissioner-Medium"
    static let semibold = "Commissioner-SemiBold"
    static let bold = "Commissioner-Bold"

    /// Face de cada peso: abaixo do regular fica a Regular; acima do negrito, a Bold.
    static func name(_ weight: Font.Weight) -> String {
        switch weight {
        case .medium: medium
        case .semibold: semibold
        case .bold, .heavy, .black: bold
        default: regular
        }
    }

    /// Tamanho de cada estilo no Dynamic Type padrão (os mesmos do iOS).
    static func size(_ style: Font.TextStyle) -> CGFloat {
        switch style {
        case .largeTitle: 34
        case .title: 28
        case .title2: 22
        case .title3: 20
        case .headline, .body: 17
        case .callout: 16
        case .subheadline: 15
        case .footnote: 13
        case .caption: 12
        case .caption2: 11
        default: 17
        }
    }

    /// Peso padrão do estilo: só o `headline` do iOS é seminegrito.
    static func weight(_ style: Font.TextStyle) -> Font.Weight {
        style == .headline ? .semibold : .regular
    }

    /// A mesma fonte para o UIKit (títulos das barras, abas e controles segmentados), escalada pelo Dynamic Type.
    @MainActor
    static func uiFont(_ style: UIFont.TextStyle, size: CGFloat, weight: Font.Weight) -> UIFont {
        let base = UIFont(name: name(weight), size: size) ?? UIFont.systemFont(ofSize: size, weight: uiWeight(weight))
        return UIFontMetrics(forTextStyle: style).scaledFont(for: base)
    }

    private static func uiWeight(_ weight: Font.Weight) -> UIFont.Weight {
        switch weight {
        case .medium: .medium
        case .semibold: .semibold
        case .bold, .heavy, .black: .bold
        default: .regular
        }
    }
}

extension Font {
    /// Estilo de texto do iOS na fonte do Orvya, no peso padrão do estilo.
    static func orvya(_ style: Font.TextStyle) -> Font {
        orvya(style, weight: OrvyaFont.weight(style))
    }

    /// Estilo de texto do iOS na fonte do Orvya, no peso informado.
    static func orvya(_ style: Font.TextStyle, weight: Font.Weight) -> Font {
        .custom(OrvyaFont.name(weight), size: OrvyaFont.size(style), relativeTo: style)
    }

    /// Tamanho de desenho (iniciais do avatar, números grandes), escalado junto com o estilo informado.
    static func orvya(size: CGFloat, weight: Font.Weight = .regular, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom(OrvyaFont.name(weight), size: size, relativeTo: style)
    }
}

extension Section where Parent == Text, Content: View, Footer == EmptyView {
    /// Título de seção na fonte do Orvya. O estilo das listas troca a fonte do ambiente pela do sistema no cabeçalho;
    /// este inicializador (preferido pelo compilador ao do SwiftUI para textos) fixa a Commissioner no título.
    @MainActor
    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.init(content: content, header: { Text(title).font(.orvya(.footnote, weight: .medium)) })
    }
}

extension View {
    /// Cabeçalho de seção escrito à mão (`header: { ... }`) na fonte do Orvya.
    func orvyaSectionHeader() -> some View {
        font(.orvya(.footnote, weight: .medium))
    }

    /// Rodapé de seção (`footer: { ... }`) na fonte do Orvya.
    func orvyaSectionFooter() -> some View {
        font(.orvya(.footnote))
    }
}
