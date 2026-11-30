package net.orvya.feature.platform

import androidx.compose.runtime.Composable
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.ui.EmptyStateView

// Pontos de entrada do módulo usados pelo :app (RouteDestination e barra de abas). Provisório: substituído pelas telas portadas do iOS.

@Composable
fun OdsignHomeView() {
    OrvyaScreen(title = "Assinaturas eletrônicas") { EmptyStateView("Assinaturas eletrônicas") }
}

@Composable
fun PortalRootView() {
    OrvyaScreen(title = "Portal do cliente") { EmptyStateView("Portal do cliente") }
}
