import SwiftUI

/// Boas-vindas do Orvya, a primeira tela sem sessão (aprovada pelo dono do produto em 30/11/2026, a do Android): o
/// fundo azul do destaque de orvya.net, o logotipo e o título no alto, a Agenda de exemplo no meio e, embaixo, o
/// "Primeiros passos" (folha de cadastro com Google, Apple e e-mail, pedido do dono em 03/12/2026, como o do ODSign;
/// some com o cadastro fechado) e o "Já tenho uma conta", que abre a folha Entrar. A fonte é a do app (SF Pro), que o
/// dono escolheu para o iPhone.
struct WelcomeView: View {
    var notice: String?
    var onStart: (() -> Void)?
    let onSignIn: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        // Uma montagem só, que rola quando não cabe: o título e os botões são sempre os mesmos elementos (a troca de
        // montagem recriava os dois ao mudar o tamanho do texto). Com o texto nos tamanhos de acessibilidade (ou o iPhone
        // deitado), só a ilustração sai.
        GeometryReader { geo in
            ScrollView {
                content(illustration: !typeSize.isAccessibilitySize && verticalSizeClass != .compact)
                    // A altura da tela como ideal: a ilustração ocupa o que sobra e, com o texto grande, o conteúdo cresce e rola.
                    .frame(minHeight: geo.size.height, idealHeight: geo.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
            .welcomeHidesScrollEdgeEffect()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { WelcomeBackground().ignoresSafeArea() }
        // Barra de navegação transparente e no tema escuro: a hora e a bateria ficam brancas sobre o azul.
        .toolbarBackground(Color.clear, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func content(illustration: Bool) -> some View {
        VStack(spacing: 0) {
            Image("Logo")
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(height: 36)
                .foregroundStyle(.white)
                .accessibilityLabel("Orvya")
                .padding(.top, 4)
            // No estilo Large Title, que acompanha todo o tamanho do texto do sistema.
            Text(Self.title)
                .font(.orvya(.largeTitle, weight: .bold))
                .tracking(-1)
                // Sombra curta no azul-escuro do fundo: o azul claro de "na palma da mão." sobre o brilho do degradê
                // ficava abaixo do contraste mínimo na auditoria de acessibilidade (LaunchTests).
                .shadow(color: Color(rgb: 0x001E46).opacity(0.55), radius: 3, x: 0, y: 1)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 32)
                .accessibilityAddTraits(.isHeader)
            if illustration {
                AgendaIllustration()
                    .frame(maxWidth: .infinity, minHeight: 160, maxHeight: .infinity)
                    .padding(.vertical, 12)
            } else {
                Spacer(minLength: 32)
            }
            if let notice {
                noticeBanner(notice)
            }
            if let onStart {
                Button(action: onStart) {
                    buttonLabel("Primeiros passos")
                }
                .buttonStyle(WelcomeButtonStyle())
                .accessibilityIdentifier("welcome.start")
                .padding(.bottom, 12)
            }
            Button(action: onSignIn) {
                buttonLabel("Já tenho uma conta")
            }
            .buttonStyle(WelcomeButtonStyle(outlined: onStart != nil))
            .accessibilityIdentifier("welcome.login")
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
    }

    /// Rótulo da pílula: com o texto grande, quebra a linha e a pílula cresce, sem cortar.
    private func buttonLabel(_ title: String) -> some View {
        Text(title)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 56)
    }

    /// Aviso da sessão encerrada ("Sua sessão expirou...", "Sua conta foi excluída."), no vidro claro dos avisos da tela.
    private func noticeBanner(_ text: String) -> some View {
        let shape = RoundedRectangle(cornerRadius: OrvyaRadius.control, style: .continuous)
        return Label(text, systemImage: "info.circle")
            .font(.orvya(.footnote, weight: .medium))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(Color.white.opacity(0.16), in: shape)
            .overlay(shape.strokeBorder(Color.white.opacity(0.28), lineWidth: 1))
            .padding(.bottom, 16)
            .accessibilityIdentifier("welcome.notice")
    }

    /// "O escritório inteiro" em branco e "na palma da mão." no azul claro do destaque.
    private static var title: AttributedString {
        // A fonte em cada trecho, não só na view: o texto inteiro acompanha o tamanho do texto do sistema.
        let font = Font.orvya(.largeTitle, weight: .bold)
        var first = AttributedString("O escritório inteiro\n")
        first.foregroundColor = Color.white
        first.font = font
        var second = AttributedString("na palma da mão.")
        second.foregroundColor = Color(rgb: 0xBFE0FF)
        second.font = font
        return first + second
    }
}

/// Pílula de 56 pt da tela azul, como as do ODSign (referência do dono do produto em 03/12/2026): a principal branca,
/// com o texto escuro e a sombra do layout aprovado; a secundária (`outlined`, o "Já tenho uma conta" abaixo do
/// "Primeiros passos") sem preenchimento, com o contorno fino e claro e o texto branco.
private struct WelcomeButtonStyle: ButtonStyle {
    var outlined = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.orvya(.body, weight: .semibold))
            .foregroundStyle(outlined ? Color.white : Color(rgb: 0x1C1C1E))
            .background {
                if outlined {
                    Capsule()
                        .strokeBorder(Color.white.opacity(0.4), lineWidth: 1.5)
                } else {
                    Capsule()
                        .fill(Color.white)
                        .shadow(color: Color(rgb: 0x001E46).opacity(0.25), radius: 12, x: 0, y: 10)
                }
            }
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

/// Fundo do destaque de orvya.net: degradê linear do azul primário (117°), o brilho claro à direita, a sombra no canto
/// inferior esquerdo e as linhas concêntricas finas, que aparecem na diagonal.
private struct WelcomeBackground: View {
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                LinearGradient(
                    stops: [
                        .init(color: Color(rgb: 0x00539F), location: 0.03),
                        .init(color: Color(rgb: 0x0062BD), location: 0.60),
                        .init(color: Color(rgb: 0x2781F6), location: 1),
                    ],
                    startPoint: UnitPoint(x: 0.05, y: 0.27), endPoint: UnitPoint(x: 0.95, y: 0.73))
                RadialGradient(colors: [Color(rgb: 0x58AAFF).opacity(0.55), .clear], center: UnitPoint(x: 0.88, y: 0.45),
                               startRadius: 0, endRadius: 0.54 * Self.length(w * 0.88, h * 0.55))
                RadialGradient(colors: [Color(rgb: 0x00285C).opacity(0.55), .clear], center: .bottomLeading,
                               startRadius: 0, endRadius: 0.5 * Self.length(w, h))
                Canvas { context, size in
                    let center = CGPoint(x: size.width * 1.01, y: size.height * 1.05)
                    let limit = Self.length(size.width, size.height) * 1.2
                    var radius: CGFloat = 18
                    while radius < limit {
                        let ring = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
                        context.stroke(ring, with: .color(.white.opacity(0.16)), lineWidth: 1)
                        radius += 29
                    }
                }
                .mask {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.08),
                            .init(color: .black.opacity(0.733), location: 0.52),
                            .init(color: .black, location: 1),
                        ],
                        startPoint: UnitPoint(x: 0.05, y: 0.29), endPoint: UnitPoint(x: 0.95, y: 0.71))
                }
            }
        }
        .accessibilityHidden(true)
    }

    private static func length(_ x: CGFloat, _ y: CGFloat) -> CGFloat {
        (x * x + y * y).squareRoot()
    }
}

