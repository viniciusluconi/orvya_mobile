import OrvyaKit
import SwiftUI
import UniformTypeIdentifiers

/// Utilidades (RGPS): pesquisa de tempo especial (Fábrica de Cálculos) e ferramentas que rodam no aparelho — soma de
/// tempo, conversor especial, prescrição e intervalo, simuladores de tempo e de renda, segmentador de PDF e extrator.
struct RgpsUtilitiesView: View {
    @Environment(SessionStore.self) private var session

    init() {}

    var body: some View {
        Group {
            if session.me?.flag("rgpsCalculations") != true {
                CalcPlanUnavailable(message: "Os cálculos previdenciários ainda não estão disponíveis para este escritório.")
            } else {
                List {
                    Group {
                        Section {
                            tool("Tempo especial", "book", "tempo-especial") { RgpsSpecialTimeView() }
                        } footer: { Text("Pesquisa nos decretos, pela Fábrica de Cálculos.") }
                        Section("Calculadoras") {
                            tool("Soma de tempo", "plus.forwardslash.minus", "soma") { RgpsTimeSumView() }
                            tool("Conversor especial", "arrow.left.arrow.right", "conversor") { RgpsConverterView() }
                            tool("Prescrição e intervalo", "calendar.badge.clock", "prescricao") { RgpsPrescriptionView() }
                        }
                        Section {
                            tool("Simulador TC", "clock.arrow.circlepath", "simulador-tc") { RgpsTcSimulatorView() }
                            tool("Simulador RMA", "chart.line.uptrend.xyaxis", "simulador-rma") { RgpsRmaSimulatorView() }
                        } header: { Text("Simuladores") } footer: { Text("Simulação aproximada: não substitui as calculadoras completas.") }
                        Section {
                            tool("Segmentador PDF", "square.split.2x1", "segmentador") { RgpsPdfSplitterView() }
                            tool("Extrator de padrões", "text.magnifyingglass", "extrator") { RgpsPatternExtractorView() }
                        }
                    }
                    .orvyaRowDividers()
                }
                .orvyaCanvas()
            }
        }
        .navigationTitle("Utilidades")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func tool<D: View>(_ title: String, _ icon: String, _ id: String, @ViewBuilder destination: @escaping () -> D) -> some View {
        NavigationLink { destination() } label: { Label(title, systemImage: icon) }
            .accessibilityIdentifier("calculations.utilidades.\(id)")
    }
}

// MARK: - Tempo especial

struct RgpsSpecialTimeView: View {
    @Environment(SessionStore.self) private var session
    @State private var term = ""
    @State private var decrees: [String] = []
    @State private var type = ""
    @State private var page = 1
    @State private var result: RgpsSpecialTimePage?
    @State private var error: Error?
    @State private var loading = false
    @State private var integration: RgpsIntegrationStatus?

    init() {}

