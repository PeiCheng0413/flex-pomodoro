import Foundation
import Observation

/// 畫面上方短暫出現的提示膠囊（對應 Android 的 Toast）。
struct Toast: Identifiable, Equatable {
    let id = UUID()
    let text: String
}

/// 需要使用者按「好」才關的錯誤（用 alert 顯示）。
struct AlertMessage: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

/// 整個 App 的狀態與動作，對應 Android 的 FlexApp＋SessionRepository＋HabitRepository＋Settings。
///
/// SwiftUI 的寫法：標成 @Observable 之後，畫面讀到哪個屬性，那個屬性改變時畫面就自動重畫，
/// 不用像 Compose 那樣把 Flow 收集成 State。所有改資料的動作都經過 mutate()：改完就存檔、更新 Live Activity、重排通知。
@Observable
@MainActor
final class AppModel {
    /// 只有一份。Live Activity 按鈕在背景叫醒 App 時，畫面還沒建立，也要找得到它。
    static let shared = AppModel()

    private(set) var db: Database
    var toast: Toast?
    var alert: AlertMessage?
    /// 每次狀態切換加一，讓畫面觸發震動回饋。
    private(set) var actionCount = 0

    var defaultBreakPercent: Int { didSet { settings.defaultBreakPercent = defaultBreakPercent } }
    var autoEndMinutes: Int { didSet { settings.autoEndMinutes = autoEndMinutes; afterChange() } }
    var landscapeBrightness: Double { didSet { settings.landscapeBrightness = landscapeBrightness } }

    @ObservationIgnored private let store: Store
    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private var toastWork: Task<Void, Never>?
    /// 已結束紀錄的每日時間，資料沒變就不重算（對應 Android 的 remember(ended)）。
    @ObservationIgnored private var endedCache: (revision: Int, ended: [SessionSummary], daily: [Int?: DailyWork])?
    /// 資料每改一次加一。
    @ObservationIgnored private var revision = 0

    init(store: Store = Store(), settings: SettingsStore = SettingsStore()) {
        self.store = store
        self.settings = settings
        defaultBreakPercent = settings.defaultBreakPercent
        autoEndMinutes = settings.autoEndMinutes
        landscapeBrightness = settings.landscapeBrightness
        switch store.load() {
        case .loaded(let db), .fresh(let db):
            self.db = db
        case .broken(let db, let kept):
            self.db = db
            alert = AlertMessage(title: "資料讀不進來", message: "原本的資料檔已改名為「\(kept)」保留下來，App 先用一份新的資料開始。")
        }
        TimerActionBridge.handler = { [weak self] action in self?.perform(action) }
    }

    static var nowMs: Int { Int((Date().timeIntervalSince1970 * 1000).rounded()) }

    // MARK: - 讀資料

    var snapshot: TimerSnapshot? { db.snapshot() }

    /// 習慣頁與計時頁共用的進度資料。now 由畫面的 TimelineView 傳進來（進行中每秒、平常每分鐘）。
    func board(now: Int) -> HabitBoard {
        let zone = TimeZone.current
        if endedCache?.revision != revision {
            let ended = db.endedSummaries()
            endedCache = (revision, ended, endedDailyByHabit(ended, zone: zone))
        }
        let cache = endedCache!
        let all = buildProgress(habits: db.habits.sorted { $0.id < $1.id }, goalRows: db.goals, endedDaily: cache.daily,
                                markRows: db.marks, active: snapshot, now: now, zone: zone)
        return HabitBoard(all: all, ended: cache.ended, today: Day.from(ms: now, zone: zone))
    }

    func goal(of habitId: Int?, on day: Day) -> Goal {
        habitId.map { db.goalHistory($0).at(day) } ?? Goal(dailyMinutes: defaultDailyMinutes, weeklyDays: defaultWeeklyDays)
    }

    var today: Day { Day.from(ms: Self.nowMs, zone: .current) }

    // MARK: - 存檔與副作用

    private func mutate(_ change: (inout Database) -> Void) {
        var copy = db
        change(&copy)
        guard copy != db else { return }
        db = copy
        revision += 1
        do {
            try store.save(db)
        } catch {
            alert = AlertMessage(title: "存檔失敗", message: error.localizedDescription)
        }
        afterChange()
    }

