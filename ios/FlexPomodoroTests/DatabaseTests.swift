import Foundation
import Testing
@testable import FlexPomodoro

/// Android 的 SessionRepository／HabitRepository 沒有單元測試（要 Room）；
/// iOS 版把它們寫成純值型別，這裡補上狀態切換與習慣操作的測試。
struct DatabaseTests {
    let min = 60_000

    @Test func fullRoundOfWorkPauseBreak() throws {
        var db = Database.initial()
        let reading = try #require(db.habits.first)
        db.start(habit: reading, breakPercent: 20, now: 0, id: "a")
        db.pause(now: 10 * min)
        db.resume(now: 15 * min)
        db.takeBreak(now: 35 * min)
        let s = try #require(db.snapshot())
        #expect(s.phase == .resting)
        #expect(s.current.allowanceMs == 6 * min) // 30 分工作的 20%
        db.startWork(now: 42 * min)
        #expect(db.snapshot()?.round == 2)
        // 休息中不能暫停
        db.takeBreak(now: 50 * min)
        db.pause(now: 50 * min)
        #expect(db.snapshot()?.phase == .resting)
        let ended = db.end(now: 60 * min)
        let summary = try #require(ended)
        #expect(summary.workMs == 38 * min)
        #expect(summary.overtimeMs == 1 * min + 10 * min - breakAllowance(8 * min, 20)) // 第一輪超時 1 分＋第二輪
        #expect(db.activeSession == nil)
        #expect(db.endedSummaries().first?.session.habitId == reading.id)
    }

    @Test func startIsIgnoredWhileActive() {
        var db = Database()
        db.start(habit: nil, breakPercent: 20, now: 0, id: "a")
        db.start(habit: nil, breakPercent: 20, now: 5, id: "b")
        #expect(db.sessions.map(\.id) == ["a"])
    }

    @Test func tooShortSessionIsDropped() {
        var db = Database()
        db.start(habit: nil, breakPercent: 20, now: 0, id: "a")
        let ended = db.end(now: 999)
        #expect(ended == nil)
        #expect(db.sessions.isEmpty && db.segments.isEmpty)
    }

    @Test func autoEndCutsBackToPauseStart() throws {
        var db = Database()
        db.start(habit: nil, breakPercent: 20, now: 0, id: "a")
        db.pause(now: 20 * min)
        let early = db.checkAutoEnd(now: 79 * min, thresholdMinutes: 60)
        #expect(early == nil)
        let late = db.checkAutoEnd(now: 80 * min, thresholdMinutes: 60)
        let summary = try #require(late)
        #expect(summary.session.endedAt == 20 * min)
        #expect(summary.session.autoEnded)
        #expect(summary.workMs == 20 * min)
    }

    @Test func habitNamesAreUnique() throws {
        var db = Database.initial()
        let dup = db.createHabit(name: " 讀書 ", breakPercent: 20, goal: Goal(dailyMinutes: 30, weeklyDays: 5))
        #expect(dup == nil)
        var sport = try #require(db.habits.first { $0.name == "運動" })
        sport.name = "讀書"
        let saved = db.updateHabit(sport, goal: Goal(dailyMinutes: 30, weeklyDays: 5), applyToPast: false, today: Day(2026, 10, 14))
        #expect(!saved)
    }

    @Test func goalChangeKeepsHistoryUnlessApplyToPast() throws {
        var db = Database.initial()
        let h = try #require(db.habits.first)
        let today = Day(2026, 10, 14)
        var ok = db.updateHabit(h, goal: Goal(dailyMinutes: 60, weeklyDays: 3), applyToPast: false, today: today)
        #expect(ok)
        #expect(db.goalHistory(h.id).at(today.plusDays(-1)) == Goal(dailyMinutes: 30, weeklyDays: 5))
        #expect(db.goalHistory(h.id).at(today) == Goal(dailyMinutes: 60, weeklyDays: 3))
        // 目標沒變就不多記一筆
        ok = db.updateHabit(h, goal: Goal(dailyMinutes: 60, weeklyDays: 3), applyToPast: false, today: today.plusDays(1))
        #expect(ok)
        #expect(db.goals.filter { $0.habitId == h.id }.count == 2)
        ok = db.updateHabit(h, goal: Goal(dailyMinutes: 45, weeklyDays: 4), applyToPast: true, today: today)
        #expect(ok)
        #expect(db.goals.filter { $0.habitId == h.id } == [HabitGoal(habitId: h.id, effectiveFrom: 0, dailyMinutes: 45, weeklyDays: 4)])
    }

    @Test func mergeMovesRecordsAndKeepsHigherMark() throws {
        var db = Database.initial()
        let from = db.habits[0], into = db.habits[1]
        db.start(habit: from, breakPercent: 20, now: 0, id: "a")
        db.end(now: 10 * min)
        db.setMark(from.id, Day(epochDay: 100), .done)
        db.setMark(into.id, Day(epochDay: 100), .partial)
        db.setMark(from.id, Day(epochDay: 101), .partial)
        db.merge(from: from.id, into: into.id)
        #expect(db.habit(from.id) == nil)
        #expect(db.sessions.first?.habitId == into.id)
        #expect(db.goals.allSatisfy { $0.habitId != from.id })
        #expect(db.marks.contains(DayMark(habitId: into.id, day: 100, done: true)))
        #expect(db.marks.contains(DayMark(habitId: into.id, day: 101, done: false)))
        #expect(db.marks.count == 2)
    }

    @Test func storeRoundTrip() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("flex-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = Store(url: url)
        guard case .fresh(var db) = store.load() else { Issue.record("應該是第一次打開"); return }
        db.start(habit: db.habits[0], breakPercent: 20, now: 0, id: "a")
        try store.save(db)
        guard case .loaded(let back) = store.load() else { Issue.record("讀不回來"); return }
        #expect(back == db)
    }

    @Test func brokenFileIsKept() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("flex-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("flex-pomodoro.json")
        try Data("{壞掉".utf8).write(to: url)
        guard case .broken(_, let kept) = Store(url: url).load() else { Issue.record("應該判定壞檔"); return }
        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent(kept).path))
    }
}
