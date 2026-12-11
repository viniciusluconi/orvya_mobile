import OrvyaKit
import SwiftUI

/// Aba Menu, no padrão do Astrea: a pessoa no topo (abre a Conta), as abas da barra (abrem a aba) e os módulos do
/// escritório numa lista direta, sem títulos de grupo, com as mesmas regras de plano e perfil do menu da web, e Sair no
/// fim; a Pesquisa global fica na lupa do topo. Cada módulo abre em folha sobre as abas. Atendimentos, Cálculos, Relatórios, Painéis,
/// Plano de uso, Ajuda e suporte e os Recentes ficam fora do app (decisão do dono do produto em 29/11/2026).
struct OfficeMenuView: View {
    @Environment(SessionStore.self) private var session
    @Environment(AppRouter.self) private var router
    @State private var confirmLogout = false
    @State private var welcomeOab = false

    init() {}

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                profileRow
                    .padding(.bottom, 8)
                // As abas também ficam no Menu, na ordem da barra (pedido do dono do produto em 30/11/2026); o toque abre a aba.
                ForEach(tabItems, id: \.self) { tab in
                    MenuRow(title: tab.title, icon: .symbol(tab.systemImage)) { router.present(.module(tab.rawValue)) }
                        .accessibilityIdentifier("more.\(tab.rawValue)")
                }
                // Notificações (fora da barra desde 11/12/2026), com o número de não lidas; abrem em folha.
                MenuRow(title: AppTab.alerts.title, icon: .symbol(AppTab.alerts.systemImage), badge: AlertsBadge.shared.unread) {
                    router.present(.module("alerts"))
                }
                .accessibilityIdentifier("more.alerts")
                // Captain, a IA do Orvya (o chat abre em tela inteira): com o Captain no plano e a pessoa liberada.
                // Como o item do menu lateral do web: a marca e "Experimente o Captain" em degradê.
                if CaptainStore.shared.isVisible {
                    CaptainMenuRow { router.present(.captain(nil)) }
                        .accessibilityIdentifier("more.captain")
                }
                ForEach(items, id: \.self) { d in
                    MenuRow(title: d.title, icon: d.icon) { router.present(.module(d.module)) }
                        .accessibilityIdentifier("more.\(d.module)")
                }
                // Enquanto as boas-vindas pela OAB estão pendentes (o lembrete do fim do menu do web).
                if WelcomeOabGate.pending(session) {
                    MenuRow(title: "Buscar meus processos pela OAB", icon: .symbol("magnifyingglass.circle")) { welcomeOab = true }
                        .accessibilityIdentifier("menu.welcomeOab")
                }
                MenuRow(title: "Sair", icon: .symbol("rectangle.portrait.and.arrow.right")) { confirmLogout = true }
                    .accessibilityIdentifier("menu.logout")
                Text(ProfileView.appVersion)
                    .font(.orvya(.footnote))
                    .foregroundStyle(Color.graphite)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 24)
                    .padding(.bottom, 32)
            }
            .padding(.horizontal, OrvyaLayout.margin)
        }
        .background(Color.orvyaCanvas)
        .navigationTitle("Menu")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { Group {
                Button { router.present(.module("search")) } label: {
                    Label("Pesquisar", systemImage: "magnifyingglass")
                }
                .accessibilityIdentifier("menu.search")
            }.orvyaHeaderTint() }
        }
        .accessibilityIdentifier("menu.lista")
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

    /// A pessoa da sessão (foto ou iniciais, nome, e-mail e escritório), como o topo do Menu do Astrea; o toque abre a
    /// Conta.
    private var profileRow: some View {
        let me = session.me
        let name = me?.user.displayName ?? ""
        return Button { router.present(.module("profile")) } label: {
            HStack(spacing: 12) {
                AccountAvatar(name: name, hasPhoto: me?.user.hasPhoto == true, size: 44)
                VStack(alignment: .leading, spacing: 3) {
                    Text(name)
                        .font(.orvya(.body, weight: .semibold))
                        .foregroundStyle(Color.orvyaInk)
                        .lineLimit(1)
                    Text(ProfileView.accountLine(email: me?.user.email, office: me?.tenant?.name))
                        .font(.orvya(.subheadline))
                        .foregroundStyle(Color.graphite)
                        .lineLimit(2)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.orvya(.footnote, weight: .semibold))
                    .foregroundStyle(Color.graphite)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowPressStyle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Conta de \(name)")
        .accessibilityHint("Perfil, notificações, segurança, plano e escritório")
        .accessibilityIdentifier("more.profile")
    }

    /// As abas da barra (Agenda, Processos e Publicações quando a pessoa tem acesso), repetidas no topo do Menu.
    private var tabItems: [AppTab] {
        AppTab.allCases.filter { $0 != .menu && $0 != .captain && $0 != .alerts && router.availableTabs.contains($0) }
    }

    /// Os demais módulos do Menu, na ordem do menu da web e com as mesmas regras (plano, perfil e permissões).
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
                CaptainMark(size: 22)
            }
        }
        .frame(width: 28, height: 28)
        .accessibilityHidden(true)
    }
}
