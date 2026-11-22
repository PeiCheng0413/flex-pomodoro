#!/bin/zsh
# 不開模擬器的快速檢查：把 Logic/、Data/ 和 FlexPomodoroTests 用 SwiftPM 在 Mac 上跑單元測試。
# 正式的建置和測試請用 Xcode（⌘B、⌘U）或 scripts/test.sh（模擬器）。
set -euo pipefail

IOS=${0:A:h:h}
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

mkdir -p "$WORK/pkg/Sources/FlexPomodoro" "$WORK/pkg/Tests"
for f in "$IOS"/FlexPomodoro/Logic/*.swift "$IOS"/FlexPomodoro/Data/*.swift; do ln -s "$f" "$WORK/pkg/Sources/FlexPomodoro/"; done
ln -s "$IOS/FlexPomodoroTests" "$WORK/pkg/Tests/FlexPomodoroTests"
cat > "$WORK/pkg/Package.swift" <<'EOF'
// swift-tools-version:6.0
import PackageDescription
let package = Package(name: "FlexPomodoro", platforms: [.macOS(.v14)],
  targets: [
    .target(name: "FlexPomodoro", swiftSettings: [.swiftLanguageMode(.v5)]),
    .testTarget(name: "FlexPomodoroTests", dependencies: ["FlexPomodoro"], swiftSettings: [.swiftLanguageMode(.v5)]),
  ])
EOF
cd "$WORK/pkg" && swift test 2>&1 | grep -E '✘|passed after|failed|error:|warning:' | grep -v 'Testing Library' | tail -30
