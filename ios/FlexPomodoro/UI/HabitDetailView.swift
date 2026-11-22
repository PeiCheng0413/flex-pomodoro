import SwiftUI

/// 習慣詳細頁：目標、本週進度、補登月曆、總時數、每筆紀錄（熱圖在首頁總覽卡片往左滑）。
struct HabitDetailView: View {
    @Environment(AppModel.self) private var model
    let habitId: Int
    @Binding var path: [HabitRoute]

    @State private var selectedDay: Day?
    @State private var monthIndex: Int?
    @State private var editing = false
    @State private var picking: Picking?
    @State private var mergeTarget: Habit?
    @State private var deleting: SessionSummary?

    private enum Picking: Identifiable {
        case merge, move(SessionSummary)
        var id: String {
            switch self {
            case .merge: return "merge"
            case .move(let s): return s.id
            }
        }
    }

    var body: some View {
        NowView { now in
            let board = model.board(now: now)
            if let p = board.of(habitId) {
                list(p, board: board)
            } else {
                // 被合併掉了
                ContentUnavailableView("這個習慣已經不在了", systemImage: "questionmark.folder")
            }
        }
    }

    private func list(_ p: HabitProgress, board: HabitBoard) -> some View {
        let habit = p.habit
        let today = p.today
        let selected = selectedDay ?? today
        let dayGoal = p.goal(selected)
        let month = YearMonth(index: monthIndex ?? YearMonth(today).index)
        let records = board.records(habit.id)
        let others = board.current.map(\.habit).filter { $0.id != habit.id }

        return List {
            Section {
                LabeledContent("目標", value: p.goal(today).shortLabel)
                Text(weekLine(p)).font(.headline)
            }

            // 熱圖移到首頁的總覽卡片（往左滑），這裡只留補登月曆
            Section {
                CompletionCalendar(
                    month: month,
                    today: today,
                    selected: selected,
                    level: p.level,
                    onMonthChange: { monthIndex = $0 == YearMonth(today) ? nil : $0.index },
                    onSelect: { selectedDay = $0 }
                )

                // 選到的那天：分鐘數、狀態，下面直接補登
                VStack(alignment: .leading, spacing: 4) {
                    Text(formatDate(selected) + (selected == today ? " · 今天" : ""))
                        .font(.subheadline).foregroundStyle(.secondary)
                    Text("\(p.workMs(selected) / minuteMs) / \(dayGoal.dailyMinutes) 分" + dayStatus(p, selected))
                        .font(.headline)
                }
                MarkPicker(progress: p, day: selected) { mark in
                    model.setMark(habit.id, selected, mark)
                }
            } header: {
                Text("補登／修改")
            } footer: {
                Text("點日期看那天的紀錄，再選「有做」或「達成」補登。計時紀錄不會被改掉。")
            }

            Section("總時數") {
                LabeledContent("本週", value: formatDurationWords(p.totalMs(from: today.weekStart)))
                LabeledContent("本月", value: formatDurationWords(p.totalMs(from: YearMonth(today).firstDay)))
                LabeledContent("全部", value: formatDurationWords(p.totalMs()))
            }

            Section {
                if records.isEmpty {
                    ContentUnavailableView("還沒有紀錄", systemImage: "clock", description: Text("按「開始」計時後，紀錄會出現在這裡。"))
                }
                ForEach(records) { s in
                    SessionRow(summary: s)
                        .swipeActions(edge: .trailing) {
                            Button("刪除", role: .destructive) { deleting = s }
                            Button("移動") { picking = .move(s) }.tint(.indigo)
                        }
                        .contextMenu {
                            Button("移到其他習慣…", systemImage: "arrow.right.circle") { picking = .move(s) }
                            Button("刪除", systemImage: "trash", role: .destructive) { deleting = s }
                        }
                }
            } header: {
                Text("紀錄")
            } footer: {
                if !records.isEmpty { Text("往左滑可以移動或刪除。") }
            }
        }
        .navigationTitle(habit.name + (habit.archived ? "（已封存）" : ""))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("編輯") { editing = true }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("併入其他習慣…", systemImage: "arrow.triangle.merge") { picking = .merge }
                    Button(habit.archived ? "取消封存" : "封存", systemImage: habit.archived ? "tray.and.arrow.up" : "archivebox") {
                        model.setArchived(habit.id, !habit.archived)
                        model.show(habit.archived ? "已取消封存" : "已封存「\(habit.name)」")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("更多")
            }
        }
        .sheet(isPresented: $editing) { HabitEditor(habit: habit) }
        .sheet(item: $picking) { pick in
            switch pick {
            case .merge:
                HabitPicker(
                    title: "併入其他習慣",
                    message: "「\(habit.name)」的 \(records.count) 筆紀錄會移到選的習慣，目標以對方為準，然後移除「\(habit.name)」。",
                    habits: others
                ) { target in
                    // 等選單 sheet 收完再跳確認，不然確認框會被一起收掉
                    Task {
                        try? await Task.sleep(for: .milliseconds(450))
                        mergeTarget = target
                    }
                }
            case .move(let s):
                HabitPicker(title: "移到其他習慣", habits: others, allowUnassigned: true) { target in
                    model.assign(s.session.id, to: target?.id)
                }
            }
        }
        .confirmationDialog("確定合併？", isPresented: Binding(get: { mergeTarget != nil }, set: { if !$0 { mergeTarget = nil } }), titleVisibility: .visible, presenting: mergeTarget) { target in
            Button("合併到「\(target.name)」", role: .destructive) {
                model.merge(from: habit.id, into: target.id)
                // 原本的頁面換成合併後的習慣
                if !path.isEmpty { path[path.count - 1] = .habit(target.id) }
            }
        } message: { target in
            Text("把「\(habit.name)」併入「\(target.name)」。合併後無法分開。")
        }
        .deleteRecordDialog($deleting)
    }

    private func weekLine(_ p: HabitProgress) -> String {
        let week = p.today.weekStart
        var s = "本週 \(p.daysDone(week)) / \(p.weekTarget(week)) 天"
        if p.streakWeeks > 0 { s += " · 連續 \(p.streakWeeks) 週達標" }
        return s
    }

    private func dayStatus(_ p: HabitProgress, _ d: Day) -> String {
        if p.timedLevel(d) == levelDone { return " · 已達成" }
        switch p.marks[d] {
        case .done: return " · 已達成（手動）"
        case .partial: return " · 有做（手動）"
        case nil: return ""
        }
    }
}

