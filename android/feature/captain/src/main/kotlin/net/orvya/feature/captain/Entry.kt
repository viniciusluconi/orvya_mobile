package net.orvya.feature.captain

import androidx.compose.runtime.Composable
import net.orvya.core.nav.AppRoute

// Pontos de entrada do módulo usados pelo :app (RouteDestination e o Menu).

/**
 * Captain: a conversa, nova e em branco por padrão (com o item citado, a habilidade e o rascunho quando vem de "Perguntar ao
 * Captain" ou "Explicar ao cliente" dos detalhes), ou a guardada (`chatId`). As conversas guardadas ficam a um toque, em
 * "Conversas", no topo da conversa.
 */
@Composable
fun CaptainView(route: AppRoute.Captain = AppRoute.Captain()) {
    CaptainConversationScreen(route)
}
