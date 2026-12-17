import OrvyaKit
import SwiftUI

// Card Financeiro/Cobranças do Início (ChargesOverview do web), só com `financial.access`: Financeiro mostra o saldo
// das contas ativas e os totais do mês de Financeiro › Lançamentos (realizado, a receber e a pagar); Cobranças soma a
// situação das cobranças das contas credenciadas no período (dia, semana ou mês). Os valores começam ocultos e as
// escolhas ficam guardadas por pessoa e escritório, como no web.

enum WorkspaceFinanceView: String, Sendable, CaseIterable {
    case financial = "FINANCIAL", charges = "CHARGES"

    var label: String {
        switch self {
        case .financial: "Financeiro"
        case .charges: "Cobranças"
        }
    }
}

enum WorkspaceFinancePeriod: String, Sendable, CaseIterable {
    case day = "DAY", week = "WEEK", month = "MONTH"

    var label: String {
        switch self {
        case .day: "Dia"
        case .week: "Semana"
        case .month: "Mês"
        }
    }
}

/// Somas de uma situação das cobranças entre as contas credenciadas.
struct WorkspaceFinanceGroup: Sendable, Identifiable {
    let id: String
    let count: Int
    let value: Decimal
    let net: Decimal
}

/// O que o card mostra na visão aberta.
struct WorkspaceFinanceSnapshot: Sendable {
    let accounts: [WorkspaceFinancialAccount]
    let totals: WorkspaceEntriesTotals?
    let groups: [WorkspaceFinanceGroup]
    let credentialedCount: Int
}

/// Contas e intervalos do card (sem estado, usado fora do ator principal).
enum WorkspaceFinanceMath {
    static func decimal(_ value: String?) -> Decimal {
        Decimal(string: value ?? "0", locale: Locale(identifier: "en_US_POSIX")) ?? 0
    }

    /// Vencimentos do período, com a semana de domingo a sábado como na agenda.
    static func range(_ period: WorkspaceFinancePeriod, today: LocalDate) -> (from: LocalDate, to: LocalDate) {
        switch period {
        case .day:
            return (today, today)
        case .week:
            let from = WorkspaceService.weekStart(of: today)
            return (from, from.adding(days: 6))
        case .month:
            let first = LocalDate(year: today.year, month: today.month, day: 1)
            let days = Calendar.utc.range(of: .day, in: .month, for: first.utcDate)?.count ?? 30
            return (first, LocalDate(year: today.year, month: today.month, day: days))
        }
    }

    static func fetch(service: WorkspaceService, view: WorkspaceFinanceView, period: WorkspaceFinancePeriod,
                      today: LocalDate) async throws -> WorkspaceFinanceSnapshot {
        let accounts = try await service.financialAccounts()
        let credentialed = accounts.filter { $0.chargeEnabled == true && $0.isActive }
        if view == .financial {
            // O Financeiro é sempre o mês corrente, como na página Financeiro.
            let r = range(.month, today: today)
            let totals = try await service.entriesTotals(from: r.from, to: r.to)
            return WorkspaceFinanceSnapshot(accounts: accounts, totals: totals, groups: [], credentialedCount: credentialed.count)
        }
        let r = range(period, today: today)
        var counts: [String: Int] = [:]
        var values: [String: Decimal] = [:]
        var nets: [String: Decimal] = [:]
        for account in credentialed {
            let summary = try await service.chargeSummary(accountId: account.id, from: r.from, to: r.to)
            for key in WorkspaceChargeSummary.order {
                guard let group = summary.groups[key] else { continue }
                counts[key, default: 0] += group.count
                values[key, default: 0] += decimal(group.value)
                nets[key, default: 0] += decimal(group.netValue)
            }
        }
        let groups = WorkspaceChargeSummary.order.map { key in
            WorkspaceFinanceGroup(id: key, count: counts[key] ?? 0, value: values[key] ?? 0, net: nets[key] ?? 0)
        }
        return WorkspaceFinanceSnapshot(accounts: accounts, totals: nil, groups: groups, credentialedCount: credentialed.count)
    }
}

