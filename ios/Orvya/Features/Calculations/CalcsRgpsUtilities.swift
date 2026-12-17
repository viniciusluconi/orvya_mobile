import OrvyaKit
import SwiftUI
import UniformTypeIdentifiers

// Utilidades RGPS (web: rgps/UtilitiesPage): pesquisa de tempo especial (Fábrica de Cálculos) e ferramentas que rodam
// no aparelho — soma de tempo, conversor especial, prescrição e intervalo, simuladores de tempo e de renda,
// segmentador de PDF e extrator de padrões.

struct CalcsRgpsUtilitiesScreen: View {
    @Environment(SessionStore.self) private var session

    var body: some View {
        Group {
            if session.me?.flag("rgpsCalculations") != true {
                CalcsPlanUnavailable(message: "Os cálculos previdenciários ainda não estão disponíveis para este escritório.")
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        group("Pesquisa", footer: "Pesquisa nos decretos, pela Fábrica de Cálculos.") {
                            tool("Tempo especial", "Agentes nocivos e categorias profissionais.", .bookOpen, id: "tempo-especial") { CalcsSpecialTimeTool() }
                        }
                        group("Calculadoras", footer: nil) {
                            tool("Soma de tempo", "Some e subtraia anos, meses e dias.", .plus, id: "soma") { CalcsTimeSumTool() }
                            ODivider(inset: 52)
                            tool("Conversor especial", "Converta tempo especial e comum.", .exchange, id: "conversor") { CalcsConverterTool() }
                            ODivider(inset: 52)
                            tool("Prescrição e intervalo", "Parcelas prescritas e dias entre datas.", .calendarCheck, id: "prescricao") { CalcsPrescriptionTool() }
                        }
                        group("Simuladores", footer: "Simulação aproximada: não substitui as calculadoras completas.") {
                            tool("Simulador TC", "Tempo de contribuição e carência.", .history, id: "simulador-tc") { CalcsTcSimulatorTool() }
                            ODivider(inset: 52)
                            tool("Simulador RMA", "Evolução da renda pelos reajustes.", .chartLine, id: "simulador-rma") { CalcsRmaSimulatorTool() }
                        }
                        group("Documentos", footer: nil) {
                            tool("Segmentador PDF", "Separe páginas de um PDF.", .filePdf, id: "segmentador") { CalcsPdfSplitterTool() }
                            ODivider(inset: 52)
                            tool("Extrator de padrões", "NB, CPF, datas e valores de um texto.", .highlighter, id: "extrator") { CalcsPatternExtractorTool() }
                        }
                    }
                    .padding(.bottom, OSpace.xxl)
                    .oReadableWidth()
                }
                .oScreenBackground(.oCanvas)
            }
        }
        .navigationTitle("Utilidades")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func group<Content: View>(_ title: String, footer: String?, @ViewBuilder content: () -> Content) -> some View {
        let rows = content()
        return VStack(alignment: .leading, spacing: 0) {
            OSectionHeader(title)
            ORowGroup { rows }
                .padding(.horizontal, OSpace.page)
            if let footer {
                Text(footer).font(.oFootnote).foregroundStyle(Color.oTextMuted).padding(.horizontal, OSpace.page).padding(.top, OSpace.sm)
            }
        }
    }

    private func tool<D: View>(_ title: String, _ subtitle: String, _ icon: OIcon, id: String, @ViewBuilder destination: @escaping () -> D) -> some View {
        NavigationLink {
            destination()
        } label: {
            OListRow(title, subtitle: subtitle) {
                IconTile(icon: icon, tone: .neutral, size: 36)
            } trailing: {
                OChevron()
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("calculations.utilidades.\(id)")
    }
}

/// Moldura comum das ferramentas: rolagem, largura de leitura, título e fundo.
private struct CalcsToolScaffold<Content: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: OSpace.lg) { content() }
                .padding(OSpace.page)
                .oReadableWidth(680)
        }
        .scrollDismissesKeyboard(.interactively)
        .oScreenBackground(.oCanvas)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Tempo especial

private struct CalcsSpecialTimeTool: View {
    @Environment(SessionStore.self) private var session
    @State private var term = ""
    @State private var decrees: [String] = []
    @State private var type = ""
    @State private var page = 1
    @State private var result: RgpsSpecialTimePage?
    @State private var error: Error?
    @State private var loading = false
    @State private var integration: RgpsIntegrationStatus?

