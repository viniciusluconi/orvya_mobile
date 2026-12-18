import Foundation
import Observation
import SwiftUI

/// Abas do escritório no iPhone: Agenda (a de abertura), Processos, Publicações e o Assistente. Os demais módulos abrem
/// pelo menu lateral (que saiu da barra em 18/12/2026, pedido do dono do produto), em folha sobre as abas. O Início saiu
/// do app em 29/11/2026 (decisão do dono do produto). As Notificações ficam no menu lateral desde 11/12/2026.
enum AppTab: String, Hashable, CaseIterable {
    case agenda, matters, publications, alerts
    /// O Assistente dentro da cápsula, só com o Assistente liberado. Não é uma aba de verdade: o toque abre o chat em tela
    /// inteira e nunca fica selecionado.
    case captain

    var title: String {
        switch self {
        case .agenda: "Agenda"
        case .matters: "Processos"
        case .publications: "Publicações"
        case .alerts: "Notificações"
        case .captain: "Assistente"
        }
    }

    var systemImage: String {
        switch self {
        case .agenda: "calendar"
        case .matters: "folder"
        case .publications: "doc.text"
        case .alerts: "bell"
        // Sem uso na barra (o ícone é a marca do Assistente, CaptainTabIcon); fica para listas que mostrem as abas.
        case .captain: "bubble.left.and.text.bubble.right"
        }
    }
}

/// Módulos do escritório (os do menu da web): Agenda, Processos e Publicações têm aba; os demais ficam no menu lateral.
enum AppDestination: String, Hashable, CaseIterable {
    case matters, agenda, publications
    case contacts, consultations, documents, lawsuitSearch, odsign
    case financial, charges, honoraries
    case calculations, reports, dashboards
    case admin, plan

    /// Nome do módulo nas rotas `.module(...)`, no `ModuleView` e nos identificadores de teste (`more.<módulo>`).
    var module: String { rawValue }

    init?(module: String) {
        switch module {
        // A Área de trabalho (Início) saiu do app: os links dela abrem a Agenda.
        case "workspace", "activities", "calendar": self = .agenda
        case "lawsuit-search": self = .lawsuitSearch
        default:
            guard let d = AppDestination(rawValue: module) else { return nil }
            self = d
        }
    }

    var title: String {
        switch self {
        case .matters: "Processos"
        case .agenda: "Agenda"
        case .publications: "Publicações"
        case .contacts: "Contatos"
        case .consultations: "Atendimentos"
        case .documents: "Documentos"
        case .lawsuitSearch: "Monitor de buscas"
        case .odsign: "Assinaturas eletrônicas"
        case .financial: "Financeiro"
        case .charges: "Cobranças"
        case .honoraries: "Honorários e despesas"
        case .calculations: "Cálculos"
        case .reports: "Relatórios"
        case .dashboards: "Painéis"
        case .admin: "Configurações"
        case .plan: "Plano de uso"
        }
    }

    /// Ícone da linha do Menu; Cálculos usa o desenho próprio do catálogo.
    var icon: MenuIcon {
        switch self {
        case .matters: .symbol("folder")
        case .agenda: .symbol("calendar")
        case .publications: .symbol("doc.text")
        case .contacts: .symbol("person.2")
        case .consultations: .symbol("bubble.left.and.text.bubble.right")
        case .documents: .symbol("doc.on.doc")
        case .lawsuitSearch: .symbol("binoculars")
        case .odsign: .symbol("signature")
        case .financial, .honoraries: .symbol("dollarsign")
        case .charges: .symbol("qrcode")
        case .calculations: .asset("IconCalculator")
        case .reports: .symbol("chart.bar.doc.horizontal")
        case .dashboards: .symbol("chart.line.uptrend.xyaxis")
        case .admin: .symbol("gearshape")
        case .plan: .symbol("gauge.with.dots.needle.33percent")
        }
    }

    /// Aba que mostra o módulo (os demais abrem em folha).
    var tab: AppTab? {
        switch self {
        case .agenda: .agenda
        case .matters: .matters
        case .publications: .publications
        default: nil
        }
    }
}

/// Ícone de uma linha do Menu: SF Symbol ou desenho do catálogo (renderizado como modelo, na cor do rótulo).
enum MenuIcon: Hashable {
    case symbol(String)
    case asset(String)
    /// A marca do Assistente (CaptainMark), no azul do Assistente.
    case captain
}

/// Destinos navegáveis a partir de links do Orvya (`/app/...`), notificações e telas internas.
enum AppRoute: Hashable {
    case matter(id: String, tab: String? = nil, movementId: String? = nil)
    case activity(id: String)
    case contact(id: String)
    case publication(id: String)
    case document(id: String)
    case consultation(id: String)
    case charge(id: String)
    case calculation(id: String)
    case invoice(id: String)
    /// Conversa do Atendimento do Super Admin (push de mensagem nova e link `/superadmin/support?conversation=`).
    case supportConversation(id: String)
    /// Chat do Assistente (o emblema da barra inferior e "Perguntar ao Assistente" nos detalhes), com o rascunho do item.
    case captain(CaptainDraft?)
    case module(String)

