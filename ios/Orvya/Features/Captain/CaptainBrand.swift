import SwiftUI
import UIKit

// Marca, logotipo e emblema do Captain, iguais aos do app web (frontend/apps/web/src/modules/captain/icons.tsx e
// styles/captain.css, cores de packages/tokens/tokens.json): o glifo do Captain (grade 556 × 556, a cabeça com os dois
// olhos), a marca parada no azul do Captain, o nome "Captain" em degradê e o emblema animado da conversa vazia.

/// Cores do Captain (tokens `identity.captain-*`).
enum CaptainBrand {
    static func hex(_ rgb: UInt32) -> Color {
        Color(red: Double((rgb >> 16) & 0xFF) / 255, green: Double((rgb >> 8) & 0xFF) / 255, blue: Double(rgb & 0xFF) / 255)
    }

    /// `.captain-mark`: captain-600 no claro, captain-300 no escuro.
    static func mark(_ scheme: ColorScheme) -> Color { hex(scheme == .dark ? 0xA5B4FC : 0x4F46E5) }

    /// `.captain-link` e textos de ação do Captain: o mesmo azul da marca.
    static func accent(_ scheme: ColorScheme) -> Color { mark(scheme) }

    /// `.captain-text`: degradê de 100° (700 → 500 aos 60% → 400 no claro; 200 → 300 → 400 no escuro).
    static func wordmark(_ scheme: ColorScheme) -> LinearGradient {
        let stops: [Gradient.Stop] = scheme == .dark
            ? [.init(color: hex(0xC7D2FE), location: 0), .init(color: hex(0xA5B4FC), location: 0.6), .init(color: hex(0x818CF8), location: 1)]
            : [.init(color: hex(0x4338CA), location: 0), .init(color: hex(0x6366F1), location: 0.6), .init(color: hex(0x818CF8), location: 1)]
        // 100° do CSS: para a direita, um pouco para baixo.
        return LinearGradient(stops: stops, startPoint: UnitPoint(x: 0.01, y: 0.41), endPoint: UnitPoint(x: 0.99, y: 0.59))
    }

    /// Degradê do emblema: captain-600 → violeta no claro; captain-400 → violeta claro no escuro.
    static func emblemColors(_ scheme: ColorScheme) -> (Color, Color) {
        scheme == .dark ? (hex(0x818CF8), hex(0xA78BFA)) : (hex(0x4F46E5), hex(0x8B5CF6))
    }
}

