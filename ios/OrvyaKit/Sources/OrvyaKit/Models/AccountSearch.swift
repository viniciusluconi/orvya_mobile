import Foundation

// Pesquisa global (`GET /search`, `backend/app/Modules/Search/SearchService`).

public enum GlobalSearchType: String, Sendable, CaseIterable, Identifiable, Codable {
    case all, task, deadline, hearing, event, lawsuit, `case`, appeal, incident, consultation, contact

    public var id: String { rawValue }

    /// Abas da página de resultados do web.
    public var label: String {
        switch self {
        case .all: "Todos"
        case .task: "Tarefas"
        case .deadline: "Prazos"
        case .hearing: "Audiências"
        case .event: "Eventos"
        case .lawsuit: "Judiciais"
        case .case: "Extrajudiciais"
        case .appeal: "Recursos"
        case .incident: "Desdobramentos"
        case .consultation: "Atendimentos"
        case .contact: "Contatos"
        }
    }
}

/// Resultado da busca: `link` é a rota da SPA (`/app/matters/{id}`, `/app/workspace?activity={id}`…).
public struct GlobalSearchResult: Codable, Sendable, Equatable, Identifiable, Hashable {
    public let id: String
    public let title: String
    public let type: String
    public let typeLabel: String
    public let subtitle: String?
    public let link: String

    public init(id: String, title: String, type: String, typeLabel: String, subtitle: String?, link: String) {
        self.id = id
        self.title = title
        self.type = type
        self.typeLabel = typeLabel
        self.subtitle = subtitle
        self.link = link
    }

    /// O mesmo id pode aparecer em tipos diferentes (processo e instância).
    public var key: String { "\(type):\(id)" }
    public var searchType: GlobalSearchType? { GlobalSearchType(rawValue: type) }
}

public enum GlobalSearchRules {
    /// Número da ficha do processo ("123", "#12", "ficha nº 7"), como `parseMatterRecordNumber`.
    public static func recordNumber(_ value: String) -> Int? {
        let t = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let re = try? NSRegularExpression(pattern: #"^(?:ficha\s*(?:n[º°o.]?\s*)?)?#?\s*(\d{1,4})$"#, options: [.caseInsensitive]),
              let m = re.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)), let r = Range(m.range(at: 1), in: t), let n = Int(t[r]) else { return nil }
        return n > 0 && n <= 9999 ? n : nil
    }

    /// Mínimo de 2 caracteres ou o número da ficha.
    public static func canSearch(_ q: String) -> Bool {
        let t = q.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.count >= 2 || recordNumber(t) != nil
    }

    /// Itens recentes (até 5, sem repetir), como `recentSearches.ts`; guardados por usuário e escritório.
    public static func remember(_ item: GlobalSearchResult, in list: [GlobalSearchResult]) -> [GlobalSearchResult] {
        var seen = Set<String>()
        return ([item] + list).filter { r in
            guard r.link.hasPrefix("/app/"), !r.title.trimmingCharacters(in: .whitespaces).isEmpty, !seen.contains(r.key) else { return false }
            seen.insert(r.key)
            return true
        }.prefix(5).map { $0 }
    }

    public static func recentsKey(userId: String, tenantId: String?) -> String {
        "orvya.recent-items.\(userId).\(tenantId ?? "-")"
    }
}
