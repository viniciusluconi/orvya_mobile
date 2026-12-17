import OrvyaKit
import SwiftUI

// MARK: - Selos, contadores e avatares

/// Selo do web (shadcn/badge.tsx): 11 pt em caixa alta. `outline` desenha só o contorno na cor do tom (o padrão do
/// web); `soft` preenche com o fundo suave do tom (status das listas).
struct OBadge: View {
    enum Style { case outline, soft, solid }
    let text: String
    var tone: OTone = .primary
    var style: Style = .outline
    var icon: OIcon?

    init(_ text: String, tone: OTone = .primary, style: Style = .outline, icon: OIcon? = nil) {
        self.text = text
        self.tone = tone
        self.style = style
        self.icon = icon
    }

    var body: some View {
        HStack(spacing: 4) {
            if let icon { IconView(icon, size: 12) }
            Text(text).lineLimit(1)
        }
        .font(.oMicro)
        .textCase(.uppercase)
        .foregroundStyle(foreground)
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .frame(minHeight: 18)
        .background(background, in: RoundedRectangle(cornerRadius: ORadius.badge, style: .continuous))
        .overlay {
            if style == .outline {
                RoundedRectangle(cornerRadius: ORadius.badge, style: .continuous)
                    .strokeBorder(tone.color.opacity(0.6), lineWidth: 1)
            }
        }
        .fixedSize()
    }

    private var foreground: Color {
        switch style {
        case .outline: tone.text
        case .soft: tone.text
        case .solid: tone == .neutral ? .oText : .white
        }
    }

    private var background: Color {
        switch style {
        case .outline: .clear
        case .soft: tone.soft
        case .solid: tone.color
        }
    }
}

/// Contador do web (`Counter`): por padrão o neutro, fundo branco com contorno fino #CCCCCC e o número em grafite
/// escuro (11 pt, 20 pt de altura, raio 4); `solid` é o selo cheio na cor do tom com o número branco (o vermelho do sino).
struct OCounter: View {
    let value: Int
    var tone: OTone = .neutral
    var solid = false

    var body: some View {
        if value > 0 {
            Text(value > 99 ? "99+" : "\(value)")
                .font(.inter(11, .regular, relativeTo: .caption2))
                .monospacedDigit()
                .foregroundStyle(solid ? Color.white : Color.oTextSecondary)
                .padding(.horizontal, solid ? 4 : 6)
                .frame(minWidth: solid ? 15 : 20, minHeight: solid ? 15 : 20)
                .background(solid ? tone.color : Color.oBackground, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                .overlay {
                    if !solid {
                        RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Color.oBorder, lineWidth: 1)
                    }
                }
                .accessibilityLabel("\(value)")
        }
    }
}

/// Avatar com as iniciais (cor estável pelo nome).
struct OAvatar: View {
    let name: String
    var size: CGFloat = 32

    private static let palette: [Color] = [
        Color(uiColor: .dynamic(0x2781F6, 0x82B6FA)), Color(uiColor: .dynamic(0x067D4D, 0x4CC38A)),
        Color(uiColor: .dynamic(0xA24E00, 0xFFB56F)), Color(uiColor: .dynamic(0x7C3AED, 0xC4B5FD)),
        Color(uiColor: .dynamic(0x0E7490, 0x67E8F9)), Color(uiColor: .dynamic(0xBA3630, 0xE36B63)),
    ]

    var initials: String {
        let parts = name.split(separator: " ").filter { !$0.isEmpty }
        let letters = [parts.first, parts.count > 1 ? parts.last : nil].compactMap { $0?.first }.map(String.init)
        return letters.joined().uppercased()
    }

    var body: some View {
        let color = Self.palette[abs(name.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }) % Self.palette.count]
        Text(initials.isEmpty ? "?" : initials)
            .font(.inter(size * 0.4, .semibold))
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(Circle().fill(color.opacity(0.14)))
            .accessibilityHidden(true)
    }
}

/// Ponto colorido (tipo da atividade, status).
struct ODot: View {
    var color: Color
    var size: CGFloat = 8
    var body: some View { Circle().fill(color).frame(width: size, height: size).accessibilityHidden(true) }
}

// MARK: - Superfícies

