package net.orvya.feature.contacts

import androidx.compose.runtime.Composable
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.ui.EmptyStateView

// Pontos de entrada do módulo usados pelo :app (RouteDestination e barra de abas). Provisório: substituído pelas telas portadas do iOS.

@Composable
fun ContactsListView() {
    OrvyaScreen(title = "Contatos") { EmptyStateView("Contatos") }
}

@Composable
fun ContactDetailView(id: String) {
    OrvyaScreen(title = "Contato") { EmptyStateView("Contato") }
}

@Composable
fun ConsultationsListView() {
    OrvyaScreen(title = "Atendimentos") { EmptyStateView("Atendimentos") }
}

@Composable
fun ConsultationDetailView(id: String) {
    OrvyaScreen(title = "Atendimento") { EmptyStateView("Atendimento") }
}

@Composable
fun DocumentsListView() {
    OrvyaScreen(title = "Documentos") { EmptyStateView("Documentos") }
}

@Composable
fun DocumentDetailView(id: String) {
    OrvyaScreen(title = "Documento") { EmptyStateView("Documento") }
}
