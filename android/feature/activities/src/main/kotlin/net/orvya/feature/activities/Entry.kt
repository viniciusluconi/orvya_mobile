package net.orvya.feature.activities

import androidx.compose.runtime.Composable

// Pontos de entrada do módulo usados pelo :app (RouteDestination e barra de abas).

/** Raiz da aba Agenda (`/app/calendar`), a tela de abertura do app: lista por dia (com a faixa da semana) e mês. */
@Composable
fun AgendaView() {
    AgendaScreen()
}

/** Página da atividade (rota `AppRoute.Activity`). */
@Composable
fun ActivityDetailView(id: String) {
    ActivityDetailScreen(id)
}

/** Raiz da aba Notificações (`/app/alerts`). */
@Composable
fun AlertsView() {
    AlertsScreen()
}