extension View {
    /// Cartão do web: fundo de superfície, borda fina e raio 8, sem sombra.
    func oCard(padding: CGFloat = OSpace.lg) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.oSurface, in: RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: ORadius.surface, style: .continuous).strokeBorder(Color.oBorderSubtle, lineWidth: 1))
    }

    /// Coluna central em tela larga (iPad), com o fundo da tela dos lados.
    func oReadableWidth(_ width: CGFloat = OSize.readable) -> some View {
        frame(maxWidth: width).frame(maxWidth: .infinity)
    }

    /// Fundo padrão das telas: o cinza claro, com o conteúdo em cartões brancos.
    func oScreenBackground(_ color: Color = .oCanvas) -> some View {
        background(color.ignoresSafeArea())
    }
}

/// Cartão com título (e ação opcional) no cabeçalho, como os cartões das páginas de detalhe do web.
struct OSectionCard<Content: View, Trailing: View>: View {
    let title: String
    var icon: OIcon?
    @ViewBuilder var trailing: () -> Trailing
    @ViewBuilder var content: () -> Content

    init(_ title: String, icon: OIcon? = nil, @ViewBuilder trailing: @escaping () -> Trailing, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.icon = icon
        self.trailing = trailing
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: OSpace.md) {
            HStack(spacing: OSpace.sm) {
                if let icon { IconView(icon, size: 16).foregroundStyle(Color.oTextMuted) }
                Text(title).font(.oHeadline).foregroundStyle(Color.oText).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                trailing()
            }
            content()
        }
        .oCard()
    }
}

extension OSectionCard where Trailing == EmptyView {
    init(_ title: String, icon: OIcon? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.init(title, icon: icon, trailing: { EmptyView() }, content: content)
    }
}

/// Cabeçalho de seção em caixa alta, com ação opcional à direita.
struct OSectionHeader: View {
    let title: String
    var actionTitle: String?
    var action: (() -> Void)?

    init(_ title: String, actionTitle: String? = nil, action: (() -> Void)? = nil) {
        self.title = title
        self.actionTitle = actionTitle
        self.action = action
    }

    var body: some View {
        HStack {
            Text(title).oOverlineText().accessibilityAddTraits(.isHeader)
            Spacer()
            if let actionTitle, let action {
                Button(actionTitle, action: action).font(.oFootnoteMedium).foregroundStyle(Color.oPrimaryText).buttonStyle(.plain)
            }
        }
        .padding(.horizontal, OSpace.page)
        .padding(.top, OSpace.lg)
        .padding(.bottom, OSpace.sm)
    }
}

/// Linha fina de separação.
struct ODivider: View {
    var inset: CGFloat = 0
    var body: some View {
        Rectangle().fill(Color.oBorder).frame(height: 1).padding(.leading, inset)
    }
}

/// Par rótulo/valor dos detalhes (rótulo cinza em cima, valor embaixo).
struct OInfoRow: View {
    let label: String
    let value: String?
    var icon: OIcon?
    var copyable = false

    init(_ label: String, _ value: String?, icon: OIcon? = nil, copyable: Bool = false) {
        self.label = label
        self.value = value
        self.icon = icon
        self.copyable = copyable
    }

