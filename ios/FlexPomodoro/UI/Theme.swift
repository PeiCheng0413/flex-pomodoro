import SwiftUI
import UIKit

extension TimerSnapshot {
    /// 計時數字、狀態文字、顏色，直向與橫向共用（對應 Android 的 TimerDisplay）。
    func display(_ now: Int) -> (text: String, label: String, kind: StateColor) {
        switch phase {
        case .working: return (formatDuration(workMs(now)), "工作中", .work)
        case .paused: return (formatDuration(workMs(now)), "已暫停", .paused)
        case .resting:
            let remaining = breakRemainingMs(now)
            return remaining > 0 ? (formatCountdown(remaining), "休息中", .rest) : (formatCountdown(remaining), "超時", .overtime)
        }
    }
}

/// 畫面上方的提示膠囊（iOS 沒有 Toast，系統 App 用的是這種從上方滑下來的小膠囊）。
struct ToastOverlay: View {
    let toast: Toast?

    var body: some View {
        VStack {
            if let toast {
                Text(toast.text)
                    .font(.callout.weight(.medium))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .background(.regularMaterial, in: Capsule())
                    .shadow(color: .black.opacity(0.15), radius: 10, y: 4)
                    .padding(.horizontal, 24)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .id(toast.id)
                    .accessibilityAddTraits(.updatesFrequently)
            }
            Spacer()
        }
        .padding(.top, 8)
        .animation(.spring(duration: 0.35), value: toast)
        .allowsHitTesting(false)
    }
}

/// 休息比例拉桿：工作時間的百分之多少可以拿來休息（5%–50%，每 1% 一格）。
struct BreakPercentSlider: View {
    @Binding var value: Int
    var label = "休息比例"

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            LabeledContent(label) {
                Text("\(value)%").font(.headline).monospacedDigit()
            }
            Slider(
                value: Binding(get: { Double(value) }, set: { value = Int($0.rounded()) }),
                in: Double(minBreakPercent)...Double(maxBreakPercent), step: 1
            ) {
                Text(label)
            } minimumValueLabel: {
                Text("\(minBreakPercent)%").font(.caption)
            } maximumValueLabel: {
                Text("\(maxBreakPercent)%").font(.caption)
            }
            .sensoryFeedback(.selection, trigger: value)
            Text("工作 50 分鐘可以休息 \(formatDurationWords(breakAllowance(50 * minuteMs, value)))")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}
