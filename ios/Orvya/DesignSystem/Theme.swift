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
    /// Texto principal: o cinza escuro `ink` do web (#393939), um pouco mais claro que o preto, no lugar do preto do
    /// sistema nos textos e títulos.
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
    static var orvyaInk: UIColor { orvyaDynamic(light: 0x393939, dark: 0xF3F3F3) }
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

/// Margem lateral única do app: o conteúdo de toda tela, folha e lista começa a 16 pt das bordas, como as linhas das
/// listas simples (Processos) e os botões do cabeçalho. Vale para páginas, folhas, telas cheias e listas agrupadas.
enum OrvyaLayout {
    static let margin: CGFloat = 16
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
    func orvyaCanvas() -> some View {
        scrollContentBackground(.hidden)
            .contentMargins(.horizontal, 0, for: .scrollContent)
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

    /// Botões do cabeçalho (barra de navegação) no azul da marca. No iOS 26 a barra de vidro desenha os itens em preto,
    /// sem o tom do app; o tom aplicado dentro de cada item (`ToolbarItem { ... }`) volta a valer. Nas versões
    /// anteriores, é o mesmo azul do app.
    func orvyaHeaderTint() -> some View {
        tint(Color.brandPrimary)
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
        let navigationBar = UINavigationBar.appearance()
        // Voltar e demais botões do cabeçalho no azul da marca (no iOS 26 o padrão da barra de vidro é o preto).
        navigationBar.tintColor = UIColor(named: "BrandPrimary") ?? .systemBlue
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
            // Antes do vidro do iOS 26: barra de abas opaca e branca, com a divisória de 3 pt do app por cima (imagem
            // modelo de 3 pt tingida pela cor da divisória, que acompanha o tema).
            let tabs = UITabBarAppearance()
            tabs.configureWithOpaqueBackground()
            tabs.backgroundColor = .orvyaCanvas
            tabs.shadowImage = UIGraphicsImageRenderer(size: CGSize(width: 1, height: OrvyaDivider.thickness)).image { context in
                UIColor.black.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 1, height: OrvyaDivider.thickness))
            }.withRenderingMode(.alwaysTemplate)
            tabs.shadowColor = .orvyaDivider
            UITabBar.appearance().standardAppearance = tabs
            UITabBar.appearance().scrollEdgeAppearance = tabs
        }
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
/// embaixo, no iOS 26, vira o botão de vidro do sistema, no tamanho grande: o principal e o destrutivo em vidro tingido
/// (`.glassProminent`, azul ou vermelho, texto branco) e o secundário em vidro claro com o texto azul (`.glass`), com a
/// transparência, o brilho e a resposta ao toque do Liquid Glass (pedido do dono do produto em 30/11/2026). Fora delas, ou
/// antes do iOS 26, a pílula preenchida.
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
    @ViewBuilder private func glassButton(_ configuration: Configuration) -> some View {
        let button = Button(role: configuration.role) { configuration.trigger() } label: {
            configuration.label
                .font(.orvya(.body, weight: kind == .secondary ? .medium : .semibold))
                .frame(maxWidth: .infinity, minHeight: 30)
        }
        .controlSize(.large)
        .buttonBorderShape(.capsule)
        switch kind {
        case .primary: button.buttonStyle(.glassProminent).tint(Color.buttonPrimary)
        case .danger: button.buttonStyle(.glassProminent).tint(Color.statusDanger)
        case .secondary: button.buttonStyle(.glass).tint(Color.brandPrimary)
        }
    }
}

/// Pílula preenchida: principal em Azul Profundo e destrutivo em vermelho, com texto branco em seminegrito (5,0:1);
/// secundário no cinza névoa com texto azul. Desabilitado: cinza com texto escuro (cerca de 6:1).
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
        if kind == .secondary { return Color.brandPrimary }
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
