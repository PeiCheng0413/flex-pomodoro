import SwiftUI
import UserNotifications

@main
struct FlexPomodoroApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @Environment(\.scenePhase) private var scenePhase
    private let model = AppModel.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
        }
        .onChange(of: scenePhase) { _, phase in
            // 回到前景：補做自動結束、把 Live Activity 和通知接回來
            if phase == .active { model.resume() }
            // 進背景：小工具接手顯示，先把最新的熱圖交過去
            if phase == .background { model.syncWidgets() }
        }
    }
}

/// 只用來接通知：前景時也跳出橫幅，按通知上的「開始工作」直接切換狀態。
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        AlertScheduler.registerCategories()
        return true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        if response.actionIdentifier == AlertScheduler.workAction {
            await MainActor.run { AppModel.shared.startWork() }
        }
    }
}
