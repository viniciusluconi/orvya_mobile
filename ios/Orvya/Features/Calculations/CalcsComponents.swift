import OrvyaKit
import SwiftUI

// Componentes do grupo Cálculos e Relatórios: campos de número no formato brasileiro, datas civis (`LocalDate`),
// competência, seleção múltipla, selos de situação, barra de ações fixa embaixo e formatação dos números da Fábrica.

// MARK: - Números

/// Número decimal digitado no formato brasileiro ("1.234,56"), guardado como o texto da API ("1234.56").
struct CalcsDecimalField: View {
    let label: String
    @Binding var value: String?
    var money = true
    var allowNegative = false
    var placeholder: String?
    var help: String?
    var identifier: String?
    @State private var text = ""
    @State private var invalid = false
    @FocusState private var focused: Bool

    init(_ label: String, value: Binding<String?>, money: Bool = true, allowNegative: Bool = false, placeholder: String? = nil,
         help: String? = nil, identifier: String? = nil) {
        self.label = label
        _value = value
        self.money = money
        self.allowNegative = allowNegative
        self.placeholder = placeholder
        self.help = help
        self.identifier = identifier
    }

    var body: some View {
        OFieldFrame(label: label, help: help, error: errorText, isFocused: focused) {
            HStack(spacing: 6) {
                if money { Text("R$").font(.oCallout).foregroundStyle(Color.oTextMuted) }
                TextField(placeholder ?? (money ? "0,00" : "0"), text: $text)
                    .font(.oCallout)
                    .monospacedDigit()
                    .keyboardType(allowNegative ? .numbersAndPunctuation : .decimalPad)
                    .focused($focused)
                    .accessibilityLabel(label)
                    .accessibilityIdentifier(identifier ?? "")
            }
        }
        .onAppear { text = CalcDecimal.inputText(value, money: money) }
        .onChange(of: text) { _, newText in apply(newText) }
        .onChange(of: value) { _, newValue in
            if !Self.same(CalcDecimal.parseInput(text, allowNegative: allowNegative), newValue) {
                text = CalcDecimal.inputText(newValue, money: money)
            }
        }
    }

    private var errorText: String? {
        guard invalid else { return nil }
        return allowNegative ? "Use números, vírgula e o sinal de menos." : "Use números e vírgula."
    }

    private func apply(_ newText: String) {
        if newText.trimmingCharacters(in: .whitespaces).isEmpty {
            invalid = false
            if value != nil { value = nil }
            return
        }
        if let parsed = CalcDecimal.parseInput(newText, allowNegative: allowNegative) {
            invalid = false
            if !Self.same(parsed, value) { value = parsed }
        } else {
            invalid = true
        }
    }

    /// Mesmo número ("1000" e "1000.00"), para não marcar alteração só pela formatação.
    static func same(_ a: String?, _ b: String?) -> Bool {
        guard let a, let b else { return a == nil && b == nil }
        let posix = Locale(identifier: "en_US_POSIX")
        guard let x = Decimal(string: a, locale: posix), let y = Decimal(string: b, locale: posix) else { return a == b }
        return x == y
    }
}

/// Número inteiro opcional (dependentes, prazo em meses, ano, anos/meses/dias).
struct CalcsIntegerField: View {
    let label: String
    @Binding var value: Int?
    var placeholder = "0"
    var help: String?
    @State private var text = ""
    @FocusState private var focused: Bool

    init(_ label: String, value: Binding<Int?>, placeholder: String = "0", help: String? = nil) {
        self.label = label
        _value = value
        self.placeholder = placeholder
        self.help = help
    }

    var body: some View {
        OFieldFrame(label: label, help: help, isFocused: focused) {
            TextField(placeholder, text: $text)
                .font(.oCallout)
                .monospacedDigit()
                .keyboardType(.numberPad)
                .focused($focused)
                .accessibilityLabel(label)
        }
        .onAppear { text = value.map(String.init) ?? "" }
        .onChange(of: text) { _, t in
            // Até 9 dígitos: com mais, as contas em dias (anos × 360) estourariam o Int.
            let digits = String(t.filter(\.isNumber).prefix(9))
            if digits != t { text = digits; return }
            let v = Int(digits)
            if v != value { value = v }
        }
        .onChange(of: value) { _, v in
            if Int(text) != v { text = v.map(String.init) ?? "" }
        }
    }
}

