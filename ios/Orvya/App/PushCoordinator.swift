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
    private weak var router: AppRouter?
    private var deviceToken: String?
    private var registeredForSession = false
    private var sessionAllowsPush = false

    func configure(client: APIClient, router: AppRouter) {
        service = PushService(client: client)
        self.router = router
        UNUserNotificationCenter.current().delegate = self
        Task { await refreshAuthorization() }
    }

    func refreshAuthorization() async {
        authorization = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    /// A sessão do portal e a impersonação não recebem push (o servidor responde 404).
    func sessionDidStart(_ me: Me) {
        registeredForSession = false
        sessionAllowsPush = !me.isPortal && me.impersonation == nil && me.tenant != nil
        guard sessionAllowsPush, !AppEnvironment.shared.isUITesting else { return }
        Task {
            await refreshAuthorization()
            if authorization == .authorized || authorization == .provisional {
                UIApplication.shared.registerForRemoteNotifications()
            }
        }
    }

    /// Pedido explícito (Meu perfil › Notificações no celular), nunca no primeiro acesso sem contexto.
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

    fileprivate func handle(userInfo: [AnyHashable: Any]) {
        let payload = PushPayload(userInfo: userInfo)
        if let link = payload.link {
            router?.open(link: link)
        } else if let matterId = payload.movementMatterId {
            router?.push(.matter(id: matterId, tab: "events"), on: .matters)
        } else {
            router?.push(.module("alerts"), on: .home)
        }
    }
}

extension PushCoordinator: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound, .badge]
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
