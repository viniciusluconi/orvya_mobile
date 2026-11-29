import OrvyaKit
import SwiftUI

/// Navegação principal do escritório no iPhone, no padrão do app do Claude: o menu lateral reúne os módulos (como o
/// menu da web), os Recentes, a pesquisa, as notificações, a conta e a nova atividade; a tela do destino escolhido fica
/// por cima, com o botão de menu na barra.
struct MainShellView: View {
    @Environment(SessionStore.self) private var session
    @Environment(AppRouter.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var center = ActivityActionCenter()
    @State private var showSearch = false
    @State private var showAccount = false
    @State private var visibleRoot: AppDestination?

    var body: some View {
        @Bindable var router = router
        SideMenuContainer(isOpen: $router.menuOpen, edgeSwipeEnabled: visibleRoot == router.destination && router.path.isEmpty) {
            OfficeMenuView(center: center, onSearch: { showSearch = true }, onAccount: { showAccount = true })
        } content: {
            NavigationStack(path: $router.path) {
                root(router.destination)
            }
            .id(router.destination)
        }
        .activityActions(center)
        .sheet(isPresented: $showSearch) { SearchSheet() }
        .sheet(isPresented: $showAccount) { AccountSheet() }
        .task { await AlertsBadge.shared.start(client: session.client) }
        .onAppear {
            if let me = session.me { RecentsStore.shared.activate(userId: me.user.id, tenantId: me.tenant?.id) }
        }
    }

    /// Tela raiz do destino, com o botão de menu à esquerda da barra (só na raiz; as telas empilhadas mostram Voltar).
    private func root(_ destination: AppDestination) -> some View {
        AppDestinationView(destination: destination)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        withAnimation(SideMenuMetrics.animation(reduceMotion: reduceMotion)) { router.menuOpen = true }
                    } label: {
                        SideMenuGlyph(badge: AlertsBadge.shared.unread > 0)
                    }
                    .accessibilityLabel(AlertsBadge.shared.unread > 0 ? "Menu, há notificações não lidas" : "Menu")
                    .accessibilityIdentifier("shell.menu")
                }
            }
            .navigationDestination(for: AppRoute.self) { RouteDestination(route: $0) }
            .onAppear { visibleRoot = destination }
            .onDisappear { if visibleRoot == destination { visibleRoot = nil } }
    }
}

/// Tela de cada destino do menu lateral.
struct AppDestinationView: View {
    let destination: AppDestination

    var body: some View {
        switch destination {
        case .home: WorkspaceView()
        default: ModuleView(name: destination.module)
        }
    }
}

/// Conteúdo do menu lateral do escritório: logo, pesquisa e notificações no topo; Início, Processos, Agenda e
/// Publicações; as seções Escritório, Financeiro, Ferramentas e Administração (recolhíveis, como "Fixados" no Claude);
/// os Recentes; e, no rodapé, a conta e o botão de nova atividade.
struct OfficeMenuView: View {
    let center: ActivityActionCenter
    let onSearch: () -> Void
    let onAccount: () -> Void

    @Environment(SessionStore.self) private var session
    @Environment(AppRouter.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("orvya.menu.office") private var officeOpen = true
    @AppStorage("orvya.menu.financial") private var financialOpen = true
    @AppStorage("orvya.menu.tools") private var toolsOpen = true
    @AppStorage("orvya.menu.admin") private var adminOpen = true
    @AppStorage("orvya.menu.recents") private var recentsOpen = true

    var body: some View {
        let me = session.me
        let member = session.member
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    row(.home)
                    row(.matters)
                    row(.agenda)
                    if me?.feature("publications") == true && member?.can(.publicationsAccess) == true {
                        row(.publications)
                    }
                    group("Escritório", $officeOpen) {
                        row(.contacts)
                        row(.consultations)
                        row(.documents)
                        if me?.feature("lawsuitSearch") == true { row(.lawsuitSearch) }
                        if me?.feature("odsign") == true { row(.odsign) }
                    }
                    if member?.can(.financialAccess) == true {
                        group("Financeiro", $financialOpen) {
                            row(.financial)
                            row(.charges)
                        }
                    } else if member?.can(.honorariesAccess) == true && me?.feature("billing") == true {
                        group("Financeiro", $financialOpen) {
                            row(.honoraries)
                        }
                    }
                    group("Ferramentas", $toolsOpen) {
                        if me?.feature("calculations") == true { row(.calculations) }
                        if me?.feature("aiAnalysis") == true { row(.aiAnalysis) }
                        if me?.feature("reports") == true { row(.reports) }
                        row(.dashboards)
                    }
                    if member?.can(.adminAccess) == true || member?.can(.planManage) == true {
                        group("Administração", $adminOpen) {
                            if member?.can(.adminAccess) == true { row(.admin) }
                            if member?.can(.planManage) == true { row(.plan) }
                        }
                    }
                    if !RecentsStore.shared.items.isEmpty {
                        group("Recentes", $recentsOpen) {
                            ForEach(RecentsStore.shared.items) { item in
                                SideMenuRow(title: item.title, icon: item.icon) {
                                    withAnimation(animation) { router.navigate(to: item.route) }
                                }
                                .accessibilityIdentifier("menu.recent.\(item.id)")
                            }
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 4)
                .padding(.bottom, 128)
            }
            .scrollIndicators(.hidden)
        }
        .overlay(alignment: .bottom) { footer }
    }

