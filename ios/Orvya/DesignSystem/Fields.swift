import OrvyaKit
import SwiftUI

// Campos do web (shadcn/input, field): rótulo acima em 14 pt médio, caixa de 44 pt com borda #CCCCCC e raio 8, foco
// com o anel azul, erro em vermelho embaixo.

/// Moldura comum dos campos: rótulo, conteúdo, ajuda e erro.
struct OFieldFrame<Content: View>: View {
    var label: String?
    var required = false
    var help: String?
    var error: String?
    var isFocused = false
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let label {
                HStack(spacing: 2) {
                    Text(label).font(.oSubheadlineMedium).foregroundStyle(Color.oText)
                    if required { Text("*").font(.oSubheadlineMedium).foregroundStyle(Color.oDanger).accessibilityHidden(true) }
                }
            }
            content()
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(Color.oSurface, in: RoundedRectangle(cornerRadius: ORadius.control, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: ORadius.control, style: .continuous)
                        .strokeBorder(borderColor, lineWidth: isFocused || error != nil ? 1.5 : 1)
                )
            if let error {
                Text(error).font(.oFootnote).foregroundStyle(Color.oDanger).fixedSize(horizontal: false, vertical: true)
            } else if let help {
                Text(help).font(.oFootnote).foregroundStyle(Color.oTextMuted).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var borderColor: Color {
        if error != nil { return .oDanger }
        return isFocused ? .oPrimary : .oBorder
    }
}

/// Campo de texto de uma linha.
struct OTextField: View {
    let label: String?
    @Binding var text: String
    var placeholder = ""
    var required = false
    var help: String?
    var error: String?
    var keyboard: UIKeyboardType = .default
    var contentType: UITextContentType?
    var autocapitalization: TextInputAutocapitalization = .sentences
    var identifier: String?
    var leadingIcon: OIcon?
    @FocusState private var focused: Bool

    init(_ label: String?, text: Binding<String>, placeholder: String = "", required: Bool = false, help: String? = nil,
         error: String? = nil, keyboard: UIKeyboardType = .default, contentType: UITextContentType? = nil,
         autocapitalization: TextInputAutocapitalization = .sentences, identifier: String? = nil, leadingIcon: OIcon? = nil) {
        self.label = label
        _text = text
        self.placeholder = placeholder
        self.required = required
        self.help = help
        self.error = error
        self.keyboard = keyboard
        self.contentType = contentType
        self.autocapitalization = autocapitalization
        self.identifier = identifier
        self.leadingIcon = leadingIcon
    }

    var body: some View {
        OFieldFrame(label: label, required: required, help: help, error: error, isFocused: focused) {
            HStack(spacing: 8) {
                if let leadingIcon { IconView(leadingIcon, size: 16).foregroundStyle(Color.oTextMuted) }
                TextField(placeholder, text: $text)
                    .font(.oCallout)
                    .foregroundStyle(Color.oText)
                    .keyboardType(keyboard)
                    .textContentType(contentType)
                    .textInputAutocapitalization(autocapitalization)
                    .autocorrectionDisabled(keyboard == .emailAddress || contentType != nil)
                    .focused($focused)
                    .accessibilityLabel(label ?? placeholder)
                    .accessibilityIdentifier(identifier ?? "")
                if focused, !text.isEmpty {
                    Button { text = "" } label: { IconView(.timesCircle, size: 16).foregroundStyle(Color.oTextSubtle) }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Limpar")
                }
            }
        }
    }
}

/// Senha, com mostrar/ocultar.
struct OSecureField: View {
    let label: String?
    @Binding var text: String
    var placeholder = ""
    var error: String?
    var contentType: UITextContentType = .password
    var identifier: String?
    @State private var reveal = false
    @FocusState private var focused: Bool

    init(_ label: String?, text: Binding<String>, placeholder: String = "", error: String? = nil,
         contentType: UITextContentType = .password, identifier: String? = nil) {
        self.label = label
        _text = text
        self.placeholder = placeholder
        self.error = error
        self.contentType = contentType
        self.identifier = identifier
    }

    var body: some View {
        OFieldFrame(label: label, error: error, isFocused: focused) {
            HStack(spacing: 8) {
                Group {
                    if reveal {
                        TextField(placeholder, text: $text)
                    } else {
                        SecureField(placeholder, text: $text)
                    }
                }
                .font(.oCallout)
                .textContentType(contentType)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focused)
                .accessibilityLabel(label ?? placeholder)
                .accessibilityIdentifier(identifier ?? "")
                Button { reveal.toggle() } label: {
                    IconView(reveal ? .eyeSlash : .eye, size: 17).foregroundStyle(Color.oTextMuted)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(reveal ? "Ocultar senha" : "Mostrar senha")
            }
        }
    }
}

/// Texto em várias linhas.
struct OTextArea: View {
    let label: String?
    @Binding var text: String
    var placeholder = ""
    var minHeight: CGFloat = 96
    var error: String?
    var identifier: String?
    @FocusState private var focused: Bool