    /// Rotas que abrem em tela inteira, e não em folha: a conversa do Atendimento e o Assistente.
    var opensFullScreen: Bool {
        switch self {
        case .supportConversation, .captain: true
        default: false
        }
    }
}

/// Folha aberta sobre as abas (um módulo do Menu ou um registro), com a própria pilha.
struct RouteSheet: Identifiable, Hashable {
    let id = UUID()
    let route: AppRoute
}

/// Como uma rota abre a partir da tela atual: nas raízes das abas, em folha (o detalhe do Astrea sobe sobre as abas);
/// dentro de uma folha, empilhada nela.
enum RoutePresentation {
    case sheet, push
    /// Tela empilhada por `NavigationLink` com destino (fora do caminho do roteador, ex.: o detalhe da publicação aberto
    /// pela lista): ali o `NavigationLink(value:)` não empilha nada, então os links abrem a rota pelo destino.
    case pushView
}

extension EnvironmentValues {
    @Entry var routePresentation: RoutePresentation = .sheet
}

/// Navegação central, no padrão do Astrea: a aba atual com a pilha de cada aba e, por cima, a folha da rota aberta
/// (módulos do Menu, registros, links e notificações) com a pilha dela. Traduz os links da web.
@MainActor
@Observable
final class AppRouter {
    var tab: AppTab = .agenda
    var paths: [AppTab: NavigationPath] = [:]
    /// Abas mostradas para a pessoa (Publicações só com o recurso no plano e a permissão); um módulo sem aba visível abre
    /// em folha.
    var availableTabs: Set<AppTab> = Set(AppTab.allCases)
    var sheet: RouteSheet?
    /// A Pesquisa global, que abre em tela inteira (decisão do dono do produto em 30/11/2026), com a mesma pilha das
    /// folhas (`sheetPath`); nunca fica aberta junto com uma folha.
    var fullScreen: RouteSheet?
    var sheetPath = NavigationPath()
    /// Rota em tela inteira à espera de a folha aberta terminar de fechar (`sheetDismissed()`): fechar a folha e abrir a
    /// tela inteira na mesma transação pode ser descartado pelo SwiftUI.
    private var pendingFullScreen: AppRoute?
    /// Rota pedida por notificação/link antes de a sessão abrir.
    var pending: AppRoute?
    /// Menu lateral aberto (desliza da esquerda, como o do app do ChatGPT). Abrir qualquer rota o fecha.
    var isMenuOpen = false

    /// A aba atual está na raiz (sem telas empilhadas) e nada abre por cima: só então o arrasto da borda abre o menu
    /// lateral, sem disputar com o voltar do sistema.
    var canOpenMenu: Bool {
        sheet == nil && fullScreen == nil && (paths[tab]?.isEmpty ?? true)
    }

    func path(for tab: AppTab) -> Binding<NavigationPath> {
        Binding(get: { self.paths[tab] ?? NavigationPath() }, set: { self.paths[tab] = $0 })
    }

    func reset() {
        paths = [:]
        tab = .agenda
        isMenuOpen = false
        sheet = nil
        fullScreen = nil
        pendingFullScreen = nil
        sheetPath = NavigationPath()
    }

    /// Toque numa aba: tocar na aba atual volta à raiz dela.
    func select(_ tab: AppTab) {
        isMenuOpen = false
        if self.tab == tab { paths[tab] = NavigationPath() }
        self.tab = tab
    }

    /// Abre a rota em folha sobre as abas; um módulo com aba (Agenda, Processos, Publicações, Notificações) abre a aba.
    func present(_ route: AppRoute) {
        isMenuOpen = false
        if case let .module(name) = route, let tab = Self.tab(forModule: name), availableTabs.contains(tab) {
            sheet = nil
            fullScreen = nil
            paths[tab] = NavigationPath()
            self.tab = tab
            return
        }
        // Com uma apresentação aberta, a rota entra na pilha dela: fechar uma e abrir a outra na mesma transação (folha e
        // tela inteira saem do mesmo lugar) pode ser descartado pelo SwiftUI.
        if case .module("search") = route {
            if sheet != nil {
                sheetPath.append(route)
            } else {
                sheetPath = NavigationPath()
                fullScreen = RouteSheet(route: route)
            }
        } else if case .captain = route, sheet != nil {
            // "Perguntar ao Assistente" no detalhe aberto em folha: o chat entra na pilha dela, e o detalhe continua atrás.
            sheetPath.append(route)
        } else if route.opensFullScreen, fullScreen == nil {
            // O Atendimento abre em tela inteira (pedido do dono do produto em 05/12/2026); com uma folha aberta, ela
            // fecha antes e a conversa sobe quando ela terminar de sair.
            if sheet != nil {
                pendingFullScreen = route
                sheet = nil
            } else {
                sheetPath = NavigationPath()
                fullScreen = RouteSheet(route: route)
            }
        } else if fullScreen != nil {
            sheetPath.append(route)
        } else {
            sheetPath = NavigationPath()
            sheet = RouteSheet(route: route)
        }
    }