    var body: some View {
        HStack(alignment: .top, spacing: OSpace.md) {
            if let icon { IconView(icon, size: 16).foregroundStyle(Color.oTextMuted).padding(.top, 2) }
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.oFootnote).foregroundStyle(Color.oTextMuted)
                Text(value?.isEmpty == false ? value! : "—")
                    .font(.oCallout)
                    .foregroundStyle(Color.oText)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if copyable, let value, !value.isEmpty {
                Button { UIPasteboard.general.string = value } label: { IconView(.copy, size: 16).foregroundStyle(Color.oTextMuted) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Copiar \(label)")
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Linha de lista padrão: ícone (ou avatar) à esquerda, título, subtítulo e acessório à direita.
struct OListRow<Leading: View, Trailing: View>: View {
    let title: String
    var subtitle: String?
    var detail: String?
    @ViewBuilder var leading: () -> Leading
    @ViewBuilder var trailing: () -> Trailing

    init(_ title: String, subtitle: String? = nil, detail: String? = nil,
         @ViewBuilder leading: @escaping () -> Leading, @ViewBuilder trailing: @escaping () -> Trailing) {
        self.title = title
        self.subtitle = subtitle
        self.detail = detail
        self.leading = leading
        self.trailing = trailing
    }

    var body: some View {
        HStack(alignment: .center, spacing: OSpace.md) {
            leading()
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.oHeadline).foregroundStyle(Color.oText).lineLimit(2)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle).font(.oSubheadline).foregroundStyle(Color.oTextMuted).lineLimit(2)
                }
                if let detail, !detail.isEmpty {
                    Text(detail).font(.oFootnote).foregroundStyle(Color.oTextSubtle).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            trailing()
        }
        .padding(.vertical, OSpace.md)
        .contentShape(Rectangle())
    }
}

extension OListRow where Leading == EmptyView, Trailing == EmptyView {
    init(_ title: String, subtitle: String? = nil, detail: String? = nil) {
        self.init(title, subtitle: subtitle, detail: detail, leading: { EmptyView() }, trailing: { EmptyView() })
    }
}

extension OListRow where Trailing == EmptyView {
    init(_ title: String, subtitle: String? = nil, detail: String? = nil, @ViewBuilder leading: @escaping () -> Leading) {
        self.init(title, subtitle: subtitle, detail: detail, leading: leading, trailing: { EmptyView() })
    }
}

/// Seta de navegação à direita das linhas tocáveis.
struct OChevron: View {
    var body: some View { IconView(.angleRight, size: 16).foregroundStyle(Color.oTextSubtle) }
}

/// Indicador (KPI) do web: rótulo, valor grande e tom.
struct OKPICard: View {
    let title: String
    let value: String
    var caption: String?
    var icon: OIcon?
    var tone: OTone = .primary

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if let icon { IconView(icon, size: 16).foregroundStyle(tone.text) }
                Text(title).font(.oFootnoteMedium).foregroundStyle(Color.oTextMuted).lineLimit(2)
            }
            Text(value).font(.inter(22, .bold, relativeTo: .title2)).foregroundStyle(Color.oText).lineLimit(1).minimumScaleFactor(0.6)
            if let caption { Text(caption).font(.oCaption).foregroundStyle(Color.oTextSubtle).lineLimit(2) }
        }
        .oCard(padding: OSpace.md)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Abas e filtros

/// Abas com sublinhado (tabs do web): roláveis na horizontal, com o indicador azul na aba ativa.
struct OTabs<Value: Hashable>: View {
    @Binding var selection: Value
    let tabs: [(value: Value, title: String, count: Int?)]

    init(selection: Binding<Value>, tabs: [(value: Value, title: String, count: Int?)]) {
        _selection = selection
        self.tabs = tabs
    }

    init(selection: Binding<Value>, tabs: [(Value, String)]) {
        _selection = selection
        self.tabs = tabs.map { (value: $0.0, title: $0.1, count: nil) }
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: OSpace.xl) {
                    ForEach(Array(tabs.enumerated()), id: \.offset) { index, tab in
                        let active = tab.value == selection
                        Button {
                            withAnimation(.easeOut(duration: 0.2)) { selection = tab.value }
                        } label: {
                            HStack(spacing: 6) {
                                Text(tab.title)
                                    .font(active ? .inter(14, .semibold, relativeTo: .subheadline) : .oSubheadline)
                                    .foregroundStyle(active ? Color.oText : Color.oTextMuted)
                                if let count = tab.count, count > 0 { OCounter(value: count) }
                            }
                            .padding(.vertical, OSpace.md)
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(active ? Color.oText : .clear).frame(height: 3)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .id(index)
                        .accessibilityAddTraits(active ? [.isSelected, .isButton] : .isButton)
                    }
                }
                .padding(.horizontal, OSpace.page)
            }
            .onChange(of: selection) { _, value in
                if let i = tabs.firstIndex(where: { $0.value == value }) { withAnimation { proxy.scrollTo(i, anchor: .center) } }
            }
        }
        .overlay(alignment: .bottom) { ODivider() }
    }
}

/// Fichas de filtro roláveis (Todos, Hoje, Atrasados...).
struct OChips<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [(Value, String)]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: OSpace.sm) {
                ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                    OChip(title: option.1, isSelected: option.0 == selection) { selection = option.0 }
                }
            }
            .padding(.horizontal, OSpace.page)
            .padding(.vertical, OSpace.sm)
        }
    }
}

