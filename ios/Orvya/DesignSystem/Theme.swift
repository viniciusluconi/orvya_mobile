import SwiftUI
import UIKit

/// Paleta do Orvya: o azul primário #2781F6 nos botões, nos links e na marca, no tema claro e no escuro (pedido do dono do
/// produto em 05/12/2026, no lugar do Azul Profundo #006ED5), e os neutros do web nas superfícies.
extension Color {
    static let brandPrimary = Color("BrandPrimary")
    static let buttonPrimary = Color("ButtonPrimary")
    static let brandNavy = Color("BrandNavy")
    static let statusSuccess = Color("StatusSuccess")
    static let statusWarning = Color("StatusWarning")
    static let statusDanger = Color("StatusDanger")
    static let aiViolet = Color("AIViolet")
    static let graphite = Color("Graphite")
    /// Links em texto sobre o fundo da tela: o azul primário um pouco mais escuro (mais claro no tema escuro), com o
    /// contraste mínimo de 4,5:1 que o #2781F6 não alcança em texto pequeno.
    static let brandLink = Color(uiColor: .orvyaBrandLink)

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
    /// Texto principal: o cinza escuro `ink` do web (#393939), um pouco mais claro que o preto, no lugar do preto do
    /// sistema nos textos e títulos.
    static let orvyaInk = Color(uiColor: .orvyaInk)
    /// Ícones das linhas do menu e dos detalhes (o cinza 700 do web).
    static let orvyaIcon = Color(uiColor: .orvyaIcon)
    /// Estrela de importante (o `priority-gold` do web).
    static let orvyaGold = Color(uiColor: .orvyaGold)
    /// Azul do Assistente (o azul primário do app, como no web desde 17/12/2026) nos textos, links e ícones.
    static let captainAccent = Color(uiColor: .captainAccent)
    /// Azul do Assistente no fundo das ações (botões principais dos cartões do chat).
    static let captainAction = Color(uiColor: .captainAction)
    /// Fundo azul suave dos blocos do Assistente (triagem da publicação, resumo do processo).
    static let captainBlock = Color(uiColor: .captainBlock)
    /// Borda dos blocos e cartões do Assistente (a `--captain-line` do web).
    static let captainBlockBorder = Color(uiColor: .captainBlockBorder)
    /// Azul claro das pílulas do Assistente.
    static let captainSoft = Color(uiColor: .captainSoft)
    /// Fundo dos cartões do chat do Assistente (itens, confirmações): o cinza bem fraco do web (`bg-muted/50`).
    static let captainCard = Color(uiColor: .captainCard)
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
    static var orvyaInk: UIColor { orvyaDynamic(light: 0x393939, dark: 0xF3F3F3) }
    static var orvyaIcon: UIColor { orvyaDynamic(light: 0x565656, dark: 0xB4B4B4) }
    static var orvyaGold: UIColor { orvyaDynamic(light: 0xF5B000, dark: 0xFFC21A) }
    static var orvyaBrandLink: UIColor { orvyaDynamic(light: 0x1E6FD9, dark: 0x5AA2FF) }

