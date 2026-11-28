import OrvyaKit
import SwiftUI

/// Navegação principal do escritório no iPhone: abas nativas, cada uma com a própria pilha.
struct MainTabView: View {
    @Environment(SessionStore.self) private var session
    @Environment(AppRouter.self) private var router

    var body: some View {
        @Bindable var router = router
        TabView(selection: $router.tab) {
            Tab("Início", systemImage: "house", value: AppTab.home) {
                stack(.home) { WorkspaceView() }
            }
            Tab("Processos", systemImage: "briefcase", value: AppTab.matters) {
                stack(.matters) { MattersListView() }
            }
            Tab("Agenda", systemImage: "calendar", value: AppTab.agenda) {
                stack(.agenda) { AgendaView() }
            }
            Tab("Avisos", systemImage: "bell", value: AppTab.alerts) {
                stack(.alerts) { AlertsView() }
            }
            .badge(AlertsBadge.shared.unread)
            Tab("Mais", systemImage: "square.grid.2x2", value: AppTab.more) {
                stack(.more) { MoreView() }
            }
        }
        .task { await AlertsBadge.shared.start(client: session.client) }
    }

    private func stack<Content: View>(_ tab: AppTab, @ViewBuilder content: () -> Content) -> some View {
        NavigationStack(path: router.path(for: tab)) {
            content()
                .navigationDestination(for: AppRoute.self) { RouteDestination(route: $0) }
        }
    }
}

/// Faixas de contexto: somente leitura, impersonação e teste grátis.
struct SessionBanners: View {
    @Environment(SessionStore.self) private var session

    var body: some View {
        if let me = session.me {
            VStack(spacing: 8) {
                if let imp = me.impersonation {
                    BannerView(text: imp.mode == "READ_ONLY" ? "Acesso de suporte em modo somente leitura." : "Acesso de suporte com permissão de alteração.",
                               tone: .info, systemImage: "person.badge.shield.checkmark")
                }
                if me.tenant?.readOnly == true {
                    BannerView(text: "O escritório está em modo somente leitura. Consulte o administrador do escritório.", tone: .warning, systemImage: "lock")
                } else if me.tenant?.status == "TRIAL", let days = me.tenant?.trialDaysLeft {
                    BannerView(text: days == 1 ? "Último dia do teste grátis." : "Teste grátis: faltam \(days) dias.", tone: .info, systemImage: "clock")
                }
            }
        }
    }
}
