import SwiftUI

/// 習慣首頁（兼統計）：總覽熱圖、每個習慣的卡片、未歸類紀錄、已封存的習慣。
/// 點卡片推進詳細頁補登與看紀錄。
struct HabitsView: View {
    @Environment(AppModel.self) private var model
    @Binding var path: [HabitRoute]
    let onGoTimer: () -> Void
    let onSettings: () -> Void
    @State private var creating = false

    var body: some View {
        NavigationStack(path: $path) {
            NowView { now in
                content(model.board(now: now))
            }
            .navigationTitle("習慣")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: onSettings) { Image(systemName: "gearshape") }
                        .accessibilityLabel("設定")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { creating = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel("新增習慣")
                }
            }
            .navigationDestination(for: HabitRoute.self) { route in
                switch route {
                case .habit(let id): HabitDetailView(habitId: id, path: $path)
                case .unassigned: UnassignedView()
                }
            }
            .sheet(isPresented: $creating) { HabitEditor(habit: nil) }
        }
    }

    @ViewBuilder
    private func content(_ board: HabitBoard) -> some View {
        if board.all.isEmpty && board.unassigned.isEmpty {
            ContentUnavailableView {
                Label("還沒有習慣", systemImage: "calendar.badge.plus")
            } description: {
                Text("新增一個習慣，設定每天要做幾分鐘、每週要做幾天。")
            } actions: {
                Button("新增習慣") { creating = true }
                    .buttonStyle(.borderedProminent)
            }
        } else {
            ScrollView {
                LazyVStack(spacing: 16) {
                    if !board.current.isEmpty { OverviewCard(board: board) }
                    ForEach(board.current, id: \.habit.id) { p in
                        HabitCard(progress: p, onOpen: { path.append(.habit(p.habit.id)) }, onGoTimer: onGoTimer)
                    }
                    Button { creating = true } label: {
                        Label("新增習慣", systemImage: "plus").frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)

                    if !board.unassigned.isEmpty || !board.archived.isEmpty {
                        MoreList(board: board, path: $path)
                    }
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
        }
    }
}

/// 最上方的總覽熱圖，可以左右滑：第一頁是所有習慣合併，往左滑每頁一個習慣（含週達標圓點）。
/// 下方的圓點是頁碼（和系統「天氣」「健康」的分頁圓點一樣），點圓點也能換頁。
///
/// 用 ScrollView＋paging 而不是 TabView(.page)：TabView 要寫死高度，
/// 這裡每頁高度不同（單一習慣多一列週達標圓點），HStack 會自動取最高的那頁。
private struct OverviewCard: View {
    let board: HabitBoard
    /// 目前在第幾頁（0 是全部）。scrollPosition 用 id 對應到頁面，滑動時自動更新。
    @State private var page: Int? = 0

    var body: some View {
        let current = board.current
        let today = board.today
        VStack(spacing: 6) {
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 0) {
                    pageView(
                        title: "全部習慣",
                        detail: "今天達成 \(current.filter { $0.done(today) }.count) / \(current.count) 個",
                        heatmap: Heatmap(today: today, firstDay: current.map(\.firstDay).min() ?? today, level: { overviewLevel(current, $0) }, cell: 14),
                        legend: HeatLegend(labels: ["沒做", "有做", "達成部分", "全部達成"])
                    )
                    .id(0)
                    ForEach(Array(current.enumerated()), id: \.element.habit.id) { i, p in
                        pageView(
                            title: p.habit.name,
                            detail: weekLine(p),
                            heatmap: Heatmap(today: today, firstDay: p.firstDay, level: p.level, weekMet: p.weekMet, cell: 14),
                            legend: HeatLegend(labels: completionWords, weekDot: true)
                        )
                        .id(i + 1)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $page)
            .scrollIndicators(.hidden)

            PageDots(count: current.count + 1, page: page ?? 0) { i in
                withAnimation { page = i }
            }
        }
        .padding(.top, 16)
        .padding(.bottom, 4)
        .frame(maxWidth: .infinity)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    /// 一頁：標題、一行說明、熱圖、圖例。containerRelativeFrame 讓每頁剛好一張卡片寬。
    private func pageView(title: String, detail: String, heatmap: Heatmap, legend: HeatLegend) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.title3.bold()).lineLimit(1)
                Text(detail).foregroundStyle(.secondary)
            }
            heatmap
            legend
        }
        .padding(.horizontal, 16)
        .containerRelativeFrame(.horizontal)
        .accessibilityElement(children: .contain)
    }

    private func weekLine(_ p: HabitProgress) -> String {
        let week = p.today.weekStart
        var s = "本週 \(p.daysDone(week)) / \(p.weekTarget(week)) 天"
        if p.streakWeeks > 0 { s += " · 連續 \(p.streakWeeks) 週達標" }
        return s
    }
}