    var body: some View {
        List {
            Group {
                if let integration, !integration.active {
                    BannerView(text: integration.message ?? "A pesquisa de tempo especial depende da integração com a Fábrica de Cálculos.", tone: .warning)
                        .listRowInsets(EdgeInsets(top: 0, leading: OrvyaLayout.margin, bottom: 0, trailing: OrvyaLayout.margin))
                        .listRowBackground(Color.clear)
                } else {
                    Section {
                        Picker("Tipo de enquadramento", selection: $type) {
                            Text("Todos").tag("")
                            Text("Agentes nocivos").tag("AGENTE_NOCIVO")
                            Text("Categorias profissionais").tag("CATEGORIA_PROFISSIONAL")
                        }
                        CalcMultiSelect(title: "Decretos", options: RgpsLabels.decretosTempoEspecial, selection: $decrees)
                    } footer: {
                        Text("O enquadramento depende do caso concreto.")
                    }
                    if let error {
                        ErrorStateView(error: error) { await search() }
                            .listRowBackground(Color.clear)
                    } else if let result {
                        if result.items.isEmpty {
                            EmptyStateView(title: "Nenhum trecho encontrado", systemImage: "line.3.horizontal.decrease")
                                .listRowBackground(Color.clear)
                        } else {
                            let items = result.items.compactMap(RgpsSpecialItem.init)
                            Section {
                                ForEach(items) { item in specialRow(item) }
                            } header: {
                                Text("\(result.page.count) \(result.page.count == 1 ? "trecho" : "trechos")\(items.first?.correctedTerm.map { " · pesquisado como \"\($0)\"" } ?? "")")
                            } footer: {
                                if result.page.last > 1 {
                                    HStack {
                                        Button("Anterior") { page -= 1 }.disabled(page <= 1)
                                        Spacer()
                                        Text("\(page) de \(result.page.last)")
                                        Spacer()
                                        Button("Próxima") { page += 1 }.disabled(page >= result.page.last)
                                    }
                                    .buttonStyle(.borderless)
                                    .textCase(nil)
                                }
                            }
                        }
                    } else if loading {
                        HStack { Spacer(); ProgressView(); Spacer() }
                    }
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .navigationTitle("Tempo especial")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $term, prompt: "Agente nocivo, atividade ou código")
        .task { integration = try? await CalculationsService(client: session.client).rgpsStatus() }
        .task(id: "\(term)|\(decrees.joined(separator: ","))|\(type)|\(page)|\(integration?.active == true)") {
            guard integration?.active == true else { return }
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            await search()
        }
        .onChange(of: term) { _, _ in page = 1 }
        .onChange(of: decrees) { _, _ in page = 1 }
        .onChange(of: type) { _, _ in page = 1 }
        .accessibilityIdentifier("calculations.tempoEspecial")
    }

    private func search() async {
        loading = true
        defer { loading = false }
        do {
            result = try await CalculationsService(client: session.client).specialTime(term: term, decrees: decrees, types: type.isEmpty ? [] : [type], page: page)
            error = nil
        } catch APIError.cancelled {
        } catch {
            self.error = error
        }
    }

    private func specialRow(_ item: RgpsSpecialItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                StatusBadge(text: item.code, tone: .info)
                if let t = item.typeLabel { StatusBadge(text: t, tone: .neutral) }
            }
            if !item.decree.isEmpty { Text(item.decree).font(.orvya(.caption)).foregroundStyle(.secondary) }
            trechos(item.names, font: .orvya(.subheadline, weight: .semibold))
            trechos(item.descriptions, font: .orvya(.subheadline))
            if let m = item.minimumTime { Text("Tempo mínimo: \(m)").font(.orvya(.caption)) }
            if let c = item.classification { Text("Classificação: \(c)").font(.orvya(.caption)) }
            trechos(item.observations, font: .orvya(.caption))
            if let s = item.sourceURL, let url = URL(string: s) {
                Link(item.sourceName ?? "Fonte oficial", destination: url).font(.orvya(.caption))
            }
        }
    }

    private func trechos(_ list: [RgpsTrecho], font: Font) -> some View {
        ForEach(Array(list.enumerated()), id: \.offset) { _, t in
            VStack(alignment: .leading, spacing: 1) {
                Text(t.texto).font(font).strikethrough(t.revogado != nil)
                if let note = t.note { Text(note).font(.orvya(.caption2)).foregroundStyle(.secondary) }
            }
        }
    }
}

// MARK: - Soma de tempo

struct RgpsTimeSumView: View {
    @Environment(ToastCenter.self) private var toasts
    @State private var expression = ""
    @State private var history: [(expr: String, result: String, days: Int)] = []
    @State private var error: String?

    init() {}

    private static let keys = ["7", "8", "9", "C", "4", "5", "6", "a", "+", "1", "2", "3", "m", "−", "±", "0", "/", "d", "="]

    private var live: Int {
        if case let .ok(days, _) = RgpsTime.parseExpression(expression), !expression.trimmingCharacters(in: .whitespaces).isEmpty { return days }
        return history.first?.days ?? 0
    }

