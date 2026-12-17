import Charts
import OrvyaKit
import SwiftUI

// Financeiro › Fluxo de caixa (CashFlowTab do web): ano, realizado/previsto, gráfico mensal, tabela e categorias.

private struct FinCashPoint: Identifiable {
    let id: Int
    let label: String
    let inflow: Double
    let outflow: Double
    let result: Double
    let closing: Double
    let kind: String
}

private struct FinCashCategoryTotal: Identifiable {
    let id: String
    let name: String
    let parent: String?
    let color: String?
    let total: Double
}

/// Aba Fluxo de caixa.
struct FinCashFlowView: View {
    let lookups: FinLookupStore
    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var year = 0
    @State private var accountId = ""
    @State private var forecast = true
    @State private var loader: Loader<FinCashFlow>?
    @State private var previewer = FilePreviewer()

    private var key: String { "\(year)|\(accountId)" }

    var body: some View {
        Group {
            if let loader {
                ScrollView {
                    VStack(alignment: .leading, spacing: OSpace.lg) {
                        controls
                        OAsyncContent(loader) { flow in FinCashFlowContent(flow: flow, forecast: forecast) }
                    }
                    .padding(OSpace.page)
                    .oReadableWidth(960)
                }
                .refreshable { await loader.load() }
            } else {
                OLoadingView()
            }
        }
        .oScreenBackground(.oCanvas)
        .filePreview(previewer)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { menu }
        }
        .task(id: key) {
            if year == 0 {
                year = session.finPerms.today.year
                return
            }
            let service = FinancialService(client: session.client)
            let y = year
            let accounts = accountId.isEmpty ? [] : [accountId]
            let newLoader = Loader { try await service.cashFlow(year: y, accountIds: accounts) }
            loader = newLoader
            await newLoader.load()
        }
        .onChange(of: ChangeFeed.shared.version(for: .financial)) { _, _ in
            Task { await loader?.load() }
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            FinYearBar(year: $year)
            Picker("Valores", selection: $forecast) {
                Text("Realizado").tag(false)
                Text("Previsto").tag(true)
            }
            .pickerStyle(.segmented)
            if let name = lookups.account(accountId)?.name {
                HStack(spacing: OSpace.sm) {
                    IconView(.filter, size: 14).foregroundStyle(Color.oTextMuted)
                    Text(name).font(.oFootnote).foregroundStyle(Color.oTextMuted)
                    Spacer(minLength: 0)
                    OTextLink("Todas as contas") { accountId = "" }.font(.oFootnoteMedium)
                }
            }
        }
    }

    private var menu: some View {
        Menu {
            Picker("Conta", selection: $accountId) {
                Text("Todas as contas").tag("")
                ForEach(lookups.accounts) { a in Text(a.name).tag(a.id) }
            }
            .pickerStyle(.menu)
            Button { Task { await export() } } label: { Label("Exportar planilha", icon: .fileExcel) }
        } label: {
            IconView(.ellipsisV, size: 20)
        }
        .accessibilityLabel("Opções do fluxo de caixa")
        .accessibilityIdentifier("financial.cashflow.menu")
    }

    private func export() async {
        let service = FinancialService(client: session.client)
        let y = year
        let accounts = accountId.isEmpty ? [] : [accountId]
        await previewer.open({ try await service.exportCashFlow(year: y, accountIds: accounts) }, toasts: toasts)
    }
}

private struct FinCashFlowContent: View {
    let flow: FinCashFlow
    let forecast: Bool

    private var points: [FinCashPoint] {
        flow.months.enumerated().map { offset, month in
            FinCashPoint(id: month.index, label: month.label,
                         inflow: cell(flow.inflowTotal, offset), outflow: cell(flow.outflowTotal, offset),
                         result: cell(flow.periodBalance, offset), closing: cell(flow.closingBalance, offset), kind: month.kind)
        }
    }

    private func cell(_ cells: [FinCashCell], _ index: Int) -> Double {
        guard cells.indices.contains(index) else { return 0 }
        return FinFmt.double(cells[index].value(forecast: forecast))
    }

    private func totals(_ rows: [FinCashRow]) -> [FinCashCategoryTotal] {
        rows.map { row in
            let total = row.values.reduce(0.0) { $0 + FinFmt.double($1.value(forecast: forecast)) }
            return FinCashCategoryTotal(id: row.categoryId, name: row.name, parent: row.parentName, color: row.color, total: total)
        }
        .filter { $0.total != 0 }
        .sorted { abs($0.total) > abs($1.total) }
    }