    init(_ label: String?, text: Binding<String>, placeholder: String = "", minHeight: CGFloat = 96, error: String? = nil, identifier: String? = nil) {
        self.label = label
        _text = text
        self.placeholder = placeholder
        self.minHeight = minHeight
        self.error = error
        self.identifier = identifier
    }

    var body: some View {
        OFieldFrame(label: label, error: error, isFocused: focused) {
            TextField(placeholder, text: $text, axis: .vertical)
                .font(.oCallout)
                .lineLimit(4...)
                .focused($focused)
                .padding(.vertical, 10)
                .frame(minHeight: minHeight, alignment: .topLeading)
                .accessibilityLabel(label ?? placeholder)
                .accessibilityIdentifier(identifier ?? "")
        }
    }
}

/// Seleção de uma opção (o `Select` do web), aberta num menu nativo.
struct OSelectField<Value: Hashable>: View {
    let label: String?
    @Binding var selection: Value
    let options: [(Value, String)]
    var required = false
    var error: String?
    var placeholder = "Selecione"

    init(_ label: String?, selection: Binding<Value>, options: [(Value, String)], required: Bool = false,
         error: String? = nil, placeholder: String = "Selecione") {
        self.label = label
        _selection = selection
        self.options = options
        self.required = required
        self.error = error
        self.placeholder = placeholder
    }

    var body: some View {
        OFieldFrame(label: label, required: required, error: error) {
            Menu {
                Picker(label ?? "", selection: $selection) {
                    ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                        Text(option.1).tag(option.0)
                    }
                }
            } label: {
                HStack {
                    Text(current ?? placeholder)
                        .font(.oCallout)
                        .foregroundStyle(current == nil ? Color.oTextSubtle : Color.oText)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    IconView(.angleDown, size: 16).foregroundStyle(Color.oTextMuted)
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityLabel(label ?? placeholder)
            .accessibilityValue(current ?? "")
        }
    }

    private var current: String? { options.first { $0.0 == selection }?.1 }
}

/// Data (e hora opcional) num campo do mesmo desenho, com o seletor nativo do iOS.
struct ODateField: View {
    let label: String?
    @Binding var date: Date
    var components: DatePickerComponents = [.date]
    var required = false
    var error: String?

    init(_ label: String?, date: Binding<Date>, components: DatePickerComponents = [.date], required: Bool = false, error: String? = nil) {
        self.label = label
        _date = date
        self.components = components
        self.required = required
        self.error = error
    }

    var body: some View {
        OFieldFrame(label: label, required: required, error: error) {
            HStack {
                IconView(components.contains(.date) ? .calendar : .clock, size: 16).foregroundStyle(Color.oTextMuted)
                DatePicker(label ?? "", selection: $date, displayedComponents: components)
                    .labelsHidden()
                    .environment(\.locale, BR.locale)
                Spacer(minLength: 0)
            }
        }
    }
}

/// Data opcional: "Sem data" com botão para definir e para limpar.
struct OOptionalDateField: View {
    let label: String?
    @Binding var date: Date?
    var components: DatePickerComponents = [.date]
    var placeholder = "Sem data"

    init(_ label: String?, date: Binding<Date?>, components: DatePickerComponents = [.date], placeholder: String = "Sem data") {
        self.label = label
        _date = date
        self.components = components
        self.placeholder = placeholder
    }

