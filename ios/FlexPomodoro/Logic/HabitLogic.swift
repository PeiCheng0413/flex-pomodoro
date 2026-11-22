import Foundation

// 對應 Android 的 habit/HabitLogic.kt：每日工作時間、達成判定、週達標、連續週數、熱圖色階。純邏輯，不碰 UI。

typealias DailyWork = [Day: Int]

/// 工作段依日期切開加總：跨午夜的那一段分給兩天。進行中的段（end = nil）算到 now。
func dailyWorkMs(_ segments: [Segment], now: Int, zone: TimeZone) -> DailyWork {
    var out = DailyWork()
    for g in segments where g.type == .work {
        let end = g.end ?? now
        var from = g.start
        while from < end {
            let day = Day.from(ms: from, zone: zone)
            let to = min(end, day.plusDays(1).startMs(zone: zone))
            out[day, default: 0] += to - from
            from = to
        }
    }
    return out
}

extension Dictionary where Key == Day, Value == Int {
    /// 兩份每日工作時間逐日相加。
    func sumWith(_ other: DailyWork) -> DailyWork {
        other.isEmpty ? self : merging(other, uniquingKeysWith: +)
    }
}

/// 已結束的紀錄依習慣分組算好每日工作時間；key 為 nil 的是未歸類。
func endedDailyByHabit(_ ended: [SessionSummary], zone: TimeZone) -> [Int?: DailyWork] {
    var out: [Int?: DailyWork] = [:]
    for s in ended {
        out[s.session.habitId, default: [:]].merge(dailyWorkMs(s.segments, now: s.end, zone: zone), uniquingKeysWith: +)
    }
    return out
}

struct Goal: Equatable, Hashable {
    var dailyMinutes: Int
    var weeklyDays: Int
    var dailyMs: Int { max(dailyMinutes, 1) * minuteMs }
}

/// 目標變更紀錄：某天的目標＝那天以前最後一次生效的設定；比第一筆還早的日子用第一筆。
struct GoalHistory {
    private let sorted: [HabitGoal]

    init(_ rows: [HabitGoal]) { sorted = rows.sorted { $0.effectiveFrom < $1.effectiveFrom } }

    func at(_ date: Day) -> Goal {
        guard let row = sorted.last(where: { $0.effectiveFrom <= date.epochDay }) ?? sorted.first else {
            return Goal(dailyMinutes: defaultDailyMinutes, weeklyDays: defaultWeeklyDays)
        }
        return Goal(dailyMinutes: row.dailyMinutes, weeklyDays: row.weeklyDays)
    }
}

/// 熱圖的四階：沒做、未滿一半、一半以上但未達標、達標。
let levelNone = 0
let levelLow = 1
let levelHigh = 2
let levelDone = 3

/// 手動標記：有做未達標（淺綠）、達標（深綠）。
enum Mark: Equatable {
    case partial, done
}

/// 點週曆的下一個狀態，只能往上加：計時紀錄是事實，不能被點掉。
/// - 原狀沒做：原狀 → 有做 → 達標 → 原狀
/// - 原狀有做但未達標：原狀 → 達標 → 原狀
/// - 計時已達標：不變
/// 回傳 nil 表示清掉標記、恢復原狀。
func nextMark(_ timedLevel: Int, _ current: Mark?) -> Mark? {
    if timedLevel >= levelDone { return current }
    switch current {
    case nil: return timedLevel == levelNone ? .partial : .done
    case .partial: return .done
    case .done: return nil
    }
}

/// 一個習慣到今天為止的進度。daily 已包含進行中專注的部分；marks 是手動標記。
final class HabitProgress {
    let habit: Habit
    let goals: GoalHistory
    let daily: DailyWork
    let today: Day
    let marks: [Day: Mark]

    init(habit: Habit, goals: GoalHistory, daily: DailyWork, today: Day, marks: [Day: Mark] = [:]) {
        self.habit = habit
        self.goals = goals
        self.daily = daily
        self.today = today
        self.marks = marks
    }

    func workMs(_ date: Day) -> Int { daily[date] ?? 0 }

    func goal(_ date: Day) -> Goal { goals.at(date) }

    func done(_ date: Day) -> Bool { timedLevel(date) == levelDone || marks[date] == .done }

