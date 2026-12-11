package net.orvya.feature.activities

import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue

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

/**
 * Formulário de atividade já preenchido, aberto como rota (`AppRoute.ActivityDraft`): as propostas do Captain viram o
 * formulário de sempre, para a pessoa conferir e salvar. Nada é criado sem o toque em salvar.
 */
@Composable
fun ActivityDraftView(route: net.orvya.core.nav.AppRoute.ActivityDraft) {
    val session = net.orvya.core.session.LocalSession.current
    val dismiss = net.orvya.core.nav.rememberDismiss()
    var locked by androidx.compose.runtime.remember { androidx.compose.runtime.mutableStateOf(false) }
    net.orvya.core.nav.PreventSheetDismiss(locked)
    val type = net.orvya.kit.ActivityType.from(route.type) ?: net.orvya.kit.ActivityType.TASK
    val zone = session.activityZone
    val date = net.orvya.kit.parseLocalDate(route.date)
    val hm = (route.time ?: "").split(":").mapNotNull { it.toIntOrNull() }
    val start = if (date != null && hm.size >= 2) ActivityClock.instant(date, hm[0], hm[1], zone) else null
    val request = androidx.compose.runtime.remember(route) {
        ActivityFormRequest(
            type,
            context = ActivityFormContext(
                date = date,
                start = start,
                matter = route.matterId?.let { net.orvya.kit.SuggestOption(it, route.matterTitle ?: "Processo", kind = "MATTER") },
                titleItem = route.titleItemId?.let { it to route.title },
                description = route.description,
            ),
        )
    }
    ActivityFormView(request, onLock = { locked = it }, onClose = dismiss)
}
