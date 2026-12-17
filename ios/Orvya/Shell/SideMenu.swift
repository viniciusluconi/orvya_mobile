import OrvyaKit
import SwiftUI

/// Menu lateral do escritório, com os itens do menu do web: logo e escritório no topo, a pesquisa, os módulos (com os
/// contadores em azul claro) e, no rodapé, a pessoa com o menu da conta (perfil, plano, suporte, troca de escritório
/// e sair).
struct SideMenu: View {
    let isPersistent: Bool
    @Environment(SessionStore.self) private var session
    @Environment(AppRouter.self) private var router
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.openURL) private var openURL
    @State private var badges = Badges.shared
    @State private var confirmLogout = false
    @State private var switching = false

    var body: some View {
        VStack(spacing: 0) {
            header
            searchButton
                .padding(.horizontal, OSpace.md)
                .padding(.bottom, OSpace.sm)
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(MenuModel.primary(session.me, badges: badges), id: \.self) { section in
                        item(section)
                    }
                    let secondary = MenuModel.secondary(session.me)
                    if !secondary.isEmpty {
                        ODivider().padding(.vertical, OSpace.sm).padding(.horizontal, OSpace.sm)
                        ForEach(secondary, id: \.self) { section in item(section) }
                    }
                    if session.me?.isReadOnly == true {
                        OBanner("O escritório está em modo somente leitura.", tone: .warning)
                            .padding(.top, OSpace.md)
                            .padding(.horizontal, OSpace.xs)
                    }
                }
                .padding(.horizontal, OSpace.sm)
                .padding(.bottom, OSpace.lg)
            }
            .scrollIndicators(.hidden)
            ODivider()
            footer
        }
        .background(Color.oSidebar.ignoresSafeArea())
        .confirmationDialog("Sair da conta?", isPresented: $confirmLogout, titleVisibility: .visible) {
            Button("Sair", role: .destructive) { Task { await session.logout() } }
            Button("Cancelar", role: .cancel) {}
        }
    }

    private var header: some View {
        HStack {
            OrvyaLogo(height: 22)
            Spacer()
        }
        .padding(.horizontal, OSpace.xl)
        .padding(.top, OSpace.md)
        .padding(.bottom, OSpace.lg)
    }

    private var searchButton: some View {
        Button { router.present(.search) } label: {
            HStack(spacing: 8) {
                IconView(.search, size: 16)
                Text("Pesquisar no escritório").font(.oCallout)
                Spacer()
            }
            .foregroundStyle(Color.oTextMuted)
            .padding(.horizontal, 12)
            .frame(height: 40)
            .background(Color.oSubtle, in: RoundedRectangle(cornerRadius: ORadius.control, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("menu.search")
    }

    private func item(_ section: AppSection) -> some View {
        let active = router.section == section
        let count = MenuModel.count(for: section, badges: badges)
        return Button { router.select(section) } label: {
            HStack(spacing: 12) {
                IconView(section.icon, size: 19)
                    .foregroundStyle(section == .assistant ? Color.oCaptain : (active ? Color.oPrimary : Color.oTextMuted))
                Text(section.title)
                    .font(active ? .oCalloutMedium : .oCallout)
                    .foregroundStyle(active ? Color.oText : Color.oText.opacity(0.85))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if count > 0 { OCounter(value: count) }
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 42)
            .background {
                if active {
                    RoundedRectangle(cornerRadius: ORadius.control, style: .continuous).fill(Color.oPrimarySoft)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(section.identifier)
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityValue(count > 0 ? "\(count) a tratar" : "")
    }

    private var footer: some View {
        Menu {
            Section {
                Button { router.select(.profile) } label: { Label("Meu perfil", icon: .user) }
                if session.member?.can(.planManage) == true {
                    Button { router.select(.plan) } label: { Label("Plano de uso", icon: .creditCard) }
                }
                Button { router.select(.support) } label: { Label("Suporte", icon: .lifeRing) }
                Button {
                    if let url = URL(string: "https://orvya.net/ajuda") { openURL(url) }
                } label: { Label("Central de ajuda", icon: .bookOpen) }
            }
            if let me = session.me, me.memberships.count > 1 {
                Section("Escritórios") {
                    ForEach(me.memberships) { m in
                        Button {
                            Task { await switchTenant(m.tenantId) }
                        } label: {
                            if m.tenantId == me.tenant?.id { Label(m.tenantName, icon: .check) } else { Label(m.tenantName, icon: .briefcase) }
                        }
                        .disabled(m.tenantId == me.tenant?.id || switching)
                    }
                }
            }
            Section {
                Button(role: .destructive) { confirmLogout = true } label: { Label("Sair", icon: .signOut) }
            }
        } label: {
            HStack(spacing: 10) {
                OAvatar(name: session.me?.user.name ?? "", size: 36)
                VStack(alignment: .leading, spacing: 1) {
                    Text(session.me?.user.displayName ?? "").font(.oSubheadlineMedium).foregroundStyle(Color.oText).lineLimit(1)
                    Text(session.me?.tenant?.name ?? "").font(.oFootnote).foregroundStyle(Color.oTextMuted).lineLimit(1)
                }
                Spacer(minLength: 4)
                if switching { ProgressView().controlSize(.small) } else { IconView(.ellipsisV, size: 16).foregroundStyle(Color.oTextMuted) }
            }
            .padding(.horizontal, OSpace.lg)
            .padding(.vertical, OSpace.md)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("menu.account")
        .accessibilityLabel("Conta de \(session.me?.user.name ?? "")")
    }

    private func switchTenant(_ id: String) async {
        switching = true
        defer { switching = false }
        do {
            try await session.switchTenant(id)
            toasts.success("Escritório alterado.")
        } catch {
            toasts.error(error)
        }
    }
}

/// Itens visíveis do menu, com as regras do menu do web (plano, perfil e permissões).
enum MenuModel {
    @MainActor
    static func primary(_ me: Me?, badges: Badges) -> [AppSection] {
        guard let me else { return [] }
        let member = me.membership
        var out: [AppSection] = [.workspace]
        if badges.assistantVisible { out.append(.assistant) }
        if me.flag("odsign") { out.append(.signatures) }
        out += [.agenda, .activities, .contacts, .consultations, .matters]
        let financial = member?.can(.financialAccess) == true
        if financial || (member?.can(.honorariesAccess) == true && me.feature("billing")) { out.append(.financial) }
        if financial { out.append(.charges) }
        if me.feature("calculations") { out.append(.calculations) }
        out.append(.documents)
        if me.feature("publications") { out.append(.publications) }
        if me.feature("lawsuitSearch") { out.append(.lawsuitSearch) }
        return out
    }

    static func secondary(_ me: Me?) -> [AppSection] {
        guard let me else { return [] }
        var out: [AppSection] = []
        if me.feature("reports") { out.append(.reports) }
        if me.membership?.can(.adminAccess) == true { out.append(.settings) }
        return out
    }

    @MainActor
    static func count(for section: AppSection, badges: Badges) -> Int {
        switch section {
        case .publications: badges.publicationsReceived
        case .signatures: badges.envelopesUnseen
        default: 0
        }
    }
}
