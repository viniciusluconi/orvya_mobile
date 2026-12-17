import OrvyaKit
import SwiftUI

/// RGPS Atrasados: liquidação de benefícios em atraso (devidos menos pagos) e valor da causa, pela Fábrica de Cálculos.
struct RgpsArrearsView: View {
    static let inputKeys = ["dadosProcesso", "opcoesCalculo", "beneficiosDevidos", "beneficiosPagos", "periodosBeneficioVantajoso", "descontos", "acrescimos", "outroDebitos", "honorarios", "honorariosContratuais", "multa"]

    static func consectarios() -> JSONValue {
        .object(["encadeamentoCorrecao": .string("MANUAL_EM_VIGOR_PREVIDENCIARIO"), "encadeamentoJuros": .string("MANUAL_EM_VIGOR_PREVIDENCIARIO"),
                 "opcaoInicioSelicEc113": .string("DEZEMBRO_2021"), "opcaoTerminoSelicEc113": .string("DATA_ATUALIZACAO")])
    }

    static func newBenefit() -> JSONValue {
        .object(["id": .string(String(UUID().uuidString.prefix(8)).lowercased()), "especie": .number(42), "nb": .string(""), "dib": .string(""), "dcb": .null,
                 "dadosRmi": .object(["baseReajuste": .string("BENEFICIO_INDEPENDENTE"), "valor": .null]), "dadosReajuste": .object([:])])
    }

    static func defaults() -> [String: JSONValue] {
        [
            "dadosProcesso": .object(["numero": .string(""), "protocolo": .string(""), "citacao": .null, "transito": .null, "valorCausa": .null]),
            "opcoesCalculo": .object([
                "dataAtualizacao": .string(String(CalcDates.todaySP().iso.prefix(7))),
                "consectariosPrincipal": consectarios(),
                "consectariosAcessorios": consectarios(),
                "aplicarPrescricao": .bool(true),
                "criterioDeducaoAlcada": .string("VENCIDAS_MAIS_12_VINCENDAS"),
                "deduzirExcedenteAlcada": .bool(false),
            ]),
            "beneficiosDevidos": .array([newBenefit()]),
            "beneficiosPagos": .array([]),
            "periodosBeneficioVantajoso": .array([]),
            "descontos": .array([]),
            "acrescimos": .array([]),
            "outroDebitos": .array([]),
            "honorarios": .object(["baseIncidencia": .string("NAO_APURAR"), "descontarBeneficio": .bool(true), "aplicarFaixasArt85Cpc": .bool(false)]),
            "multa": .object(["baseIncidencia": .string("NAO_APURAR")]),
        ]
    }

    let prefillMatterId: String?
    let prefillContactId: String?

    @Environment(SessionStore.self) private var session
    @State private var model: RgpsEditorModel
    @State private var previewer = FilePreviewer()

    init(id: String?, valorCausa: Bool = false, prefillMatterId: String? = nil, prefillContactId: String? = nil) {
        self.prefillMatterId = prefillMatterId
        self.prefillContactId = prefillContactId
        _model = State(initialValue: RgpsEditorModel(kind: valorCausa ? "VALOR_CAUSA" : "ATRASADOS", id: id, defaults: RgpsArrearsView.defaults))
    }

