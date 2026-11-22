import Foundation

/// 匯出／匯入 JSON，格式和 Android 的 JsonBackup.kt 完全相同（format "flex-pomodoro"、version 3），兩邊的檔案可以互相匯入。
///
/// - 匯入採合併：紀錄以 id 去重，習慣同名跳過（不覆蓋現有目標）。只處理已結束的專注。
/// - 檔案裡用習慣名稱串起紀錄與習慣，因為各台手機的習慣 id 不同。
/// - version 1（模板時代）的檔案也能匯入：模板變成習慣、紀錄依名稱歸類。
/// - version 3 加上手動標記（marks），已經有標記的那天跳過。
///
/// 用 JSONSerialization 而不是 Codable：要容忍舊版欄位（ratio、templates）和缺少的選填欄位，跟 Android 的 org.json 一樣寬鬆。
enum JsonBackup {
    struct ParsedGoal: Equatable {
        let effectiveFrom: Int
        let dailyMinutes: Int
        let weeklyDays: Int
    }

    struct ParsedHabit: Equatable {
        let name: String
        let breakPercent: Int
        let archived: Bool
        let goals: [ParsedGoal]
    }

    /// habitName 為 nil 表示未歸類。
    struct ParsedSession: Equatable {
        let session: Session
        let habitName: String?
        let segments: [Segment]
    }

    struct ParsedMark: Equatable {
        let habitName: String
        let day: Int
        let done: Bool
    }

    struct Parsed: Equatable {
        let habits: [ParsedHabit]
        let sessions: [ParsedSession]
        let marks: [ParsedMark]
    }

    struct ImportPlan: Equatable {
        let newHabits: [ParsedHabit]
        let newSessions: [ParsedSession]
        let newMarks: [ParsedMark]

        var isEmpty: Bool { newHabits.isEmpty && newSessions.isEmpty && newMarks.isEmpty }
    }

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    // MARK: - 匯出

    static func export(_ db: Database, now: Int) throws -> Data {
        let names = Dictionary(db.habits.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        let goals = Dictionary(grouping: db.goals.sorted { ($0.habitId, $0.effectiveFrom) < ($1.habitId, $1.effectiveFrom) }, by: \.habitId)
        let root: [String: Any] = [
            "format": "flex-pomodoro",
            "version": 3,
            "exportedAt": now,
            "habits": db.habits.sorted { $0.id < $1.id }.map { h -> [String: Any] in
                [
                    "name": h.name,
                    "breakPercent": h.breakPercent,
                    "archived": h.archived,
                    "goals": (goals[h.id] ?? []).map { g -> [String: Any] in
                        ["from": Day(epochDay: g.effectiveFrom).description, "dailyMinutes": g.dailyMinutes, "weeklyDays": g.weeklyDays]
                    },
                ]
            },
            "marks": db.marks.sorted { ($0.habitId, $0.day) < ($1.habitId, $1.day) }.compactMap { m -> [String: Any]? in
                guard let name = names[m.habitId] else { return nil }
                return ["habit": name, "date": Day(epochDay: m.day).description, "done": m.done]
            },
            "sessions": db.endedSummaries().reversed().map { s -> [String: Any] in
                [
                    "id": s.session.id,
                    "name": s.session.name,
                    "habit": s.session.habitId.flatMap { names[$0] } ?? NSNull(),
                    "breakPercent": s.session.breakPercent,
                    "startedAt": s.session.startedAt,
                    "endedAt": s.session.endedAt ?? s.end,
                    "autoEnded": s.session.autoEnded,
                    "segments": s.segments.map { g -> [String: Any] in
                        ["type": g.type.rawValue, "round": g.round, "start": g.start, "end": g.end ?? s.end, "allowanceMs": g.allowanceMs]
                    },
                ]
            },
        ]
        return try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }

    // MARK: - 解析

    /// 解析失敗會丟出 Failure，由呼叫端顯示錯誤。
    static func parse(_ data: Data) throws -> Parsed {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw Failure(message: "不是 JSON 檔")
        }
        guard root["format"] as? String == "flex-pomodoro" else { throw Failure(message: "不是彈性蕃茄鐘的匯出檔") }
        let legacy = (root["version"] as? Int ?? 1) < 2
        // version 1 叫 templates，沒有目標
        let hab = root[legacy ? "templates" : "habits"] as? [[String: Any]] ?? []
        let ses = root["sessions"] as? [[String: Any]] ?? []
        let marks = root["marks"] as? [[String: Any]] ?? []

        return Parsed(
            habits: try hab.map { o in
                ParsedHabit(
                    name: try string(o, "name").trimmed,
                    breakPercent: try percentOf(o),
                    archived: o["archived"] as? Bool ?? false,
                    goals: try (o["goals"] as? [[String: Any]] ?? []).map { g in
                        ParsedGoal(effectiveFrom: try day(g, "from"), dailyMinutes: try int(g, "dailyMinutes"), weeklyDays: try int(g, "weeklyDays"))
                    }
                )
            },
            sessions: try ses.map { o in
                let id = try string(o, "id")
                let name = (o["name"] as? String ?? "").trimmed
                let habitName: String?
                if legacy {
                    // version 1 用名稱分組：有名稱就歸到同名習慣
                    habitName = name.isEmpty ? nil : name
                } else if let h = o["habit"] as? String, !h.trimmed.isEmpty {
                    habitName = h.trimmed
                } else {
                    habitName = nil
                }
                guard let segs = o["segments"] as? [[String: Any]] else { throw Failure(message: "紀錄缺少 segments") }
                return ParsedSession(
                    session: Session(
                        id: id, name: name, breakPercent: try percentOf(o),
                        startedAt: try int(o, "startedAt"), endedAt: try int(o, "endedAt"),
                        autoEnded: o["autoEnded"] as? Bool ?? false
                    ),
                    habitName: habitName,
                    segments: try segs.map { g in
                        guard let type = SegmentType(rawValue: try string(g, "type")) else { throw Failure(message: "不認得的段落類型") }
                        return Segment(
                            sessionId: id, type: type, round: try int(g, "round"),
                            start: try int(g, "start"), end: try int(g, "end"),
                            allowanceMs: g["allowanceMs"] as? Int ?? 0
                        )
                    }
                )
            },
            marks: try marks.map { o in
                ParsedMark(habitName: try string(o, "habit").trimmed, day: try day(o, "date"), done: try bool(o, "done"))
            }
        )
    }