    var body: some View {
        OFieldFrame(label: label) {
            HStack {
                IconView(.calendar, size: 16).foregroundStyle(Color.oTextMuted)
                if let value = date {
                    DatePicker(label ?? "", selection: Binding(get: { value }, set: { date = $0 }), displayedComponents: components)
                        .labelsHidden()
                        .environment(\.locale, BR.locale)
                    Spacer(minLength: 0)
                    Button { date = nil } label: { IconView(.timesCircle, size: 16).foregroundStyle(Color.oTextSubtle) }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remover data")
                } else {
                    Button { date = Date() } label: {
                        Text(placeholder).font(.oCallout).foregroundStyle(Color.oTextSubtle).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

/// Valor em reais (texto com a máscara do web, guardado como "1234.56"). Mantém o sinal de valores negativos e, com
/// `allowsNegative`, mostra o botão de trocar o sinal (saldos). Acompanha mudanças do valor feitas fora do campo.
struct OMoneyField: View {
    let label: String?
    @Binding var value: String
    var required = false
    var error: String?
    var allowsNegative = false
    @State private var display = ""
    @State private var negative = false
    @State private var lastWritten: String?
    @FocusState private var focused: Bool

    init(_ label: String?, value: Binding<String>, required: Bool = false, error: String? = nil, allowsNegative: Bool = false) {
        self.label = label
        _value = value
        self.required = required
        self.error = error
        self.allowsNegative = allowsNegative
    }

    var body: some View {
        OFieldFrame(label: label, required: required, error: error, isFocused: focused) {
            HStack(spacing: 6) {
                if allowsNegative || negative {
                    Button {
                        negative.toggle()
                        write()
                    } label: {
                        Text(negative ? "−" : "+").font(.oCalloutMedium).foregroundStyle(negative ? Color.oDanger : Color.oTextMuted)
                            .frame(width: 24, height: 24)
                            .background(Color.oSubtle, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!allowsNegative)
                    .accessibilityLabel(negative ? "Valor negativo" : "Valor positivo")
                }
                Text("R$").font(.oCallout).foregroundStyle(Color.oTextMuted)
                TextField("0,00", text: $display)
                    .font(.oCallout)
                    .foregroundStyle(negative ? Color.oDanger : Color.oText)
                    .keyboardType(.numberPad)
                    .focused($focused)
                    .accessibilityLabel(label ?? "Valor")
                    .onChange(of: display) { _, new in
                        let formatted = Self.format(Self.amount(fromDigits: new))
                        if formatted != new {
                            display = formatted
                            return
                        }
                        write()
                    }
            }
        }
        .onAppear { sync(from: value) }
        .onChange(of: value) { _, new in
            if new != lastWritten { sync(from: new) }
        }
    }

    /// Valor vindo de fora (abertura, busca no tribunal, outro campo): atualiza o texto sem tratar como edição.
    private func sync(from raw: String) {
        let amount = Decimal(string: raw) ?? 0
        negative = amount < 0
        let formatted = Self.format(amount < 0 ? -amount : amount)
        lastWritten = raw
        display = formatted
    }

    private func write() {
        var amount = Self.amount(fromDigits: display)
        if negative { amount = -amount }
        let current = Decimal(string: value) ?? 0
        guard amount != current else { return }
        let text = BR.decimalString(amount)
        lastWritten = text
        value = text
    }

    private static func amount(fromDigits text: String) -> Decimal {
        let digits = text.filter(\.isNumber)
        return (Decimal(string: digits.isEmpty ? "0" : digits) ?? 0) / 100
    }

    private static func format(_ d: Decimal) -> String {
        let f = NumberFormatter()
        f.locale = BR.locale
        f.numberStyle = .decimal
        f.minimumFractionDigits = 2
        f.maximumFractionDigits = 2
        return f.string(from: d as NSDecimalNumber) ?? "0,00"
    }
}

/// Linha com interruptor (configurações e opções de formulário).
struct OToggleRow: View {
    let title: String
    var subtitle: String?
    @Binding var isOn: Bool
    var identifier: String?

    init(_ title: String, subtitle: String? = nil, isOn: Binding<Bool>, identifier: String? = nil) {
        self.title = title
        self.subtitle = subtitle
        _isOn = isOn
        self.identifier = identifier
    }

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.oCallout).foregroundStyle(Color.oText)
                if let subtitle { Text(subtitle).font(.oFootnote).foregroundStyle(Color.oTextMuted) }
            }
        }
        .tint(Color.oPrimary)
        .padding(.vertical, 6)
        .accessibilityIdentifier(identifier ?? "")
    }
}

/// Caixa de seleção do web (quadrado azul com o visto).
struct OCheckbox: View {
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        Button { isOn.toggle() } label: {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(isOn ? Color.oPrimary : Color.oSurface)
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .strokeBorder(isOn ? Color.oPrimary : Color.oBorder, lineWidth: 1.5)
                    if isOn { IconView(.check, size: 13).foregroundStyle(Color.oOnPrimary) }
                }
                .frame(width: 20, height: 20)
                Text(title).font(.oCallout).foregroundStyle(Color.oText).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
            .frame(minHeight: 36)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityLabel(title)
    }
}

/// Campo de busca das listas (o SearchBox do web: fundo cinza, lupa e limpar).
struct OSearchField: View {
    @Binding var text: String
    var placeholder = "Pesquisar"
    var identifier: String?
    var onSubmit: (() -> Void)?
    @FocusState private var focused: Bool

    init(text: Binding<String>, placeholder: String = "Pesquisar", identifier: String? = nil, onSubmit: (() -> Void)? = nil) {
        _text = text
        self.placeholder = placeholder
        self.identifier = identifier
        self.onSubmit = onSubmit
    }

    var body: some View {
        HStack(spacing: 8) {
            IconView(.search, size: 16).foregroundStyle(Color.oTextMuted)
            TextField(placeholder, text: $text)
                .font(.oCallout)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused($focused)
                .onSubmit { onSubmit?() }
                .accessibilityIdentifier(identifier ?? "")
            if !text.isEmpty {
                Button { text = ""; onSubmit?() } label: { IconView(.timesCircle, size: 16).foregroundStyle(Color.oTextSubtle) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Limpar pesquisa")
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
        .background(Color.oField, in: RoundedRectangle(cornerRadius: ORadius.control, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: ORadius.control, style: .continuous).strokeBorder(focused ? Color.oPrimary : Color.oBorderSubtle, lineWidth: 1))
    }
}
