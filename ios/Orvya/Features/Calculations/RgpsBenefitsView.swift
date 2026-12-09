import OrvyaKit
import SwiftUI
import UniformTypeIdentifiers

/// RGPS Benefícios: tempo de contribuição, análise de benefícios (regras da EC 103/2019) e RMI, pela Fábrica de Cálculos.
struct RgpsBenefitsView: View {
    static let inputKeys = ["dataApuracao", "der", "fatoGerador", "dataAcidente", "dadosSegurado", "opcoesContagem", "periodosContribuicao", "periodosPcd",
                            "salarios", "salariosAnoCivil", "processo", "marcoTemporal", "aplicarIrsmFev94", "calcularRmiPcdComRegraAnterior",
                            "criterioSalarioMaternidade", "descarteManual", "beneficios"]

    static func defaults() -> [String: JSONValue] {
        [
            "dataApuracao": .string(CalcDates.todaySP().iso),
            "der": .null,
            "dadosSegurado": .object(["nascimento": .string(""), "sexo": .string(""), "tipo": .string("COMUM")]),
            "opcoesContagem": .object(["especie": .number(42)]),
            "periodosContribuicao": .array([]),
            "periodosPcd": .array([]),
            "processo": .object([:]),
        ]
    }

    static func newPeriod() -> [String: JSONValue] {
        ["dataInicial": .string(""), "dataFinal": .string(""), "descricao": .string(""), "formaContagem": .string("COMUM"), "naturezaVinculo": .string("EMPREGADO"),
         "motivoContagem": .string("NAO_DEFINIDO"), "contarCarencia": .bool(true), "prioritario": .bool(false), "salarios": .array([])]
    }

    let prefillMatterId: String?
    let prefillContactId: String?

    @Environment(SessionStore.self) private var session
    @State private var model: RgpsEditorModel
    @State private var previewer = FilePreviewer()
    @State private var pendingCnis: JSONValue?
    /// Períodos de deficiência abertos (o recém-incluído abre já com os campos).
    @State private var expandedPcd: Set<Int> = []

    init(id: String?, prefillMatterId: String? = nil, prefillContactId: String? = nil) {
        self.prefillMatterId = prefillMatterId
        self.prefillContactId = prefillContactId
        _model = State(initialValue: RgpsEditorModel(kind: "BENEFICIOS", id: id, defaults: RgpsBenefitsView.defaults))
    }

    private var readOnly: Bool { session.me?.isReadOnly == true }
    private var editable: Bool { model.editable(readOnly: readOnly) && !model.isRunning }
    private var especie: Int? { model.value("opcoesContagem.especie")?.intValue }
    private var tipo: String { model.value("dadosSegurado.tipo")?.stringValue ?? "COMUM" }

    var body: some View {
        Group {
            if session.me?.flag("rgpsCalculations") != true {
                CalcPlanUnavailable(message: "Os cálculos previdenciários ainda não estão disponíveis para este escritório.")
            } else if model.id != nil && model.detail == nil {
                if let e = model.loadError { ErrorStateView(error: e) { await model.load() } } else { LoadingStateView() }
            } else {
                form
            }
        }
        .modifier(RgpsEditorChrome(model: model, title: "RGPS Benefícios", previewer: previewer))
        .task { await model.start(client: session.client, prefillMatterId: prefillMatterId, prefillContactId: prefillContactId) }
        .confirmationDialog("Substituir os períodos?", isPresented: Binding(get: { pendingCnis != nil }, set: { if !$0 { pendingCnis = nil } }), titleVisibility: .visible) {
            Button("Substituir") { if let r = pendingCnis { applyCnis(r) }; pendingCnis = nil }
            Button("Cancelar", role: .cancel) { pendingCnis = nil }
        } message: {
            Text("Os períodos e salários do extrato CNIS vão substituir os períodos atuais do cálculo.")
        }
    }

