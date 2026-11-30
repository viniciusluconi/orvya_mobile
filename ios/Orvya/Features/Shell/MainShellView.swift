import OrvyaKit
import SwiftUI

/// Navegação principal do escritório no iPhone, no padrão do Astrea: barra de abas embaixo (Agenda, a de abertura,
/// Processos e Notificações; no iOS 26, a cápsula de vidro flutuante do sistema), cada aba com a própria pilha, o Menu
/// lateral aberto pelo botão do topo à esquerda (como no app do Claude: as abas deslizam para a direita e o Menu aparece
/// por baixo; toque fora ou arraste para a esquerda fecha) e a folha da rota aberta por cima (módulos do Menu,
/// registros, links e notificações).
struct MainShellView: View {
    @Environment(SessionStore.self) private var session
    @Environment(AppRouter.self) private var router
    /// Arrasto para a esquerda com o Menu aberto: as abas acompanham o dedo e voltam com animação se não fechar.
    @GestureState(resetTransaction: Transaction(animation: .snappy(duration: 0.25))) private var dragX: CGFloat = 0
    @State private var shellWidth: CGFloat = 390

    var body: some View {
        @Bindable var router = router
        let width = min(shellWidth * 0.84, 360)
        let open = router.menuOpen
        ZStack(alignment: .leading) {
            OfficeMenuView()
                .frame(width: width)
                .frame(maxHeight: .infinity)
                .offset(x: open ? dragX * 0.3 : -width * 0.3)
                .opacity(open ? 1 : 0)
                .allowsHitTesting(open)
                .accessibilityHidden(!open)
                .accessibilityAddTraits(open ? .isModal : [])
                .accessibilityAction(.escape) { router.closeMenu() }
                .simultaneousGesture(closeDrag(width: width))
            tabs
                // Com o Menu aberto, o VoiceOver fica só nele (modal) e fecha pelo gesto de escape.
                .accessibilityHidden(open)
                .overlay {
                    if open {
                        // A tela das abas escurecida: toque ou arraste para a esquerda fecha o Menu.
                        Color.black.opacity(0.25)
                            .ignoresSafeArea()
                            .contentShape(Rectangle())
                            .onTapGesture { router.closeMenu() }
                            .gesture(closeDrag(width: width))
                            .accessibilityLabel("Fechar o menu")
                            .accessibilityAddTraits(.isButton)
                            .accessibilityIdentifier("menu.fechar")
                            .accessibilityAction { router.closeMenu() }
                            .transition(.opacity)
                    }
                }
                .offset(x: open ? max(0, width + dragX) : 0)
        }
        .animation(.snappy(duration: 0.3), value: open)
        .onGeometryChange(for: CGFloat.self) { proxy in proxy.size.width } action: { shellWidth = $0 }
        .background(Color.orvyaCanvas.ignoresSafeArea())
        .sheet(item: $router.sheet) { sheet in
            RouteSheetView(sheet: sheet)
        }
        .task { await AlertsBadge.shared.start(client: session.client) }
    }

    private var tabs: some View {
        TabView(selection: Binding(get: { router.tab }, set: { router.select($0) })) {
            Tab(value: AppTab.agenda) {
                stack(.agenda) { AgendaView() }
            } label: { TabLabel(tab: .agenda) }
            Tab(value: AppTab.matters) {
                stack(.matters) { MattersListView() }
            } label: { TabLabel(tab: .matters) }
            Tab(value: AppTab.alerts) {
                stack(.alerts) { AlertsView() }
            } label: { TabLabel(tab: .alerts) }
            .badge(AlertsBadge.shared.unread)
        }
    }

    /// Fecha o Menu ao arrastar para a esquerda mais de um terço da largura dele (ou num gesto rápido).
    private func closeDrag(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .updating($dragX) { value, state, _ in
                // Só o arrasto na horizontal: rolar a lista do Menu não mexe na gaveta.
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                state = min(0, value.translation.width)
            }
            .onEnded { value in
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                if min(value.translation.width, value.predictedEndTranslation.width) < -width / 3 {
                    router.closeMenu()
                }
            }
    }

    /// Pilha da aba: título centralizado e compacto (como os do Astrea), o botão do Menu lateral no topo à esquerda da
    /// raiz e os registros abertos em folha.
    private func stack<Content: View>(_ tab: AppTab, @ViewBuilder content: () -> Content) -> some View {
        NavigationStack(path: router.path(for: tab)) {
            content()
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { Group {
                        Button { router.openMenu() } label: {
                            Label("Menu", systemImage: "line.3.horizontal")
                        }
                        .accessibilityIdentifier("menu.open")
                    }.orvyaHeaderTint() }
                }
                .navigationDestination(for: AppRoute.self) { RouteDestination(route: $0) }
        }
    }
}

/// Rótulo das abas com o ícone em contorno (a barra do iOS aplica `.fill` aos SF Symbols por padrão).
struct TabLabel: View {
    let title: String
    let systemImage: String

    init(tab: AppTab) {
        title = tab.title
        systemImage = tab.systemImage
    }

    init(title: String, systemImage: String) {
        self.title = title
        self.systemImage = systemImage
    }

    var body: some View {
        Label(title, systemImage: systemImage)
            .environment(\.symbolVariants, .none)
    }
}

/// Folha de uma rota, como as telas internas do Astrea: sobe sobre as abas com os cantos arredondados, tem a própria
/// pilha e fecha pelo botão de voltar em círculo à esquerda (no iOS 26, o vidro do sistema) ou arrastando para baixo.
struct RouteSheetView: View {
    let sheet: RouteSheet

    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var router = router
        NavigationStack(path: $router.sheetPath) {
            RouteDestination(route: sheet.route)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { Group {
                        Button { dismiss() } label: {
                            Image(systemName: "chevron.left")
                                .fontWeight(.semibold)
                        }
                        .accessibilityLabel("Voltar")
                        .accessibilityIdentifier("sheet.close")
                    }.orvyaHeaderTint() }
                }
                .navigationDestination(for: AppRoute.self) { RouteDestination(route: $0) }
        }
        .environment(\.routePresentation, .push)
    }
}

/// Faixas de contexto: somente leitura, impersonação e teste grátis (no topo da Agenda, a tela de abertura).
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
