import OrvyaKit
import SwiftUI

/// Navegação principal do escritório no iPhone: abas nativas, cada uma com a própria pilha.
struct MainTabView: View {
    @Environment(SessionStore.self) private var session
    @Environment(AppRouter.self) private var router

    var body: some View {
        @Bindable var router = router
        TabView(selection: $router.tab) {
            Tab(value: AppTab.home) {
                stack(.home) { WorkspaceView() }
            } label: { TabLabel(title: "Início", systemImage: "house") }
            Tab(value: AppTab.matters) {
                stack(.matters) { MattersListView() }
            } label: { TabLabel(title: "Processos", systemImage: "briefcase") }
            Tab(value: AppTab.agenda) {
                stack(.agenda) { AgendaView() }
            } label: { TabLabel(title: "Agenda", systemImage: "calendar") }
            if showsPublications {
                Tab(value: AppTab.publications) {
                    stack(.publications) { PublicationsListView() }
                } label: { TabLabel(title: "Publicações", systemImage: "newspaper") }
            }
            Tab(value: AppTab.more) {
                stack(.more) { MoreView() }
            } label: { TabLabel(title: "Mais", systemImage: "square.grid.2x2") }
        }
        .task { await AlertsBadge.shared.start(client: session.client) }
    }

    /// Mesma regra do menu do web: plano com publicações e perfil com acesso (o colaborador não vê).
    private var showsPublications: Bool {
        session.me?.feature("publications") == true && session.member?.can(.publicationsAccess) == true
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

/// Rótulo das abas com o ícone regular (contorno): o TabView do iOS aplica `.fill` aos SF Symbols por padrão.
struct TabLabel: View {
    let title: String
    let systemImage: String

    var body: some View {
        Label(title, systemImage: systemImage)
            .environment(\.symbolVariants, .none)
    }
}
