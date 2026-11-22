import Testing
@testable import FlexPomodoro

/// 從 Android 的 TimerLogicTest.kt 移植。
struct TimerLogicTests {
    let sec = 1000
    var min: Int { 60 * sec }
    let session = Session(id: "s", name: "讀書", breakPercent: 20, startedAt: 0)

    func seg(_ type: SegmentType, _ round: Int, _ start: Int, _ end: Int?, allowance: Int = 0) -> Segment {
        Segment(sessionId: "s", type: type, round: round, start: start, end: end, allowanceMs: allowance)
    }

    @Test func allowanceRoundsUpToWholeSecond() {
        // 7:23 的 20% = 88.6 秒 → 89 秒
        #expect(breakAllowance(7 * min + 23 * sec, 20) == 89 * sec)
        #expect(breakAllowance(50 * min, 20) == 10 * min)
        #expect(breakAllowance(1, 20) == 1 * sec)
        #expect(breakAllowance(0, 20) == 0)
        #expect(breakAllowance(45 * min, 33) == 891 * sec) // 45 分鐘的 33% = 14:51
        #expect(breakAllowance(100 * min, 5) == 5 * min)
        #expect(breakAllowance(100 * min, 50) == 50 * min)
    }

    @Test func pausedTimeIsNotWork() throws {
        let s = try #require(TimerSnapshot(session: session, segments: [
            seg(.work, 1, 0, 10 * min),
            seg(.pause, 1, 10 * min, 18 * min),
            seg(.work, 1, 18 * min, nil),
        ]))
        #expect(s.phase == .working)
        #expect(s.workMs(23 * min) == 15 * min)
        #expect(s.nextAllowanceMs(23 * min) == 3 * min)
        // 正計時起點：現在 - 工作時間
        #expect(s.workBase == 23 * min - 15 * min)
    }

    @Test func breakCountsDownAndGoesNegative() throws {
        let s = try #require(TimerSnapshot(session: session, segments: [
            seg(.work, 1, 0, 50 * min),
            seg(.rest, 1, 50 * min, nil, allowance: 10 * min),
        ]))
        #expect(s.breakRemainingMs(56 * min) == 4 * min)
        #expect(s.breakRemainingMs(63 * min) == -3 * min)
        #expect(formatCountdown(s.breakRemainingMs(63 * min)) == "-03:00")
        #expect(formatCountdown(s.breakRemainingMs(56 * min)) == "04:00")
        #expect(formatCountdown(1) == "00:01")
    }

    @Test func autoEndCutsBackToOvertimeStart() throws {
        let threshold = 60 * min
        let breaking = try #require(TimerSnapshot(session: session, segments: [
            seg(.work, 1, 0, 50 * min),
            seg(.rest, 1, 50 * min, nil, allowance: 10 * min),
        ]))
        #expect(breaking.autoEndCutAt() == 60 * min)
        #expect(breaking.autoEndTriggerAt(threshold) == 120 * min)

        let paused = try #require(TimerSnapshot(session: session, segments: [
            seg(.work, 1, 0, 20 * min),
            seg(.pause, 1, 20 * min, nil),
        ]))
        #expect(paused.autoEndCutAt() == 20 * min)

        let working = try #require(TimerSnapshot(session: session, segments: [seg(.work, 1, 0, nil)]))
        #expect(working.autoEndTriggerAt(threshold) == nil)
    }

    @Test func summaryCountsOvertimeAndRounds() {
        var ended = session
        ended.endedAt = 100 * min
        let summary = SessionSummary(session: ended, segments: [
            seg(.work, 1, 0, 40 * min),
            seg(.pause, 1, 40 * min, 45 * min),
            seg(.work, 1, 45 * min, 50 * min),
            seg(.rest, 1, 50 * min, 63 * min, allowance: 9 * min),
            seg(.work, 2, 63 * min, 93 * min),
            seg(.rest, 2, 93 * min, 100 * min, allowance: 6 * min),
        ])
        #expect(summary.workMs == 75 * min)
        #expect(summary.pauseMs == 5 * min)
        #expect(summary.overtimeMs == 5 * min) // 4 + 1
        #expect(summary.rounds == 2)
    }

    // 以下是 iOS 版加的：格式化與日期換算

    @Test func durationWords() {
        #expect(formatDurationWords(135 * min) == "2 小時 15 分")
        #expect(formatDurationWords(120 * min) == "2 小時")
        #expect(formatDurationWords(8 * min) == "8 分")
        #expect(formatDurationWords(42 * sec) == "42 秒")
        #expect(formatDurationWords(0) == "0 分")
        #expect(formatDuration(3723 * sec) == "1:02:03")
    }

    @Test func epochDayMatchesKotlin() {
        // LocalDate.of(2026, 10, 14).toEpochDay() == 20740
        #expect(Day(2026, 10, 14).epochDay == 20740)
        #expect(Day(1970, 1, 1).epochDay == 0)
        #expect(Day(epochDay: 20740).description == "2026-10-14")
        #expect(Day(2026, 10, 14).weekday == 3) // 星期三
        #expect(Day(2024, 2, 29).plusDays(1) == Day(2024, 3, 1))
        #expect(YearMonth(year: 2026, month: 2).lastDay == Day(2026, 2, 28))
        #expect(Day(iso: "2026-10-14") == Day(2026, 10, 14))
        #expect(formatDate(Day(2026, 10, 5)) == "10/5（週一）")
    }
}
