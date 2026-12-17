import SwiftUI

// Controles do layout no padrão do Astrea, com a paleta do Orvya e a SF Pro: cartões de filtro, legendas de tipo,
// campos preenchidos com rótulo em cima, escolha segmentada, botão flutuante, linhas de detalhe e divisórias.

/// Contador vermelho dos cartões de filtro e das abas (até 99+).
struct CountBadge: View {
    let count: Int

    var body: some View {
        Text(count > 99 ? "99+" : "\(count)")
            .font(.orvya(.caption2, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(.white)
            .padding(.horizontal, 5)
            .frame(minWidth: 20, minHeight: 20)
            .background(Color.statusDanger, in: Capsule())
            .accessibilityHidden(true)
    }
}

/// Cartão de filtro do Astrea: ícone em cima, rótulo embaixo (até duas linhas) e o contador no canto do ícone. O
/// escolhido fica no azul primário com texto branco; os demais, no cinza névoa.
struct FilterCard: View {
    let title: String
    let systemImage: String
    var badge = 0
    let selected: Bool
    let action: () -> Void
    /// Largura e altura acompanham o tamanho do texto (Dynamic Type), para o rótulo não ser cortado nos tamanhos grandes.
    @ScaledMetric(relativeTo: .subheadline) private var width: CGFloat = 116
    @ScaledMetric(relativeTo: .subheadline) private var minHeight: CGFloat = 92

    init(title: String, systemImage: String, badge: Int = 0, selected: Bool, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.badge = badge
        self.selected = selected
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: systemImage)
                    .font(.orvya(.title3))
                    .frame(height: 26, alignment: .leading)
                    .overlay(alignment: .topTrailing) {
                        if badge > 0 {
                            CountBadge(count: badge)
                                .fixedSize()
                                .offset(x: 16, y: -8)
                        }
                    }
                Spacer(minLength: 0)
                Text(title)
                    .font(.orvya(.subheadline, weight: .medium))
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(selected ? Color.white : Color.orvyaInk)
            .padding(14)
            .frame(width: min(width, 200), alignment: .topLeading)
            .frame(minHeight: min(minHeight, 160), alignment: .topLeading)
            .background(selected ? Color.buttonPrimary : Color.orvyaSoft,
                        in: RoundedRectangle(cornerRadius: OrvyaRadius.card, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: OrvyaRadius.card, style: .continuous))
        }
        .buttonStyle(PressDimStyle())
        .accessibilityLabel(badge > 0 ? "\(title), \(badge)" : title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Faixa rolável de cartões de filtro, com a margem das telas.
struct FilterCardBar<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 8) {
                content()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
        }
        .scrollIndicators(.hidden)
    }
}

/// Legenda do tipo em caixa alta e espaçada ("TAREFA"), na cor do tipo.
struct TypeCaption: View {
    let text: String
    var tint: Color = .brandPrimary
    /// Ícone pequeno antes do texto, na mesma cor (o do tipo da atividade).
    var systemImage: String?

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.orvya(.caption2, weight: .semibold))
                    .accessibilityHidden(true)
            }
            Text(text.uppercased(with: Locale(identifier: "pt_BR")))
                .font(.orvya(.caption, weight: .semibold))
                .tracking(0.8)
        }
        .foregroundStyle(tint)
    }
}

/// Bloco de campo do Astrea: rótulo em grafite em cima (com * quando obrigatório), o controle e o erro do servidor.
struct FieldBlock<Content: View>: View {
    let label: String
    var required = false
    var error: String?
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(required ? label + "*" : label)
                .font(.orvya(.subheadline))
                .foregroundStyle(Color.graphite)
            content()
            FieldErrorText(message: error)
        }
    }
}

/// Campo de texto preenchido (cinza névoa, sem borda), com ícone opcional à esquerda.
struct FilledTextField: View {
    let placeholder: String
    @Binding var text: String
    var systemImage: String?
    var axis: Axis = .horizontal
    var error = false

