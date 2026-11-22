import Foundation

// 資料表一一對應 Android 的 Room entity（Database.kt），欄位名稱也相同。
// 時間一律是 epoch 毫秒（Int，iOS 上是 64 位元），日期是 Day.epochDay。

enum SegmentType: String, Codable, Sendable {
    case work = "WORK"
    case pause = "PAUSE"
    case rest = "BREAK"
}

/// 一次專注。endedAt 為 nil 表示進行中（同時最多一筆）。
/// habitId 為 nil 表示單純計時、還沒歸類；name 是開始當下的習慣名稱，只當快照與匯出參考，畫面一律用習慣的名稱。
struct Session: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var name: String
    /// 休息額度佔工作時間的百分比。
    var breakPercent: Int
    var startedAt: Int
    var endedAt: Int?
    var autoEnded: Bool
    var habitId: Int?

    init(id: String, name: String, breakPercent: Int, startedAt: Int, endedAt: Int? = nil, autoEnded: Bool = false, habitId: Int? = nil) {
        self.id = id
        self.name = name
        self.breakPercent = breakPercent
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.autoEnded = autoEnded
        self.habitId = habitId
    }
}

/// 專注中的一段時間。end 為 nil 表示正在進行的那一段。BREAK 會記下當時算出的休息額度。
struct Segment: Codable, Equatable, Identifiable, Sendable {
    var id: Int
    var sessionId: String
    var type: SegmentType
    var round: Int
    var start: Int
    var end: Int?
    var allowanceMs: Int

    init(id: Int = 0, sessionId: String, type: SegmentType, round: Int, start: Int, end: Int? = nil, allowanceMs: Int = 0) {
        self.id = id
        self.sessionId = sessionId
        self.type = type
        self.round = round
        self.start = start
        self.end = end
        self.allowanceMs = allowanceMs
    }
}

/// 習慣（原本的模板）。不能刪除，只能封存；封存後不出現在開始清單，紀錄照留。
struct Habit: Codable, Equatable, Hashable, Identifiable, Sendable {
    var id: Int
    var name: String
    var breakPercent: Int
    var archived: Bool

    init(id: Int, name: String, breakPercent: Int, archived: Bool = false) {
        self.id = id
        self.name = name
        self.breakPercent = breakPercent
        self.archived = archived
    }
}

/// 習慣目標的變更紀錄：從 effectiveFrom 那天起，每天要做 dailyMinutes 分鐘、每週要達成 weeklyDays 天。
/// 每一天依當時生效的目標判定，改目標不會改寫過去。
struct HabitGoal: Codable, Equatable, Sendable {
    var habitId: Int
    var effectiveFrom: Int
    var dailyMinutes: Int
    var weeklyDays: Int
}

/// 手動標記：沒計時但有做的日子。done = false 是「有做未達標」，true 是「達標」。
/// 只會讓那天的狀態往上加，不會灌分鐘數。
struct DayMark: Codable, Equatable, Sendable {
    var habitId: Int
    var day: Int
    var done: Bool
}

let defaultDailyMinutes = 30
let defaultWeeklyDays = 5
