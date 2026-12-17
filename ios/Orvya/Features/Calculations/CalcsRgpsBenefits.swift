import OrvyaKit
import SwiftUI
import UniformTypeIdentifiers

// RGPS Benefícios (web: rgps/BenefitsPage): tempo de contribuição, análise de benefícios (regras da EC 103/2019) e RMI,
// calculados pela Fábrica de Cálculos. Em abas: dados, períodos de contribuição e resultado.

/// Entrada padrão e chaves da calculadora (fora da View, sem isolamento de ator).
enum CalcsRgpsBenefitsDefaults {
    static let inputKeys = ["dataApuracao", "der", "fatoGerador", "dataAcidente", "dadosSegurado", "opcoesContagem", "periodosContribuicao",
                            "periodosPcd", "salarios", "salariosAnoCivil", "processo", "marcoTemporal", "aplicarIrsmFev94",
                            "calcularRmiPcdComRegraAnterior", "criterioSalarioMaternidade", "descarteManual", "beneficios"]

    static func input() -> [String: JSONValue] {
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
        ["dataInicial": .string(""), "dataFinal": .string(""), "descricao": .string(""), "formaContagem": .string("COMUM"),
         "naturezaVinculo": .string("EMPREGADO"), "motivoContagem": .string("NAO_DEFINIDO"), "contarCarencia": .bool(true),
         "prioritario": .bool(false), "salarios": .array([])]
    }

    static func especieOptions() -> [(Int, String)] {
        [(0, "Escolha")] + RgpsLabels.especies.map { ($0.code, "\($0.code) — \($0.label)") }
    }
}

struct CalcsRgpsBenefitsScreen: View {
    @Environment(SessionStore.self) private var session
    @State private var model: CalcsRgpsModel
    @State private var previewer = FilePreviewer()
    @State private var tab = 0
    @State private var pendingCnis: JSONValue?

    init(id: String?) {
        _model = State(initialValue: CalcsRgpsModel(kind: "BENEFICIOS", id: id, defaults: CalcsRgpsBenefitsDefaults.input))
    }

    private var readOnly: Bool { session.me?.isReadOnly == true }
    private var editable: Bool { model.editable(readOnly: readOnly) && !model.isRunning }

    var body: some View {
        Group {
            if session.me?.flag("rgpsCalculations") != true {
                CalcsPlanUnavailable(message: "Os cálculos previdenciários ainda não estão disponíveis para este escritório.")
            } else if !model.isLoaded {
                if let e = model.loadError {
                    OErrorState(error: e) { await model.load() }
                } else {
                    OLoadingView()
                }
            } else {
                content
            }
        }
        .modifier(CalcsRgpsChrome(model: model, title: "RGPS Benefícios", previewer: previewer))
        .confirmationDialog("Substituir os períodos?", isPresented: isPresent($pendingCnis), titleVisibility: .visible) {
            Button("Substituir") {
                if let r = pendingCnis { applyCnis(r) }
                pendingCnis = nil
            }
            Button("Cancelar", role: .cancel) { pendingCnis = nil }
        } message: {
            Text("Os períodos e salários do extrato CNIS vão substituir os períodos atuais do cálculo.")
        }
        .onChange(of: model.detail?.status) { old, new in
            if new == "COMPUTED", old != "COMPUTED" { tab = 2 }
        }
    }

    private var content: some View {
        VStack(spacing: 0) {
            OTabs(selection: $tab, tabs: [
                (value: 0, title: "Dados", count: nil),
                (value: 1, title: "Períodos", count: model.array("periodosContribuicao").count),
                (value: 2, title: "Resultado", count: nil),
            ])
            .background(Color.oBackground)
            ScrollView {
                VStack(alignment: .leading, spacing: OSpace.lg) {
                    CalcsRgpsNotices(model: model)
                    switch tab {
                    case 0: dataTab
                    case 1:
                        CalcsRgpsPeriodsTab(model: model, editable: editable) { r in
                            if model.array("periodosContribuicao").isEmpty { applyCnis(r) } else { pendingCnis = r }
                        }
                    default: resultTab
                    }
                }
                .padding(OSpace.page)
                .oReadableWidth()
            }
            .scrollDismissesKeyboard(.interactively)
            .refreshable { if !model.dirty { await model.load() } }
        }
        .oScreenBackground(.oCanvas)
        .accessibilityIdentifier("calculations.rgps.beneficios")
    }