    var body: some View {
        CalcsToolScaffold(title: "Tempo especial") {
            if let integration, !integration.active {
                OBanner(integration.message ?? "A pesquisa de tempo especial depende da integração com a Fábrica de Cálculos.", tone: .warning)
            } else {
                filters
                results
            }
        }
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

    private var filters: some View {
        VStack(alignment: .leading, spacing: OSpace.md) {
            OSearchField(text: $term, placeholder: "Agente nocivo, atividade ou código", identifier: "calculations.tempoEspecial.busca")
            OSelectField("Tipo de enquadramento", selection: $type,
                         options: [("", "Todos"), ("AGENTE_NOCIVO", "Agentes nocivos"), ("CATEGORIA_PROFISSIONAL", "Categorias profissionais")])
            CalcsMultiSelectField("Decretos", options: RgpsLabels.decretosTempoEspecial, selection: $decrees)
            Text("O enquadramento depende do caso concreto.").font(.oFootnote).foregroundStyle(Color.oTextMuted)
        }
    }

    @ViewBuilder
    private var results: some View {
        if let error {
            OErrorState(error: error) { await search() }.frame(minHeight: 240)
        } else if let result {
            let items = result.items.compactMap(RgpsSpecialItem.init)
            if items.isEmpty {
                OEmptyState(icon: .search, title: "Nenhum trecho encontrado", message: "Tente outro termo ou decreto.").frame(minHeight: 240)
            } else {
                Text("\(result.page.count) \(result.page.count == 1 ? "trecho" : "trechos")\(items.first?.correctedTerm.map { " · pesquisado como \"\($0)\"" } ?? "")")
                    .oOverlineText()
                ForEach(items) { item in CalcsSpecialItemCard(item: item) }
                if result.page.last > 1 { pager(last: result.page.last) }
            }
        } else if loading {
            OLoadingView().frame(minHeight: 200)
        }
    }

    private func pager(last: Int) -> some View {
        HStack {
            OButton("Anterior", icon: .angleLeft, variant: .ghost, size: .small) { page -= 1 }.disabled(page <= 1)
            Spacer()
            Text("\(page) de \(last)").font(.oFootnote).foregroundStyle(Color.oTextMuted)
            Spacer()
            OButton("Próxima", variant: .ghost, size: .small) { page += 1 }.disabled(page >= last)
        }
    }

    private func search() async {
        loading = true
        defer { loading = false }
        do {
            result = try await CalculationsService(client: session.client).specialTime(term: term, decrees: decrees, types: type.isEmpty ? [] : [type], page: page)
            error = nil
        } catch APIError.cancelled {
        } catch is CancellationError {
        } catch {
            self.error = error
        }
    }
}

private struct CalcsSpecialItemCard: View {
    let item: RgpsSpecialItem

    var body: some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            HStack(spacing: 6) {
                OBadge(item.code, tone: .primary)
                if let t = item.typeLabel { OBadge(t, tone: .neutral, style: .outline) }
            }
            if !item.decree.isEmpty { Text(item.decree).font(.oCaption).foregroundStyle(Color.oTextMuted) }
            trechos(item.names, font: .oSubheadlineMedium)
            trechos(item.descriptions, font: .oSubheadline)
            if let m = item.minimumTime { Text("Tempo mínimo: \(m)").font(.oCaption).foregroundStyle(Color.oText) }
            if let c = item.classification { Text("Classificação: \(c)").font(.oCaption).foregroundStyle(Color.oText) }
            trechos(item.observations, font: .oCaption)
            if let s = item.sourceURL, let url = URL(string: s) {
                Link(destination: url) {
                    HStack(spacing: 4) {
                        IconView(.externalLink, size: 13)
                        Text(item.sourceName ?? "Fonte oficial")
                    }
                    .font(.oCaptionMedium)
                    .foregroundStyle(Color.oPrimaryText)
                }
            }
        }
        .oCard(padding: OSpace.md)
    }

    private func trechos(_ list: [RgpsTrecho], font: Font) -> some View {
        ForEach(Array(list.enumerated()), id: \.offset) { _, t in
            VStack(alignment: .leading, spacing: 1) {
                Text(t.texto).font(font).foregroundStyle(Color.oText).strikethrough(t.revogado != nil)
                if let note = t.note { Text(note).font(.oCaption).foregroundStyle(Color.oTextSubtle) }
            }
        }
    }
}

