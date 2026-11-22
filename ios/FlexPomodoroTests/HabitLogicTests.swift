import Foundation
import Testing
@testable import FlexPomodoro

/// 從 Android 的 HabitLogicTest.kt 移植。
/// widgetStatusLine 沒有移植：iOS 版暫時沒有熱圖小工具（見 README）。
struct HabitLogicTests {
    let min = 60_000
    let zone = TimeZone(identifier: "Asia/Taipei")!
    let habit = Habit(id: 1, name: "讀書", breakPercent: 20)

    // 2026-10-14 是星期三，這週從 10/12（一）開始
    let today = Day(2026, 10, 14)

    func at(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int) -> Int {
        Day(y, mo, d).startMs(zone: zone) + (h * 60 + mi) * min
    }

    func seg(_ type: SegmentType, _ start: Int, _ end: Int?) -> Segment {
        Segment(sessionId: "s", type: type, round: 1, start: start, end: end)
    }

    func goal(_ from: Day, _ daily: Int, _ weekly: Int) -> HabitGoal {
        HabitGoal(habitId: 1, effectiveFrom: from.epochDay, dailyMinutes: daily, weeklyDays: weekly)
    }

    func progress(_ daily: DailyWork, goals: [HabitGoal]? = nil) -> HabitProgress {
        HabitProgress(habit: habit, goals: GoalHistory(goals ?? [HabitGoal(habitId: 1, effectiveFrom: 0, dailyMinutes: 30, weeklyDays: 3)]), daily: daily, today: today)
    }

    @Test func workAcrossMidnightIsSplitBetweenDays() {
        let daily = dailyWorkMs([
            seg(.work, at(2026, 10, 13, 23, 30), at(2026, 10, 14, 0, 45)),
            seg(.pause, at(2026, 10, 14, 0, 45), at(2026, 10, 14, 1, 0)),
            // 進行中的工作段算到 now
            seg(.work, at(2026, 10, 14, 1, 0), nil),
        ], now: at(2026, 10, 14, 1, 20), zone: zone)
        #expect(daily[Day(2026, 10, 13)] == 30 * min)
        #expect(daily[Day(2026, 10, 14)] == 65 * min)
    }

    @Test func goalInEffectOnEachDay() {
        let change = Day(2026, 10, 1)
        let goals = GoalHistory([goal(Day(epochDay: 0), 30, 5), goal(change, 60, 3)])
        #expect(goals.at(change.plusDays(-1)) == Goal(dailyMinutes: 30, weeklyDays: 5))
        #expect(goals.at(change) == Goal(dailyMinutes: 60, weeklyDays: 3))
        #expect(goals.at(today) == Goal(dailyMinutes: 60, weeklyDays: 3))
        // 比第一筆還早的日子用第一筆
        #expect(GoalHistory([goal(change, 60, 3)]).at(change.plusDays(-10)) == Goal(dailyMinutes: 60, weeklyDays: 3))
    }

    @Test func levelsAreRelativeToDailyGoal() {
        let p = progress([
            today: 30 * min,
            today.plusDays(-1): 15 * min,
            today.plusDays(-2): 14 * min,
        ])
        #expect(p.level(today) == levelDone)
        #expect(p.level(today.plusDays(-1)) == levelHigh)
        #expect(p.level(today.plusDays(-2)) == levelLow)
        #expect(p.level(today.plusDays(-3)) == levelNone)
        #expect(p.done(today))
        #expect(!p.done(today.plusDays(-1)))
    }

    @Test func weeklyTargetCountsDaysNotTotalMinutes() {
        let monday = today.weekStart
        #expect(monday == Day(2026, 10, 12))
        // 一天做 300 分鐘也只算一天
        let p = progress([monday: 300 * min])
        #expect(p.daysDone(monday) == 1)
        #expect(!p.weekMet(monday))
    }

    @Test func streakIgnoresUnfinishedCurrentWeek() {
        let thisWeek = today.weekStart
        func week(_ n: Int) -> Day { thisWeek.plusWeeks(-n) }
        var daily = DailyWork()
        // 上週、上上週各達成 3 天；再前一週只有 2 天
        for n in [1, 2] { for d in 0...2 { daily[week(n).plusDays(d)] = 30 * min } }
        for d in 0...1 { daily[week(3).plusDays(d)] = 30 * min }
        daily[thisWeek] = 30 * min
        let p = progress(daily)
        #expect(p.weekMet(week(1)))
        #expect(!p.weekMet(week(3)))
        #expect(!p.weekMet(thisWeek))
        #expect(p.streakWeeks == 2)

        // 本週也達標就算進去
        var more = daily
        more[thisWeek.plusDays(1)] = 30 * min
        more[thisWeek.plusDays(2)] = 30 * min
        #expect(progress(more).streakWeeks == 3)
    }

