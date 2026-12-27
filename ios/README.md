# 彈性蕃茄鐘（iOS）

Android 版（repo 根目錄的 `app/`）的 iOS 翻寫。功能相同，介面改成 iOS 的邏輯和外觀。
規格仍以根目錄的 [SPEC.md](../SPEC.md) 為準，這裡只寫 iOS 和 Android 不一樣的地方。

SwiftUI＋`@Observable`，iOS 17 起，Swift 5 語言模式，沒有第三方套件。

## 建置

1. 打開 `ios/FlexPomodoro.xcodeproj`。
2. target「FlexPomodoro」和「FlexPomodoroWidgets」的 Signing & Capabilities 都選同一個 Team（目前是免費 Apple ID 的 PHZ52B8A4U）。
3. 接上 iPhone 按 ⌘R。測試：⌘U。

命令列：

```bash
# 測試（模擬器）
xcodebuild -project ios/FlexPomodoro.xcodeproj -scheme FlexPomodoro -destination 'platform=iOS Simulator,name=iPhone Air' test

# 建置並透過 Wi-Fi 裝到 iPhone
ios/scripts/reinstall.sh --force
```

不開模擬器的快速檢查（Logic/、Data/ 的單元測試直接在 Mac 上跑，十幾秒）：`ios/scripts/check.sh`。

## 自動重裝（免費 Apple ID 的 7 天期限）

免費 Apple ID 簽的 App 7 天後就打不開。`scripts/reinstall.sh` 大約每 2 天重新簽名一次（剩不到 5 天半就換新，失敗了還有好幾天可以重試），透過 Wi-Fi 裝回 iPhone：

```bash
ios/scripts/reinstall.sh --install-schedule
```

- 排程每天 12:00、21:00 檢查一次，Mac 睡著錯過的話醒來補跑；沒到期就什麼都不做。
- 手機要和 Mac 配對過、在同一個 Wi-Fi、開著開發者模式。連不到手機會下次再試，剩不到 1 天才發通知。
- macOS 不讓背景排程讀「文件」資料夾，所以排程建置的是 `~/Library/Application Support/FlexPomodoroReinstall/src` 裡的快照。
  改了程式想讓自動重裝用新版，就手動跑一次 `ios/scripts/reinstall.sh --force`（會更新快照並立刻重裝）。
- 紀錄：`~/Library/Logs/FlexPomodoroReinstall.log`。拿掉排程：`--remove-schedule`。
- 免費帳號一支手機同時最多 3 個自簽 App，這個 App 加上 Live Activity extension 用掉 2 個 App ID（7 天內最多 10 個）。

## 和 Android 版的差異

**一定得不一樣的地方**
- **常駐通知 → Live Activity**：iOS 沒有前景服務。專注時在鎖定畫面和動態島顯示 Live Activity，
  時間由系統自己跑，按鈕（暫停／繼續／休息／開始工作）跟 Android 通知一樣依狀態變化，一樣**沒有**「結束」。
  休息倒數到 0 時 App 若在背景，Live Activity 會靠「過期時間」自動改顯示「超時」與負數。
- **提醒改成預先排好的本地通知**：iOS App 在背景不能跑程式（沒有 AlarmManager），所以每次狀態改變時，
  把「休息結束」「每 5 分鐘超時」「自動結束」一次排好，狀態再變就全部重排。
  iOS 通知不能只震動不出聲：超時提醒和休息結束一樣用預設提示音（手機靜音時就只震動）。
- **自動結束在 App 回到前景時才真正寫入**：背景時只會準時跳「已自動結束」通知；
  打開 App（或按 Live Activity／通知上的按鈕）時才把紀錄結束，結束時間一樣回推到暫停／超時開始的那一刻，結果和 Android 相同。
- **熱圖桌面小工具目前只在模擬器能用**（2026-11-20 先做起來看看）：小工具讀 App 的資料必須用 App Group，免費 Apple ID 不能用。
  所以 App Group 權限只加在模擬器建置（`CODE_SIGN_ENTITLEMENTS[sdk=iphonesimulator*]`），實機建置不受影響、照樣能用免費帳號簽；
  裝到實機的小工具會顯示「需要付費開發者帳號」。換成付費帳號後，把 `Config/FlexPomodoro-Simulator.entitlements` 也套到實機建置
  （App 和 FlexPomodoroWidgets 兩個 target），並在開發者網站註冊 `group.io.github.peicheng0413.flexpomodoro`。
- 熱圖小工具：小、中、大三種尺寸，長按 › 編輯小工具 選「全部習慣」或單一習慣（同 Android）。App 把算好的每日色階寫成
  App Group 裡的 `heatmap.json`（`Shared/HeatmapShared.swift` 的 `HeatmapSnapshot`），小工具只負責畫，不重算規則。
  資料改變、App 打開、進背景時更新；午夜自動換日。中尺寸是名字在左、熱圖在右；大尺寸格子 25pt，加圖例。
- 熱圖深色模式的「沒做」底色用 systemGray4（Android 是和淺色一樣的淡灰階）：深色卡片上 systemGray5 幾乎看不出來。
- **橫向亮度**：iOS 的亮度是整支手機的設定（不是只有 App 視窗），離開橫向模式或 App 跑到背景時還原成原本的亮度。

