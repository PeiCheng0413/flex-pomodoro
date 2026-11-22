import SwiftUI
import UniformTypeIdentifiers

/// 設定（從導覽列的齒輪開的 sheet）：計時、橫向專注模式、習慣管理、JSON 匯出入。
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var creating = false
    @State private var editing: Habit?
    @State private var exportFile: BackupFile?
    @State private var exporting = false
    @State private var importing = false
    @State private var importPlan: JsonBackup.ImportPlan?

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                Section {
                    BreakPercentSlider(value: $model.defaultBreakPercent, label: "預設休息比例")
                    Stepper(value: $model.autoEndMinutes, in: 10...240, step: 10) {
                        LabeledContent("自動結束") { Text("\(model.autoEndMinutes) 分").monospacedDigit().foregroundStyle(.primary) }
                    }
                } header: {
                    Text("計時")
                } footer: {
                    Text("預設休息比例用在單純計時和新增習慣。暫停或休息超時超過自動結束的時間，就會自動結束這次專注。")
                }

                Section {
                    VStack(alignment: .leading) {
                        LabeledContent("亮度") {
                            Text(model.landscapeBrightness <= 0 ? "最低" : "\(Int((model.landscapeBrightness * 100).rounded()))%")
                                .monospacedDigit()
                        }
                        Slider(value: $model.landscapeBrightness, in: 0...1) {
                            Text("亮度")
                        } minimumValueLabel: {
                            Image(systemName: "sun.min")
                        } maximumValueLabel: {
                            Image(systemName: "sun.max")
                        }
                    }
                } header: {
                    Text("橫向專注模式")
                } footer: {
                    Text("專注時把手機轉橫，畫面變成黑底大數字：點一下暫停或繼續，長按進入休息或回到工作。")
                }

                Section {
                    ForEach(model.db.habits.sorted { ($0.archived ? 1 : 0, $0.id) < ($1.archived ? 1 : 0, $1.id) }) { h in
                        Button { editing = h } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(h.name + (h.archived ? "（已封存）" : ""))
                                    .foregroundStyle(h.archived ? Color.secondary : Color.primary)
                                Text("\(model.goal(of: h.id, on: model.today).shortLabel) · 休息 \(h.breakPercent)%")
                                    .font(.subheadline)
                                    .foregroundStyle(Color.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        // 習慣不能刪除：往左滑是封存，不是刪除
                        .swipeActions(edge: .trailing) {
                            Button(h.archived ? "取消封存" : "封存") { model.setArchived(h.id, !h.archived) }
                                .tint(h.archived ? .blue : .orange)
                        }
                    }
                    Button { creating = true } label: { Label("新增習慣", systemImage: "plus") }
                } header: {
                    Text("習慣")
                } footer: {
                    Text("點一下編輯，往左滑可以封存。習慣不能刪除，要整併請到習慣詳細頁用「併入其他習慣」。")
                }

                Section {
                    Button { export() } label: { Label("匯出 JSON", systemImage: "square.and.arrow.up") }
                    Button { importing = true } label: { Label("匯入 JSON", systemImage: "square.and.arrow.down") }
                } header: {
                    Text("資料")
                } footer: {
                    Text("檔案格式和 Android 版相同，可以互相匯入。匯入會合併資料：已經有的紀錄和同名習慣會跳過。")
                }
            }
            .navigationTitle("設定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
            .sheet(isPresented: $creating) { HabitEditor(habit: nil) }
            .sheet(item: $editing) { h in HabitEditor(habit: h) }
            .fileExporter(isPresented: $exporting, document: exportFile, contentType: .json,
                          defaultFilename: "flex-pomodoro-\(model.today).json") { result in
                switch result {
                case .success: model.show("已匯出")
                case .failure(let e): model.alert = AlertMessage(title: "匯出失敗", message: e.localizedDescription)
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json, .plainText, .data]) { result in
                load(result)
            }
            .alert("匯入資料", isPresented: Binding(get: { importPlan != nil }, set: { if !$0 { importPlan = nil } }), presenting: importPlan) { plan in
                Button("取消", role: .cancel) {}
                if !plan.isEmpty {
                    Button("匯入") { model.applyImport(plan) }
                }
            } message: { plan in
                Text("將新增 \(plan.newSessions.count) 筆紀錄、\(plan.newHabits.count) 個習慣" +
                     (plan.newMarks.isEmpty ? "" : "、\(plan.newMarks.count) 個手動標記") + "。")
            }
        }
    }

    private func export() {
        do {
            exportFile = BackupFile(data: try model.exportData())
            exporting = true
        } catch {
            model.alert = AlertMessage(title: "匯出失敗", message: error.localizedDescription)
        }
    }

    private func load(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            importPlan = try model.importPlan(try Data(contentsOf: url))
        } catch {
            model.alert = AlertMessage(title: "無法讀取檔案", message: error.localizedDescription)
        }
    }
}

/// fileExporter 要的檔案包裝。
struct BackupFile: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
