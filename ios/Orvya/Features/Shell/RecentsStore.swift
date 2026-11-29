import Foundation
import Observation
import SwiftUI

/// Registros abertos por último (processos, contatos, atividades, publicações, documentos e atendimentos), para a seção
/// Recentes do menu lateral, como as conversas recentes do app do Claude. Ficam só neste iPhone, por pessoa e escritório,
/// e são apagados ao sair da conta.
@MainActor
@Observable
final class RecentsStore {
    static let shared = RecentsStore()
    static let limit = 8
    private static let prefix = "orvya.recents."

    struct Item: Codable, Hashable, Identifiable {
        enum Kind: String, Codable {
            case matter, contact, activity, publication, document, consultation
        }

        let kind: Kind
        let entityId: String
        var title: String
        var date: Date

        var id: String { "\(kind.rawValue):\(entityId)" }

        var route: AppRoute {
            switch kind {
            case .matter: .matter(id: entityId)
            case .contact: .contact(id: entityId)
            case .activity: .activity(id: entityId)
            case .publication: .publication(id: entityId)
            case .document: .document(id: entityId)
            case .consultation: .consultation(id: entityId)
            }
        }

        var icon: SideMenuIcon {
            switch kind {
            case .matter: .symbol("briefcase")
            case .contact: .symbol("person")
            case .activity: .symbol("checklist")
            case .publication: .symbol("newspaper")
            case .document: .symbol("doc")
            case .consultation: .symbol("bubble.left.and.text.bubble.right")
            }
        }
    }

    private(set) var items: [Item] = []
    @ObservationIgnored private var key: String?

    /// Lista da pessoa e do escritório da sessão (cada escritório tem os seus recentes).
    func activate(userId: String, tenantId: String?) {
        let key = Self.prefix + "\(userId).\(tenantId ?? "-")"
        guard key != self.key else { return }
        self.key = key
        if let data = UserDefaults.standard.data(forKey: key), let list = try? JSONDecoder().decode([Item].self, from: data) {
            items = Array(list.prefix(Self.limit))
        } else {
            items = []
        }
    }

    func record(_ kind: Item.Kind, id: String, title: String) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let key, !id.isEmpty, !title.isEmpty else { return }
        if let first = items.first, first.kind == kind, first.entityId == id, first.title == title { return }
        var list = items.filter { !($0.kind == kind && $0.entityId == id) }
        list.insert(Item(kind: kind, entityId: id, title: title, date: Date()), at: 0)
        items = Array(list.prefix(Self.limit))
        if let data = try? JSONEncoder().encode(items) { UserDefaults.standard.set(data, forKey: key) }
    }

    /// Ao sair da conta: apaga os recentes de todas as contas e escritórios deste iPhone.
    func clearAll() {
        let defaults = UserDefaults.standard
        for k in defaults.dictionaryRepresentation().keys where k.hasPrefix(Self.prefix) {
            defaults.removeObject(forKey: k)
        }
        items = []
        key = nil
    }
}

extension View {
    /// Guarda o registro aberto nos Recentes do menu lateral assim que o título carrega.
    @MainActor
    func recordsRecent(_ kind: RecentsStore.Item.Kind, id: String, title: String?) -> some View {
        onChange(of: title, initial: true) { _, value in
            if let value { RecentsStore.shared.record(kind, id: id, title: value) }
        }
    }
}
