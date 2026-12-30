import SwiftUI
import UserNotifications

@main
struct ClearBiteApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var store = AppStore.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .preferredColorScheme(.dark)
                .tint(CB.pink)
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        Reminders.registerCategories()
        return true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .list])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        let action = response.actionIdentifier
        guard let text = info["checkIn"] as? String, let id = UUID(uuidString: text) else {
            completionHandler()
            return
        }
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                let store = AppStore.shared
                switch action {
                case Reminders.worse: store.answer(id, .worse)
                case Reminders.same: store.answer(id, .same)
                case Reminders.better: store.answer(id, .better)
                default:
                    store.tab = .checkIns
                    store.openCheckIn = id
                }
            }
            completionHandler()
        }
    }
}

struct RootView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        ZStack {
            CB.bg.ignoresSafeArea()
            if store.profile == nil {
                OnboardingFlow()
                    .transition(.opacity)
            } else {
                MainTabs()
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.35), value: store.profile == nil)
    }
}

struct MainTabs: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        @Bindable var store = store
        TabView(selection: $store.tab) {
            ScanTab()
                .tabItem { Label("Scan", systemImage: "barcode.viewfinder") }
                .tag(AppTab.scan)
            HistoryTab()
                .tabItem { Label("History", systemImage: "clock.fill") }
                .tag(AppTab.history)
            CheckInsTab()
                .tabItem { Label("Check-ins", systemImage: "bell.badge.fill") }
                .tag(AppTab.checkIns)
                .badge(store.dueCheckIns.count)
            ProfileTab()
                .tabItem { Label("Profile", systemImage: "person.crop.circle.fill") }
                .tag(AppTab.profile)
        }
    }
}