    @ViewBuilder
    private var dataTab: some View {
        CalcsRgpsLinksCard(model: model, calcType: .calcTempo, calcKeys: CalcsRgpsBenefitsDefaults.inputKeys, editable: editable)
        CalcsRgpsInsuredCard(model: model)
            .disabled(!editable)
        CalcsRgpsBenefitOptionsCard(model: model)
            .disabled(!editable)
        CalcsRgpsContributionAnalysisCard(model: model)
            .disabled(!editable)
        OSectionCard("Identificação no demonstrativo", icon: .idCard) {
            VStack(alignment: .leading, spacing: OSpace.md) {
                OTextField("Nome do cálculo", text: model.text("processo.nomeCalculo", max: 200))
                OTextField("Número do processo", text: model.text("processo.numero", max: 30), keyboard: .numbersAndPunctuation)
                OTextField("Parte autora", text: model.text("processo.autor", max: 200))
                Text("Aparece só no PDF da Fábrica. Envie apenas o necessário.").font(.oFootnote).foregroundStyle(Color.oTextMuted)
            }
        }
        .disabled(!editable)
    }

    @ViewBuilder
    private var resultTab: some View {
        CalcsRgpsNoResult(model: model)
        CalcsRgpsBenefitsResult(detail: model.detail)
        CalcsRgpsOutputsCard(model: model, previewer: previewer)
    }

    private func applyCnis(_ r: JSONValue) {
        let periods = (r["periodosContribuicao"]?.arrayValue ?? []).map { p -> JSONValue in
            var merged = CalcsRgpsBenefitsDefaults.newPeriod()
            for (k, v) in p.objectValue ?? [:] { merged[k] = v }
            return .object(merged)
        }
        model.setArray("periodosContribuicao", periods)
        model.setArray("salariosAnoCivil", r["salariosAnoCivil"]?.arrayValue ?? [])
        if let birth = r["dadosSegurado"]?["nascimento"]?.stringValue, !birth.isEmpty {
            model.set("dadosSegurado.nascimento", .string(birth))
        }
        if model.description.isEmpty, let name = r["dadosSegurado"]?["nome"]?.stringValue, !name.isEmpty {
            model.description = "RGPS Benefícios — \(name)"
        }
    }
}

// MARK: - Dados

private struct CalcsRgpsInsuredCard: View {
    let model: CalcsRgpsModel

    private var especie: Int { model.value("opcoesContagem.especie")?.intValue ?? 0 }

    var body: some View {
        OSectionCard("Segurado e datas", icon: .user) {
            VStack(alignment: .leading, spacing: OSpace.md) {
                CalcsOptionalDateField("Data de nascimento", date: model.requiredDate("dadosSegurado.nascimento"))
                HStack(alignment: .top, spacing: OSpace.md) {
                    OSelectField("Sexo", selection: model.choice("dadosSegurado.sexo", default: ""),
                                 options: [("", "Escolha"), ("F", "Feminino"), ("M", "Masculino")])
                        .accessibilityIdentifier("calculations.rgps.sexo")
                    OSelectField("Tipo de segurado", selection: model.choice("dadosSegurado.tipo", default: "COMUM"),
                                 options: calcsOptions(RgpsLabels.tipoSegurado))
                }
                CalcsOptionalDateField("Data de apuração", date: model.requiredDate("dataApuracao"))
                CalcsAdaptiveRow {
                    CalcsOptionalDateField("DER", date: model.date("der"))
                    CalcsOptionalDateField("Fato gerador", date: model.date("fatoGerador"))
                }
                if especie == 93 {
                    CalcsOptionalDateField("Data do acidente", date: model.date("dataAcidente"))
                }
            }
        }
    }
}

private struct CalcsRgpsBenefitOptionsCard: View {
    @Bindable var model: CalcsRgpsModel

    private var especie: Int { model.value("opcoesContagem.especie")?.intValue ?? 0 }
    private var tipo: String { model.value("dadosSegurado.tipo")?.stringValue ?? "COMUM" }

    var body: some View {
        OSectionCard("Benefício e opções de contagem", icon: .slidersH) {
            VStack(alignment: .leading, spacing: OSpace.md) {
                OSelectField("Espécie", selection: model.especie("opcoesContagem.especie"), options: CalcsRgpsBenefitsDefaults.especieOptions())
                    .accessibilityIdentifier("calculations.rgps.especie")
                OSelectField("Marco da carência", selection: model.optionalText("opcoesContagem.marcoCarencia"),
                             options: calcsOptionalOptions(RgpsLabels.marcoCarencia, none: "Padrão da Fábrica"))
                conditional
                OToggleRow("Analisar todos os grupos de benefícios", isOn: Binding(get: { model.options.porGrupos == true }, set: { model.options.porGrupos = $0 }))
                OToggleRow("Calcular também a RMI", isOn: Binding(get: { model.options.calcularRmi == true }, set: { model.options.calcularRmi = $0 }))
                OToggleRow("Carência após a EC 103 nos programados", isOn: model.bool("opcoesContagem.carenciaAposEc103"))
                OToggleRow("Fator previdenciário após a EC 103", isOn: model.bool("opcoesContagem.aplicarFatorAposEc103"))
                OToggleRow("Incorporar a prorrogação de 120 contribuições", isOn: model.bool("opcoesContagem.incorporar120Contribuicoes"))
                toggles
                if model.options.calcularRmi == true { rmiOptions }
            }
        }
    }

