import Foundation
import Observation
import OrvyaKit
import SwiftUI

/// Seções do menu lateral, na ordem e com os nomes do menu do web (AppShell.tsx), mais as da conta (menu do perfil).
enum AppSection: String, Hashable, CaseIterable, Sendable {
    case workspace, assistant, signatures, agenda, activities, contacts, consultations, matters
    case financial, charges, calculations, documents, publications, lawsuitSearch
    case reports, settings
    // Conta (rodapé do menu)
    case profile, plan, support

    var title: String {
        switch self {
        case .workspace: "Início"
        case .assistant: "Assistente"
        case .signatures: "Assinatura digital"
        case .agenda: "Agenda"
        case .activities: "Atividades"
        case .contacts: "Contatos"
        case .consultations: "Atendimentos"
        case .matters: "Processos"
        case .financial: "Financeiro"
        case .charges: "Cobranças"
        case .calculations: "Cálculos"
        case .documents: "Documentos"
        case .publications: "Publicações"
        case .lawsuitSearch: "Monitor de buscas"
        case .reports: "Relatórios"
        case .settings: "Configurações"
        case .profile: "Meu perfil"
        case .plan: "Plano de uso"
        case .support: "Suporte"
        }
    }

    /// Ícones do menu do web (navIcons.ts).
    var icon: OIcon {
        switch self {
        case .workspace: .home
        case .assistant: .captain
        case .signatures: .odsign
        case .agenda: .calendarAlt
        case .activities: .checkSquare
        case .contacts: .user
        case .consultations: .userSound
        case .matters: .folder
        case .financial: .dollarSign
        case .charges: .handHoldingUsd
        case .calculations: .calculator
        case .documents: .fileAlt
        case .publications: .bullhorn
        case .lawsuitSearch: .globe
        case .reports: .analytics
        case .settings: .cog
        case .profile: .circleUser
        case .plan: .creditCard
        case .support: .lifeRing
        }
    }

    /// Identificador dos testes de interface (`menu.<seção>`).
    var identifier: String { "menu.\(rawValue)" }
}

/// O que a conversa nova do Assistente já leva ao abrir: o item citado e um texto inicial (nada é enviado sem a pessoa).
struct AssistantDraft: Hashable, Sendable {
    var mention: CaptainMention?
    var text: String?

    init(mention: CaptainMention? = nil, text: String? = nil) {
        self.mention = mention
        self.text = text
    }

    static func matter(id: String, title: String) -> AssistantDraft { .init(mention: CaptainMention(type: "matter", id: id, label: title)) }
    static func publication(id: String, label: String) -> AssistantDraft { .init(mention: CaptainMention(type: "publication", id: id, label: label)) }
    static func contact(id: String, name: String) -> AssistantDraft { .init(mention: CaptainMention(type: "contact", id: id, label: name)) }
    static func activity(id: String, title: String) -> AssistantDraft { .init(mention: CaptainMention(type: "activity", id: id, label: title)) }
    static func document(id: String, name: String) -> AssistantDraft { .init(mention: CaptainMention(type: "document", id: id, label: name)) }
}

/// Registros abertos por links do Orvya (`/app/...`), notificações, pesquisa e telas internas. Empilham na seção
/// atual (com a seta e o gesto de voltar do iOS).
enum AppRoute: Hashable, Sendable {
    case matter(id: String, tab: String? = nil, movementId: String? = nil)
    case activity(id: String)
    case contact(id: String)
    case consultation(id: String)
    case publication(id: String)
    case document(id: String)
    case charge(id: String)
    case calculation(id: String)
    case financialEntry(id: String)
    case envelope(id: String)
    case lawsuitSearch(id: String)
    /// Conversa do Assistente (existente ou nova, com rascunho).
    case assistantChat(id: String?, draft: AssistantDraft?)
    /// Uma seção inteira empilhada (ex.: Notificações dentro do Início).
    case section(AppSection)
    case alerts
}

/// Folhas abertas por cima de tudo: o "Adicionar" do topo, a pesquisa global e as notificações.
enum AppSheet: Identifiable, Hashable {
    /// O "Adicionar" do topo: sem tipo, a folha de escolha; com tipo, direto o formulário.
    case quickAdd(QuickAddKind?)
    case search
    case alerts

    var id: String {
        switch self {
        case let .quickAdd(kind): "add.\(kind?.rawValue ?? "menu")"
        case .search: "search"
        case .alerts: "alerts"
        }
    }
}

/// Itens do "Adicionar" do cabeçalho do web.
enum QuickAddKind: String, Hashable, CaseIterable, Sendable {
    case matter, lawsuitSearch, consultation, task, event, deadline, hearing, contact

    var title: String {
        switch self {
        case .matter: "Processo manual"
        case .lawsuitSearch: "Processo busca automática"
        case .consultation: "Atendimento"
        case .task: "Tarefa"
        case .event: "Evento"
        case .deadline: "Prazo"
        case .hearing: "Audiência"
        case .contact: "Contato"
        }
    }

    var icon: OIcon {
        switch self {
        case .matter: .folder
        case .lawsuitSearch: .globe
        case .consultation: .userSound
        case .task: .checkSquare
        case .event: .calendar
        case .deadline: .clock
        case .hearing: .gavel
        case .contact: .userPlus
        }
    }

