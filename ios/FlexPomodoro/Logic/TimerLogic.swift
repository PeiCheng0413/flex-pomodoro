import Foundation

// 對應 Android 的 timer/TimerLogic.kt，規則一字不改。

enum Phase: String, Codable, Hashable, Sendable {
    case working, paused, resting
}

let minuteMs = 60_000
let overtimePingMs = 5 * minuteMs

/// 休息額度＝工作時間 × 百分比，無條件進位到秒。
func breakAllowance(_ workMs: Int, _ breakPercent: Int) -> Int {
    guard workMs > 0, breakPercent > 0 else { return 0 }
    return (workMs * breakPercent + 99_999) / 100_000 * 1000
}

/// 進行中專注在某個時間點的狀態。所有時間都是 epoch 毫秒。
struct TimerSnapshot: Equatable {
    let session: Session
    let segments: [Segment]
    let current: Segment
    let phase: Phase
    let round: Int
    /// 這一輪已經結束的工作段加總。
    private let closedWorkMs: Int

    /// 沒有進行中的那一段時回傳 nil。
    init?(session: Session, segments: [Segment]) {
        guard let current = segments.last(where: { $0.end == nil }) else { return nil }
        self.session = session
        self.segments = segments
        self.current = current
        switch current.type {
        case .work: phase = .working
        case .pause: phase = .paused
        case .rest: phase = .resting
        }
        round = current.round
        closedWorkMs = segments
            .filter { $0.type == .work && $0.round == current.round && $0.end != nil }
            .reduce(0) { $0 + ($1.end! - $1.start) }
    }

    /// 這一輪的工作時間（不含暫停）。休息中則是上一段工作的總長。
    func workMs(_ now: Int) -> Int {
        phase == .working ? closedWorkMs + (now - current.start) : closedWorkMs
    }

    /// 工作中正計時的起點（Live Activity 用這個時間點讓系統自己跑秒）。
    var workBase: Int { current.start - closedWorkMs }

    var breakEndAt: Int { current.start + current.allowanceMs }

    /// 休息剩餘時間，負數代表超時。
    func breakRemainingMs(_ now: Int) -> Int { breakEndAt - now }

    func nextAllowanceMs(_ now: Int) -> Int { breakAllowance(workMs(now), session.breakPercent) }

    /// 會觸發自動結束的時間點；工作中不會自動結束。
    func autoEndTriggerAt(_ thresholdMs: Int) -> Int? { autoEndCutAt().map { $0 + thresholdMs } }

    /// 自動結束時，紀錄要回推到的時間點：暫停開始或超時開始的那一刻。
    func autoEndCutAt() -> Int? {
        switch phase {
        case .working: return nil
        case .paused: return current.start
        case .resting: return breakEndAt
        }
    }
}

/// 已結束專注的統計摘要。
struct SessionSummary: Equatable, Identifiable {
    let session: Session
    let segments: [Segment]
    let end: Int
    let workMs: Int
    let pauseMs: Int
    let breakMs: Int
    let overtimeMs: Int
    let rounds: Int

    var id: String { session.id }

    init(session: Session, segments: [Segment]) {
        self.session = session
        self.segments = segments
        let end = session.endedAt ?? segments.map { $0.end ?? $0.start }.max() ?? session.startedAt
        self.end = end
        func duration(_ g: Segment) -> Int { (g.end ?? end) - g.start }
        func total(_ type: SegmentType) -> Int { segments.filter { $0.type == type }.reduce(0) { $0 + duration($1) } }
        workMs = total(.work)
        pauseMs = total(.pause)
        breakMs = total(.rest)
        overtimeMs = segments.filter { $0.type == .rest }.reduce(0) { $0 + max(0, duration($1) - $1.allowanceMs) }
        rounds = Set(segments.filter { $0.type == .work }.map(\.round)).count
    }
}