    @ViewBuilder
    private var conditional: some View {
        if tipo == "PCD" && especie == 41 {
            OSelectField("Requisito da aposentadoria por idade PcD", selection: model.optionalText("opcoesContagem.requisitoB41Pcd"),
                         options: calcsOptionalOptions(RgpsLabels.requisitoB41Pcd, none: "Padrão da Fábrica"))
        }
        if [21, 25, 93].contains(especie) {
            CalcsIntegerField("Número de dependentes", value: model.int("opcoesContagem.numeroDependentes"))
        }
        if [36, 94].contains(especie) {
            OSelectField("Percentual do auxílio-acidente", selection: Binding(
                get: { model.value("opcoesContagem.coeficienteAuxilioAcidente")?.doubleValue.map { String($0) } ?? "" },
                set: { model.set("opcoesContagem.coeficienteAuxilioAcidente", Double($0).map(JSONValue.number)) }),
                         options: [("", "Padrão da Fábrica"), ("0.3", "30%"), ("0.4", "40%"), ("0.6", "60%")])
        }
    }

    @ViewBuilder
    private var toggles: some View {
        if [31, 32].contains(especie) {
            OToggleRow("Isenção de carência (B31/B32)", isOn: model.bool("opcoesContagem.isencaoCarenciaB31ouB32"))
        }
        if especie == 41 && tipo == "RURICOLA" {
            OToggleRow("Contagem multiplicada da carência rural (Lei 11.718/2008)", isOn: model.bool("opcoesContagem.aplicarArt3Lei11718"))
        }
        if especie == 46 {
            OToggleRow("Dispensar a idade do art. 19, § 1º, I, da EC 103", isOn: model.bool("opcoesContagem.exigirIdadeMinimaB46Ec103"))
        }
    }

    @ViewBuilder
    private var rmiOptions: some View {
        ODivider()
        Text("Renda mensal inicial").oOverlineText()
        OSelectField("Marco temporal da RMI", selection: model.optionalText("marcoTemporal"),
                     options: calcsOptionalOptions(RgpsLabels.marcosTemporais, none: "Todos os marcos"))
        OSelectField("Salário-maternidade", selection: model.optionalText("criterioSalarioMaternidade"),
                     options: calcsOptionalOptions(RgpsLabels.criterioSalarioMaternidade, none: "Padrão da Fábrica"))
        OToggleRow("Aplicar o IRSM de fevereiro de 1994", isOn: model.bool("aplicarIrsmFev94"))
        if tipo == "PCD" {
            OToggleRow("PcD também pela regra anterior (Lei 9.876/1999)", isOn: model.bool("calcularRmiPcdComRegraAnterior"))
        }
    }
}

private struct CalcsRgpsContributionAnalysisCard: View {
    let model: CalcsRgpsModel
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: OSpace.md) {
            Button { withAnimation(.easeOut(duration: 0.2)) { expanded.toggle() } } label: {
                HStack(spacing: OSpace.sm) {
                    IconView(.filter, size: 16).foregroundStyle(Color.oTextMuted)
                    Text("Análise de recolhimentos").font(.oHeadline).foregroundStyle(Color.oText)
                    Spacer()
                    IconView(expanded ? .angleUp : .angleDown, size: 16).foregroundStyle(Color.oTextMuted)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if expanded {
                exclusion("analisarCompetenciasAbaixoDoMinimoAposEc103", "inicioExclusaoAbaixoMinimoEc103", "efeitosExclusaoAbaixoMinimoEc103",
                          "Excluir competências abaixo do mínimo após a EC 103", RgpsLabels.efeitosExclusaoEc103)
                exclusion("analisarRecolhimentosAbaixoDoMinimo", "inicioAnaliseRecolhimentosAbaixoDoMinimo", "efeitosExclusaoRecolhimentosAbaixoDoMinimo",
                          "Excluir recolhimentos de CI/facultativo abaixo do mínimo", RgpsLabels.efeitosExclusao)
                exclusion("analisarRecolhimentosEmAtraso", "inicioAnaliseRecolhimentosEmAtraso", "efeitosExclusaoRecolhimentosEmAtraso",
                          "Excluir recolhimentos em atraso", RgpsLabels.efeitosExclusao)
                exclusion("excluirRecolhidoAposFatoGerador", "inicioExclusaoRecolhidoAposFatoGerador", "efeitosExclusaoRecolhidoAposFatoGerador",
                          "Excluir recolhimentos feitos após o fato gerador", RgpsLabels.efeitosExclusao)
            }
        }
        .oCard()
    }

    @ViewBuilder
    private func exclusion(_ flag: String, _ start: String, _ effects: String, _ label: String, _ options: [RgpsOption]) -> some View {
        OToggleRow(label, isOn: model.bool("opcoesContagem.\(flag)"))
        if model.value("opcoesContagem.\(flag)")?.boolValue == true {
            CalcsAdaptiveRow {
                CalcsMonthField("A partir da competência", value: Binding(
                    get: { model.value("opcoesContagem.\(start)")?.stringValue ?? "" },
                    set: { model.set("opcoesContagem.\(start)", $0.isEmpty ? .null : .string(String($0.prefix(7)))) }))
                OSelectField("Efeitos", selection: model.optionalText("opcoesContagem.\(effects)"),
                             options: calcsOptionalOptions(options, none: "Padrão da Fábrica"))
            }
            .padding(.leading, OSpace.md)
        }
    }
}