    @Test func weekTargetUsesGoalAtEndOfWeek() {
        let thisWeek = today.weekStart
        let lastWeek = thisWeek.plusWeeks(-1)
        // 上週三把每週目標從 5 天改成 2 天：上週以週日生效的 2 天為準
        let goals = [goal(Day(epochDay: 0), 30, 5), goal(lastWeek.plusDays(2), 30, 2)]
        let p = progress([lastWeek: 30 * min, lastWeek.plusDays(1): 30 * min], goals: goals)
        #expect(p.weekTarget(lastWeek) == 2)
        #expect(p.weekMet(lastWeek))
        #expect(p.weekTarget(lastWeek.plusWeeks(-1)) == 5)
    }

    @Test func overviewLevelCountsHabitsDone() {
        let a = progress([today: 30 * min, today.plusDays(-1): 30 * min, today.plusDays(-2): 5 * min])
        var other = habit
        other.id = 2
        let b = HabitProgress(habit: other, goals: GoalHistory([]), daily: [today: 30 * min], today: today)
        let both = [a, b]
        #expect(overviewLevel(both, today) == levelDone)
        #expect(overviewLevel(both, today.plusDays(-1)) == levelHigh)
        #expect(overviewLevel(both, today.plusDays(-2)) == levelLow)
        #expect(overviewLevel(both, today.plusDays(-3)) == levelNone)
    }

    @Test func activeSessionCountsOnlyForItsHabit() throws {
        let start = at(2026, 10, 14, 9, 0)
        let session = Session(id: "s", name: "讀書", breakPercent: 20, startedAt: start, habitId: 1)
        let active = try #require(TimerSnapshot(session: session, segments: [seg(.work, start, nil)]))
        let other = Habit(id: 2, name: "運動", breakPercent: 20)
        let result = buildProgress(
            habits: [habit, other], goalRows: [], endedDaily: [1: [today: 10 * min]],
            markRows: [], active: active, now: start + 25 * min, zone: zone
        )
        #expect(result[0].workMs(today) == 35 * min)
        #expect(result[1].workMs(today) == 0)
    }

    @Test func tapCycleOnlyGoesUp() {
        // 原狀沒做：原狀 → 有做 → 達標 → 原狀
        #expect(nextMark(levelNone, nil) == .partial)
        #expect(nextMark(levelNone, .partial) == .done)
        #expect(nextMark(levelNone, .done) == nil)
        // 計時有做但未達標：原狀 → 達標 → 原狀
        #expect(nextMark(levelLow, nil) == .done)
        #expect(nextMark(levelHigh, nil) == .done)
        #expect(nextMark(levelHigh, .done) == nil)
        // 計時已達標：點了不變
        #expect(nextMark(levelDone, nil) == nil)
        #expect(nextMark(levelDone, .done) == .done)
    }

    @Test func marksRaiseLevelAndCountTowardWeek() {
        let monday = today.weekStart
        let p = HabitProgress(
            habit: habit, goals: GoalHistory([HabitGoal(habitId: 1, effectiveFrom: 0, dailyMinutes: 30, weeklyDays: 3)]),
            daily: [monday: 20 * min, monday.plusDays(1): 40 * min],
            today: today,
            marks: [monday: .done, monday.plusDays(2): .partial]
        )
        // 標記達標：亮深綠、算達成，但不灌分鐘數
        #expect(p.level(monday) == levelDone)
        #expect(p.done(monday))
        #expect(p.workMs(monday) == 20 * min)
        // 標記有做：淺綠、不算達成
        #expect(p.level(monday.plusDays(2)) == levelLow)
        #expect(!p.done(monday.plusDays(2)))
        // 一天手動達標＋一天計時達標＝本週 2 天
        #expect(p.daysDone(monday) == 2)
        #expect(p.markAfterTap(monday.plusDays(2)) == .done)
    }

    @Test func markRowsAreAttachedToTheirHabit() {
        let result = buildProgress(
            habits: [habit, Habit(id: 2, name: "運動", breakPercent: 20)], goalRows: [], endedDaily: [:],
            markRows: [DayMark(habitId: 2, day: today.epochDay, done: true)],
            active: nil, now: at(2026, 10, 14, 12, 0), zone: zone
        )
        #expect(!result[0].done(today))
        #expect(result[1].done(today))
        // 兩個習慣達成一個＝達成部分
        #expect(overviewLevel(result, today) == levelHigh)
    }
}
