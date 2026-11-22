import Foundation

/// 整個 App 的資料，對應 Android Room 的五張表。整份存成一個 JSON 檔（見 Store.swift）。
///
/// Android 的 SessionRepository（狀態切換）與 HabitRepository（習慣、目標、標記）在這裡寫成 mutating 方法：
/// 值型別、時間由外面傳進來，所以不用模擬器就能測試。
struct Database: Codable, Equatable {
    /// 存檔格式版本（iOS 內部用，和匯出檔的 version 無關）。
    var version = 1
    var habits: [Habit] = []
    var goals: [HabitGoal] = []
    var marks: [DayMark] = []
    var sessions: [Session] = []
    var segments: [Segment] = []
    /// 自動遞增的 id（對應 Room 的 autoGenerate）。
    var nextHabitId = 1
    var nextSegmentId = 1

    /// 第一次打開 App：預設三個習慣，目標每天 30 分、每週 5 天。
    static func initial() -> Database {
        var db = Database()
        for name in ["讀書", "運動", "工作"] {
            _ = db.createHabit(name: name, breakPercent: 20, goal: Goal(dailyMinutes: defaultDailyMinutes, weeklyDays: defaultWeeklyDays))
        }
        return db
    }
}

// MARK: - 專注（SessionRepository）

extension Database {
    var activeSession: Session? { sessions.first { $0.endedAt == nil } }

    /// 某次專注的所有段落，依開始時間排序（同 Room 的 ORDER BY start, id）。
    func segments(of sessionId: String) -> [Segment] {
        segments.filter { $0.sessionId == sessionId }.sorted { ($0.start, $0.id) < ($1.start, $1.id) }
    }

    func snapshot() -> TimerSnapshot? {
        guard let s = activeSession else { return nil }
        return TimerSnapshot(session: s, segments: segments(of: s.id))
    }

    /// 已結束的紀錄，新的在前。
    func endedSummaries() -> [SessionSummary] {
        let bySession = Dictionary(grouping: segments, by: \.sessionId)
        return sessions.filter { $0.endedAt != nil }
            .sorted { $0.startedAt > $1.startedAt }
            .map { s in SessionSummary(session: s, segments: (bySession[s.id] ?? []).sorted { ($0.start, $0.id) < ($1.start, $1.id) }) }
    }

    /// 開始一次專注。habit 為 nil 是單純計時，紀錄會先放在「未歸類」。
    mutating func start(habit: Habit?, breakPercent: Int, now: Int, id: String = UUID().uuidString.lowercased()) {
        guard activeSession == nil else { return }
        sessions.append(Session(id: id, name: habit?.name ?? "", breakPercent: breakPercent, startedAt: now, habitId: habit?.id))
        open(id, .work, round: 1, now: now)
    }

    mutating func pause(now: Int) {
        transition(from: [.working]) { db, s in
            db.close(s, now)
            db.open(s.session.id, .pause, round: s.round, now: now)
        }
    }

    mutating func resume(now: Int) {
        transition(from: [.paused]) { db, s in
            db.close(s, now)
            db.open(s.session.id, .work, round: s.round, now: now)
        }
    }

    mutating func takeBreak(now: Int) {
        transition(from: [.working, .paused]) { db, s in
            let allowance = breakAllowance(s.workMs(now), s.session.breakPercent)
            db.close(s, now)
            db.open(s.session.id, .rest, round: s.round, now: now, allowance: allowance)
        }
    }

    mutating func startWork(now: Int) {
        transition(from: [.resting]) { db, s in
            db.close(s, now)
            db.open(s.session.id, .work, round: s.round + 1, now: now)
        }
    }

    /// 工作 ↔ 暫停（橫向單擊）。
    mutating func togglePause(now: Int) {
        switch snapshot()?.phase {
        case .working: pause(now: now)
        case .paused: resume(now: now)
        default: break
        }
    }

    /// 進入休息／回到工作（橫向長按）。
    mutating func toggleBreak(now: Int) {
        switch snapshot()?.phase {
        case .working, .paused: takeBreak(now: now)
        case .resting: startWork(now: now)
        case nil: break
        }
    }

    @discardableResult
    mutating func end(now: Int) -> SessionSummary? {
        guard let s = snapshot() else { return nil }
        return finish(s, at: now, auto: false)
    }

    /// 暫停或休息超時超過門檻就自動結束，紀錄回推到暫停／超時開始的那一刻。
    /// 回傳被自動結束的專注摘要，沒有結束則回傳 nil。
    mutating func checkAutoEnd(now: Int, thresholdMinutes: Int) -> SessionSummary? {
        guard let s = snapshot(), let trigger = s.autoEndTriggerAt(thresholdMinutes * minuteMs), now >= trigger else { return nil }
        return finish(s, at: s.autoEndCutAt()!, auto: true)
    }

    private mutating func finish(_ s: TimerSnapshot, at: Int, auto: Bool) -> SessionSummary? {
        updateSegment(s.current.id) { $0.end = at }
        guard let i = sessions.firstIndex(where: { $0.id == s.session.id }) else { return nil }
        sessions[i].endedAt = at
        sessions[i].autoEnded = auto
        let summary = SessionSummary(session: sessions[i], segments: segments(of: s.session.id))
        // 不到一秒的專注（例如誤按開始）不留紀錄
        if summary.workMs < 1000 {
            deleteSession(s.session.id)
            return nil
        }
        return summary
    }