    var body: some View {
        HStack(spacing: 12) {
            if let systemImage {
                Image(systemName: systemImage)
                    .foregroundStyle(Color.orvyaIcon)
                    .accessibilityHidden(true)
            }
            TextField(placeholder, text: $text, axis: axis)
                .font(.orvya(.body))
                .padding(.vertical, axis == .vertical ? 14 : 0)
        }
        .orvyaFieldBackground(error: error)
    }
}

/// Valor de seleção preenchido (abre um seletor): ícone, texto (ou o espaço reservado em grafite) e o triângulo.
struct FilledValueLabel: View {
    let text: String?
    let placeholder: String
    var systemImage: String?
    var showsDisclosure = true

    var body: some View {
        HStack(spacing: 12) {
            if let systemImage {
                Image(systemName: systemImage)
                    .foregroundStyle(Color.orvyaIcon)
                    .accessibilityHidden(true)
            }
            Text(text?.isEmpty == false ? text ?? "" : placeholder)
                .font(.orvya(.body))
                .foregroundStyle(text?.isEmpty == false ? Color.orvyaInk : Color.graphite)
                .lineLimit(1)
            Spacer(minLength: 8)
            if showsDisclosure {
                // Seta para a direita nos campos de escolha (decisão do dono do produto em 30/11/2026).
                Image(systemName: "chevron.right")
                    .font(.orvya(.footnote, weight: .semibold))
                    .foregroundStyle(Color.orvyaIcon)
                    .accessibilityHidden(true)
            }
        }
        .orvyaFieldBackground()
        .contentShape(RoundedRectangle(cornerRadius: OrvyaRadius.control, style: .continuous))
    }
}

/// Campo de título do Astrea ("Descrição da tarefa*", "Nome*"): rótulo em cima, texto grande e a linha embaixo.
struct TitleField: View {
    let label: String
    let placeholder: String
    @Binding var text: String
    var required = true
    var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(required ? label + "*" : label)
                .font(.orvya(.subheadline))
                .foregroundStyle(Color.graphite)
                .accessibilityHidden(true)
            TextField(placeholder, text: $text, axis: .vertical)
                .font(.orvya(.title, weight: .semibold))
                .lineLimit(1...4)
                .accessibilityLabel(label)
            Rectangle()
                .fill(error == nil ? Color.orvyaLine : Color.statusDanger)
                .frame(height: OrvyaDivider.thickness)
            FieldErrorText(message: error)
        }
    }
}

/// Opção da escolha segmentada.
struct ChoiceOption<Value: Hashable>: Identifiable {
    let value: Value
    let title: String
    var systemImage: String?
    var id: Value { value }
}

/// Escolha segmentada do Astrea (a prioridade do formulário): segmentos colados em cinza, o escolhido em azul.
struct SegmentedChoice<Value: Hashable>: View {
    let options: [ChoiceOption<Value>]
    @Binding var selection: Value

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options) { option in
                let selected = option.value == selection
                Button {
                    selection = option.value
                } label: {
                    HStack(spacing: 6) {
                        if let image = option.systemImage {
                            Image(systemName: image).accessibilityHidden(true)
                        }
                        Text(option.title)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .font(.orvya(.subheadline, weight: .medium))
                    .foregroundStyle(selected ? Color.white : Color.orvyaInk)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(selected ? Color.buttonPrimary : Color.orvyaSoft)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressDimStyle())
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: OrvyaRadius.control, style: .continuous))
    }
}

/// Botão flutuante em cápsula branca com sombra (o "Hoje" da agenda do Astrea).
struct FloatingPill: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: systemImage)
                    .font(.orvya(.body, weight: .semibold))
                    .accessibilityHidden(true)
                Text(title)
                    .font(.orvya(.body, weight: .medium))
            }
            .foregroundStyle(Color.brandPrimary)
            .padding(.horizontal, 18)
            .frame(minHeight: 44)
            .background(Color.orvyaCard, in: Capsule())
            .shadow(color: .black.opacity(0.14), radius: 10, x: 0, y: 3)
            .contentShape(Capsule())
        }
        .buttonStyle(PressDimStyle())
    }
}

