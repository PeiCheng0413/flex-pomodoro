import AppIntents
import SwiftUI
import WidgetKit

/// 熱圖小工具（對應 Android 的 widget/HeatmapWidgets）：可以選「全部習慣」或單一習慣，小、中、大三種尺寸。
/// 長按小工具 › 編輯小工具 選習慣。資料是 App 寫在 App Group 裡的 HeatmapSnapshot，這裡只負責畫。
struct HeatmapWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: HeatmapSnapshot.widgetKind, intent: SelectHabitIntent.self, provider: HeatmapProvider()) { entry in
            HeatmapWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("習慣熱圖")
        .description("全部習慣或單一習慣的每日紀錄。")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

// MARK: - 設定：選哪個習慣

/// 小工具設定裡的一個選項（全部習慣或某個習慣）。
struct HabitChoice: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "習慣"
    static var defaultQuery = HabitChoiceQuery()

    var id: Int
    var name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }

    static let overview = HabitChoice(id: HeatmapSnapshot.overviewId, name: "全部習慣")
}

struct HabitChoiceQuery: EntityQuery {
    /// 選項來自 App 最後一次寫的資料；還沒有資料時只有「全部習慣」。
    private func all() -> [HabitChoice] {
        guard let rows = HeatmapSnapshot.load()?.rows, !rows.isEmpty else { return [.overview] }
        return rows.map { HabitChoice(id: $0.id, name: $0.name) }
    }

    func entities(for identifiers: [Int]) async throws -> [HabitChoice] {
        all().filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [HabitChoice] { all() }

    func defaultResult() async -> HabitChoice? { .overview }
}

struct SelectHabitIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "選擇習慣"
    static var description = IntentDescription("熱圖要顯示哪個習慣。")

    @Parameter(title: "習慣")
    var habit: HabitChoice?
}

// MARK: - 時間軸

struct HeatmapEntry: TimelineEntry {
    let date: Date
    let snapshot: HeatmapSnapshot?
    let rowId: Int
}

struct HeatmapProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> HeatmapEntry {
        HeatmapEntry(date: .now, snapshot: .sample, rowId: HeatmapSnapshot.overviewId)
    }

    func snapshot(for configuration: SelectHabitIntent, in context: Context) async -> HeatmapEntry {
        // 小工具藝廊的預覽：還沒有資料時用範例資料，讓人看得出長什麼樣子
        let data = HeatmapSnapshot.load() ?? (context.isPreview ? .sample : nil)
        return HeatmapEntry(date: .now, snapshot: data, rowId: configuration.habit?.id ?? HeatmapSnapshot.overviewId)
    }

    func timeline(for configuration: SelectHabitIntent, in context: Context) async -> Timeline<HeatmapEntry> {
        let entry = HeatmapEntry(date: .now, snapshot: HeatmapSnapshot.load(), rowId: configuration.habit?.id ?? HeatmapSnapshot.overviewId)
        // 資料變了 App 會叫小工具重畫；這裡只要在午夜換日時重畫一次（「今天」的格子往後移一格）
        let midnight = Calendar.current.startOfDay(for: .now.addingTimeInterval(86_400))
        return Timeline(entries: [entry], policy: .after(midnight))
    }
}

// MARK: - 畫面

struct HeatmapWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: HeatmapEntry

    var body: some View {
        if let snapshot = entry.snapshot {
            // 選的習慣被封存或合併掉了，就退回總覽
            let row = snapshot.row(entry.rowId) ?? snapshot.rows.first
            if let row {
                content(row, today: max(EpochDay.of(entry.date), snapshot.today))
            } else {
                message("還沒有習慣")
            }
        } else if HeatmapSnapshot.fileURL == nil {
            message("小工具需要付費開發者帳號（App Group）才能讀到資料")
        } else {
            message("打開「彈性蕃茄鐘」一次，熱圖就會出現")
        }
    }

    @ViewBuilder
    private func content(_ row: HeatmapSnapshot.Row, today: Int) -> some View {
        switch family {
        case .systemMedium:
            // 中尺寸是扁長條：名字放左邊，熱圖佔右邊整個高度
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.name).font(.headline).lineLimit(2)
                    Text(row.detail).font(.footnote).foregroundStyle(.secondary).lineLimit(3)
                }
                .frame(width: 84, alignment: .leading)
                WidgetHeatGrid(row: row, today: today, maxCell: 16, showLabels: true)
            }
        default:
            let large = family == .systemLarge
            VStack(alignment: .leading, spacing: large ? 10 : 6) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(row.name).font(large ? .title3.bold() : .subheadline.bold()).lineLimit(1)
                    Text(row.detail).font(large ? .subheadline : .caption).foregroundStyle(.secondary).lineLimit(1)
                }
                WidgetHeatGrid(row: row, today: today, maxCell: large ? 25 : 14, showLabels: large)
                if large {
                    WidgetLegend(overview: row.id == HeatmapSnapshot.overviewId)
                }
            }
        }
    }

    private func message(_ text: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: "square.grid.3x3.fill").font(.title2).foregroundStyle(StateColor.rest.color)
            Text(text).font(.footnote).multilineTextAlignment(.center).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// 小工具裡的熱圖：一欄一週、星期一在上、最右邊是本週。
