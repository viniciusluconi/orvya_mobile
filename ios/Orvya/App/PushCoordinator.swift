import Foundation
import Observation
import OrvyaKit
import UIKit
import UserNotifications

/// Push do APNs: pede autorização, registra o token na sessão (`POST /me/devices`) e abre o destino do aviso.
@MainActor
@Observable
final class PushCoordinator: NSObject {
    static let shared = PushCoordinator()

    private(set) var authorization: UNAuthorizationStatus = .notDetermined
    private var service: PushService?
    private var client: APIClient?
    private var currentTenantId: String?
    private weak var router: AppRouter?
    private var deviceToken: String?
    private var registeredForSession = false
    private var sessionAllowsPush = false

    func configure(client: APIClient, router: AppRouter) {
        service = PushService(client: client)
        self.client = client
        self.router = router
        UNUserNotificationCenter.current().delegate = self
        Task { await refreshAuthorization() }
    }

    func refreshAuthorization() async {
        authorization = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    /// A sessão do portal e a impersonação não recebem push (o servidor responde 404). Na primeira sessão do escritório
    /// o app pede a permissão uma vez, para que todo aviso da área de notificações chegue também como push; depois disso,
    /// ligar ou desligar fica em Meu perfil › Notificações (e nos Ajustes do iPhone).
    func sessionDidStart(_ me: Me) {
        registeredForSession = false
        currentTenantId = me.tenant?.id
        // A equipe da plataforma também recebe push sem escritório (mensagens novas do Atendimento).
        sessionAllowsPush = !me.isPortal && me.impersonation == nil && (me.tenant != nil || me.user.isPlatformStaff)
        guard sessionAllowsPush, !AppEnvironment.shared.isUITesting else { return }
        Task {
            await refreshAuthorization()
            if authorization == .authorized || authorization == .provisional {
                UIApplication.shared.registerForRemoteNotifications()
            } else if authorization == .notDetermined, !UserDefaults.standard.bool(forKey: Self.askedKey) {
                UserDefaults.standard.set(true, forKey: Self.askedKey)
                _ = await requestAuthorization()
            }
        }
    }

    private static let askedKey = "push.authorizationAsked"

    /// Pedido da permissão: automático uma vez no primeiro acesso ao escritório, ou por Meu perfil › Notificações no celular.
    func requestAuthorization() async -> Bool {
        let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])) ?? false
        await refreshAuthorization()
        if granted { UIApplication.shared.registerForRemoteNotifications() }
        return granted
    }

    func didRegister(deviceToken data: Data) {
        let token = PushService.hexToken(data)
        deviceToken = token
        guard sessionAllowsPush, let service else { return }
        Task {
            do {
                try await service.register(token: token, environment: Self.environment, appVersion: AppEnvironment.appVersion)
                registeredForSession = true
            } catch {
                registeredForSession = false
            }
        }
    }

    /// No logout o servidor também remove os aparelhos da sessão; aqui a remoção é explícita enquanto a sessão vale.
    func sessionWillEnd() {
        guard registeredForSession, let token = deviceToken, let service else { return }
        registeredForSession = false
        Task { try? await service.unregister(token: token) }
        UNUserNotificationCenter.current().setBadgeCount(0)
    }

    /// Ambiente do APNs pelo perfil de provisionamento: build de desenvolvimento usa o sandbox.
    static var environment: PushService.Environment {
        #if DEBUG
        return .sandbox
        #else
        return .production
        #endif
    }

    fileprivate func refreshBadge() async {
        await AlertsBadge.shared.refresh()
        // Publicações capturadas chegam como aviso: o contador da aba acompanha.
        await PublicationsBadge.shared.refresh()
    }

    fileprivate func handle(userInfo: [AnyHashable: Any]) {
        let payload = PushPayload(userInfo: userInfo)
        // Tocar no push conta como abrir o aviso, como na área de notificações (só no escritório da sessão atual).
        if let alertId = payload.alertId, let client, payload.tenantId == nil || payload.tenantId == currentTenantId {
            Task {
                _ = try? await AlertsService(client: client).markRead(id: alertId)
                await AlertsBadge.shared.refresh()
            }
        }
        if let conversationId = payload.supportConversationId {
            // Mensagem do Atendimento: abre a conversa (sem aviso a marcar como lido).
            if SupportChatPresence.openConversationId != conversationId { router?.navigate(to: .supportConversation(id: conversationId)) }
        } else if let link = payload.link, let comps = URLComponents(string: link), AppRouter.route(fromPath: comps.path, query: comps.query) != nil {
            router?.open(link: link)
        } else if let matterId = payload.movementMatterId {
            router?.navigate(to: .matter(id: matterId, tab: "events"))
        } else {
            router?.navigate(to: .module("alerts"))
        }
    }
}

extension PushCoordinator: UNUserNotificationCenterDelegate {
    /// Com o app aberto o aviso também aparece como banner, e o contador da aba Notificações é atualizado na hora.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        // Mensagem do Atendimento com a própria conversa aberta: ela já aparece na tela, sem banner.
        let conversationId = notification.request.content.userInfo["supportConversationId"] as? String
        if let conversationId, await SupportChatPresence.isOpen(conversationId) { return [] }
        if conversationId != nil { return [.banner, .list, .sound] }
        await refreshBadge()
        return [.banner, .list, .sound, .badge]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        let box = UserInfoBox(info)
        await MainActor.run { self.handle(userInfo: box.value) }
    }
}

/// O `userInfo` do push só tem valores de plist (Sendable na prática).
private struct UserInfoBox: @unchecked Sendable {
    let value: [AnyHashable: Any]
    init(_ v: [AnyHashable: Any]) { value = v }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        MainActor.assumeIsolated { PushCoordinator.shared.didRegister(deviceToken: deviceToken) }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {}
}

/// Conversa do Atendimento aberta na tela (o push dela não mostra banner nem reabre a conversa).
@MainActor
enum SupportChatPresence {
    static var openConversationId: String?

    static func isOpen(_ id: String) -> Bool { openConversationId == id }
}
