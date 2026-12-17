import OrvyaKit
import SwiftUI

/// Abas do Financeiro (como o web): Lançamentos | Faturas | Honorários | Fluxo de caixa | Configurações.
enum FinTab: String, CaseIterable, Hashable {
    case entries, bills, honoraries, cashFlow, settings

    var title: String {
        switch self {
        case .entries: "Lançamentos"
        case .bills: "Faturas"
        case .honoraries: "Honorários"
        case .cashFlow: "Fluxo de caixa"
        case .settings: "Configurações"
        }
    }

    /// Lançamentos e configurações só pedem `financial.access`; Honorários, o plano `billing`; Faturas e Fluxo de
    /// caixa, o plano `financial` (`FinancialPage` do web).
    func isVisible(_ perms: FinPerms) -> Bool {
        switch self {
        case .entries, .settings: perms.financial
        case .honoraries: perms.honoraries && perms.planBilling
        case .bills, .cashFlow: perms.financial && perms.planFinancial
        }
    }
}

/// Raiz da seção "Financeiro". Quem não tem o financeiro, mas tem honorários (plano `billing`), vê só Honorários e
/// despesas.
struct FinancialScreen: View {
    @Environment(SessionStore.self) private var session
    @State private var tab: FinTab = .entries
    @State private var lookups = FinLookupStore()

    var body: some View {
        let perms = session.finPerms
        Group {
            if perms.financial {
                FinTabsView(tab: $tab, lookups: lookups, perms: perms)
            } else if perms.honoraries && perms.planBilling {
                FinHonorariesView(lookups: lookups)
            } else {
                FinLockedView()
            }
        }
        .task(id: session.contextVersion) { await lookups.load(client: session.client, force: true) }
        .onChange(of: ChangeFeed.shared.version(for: .financial)) { _, _ in
            Task { await lookups.reloadAccounts(client: session.client) }
        }
    }
}

private struct FinTabsView: View {
    @Binding var tab: FinTab
    let lookups: FinLookupStore
    let perms: FinPerms

    var body: some View {
        let tabs = FinTab.allCases.filter { $0.isVisible(perms) }
        let current = tabs.contains(tab) ? tab : .entries
        VStack(spacing: 0) {
            OTabs(selection: $tab, tabs: tabs.map { ($0, $0.title) })
                .background(Color.oBackground)
                .accessibilityIdentifier("financial.tabs")
            content(current)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .oScreenBackground()
    }

    @ViewBuilder
    private func content(_ tab: FinTab) -> some View {
        switch tab {
        case .entries: FinEntriesView(lookups: lookups)
        case .bills: FinBillsView(lookups: lookups)
        case .honoraries: FinHonorariesView(lookups: lookups)
        case .cashFlow: FinCashFlowView(lookups: lookups)
        case .settings: FinSettingsView(lookups: lookups)
        }
    }
}
