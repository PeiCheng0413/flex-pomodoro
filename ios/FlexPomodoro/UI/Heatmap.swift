import SwiftUI

/// GitHub 式熱圖：一欄一週（星期一在上），最新的一週在最右邊（對應 Android 的 ui/Heatmap.kt）。
/// 資料比畫面寬時可以往左滑看更早的週；比畫面窄時往前補空白週，把寬度填滿。
///
/// 為什麼用 Canvas：一年有 365 格，每格一個 View 會很重；Canvas 一次畫完，點擊再用座標換算是哪一天。
struct Heatmap: View {
    let today: Day
    let firstDay: Day
    let level: (Day) -> Int
    /// 每欄下方的週達標圓點（只畫達標的週）；nil 表示不畫。
    var weekMet: ((Day) -> Bool)?
    var cell: CGFloat = 16
    var gap: CGFloat = 3
    var selected: Day?
    /// 點某一天（今天以後的格子不能點）；nil 表示熱圖不能點。
    var onDayTap: ((Day) -> Void)?

    private let gutter: CGFloat = 20
    private let monthRow: CGFloat = 16
    private var marker: CGFloat { weekMet == nil ? 0 : 12 }
    private var step: CGFloat { cell + gap }
    private var height: CGFloat { monthRow + step * 7 - gap + marker }

    var body: some View {
        GeometryReader { geo in
            let fit = max(1, Int((geo.size.width - gutter + gap) / step))
            let thisWeek = today.weekStart
            let dataWeeks = (thisWeek.epochDay - firstDay.weekStart.epochDay) / 7 + 1
            let weeks = max(fit, dataWeeks)
            let start = thisWeek.plusWeeks(1 - weeks)
            HStack(spacing: 0) {
                // 星期標籤固定在左邊，不跟著滑動
                Canvas { ctx, _ in
                    for (row, text) in [(0, "一"), (2, "三"), (4, "五")] {
                        ctx.draw(label(text), at: CGPoint(x: 0, y: monthRow + step * CGFloat(row) + cell / 2), anchor: .leading)
                    }
                    // 週達標圓點那一列標「週」，跟日期格子區分開
                    if weekMet != nil {
                        ctx.draw(label("週"), at: CGPoint(x: 0, y: monthRow + step * 7 - gap + marker / 2), anchor: .leading)
                    }
                }
                .frame(width: gutter, height: height)
                .accessibilityHidden(true)

                ScrollView(.horizontal, showsIndicators: false) {
                    grid(start: start, weeks: weeks)
                }
                .defaultScrollAnchor(.trailing)
                // 放得下就不讓它彈，左右滑才會交給外層的分頁（總覽卡片可以滑到單一習慣）
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            }
        }
        .frame(height: height)
    }

    private func label(_ text: String) -> Text {
        Text(text).font(.system(size: 11)).foregroundStyle(.secondary)
    }

    private func grid(start: Day, weeks: Int) -> some View {
        let canvas = Canvas { ctx, _ in
            var lastLabelCol = -10
            for col in 0..<weeks {
                let monday = start.plusWeeks(col)
                let x = CGFloat(col) * step
                // 月份標在包含 1 號的那一欄
                if let first = (0..<7).map({ monday.plusDays($0) }).first(where: { $0.dayOfMonth == 1 }), col - lastLabelCol >= 3 {
                    ctx.draw(label("\(first.month)月"), at: CGPoint(x: x, y: 0), anchor: .topLeading)
                    lastLabelCol = col
                }
                for row in 0..<7 {
                    let date = monday.plusDays(row)
                    if date > today { break }
                    let rect = CGRect(x: x, y: monthRow + CGFloat(row) * step, width: cell, height: cell)
                    let shape = Path(roundedRect: rect, cornerRadius: cell * 0.2)
                    ctx.fill(shape, with: .color(HeatColors.color(level(date))))
                    if date == selected {
                        ctx.stroke(Path(roundedRect: rect.insetBy(dx: 1, dy: 1), cornerRadius: cell * 0.2), with: .color(.accentColor), lineWidth: 2)
                    } else if date == today {
                        ctx.stroke(shape, with: .color(.primary), lineWidth: 1)
                    }
                }
                // 達標的週在欄下方畫圓點；沒達標留空，不畫成像格子的東西
                if let weekMet, weekMet(monday) {
                    let center = CGPoint(x: x + cell / 2, y: monthRow + 7 * step - gap + marker / 2)
                    ctx.fill(Path(ellipseIn: CGRect(x: center.x - 3, y: center.y - 3, width: 6, height: 6)), with: .color(HeatColors.color(3)))
                }
            }
        }
        .frame(width: step * CGFloat(weeks) - gap, height: height)
        .accessibilityElement()
        .accessibilityLabel("熱圖")

        return Group {
            if let onDayTap {
                canvas
                    .contentShape(Rectangle())
                    .onTapGesture { p in
                        let col = Int(p.x / step), row = Int((p.y - monthRow) / step)
                        guard p.y >= monthRow, (0..<7).contains(row), (0..<weeks).contains(col) else { return }
                        let date = start.plusDays(col * 7 + row)
                        if date <= today { onDayTap(date) }
                    }
            } else {
                canvas
            }
        }
    }
}

