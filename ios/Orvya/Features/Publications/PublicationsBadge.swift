import Observation
import OrvyaKit
import SwiftUI

/// Contador da aba Publicações na barra inferior: as publicações recebidas a tratar (`RECEIVED` de
/// `GET /publications/counts`), o mesmo número do menu do web. Consulta a cada 5 min enquanto a aba existe (o mesmo
/// intervalo do web) e acompanha a própria tela de Publicações, que atualiza o número sempre que recarrega os contadores.
@MainActor
@Observable
final class PublicationsBadge {
    static let shared = PublicationsBadge()

    var received = 0
    @ObservationIgnored private var client: APIClient?
    @ObservationIgnored private var token = UUID()

    func start(client: APIClient) async {
        let token = UUID()
        self.token = token
        self.client = client
        received = 0
        while !Task.isCancelled, self.token == token {
            await refresh()
            try? await Task.sleep(for: .seconds(300))
        }
        if self.token == token {
            self.client = nil
            received = 0
        }
    }

    /// Atualização imediata (depois de tratar publicações ou ao voltar ao app).
    func refresh() async {
        guard let client else { return }
        let token = self.token
        guard let counts = try? await PublicationsService(client: client).counts(), token == self.token else { return }
        received = counts.received
    }

    /// Número já consultado pela tela de Publicações.
    func update(_ counts: PublicationCounts) {
        guard client != nil else { return }
        received = counts.received
    }
}