    // Assistente (tokens identity.captain-*, que no web apontam para o azul primário desde 17/12/2026), como o
    // `.captain-chat` e o `.captain-card` do web: o azul dos textos e ícones (captain-600; 300 no escuro), o das ações,
    // o fundo azul suave dos blocos (captain-50), a borda deles (captain-500 a 30% sobre a borda) e o cinza dos cartões.
    static var captainAccent: UIColor { orvyaDynamic(light: 0x2781F6, dark: 0x82B6FA) }
    static var captainAction: UIColor { orvyaDynamic(light: 0x2781F6, dark: 0x3D8EF7) }
    static var captainBlock: UIColor { orvyaDynamic(light: 0xEEF5FE, dark: 0x212E41) }
    static var captainBlockBorder: UIColor { orvyaDynamic(light: 0xB0C8E8, dark: 0x425877) }
    static var captainSoft: UIColor { orvyaDynamic(light: 0xDAEAFD, dark: 0x1F3350) }
    static var captainCard: UIColor { orvyaDynamic(light: 0xF8F8F8, dark: 0x151517) }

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

/// Margem lateral única do app: o conteúdo de toda tela, folha e lista começa a 16 pt das bordas, como as linhas das
/// listas simples (Processos) e os botões do cabeçalho. Vale para páginas, folhas, telas cheias e listas agrupadas.
enum OrvyaLayout {
    static let margin: CGFloat = 16
    /// Largura máxima da coluna de conteúdo em tela larga (iPad, iPhone Max deitado): listas e formulários não esticam
    /// de ponta a ponta; ficam numa coluna central, com o fundo do app dos lados.
    static let readableWidth: CGFloat = 720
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
    /// Também zera o recuo lateral das seções das listas agrupadas (`.insetGrouped` e `Form`), que somava uns 16 pt ao
    /// recuo da linha: o conteúdo fica na margem única (`OrvyaLayout.margin`), igual ao das listas simples. Linha com
    /// recuo próprio (`listRowInsets`) usa `OrvyaLayout.margin` nas laterais para ficar na mesma margem.
    /// Em tela larga (classe horizontal `regular`: iPad, iPhone Max deitado), a lista fica na coluna central de
    /// `OrvyaLayout.readableWidth` (`orvyaReadableColumn`).
    func orvyaCanvas() -> some View {
        scrollContentBackground(.hidden)
            .contentMargins(.horizontal, 0, for: .scrollContent)
            .orvyaReadableColumn()
            .background(Color.orvyaCanvas)
    }

    /// Coluna central em tela larga: com a classe horizontal `regular` (iPad, iPhone Max deitado), o conteúdo fica com
    /// no máximo `OrvyaLayout.readableWidth` de largura, centralizado, e o fundo do app preenche os lados. No iPhone em
    /// pé (classe `compact`) não muda nada. A estrutura é a mesma nas duas classes (só os valores mudam), para girar o
    /// aparelho não recriar a tela nem perder o estado.
    func orvyaReadableColumn() -> some View {
        modifier(ReadableColumn())
    }
}

private struct ReadableColumn: ViewModifier {
    @Environment(\.horizontalSizeClass) private var sizeClass

    func body(content: Content) -> some View {
        let wide = sizeClass == .regular
        content
            .frame(maxWidth: wide ? OrvyaLayout.readableWidth : nil)
            .frame(maxWidth: wide ? .infinity : nil)
    }
}

extension View {
    /// Painel flutuante opaco (indicadores de progresso, barras de desfazer, toasts) no lugar do material translúcido.
    func orvyaSurface<S: Shape>(_ shape: S) -> some View {
        background {
            shape
                .fill(Color.orvyaCard)
                .shadow(color: .black.opacity(0.10), radius: 12, x: 0, y: 4)
        }
        .overlay { shape.stroke(Color.orvyaLine, lineWidth: 0.5) }
    }

    /// Botões do cabeçalho (barra de navegação) no azul da marca. No iOS 26 a barra de vidro desenha os itens em preto,
    /// sem o tom do app; o tom aplicado dentro de cada item (`ToolbarItem { ... }`) volta a valer. Nas versões
    /// anteriores, é o mesmo azul do app.
    func orvyaHeaderTint() -> some View {
        tint(Color.brandPrimary)
    }

    /// Campo preenchido do Astrea: fundo cinza névoa, sem borda, cantos de 10 pt e 52 pt de altura mínima. Com `pill`
    /// (campos de uma linha das telas públicas, como os botões em pílula da entrada), os cantos têm metade da altura e o
    /// texto se afasta um pouco mais da curva.
    func orvyaFieldBackground(error: Bool = false, pill: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: pill ? 26 : OrvyaRadius.control, style: pill ? .circular : .continuous)
        return padding(.horizontal, pill ? 20 : 16)
            .frame(minHeight: 52)
            .background(Color.orvyaSoft, in: shape)
            .overlay {
                if error {
                    shape.strokeBorder(Color.statusDanger, lineWidth: 1)
                }
            }
    }
}

