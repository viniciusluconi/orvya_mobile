package net.orvya.feature.account

import androidx.compose.runtime.Composable
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.ui.EmptyStateView

// Pontos de entrada do módulo usados pelo :app (RouteDestination e barra de abas). Provisório: substituído pelas telas portadas do iOS.

@Composable
fun ProfileView() {
    OrvyaScreen(title = "Conta") { EmptyStateView("Conta") }
}

@Composable
fun SwitchTenantView() {
    OrvyaScreen(title = "Trocar de escritório") { EmptyStateView("Trocar de escritório") }
}

@Composable
fun GlobalSearchView() {
    OrvyaScreen(title = "Pesquisar") { EmptyStateView("Pesquisar") }
}

@Composable
fun AdminHomeView() {
    OrvyaScreen(title = "Configurações") { EmptyStateView("Configurações") }
}

@Composable
fun PlanUsageView() {
    OrvyaScreen(title = "Plano de uso") { EmptyStateView("Plano de uso") }
}

@Composable
fun SupportView() {
    OrvyaScreen(title = "Ajuda e suporte") { EmptyStateView("Ajuda e suporte") }
}

@Composable
fun InvoiceDetailView(id: String) {
    OrvyaScreen(title = "Fatura") { EmptyStateView("Fatura") }
}

@Composable
fun AccountDeletionView() {
    OrvyaScreen(title = "Excluir conta") { EmptyStateView("Excluir conta") }
}

/** Foto da pessoa (ou as iniciais) no topo do Menu e da Conta. */
@Composable
fun AccountAvatar(name: String, hasPhoto: Boolean, size: androidx.compose.ui.unit.Dp) {
    net.orvya.core.ui.AvatarView(name, size)
}