    private var readOnly: Bool { session.me?.isReadOnly == true }
    private var editable: Bool { model.editable(readOnly: readOnly) && !model.isRunning }
    private var liquidation: Bool { model.currentKind == "ATRASADOS" }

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
        .modifier(RgpsEditorChrome(model: model, title: title, previewer: previewer, runLabel: liquidation ? "Salvar e calcular" : "Salvar e apurar"))
        .task { await model.start(client: session.client, prefillMatterId: prefillMatterId, prefillContactId: prefillContactId) }
    }

    private var title: String {
        liquidation ? "RGPS Atrasados" : "Valor da causa"
    }

    private var form: some View {
        Form {
            Group {
                RgpsNoticesSection(model: model)
                if model.id == nil {
                    Section {
                        Picker("Objetivo do cálculo", selection: $model.kind) {
                            Text("Liquidação dos atrasados").tag("ATRASADOS")
                            Text("Valor da causa (alçada)").tag("VALOR_CAUSA")
                        }
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("calculations.rgps.objetivo")
                    }
                }
                RgpsLinksSection(model: model, calcType: .calcAtrasados, calcKeys: Self.inputKeys, editable: editable)
                processSection
                correctionSection
                RgpsBenefitListSection(model: model, path: "beneficiosDevidos", title: "Benefícios devidos", paid: false, editable: editable)
                RgpsBenefitListSection(model: model, path: "beneficiosPagos", title: "Benefícios pagos (a descontar)", paid: true, editable: editable)
                if liquidation {
                    feesSection
                    debtsSection
                }
                let extras = (model.array("descontos").count, model.array("acrescimos").count, model.array("periodosBeneficioVantajoso").count)
                if extras.0 + extras.1 + extras.2 > 0 {
                    Section {
                        BannerView(text: "O arquivo da Fábrica trouxe \(extras.0) desconto(s), \(extras.1) acréscimo(s) e \(extras.2) período(s) de benefício mais vantajoso. Eles seguem no cálculo; para revisá-los, reabra-o na Fábrica.", tone: .info, systemImage: "info")
                    }
                }
                if liquidation { RgpsArrearsResultSection(detail: model.detail) } else { RgpsCauseResultSection(detail: model.detail) }
                RgpsOutputsSection(model: model, previewer: previewer)
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .scrollDismissesKeyboard(.interactively)
        .refreshable { if !model.dirty { await model.load() } }
        .accessibilityIdentifier("calculations.rgps.atrasados")
    }

    private var processSection: some View {
        Section("Processo") {
            TextField("Número do processo", text: Binding(get: { model.value("dadosProcesso.numero")?.stringValue ?? "" }, set: { model.set("dadosProcesso.numero", .string(String($0.trimmingCharacters(in: .whitespaces).prefix(25)))) }))
                .keyboardType(.numbersAndPunctuation)
                .accessibilityIdentifier("calculations.rgps.cnj")
            CalcDateField(title: "Ajuizamento", date: model.requiredDate("dadosProcesso.protocolo"), allowsClear: false)
            if liquidation { CalcDateField(title: "Citação", date: model.date("dadosProcesso.citacao")) }
            CalcDateField(title: "Trânsito em julgado", date: model.date("dadosProcesso.transito"))
            CalcDecimalField("Valor da causa", value: model.money("dadosProcesso.valorCausa"))
        }
        .disabled(!editable)
    }

    private var sameAccessories: Bool {
        model.value("opcoesCalculo.consectariosPrincipal") == model.value("opcoesCalculo.consectariosAcessorios")
    }

    private var correctionSection: some View {
        Section("Correção monetária e juros") {
            RgpsMonthField(title: "Atualizar até", value: model.choice("opcoesCalculo.dataAtualizacao", default: ""))
            CalcDateField(title: "Início das diferenças", date: model.date("opcoesCalculo.inicioDiferencas"))
            CalcDateField(title: "Término das diferenças", date: model.date("opcoesCalculo.terminoDiferencas"))
            consectarios("principal", title: "Principal", path: "opcoesCalculo.consectariosPrincipal")
            Toggle("Acessórios com os mesmos critérios do principal", isOn: Binding(get: { sameAccessories }, set: { on in
                if on {
                    model.set("opcoesCalculo.consectariosAcessorios", model.value("opcoesCalculo.consectariosPrincipal"))
                } else {
                    model.set("opcoesCalculo.consectariosAcessorios.encadeamentoJuros", .string("SEM_JUROS"))
                }
            }))
            if !sameAccessories {
                consectarios("acessorios", title: "Acessórios (honorários, multa e outros débitos)", path: "opcoesCalculo.consectariosAcessorios")
            }
            Picker("Critério da alçada", selection: model.choice("opcoesCalculo.criterioDeducaoAlcada", default: "VENCIDAS_MAIS_12_VINCENDAS")) {
                ForEach(RgpsLabels.criterioAlcada) { o in Text(o.label).tag(o.value) }
            }
            CalcDecimalField("Acordo (% pago)", value: model.percent("opcoesCalculo.percentualAcordo"), money: false, prompt: "Sem acordo")
            Toggle("Aplicar a prescrição quinquenal", isOn: model.bool("opcoesCalculo.aplicarPrescricao"))
            Toggle("Deduzir o excedente de alçada (renúncia)", isOn: model.bool("opcoesCalculo.deduzirExcedenteAlcada"))
        }
        .disabled(!editable)
    }

    @ViewBuilder
    private func consectarios(_ prefix: String, title: String, path: String) -> some View {
        let correcao = model.value("\(path).encadeamentoCorrecao")?.stringValue
        let juros = model.value("\(path).encadeamentoJuros")?.stringValue
        Text(title).font(.orvya(.subheadline, weight: .semibold))
        Picker("Correção monetária", selection: model.choice("\(path).encadeamentoCorrecao", default: "MANUAL_EM_VIGOR_PREVIDENCIARIO")) {
            ForEach(RgpsLabels.encadeamentoCorrecao.filter { $0.value != "CONFIGURADO_MANUALMENTE" || correcao == "CONFIGURADO_MANUALMENTE" }) { o in Text(o.label).tag(o.value) }
        }
        Picker("Juros de mora", selection: model.choice("\(path).encadeamentoJuros", default: "MANUAL_EM_VIGOR_PREVIDENCIARIO")) {
            ForEach(RgpsLabels.encadeamentoJuros.filter { $0.value != "CONFIGURADO_MANUALMENTE" || juros == "CONFIGURADO_MANUALMENTE" }) { o in Text(o.label).tag(o.value) }
        }
        Picker("SELIC (EC 113/2021): início", selection: model.choice("\(path).opcaoInicioSelicEc113", default: "DEZEMBRO_2021")) {
            ForEach(RgpsLabels.inicioSelic) { o in Text(o.label).tag(o.value) }
        }
        Picker("SELIC: término", selection: model.choice("\(path).opcaoTerminoSelicEc113", default: "DATA_ATUALIZACAO")) {
            ForEach(RgpsLabels.terminoSelic) { o in Text(o.label).tag(o.value) }
        }
        if correcao == "CONFIGURADO_MANUALMENTE" || juros == "CONFIGURADO_MANUALMENTE" {
            Text("Encadeamento configurado manualmente no arquivo da Fábrica: os períodos seguem como vieram.").font(.orvya(.caption)).foregroundStyle(.secondary)
        }
    }

    private var feesSection: some View {
        let base = model.value("honorarios.baseIncidencia")?.stringValue ?? "NAO_APURAR"
        let proportional = base == "VALOR_DA_CONDENACAO" || base == "VALOR_DA_CAUSA"
        let multa = model.value("multa.baseIncidencia")?.stringValue ?? "NAO_APURAR"
        let multaProp = multa == "VALOR_DA_CONDENACAO" || multa == "VALOR_DA_CAUSA"
        return Section("Honorários e multa") {
            Picker("Honorários sobre", selection: model.choice("honorarios.baseIncidencia", default: "NAO_APURAR")) {
                ForEach(RgpsLabels.baseHonorarios) { o in Text(o.label).tag(o.value) }
            }
            if proportional {
                CalcDecimalField("Percentual", value: model.percent("honorarios.percentual"), money: false)
                CalcDateField(title: "Termo final", date: model.date("honorarios.termoFinal"))
                CalcDateField(title: "Data da sentença", date: model.date("honorarios.dataSentenca"))
                CalcDecimalField("Limite (R$)", value: model.money("honorarios.limite"))
                CalcDecimalField("Limite em salários mínimos", value: model.money("honorarios.limiteEmSalariosMinimos"), money: false)
                Toggle("Descontar os benefícios pagos da base", isOn: model.bool("honorarios.descontarBeneficio"))
                Toggle("Faixas do art. 85, § 3º, do CPC", isOn: model.bool("honorarios.aplicarFaixasArt85Cpc"))
            }
            if base == "VALOR_ARBITRADO" {
                CalcDecimalField("Valor arbitrado", value: model.money("honorarios.valorArbitrado"))
                CalcDateField(title: "Data do arbitramento", date: model.date("honorarios.dataArbitramento"))
            }
            Toggle("Destacar os honorários contratuais do resultado", isOn: model.bool("honorariosContratuais.destacar"))
            if model.value("honorariosContratuais.destacar")?.boolValue == true {
                CalcDecimalField("Honorários contratuais (%)", value: model.percent("honorariosContratuais.percentual"), money: false)
            }
            Picker("Multa sobre", selection: model.choice("multa.baseIncidencia", default: "NAO_APURAR")) {
                ForEach(RgpsLabels.baseHonorarios) { o in Text(o.label).tag(o.value) }
            }
            if multaProp {
                CalcDecimalField("Percentual da multa", value: model.percent("multa.percentual"), money: false)
                CalcDecimalField("Limite da multa (R$)", value: model.money("multa.limite"))
            }
            if multa == "VALOR_ARBITRADO" {
                CalcDecimalField("Valor arbitrado da multa", value: model.money("multa.valorArbitrado"))
                CalcDateField(title: "Data do arbitramento da multa", date: model.date("multa.dataArbitramento"))
            }
        }
        .disabled(!editable)
    }

    private var debtsSection: some View {
        let items = model.array("outroDebitos")
        return Section {
            ForEach(Array(items.indices), id: \.self) { i in
                DisclosureGroup("\(items[i]["descricao"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 } ?? "Débito \(i + 1)") · \(CalcMoney.brl(items[i]["valor"]?.doubleValue))") {
                    CalcDateField(title: "Data", date: model.requiredDate("outroDebitos.\(i).data"), allowsClear: false)
                    CalcDecimalField("Valor", value: model.money("outroDebitos.\(i).valor"))
                    TextField("Descrição", text: model.text("outroDebitos.\(i).descricao", max: 200))
                    CalcDateField(title: "Juros desde", date: model.date("outroDebitos.\(i).inicioJuros"))
                    Toggle("Entra na base de honorários e multa", isOn: model.bool("outroDebitos.\(i).baseHonorariosMulta"))
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    if editable {
                        Button(role: .destructive) {
                            var list = model.array("outroDebitos")
                            if list.indices.contains(i) { list.remove(at: i) }
                            model.setArray("outroDebitos", list)
                        } label: {
                            Label("Remover", systemImage: OrvyaIcon.delete)
                        }
                    }
                }
            }
            if editable {
                Button {
                    model.setArray("outroDebitos", items + [.object(["data": .string(""), "valor": .null, "descricao": .string("")])])
                } label: { Label("Incluir débito", systemImage: "plus") }
                    .orvyaAddField()
            }
        } header: {
            Text("Outros débitos")
        } footer: {
            Text("Custas, multas e outros valores corrigidos pelo critério das condenações em geral.")
        }
        .disabled(!editable)
    }
}

/// Competência "AAAA-MM" num campo "MM/AAAA".
struct RgpsMonthField: View {
    let title: String
    @Binding var value: String

    @State private var text = ""

    init(title: String, value: Binding<String>) {
        self.title = title
        _value = value
    }

    var body: some View {
        LabeledContent(title) {
            TextField("MM/AAAA", text: $text)
                .multilineTextAlignment(.trailing)
                .keyboardType(.numbersAndPunctuation)
                .accessibilityLabel(title)
        }
        .onAppear { text = CalcMoney.ym(value) == "—" ? "" : CalcMoney.ym(value) }
        .onChange(of: text) { _, raw in
            let clean = String(raw.filter { $0.isNumber || $0 == "/" }.prefix(7))
            if clean != raw { text = clean; return }
            let p = clean.split(separator: "/")
            if p.count == 2, p[0].count == 2, p[1].count == 4, let m = Int(p[0]), (1...12).contains(m) {
                value = "\(p[1])-\(p[0])"
            }
        }
    }
}

/// Benefícios devidos ou pagos: cada um com espécie, NB, DIB, DCB, RMI e os ajustes de reajuste.
struct RgpsBenefitListSection: View {
    @Bindable var model: RgpsEditorModel
    let path: String
    let title: String
    let paid: Bool
    let editable: Bool

    init(model: RgpsEditorModel, path: String, title: String, paid: Bool, editable: Bool) {
        _model = Bindable(model)
        self.path = path
        self.title = title
        self.paid = paid
        self.editable = editable
    }

    var body: some View {
        let items = model.array(path)
        Section {
            ForEach(Array(items.indices), id: \.self) { i in
                NavigationLink {
                    RgpsBenefitEditor(model: model, path: "\(path).\(i)", title: "\(paid ? "Benefício pago" : "Benefício devido") \(i + 1)", paid: paid, editable: editable)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(paid ? "Benefício pago" : "Benefício devido") \(i + 1)")
                        Text("\(RgpsLabels.especieLabel(items[i]["especie"]?.intValue)) · DIB \(CalcMoney.date(items[i]["dib"]?.stringValue)) · RMI \(CalcMoney.brl(items[i]["dadosRmi"]?["valor"]?.doubleValue))")
                            .font(.orvya(.caption))
                            .foregroundStyle(.secondary)
                    }
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    if editable {
                        Button(role: .destructive) {
                            var list = model.array(path)
                            if list.indices.contains(i) { list.remove(at: i) }
                            model.setArray(path, list)
                        } label: {
                            Label("Remover", systemImage: OrvyaIcon.delete)
                        }
                    }
                }
            }
            if editable {
                Button {
                    model.setArray(path, items + [RgpsArrearsView.newBenefit()])
                } label: { Label(paid ? "Incluir benefício pago" : "Incluir benefício devido", systemImage: "plus") }
                    .orvyaAddField()
            }
        } header: {
            Text(title)
        } footer: {
            if paid { Text("Administrativos ou por tutela, recebidos no período.") }
        }
    }
}