    private var form: some View {
        Form {
            Group {
                RgpsNoticesSection(model: model)
                RgpsLinksSection(model: model, calcType: .calcTempo, calcKeys: Self.inputKeys, editable: editable)
                seguradoSection
                beneficioSection
                periodsSection
                if tipo == "PCD" { pcdSection }
                Section {
                    TextField("Nome do cálculo", text: model.text("processo.nomeCalculo", max: 200))
                    TextField("Número do processo", text: model.text("processo.numero", max: 30))
                    TextField("Parte autora", text: model.text("processo.autor", max: 200))
                } header: {
                    Text("Identificação no demonstrativo")
                } footer: {
                    Text("Aparece só no PDF da Fábrica. Envie apenas o necessário.")
                }
                .disabled(!editable)
                RgpsBenefitsResultSections(detail: model.detail)
                RgpsOutputsSection(model: model, previewer: previewer)
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .scrollDismissesKeyboard(.interactively)
        .refreshable { if !model.dirty { await model.load() } }
        .accessibilityIdentifier("calculations.rgps.beneficios")
    }

    private var seguradoSection: some View {
        Section("Segurado e datas") {
            CalcDateField(title: "Data de nascimento", date: model.requiredDate("dadosSegurado.nascimento"), allowsClear: false, identifier: "calculations.rgps.nascimento")
            Picker("Sexo", selection: model.choice("dadosSegurado.sexo", default: "")) {
                Text("Escolha").tag("")
                Text("Feminino").tag("F")
                Text("Masculino").tag("M")
            }
            .accessibilityIdentifier("calculations.rgps.sexo")
            Picker("Tipo de segurado", selection: model.choice("dadosSegurado.tipo", default: "COMUM")) {
                ForEach(RgpsLabels.tipoSegurado) { o in Text(o.label).tag(o.value) }
            }
            CalcDateField(title: "Data de apuração", date: model.requiredDate("dataApuracao"), allowsClear: false)
            CalcDateField(title: "DER", date: model.date("der"))
            CalcDateField(title: "Fato gerador", date: model.date("fatoGerador"))
            if especie == 93 { CalcDateField(title: "Data do acidente", date: model.date("dataAcidente")) }
        }
        .disabled(!editable)
    }

    private var beneficioSection: some View {
        Section("Benefício e opções de contagem") {
            Picker("Espécie", selection: Binding(get: { especie ?? 0 }, set: { model.set("opcoesContagem.especie", $0 == 0 ? .null : .number(Double($0))) })) {
                Text("Escolha").tag(0)
                ForEach(RgpsLabels.especies, id: \.code) { e in Text("\(e.code) — \(e.label)").tag(e.code) }
            }
            .accessibilityIdentifier("calculations.rgps.especie")
            CalcOptionalPicker(title: "Marco da carência", options: RgpsLabels.marcoCarencia, selection: model.optionalText("opcoesContagem.marcoCarencia"))
            if tipo == "PCD" && especie == 41 {
                CalcOptionalPicker(title: "Requisito da aposentadoria por idade PcD", options: RgpsLabels.requisitoB41Pcd, selection: model.optionalText("opcoesContagem.requisitoB41Pcd"))
            }
            if [21, 25, 93].contains(especie ?? 0) {
                CalcIntegerField("Número de dependentes", value: model.int("opcoesContagem.numeroDependentes"))
            }
            if [36, 94].contains(especie ?? 0) {
                Picker("Percentual do auxílio-acidente", selection: Binding(
                    get: { model.value("opcoesContagem.coeficienteAuxilioAcidente")?.doubleValue.map { String($0) } ?? "" },
                    set: { model.set("opcoesContagem.coeficienteAuxilioAcidente", Double($0).map(JSONValue.number)) })) {
                    Text("Padrão da Fábrica").tag("")
                    Text("30%").tag("0.3")
                    Text("40%").tag("0.4")
                    Text("60%").tag("0.6")
                }
            }
            Toggle("Analisar todos os grupos de benefícios", isOn: Binding(get: { model.options.porGrupos == true }, set: { model.options.porGrupos = $0 }))
            Toggle("Calcular também a RMI", isOn: Binding(get: { model.options.calcularRmi == true }, set: { model.options.calcularRmi = $0 }))
            Toggle("Carência após a EC 103 nos programados", isOn: model.bool("opcoesContagem.carenciaAposEc103"))
            Toggle("Fator previdenciário após a EC 103", isOn: model.bool("opcoesContagem.aplicarFatorAposEc103"))
            Toggle("Incorporar a prorrogação de 120 contribuições", isOn: model.bool("opcoesContagem.incorporar120Contribuicoes"))
            if [31, 32].contains(especie ?? 0) { Toggle("Isenção de carência (B31/B32)", isOn: model.bool("opcoesContagem.isencaoCarenciaB31ouB32")) }
            if especie == 41 && tipo == "RURICOLA" { Toggle("Contagem multiplicada da carência rural (Lei 11.718/2008)", isOn: model.bool("opcoesContagem.aplicarArt3Lei11718")) }
            if especie == 46 { Toggle("Dispensar a idade do art. 19, § 1º, I, da EC 103", isOn: model.bool("opcoesContagem.exigirIdadeMinimaB46Ec103")) }
            DisclosureGroup("Análise de recolhimentos") {
                exclusion("analisarCompetenciasAbaixoDoMinimoAposEc103", "inicioExclusaoAbaixoMinimoEc103", "efeitosExclusaoAbaixoMinimoEc103", "Excluir competências abaixo do mínimo após a EC 103", RgpsLabels.efeitosExclusaoEc103)
                exclusion("analisarRecolhimentosAbaixoDoMinimo", "inicioAnaliseRecolhimentosAbaixoDoMinimo", "efeitosExclusaoRecolhimentosAbaixoDoMinimo", "Excluir recolhimentos de CI/facultativo abaixo do mínimo", RgpsLabels.efeitosExclusao)
                exclusion("analisarRecolhimentosEmAtraso", "inicioAnaliseRecolhimentosEmAtraso", "efeitosExclusaoRecolhimentosEmAtraso", "Excluir recolhimentos em atraso", RgpsLabels.efeitosExclusao)
                exclusion("excluirRecolhidoAposFatoGerador", "inicioExclusaoRecolhidoAposFatoGerador", "efeitosExclusaoRecolhidoAposFatoGerador", "Excluir recolhimentos feitos após o fato gerador", RgpsLabels.efeitosExclusao)
            }
            if model.options.calcularRmi == true {
                CalcOptionalPicker(title: "Marco temporal da RMI", options: RgpsLabels.marcosTemporais, selection: model.optionalText("marcoTemporal"), noneLabel: "Todos os marcos")
                CalcOptionalPicker(title: "Salário-maternidade", options: RgpsLabels.criterioSalarioMaternidade, selection: model.optionalText("criterioSalarioMaternidade"))
                Toggle("Aplicar o IRSM de fevereiro de 1994", isOn: model.bool("aplicarIrsmFev94"))
                if tipo == "PCD" { Toggle("PcD também pela regra anterior (Lei 9.876/1999)", isOn: model.bool("calcularRmiPcdComRegraAnterior")) }
            }
        }
        .disabled(!editable)
    }

    @ViewBuilder
    private func exclusion(_ flag: String, _ start: String, _ effects: String, _ label: String, _ options: [RgpsOption]) -> some View {
        Toggle(label, isOn: model.bool("opcoesContagem.\(flag)"))
        if model.value("opcoesContagem.\(flag)")?.boolValue == true {
            TextField("A partir da competência (AAAA-MM)", text: Binding(
                get: { model.value("opcoesContagem.\(start)")?.stringValue ?? "" },
                set: { model.set("opcoesContagem.\(start)", $0.isEmpty ? .null : .string(String($0.prefix(7)))) }))
                .keyboardType(.numbersAndPunctuation)
            CalcOptionalPicker(title: "Efeitos", options: options, selection: model.optionalText("opcoesContagem.\(effects)"))
        }
    }

    private var periodsSection: some View {
        let periods = model.array("periodosContribuicao")
        let salaries = model.array("salariosAnoCivil").count
        return Section {
            RgpsReadingButton(type: .cnis, label: "Importar CNIS", allowed: [.pdf, .plainText], disabled: !editable || model.integration?.active != true) { r in
                if periods.isEmpty { applyCnis(r) } else { pendingCnis = r }
            }
            ForEach(Array(periods.indices), id: \.self) { i in
                NavigationLink {
                    RgpsPeriodEditor(model: model, index: i, editable: editable)
                } label: {
                    periodRow(periods[i], index: i)
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    if editable {
                        Button(role: .destructive) {
                            var list = model.array("periodosContribuicao")
                            if list.indices.contains(i) { list.remove(at: i) }
                            model.setArray("periodosContribuicao", list)
                        } label: {
                            Label("Remover", systemImage: OrvyaIcon.delete)
                        }
                    }
                }
            }
            if editable {
                Button {
                    model.setArray("periodosContribuicao", periods + [.object(Self.newPeriod())])
                } label: { Label("Incluir período", systemImage: "plus") }
                    .orvyaAddField()
                    .accessibilityIdentifier("calculations.rgps.periodo.incluir")
            }
        } header: {
            Text("Períodos de contribuição")
        } footer: {
            if !periods.isEmpty {
                Text("\(periods.count) \(periods.count == 1 ? "período" : "períodos")\(salaries > 0 ? " · \(salaries) salários consolidados por ano civil" : "")")
            }
        }
    }

    private func periodRow(_ p: JSONValue, index: Int) -> some View {
        let salaryCount = p["salarios"]?.arrayValue?.count ?? 0
        let salaryText: String? = salaryCount == 0 ? nil : (salaryCount == 1 ? "1 salário" : "\(salaryCount) salários")
        return VStack(alignment: .leading, spacing: 2) {
            Text("\(index + 1). \(p["descricao"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 } ?? "Período")")
                .foregroundStyle(p["excluido"]?.boolValue == true ? Color.secondary : Color.orvyaInk)
            Text([
                "\(CalcMoney.date(p["dataInicial"]?.stringValue)) a \(CalcMoney.date(p["dataFinal"]?.stringValue))",
                RgpsLabels.label(RgpsLabels.formaContagem, p["formaContagem"]?.stringValue),
                salaryText,
            ].compactMap { $0 }.joined(separator: " · "))
            .font(.orvya(.caption))
            .foregroundStyle(.secondary)
        }
    }

    private var pcdSection: some View {
        let rows = model.array("periodosPcd")
        return Section {
            // Um grupo por período, como os outros débitos dos atrasados, com cada campo na própria linha: com as duas
            // datas na mesma linha, um toque acionava os dois "Definir" de uma vez.
            ForEach(Array(rows.indices), id: \.self) { i in
                DisclosureGroup(isExpanded: Binding(get: { expandedPcd.contains(i) }, set: { open in
                    if open { expandedPcd.insert(i) } else { expandedPcd.remove(i) }
                })) {
                    CalcDateField(title: "Início", date: model.requiredDate("periodosPcd.\(i).dataInicial"), allowsClear: false)
                    CalcDateField(title: "Término", date: model.requiredDate("periodosPcd.\(i).dataFinal"), allowsClear: false)
                    Picker("Grau", selection: model.choice("periodosPcd.\(i).grauDeficiencia", default: "LEVE")) {
                        ForEach(RgpsLabels.grauDeficiencia) { o in Text(o.label).tag(o.value) }
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Período \(i + 1)").foregroundStyle(Color.orvyaInk)
                        Text(pcdSummary(rows[i])).font(.orvya(.caption)).foregroundStyle(.secondary)
                    }
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    if editable {
                        Button(role: .destructive) {
                            var list = model.array("periodosPcd")
                            if list.indices.contains(i) { list.remove(at: i) }
                            model.setArray("periodosPcd", list)
                            expandedPcd = []
                        } label: {
                            Label("Remover", systemImage: OrvyaIcon.delete)
                        }
                    }
                }
            }
            if editable {
                Button {
                    expandedPcd.insert(rows.count)
                    model.setArray("periodosPcd", rows + [.object(["dataInicial": .string(""), "dataFinal": .string(""), "grauDeficiencia": .string("LEVE")])])
                } label: { Label("Incluir período de deficiência", systemImage: "plus") }
                    .orvyaAddField()
            }
        } header: {
            Text("Períodos de deficiência")
        } footer: {
            Text("Grau da deficiência em cada período (LC 142/2013).")
        }
        .disabled(!editable)
    }

    /// "01/01/2010 a 31/12/2015 · Moderada", no título do período de deficiência.
    private func pcdSummary(_ p: JSONValue) -> String {
        let grade = RgpsLabels.label(RgpsLabels.grauDeficiencia, p["grauDeficiencia"]?.stringValue) ?? "Leve"
        return "\(CalcMoney.date(p["dataInicial"]?.stringValue)) a \(CalcMoney.date(p["dataFinal"]?.stringValue)) · \(grade)"
    }

    private func applyCnis(_ r: JSONValue) {
        let periods = (r["periodosContribuicao"]?.arrayValue ?? []).map { p -> JSONValue in
            var merged = Self.newPeriod()
            for (k, v) in p.objectValue ?? [:] { merged[k] = v }
            return .object(merged)
        }
        model.setArray("periodosContribuicao", periods)
        model.setArray("salariosAnoCivil", r["salariosAnoCivil"]?.arrayValue ?? [])
        if let birth = r["dadosSegurado"]?["nascimento"]?.stringValue, !birth.isEmpty { model.set("dadosSegurado.nascimento", .string(birth)) }
        if model.description.isEmpty, let name = r["dadosSegurado"]?["nome"]?.stringValue, !name.isEmpty {
            model.description = "RGPS Benefícios — \(name)"
        }
    }
}

/// Edição de um período de contribuição: datas, descrição, contagem, vínculo, carência, prioridade, motivo e salários.
struct RgpsPeriodEditor: View {
    @Bindable var model: RgpsEditorModel
    let index: Int
    let editable: Bool

    @State private var salariesText = ""
    @State private var salaryErrors: [String] = []
    @State private var editingSalaries = false

    init(model: RgpsEditorModel, index: Int, editable: Bool) {
        _model = Bindable(model)
        self.index = index
        self.editable = editable
    }

    private func p(_ key: String) -> String { "periodosContribuicao.\(index).\(key)" }

    var body: some View {
        Form {
            Group {
                Section {
                    CalcDateField(title: "Início", date: model.requiredDate(p("dataInicial")), allowsClear: false, identifier: "calculations.rgps.periodo.inicio")
                    CalcDateField(title: "Término", date: model.requiredDate(p("dataFinal")), allowsClear: false, identifier: "calculations.rgps.periodo.fim")
                    TextField("Descrição", text: model.text(p("descricao")))
                    Picker("Contagem", selection: model.choice(p("formaContagem"), default: "COMUM")) {
                        ForEach(RgpsLabels.formaContagem) { o in Text(o.label).tag(o.value) }
                    }
                    CalcOptionalPicker(title: "Vínculo", options: RgpsLabels.naturezaVinculo, selection: model.optionalText(p("naturezaVinculo")), noneLabel: "—")
                    Toggle("Contar carência", isOn: model.bool(p("contarCarencia")))
                    Toggle("Prioritário", isOn: model.bool(p("prioritario")))
                }
                Section("Motivo da contagem e observações") {
                    Picker("Motivo da contagem", selection: model.choice(p("motivoContagem"), default: "NAO_DEFINIDO")) {
                        ForEach(RgpsLabels.motivoContagem) { o in Text(o.label).tag(o.value) }
                    }
                    CalcDateField(title: "Computável desde", date: model.date(p("computavelDesde")))
                    TextField("Observação", text: model.text(p("observacao")), axis: .vertical)
                }
                Section {
                    Button {
                        salariesText = RgpsSalaries.text(model.array(p("salarios")))
                        salaryErrors = []
                        editingSalaries = true
                    } label: {
                        LabeledContent("Salários de contribuição") {
                            let n = model.array(p("salarios")).count
                            Text(n == 0 ? "Incluir" : (n == 1 ? "1 salário" : "\(n) salários"))
                        }
                    }
                    // Linha de valor, como as demais do formulário: o rótulo em cinza escuro, sem o azul de botão.
                    .foregroundStyle(Color.orvyaInk)
                    .accessibilityIdentifier("calculations.rgps.periodo.salarios")
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .disabled(!editable)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Período \(index + 1)")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $editingSalaries) {
            NavigationStack {
                Form {
                    Group {
                        Section {
                            TextField("01/2020 2.500,00", text: $salariesText, axis: .vertical)
                                .lineLimit(8...20)
                                .font(.orvya(.body).monospacedDigit())
                                .keyboardType(.numbersAndPunctuation)
                        } header: {
                            Text("Uma competência por linha")
                        } footer: {
                            Text("Ex.: 01/2020 2.500,00. Cole a coluna de remunerações do CNIS ou de uma planilha.")
                        }
                        if !salaryErrors.isEmpty {
                            Section { ForEach(salaryErrors.prefix(8), id: \.self) { Text($0).foregroundStyle(Color.statusDanger) } }
                        }
                    }
                    .orvyaRowDividers()
                }
                .orvyaCanvas()
                .scrollDismissesKeyboard(.interactively)
                .navigationTitle("Salários do período")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Group { SheetCloseButton("Cancelar") { editingSalaries = false } }.orvyaHeaderTint() }
                }
                .orvyaBottomAction("Aplicar salários", identifier: "calculations.rgps.salarios.aplicar") {
                    let parsed = RgpsSalaries.parse(salariesText)
                    if !parsed.errors.isEmpty { salaryErrors = parsed.errors; return }
                    model.setArray(p("salarios"), parsed.salaries)
                    editingSalaries = false
                }
            }
        }
    }
}

// MARK: - Resultado

/// Resultado da Fábrica: tempo de contribuição e benefícios (um bloco ou por grupo) e RMI.
struct RgpsBenefitsResultSections: View {
    let detail: RgpsDetail?

    var body: some View {
        if let d = detail, d.status == "COMPUTED", let r = d.result {
            if r["porGrupos"]?.boolValue == true, let groups = r["tempo"]?.arrayValue {
                Section("Resultado por grupo de benefícios") {
                    ForEach(Array(groups.enumerated()), id: \.offset) { _, g in
                        let tipo = g["tipo"]?.stringValue
                        let cumpridos = g["resultado"]?["beneficios"]?["cumpridos"]?.arrayValue?.count ?? 0
                        DisclosureGroup("\(RgpsLabels.especieLabel(g["especie"]?.intValue)) · segurado \(tipo == "PCD" ? "com deficiência" : tipo == "RURICOLA" ? "rurícola" : "comum") · \(cumpridos) com requisitos cumpridos") {
                            RgpsTempoView(tempo: g["resultado"])
                        }
                    }
                }
            } else if let tempo = r["tempo"], tempo.objectValue != nil {
                Section("Resultado: tempo de contribuição e benefícios") { RgpsTempoView(tempo: tempo) }
            }
            if let erro = r["rmiErro"]?.stringValue, !erro.isEmpty {
                Section { BannerView(text: "A RMI não foi calculada. \(erro)", tone: .warning) }
            }
            if let blocks = r["rmi"]?.arrayValue, !blocks.isEmpty {
                Section("Resultado: renda mensal inicial") {
                    ForEach(Array(blocks.enumerated()), id: \.offset) { _, b in RgpsRmiBlock(block: b) }
                }
            }
        }
    }
}

struct RgpsTempoView: View {
    let tempo: JSONValue?
    static let requisitos = ["carencia", "idade", "tempo", "pontos", "pedagio", "tempoDeficiencia", "deficiencia", "qualidadeSegurado", "imediatidade"]

    var body: some View {
        let t = tempo?["totais"]
        if let t {
            LabeledContent("Tempo simples", value: t["simples"]?.intValue.map { "\(RgpsTime.formatDuration($0, full: true)) (\(BR.integer($0)) dias)" } ?? "—")
            LabeledContent("Tempo convertido", value: t["convertido"]?.intValue.map { "\(RgpsTime.formatDuration($0, full: true)) (\(BR.integer($0)) dias)" } ?? "—")
            LabeledContent("Carência", value: t["carencia"]?.intValue.map { "\($0) \($0 == 1 ? "contribuição" : "contribuições")\(t["carenciaRural"]?.intValue.map { " · rural: \($0)" } ?? "")" } ?? "—")
            LabeledContent("Idade na apuração", value: t["idade"]?.doubleValue.map { "\(Int($0)) anos" } ?? "—")
        }
        benefitList("Benefícios com requisitos cumpridos", tempo?["beneficios"]?["cumpridos"]?.arrayValue, tone: .success)
        benefitList("Possível reafirmação da DER (Tema 995/STJ)", tempo?["beneficios"]?["possivelReafirmacao"]?.arrayValue, tone: .warning)
        if let nao = tempo?["beneficios"]?["naoCumpridos"]?.arrayValue, !nao.isEmpty {
            DisclosureGroup("Benefícios sem requisitos cumpridos (\(nao.count))") { benefitList(nil, nao, tone: .neutral) }
        }
        if let periods = tempo?["dadosPeriodos"]?.arrayValue, !periods.isEmpty {
            DisclosureGroup("Períodos analisados (\(periods.count))") {
                ForEach(Array(periods.enumerated()), id: \.offset) { _, p in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(CalcMoney.date(p["dataInicial"]?.stringValue)) a \(CalcMoney.date(p["dataFinal"]?.stringValue)) · \(p["descricao"]?.stringValue ?? "")")
                            .font(.orvya(.subheadline))
                            .foregroundStyle(p["excluido"]?.boolValue == true ? Color.secondary : Color.orvyaInk)
                        Text([
                            RgpsLabels.label(RgpsLabels.formaContagem, p["formaContagem"]?.stringValue),
                            p["fatorConversao"]?.doubleValue.map { "fator \(CalcMoney.number($0))" },
                            p["tempoSimples"]?.intValue.map { "simples \(RgpsTime.formatDuration($0, full: true))" },
                            p["tempoConvertido"]?.intValue.map { "convertido \(RgpsTime.formatDuration($0, full: true))" },
                            p["carencia"]?.intValue.map { "carência \($0)" },
                        ].compactMap { $0 }.joined(separator: " · "))
                        .font(.orvya(.caption))
                        .foregroundStyle(.secondary)
                        ForEach((p["notas"]?.arrayValue ?? []).compactMap(\.stringValue), id: \.self) { Text($0).font(.orvya(.caption2)).foregroundStyle(.secondary) }
                    }
                }
            }
        }
        if let lines = t?["demonstrativo"]?.arrayValue, lines.contains(where: { $0.stringValue != nil }) {
            DisclosureGroup("Demonstrativo dos totais") {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, l in
                    Text(l.stringValue ?? "\(l["rotulo"]?.stringValue ?? ""): \(l["simples"]?.intValue.map { RgpsTime.formatDuration($0, full: true) } ?? "—")")
                        .font(.orvya(.footnote))
                }
            }
        }
    }

