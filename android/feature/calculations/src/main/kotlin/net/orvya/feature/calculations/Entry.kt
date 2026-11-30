package net.orvya.feature.calculations

import androidx.compose.runtime.Composable
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.ui.EmptyStateView

// Pontos de entrada do módulo usados pelo :app (RouteDestination e barra de abas). Provisório: substituído pelas telas portadas do iOS.

@Composable
fun CalculationsHomeView() {
    OrvyaScreen(title = "Cálculos") { EmptyStateView("Cálculos") }
}

@Composable
fun CalculationDetailView(id: String) {
    OrvyaScreen(title = "Cálculo") { EmptyStateView("Cálculo") }
}

@Composable
fun AIAnalysisListView() {
    OrvyaScreen(title = "Análise com IA") { EmptyStateView("Análise com IA") }
}

@Composable
fun AIAnalysisDetailView(id: String) {
    OrvyaScreen(title = "Análise") { EmptyStateView("Análise") }
}

@Composable
fun ReportsView() {
    OrvyaScreen(title = "Relatórios") { EmptyStateView("Relatórios") }
}

@Composable
fun DashboardsView() {
    OrvyaScreen(title = "Painéis") { EmptyStateView("Painéis") }
}