    /// 把紀錄移到某個習慣，nil 表示改回未歸類。
    mutating func assign(_ sessionId: String, to habitId: Int?) {
        if let i = sessions.firstIndex(where: { $0.id == sessionId }) { sessions[i].habitId = habitId }
    }

    mutating func deleteSession(_ id: String) {
        segments.removeAll { $0.sessionId == id }
        sessions.removeAll { $0.id == id }
    }

    private mutating func transition(from: Set<Phase>, _ block: (inout Database, TimerSnapshot) -> Void) {
        guard let s = snapshot(), from.contains(s.phase) else { return }
        block(&self, s)
    }

    private mutating func close(_ s: TimerSnapshot, _ now: Int) {
        updateSegment(s.current.id) { $0.end = max(now, s.current.start) }
    }

    private mutating func open(_ sessionId: String, _ type: SegmentType, round: Int, now: Int, allowance: Int = 0) {
        segments.append(Segment(id: nextSegmentId, sessionId: sessionId, type: type, round: round, start: now, allowanceMs: allowance))
        nextSegmentId += 1
    }

    private mutating func updateSegment(_ id: Int, _ change: (inout Segment) -> Void) {
        if let i = segments.firstIndex(where: { $0.id == id }) { change(&segments[i]) }
    }
}

// MARK: - 習慣（HabitRepository）

extension Database {
    func habit(_ id: Int) -> Habit? { habits.first { $0.id == id } }

    func goalHistory(_ habitId: Int) -> GoalHistory { GoalHistory(goals.filter { $0.habitId == habitId }) }

    /// 新增習慣，目標從最早的日子就生效。同名已存在時回傳 nil。
    mutating func createHabit(name: String, breakPercent: Int, goal: Goal, archived: Bool = false) -> Habit? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !habits.contains(where: { $0.name == trimmed }) else { return nil }
        let habit = Habit(id: nextHabitId, name: trimmed, breakPercent: breakPercent, archived: archived)
        nextHabitId += 1
        habits.append(habit)
        upsertGoal(HabitGoal(habitId: habit.id, effectiveFrom: 0, dailyMinutes: goal.dailyMinutes, weeklyDays: goal.weeklyDays))
        return habit
    }

    /// 儲存習慣設定。目標有變時，預設從今天起生效、過去照舊；applyToPast 則整段歷史都改用新目標。
    /// 名稱和別的習慣重複時不儲存，回傳 false。
    mutating func updateHabit(_ habit: Habit, goal: Goal, applyToPast: Bool, today: Day) -> Bool {
        var named = habit
        named.name = habit.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let clash = habits.first(where: { $0.name == named.name }), clash.id != named.id { return false }
        guard let i = habits.firstIndex(where: { $0.id == named.id }) else { return false }
        habits[i] = named
        if applyToPast {
            goals.removeAll { $0.habitId == named.id }
            upsertGoal(HabitGoal(habitId: named.id, effectiveFrom: 0, dailyMinutes: goal.dailyMinutes, weeklyDays: goal.weeklyDays))
        } else if goalHistory(named.id).at(today) != goal {
            upsertGoal(HabitGoal(habitId: named.id, effectiveFrom: today.epochDay, dailyMinutes: goal.dailyMinutes, weeklyDays: goal.weeklyDays))
        }
        return true
    }

    mutating func setArchived(_ habitId: Int, _ archived: Bool) {
        if let i = habits.firstIndex(where: { $0.id == habitId }) { habits[i].archived = archived }
    }

    /// 把 from 的紀錄全部併進 into，然後移除已經空掉的 from。
    mutating func merge(from: Int, into: Int) {
        guard from != into else { return }
        for i in sessions.indices where sessions[i].habitId == from { sessions[i].habitId = into }
        // 手動標記也搬過去，同一天兩邊都有時取較高的
        let targetMarks = Dictionary(marks.filter { $0.habitId == into }.map { ($0.day, $0) }, uniquingKeysWith: { a, _ in a })
        for m in marks where m.habitId == from {
            upsertMark(DayMark(habitId: into, day: m.day, done: m.done || targetMarks[m.day]?.done == true))
        }
        marks.removeAll { $0.habitId == from }
        goals.removeAll { $0.habitId == from }
        habits.removeAll { $0.id == from }
    }

    /// 設定某天的手動標記，nil 表示清掉、恢復原狀。
    mutating func setMark(_ habitId: Int, _ day: Day, _ mark: Mark?) {
        if let mark {
            upsertMark(DayMark(habitId: habitId, day: day.epochDay, done: mark == .done))
        } else {
            marks.removeAll { $0.habitId == habitId && $0.day == day.epochDay }
        }
    }

    /// 主鍵 (habitId, effectiveFrom)，重複就取代（同 Room 的 REPLACE）。
    mutating func upsertGoal(_ goal: HabitGoal) {
        goals.removeAll { $0.habitId == goal.habitId && $0.effectiveFrom == goal.effectiveFrom }
        goals.append(goal)
    }

    /// 主鍵 (habitId, day)，重複就取代。
    mutating func upsertMark(_ mark: DayMark) {
        marks.removeAll { $0.habitId == mark.habitId && $0.day == mark.day }
        marks.append(mark)
    }
}
