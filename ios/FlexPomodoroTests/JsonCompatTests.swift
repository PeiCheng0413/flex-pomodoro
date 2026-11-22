import Foundation
import Testing
@testable import FlexPomodoro

/// 匯出檔和 Android 版（JsonBackup.kt）互通的測試。
/// androidV3 是照 Android 匯出程式的 key 與型別手寫的樣本（org.json 的 toString(2) 輸出）。
struct JsonCompatTests {
    static let androidV3 = """
    {
      "format": "flex-pomodoro",
      "version": 3,
      "exportedAt": 1792000000000,
      "habits": [
        {
          "name": "讀書",
          "breakPercent": 20,
          "archived": false,
          "goals": [
            {"from": "1970-01-01", "dailyMinutes": 30, "weeklyDays": 5},
            {"from": "2026-10-01", "dailyMinutes": 60, "weeklyDays": 3}
          ]
        },
        {"name": "鋼琴", "breakPercent": 25, "archived": true, "goals": []}
      ],
      "marks": [
        {"habit": "讀書", "date": "2026-10-13", "done": true},
        {"habit": "不存在", "date": "2026-10-13", "done": false}
      ],
      "sessions": [
        {
          "id": "6f1c2a3e-0000-4000-8000-000000000001",
          "name": "讀書",
          "habit": "讀書",
          "breakPercent": 20,
          "startedAt": 1792000000000,
          "endedAt": 1792003600000,
          "autoEnded": false,
          "segments": [
            {"type": "WORK", "round": 1, "start": 1792000000000, "end": 1792003000000, "allowanceMs": 0},
            {"type": "BREAK", "round": 1, "start": 1792003000000, "end": 1792003600000, "allowanceMs": 600000}
          ]
        },
        {
          "id": "6f1c2a3e-0000-4000-8000-000000000002",
          "name": "",
          "habit": null,
          "breakPercent": 20,
          "startedAt": 1792100000000,
          "endedAt": 1792100600000,
          "autoEnded": true,
          "segments": [
            {"type": "WORK", "round": 1, "start": 1792100000000, "end": 1792100300000, "allowanceMs": 0},
            {"type": "PAUSE", "round": 1, "start": 1792100300000, "end": 1792100600000, "allowanceMs": 0}
          ]
        }
      ]
    }
    """

    /// 模板時代（version 1）：templates、ratio（除數）、紀錄依名稱歸類。
    static let androidV1 = """
    {
      "format": "flex-pomodoro",
      "version": 1,
      "templates": [{"name": "讀書", "ratio": 5}],
      "sessions": [
        {"id": "x1", "name": "讀書", "ratio": 5, "startedAt": 0, "endedAt": 60000,
         "segments": [{"type": "WORK", "round": 1, "start": 0, "end": 60000}]},
        {"id": "x2", "name": "寫程式", "ratio": 4, "startedAt": 100000, "endedAt": 160000,
         "segments": [{"type": "WORK", "round": 1, "start": 100000, "end": 160000}]},
        {"id": "x3", "name": "", "ratio": 5, "startedAt": 200000, "endedAt": 260000,
         "segments": [{"type": "WORK", "round": 1, "start": 200000, "end": 260000}]}
      ]
    }
    """

    @Test func readsAndroidV3() throws {
        let parsed = try JsonBackup.parse(Data(Self.androidV3.utf8))
        #expect(parsed.habits.count == 2)
        #expect(parsed.habits[0].goals[1] == .init(effectiveFrom: Day(2026, 10, 1).epochDay, dailyMinutes: 60, weeklyDays: 3))
        #expect(parsed.habits[1].archived)
        #expect(parsed.sessions[0].habitName == "讀書")
        #expect(parsed.sessions[1].habitName == nil)
        #expect(parsed.sessions[1].session.autoEnded)
        #expect(parsed.sessions[0].segments[1].type == .rest)
        #expect(parsed.sessions[0].segments[1].allowanceMs == 600_000)
        #expect(parsed.marks[0] == .init(habitName: "讀書", day: Day(2026, 10, 13).epochDay, done: true))
    }

