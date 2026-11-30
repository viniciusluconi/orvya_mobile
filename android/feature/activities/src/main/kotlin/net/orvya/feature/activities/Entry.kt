package net.orvya.feature.activities

import androidx.compose.runtime.Composable
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.ui.EmptyStateView

// Pontos de entrada do módulo usados pelo :app (RouteDestination e barra de abas). Provisório: substituído pelas telas portadas do iOS.

@Composable
fun AgendaView() {
    OrvyaScreen(title = "Agenda") { EmptyStateView("Agenda") }
}

@Composable
fun ActivityDetailView(id: String) {
    OrvyaScreen(title = "Atividade") { EmptyStateView("Atividade") }
}

@Composable
fun AlertsView() {
    OrvyaScreen(title = "Notificações") { EmptyStateView("Notificações") }
}

/** Contador de notificações não lidas da aba Notificações. */
object AlertsBadge {
    val unread: Int get() = 0
    suspend fun start(client: net.orvya.kit.ApiClient) {}
}
