import OrvyaKit
import SwiftUI

/// Aba Menu, no padrão do Astrea: a pessoa no topo (abre a Conta), os módulos do escritório com as mesmas regras de
/// plano e perfil do menu da web, os Recentes, a ajuda e sair, em linhas separadas por divisórias grossas. Cada módulo
/// abre em folha sobre as abas.
struct OfficeMenuView: View {
    @Environment(SessionStore.self) private var session
    @Environment(AppRouter.self) private var router

    init() {}

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                profileRow
                OrvyaDivider(thickness: 2)
                ForEach(groups, id: \.title) { group in
                    MenuSectionTitle(title: group.title)
                    ForEach(group.items, id: \.self) { d in
                        MenuRow(title: d.title, icon: d.icon) { router.present(.module(d.module)) }
                            .accessibilityIdentifier("more.\(d.module)")
                        OrvyaDivider(thickness: 2)
                    }
                }
                if !RecentsStore.shared.items.isEmpty {
                    MenuSectionTitle(title: "Recentes")
                    ForEach(RecentsStore.shared.items) { item in
                        MenuRow(title: item.title, icon: item.icon) { router.navigate(to: item.route) }
                            .accessibilityIdentifier("menu.recent.\(item.id)")
                        OrvyaDivider(thickness: 2)
                    }
                }
                MenuSectionTitle(title: "Conta")
                MenuRow(title: "Ajuda e suporte", icon: .symbol("questionmark.circle")) { router.present(.module("support")) }
                    .accessibilityIdentifier("menu.support")
                OrvyaDivider(thickness: 2)
                MenuRow(title: "Sair", icon: .symbol("rectangle.portrait.and.arrow.right")) { Task { await session.logout() } }
                    .accessibilityIdentifier("menu.logout")
                Text(ProfileView.appVersion)
                    .font(.orvya(.footnote))
                    .foregroundStyle(Color.graphite)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 24)
                    .padding(.bottom, 32)
            }
            .padding(.horizontal, 16)
        }
        .background(Color.orvyaCanvas)
        .navigationTitle("Menu")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { Group {
                Button { router.present(.module("search")) } label: {
                    Image(systemName: "magnifyingglass")
                }
                .accessibilityLabel("Pesquisar")
                .accessibilityIdentifier("menu.search")
            }.orvyaHeaderTint() }
        }
        .accessibilityIdentifier("menu.lista")
    }

    /// A pessoa da sessão (ícone, nome e e-mail), como o topo do Menu do Astrea; o toque abre a Conta.
    private var profileRow: some View {
        let me = session.me
        return Button { router.present(.module("profile")) } label: {
            HStack(spacing: 20) {
                Image(systemName: "person")
                    .font(.orvya(.title3))
                    .foregroundStyle(Color.orvyaIcon)
                    .frame(width: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(me?.user.displayName ?? "")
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
            .padding(.vertical, 20)
        }
        .buttonStyle(RowPressStyle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Conta de \(me?.user.displayName ?? "")")
        .accessibilityHint("Perfil, notificações, segurança, plano e escritório")
        .accessibilityIdentifier("more.profile")
    }

    private struct MenuGroup {
        let title: String
        let items: [AppDestination]
    }

    /// Os módulos do Menu com as regras do menu da web (plano, perfil e permissões); Início, Agenda e Processos
    /// ficam nas abas.
    private var groups: [MenuGroup] {
        let me = session.me
        let member = session.member
        var office: [AppDestination] = []
        if me?.feature("publications") == true && member?.can(.publicationsAccess) == true { office.append(.publications) }
        office += [.contacts, .consultations, .documents]
        if me?.feature("lawsuitSearch") == true { office.append(.lawsuitSearch) }
        if me?.feature("odsign") == true { office.append(.odsign) }
        var out = [MenuGroup(title: "Escritório", items: office)]

        if member?.can(.financialAccess) == true {
            out.append(MenuGroup(title: "Financeiro", items: [.financial, .charges]))
        } else if member?.can(.honorariesAccess) == true && me?.feature("billing") == true {
            out.append(MenuGroup(title: "Financeiro", items: [.honoraries]))
        }

        var tools: [AppDestination] = []
        if me?.feature("calculations") == true { tools.append(.calculations) }
        if me?.feature("aiAnalysis") == true { tools.append(.aiAnalysis) }
        if me?.feature("reports") == true { tools.append(.reports) }
        tools.append(.dashboards)
        out.append(MenuGroup(title: "Ferramentas", items: tools))

        var admin: [AppDestination] = []
        if member?.can(.adminAccess) == true { admin.append(.admin) }
        if member?.can(.planManage) == true { admin.append(.plan) }
        if !admin.isEmpty { out.append(MenuGroup(title: "Administração", items: admin)) }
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

/// Linha do Menu do Astrea: ícone cinza e o nome do módulo em peso médio, sem seta.
struct MenuRow: View {
    let title: String
    let icon: MenuIcon
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 20) {
                MenuIconView(icon: icon)
                    .foregroundStyle(Color.orvyaIcon)
                Text(title)
                    .font(.orvya(.body, weight: .medium))
                    .foregroundStyle(Color.orvyaInk)
                    .lineLimit(1)
                Spacer(minLength: 8)
            }
            .frame(minHeight: 60)
        }
        .buttonStyle(RowPressStyle())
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
