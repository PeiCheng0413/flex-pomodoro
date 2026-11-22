import Foundation
import UserNotifications

/// 休息結束、超時提醒、自動結束的本地通知，對應 Android 的 TimerEngine（AlarmManager）＋Notifications。
///
/// iOS 的 App 在背景不能跑程式，所以不是「時間到了再發」，而是每次狀態改變時把之後會發生的事一次排好：
/// 休息結束一則、之後每 5 分鐘一則超時、自動結束一則。狀態再變就全部取消重排。
enum AlertScheduler {
    static let workAction = "WORK"
    static let breakCategory = "BREAK"
    private static let prefix = "flex."

    static func registerCategories() {
        let work = UNNotificationAction(identifier: workAction, title: "開始工作", options: [])
        let category = UNNotificationCategory(identifier: breakCategory, actions: [work], intentIdentifiers: [])
        UNUserNotificationCenter.current().setNotificationCategories([category])
    }

    static func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    /// 要排的通知（拆出來是為了測試）。
    struct Plan: Equatable {
        let id: String
        let at: Int
        let title: String
        let body: String
        let workButton: Bool
    }

    /// 依目前狀態算出之後要發的通知。autoEnd 是自動結束時的紀錄摘要（會被丟掉的太短紀錄則為 nil）。
    static func plan(_ s: TimerSnapshot, now: Int, thresholdMs: Int, autoEnd: SessionSummary?) -> [Plan] {
        var out: [Plan] = []
        let trigger = s.autoEndTriggerAt(thresholdMs)
        if s.phase == .resting {
            if s.breakEndAt > now {
                out.append(Plan(id: "break-end", at: s.breakEndAt, title: "休息結束", body: "準備開始下一輪工作", workButton: true))
            }
            // 超時後每 5 分鐘一則，排到自動結束為止（iOS 最多只能排 64 則）
            var k = max(1, (now - s.breakEndAt) / overtimePingMs + 1)
            while out.count < 50 {
                let at = s.breakEndAt + k * overtimePingMs
                if let trigger, at >= trigger { break }
                out.append(Plan(id: "overtime-\(k)", at: at, title: "已超時 \(k * overtimePingMs / minuteMs) 分鐘", body: "休息時間已經結束", workButton: true))
                k += 1
            }
        }
        if let trigger, let autoEnd {
            out.append(Plan(id: "auto-end", at: trigger, title: "已自動結束",
                            body: "\(sessionTitle(autoEnd.session.name))：本次工作 \(formatDurationWords(autoEnd.workMs))", workButton: false))
        }
        return out
    }

    static func reschedule(_ plans: [Plan], now: Int) {
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { pending in
            center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix(prefix) })
            for p in plans {
                let content = UNMutableNotificationContent()
                content.title = p.title
                content.body = p.body
                content.sound = .default
                if p.workButton { content.categoryIdentifier = breakCategory }
                let seconds = max(1, Double(p.at - now) / 1000)
                let trigger = UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false)
                center.add(UNNotificationRequest(identifier: prefix + p.id, content: content, trigger: trigger))
            }
        }
        // 不在休息了：已經跳出來的休息／超時通知收掉（同 Android 的 cancelAlert）
        if !plans.contains(where: \.workButton) {
            center.getDeliveredNotifications { delivered in
                let ids = delivered.map(\.request.identifier).filter { $0.hasPrefix(prefix + "break-end") || $0.hasPrefix(prefix + "overtime") }
                center.removeDeliveredNotifications(withIdentifiers: ids)
            }
        }
    }

    /// 自動結束後 App 才打開時補發（排好的那則可能已經發過，用同一個 id 只會留一則）。
    static func showAutoEnded(_ summary: SessionSummary) {
        let content = UNMutableNotificationContent()
        content.title = "已自動結束"
        content.body = "\(sessionTitle(summary.session.name))：本次工作 \(formatDurationWords(summary.workMs))"
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: prefix + "auto-end", content: content, trigger: nil))
    }
}