/// Os desenhos do glifo (o `woot:captain`, grade 556 × 556), lidos uma vez.
enum CaptainGlyphPaths {
    nonisolated(unsafe) static let head: Path = SVGPathReader.path("M412.222 109.961C317.808 96.6217 240.845 96.0953 144.309 109.902C119.908 113.392 103.762 115.751 91.4521 119.354C80.0374 122.694 73.5457 126.678 68.1762 132.687C57.0576 145.13 55.592 159.204 54.0765 208.287C52.587 256.526 55.5372 299.759 61.1249 348.403C64.1025 374.324 66.1515 391.817 69.4229 405.117C72.526 417.732 76.2792 424.515 81.4954 429.708C86.7533 434.942 93.4917 438.633 105.859 441.629C118.94 444.797 136.104 446.713 161.613 449.5C244.114 458.514 305.869 458.469 388.677 449.548C414.495 446.767 431.939 444.849 445.216 441.702C457.83 438.712 464.612 435.047 469.797 429.962C474.873 424.985 478.752 418.118 482.116 404.874C485.626 391.056 488.014 372.772 491.47 345.913C497.636 297.99 502.076 255.903 502.248 209.798C502.433 160.503 501.426 146.477 490.181 133.468C484.75 127.185 478.148 123.053 466.473 119.612C453.865 115.897 437.283 113.502 412.222 109.961ZM138.414 68.5711C238.977 54.1882 319.888 54.7514 418.047 68.6199L419.483 68.8227C442.724 72.1054 462.359 74.8786 478.244 79.5601C495.387 84.6124 509.724 92.2821 521.706 106.145C544.308 132.295 544.161 163.321 543.965 204.542C543.956 206.327 543.948 208.131 543.941 209.954C543.758 258.703 539.048 302.844 532.821 351.247L532.656 352.528C529.407 377.787 526.729 398.602 522.522 415.166C518.098 432.584 511.485 447.517 498.968 459.792C486.56 471.959 471.897 478.282 454.819 482.33C438.691 486.153 418.624 488.314 394.436 490.919L393.136 491.059C307.385 500.297 242.618 500.349 157.091 491.004L155.772 490.86C131.921 488.255 112.062 486.086 96.056 482.209C79.0408 478.087 64.4759 471.637 52.1005 459.316C39.6835 446.955 33.1618 432.265 28.94 415.102C24.9582 398.915 22.6435 378.759 19.8561 354.488L19.7052 353.174C13.9746 303.287 10.8315 257.908 12.4035 206.997C12.4606 205.15 12.5151 203.323 12.5691 201.516C13.7911 160.603 14.7077 129.914 37.1055 104.847C48.989 91.5477 63.035 84.1731 79.7563 79.2794C95.2643 74.7408 114.386 72.0068 137.018 68.7707C137.482 68.7044 137.948 68.6379 138.414 68.5711Z")
    nonisolated(unsafe) static let eyeLeft: Path = SVGPathReader.path("M150.485 213.282C150.485 200.856 160.559 190.782 172.985 190.782C185.411 190.782 195.485 200.856 195.485 213.282V265.282C195.485 277.709 185.411 287.782 172.985 287.782C160.559 287.782 150.485 277.709 150.485 265.282V213.282Z")
    nonisolated(unsafe) static let eyeRight: Path = SVGPathReader.path("M222.485 213.282C222.485 200.856 232.559 190.782 244.985 190.782C257.411 190.782 267.485 200.856 267.485 213.282V265.282C267.485 277.709 257.411 287.782 244.985 287.782C232.559 287.782 222.485 277.709 222.485 265.282V213.282Z")
    /// Pontos de apoio da piscada (50% da largura e 60% da altura de cada olho).
    static let eyeLeftAnchor = CGPoint(x: 172.985, y: 248.982)
    static let eyeRightAnchor = CGPoint(x: 244.985, y: 248.982)
}

/// Leitor dos comandos absolutos de path SVG usados no glifo (M, L, H, V, C, Z).
enum SVGPathReader {
    static func path(_ d: String) -> Path {
        var path = Path()
        let chars = Array(d.utf8)
        var i = 0
        var command: UInt8 = 0
        var current = CGPoint.zero

        func skipSeparators() {
            while i < chars.count, chars[i] == 32 || chars[i] == 44 || chars[i] == 10 || chars[i] == 9 || chars[i] == 13 { i += 1 }
        }
        func isCommand(_ c: UInt8) -> Bool { (c >= 65 && c <= 90) || (c >= 97 && c <= 122) ? (c != 101 && c != 69) : false }
        func number() -> CGFloat {
            skipSeparators()
            let start = i
            if i < chars.count, chars[i] == 45 || chars[i] == 43 { i += 1 }
            var seenDot = false
            while i < chars.count {
                let c = chars[i]
                if c >= 48 && c <= 57 { i += 1 } else if c == 46, !seenDot { seenDot = true; i += 1 } else if c == 101 || c == 69 {
                    i += 1
                    if i < chars.count, chars[i] == 45 || chars[i] == 43 { i += 1 }
                } else { break }
            }
            let text = String(decoding: chars[start..<i], as: UTF8.self)
            return CGFloat(Double(text) ?? 0)
        }

        while true {
            skipSeparators()
            guard i < chars.count else { break }
            if isCommand(chars[i]) {
                command = chars[i]
                i += 1
                if command == 90 || command == 122 { // Z
                    path.closeSubpath()
                    continue
                }
            }
            switch command {
            case 77: // M
                current = CGPoint(x: number(), y: number())
                path.move(to: current)
                command = 76 // coordenadas seguintes: L
            case 76: // L
                current = CGPoint(x: number(), y: number())
                path.addLine(to: current)
            case 72: // H
                current = CGPoint(x: number(), y: current.y)
                path.addLine(to: current)
            case 86: // V
                current = CGPoint(x: current.x, y: number())
                path.addLine(to: current)
            case 67: // C
                let c1 = CGPoint(x: number(), y: number())
                let c2 = CGPoint(x: number(), y: number())
                current = CGPoint(x: number(), y: number())
                path.addCurve(to: current, control1: c1, control2: c2)
            default:
                i += 1 // comando fora do glifo: ignora o caractere
            }
        }
        return path
    }
}

