import Foundation

// 對應 Android 的 ui/Format.kt。

/// 專注的顯示名稱：沒有選習慣的就是單純計時。
func sessionTitle(_ name: String) -> String { name.isEmpty ? "單純計時" : name }

extension Goal {
    /// 目標頻率的簡寫：「30分/日 · 5天/週」。
    var shortLabel: String { "\(dailyMinutes)分/日 · \(weeklyDays)天/週" }
}

/// 12:34 或 1:02:03。
func formatDuration(_ ms: Int) -> String {
    let total = abs(ms) / 1000
    let h = total / 3600, m = total % 3600 / 60, s = total % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
}

/// 休息倒數的顯示：正數無條件進位（倒數到剛好 0 才顯示 00:00），負數加上負號。
func formatCountdown(_ remainingMs: Int) -> String {
    remainingMs > 0 ? formatDuration((remainingMs + 999) / 1000 * 1000) : "-" + formatDuration(remainingMs)
}

/// 「2 小時 15 分」「8 分」，用在統計與通知。
func formatDurationWords(_ ms: Int) -> String {
    let totalMin = ms / 60_000
    let h = totalMin / 60, m = totalMin % 60
    if h > 0 && m > 0 { return "\(h) 小時 \(m) 分" }
    if h > 0 { return "\(h) 小時" }
    if (1...59_999).contains(ms) { return "\(ms / 1000) 秒" }
    return "\(m) 分"
}

private let weekdayNames = ["一", "二", "三", "四", "五", "六", "日"]

/// 「一」…「日」。
func weekdayName(_ day: Day) -> String { weekdayNames[day.weekday - 1] }

/// 「10/5（週日）」，和 Android 的 Locale.TAIWAN「M/d（E）」一樣。
func formatDate(_ day: Day) -> String { "\(day.month)/\(day.dayOfMonth)（週\(weekdayName(day))）" }

/// 「10/5（週日）14:30」。
func formatDateTime(_ ms: Int, zone: TimeZone = .current) -> String {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = zone
    let c = cal.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: Double(ms) / 1000))
    return formatDate(Day.from(ms: ms, zone: zone)) + String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
}