/// Aparência das barras do UIKit: opacas e brancas, sem a linha inferior, com o título centralizado em negrito (como os
/// do Astrea) na SF Pro e os botões do cabeçalho em azul; abas e controles segmentados ficam no padrão do iOS. No iOS 26,
/// os botões da barra e a barra de abas ganham o vidro do sistema (os círculos e a cápsula flutuante do Astrea).
@MainActor
enum OrvyaChrome {
    static func configure() {
        let ink = UIColor.orvyaInk
        let nav = UINavigationBarAppearance()
        nav.configureWithOpaqueBackground()
        nav.backgroundColor = .orvyaCanvas
        nav.shadowColor = .clear
        nav.titleTextAttributes = [.foregroundColor: ink, .font: OrvyaFont.uiFont(.headline, size: 18, weight: .bold)]
        nav.largeTitleTextAttributes = [.foregroundColor: ink]
        let brand = UIColor(named: "BrandPrimary") ?? .systemBlue
        if #available(iOS 26.0, *) {
            // A barra de vidro do iOS 26 desenha a seta do voltar do sistema em preto e ignora o `tintColor` da barra
            // (as páginas empilhadas ficavam com a seta preta). A seta vai como imagem já pintada no azul da marca.
            nav.setBackIndicatorImage(backIndicator(brand), transitionMaskImage: backIndicator(brand))
            nav.backButtonAppearance.normal.titleTextAttributes = [.foregroundColor: brand]
        }
        let navigationBar = UINavigationBar.appearance()
        // Voltar e demais botões do cabeçalho no azul da marca (no iOS 26 o padrão da barra de vidro é o preto).
        navigationBar.tintColor = brand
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

        if #unavailable(iOS 26.0) {
            // Antes do vidro do iOS 26: barra de abas opaca e branca, com a divisória de 1 pt do app por cima (imagem
            // modelo de 1 pt tingida pela cor da divisória, que acompanha o tema).
            let tabs = UITabBarAppearance()
            tabs.configureWithOpaqueBackground()
            tabs.backgroundColor = .orvyaCanvas
            tabs.shadowImage = UIGraphicsImageRenderer(size: CGSize(width: 1, height: OrvyaDivider.thickness)).image { context in
                UIColor.black.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 1, height: OrvyaDivider.thickness))
            }.withRenderingMode(.alwaysTemplate)
            tabs.shadowColor = .orvyaLine
            UITabBar.appearance().standardAppearance = tabs
            UITabBar.appearance().scrollEdgeAppearance = tabs
        }
    }

    /// Seta do voltar do sistema (`chevron.backward`, no tamanho e no peso da seta padrão) pintada na cor da marca, com
    /// as versões clara e escura registradas no mesmo `UIImageAsset` para acompanhar o tema.
    private static func backIndicator(_ color: UIColor) -> UIImage {
        let config = UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold, scale: .large)
        guard let base = UIImage(systemName: "chevron.backward", withConfiguration: config) else { return UIImage() }
        let asset = UIImageAsset()
        for style in [UIUserInterfaceStyle.light, .dark] {
            let traits = UITraitCollection(userInterfaceStyle: style)
            asset.register(base.withTintColor(color.resolvedColor(with: traits), renderingMode: .alwaysOriginal), with: traits)
        }
        return asset.image(with: UITraitCollection(userInterfaceStyle: .light))
    }
}

extension EnvironmentValues {
    /// Ligado pelas barras fixas embaixo (`BottomActionBar`): no iOS 26 os botões `.orvyaPrimary`, `.orvyaSecondary` e
    /// `.orvyaDanger` dentro delas viram os botões de vidro do sistema (Liquid Glass).
    @Entry var orvyaGlassButtons = false
}

/// Tipo do botão em pílula: principal (azul), secundário (cinza com texto azul) ou destrutivo (vermelho).
enum OrvyaPillKind { case primary, secondary, danger }

/// Botão em pílula em largura total (como o "Novo" do sistema, decisão do dono do produto em 30/11/2026). Nas barras fixas
/// embaixo, no iOS 26, vira a pílula de vidro do Liquid Glass na altura dos botões do cabeçalho (44 pt) e na largura do
/// próprio texto (pedido do dono do produto em 30/11/2026): o principal e o destrutivo em vidro tingido (azul ou vermelho,
/// texto branco) e o secundário em vidro claro com o texto azul, com a transparência, o brilho e a resposta ao toque do
/// sistema. Fora delas, ou antes do iOS 26, a pílula preenchida.
struct OrvyaPillButtonStyle: PrimitiveButtonStyle {
    let kind: OrvyaPillKind
    @Environment(\.orvyaGlassButtons) private var glass

