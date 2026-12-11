package net.orvya.feature.captain

import androidx.compose.runtime.Composable
import net.orvya.core.nav.AppRoute

// Pontos de entrada do módulo usados pelo :app (RouteDestination e o Menu).

/**
 * Captain: a lista de conversas ou, com `chatId` ou pedido de conversa nova (os botões "Perguntar ao Captain" e "Explicar
 * ao cliente" dos detalhes), a conversa.
 */
@Composable
fun CaptainView(route: AppRoute.Captain = AppRoute.Captain()) {
    if (route.chatId != null || route.newChat || route.skill != null || route.mention != null || route.draft != null) {
        CaptainConversationScreen(route)
    } else {
        CaptainHomeScreen()
    }
}