/// O glifo do Captain no quadro (a grade de 556 centralizada e escalada); `eyeScale` fecha os olhos (piscada). A cabeça
/// é um contorno com furo: pinte com `FillStyle(eoFill: true)`.
struct CaptainGlyph: Shape {
    var eyeScale: CGFloat = 1

    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 556
        let place = CGAffineTransform(translationX: rect.midX - 278 * s, y: rect.midY - 278 * s).scaledBy(x: s, y: s)
        var glyph = Path()
        glyph.addPath(CaptainGlyphPaths.head)
        glyph.addPath(Self.eye(CaptainGlyphPaths.eyeLeft, anchor: CaptainGlyphPaths.eyeLeftAnchor, scale: eyeScale))
        glyph.addPath(Self.eye(CaptainGlyphPaths.eyeRight, anchor: CaptainGlyphPaths.eyeRightAnchor, scale: eyeScale))
        return glyph.applying(place)
    }

    private static func eye(_ path: Path, anchor: CGPoint, scale: CGFloat) -> Path {
        guard scale != 1 else { return path }
        let t = CGAffineTransform(translationX: anchor.x, y: anchor.y).scaledBy(x: 1, y: scale).translatedBy(x: -anchor.x, y: -anchor.y)
        return path.applying(t)
    }
}

/// Marca do Captain, parada, no azul do Captain (`CaptainMark` do web); `color` troca a cor (no topo das abas, o azul dos
/// botões do cabeçalho).
struct CaptainMark: View {
    var size: CGFloat = 14
    var color: Color?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        CaptainGlyph()
            .fill(color ?? CaptainBrand.mark(scheme), style: FillStyle(eoFill: true))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// O nome "Captain" em degradê (`.captain-text`).
struct CaptainWordmark: View {
    var text = "Captain"
    var font: Font = .orvya(.body, weight: .semibold)
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Text(text)
            .font(font)
            .foregroundStyle(CaptainBrand.wordmark(scheme))
            .lineLimit(1)
    }
}

/// Logotipo do Captain: a marca, o nome em degradê e, no título do chat, o selo "Beta".
struct CaptainLogo: View {
    var markSize: CGFloat = 18
    var font: Font = .orvya(.body, weight: .semibold)
    var beta = false

    var body: some View {
        HStack(spacing: 8) {
            CaptainMark(size: markSize)
            CaptainWordmark(font: font)
            if beta {
                StatusBadge(text: "Beta", tone: .info)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(beta ? "Captain, Beta" : "Captain")
    }
}

/// O emblema do Captain parado (a marca em degradê roxo, sem o efeito): o botão do Captain no topo dos detalhes. Sempre
/// roxo, pedido do dono do produto em 11/12/2026.
struct CaptainEmblemMark: View {
    var size: CGFloat = 22
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let colors = CaptainBrand.emblemColors(scheme)
        CaptainGlyph()
            .fill(LinearGradient(colors: [colors.0, colors.1], startPoint: UnitPoint(x: 12.0 / 556, y: 55.0 / 556),
                                 endPoint: UnitPoint(x: 544.0 / 556, y: 498.0 / 556)),
                  style: FillStyle(eoFill: true))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// Bloco do Captain (o `.captain-card` do web), com o fundo roxo suave pedido pelo dono do produto em 11/12/2026: o
/// cabeçalho com a marca e o nome em degradê (e um texto curto à direita) e o conteúdo. Triagem da publicação, resumo
/// do processo.
struct CaptainBlock<Content: View>: View {
    var trailing: String? = nil
    var showsHeader = true
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if showsHeader {
                HStack(spacing: 8) {
                    CaptainLogo(markSize: 16, font: .orvya(.subheadline, weight: .semibold))
                    Spacer(minLength: 8)
                    if let trailing {
                        Text(trailing).font(.orvya(.caption)).foregroundStyle(Color.graphite).lineLimit(1)
                    }
                }
            }
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.captainBlock, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.captainBlockBorder, lineWidth: 1))
    }
}