// MARK: - Períodos

private struct CalcsRgpsPeriodsTab: View {
    @Bindable var model: CalcsRgpsModel
    let editable: Bool
    let onCnis: (JSONValue) -> Void

    private var tipo: String { model.value("dadosSegurado.tipo")?.stringValue ?? "COMUM" }

    var body: some View {
        let periods = model.array("periodosContribuicao")
        let salaries = model.array("salariosAnoCivil").count
        OSectionCard("Períodos de contribuição", icon: .calendarAlt) {
            VStack(alignment: .leading, spacing: OSpace.md) {
                CalcsRgpsReadingButton(type: .cnis, label: "Importar CNIS", allowed: [.pdf, .plainText],
                                       disabled: !editable || !model.integrationActive, onResult: onCnis)
                if periods.isEmpty {
                    Text("Nenhum período incluído. Importe o CNIS ou inclua os períodos um a um.")
                        .font(.oSubheadline).foregroundStyle(Color.oTextMuted)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(periods.enumerated()), id: \.offset) { index, period in
                            if index > 0 { ODivider() }
                            periodRow(period, index: index)
                        }
                    }
                }
                if editable {
                    OButton("Incluir período", icon: .plus, variant: .outline, size: .small) {
                        model.setArray("periodosContribuicao", periods + [.object(CalcsRgpsBenefitsDefaults.newPeriod())])
                    }
                    .accessibilityIdentifier("calculations.rgps.periodo.incluir")
                }
                if !periods.isEmpty {
                    Text("\(periods.count) \(periods.count == 1 ? "período" : "períodos")\(salaries > 0 ? " · \(salaries) salários consolidados por ano civil" : "")")
                        .font(.oFootnote).foregroundStyle(Color.oTextMuted)
                }
            }
        }
        if tipo == "PCD" {
            CalcsRgpsPcdCard(model: model, editable: editable)
        }
    }

    private func periodRow(_ p: JSONValue, index: Int) -> some View {
        let count = p["salarios"]?.arrayValue?.count ?? 0
        let salaryText: String? = count == 0 ? nil : (count == 1 ? "1 salário" : "\(count) salários")
        let description = p["descricao"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 } ?? "Período"
        return HStack(spacing: OSpace.sm) {
            NavigationLink {
                CalcsRgpsPeriodEditor(model: model, index: index, editable: editable)
            } label: {
                HStack(spacing: OSpace.sm) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(index + 1). \(description)")
                            .font(.oCalloutMedium)
                            .foregroundStyle(p["excluido"]?.boolValue == true ? Color.oTextMuted : Color.oText)
                            .lineLimit(2)
                        Text([
                            "\(CalcsFmt.date(p["dataInicial"]?.stringValue)) a \(CalcsFmt.date(p["dataFinal"]?.stringValue))",
                            RgpsLabels.label(RgpsLabels.formaContagem, p["formaContagem"]?.stringValue),
                            salaryText,
                        ].compactMap { $0 }.joined(separator: " · "))
                        .font(.oCaption)
                        .foregroundStyle(Color.oTextMuted)
                    }
                    Spacer(minLength: 0)
                    OChevron()
                }
                .padding(.vertical, OSpace.md)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if editable {
                Menu {
                    Button(role: .destructive) { model.removeItem("periodosContribuicao", at: index) } label: { Label("Remover período", icon: .trashAlt) }
                } label: {
                    IconView(.ellipsisV, size: 18).foregroundStyle(Color.oTextMuted).frame(width: 32, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Ações do período \(index + 1)")
            }
        }
    }
}

