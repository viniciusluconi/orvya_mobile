import OrvyaKit
import SwiftUI

// RGPS Atrasados (web: rgps/ArrearsPage): liquidação de benefícios em atraso (devidos menos pagos) e valor da causa,
// pela Fábrica de Cálculos. Em abas: dados, benefícios, honorários e débitos (na liquidação) e resultado.

enum CalcsRgpsArrearsDefaults {
    static let inputKeys = ["dadosProcesso", "opcoesCalculo", "beneficiosDevidos", "beneficiosPagos", "periodosBeneficioVantajoso", "descontos",
                            "acrescimos", "outroDebitos", "honorarios", "honorariosContratuais", "multa"]

    static func consectarios() -> JSONValue {
        .object(["encadeamentoCorrecao": .string("MANUAL_EM_VIGOR_PREVIDENCIARIO"), "encadeamentoJuros": .string("MANUAL_EM_VIGOR_PREVIDENCIARIO"),
                 "opcaoInicioSelicEc113": .string("DEZEMBRO_2021"), "opcaoTerminoSelicEc113": .string("DATA_ATUALIZACAO")])
    }

    static func newBenefit() -> JSONValue {
        .object(["id": .string(String(UUID().uuidString.prefix(8)).lowercased()), "especie": .number(42), "nb": .string(""), "dib": .string(""),
                 "dcb": .null, "dadosRmi": .object(["baseReajuste": .string("BENEFICIO_INDEPENDENTE"), "valor": .null]), "dadosReajuste": .object([:])])
    }

    static func input() -> [String: JSONValue] {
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
}

struct CalcsRgpsArrearsScreen: View {
    @Environment(SessionStore.self) private var session
    @State private var model: CalcsRgpsModel
    @State private var previewer = FilePreviewer()
    @State private var tab = 0

    init(id: String?, valueOfCause: Bool) {
        _model = State(initialValue: CalcsRgpsModel(kind: valueOfCause ? "VALOR_CAUSA" : "ATRASADOS", id: id, defaults: CalcsRgpsArrearsDefaults.input))
    }

    private var readOnly: Bool { session.me?.isReadOnly == true }
    private var editable: Bool { model.editable(readOnly: readOnly) && !model.isRunning }
    private var liquidation: Bool { model.currentKind == "ATRASADOS" }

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
        .modifier(CalcsRgpsChrome(model: model, title: liquidation ? "RGPS Atrasados" : "Valor da causa", previewer: previewer,
                                  runLabel: liquidation ? "Salvar e calcular" : "Salvar e apurar"))
        .onChange(of: model.detail?.status) { old, new in
            if new == "COMPUTED", old != "COMPUTED" { tab = 3 }
        }
    }

    private var tabs: [(value: Int, title: String, count: Int?)] {
        var list: [(value: Int, title: String, count: Int?)] = [
            (value: 0, title: "Dados", count: nil),
            (value: 1, title: "Benefícios", count: model.array("beneficiosDevidos").count + model.array("beneficiosPagos").count),
        ]
        if liquidation { list.append((value: 2, title: "Honorários e débitos", count: nil)) }
        list.append((value: 3, title: "Resultado", count: nil))
        return list
    }

