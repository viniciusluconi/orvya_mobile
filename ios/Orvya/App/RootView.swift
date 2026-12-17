import OrvyaKit
import SwiftUI

/// Raiz do app: abertura, entrada, escritório (menu lateral), portal do cliente e bloqueio por Face ID.
struct RootView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.scenePhase) private var scenePhase
    @State private var lock = AppLock.shared

    var body: some View {
        ZStack {
            switch session.state {
            case .launching:
                SplashView()
            case .signedOut:
                LoginScreen()
            case let .failed(message):
                VStack(spacing: OSpace.lg) {
                    OEmptyState(icon: .exclamationTriangle, title: "Não foi possível abrir o Orvya", message: message)
                    OButton("Tentar novamente", size: .large) { Task { await session.refresh() } }
                    OButton("Sair", variant: .ghost) { Task { await session.logout() } }
                    Spacer()
                }
                .oScreenBackground()
            case let .signedIn(me):
                if me.isPortal {
                    PortalRootScreen()
                        .id(session.contextVersion)
                } else if me.tenant == nil {
                    NoTenantView()
                } else {
                    AppShell()
                        .id(session.contextVersion)
                }
            }
            ToastOverlay()
            if case .signedIn = session.state { AppLockOverlay(lock: lock) }
        }
        .onAppear { lock.lockOnLaunch() }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background: lock.didEnterBackground()
            case .active: lock.willEnterForeground()
            default: break
            }
        }
    }
}

struct SplashView: View {
    var body: some View {
        VStack(spacing: OSpace.xxl) {
            OrvyaSymbol(size: 64)
            ProgressView().tint(Color.oPrimary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .oScreenBackground(.oBackground)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Carregando o Orvya")
    }
}

/// Conta sem escritório ativo (vínculos removidos ou conta só da plataforma): sair ou excluir a conta.
struct NoTenantView: View {
    @Environment(SessionStore.self) private var session
    @State private var showDeletion = false

    var body: some View {
        NavigationStack {
            VStack(spacing: OSpace.lg) {
                OEmptyState(icon: .building, title: "Nenhum escritório ativo",
                            message: "Sua conta não tem vínculo ativo com um escritório. Peça um novo convite ao administrador do escritório.")
                OButton("Sair", variant: .secondary) { Task { await session.logout() } }
                    .accessibilityIdentifier("noTenant.logout")
                OButton("Excluir minha conta", variant: .dangerGhost) { showDeletion = true }
                Spacer()
            }
            .padding(OSpace.page)
            .oScreenBackground()
            .navigationTitle("Orvya")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showDeletion) { NavigationStack { AccountDeletionScreen() } }
        }
    }
}