**刻意改成 iOS 做法的地方**
- 底部只留「習慣／計時」兩個分頁；「設定」是次要功能，改成導覽列左上的齒輪，從下方滑出。
- 習慣卡片改成「健康」App 那種圓角摘要卡，點卡片推進詳細頁（NavigationStack），標題旁有 ›。
- 熱圖只放在首頁的總覽卡片（2026-11-20 定案）：左右滑動分頁，第一頁是全部習慣合併，之後每個習慣一頁（含週達標圓點），
  下方圓點是頁碼。詳細頁不再有熱圖。卡片裡的本週週曆維持原樣。
- 詳細頁的補登改成系統「行事曆」式月曆：左上年月、右上 ‹ ›，日期只是數字；完成程度是數字外圈的進度環
  （未滿一半約三成、一半以上約七成），達成是實心綠圓，今天紅字，選到的日子墊實心圓。
  點日期只是「選取」，下方顯示那天的分鐘數，再用分段控制選「沒做／有做／達成」補登（Android 是點日期循環切換）。
  規則不變：只能往上加，計時已達成的日子不能改。
  月曆格子用 onTapGesture 不用 Button、標題列和日期格分成 List 的兩列，否則會擋住上下捲動、或讓 ‹ › 的動作延遲。
- 選習慣從 Material 的 chip 改成 iOS 單選清單（打勾），每一列直接顯示「今天 X / 目標 分」；長按是系統的選單（編輯習慣）。
  「開始」釘在畫面底部。
- 新增／編輯習慣從對話框改成 sheet 裡的表單：「取消」「儲存」在導覽列，目標用系統 Stepper，名稱重複時在欄位下方紅字提示。
- 紀錄的「⋮ 選單」改成往左滑（移動、刪除）和長按選單；刪除和合併用 iOS 的確認選單（confirmationDialog）。
  設定裡的習慣清單往左滑是「封存」（習慣不能刪除）。
- 「長按結束」按住時紅色會從左邊填滿，放開就取消；只點一下會跳提示。
- 提示訊息用畫面上方的膠囊；讀檔、存檔、匯入失敗用 alert，要按「好」才關。
- 沒有資料的地方用系統的 ContentUnavailableView（還沒有習慣、還沒有紀錄、沒有未歸類）。
- 匯出／匯入用系統的「檔案」面板（可以存到 iCloud Drive、AirDrop 給 Android 也行）。
- 震動：開始／切換狀態、點週曆格子、長按、拉桿每一格都有 sensoryFeedback。
- 文字一律用系統字級，跟著「設定 › 顯示與亮度 › 文字大小」變大；計時大數字用 @ScaledMetric 跟著放大。
- 顏色：主色（按鈕、打勾）用休息綠，配色不再跟桌布取色（iOS 沒有 Material You）；深淺色跟著系統。

**完全照搬的地方**
- 所有計時與習慣規則：`Logic/TimerLogic.swift`、`Logic/HabitLogic.swift` 和 Android 的 `TimerLogic.kt`、`HabitLogic.kt` 一一對應，改一邊要對照另一邊。
- 狀態切換、習慣／目標／標記的操作：`Data/Database.swift` 對應 `SessionRepository.kt`、`HabitRepository.kt`。
- 所有數值範圍與預設值（休息 5–50% 預設 20%、每日目標 5–480 分、每週 1–7 天、自動結束 10–240 分預設 60 分、預設習慣讀書／運動／工作）。
- 狀態顏色（白／灰／綠／紅，橫向的壓暗色）、熱圖版面（一欄一週、星期一在上、四階色、週達標圓點）、顯示文字。
- **匯出 JSON 格式完全相同**（format `flex-pomodoro`、version 3，也讀得了 version 1），兩邊可以互相匯入；有測試保護（`JsonCompatTests`）。
- 內部存檔也用和 Room 表相同的欄位名稱（`Application Support/flex-pomodoro.json`），日期用和 Kotlin `toEpochDay()` 相同的數字。

## 檔案

- `FlexPomodoro/Logic/`：計時規則、習慣進度、日期（`Day` 對應 `LocalDate`）、文字格式。純邏輯，不碰 UI。
- `FlexPomodoro/Data/`：資料表（`Entities.swift`）、狀態切換與習慣操作（`Database.swift`）、存檔與設定（`Store.swift`）、匯出入（`JsonBackup.swift`）。
- `FlexPomodoro/Timer/`：本地通知排程（`AlertScheduler`）、Live Activity（`LiveActivityController`）。
- `FlexPomodoro/App/`：`AppModel`（所有狀態與動作，畫面只呼叫它）、App 進入點。
- `FlexPomodoro/UI/`：SwiftUI 畫面。
- `Shared/`：App 和 extension 共用：Live Activity 的資料、按鈕的 App Intent、狀態顏色、熱圖四階色（`HeatColors`）與小工具資料（`HeatmapSnapshot`）。
- `FlexPomodoroWidgets/`：Live Activity 的畫面（鎖定畫面、動態島）、熱圖小工具（`HeatmapWidget.swift`）。Info.plist、模擬器用的 entitlements 在 `Config/`。
- `FlexPomodoro/App/WidgetSync.swift`：把熱圖資料寫給小工具並叫它重畫（對應 Android 的 `keepWidgetsFresh`）。
- `FlexPomodoroTests/`：從 Android 移植的 `TimerLogicTests`、`HabitLogicTests`，加上 `DatabaseTests`（狀態切換、合併、存檔）與 `JsonCompatTests`（和 Android 互讀）。
  Android 的 `widgetStatusLine` 沒有移植（iOS 小工具的文字在 `WidgetSync` 裡組，沒有單獨測試）。