    @ViewBuilder
    private func benefitList(_ title: String?, _ items: [JSONValue]?, tone: StatusTone) -> some View {
        if let items, !items.isEmpty {
            if let title { Text(title).font(.orvya(.subheadline, weight: .semibold)) }
            ForEach(Array(items.enumerated()), id: \.offset) { _, b in
                let ap = b["dadosApuracao"]?["naApuracao"]
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        StatusBadge(text: RgpsLabels.especieLabel(b["especie"]?.intValue), tone: tone)
                    }
                    if let desc = b["descricao"]?.stringValue { Text(desc).font(.orvya(.subheadline)) }
                    if let f = b["fundamento"]?.stringValue { Text(f).font(.orvya(.caption)).foregroundStyle(.secondary) }
                    ForEach(Self.requisitos, id: \.self) { key in
                        if let req = ap?[key], let res = req["resultado"], res != .null {
                            Label {
                                Text("\(req["rotulo"]?.stringValue ?? key): \(res["porExtenso"]?.stringValue ?? "")\(res["nota"]?.stringValue.map { " (\($0))" } ?? "")")
                                    .font(.orvya(.caption))
                            } icon: {
                                Image(systemName: res["cumprido"]?.boolValue == true ? "checkmark" : "xmark")
                                    .foregroundStyle(res["cumprido"]?.boolValue == true ? Color.statusSuccess : .secondary)
                            }
                        }
                    }
                    if let coef = ap?["coeficiente"]?["valor"]?.doubleValue {
                        Text("Coeficiente: \(CalcMoney.number(coef * (coef <= 1 ? 100 : 1)))%\(ap?["fatorPrevidenciario"]?["valor"]?.doubleValue.map { " · Fator previdenciário: \(CalcMoney.number($0, digits: 4))\(ap?["fatorPrevidenciario"]?["aplicar"]?.boolValue == true ? "" : " (não aplicado)")" } ?? "")")
                            .font(.orvya(.caption))
                            .foregroundStyle(.secondary)
                    }
                    if let alerta = b["alerta"]?.stringValue { Text(alerta).font(.orvya(.caption)).foregroundStyle(Color.statusWarning) }
                }
            }
        }
    }
}

