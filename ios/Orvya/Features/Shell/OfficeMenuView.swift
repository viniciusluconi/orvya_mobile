import OrvyaKit
import SwiftUI

/// Menu lateral do escritório (o antigo Menu da barra, desde 18/12/2026), no desenho do menu do app do ChatGPT no iPhone:
/// o logotipo do Orvya no topo, a pesquisa numa pílula cinza logo abaixo, as abas (a atual em destaque) e as Notificações,
/// os demais módulos do escritório numa lista direta, sem títulos de grupo nem divisórias, com as mesmas regras de plano e
/// perfil do menu da web, Sair no fim e a pessoa presa embaixo (abre a Conta). Cada módulo abre em folha sobre as abas.
/// Atendimentos, Cálculos, Relatórios, Painéis, Plano de uso, Ajuda e suporte e os Recentes ficam fora do app (decisão do
/// dono do produto em 29/11/2026); o Assistente abre só pela cápsula de baixo e pelos detalhes.
struct SideMenuView: View {
    @Environment(SessionStore.self) private var session
    @Environment(AppRouter.self) private var router
    @State private var confirmLogout = false
    @State private var welcomeOab = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    // As abas da barra, na ordem dela; a aberta fica em destaque. O toque abre a aba.
                    ForEach(tabItems, id: \.self) { tab in
                        SideMenuRow(title: tab.title, icon: .symbol(tab.systemImage), selected: router.tab == tab) {
                            open(.module(tab.rawValue))
                        }
                        .accessibilityIdentifier("more.\(tab.rawValue)")
                    }
                    // Notificações, com o número de não lidas; abrem em folha.
                    SideMenuRow(title: AppTab.alerts.title, icon: .symbol(AppTab.alerts.systemImage), badge: AlertsBadge.shared.unread) {
                        open(.module("alerts"))
                    }
                    .accessibilityIdentifier("more.alerts")
                    Spacer().frame(height: 14)
                    ForEach(items, id: \.self) { d in
                        SideMenuRow(title: d.title, icon: d.icon) { open(.module(d.module)) }
                            .accessibilityIdentifier("more.\(d.module)")
                    }
                    // Enquanto as boas-vindas pela OAB estão pendentes (o lembrete do fim do menu do web).
                    if WelcomeOabGate.pending(session) {
                        SideMenuRow(title: "Buscar meus processos pela OAB", icon: .symbol("magnifyingglass.circle")) {
                            withAnimation(OrvyaDrawer.animation) { router.isMenuOpen = false }
                            welcomeOab = true
                        }
                        .accessibilityIdentifier("menu.welcomeOab")
                    }
                    SideMenuRow(title: "Sair", icon: .symbol("rectangle.portrait.and.arrow.right")) { confirmLogout = true }
                        .accessibilityIdentifier("menu.logout")
                    Text(ProfileView.appVersion)
                        .font(.orvya(.footnote))
                        .foregroundStyle(Color.graphite)
                        .padding(.horizontal, 12)
                        .padding(.top, 18)
                        .padding(.bottom, 16)
                }
                .padding(.horizontal, 10)
            }
            .scrollIndicators(.hidden)
            .accessibilityIdentifier("menu.lista")
            profileRow
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.orvyaCanvas)
        .sheet(isPresented: $welcomeOab) { WelcomeOabSheet() }
        // Sair pede confirmação para um toque sem querer não encerrar a sessão.
        .confirmationDialog("Sair da conta?", isPresented: $confirmLogout, titleVisibility: .visible) {
            Button("Sair", role: .destructive) { Task { await session.logout() } }
                .accessibilityIdentifier("menu.logout.confirmar")
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Para voltar, entre de novo com seu e-mail e senha, Google ou Apple.")
        }
    }

    /// Topo: o logotipo do Orvya (pedido do dono do produto em 18/12/2026) e, embaixo, a pesquisa numa pílula cinza, como
    /// a do topo do menu do ChatGPT; o toque abre a Pesquisa global em tela inteira.
    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            OrvyaLogo(height: 24)
                .padding(.horizontal, 10)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("menu.logo")
            Button { open(.module("search")) } label: {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.orvya(.body, weight: .medium))
                    Text("Pesquisar")
                        .font(.orvya(.body))
                    Spacer(minLength: 0)
                }
                .foregroundStyle(Color.graphite)
                .padding(.horizontal, 12)
                .frame(minHeight: 42)
                .background(Color.orvyaSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Pesquisar no escritório")
            .accessibilityIdentifier("menu.search")
        }
        .padding(.horizontal, 10)
        .padding(.top, 10)
        .padding(.bottom, 10)
    }

    /// A pessoa da sessão presa no rodapé (foto ou iniciais, nome e escritório), como a conta no pé do menu do ChatGPT;
    /// o toque abre a Conta.
    private var profileRow: some View {
        let me = session.me
        let name = me?.user.displayName ?? ""
        return Button { open(.module("profile")) } label: {
            HStack(spacing: 12) {
                AccountAvatar(name: name, hasPhoto: me?.user.hasPhoto == true, size: 36)
                VStack(alignment: .leading, spacing: 1) {
                    Text(name)
                        .font(.orvya(.body, weight: .medium))
                        .foregroundStyle(Color.orvyaInk)
                        .lineLimit(1)
                    if let office = me?.tenant?.name ?? me?.user.email {
                        Text(office)
                            .font(.orvya(.footnote))
                            .foregroundStyle(Color.graphite)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.orvya(.footnote, weight: .semibold))
                    .foregroundStyle(Color.graphite)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(SideMenuPressStyle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Conta de \(name)")
        .accessibilityHint("Perfil, notificações, segurança, plano e escritório")
        .accessibilityIdentifier("more.profile")
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }

    /// Fecha o menu (deslizando) e abre a rota: a aba, ou o módulo em folha sobre as abas.
    private func open(_ route: AppRoute) {
        withAnimation(OrvyaDrawer.animation) { router.isMenuOpen = false }
        router.present(route)
    }

    /// As abas da barra (Agenda, Processos e Publicações quando a pessoa tem acesso), repetidas no topo do menu.
    private var tabItems: [AppTab] {
        AppTab.allCases.filter { $0 != .captain && $0 != .alerts && router.availableTabs.contains($0) }
    }

    /// Os demais módulos do menu, na ordem do menu da web e com as mesmas regras (plano, perfil e permissões).
    private var items: [AppDestination] {
        let me = session.me
        let member = session.member
        var out: [AppDestination] = [.contacts, .documents]
        if me?.feature("lawsuitSearch") == true { out.append(.lawsuitSearch) }
        if me?.feature("odsign") == true { out.append(.odsign) }
        if member?.can(.financialAccess) == true {
            out += [.financial, .charges]
        } else if member?.can(.honorariesAccess) == true && me?.feature("billing") == true {
            out.append(.honoraries)
        }
        if member?.can(.adminAccess) == true { out.append(.admin) }
        return out
    }
}

/// Linha do menu lateral, como as do menu do ChatGPT: o ícone e o nome na cor do texto, em peso regular, numa faixa de
/// 46 pt sem divisória; a escolhida (a aba aberta) e a tocada ficam num fundo cinza de cantos arredondados. O contador
/// vermelho (as notificações não lidas) fica à direita.
struct SideMenuRow: View {
    let title: String
    let icon: MenuIcon
    var selected = false
    var badge: Int = 0
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                MenuIconView(icon: icon)
                    .foregroundStyle(Color.orvyaInk)
                Text(title)
                    .font(.orvya(.body))
                    .foregroundStyle(Color.orvyaInk)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if badge > 0 {
                    Text(badge > 99 ? "99+" : "\(badge)")
                        .font(.orvya(.footnote, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .frame(minWidth: 22, minHeight: 22)
                        .background(Color.statusDanger, in: Capsule())
                        .accessibilityLabel(badge == 1 ? "1 não lida" : "\(badge) não lidas")
                }
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 46)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.orvyaSoft)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(SideMenuPressStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// O toque nas linhas do menu lateral: o fundo cinza de cantos arredondados enquanto o dedo está em cima.
struct SideMenuPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                if configuration.isPressed {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.orvyaSoft)
                }
            }
    }
}

/// Título de grupo do Menu, em grafite.
struct MenuSectionTitle: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.orvya(.footnote, weight: .medium))
            .foregroundStyle(Color.graphite)
            .padding(.top, 24)
            .padding(.bottom, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Linha do Menu: ícone cinza e o nome do módulo em peso regular (400), sem seta, com a divisória de 1 pt embaixo.
struct MenuRow: View {
    let title: String
    let icon: MenuIcon
    /// Contador à direita (as notificações não lidas); 0 esconde.
    var badge: Int = 0
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            MenuRowLabel(title: title, icon: icon, badge: badge)
        }
        .buttonStyle(RowPressStyle())
    }
}