@MainActor
@Observable
final class WorkspaceFinanceModel {
    let service: WorkspaceService
    let today: LocalDate
    private let prefsKey: String
    private(set) var view: WorkspaceFinanceView
    private(set) var period: WorkspaceFinancePeriod
    private(set) var showValues: Bool
    private(set) var loader: Loader<WorkspaceFinanceSnapshot>

    init(client: APIClient, today: LocalDate, prefsKey: String) {
        let service = WorkspaceService(client: client)
        self.service = service
        self.today = today
        self.prefsKey = prefsKey
        let defaults = UserDefaults.standard
        let view = WorkspaceFinanceView(rawValue: defaults.string(forKey: prefsKey + ":view") ?? "") ?? .financial
        let period = WorkspaceFinancePeriod(rawValue: defaults.string(forKey: prefsKey + ":period") ?? "") ?? .week
        self.view = view
        self.period = period
        showValues = defaults.string(forKey: prefsKey + ":visibility") == "visible"
        loader = WorkspaceFinanceModel.makeLoader(service: service, view: view, period: period, today: today)
    }

    private static func makeLoader(service: WorkspaceService, view: WorkspaceFinanceView, period: WorkspaceFinancePeriod,
                                   today: LocalDate) -> Loader<WorkspaceFinanceSnapshot> {
        Loader { try await WorkspaceFinanceMath.fetch(service: service, view: view, period: period, today: today) }
    }

    func setView(_ value: WorkspaceFinanceView) async {
        guard value != view else { return }
        view = value
        UserDefaults.standard.set(value.rawValue, forKey: prefsKey + ":view")
        loader = WorkspaceFinanceModel.makeLoader(service: service, view: value, period: period, today: today)
        await loader.load()
    }

    func setPeriod(_ value: WorkspaceFinancePeriod) async {
        guard value != period else { return }
        period = value
        UserDefaults.standard.set(value.rawValue, forKey: prefsKey + ":period")
        loader = WorkspaceFinanceModel.makeLoader(service: service, view: view, period: value, today: today)
        await loader.load()
    }

    func toggleValues() {
        showValues.toggle()
        UserDefaults.standard.set(showValues ? "visible" : "hidden", forKey: prefsKey + ":visibility")
    }
}

// MARK: - Card

struct WorkspaceFinanceCard: View {
    @Environment(SessionStore.self) private var session
    @State private var model: WorkspaceFinanceModel?

    var body: some View {
        Group {
            if let model {
                WorkspaceFinanceContent(model: model)
            } else {
                WorkspacePlaceholder(rows: 3).oCard()
            }
        }
        .task {
            guard model == nil else { return }
            let tz = session.me?.timeZone ?? .current
            let key = "orvya.workspace.financial:\(session.me?.user.id ?? "-"):\(session.me?.tenant?.id ?? "")"
            let created = WorkspaceFinanceModel(client: session.client, today: LocalDate(Date(), timeZone: tz), prefsKey: key)
            model = created
            await created.loader.load()
        }
        .accessibilityIdentifier("workspace.finance")
    }
}

private struct WorkspaceFinanceContent: View {
    let model: WorkspaceFinanceModel
    @Environment(SessionStore.self) private var session
    @Environment(AppRouter.self) private var router

    var body: some View {
        VStack(alignment: .leading, spacing: OSpace.md) {
            controls
            WorkspaceLoadable(model.loader, placeholderRows: 3) { snapshot in
                content(snapshot)
            }
        }
        .oCard()
        .onChange(of: ChangeFeed.shared.version(for: .financial)) { _, _ in
            Task { await model.loader.load() }
        }
        .onChange(of: ChangeFeed.shared.version(for: .charges)) { _, _ in
            Task { await model.loader.load() }
        }
    }

