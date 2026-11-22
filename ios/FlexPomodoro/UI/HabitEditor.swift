import SwiftUI

/// 新增或編輯習慣（Android 的 HabitDialog）。habit 為 nil 代表新增。
/// 改目標預設從今天起生效，打開「也套用到過去」才會改寫歷史。
struct HabitEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let habit: Habit?
    var onSaved: (Habit) -> Void = { _ in }

    @State private var name = ""
    @State private var percent = 20
    @State private var daily = defaultDailyMinutes
    @State private var weekly = defaultWeeklyDays
    @State private var applyToPast = false
    @State private var clash = false
    @State private var initialGoal: Goal?
    @State private var confirmArchive = false
    @FocusState private var nameFocused: Bool

    private var goalChanged: Bool { initialGoal != nil && Goal(dailyMinutes: daily, weeklyDays: weekly) != initialGoal }
    private var canSave: Bool { !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !clash }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("名稱", text: $name)
                        .font(.title3)
                        .focused($nameFocused)
                        .submitLabel(.done)
                        .onChange(of: name) { clash = false }
                } footer: {
                    if clash {
                        Text("已經有同名的習慣。要合併請到習慣詳細頁用「併入其他習慣」。").foregroundStyle(.red)
                    }
                }

                Section {
                    Stepper(value: $daily, in: dailyMinutesStep...maxDailyMinutes, step: dailyMinutesStep) {
                        LabeledContent("每天目標") { Text("\(daily) 分").monospacedDigit().foregroundStyle(.primary) }
                    }
                    Stepper(value: $weekly, in: 1...7) {
                        LabeledContent("每週達成") { Text("\(weekly) 天").monospacedDigit().foregroundStyle(.primary) }
                    }
                } header: {
                    Text("目標")
                } footer: {
                    Text("每週目標算的是天數，不是總時數：一天做再久也只算一天。")
                }
                .sensoryFeedback(.selection, trigger: daily)
                .sensoryFeedback(.selection, trigger: weekly)

                Section {
                    BreakPercentSlider(value: $percent)
                }

                if habit != nil && goalChanged {
                    Section {
                        Toggle("也套用到過去", isOn: $applyToPast)
                    } footer: {
                        Text(applyToPast ? "過去每一天都改用新目標重新判定。" : "新目標從今天起生效，過去照舊。")
                    }
                }

                if let habit {
                    Section {
                        Button(habit.archived ? "取消封存" : "封存這個習慣") {
                            if habit.archived {
                                model.setArchived(habit.id, false)
                                dismiss()
                            } else {
                                confirmArchive = true
                            }
                        }
                    } footer: {
                        Text("習慣不能刪除，只能封存。封存後不會出現在開始清單和首頁，紀錄與熱圖都會留著。")
                    }
                }
            }
            .navigationTitle(habit == nil ? "新增習慣" : "編輯習慣")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("儲存", action: save).disabled(!canSave)
                }
            }
            .confirmationDialog("封存「\(habit?.name ?? "")」？", isPresented: $confirmArchive, titleVisibility: .visible) {
                Button("封存") {
                    if let habit { model.setArchived(habit.id, true) }
                    dismiss()
                }
            } message: {
                Text("之後可以在習慣頁最下方的「已封存」取消封存。")
            }
        }
        .onAppear(perform: load)
    }

    private func load() {
        guard initialGoal == nil else { return }
        let goal = model.goal(of: habit?.id, on: model.today)
        initialGoal = goal
        name = habit?.name ?? ""
        percent = habit?.breakPercent ?? model.defaultBreakPercent
        daily = goal.dailyMinutes
        weekly = goal.weeklyDays
        if habit == nil { nameFocused = true }
    }

    private func save() {
        let goal = Goal(dailyMinutes: daily, weeklyDays: weekly)
        let saved: Habit?
        if let habit {
            var updated = habit
            updated.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            updated.breakPercent = percent
            saved = model.updateHabit(updated, goal: goal, applyToPast: applyToPast) ? updated : nil
        } else {
            saved = model.createHabit(name: name, breakPercent: percent, goal: goal)
        }
        if let saved {
            onSaved(saved)
            dismiss()
        } else {
            clash = true
        }
    }
}

/// 選一個習慣（移動紀錄、合併習慣用）。allowUnassigned 時多一個「未歸類」選項，選到會回傳 nil。
struct HabitPicker: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    var message: String?
    let habits: [Habit]
    var allowUnassigned = false
    let onPick: (Habit?) -> Void

    var body: some View {
        NavigationStack {
            List {
                if habits.isEmpty && !allowUnassigned {
                    ContentUnavailableView("沒有其他習慣可以選", systemImage: "list.bullet")
                } else {
                    Section {
                        ForEach(habits) { h in
                            Button(h.name) { pick(h) }.foregroundStyle(Color.primary)
                        }
                        if allowUnassigned {
                            Button("未歸類") { pick(nil) }.foregroundStyle(Color.secondary)
                        }
                    } footer: {
                        if let message { Text(message) }
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func pick(_ h: Habit?) {
        dismiss()
        onPick(h)
    }
}