/// 分頁圓點。每個圓點的點擊範圍放大到 28pt，手指好按。
private struct PageDots: View {
    let count: Int
    let page: Int
    let onSelect: (Int) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<count, id: \.self) { i in
                Button { onSelect(i) } label: {
                    Circle()
                        .fill(i == page ? Color.primary : Color(.systemGray3))
                        .frame(width: 8, height: 8)
                        .frame(width: 22, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("第 \(page + 1) 頁，共 \(count) 頁")
        .accessibilityAdjustableAction { dir in
            switch dir {
            case .increment: onSelect(min(page + 1, count - 1))
            case .decrement: onSelect(max(page - 1, 0))
            @unknown default: break
            }
        }
    }
}

private struct HabitCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    let progress: HabitProgress
    let onOpen: () -> Void
    let onGoTimer: () -> Void
    /// 週曆顯示哪一週；nil 是本週。離開 App 再回來就回到本週。
    @State private var shownWeek: Day?

    var body: some View {
        let p = progress
        let today = p.today
        let goal = p.goal(today)
        let work = p.workMs(today)
        let thisWeek = today.weekStart
        let week = shownWeek ?? thisWeek
        let active = model.snapshot

        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                HStack(spacing: 6) {
                    Text(p.habit.name).font(.title3.bold()).lineLimit(1)
                    Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(.tertiary)
                }
                Spacer()
                if active?.session.habitId == p.habit.id {
                    Button("計時中", action: onGoTimer)
                        .buttonStyle(.bordered)
                } else {
                    Button {
                        model.start(habit: p.habit, breakPercent: p.habit.breakPercent)
                        onGoTimer()
                    } label: {
                        Label("開始", systemImage: "play.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(active != nil)
                }
            }
            .buttonBorderShape(.capsule)

            // 週曆可以往回翻，補標忘記的日子；中間的日期點一下回到本週
            PagerHeader(
                label: weekRange(week, thisWeek: thisWeek),
                onPrev: { shownWeek = week.plusWeeks(-1) },
                onNext: { shownWeek = week.plusWeeks(1) == thisWeek ? nil : week.plusWeeks(1) },
                canNext: week < thisWeek,
                onLabelTap: { shownWeek = nil }
            )
            WeekStrip(weekStart: week, today: today, level: p.level) { date in
                model.setMark(p.habit.id, date, p.markAfterTap(date))
            }

            // 目標頻率一行：左邊是簡寫的目標，右邊是週曆那一週的進度
            HStack {
                Text(goal.shortLabel).lineLimit(1)
                Spacer()
                Text(weekShort(p, week, isThisWeek: week == thisWeek))
                    .foregroundStyle(p.weekMet(week) ? StateColor.rest.color : .secondary)
            }
            .font(.body)

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("今天 \(work / minuteMs) / \(goal.dailyMinutes) 分").foregroundStyle(.secondary)
                    Spacer()
                    if p.done(today) {
                        Text("已達成").font(.subheadline.bold()).foregroundStyle(StateColor.rest.color)
                    }
                }
                ProgressView(value: min(Double(work) / Double(goal.dailyMs), 1))
                    .tint(StateColor.rest.color)
                    .scaleEffect(x: 1, y: 2, anchor: .center)
                    .padding(.vertical, 2)
            }
        }
        .card()
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
        .accessibilityAction(named: "打開詳細頁", onOpen)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { shownWeek = nil }
        }
    }

    /// 卡片右側的週進度：本週「本週 3/5 · 連續2週」，往回翻時「那週 4/5」。
    private func weekShort(_ p: HabitProgress, _ week: Day, isThisWeek: Bool) -> String {
        var s = "\(isThisWeek ? "本週" : "那週") \(p.daysDone(week))/\(p.weekTarget(week))"
        if isThisWeek && p.streakWeeks > 0 { s += " · 連續\(p.streakWeeks)週" }
        return s
    }

    /// 週曆標題：「本週 10/26–11/1」或「10/19–10/25」。
    private func weekRange(_ week: Day, thisWeek: Day) -> String {
        let end = week.plusDays(6)
        let range = "\(week.month)/\(week.dayOfMonth)–\(end.month)/\(end.dayOfMonth)"
        return week == thisWeek ? "本週 \(range)" : range
    }
}

/// 卡片下方：未歸類、已封存的習慣（iOS 設定式的分組清單）。
private struct MoreList: View {
    let board: HabitBoard
    @Binding var path: [HabitRoute]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !board.unassigned.isEmpty {
                row(title: "未歸類", detail: "\(board.unassigned.count) 筆 · 共 \(formatDurationWords(board.unassigned.reduce(0) { $0 + $1.workMs }))") {
                    path.append(.unassigned)
                }
                .groupBox()
            }
            if !board.archived.isEmpty {
                Text("已封存")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 16)
                    .padding(.top, 8)
                VStack(spacing: 0) {
                    ForEach(Array(board.archived.enumerated()), id: \.element.habit.id) { i, p in
                        if i > 0 { Divider().padding(.leading, 16) }
                        row(title: p.habit.name, detail: "共 \(formatDurationWords(p.totalMs()))") { path.append(.habit(p.habit.id)) }
                    }
                }
                .groupBox()
            }
        }
    }

    private func row(title: String, detail: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title).foregroundStyle(.primary)
                Spacer()
                Text(detail).foregroundStyle(.secondary)
                Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 50)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

extension View {
    /// 卡片外觀：和系統「健康」App 的摘要卡片一樣，圓角、分組背景色。
    func card() -> some View {
        padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    func groupBox() -> some View {
        background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
