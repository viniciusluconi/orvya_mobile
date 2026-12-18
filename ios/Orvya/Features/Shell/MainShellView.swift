import OrvyaKit
import SwiftUI
import UIKit

/// Navegação principal do escritório no iPhone: barra de abas embaixo (Agenda, a de abertura, Processos, Publicações (com
/// o recurso no plano e a permissão) e o Assistente; no iOS 26, a cápsula de vidro flutuante do sistema), cada aba com a
/// própria pilha, e a folha da rota aberta por cima (módulos do menu, registros, links e notificações). O Menu saiu da
/// cápsula em 18/12/2026 (pedido do dono do produto) e virou o menu lateral, no jeito do app do ChatGPT: abre pelo botão
/// de dois traços no topo à esquerda das abas (no lugar do logotipo do Orvya) ou arrastando da borda esquerda.
struct MainShellView: View {
    @Environment(SessionStore.self) private var session
    @Environment(AppRouter.self) private var router
    @Environment(\.scenePhase) private var scenePhase
    @State private var welcomeOab = false

    var body: some View {
        @Bindable var router = router
        ShellDrawer(isOpen: $router.isMenuOpen, canOpen: router.canOpenMenu) {
            tabs
        } menu: {
            SideMenuView()
        }
        .sheet(item: $router.sheet, onDismiss: { router.sheetDismissed() }) { sheet in
            RouteSheetView(sheet: sheet)
        }
        // A Pesquisa global e o Atendimento abrem em tela inteira, com a mesma pilha e o mesmo botão de voltar das folhas.
        .fullScreenCover(item: $router.fullScreen) { sheet in
            RouteSheetView(sheet: sheet)
        }
        // Boas-vindas pela OAB: no primeiro acesso ao escritório pelo iPhone, a folha abre sozinha (uma vez por pessoa
        // neste aparelho), como o modal do web; fica para depois se um link ou push já abriu outra tela.
        .sheet(isPresented: $welcomeOab) { WelcomeOabSheet() }
        .task {
            try? await Task.sleep(for: .milliseconds(600))
            if router.sheet == nil, router.fullScreen == nil, WelcomeOabGate.shouldAutoOpen(session) { welcomeOab = true }
        }
        .task { await AlertsBadge.shared.start(client: session.client) }
        // Situação do Assistente do escritório atual: decide o item do Assistente na barra e os botões dos detalhes.
        .task(id: session.contextVersion) { await CaptainStore.shared.load(client: session.client) }
        // Contador da aba Publicações: as recebidas a tratar, só enquanto a aba existe.
        .task(id: showsPublications) {
            guard showsPublications else { return }
            await PublicationsBadge.shared.start(client: session.client)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await PublicationsBadge.shared.refresh() }
                Task { await CaptainStore.shared.refresh(client: session.client) }
            }
        }
        .onChange(of: showsPublications, initial: true) { _, _ in updateTabs() }
        .onChange(of: showsCaptain) { _, _ in updateTabs() }
    }

    /// Seleção da barra. O Assistente na barra não é uma aba: o toque abre o chat numa conversa nova, em tela inteira, e a
    /// aba atual continua selecionada por baixo.
    private var selection: Binding<AppTab> {
        Binding(get: { router.tab }, set: { tab in
            if tab == .captain {
                router.present(.captain(nil))
            } else {
                router.select(tab)
            }
        })
    }

    /// A barra de abas: com a API `Tab` a partir do iOS 18; no iOS 17, as mesmas abas com `tabItem` e `tag`.
    @ViewBuilder private var tabs: some View {
        if #available(iOS 18.0, *) {
            TabView(selection: selection) {
                Tab(value: AppTab.agenda) {
                    stack(.agenda) { AgendaView() }
                } label: { TabLabel(tab: .agenda) }
                Tab(value: AppTab.matters) {
                    stack(.matters) { MattersListView() }
                } label: { TabLabel(tab: .matters) }
                if showsPublications {
                    Tab(value: AppTab.publications) {
                        stack(.publications) { PublicationsListView() }
                    } label: { TabLabel(tab: .publications) }
                    .badge(PublicationsBadge.shared.received)
                }
                // O Assistente dentro da cápsula, por último (no lugar do Menu, que virou o menu lateral em 18/12/2026): a
                // única entrada geral para o chat, só com a marca do Assistente na cor dos outros ícones e o nome embaixo.
                // O toque abre direto uma conversa nova, em tela inteira. Item comum da barra, sem o papel de busca do
                // iOS 26, que separaria um círculo fora da cápsula.
                if showsCaptain {
                    Tab(value: AppTab.captain) {
                        Color.orvyaCanvas
                    } label: { CaptainTabLabel() }
                }
            }
        } else {
            TabView(selection: selection) {
                stack(.agenda) { AgendaView() }
                    .tabItem { TabLabel(tab: .agenda) }
                    .tag(AppTab.agenda)
                stack(.matters) { MattersListView() }
                    .tabItem { TabLabel(tab: .matters) }
                    .tag(AppTab.matters)
                if showsPublications {
                    stack(.publications) { PublicationsListView() }
                        .tabItem { TabLabel(tab: .publications) }
                        .tag(AppTab.publications)
                        .badge(PublicationsBadge.shared.received)
                }
                if showsCaptain {
                    Color.orvyaCanvas
                        .tabItem { CaptainTabLabel() }
                        .tag(AppTab.captain)
                }
            }
        }
    }

    /// Abas mostradas: Publicações com o recurso e a permissão; Assistente com o Assistente no plano e a pessoa liberada.
    private func updateTabs() {
        var tabs = Set(AppTab.allCases)
        // Notificações saíram da barra em 11/12/2026 (pedido do dono do produto): abrem pelo menu lateral, em folha, como
        // os demais módulos.
        tabs.remove(.alerts)
        if !showsPublications { tabs.remove(.publications) }
        if !showsCaptain { tabs.remove(.captain) }
        router.availableTabs = tabs
        if !tabs.contains(router.tab) { router.tab = .agenda }
    }

    private var showsCaptain: Bool { CaptainStore.shared.isVisible }

    /// Publicações tem aba só com o recurso no plano e a permissão de acesso (as mesmas regras do menu da web).
    private var showsPublications: Bool {
        session.me?.feature("publications") == true && session.member?.can(.publicationsAccess) == true
    }

    /// Pilha da aba: título centralizado e compacto (como os do Astrea), o botão do menu lateral no topo à esquerda da
    /// raiz e os registros abertos em folha.
    private func stack<Content: View>(_ tab: AppTab, @ViewBuilder content: () -> Content) -> some View {
        NavigationStack(path: router.path(for: tab)) {
            content()
                .orvyaMenuButton()
                .navigationBarTitleDisplayMode(.inline)
                .navigationDestination(for: AppRoute.self) { RouteDestination(route: $0) }
        }
    }
}