/// Linha de detalhe do Astrea: ícone cinza à esquerda e, ao lado, o rótulo em grafite sobre o valor.
struct MetaRow<Value: View>: View {
    let systemImage: String
    var label: String?
    var tint: Color = .orvyaIcon
    @ViewBuilder var value: () -> Value

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            Image(systemName: systemImage)
                .font(.orvya(.title3))
                .foregroundStyle(tint)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                if let label {
                    Text(label)
                        .font(.orvya(.subheadline))
                        .foregroundStyle(Color.graphite)
                }
                value()
                    .font(.orvya(.body))
                    .foregroundStyle(Color.orvyaInk)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Selo de data preenchido do Astrea ("Quarta, 25 de nov"), em vermelho quando atrasado.
struct DateChip: View {
    let text: String
    var late = false

    var body: some View {
        Text(text)
            .font(.orvya(.body))
            .foregroundStyle(late ? Color.statusDanger : Color.orvyaInk)
            .padding(.horizontal, 16)
            .frame(minHeight: 48)
            .background(Color.orvyaSoft, in: RoundedRectangle(cornerRadius: OrvyaRadius.control, style: .continuous))
    }
}

/// Divisória única do app: 1 pt (pedido do dono do produto em 02/12/2026, no lugar dos 3 pt de 30/11/2026) no cinza das
/// bordas (`orvyaLine`, o cinza 200 do web), entre as linhas das listas, os itens do Menu, as seções e acima das barras
/// fixas. `vertical` para separar lado a lado. Toda linha divisória do app usa esta espessura.
struct OrvyaDivider: View {
    static let thickness: CGFloat = 1
    var vertical = false

    var body: some View {
        Rectangle()
            .fill(Color.orvyaLine)
            .frame(width: vertical ? Self.thickness : nil, height: vertical ? nil : Self.thickness)
            .accessibilityHidden(true)
    }
}

/// Fundo da linha de lista com a divisória de 1 pt embaixo, entre as margens do app (`OrvyaLayout.margin`). O fundo
/// cobre a célula inteira, então a divisória fica no limite da linha, com o recuo que a linha tiver.
struct OrvyaRowDividerBackground: View {
    /// Fundo da linha (o realce azul de um item aberto por link, por exemplo); a divisória continua embaixo.
    var fill: Color = .orvyaCanvas

    var body: some View {
        fill
            .overlay(alignment: .bottom) {
                OrvyaDivider().padding(.horizontal, OrvyaLayout.margin)
            }
    }
}

extension View {
    /// Troca o separador fino do sistema pela divisória de 1 pt do app em todas as linhas de uma `List`/`Form`. Vai no
    /// `Group` que envolve o conteúdo de cada lista; linha com fundo próprio (`listRowBackground`, ex.: avisos e
    /// indicadores de fundo transparente) fica sem divisória.
    func orvyaRowDividers() -> some View {
        listRowSeparator(.hidden)
            .listSectionSeparator(.hidden)
            .listRowBackground(OrvyaRowDividerBackground())
    }
}

/// Toque com leve esmaecimento (cartões, segmentos e botões flutuantes).
struct PressDimStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// Linha de lista tocável sem a seta do sistema: o fundo fica cinza névoa enquanto o dedo está nela.
struct RowPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .background(configuration.isPressed ? Color.orvyaSoft : Color.clear)
    }
}

extension Image {
    /// Ícone dos botões de ação dentro das páginas (+, editar, "…", copiar, setas, remover, limpar...) no mesmo tamanho
    /// dos ícones das pílulas do cabeçalho: corpo de texto em escala grande, como os itens da barra do iOS (decisão do
    /// dono do produto em 30/11/2026). Acompanha o Dynamic Type.
    func orvyaActionIcon() -> some View {
        font(.orvya(.body))
            .imageScale(.large)
    }
}

/// Fechar ou cancelar uma folha: o X à esquerda da barra (como no Astrea e nas folhas do iOS 26, onde vira o círculo de
/// vidro), com o texto antigo ("Cancelar", "Fechar") como rótulo de acessibilidade.
struct SheetCloseButton: View {
    let label: String
    let action: () -> Void

    init(_ label: String, action: @escaping () -> Void) {
        self.label = label
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .fontWeight(.semibold)
        }
        .accessibilityLabel(label)
    }
}