    /// 舊版匯出檔存的是除數（ratio），換算成百分比。
    private static func percentOf(_ o: [String: Any]) throws -> Int {
        if let p = o["breakPercent"] as? Int { return p }
        let ratio = try int(o, "ratio")
        return ratio > 0 ? Int((100.0 / Double(ratio)).rounded()) : 20
    }

    private static func string(_ o: [String: Any], _ key: String) throws -> String {
        guard let v = o[key] as? String else { throw Failure(message: "缺少欄位 \(key)") }
        return v
    }

    private static func int(_ o: [String: Any], _ key: String) throws -> Int {
        guard let v = o[key] as? NSNumber, !(v === kCFBooleanTrue || v === kCFBooleanFalse) else { throw Failure(message: "缺少欄位 \(key)") }
        return v.intValue
    }

    private static func bool(_ o: [String: Any], _ key: String) throws -> Bool {
        guard let v = o[key] as? Bool else { throw Failure(message: "缺少欄位 \(key)") }
        return v
    }

    private static func day(_ o: [String: Any], _ key: String) throws -> Int {
        guard let d = Day(iso: try string(o, key)) else { throw Failure(message: "日期格式不對：\(key)") }
        return d.epochDay
    }

    // MARK: - 合併計畫

    static func plan(_ parsed: Parsed, into db: Database) -> ImportPlan {
        let existingIds = Set(db.sessions.map(\.id))
        let existingNames = Set(db.habits.map(\.name))
        let newSessions = parsed.sessions.filter { !existingIds.contains($0.session.id) }.distinct(by: \.session.id)
        let listed = parsed.habits.filter { !$0.name.isEmpty }
        // 紀錄用到、但檔案裡沒列出的習慣（version 1 常見），用預設目標補建
        let referenced = newSessions.compactMap(\.habitName).filter { n in !listed.contains { $0.name == n } }.map { n in
            ParsedHabit(name: n, breakPercent: newSessions.first { $0.habitName == n }!.session.breakPercent, archived: false, goals: [])
        }
        let idToName = Dictionary(db.habits.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        let existingMarks = Set(db.marks.compactMap { m in idToName[m.habitId].map { MarkKey(name: $0, day: m.day) } })
        // 標記指到的習慣如果兩邊都沒有，就不匯入那筆標記
        let knownNames = existingNames.union(listed.map(\.name)).union(referenced.map(\.name))
        return ImportPlan(
            newHabits: (listed + referenced).filter { !existingNames.contains($0.name) }.distinct(by: \.name),
            newSessions: newSessions,
            newMarks: parsed.marks
                .filter { knownNames.contains($0.habitName) && !existingMarks.contains(MarkKey(name: $0.habitName, day: $0.day)) }
                .distinct { MarkKey(name: $0.habitName, day: $0.day) }
        )
    }

    private struct MarkKey: Hashable {
        let name: String
        let day: Int
    }

    static func apply(_ plan: ImportPlan, to db: inout Database) {
        for h in plan.newHabits {
            let goals = h.goals.isEmpty ? [ParsedGoal(effectiveFrom: 0, dailyMinutes: defaultDailyMinutes, weeklyDays: defaultWeeklyDays)] : h.goals
            guard let habit = db.createHabit(name: h.name, breakPercent: h.breakPercent, goal: Goal(dailyMinutes: goals[0].dailyMinutes, weeklyDays: goals[0].weeklyDays), archived: h.archived) else { continue }
            db.goals.removeAll { $0.habitId == habit.id }
            for g in goals { db.upsertGoal(HabitGoal(habitId: habit.id, effectiveFrom: g.effectiveFrom, dailyMinutes: g.dailyMinutes, weeklyDays: g.weeklyDays)) }
        }
        let ids = Dictionary(db.habits.map { ($0.name, $0.id) }, uniquingKeysWith: { a, _ in a })
        for p in plan.newSessions {
            var s = p.session
            s.habitId = p.habitName.flatMap { ids[$0] }
            db.sessions.append(s)
            for var g in p.segments {
                g.id = db.nextSegmentId
                db.nextSegmentId += 1
                db.segments.append(g)
            }
        }
        for m in plan.newMarks {
            if let id = ids[m.habitName] { db.upsertMark(DayMark(habitId: id, day: m.day, done: m.done)) }
        }
    }
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

private extension Array {
    /// 同 Kotlin 的 distinctBy：保留第一次出現的。
    func distinct<K: Hashable>(by key: (Element) -> K) -> [Element] {
        var seen = Set<K>()
        return filter { seen.insert(key($0)).inserted }
    }
}