    /// 狀態變了：更新 Live Activity、重排通知、熱圖小工具。
    private func afterChange() {
        let now = Self.nowMs
        syncWidgets()
        let s = snapshot
        let title = s.map { s in s.session.habitId.flatMap { db.habit($0)?.name } ?? sessionTitle(s.session.name) } ?? ""
        LiveActivityController.sync(s, title: title, now: now)
        guard let s else {
            AlertScheduler.reschedule([], now: now)
            return
        }
        // 先算出「如果自動結束，紀錄會是什麼樣子」，通知內容才寫得出本次工作多久
        var preview = db
        let autoEnd = s.autoEndTriggerAt(autoEndMinutes * minuteMs).flatMap { preview.checkAutoEnd(now: $0, thresholdMinutes: autoEndMinutes) }
        AlertScheduler.reschedule(AlertScheduler.plan(s, now: now, thresholdMs: autoEndMinutes * minuteMs, autoEnd: autoEnd), now: now)
    }

    /// 把目前的熱圖交給小工具（內容沒變就不做事）。App 進背景時也呼叫，讓進行中專注的分鐘數跟上。
    func syncWidgets() {
        WidgetSync.update(board(now: Self.nowMs))
    }

    /// App 打開或回到前景時呼叫：檢查自動結束、把 Live Activity 和通知接回來。
    func resume() {
        checkAutoEnd()
        afterChange()
    }

    /// 暫停或休息超時太久就自動結束（App 在背景時做不到，回到前景或按按鈕時補做，結束時間一樣回推）。
    func checkAutoEnd() {
        var ended: SessionSummary?
        mutate { ended = $0.checkAutoEnd(now: Self.nowMs, thresholdMinutes: autoEndMinutes) }
        if let ended {
            AlertScheduler.showAutoEnded(ended)
            show("已自動結束：本次工作 \(formatDurationWords(ended.workMs))")
        }
    }

    func show(_ text: String) {
        toast = Toast(text: text)
        toastWork?.cancel()
        toastWork = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.5))
            if !Task.isCancelled { self?.toast = nil }
        }
    }

    // MARK: - 計時

    func start(habit: Habit?, breakPercent: Int) {
        AlertScheduler.requestPermission()
        mutate { $0.start(habit: habit, breakPercent: breakPercent, now: Self.nowMs) }
        actionCount += 1
    }

    /// 狀態切換前先檢查自動結束：已經該結束的專注不能再被按鈕救回來（Android 的鬧鐘會先結束它）。
    private func timerStep(_ change: (inout Database, Int) -> Void) {
        checkAutoEnd()
        let now = Self.nowMs
        let before = db
        mutate { change(&$0, now) }
        if db != before { actionCount += 1 }
    }

    func pause() { timerStep { $0.pause(now: $1) } }
    func resumeWork() { timerStep { $0.resume(now: $1) } }
    func takeBreak() { timerStep { $0.takeBreak(now: $1) } }
    func startWork() { timerStep { $0.startWork(now: $1) } }
    func togglePause() { timerStep { $0.togglePause(now: $1) } }
    func toggleBreak() { timerStep { $0.toggleBreak(now: $1) } }

    func end() {
        mutate { $0.end(now: Self.nowMs) }
        actionCount += 1
    }

    /// Live Activity 按鈕、通知上的「開始工作」。
    func perform(_ action: TimerAction) {
        switch action {
        case .pause: pause()
        case .resume: resumeWork()
        case .rest: takeBreak()
        case .work: startWork()
        }
    }

    // MARK: - 紀錄

    func assign(_ sessionId: String, to habitId: Int?) { mutate { $0.assign(sessionId, to: habitId) } }

    func deleteSession(_ id: String) { mutate { $0.deleteSession(id) } }

    // MARK: - 習慣

    func createHabit(name: String, breakPercent: Int, goal: Goal) -> Habit? {
        var created: Habit?
        mutate { created = $0.createHabit(name: name, breakPercent: breakPercent, goal: goal) }
        return created
    }

    func updateHabit(_ habit: Habit, goal: Goal, applyToPast: Bool) -> Bool {
        var ok = false
        mutate { ok = $0.updateHabit(habit, goal: goal, applyToPast: applyToPast, today: today) }
        return ok
    }

    func setArchived(_ habitId: Int, _ archived: Bool) { mutate { $0.setArchived(habitId, archived) } }

    func merge(from: Int, into: Int) { mutate { $0.merge(from: from, into: into) } }

    func setMark(_ habitId: Int, _ day: Day, _ mark: Mark?) { mutate { $0.setMark(habitId, day, mark) } }

    // MARK: - 匯出入

    func exportData() throws -> Data { try JsonBackup.export(db, now: Self.nowMs) }

    func importPlan(_ data: Data) throws -> JsonBackup.ImportPlan {
        JsonBackup.plan(try JsonBackup.parse(data), into: db)
    }

    func applyImport(_ plan: JsonBackup.ImportPlan) {
        mutate { JsonBackup.apply(plan, to: &$0) }
        show("已匯入")
    }
}
