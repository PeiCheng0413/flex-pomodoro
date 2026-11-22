import ActivityKit
import AppIntents
import SwiftUI

// App 和 Live Activity extension 共用的檔案（Shared/ 同時屬於兩個 target）。
// extension 裡沒有 Logic/、Data/，所以這裡只放 Live Activity 需要的最小資料。

/// Live Activity 的資料，對應 Android 常駐通知上顯示的內容。
struct TimerActivityAttributes: ActivityAttributes {
    enum Kind: String, Codable, Hashable {
        case working, paused, resting
    }

    struct ContentState: Codable, Hashable {
        var kind: Kind
        var round: Int
        /// 工作中：正計時的起點（系統用 Text(date, style: .timer) 自己跑秒，App 不用每秒更新）。
        var workBase: Date
        /// 暫停中：停住的工作時間「23:15」。
        var pausedText: String
        /// 休息中：倒數的終點。過了這個時間畫面改顯示「超時」。
        var breakEnd: Date
    }

    /// 這次專注的 id，用來判斷要更新還是開新的。
    var sessionId: String
    /// 習慣名稱或「單純計時」。
    var title: String
}

/// Live Activity 上的按鈕可以做的事。Android 通知上刻意沒有「結束」，這裡也沒有。
enum TimerAction: String {
    case pause, resume, rest, work
}

/// Live Activity 按鈕。LiveActivityIntent 的 perform 一定在 App 的行程裡執行（App 沒開時系統會在背景叫醒它），
/// extension 只負責畫按鈕，所以實際動作交給 App 啟動時登記的 handler。
struct TimerActionIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "計時操作"
    static var isDiscoverable = false

    @Parameter(title: "動作")
    var action: String

    init() {}

    init(_ action: TimerAction) {
        self.action = action.rawValue
    }

    func perform() async throws -> some IntentResult {
        if let a = TimerAction(rawValue: action) {
            await TimerActionBridge.perform(a)
        }
        return .result()
    }
}

@MainActor
enum TimerActionBridge {
    static var handler: ((TimerAction) -> Void)?

    static func perform(_ action: TimerAction) {
        handler?(action)
    }
}

/// 四種狀態的固定顏色：白＝工作、灰＝暫停、綠＝休息、紅＝超時（和 Android 的 Theme.kt 相同，深淺色各一組）。
enum StateColor {
    case work, paused, rest, overtime

    var color: Color {
        switch self {
        case .work: return Color(light: 0x1F1F1F, dark: 0xECECEC)
        case .paused: return Color(light: 0x9E9E9E, dark: 0x8A8A8A)
        case .rest: return Color(light: 0x2E7D32, dark: 0x66BB6A)
        case .overtime: return Color(light: 0xC62828, dark: 0xEF5350)
        }
    }

    /// 橫向 OLED 模式：全部壓暗，發光像素少、晚上不刺眼。
    var focusColor: Color {
        switch self {
        case .work: return Color(hex: 0x8C8C8C)
        case .paused: return Color(hex: 0x3F3F3F)
        case .rest: return Color(hex: 0x2F6B45)
        case .overtime: return Color(hex: 0x7A2A2A)
        }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    /// 跟著深淺色自動切換的顏色。
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(Color(hex: dark)) : UIColor(Color(hex: light)) })
    }
}
