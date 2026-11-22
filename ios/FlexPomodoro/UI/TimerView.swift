import SwiftUI

/// 計時頁：沒有進行中的專注時選習慣開始，有的話顯示大計時數字與狀態按鈕。
struct TimerView: View {
    @Environment(AppModel.self) private var model
    let onSettings: () -> Void

    var body: some View {
        NavigationStack {
            NowView { now in
                let board = model.board(now: now)
                if let s = model.snapshot {
                    ActivePanel(snapshot: s, board: board, now: now)
                } else {
                    StartPanel(board: board)
                }
            }
            .navigationTitle(model.snapshot == nil ? "計時" : "")
            .navigationBarTitleDisplayMode(model.snapshot == nil ? .large : .inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: onSettings) { Image(systemName: "gearshape") }
                        .accessibilityLabel("設定")
                }
            }
        }
    }
}

/// 開始前的選擇：某個習慣、單純計時，或還沒選。
private enum Pick: Hashable {
    case none, plain, habit(Int)
}

/// 選習慣（打勾的清單，iOS 單選的慣用做法）＋休息比例＋開始。
private struct StartPanel: View {
    @Environment(AppModel.self) private var model
    let board: HabitBoard
    @State private var pick: Pick = .none
    @State private var percent: Int?
    @State private var editing: Habit?
    @State private var creating = false

