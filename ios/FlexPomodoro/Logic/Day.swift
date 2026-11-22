import Foundation

/// 日曆上的一天，對應 Android 的 `LocalDate`。
///
/// `epochDay` 和 Kotlin 的 `LocalDate.toEpochDay()` 完全相同（1970-01-01 = 0），
/// 存檔裡目標的 `effectiveFrom`、手動標記的 `day` 都直接存這個數字，兩邊資料可以互讀。
/// 年月日用純整數換算（Howard Hinnant 的公式），不經過時區，所以測試結果不受手機設定影響。
struct Day: Hashable, Comparable, Strideable, CustomStringConvertible {
    let epochDay: Int

    init(epochDay: Int) { self.epochDay = epochDay }

    init(_ year: Int, _ month: Int, _ day: Int) {
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let doy = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        epochDay = era * 146_097 + doe - 719_468
    }

    /// 「2026-10-14」，匯出檔的日期格式（和 Kotlin `LocalDate.toString()` 一樣）。
    init?(iso: String) {
        let parts = iso.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]), (1...31).contains(parts[2]) else { return nil }
        self.init(parts[0], parts[1], parts[2])
    }

    private var civil: (year: Int, month: Int, day: Int) {
        let z = epochDay + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        return (yoe + era * 400 + (m <= 2 ? 1 : 0), m, d)
    }

    var year: Int { civil.year }
    var month: Int { civil.month }
    var dayOfMonth: Int { civil.day }

    /// 1 = 星期一 … 7 = 星期日（1970-01-01 是星期四）。
    var weekday: Int { ((epochDay + 3) % 7 + 7) % 7 + 1 }

    func plusDays(_ n: Int) -> Day { Day(epochDay: epochDay + n) }
    func plusWeeks(_ n: Int) -> Day { plusDays(n * 7) }

    /// 一週從星期一開始。
    var weekStart: Day { plusDays(1 - weekday) }

    var description: String { String(format: "%04d-%02d-%02d", year, month, dayOfMonth) }

    static func < (a: Day, b: Day) -> Bool { a.epochDay < b.epochDay }
    func distance(to other: Day) -> Int { other.epochDay - epochDay }
    func advanced(by n: Int) -> Day { plusDays(n) }

    /// epoch 毫秒在某個時區是哪一天。
    static func from(ms: Int, zone: TimeZone) -> Day {
        let offset = zone.secondsFromGMT(for: Date(timeIntervalSince1970: Double(ms) / 1000))
        let local = ms / 1000 + offset
        return Day(epochDay: Int((Double(local) / 86_400).rounded(.down)))
    }

    /// 這一天在某個時區的午夜（epoch 毫秒）。交給 Calendar 算，夏令時間也正確。
    func startMs(zone: TimeZone) -> Int {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        let c = civil
        let date = cal.date(from: DateComponents(year: c.year, month: c.month, day: c.day)) ?? Date(timeIntervalSince1970: 0)
        return Int((date.timeIntervalSince1970 * 1000).rounded())
    }
}

/// 年＋月，對應 Kotlin 的 `YearMonth`。
struct YearMonth: Hashable, Comparable {
    let year: Int
    let month: Int

    init(year: Int, month: Int) {
        self.year = year
        self.month = month
    }

    init(_ day: Day) { self.init(year: day.year, month: day.month) }

    /// 年×12＋月，方便加減與存進 @State。
    var index: Int { year * 12 + month - 1 }
    init(index: Int) { self.init(year: index / 12, month: index % 12 + 1) }

    func plusMonths(_ n: Int) -> YearMonth { YearMonth(index: index + n) }

    var firstDay: Day { Day(year, month, 1) }
    var lastDay: Day { plusMonths(1).firstDay.plusDays(-1) }

    static func < (a: YearMonth, b: YearMonth) -> Bool { a.index < b.index }
}