/// 格子大小依可用的高度決定（最大 maxCell），寬度放得下幾週就畫幾週，零頭平分到左右讓熱圖置中。
/// 和 App 的 Heatmap 版面相同，但不能捲動、不能點，所以用一般的 View 疊起來（不用 Canvas）。
private struct WidgetHeatGrid: View {
    let row: HeatmapSnapshot.Row
    let today: Int
    let maxCell: CGFloat
    let showLabels: Bool

    var body: some View {
        GeometryReader { geo in
            let grid = FittedHeatGrid(row: row, today: today, cell: maxCell, showLabels: showLabels)
            let fitted = grid.fitting(height: geo.size.height)
            fitted
                .frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
        }
    }
}

private struct FittedHeatGrid: View {
    let row: HeatmapSnapshot.Row
    let today: Int
    let cell: CGFloat
    let showLabels: Bool

    private var gap: CGFloat { cell > 15 ? 4 : cell > 10 ? 3 : 2 }
    private var step: CGFloat { cell + gap }
    private var gutter: CGFloat { showLabels ? 16 : 0 }
    private var labelSize: CGFloat { cell > 20 ? 12 : 9 }
    private var monthRow: CGFloat { showLabels ? labelSize + 5 : 0 }
    private var hasWeekDots: Bool { row.metWeeks != nil }
    private var dotRow: CGFloat { hasWeekDots ? 9 : 0 }
    private var height: CGFloat { monthRow + step * 7 - gap + dotRow }

    /// 縮到放得進這個高度（格子不小於 6pt）。
    func fitting(height available: CGFloat) -> FittedHeatGrid {
        var g = self
        while g.cell > 6 && g.height > available { g = FittedHeatGrid(row: row, today: today, cell: g.cell - 1, showLabels: showLabels) }
        return g
    }

    var body: some View {
        GeometryReader { geo in
            let weeks = max(1, Int((geo.size.width - gutter + gap) / step))
            let thisWeek = EpochDay.weekStart(today)
            HStack(alignment: .top, spacing: 0) {
                if showLabels {
                    VStack(alignment: .leading, spacing: 0) {
                        Color.clear.frame(height: monthRow)
                        ForEach(0..<7, id: \.self) { r in
                            Text(["一", "", "三", "", "五", "", ""][r])
                                .font(.system(size: labelSize))
                                .foregroundStyle(.secondary)
                                .frame(height: cell)
                                .padding(.bottom, gap)
                        }
                    }
                    .frame(width: gutter, alignment: .leading)
                }
                HStack(alignment: .top, spacing: gap) {
                    ForEach(0..<weeks, id: \.self) { col in
                        column(monday: thisWeek - (weeks - 1 - col) * 7)
                    }
                }
            }
            .frame(width: geo.size.width)
        }
        .frame(height: height)
    }

    private func column(monday: Int) -> some View {
        VStack(spacing: gap) {
            if showLabels {
                // 月份標在包含 1 號的那一欄
                let first = (0..<7).map { monday + $0 }.first { EpochDay.monthDay($0).day == 1 }
                Text(first.map { "\(EpochDay.monthDay($0).month)月" } ?? "")
                    .font(.system(size: labelSize))
                    .foregroundStyle(.secondary)
                    .fixedSize()
                    .frame(width: cell, height: monthRow - gap, alignment: .leading)
            }
            ForEach(0..<7, id: \.self) { r in
                let day = monday + r
                RoundedRectangle(cornerRadius: cell * 0.2, style: .continuous)
                    .fill(day > today ? Color.clear : HeatColors.color(row.level(day)))
                    .overlay {
                        if day == today {
                            RoundedRectangle(cornerRadius: cell * 0.2, style: .continuous).strokeBorder(Color.primary, lineWidth: 1)
                        }
                    }
                    .frame(width: cell, height: cell)
            }
            if hasWeekDots {
                Circle()
                    .fill(row.weekMet(monday) ? HeatColors.color(3) : .clear)
                    .frame(width: 5, height: 5)
                    .frame(height: dotRow - gap)
            }
        }
    }
}

private struct WidgetLegend: View {
    let overview: Bool

    var body: some View {
        let labels = overview ? ["沒做", "有做", "達成部分", "全部達成"] : ["沒做", "未滿一半", "一半以上", "達成"]
        HStack(spacing: 10) {
            ForEach(0..<4, id: \.self) { i in
                HStack(spacing: 3) {
                    RoundedRectangle(cornerRadius: 2).fill(HeatColors.color(i)).frame(width: 10, height: 10)
                    Text(labels[i])
                }
            }
            if !overview {
                HStack(spacing: 3) {
                    Circle().fill(HeatColors.color(3)).frame(width: 5, height: 5)
                    Text("週達標")
                }
            }
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
}

extension HeatmapSnapshot {
    /// 小工具藝廊預覽用的假資料（固定亂數，每次看起來一樣）。
    static var sample: HeatmapSnapshot {
        let today = EpochDay.of(.now)
        let start = EpochDay.weekStart(today) - 52 * 7
        var seed: UInt64 = 42
        let levels = (start...today).map { _ -> Int in
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Int(seed >> 33) % 4
        }
        return HeatmapSnapshot(today: today, rows: [
            Row(id: overviewId, name: "全部習慣", detail: "今天達成 1 / 3 個", start: start, levels: levels, metWeeks: nil),
        ])
    }
}