/// Emblema do Captain (conversa vazia e resposta em andamento), como o `CaptainEmblem` do web: a marca em degradê azul →
/// violeta e, a cada 5 s, o efeito do Captain, tudo começando junto: o rastro dá duas voltas por fora da cabeça (0–44%),
/// o emblema pulsa (cresce 7% entre 10% e 36%), uma faixa de luz atravessa a marca (28–46%) e, num ciclo de 15 s, os
/// olhos piscam. `working`: o efeito se repete a cada 2 s, sem a pausa. Com "Reduzir movimento", só o degradê, parado.
struct CaptainEmblem: View {
    var size: CGFloat = 56
    var working = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date()

    var body: some View {
        Group {
            if reduceMotion {
                emblem(elapsed: nil)
            } else {
                TimelineView(.animation) { context in
                    emblem(elapsed: context.date.timeIntervalSince(start))
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private func emblem(elapsed: TimeInterval?) -> some View {
        let fx = CaptainEmblemEffect(elapsed: elapsed, working: working)
        let (from, to) = CaptainBrand.emblemColors(scheme)
        let s = size / 556
        // O degradê vai do canto de cima à esquerda ao de baixo à direita do desenho (x 12…544, y 55…498).
        let fill = LinearGradient(colors: [from, to], startPoint: UnitPoint(x: 12.0 / 556, y: 55.0 / 556),
                                  endPoint: UnitPoint(x: 544.0 / 556, y: 498.0 / 556))
        let glyph = CaptainGlyph(eyeScale: fx.eyeScale)
        return ZStack {
            ZStack {
                glyph.fill(fill, style: FillStyle(eoFill: true))
                if let sheen = fx.sheen {
                    Rectangle()
                        .fill(LinearGradient(stops: [.init(color: .white.opacity(0), location: 0.3),
                                                     .init(color: .white.opacity(0.5), location: 0.5),
                                                     .init(color: .white.opacity(0), location: 0.7)],
                                             startPoint: .topLeading, endPoint: UnitPoint(x: 1, y: 0.35)))
                        .frame(width: size, height: size)
                        .offset(x: (sheen * 2 - 1) * size)
                        .mask { glyph.fill(style: FillStyle(eoFill: true)) }
                }
            }
            .scaleEffect(fx.scale)
            if fx.traceOpacity > 0 {
                RoundedRectangle(cornerSize: CGSize(width: 0.30 * (532 * s + 6), height: 0.34 * (443 * s + 6)), style: .continuous)
                    .stroke(AngularGradient(stops: [.init(color: from.opacity(0), location: 0),
                                                    .init(color: from.opacity(0), location: 0.62),
                                                    .init(color: from, location: 0.8),
                                                    .init(color: to, location: 0.97),
                                                    .init(color: to.opacity(0), location: 1)],
                                            center: .center,
                                            startAngle: .degrees(fx.traceAngle - 90), endAngle: .degrees(fx.traceAngle + 270)),
                            lineWidth: 1.5)
                    .frame(width: 532 * s + 6, height: 443 * s + 6)
                    .offset(y: -1.5 * s)
                    .opacity(fx.traceOpacity)
            }
        }
        .frame(width: size, height: size)
    }
}

/// Os quadros do efeito do emblema, calculados do tempo (as keyframes de styles/captain.css).
struct CaptainEmblemEffect {
    var scale: CGFloat = 1
    var traceAngle: Double = 0
    var traceOpacity: Double = 0
    /// Posição da faixa de luz (0 = fora, à esquerda; 1 = fora, à direita); `nil` fora da passagem.
    var sheen: CGFloat?
    var eyeScale: CGFloat = 1

    init(elapsed: TimeInterval?, working: Bool) {
        guard let elapsed else { return }
        let cycle = working ? 2.0 : 5.0
        let p = elapsed.truncatingRemainder(dividingBy: cycle) / cycle * 100
        scale = CGFloat(Self.keyframes([(0, 1), (10, 1.07), (36, 1.07), (50, 1), (100, 1)], at: p, ease: true))
        if p < 44 {
            traceAngle = 720 * p / 44
            traceOpacity = Self.keyframes([(0, 0), (2, 1), (40, 1), (44, 0)], at: p, ease: false)
        }
        if p >= 28 && p <= 46 {
            sheen = CGFloat((p - 28) / 18)
        }
        let b = elapsed.truncatingRemainder(dividingBy: 15) / 15 * 100
        eyeScale = CGFloat(Self.keyframes([
            (0, 1), (20.667, 1), (21.133, 0.12), (21.4, 0.12), (22.067, 1),
            (54.667, 1), (55.133, 0.12), (55.4, 0.12), (56.067, 1),
            (57, 1), (57.467, 0.12), (57.733, 0.12), (58.4, 1),
            (90.667, 1), (91.133, 0.12), (91.4, 0.12), (92.067, 1), (100, 1),
        ], at: b, ease: true))
    }

    /// Valor entre as keyframes (`ease`: ease-in-out em cada trecho, como no CSS).
    private static func keyframes(_ frames: [(Double, Double)], at p: Double, ease: Bool) -> Double {
        guard let first = frames.first else { return 0 }
        if p <= first.0 { return first.1 }
        for k in 1..<frames.count {
            let (p0, v0) = frames[k - 1]
            let (p1, v1) = frames[k]
            if p <= p1 {
                let span = p1 - p0
                var t = span > 0 ? (p - p0) / span : 1
                if ease { t = t * t * (3 - 2 * t) }
                return v0 + (v1 - v0) * t
            }
        }
        return frames[frames.count - 1].1
    }
}

/// O Captain na barra de abas: só o ícone, o emblema do Captain sempre roxo (pedido do dono do produto em 11/12/2026: sem
/// o texto "Captain"; o nome fica na leitura de tela). Não é uma aba de verdade: o toque abre o chat numa conversa nova,
/// em tela inteira (MainShellView).
struct CaptainTabLabel: View {
    @Environment(\.colorScheme) private var scheme

    /// Só o emblema roxo, sem o nome embaixo (pedido do dono do produto em 11/12/2026); o nome fica para o VoiceOver.
    /// A imagem vai com a escala explícita: sem o texto, a barra lia o `UIImage` como 1x e o emblema saía três vezes maior.
    var body: some View {
        let image = CaptainTabIcon.image(dark: scheme == .dark)
        if let cg = image.cgImage {
            Image(cg, scale: image.scale, label: Text("Captain"))
                .renderingMode(.original)
        } else {
            Image(uiImage: image).accessibilityLabel("Captain")
        }
    }
}

/// O emblema do Captain desenhado numa imagem para a barra de abas (a barra não desenha formas do SwiftUI), no degradê
/// roxo do emblema, com a cor original (a barra não pinta por cima): o claro e o escuro numa imagem só.
@MainActor
enum CaptainTabIcon {
    private static var light: UIImage?
    private static var dark: UIImage?

    /// O emblema no degradê do tema (claro: 600 → violeta; escuro: 400 → violeta claro), na escala da tela.
    static func image(dark isDark: Bool) -> UIImage {
        if isDark {
            if let dark { return dark }
            let image = render(from: 0x818CF8, to: 0xA78BFA)
            dark = image
            return image
        }
        if let light { return light }
        let image = render(from: 0x4F46E5, to: 0x8B5CF6)
        light = image
        return image
    }

    private static func render(from: UInt32, to: UInt32) -> UIImage {
        let side: CGFloat = 28
        let rect = CGRect(x: 0, y: 0, width: side, height: side)
        let glyph = CaptainGlyph().path(in: rect)
        let format = UIGraphicsImageRendererFormat.preferred()
        format.opaque = false
        return UIGraphicsImageRenderer(size: rect.size, format: format).image { context in
            let cg = context.cgContext
            cg.addPath(glyph.cgPath)
            cg.clip(using: .evenOdd)
            let colors = [uiColor(from).cgColor, uiColor(to).cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                cg.drawLinearGradient(gradient,
                                      start: CGPoint(x: side * 12 / 556, y: side * 55 / 556),
                                      end: CGPoint(x: side * 544 / 556, y: side * 498 / 556),
                                      options: [])
            }
        }.withRenderingMode(.alwaysOriginal)
    }

    private static func uiColor(_ rgb: UInt32) -> UIColor {
        UIColor(red: CGFloat((rgb >> 16) & 0xFF) / 255, green: CGFloat((rgb >> 8) & 0xFF) / 255, blue: CGFloat(rgb & 0xFF) / 255, alpha: 1)
    }
}
