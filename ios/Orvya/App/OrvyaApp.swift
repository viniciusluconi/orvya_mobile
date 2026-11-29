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
                // A Commissioner, fonte do web, em todo texto sem fonte própria (os demais usam `.orvya(...)`).
                .font(.orvya(.body))
                .task {
                    push.configure(client: session.client, router: router)
                    session.onSignedIn = { me in
                        router.reset()
                        push.sessionDidStart(me)
                    }
                    session.onSignedOut = {
                        push.sessionWillEnd()
                        RecentsStore.shared.clearAll()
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
