import OrvyaKit
import SwiftUI

/// Menu lateral, aberto pelo botão do topo à esquerda das abas (como no app do Claude): a Pesquisa no topo, os módulos
/// do escritório numa lista direta, sem títulos de grupo nem divisórias, com as mesmas regras de plano e perfil do menu
/// da web, e Sair no fim; embaixo, fixa, a pessoa da sessão (abre a Conta). Cada módulo abre em folha sobre as abas.
/// Atendimentos, Cálculos, Relatórios, Painéis, Plano de uso, Ajuda e suporte e os Recentes ficam fora do app (decisão
/// do dono do produto em 29/11/2026).
struct OfficeMenuView: View {
    @Environment(SessionStore.self) private var session
    @Environment(AppRouter.self) private var router
    @State private var confirmLogout = false

    init() {}

    var body: some View {
        VStack(spacing: 0) {
            searchButton
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 8)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(items, id: \.self) { d in
                        MenuRow(title: d.title, icon: d.icon) { router.present(.module(d.module)) }
                            .accessibilityIdentifier("more.\(d.module)")
                    }
                    MenuRow(title: "Sair", icon: .symbol("rectangle.portrait.and.arrow.right")) { confirmLogout = true }
                        .accessibilityIdentifier("menu.logout")
                    Text(ProfileView.appVersion)
                        .font(.orvya(.footnote))
                        .foregroundStyle(Color.graphite)
                        .padding(.top, 20)
                        .padding(.bottom, 16)
                }
                .padding(.horizontal, 16)
            }
            .scrollBounceBehavior(.basedOnSize)
            profileRow
                .padding(.horizontal, 16)
        }
        .background(Color.orvyaCanvas)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("menu.lista")
        // Sair pede confirmação para um toque sem querer não encerrar a sessão.
        .confirmationDialog("Sair da conta?", isPresented: $confirmLogout, titleVisibility: .visible) {
            Button("Sair", role: .destructive) { Task { await session.logout() } }
                .accessibilityIdentifier("menu.logout.confirmar")
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Para voltar, entre de novo com seu e-mail e senha, Google ou Apple.")
        }
    }

    /// Campo da Pesquisa global no topo, como o do app do Claude: o toque abre a Pesquisa em folha.
    private var searchButton: some View {
        Button { router.present(.module("search")) } label: {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(Color.orvyaIcon)
                    .accessibilityHidden(true)
                Text("Pesquisar")
                    .font(.orvya(.body))
                    .foregroundStyle(Color.graphite)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(Color.orvyaSoft, in: RoundedRectangle(cornerRadius: OrvyaRadius.control, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: OrvyaRadius.control, style: .continuous))
        }
        .buttonStyle(PressDimStyle())
        .accessibilityLabel("Pesquisar")
        .accessibilityIdentifier("menu.search")
    }

    /// A pessoa da sessão (foto ou iniciais, nome, e-mail e escritório), fixa embaixo como no app do Claude; o toque abre
    /// a Conta.
    private var profileRow: some View {
        let me = session.me
        let name = me?.user.displayName ?? ""
        return Button { router.present(.module("profile")) } label: {
            HStack(spacing: 12) {
                AccountAvatar(name: name, hasPhoto: me?.user.hasPhoto == true, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                        .font(.orvya(.body, weight: .semibold))
                        .foregroundStyle(Color.orvyaInk)
                        .lineLimit(1)
                    Text(ProfileView.accountLine(email: me?.user.email, office: me?.tenant?.name))
                        .font(.orvya(.footnote))
                        .foregroundStyle(Color.graphite)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.orvya(.footnote, weight: .semibold))
                    .foregroundStyle(Color.graphite)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowPressStyle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Conta de \(name)")
        .accessibilityHint("Perfil, notificações, segurança, plano e escritório")
        .accessibilityIdentifier("more.profile")
    }

    /// Os módulos do Menu, na ordem do menu da web e com as mesmas regras (plano, perfil e permissões); Agenda,
    /// Processos e Notificações ficam nas abas.
    private var items: [AppDestination] {
        let me = session.me
        let member = session.member
        var out: [AppDestination] = []
        if me?.feature("publications") == true && member?.can(.publicationsAccess) == true { out.append(.publications) }
        out += [.contacts, .documents]
        if me?.feature("lawsuitSearch") == true { out.append(.lawsuitSearch) }
        if me?.feature("odsign") == true { out.append(.odsign) }
        if member?.can(.financialAccess) == true {
            out += [.financial, .charges]
        } else if member?.can(.honorariesAccess) == true && me?.feature("billing") == true {
            out.append(.honoraries)
        }
        if me?.feature("aiAnalysis") == true { out.append(.aiAnalysis) }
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

/// Linha do Menu: ícone cinza e o nome do módulo em peso médio, sem seta nem divisória.
struct MenuRow: View {
    let title: String
    let icon: MenuIcon
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            MenuRowLabel(title: title, icon: icon)
        }
        .buttonStyle(RowPressStyle())
    }
}

/// Conteúdo da linha do Menu (ícone de 28 pt em cinza e o nome em peso médio), também usado nas linhas das
/// Configurações, para as duas listas terem o mesmo desenho.
struct MenuRowLabel: View {
    let title: String
    let icon: MenuIcon

    var body: some View {
        HStack(spacing: 20) {
            MenuIconView(icon: icon)
                .foregroundStyle(Color.orvyaIcon)
            Text(title)
                .font(.orvya(.body, weight: .medium))
                .foregroundStyle(Color.orvyaInk)
                .lineLimit(1)
            Spacer(minLength: 8)
        }
        .frame(minHeight: 52)
        .contentShape(Rectangle())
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
            }
        }
        .frame(width: 28, height: 28)
        .accessibilityHidden(true)
    }
}