    @Test func importMergesIntoExistingData() throws {
        var db = Database.initial() // 已經有「讀書」
        let plan = JsonBackup.plan(try JsonBackup.parse(Data(Self.androidV3.utf8)), into: db)
        // 讀書同名跳過，只新增鋼琴；指到不存在習慣的標記不匯入
        #expect(plan.newHabits.map(\.name) == ["鋼琴"])
        #expect(plan.newSessions.count == 2)
        #expect(plan.newMarks.count == 1)
        JsonBackup.apply(plan, to: &db)
        let reading = try #require(db.habits.first { $0.name == "讀書" })
        // 同名習慣不覆蓋現有目標
        #expect(db.goalHistory(reading.id).at(Day(2026, 10, 14)) == Goal(dailyMinutes: 30, weeklyDays: 5))
        #expect(db.sessions.first { $0.id.hasSuffix("01") }?.habitId == reading.id)
        #expect(db.habits.first { $0.name == "鋼琴" }?.archived == true)
        // 再匯入一次什麼都不會多
        #expect(JsonBackup.plan(try JsonBackup.parse(Data(Self.androidV3.utf8)), into: db).isEmpty)
    }

    @Test func readsLegacyV1() throws {
        var db = Database()
        let plan = JsonBackup.plan(try JsonBackup.parse(Data(Self.androidV1.utf8)), into: db)
        // 對不到的名稱自動建成習慣，空白名稱進未歸類
        #expect(plan.newHabits.map(\.name) == ["讀書", "寫程式"])
        #expect(plan.newHabits[1].breakPercent == 25) // ÷4 → 25%
        JsonBackup.apply(plan, to: &db)
        #expect(db.sessions.first { $0.id == "x3" }?.habitId == nil)
        #expect(db.sessions.first { $0.id == "x2" }?.habitId == db.habits.first { $0.name == "寫程式" }?.id)
        // 沒有目標的習慣給預設目標
        #expect(db.goals.count == 2 && db.goals.allSatisfy { $0.dailyMinutes == 30 && $0.weeklyDays == 5 })
    }

    @Test func rejectsOtherFiles() {
        #expect(throws: JsonBackup.Failure.self) { try JsonBackup.parse(Data(#"{"format":"other"}"#.utf8)) }
        #expect(throws: JsonBackup.Failure.self) { try JsonBackup.parse(Data("not json".utf8)) }
    }

    /// iOS 匯出的檔案要有 Android 讀的每一個 key，型別也一樣。
    @Test func exportUsesAndroidKeys() throws {
        var db = Database.initial()
        db.start(habit: db.habits[0], breakPercent: 20, now: 0, id: "a")
        db.takeBreak(now: 30 * 60_000)
        db.end(now: 40 * 60_000)
        db.start(habit: nil, breakPercent: 20, now: 50 * 60_000, id: "b")
        db.end(now: 55 * 60_000)
        db.setMark(db.habits[0].id, Day(2026, 10, 13), .done)
        // 進行中的專注不匯出
        db.start(habit: nil, breakPercent: 20, now: 60 * 60_000, id: "c")

        let data = try JsonBackup.export(db, now: 1)
        let root = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(root.keys) == ["format", "version", "exportedAt", "habits", "marks", "sessions"])
        #expect(root["version"] as? Int == 3)
        let habit = try #require((root["habits"] as? [[String: Any]])?.first)
        #expect(Set(habit.keys) == ["name", "breakPercent", "archived", "goals"])
        let goal = try #require((habit["goals"] as? [[String: Any]])?.first)
        #expect(Set(goal.keys) == ["from", "dailyMinutes", "weeklyDays"])
        #expect(goal["from"] as? String == "1970-01-01")
        let mark = try #require((root["marks"] as? [[String: Any]])?.first)
        #expect(Set(mark.keys) == ["habit", "date", "done"])
        #expect(mark["date"] as? String == "2026-10-13")
        let sessions = try #require(root["sessions"] as? [[String: Any]])
        #expect(sessions.map { $0["id"] as? String } == ["a", "b"])
        #expect(Set(sessions[0].keys) == ["id", "name", "habit", "breakPercent", "startedAt", "endedAt", "autoEnded", "segments"])
        #expect(sessions[1]["habit"] is NSNull)
        let segment = try #require((sessions[0]["segments"] as? [[String: Any]])?.last)
        #expect(Set(segment.keys) == ["type", "round", "start", "end", "allowanceMs"])
        #expect(segment["type"] as? String == "BREAK")

        // 匯出再匯入到空資料庫，內容一樣
        var fresh = Database()
        JsonBackup.apply(JsonBackup.plan(try JsonBackup.parse(data), into: fresh), to: &fresh)
        #expect(fresh.endedSummaries().map(\.workMs) == db.endedSummaries().map(\.workMs))
        #expect(fresh.marks.count == 1)
        #expect(fresh.habits.map(\.name) == db.habits.map(\.name))
    }
}