    private var viewBinding: Binding<WorkspaceFinanceView> {
        Binding(get: { model.view }, set: { value in Task { await model.setView(value) } })
    }

    private var controls: some View {
        HStack(spacing: OSpace.sm) {
            Picker("Visão do card", selection: viewBinding) {
                ForEach(WorkspaceFinanceView.allCases, id: \.self) { view in
                    Text(view.label).tag(view)
                }
            }
            .pickerStyle(.segmented)
            .fixedSize()
            .accessibilityIdentifier("workspace.finance.view")
            OIconButton(model.showValues ? .eye : .eyeSlash,
                        label: model.showValues ? "Ocultar valores em reais" : "Mostrar valores em reais",
                        size: 18, tint: .oTextMuted) {
                model.toggleValues()
            }
            .accessibilityIdentifier("workspace.finance.visibility")
            Spacer(minLength: 0)
            if model.view == .charges {
                periodMenu
            }
        }
    }

    private var periodMenu: some View {
        Menu {
            ForEach(WorkspaceFinancePeriod.allCases, id: \.self) { period in
                Button {
                    Task { await model.setPeriod(period) }
                } label: {
                    if period == model.period {
                        Label(period.label, systemImage: "checkmark")
                    } else {
                        Text(period.label)
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(model.period.label).font(.oFootnoteMedium)
                IconView(.angleDown, size: 12)
            }
            .foregroundStyle(Color.oPrimaryText)
            .frame(minHeight: 32)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Período: \(model.period.label)")
        .accessibilityIdentifier("workspace.finance.period")
    }

    @ViewBuilder
    private func content(_ snapshot: WorkspaceFinanceSnapshot) -> some View {
        if model.view == .charges && snapshot.credentialedCount == 0 {
            noAccount(snapshot)
        } else if model.view == .financial {
            WorkspaceFinanceTiles(tiles: financialTiles(snapshot)) { router.select(.financial) }
        } else {
            WorkspaceFinanceTiles(tiles: chargeTiles(snapshot)) { router.select(.charges) }
        }
    }

    @ViewBuilder
    private func noAccount(_ snapshot: WorkspaceFinanceSnapshot) -> some View {
        let canCredential = session.member?.can(.adminAccess) == true && session.me?.isReadOnly != true
        VStack(alignment: .leading, spacing: OSpace.sm) {
            OBanner("Conecte uma conta financeira ao Asaas ou à Efí Bank." + (canCredential ? "" : " Peça a um administrador do escritório."),
                    title: "Credencie uma conta para emitir cobranças", tone: .primary)
            if canCredential {
                OTextLink("Abrir o Financeiro", icon: .arrowRight) { router.select(.financial) }
                    .font(.oSubheadlineMedium)
            }
        }
    }

    // MARK: Indicadores

    private static let hidden = "R$ ••••••"

    private func money(_ value: Decimal) -> String {
        model.showValues ? BR.money(value) : Self.hidden
    }

    private static func plural(_ n: Int, _ one: String, _ many: String) -> String {
        "\(n) \(n == 1 ? one : many)"
    }

    private func differs(_ a: Decimal, _ b: Decimal) -> Bool {
        let x = NSDecimalNumber(decimal: a).doubleValue
        let y = NSDecimalNumber(decimal: b).doubleValue
        return (x * 100).rounded() != (y * 100).rounded()
    }

    private func financialTiles(_ snapshot: WorkspaceFinanceSnapshot) -> [WorkspaceFinanceTile] {
        let active = snapshot.accounts.filter(\.isActive)
        let balance = active.reduce(Decimal(0)) { $0 + WorkspaceFinanceMath.decimal($1.balance) }
        let forecast = active.reduce(Decimal(0)) { $0 + WorkspaceFinanceMath.decimal($1.forecastBalance) }
        let accountsText = Self.plural(active.count, "conta", "contas")
        let balanceHint = model.showValues && differs(forecast, balance) ? "\(BR.money(forecast)) previsto" : accountsText
        let totals = snapshot.totals
        let settled = WorkspaceFinanceMath.decimal(totals?.settledBalance)
        let rows: [(String, Decimal, Int, OTone)] = [
            ("Realizado", settled, totals?.settledCount ?? 0, settled < 0 ? .danger : .success),
            ("A receber", WorkspaceFinanceMath.decimal(totals?.inPending), totals?.inPendingCount ?? 0, .warning),
            ("A pagar", WorkspaceFinanceMath.decimal(totals?.outPending), totals?.outPendingCount ?? 0, .warning),
        ]
        let totalCount = rows.reduce(0) { $0 + $1.2 }
        var tiles = [
            WorkspaceFinanceTile(id: "balance", label: "Saldo", value: money(balance), hint: balanceHint, share: nil,
                                 tone: balance < 0 ? .danger : .primary),
        ]
        for row in rows {
            tiles.append(WorkspaceFinanceTile(id: row.0, label: row.0, value: money(row.1),
                                              hint: Self.plural(row.2, "lançamento", "lançamentos"),
                                              share: totalCount > 0 ? Double(row.2) / Double(totalCount) : 0, tone: row.3))
        }
        return tiles
    }

    private func chargeTiles(_ snapshot: WorkspaceFinanceSnapshot) -> [WorkspaceFinanceTile] {
        let totalValue = snapshot.groups.reduce(Decimal(0)) { $0 + $1.value }
        let total = NSDecimalNumber(decimal: totalValue).doubleValue
        return snapshot.groups.map { (group: WorkspaceFinanceGroup) -> WorkspaceFinanceTile in
            let hint = model.showValues && differs(group.net, group.value)
                ? "\(BR.money(group.net)) líquido"
                : Self.plural(group.count, "cobrança", "cobranças")
            let share = total > 0 ? NSDecimalNumber(decimal: group.value).doubleValue / total : 0
            return WorkspaceFinanceTile(id: group.id, label: WorkspaceChargeSummary.label(group.id), value: money(group.value),
                                        hint: hint, share: share, tone: Self.tone(group.id))
        }
    }

    private static func tone(_ group: String) -> OTone {
        switch group {
        case "RECEIVED": .success
        case "CONFIRMED": .primary
        case "PENDING": .warning
        case "OVERDUE": .danger
        default: .neutral
        }
    }
}

struct WorkspaceFinanceTile: Identifiable {
    let id: String
    let label: String
    let value: String
    let hint: String
    let share: Double?
    let tone: OTone
}

/// Indicadores (Kpi do web) em grade de duas colunas; o toque abre o módulo.
private struct WorkspaceFinanceTiles: View {
    let tiles: [WorkspaceFinanceTile]
    let onOpen: () -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: OSpace.sm)], spacing: OSpace.sm) {
            ForEach(tiles) { tile in
                Button(action: onOpen) {
                    WorkspaceFinanceTileView(tile: tile)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("workspace.finance.\(tile.id)")
            }
        }
    }
}

private struct WorkspaceFinanceTileView: View {
    let tile: WorkspaceFinanceTile

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(tile.label).font(.oFootnoteMedium).foregroundStyle(Color.oTextMuted).lineLimit(1)
            Text(tile.value)
                .font(.inter(18, .bold, relativeTo: .title3))
                .monospacedDigit()
                .foregroundStyle(tile.tone.text)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(tile.hint).font(.oCaption).foregroundStyle(Color.oTextSubtle).lineLimit(1)
            if let share = tile.share {
                OProgressBar(value: share, tone: tile.tone)
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(OSpace.md)
        .background(Color.oSurface, in: RoundedRectangle(cornerRadius: ORadius.control, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: ORadius.control, style: .continuous).strokeBorder(Color.oBorderSubtle, lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(tile.label): \(tile.hint), \(tile.value == "R$ ••••••" ? "valor oculto" : tile.value)")
    }
}