    private var content: some View {
        VStack(spacing: 0) {
            OTabs(selection: $tab, tabs: tabs)
                .background(Color.oBackground)
            ScrollView {
                VStack(alignment: .leading, spacing: OSpace.lg) {
                    CalcsRgpsNotices(model: model)
                    switch tab {
                    case 0: dataTab
                    case 1: benefitsTab
                    case 2:
                        CalcsRgpsFeesCard(model: model).disabled(!editable)
                        CalcsRgpsDebtsCard(model: model, editable: editable)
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
        .accessibilityIdentifier("calculations.rgps.atrasados")
        .onChange(of: liquidation) { _, isLiquidation in
            if !isLiquidation && tab == 2 { tab = 0 }
        }
    }

    @ViewBuilder
    private var dataTab: some View {
        if model.id == nil {
            OSectionCard("Objetivo do cálculo", icon: .bullseyePointer) {
                Picker("Objetivo do cálculo", selection: $model.kind) {
                    Text("Liquidação dos atrasados").tag("ATRASADOS")
                    Text("Valor da causa (alçada)").tag("VALOR_CAUSA")
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("calculations.rgps.objetivo")
            }
        }
        CalcsRgpsLinksCard(model: model, calcType: .calcAtrasados, calcKeys: CalcsRgpsArrearsDefaults.inputKeys, editable: editable)
        CalcsRgpsProcessCard(model: model, liquidation: liquidation).disabled(!editable)
        CalcsRgpsCorrectionCard(model: model).disabled(!editable)
        extrasNotice
    }

    @ViewBuilder
    private var extrasNotice: some View {
        let d = model.array("descontos").count
        let a = model.array("acrescimos").count
        let p = model.array("periodosBeneficioVantajoso").count
        if d + a + p > 0 {
            OBanner("O arquivo da Fábrica trouxe \(d) desconto(s), \(a) acréscimo(s) e \(p) período(s) de benefício mais vantajoso. Eles seguem no cálculo; para revisá-los, reabra-o na Fábrica.",
                    tone: .primary)
        }
    }

    @ViewBuilder
    private var benefitsTab: some View {
        CalcsRgpsBenefitListCard(model: model, path: "beneficiosDevidos", title: "Benefícios devidos", paid: false, editable: editable)
        CalcsRgpsBenefitListCard(model: model, path: "beneficiosPagos", title: "Benefícios pagos (a descontar)", paid: true, editable: editable)
    }

    @ViewBuilder
    private var resultTab: some View {
        CalcsRgpsNoResult(model: model)
        if liquidation {
            CalcsRgpsArrearsResult(detail: model.detail)
        } else {
            CalcsRgpsCauseResult(detail: model.detail)
        }
        CalcsRgpsOutputsCard(model: model, previewer: previewer)
    }
}

// MARK: - Dados

private struct CalcsRgpsProcessCard: View {
    let model: CalcsRgpsModel
    let liquidation: Bool

    var body: some View {
        OSectionCard("Processo", icon: .gavel) {
            VStack(alignment: .leading, spacing: OSpace.md) {
                OTextField("Número do processo", text: Binding(
                    get: { model.value("dadosProcesso.numero")?.stringValue ?? "" },
                    set: { model.set("dadosProcesso.numero", .string(String($0.trimmingCharacters(in: .whitespaces).prefix(25)))) }),
                           placeholder: "0000000-00.0000.0.00.0000", keyboard: .numbersAndPunctuation, identifier: "calculations.rgps.cnj")
                CalcsAdaptiveRow {
                    CalcsOptionalDateField("Ajuizamento", date: model.requiredDate("dadosProcesso.protocolo"))
                    if liquidation { CalcsOptionalDateField("Citação", date: model.date("dadosProcesso.citacao")) }
                }
                CalcsOptionalDateField("Trânsito em julgado", date: model.date("dadosProcesso.transito"))
                CalcsDecimalField("Valor da causa", value: model.money("dadosProcesso.valorCausa"))
            }
        }
    }
}

private struct CalcsRgpsCorrectionCard: View {
    let model: CalcsRgpsModel

    private var sameAccessories: Bool {
        model.value("opcoesCalculo.consectariosPrincipal") == model.value("opcoesCalculo.consectariosAcessorios")
    }

    var body: some View {
        OSectionCard("Correção monetária e juros", icon: .trendUp) {
            VStack(alignment: .leading, spacing: OSpace.md) {
                CalcsMonthField("Atualizar até", value: model.choice("opcoesCalculo.dataAtualizacao", default: ""))
                CalcsAdaptiveRow {
                    CalcsOptionalDateField("Início das diferenças", date: model.date("opcoesCalculo.inicioDiferencas"))
                    CalcsOptionalDateField("Término das diferenças", date: model.date("opcoesCalculo.terminoDiferencas"))
                }
                CalcsRgpsConsectarios(model: model, title: "Principal", path: "opcoesCalculo.consectariosPrincipal")
                OToggleRow("Acessórios com os mesmos critérios do principal", isOn: Binding(get: { sameAccessories }, set: { on in
                    if on {
                        model.set("opcoesCalculo.consectariosAcessorios", model.value("opcoesCalculo.consectariosPrincipal"))
                    } else {
                        model.set("opcoesCalculo.consectariosAcessorios.encadeamentoJuros", .string("SEM_JUROS"))
                    }
                }))
                if !sameAccessories {
                    CalcsRgpsConsectarios(model: model, title: "Acessórios (honorários, multa e outros débitos)", path: "opcoesCalculo.consectariosAcessorios")
                }
                ODivider()
                OSelectField("Critério da alçada", selection: model.choice("opcoesCalculo.criterioDeducaoAlcada", default: "VENCIDAS_MAIS_12_VINCENDAS"),
                             options: calcsOptions(RgpsLabels.criterioAlcada))
                CalcsDecimalField("Acordo (% pago)", value: model.percent("opcoesCalculo.percentualAcordo"), money: false, placeholder: "Sem acordo")
                OToggleRow("Aplicar a prescrição quinquenal", isOn: model.bool("opcoesCalculo.aplicarPrescricao"))
                OToggleRow("Deduzir o excedente de alçada (renúncia)", isOn: model.bool("opcoesCalculo.deduzirExcedenteAlcada"))
            }
        }
    }
}

private struct CalcsRgpsConsectarios: View {
    let model: CalcsRgpsModel
    let title: String
    let path: String

    var body: some View {
        let correcao = model.value("\(path).encadeamentoCorrecao")?.stringValue
        let juros = model.value("\(path).encadeamentoJuros")?.stringValue
        VStack(alignment: .leading, spacing: OSpace.md) {
            Text(title).oOverlineText()
            OSelectField("Correção monetária", selection: model.choice("\(path).encadeamentoCorrecao", default: "MANUAL_EM_VIGOR_PREVIDENCIARIO"),
                         options: calcsOptions(RgpsLabels.encadeamentoCorrecao.filter { $0.value != "CONFIGURADO_MANUALMENTE" || correcao == "CONFIGURADO_MANUALMENTE" }))
            OSelectField("Juros de mora", selection: model.choice("\(path).encadeamentoJuros", default: "MANUAL_EM_VIGOR_PREVIDENCIARIO"),
                         options: calcsOptions(RgpsLabels.encadeamentoJuros.filter { $0.value != "CONFIGURADO_MANUALMENTE" || juros == "CONFIGURADO_MANUALMENTE" }))
            HStack(alignment: .top, spacing: OSpace.md) {
                OSelectField("SELIC: início", selection: model.choice("\(path).opcaoInicioSelicEc113", default: "DEZEMBRO_2021"),
                             options: calcsOptions(RgpsLabels.inicioSelic))
                OSelectField("SELIC: término", selection: model.choice("\(path).opcaoTerminoSelicEc113", default: "DATA_ATUALIZACAO"),
                             options: calcsOptions(RgpsLabels.terminoSelic))
            }
            if correcao == "CONFIGURADO_MANUALMENTE" || juros == "CONFIGURADO_MANUALMENTE" {
                Text("Encadeamento configurado manualmente no arquivo da Fábrica: os períodos seguem como vieram.")
                    .font(.oCaption)
                    .foregroundStyle(Color.oTextMuted)
            }
        }
        .padding(OSpace.md)
        .background(Color.oCanvas, in: RoundedRectangle(cornerRadius: ORadius.control, style: .continuous))
    }
}

// MARK: - Benefícios

private struct CalcsRgpsBenefitListCard: View {
    @Bindable var model: CalcsRgpsModel
    let path: String
    let title: String
    let paid: Bool
    let editable: Bool

    var body: some View {
        let items = model.array(path)
        OSectionCard(title, icon: paid ? OIcon.handHoldingUsd : OIcon.usdCircle) {
            VStack(alignment: .leading, spacing: OSpace.md) {
                if paid {
                    Text("Administrativos ou por tutela, recebidos no período.").font(.oFootnote).foregroundStyle(Color.oTextMuted)
                }
                if items.isEmpty {
                    Text(paid ? "Nenhum benefício pago." : "Nenhum benefício devido.").font(.oSubheadline).foregroundStyle(Color.oTextMuted)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                            if index > 0 { ODivider() }
                            row(item, index: index)
                        }
                    }
                }
                if editable {
                    OButton(paid ? "Incluir benefício pago" : "Incluir benefício devido", icon: .plus, variant: .outline, size: .small) {
                        model.setArray(path, items + [CalcsRgpsArrearsDefaults.newBenefit()])
                    }
                }
            }
        }
    }

    private func row(_ item: JSONValue, index: Int) -> some View {
        let name = "\(paid ? "Benefício pago" : "Benefício devido") \(index + 1)"
        return HStack(spacing: OSpace.sm) {
            NavigationLink {
                CalcsRgpsBenefitEditor(model: model, path: "\(path).\(index)", title: name, paid: paid, editable: editable)
            } label: {
                HStack(spacing: OSpace.sm) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(name).font(.oCalloutMedium).foregroundStyle(Color.oText)
                        Text("\(RgpsLabels.especieLabel(item["especie"]?.intValue)) · DIB \(CalcsFmt.date(item["dib"]?.stringValue)) · RMI \(CalcsFmt.brl(item["dadosRmi"]?["valor"]?.doubleValue))")
                            .font(.oCaption)
                            .foregroundStyle(Color.oTextMuted)
                            .lineLimit(2)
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
                    Button(role: .destructive) { model.removeItem(path, at: index) } label: { Label("Remover benefício", icon: .trashAlt) }
                } label: {
                    IconView(.ellipsisV, size: 18).foregroundStyle(Color.oTextMuted).frame(width: 32, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Ações do \(name.lowercased())")
            }
        }
    }
}

private struct CalcsRgpsBenefitEditor: View {
    @Bindable var model: CalcsRgpsModel
    let path: String
    let title: String
    let paid: Bool
    let editable: Bool

    private func k(_ key: String) -> String { "\(path).\(key)" }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: OSpace.xl) {
                OFormSection("Benefício") { benefitFields }
                OFormSection("Reajuste, abono e acumulação") { readjustFields }
            }
            .padding(OSpace.page)
            .oReadableWidth(680)
        }
        .scrollDismissesKeyboard(.interactively)
        .oScreenBackground()
        .disabled(!editable)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private var benefitFields: some View {
        OSelectField("Espécie", selection: model.especie(k("especie")), options: CalcsRgpsBenefitsDefaults.especieOptions())
        OTextField("NB", text: model.text(k("nb"), max: 20), placeholder: "000.000.000-0", keyboard: .numbersAndPunctuation)
        CalcsAdaptiveRow {
            CalcsOptionalDateField("DIB", date: model.requiredDate(k("dib")))
            CalcsOptionalDateField("DCB", date: model.date(k("dcb")))
        }
        CalcsDecimalField("RMI", value: model.money(k("dadosRmi.valor")))
        OSelectField("Base de reajuste", selection: model.choice(k("dadosRmi.baseReajuste"), default: "BENEFICIO_INDEPENDENTE"),
                     options: calcsOptions(RgpsLabels.baseReajuste))
        CalcsDecimalField("Índice de reposição do teto (IRT)", value: model.money(k("dadosRmi.irt")), money: false)
        CalcsOptionalDateField("Computar a partir de", date: model.date(k("dadosReajuste.computarAPartirDe")))
        if model.value(k("dadosRmi.baseReajuste"))?.stringValue == "SB_ORIGINARIO" {
            CalcsDecimalField("Salário de benefício", value: model.money(k("dadosRmi.sb")))
            CalcsDecimalField("Coeficiente (%)", value: model.percent(k("dadosRmi.coeficiente")), money: false)
        }
    }

    @ViewBuilder
    private var readjustFields: some View {
        let dib = model.value(k("dib"))?.stringValue ?? ""
        CalcsOptionalDateField("Início do adicional de 25%", date: model.date(k("dadosReajuste.inicioAdicional25PorCento")))
        CalcsOptionalDateField("Referência do 1º reajuste", date: model.date(k("dadosReajuste.referenciaPrimeiroReajuste")))
        CalcsDecimalField("Piso (% do mínimo)", value: model.percent(k("dadosReajuste.percentualPiso")), money: false)
        OSelectField("Abono nas extremidades", selection: model.optionalText(k("dadosReajuste.criterioApuracaoAbono")),
                     options: calcsOptionalOptions(RgpsLabels.criterioAbono, none: "Padrão da Fábrica"))
        OToggleRow("Limitar a base de reajuste ao teto", isOn: model.bool(k("dadosReajuste.limitarBaseReajuste")))
        OToggleRow("Apurar a antecipação do abono", isOn: model.bool(k("dadosReajuste.anteciparAbono")))
        OToggleRow("Acumulação (EC 103, art. 24, § 2º)", isOn: model.bool(k("dadosReajuste.acumulacaoEc103")))
        if paid {
            OToggleRow("Limitar os descontos ao benefício devido", isOn: model.bool(k("dadosReajuste.limitarDescontos")))
            OToggleRow("Reconstituir o desconto administrativo por acumulação", isOn: model.bool(k("dadosReajuste.reconstituirDescontoAdmAcumulacao")))
        }
        if !dib.isEmpty && dib < "1992-07-01" {
            OToggleRow("Reajustes da OS 121 do INSS", isOn: model.bool(k("dadosReajuste.aplicarOs121")))
        }
        if !dib.isEmpty && dib < "1991-09-01" {
            OToggleRow("Reajuste de 147,06% em set/91", isOn: model.bool(k("dadosReajuste.aplicarReajuste147EmSet91")))
        }
    }
}

// MARK: - Honorários, multa e outros débitos

private struct CalcsRgpsFeesCard: View {
    let model: CalcsRgpsModel

    var body: some View {
        let base = model.value("honorarios.baseIncidencia")?.stringValue ?? "NAO_APURAR"
        let multa = model.value("multa.baseIncidencia")?.stringValue ?? "NAO_APURAR"
        OSectionCard("Honorários e multa", icon: .briefcase) {
            VStack(alignment: .leading, spacing: OSpace.md) {
                OSelectField("Honorários sobre", selection: model.choice("honorarios.baseIncidencia", default: "NAO_APURAR"),
                             options: calcsOptions(RgpsLabels.baseHonorarios))
                if base == "VALOR_DA_CONDENACAO" || base == "VALOR_DA_CAUSA" { proportionalFees }
                if base == "VALOR_ARBITRADO" {
                    CalcsDecimalField("Valor arbitrado", value: model.money("honorarios.valorArbitrado"))
                    CalcsOptionalDateField("Data do arbitramento", date: model.date("honorarios.dataArbitramento"))
                }
                OToggleRow("Destacar os honorários contratuais do resultado", isOn: model.bool("honorariosContratuais.destacar"))
                if model.value("honorariosContratuais.destacar")?.boolValue == true {
                    CalcsDecimalField("Honorários contratuais (%)", value: model.percent("honorariosContratuais.percentual"), money: false)
                }
                ODivider()
                OSelectField("Multa sobre", selection: model.choice("multa.baseIncidencia", default: "NAO_APURAR"),
                             options: calcsOptions(RgpsLabels.baseHonorarios))
                if multa == "VALOR_DA_CONDENACAO" || multa == "VALOR_DA_CAUSA" {
                    HStack(alignment: .top, spacing: OSpace.md) {
                        CalcsDecimalField("Percentual da multa", value: model.percent("multa.percentual"), money: false)
                        CalcsDecimalField("Limite da multa", value: model.money("multa.limite"))
                    }
                }
                if multa == "VALOR_ARBITRADO" {
                    CalcsDecimalField("Valor arbitrado da multa", value: model.money("multa.valorArbitrado"))
                    CalcsOptionalDateField("Data do arbitramento da multa", date: model.date("multa.dataArbitramento"))
                }
            }
        }
    }

    @ViewBuilder
    private var proportionalFees: some View {
        CalcsDecimalField("Percentual", value: model.percent("honorarios.percentual"), money: false)
        CalcsAdaptiveRow {
            CalcsOptionalDateField("Termo final", date: model.date("honorarios.termoFinal"))
            CalcsOptionalDateField("Data da sentença", date: model.date("honorarios.dataSentenca"))
        }
        HStack(alignment: .top, spacing: OSpace.md) {
            CalcsDecimalField("Limite", value: model.money("honorarios.limite"))
            CalcsDecimalField("Limite em salários mínimos", value: model.money("honorarios.limiteEmSalariosMinimos"), money: false)
        }
        OToggleRow("Descontar os benefícios pagos da base", isOn: model.bool("honorarios.descontarBeneficio"))
        OToggleRow("Faixas do art. 85, § 3º, do CPC", isOn: model.bool("honorarios.aplicarFaixasArt85Cpc"))
    }
}

private struct CalcsRgpsDebtsCard: View {
    let model: CalcsRgpsModel
    let editable: Bool

    var body: some View {
        let items = model.array("outroDebitos")
        OSectionCard("Outros débitos", icon: .receipt) {
            VStack(alignment: .leading, spacing: OSpace.md) {
                Text("Custas, multas e outros valores corrigidos pelo critério das condenações em geral.")
                    .font(.oFootnote).foregroundStyle(Color.oTextMuted)
                ForEach(Array(items.indices), id: \.self) { i in
                    debt(items[i], index: i)
                }
                if editable {
                    OButton("Incluir débito", icon: .plus, variant: .outline, size: .small) {
                        model.setArray("outroDebitos", items + [.object(["data": .string(""), "valor": .null, "descricao": .string("")])])
                    }
                }
            }
        }
        .disabled(!editable)
    }

    private func debt(_ item: JSONValue, index i: Int) -> some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            HStack {
                Text(item["descricao"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 } ?? "Débito \(i + 1)")
                    .font(.oSubheadlineMedium).foregroundStyle(Color.oText)
                Spacer()
                if editable {
                    OIconButton(.trashAlt, label: "Remover débito \(i + 1)", size: 16, tint: .oDanger) {
                        model.removeItem("outroDebitos", at: i)
                    }
                }
            }
            CalcsAdaptiveRow {
                CalcsOptionalDateField("Data", date: model.requiredDate("outroDebitos.\(i).data"))
                CalcsDecimalField("Valor", value: model.money("outroDebitos.\(i).valor"))
            }
            OTextField("Descrição", text: model.text("outroDebitos.\(i).descricao", max: 200))
            CalcsOptionalDateField("Juros desde", date: model.date("outroDebitos.\(i).inicioJuros"))
            OToggleRow("Entra na base de honorários e multa", isOn: model.bool("outroDebitos.\(i).baseHonorariosMulta"))
        }
        .padding(OSpace.md)
        .background(Color.oCanvas, in: RoundedRectangle(cornerRadius: ORadius.control, style: .continuous))
    }
}