struct RgpsBenefitEditor: View {
    @Bindable var model: RgpsEditorModel
    let path: String
    let title: String
    let paid: Bool
    let editable: Bool

    init(model: RgpsEditorModel, path: String, title: String, paid: Bool, editable: Bool) {
        _model = Bindable(model)
        self.path = path
        self.title = title
        self.paid = paid
        self.editable = editable
    }

    private func k(_ key: String) -> String { "\(path).\(key)" }

    /// Espécie do benefício (0: nenhuma escolhida). Separada do `body` para o compilador conferir os tipos a tempo.
    private var especie: Binding<Int> {
        let key = k("especie")
        let model = self.model
        return Binding<Int>(
            get: { model.value(key)?.intValue ?? 0 },
            set: { (code: Int) in
                let value: JSONValue = code == 0 ? JSONValue.null : JSONValue.number(Double(code))
                model.set(key, value)
            }
        )
    }

    var body: some View {
        let dib = model.value(k("dib"))?.stringValue ?? ""
        Form {
            Group {
                Section {
                    Picker("Espécie", selection: especie) {
                        Text("Escolha").tag(0)
                        ForEach(RgpsLabels.especies, id: \.code) { e in Text("\(e.code) — \(e.label)").tag(e.code) }
                    }
                    TextField("NB", text: model.text(k("nb"), max: 20)).keyboardType(.numbersAndPunctuation)
                    CalcDateField(title: "DIB", date: model.requiredDate(k("dib")), allowsClear: false)
                    CalcDateField(title: "DCB", date: model.date(k("dcb")))
                    CalcDecimalField("RMI", value: model.money(k("dadosRmi.valor")))
                    Picker("Base de reajuste", selection: model.choice(k("dadosRmi.baseReajuste"), default: "BENEFICIO_INDEPENDENTE")) {
                        ForEach(RgpsLabels.baseReajuste) { o in Text(o.label).tag(o.value) }
                    }
                    CalcDecimalField("Índice de reposição do teto (IRT)", value: model.money(k("dadosRmi.irt")), money: false)
                    CalcDateField(title: "Computar a partir de", date: model.date(k("dadosReajuste.computarAPartirDe")))
                    if model.value(k("dadosRmi.baseReajuste"))?.stringValue == "SB_ORIGINARIO" {
                        CalcDecimalField("Salário de benefício", value: model.money(k("dadosRmi.sb")))
                        CalcDecimalField("Coeficiente (%)", value: model.percent(k("dadosRmi.coeficiente")), money: false)
                    }
                }
                Section("Reajuste, abono e acumulação") {
                    CalcDateField(title: "Início do adicional de 25%", date: model.date(k("dadosReajuste.inicioAdicional25PorCento")))
                    CalcDateField(title: "Referência do 1º reajuste", date: model.date(k("dadosReajuste.referenciaPrimeiroReajuste")))
                    CalcDecimalField("Piso (% do mínimo)", value: model.percent(k("dadosReajuste.percentualPiso")), money: false)
                    CalcOptionalPicker(title: "Abono nas extremidades", options: RgpsLabels.criterioAbono, selection: model.optionalText(k("dadosReajuste.criterioApuracaoAbono")))
                    Toggle("Limitar a base de reajuste ao teto", isOn: model.bool(k("dadosReajuste.limitarBaseReajuste")))
                    Toggle("Apurar a antecipação do abono", isOn: model.bool(k("dadosReajuste.anteciparAbono")))
                    Toggle("Acumulação (EC 103, art. 24, § 2º)", isOn: model.bool(k("dadosReajuste.acumulacaoEc103")))
                    if paid {
                        Toggle("Limitar os descontos ao benefício devido", isOn: model.bool(k("dadosReajuste.limitarDescontos")))
                        Toggle("Reconstituir o desconto administrativo por acumulação", isOn: model.bool(k("dadosReajuste.reconstituirDescontoAdmAcumulacao")))
                    }
                    if !dib.isEmpty && dib < "1992-07-01" { Toggle("Reajustes da OS 121 do INSS", isOn: model.bool(k("dadosReajuste.aplicarOs121"))) }
                    if !dib.isEmpty && dib < "1991-09-01" { Toggle("Reajuste de 147,06% em set/91", isOn: model.bool(k("dadosReajuste.aplicarReajuste147EmSet91"))) }
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .disabled(!editable)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Resultados

struct RgpsArrearsResultSection: View {
    let detail: RgpsDetail?

    var body: some View {
        if let d = detail, d.status == "COMPUTED", let r = d.result {
            let rows: [(String, JSONValue?)] = [
                ("Atrasados (principal e juros)", r["atrasados"]?["valorDevido"]),
                ("Honorários de sucumbência", r["honorarios"]?["valorDevido"]),
                ("Multa", r["multa"]?["valorDevido"]),
                ("Outros débitos", r["outrosDebitos"]?["valorDevido"]),
            ]
            Section {
                ForEach((r["alerta"]?.arrayValue ?? []).compactMap(\.stringValue), id: \.self) { a in
                    Label(a, systemImage: "exclamationmark.triangle").font(.orvya(.footnote)).foregroundStyle(Color.statusWarning)
                }
                ForEach(rows.filter { ($0.1?["total"]?.doubleValue ?? 0) != 0 }, id: \.0) { row in
                    valueRow(row.0, row.1)
                }
                valueRow("Total devido", r["totalDevido"], bold: true)
                if let hc = r["honorariosContratuais"], hc != .null {
                    Text("Honorários contratuais (\(CalcMoney.number((hc["percentual"]?.doubleValue ?? 0) * 100))%): \(CalcMoney.brl(hc["honorarios"]?["total"]?.doubleValue)) · parte autora: \(CalcMoney.brl(hc["autor"]?["total"]?.doubleValue))")
                        .font(.orvya(.subheadline))
                }
                if let rra = r["atrasados"]?["dadosRra"], rra != .null {
                    Text("Rendimentos recebidos acumuladamente: \(rra["mesesAnteriores"]?.intValue ?? 0) meses de exercícios anteriores (\(CalcMoney.brl(rra["totalAnteriores"]?.doubleValue))) e \(rra["mesesCorrente"]?.intValue ?? 0) do exercício corrente (\(CalcMoney.brl(rra["totalCorrente"]?.doubleValue))).")
                        .font(.orvya(.footnote)).foregroundStyle(.secondary)
                }
                if let alcada = r["dadosAlcada"], alcada != .null {
                    Text("Valor da causa (alçada): \(CalcMoney.brl(alcada["valorAlcada"]?.doubleValue))\(alcada["deducao"]?["limite"]?.doubleValue.map { " · limite de 60 salários mínimos: \(CalcMoney.brl($0))" } ?? "")")
                        .font(.orvya(.subheadline))
                } else if let motivo = r["motivoAlcadaNaoApurada"]?.stringValue {
                    Text(motivo).font(.orvya(.footnote)).foregroundStyle(.secondary)
                }
                if let table = r["atrasados"]?["tabelaAtualizacao"]?.arrayValue, !table.isEmpty {
                    DisclosureGroup("Tabela de atualização (\(table.count) competências)") {
                        ForEach(Array(table.enumerated()), id: \.offset) { _, l in
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text(CalcMoney.ym(l["competencia"]?.stringValue)).monospacedDigit()
                                    Spacer()
                                    Text(CalcMoney.brl(l["valorDevido"]?.doubleValue)).monospacedDigit()
                                }
                                Text("Principal \(CalcMoney.brl(l["principal"]?.doubleValue)) · índice \(CalcMoney.number(l["indice"]?.doubleValue, digits: 6)) · atualizado \(CalcMoney.brl(l["principalAtualizado"]?.doubleValue)) · juros \(CalcMoney.brl(l["valorJurosMora"]?.doubleValue)) · SELIC \(CalcMoney.brl(l["valorSelic"]?.doubleValue))")
                                    .font(.orvya(.caption2))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                if let devidos = r["beneficiosDevidos"]?.arrayValue, !devidos.isEmpty {
                    Text("Benefícios devidos: \(devidos.map { RgpsLabels.especieLabel($0["beneficio"]?["especie"]?.intValue) }.joined(separator: "; ")).")
                        .font(.orvya(.caption)).foregroundStyle(.secondary)
                }
            } header: {
                Text("Resultado da liquidação")
            } footer: {
                Text(["Atualizado até \(CalcMoney.ym(r["dataAtualizacao"]?.stringValue))",
                      r["marcoPrescricional"]?.stringValue.map { "marco prescricional \(CalcMoney.date($0))" },
                      r["inicioDiferencas"]?.stringValue.map { "diferenças de \(CalcMoney.date($0)) a \(CalcMoney.date(r["terminoDiferencas"]?.stringValue))" }]
                    .compactMap { $0 }.joined(separator: " · "))
            }
        }
    }

    private func valueRow(_ label: String, _ v: JSONValue?, bold: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(label).fontWeight(bold ? .semibold : .regular)
                Spacer()
                Text(CalcMoney.brl(v?["total"]?.doubleValue)).monospacedDigit().fontWeight(bold ? .semibold : .regular)
            }
            Text("Principal \(CalcMoney.brl(v?["principal"]?.doubleValue)) · juros \(CalcMoney.brl(v?["jurosMora"]?.doubleValue)) · SELIC \(CalcMoney.brl(v?["selic"]?.doubleValue))")
                .font(.orvya(.caption))
                .foregroundStyle(.secondary)
        }
    }
}

struct RgpsCauseResultSection: View {
    let detail: RgpsDetail?

    var body: some View {
        if let d = detail, d.status == "COMPUTED", let r = d.result {
            let situacao = r["situacao"]?.stringValue ?? "indisponivel"
            Section {
                StatusBadge(text: RgpsLabels.valorCausaSituacao[situacao] ?? situacao, tone: situacao == "acima" ? .warning : situacao == "indisponivel" ? .neutral : .success)
                if situacao != "indisponivel" {
                    LabeledContent("Valor da causa", value: CalcMoney.brl(r["valor"]?.doubleValue))
                    LabeledContent("Limite dos JEF (60 salários mínimos)", value: CalcMoney.brl(r["limite"]?.doubleValue))
                    LabeledContent("Excedente", value: CalcMoney.brl(r["excedente"]?.doubleValue))
                } else if let motivo = r["motivoNaoApurada"]?.stringValue {
                    Text(motivo).foregroundStyle(.secondary)
                }
            } header: {
                Text("Valor da causa")
            } footer: {
                Text("Vencidas até o ajuizamento, atualizadas, mais 12 vincendas (CPC, art. 292, §§ 1º e 2º).")
            }
            .accessibilityIdentifier("calculations.rgps.valorCausa")
        }
    }
}