/// Conteúdo da linha do Menu (ícone de 28 pt em cinza e o nome em peso regular, sem negrito: nenhum item do Menu passa
/// do peso 400, pedido do dono do produto em 02/12/2026), também usado nas linhas das Configurações, para as duas listas
/// terem o mesmo desenho.
struct MenuRowLabel: View {
    let title: String
    let icon: MenuIcon
    var badge: Int = 0

    var body: some View {
        HStack(spacing: 20) {
            MenuIconView(icon: icon)
                .foregroundStyle(Color.orvyaIcon)
            Text(title)
                .font(.orvya(.body, weight: .regular))
                .foregroundStyle(Color.orvyaInk)
                .lineLimit(1)
            Spacer(minLength: 8)
            if badge > 0 {
                Text(badge > 99 ? "99+" : "\(badge)")
                    .font(.orvya(.footnote, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .frame(minWidth: 22, minHeight: 22)
                    .background(Color.red, in: Capsule())
                    .accessibilityLabel(badge == 1 ? "1 não lida" : "\(badge) não lidas")
            }
        }
        .frame(minHeight: 52)
        .contentShape(Rectangle())
        // Divisória entre os itens, de margem a margem (as listas do Menu e das Configurações já ficam na margem do app).
        .overlay(alignment: .bottom) { OrvyaDivider() }
    }
}

/// Desenho do ícone do Menu em caixa de 28 pt: SF Symbol regular ou desenho do catálogo.
struct MenuIconView: View {
    let icon: MenuIcon

    var body: some View {
        Group {
            switch icon {
            case let .symbol(name):
                Image(systemName: name)
                    .font(.orvya(.title3))
            case let .asset(name):
                Image(name)
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 22, height: 22)
            case .captain:
                CaptainEmblemMark(size: 22)
            }
        }
        .frame(width: 28, height: 28)
        .accessibilityHidden(true)
    }
}