/// Ficha de filtro: pílula branca com contorno (e a seta quando abre opções); selecionada, fica no azul claro.
struct OChip: View {
    let title: String
    var icon: OIcon?
    var isSelected = false
    var showsChevron = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon { IconView(icon, size: 12) }
                Text(title).font(.oSubheadline).lineLimit(1)
                if showsChevron { IconView(.angleDown, size: 12) }
            }
            .foregroundStyle(isSelected ? Color.oPrimaryText : Color.oText)
            .padding(.horizontal, 12)
            .frame(minHeight: 32)
            .background(Capsule().fill(isSelected ? Color.oPrimarySoft : Color.oSurface))
            .overlay(Capsule().strokeBorder(isSelected ? Color.oPrimary.opacity(0.6) : Color.oBorder, lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Estados

struct OLoadingView: View {
    var message: String?
    var body: some View {
        VStack(spacing: OSpace.md) {
            ProgressView().controlSize(.regular).tint(Color.oPrimary)
            if let message { Text(message).font(.oFootnote).foregroundStyle(Color.oTextMuted) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(OSpace.xxxl)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(message ?? "Carregando")
    }
}

/// Estado vazio do web: ícone em círculo suave, título, texto e ação opcional.
struct OEmptyState: View {
    var icon: OIcon = .inbox
    let title: String
    var message: String?
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: OSpace.md) {
            IconView(icon, size: 32)
                .foregroundStyle(Color.oTextMuted)
                .frame(width: 56, height: 56)
                .background(Circle().fill(Color.oSubtle))
            Text(title).font(.oHeadline).foregroundStyle(Color.oText).multilineTextAlignment(.center)
            if let message {
                Text(message).font(.oSubheadline).foregroundStyle(Color.oTextMuted).multilineTextAlignment(.center)
            }
            if let actionTitle, let action {
                OButton(actionTitle, variant: .primary, action: action).padding(.top, OSpace.xs)
            }
        }
        .frame(maxWidth: 420)
        .padding(OSpace.xxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Erro com "Tentar novamente".
struct OErrorState: View {
    let error: Error
    var retry: (() async -> Void)?

    var body: some View {
        OEmptyState(icon: isOffline ? .wifiSlash : .exclamationTriangle,
                    title: isOffline ? "Sem conexão" : "Não foi possível carregar",
                    message: message,
                    actionTitle: retry == nil ? nil : "Tentar novamente",
                    action: retryAction)
    }

    private var retryAction: (() -> Void)? {
        guard let retry else { return nil }
        return { Task { await retry() } }
    }

    private var isOffline: Bool { (error as? APIError)?.isNetwork == true }
    private var message: String {
        (error as? APIError)?.userMessage ?? (error as? LocalizedError)?.errorDescription ?? APIError.genericMessage
    }
}

/// Aviso em faixa (o `Alert` do web), no tom dado.
struct OBanner: View {
    let text: String
    var title: String?
    var tone: OTone = .primary
    var icon: OIcon?

    init(_ text: String, title: String? = nil, tone: OTone = .primary, icon: OIcon? = nil) {
        self.text = text
        self.title = title
        self.tone = tone
        self.icon = icon
    }

    var body: some View {
        HStack(alignment: .top, spacing: OSpace.sm) {
            IconView(icon ?? defaultIcon, size: 16).foregroundStyle(tone.text).padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                if let title { Text(title).font(.oSubheadlineMedium).foregroundStyle(tone.text) }
                Text(text).font(.oSubheadline).foregroundStyle(Color.oText).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(OSpace.md)
        .background(tone.soft, in: RoundedRectangle(cornerRadius: ORadius.control, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var defaultIcon: OIcon {
        switch tone {
        case .danger: .exclamationCircle
        case .warning: .exclamationTriangle
        case .success: .checkCircle
        default: .infoCircle
        }
    }
}

/// Linhas cinzas no lugar do conteúdo enquanto carrega.
struct OSkeletonList: View {
    var rows = 6
    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<rows, id: \.self) { _ in
                HStack(spacing: OSpace.md) {
                    Circle().fill(Color.oSubtle).frame(width: 36, height: 36)
                    VStack(alignment: .leading, spacing: 8) {
                        RoundedRectangle(cornerRadius: 4).fill(Color.oSubtle).frame(height: 12).frame(maxWidth: 220)
                        RoundedRectangle(cornerRadius: 4).fill(Color.oSubtle).frame(height: 10).frame(maxWidth: 140)
                    }
                    Spacer()
                }
                .padding(.horizontal, OSpace.page)
                .padding(.vertical, OSpace.md)
            }
        }
        .redacted(reason: .placeholder)
        .accessibilityLabel("Carregando")
    }
}

// MARK: - Barra de progresso

struct OProgressBar: View {
    let value: Double
    var tone: OTone = .primary
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.oSubtle)
                Capsule().fill(tone.color).frame(width: max(0, min(1, value)) * geo.size.width)
            }
        }
        .frame(height: 8)
        .accessibilityValue("\(Int((max(0, min(1, value)) * 100).rounded())) por cento")
    }
}