// MARK: - Soma de tempo

private struct CalcsTimeSumEntry: Hashable {
    let expr: String
    let result: String
    let days: Int
}

private struct CalcsTimeSumTool: View {
    @Environment(ToastCenter.self) private var toasts
    @State private var expression = ""
    @State private var history: [CalcsTimeSumEntry] = []
    @State private var error: String?

    private static let keys = ["7", "8", "9", "C", "4", "5", "6", "a", "+", "1", "2", "3", "m", "−", "±", "0", "/", "d", "="]

    private var live: Int {
        if !expression.trimmingCharacters(in: .whitespaces).isEmpty, case let .ok(days, _) = RgpsTime.parseExpression(expression) { return days }
        return history.first?.days ?? 0
    }

    var body: some View {
        CalcsToolScaffold(title: "Soma de tempo") {
            VStack(alignment: .leading, spacing: OSpace.md) {
                OTextField(nil, text: $expression, placeholder: "3a 5m 3d + 10a 0m 4d", error: error,
                           autocapitalization: .never, identifier: "calculations.soma.expressao")
                    .onSubmit { calculate() }
                VStack(alignment: .leading, spacing: 2) {
                    Text(RgpsTime.formatDuration(live)).font(.inter(26, .bold, relativeTo: .title)).monospacedDigit().foregroundStyle(Color.oText)
                    Text(RgpsTime.formatDayCount(live)).font(.oSubheadline).foregroundStyle(Color.oTextMuted)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("calculations.soma.resultado")
                Text("Ex.: 3a 5m 3d ou 01/03/1990 a 01/04/1990. Ano de 360 dias e mês de 30 (DIAS360).")
                    .font(.oFootnote).foregroundStyle(Color.oTextMuted)
            }
            .oCard()
            keypad
            if !history.isEmpty { historyCard }
        }
    }

    private var keypad: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: OSpace.sm), count: 5), spacing: OSpace.sm) {
            ForEach(Self.keys, id: \.self) { key in
                Button { press(key) } label: {
                    Text(key)
                        .font(.inter(18, .semibold, relativeTo: .title3))
                        .foregroundStyle(keyForeground(key))
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(keyBackground(key), in: RoundedRectangle(cornerRadius: ORadius.control, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(keyLabel(key))
            }
        }
    }

    private var historyCard: some View {
        OSectionCard("Histórico", icon: .history) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(history.enumerated()), id: \.offset) { index, h in
                    if index > 0 { ODivider() }
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(h.expr).font(.oCaption).foregroundStyle(Color.oTextMuted)
                            Text("= \(h.result) · \(RgpsTime.formatDayCount(h.days))").font(.oCallout).monospacedDigit().foregroundStyle(Color.oText)
                        }
                        Spacer()
                        OIconButton(.copy, label: "Copiar resultado", size: 16, tint: .oTextMuted) {
                            UIPasteboard.general.string = "\(h.result) (\(RgpsTime.formatDayCount(h.days)))"
                            toasts.success("Resultado copiado.")
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    private func keyForeground(_ k: String) -> Color {
        switch k {
        case "C": .oDanger
        case "=": .oOnPrimary
        case "+", "−": .oPrimaryText
        default: .oText
        }
    }

    private func keyBackground(_ k: String) -> Color {
        switch k {
        case "C": .oDangerSoft
        case "=": .oPrimary
        case "+", "−": .oPrimarySoft
        default: .oSurface
        }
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
            history.insert(CalcsTimeSumEntry(expr: RgpsTime.describe(terms), result: RgpsTime.formatDuration(days), days: days), at: 0)
            if history.count > 20 { history.removeLast() }
            expression = ""
        }
    }

    private func press(_ key: String) {
        switch key {
        case "C":
            expression = ""
            history = []
            error = nil
        case "=":
            calculate()
        case "±":
            if let i = expression.lastIndex(where: { $0 == "+" || $0 == "-" }) {
                let flipped: Character = expression[i] == "+" ? "-" : "+"
                expression.replaceSubrange(i...i, with: String(flipped))
            } else {
                expression = "- \(expression.trimmingCharacters(in: .whitespaces))"
            }
        case "+", "−":
            expression = "\(expression.trimmingCharacters(in: .whitespaces)) \(key == "+" ? "+" : "-") "
        case "a", "m", "d":
            expression += "\(key) "
        default:
            expression += key
        }
    }
}

// MARK: - Conversor especial

private struct CalcsConverterTool: View {
    @Environment(ToastCenter.self) private var toasts
    @State private var from: RgpsCountKind = .comum
    @State private var to: RgpsCountKind = .especial25
    @State private var sex: RgpsSex = .male
    @State private var years: Int?
    @State private var months: Int?
    @State private var days: Int?

    private var kinds: [(RgpsCountKind, String)] { RgpsCountKind.allCases.map { ($0, $0.label) } }

    var body: some View {
        let total = (years ?? 0) * 360 + (months ?? 0) * 30 + (days ?? 0)
        let factor = RgpsTime.specialFactorCents(from, to, sex)
        let converted = RgpsTime.convertDays(total, factorCents: factor)
        CalcsToolScaffold(title: "Conversor especial") {
            VStack(alignment: .leading, spacing: OSpace.md) {
                HStack(alignment: .top, spacing: OSpace.md) {
                    OSelectField("Origem", selection: $from, options: kinds)
                    OSelectField("Destino", selection: $to, options: kinds)
                }
                OSelectField("Sexo", selection: $sex, options: RgpsSex.allCases.map { ($0, $0.label) })
                HStack(alignment: .top, spacing: OSpace.md) {
                    CalcsIntegerField("Anos", value: $years)
                    CalcsIntegerField("Meses", value: $months)
                    CalcsIntegerField("Dias", value: $days)
                }
            }
            .oCard()
            OSectionCard("Resultado", icon: .exchange) {
                VStack(spacing: 0) {
                    CalcsValueRow("Original", "\(RgpsTime.formatDuration(total, full: true)) · \(RgpsTime.formatDayCount(total))")
                    ODivider()
                    CalcsValueRow("Fator", RgpsTime.factorText(factor))
                    ODivider()
                    CalcsValueRow("Convertido", "\(RgpsTime.formatDuration(converted, full: true)) · \(RgpsTime.formatDayCount(converted))", emphasis: true)
                        .accessibilityIdentifier("calculations.conversor.resultado")
                    OButton("Copiar resultado", icon: .copy, variant: .ghost, size: .small) {
                        UIPasteboard.general.string = "\(RgpsTime.formatDuration(converted, full: true)) (\(RgpsTime.formatDayCount(converted)))"
                        toasts.success("Resultado copiado.")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, OSpace.sm)
                }
            }
            Text("Fator com duas casas; dias convertidos truncados.").font(.oFootnote).foregroundStyle(Color.oTextMuted)
        }
    }
}

// MARK: - Prescrição e intervalo

private struct CalcsPrescriptionTool: View {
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

    var body: some View {
        CalcsToolScaffold(title: "Prescrição e intervalo") {
            Picker("Ferramenta", selection: $mode) {
                Text("Intervalo").tag(0)
                Text("Prescrição").tag(1)
            }
            .pickerStyle(.segmented)
            Text("Não calcula valores, decadência nem prescrição do fundo de direito.").font(.oFootnote).foregroundStyle(Color.oTextMuted)
            if mode == 0 { interval } else { prescription }
        }
    }

    @ViewBuilder
    private var interval: some View {
        VStack(alignment: .leading, spacing: OSpace.md) {
            CalcsAdaptiveRow {
                CalcsOptionalDateField("Data inicial", date: $start)
                CalcsOptionalDateField("Data final", date: $end)
            }
            OSelectField("Método", selection: $method, options: RgpsDays360Method.allCases.map { ($0, $0.label) })
        }
        .oCard()
        OSectionCard("Intervalo", icon: .calendar) {
            if let start, let end {
                let d = RgpsTime.days360(start, end, method: method)
                Text("\(RgpsTime.formatDuration(d, full: true)) · \(RgpsTime.formatDayCount(d))")
                    .font(.inter(18, .semibold, relativeTo: .title3))
                    .monospacedDigit()
                    .foregroundStyle(Color.oText)
                    .accessibilityIdentifier("calculations.intervalo.resultado")
            } else {
                Text("Informe as duas datas do intervalo.").font(.oSubheadline).foregroundStyle(Color.oTextMuted)
            }
        }
    }

    @ViewBuilder
    private var prescription: some View {
        VStack(alignment: .leading, spacing: OSpace.md) {
            CalcsIntegerField("Prazo em meses", value: $months)
            CalcsAdaptiveRow {
                CalcsOptionalDateField("1ª parcela vence", date: $firstDue)
                CalcsOptionalDateField("Última parcela vence", date: $lastDue)
            }
            CalcsOptionalDateField("Ajuizamento ou data prevista", date: $filing)
        }
        .oCard()
        VStack(alignment: .leading, spacing: OSpace.md) {
            CalcsOptionalDateField("Marco interruptivo anterior", date: $interruption)
            if interruption != nil {
                OSelectField("Efeito da interrupção", selection: $half, options: [(false, "Reinício integral"), (true, "Reinício pela metade")])
                Text(half ? "Recomeça pela metade dos meses (arredondada para baixo), sem reduzir o prazo original." : "Recomeça pelo mesmo número de meses do prazo.")
                    .font(.oFootnote).foregroundStyle(Color.oTextMuted)
            }
            CalcsOptionalDateField("Início da suspensão", date: $suspensionStart)
            if suspensionStart != nil {
                CalcsOptionalDateField("Fim da suspensão", date: $suspensionEnd)
                Text("Fim em branco: suspensão até o ajuizamento.").font(.oFootnote).foregroundStyle(Color.oTextMuted)
            }
        }
        .oCard()
        OSectionCard("Resultado", icon: .gavel) { prescriptionResult }
    }

    @ViewBuilder
    private var prescriptionResult: some View {
        if let firstDue, let lastDue, let filing {
            let input = RgpsTime.PrescriptionInput(months: months ?? 0, firstDue: firstDue, lastDue: lastDue, filing: filing,
                                                   interruption: interruption, interruptionHalf: half, suspensionStart: suspensionStart,
                                                   suspensionEnd: suspensionStart == nil ? nil : suspensionEnd)
            switch RgpsTime.prescription(input) {
            case let .failure(e):
                Text(e.message).font(.oSubheadline).foregroundStyle(Color.oDanger)
            case let .success(r):
                VStack(alignment: .leading, spacing: OSpace.sm) {
                    HStack(spacing: OSpace.sm) {
                        OBadge(r.status.label, tone: r.status == .none ? .success : r.status == .total ? .danger : .warning)
                        if r.status != .none {
                            Text("Corte na dívida: \(RgpsTime.formatDateBR(r.cutoff))").font(.oSubheadlineMedium).foregroundStyle(Color.oText)
                        }
                    }
                    .accessibilityIdentifier("calculations.prescricao.resultado")
                    ForEach(r.memory, id: \.self) { Text("• \($0)").font(.oFootnote).foregroundStyle(Color.oText) }
                    OButton("Copiar memória", icon: .copy, variant: .ghost, size: .small) {
                        UIPasteboard.general.string = r.memory.joined(separator: "\n")
                        toasts.success("Memória copiada.")
                    }
                }
            }
        } else {
            Text("Informe a primeira parcela, a última parcela e o ajuizamento.").font(.oSubheadline).foregroundStyle(Color.oTextMuted)
        }
    }
}

// MARK: - Simulador TC

private struct CalcsTcSimulatorTool: View {
    @State private var sex: RgpsSex?
    @State private var birth: LocalDate?
    @State private var target: RgpsCountKind = .comum
    @State private var until: LocalDate?
    @State private var periods: [RgpsTcPeriod] = [RgpsTcPeriod()]

    private var filled: [RgpsTcPeriod] { periods.filter { $0.start != nil || $0.end != nil } }

    private var sexOptions: [(RgpsSex?, String)] {
        var list: [(RgpsSex?, String)] = [(nil, "Escolha")]
        for s in RgpsSex.allCases { list.append((s, s.label)) }
        return list
    }

    private var result: Result<RgpsTcResult, RgpsToolError>? {
        guard let sex, let birth, !filled.isEmpty else { return nil }
        return RgpsSimulators.simulateTc(sex: sex, birth: birth, target: target, until: until, periods: filled, today: CalcDates.todaySP())
    }

    var body: some View {
        CalcsToolScaffold(title: "Simulador TC") {
            VStack(alignment: .leading, spacing: OSpace.md) {
                HStack(alignment: .top, spacing: OSpace.md) {
                    OSelectField("Sexo", selection: $sex, options: sexOptions)
                    CalcsOptionalDateField("Nascimento", date: $birth)
                }
                HStack(alignment: .top, spacing: OSpace.md) {
                    OSelectField("Contagem", selection: $target, options: RgpsCountKind.allCases.map { ($0, $0.label) })
                    CalcsOptionalDateField("Limitar até", date: $until, placeholder: "Hoje")
                }
                Text("Tempo e carência. Para benefícios e RMI, use RGPS Benefícios.").font(.oFootnote).foregroundStyle(Color.oTextMuted)
            }
            .oCard()
            Text("Períodos").oOverlineText()
            ForEach($periods) { $p in
                CalcsTcPeriodCard(period: $p, summary: rowSummary(p)) {
                    periods.removeAll { $0.id == p.id }
                    if periods.isEmpty { periods = [RgpsTcPeriod()] }
                }
            }
            OButton("Incluir período", icon: .plus, variant: .outline, size: .small) { periods.append(RgpsTcPeriod()) }
            OSectionCard("Resultado", icon: .history) { resultView }
        }
    }

    private func rowSummary(_ p: RgpsTcPeriod) -> String? {
        guard case let .success(r)? = result, let idx = filled.firstIndex(where: { $0.id == p.id }),
              let row = r.rows.first(where: { $0.index == idx }) else { return nil }
        return "\(RgpsTime.formatDuration(row.simple, full: true))\(row.concurrent ? " *" : "")"
    }

    @ViewBuilder
    private var resultView: some View {
        switch result {
        case .none:
            Text("Informe sexo, nascimento e períodos.").font(.oSubheadline).foregroundStyle(Color.oTextMuted)
        case let .failure(e)?:
            Text(e.message).font(.oSubheadline).foregroundStyle(Color.oDanger)
        case let .success(r)?:
            VStack(alignment: .leading, spacing: 0) {
                CalcsValueRow("Tempo simples", "\(RgpsTime.formatDuration(r.simple, full: true)) · \(RgpsTime.formatDayCount(r.simple))")
                ODivider()
                CalcsValueRow("Tempo para a contagem \(target.label.lowercased())",
                              "\(RgpsTime.formatDuration(r.converted, full: true)) · \(RgpsTime.formatDayCount(r.converted))", emphasis: true)
                    .accessibilityIdentifier("calculations.tc.convertido")
                ODivider()
                CalcsValueRow("Carência", "\(r.grace) \(r.grace == 1 ? "mês" : "meses")")
                ODivider()
                CalcsValueRow("Idade em \(RgpsTime.formatDateBR(r.until))", "\(r.age.years)a \(r.age.months)m \(r.age.days)d")
                ForEach(r.notes, id: \.self) { Text($0).font(.oCaption).foregroundStyle(Color.oTextMuted).padding(.top, 4) }
                if r.rows.contains(where: \.concurrent) {
                    Text("* Período com concomitância.").font(.oCaption).foregroundStyle(Color.oTextMuted).padding(.top, 4)
                }
            }
        }
    }
}

private struct CalcsTcPeriodCard: View {
    @Binding var period: RgpsTcPeriod
    let summary: String?
    let onRemove: () -> Void
    @State private var expanded = true

    var body: some View {
        VStack(alignment: .leading, spacing: OSpace.md) {
            HStack(spacing: OSpace.sm) {
                Button { withAnimation(.easeOut(duration: 0.2)) { expanded.toggle() } } label: {
                    HStack(spacing: OSpace.sm) {
                        IconView(expanded ? .angleDown : .angleRight, size: 14).foregroundStyle(Color.oTextMuted)
                        Text(period.description.isEmpty ? "Período" : period.description).font(.oCalloutMedium).foregroundStyle(Color.oText)
                        Spacer()
                        if let summary { Text(summary).font(.oCaption).monospacedDigit().foregroundStyle(Color.oTextMuted) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                OIconButton(.trashAlt, label: "Remover período", size: 16, tint: .oDanger, action: onRemove)
            }
            if expanded {
                CalcsAdaptiveRow {
                    CalcsOptionalDateField("Início", date: $period.start)
                    CalcsOptionalDateField("Término", date: $period.end)
                }
                OTextField("Descrição", text: $period.description)
                OSelectField("Enquadramento", selection: $period.kind, options: RgpsCountKind.allCases.map { ($0, $0.label) })
                OToggleRow("Contar carência", isOn: $period.countsForGrace)
                OToggleRow("Prioritário", isOn: $period.priority)
            }
        }
        .oCard(padding: OSpace.md)
    }
}

// MARK: - Simulador RMA

private struct CalcsRmaSimulatorTool: View {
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

    var body: some View {
        CalcsToolScaffold(title: "Simulador RMA") {
            if integration?.tables == false {
                OBanner("Tabelas de reajuste indisponíveis: a integração com a Fábrica de Cálculos está desligada.", tone: .warning)
            }
            VStack(alignment: .leading, spacing: OSpace.md) {
                CalcsAdaptiveRow {
                    CalcsOptionalDateField("DIB", date: $dib)
                    CalcsMonthField("Limitar até", value: $until)
                }
                CalcsDecimalField("Renda mensal inicial", value: $rmi)
                OToggleRow("Não ficar abaixo do mínimo", isOn: $floor)
                OToggleRow("Limitar ao teto", isOn: $ceiling)
                Text("Reajustes anuais (o primeiro proporcional), com piso e teto. Sem IRT e revisões.").font(.oFootnote).foregroundStyle(Color.oTextMuted)
                OButton("Projetar renda", icon: .chartLine, fullWidth: true, isLoading: loading) { Task { await project() } }
                    .disabled(integration?.tables == false)
                    .accessibilityIdentifier("calculations.rma.projetar")
            }
            .oCard()
            resultView
        }
        .task { integration = try? await CalculationsService(client: session.client).rgpsStatus() }
    }

    @ViewBuilder
    private var resultView: some View {
        switch result {
        case let .failure(e)?:
            OBanner(e.message, tone: .danger)
        case let .success(r)?:
            OSectionCard("Renda em \(CalcFormat.month(r.until))", icon: .chartLine) {
                VStack(alignment: .leading, spacing: OSpace.sm) {
                    Text(BR.money(r.rma)).font(.inter(24, .bold, relativeTo: .title2)).monospacedDigit().foregroundStyle(Color.oPrimaryText)
                    ForEach(r.rows, id: \.competencia) { row in
                        ODivider()
                        rmaRow(row)
                    }
                }
            }
        case .none:
            EmptyView()
        }
    }

    private func rmaRow(_ row: RgpsSimulators.RmaRow) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(CalcFormat.month(row.competencia)).font(.oCalloutMedium).monospacedDigit()
                Text("\(row.rate)%").font(.oFootnote).foregroundStyle(Color.oTextMuted)
                Spacer()
                Text("\(BR.money(row.before)) → \(BR.money(row.after))").font(.oSubheadline).monospacedDigit()
            }
            .foregroundStyle(Color.oText)
            let note = [row.note, row.source].compactMap { $0 }
            if !note.isEmpty {
                Text(note.joined(separator: " · ")).font(.oCaption).foregroundStyle(Color.oTextMuted)
            }
        }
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
                                               readjustments: r.compactMap(RgpsSimulators.ReadjustmentRow.init),
                                               limits: l.compactMap(RgpsSimulators.LimitRow.init))
        } catch {
            toasts.error(error)
        }
    }
}

