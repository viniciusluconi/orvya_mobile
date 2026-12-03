package net.orvya.feature.publications

import androidx.compose.runtime.Composable

// Pontos de entrada do módulo usados pelo :app (RouteDestination e barra de abas).

/** Contador de recebidas da aba Publicações na barra inferior. */
val publicationsBadgeCount: Int get() = PublicationsBadge.received

/** Inicia a consulta periódica do contador; roda até a tarefa ser cancelada. */
suspend fun startPublicationsBadge(client: net.orvya.kit.ApiClient) = PublicationsBadge.start(client)

/** Atualização imediata do contador (ao voltar ao app). */
suspend fun refreshPublicationsBadge() = PublicationsBadge.refresh()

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