    private var animation: Animation { SideMenuMetrics.animation(reduceMotion: reduceMotion) }

    private var header: some View {
        HStack(spacing: 12) {
            OrvyaLogo(height: 26)
            Spacer(minLength: 8)
            SideMenuCircleButton(systemImage: "magnifyingglass", label: "Pesquisar", action: onSearch)
                .accessibilityIdentifier("menu.search")
            SideMenuCircleButton(systemImage: "bell", label: "Notificações", badge: AlertsBadge.shared.unread) {
                withAnimation(animation) { router.push(.module("alerts")) }
            }
            .accessibilityIdentifier("menu.alerts")
        }
        .padding(.leading, 20)
        .padding(.trailing, 14)
        .padding(.top, 6)
        .padding(.bottom, 14)
    }

    private func row(_ destination: AppDestination) -> some View {
        SideMenuRow(title: destination.title, icon: destination.icon, selected: router.destination == destination) {
            withAnimation(animation) { router.select(destination) }
        }
        .accessibilityIdentifier("more.\(destination.module)")
    }

    @ViewBuilder
    private func group<Content: View>(_ title: String, _ expanded: Binding<Bool>, @ViewBuilder content: () -> Content) -> some View {
        SideMenuSectionHeader(title: title, expanded: expanded)
            .padding(.top, 14)
        if expanded.wrappedValue {
            content()
        }
    }

    private var footer: some View {
        let me = session.me
        return HStack(spacing: 12) {
            Button(action: onAccount) {
                AccountAvatar(name: me?.user.name ?? "", hasPhoto: me?.user.hasPhoto == true, size: 40)
                    .padding(4)
                    .background(Color.orvyaCard, in: Circle())
                    .overlay { Circle().strokeBorder(Color.orvyaLine, lineWidth: 0.5) }
                    .shadow(color: .black.opacity(0.06), radius: 6, x: 0, y: 2)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Conta de \(me?.user.displayName ?? "")")
            .accessibilityHint("Perfil, notificações, segurança, ajuda e sair")
            .accessibilityIdentifier("more.profile")
            Spacer(minLength: 8)
            newActivity
        }
        .padding(.horizontal, 16)
        .padding(.top, 40)
        .padding(.bottom, 8)
        .background {
            LinearGradient(colors: [Color.orvyaMenu.opacity(0), Color.orvyaMenu], startPoint: .top, endPoint: .center)
                .ignoresSafeArea(edges: .bottom)
                .allowsHitTesting(false)
        }
    }

    /// Botão principal do menu, como o "Nova sessão" do Claude: escolhe o tipo e abre o formulário da atividade.
    @ViewBuilder
    private var newActivity: some View {
        let types = session.creatableActivityTypes
        if !types.isEmpty {
            Menu {
                ForEach(types, id: \.self) { type in
                    Button {
                        withAnimation(animation) { router.menuOpen = false }
                        center.create(type)
                    } label: {
                        Label(type.label, systemImage: type.systemImage)
                    }
                    .accessibilityIdentifier("menu.novo.\(type.rawValue)")
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "plus")
                        .font(.body.weight(.medium))
                    Text("Nova atividade")
                        .font(.body.weight(.semibold))
                        .lineLimit(1)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 20)
                .frame(minHeight: 48)
                .background(Color.buttonPrimary, in: Capsule())
                .shadow(color: Color.buttonPrimary.opacity(0.25), radius: 8, x: 0, y: 3)
                .contentShape(Capsule())
            }
            .accessibilityIdentifier("menu.novo")
        }
    }
}

/// Pesquisa global em folha, como a do app do Claude: o resultado escolhido fecha a folha e abre no destino de origem.
struct SearchSheet: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NavigationStack {
            GlobalSearchView(onOpen: { route in
                dismiss()
                withAnimation(SideMenuMetrics.animation(reduceMotion: reduceMotion)) { router.navigate(to: route) }
            })
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("Fechar")
                        .accessibilityIdentifier("search.close")
                }
            }
        }
    }
}

/// Conta, aberta pelo avatar do menu (como as Configurações do app do Claude).
struct AccountSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ProfileView()
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { dismiss() } label: { Image(systemName: "xmark") }
                            .accessibilityLabel("Fechar")
                            .accessibilityIdentifier("account.close")
                    }
                }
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