/// 補登某一天：系統分段控制，選項依計時紀錄而定（只能往上加，計時紀錄是事實）。
/// - 那天沒計時：沒做／有做／達成
/// - 有計時但沒達標：有做（照計時）／達成
/// - 計時已達標：不用補登，只顯示一行字
private struct MarkPicker: View {
    let progress: HabitProgress
    let day: Day
    let onChange: (Mark?) -> Void

    private enum Choice: Hashable { case none, partial, done }

    var body: some View {
        let timed = progress.timedLevel(day)
        if timed == levelDone {
            Label("計時已達成，不用補登", systemImage: "checkmark.circle.fill")
                .foregroundStyle(StateColor.rest.color)
        } else {
            let current: Choice = progress.marks[day] == .done ? .done : (progress.marks[day] == .partial || timed > levelNone ? .partial : .none)
            Picker("補登", selection: Binding(get: { current }, set: { choice in
                switch choice {
                case .none: onChange(nil)
                // 計時已經算「有做」，就不用另外存標記
                case .partial: onChange(timed > levelNone ? nil : .partial)
                case .done: onChange(.done)
                }
            })) {
                if timed == levelNone { Text("沒做").tag(Choice.none) }
                Text("有做").tag(Choice.partial)
                Text("達成").tag(Choice.done)
            }
            .pickerStyle(.segmented)
            .controlSize(.large)
            .sensoryFeedback(.selection, trigger: current)
            .padding(.vertical, 4)
        }
    }
}

/// 未歸類：單純計時的紀錄，可以歸入習慣或刪除。
struct UnassignedView: View {
    @Environment(AppModel.self) private var model
    @State private var moving: SessionSummary?
    @State private var deleting: SessionSummary?