/// 週曆與月曆共用的日期格子：格子裡是日期，顏色階和熱圖一樣，達成的那天亮成綠色。
/// 今天加外框，還沒到的日子只畫淡框；有 onTap 時今天以前的格子可以點（點擊會輕震）。
struct DayCell: View {
    let date: Day
    let today: Day
    let level: Int
    var onTap: ((Day) -> Void)?

    @State private var taps = 0

    private var future: Bool { date > today }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        // 先決定正方形（寬度平分），再把數字疊上去，七格才會和星期標題對齊
        let content = shape
            .fill(future ? Color.clear : HeatColors.color(level))
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .overlay {
                Text("\(date.dayOfMonth)")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(future ? AnyShapeStyle(.secondary) : level == 3 ? AnyShapeStyle(Color(light: 0xFFFFFF, dark: 0x0B1F0D)) : AnyShapeStyle(.primary))
            }
            .overlay {
                if date == today {
                    shape.strokeBorder(Color.primary, lineWidth: 2)
                } else if future {
                    shape.strokeBorder(Color(.separator), lineWidth: 1)
                }
            }
            .contentShape(shape)

        if let onTap, !future {
            Button {
                taps += 1
                onTap(date)
            } label: {
                content
            }
            .buttonStyle(.borderless)
            .tint(.primary)
            .sensoryFeedback(.impact(weight: .light), trigger: taps)
            .accessibilityLabel("\(date.month)月\(date.dayOfMonth)日")
            .accessibilityHint("點一下切換補登狀態")
        } else {
            content
        }
    }
}

private struct WeekdayHeader: View {
    var highlight: Int?

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<7, id: \.self) { i in
                Text(["一", "二", "三", "四", "五", "六", "日"][i])
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(i == highlight ? .primary : .secondary)
                    .frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }
}

/// 一週七格（星期一到日）。weekStart 是那週的星期一。
struct WeekStrip: View {
    let weekStart: Day
    let today: Day
    let level: (Day) -> Int
    var onDayTap: ((Day) -> Void)?

    var body: some View {
        VStack(spacing: 4) {
            WeekdayHeader(highlight: today.weekStart == weekStart ? today.weekday - 1 : nil)
            HStack(spacing: 6) {
                ForEach(0..<7, id: \.self) { i in
                    let d = weekStart.plusDays(i)
                    DayCell(date: d, today: today, level: d > today ? 0 : level(d), onTap: onDayTap)
                }
            }
        }
    }
}

/// 補登月曆，外觀照系統「行事曆」與日期選擇器：左上「2026年11月」、右上 ‹ ›，
/// 日期只是數字，沒有格子底色；今天的數字是紅色，選到的那天墊一個實心圓。
/// 完成程度畫成數字外圈的進度環（未滿一半、一半以上），達成是實心綠圓，
/// 不靠深淺分辨，年長者看得出差別。
struct CompletionCalendar: View {
    let month: YearMonth
    let today: Day
    let selected: Day?
    let level: (Day) -> Int
    let onMonthChange: (YearMonth) -> Void
    let onSelect: (Day) -> Void

    private var canNext: Bool { month < YearMonth(today) }