private struct CalcsRgpsPcdCard: View {
    let model: CalcsRgpsModel
    let editable: Bool

    var body: some View {
        let rows = model.array("periodosPcd")
        OSectionCard("Períodos de deficiência", icon: .user) {
            VStack(alignment: .leading, spacing: OSpace.md) {
                Text("Grau da deficiência em cada período (LC 142/2013).").font(.oFootnote).foregroundStyle(Color.oTextMuted)
                ForEach(Array(rows.indices), id: \.self) { i in
                    VStack(alignment: .leading, spacing: OSpace.sm) {
                        HStack {
                            Text("Período \(i + 1)").font(.oSubheadlineMedium).foregroundStyle(Color.oText)
                            Spacer()
                            if editable {
                                OIconButton(.trashAlt, label: "Remover período de deficiência \(i + 1)", size: 16, tint: .oDanger) {
                                    model.removeItem("periodosPcd", at: i)
                                }
                            }
                        }
                        CalcsAdaptiveRow {
                            CalcsOptionalDateField("Início", date: model.requiredDate("periodosPcd.\(i).dataInicial"))
                            CalcsOptionalDateField("Término", date: model.requiredDate("periodosPcd.\(i).dataFinal"))
                        }
                        OSelectField("Grau", selection: model.choice("periodosPcd.\(i).grauDeficiencia", default: "LEVE"),
                                     options: calcsOptions(RgpsLabels.grauDeficiencia))
                    }
                    .padding(OSpace.md)
                    .background(Color.oCanvas, in: RoundedRectangle(cornerRadius: ORadius.control, style: .continuous))
                }
                if editable {
                    OButton("Incluir período de deficiência", icon: .plus, variant: .outline, size: .small) {
                        model.setArray("periodosPcd", rows + [.object(["dataInicial": .string(""), "dataFinal": .string(""), "grauDeficiencia": .string("LEVE")])])
                    }
                }
            }
        }
        .disabled(!editable)
    }
}

/// Edição de um período de contribuição: datas, descrição, contagem, vínculo, carência, prioridade, motivo e salários.
private struct CalcsRgpsPeriodEditor: View {
    @Bindable var model: CalcsRgpsModel
    let index: Int
    let editable: Bool
    @State private var editingSalaries = false

    private func p(_ key: String) -> String { "periodosContribuicao.\(index).\(key)" }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: OSpace.xl) {
                OFormSection("Período") {
                    CalcsAdaptiveRow {
                        CalcsOptionalDateField("Início", date: model.requiredDate(p("dataInicial")))
                        CalcsOptionalDateField("Término", date: model.requiredDate(p("dataFinal")))
                    }
                    OTextField("Descrição", text: model.text(p("descricao")), placeholder: "Ex.: Empresa X")
                    OSelectField("Contagem", selection: model.choice(p("formaContagem"), default: "COMUM"), options: calcsOptions(RgpsLabels.formaContagem))
                    OSelectField("Vínculo", selection: model.optionalText(p("naturezaVinculo")),
                                 options: calcsOptionalOptions(RgpsLabels.naturezaVinculo, none: "—"))
                    OToggleRow("Contar carência", isOn: model.bool(p("contarCarencia")))
                    OToggleRow("Prioritário", isOn: model.bool(p("prioritario")))
                }
                OFormSection("Motivo da contagem e observações") {
                    OSelectField("Motivo da contagem", selection: model.choice(p("motivoContagem"), default: "NAO_DEFINIDO"),
                                 options: calcsOptions(RgpsLabels.motivoContagem))
                    CalcsOptionalDateField("Computável desde", date: model.date(p("computavelDesde")))
                    OTextArea("Observação", text: model.text(p("observacao")), minHeight: 72)
                }
                OFormSection("Salários de contribuição") {
                    let n = model.array(p("salarios")).count
                    ONavRow("Salários de contribuição", icon: .moneyBill, value: n == 0 ? "Incluir" : (n == 1 ? "1 salário" : "\(n) salários")) {
                        editingSalaries = true
                    }
                    .padding(.horizontal, OSpace.lg)
                    .oCard(padding: 0)
                    .accessibilityIdentifier("calculations.rgps.periodo.salarios")
                }
            }
            .padding(OSpace.page)
            .oReadableWidth(680)
        }
        .scrollDismissesKeyboard(.interactively)
        .oScreenBackground()
        .disabled(!editable)
        .navigationTitle("Período \(index + 1)")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $editingSalaries) {
            CalcsRgpsSalariesSheet(initial: RgpsSalaries.text(model.array(p("salarios")))) { salaries in
                model.setArray(p("salarios"), salaries)
            }
        }
    }
}

