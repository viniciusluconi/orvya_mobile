import SwiftUI

extension Image {
    /// Ícone do catálogo do web (Lucide e marcas) como modelo, na cor do texto.
    init(_ icon: OIcon) {
        self.init("Icons/\(icon.rawValue)")
    }
}

/// Ícone do app no traço do web, com o tamanho acompanhando o Dynamic Type. Decorativo por padrão (o rótulo vem do
/// texto ao lado ou do botão).
struct IconView: View {
    let icon: OIcon
    var size: CGFloat = 18
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1

    init(_ icon: OIcon, size: CGFloat = 18) {
        self.icon = icon
        self.size = size
    }

    var body: some View {
        Image(icon)
            .renderingMode(.template)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(width: size * min(scale, 1.6), height: size * min(scale, 1.6))
            .accessibilityHidden(true)
    }
}

/// Rótulo com ícone do catálogo (para `Menu`, `Button` e linhas): `Label("Editar", icon: .edit)`.
extension Label where Title == Text, Icon == IconView {
    init(_ title: String, icon: OIcon) {
        self.init { Text(title) } icon: { IconView(icon) }
    }
}

/// Ícone dentro de um quadrado suave (cabeçalhos de cartões e linhas de módulo).
struct IconTile: View {
    let icon: OIcon
    var tone: OTone = .primary
    var size: CGFloat = 36

    var body: some View {
        IconView(icon, size: size * 0.5)
            .foregroundStyle(tone.text)
            .frame(width: size, height: size)
            .background(tone.soft, in: RoundedRectangle(cornerRadius: ORadius.control, style: .continuous))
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
