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
                ContentUnavailableView {
                    Label("Não foi possível abrir o Orvya", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(message)
                } actions: {
                    Button("Tentar novamente") { Task { await session.refresh() } }
                        .buttonStyle(.borderedProminent)
                    Button("Sair") { Task { await session.logout() } }
                }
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
            ContentUnavailableView {
                Label("Nenhum escritório ativo", systemImage: "building.2")
            } description: {
                Text("Sua conta não tem vínculo ativo com um escritório. Peça um novo convite ao administrador do escritório.")
            } actions: {
                Button("Sair") { Task { await session.logout() } }.buttonStyle(.bordered)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.orvyaCanvas)
            .navigationTitle("Orvya")
        }
    }
}

/// Conta só da plataforma (sem escritório): o Super Admin não faz parte do app do iPhone.
struct PlatformOnlyView: View {
    @Environment(SessionStore.self) private var session

    var body: some View {
        NavigationStack {
            ContentUnavailableView {
                Label("Administração da plataforma", systemImage: "desktopcomputer")
            } description: {
                Text("O Super Admin é usado pelo navegador, em app.orvya.net. No iPhone, entre com uma conta vinculada a um escritório.")
            } actions: {
                Button("Sair") { Task { await session.logout() } }.buttonStyle(.bordered)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.orvyaCanvas)
            .navigationTitle("Orvya")
        }
    }
}
