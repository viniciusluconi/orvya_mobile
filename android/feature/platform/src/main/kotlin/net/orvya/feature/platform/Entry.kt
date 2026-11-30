package net.orvya.feature.platform

import androidx.compose.runtime.Composable

// Pontos de entrada do módulo usados pelo :app (RouteDestination e raiz da sessão).

/** Assinaturas eletrônicas ODSign do escritório (aberta em folha pelo Menu). */
@Composable
fun OdsignHomeView() {
    OdsignHome()
}

/** Raiz da sessão do Portal do Cliente (`session.me.isPortal`), com a própria barra de abas. */
@Composable
fun PortalRootView() {
    PortalRoot()
}