// MARK: - Resultados

private struct CalcsRgpsArrearsResult: View {
    let detail: RgpsDetail?

    var body: some View {
        if let d = detail, d.status == "COMPUTED", let r = d.result {
            OSectionCard("Resultado da liquidação", icon: .usdCircle) {
                VStack(alignment: .leading, spacing: OSpace.md) {
                    ForEach((r["alerta"]?.arrayValue ?? []).compactMap(\.stringValue), id: \.self) { a in
                        OBanner(a, tone: .warning)
                    }
                    CalcsRgpsArrearsTotals(result: r)
                    details(r)
                    Text(footer(r)).font(.oCaption).foregroundStyle(Color.oTextSubtle)
                }
            }
            if let table = r["atrasados"]?["tabelaAtualizacao"]?.arrayValue, !table.isEmpty {
                CalcsRgpsUpdateTable(rows: table)
            }
        }
    }

    @ViewBuilder
    private func details(_ r: JSONValue) -> some View {
        if let hc = r["honorariosContratuais"], hc != .null {
            Text("Honorários contratuais (\(CalcsFmt.number((hc["percentual"]?.doubleValue ?? 0) * 100))%): \(CalcsFmt.brl(hc["honorarios"]?["total"]?.doubleValue)) · parte autora: \(CalcsFmt.brl(hc["autor"]?["total"]?.doubleValue))")
                .font(.oSubheadline).foregroundStyle(Color.oText)
        }
        if let rra = r["atrasados"]?["dadosRra"], rra != .null {
            Text("Rendimentos recebidos acumuladamente: \(rra["mesesAnteriores"]?.intValue ?? 0) meses de exercícios anteriores (\(CalcsFmt.brl(rra["totalAnteriores"]?.doubleValue))) e \(rra["mesesCorrente"]?.intValue ?? 0) do exercício corrente (\(CalcsFmt.brl(rra["totalCorrente"]?.doubleValue))).")
                .font(.oFootnote).foregroundStyle(Color.oTextMuted)
        }
        if let alcada = r["dadosAlcada"], alcada != .null {
            let limit = alcada["deducao"]?["limite"]?.doubleValue.map { " · limite de 60 salários mínimos: \(CalcsFmt.brl($0))" } ?? ""
            Text("Valor da causa (alçada): \(CalcsFmt.brl(alcada["valorAlcada"]?.doubleValue))\(limit)")
                .font(.oSubheadline).foregroundStyle(Color.oText)
        } else if let motivo = r["motivoAlcadaNaoApurada"]?.stringValue {
            Text(motivo).font(.oFootnote).foregroundStyle(Color.oTextMuted)
        }
        if let devidos = r["beneficiosDevidos"]?.arrayValue, !devidos.isEmpty {
            Text("Benefícios devidos: \(devidos.map { RgpsLabels.especieLabel($0["beneficio"]?["especie"]?.intValue) }.joined(separator: "; ")).")
                .font(.oCaption).foregroundStyle(Color.oTextMuted)
        }
    }

