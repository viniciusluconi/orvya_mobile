import SwiftUI
import UIKit

/// Medidas e animação do menu lateral.
enum SideMenuMetrics {
    /// Raio dos cantos da tela empurrada, próximo ao dos cantos do iPhone.
    static let cardRadius: CGFloat = 40
    /// Faixa da borda esquerda que puxa o menu (estreita para não cobrir o botão de menu da barra).
    static let edgeWidth: CGFloat = 14

    /// Cerca de 82% da largura, como no app do Claude, até 340 pt (iPhone deitado).
    static func width(for screen: CGFloat) -> CGFloat { min(screen * 0.82, 340) }

    static func animation(reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeOut(duration: 0.18) : .spring(response: 0.34, dampingFraction: 0.88)
    }
}

/// Forma da tela empurrada (para a sombra): retângulo arredondado que se estende pelas áreas seguras de cima e de baixo,
/// porque a tela ocupa também a área da barra de status e a do indicador de início.
struct SideMenuCardShape: Shape {
    var radius: CGFloat
    var top: CGFloat
    var bottom: CGFloat

    var animatableData: CGFloat {
        get { radius }
        set { radius = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let r = CGRect(x: rect.minX, y: rect.minY - top, width: rect.width, height: rect.height + top + bottom)
        return Path(roundedRect: r, cornerRadius: radius, style: .continuous)
    }
}

/// Cantos arredondados da tela empurrada, pintados na cor do menu por cima dos cantos esquerdos (os da direita ficam
/// fora da tela). Dá o mesmo efeito de recortar a tela sem o custo de recortar a lista inteira a cada quadro da rolagem.
struct SideMenuCornerCaps: Shape {
    var radius: CGFloat
    var top: CGFloat
    var bottom: CGFloat

    var animatableData: CGFloat {
        get { radius }
        set { radius = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var p = Path()
        guard radius > 0.5 else { return p }
        let k: CGFloat = 0.4477 // pontos de controle da curva cúbica que aproxima um quarto de círculo
        let minY = rect.minY - top
        let maxY = rect.maxY + bottom
        let x = rect.minX
        p.move(to: CGPoint(x: x, y: minY))
        p.addLine(to: CGPoint(x: x + radius, y: minY))
        p.addCurve(to: CGPoint(x: x, y: minY + radius),
                   control1: CGPoint(x: x + radius * k, y: minY),
                   control2: CGPoint(x: x, y: minY + radius * k))
        p.closeSubpath()
        p.move(to: CGPoint(x: x, y: maxY))
        p.addLine(to: CGPoint(x: x + radius, y: maxY))
        p.addCurve(to: CGPoint(x: x, y: maxY - radius),
                   control1: CGPoint(x: x + radius * k, y: maxY),
                   control2: CGPoint(x: x, y: maxY - radius * k))
        p.closeSubpath()
        return p
    }
}

/// Menu lateral no padrão do app do Claude: a tela atual desliza para a direita, ganha cantos arredondados e sombra e
/// revela o menu por baixo, sobre um fundo opaco. Abre pelo botão de menu ou arrastando da borda esquerda (só na raiz
/// da pilha, para não disputar com o gesto de voltar); fecha ao tocar na tela, ao arrastar para a esquerda (na tela ou
/// no menu) e ao escolher um destino.
struct SideMenuContainer<MenuContent: View, MainContent: View>: View {
    @Binding var isOpen: Bool
    var edgeSwipeEnabled = true
    @ViewBuilder var menu: () -> MenuContent
    @ViewBuilder var content: () -> MainContent

    @State private var drag: CGFloat = 0
    @State private var axis: DragAxis = .undecided
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum DragAxis { case undecided, horizontal, vertical }

