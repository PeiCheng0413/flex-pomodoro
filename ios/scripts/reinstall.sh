#!/bin/zsh
# 免費 Apple ID 簽的 App 只能用 7 天。這支腳本由 launchd 每天跑兩次，
# 手機上那份裝滿約 2 天（剩不到 5 天半）就換新，一次沒成功還有好幾天可以重試：丟掉 Xcode 快取的舊描述檔 → 重新建置（Xcode 會要一份新的 7 天描述檔）
# → 透過 Wi-Fi 裝到 iPhone。沒到期就什麼都不做。
#
#   reinstall.sh                     檢查，需要時才重裝（launchd 跑的就是這個）
#   reinstall.sh --force             不管到期日，現在就重裝
#   reinstall.sh --install-schedule  裝好 launchd 排程（每天 12:00、21:00；Mac 睡著錯過的話醒來補跑）
#   reinstall.sh --remove-schedule   拿掉排程
#
# 前提：Xcode 登入著 Apple ID、iPhone 和 Mac 配對過且在同一個 Wi-Fi、手機開著開發者模式。
# 只有一支 iPhone 時會自動找到；有好幾支就設 FP_DEVICE=<UDID>。
#
# macOS 不讓背景排程讀「文件」資料夾，所以排程跑的是 Application Support 裡的副本：
# 在終端機跑 --install-schedule 或 --force 時，會把這支腳本和 ios/ 整個複製過去（快照）。
# 自動重裝用的就是上次手動跑時的版本；改了程式想讓自動重裝用新版，就手動跑一次 --force。
set -uo pipefail

BUNDLE=io.github.peicheng0413.flexpomodoro
LABEL=io.github.peicheng0413.flexpomodoro.reinstall
SUPPORT="$HOME/Library/Application Support/FlexPomodoroReinstall"
SNAPSHOT="$SUPPORT/src"
SELF=${0:A}   # 在函式裡 $0 會變成函式名稱，先記下來
if [[ ${SELF:h} == "$SUPPORT" ]]; then IOS=$SNAPSHOT; else IOS=${SELF:h:h}; fi
STATE="$SUPPORT/installed-until"      # 手機上那份的描述檔到期時間（epoch 秒）
DERIVED="$SUPPORT/DerivedData"
LOG="$HOME/Library/Logs/FlexPomodoroReinstall.log"   # 每次做了什麼，一行一件
BUILD_LOG="$SUPPORT/last-build.log"                 # 最近一次 xcodebuild／安裝的完整輸出
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
PROFILES="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
RENEW_BEFORE=$((5 * 86400 + 43200))   # 剩不到 5 天半就重裝＝約每 2 天一次（多留半天，排程才不會剛好差幾秒而拖到下一輪）
WARN_BEFORE=$((1 * 86400))    # 剩不到 1 天還裝不上才發通知
mkdir -p "$SUPPORT" "${LOG:h}"

log() { print -r -- "$(date '+%F %T') $*" >> "$LOG"; }
notify() {
  log "通知：$1"
  osascript -e "display notification \"$1\" with title \"彈性蕃茄鐘\"" >/dev/null 2>&1
}
fail() { notify "$1"; exit 1; }
# 從 repo 手動跑時，把腳本和 ios/ 複製到 Application Support 給排程用
snapshot() {
  [[ $IOS == "$SNAPSHOT" ]] && return
  rsync -a --delete --exclude xcuserdata --exclude .build "$IOS/" "$SNAPSHOT/"
  cp "$SELF" "$SUPPORT/reinstall.sh"
  log "快照已更新（來源 $IOS）"
}
# 描述檔 → 到期時間（epoch 秒）
profile_expiry() {
  local exp
  exp=$(security cms -D -i "$1" 2>/dev/null | plutil -extract ExpirationDate raw -o - - 2>/dev/null) || return 1
  date -j -u -f '%Y-%m-%dT%H:%M:%SZ' "$exp" +%s
}

case "${1:-}" in
  --install-schedule)
    [[ $IOS != "$SNAPSHOT" ]] || { print "請從 repo 裡的 ios/scripts/reinstall.sh 執行"; exit 2; }
    snapshot
    cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>/bin/zsh</string><string>$SUPPORT/reinstall.sh</string></array>
  <key>StartCalendarInterval</key>
  <array>
    <dict><key>Hour</key><integer>12</integer><key>Minute</key><integer>0</integer></dict>
    <dict><key>Hour</key><integer>21</integer><key>Minute</key><integer>0</integer></dict>
  </array>
  <key>LimitLoadToSessionType</key><string>Aqua</string>
  <key>StandardOutPath</key><string>$LOG</string>
  <key>StandardErrorPath</key><string>$LOG</string>
</dict>
</plist>
EOF
    launchctl bootout "gui/$UID/$LABEL" 2>/dev/null
    launchctl bootstrap "gui/$UID" "$PLIST" && print "排程已裝好：$PLIST（log：$LOG）"
    exit ;;
  --remove-schedule)
    launchctl bootout "gui/$UID/$LABEL" 2>/dev/null
    rm -f "$PLIST" && print "排程已拿掉"
    exit ;;
  --force) snapshot ;;
  "") ;;
  *) print "用法：${0:t} [--force | --install-schedule | --remove-schedule]"; exit 2 ;;
esac

