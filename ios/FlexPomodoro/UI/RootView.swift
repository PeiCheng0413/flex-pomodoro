import SwiftUI

enum AppTab: Hashable {
    case habits, timer
}

/// 習慣頁裡推進去的頁面。
enum HabitRoute: Hashable {
    case habit(Int)
    case unassigned
}

/// 最外層：底部分頁（習慣／計時），設定從導覽列的齒輪開 sheet。
/// 手機轉橫、又正在專注時，整個畫面換成黑底的橫向專注模式。
struct RootView: View {
    @Environment(AppModel.self) private var model
    // 打開 App 時如果正在專注，直接停在計時頁
    @State private var tab: AppTab = AppModel.shared.snapshot != nil ? .timer : .habits
    @State private var habitPath: [HabitRoute] = []
    @State private var showSettings = false
    @State private var forceFocus = false

    var body: some View {
        @Bindable var model = model
        GeometryReader { geo in
            let landscape = geo.size.width > geo.size.height
            ZStack {
                TabView(selection: $tab) {
                    HabitsView(path: $habitPath, onGoTimer: { tab = .timer }, onSettings: { showSettings = true })
                        .tabItem { Label("習慣", systemImage: "calendar") }
                        .tag(AppTab.habits)
                    TimerView(onSettings: { showSettings = true })
                        .tabItem { Label("計時", systemImage: "timer") }
                        .tag(AppTab.timer)
                }
                if landscape || forceFocus, let s = model.snapshot {
                    FocusView(snapshot: s)
                }
            }
        }
        .overlay { ToastOverlay(toast: model.toast) }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .alert(item: $model.alert) { a in
            Alert(title: Text(a.title), message: Text(a.message), dismissButton: .default(Text("好")))
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: model.actionCount)
        // 冷啟動時 scenePhase 的 onChange 不一定會觸發，開好畫面先把熱圖交給小工具
        .task { model.syncWidgets() }
        #if DEBUG
        .onAppear(perform: openDebugScreen)
        #endif
    }

    #if DEBUG
    /// 只給開發時截圖用：`SIMCTL_CHILD_FLEX_SCREEN=habit:1 xcrun simctl launch …` 直接打開某個畫面。正式版不會編進去。
    private func openDebugScreen() {
        guard let screen = ProcessInfo.processInfo.environment["FLEX_SCREEN"] else { return }
        switch screen {
        case "settings": showSettings = true
        case "focus": forceFocus = true
        case "unassigned": tab = .habits; habitPath = [.unassigned]
        case "timer": tab = .timer
        default:
            if screen.hasPrefix("habit:"), let id = Int(screen.dropFirst(6)) {
                tab = .habits
                habitPath = [.habit(id)]
            }
        }
    }
    #endif
}

/// 畫面上用的「現在時間」：專注進行中每秒更新，平常每分鐘（跨日用）。
struct NowView<Content: View>: View {
    @Environment(AppModel.self) private var model
    @ViewBuilder let content: (Int) -> Content

    var body: some View {
        TimelineView(.periodic(from: .now, by: model.snapshot != nil ? 1 : 60)) { ctx in
            content(Int((ctx.date.timeIntervalSince1970 * 1000).rounded()))
        }
    }
}