    /// Rótulo curto dos círculos da folha "Adicionar".
    var shortTitle: String {
        switch self {
        case .matter: "Processo"
        case .lawsuitSearch: "Busca automática"
        default: title
        }
    }

    var activityType: ActivityType? {
        switch self {
        case .task: .task
        case .event: .event
        case .deadline: .deadline
        case .hearing: .hearing
        default: nil
        }
    }
}

/// Navegação central: a seção do menu lateral (com a pilha dela), o menu aberto ou fechado, e as folhas globais.
@MainActor
@Observable
final class AppRouter {
    var section: AppSection = .workspace
    var path = NavigationPath()
    var sheet: AppSheet?
    var isMenuOpen = false
    /// O Assistente em tela cheia, aberto pela cápsula do rodapé.
    var isAssistantOpen = false
    /// Rota pedida por notificação/link antes de a sessão abrir.
    var pending: AppRoute?

    func reset() {
        section = .workspace
        path = NavigationPath()
        sheet = nil
        isMenuOpen = false
        isAssistantOpen = false
    }

    /// Toque num item do menu: abre a seção na raiz e fecha o menu.
    func select(_ section: AppSection) {
        if self.section != section || !path.isEmpty {
            self.section = section
            path = NavigationPath()
        }
        withAnimation(.spring(duration: 0.3)) { isMenuOpen = false }
    }

    /// Empilha um registro na seção atual.
    func push(_ route: AppRoute) {
        // Um registro aberto de dentro do Assistente em tela cheia aparece na seção, atrás dele: fecha o Assistente.
        isAssistantOpen = false
        path.append(route)
    }

    /// Links, notificações e pesquisa: fecha a folha aberta e o menu e empilha o destino (ou abre a seção).
    func navigate(to route: AppRoute) {
        sheet = nil
        isMenuOpen = false
        isAssistantOpen = false
        if case let .section(section) = route {
            select(section)
        } else {
            path.append(route)
        }
    }

    func present(_ sheet: AppSheet) {
        isMenuOpen = false
        self.sheet = sheet
    }

    func open(url: URL) {
        if let route = Self.route(fromPath: url.path, query: url.query) { navigate(to: route) }
    }

    /// Abre o `link` de um aviso (`/app/matters/{id}?tab=events&movementId=...`).
    func open(link: String) {
        guard let comps = URLComponents(string: link), let route = Self.route(fromPath: comps.path, query: comps.query) else { return }
        navigate(to: route)
    }

    /// Traduz os caminhos do web (`/app/matters/ID`, `/app/calendar`, `orvya://app/...`) em rotas do app.
    static func route(fromPath path: String, query: String?) -> AppRoute? {
        let parts = path.split(separator: "/").map(String.init)
        let items = URLComponents(string: "x:/?\(query ?? "")")?.queryItems ?? []
        func q(_ name: String) -> String? { items.first { $0.name == name }?.value.flatMap { $0.isEmpty ? nil : $0 } }
        if parts.isEmpty, let id = q("activity") ?? q("activityId") { return .activity(id: id) }
        let rest: [String]
        if let appIndex = parts.firstIndex(of: "app") {
            rest = Array(parts.dropFirst(appIndex + 1))
        } else {
            rest = parts
        }
        guard let first = rest.first else { return .section(.workspace) }
        let id = rest.count > 1 ? rest[1] : nil
        if let activity = q("activityId") ?? q("activity"), first != "matters" || id == nil { return .activity(id: activity) }
        switch first {
        case "workspace": return .section(.workspace)
        case "matters":
            if let id, !["new", "history"].contains(id) { return .matter(id: id, tab: q("tab"), movementId: q("movementId")) }
            return .section(.matters)
        case "activities":
            if let id { return .activity(id: id) }
            return .section(.activities)
        case "agenda", "calendar": return .section(.agenda)
        case "contacts": return id.map { .contact(id: $0) } ?? .section(.contacts)
        case "consultations": return id.map { .consultation(id: $0) } ?? .section(.consultations)
        case "publications": return id.flatMap { $0 == "settings" ? nil : .publication(id: $0) } ?? .section(.publications)
        case "documents": return id.map { .document(id: $0) } ?? .section(.documents)
        case "charges": return id.map { .charge(id: $0) } ?? .section(.charges)
        case "financial", "honoraries": return .section(.financial)
        case "calculos", "calculations": return id.map { .calculation(id: $0) } ?? .section(.calculations)
        case "odsign":
            if id == "envelopes", rest.count > 2 { return .envelope(id: rest[2]) }
            if let id, !["new", "settings", "connect", "envelopes"].contains(id) { return .envelope(id: id) }
            return .section(.signatures)
        case "lawsuit-search": return .section(.lawsuitSearch)
        case "reports", "dashboards": return .section(.reports)
        case "config", "admin", "workflows", "integrations": return .section(.settings)
        case "profile": return .section(.profile)
        case "plan": return .section(.plan)
        case "support": return .section(.support)
        case "alerts": return .alerts
        case "captain", "assistant": return .assistantChat(id: q("chat"), draft: nil)
        default: return nil
        }
    }
}
