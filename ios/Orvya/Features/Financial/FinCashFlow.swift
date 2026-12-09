import OrvyaKit
import SwiftUI

/// Fluxo de caixa anual: no iPhone, um mês por vez (passado = realizado; atual = realizado e previsto; futuro = previsto),
/// com saldo inicial, entradas e saídas por categoria, transferências (com conta filtrada), saldo do período e final.
struct FinCashFlowSection: View {
    let lookups: FinLookups

    @Environment(SessionStore.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var year: Int
    @State private var monthIndex: Int
    @State private var accountId = ""
    @State private var costCenterId = ""
    @State private var state = FinState<FinCashFlow>()
    @State private var previewer = FilePreviewer()

    init(lookups: FinLookups) {
        self.lookups = lookups
        let today = LocalDate(Date(), timeZone: .saoPaulo)
        _year = State(initialValue: today.year)
        _monthIndex = State(initialValue: today.month - 1)
    }

    private var key: String { "\(year)|\(accountId)|\(costCenterId)" }

    var body: some View {
        List {
            Group {
                Section {
                    HStack {
                        Button { year -= 1 } label: { Image(systemName: "chevron.left").orvyaActionIcon().frame(minWidth: 44, minHeight: 44) }.accessibilityLabel("Ano anterior")
                        Spacer()
                        Text(String(year)).font(.orvya(.headline))
                        Spacer()
                        Button { year += 1 } label: { Image(systemName: "chevron.right").orvyaActionIcon().frame(minWidth: 44, minHeight: 44) }.accessibilityLabel("Próximo ano")
                    }
                    .buttonStyle(.borderless)
                    Picker("Conta", selection: $accountId) {
                        Text("Todas as contas").tag("")
                        ForEach(lookups.accounts) { Text($0.name).tag($0.id) }
                    }
                    Picker("Centro de custo", selection: $costCenterId) {
                        Text("Todos os centros de custo").tag("")
                        ForEach(lookups.costCenters) { Text($0.name).tag($0.id) }
                    }
                }
                if let cf = state.value {
                    monthPicker(cf)
                    monthContent(cf, index: min(max(monthIndex, 0), 11))
                } else if let error = state.error {
                    ErrorStateView(error: error) { await load() }
                        .listRowBackground(Color.clear)
                } else {
                    HStack { Spacer(); ProgressView(); Spacer() }
                        .listRowBackground(Color.clear)
                }
            }
            .orvyaRowDividers()
        }
        .orvyaCanvas()
        .listStyle(.insetGrouped)
        .accessibilityIdentifier("financial.fluxo")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { Group {
                Button { Task { await export() } } label: { Label("Exportar XLSX", systemImage: "square.and.arrow.down") }
                    .accessibilityIdentifier("financial.exportar")
            }.orvyaHeaderTint() }
        }
        .task(id: key) { await load() }
        .refreshable { await load() }
        .filePreview(previewer)
    }

