import SwiftUI
import OrvyaKit

@main
struct OrvyaApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var session: SessionStore
    @State private var router = AppRouter()
    @State private var push = PushCoordinator.shared
    @State private var toasts = ToastCenter()

    init() {
        let env = AppEnvironment.shared
        _session = State(initialValue: SessionStore(client: env.client))
        OChrome.configure()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session)
                .environment(router)
                .environment(push)
                .environment(toasts)
                .tint(Color.oPrimary)
                .font(.oBody)
                .task {
                    push.configure(client: session.client, router: router)
                    session.onSignedIn = { me in
                        router.reset()
                        MembersCache.shared.reset()
                        push.sessionDidStart(me)
                    }
                    session.onSignedOut = {
                        push.sessionWillEnd()
                        Badges.shared.stop()
                        MembersCache.shared.reset()
                        // Restos dos antigos Recentes do menu, que guardavam títulos de registros neste iPhone.
                        let defaults = UserDefaults.standard
                        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("orvya.recents.") {
                            defaults.removeObject(forKey: key)
                        }
                    }
                    #if DEBUG
                    if AppEnvironment.shared.isUITesting, ProcessInfo.processInfo.arguments.contains("-ui-layout-preview") {
                        session.openLayoutPreview()
                        return
                    }
                    #endif
                    await session.start()
                }
                .onOpenURL { url in router.open(url: url) }
        }
    }
}
