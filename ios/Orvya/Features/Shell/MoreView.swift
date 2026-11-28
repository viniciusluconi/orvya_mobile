import OrvyaKit
import SwiftUI

/// Os demais módulos do escritório, conforme permissões e plano (como o menu lateral da web).
struct MoreView: View {
    @Environment(SessionStore.self) private var session

    var body: some View {
        let me = session.me
        let member = me?.membership
        List {
            Section {
                NavigationLink(value: AppRoute.module("profile")) {
                    HStack(spacing: 12) {
                        AvatarView(name: me?.user.name ?? "", size: 44)
                        VStack(alignment: .leading) {
                            Text(me?.user.name ?? "").font(.headline)
                            Text(me?.tenant?.name ?? "").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
                .accessibilityIdentifier("more.profile")
                if (me?.memberships.count ?? 0) > 1 {
                    NavigationLink(value: AppRoute.module("switchTenant")) { Label("Trocar de escritório", systemImage: "arrow.left.arrow.right") }
                }
            }
            Section("Escritório") {
                item("Área de trabalho e listas", "tray.full", "workspace")
                item("Contatos", "person.2", "contacts")
                item("Atendimentos", "bubble.left.and.text.bubble.right", "consultations")
                item("Documentos", "doc.on.doc", "documents")
                if me?.feature("publications") == true, member?.can(.publicationsAccess) == true { item("Publicações", "newspaper", "publications") }
                if me?.feature("lawsuitSearch") == true { item("Monitor de buscas", "magnifyingglass", "lawsuitSearch") }
                if me?.feature("odsign") == true { item("Assinaturas eletrônicas", "signature", "odsign") }
                item("Pesquisa", "text.magnifyingglass", "search")
            }
            if member?.can(.financialAccess) == true || (member?.can(.honorariesAccess) == true && me?.feature("billing") == true) {
                Section("Financeiro") {
                    if member?.can(.financialAccess) == true {
                        item("Financeiro", "banknote", "financial")
                        item("Cobranças", "qrcode", "charges")
                    } else {
                        item("Honorários e despesas", "banknote", "honoraries")
                    }
                }
            }
            Section("Ferramentas") {
                if me?.feature("calculations") == true { item("Cálculos", "function", "calculations") }
                if me?.feature("aiAnalysis") == true { item("Análise com IA", "sparkles", "aiAnalysis") }
                if me?.feature("reports") == true { item("Relatórios", "chart.bar.doc.horizontal", "reports") }
                item("Painéis", "chart.pie", "dashboards")
                if me?.feature("workflows") == true { item("Fluxos de trabalho", "arrow.triangle.branch", "workflows") }
            }
            if member?.can(.adminAccess) == true {
                Section("Administração") {
                    item("Configurações", "gearshape", "admin")
                    item("Integrações", "puzzlepiece.extension", "integrations")
                }
            }
            if member?.can(.planManage) == true {
                Section { item("Plano de uso", "gauge.with.dots.needle.33percent", "plan") }
            }
            if me?.user.isPlatformStaff == true {
                Section("Plataforma") { item("Super Admin", "shield.lefthalf.filled", "superadmin") }
            }
            Section {
                item("Ajuda e suporte", "questionmark.circle", "support")
                Button(role: .destructive) { Task { await session.logout() } } label: {
                    DestructiveLabel("Sair", systemImage: "rectangle.portrait.and.arrow.right")
                }
                .accessibilityIdentifier("more.logout")
            }
        }
        .navigationTitle("Mais")
    }

    private func item(_ title: String, _ icon: String, _ module: String) -> some View {
        NavigationLink(value: AppRoute.module(module)) { Label(title, systemImage: icon) }
            .accessibilityIdentifier("more.\(module)")
    }
}