    private func monthPicker(_ cf: FinCashFlow) -> some View {
        Section {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(cf.months) { m in
                            Button { monthIndex = m.index } label: {
                                VStack(spacing: 2) {
                                    Text(m.label).font(.orvya(.subheadline, weight: monthIndex == m.index ? .semibold : .regular))
                                    Text(kindLabel(m.kind)).font(.orvya(.caption2)).foregroundStyle(monthIndex == m.index ? Color.white.opacity(0.85) : Color.secondary)
                                }
                                .padding(.horizontal, 12)
                                .frame(minHeight: 44)
                                .foregroundStyle(monthIndex == m.index ? Color.white : Color.orvyaInk)
                                .background(monthIndex == m.index ? Color.buttonPrimary : Color.orvyaSoft,
                                            in: RoundedRectangle(cornerRadius: OrvyaRadius.control, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .id(m.index)
                            .accessibilityAddTraits(monthIndex == m.index ? .isSelected : [])
                        }
                    }
                    .padding(.horizontal, OrvyaLayout.margin)
                    .padding(.vertical, 4)
                }
                .onAppear { proxy.scrollTo(monthIndex, anchor: .center) }
            }
        }
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets())
    }

    private func kindLabel(_ kind: String) -> String {
        switch kind {
        case "past": "Realizado"
        case "current": "Atual"
        default: "Previsto"
        }
    }

    @ViewBuilder
    private func monthContent(_ cf: FinCashFlow, index: Int) -> some View {
        let kind = cf.months.first { $0.index == index }?.kind ?? "past"
        Section("Saldo inicial") { cells(at(cf.openingBalance, index), kind: kind, bold: true) }
        Section("Entradas") {
            if cf.inflows.isEmpty { Text("Sem entradas").foregroundStyle(.secondary) }
            ForEach(cf.inflows) { r in categoryRow(r, index: index, kind: kind) }
            totalRow("Total de entradas", at(cf.inflowTotal, index), kind: kind)
        }
        Section("Saídas") {
            if cf.outflows.isEmpty { Text("Sem saídas").foregroundStyle(.secondary) }
            ForEach(cf.outflows) { r in categoryRow(r, index: index, kind: kind) }
            totalRow("Total de saídas", at(cf.outflowTotal, index), kind: kind)
        }
        if let t = cf.transfers, index < t.count {
            Section("Transferências") { cells(t[index], kind: kind, bold: false) }
        }
        Section("Saldo do período") { cells(at(cf.periodBalance, index), kind: kind, bold: true) }
        Section("Saldo final") { cells(at(cf.closingBalance, index), kind: kind, bold: true) }
    }

    private func categoryRow(_ r: FinCashRow, index: Int, kind: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Circle().fill(Color(finHex: r.color)).frame(width: 10, height: 10).accessibilityHidden(true)
                Text(r.parentName.map { "\($0) › \(r.name)" } ?? r.name)
            }
            cells(at(r.values, index), kind: kind, bold: false)
        }
    }

    private func totalRow(_ label: String, _ cell: FinCashCell?, kind: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.orvya(.body, weight: .semibold))
            cells(cell, kind: kind, bold: true)
        }
    }

    /// Célula do mês sem estourar o índice quando a série vier mais curta.
    private func at(_ list: [FinCashCell], _ i: Int) -> FinCashCell? { list.indices.contains(i) ? list[i] : nil }

    @ViewBuilder
    private func cells(_ cell: FinCashCell?, kind: String, bold: Bool) -> some View {
        let realized = cell?.realized ?? "0"
        let forecast = cell?.forecast ?? "0"
        if kind == "current" {
            value("Realizado", realized, bold: bold)
            value("Previsto", forecast, bold: bold)
        } else {
            value(kind == "past" ? "Realizado" : "Previsto", kind == "past" ? realized : forecast, bold: bold)
        }
    }

    private func value(_ label: String, _ v: String, bold: Bool) -> some View {
        HStack {
            Text(label).font(.orvya(.caption)).foregroundStyle(.secondary)
            Spacer()
            Text(BR.money(v))
                .font(.orvya(.body, weight: bold ? .semibold : .regular).monospacedDigit())
                .foregroundStyle(FinFormat.isNegative(v) ? Color.statusDanger : Color.orvyaInk)
        }
        .accessibilityElement(children: .combine)
    }

    private func load() async {
        let accounts = accountId.isEmpty ? [] : [accountId]
        let centers = costCenterId.isEmpty ? [] : [costCenterId]
        let y = year
        await state.load { try await session.finService.cashFlow(year: y, accountIds: accounts, costCenterIds: centers) }
    }

    private func export() async {
        let accounts = accountId.isEmpty ? [] : [accountId]
        let centers = costCenterId.isEmpty ? [] : [costCenterId]
        let y = year
        await previewer.open({ try await session.finService.exportCashFlow(year: y, accountIds: accounts, costCenterIds: centers) }, toasts: toasts)
    }
}
