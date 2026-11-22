import Foundation
import WidgetKit

/// 把熱圖資料寫到 App Group，讓熱圖小工具重畫（對應 Android 的 FlexApp.keepWidgetsFresh）。
///
/// 什麼時候寫：每次資料改變（AppModel.afterChange）、App 打開與回到前景、App 進背景。
/// 內容沒變就不寫、也不叫小工具重畫（WidgetKit 有每天重畫次數的上限）。
@MainActor
enum WidgetSync {
    /// 最多保留多少週：小工具最大的尺寸也畫不到一年。
    private static let maxWeeks = 53
    private static var last: HeatmapSnapshot?

    static func update(_ board: HabitBoard) {
        let snapshot = makeSnapshot(board)
        guard snapshot != last else { return }
        guard snapshot.save() else { return } // 沒有 App Group（實機免費帳號）就什麼都不做
        last = snapshot
        WidgetCenter.shared.reloadTimelines(ofKind: HeatmapSnapshot.widgetKind)
    }

    static func makeSnapshot(_ board: HabitBoard) -> HeatmapSnapshot {
        let today = board.today
        let current = board.current
        let earliest = today.weekStart.plusWeeks(1 - maxWeeks)
        func range(from first: Day) -> [Day] {
            let start = max(first, earliest)
            return Array(start...today)
        }

        let overviewDays = range(from: current.map(\.firstDay).min() ?? today)
        var rows = [HeatmapSnapshot.Row(
            id: HeatmapSnapshot.overviewId,
            name: "全部習慣",
            detail: "今天達成 \(current.filter { $0.done(today) }.count) / \(current.count) 個",
            start: overviewDays.first?.epochDay ?? today.epochDay,
            levels: overviewDays.map { overviewLevel(current, $0) },
            metWeeks: nil
        )]
        for p in current {
            let days = range(from: p.firstDay)
            let mondays = Set(days.map(\.weekStart))
            let week = today.weekStart
            rows.append(HeatmapSnapshot.Row(
                id: p.habit.id,
                name: p.habit.name,
                detail: "本週 \(p.daysDone(week)) / \(p.weekTarget(week)) 天",
                start: days.first?.epochDay ?? today.epochDay,
                levels: days.map(p.level),
                metWeeks: mondays.filter(p.weekMet).map(\.epochDay).sorted()
            ))
        }
        return HeatmapSnapshot(today: today.epochDay, rows: rows)
    }
}