    /// body 是兩個並排的 view，放在 List 裡會變成兩列：月份標題一列、日期格一列。
    /// 一定要分開：同一列裡同時有 Button 和 onTapGesture 時，按鈕的動作會延遲到下一次點擊才觸發。
    var body: some View {
        header
            .listRowSeparator(.hidden)
            .padding(.bottom, -8)
        grid
    }

    private var header: some View {
        HStack(spacing: 4) {
            // 點月份回到這個月（跟系統日期選擇器一樣，標題本身可以點）
            Button { onMonthChange(YearMonth(today)) } label: {
                Text(verbatim: "\(month.year)年\(month.month)月")
                    .font(.title3.bold())
                    .monospacedDigit()
                    .foregroundStyle(Color.primary)
            }
            .accessibilityHint("回到這個月")
            Spacer()
            Button { onMonthChange(month.plusMonths(-1)) } label: {
                Image(systemName: "chevron.left").frame(width: 44, height: 44)
            }
            .accessibilityLabel("上個月")
            Button { onMonthChange(month.plusMonths(1)) } label: {
                Image(systemName: "chevron.right").frame(width: 44, height: 44)
            }
            .disabled(!canNext)
            .accessibilityLabel("下個月")
        }
        .font(.title3.weight(.semibold))
        .buttonStyle(.borderless)
    }

    private var grid: some View {
        let gridStart = month.firstDay.weekStart
        let weeks = (month.lastDay.weekStart.epochDay - gridStart.epochDay) / 7 + 1
        return VStack(spacing: 8) {
            WeekdayHeader()
            VStack(spacing: 2) {
                ForEach(0..<weeks, id: \.self) { w in
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { i in
                            let d = gridStart.plusWeeks(w).plusDays(i)
                            if YearMonth(d) == month {
                                CalendarDay(date: d, today: today, level: d > today ? levelNone : level(d), selected: d == selected, onSelect: onSelect)
                            } else {
                                Color.clear.frame(maxWidth: .infinity).frame(height: CalendarDay.height)
                            }
                        }
                    }
                }
            }
            // 不做左右滑換月：在 List 裡加拖曳手勢會擋住從月曆上開始的上下捲動，換月只用 ‹ ›

            CompletionLegend().padding(.top, 4)
        }
    }
}

/// 月曆上的一天：數字＋完成程度的外圈。
private struct CalendarDay: View {
    static let height: CGFloat = 52
    static let ring: CGFloat = 42

    let date: Day
    let today: Day
    let level: Int
    let selected: Bool
    let onSelect: (Day) -> Void

    @State private var taps = 0

    private var future: Bool { date > today }
    private var isToday: Bool { date == today }

    var body: some View {
        // 用 onTapGesture 而不是 Button：List 裡一整片 Button 會吃掉從月曆上開始的上下捲動，
        // 點擊手勢不會；VoiceOver 靠下面的 trait 與 action 一樣當按鈕用。
        ZStack {
            CompletionMark(level: level, size: Self.ring)
            if selected {
                // 系統行事曆選到的日子：實心圓；今天用紅色，其他用主文字色
                Circle()
                    .fill(isToday ? Color.red : Color.primary)
                    .frame(width: level == levelDone ? Self.ring - 10 : Self.ring - 12)
            }
            Text("\(date.dayOfMonth)")
                .font(.title3.weight(isToday || selected ? .bold : .regular))
                .monospacedDigit()
                .minimumScaleFactor(0.6)
                .foregroundStyle(numberStyle)
        }
        .frame(maxWidth: .infinity)
        .frame(height: Self.height)
        .contentShape(Rectangle())
        .onTapGesture(perform: select)
        .sensoryFeedback(.selection, trigger: taps)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(date.month)月\(date.dayOfMonth)日，\(completionWords[level])")
        .accessibilityAddTraits(future ? [] : .isButton)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityAction(.default, select)
    }

    private func select() {
        guard !future else { return }
        taps += 1
        onSelect(date)
    }

    private var numberStyle: AnyShapeStyle {
        if selected { return AnyShapeStyle(Color(.systemBackground)) }
        if level == levelDone { return AnyShapeStyle(Color.white) }
        if isToday { return AnyShapeStyle(Color.red) }
        if future { return AnyShapeStyle(Color(.tertiaryLabel)) }
        return AnyShapeStyle(Color.primary)
    }
}

