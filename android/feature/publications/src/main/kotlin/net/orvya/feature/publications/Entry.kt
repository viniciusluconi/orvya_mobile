package net.orvya.feature.publications

import androidx.compose.runtime.Composable
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.ui.EmptyStateView

// Pontos de entrada do módulo usados pelo :app (RouteDestination e barra de abas). Provisório: substituído pelas telas portadas do iOS.

@Composable
fun PublicationsListView() {
    OrvyaScreen(title = "Publicações") { EmptyStateView("Publicações") }
}

@Composable
fun PublicationDetailView(id: String) {
    OrvyaScreen(title = "Publicação") { EmptyStateView("Publicação") }
}

@Composable
fun LawsuitSearchView() {
    OrvyaScreen(title = "Monitor de buscas") { EmptyStateView("Monitor de buscas") }
}