    @ViewBuilder func makeBody(configuration: Configuration) -> some View {
        if #available(iOS 26.0, *) {
            if glass {
                glassButton(configuration)
            } else {
                filledButton(configuration)
            }
        } else {
            filledButton(configuration)
        }
    }

    private func filledButton(_ configuration: Configuration) -> some View {
        Button(role: configuration.role) { configuration.trigger() } label: { configuration.label }
            .buttonStyle(FilledPillStyle(kind: kind))
    }

    @available(iOS 26.0, *)
    private func glassButton(_ configuration: Configuration) -> some View {
        Button(role: configuration.role) { configuration.trigger() } label: { configuration.label }
            .buttonStyle(GlassPillStyle(kind: kind))
    }
}

/// Pílula de vidro das barras fixas embaixo no iOS 26: 44 pt de altura, como os botões do cabeçalho, e a largura do texto
/// com 20 pt de folga de cada lado. O principal e o destrutivo em vidro tingido com texto branco; o secundário em vidro
/// claro com texto azul. Desabilitado: vidro claro com o texto apagado.
@available(iOS 26.0, *)
private struct GlassPillStyle: ButtonStyle {
    let kind: OrvyaPillKind
    @Environment(\.isEnabled) private var isEnabled

    /// Altura dos botões do cabeçalho (barra de navegação).
    static let height: CGFloat = 44

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.orvya(.body, weight: kind == .secondary ? .medium : .semibold))
            .foregroundStyle(foreground)
            .tint(foreground)
            .padding(.horizontal, 20)
            .frame(minWidth: Self.height, minHeight: Self.height)
            .contentShape(Capsule())
            .glassEffect(glass, in: Capsule())
    }

    private var foreground: Color {
        guard isEnabled else { return Color.secondary }
        return kind == .secondary ? Color.brandPrimary : Color.white
    }

    private var glass: Glass {
        guard isEnabled else { return .regular }
        switch kind {
        case .primary: return .regular.tint(Color.buttonPrimary).interactive()
        case .danger: return .regular.tint(Color.statusDanger).interactive()
        case .secondary: return .regular.interactive()
        }
    }
}

/// Pílula preenchida: principal no azul primário e destrutivo em vermelho, com texto branco em seminegrito;
/// secundário no cinza névoa com texto azul. Desabilitado: cinza com texto escuro (cerca de 6:1); o secundário, texto grafite.
private struct FilledPillStyle: ButtonStyle {
    let kind: OrvyaPillKind
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.orvya(.body, weight: kind == .secondary ? .medium : .semibold))
            .foregroundStyle(foreground)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(background.opacity(configuration.isPressed ? (kind == .secondary ? 0.6 : 0.8) : 1), in: Capsule())
            .contentShape(Capsule())
    }

    private var foreground: Color {
        if kind == .secondary { return isEnabled ? Color.brandPrimary : Color.graphite }
        return isEnabled ? Color.white : Self.disabledText
    }

    private var background: Color {
        switch kind {
        case .secondary: Color.orvyaSoft
        case .primary: isEnabled ? Color.buttonPrimary : Color(.systemGray5)
        case .danger: isEnabled ? Color.statusDanger : Color(.systemGray5)
        }
    }

    private static let disabledText = Color(UIColor { $0.userInterfaceStyle == .dark ? .lightGray : .darkGray })
}

extension PrimitiveButtonStyle where Self == OrvyaPillButtonStyle {
    /// Botão principal (azul).
    static var orvyaPrimary: OrvyaPillButtonStyle { OrvyaPillButtonStyle(kind: .primary) }
    /// Botão secundário (cinza com texto azul; vidro claro nas barras de baixo do iOS 26).
    static var orvyaSecondary: OrvyaPillButtonStyle { OrvyaPillButtonStyle(kind: .secondary) }
    /// Botão de ação destrutiva (anular, cancelar a atividade, excluir), em vermelho.
    static var orvyaDanger: OrvyaPillButtonStyle { OrvyaPillButtonStyle(kind: .danger) }
}
