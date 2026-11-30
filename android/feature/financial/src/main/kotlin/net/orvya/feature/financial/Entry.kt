package net.orvya.feature.financial

import androidx.compose.runtime.Composable
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.ui.EmptyStateView

// Pontos de entrada do módulo usados pelo :app (RouteDestination e barra de abas). Provisório: substituído pelas telas portadas do iOS.

@Composable
fun FinancialHomeView() {
    OrvyaScreen(title = "Financeiro") { EmptyStateView("Financeiro") }
}

@Composable
fun HonorariesView() {
    OrvyaScreen(title = "Honorários e despesas") { EmptyStateView("Honorários e despesas") }
}

@Composable
fun ChargesListView() {
    OrvyaScreen(title = "Cobranças") { EmptyStateView("Cobranças") }
}

@Composable
fun ChargeDetailView(id: String) {
    OrvyaScreen(title = "Cobrança") { EmptyStateView("Cobrança") }
}
