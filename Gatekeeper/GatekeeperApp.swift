import SwiftUI
import UserNotifications

@main
struct GatekeeperApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var model: AppModel
    @State private var store = Store.shared

    init() {
        OkieFonts.register()
        Screenshots.prepareStorage()
        let model = AppModel.shared
        Screenshots.apply(to: model)
        _model = State(initialValue: model)
    }

    @ViewBuilder private var root: some View {
        #if DEBUG
        if let scene = OkieScenes.current {
            OkieScenes.view(scene)
        } else {
            ContentView()
        }
        #else
        ContentView()
        #endif
    }

    var body: some Scene {
        WindowGroup {
            root
                .environment(model)
                .environment(store)
                .tint(.okBlue)
                .task { await store.start() }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        model.refresh()
                        Task { await store.refresh() }
                    }
                }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        PleadNotifications.registerCategories()
        PleadNotifications.installSounds()
        return true
    }

    // A case typed or dictated into the banner arrives here with the app in the
    // background: hear it without opening Gatekeeper.
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        if response.actionIdentifier == PleadNotifications.replyAction,
           let reply = response as? UNTextInputNotificationResponse {
            await BackgroundJudge.handle(reply: reply.userText, userInfo: info)
            return
        }
        // Tapping the banner itself opens the plead screen for that app.
        await MainActor.run {
            let model = AppModel.shared
            if response.actionIdentifier == UNNotificationDefaultActionIdentifier,
               let string = info[PleadNotifications.tokenKey] as? String,
               let token = SharedState.token(from: string) {
                let saved = SharedState.pendingRequest
                let request = AccessRequest(token: token, createdAt: .now,
                                            transcript: saved?.token == token ? saved?.transcript : nil)
                SharedState.pendingRequest = request
                model.pending = request
            }
            model.refresh()
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        await MainActor.run { AppModel.shared.refresh() }
        return [.banner, .sound, .list]
    }
}
