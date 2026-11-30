package net.orvya.feature.matters

import androidx.compose.runtime.Composable
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.ui.EmptyStateView

// Pontos de entrada do módulo usados pelo :app (RouteDestination e barra de abas). Provisório: substituído pelas telas portadas do iOS.

@Composable
fun MattersListView() {
    OrvyaScreen(title = "Processos") { EmptyStateView("Processos") }
}

@Composable
fun MatterDetailView(id: String, initialTab: String? = null, movementId: String? = null) {
    OrvyaScreen(title = "Processo") { EmptyStateView("Processo") }
}
