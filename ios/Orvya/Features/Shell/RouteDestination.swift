import OrvyaKit
import SwiftUI

/// Tela de cada rota (links da web, notificações e módulos do Menu).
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
        case let .invoice(id): InvoiceDetailView(id: id)
        case let .supportConversation(id): SupportConversationView(conversationId: id)
        case let .captain(draft): CaptainChatScreen(draft: draft)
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
        case "activities": AgendaView()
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
        case "reports": ReportsView()
        case "dashboards": DashboardsView()
        case "admin": AdminHomeView()
        case "plan": PlanUsageView()
        case "support": SupportView()
        case "superadmin": SuperAdminHomeView()
        case "superadminSupport": SupportInboxView()
        case "captain": CaptainChatScreen(draft: nil)
        default: EmptyStateView(title: "Página não encontrada", systemImage: "questionmark.folder")
        }
    }
}

/// Link para um registro no padrão do Astrea: nas raízes das abas abre a rota em folha sobre as abas; dentro de uma
/// folha, empilha nela (com a seta do sistema). Use no lugar de `NavigationLink(value: AppRoute...)` nas linhas das listas.
struct RouteLink<Label: View>: View {
    let route: AppRoute
    @ViewBuilder var label: () -> Label

    @Environment(\.routePresentation) private var presentation
    @Environment(AppRouter.self) private var router

    init(_ route: AppRoute, @ViewBuilder label: @escaping () -> Label) {
        self.route = route
        self.label = label
    }

    var body: some View {
        switch presentation {
        case .push:
            NavigationLink(value: route, label: label)
        case .pushView:
            NavigationLink {
                RouteDestination(route: route)
                    .environment(\.routePresentation, .pushView)
            } label: {
                label()
            }
        case .sheet:
            Button { router.present(route) } label: {
                label()
            }
            .buttonStyle(RowPressStyle())
        }
    }
}
