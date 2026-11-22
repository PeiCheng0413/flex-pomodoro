import ActivityKit
import Foundation

/// 專注進行中的 Live Activity（鎖定畫面＋動態島），對應 Android 的前景服務常駐通知。
/// 計時由系統依 ContentState 裡的時間點自己跑，只有狀態切換時才更新。
@MainActor
enum LiveActivityController {
    static func sync(_ s: TimerSnapshot?, title: String, now: Int) {
        let activities = Activity<TimerActivityAttributes>.activities
        guard let s else {
            for a in activities { Task { await a.end(nil, dismissalPolicy: .immediate) } }
            return
        }
        let state = contentState(s, now: now)
        // 休息中：過了休息終點就算「過期」，畫面改顯示超時（App 在背景時沒辦法剛好在那一刻更新）
        let stale = s.phase == .resting ? date(s.breakEndAt) : nil
        let content = ActivityContent(state: state, staleDate: stale)

        for a in activities where a.attributes.sessionId != s.session.id {
            Task { await a.end(nil, dismissalPolicy: .immediate) }
        }
        if let current = activities.first(where: { $0.attributes.sessionId == s.session.id }) {
            Task { await current.update(content) }
        } else if ActivityAuthorizationInfo().areActivitiesEnabled {
            _ = try? Activity.request(attributes: TimerActivityAttributes(sessionId: s.session.id, title: title), content: content)
        }
    }

    static func contentState(_ s: TimerSnapshot, now: Int) -> TimerActivityAttributes.ContentState {
        let kind: TimerActivityAttributes.Kind
        switch s.phase {
        case .working: kind = .working
        case .paused: kind = .paused
        case .resting: kind = .resting
        }
        return .init(kind: kind, round: s.round, workBase: date(s.workBase), pausedText: formatDuration(s.workMs(now)), breakEnd: date(s.breakEndAt))
    }

    private static func date(_ ms: Int) -> Date { Date(timeIntervalSince1970: Double(ms) / 1000) }
}