    /// A folha terminou de fechar (`onDismiss`): abre a tela inteira que esperava por ela.
    func sheetDismissed() {
        guard let route = pendingFullScreen else { return }
        pendingFullScreen = nil
        sheetPath = NavigationPath()
        fullScreen = RouteSheet(route: route)
    }

    /// Empilha a rota na folha (ou na Pesquisa em tela inteira) aberta; sem nenhuma, abre a rota em folha.
    func push(_ route: AppRoute) {
        if sheet != nil || fullScreen != nil {
            sheetPath.append(route)
        } else {
            present(route)
        }
    }

    /// Links e notificações: a rota abre em folha (ou na aba do módulo).
    func navigate(to route: AppRoute) {
        present(route)
    }

    func open(url: URL) {
        if let route = Self.route(fromPath: url.path, query: url.query) { navigate(to: route) }
    }

    /// Abre o `link` de um aviso (`/app/matters/{id}?tab=events&movementId=...`).
    func open(link: String) {
        guard let comps = URLComponents(string: link), let route = Self.route(fromPath: comps.path, query: comps.query) else { return }
        navigate(to: route)
    }

    /// Aba de um módulo (`matters`, `agenda`, `alerts`...); os demais módulos não têm aba.
    static func tab(forModule name: String) -> AppTab? {
        if name == "alerts" { return .alerts }
        return AppDestination(module: name)?.tab
    }

    static func route(fromPath path: String, query: String?) -> AppRoute? {
        let parts = path.split(separator: "/").map(String.init)
        // Links das respostas do Assistente para atividades ("?activity=ID", relativo à página aberta).
        if parts.isEmpty, let id = URLComponents(string: "x:/?\(query ?? "")")?.queryItems?.first(where: { $0.name == "activity" || $0.name == "activityId" })?.value, !id.isEmpty {
            return .activity(id: id)
        }
        // Super Admin no iPhone: só o Atendimento tem destino próprio; as demais páginas abrem o painel de consulta.
        if parts.first == "superadmin" {
            let items = URLComponents(string: "x:/?\(query ?? "")")?.queryItems ?? []
            if parts.count > 1, parts[1] == "support" {
                if let id = items.first(where: { $0.name == "conversation" })?.value, !id.isEmpty { return .supportConversation(id: id) }
                return .module("superadminSupport")
            }
            return .module("superadmin")
        }
        guard let appIndex = parts.firstIndex(of: "app") ?? (parts.first == "matters" ? -1 : nil) else { return nil }
        let rest = Array(parts.dropFirst(appIndex + 1))
        let items = URLComponents(string: "x:/?\(query ?? "")")?.queryItems ?? []
        func q(_ name: String) -> String? { items.first { $0.name == name }?.value }
        guard let first = rest.first else { return nil }
        // Fora do app do iPhone: listas de tarefas, workflows e integrações (decisão do dono do produto, 28/11/2026).
        if ["workflows", "integrations"].contains(first) { return nil }
        if first == "workspace", (q("activityId") ?? q("activity")) == nil { return nil }
        let id = rest.count > 1 ? rest[1] : nil
        switch first {
        case "matters":
            if let id, id != "new", id != "history" {
                return .matter(id: id, tab: q("tab"), movementId: q("movementId"))
            }
            if let activity = q("activityId") { return .activity(id: activity) }
            return .module("matters")
        case "activities", "agenda", "calendar", "workspace":
            if let a = q("activityId") ?? q("activity") { return .activity(id: a) }
            if first == "activities", let id { return .activity(id: id) }
            return .module(first)
        case "contacts": return id.map { .contact(id: $0) } ?? .module("contacts")
        case "publications": return id.flatMap { $0 == "settings" ? nil : .publication(id: $0) } ?? .module("publications")
        case "documents": return id.map { .document(id: $0) } ?? .module("documents")
        case "consultations": return id.map { .consultation(id: $0) } ?? .module("consultations")
        case "charges": return id.map { .charge(id: $0) } ?? .module("charges")
        // "/app/calculos" é o caminho do web; as subpáginas que não são um cálculo abrem a lista.
        case "calculations", "calculos":
            let pages: Set = ["atualizacao", "novo", "new", "meus", "rgps"]
            if let id, !pages.contains(id) { return .calculation(id: id) }
            return .module("calculations")
        case "captain": return .captain(nil)
        default: return .module(first)
        }
    }
}
