import OrvyaKit
import SwiftUI

// Relatórios (web: modules/reports e modules/dashboards, rota /app/reports): os painéis do Business Intelligence e a
// Análise de atividades em cartões, e a central de relatórios por grupo (rotina, processos e financeiro), conforme o
// plano e o acesso ao financeiro.

/// Telas internas da seção Relatórios.
enum ReportsRoute: Hashable {
    case report(ReportType)
    case dashboards(ReportsDashTab)
    case activitiesAnalysis
}

/// Abas do Business Intelligence.
enum ReportsDashTab: String, Hashable, CaseIterable {
    case overview, strategic, personal

    var title: String {
        switch self {
        case .overview: "Visão geral"
        case .strategic: "Gestão estratégica"
        case .personal: "Estatísticas pessoais"
        }
    }

    var icon: OIcon {
        switch self {
        case .overview: .thLarge
        case .strategic: .chartLine
        case .personal: .circleUser
        }
    }

    var summary: String {
        switch self {
        case .overview: "Atividades atrasadas, movimentação e processos ativos do escritório."
        case .strategic: "Desempenho por responsável no período."
        case .personal: "Suas atividades concluídas nos últimos 12 meses."
        }
    }
}

/// Raiz da seção "Relatórios".
struct ReportsScreen: View {
    @Environment(SessionStore.self) private var session

    var body: some View {
        Group {
            if session.me?.feature("reports") == false {
                CalcsPlanUnavailable(message: "Seu plano não inclui Relatórios.")
            } else {
                ReportsHome(available: available)
            }
        }
        .navigationDestination(for: ReportsRoute.self) { route in
            switch route {
            case let .report(type): ReportsDetailScreen(type: type)
            case let .dashboards(tab): ReportsDashboardsScreen(initial: tab)
            case .activitiesAnalysis: ReportsActivitiesAnalysisScreen()
            }
        }
    }

    /// Relatórios liberados (os financeiros pedem o acesso ao financeiro; o fluxo de caixa, o plano financeiro).
    private var available: [ReportType] {
        ReportType.allCases.filter { type in
            (!type.isFinancial || session.member?.can(.financialAccess) == true) && (type != .cashFlow || session.me?.feature("financial") == true)
        }
    }
}

private struct ReportsHome: View {
    let available: [ReportType]

    private let columns = [GridItem(.adaptive(minimum: 158), spacing: OSpace.md)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                OSectionHeader("Painéis")
                LazyVGrid(columns: columns, spacing: OSpace.md) {
                    ForEach(ReportsDashTab.allCases, id: \.self) { tab in
                        NavigationLink(value: ReportsRoute.dashboards(tab)) {
                            ReportsPanelCard(title: tab.title, summary: tab.summary, icon: tab.icon)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("reports.bi.\(tab.rawValue)")
                    }
                    NavigationLink(value: ReportsRoute.activitiesAnalysis) {
                        ReportsPanelCard(title: "Análise de atividades", summary: "Atividades a concluir e concluídas por responsável.", icon: .chartArea)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("reports.analise")
                }
                .padding(.horizontal, OSpace.page)
                ForEach(ReportGroup.allCases) { group in
                    let types = group.types.filter { available.contains($0) }
                    if !types.isEmpty {
                        OSectionHeader(group.label).padding(.top, OSpace.sm)
                        ORowGroup {
                            ForEach(Array(types.enumerated()), id: \.offset) { index, type in
                                if index > 0 { ODivider(inset: 28) }
                                NavigationLink(value: ReportsRoute.report(type)) {
                                    OListRow(type.label, subtitle: ReportsCatalogUI.summary(type)) {
                                        IconView(ReportsCatalogUI.icon(type)).foregroundStyle(Color.oTextMuted)
                                    } trailing: {
                                        OChevron()
                                    }
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("reports.\(type.rawValue)")
                            }
                        }
                        .padding(.horizontal, OSpace.page)
                    }
                }
            }
            .padding(.bottom, OSpace.xxl)
            .oReadableWidth()
        }
        .oScreenBackground(.oCanvas)
        .accessibilityIdentifier("reports.lista")
    }
}

private struct ReportsPanelCard: View {
    let title: String
    let summary: String
    let icon: OIcon

    var body: some View {
        VStack(alignment: .leading, spacing: OSpace.sm) {
            IconView(icon, size: 20).foregroundStyle(Color.oTextMuted)
            Text(title).font(.oHeadline).foregroundStyle(Color.oText).lineLimit(2)
            Text(summary).font(.oFootnote).foregroundStyle(Color.oTextMuted).lineLimit(3).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 132, alignment: .topLeading)
        .oCard(padding: OSpace.md)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// Ícones e descrições de cada relatório (os ícones do seletor do web).
enum ReportsCatalogUI {
    static func icon(_ type: ReportType) -> OIcon {
        switch type {
        case .activities: .tasks
        case .matters: .folder
        case .contacts: .user
        case .consultations: .userSound
        case .parties: .users
        case .values: .dollarSign
        case .cashFlow: .chartLine
        case .charges: .handHoldingUsd
        case .statement: .receipt
        }
    }

    static func summary(_ type: ReportType) -> String {
        switch type {
        case .activities: "Tarefas, prazos, eventos e audiências."
        case .matters: "Lista, fichas, resumo ou relatório completo."
        case .contacts: "Clientes e contatos do escritório."
        case .consultations: "Atendimentos por situação e período."
        case .parties: "Partes de um processo."
        case .values: "Valores e pedidos de um processo."
        case .cashFlow: "Entradas e saídas mês a mês."
        case .charges: "Cobranças por situação e vencimento."
        case .statement: "Movimentações da conta Efí."
        }
    }
}
