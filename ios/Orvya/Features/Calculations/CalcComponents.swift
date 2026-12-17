import OrvyaKit
import SwiftUI

// Componentes do grupo Cálculos / IA / Relatórios / Painéis (campos de data opcional, número decimal, seleção múltipla,
// porteira do plano e páginas por deslocamento).

/// Data opcional: "Definir" quando vazia; seletor nativo e "limpar" quando preenchida.
struct CalcDateField: View {
    let title: String
    @Binding var date: LocalDate?
    var allowsClear = true
    var identifier: String?

    var body: some View {
        if let current = date {
            HStack {
                DatePicker(title, selection: Binding(get: { current.localDate }, set: { date = LocalDate($0) }), displayedComponents: .date)
                    .accessibilityIdentifier(identifier ?? title)
                if allowsClear {
                    Button {
                        date = nil
                    } label: {
                        // Área de toque de 44 pt (o ícone sozinho tinha uns 22).
                        Image(systemName: "xmark.circle.fill").orvyaActionIcon()
                            .foregroundStyle(.secondary)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Limpar \(title)")
                }
            }
        } else {
            Button {
                date = CalcDates.todaySP()
            } label: {
                LabeledContent(title) { Text("Definir").foregroundStyle(Color.brandPrimary) }
            }
            .foregroundStyle(Color.orvyaInk)
            .accessibilityIdentifier(identifier ?? title)
        }
    }
}

/// Data obrigatória (sempre preenchida).
struct CalcRequiredDateField: View {
    let title: String
    @Binding var date: LocalDate
    var identifier: String?

    var body: some View {
        DatePicker(title, selection: Binding(get: { date.localDate }, set: { date = LocalDate($0) }), displayedComponents: .date)
            .accessibilityIdentifier(identifier ?? title)
    }
}


/// Número decimal digitado no formato brasileiro ("1.234,56"), guardado como texto da API ("1234.56").
struct CalcDecimalField: View {
    let title: String
    @Binding var value: String?
    var money = true
    var allowNegative = false
    var prompt: String?
    var identifier: String?

    @State private var text = ""
    @State private var invalid = false