// MARK: - Datas civis

/// Data obrigatória (`LocalDate`) no campo de data do app.
struct CalcsDateField: View {
    let label: String
    @Binding var date: LocalDate

    init(_ label: String, date: Binding<LocalDate>) {
        self.label = label
        _date = date
    }

    var body: some View {
        ODateField(label, date: Binding(get: { date.localDate }, set: { date = LocalDate($0) }))
    }
}

/// Data opcional (`LocalDate?`): "Definir" quando vazia, com limpar.
struct CalcsOptionalDateField: View {
    let label: String
    @Binding var date: LocalDate?
    var placeholder = "Definir"

    init(_ label: String, date: Binding<LocalDate?>, placeholder: String = "Definir") {
        self.label = label
        _date = date
        self.placeholder = placeholder
    }

    var body: some View {
        OOptionalDateField(label, date: Binding(get: { date?.localDate }, set: { date = $0.map { LocalDate($0) } }), placeholder: placeholder)
    }
}

/// Competência "AAAA-MM" digitada como "MM/AAAA".
struct CalcsMonthField: View {
    let label: String
    @Binding var value: String
    var help: String?
    @State private var text = ""
    @FocusState private var focused: Bool

    init(_ label: String, value: Binding<String>, help: String? = nil) {
        self.label = label
        _value = value
        self.help = help
    }

    var body: some View {
        OFieldFrame(label: label, help: help, isFocused: focused) {
            HStack(spacing: 8) {
                IconView(.calendar, size: 16).foregroundStyle(Color.oTextMuted)
                TextField("MM/AAAA", text: $text)
                    .font(.oCallout)
                    .monospacedDigit()
                    .keyboardType(.numbersAndPunctuation)
                    .focused($focused)
                    .accessibilityLabel(label)
            }
        }
        .onAppear { text = CalcsFmt.ym(value) == "—" ? "" : CalcsFmt.ym(value) }
        .onChange(of: text) { _, raw in
            let clean = String(raw.filter { $0.isNumber || $0 == "/" }.prefix(7))
            if clean != raw { text = clean; return }
            let p = clean.split(separator: "/")
            if p.count == 2, p[0].count == 2, p[1].count == 4, let m = Int(p[0]), (1...12).contains(m) {
                value = "\(p[1])-\(p[0])"
            }
        }
        .onChange(of: value) { _, newValue in
            let shown = CalcsFmt.ym(newValue)
            if shown != "—", shown != text { text = shown }
        }
    }
}

// MARK: - Seleções

/// Opções da Fábrica com a primeira opção "vazia" (padrão da Fábrica, todos).
func calcsOptionalOptions(_ options: [RgpsOption], none: String) -> [(String?, String)] {
    [(nil, none)] + options.map { (Optional($0.value), $0.label) }
}

func calcsOptions(_ options: [RgpsOption]) -> [(String, String)] {
    options.map { ($0.value, $0.label) }
}

/// Seleção múltipla numa folha própria (tipos, pessoas, decretos, contas).
struct CalcsMultiSelectField: View {
    let label: String
    let options: [RgpsOption]
    @Binding var selection: [String]
    var allLabel = "Todos"
    @State private var showSheet = false

    init(_ label: String, options: [RgpsOption], selection: Binding<[String]>, allLabel: String = "Todos") {
        self.label = label
        self.options = options
        _selection = selection
        self.allLabel = allLabel
    }

