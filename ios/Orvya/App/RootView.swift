import OrvyaKit
import SwiftUI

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
                AuthFlowView()
            case let .failed(message):
                StateMessageView(title: "Não foi possível abrir o Orvya", message: message, systemImage: "exclamationmark.triangle") {
                    VStack(spacing: 8) {
                        Button("Tentar novamente") { Task { await session.refresh() } }
                            .buttonStyle(.orvyaPrimary)
                        Button("Sair") { Task { await session.logout() } }
                            .buttonStyle(.orvyaSecondary)
                    }
                    .frame(maxWidth: 280)
                    .padding(.top, 8)
                }
                .background(Color.orvyaCanvas)
            case let .signedIn(me):
                if me.isPortal {
                    PortalRootView()
                        .id(session.contextVersion)
                } else if me.tenant == nil, me.user.isPlatformStaff {
                    PlatformOnlyView()
                } else if me.tenant == nil {
                    NoTenantView()
                } else {
                    MainShellView()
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
        VStack(spacing: 24) {
            Image("Symbol").resizable().scaledToFit().frame(width: 64, height: 64).accessibilityHidden(true)
            ProgressView()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.orvyaCanvas)
        .accessibilityLabel("Carregando o Orvya")
    }
}

/// Conta sem escritório ativo (vínculos removidos): só sair ou trocar de conta.
struct NoTenantView: View {
    @Environment(SessionStore.self) private var session

    var body: some View {
        NavigationStack {
            StateMessageView(title: "Nenhum escritório ativo",
                             message: "Sua conta não tem vínculo ativo com um escritório. Peça um novo convite ao administrador do escritório.",
                             systemImage: "building.2") {
                Button("Sair") { Task { await session.logout() } }
                    .buttonStyle(.orvyaSecondary)
                    .frame(maxWidth: 260)
                    .padding(.top, 6)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.orvyaCanvas)
            .navigationTitle("Orvya")
            // Título compacto e central, como nas demais telas (sem o título grande do sistema).
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

/// Conta só da plataforma (sem escritório): o Super Admin não faz parte do app do iPhone.
struct PlatformOnlyView: View {
    @Environment(SessionStore.self) private var session
    @Environment(AppRouter.self) private var router
    @State private var confirmLogout = false

    /// Quem só tem acesso à plataforma (sem escritório) abre direto no Super Admin do iPhone: consulta do painel e o
    /// Atendimento completo. Links e pushes do Atendimento abrem em tela inteira, como no app do escritório.
    var body: some View {
        @Bindable var router = router
        NavigationStack {
            SuperAdminHomeView()
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) { Group {
                        Button { confirmLogout = true } label: { Label("Sair", systemImage: "rectangle.portrait.and.arrow.right") }
                            .accessibilityIdentifier("platform.logout")
                    }.orvyaHeaderTint() }
                }
        }
        .sheet(item: $router.sheet, onDismiss: { router.sheetDismissed() }) { sheet in
            RouteSheetView(sheet: sheet)
        }
        .fullScreenCover(item: $router.fullScreen) { sheet in
            RouteSheetView(sheet: sheet)
        }
        .confirmationDialog("Sair da conta?", isPresented: $confirmLogout, titleVisibility: .visible) {
            Button("Sair", role: .destructive) { Task { await session.logout() } }
            Button("Cancelar", role: .cancel) {}
        }
    }
}
