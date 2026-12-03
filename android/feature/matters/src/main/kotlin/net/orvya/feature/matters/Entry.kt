package net.orvya.feature.matters

import androidx.compose.runtime.Composable

// Pontos de entrada do módulo usados pelo :app (RouteDestination e barra de abas).

/** Raiz da aba Processos (`/app/matters`). */
@Composable
fun MattersListView() {
    MattersListScreen()
}

/** Detalhe do processo (`/app/matters/:id?tab=&movementId=`). */
@Composable
fun MatterDetailView(id: String, initialTab: String? = null, movementId: String? = null) {
    MatterDetailScreen(id, initialTab, movementId)
}
