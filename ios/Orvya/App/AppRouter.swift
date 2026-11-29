import Foundation
import Observation
import SwiftUI

/// Destinos do menu lateral do escritório (os módulos do menu da web), cada um com a própria pilha.
enum AppDestination: String, Hashable, CaseIterable {
    case home, matters, agenda, publications
    case contacts, consultations, documents, lawsuitSearch, odsign
    case financial, charges, honoraries
    case calculations, aiAnalysis, reports, dashboards
    case admin, plan

    /// Nome do módulo nas rotas `.module(...)`, no `ModuleView` e nos identificadores de teste (`more.<módulo>`).
    var module: String { rawValue }

    init?(module: String) {
        switch module {
        case "workspace": self = .home
        case "activities", "calendar": self = .agenda
        case "lawsuit-search": self = .lawsuitSearch
        case "ai-analysis", "analise-ia": self = .aiAnalysis
        default:
            guard let d = AppDestination(rawValue: module) else { return nil }
            self = d
        }
    }

    var title: String {
        switch self {
        case .home: "Início"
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
        case .aiAnalysis: "Análise com IA"
        case .reports: "Relatórios"
        case .dashboards: "Painéis"
        case .admin: "Configurações"
        case .plan: "Plano de uso"
        }
    }

    /// Ícone do menu (SF Symbol em traço fino); Cálculos usa o desenho próprio do catálogo.
    var icon: SideMenuIcon {
        switch self {
        case .home: .symbol("house")
        case .matters: .symbol("briefcase")
        case .agenda: .symbol("calendar")
        case .publications: .symbol("newspaper")
        case .contacts: .symbol("person.2")
        case .consultations: .symbol("bubble.left.and.text.bubble.right")
        case .documents: .symbol("doc.on.doc")
        case .lawsuitSearch: .symbol("binoculars")
        case .odsign: .symbol("signature")
        case .financial, .honoraries: .symbol("banknote")
        case .charges: .symbol("qrcode")
        case .calculations: .asset("IconCalculator")
        case .aiAnalysis: .symbol("sparkles")
        case .reports: .symbol("chart.bar.doc.horizontal")
        case .dashboards: .symbol("chart.pie")
        case .admin: .symbol("gearshape")
        case .plan: .symbol("gauge.with.dots.needle.33percent")
        }
    }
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
    case aiAnalysis(id: String)
    case invoice(id: String)
    case module(String)
}

/// Navegação central: destino do menu lateral, a pilha desse destino e o menu aberto ou fechado; traduz os links da
/// web (usados nos avisos e no push).
@MainActor
@Observable
final class AppRouter {
    var destination: AppDestination = .home
    var path = NavigationPath()
    var menuOpen = false
    /// Rota pedida por notificação/link antes de a sessão abrir.
    var pending: AppRoute?

    func reset() {
        path = NavigationPath()
        destination = .home
        menuOpen = false
    }

    /// Escolha no menu lateral: abre o destino na raiz (tocar no destino atual volta à raiz dele).
    func select(_ destination: AppDestination) {
        self.destination = destination
        path = NavigationPath()
        menuOpen = false
    }

    /// Empilha a rota no destino atual ou, se informado, no destino pedido (que abre na raiz antes).
    func push(_ route: AppRoute, on target: AppDestination? = nil) {
        if let target, target != destination {
            destination = target
            path = NavigationPath()
        }
        path.append(route)
        menuOpen = false
    }

    /// Abre a rota no destino de origem dela: links, notificações e os Recentes do menu.
    func navigate(to route: AppRoute) {
        if case let .module(name) = route, let d = AppDestination(module: name) {
            select(d)
        } else {
            push(route, on: Self.destination(for: route))
        }
    }

    func open(url: URL) {
        if let route = Self.route(fromPath: url.path, query: url.query) { navigate(to: route) }
    }

    /// Abre o `link` de um aviso (`/app/matters/{id}?tab=events&movementId=...`).
    func open(link: String) {
        guard let comps = URLComponents(string: link), let route = Self.route(fromPath: comps.path, query: comps.query) else { return }
        navigate(to: route)
    }

    static func destination(for route: AppRoute) -> AppDestination? {
        switch route {
        case .matter: .matters
        case .publication: .publications
        case .activity: .agenda
        case .contact: .contacts
        case .document: .documents
        case .consultation: .consultations
        case .charge: .charges
        case .calculation: .calculations
        case .aiAnalysis: .aiAnalysis
        case .invoice: .plan
        case let .module(name): AppDestination(module: name)
        }
    }

    static func route(fromPath path: String, query: String?) -> AppRoute? {
        let parts = path.split(separator: "/").map(String.init)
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
        case "calculations": return id.map { .calculation(id: $0) } ?? .module("calculations")
        case "ai-analysis", "analise-ia": return id.map { .aiAnalysis(id: $0) } ?? .module("aiAnalysis")
        default: return .module(first)
        }
    }
}