/// A Agenda de exemplo com os dois avisos em vidro, desenhada no tamanho do layout aprovado (372 × 396) e reduzida para
/// caber no espaço que sobra entre o título e os botões. Ilustração: desenhada num Canvas, vira imagem, e os textos de
/// exemplo ficam fora da acessibilidade (VoiceOver e Dynamic Type), como uma figura.
private struct AgendaIllustration: View {
    static let stage = CGSize(width: 372, height: 396)
    /// Folga em volta do palco para as sombras não serem cortadas pelo Canvas.
    private static let bleed: CGFloat = 48

    var body: some View {
        GeometryReader { geo in
            let scale = min(1, geo.size.width / Self.stage.width, geo.size.height / Self.stage.height)
            Canvas { context, size in
                if let stage = context.resolveSymbol(id: 0) {
                    context.draw(stage, at: CGPoint(x: size.width / 2, y: size.height / 2))
                }
            } symbols: {
                AgendaStage()
                    .frame(width: Self.stage.width, height: Self.stage.height)
                    .tag(0)
            }
            .frame(width: Self.stage.width + Self.bleed * 2, height: Self.stage.height + Self.bleed * 2)
            .padding(-Self.bleed)
            .scaleEffect(scale)
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .accessibilityHidden(true)
    }
}

private struct AgendaStage: View {
    var body: some View {
        ZStack {
            AgendaCard()
            GlassNote(systemImage: "doc.text", iconColor: .white, iconBackground: Color.white.opacity(0.22),
                      title: "Publicação nova", detail: "DJEN · Processo 0012345")
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(.top, 8)
            GlassNote(systemImage: "checkmark", iconColor: Color(rgb: 0x4CD07D), iconBackground: Color(rgb: 0x34C759).opacity(0.25),
                      title: "Prazo cumprido", detail: "Recurso protocolado")
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(.bottom, 10)
        }
    }
}

/// Cartão branco da Agenda, girado 3° para a esquerda: "Hoje", a semana com o dia 30 marcado e três atividades.
private struct AgendaCard: View {
    private struct Day: Identifiable {
        let label: String
        let number: String
        var selected = false
        var id: String { label }
    }

