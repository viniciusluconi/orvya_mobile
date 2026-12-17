import OrvyaKit
import SwiftUI

/// Meu perfil (`/app/profile/:tab` do web): o cartão da pessoa e as abas do web como linhas — Identificação,
/// Notificações, Agenda, Segurança e Privacidade —, mais sair e excluir a conta (exigência da App Store).
struct ProfileScreen: View {
    @Environment(SessionStore.self) private var session
    @State private var showOab = false
    @State private var confirmLogout = false

    init() {}

    var body: some View {
        let me = session.me
        AcctScroll {
            ProfHeaderCard()
            if OnboardingOabGate.pending(session) {
                Button { showOab = true } label: {
                    HStack(spacing: OSpace.md) {
                        IconView(.gavel, size: 20).foregroundStyle(Color.oTextMuted)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Buscar meus processos pela OAB").font(.oHeadline).foregroundStyle(Color.oText)
                            Text("Informe sua OAB e o Orvya traz os processos em que você atua, já monitorados.")
                                .font(.oFootnote).foregroundStyle(Color.oTextMuted).multilineTextAlignment(.leading)
                        }
                        Spacer(minLength: 0)
                        OChevron()
                    }
                    .oCard(padding: OSpace.md)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("profile.welcomeOab")
            }
            Text("Conta").font(.oFootnote).foregroundStyle(Color.oTextMuted).accessibilityAddTraits(.isHeader).padding(.top, OSpace.xs)
            ORowGroup {
                AcctNavLink("Identificação", subtitle: "Nome, apelido, foto, e-mail e celular", icon: .circleUser,
                            identifier: "profile.identification") { ProfIdentificationScreen() }
                ODivider()
                AcctNavLink("Notificações", subtitle: "E-mail, área de notificações e celular", icon: .bell,
                            identifier: "profile.notifications") { ProfNotificationsScreen() }
                ODivider()
                AcctNavLink("Agenda", subtitle: "Fuso horário e agenda no seu calendário", icon: .calendarAlt,
                            value: ProfCalendarScreen.timeZoneShort(me?.preferences?.timezone),
                            identifier: "profile.calendar") { ProfCalendarScreen() }
                ODivider()
                AcctNavLink("Segurança", subtitle: "Senha, sessões, Apple, Google e Face ID", icon: .lock,
                            identifier: "profile.security") { ProfSecurityScreen() }
                ODivider()
                AcctNavLink("Privacidade", subtitle: "Medição de anúncios", icon: .shieldCheck,
                            identifier: "profile.privacy") { ProfPrivacyScreen() }
            }
            ORowGroup {
                Button { confirmLogout = true } label: {
                    AcctRowLabel(title: "Sair", icon: .signOut, tint: .oDanger, showsChevron: false)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("profile.logout")
                ODivider()
                NavigationLink { AccountDeletionScreen() } label: {
                    AcctRowLabel(title: "Excluir minha conta", icon: .userTimes, tint: .oDanger)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("profile.deleteAccount")
            }
            Text("Orvya para iPhone \(AppEnvironment.appVersion)")
                .font(.oCaption)
                .foregroundStyle(Color.oTextSubtle)
                .frame(maxWidth: .infinity)
                .padding(.top, OSpace.sm)
        }
        .refreshable { await session.refresh() }
        .accessibilityIdentifier("profile.screen")
        .sheet(isPresented: $showOab) { OnboardingOabSheet() }
        .confirmationDialog("Sair do Orvya?", isPresented: $confirmLogout, titleVisibility: .visible) {
            Button("Sair", role: .destructive) { Task { await session.logout() } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Você precisará entrar de novo neste iPhone.")
        }
    }
}

/// Cartão da pessoa no topo de Meu perfil.
private struct ProfHeaderCard: View {
    @Environment(SessionStore.self) private var session

    var body: some View {
        let me = session.me
        HStack(spacing: OSpace.lg) {
            AcctAvatar(name: me?.user.name ?? "", hasPhoto: me?.user.hasPhoto == true, size: 60)
            VStack(alignment: .leading, spacing: 4) {
                Text(me?.user.displayName ?? "")
                    .font(.oTitle)
                    .foregroundStyle(Color.oText)
                    .lineLimit(2)
                Text(me?.user.email ?? "")
                    .font(.oSubheadline)
                    .foregroundStyle(Color.oTextMuted)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let office = me?.tenant?.name {
                    HStack(spacing: 4) {
                        IconView(.building, size: 12).foregroundStyle(Color.oTextMuted)
                        Text(office).font(.oFootnote).foregroundStyle(Color.oTextMuted).lineLimit(1)
                    }
                }
                badges
            }
            Spacer(minLength: 0)
        }
        .oCard()
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var badges: some View {
        if let member = session.member {
            HStack(spacing: 6) {
                OBadge(member.profile.label, tone: .neutral)
                if member.isAdmin { OBadge("Admin", tone: .primary) }
            }
            .padding(.top, 2)
        }
    }
}
