import Foundation
import SwiftUI
import UIKit

/// 熱圖四階的顏色：底色到休息綠（對應 Android 的 heatColors），App 和小工具共用。
/// 深色模式的底色用 systemGray4（比淺色的 systemGray5 亮一階）：
/// 深色卡片本身就是深灰，用 systemGray5 的話「沒做」的格子幾乎看不出來。
enum HeatColors {
    static let levels: [Color] = [0, 0.35, 0.65, 1].map { t in
        Color(uiColor: UIColor { trait in
            let base: UIColor = trait.userInterfaceStyle == .dark ? .systemGray4 : .systemGray5
            let empty = base.resolvedColor(with: trait)
            let green = UIColor(StateColor.rest.color).resolvedColor(with: trait)
            return blend(empty, green, CGFloat(t))
        })
    }

    static func color(_ level: Int) -> Color { levels[min(max(level, 0), 3)] }

    private static func blend(_ a: UIColor, _ b: UIColor, _ t: CGFloat) -> UIColor {
        var (r1, g1, b1, a1): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        var (r2, g2, b2, a2): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        a.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        b.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return UIColor(red: r1 + (r2 - r1) * t, green: g1 + (g2 - g1) * t, blue: b1 + (b2 - b1) * t, alpha: 1)
    }
}

/// App 交給熱圖小工具的資料：已經算好的每日色階，小工具只負責畫。
///
/// 為什麼不讓小工具自己讀存檔重算：小工具是另一個程式（extension），
/// 共用的只有 App Group 資料夾；把計時規則整套搬過去很重，這裡只放畫圖需要的數字。
/// 日期一律用 epochDay（1970-01-01 = 0，和 App 的 Day.epochDay 相同）。
struct HeatmapSnapshot: Codable, Equatable {
    static let appGroup = "group.io.github.peicheng0413.flexpomodoro"
    static let widgetKind = "HeatmapWidget"
    /// 總覽那一列的 id（習慣 id 從 1 開始）。
    static let overviewId = 0

    /// 寫入時的「今天」。
    var today: Int
    /// 第一列是全部習慣的總覽，後面每個（未封存的）習慣一列。
    var rows: [Row]

    struct Row: Codable, Equatable, Identifiable {
        var id: Int
        var name: String
        /// 標題下的一行字：「今天達成 1 / 3 個」或「本週 2 / 5 天」。
        var detail: String
        /// levels[0] 是哪一天。
        var start: Int
        /// 每天的色階 0–3，從 start 到寫入當天。
        var levels: [Int]
        /// 達標那幾週的星期一；總覽沒有週達標，是 nil。
        var metWeeks: [Int]?

        func level(_ day: Int) -> Int {
            let i = day - start
            return levels.indices.contains(i) ? levels[i] : 0
        }

        func weekMet(_ monday: Int) -> Bool { metWeeks?.contains(monday) ?? false }
    }

    func row(_ id: Int) -> Row? { rows.first { $0.id == id } }

    // MARK: - 存取（App Group 資料夾）

    /// App Group 資料夾裡的檔案；沒有 App Group 權限（例如免費 Apple ID 裝到實機）時是 nil。
    static var fileURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appendingPathComponent("heatmap.json")
    }

    static func load() -> HeatmapSnapshot? {
        guard let url = fileURL, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(HeatmapSnapshot.self, from: data)
    }

    /// 存檔；沒有 App Group 時回傳 false。
    @discardableResult
    func save() -> Bool {
        guard let url = Self.fileURL, let data = try? JSONEncoder().encode(self) else { return false }
        return (try? data.write(to: url, options: .atomic)) != nil
    }
}

/// 小工具用的日期小工具：epochDay 換星期與月份（App 那邊有完整的 Day，小工具只需要這幾個）。
enum EpochDay {
    /// 1 = 星期一 … 7 = 星期日（1970-01-01 是星期四）。
    static func weekday(_ day: Int) -> Int { ((day + 3) % 7 + 7) % 7 + 1 }
    static func weekStart(_ day: Int) -> Int { day + 1 - weekday(day) }

    /// (月, 日)。
    static func monthDay(_ day: Int) -> (month: Int, day: Int) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let c = cal.dateComponents([.month, .day], from: Date(timeIntervalSince1970: Double(day) * 86_400))
        return (c.month ?? 1, c.day ?? 1)
    }

    /// 某個時間點在目前時區是哪一天。
    static func of(_ date: Date, zone: TimeZone = .current) -> Int {
        let seconds = date.timeIntervalSince1970 + Double(zone.secondsFromGMT(for: date))
        return Int((seconds / 86_400).rounded(.down))
    }
}