// MARK: - Menu lateral

/// Menu lateral no jeito do app do ChatGPT no iPhone: o menu fica por baixo, à esquerda, e a tela atual (com a cápsula
/// das abas) desliza para a direita, escurecida, deixando uma faixa à vista; tocar nela ou arrastar para a esquerda fecha.
/// Abre pelo botão do topo ou arrastando da borda esquerda (só na raiz da aba, sem disputar com o voltar do sistema).
struct ShellDrawer<Content: View, SideContent: View>: View {
    @Binding var isOpen: Bool
    /// O arrasto da borda pode abrir o menu (a aba está na raiz e nada abre por cima).
    let canOpen: Bool
    @ViewBuilder var content: () -> Content
    @ViewBuilder var menu: () -> SideContent

    @State private var containerWidth: CGFloat = 390
    @State private var drag: CGFloat = 0
    @State private var dragging = false
    @Environment(\.colorScheme) private var scheme

    /// Largura do menu: quase a tela toda, com a faixa da tela atual à vista; no iPad, até 340 pt.
    private var menuWidth: CGFloat { min(containerWidth * 0.84, 340) }

    var body: some View {
        let width = menuWidth
        let offset = max(0, min(width, (isOpen ? width : 0) + drag))
        let progress = width > 0 ? offset / width : 0
        ZStack(alignment: .leading) {
            // O menu entra junto, com um leve atraso de posição (paralaxe), por baixo da tela atual.
            menu()
                .frame(width: width)
                .frame(maxHeight: .infinity)
                .offset(x: (offset - width) * 0.3)
                .allowsHitTesting(isOpen)
                .accessibilityHidden(!isOpen)
                .accessibilityAction(.escape) { close() }
            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.orvyaCanvas)
                // Sombra curta na borda da tela atual, sobre o menu.
                .overlay(alignment: .leading) {
                    LinearGradient(colors: [Color.black.opacity(0), Color.black.opacity(scheme == .dark ? 0.35 : 0.08)],
                                   startPoint: .leading, endPoint: .trailing)
                        .frame(width: 14)
                        .offset(x: -14)
                        .opacity(progress)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                }
                .offset(x: offset)
                .accessibilityHidden(isOpen)
            // A tela atual escurecida enquanto o menu está aberto: o toque fecha.
            Color.black
                .opacity((scheme == .dark ? 0.5 : 0.2) * progress)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .offset(x: offset)
                .allowsHitTesting(isOpen)
                .onTapGesture { close() }
                .accessibilityElement()
                .accessibilityLabel("Fechar menu")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { close() }
                .accessibilityHidden(!isOpen)
                .accessibilityIdentifier("shell.menu.fechar")
        }
        .background {
            GeometryReader { geo in
                Color.clear
                    .onAppear { containerWidth = geo.size.width }
                    .onChange(of: geo.size.width) { _, w in containerWidth = w }
            }
        }
        .simultaneousGesture(dragGesture(width: width))
        .onChange(of: isOpen) { _, open in
            // O teclado aberto numa pesquisa ou num campo da tela atual sai junto quando o menu abre.
            if open { _ = UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
        }
    }