    var body: some View {
        GeometryReader { geo in
            let width = SideMenuMetrics.width(for: geo.size.width)
            let offset = min(max((isOpen ? width : 0) + drag, 0), width)
            let progress = width > 0 ? offset / width : 0
            let top = geo.safeAreaInsets.top
            let bottom = geo.safeAreaInsets.bottom
            let radius = SideMenuMetrics.cardRadius * progress
            ZStack(alignment: .topLeading) {
                Color.orvyaMenu
                    .ignoresSafeArea()
                menu()
                    .frame(width: width)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .offset(x: (progress - 1) * 36)
                    .simultaneousGesture(closeDrag(width: width))
                    .allowsHitTesting(isOpen)
                    .accessibilityHidden(!isOpen)
                    .accessibilityAction(.escape) { setOpen(false) }
                if progress > 0 {
                    // Sombra desenhada pela forma (mais leve do que sombrear a tela inteira).
                    SideMenuCardShape(radius: radius, top: top, bottom: bottom)
                        .fill(Color.orvyaCanvas)
                        .shadow(color: .black.opacity(0.16 * progress), radius: 24, x: -4, y: 0)
                        .offset(x: offset)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                content()
                    .accessibilityHidden(isOpen)
                    .overlay(alignment: .topLeading) {
                        SideMenuCornerCaps(radius: radius, top: top, bottom: bottom)
                            .fill(Color.orvyaMenu)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                    .overlay(alignment: .topLeading) {
                        gestureLayer(width: width, progress: progress, top: top, bottom: bottom)
                    }
                    .offset(x: offset)
                    .accessibilityAction(.escape) { if isOpen { setOpen(false) } }
            }
        }
        .onChange(of: isOpen) { _, open in
            if open {
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            }
        }
        .sensoryFeedback(.selection, trigger: isOpen)
    }

    /// Camada de gestos sobre a tela: aberto, toque ou arraste para fechar; fechado, a faixa da borda que puxa o menu.
    /// A faixa continua no lugar durante o arrasto de abrir (trocá-la cancelaria o gesto).
    @ViewBuilder
    private func gestureLayer(width: CGFloat, progress: CGFloat, top: CGFloat, bottom: CGFloat) -> some View {
        if isOpen {
            Color.black
                .opacity(0.04 * progress)
                .padding(.top, -top)
                .padding(.bottom, -bottom)
                .contentShape(Rectangle())
                .onTapGesture { setOpen(false) }
                .gesture(closeDrag(width: width))
                .accessibilityElement()
                .accessibilityLabel("Fechar o menu")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { setOpen(false) }
        } else if edgeSwipeEnabled {
            Color.clear
                .frame(width: SideMenuMetrics.edgeWidth)
                .frame(maxHeight: .infinity)
                .padding(.top, 56)
                .contentShape(Rectangle())
                .gesture(openDrag(width: width))
                .accessibilityHidden(true)
        }
    }

    private func openDrag(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .global)
            .onChanged { value in
                drag = max(0, value.translation.width)
            }
            .onEnded { value in
                setOpen(value.predictedEndTranslation.width > width * 0.4)
            }
    }

    private func closeDrag(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .onChanged { value in
                if axis == .undecided {
                    axis = abs(value.translation.width) > abs(value.translation.height) ? .horizontal : .vertical
                }
                guard axis == .horizontal, isOpen else { return }
                drag = min(0, value.translation.width)
            }
            .onEnded { value in
                let horizontal = axis == .horizontal
                axis = .undecided
                guard horizontal, isOpen else { return }
                setOpen(value.predictedEndTranslation.width > -width * 0.4)
            }
    }

    private func setOpen(_ open: Bool) {
        withAnimation(SideMenuMetrics.animation(reduceMotion: reduceMotion)) {
            isOpen = open
            drag = 0
        }
    }
}

/// Ícone de um item do menu: SF Symbol ou desenho do catálogo (renderizado como modelo, na cor do rótulo).
enum SideMenuIcon: Hashable {
    case symbol(String)
    case asset(String)
}

/// Desenho do ícone do menu no peso Light, em caixa de 24 pt.
struct SideMenuIconView: View {
    let icon: SideMenuIcon