/// Salários de um período, colados ou digitados ("01/2020 2.500,00" por linha).
private struct CalcsRgpsSalariesSheet: View {
    let onApply: ([JSONValue]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @State private var errors: [String] = []

    init(initial: String, onApply: @escaping ([JSONValue]) -> Void) {
        self.onApply = onApply
        _text = State(initialValue: initial)
    }

    var body: some View {
        OFormSheet("Salários do período", confirmTitle: "Aplicar", error: errors.isEmpty ? nil : errors.prefix(8).joined(separator: "\n")) {
            let parsed = RgpsSalaries.parse(text)
            if !parsed.errors.isEmpty {
                errors = parsed.errors
                return
            }
            onApply(parsed.salaries)
            dismiss()
        } content: {
            OTextArea("Uma competência por linha", text: $text, placeholder: "01/2020 2.500,00", minHeight: 220)
            Text("Ex.: 01/2020 2.500,00. Cole a coluna de remunerações do CNIS ou de uma planilha.")
                .font(.oFootnote)
                .foregroundStyle(Color.oTextMuted)
        }
    }
}

// MARK: - Resultado

/// Resultado da Fábrica: tempo de contribuição e benefícios (um bloco ou por grupo) e RMI.
struct CalcsRgpsBenefitsResult: View {
    let detail: RgpsDetail?

    var body: some View {
        if let d = detail, d.status == "COMPUTED", let r = d.result {
            if r["porGrupos"]?.boolValue == true, let groups = r["tempo"]?.arrayValue {
                OSectionCard("Resultado por grupo de benefícios", icon: .layerGroup) {
                    VStack(alignment: .leading, spacing: OSpace.md) {
                        ForEach(Array(groups.enumerated()), id: \.offset) { _, g in
                            DisclosureGroup {
                                CalcsRgpsTempoView(tempo: g["resultado"]).padding(.top, OSpace.sm)
                            } label: {
                                Text(groupTitle(g)).font(.oCalloutMedium).foregroundStyle(Color.oText)
                            }
                            .tint(Color.oText)
                        }
                    }
                }
            } else if let tempo = r["tempo"], tempo.objectValue != nil {
                OSectionCard("Tempo de contribuição e benefícios", icon: .userClock) {
                    CalcsRgpsTempoView(tempo: tempo)
                }
            }
            if let erro = r["rmiErro"]?.stringValue, !erro.isEmpty {
                OBanner(erro, title: "A RMI não foi calculada", tone: .warning)
            }
            if let blocks = r["rmi"]?.arrayValue, !blocks.isEmpty {
                OSectionCard("Renda mensal inicial", icon: .usdCircle) {
                    VStack(alignment: .leading, spacing: OSpace.lg) {
                        ForEach(Array(blocks.enumerated()), id: \.offset) { index, b in
                            if index > 0 { ODivider() }
                            CalcsRgpsRmiBlock(block: b)
                        }
                    }
                }
            }
        }
    }

    private func groupTitle(_ g: JSONValue) -> String {
        let tipo = g["tipo"]?.stringValue
        let cumpridos = g["resultado"]?["beneficios"]?["cumpridos"]?.arrayValue?.count ?? 0
        let who = tipo == "PCD" ? "com deficiência" : tipo == "RURICOLA" ? "rurícola" : "comum"
        return "\(RgpsLabels.especieLabel(g["especie"]?.intValue)) · segurado \(who) · \(cumpridos) com requisitos cumpridos"
    }
}

private struct CalcsRgpsTempoView: View {
    let tempo: JSONValue?