    var body: some View {
        OFieldFrame(label: label) {
            Button { showSheet = true } label: {
                HStack {
                    Text(summary)
                        .font(.oCallout)
                        .foregroundStyle(selection.isEmpty ? Color.oTextSubtle : Color.oText)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if !selection.isEmpty { OCounter(value: selection.count) }
                    IconView(.angleDown, size: 16).foregroundStyle(Color.oTextMuted)
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
            .accessibilityValue(summary)
        }
        .sheet(isPresented: $showSheet) {
            CalcsMultiSelectSheet(title: label, options: options, selection: $selection)
                .presentationDetents([.medium, .large])
        }
    }

    private var summary: String {
        if selection.isEmpty { return allLabel }
        if selection.count == 1 { return options.first { $0.value == selection[0] }?.label ?? "1 selecionado" }
        return "\(selection.count) selecionados"
    }
}

private struct CalcsMultiSelectSheet: View {
    let title: String
    let options: [RgpsOption]
    @Binding var selection: [String]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(options) { option in
                let on = selection.contains(option.value)
                Button {
                    if let i = selection.firstIndex(of: option.value) { selection.remove(at: i) } else { selection.append(option.value) }
                } label: {
                    HStack(spacing: OSpace.md) {
                        Text(option.label).font(.oCallout).foregroundStyle(Color.oText)
                        Spacer()
                        if on { IconView(.check, size: 16).foregroundStyle(Color.oPrimary) }
                    }
                    .frame(minHeight: 40)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .listRowBackground(Color.oSurface)
                .listRowSeparatorTint(Color.oBorderSubtle)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color.oCanvas)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    OCloseButton { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Limpar") { selection = [] }.disabled(selection.isEmpty)
                }
            }
        }
    }
}

// MARK: - Selos e avisos

/// Selo de situação dos cálculos (atualização judicial ou Fábrica).
struct CalcsStatusBadge: View {
    let status: String
    var rgps = false

    var body: some View {
        OBadge(label, tone: tone)
    }

    private var label: String {
        rgps ? (RgpsCatalogLabels.statusLabels[status] ?? status) : (CalcCatalog.statusLabels[status] ?? status)
    }

    private var tone: OTone {
        switch status {
        case "COMPUTED": .success
        case "STALE": .warning
        case "QUEUED", "RUNNING": .primary
        case "FAILED": .danger
        default: .neutral
        }
    }
}

/// Erros do envelope (`fieldErrors`) e do motor, como o aviso "Confira os dados do cálculo" do web.
struct CalcsErrorsBanner: View {
    let error: APIError?

    var body: some View {
        if let error {
            let lines = error.fieldMessages.sorted { $0.key < $1.key }.map(\.value)
            OBanner(lines.isEmpty ? error.userMessage : lines.prefix(12).map { "• \($0)" }.joined(separator: "\n"),
                    title: lines.isEmpty ? nil : "Confira os dados do cálculo", tone: .danger)
                .accessibilityIdentifier("calculations.erros")
        }
    }
}

/// Plano sem a função (o mesmo estado do 403 `FEATURE_DISABLED`).
struct CalcsPlanUnavailable: View {
    var message = "Esta função não está incluída no plano do escritório."

    var body: some View {
        OEmptyState(icon: .lock, title: "Indisponível no seu plano", message: message)
            .oScreenBackground()
            .accessibilityIdentifier("state.plan")
    }
}

// MARK: - Linhas e barras

/// Par rótulo/valor em uma linha (resumos, totais e resultados), com o valor em algarismos alinhados.
struct CalcsValueRow: View {
    let label: String
    let value: String
    var emphasis = false
    var valueColor: Color = .oText

    init(_ label: String, _ value: String, emphasis: Bool = false, valueColor: Color = .oText) {
        self.label = label
        self.value = value
        self.emphasis = emphasis
        self.valueColor = valueColor
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: OSpace.md) {
            Text(label)
                .font(emphasis ? .oSubheadlineMedium : .oSubheadline)
                .foregroundStyle(emphasis ? Color.oText : Color.oTextMuted)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: OSpace.sm)
            Text(value)
                .font(emphasis ? .inter(15, .semibold) : .oCallout)
                .monospacedDigit()
                .foregroundStyle(valueColor)
                .multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}

