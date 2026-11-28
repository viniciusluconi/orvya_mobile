import Foundation
import Observation
import SwiftUI

/// Abas principais do app no iPhone.
enum AppTab: String, Hashable, CaseIterable {
    case home, matters, agenda, publications, more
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

/// Navegação central: aba atual e pilha de cada aba; traduz os links da web (usados nos avisos e no push).
@MainActor
@Observable
final class AppRouter {
    var tab: AppTab = .home
    var paths: [AppTab: NavigationPath] = [:]
    /// Rota pedida por notificação/link antes de a sessão abrir.
    var pending: AppRoute?

    func path(for tab: AppTab) -> Binding<NavigationPath> {
        Binding(get: { self.paths[tab] ?? NavigationPath() }, set: { self.paths[tab] = $0 })
    }

    func reset() {
        paths = [:]
        tab = .home
    }

    func push(_ route: AppRoute, on tab: AppTab? = nil) {
        let target = tab ?? self.tab
        self.tab = target
        var p = paths[target] ?? NavigationPath()
        p.append(route)
        paths[target] = p
    }

    func open(url: URL) {
        if let route = Self.route(fromPath: url.path, query: url.query) { push(route, on: Self.tab(for: route)) }
    }

    /// Abre o `link` de um aviso (`/app/matters/{id}?tab=events&movementId=...`).
    func open(link: String) {
        guard let comps = URLComponents(string: link), let route = Self.route(fromPath: comps.path, query: comps.query) else { return }
        push(route, on: Self.tab(for: route))
    }

    static func tab(for route: AppRoute) -> AppTab {
        switch route {
        case .matter: .matters
        case .publication: .publications
        case .activity: .agenda
        default: .more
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