extension View {
    /// Protege a folha com alterações não salvas: o arrastar para baixo fica bloqueado enquanto há mudanças (ou enquanto
    /// salva) e o X pergunta antes de descartar. Cada formulário liga `isPresented` ao X:
    /// `SheetCloseButton("Cancelar") { if dirty { confirmDiscard = true } else { dismiss() } }`.
    func orvyaDiscardGuard(isDirty: Bool, isBusy: Bool = false, isPresented: Binding<Bool>,
                           discard: @escaping () -> Void) -> some View {
        confirmationDialog("Descartar alterações?", isPresented: isPresented, titleVisibility: .visible) {
            Button("Descartar", role: .destructive, action: discard)
            Button("Continuar editando", role: .cancel) {}
        } message: {
            Text("As informações preenchidas serão perdidas.")
        }
        .interactiveDismissDisabled(isDirty || isBusy)
    }
}

/// Retrato dos campos de um formulário para saber se houve mudança: guarda o primeiro valor depois que o formulário fica
/// pronto (carregado ou pré-preenchido) e compara com o atual. Antes de pronto, nada conta como alteração. Guarda o
/// retrato sem o tipo (o `Snapshot` privado de cada formulário), para o `@State var baseline` poder ser interno e não
/// tornar privado o inicializador automático das telas que não declaram um.
struct FormBaseline {
    private var value: (any Equatable)?

    init() {}

    /// Guarda o retrato atual como ponto de partida (uma vez; `force` para refazer depois de salvar ou recarregar).
    mutating func capture<Value: Equatable>(_ current: Value, force: Bool = false) {
        if value == nil || force { value = current }
    }

    func isDirty<Value: Equatable>(_ current: Value) -> Bool {
        guard let value = value as? Value else { return false }
        return value != current
    }
}

/// Botão redondo de cabeçalho que não fica na barra do sistema (ex.: o X da folha de ações), no mesmo layout dos botões
/// da barra: no iOS 26, o círculo de vidro do sistema; antes dele, o círculo cinza dos botões de fechar do iOS.
struct HeaderCircleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.orvya(.body, weight: .semibold))
            .foregroundStyle(Color.orvyaInk)
            .frame(width: 36, height: 36)
            .background(Color.orvyaSoft, in: Circle())
            .frame(width: 44, height: 44)
            .contentShape(Circle())
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

extension View {
    /// Aplica o botão redondo de cabeçalho (`HeaderCircleButtonStyle`; no iOS 26, o vidro do sistema).
    @ViewBuilder func orvyaHeaderCircle() -> some View {
        if #available(iOS 26.0, *) {
            buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .controlSize(.large)
        } else {
            buttonStyle(HeaderCircleButtonStyle())
        }
    }
}

/// Campo de adicionar (anexos, itens, pessoas, telefones, partes...): desenhado como os campos preenchidos dos
/// formulários, em cinza névoa e cantos suaves, com o ícone em cinza e o texto em cinza escuro, sem o azul de link
/// (decisão do dono do produto em 30/11/2026). Vale para `Button` e `Menu` (o rótulo de um `Menu` segue o estilo de botão).
struct AddFieldButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(AddFieldLabelStyle())
            .font(.orvya(.body))
            .foregroundStyle(Color.orvyaInk)
            .lineLimit(2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .orvyaFieldBackground()
            .contentShape(RoundedRectangle(cornerRadius: OrvyaRadius.control, style: .continuous))
            .opacity(configuration.isPressed ? 0.7 : (isEnabled ? 1 : 0.5))
    }
}

/// Ícone em cinza numa coluna de 24 pt e o texto ao lado, dentro do campo de adicionar.
private struct AddFieldLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 12) {
            configuration.icon
                .foregroundStyle(Color.orvyaIcon)
                .frame(width: 24)
            configuration.title
                .foregroundStyle(Color.orvyaInk)
        }
    }
}

extension View {
    /// Campo de adicionar (`AddFieldButtonStyle`). Dentro de listas e formulários, a linha perde o fundo e a divisória
    /// para o campo cinza aparecer sozinho, como os demais campos; fora delas, os modificadores de linha não fazem nada.
    func orvyaAddField() -> some View {
        buttonStyle(AddFieldButtonStyle())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
}
