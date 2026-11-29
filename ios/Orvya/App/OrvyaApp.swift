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
        OrvyaChrome.configure()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session)
                .environment(router)
                .environment(push)
                .environment(toasts)
                .tint(Color.brandPrimary)
                .task {
                    push.configure(client: session.client, router: router)
                    session.onSignedIn = { me in
                        router.reset()
                        push.sessionDidStart(me)
                    }
                    session.onSignedOut = {
                        push.sessionWillEnd()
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