now=$(date +%s)
until=$(cat "$STATE" 2>/dev/null || print 0)
if [[ "${1:-}" != --force ]] && (( until - now > RENEW_BEFORE )); then
  log "還不用重裝（手機上那份到 $(date -r $until '+%F %R')）"
  exit 0
fi

# 找手機：FP_DEVICE，或配對過的第一支實體 iPhone（devicectl 也會列出模擬器，platform 一樣是 iOS，要看 reality 排除；
# 實體手機的 reality 有時是空的，所以不能只挑 physical）
device=${FP_DEVICE:-}
if [[ -z $device ]]; then
  json="$SUPPORT/devices.json"
  xcrun devicectl list devices --json-output "$json" >/dev/null 2>&1
  for i in {0..19}; do
    p=$(plutil -extract "result.devices.$i.hardwareProperties.platform" raw -o - "$json" 2>/dev/null) || break
    r=$(plutil -extract "result.devices.$i.hardwareProperties.reality" raw -o - "$json" 2>/dev/null)
    if [[ $p == iOS && $r != simulated ]]; then
      device=$(plutil -extract "result.devices.$i.hardwareProperties.udid" raw -o - "$json"); break
    fi
  done
fi
[[ -n $device ]] || fail "找不到配對過的 iPhone，請接上傳輸線讓 Xcode 重新配對"

# 手機不在（不在家、沒開 Wi-Fi）：下次再試，快到期才通知
if ! xcrun devicectl device info details --device "$device" --timeout 30 >/dev/null 2>&1; then
  log "連不到手機，下次再試"
  if (( until - now < WARN_BEFORE )); then
    fail "彈性蕃茄鐘快到期了，但連不到手機。請讓手機和 Mac 連同一個 Wi-Fi，或接上傳輸線。"
  fi
  exit 0
fi

# 標籤列印和彈性蕃茄鐘的排程時間相同，同時跟 Apple 註冊同一支手機會有一邊失敗，所以共用一把鎖輪流跑（腳本結束自動放開）
zmodload zsh/system
LOCK="$HOME/Library/Caches/io.github.peicheng0413.reinstall.lock"
: >> "$LOCK"
zsystem flock -t 900 "$LOCK" || { log "另一個 App 還在重裝，下次再試"; exit 0; }

# 丟掉快到期的舊描述檔，逼 Xcode 要一份新的（Xcode 不會自己提早續）。App 和 Live Activity extension 各有一份。
for f in "$PROFILES"/*.mobileprovision(N); do
  appid=$(security cms -D -i "$f" 2>/dev/null | plutil -extract Entitlements.application-identifier raw -o - - 2>/dev/null)
  [[ $appid == *.$BUNDLE || $appid == *.$BUNDLE.widgets ]] || continue
  exp=$(profile_expiry "$f") || continue
  if (( exp - now < 6 * 86400 )); then log "丟掉舊描述檔 ${f:t}（到 $(date -r $exp '+%F %R')）"; rm -f "$f"; fi
done

# Xcode 更新後常要重裝系統元件，要輸入密碼，腳本代勞不了
xcodebuild -checkFirstLaunchStatus >/dev/null 2>&1 \
  || fail "彈性蕃茄鐘重裝失敗：Xcode 更新後要先裝系統元件。請打開 Xcode 按 Install，再確認 Apple ID 有登入。"
build() {
  xcodebuild -project "$IOS/FlexPomodoro.xcodeproj" -scheme FlexPomodoro -configuration Debug \
    -destination "id=$device" -derivedDataPath "$DERIVED" \
    -allowProvisioningUpdates -allowProvisioningDeviceRegistration \
    COMPILATION_CACHE_ENABLE_CACHING=NO build > "$BUILD_LOG" 2>&1
}
built=
for try in 1 2 3; do
  log "開始建置（第 $try 次）"
  if build; then built=1; break; fi
  grep -q 'No Accounts' "$BUILD_LOG" || break   # 其他錯誤重試也沒用
  # 讀不到 Apple ID：打開 Xcode 讓它重新載入帳號，等一下再試（不保證有用，登入真的掉了只能手動登入）
  if ! pgrep -x Xcode >/dev/null; then log "在背景打開 Xcode"; open -g -j -a Xcode; fi
  (( try < 3 )) && sleep 15
done
if [[ -z $built ]]; then
  if grep -q 'No Accounts' "$BUILD_LOG"; then
    fail "彈性蕃茄鐘重裝失敗：讀不到 Apple ID。請打開 Xcode › Settings › Apple Accounts 確認有登入。"
  fi
  fail "彈性蕃茄鐘建置失敗，請看 $BUILD_LOG"
fi

app="$DERIVED/Build/Products/Debug-iphoneos/FlexPomodoro.app"
newUntil=$(profile_expiry "$app/embedded.mobileprovision") || fail "建置好的 App 裡沒有描述檔，請看 $BUILD_LOG"
(( newUntil - now > RENEW_BEFORE )) || fail "Apple 沒有給新的描述檔（到 $(date -r $newUntil '+%F %R')），請看 $BUILD_LOG"

xcrun devicectl device install app --device "$device" "$app" >> "$BUILD_LOG" 2>&1 \
  || fail "彈性蕃茄鐘裝不上手機，請解鎖手機後在終端機跑 ios/scripts/reinstall.sh --force"

print $newUntil > "$STATE"
log "重裝完成，可以用到 $(date -r $newUntil '+%F %R')"
notify "已重新安裝，可以用到 $(date -r $newUntil '+%m/%d')"