    var body: some View {
        Form {
            Group {
                Section {
                    TextField("3a 5m 3d + 10a 0m 4d", text: $expression)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .onSubmit { calculate() }
                        .accessibilityIdentifier("calculations.soma.expressao")
                    if let error { FieldErrorText(message: error) }
                    HStack(alignment: .firstTextBaseline) {
                        Text(RgpsTime.formatDuration(live)).font(.orvya(.title2, weight: .semibold).monospacedDigit())
                        Spacer()
                        Text(RgpsTime.formatDayCount(live)).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("calculations.soma.resultado")
                } footer: {
                    Text("Ex.: 3a 5m 3d ou 01/03/1990 a 01/04/1990. Ano de 360 dias e mês de 30 (DIAS360).")
                }
                Section {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
                        ForEach(Self.keys, id: \.self) { key in
                            Button { press(key) } label: {
                                Text(key).font(.orvya(.title3)).frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .buttonStyle(.bordered)
                            .tint(key == "C" ? Color.statusDanger : key == "=" || key == "+" || key == "−" ? Color.brandPrimary : Color.secondary)
                            .accessibilityLabel(keyLabel(key))
                        }
                    }
                }
                if !history.isEmpty {
                    Section("Histórico") {
                        ForEach(Array(history.enumerated()), id: \.offset) { _, h in
                            VStack(alignment: .leading) {
                                Text(h.expr).font(.orvya(.caption)).foregroundStyle(.secondary)
                                Text("= \(h.result) · \(RgpsTime.formatDayCount(h.days))").monospacedDigit()
                            }
                            .contextMenu {
                                Button {
                                    UIPasteboard.general.string = "\(h.result) (\(RgpsTime.formatDayCount(h.days)))"
                                    toasts.success("Resultado copiado.")
                                } label: {
                                    Label("Copiar", systemImage: OrvyaIcon.copy)
                                }
                            }
                        }
                    }
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Soma de tempo")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func keyLabel(_ k: String) -> String {
        switch k {
        case "C": "Limpar memória"
        case "±": "Inverter o sinal do último termo"
        case "a": "anos"
        case "m": "meses"
        case "d": "dias"
        case "−": "menos"
        case "+": "mais"
        case "=": "igual"
        case "/": "barra"
        default: k
        }
    }

    private func calculate() {
        switch RgpsTime.parseExpression(expression) {
        case let .failure(message):
            error = message
        case let .ok(days, terms):
            error = nil
            history.insert((RgpsTime.describe(terms), RgpsTime.formatDuration(days), days), at: 0)
            if history.count > 20 { history.removeLast() }
            expression = ""
        }
    }

    private func press(_ key: String) {
        switch key {
        case "C": expression = ""; history = []; error = nil
        case "=": calculate()
        case "±":
            if let i = expression.lastIndex(where: { $0 == "+" || $0 == "-" }) {
                let flipped: Character = expression[i] == "+" ? "-" : "+"
                expression.replaceSubrange(i...i, with: String(flipped))
            } else {
                expression = "- \(expression.trimmingCharacters(in: .whitespaces))"
            }
        case "+", "−": expression = "\(expression.trimmingCharacters(in: .whitespaces)) \(key == "+" ? "+" : "-") "
        case "a", "m", "d": expression += "\(key) "
        default: expression += key
        }
    }
}

// MARK: - Conversor especial

struct RgpsConverterView: View {
    @Environment(ToastCenter.self) private var toasts
    @State private var from: RgpsCountKind = .comum
    @State private var to: RgpsCountKind = .especial25
    @State private var sex: RgpsSex = .male
    @State private var years: Int?
    @State private var months: Int?
    @State private var days: Int?

    init() {}

    var body: some View {
        let total = (years ?? 0) * 360 + (months ?? 0) * 30 + (days ?? 0)
        let factor = RgpsTime.specialFactorCents(from, to, sex)
        let converted = RgpsTime.convertDays(total, factorCents: factor)
        Form {
            Group {
                Section {
                    Picker("Origem", selection: $from) { ForEach(RgpsCountKind.allCases) { Text($0.label).tag($0) } }
                    Picker("Destino", selection: $to) { ForEach(RgpsCountKind.allCases) { Text($0.label).tag($0) } }
                    Picker("Sexo", selection: $sex) { ForEach(RgpsSex.allCases) { Text($0.label).tag($0) } }
                }
                Section {
                    CalcIntegerField("Anos", value: $years)
                    CalcIntegerField("Meses", value: $months)
                    CalcIntegerField("Dias", value: $days)
                }
                Section {
                    LabeledContent("Original", value: "\(RgpsTime.formatDuration(total, full: true)) · \(RgpsTime.formatDayCount(total))")
                    LabeledContent("Fator", value: RgpsTime.factorText(factor))
                    LabeledContent("Convertido", value: "\(RgpsTime.formatDuration(converted, full: true)) · \(RgpsTime.formatDayCount(converted))")
                        .accessibilityIdentifier("calculations.conversor.resultado")
                    Button {
                        UIPasteboard.general.string = "\(RgpsTime.formatDuration(converted, full: true)) (\(RgpsTime.formatDayCount(converted)))"
                        toasts.success("Resultado copiado.")
                    } label: { Label("Copiar resultado", systemImage: OrvyaIcon.copy) }
                } footer: {
                    Text("Fator com duas casas; dias convertidos truncados.")
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Conversor especial")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Prescrição e intervalo

struct RgpsPrescriptionView: View {
    @Environment(ToastCenter.self) private var toasts
    @State private var mode = 0
    @State private var start: LocalDate?
    @State private var end: LocalDate?
    @State private var method: RgpsDays360Method = .excel
    @State private var months: Int? = 60
    @State private var firstDue: LocalDate?
    @State private var lastDue: LocalDate?
    @State private var filing: LocalDate?
    @State private var interruption: LocalDate?
    @State private var half = false
    @State private var suspensionStart: LocalDate?
    @State private var suspensionEnd: LocalDate?

    init() {}

    var body: some View {
        Form {
            Group {
                Section {
                    Picker("Ferramenta", selection: $mode) {
                        Text("Intervalo").tag(0)
                        Text("Prescrição").tag(1)
                    }
                    .pickerStyle(.segmented)
                } footer: {
                    Text("Não calcula valores, decadência nem prescrição do fundo de direito.")
                }
                if mode == 0 {
                    Section {
                        CalcDateField(title: "Data inicial", date: $start)
                        CalcDateField(title: "Data final", date: $end)
                        Picker("Método", selection: $method) { ForEach(RgpsDays360Method.allCases) { Text($0.label).tag($0) } }
                    }
                    Section("Intervalo") {
                        if let start, let end {
                            let d = RgpsTime.days360(start, end, method: method)
                            Text("\(RgpsTime.formatDuration(d, full: true)) · \(RgpsTime.formatDayCount(d))")
                                .font(.orvya(.title3, weight: .semibold).monospacedDigit())
                                .accessibilityIdentifier("calculations.intervalo.resultado")
                        } else {
                            Text("Informe as duas datas do intervalo.").foregroundStyle(.secondary)
                        }
                    }
                } else {
                    Section {
                        CalcIntegerField("Prazo em meses", value: $months)
                        CalcDateField(title: "Vencimento da primeira parcela", date: $firstDue)
                        CalcDateField(title: "Vencimento da última parcela", date: $lastDue)
                        CalcDateField(title: "Ajuizamento ou data prevista", date: $filing)
                    }
                    Section {
                        CalcDateField(title: "Marco interruptivo anterior", date: $interruption)
                        if interruption != nil {
                            Picker("Efeito da interrupção", selection: $half) {
                                Text("Reinício integral").tag(false)
                                Text("Reinício pela metade").tag(true)
                            }
                        }
                    } footer: {
                        if interruption != nil {
                            Text(half ? "Recomeça pela metade dos meses (arredondada para baixo), sem reduzir o prazo original." : "Recomeça pelo mesmo número de meses do prazo.")
                        }
                    }
                    Section {
                        CalcDateField(title: "Início da suspensão", date: $suspensionStart)
                        if suspensionStart != nil { CalcDateField(title: "Fim da suspensão", date: $suspensionEnd) }
                    } footer: {
                        if suspensionStart != nil { Text("Fim em branco: suspensão até o ajuizamento.") }
                    }
                    prescriptionResult
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Prescrição e intervalo")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private var prescriptionResult: some View {
        Section("Resultado") {
            if let firstDue, let lastDue, let filing {
                switch RgpsTime.prescription(.init(months: months ?? 0, firstDue: firstDue, lastDue: lastDue, filing: filing, interruption: interruption,
                                                   interruptionHalf: half, suspensionStart: suspensionStart, suspensionEnd: suspensionStart == nil ? nil : suspensionEnd)) {
                case let .failure(e):
                    Text(e.message).foregroundStyle(Color.statusDanger)
                case let .success(r):
                    HStack {
                        StatusBadge(text: r.status.label, tone: r.status == .none ? .success : r.status == .total ? .danger : .warning)
                        if r.status != .none { Text("Corte na dívida: \(RgpsTime.formatDateBR(r.cutoff))").font(.orvya(.subheadline)) }
                    }
                    .accessibilityIdentifier("calculations.prescricao.resultado")
                    ForEach(r.memory, id: \.self) { Text("• \($0)").font(.orvya(.footnote)) }
                    Button {
                        UIPasteboard.general.string = r.memory.joined(separator: "\n")
                        toasts.success("Memória copiada.")
                    } label: { Label("Copiar memória", systemImage: OrvyaIcon.copy) }
                }
            } else {
                Text("Informe a primeira parcela, a última parcela e o ajuizamento.").foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Simulador TC

struct RgpsTcSimulatorView: View {
    @State private var sex: RgpsSex?
    @State private var birth: LocalDate?
    @State private var target: RgpsCountKind = .comum
    @State private var until: LocalDate?
    @State private var periods: [RgpsTcPeriod] = [RgpsTcPeriod()]

    init() {}

    var body: some View {
        Form {
            Group {
                Section {
                    Picker("Sexo", selection: $sex) {
                        Text("Escolha").tag(RgpsSex?.none)
                        ForEach(RgpsSex.allCases) { Text($0.label).tag(RgpsSex?.some($0)) }
                    }
                    CalcDateField(title: "Nascimento", date: $birth)
                    Picker("Contagem", selection: $target) { ForEach(RgpsCountKind.allCases) { Text($0.label).tag($0) } }
                    CalcDateField(title: "Limitar até", date: $until)
                } footer: {
                    Text("Tempo e carência. Para benefícios e RMI, use RGPS Benefícios. Limite em branco: hoje.")
                }
                let filled = periods.filter { $0.start != nil || $0.end != nil }
                let result: Result<RgpsTcResult, RgpsToolError>? = (sex != nil && birth != nil && !filled.isEmpty)
                    ? RgpsSimulators.simulateTc(sex: sex!, birth: birth!, target: target, until: until, periods: filled, today: CalcDates.todaySP())
                    : nil
                Section("Períodos") {
                    ForEach($periods) { $p in
                        DisclosureGroup {
                            CalcDateField(title: "Início", date: $p.start)
                            CalcDateField(title: "Término", date: $p.end)
                            TextField("Descrição", text: $p.description)
                            Picker("Enquadramento", selection: $p.kind) { ForEach(RgpsCountKind.allCases) { Text($0.label).tag($0) } }
                            Toggle("Contar carência", isOn: $p.countsForGrace)
                            Toggle("Prioritário", isOn: $p.priority)
                        } label: {
                            HStack {
                                Text(p.description.isEmpty ? "Período" : p.description)
                                Spacer()
                                if case let .success(r)? = result, let idx = filled.firstIndex(where: { $0.id == p.id }), let row = r.rows.first(where: { $0.index == idx }) {
                                    Text("\(RgpsTime.formatDuration(row.simple, full: true))\(row.concurrent ? " *" : "")").font(.orvya(.caption).monospacedDigit()).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                periods.removeAll { $0.id == p.id }
                                if periods.isEmpty { periods = [RgpsTcPeriod()] }
                            } label: {
                                Label("Remover", systemImage: OrvyaIcon.delete)
                            }
                        }
                    }
                    Button { periods.append(RgpsTcPeriod()) } label: { Label("Incluir período", systemImage: "plus") }
                        .orvyaAddField()
                }
                Section("Resultado") {
                    switch result {
                    case .none:
                        Text("Informe sexo, nascimento e períodos.").foregroundStyle(.secondary)
                    case let .failure(e)?:
                        Text(e.message).foregroundStyle(Color.statusDanger)
                    case let .success(r)?:
                        LabeledContent("Tempo simples", value: "\(RgpsTime.formatDuration(r.simple, full: true)) · \(RgpsTime.formatDayCount(r.simple))")
                        LabeledContent("Tempo para a contagem \(target.label.lowercased())", value: "\(RgpsTime.formatDuration(r.converted, full: true)) · \(RgpsTime.formatDayCount(r.converted))")
                            .accessibilityIdentifier("calculations.tc.convertido")
                        LabeledContent("Carência", value: "\(r.grace) \(r.grace == 1 ? "mês" : "meses")")
                        LabeledContent("Idade em \(RgpsTime.formatDateBR(r.until))", value: "\(r.age.years)a \(r.age.months)m \(r.age.days)d")
                        ForEach(r.notes, id: \.self) { Text($0).font(.orvya(.caption)).foregroundStyle(.secondary) }
                        if r.rows.contains(where: \.concurrent) { Text("* Período com concomitância.").font(.orvya(.caption)).foregroundStyle(.secondary) }
                    }
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Simulador TC")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Simulador RMA

struct RgpsRmaSimulatorView: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var dib: LocalDate?
    @State private var rmi: String?
    @State private var until = String(CalcDates.todaySP().iso.prefix(7))
    @State private var floor = true
    @State private var ceiling = true
    @State private var loading = false
    @State private var result: Result<RgpsSimulators.RmaResult, RgpsToolError>?
    @State private var integration: RgpsIntegrationStatus?

    init() {}

    var body: some View {
        Form {
            Group {
                if integration?.tables == false {
                    Section { BannerView(text: "Tabelas de reajuste indisponíveis: a integração com a Fábrica de Cálculos está desligada.", tone: .warning) }
                }
                Section {
                    CalcDateField(title: "DIB", date: $dib)
                    CalcDecimalField("Renda mensal inicial", value: $rmi)
                    RgpsMonthField(title: "Limitar até", value: $until)
                    Toggle("Não ficar abaixo do mínimo", isOn: $floor)
                    Toggle("Limitar ao teto", isOn: $ceiling)
                } footer: {
                    Text("Reajustes anuais (o primeiro proporcional), com piso e teto. Sem IRT e revisões.")
                }
                switch result {
                case let .failure(e)?:
                    Section { Text(e.message).foregroundStyle(Color.statusDanger) }
                case let .success(r)?:
                    Section("Renda em \(CalcFormat.month(r.until))") {
                        Text(BR.money(r.rma)).font(.orvya(.title3, weight: .semibold).monospacedDigit())
                        ForEach(r.rows, id: \.competencia) { row in
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text(CalcFormat.month(row.competencia)).monospacedDigit()
                                    Text("\(row.rate)%").foregroundStyle(.secondary)
                                    Spacer()
                                    Text("\(BR.money(row.before)) → \(BR.money(row.after))").monospacedDigit()
                                }
                                if let note = [row.note, row.source].compactMap({ $0 }).calcNonEmpty {
                                    Text(note.joined(separator: " · ")).font(.orvya(.caption)).foregroundStyle(.secondary)
                                }
                            }
                            .font(.orvya(.subheadline))
                        }
                    }
                case .none:
                    EmptyView()
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Simulador RMA")
        .navigationBarTitleDisplayMode(.inline)
        // A projeção fica fixa embaixo; o resultado aparece logo abaixo dos dados.
        .orvyaBottomAction("Projetar renda", isEnabled: integration?.tables != false, isLoading: loading, identifier: "calculations.rma.projetar") {
            Task { await project() }
        }
        .task { integration = try? await CalculationsService(client: session.client).rgpsStatus() }
    }

    private func project() async {
        guard let dib, let rmi else {
            result = .failure(RgpsToolError("Informe a DIB e a renda mensal inicial."))
            return
        }
        loading = true
        defer { loading = false }
        let svc = CalculationsService(client: session.client)
        let from = String(dib.iso.prefix(7))
        let to = until
        do {
            async let readjust = svc.table("reajuste", from: from, to: to)
            async let limits = svc.table("limites", from: from, to: to)
            let (r, l) = try await (readjust, limits)
            result = RgpsSimulators.projectRma(dib: dib, rmi: rmi, until: to, floor: floor, ceiling: ceiling,
                                               readjustments: r.compactMap(RgpsSimulators.ReadjustmentRow.init), limits: l.compactMap(RgpsSimulators.LimitRow.init))
        } catch {
            toasts.error(error)
        }
    }
}

// MARK: - Segmentador de PDF

struct RgpsPdfSplitterView: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var file: PickedFile?
    @State private var ranges = ""
    @State private var importing = false
    @State private var runner = ActionRunner()
    @State private var previewer = FilePreviewer()
    @State private var output: [URL] = []
    @State private var showShare = false

    init() {}

    var body: some View {
        Form {
            Group {
                Section {
                    Button {
                        importing = true
                    } label: {
                        Label(file == nil ? "Selecionar PDF" : "Trocar PDF", systemImage: "doc.badge.plus")
                    }
                    .orvyaAddField()
                    .accessibilityIdentifier("calculations.segmentador.arquivo")
                    if let file { Text("\(file.name) · \(BR.fileSize(file.size))").font(.orvya(.footnote)).foregroundStyle(.secondary) }
                    TextField("1-3, 4, 5-12", text: $ranges)
                        .keyboardType(.numbersAndPunctuation)
                        .accessibilityIdentifier("calculations.segmentador.intervalos")
                } header: {
                    Text("Intervalos de páginas")
                } footer: {
                    Text("Um intervalo gera um PDF; vários, um ZIP. O arquivo não é enviado à Fábrica.")
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Segmentador PDF")
        .navigationBarTitleDisplayMode(.inline)
        .orvyaBottomAction("Gerar segmentos", isLoading: runner.isRunning, identifier: "calculations.segmentador.gerar") {
            Task { await run() }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf], allowsMultipleSelection: false) { result in
            guard case let .success(urls) = result, let url = urls.first else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else { return toasts.error("Não foi possível abrir o arquivo.") }
            file = PickedFile(name: url.lastPathComponent, data: data, mimeType: "application/pdf")
        }
        .filePreview(previewer)
        .sheet(isPresented: $showShare) { CalcShareSheet(urls: output) }
    }

    private func run() async {
        guard let file else { return toasts.error("Selecione o PDF.") }
        guard !ranges.trimmingCharacters(in: .whitespaces).isEmpty else { return toasts.error("Informe os intervalos de páginas.") }
        var downloaded: DownloadedFile?
        let svc = CalculationsService(client: session.client)
        let text = ranges
        let ok = await runner.run { _ in downloaded = try await svc.splitPdf(fileName: file.name, data: file.data, ranges: text) }
        guard ok, let downloaded else {
            if let e = runner.error { toasts.error(e) }
            return
        }
        toasts.success("Segmentos gerados.")
        if downloaded.isPDF {
            await previewer.open({ downloaded }, toasts: toasts)
        } else if let url = try? TemporaryFiles.write(downloaded) {
            output = [url]
            showShare = true
        }
    }
}

// MARK: - Extrator de padrões

struct RgpsPatternExtractorView: View {
    @Environment(ToastCenter.self) private var toasts
    @State private var pattern = "nb"
    @State private var custom = ""
    @State private var text = ""
    @State private var unique = true

    init() {}

    var body: some View {
        let regex = pattern == "custom" ? custom : (RgpsPatterns.all.first { $0.key == pattern }?.regex ?? "")
        let matches: [String]? = regex.isEmpty || text.isEmpty ? [] : RgpsPatterns.matches(pattern: regex, in: text, unique: unique)
        Form {
            Group {
                Section {
                    Picker("Padrão", selection: $pattern) {
                        ForEach(RgpsPatterns.all, id: \.key) { p in Text(p.label).tag(p.key) }
                        Text("Expressão regular personalizada").tag("custom")
                    }
                    if pattern == "custom" {
                        TextField("\\d{2}/\\d{4}", text: $custom).autocorrectionDisabled().textInputAutocapitalization(.never)
                        if matches == nil { FieldErrorText(message: "Expressão regular inválida.") }
                    }
                }
                Section("Texto") {
                    TextField("Cole aqui o texto do CNIS, da carta de concessão ou do processo.", text: $text, axis: .vertical)
                        .lineLimit(6...16)
                        .accessibilityIdentifier("calculations.extrator.texto")
                    Toggle("Sem repetições", isOn: $unique)
                }
                if let matches, !matches.isEmpty {
                    Section {
                        ForEach(Array(matches.enumerated()), id: \.offset) { i, m in
                            Text("\(i + 1). \(m)").monospacedDigit().textSelection(.enabled)
                        }
                    } header: {
                        HStack {
                            Text("\(matches.count) \(matches.count == 1 ? "ocorrência" : "ocorrências")")
                            Spacer()
                            Button("Copiar") {
                                UIPasteboard.general.string = matches.joined(separator: "\n")
                                toasts.success(matches.count == 1 ? "Ocorrência copiada." : "Ocorrências copiadas.")
                            }
                            .font(.orvya(.footnote))
                            .textCase(nil)
                        }
                    }
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Extrator de padrões")
        .navigationBarTitleDisplayMode(.inline)
    }
}