struct RgpsRmiBlock: View {
    let block: JSONValue

    var body: some View {
        let marco = block["marcoTemporal"]?.stringValue
        VStack(alignment: .leading, spacing: 6) {
            Text(RgpsLabels.label(RgpsLabels.marcosTemporais, marco) ?? "Marco temporal").font(.orvya(.subheadline, weight: .semibold))
            if let maior = block["maiorRmi"]?.doubleValue { Text("Maior RMI: \(CalcMoney.brl(maior))").font(.orvya(.subheadline)) }
            if block["conclusao"]?["completo"]?.boolValue == false { StatusBadge(text: "Descartes interrompidos pelo limite", tone: .warning) }
            if let aviso = block["aviso"]?.stringValue { Text(aviso).font(.orvya(.caption)).foregroundStyle(.secondary) }
            ForEach(Array((block["beneficiosMaisVantajosos"]?.arrayValue ?? []).enumerated()), id: \.offset) { _, x in
                let rmi = x["dadosRmi"]
                VStack(alignment: .leading, spacing: 2) {
                    Text(RgpsLabels.especieLabel(x["especie"]?.intValue)).font(.orvya(.subheadline))
                    if let f = x["fundamento"]?.stringValue { Text(f).font(.orvya(.caption)).foregroundStyle(.secondary) }
                    LabeledContent("PBC", value: "\(CalcMoney.ym(rmi?["competenciaInicial"]?.stringValue)) a \(CalcMoney.ym(rmi?["competenciaFinal"]?.stringValue))")
                    LabeledContent("Média", value: CalcMoney.brl(rmi?["media"]?.doubleValue))
                    LabeledContent("Salário de benefício", value: CalcMoney.brl(rmi?["salarioBeneficio"]?.doubleValue))
                    LabeledContent("Coeficiente", value: rmi?["coeficiente"]?.doubleValue.map { "\(CalcMoney.number($0 * ($0 <= 1 ? 100 : 1)))%" } ?? "—")
                    LabeledContent("RMI", value: CalcMoney.brl(rmi?["rmi"]?.doubleValue))
                    LabeledContent("RMI reajustada", value: CalcMoney.brl(rmi?["rmiReajustada"]?.doubleValue))
                }
                .font(.orvya(.caption))
                .padding(.leading, 8)
            }
        }
    }
}
