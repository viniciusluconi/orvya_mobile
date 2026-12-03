package net.orvya.feature.account

import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.Dp

// Pontos de entrada do módulo usados pelo :app (RouteDestination, barra de abas e Menu).

/** Conta: o cartão da pessoa, as preferências do perfil, as configurações do escritório, sair e excluir a conta. */
@Composable
fun ProfileView() = ProfileScreen()

/** Troca de escritório (`POST /auth/switch-tenant`). */
@Composable
fun SwitchTenantView() = SwitchTenantScreen()

/** Pesquisa global, aberta em tela inteira pelo Menu. */
@Composable
fun GlobalSearchView() = GlobalSearchScreen()

/** Configurações do escritório (só administradores). */
@Composable
fun AdminHomeView() = AdminHomeScreen()

/** Plano de uso (consulta, sem preço nem compra). */
@Composable
fun PlanUsageView() = PlanUsageScreen()

/** Ajuda e suporte (central de ajuda, vídeos e o chat de suporte). */
@Composable
fun SupportView() = SupportScreen()

/** Fatura do plano em consulta. */
@Composable
fun InvoiceDetailView(id: String) = InvoiceDetailScreen(id)

/** Excluir minha conta. */
@Composable
fun AccountDeletionView() = AccountDeletionScreen()

/** Foto da pessoa (ou as iniciais) no topo do Menu e da Conta. */
@Composable
fun AccountAvatar(name: String, hasPhoto: Boolean, size: Dp) = AccountAvatarImage(name, hasPhoto, size)
