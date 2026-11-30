package net.orvya.feature.publications

import androidx.compose.runtime.Composable

// Pontos de entrada do módulo usados pelo :app (RouteDestination e barra de abas).

/** Raiz da aba Publicações. */
@Composable
fun PublicationsListView() {
    PublicationsListScreen()
}

/** Página da publicação aberta pela rota (`AppRoute.Publication`), sem a lista de origem. */
@Composable
fun PublicationDetailView(id: String) {
    PublicationDetailScreen(id, null)
}

/** Monitor de buscas (módulo do Menu). */
@Composable
fun LawsuitSearchView() {
    LawsuitSearchScreen()
}
