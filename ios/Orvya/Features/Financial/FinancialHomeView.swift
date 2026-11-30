import OrvyaKit
import SwiftUI

/// Abas do Financeiro (como o web): Lançamentos | Faturas | Honorários | Fluxo de caixa | Configurações.
enum FinSection: String, CaseIterable, Identifiable {
    case entries, bills, honoraries, cashFlow, settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .entries: "Lançamentos"
        case .bills: "Faturas"
        case .honoraries: "Honorários"
        case .cashFlow: "Fluxo de caixa"
        case .settings: "Configurações"
        }
    }

    var icon: String {
        switch self {
        case .entries: "list.bullet.rectangle"
        case .bills: "doc.text"
        case .honoraries: "briefcase"
        case .cashFlow: "chart.bar.xaxis"
        case .settings: "gearshape"
        }
    }

    /// Lançamentos não exigem plano; Honorários exigem `billing`; os demais, `financial` (`FinancialPage` do web).
    func visible(_ a: FinAccess) -> Bool {
        switch self {
        case .entries, .settings: a.financial
        case .honoraries: a.honoraries && a.planBilling
        case .bills, .cashFlow: a.financial && a.planFinancial
        }
    }
}

/// Financeiro do escritório. Quem só tem honorários vê Honorários e despesas (`HonorariesView`).
struct FinancialHomeView: View {
    @Environment(SessionStore.self) private var session
    @State private var section: FinSection = .entries
    @State private var lookups = FinLookups()

    init() {}

    var body: some View {
        let access = session.finAccess
        let sections = FinSection.allCases.filter { $0.visible(access) }
        Group {
            if !access.financial {
                if access.honoraries && access.planBilling {
                    HonorariesView()
                } else {
                    FinLockedView(title: "Acesso restrito", message: "Você não tem permissão para acessar o módulo financeiro. Solicite ao administrador do escritório.")
                        .navigationTitle("Financeiro")
                }
            } else {
                content(section: sections.contains(section) ? section : .entries)
                    .safeAreaInset(edge: .top, spacing: 0) { chips(sections) }
                    .navigationTitle("Financeiro")
                    .navigationBarTitleDisplayMode(.inline)
            }
        }
        .task { await lookups.load(session) }
    }

    @ViewBuilder
    private func content(section: FinSection) -> some View {
        switch section {
        case .entries: FinEntriesSection(lookups: lookups)
        case .bills: FinBillsSection(lookups: lookups)
        case .honoraries: FinHonorariesContent(embedded: true)
        case .cashFlow: FinCashFlowSection(lookups: lookups)
        case .settings: FinSettingsSection(lookups: lookups)
        }
    }

    private func chips(_ sections: [FinSection]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(sections) { s in
                    Button {
                        section = s
                    } label: {
                        Text(s.title)
                            .font(.orvya(.subheadline, weight: section == s ? .semibold : .regular))
                            .padding(.horizontal, 14)
                            .frame(minHeight: 34)
                            .foregroundStyle(section == s ? Color.white : Color.orvyaInk)
                            .background(section == s ? Color.buttonPrimary : Color.orvyaSoft, in: Capsule())
                            // A cápsula fica baixa, mas a área de toque chega aos 44 pt.
                            .padding(.vertical, 5)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(section == s ? .isSelected : [])
                    .accessibilityIdentifier("financial.aba.\(s.rawValue)")
                }
            }
            .padding(.horizontal, OrvyaLayout.margin)
            .padding(.vertical, 1)
        }
        .scrollIndicators(.hidden)
        // Opaca e branca como a barra de navegação logo acima (sem o material translúcido).
        .background(Color.orvyaCanvas)
    }
}
