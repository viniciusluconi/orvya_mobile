import SwiftUI

extension Image {
    /// Ícone do catálogo do web (Lucide e marcas) como modelo, na cor do texto.
    init(_ icon: OIcon) {
        self.init("Icons/\(icon.rawValue)")
    }
}

/// Ícone do app no traço do web (Lucide, traço 1,6), com o tamanho acompanhando o Dynamic Type. Segue a escala do web
/// (`ICON_SIZES`: 12, 16 e 20 px) e a regra da caixa: a partir de 20 pt o desenho fica 4 pt menor que a caixa, como o
/// `.app-icon` do web. Decorativo por padrão (o rótulo vem do texto ao lado ou do botão).
struct IconView: View {
    let icon: OIcon
    var size: CGFloat = 16
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1

    init(_ icon: OIcon, size: CGFloat = 16) {
        self.icon = icon
        self.size = size
    }

    var body: some View {
        let factor = min(scale, 1.6)
        let box = size * factor
        let drawn = (size >= 20 ? size - 4 : size) * factor
        Image(icon)
            .renderingMode(.template)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(width: drawn, height: drawn)
            .frame(width: box, height: box)
            .accessibilityHidden(true)
    }
}

/// Rótulo com ícone do catálogo (para `Menu`, `Button` e linhas): `Label("Editar", icon: .edit)`.
extension Label where Title == Text, Icon == IconView {
    init(_ title: String, icon: OIcon) {
        self.init { Text(title) } icon: { IconView(icon) }
    }
}

/// Ícone de entidade do web (`EntityIcon`): sem fundo, no cinza (ou na cor do tom), com o desenho a ~55% da caixa.
struct IconTile: View {
    let icon: OIcon
    var tone: OTone = .neutral
    var size: CGFloat = 28

    var body: some View {
        IconView(icon, size: size >= 36 ? 20 : 16)
            .foregroundStyle(tone == .primary ? Color.oTextMuted : tone.text)
            .frame(width: size, height: size)
    }
}

/// Logotipo do Orvya (asset `Logo`, com versão do tema escuro) e o símbolo (`Symbol`).
struct OrvyaLogo: View {
    var height: CGFloat = 24
    var body: some View {
        Image("Logo").resizable().scaledToFit().frame(height: height).accessibilityLabel("Orvya")
    }
}

struct OrvyaSymbol: View {
    var size: CGFloat = 32
    var body: some View {
        Image("Symbol").resizable().scaledToFit().frame(width: size, height: size).accessibilityHidden(true)
    }
}