    private func footer(_ r: JSONValue) -> String {
        [
            "Atualizado até \(CalcsFmt.ym(r["dataAtualizacao"]?.stringValue))",
            r["marcoPrescricional"]?.stringValue.map { "marco prescricional \(CalcsFmt.date($0))" },
            r["inicioDiferencas"]?.stringValue.map { "diferenças de \(CalcsFmt.date($0)) a \(CalcsFmt.date(r["terminoDiferencas"]?.stringValue))" },
        ].compactMap { $0 }.joined(separator: " · ")
    }
}

private struct CalcsRgpsArrearsTotals: View {
    let result: JSONValue

    var body: some View {
        let rows: [(String, JSONValue?)] = [
            ("Atrasados (principal e juros)", result["atrasados"]?["valorDevido"]),
            ("Honorários de sucumbência", result["honorarios"]?["valorDevido"]),
            ("Multa", result["multa"]?["valorDevido"]),
            ("Outros débitos", result["outrosDebitos"]?["valorDevido"]),
        ]
        VStack(spacing: 0) {
            ForEach(Array(rows.filter { ($0.1?["total"]?.doubleValue ?? 0) != 0 }.enumerated()), id: \.offset) { _, row in
                valueRow(row.0, row.1, bold: false)
                ODivider()
            }
            valueRow("Total devido", result["totalDevido"], bold: true)
        }
    }

