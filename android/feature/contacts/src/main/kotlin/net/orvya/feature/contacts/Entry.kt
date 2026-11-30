package net.orvya.feature.contacts

import androidx.compose.runtime.Composable

// Pontos de entrada do módulo usados pelo :app (RouteDestination e Menu): telas portadas de `Features/Contacts` do iOS.

/** Lista de contatos (`/app/contacts`). */
@Composable
fun ContactsListView() = ContactsListScreen()

/** Detalhe do contato (`/app/contacts/:id`). */
@Composable
fun ContactDetailView(id: String) = ContactDetailScreen(id)

/** Lista de atendimentos (`/app/consultations`). */
@Composable
fun ConsultationsListView() = ConsultationsListScreen()

/** Detalhe do atendimento (`/app/consultations/:id`). */
@Composable
fun ConsultationDetailView(id: String) = ConsultationDetailScreen(id)

/** Lista de documentos (`/app/documents`). */
@Composable
fun DocumentsListView() = DocumentsListScreen()

/** Detalhe do documento (`/app/documents/:id`). */
@Composable
fun DocumentDetailView(id: String) = DocumentDetailScreen(id)