    var body: some View {
        let data = points
        VStack(alignment: .leading, spacing: OSpace.lg) {
            summary(data)
            chartCard(data)
            tableCard(data)
            categoriesCard("Entradas por categoria", icon: .arrowDown, items: totals(flow.inflows), tone: .success)
            categoriesCard("Saídas por categoria", icon: .arrowUp, items: totals(flow.outflows), tone: .danger)
        }
    }

    private func summary(_ data: [FinCashPoint]) -> some View {
        let inflow = data.reduce(0.0) { $0 + $1.inflow }
        let outflow = data.reduce(0.0) { $0 + $1.outflow }
        let closing = data.last?.closing ?? 0
        return FinKPIGrid {
            OKPICard(title: "Entradas no ano", value: BR.money(inflow), icon: .arrowDown, tone: .success)
            OKPICard(title: "Saídas no ano", value: BR.money(outflow), icon: .arrowUp, tone: .danger)
            OKPICard(title: "Resultado", value: BR.money(inflow - outflow), icon: .chartLine, tone: inflow - outflow < 0 ? .danger : .success)
            OKPICard(title: "Saldo final", value: BR.money(closing), icon: .wallet, tone: closing < 0 ? .danger : .primary)
        }
    }

    private func chartCard(_ data: [FinCashPoint]) -> some View {
        OSectionCard(forecast ? "Entradas e saídas (previsto)" : "Entradas e saídas (realizado)", icon: .chartColumn) {
            Chart {
                ForEach(data) { point in
                    BarMark(x: .value("Mês", point.label), y: .value("Valor", point.inflow))
                        .foregroundStyle(by: .value("Tipo", "Entradas"))
                        .position(by: .value("Tipo", "Entradas"))
                    BarMark(x: .value("Mês", point.label), y: .value("Valor", point.outflow))
                        .foregroundStyle(by: .value("Tipo", "Saídas"))
                        .position(by: .value("Tipo", "Saídas"))
                }
            }
            .chartForegroundStyleScale(["Entradas": Color.oSuccess, "Saídas": Color.oDanger])
            .chartLegend(position: .bottom)
            .frame(height: 220)
            .accessibilityLabel("Gráfico de entradas e saídas por mês")
        }
    }

    private func tableCard(_ data: [FinCashPoint]) -> some View {
        OSectionCard("Mês a mês", icon: .table) {
            Grid(alignment: .trailing, horizontalSpacing: OSpace.md, verticalSpacing: OSpace.sm) {
                GridRow {
                    Text("Mês").gridColumnAlignment(.leading)
                    Text("Entradas")
                    Text("Saídas")
                    Text("Saldo")
                }
                .font(.oCaptionMedium)
                .foregroundStyle(Color.oTextMuted)
                ForEach(data) { point in
                    GridRow {
                        Text(point.label).font(point.kind == "current" ? .oFootnoteMedium : .oFootnote)
                            .foregroundStyle(point.kind == "current" ? Color.oPrimaryText : Color.oText)
                        Text(compact(point.inflow)).foregroundStyle(Color.oSuccessText)
                        Text(compact(point.outflow)).foregroundStyle(Color.oDangerText)
                        Text(compact(point.closing)).foregroundStyle(point.closing < 0 ? Color.oDangerText : Color.oText)
                    }
                    .font(.oFootnote)
                    .monospacedDigit()
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private func categoriesCard(_ title: String, icon: OIcon, items: [FinCashCategoryTotal], tone: OTone) -> some View {
        OSectionCard(title, icon: icon) {
            if items.isEmpty {
                Text("Nenhum valor no ano.").font(.oSubheadline).foregroundStyle(Color.oTextMuted)
            } else {
                let maximum = items.map { abs($0.total) }.max() ?? 1
                VStack(alignment: .leading, spacing: OSpace.md) {
                    ForEach(items) { item in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(item.parent.map { "\($0) › \(item.name)" } ?? item.name)
                                    .font(.oSubheadline).foregroundStyle(Color.oText).lineLimit(1)
                                Spacer(minLength: OSpace.sm)
                                Text(BR.money(item.total)).font(.oSubheadlineMedium).monospacedDigit().foregroundStyle(Color.oText)
                            }
                            OProgressBar(value: maximum == 0 ? 0 : abs(item.total) / maximum, tone: tone)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    /// "R$ 12,3 mil" para caber na tabela do iPhone.
    private func compact(_ value: Double) -> String {
        let absolute = abs(value)
        let sign = value < 0 ? "−" : ""
        if absolute >= 1_000_000 { return sign + FinFmt.numberText((absolute / 100_000).rounded() / 10) + " mi" }
        if absolute >= 10_000 { return sign + FinFmt.numberText((absolute / 100).rounded() / 10) + " mil" }
        return BR.money(value)
    }
}