// MARK: - Segmentador de PDF

private struct CalcsPdfSplitterTool: View {
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var file: PickedFile?
    @State private var ranges = ""
    @State private var importing = false
    @State private var runner = ActionRunner()
    @State private var previewer = FilePreviewer()
    @State private var output: [URL] = []
    @State private var showShare = false

    var body: some View {
        CalcsToolScaffold(title: "Segmentador PDF") {
            VStack(alignment: .leading, spacing: OSpace.md) {
                OButton(file == nil ? "Selecionar PDF" : "Trocar PDF", icon: .fileUpload, variant: .outline, fullWidth: true) { importing = true }
                    .accessibilityIdentifier("calculations.segmentador.arquivo")
                if let file {
                    HStack(spacing: OSpace.sm) {
                        IconView(.filePdf, size: 18).foregroundStyle(Color.oDanger)
                        Text(file.name).font(.oCallout).foregroundStyle(Color.oText).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Text(BR.fileSize(file.size)).font(.oCaption).foregroundStyle(Color.oTextMuted)
                    }
                }
                OTextField("Intervalos de páginas", text: $ranges, placeholder: "1-3, 4, 5-12", keyboard: .numbersAndPunctuation,
                           identifier: "calculations.segmentador.intervalos")
                Text("Um intervalo gera um PDF; vários, um ZIP. O arquivo não é enviado à Fábrica.").font(.oFootnote).foregroundStyle(Color.oTextMuted)
                OButton("Gerar segmentos", icon: .filePdf, fullWidth: true, isLoading: runner.isRunning) { Task { await run() } }
                    .accessibilityIdentifier("calculations.segmentador.gerar")
            }
            .oCard()
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf], allowsMultipleSelection: false) { result in
            guard case let .success(urls) = result, let url = urls.first else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else { return toasts.error("Não foi possível abrir o arquivo.") }
            file = PickedFile(name: url.lastPathComponent, data: data, mimeType: "application/pdf")
        }
        .filePreview(previewer)
        .sheet(isPresented: $showShare) { CalcsShareSheet(urls: output) }
    }

    private func run() async {
        guard let file else { return toasts.error("Selecione o PDF.") }
        guard !ranges.trimmingCharacters(in: .whitespaces).isEmpty else { return toasts.error("Informe os intervalos de páginas.") }
        var downloaded: DownloadedFile?
        let svc = CalculationsService(client: session.client)
        let text = ranges
        let name = file.name
        let data = file.data
        let ok = await runner.run { _ in downloaded = try await svc.splitPdf(fileName: name, data: data, ranges: text) }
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

private struct CalcsPatternExtractorTool: View {
    @Environment(ToastCenter.self) private var toasts
    @State private var pattern = "nb"
    @State private var custom = ""
    @State private var text = ""
    @State private var unique = true

    private var regex: String { pattern == "custom" ? custom : (RgpsPatterns.all.first { $0.key == pattern }?.regex ?? "") }
    private var matches: [String]? { regex.isEmpty || text.isEmpty ? [] : RgpsPatterns.matches(pattern: regex, in: text, unique: unique) }
    private var patternOptions: [(String, String)] { RgpsPatterns.all.map { ($0.key, $0.label) } + [("custom", "Expressão regular personalizada")] }

    var body: some View {
        CalcsToolScaffold(title: "Extrator de padrões") {
            VStack(alignment: .leading, spacing: OSpace.md) {
                OSelectField("Padrão", selection: $pattern, options: patternOptions)
                if pattern == "custom" {
                    OTextField("Expressão regular", text: $custom, placeholder: "\\d{2}/\\d{4}",
                               error: matches == nil ? "Expressão regular inválida." : nil, autocapitalization: .never)
                }
                OTextArea("Texto", text: $text, placeholder: "Cole aqui o texto do CNIS, da carta de concessão ou do processo.", minHeight: 160,
                          identifier: "calculations.extrator.texto")
                OToggleRow("Sem repetições", isOn: $unique)
            }
            .oCard()
            if let matches, !matches.isEmpty {
                OSectionCard("\(matches.count) \(matches.count == 1 ? "ocorrência" : "ocorrências")", icon: .highlighter) {
                    OButton("Copiar", icon: .copy, variant: .ghost, size: .small) {
                        UIPasteboard.general.string = matches.joined(separator: "\n")
                        toasts.success(matches.count == 1 ? "Ocorrência copiada." : "Ocorrências copiadas.")
                    }
                } content: {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(matches.prefix(500).enumerated()), id: \.offset) { i, m in
                            Text("\(i + 1). \(m)").font(.oCallout).monospacedDigit().foregroundStyle(Color.oText).textSelection(.enabled)
                        }
                    }
                }
            }
        }
    }
}
