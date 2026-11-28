import SwiftUI

// ANDAIME TEMPORÁRIO: cada tipo abaixo é substituído pela implementação do módulo. Este arquivo não pode existir na entrega.

struct MatterDetailView: View { let id: String; let initialTab: String?; let movementId: String?; var body: some View { Text(id) } }
struct ActivityDetailView: View { let id: String; var body: some View { Text(id) } }
struct ContactDetailView: View { let id: String; var body: some View { Text(id) } }
struct PublicationDetailView: View { let id: String; var body: some View { Text(id) } }
struct DocumentDetailView: View { let id: String; var body: some View { Text(id) } }
struct ConsultationDetailView: View { let id: String; var body: some View { Text(id) } }
struct ChargeDetailView: View { let id: String; var body: some View { Text(id) } }
struct CalculationDetailView: View { let id: String; var body: some View { Text(id) } }
struct AIAnalysisDetailView: View { let id: String; var body: some View { Text(id) } }
struct InvoiceDetailView: View { let id: String; var body: some View { Text(id) } }
struct ProfileView: View { var body: some View { Text("ProfileView") } }
struct SwitchTenantView: View { var body: some View { Text("SwitchTenantView") } }
struct WorkspaceListsView: View { var body: some View { Text("WorkspaceListsView") } }
struct MattersListView: View { var body: some View { Text("MattersListView") } }
struct AgendaView: View { var body: some View { Text("AgendaView") } }
struct AlertsView: View { var body: some View { Text("AlertsView") } }
struct ContactsListView: View { var body: some View { Text("ContactsListView") } }
struct ConsultationsListView: View { var body: some View { Text("ConsultationsListView") } }
struct DocumentsListView: View { var body: some View { Text("DocumentsListView") } }
struct PublicationsListView: View { var body: some View { Text("PublicationsListView") } }
struct LawsuitSearchView: View { var body: some View { Text("LawsuitSearchView") } }
struct OdsignHomeView: View { var body: some View { Text("OdsignHomeView") } }
struct GlobalSearchView: View { var body: some View { Text("GlobalSearchView") } }
struct FinancialHomeView: View { var body: some View { Text("FinancialHomeView") } }
struct HonorariesView: View { var body: some View { Text("HonorariesView") } }
struct ChargesListView: View { var body: some View { Text("ChargesListView") } }
struct CalculationsHomeView: View { var body: some View { Text("CalculationsHomeView") } }
struct AIAnalysisListView: View { var body: some View { Text("AIAnalysisListView") } }
struct ReportsView: View { var body: some View { Text("ReportsView") } }
struct DashboardsView: View { var body: some View { Text("DashboardsView") } }
struct WorkflowsListView: View { var body: some View { Text("WorkflowsListView") } }
struct AdminHomeView: View { var body: some View { Text("AdminHomeView") } }
struct IntegrationsView: View { var body: some View { Text("IntegrationsView") } }
struct PlanUsageView: View { var body: some View { Text("PlanUsageView") } }
struct SuperAdminHomeView: View { var body: some View { Text("SuperAdminHomeView") } }
struct SupportView: View { var body: some View { Text("SupportView") } }
struct WorkspaceView: View { var body: some View { Text("WorkspaceView") } }
struct PortalRootView: View { var body: some View { Text("PortalRootView") } }
struct SuperAdminRootView: View { var body: some View { Text("SuperAdminRootView") } }
@MainActor final class AlertsBadge { static let shared = AlertsBadge(); var unread = 0; func start(client: Any) async {} }
