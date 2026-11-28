import OrvyaKit
import SwiftUI

/// Tela de cada rota (links da web, notificações e menu Mais).
struct RouteDestination: View {
    let route: AppRoute

    var body: some View {
        switch route {
        case let .matter(id, tab, movementId): MatterDetailView(id: id, initialTab: tab, movementId: movementId)
        case let .activity(id): ActivityDetailView(id: id)
        case let .contact(id): ContactDetailView(id: id)
        case let .publication(id): PublicationDetailView(id: id)
        case let .document(id): DocumentDetailView(id: id)
        case let .consultation(id): ConsultationDetailView(id: id)
        case let .charge(id): ChargeDetailView(id: id)
        case let .calculation(id): CalculationDetailView(id: id)
        case let .aiAnalysis(id): AIAnalysisDetailView(id: id)
        case let .invoice(id): InvoiceDetailView(id: id)
        case let .module(name): ModuleView(name: name)
        }
    }
}

struct ModuleView: View {
    let name: String

    var body: some View {
        switch name {
        case "profile": ProfileView()
        case "switchTenant": SwitchTenantView()
        case "workspace", "activities": WorkspaceListsView()
        case "matters": MattersListView()
        case "agenda", "calendar": AgendaView()
        case "alerts": AlertsView()
        case "contacts": ContactsListView()
        case "consultations": ConsultationsListView()
        case "documents": DocumentsListView()
        case "publications": PublicationsListView()
        case "lawsuitSearch", "lawsuit-search": LawsuitSearchView()
        case "odsign": OdsignHomeView()
        case "search": GlobalSearchView()
        case "financial": FinancialHomeView()
        case "honoraries": HonorariesView()
        case "charges": ChargesListView()
        case "calculations": CalculationsHomeView()
        case "aiAnalysis": AIAnalysisListView()
        case "reports": ReportsView()
        case "dashboards": DashboardsView()
        case "workflows": WorkflowsListView()
        case "admin": AdminHomeView()
        case "integrations": IntegrationsView()
        case "plan": PlanUsageView()
        case "superadmin": SuperAdminHomeView()
        case "support": SupportView()
        default: ContentUnavailableView("Página não encontrada", systemImage: "questionmark.folder")
        }
    }
}