    /// 只看計時紀錄的色階。
    func timedLevel(_ date: Day) -> Int {
        let work = workMs(date)
        let target = goal(date).dailyMs
        if work <= 0 { return levelNone }
        if work >= target { return levelDone }
        if work * 2 >= target { return levelHigh }
        return levelLow
    }

    /// 畫面上的色階：計時紀錄與手動標記取較高的。
    func level(_ date: Day) -> Int {
        let marked: Int
        switch marks[date] {
        case .done: marked = levelDone
        case .partial: marked = levelLow
        case nil: marked = levelNone
        }
        return max(timedLevel(date), marked)
    }

    /// 點週曆後要存的標記。
    func markAfterTap(_ date: Day) -> Mark? { nextMark(timedLevel(date), marks[date]) }

    func daysDone(_ weekStart: Day) -> Int {
        (0..<7).map { weekStart.plusDays($0) }.filter { $0 <= today && done($0) }.count
    }

    /// 一週要達成幾天：以那週最後一天（本週則是今天）生效的目標為準。
    func weekTarget(_ weekStart: Day) -> Int { min(max(goal(min(weekStart.plusDays(6), today)).weeklyDays, 1), 7) }

    func weekMet(_ weekStart: Day) -> Bool { daysDone(weekStart) >= weekTarget(weekStart) }

    /// 連續達標週數。本週還沒達標不算中斷，從上週往回數。
    lazy var streakWeeks: Int = {
        let thisWeek = today.weekStart
        var week = weekMet(thisWeek) ? thisWeek : thisWeek.plusWeeks(-1)
        var count = 0
        while weekMet(week) {
            count += 1
            week = week.plusWeeks(-1)
        }
        return count
    }()

    /// 最早有紀錄的那一天，沒有紀錄就是今天。
    var firstDay: Day { daily.keys.min() ?? today }

    func totalMs(from: Day? = nil) -> Int {
        daily.reduce(0) { sum, entry in
            if let from, entry.key < from { return sum }
            return sum + entry.value
        }
    }
}

/// 總覽熱圖：沒做、有做但沒達成任何習慣、達成部分、全部達成。
func overviewLevel(_ progress: [HabitProgress], _ date: Day) -> Int {
    if progress.isEmpty { return levelNone }
    let done = progress.filter { $0.done(date) }.count
    if done == progress.count { return levelDone }
    if done > 0 { return levelHigh }
    if progress.contains(where: { $0.level(date) > levelNone }) { return levelLow }
    return levelNone
}

/// 組出每個習慣的進度：已結束紀錄的每日時間（先算好、不常變）加上進行中專注到 now 為止的部分。
func buildProgress(
    habits: [Habit],
    goalRows: [HabitGoal],
    endedDaily: [Int?: DailyWork],
    markRows: [DayMark],
    active: TimerSnapshot?,
    now: Int,
    zone: TimeZone
) -> [HabitProgress] {
    let today = Day.from(ms: now, zone: zone)
    let goalsByHabit = Dictionary(grouping: goalRows, by: \.habitId)
    var marksByHabit: [Int: [Day: Mark]] = [:]
    for m in markRows { marksByHabit[m.habitId, default: [:]][Day(epochDay: m.day)] = m.done ? .done : .partial }
    let activeDaily = active.map { dailyWorkMs($0.segments, now: now, zone: zone) } ?? [:]
    return habits.map { h in
        let ended = endedDaily[h.id] ?? [:]
        let daily = active?.session.habitId == h.id ? ended.sumWith(activeDaily) : ended
        return HabitProgress(habit: h, goals: GoalHistory(goalsByHabit[h.id] ?? []), daily: daily, today: today, marks: marksByHabit[h.id] ?? [:])
    }
}

/// 習慣頁與計時頁共用的資料：每個習慣的進度、未歸類紀錄、全部已結束紀錄。
struct HabitBoard {
    /// 全部習慣，包含已封存。
    let all: [HabitProgress]
    /// 已結束的紀錄，新的在前。
    let ended: [SessionSummary]
    let today: Day

    var current: [HabitProgress] { all.filter { !$0.habit.archived } }
    var archived: [HabitProgress] { all.filter { $0.habit.archived } }
    var unassigned: [SessionSummary] { ended.filter { $0.session.habitId == nil } }

    func of(_ habitId: Int) -> HabitProgress? { all.first { $0.habit.id == habitId } }

    func records(_ habitId: Int) -> [SessionSummary] { ended.filter { $0.session.habitId == habitId } }
}