    var body: some View {
        VStack(alignment: .leading, spacing: OSpace.md) {
            if let t = tempo?["totais"] { totals(t) }
            CalcsRgpsBenefitList(title: "Benefícios com requisitos cumpridos", items: tempo?["beneficios"]?["cumpridos"]?.arrayValue, tone: .success)
            CalcsRgpsBenefitList(title: "Possível reafirmação da DER (Tema 995/STJ)", items: tempo?["beneficios"]?["possivelReafirmacao"]?.arrayValue, tone: .warning)
            if let nao = tempo?["beneficios"]?["naoCumpridos"]?.arrayValue, !nao.isEmpty {
                DisclosureGroup {
                    CalcsRgpsBenefitList(title: nil, items: nao, tone: .neutral).padding(.top, OSpace.sm)
                } label: {
                    Text("Benefícios sem requisitos cumpridos (\(nao.count))").font(.oSubheadlineMedium).foregroundStyle(Color.oText)
                }
                .tint(Color.oText)
            }
            if let periods = tempo?["dadosPeriodos"]?.arrayValue, !periods.isEmpty {
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: OSpace.sm) {
                        ForEach(Array(periods.enumerated()), id: \.offset) { _, p in periodRow(p) }
                    }
                    .padding(.top, OSpace.sm)
                } label: {
                    Text("Períodos analisados (\(periods.count))").font(.oSubheadlineMedium).foregroundStyle(Color.oText)
                }
                .tint(Color.oText)
            }
            if let lines = tempo?["totais"]?["demonstrativo"]?.arrayValue, !lines.isEmpty {
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(lines.enumerated()), id: \.offset) { _, l in
                            Text(demoLine(l)).font(.oFootnote).foregroundStyle(Color.oText)
                        }
                    }
                    .padding(.top, OSpace.sm)
                } label: {
                    Text("Demonstrativo dos totais").font(.oSubheadlineMedium).foregroundStyle(Color.oText)
                }
                .tint(Color.oText)
            }
        }
    }

    private func totals(_ t: JSONValue) -> some View {
        VStack(spacing: 0) {
            CalcsValueRow("Tempo simples", CalcsFmt.duration(t["simples"]?.intValue))
            ODivider()
            CalcsValueRow("Tempo convertido", CalcsFmt.duration(t["convertido"]?.intValue))
            ODivider()
            CalcsValueRow("Carência", graceText(t))
            ODivider()
            CalcsValueRow("Idade na apuração", t["idade"]?.doubleValue.map { "\(Int($0)) anos" } ?? "—")
        }
    }

    private func graceText(_ t: JSONValue) -> String {
        guard let c = t["carencia"]?.intValue else { return "—" }
        let rural = t["carenciaRural"]?.intValue.map { " · rural: \($0)" } ?? ""
        return "\(c) \(c == 1 ? "contribuição" : "contribuições")\(rural)"
    }

    private func demoLine(_ l: JSONValue) -> String {
        if let s = l.stringValue { return s }
        let simples = l["simples"]?.intValue.map { RgpsTime.formatDuration($0, full: true) } ?? "—"
        return "\(l["rotulo"]?.stringValue ?? ""): \(simples)"
    }

    private func periodRow(_ p: JSONValue) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(CalcsFmt.date(p["dataInicial"]?.stringValue)) a \(CalcsFmt.date(p["dataFinal"]?.stringValue)) · \(p["descricao"]?.stringValue ?? "")")
                .font(.oSubheadline)
                .foregroundStyle(p["excluido"]?.boolValue == true ? Color.oTextMuted : Color.oText)
            Text([
                RgpsLabels.label(RgpsLabels.formaContagem, p["formaContagem"]?.stringValue),
                p["fatorConversao"]?.doubleValue.map { "fator \(CalcsFmt.number($0))" },
                p["tempoSimples"]?.intValue.map { "simples \(RgpsTime.formatDuration($0, full: true))" },
                p["tempoConvertido"]?.intValue.map { "convertido \(RgpsTime.formatDuration($0, full: true))" },
                p["carencia"]?.intValue.map { "carência \($0)" },
            ].compactMap { $0 }.joined(separator: " · "))
            .font(.oCaption)
            .foregroundStyle(Color.oTextMuted)
            ForEach(Array((p["notas"]?.arrayValue ?? []).compactMap(\.stringValue).enumerated()), id: \.offset) { _, note in
                Text(note).font(.oCaption).foregroundStyle(Color.oTextSubtle)
            }
        }
    }
}

private struct CalcsRgpsBenefitList: View {
    let title: String?
    let items: [JSONValue]?
    let tone: OTone

    static let requisitos = ["carencia", "idade", "tempo", "pontos", "pedagio", "tempoDeficiencia", "deficiencia", "qualidadeSegurado", "imediatidade"]

    var body: some View {
        if let items, !items.isEmpty {
            VStack(alignment: .leading, spacing: OSpace.sm) {
                if let title { Text(title).oOverlineText() }
                ForEach(Array(items.enumerated()), id: \.offset) { _, b in benefit(b) }
            }
        }
    }