/// 完成程度四階的文字（圖例與 VoiceOver 共用）。
let completionWords = ["沒做", "未滿一半", "一半以上", "達成"]

/// 完成程度的記號：沒做什麼都不畫；未滿一半、一半以上是灰底上的綠色進度環；達成是實心綠圓。
struct CompletionMark: View {
    let level: Int
    let size: CGFloat
    var line: CGFloat = 4

    var body: some View {
        let green = StateColor.rest.color
        ZStack {
            switch level {
            case levelLow, levelHigh:
                Circle().stroke(Color(.systemGray4), lineWidth: line)
                Circle()
                    .trim(from: 0, to: level == levelLow ? 0.3 : 0.7)
                    .stroke(green, style: StrokeStyle(lineWidth: line, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            case levelDone:
                Circle().fill(green)
            default:
                EmptyView()
            }
        }
        .frame(width: size - line, height: size - line)
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// 月曆下方的圖例：四種完成程度各一個小記號。
private struct CompletionLegend: View {
    var body: some View {
        FlowLayout(spacing: 14, lineSpacing: 6) {
            ForEach(0..<4, id: \.self) { lv in
                HStack(spacing: 5) {
                    if lv == levelNone {
                        Circle().strokeBorder(Color(.systemGray4), style: StrokeStyle(lineWidth: 1.5, dash: [2, 2]))
                            .frame(width: 16, height: 16)
                    } else {
                        CompletionMark(level: lv, size: 16, line: 3)
                    }
                    Text(completionWords[lv])
                }
            }
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
    }
}

/// 「‹ 10/20–10/26 ›」上一頁／下一頁的標題列，按鈕夠大給手指按。點中間的文字觸發 onLabelTap（例如回到本週）。
struct PagerHeader: View {
    let label: String
    let onPrev: () -> Void
    let onNext: () -> Void
    let canNext: Bool
    var onLabelTap: (() -> Void)?

    var body: some View {
        HStack {
            Button(action: onPrev) {
                Image(systemName: "chevron.left").frame(width: 44, height: 44)
            }
            .accessibilityLabel("上一頁")
            Spacer()
            Button { onLabelTap?() } label: {
                Text(label).font(.headline).monospacedDigit().foregroundStyle(Color.primary)
            }
            .disabled(onLabelTap == nil)
            Spacer()
            Button(action: onNext) {
                Image(systemName: "chevron.right").frame(width: 44, height: 44)
            }
            .disabled(!canNext)
            .accessibilityLabel("下一頁")
        }
        .font(.title3.weight(.semibold))
        .buttonStyle(.borderless)
    }
}

/// 熱圖下方的圖例。
struct HeatLegend: View {
    let labels: [String]
    var weekDot = false

    var body: some View {
        FlowLayout(spacing: 12, lineSpacing: 6) {
            ForEach(Array(labels.enumerated()), id: \.offset) { i, text in
                HStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 2).fill(HeatColors.color(i)).frame(width: 12, height: 12)
                    Text(text)
                }
            }
            if weekDot {
                HStack(spacing: 4) {
                    Circle().fill(HeatColors.color(3)).frame(width: 6, height: 6).frame(width: 12, height: 12)
                    Text("那週達標")
                }
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
    }
}

/// 放不下就換行的橫向排列（SwiftUI 沒有內建的 FlowRow）。
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        return CGSize(width: rows.map(\.width).max() ?? 0, height: rows.reduce(0) { $0 + $1.height } + lineSpacing * CGFloat(max(rows.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for i in row.items {
                let size = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: .unspecified)
                x += size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }

    private struct Row {
        var items: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows = [Row()]
        for i in subviews.indices {
            let size = subviews[i].sizeThatFits(.unspecified)
            if !rows[rows.count - 1].items.isEmpty && rows[rows.count - 1].width + spacing + size.width > width {
                rows.append(Row())
            }
            var row = rows[rows.count - 1]
            row.width += (row.items.isEmpty ? 0 : spacing) + size.width
            row.height = max(row.height, size.height)
            row.items.append(i)
            rows[rows.count - 1] = row
        }
        return rows
    }
}