    private func valueRow(_ label: String, _ v: JSONValue?, bold: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text(label).font(bold ? .oHeadline : .oSubheadline).foregroundStyle(Color.oText)
                Spacer()
                Text(CalcsFmt.brl(v?["total"]?.doubleValue))
                    .font(bold ? .inter(17, .bold, relativeTo: .headline) : .oCalloutMedium)
                    .monospacedDigit()
                    .foregroundStyle(bold ? Color.oPrimaryText : Color.oText)
            }
            Text("Principal \(CalcsFmt.brl(v?["principal"]?.doubleValue)) · juros \(CalcsFmt.brl(v?["jurosMora"]?.doubleValue)) · SELIC \(CalcsFmt.brl(v?["selic"]?.doubleValue))")
                .font(.oCaption)
                .foregroundStyle(Color.oTextMuted)
        }
        .padding(.vertical, OSpace.sm)
        .accessibilityElement(children: .combine)
    }
}

private struct CalcsRgpsUpdateTable: View {
    let rows: [JSONValue]
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            Button { withAnimation(.easeOut(duration: 0.2)) { expanded.toggle() } } label: {
                HStack(spacing: OSpace.sm) {
                    IconView(.table, size: 16).foregroundStyle(Color.oTextMuted)
                    Text("Tabela de atualização (\(rows.count) competências)").font(.oHeadline).foregroundStyle(Color.oText)
                    Spacer()
                    IconView(expanded ? .angleUp : .angleDown, size: 16).foregroundStyle(Color.oTextMuted)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if expanded {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { index, l in
                        if index > 0 { ODivider() }
                        line(l)
                    }
                }
            }
        }
        .oCard()
    }

    private func line(_ l: JSONValue) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(CalcsFmt.ym(l["competencia"]?.stringValue)).font(.oCalloutMedium).monospacedDigit()
                Spacer()
                Text(CalcsFmt.brl(l["valorDevido"]?.doubleValue)).font(.oCalloutMedium).monospacedDigit()
            }
            .foregroundStyle(Color.oText)
            Text("Principal \(CalcsFmt.brl(l["principal"]?.doubleValue)) · índice \(CalcsFmt.number(l["indice"]?.doubleValue, digits: 6)) · atualizado \(CalcsFmt.brl(l["principalAtualizado"]?.doubleValue)) · juros \(CalcsFmt.brl(l["valorJurosMora"]?.doubleValue)) · SELIC \(CalcsFmt.brl(l["valorSelic"]?.doubleValue))")
                .font(.oCaption)
                .foregroundStyle(Color.oTextMuted)
        }
        .padding(.vertical, OSpace.sm)
    }
}