    private func benefit(_ b: JSONValue) -> some View {
        let ap = b["dadosApuracao"]?["naApuracao"]
        return VStack(alignment: .leading, spacing: 6) {
            OBadge(RgpsLabels.especieLabel(b["especie"]?.intValue), tone: tone)
            if let desc = b["descricao"]?.stringValue { Text(desc).font(.oSubheadline).foregroundStyle(Color.oText) }
            if let f = b["fundamento"]?.stringValue { Text(f).font(.oCaption).foregroundStyle(Color.oTextMuted) }
            ForEach(Self.requisitos, id: \.self) { key in
                if let req = ap?[key], let res = req["resultado"], res != .null {
                    requirement(key, req, res)
                }
            }
            if let coef = ap?["coeficiente"]?["valor"]?.doubleValue {
                Text(coefficientText(coef, ap)).font(.oCaption).foregroundStyle(Color.oTextMuted)
            }
            if let alerta = b["alerta"]?.stringValue { Text(alerta).font(.oCaption).foregroundStyle(Color.oWarning) }
        }
        .padding(OSpace.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.oCanvas, in: RoundedRectangle(cornerRadius: ORadius.control, style: .continuous))
    }

    private func requirement(_ key: String, _ req: JSONValue, _ res: JSONValue) -> some View {
        let ok = res["cumprido"]?.boolValue == true
        let note = res["nota"]?.stringValue.map { " (\($0))" } ?? ""
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            IconView(ok ? .check : .times, size: 13).foregroundStyle(ok ? Color.oSuccess : Color.oTextSubtle)
            Text("\(req["rotulo"]?.stringValue ?? key): \(res["porExtenso"]?.stringValue ?? "")\(note)")
                .font(.oCaption)
                .foregroundStyle(Color.oText)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(ok ? "Cumprido" : "Não cumprido"): \(req["rotulo"]?.stringValue ?? key)")
    }

    private func coefficientText(_ coef: Double, _ ap: JSONValue?) -> String {
        var text = "Coeficiente: \(CalcsFmt.number(coef * (coef <= 1 ? 100 : 1)))%"
        if let fp = ap?["fatorPrevidenciario"]?["valor"]?.doubleValue {
            let applied = ap?["fatorPrevidenciario"]?["aplicar"]?.boolValue == true
            text += " · Fator previdenciário: \(CalcsFmt.number(fp, digits: 4))\(applied ? "" : " (não aplicado)")"
        }
        return text
    }
}

private struct CalcsRgpsRmiBlock: View {
    let block: JSONValue

    var body: some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            Text(RgpsLabels.label(RgpsLabels.marcosTemporais, block["marcoTemporal"]?.stringValue) ?? "Marco temporal")
                .font(.oSubheadlineMedium)
                .foregroundStyle(Color.oText)
            if let maior = block["maiorRmi"]?.doubleValue {
                Text("Maior RMI: \(CalcsFmt.brl(maior))").font(.oHeadline).monospacedDigit().foregroundStyle(Color.oPrimaryText)
            }
            if block["conclusao"]?["completo"]?.boolValue == false { OBadge("Descartes interrompidos pelo limite", tone: .warning) }
            if let aviso = block["aviso"]?.stringValue { Text(aviso).font(.oCaption).foregroundStyle(Color.oTextMuted) }
            ForEach(Array((block["beneficiosMaisVantajosos"]?.arrayValue ?? []).enumerated()), id: \.offset) { _, x in
                benefit(x)
            }
        }
    }

    private func benefit(_ x: JSONValue) -> some View {
        let rmi = x["dadosRmi"]
        let coef = rmi?["coeficiente"]?.doubleValue.map { "\(CalcsFmt.number($0 * ($0 <= 1 ? 100 : 1)))%" } ?? "—"
        return VStack(alignment: .leading, spacing: 0) {
            Text(RgpsLabels.especieLabel(x["especie"]?.intValue)).font(.oSubheadlineMedium).foregroundStyle(Color.oText)
            if let f = x["fundamento"]?.stringValue { Text(f).font(.oCaption).foregroundStyle(Color.oTextMuted).padding(.bottom, 4) }
            CalcsValueRow("PBC", "\(CalcsFmt.ym(rmi?["competenciaInicial"]?.stringValue)) a \(CalcsFmt.ym(rmi?["competenciaFinal"]?.stringValue))")
            CalcsValueRow("Média", CalcsFmt.brl(rmi?["media"]?.doubleValue))
            CalcsValueRow("Salário de benefício", CalcsFmt.brl(rmi?["salarioBeneficio"]?.doubleValue))
            CalcsValueRow("Coeficiente", coef)
            CalcsValueRow("RMI", CalcsFmt.brl(rmi?["rmi"]?.doubleValue), emphasis: true)
            CalcsValueRow("RMI reajustada", CalcsFmt.brl(rmi?["rmiReajustada"]?.doubleValue))
        }
        .padding(OSpace.md)
        .background(Color.oCanvas, in: RoundedRectangle(cornerRadius: ORadius.control, style: .continuous))
    }
}