    private struct Row: Identifiable {
        let title: String
        let detail: String
        let color: Color
        var id: String { title }
    }

    private static let days = [
        Day(label: "DOM", number: "29"), Day(label: "SEG", number: "30", selected: true), Day(label: "TER", number: "1"),
        Day(label: "QUA", number: "2"), Day(label: "QUI", number: "3"), Day(label: "SEX", number: "4"), Day(label: "SÁB", number: "5"),
    ]

    private static let rows = [
        Row(title: "Prazo · Contestação", detail: "Vence hoje às 23h59", color: Color(rgb: 0xD93025)),
        Row(title: "Audiência de conciliação", detail: "14h30 · 2ª Vara Cível", color: Color(rgb: 0xF2A100)),
        Row(title: "Reunião com cliente", detail: "17h00 · Escritório", color: Color(rgb: 0x2781F6)),
    ]

    private let ink = Color(rgb: 0x2B2B2B)
    private let blue = Color(rgb: 0x2781F6)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Hoje")
                    .font(.orvya(size: 20, weight: .bold))
                    .foregroundStyle(ink)
                Spacer(minLength: 8)
                Text("3 atividades")
                    .font(.orvya(size: 12, weight: .semibold))
                    .foregroundStyle(blue)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color(rgb: 0xE6F1FB), in: Capsule())
            }
            HStack(spacing: 0) {
                ForEach(Self.days) { day in
                    VStack(spacing: 4) {
                        Text(day.label)
                            .font(.orvya(size: 11, weight: .semibold))
                            .foregroundStyle(day.selected ? blue : Color(rgb: 0x8A8A8E))
                        Text(day.number)
                            .font(.orvya(size: 15, weight: day.selected ? .bold : .medium))
                            .foregroundStyle(day.selected ? Color.white : ink)
                            .frame(width: 30, height: 30)
                            .background {
                                if day.selected {
                                    Circle().fill(blue)
                                }
                            }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.vertical, 12)
            VStack(spacing: 8) {
                ForEach(Self.rows) { row in
                    HStack(spacing: 10) {
                        RoundedRectangle(cornerRadius: 2).fill(row.color).frame(width: 4)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.title)
                                .font(.orvya(size: 14, weight: .semibold))
                                .foregroundStyle(ink)
                            Text(row.detail)
                                .font(.orvya(size: 12))
                                .foregroundStyle(Color(rgb: 0x6E6E73))
                        }
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(Color(rgb: 0xF4F4F5), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 14)
        .frame(width: 300)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: Color(rgb: 0x001E46).opacity(0.40), radius: 30, x: 0, y: 30)
        .rotationEffect(.degrees(-3))
    }
}

/// Aviso em vidro claro encostado num canto do cartão (publicação nova, prazo cumprido).
private struct GlassNote: View {
    let systemImage: String
    let iconColor: Color
    let iconBackground: Color
    let title: String
    let detail: String

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        HStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.orvya(size: 15, weight: .semibold))
                .foregroundStyle(iconColor)
                .frame(width: 30, height: 30)
                .background(iconBackground, in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.orvya(size: 13, weight: .semibold))
                    .foregroundStyle(Color.white)
                Text(detail)
                    .font(.orvya(size: 11))
                    .foregroundStyle(Color.white.opacity(0.8))
            }
            .lineLimit(1)
        }
        .padding(.leading, 10)
        .padding(.trailing, 14)
        .padding(.vertical, 10)
        .background {
            // Dentro do Canvas não há fundo para o material desfocar: o vidro escuro vira uma camada translúcida.
            shape.fill(Color(rgb: 0x001E46).opacity(0.22))
                .overlay(shape.fill(Color.white.opacity(0.16)))
                .overlay(shape.strokeBorder(Color.white.opacity(0.28), lineWidth: 1))
                .shadow(color: Color(rgb: 0x001E46).opacity(0.30), radius: 16, x: 0, y: 16)
        }
    }
}

private extension View {
    /// Sem o efeito de borda da rolagem do iOS 26 no alto: ele clareava o fundo azul atrás do título e tirava o contraste.
    @ViewBuilder func welcomeHidesScrollEdgeEffect() -> some View {
        if #available(iOS 26.0, *) {
            scrollEdgeEffectHidden(true, for: .all)
        } else {
            self
        }
    }
}

private extension Color {
    /// Cor do layout aprovado a partir do hexadecimal (sem variante escura: a tela é sempre azul).
    init(rgb: UInt32, opacity: Double = 1) {
        self.init(red: Double((rgb >> 16) & 0xFF) / 255, green: Double((rgb >> 8) & 0xFF) / 255, blue: Double(rgb & 0xFF) / 255, opacity: opacity)
    }
}