/// Barra fixa embaixo com as ações principais (Salvar rascunho / Salvar e calcular), como o rodapé do web.
struct CalcsBottomBar<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            ODivider()
            HStack(spacing: OSpace.md) { content() }
                .padding(.horizontal, OSpace.page)
                .padding(.vertical, OSpace.md)
                .oReadableWidth(640)
        }
        .background(Color.oSurface.ignoresSafeArea(edges: .bottom))
    }
}

/// Ação rápida dos detalhes: ícone num círculo de 44 pt com contorno fino e o rótulo embaixo.
struct CalcsQuickAction: View {
    let title: String
    let icon: OIcon
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                IconView(icon, size: 20)
                    .foregroundStyle(Color.oText)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(Color.oSurface))
                    .overlay(Circle().strokeBorder(Color.oBorderSubtle, lineWidth: 1))
                Text(title).font(.oCaption).foregroundStyle(Color.oText).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(minWidth: 64)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

/// Folha de compartilhamento de arquivos baixados (PDFs em lote, segmentos).
struct CalcsShareSheet: View {
    let urls: [URL]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(urls, id: \.self) { url in
                ShareLink(item: url) {
                    HStack(spacing: OSpace.md) {
                        IconView(url.pathExtension.lowercased() == "zip" ? .fileZipper : .filePdf, size: 16).foregroundStyle(Color.oTextMuted)
                        Text(url.lastPathComponent).font(.oCallout).foregroundStyle(Color.oText).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        IconView(.shareAlt, size: 16).foregroundStyle(Color.oPrimary)
                    }
                    .frame(minHeight: 44)
                }
                .listRowBackground(Color.oSurface)
                .listRowSeparatorTint(Color.oBorderSubtle)
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color.oCanvas)
            .navigationTitle(urls.count == 1 ? "Arquivo pronto" : "\(urls.count) arquivos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { OCloseButton { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Formatação

/// Números da Fábrica de Cálculos (que usa números JSON) e competências.
enum CalcsFmt {
    static func brl(_ v: Double?) -> String {
        guard let v else { return "—" }
        return BR.money(Decimal(string: CalcDecimal.fromDouble(v), locale: Locale(identifier: "en_US_POSIX")) ?? Decimal(v))
    }

    static func brl(_ v: JSONValue?) -> String {
        switch v {
        case let .number(n)?: brl(n)
        case let .string(s)?: BR.money(s)
        default: "—"
        }
    }

    static func number(_ v: Double?, digits: Int = 2) -> String {
        guard let v, v.isFinite else { return "—" }
        let f = NumberFormatter()
        f.locale = BR.locale
        f.numberStyle = .decimal
        f.minimumFractionDigits = digits
        f.maximumFractionDigits = digits
        return f.string(from: NSNumber(value: v)) ?? "—"
    }

    static func ym(_ s: String?) -> String {
        guard let s, s.count >= 7 else { return "—" }
        return CalcFormat.month(String(s.prefix(7)))
    }

    static func date(_ s: String?) -> String {
        guard let s, let d = LocalDate(iso: s) else { return "—" }
        return CalcFormat.date(d)
    }

    /// "3 anos, 2 meses e 1 dia (1.141 dias)".
    static func duration(_ days: Int?) -> String {
        guard let days else { return "—" }
        return "\(RgpsTime.formatDuration(days, full: true)) (\(BR.integer(days)) dias)"
    }
}

extension CalcOffsetPage {
    /// Página por deslocamento adaptada ao `PagedLoader` (o cursor é o próximo deslocamento).
    func calcsCursorPage<U: Decodable & Sendable>(_ transform: (T) -> U) -> Page<U> {
        Page(items: items.map(transform), nextCursor: hasMore ? String(nextOffset) : nil, total: total)
    }
}

/// Dois campos lado a lado em tela larga e um embaixo do outro no iPhone (datas não cabem pela metade).
struct CalcsAdaptiveRow<Content: View>: View {
    @ViewBuilder var content: () -> Content
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        let layout = sizeClass == .regular
            ? AnyLayout(HStackLayout(alignment: .top, spacing: OSpace.md))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: OSpace.md))
        layout { content() }
    }
}
