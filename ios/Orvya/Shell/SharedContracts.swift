import Foundation
import Observation
import OrvyaKit

/// Registro a que uma atividade nova já nasce ligada (aberta pelo processo, contato, atendimento, publicação ou pela
/// agenda num dia escolhido). Usado pelo "Adicionar" e pelos detalhes de vários módulos.
struct ActivityFormContext: Hashable, Sendable {
    var matterId: String?
    var matterTitle: String?
    var contactId: String?
    var contactName: String?
    var consultationId: String?
    var consultationTitle: String?
    var publicationId: String?
    /// Dia sugerido (a agenda abre o formulário no dia tocado).
    var date: Date?

    init(matterId: String? = nil, matterTitle: String? = nil, contactId: String? = nil, contactName: String? = nil,
         consultationId: String? = nil, consultationTitle: String? = nil, publicationId: String? = nil, date: Date? = nil) {
        self.matterId = matterId
        self.matterTitle = matterTitle
        self.contactId = contactId
        self.contactName = contactName
        self.consultationId = consultationId
        self.consultationTitle = consultationTitle
        self.publicationId = publicationId
        self.date = date
    }
}

/// Avisa as listas abertas que um registro mudou em outra tela (salvar num formulário aberto pelo "Adicionar",
/// excluir no detalhe). As listas observam `ChangeFeed.shared.version(for:)` e recarregam.
@MainActor
@Observable
final class ChangeFeed {
    static let shared = ChangeFeed()

    enum Kind: String, Sendable {
        case matters, activities, contacts, consultations, documents, publications, financial, charges, calculations
        case envelopes, lawsuitSearches, alerts, settings, profile
    }

    private var versions: [Kind: Int] = [:]

    func version(for kind: Kind) -> Int { versions[kind, default: 0] }

    func bump(_ kind: Kind) { versions[kind, default: 0] += 1 }
}