    var body: some View {
        NowView { now in
            let board = model.board(now: now)
            List {
                Section {
                    if board.unassigned.isEmpty {
                        ContentUnavailableView("沒有未歸類的紀錄", systemImage: "tray")
                    }
                    ForEach(board.unassigned) { s in
                        SessionRow(summary: s)
                            .swipeActions(edge: .trailing) {
                                Button("刪除", role: .destructive) { deleting = s }
                                Button("歸入") { moving = s }.tint(.indigo)
                            }
                            .contextMenu {
                                Button("歸入習慣…", systemImage: "arrow.right.circle") { moving = s }
                                Button("刪除", systemImage: "trash", role: .destructive) { deleting = s }
                            }
                    }
                } footer: {
                    Text("單純計時的紀錄。歸入習慣後，才會算進那個習慣每天的達成。往左滑可以歸入或刪除。")
                }
            }
            .sheet(item: $moving) { s in
                HabitPicker(title: "歸入習慣", habits: board.current.map(\.habit)) { target in
                    if let target { model.assign(s.session.id, to: target.id) }
                }
            }
        }
        .navigationTitle("未歸類")
        .navigationBarTitleDisplayMode(.inline)
        .deleteRecordDialog($deleting)
    }
}

private extension View {
    /// 刪除紀錄前確認（刪掉就找不回來）。
    func deleteRecordDialog(_ item: Binding<SessionSummary?>) -> some View {
        confirmationDialog(
            "刪除這筆紀錄？",
            isPresented: Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } }),
            titleVisibility: .visible,
            presenting: item.wrappedValue
        ) { s in
            Button("刪除", role: .destructive) { AppModel.shared.deleteSession(s.session.id) }
        } message: { s in
            Text("\(formatDateTime(s.session.startedAt))，工作 \(formatDurationWords(s.workMs))")
        }
    }
}

/// 一筆紀錄：日期、工作時長、輪數、超時、暫停，加上時間軸色帶。
struct SessionRow: View {
    let summary: SessionSummary

    var body: some View {
        let s = summary
        VStack(alignment: .leading, spacing: 6) {
            Text(formatDateTime(s.session.startedAt) + (s.session.autoEnded ? " · 自動結束" : ""))
                .font(.headline)
            Text(detail).font(.subheadline).foregroundStyle(.secondary)
            TimelineStrip(summary: s).frame(height: 12)
        }
        .padding(.vertical, 4)
    }

    private var detail: String {
        var t = "工作 \(formatDuration(summary.workMs)) · \(summary.rounds) 輪"
        if summary.overtimeMs > 0 { t += " · 超時 \(formatDuration(summary.overtimeMs))" }
        if summary.pauseMs > 0 { t += " · 暫停 \(formatDuration(summary.pauseMs))" }
        return t
    }
}

/// 一次專注的時間軸色帶：白＝工作、灰＝暫停、綠＝休息、紅＝超時。
struct TimelineStrip: View {
    let summary: SessionSummary

    var body: some View {
        Canvas { ctx, size in
            let start = summary.session.startedAt
            let span = CGFloat(max(summary.end - start, 1))
            func bar(_ from: Int, _ to: Int, _ color: Color) {
                let x0 = CGFloat(from - start) / span * size.width
                let x1 = CGFloat(to - start) / span * size.width
                if x1 > x0 { ctx.fill(Path(CGRect(x: x0, y: 0, width: x1 - x0, height: size.height)), with: .color(color)) }
            }
            for g in summary.segments {
                let end = g.end ?? summary.end
                switch g.type {
                case .work: bar(g.start, end, StateColor.work.color)
                case .pause: bar(g.start, end, StateColor.paused.color)
                case .rest:
                    let allowanceEnd = min(end, g.start + g.allowanceMs)
                    bar(g.start, allowanceEnd, StateColor.rest.color)
                    bar(allowanceEnd, end, StateColor.overtime.color)
                }
            }
        }
        // 淺色模式的「工作」是近黑色，底下墊一層淡灰讓色帶邊界看得出來
        .background(Color(.systemGray5))
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .accessibilityHidden(true)
    }
}
