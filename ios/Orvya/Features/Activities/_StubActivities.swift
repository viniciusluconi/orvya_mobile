import SwiftUI
import OrvyaKit

// ANDAIME TEMPORÁRIO do módulo Activities: substituir pelas telas reais e apagar este arquivo.

struct ActivityDetailView: View { let id: String; var body: some View { Text(id) } }
struct AgendaView: View { var body: some View { Text("AgendaView") } }
struct WorkspaceView: View { var body: some View { Text("WorkspaceView") } }
struct WorkspaceListsView: View { var body: some View { Text("WorkspaceListsView") } }
struct AlertsView: View { var body: some View { Text("AlertsView") } }
@MainActor final class AlertsBadge { static let shared = AlertsBadge(); var unread = 0; func start(client: APIClient) async {} }