private struct CalcsRgpsCauseResult: View {
    let detail: RgpsDetail?

    var body: some View {
        if let d = detail, d.status == "COMPUTED", let r = d.result {
            let situacao = r["situacao"]?.stringValue ?? "indisponivel"
            OSectionCard("Valor da causa", icon: .landmark) {
                VStack(alignment: .leading, spacing: OSpace.md) {
                    OBadge(RgpsLabels.valorCausaSituacao[situacao] ?? situacao, tone: tone(situacao))
                    if situacao != "indisponivel" {
                        VStack(spacing: 0) {
                            CalcsValueRow("Valor da causa", CalcsFmt.brl(r["valor"]?.doubleValue), emphasis: true)
                            ODivider()
                            CalcsValueRow("Limite dos JEF (60 salários mínimos)", CalcsFmt.brl(r["limite"]?.doubleValue))
                            ODivider()
                            CalcsValueRow("Excedente", CalcsFmt.brl(r["excedente"]?.doubleValue))
                        }
                    } else if let motivo = r["motivoNaoApurada"]?.stringValue {
                        Text(motivo).font(.oSubheadline).foregroundStyle(Color.oTextMuted)
                    }
                    Text("Vencidas até o ajuizamento, atualizadas, mais 12 vincendas (CPC, art. 292, §§ 1º e 2º).")
                        .font(.oCaption).foregroundStyle(Color.oTextSubtle)
                }
            }
            .accessibilityIdentifier("calculations.rgps.valorCausa")
        }
    }

    private func tone(_ situacao: String) -> OTone {
        switch situacao {
        case "acima": .warning
        case "indisponivel": .neutral
        default: .success
        }
    }
}