    private func close() {
        withAnimation(OrvyaDrawer.animation) { isOpen = false }
    }

    /// Arrasto horizontal: abre a partir da borda esquerda (na raiz da aba) e fecha arrastando para a esquerda com o menu
    /// aberto; solto, completa para o lado mais perto (ou o do impulso).
    private func dragGesture(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .onChanged { value in
                let dx = value.translation.width
                if !dragging {
                    guard abs(dx) > abs(value.translation.height) * 1.4 else { return }
                    if isOpen {
                        guard dx < 0 else { return }
                    } else {
                        guard canOpen, value.startLocation.x < 28, dx > 0 else { return }
                    }
                    dragging = true
                }
                drag = isOpen ? min(0, dx) : max(0, dx)
            }
            .onEnded { value in
                guard dragging else { return }
                dragging = false
                let dx = value.translation.width
                let predicted = value.predictedEndTranslation.width
                let open = isOpen
                    ? !(dx < -width * 0.3 || predicted < -width * 0.5)
                    : (dx > width * 0.35 || predicted > width * 0.6)
                withAnimation(OrvyaDrawer.animation) {
                    isOpen = open
                    drag = 0
                }
            }
    }
}

/// Medidas e animação do menu lateral.
enum OrvyaDrawer {
    /// Abrir e fechar: rápido e sem quicar, como no ChatGPT.
    static var animation: Animation { .snappy(duration: 0.32) }
}

/// O ícone do menu do app do ChatGPT: dois traços, o de cima maior que o de baixo, alinhados à esquerda.
struct MenuGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let top = rect.minY + rect.height * 0.25
        let bottom = rect.minY + rect.height * 0.75
        path.move(to: CGPoint(x: rect.minX, y: top))
        path.addLine(to: CGPoint(x: rect.maxX, y: top))
        path.move(to: CGPoint(x: rect.minX, y: bottom))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.6, y: bottom))
        return path
    }
}

/// Botão do menu lateral no topo à esquerda das abas: os dois traços na cor do texto (no iOS 26, no círculo de vidro do
/// sistema) e, com notificações não lidas, um ponto vermelho.
private struct ShellMenuButton: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        let unread = AlertsBadge.shared.unread
        Button {
            withAnimation(OrvyaDrawer.animation) { router.isMenuOpen = true }
        } label: {
            MenuGlyph()
                .stroke(Color.orvyaInk, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .frame(width: 19, height: 13)
                .frame(width: 28, height: 28)
                .overlay(alignment: .topTrailing) {
                    if unread > 0 {
                        Circle()
                            .fill(Color.statusDanger)
                            .frame(width: 8, height: 8)
                            .offset(x: -1, y: 4)
                    }
                }
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Abrir menu")
        .accessibilityValue(unread == 0 ? "" : unread == 1 ? "1 notificação não lida" : "\(unread) notificações não lidas")
        .accessibilityIdentifier("shell.menu")
    }
}

extension View {
    /// Botão do menu lateral no topo à esquerda da raiz das abas (no lugar do logotipo do Orvya, que agora fica no topo do
    /// menu; pedido do dono do produto em 18/12/2026).
    func orvyaMenuButton() -> some View {
        toolbar {
            ToolbarItem(placement: .topBarLeading) { ShellMenuButton() }
        }
    }
}

/// Rótulo das abas com o ícone sempre em contorno, selecionado ou não. A barra do iOS aplica `.fill` aos SF Symbols, e
/// nem o `symbolVariants` do ambiente nem a imagem de símbolo do UIKit seguravam o contorno na abertura do app (os ícones
/// vinham cheios até o primeiro toque em outra aba). Por isso o contorno é desenhado numa imagem comum (bitmap, modelo,
/// na cor da barra), que deixa de ser um símbolo e não tem variante cheia para a barra trocar.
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
        Label {
            Text(title)
        } icon: {
            Image(uiImage: Self.outlineIcon(systemImage))
        }
    }

    /// Tamanho do ícone na barra de abas (o do sistema: 17 pt em escala grande).
    @MainActor private static let configuration = UIImage.SymbolConfiguration(pointSize: 17, weight: .regular, scale: .large)
    @MainActor private static var cache: [String: UIImage] = [:]

    @MainActor private static func outlineIcon(_ name: String) -> UIImage {
        if let cached = cache[name] { return cached }
        guard let symbol = UIImage(systemName: name, withConfiguration: configuration) else { return UIImage() }
        let format = UIGraphicsImageRendererFormat.preferred()
        format.opaque = false
        let bitmap = UIGraphicsImageRenderer(size: symbol.size, format: format).image { _ in
            symbol.withTintColor(.black, renderingMode: .alwaysOriginal).draw(in: CGRect(origin: .zero, size: symbol.size))
        }.withRenderingMode(.alwaysTemplate)
        cache[name] = bitmap
        return bitmap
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
