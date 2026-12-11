package net.orvya.android.shell

import androidx.compose.runtime.Composable
import net.orvya.core.nav.AppRoute
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.ui.EmptyStateView
import net.orvya.feature.account.AccountDeletionView
import net.orvya.feature.account.AdminHomeView
import net.orvya.feature.account.GlobalSearchView
import net.orvya.feature.account.InvoiceDetailView
import net.orvya.feature.account.PlanUsageView
import net.orvya.feature.account.ProfileView
import net.orvya.feature.account.SupportView
import net.orvya.feature.account.SwitchTenantView
import net.orvya.feature.activities.ActivityDetailView
import net.orvya.feature.activities.ActivityDraftView
import net.orvya.feature.captain.CaptainView
import net.orvya.feature.activities.AgendaView
import net.orvya.feature.activities.AlertsView
import net.orvya.feature.calculations.CalculationDetailView
import net.orvya.feature.calculations.CalculationsHomeView
import net.orvya.feature.calculations.DashboardsView
import net.orvya.feature.calculations.ReportsView
import net.orvya.feature.contacts.ConsultationDetailView
import net.orvya.feature.contacts.ConsultationsListView
import net.orvya.feature.contacts.ContactDetailView
import net.orvya.feature.contacts.ContactsListView
import net.orvya.feature.contacts.DocumentDetailView
import net.orvya.feature.contacts.DocumentsListView
import net.orvya.feature.financial.ChargeDetailView
import net.orvya.feature.financial.ChargesListView
import net.orvya.feature.financial.FinancialHomeView
import net.orvya.feature.financial.HonorariesView
import net.orvya.feature.matters.MatterDetailView
import net.orvya.feature.matters.MattersListView
import net.orvya.feature.platform.OdsignHomeView
import net.orvya.feature.publications.LawsuitSearchView
import net.orvya.feature.publications.PublicationDetailView
import net.orvya.feature.publications.PublicationsListView

/** Tela de cada rota (links da web, notificações e módulos do Menu), o `RouteDestination` do iOS. */
@Composable
fun RouteDestination(route: AppRoute) {
    when (route) {
        is AppRoute.Matter -> MatterDetailView(route.id, route.tab, route.movementId)
        is AppRoute.Activity -> ActivityDetailView(route.id)
        is AppRoute.Contact -> ContactDetailView(route.id)
        is AppRoute.Publication -> PublicationDetailView(route.id)
        is AppRoute.Document -> DocumentDetailView(route.id)
        is AppRoute.Consultation -> ConsultationDetailView(route.id)
        is AppRoute.Charge -> ChargeDetailView(route.id)
        is AppRoute.Calculation -> CalculationDetailView(route.id)
        is AppRoute.Captain -> CaptainView(route)
        is AppRoute.ActivityDraft -> ActivityDraftView(route)
        is AppRoute.Invoice -> InvoiceDetailView(route.id)
        is AppRoute.Module -> ModuleView(route.name)
    }
}

@Composable
fun ModuleView(name: String) {
    when (name) {
        "profile" -> ProfileView()
        "switchTenant" -> SwitchTenantView()
        "accountDeletion" -> AccountDeletionView()
        "activities", "agenda", "calendar", "workspace" -> AgendaView()
        "matters" -> MattersListView()
        "alerts" -> AlertsView()
        "contacts" -> ContactsListView()
        "consultations" -> ConsultationsListView()
        "documents" -> DocumentsListView()
        "publications" -> PublicationsListView()
        "lawsuitSearch", "lawsuit-search" -> LawsuitSearchView()
        "odsign" -> OdsignHomeView()
        "search" -> GlobalSearchView()
        "financial" -> FinancialHomeView()
        "honoraries" -> HonorariesView()
        "charges" -> ChargesListView()
        "calculations" -> CalculationsHomeView()
        "captain", "aiAnalysis", "ai-analysis" -> CaptainView()
        "reports" -> ReportsView()
        "dashboards" -> DashboardsView()
        "admin" -> AdminHomeView()
        "plan" -> PlanUsageView()
        "support" -> SupportView()
        else -> OrvyaScreen(title = "Orvya") { EmptyStateView("Página não encontrada", icon = "questionmark.folder") }
    }
}
