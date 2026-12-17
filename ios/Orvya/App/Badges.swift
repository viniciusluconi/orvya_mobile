import Observation
import OrvyaKit
import SwiftUI
import UserNotifications

/// Contadores do menu lateral e do sino: notificações não lidas, publicações recebidas a tratar e envelopes com
/// novidade. Relidos a cada 60 s enquanto a sessão do escritório está aberta e na hora em que as telas pedem.
@MainActor
@Observable
final class Badges {
    static let shared = Badges()

    private(set) var alertsUnread = 0
    private(set) var publicationsReceived = 0
    private(set) var envelopesUnseen = 0
    /// Situação do Assistente (Captain) no plano e para a pessoa.
    private(set) var assistantVisible = false
    private(set) var assistantStatus: CaptainStatus?

    @ObservationIgnored private var client: APIClient?
    @ObservationIgnored private var me: Me?
    @ObservationIgnored private var token = UUID()

    /// Laço de atualização da sessão; termina quando outra sessão começa ou a tela principal some.
    func start(client: APIClient, me: Me) async {
        let token = UUID()
        self.token = token
        self.client = client
        self.me = me
        alertsUnread = 0
        publicationsReceived = 0
        envelopesUnseen = 0
        assistantStatus = try? await CaptainService(client: client).status()
        assistantVisible = assistantStatus?.isVisible == true
        while !Task.isCancelled, self.token == token {
            await refresh()
            try? await Task.sleep(for: .seconds(60))
        }
    }

    func stop() {
        token = UUID()
        client = nil
        alertsUnread = 0
        publicationsReceived = 0
        envelopesUnseen = 0
        assistantVisible = false
        assistantStatus = nil
    }

    func refresh() async {
        await refreshAlerts()
        await refreshPublications()
        await refreshEnvelopes()
    }

    func refreshAlerts() async {
        guard let client else { return }
        let token = self.token
        guard let counts = try? await AlertsService(client: client).counts(), token == self.token else { return }
        alertsUnread = counts.unread
        try? await UNUserNotificationCenter.current().setBadgeCount(counts.unread)
    }

    func refreshPublications() async {
        guard let client, let me, me.feature("publications"), me.membership?.can(.publicationsAccess) == true else { return }
        let token = self.token
        guard let counts = try? await PublicationsService(client: client).counts(), token == self.token else { return }
        publicationsReceived = counts.received
    }

    func refreshEnvelopes() async {
        guard let client, let me, me.flag("odsign") else { return }
        let token = self.token
        guard let counts = try? await OdsignService(client: client).counts(), token == self.token else { return }
        envelopesUnseen = counts.unseen
    }
}
