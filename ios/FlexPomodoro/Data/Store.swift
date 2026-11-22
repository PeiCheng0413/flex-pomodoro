import Foundation

/// 把 Database 存成 Application Support 裡的一個 JSON 檔（對應 Android 的 Room 資料庫檔）。
/// 每次改動都整份重寫；資料量是幾千筆紀錄等級，一次寫入只要幾毫秒。
struct Store {
    let url: URL

    init(url: URL? = nil) {
        if let url {
            self.url = url
        } else {
            let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            self.url = dir.appendingPathComponent("flex-pomodoro.json")
        }
    }

    enum LoadResult {
        case loaded(Database)
        /// 第一次打開。
        case fresh(Database)
        /// 檔案壞掉讀不進來：原檔已改名保留，回傳全新的資料。
        case broken(Database, keptAs: String)
    }

    func load() -> LoadResult {
        guard let data = try? Data(contentsOf: url) else { return .fresh(.initial()) }
        do {
            return .loaded(try JSONDecoder().decode(Database.self, from: data))
        } catch {
            // 不覆蓋讀不進來的檔案，改名留著，之後還有機會救回來
            let kept = url.deletingPathExtension().lastPathComponent + "-broken-\(Int(Date().timeIntervalSince1970)).json"
            try? FileManager.default.moveItem(at: url, to: url.deletingLastPathComponent().appendingPathComponent(kept))
            return .broken(.initial(), keptAs: kept)
        }
    }

    func save(_ db: Database) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(db).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

/// 設定，存在 UserDefaults；鍵名和 Android 的 SharedPreferences 相同。
struct SettingsStore {
    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    private func int(_ key: String, _ fallback: Int) -> Int { defaults.object(forKey: key) as? Int ?? fallback }

    var defaultBreakPercent: Int {
        get { int("default_break_percent", 20) }
        nonmutating set { defaults.set(newValue, forKey: "default_break_percent") }
    }

    var autoEndMinutes: Int {
        get { int("auto_end_minutes", 60) }
        nonmutating set { defaults.set(newValue, forKey: "auto_end_minutes") }
    }

    /// 橫向模式的螢幕亮度，0 = 最低。
    var landscapeBrightness: Double {
        get { defaults.object(forKey: "landscape_brightness") as? Double ?? 0 }
        nonmutating set { defaults.set(newValue, forKey: "landscape_brightness") }
    }
}

let minBreakPercent = 5
let maxBreakPercent = 50
let dailyMinutesStep = 5
let maxDailyMinutes = 480
