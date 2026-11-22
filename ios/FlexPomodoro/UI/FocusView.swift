import SwiftUI
import UIKit

/// 橫向專注模式：純黑背景只顯示數字。單擊＝工作 ↔ 暫停，長按＝進入休息／回到工作。
/// 螢幕常亮、亮度壓到設定值，轉回直向（或離開 App）就還原。數字每分鐘微幅移動，防止 OLED 烙印。
struct FocusView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    let snapshot: TimerSnapshot
    @State private var savedBrightness: CGFloat?
    @State private var longPresses = 0

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.2)) { ctx in
            let now = Int((ctx.date.timeIntervalSince1970 * 1000).rounded())
            let d = snapshot.display(now)
            // 防烙印：每分鐘換一個位置，最多偏移 24pt
            let shift = burnInShift(minute: now / 60_000)
            Text(d.text)
                .font(.system(size: d.text.count > 6 ? 120 : 160, weight: .light, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.3)
                .foregroundStyle(d.kind.focusColor)
                .offset(x: shift.x, y: shift.y)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color.black)
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture { model.togglePause() }
        .onLongPressGesture(minimumDuration: 0.5) {
            longPresses += 1
            model.toggleBreak()
        }
        .sensoryFeedback(.impact(weight: .heavy), trigger: longPresses)
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .accessibilityElement()
        .accessibilityLabel(snapshot.display(AppModel.nowMs).label)
        .accessibilityHint("點一下暫停或繼續，長按進入休息或回到工作")
        .onAppear(perform: dim)
        .onDisappear(perform: restore)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { dim() } else { restore() }
        }
        .onChange(of: model.landscapeBrightness) { dim() }
    }

    private var screen: UIScreen? {
        (UIApplication.shared.connectedScenes.first { $0 is UIWindowScene } as? UIWindowScene)?.screen
    }

    private func dim() {
        UIApplication.shared.isIdleTimerDisabled = true
        guard let screen else { return }
        if savedBrightness == nil { savedBrightness = screen.brightness }
        screen.brightness = max(0.01, CGFloat(model.landscapeBrightness))
    }

    private func restore() {
        UIApplication.shared.isIdleTimerDisabled = false
        if let saved = savedBrightness { screen?.brightness = saved }
        savedBrightness = nil
    }

    private func burnInShift(minute: Int) -> CGPoint {
        var g = SeededGenerator(seed: UInt64(truncatingIfNeeded: minute))
        return CGPoint(x: CGFloat(Int.random(in: -24...24, using: &g)), y: CGFloat(Int.random(in: -24...24, using: &g)))
    }
}

/// 同一分鐘算出同一個位置（SplitMix64）。
private struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