    init(_ title: String, value: Binding<String?>, money: Bool = true, allowNegative: Bool = false, prompt: String? = nil, identifier: String? = nil) {
        self.title = title
        _value = value
        self.money = money
        self.allowNegative = allowNegative
        self.prompt = prompt
        self.identifier = identifier
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            LabeledContent(title) {
                TextField(prompt ?? (money ? "0,00" : "0"), text: $text)
                    .multilineTextAlignment(.trailing)
                    .keyboardType(allowNegative ? .numbersAndPunctuation : .decimalPad)
                    .accessibilityLabel(title)
                    .accessibilityIdentifier(identifier ?? title)
            }
            if invalid { FieldErrorText(message: allowNegative ? "Use números, vírgula e o sinal de menos." : "Use números e vírgula.") }
        }
        .onAppear { text = CalcDecimal.inputText(value, money: money) }
        .onChange(of: text) { _, newText in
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
        .onChange(of: value) { _, newValue in
            if !Self.same(CalcDecimal.parseInput(text, allowNegative: allowNegative), newValue) {
                text = CalcDecimal.inputText(newValue, money: money)
            }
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

/// Número inteiro opcional (dependentes, prazo em meses, ano).
struct CalcIntegerField: View {
    let title: String
    @Binding var value: Int?
    var prompt = "0"

    @State private var text = ""

    init(_ title: String, value: Binding<Int?>, prompt: String = "0") {
        self.title = title
        _value = value
        self.prompt = prompt
    }

    var body: some View {
        LabeledContent(title) {
            TextField(prompt, text: $text)
                .multilineTextAlignment(.trailing)
                .keyboardType(.numberPad)
                .accessibilityLabel(title)
        }
        .onAppear { text = value.map(String.init) ?? "" }
        .onChange(of: text) { _, t in
            // Até 9 dígitos, como no Android: com mais, as contas em dias (anos × 360) estouravam o Int.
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

/// Opção de um seletor com valor opcional ("Padrão da Fábrica", "Todos").
struct CalcOptionalPicker: View {
    let title: String
    let options: [RgpsOption]
    @Binding var selection: String?
    var noneLabel = "Padrão da Fábrica"

    var body: some View {
        Picker(title, selection: Binding(get: { selection ?? "" }, set: { selection = $0.isEmpty ? nil : $0 })) {
            Text(noneLabel).tag("")
            ForEach(options) { o in Text(o.label).tag(o.value) }
        }
    }
}

/// Seleção múltipla em lista própria (tipos, perfis, pessoas, contas).
struct CalcMultiSelect: View {
    let title: String
    let options: [RgpsOption]
    @Binding var selection: [String]

    var body: some View {
        NavigationLink {
            List {
                Group {
                    ForEach(options) { o in
                        Button {
                            if let i = selection.firstIndex(of: o.value) { selection.remove(at: i) } else { selection.append(o.value) }
                        } label: {
                            HStack {
                                Text(o.label).foregroundStyle(Color.orvyaInk)
                                Spacer()
                                if selection.contains(o.value) { Image(systemName: "checkmark").foregroundStyle(Color.brandPrimary) }
                            }
                        }
                        .accessibilityAddTraits(selection.contains(o.value) ? .isSelected : [])
                    }
                }
                .orvyaRowDividers()
            }
            .orvyaCanvas()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !selection.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) { Group { Button("Limpar") { selection = [] } }.orvyaHeaderTint() }
                }
            }
        } label: {
            LabeledContent(title) {
                Text(summary).foregroundStyle(selection.isEmpty ? Color.secondary : Color.orvyaInk).lineLimit(1)
            }
        }
    }

    private var summary: String {
        if selection.isEmpty { return "Todos" }
        if selection.count == 1 { return options.first { $0.value == selection[0] }?.label ?? "1 selecionado" }
        return "\(selection.count) selecionados"
    }
}

/// Seleção múltipla com busca no servidor (`/suggest`), guardando os rótulos escolhidos.
struct CalcMultiEntityPicker: View {
    let title: String
    let type: SuggestType
    @Binding var ids: [String]
    @Binding var labels: [String: String]

    @State private var adding = false

    init(_ title: String, type: SuggestType, ids: Binding<[String]>, labels: Binding<[String: String]>) {
        self.title = title
        self.type = type
        _ids = ids
        _labels = labels
    }

    var body: some View {
        Section(title) {
            ForEach(ids, id: \.self) { id in
                Text(labels["\(type.rawValue):\(id)"] ?? "Selecionado")
                    .swipeActions {
                        Button(role: .destructive) { ids.removeAll { $0 == id } } label: { Label("Remover", systemImage: OrvyaIcon.delete) }
                    }
            }
            Button {
                adding = true
            } label: {
                Label(ids.isEmpty ? "Adicionar" : "Adicionar outro", systemImage: "plus")
            }
            .orvyaAddField()
        }
        .sheet(isPresented: $adding) {
            NavigationStack {
                SuggestSearchList(type: type, title: title) { option in
                    labels["\(type.rawValue):\(option.id)"] = option.label
                    if !ids.contains(option.id) { ids.append(option.id) }
                    adding = false
                }
                .toolbar { ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Cancelar") { adding = false } }.orvyaHeaderTint() } }
            }
        }
    }
}

/// Plano sem a função: o mesmo estado do 403 `FEATURE_DISABLED`.
struct CalcPlanUnavailable: View {
    var message = "Esta função não está incluída no plano do escritório."

    var body: some View {
        OrvyaUnavailableView {
            Label("Indisponível no seu plano", systemImage: "lock")
        } description: {
            Text(message)
        }
        .accessibilityIdentifier("state.plan")
    }
}

/// Página por deslocamento (`{items, total, offset}`) adaptada ao `PagedLoader` (o cursor é o próximo deslocamento).
extension CalcOffsetPage {
    var asCursorPage: Page<T> { Page(items: items, nextCursor: hasMore ? String(nextOffset) : nil, total: total) }
}

/// Selo de situação dos cálculos.
struct CalcStatusBadge: View {
    let status: String
    var rgps = false

    var body: some View {
        StatusBadge(text: rgps ? (RgpsCatalogLabels.statusLabels[status] ?? status) : (CalcCatalog.statusLabels[status] ?? status), tone: tone)
    }

    private var tone: StatusTone {
        switch status {
        case "COMPUTED": .success
        case "STALE": .warning
        case "QUEUED", "RUNNING": .info
        case "FAILED": .danger
        default: .neutral
        }
    }
}

/// Erros de campo/motor como lista (banner do topo dos editores).
struct CalcErrorsBanner: View {
    let error: APIError?

    var body: some View {
        if let error {
            let lines = error.fieldMessages.sorted { $0.key < $1.key }.map(\.value)
            VStack(alignment: .leading, spacing: 4) {
                Label(lines.isEmpty ? error.userMessage : "Confira os dados do cálculo", systemImage: "exclamationmark.triangle")
                    .font(.orvya(.subheadline, weight: .semibold))
                ForEach(Array(lines.prefix(12).enumerated()), id: \.offset) { _, line in
                    Text("• \(line)").font(.orvya(.footnote))
                }
            }
            .foregroundStyle(Color.statusDanger)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(Color.statusDanger.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("calculations.erros")
        }
    }
}

/// Valor monetário de número JSON da Fábrica (que usa números, não texto).
enum CalcMoney {
    static func brl(_ v: Double?) -> String {
        guard let v else { return "—" }
        return BR.money(Decimal(string: CalcDecimal.fromDouble(v), locale: Locale(identifier: "en_US_POSIX")) ?? Decimal(v))
    }

    static func brl(_ v: JSONValue?) -> String {
        switch v {
        case let .number(n): brl(n)
        case let .string(s): BR.money(s)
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
}
