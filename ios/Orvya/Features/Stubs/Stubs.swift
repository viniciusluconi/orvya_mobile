// TEMPORÁRIO: telas provisórias só para validar a base no CI.
import OrvyaKit
import SwiftUI

struct WorkspaceScreen: View {
    var body: some View { OEmptyState(icon: .wrench, title: "WorkspaceScreen") }
}

struct AlertsScreen: View {
    var body: some View { OEmptyState(icon: .wrench, title: "AlertsScreen") }
}

struct GlobalSearchScreen: View {
    var body: some View { OEmptyState(icon: .wrench, title: "GlobalSearchScreen") }
}

struct AgendaScreen: View {
    var body: some View { OEmptyState(icon: .wrench, title: "AgendaScreen") }
}

struct ActivitiesScreen: View {
    var body: some View { OEmptyState(icon: .wrench, title: "ActivitiesScreen") }
}

struct ActivityDetailScreen: View {
    let id: String
    var body: some View { OEmptyState(icon: .wrench, title: "ActivityDetailScreen") }
}

struct ActivityFormScreen: View {
    let activityId: String?
    let type: ActivityType
    let context: ActivityFormContext?
    var body: some View { OEmptyState(icon: .wrench, title: "ActivityFormScreen") }
}

struct MattersScreen: View {
    var body: some View { OEmptyState(icon: .wrench, title: "MattersScreen") }
}

struct MatterDetailScreen: View {
    let id: String
    let initialTab: String?
    let movementId: String?
    var body: some View { OEmptyState(icon: .wrench, title: "MatterDetailScreen") }
}

struct ContactsScreen: View {
    var body: some View { OEmptyState(icon: .wrench, title: "ContactsScreen") }
}

struct ContactDetailScreen: View {
    let id: String
    var body: some View { OEmptyState(icon: .wrench, title: "ContactDetailScreen") }
}

struct ContactFormScreen: View {
    let contactId: String?
    var body: some View { OEmptyState(icon: .wrench, title: "ContactFormScreen") }
}

struct ConsultationsScreen: View {
    var body: some View { OEmptyState(icon: .wrench, title: "ConsultationsScreen") }
}

struct ConsultationDetailScreen: View {
    let id: String
    var body: some View { OEmptyState(icon: .wrench, title: "ConsultationDetailScreen") }
}

struct ConsultationFormScreen: View {
    let consultationId: String?
    let contactId: String?
    let matterId: String?
    var body: some View { OEmptyState(icon: .wrench, title: "ConsultationFormScreen") }
}

struct DocumentsScreen: View {
    var body: some View { OEmptyState(icon: .wrench, title: "DocumentsScreen") }
}

struct DocumentDetailScreen: View {
    let id: String
    var body: some View { OEmptyState(icon: .wrench, title: "DocumentDetailScreen") }
}

struct SignaturesScreen: View {
    var body: some View { OEmptyState(icon: .wrench, title: "SignaturesScreen") }
}

struct EnvelopeDetailScreen: View {
    let id: String
    var body: some View { OEmptyState(icon: .wrench, title: "EnvelopeDetailScreen") }
}

struct PublicationsScreen: View {
    var body: some View { OEmptyState(icon: .wrench, title: "PublicationsScreen") }
}

struct PublicationDetailScreen: View {
    let id: String
    var body: some View { OEmptyState(icon: .wrench, title: "PublicationDetailScreen") }
}

struct LawsuitSearchScreen: View {
    var body: some View { OEmptyState(icon: .wrench, title: "LawsuitSearchScreen") }
}

struct LawsuitSearchDetailScreen: View {
    let id: String
    var body: some View { OEmptyState(icon: .wrench, title: "LawsuitSearchDetailScreen") }
}

struct LawsuitSearchFormScreen: View {
    var body: some View { OEmptyState(icon: .wrench, title: "LawsuitSearchFormScreen") }
}

struct FinancialScreen: View {
    var body: some View { OEmptyState(icon: .wrench, title: "FinancialScreen") }
}

struct FinancialEntryDetailScreen: View {
    let id: String
    var body: some View { OEmptyState(icon: .wrench, title: "FinancialEntryDetailScreen") }
}

struct ChargesScreen: View {
    var body: some View { OEmptyState(icon: .wrench, title: "ChargesScreen") }
}

struct ChargeDetailScreen: View {
    let id: String
    var body: some View { OEmptyState(icon: .wrench, title: "ChargeDetailScreen") }
}

struct CalculationsScreen: View {
    var body: some View { OEmptyState(icon: .wrench, title: "CalculationsScreen") }
}

struct CalculationDetailScreen: View {
    let id: String
    var body: some View { OEmptyState(icon: .wrench, title: "CalculationDetailScreen") }
}

struct ReportsScreen: View {
    var body: some View { OEmptyState(icon: .wrench, title: "ReportsScreen") }
}

struct AssistantScreen: View {
    var body: some View { OEmptyState(icon: .wrench, title: "AssistantScreen") }
}

struct AssistantChatScreen: View {
    let chatId: String?
    let draft: AssistantDraft?
    var body: some View { OEmptyState(icon: .wrench, title: "AssistantChatScreen") }
}

struct ProfileScreen: View {
    var body: some View { OEmptyState(icon: .wrench, title: "ProfileScreen") }
}

struct AccountDeletionScreen: View {
    var body: some View { OEmptyState(icon: .wrench, title: "AccountDeletionScreen") }
}

struct PlanUsageScreen: View {
    var body: some View { OEmptyState(icon: .wrench, title: "PlanUsageScreen") }
}

struct SupportScreen: View {
    var body: some View { OEmptyState(icon: .wrench, title: "SupportScreen") }
}

struct SettingsScreen: View {
    var body: some View { OEmptyState(icon: .wrench, title: "SettingsScreen") }
}

struct PortalRootScreen: View {
    var body: some View { OEmptyState(icon: .wrench, title: "PortalRootScreen") }
}

struct MatterFormScreen: View {
    var body: some View { OEmptyState(icon: .wrench, title: "MatterFormScreen") }
}

extension MatterFormScreen {
    init(matterId: String?, clientId: String? = nil) { self.init() ; _ = (matterId, clientId) }
}