    var body: some View {
        let current = board.current
        // 選到的習慣被封存或合併掉時就當作沒選
        let habit: Habit? = {
            if case .habit(let id) = pick { return current.first { $0.habit.id == id }?.habit }
            return nil
        }()
        let ready = habit != nil || pick == .plain
        let percentBinding = Binding(get: { percent ?? model.defaultBreakPercent }, set: { percent = $0 })

        Form {
            Section {
                ForEach(current, id: \.habit.id) { p in
                    let today = p.today
                    Button {
                        pick = .habit(p.habit.id)
                        percent = p.habit.breakPercent
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.habit.name).font(.title3).foregroundStyle(Color.primary)
                                Text("今天 \(p.workMs(today) / minuteMs) / \(p.goal(today).dailyMinutes) 分" + (p.done(today) ? " · 已達成" : ""))
                                    .font(.subheadline)
                                    .foregroundStyle(p.done(today) ? StateColor.rest.color : Color.secondary)
                            }
                            Spacer()
                            if pick == .habit(p.habit.id) {
                                Image(systemName: "checkmark").font(.title3.weight(.semibold)).foregroundStyle(.tint)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .accessibilityAddTraits(pick == .habit(p.habit.id) ? .isSelected : [])
                    .contextMenu {
                        Button("編輯習慣", systemImage: "pencil") { editing = p.habit }
                    }
                }
                Button { creating = true } label: {
                    Label("新增習慣", systemImage: "plus")
                }
            } header: {
                Text("這次要做什麼？")
            } footer: {
                if !current.isEmpty { Text("長按習慣可以編輯。") }
            }

            Section {
                Button {
                    pick = .plain
                    percent = model.defaultBreakPercent
                } label: {
                    HStack {
                        Text("不選習慣，單純計時").font(.title3).foregroundStyle(Color.primary)
                        Spacer()
                        if pick == .plain {
                            Image(systemName: "checkmark").font(.title3.weight(.semibold)).foregroundStyle(.tint)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .accessibilityAddTraits(pick == .plain ? .isSelected : [])
            } footer: {
                if pick == .plain { Text("紀錄會先放在「未歸類」，之後可以歸入習慣。") }
            }

            Section {
                BreakPercentSlider(value: percentBinding)
            }
        }
        .sensoryFeedback(.selection, trigger: pick)
        .safeAreaInset(edge: .bottom) {
            Button {
                model.start(habit: habit, breakPercent: percentBinding.wrappedValue)
                pick = .none
                percent = nil
            } label: {
                Text(ready ? "開始" : "先選一個習慣")
                    .font(.title3.bold())
                    .frame(maxWidth: .infinity, minHeight: 36)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .disabled(!ready)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(.bar)
        }
        .sheet(item: $editing) { h in HabitEditor(habit: h) }
        .sheet(isPresented: $creating) {
            HabitEditor(habit: nil) { h in
                pick = .habit(h.id)
                percent = h.breakPercent
            }
        }
    }
}

/// 進行中：習慣名稱、今天進度、大計時數字、輪數與下次休息、狀態按鈕、需長按的「結束」。
private struct ActivePanel: View {
    @Environment(AppModel.self) private var model
    let snapshot: TimerSnapshot
    let board: HabitBoard
    let now: Int
    @ScaledMetric(relativeTo: .largeTitle) private var digitSize: CGFloat = 88

    var body: some View {
        let s = snapshot
        let d = s.display(now)
        let color = d.kind.color
        let progress = s.session.habitId.flatMap(board.of)

        VStack(spacing: 8) {
            Text(progress?.habit.name ?? sessionTitle(s.session.name))
                .font(.title.bold())
                .multilineTextAlignment(.center)
            if let p = progress {
                let today = p.today
                Text("今天 \(p.workMs(today) / minuteMs) / \(p.goal(today).dailyMinutes) 分" + (p.done(today) ? " · 已達成" : ""))
                    .font(.headline)
                    .foregroundStyle(p.done(today) ? StateColor.rest.color : .secondary)
            }

            Spacer()

            Text(d.label).font(.title3.weight(.semibold)).foregroundStyle(color)
            Text(d.text)
                .font(.system(size: d.text.count > 6 ? digitSize * 0.75 : digitSize, weight: .light, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .contentTransition(.numericText(countsDown: s.phase == .resting))
                .accessibilityLabel("\(d.label) \(d.text)")
            Text(s.phase == .resting
                 ? "第 \(s.round) 輪 · 休息額度 \(formatDuration(s.current.allowanceMs))"
                 : "第 \(s.round) 輪 · 下次休息 \(formatDuration(s.nextAllowanceMs(now)))")
                .font(.body)
                .monospacedDigit()
                .foregroundStyle(.secondary)

            Spacer()

            HStack(spacing: 12) {
                switch s.phase {
                case .working:
                    bigButton("暫停", systemImage: "pause.fill", prominent: false) { model.pause() }
                    bigButton("休息", systemImage: "cup.and.saucer.fill", prominent: true) { model.takeBreak() }
                case .paused:
                    bigButton("繼續", systemImage: "play.fill", prominent: false) { model.resumeWork() }
                    bigButton("休息", systemImage: "cup.and.saucer.fill", prominent: true) { model.takeBreak() }
                case .resting:
                    bigButton("開始工作", systemImage: "play.fill", prominent: true) { model.startWork() }
                }
            }
            LongPressEndButton { model.end() }
                .padding(.top, 8)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func bigButton(_ title: String, systemImage: String, prominent: Bool, action: @escaping () -> Void) -> some View {
        let label = Label(title, systemImage: systemImage)
            .font(.title3.bold())
            .frame(maxWidth: .infinity, minHeight: 44)
        if prominent {
            Button(action: action) { label }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
        } else {
            Button(action: action) { label }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
        }
    }
}

/// 要按住才會結束的按鈕：按著時紅色從左邊填滿，滿了才結束；只點一下會提示要長按。
private struct LongPressEndButton: View {
    @Environment(AppModel.self) private var model
    let onEnd: () -> Void
    @State private var pressing = false
    private let duration = 0.8

    var body: some View {
        let shape = Capsule()
        Text(pressing ? "繼續按住…" : "長按結束")
            .font(.headline)
            .foregroundStyle(StateColor.overtime.color)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(alignment: .leading) {
                GeometryReader { geo in
                    StateColor.overtime.color.opacity(0.18)
                        .frame(width: pressing ? geo.size.width : 0)
                        .animation(pressing ? .linear(duration: duration) : .easeOut(duration: 0.2), value: pressing)
                }
            }
            .clipShape(shape)
            .overlay { shape.strokeBorder(StateColor.overtime.color.opacity(0.6), lineWidth: 1) }
            .contentShape(shape)
            .onTapGesture { model.show("長按以結束這次專注") }
            .onLongPressGesture(minimumDuration: duration) {
                pressing = false
                onEnd()
            } onPressingChanged: { pressing = $0 }
            .accessibilityElement()
            .accessibilityLabel("結束這次專注")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onEnd() }
    }
}
