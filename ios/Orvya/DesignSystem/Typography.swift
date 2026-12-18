import SwiftUI
import UIKit

/// Tipografia do Orvya no iPhone: a SF Pro, a fonte padrão do iOS, nos estilos de texto do sistema (com Dynamic Type).
/// `Font.orvya(...)` é o ponto único da tipografia do app: as telas pedem o estilo e o peso por ele, e uma troca de
/// fonte no futuro fica só neste arquivo.
enum OrvyaFont {
    /// A mesma fonte para o UIKit (título das barras), escalada pelo Dynamic Type do estilo.
    @MainActor
    static func uiFont(_ style: UIFont.TextStyle, size: CGFloat, weight: UIFont.Weight) -> UIFont {
        UIFontMetrics(forTextStyle: style).scaledFont(for: UIFont.systemFont(ofSize: size, weight: weight))
    }
}

extension Font {
    /// Estilo de texto do iOS, no peso padrão do estilo.
    static func orvya(_ style: Font.TextStyle) -> Font {
        .system(style, design: .default)
    }

    /// Estilo de texto do iOS, no peso informado.
    static func orvya(_ style: Font.TextStyle, weight: Font.Weight) -> Font {
        .system(style, weight: weight)
    }

    /// Estilo de texto com serifa (a serifa do sistema), no peso médio: os títulos das respostas do Assistente, como a
    /// Source Serif 4 do web.
    static func orvyaSerif(_ style: Font.TextStyle, weight: Font.Weight = .medium) -> Font {
        .system(style, design: .serif, weight: weight)
    }

    /// Tamanho de desenho fixo (as iniciais do avatar, proporcionais ao círculo).
    static func orvya(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }
}