    var body: some View {
        Group {
            switch icon {
            case let .symbol(name):
                Image(systemName: name)
                    .font(.body.weight(.light))
            case let .asset(name):
                Image(name)
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 19, height: 19)
            }
        }
        .frame(width: 24, height: 24)
        .accessibilityHidden(true)
    }
}

/// Destaque ao tocar num item do menu (o mesmo azul claro do destino atual, mais suave).
private struct SideMenuPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                if configuration.isPressed {
                    RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.orvyaMenuSelection.opacity(0.7))
                }
            }
    }
}

/// Item do menu lateral: ícone leve, rótulo no corpo do texto e o destino atual com fundo azul claro e texto azul.
struct SideMenuRow: View {
    let title: String
    let icon: SideMenuIcon
    var selected = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                SideMenuIconView(icon: icon)
                Text(title)
                    .font(.body)
                    .fontWeight(selected ? .medium : .regular)
                    .lineLimit(1)
                Spacer(minLength: 8)
            }
            .foregroundStyle(selected ? Color.brandPrimary : Color.orvyaInk)
            .padding(.horizontal, 14)
            .frame(minHeight: 46)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.orvyaMenuSelection)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(SideMenuPressStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Título de seção do menu (como "Fixados" no Claude), em Grafite, com a seta para recolher quando houver.
struct SideMenuSectionHeader: View {
    let title: String
    var expanded: Binding<Bool>?

    var body: some View {
        if let expanded {
            Button {
                withAnimation(.snappy(duration: 0.25)) { expanded.wrappedValue.toggle() }
            } label: {
                HStack {
                    Text(title)
                    Spacer()
                    Image(systemName: "chevron.up")
                        .font(.footnote.weight(.regular))
                        .rotationEffect(.degrees(expanded.wrappedValue ? 0 : 180))
                }
                .font(.subheadline)
                .foregroundStyle(Color.graphite)
                .padding(.horizontal, 14)
                .frame(minHeight: 40)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .accessibilityValue(expanded.wrappedValue ? "Expandida" : "Recolhida")
            .accessibilityHint(expanded.wrappedValue ? "Toque para recolher" : "Toque para expandir")
            .accessibilityAddTraits(.isHeader)
        } else {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(Color.graphite)
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
        }
    }
}

/// Botão redondo e opaco do topo e do rodapé do menu (pesquisa, notificações), como os do app do Claude.
struct SideMenuCircleButton: View {
    let systemImage: String
    let label: String
    var badge = 0
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.body.weight(.light))
                .foregroundStyle(Color.orvyaInk)
                .frame(width: 44, height: 44)
                .background(Color.orvyaCard, in: Circle())
                .overlay { Circle().strokeBorder(Color.orvyaLine, lineWidth: 0.5) }
                .shadow(color: .black.opacity(0.06), radius: 6, x: 0, y: 2)
                .overlay(alignment: .topTrailing) {
                    if badge > 0 {
                        Text(badge > 99 ? "99+" : "\(badge)")
                            .font(.caption2.weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .padding(.horizontal, 4)
                            .frame(minWidth: 18, minHeight: 18)
                            .background(Color.statusDanger, in: Capsule())
                            .offset(x: 4, y: -2)
                    }
                }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(badge > 0 ? "\(label), \(badge) não lidas" : label)
    }
}

/// Botão de menu das telas raiz: dois traços, o de baixo mais curto, como o do app do Claude, com um ponto quando há
/// notificações não lidas.
struct SideMenuGlyph: View {
    var badge = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Capsule().frame(width: 18, height: 1.6)
            Capsule().frame(width: 11, height: 1.6)
        }
        .foregroundStyle(Color.orvyaInk)
        .frame(width: 24, height: 24)
        .overlay(alignment: .topTrailing) {
            if badge {
                Circle()
                    .fill(Color.statusDanger)
                    .frame(width: 7, height: 7)
                    .offset(x: 1, y: 2)
            }
        }
        .contentShape(Rectangle())
        .accessibilityHidden(true)
    }
}
