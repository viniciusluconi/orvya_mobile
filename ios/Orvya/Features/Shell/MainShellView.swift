import OrvyaKit
import SwiftUI
import UIKit

/// Navegação principal do escritório no iPhone, no padrão do Astrea: barra de abas embaixo (Agenda, a de abertura,
/// Processos, Publicações (com o recurso no plano e a permissão), Notificações e Menu; no iOS 26, a cápsula de vidro flutuante do sistema), cada aba com a própria pilha, e a
/// folha da rota aberta por cima (módulos do Menu, registros, links e notificações). A raiz da Agenda leva o emblema do
/// Orvya no topo à esquerda.
struct MainShellView: View {
    @Environment(SessionStore.self) private var session
    @Environment(AppRouter.self) private var router
    @Environment(\.scenePhase) private var scenePhase
    @State private var welcomeOab = false

    var body: some View {
        @Bindable var router = router
        tabs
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
        // Situação do Captain do escritório atual: decide o item do Captain na barra e os botões dos detalhes.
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

    /// Seleção da barra. O Captain na barra não é uma aba: o toque abre o chat numa conversa nova, em tela inteira, e a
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
                    stack(.agenda) { AgendaView().orvyaLogoInBar() }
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
                // O Captain dentro da cápsula, antes do Menu (no lugar que era das Notificações): a única entrada geral para o
                // chat (pedido do dono do produto em 11/12/2026), o emblema roxo com o nome "Captain" embaixo (12/12/2026).
                // O toque abre direto uma conversa nova, em tela inteira. Item comum da barra, sem o papel de busca
                // do iOS 26, que separaria um círculo fora da cápsula.
                if showsCaptain {
                    Tab(value: AppTab.captain) {
                        Color.orvyaCanvas
                    } label: { CaptainTabLabel() }
                }
                Tab(value: AppTab.menu) {
                    stack(.menu) { OfficeMenuView() }
                } label: { TabLabel(tab: .menu) }
                // As notificações não lidas aparecem no Menu, onde as Notificações ficam desde 11/12/2026.
                .badge(AlertsBadge.shared.unread)
            }
        } else {
            TabView(selection: selection) {
                stack(.agenda) { AgendaView().orvyaLogoInBar() }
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
                stack(.menu) { OfficeMenuView() }
                    .tabItem { TabLabel(tab: .menu) }
                    .tag(AppTab.menu)
                    .badge(AlertsBadge.shared.unread)
            }
        }
    }

    /// Abas mostradas: Publicações com o recurso e a permissão; Captain com o Captain no plano e a pessoa liberada.
    private func updateTabs() {
        var tabs = Set(AppTab.allCases)
        // Notificações saíram da barra em 11/12/2026 (pedido do dono do produto): a cápsula fica com o Captain, e as
        // notificações abrem pelo Menu, em folha, como os demais módulos.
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

    /// Pilha da aba: título centralizado e compacto (como os do Astrea) e os registros abertos em folha.
    private func stack<Content: View>(_ tab: AppTab, @ViewBuilder content: () -> Content) -> some View {
        NavigationStack(path: router.path(for: tab)) {
            content()
                .navigationBarTitleDisplayMode(.inline)
                .navigationDestination(for: AppRoute.self) { RouteDestination(route: $0) }
        }
    }
}

extension View {
    /// Emblema do Orvya no topo à esquerda da barra (a raiz da Agenda, a tela de abertura), num círculo do tamanho dos
    /// botões do cabeçalho (pedido do dono do produto em 02/12/2026). No iOS 26 o círculo é de vidro, desenhado pelo
    /// próprio emblema (o vidro compartilhado da barra fica desligado para não dobrar o círculo).
    @ViewBuilder func orvyaLogoInBar() -> some View {
        if #available(iOS 26.0, *) {
            toolbar {
                ToolbarItem(placement: .topBarLeading) { BarLogo() }
                    .sharedBackgroundVisibility(.hidden)
            }
        } else {
            toolbar {
                ToolbarItem(placement: .topBarLeading) { BarLogo() }
            }
        }
    }
}

/// O emblema do Orvya (só o símbolo, sem o nome: pedido do dono do produto em 02/12/2026, no lugar do logotipo de
/// 30/11/2026) num círculo do tamanho dos botões do cabeçalho: 44 pt no vidro do iOS 26; antes dele, 36 pt em cinza
/// névoa, como os demais círculos do cabeçalho.
private struct BarLogo: View {
    private func emblem(_ size: CGFloat) -> some View {
        Image("Symbol")
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityLabel("Orvya")
    }

    var body: some View {
        Group {
            if #available(iOS 26.0, *) {
                emblem(24)
                    .frame(width: 44, height: 44)
                    .glassEffect(.regular, in: Circle())
            } else {
                emblem(20)
                    .frame(width: 36, height: 36)
                    .background(Color.orvyaSoft, in: Circle())
                    .frame(height: 44)
            }
        }
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("agenda.logo")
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
