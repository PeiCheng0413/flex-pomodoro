import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct FlexPomodoroWidgets: WidgetBundle {
    var body: some Widget {
        TimerLiveActivity()
        HeatmapWidget()
    }
}

/// 專注中的 Live Activity：鎖定畫面一張卡片、動態島顯示狀態與時間。
/// 按鈕依狀態變化（和 Android 常駐通知相同），刻意沒有「結束」：結束只能在 App 裡長按。
struct TimerLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TimerActivityAttributes.self) { context in
            LockScreenView(context: context)
                .activityBackgroundTint(Color(.systemBackground).opacity(0.85))
        } dynamicIsland: { context in
            let look = Look(context.state, stale: context.isStale)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(look.label, systemImage: look.symbol)
                        .font(.headline)
                        .foregroundStyle(look.color)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    TimerText(state: context.state, stale: context.isStale)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(look.color)
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        Text("\(context.attributes.title) · 第 \(context.state.round) 輪")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        ActionButtons(state: context.state)
                    }
                }
            } compactLeading: {
                Image(systemName: look.symbol).foregroundStyle(look.color)
            } compactTrailing: {
                TimerText(state: context.state, stale: context.isStale)
                    .foregroundStyle(look.color)
                    .frame(maxWidth: 64)
            } minimal: {
                Image(systemName: look.symbol).foregroundStyle(look.color)
            }
        }
    }
}

/// 狀態對應的文字、圖示、顏色。休息過了終點（stale）就是超時。
private struct Look {
    let label: String
    let symbol: String
    let color: Color

    init(_ s: TimerActivityAttributes.ContentState, stale: Bool) {
        switch s.kind {
        case .working: (label, symbol, color) = ("工作中", "timer", StateColor.work.color)
        case .paused: (label, symbol, color) = ("已暫停", "pause.fill", StateColor.paused.color)
        case .resting:
            (label, symbol, color) = stale || s.breakEnd <= .now
                ? ("超時", "exclamationmark.circle.fill", StateColor.overtime.color)
                : ("休息", "cup.and.saucer.fill", StateColor.rest.color)
        }
    }
}

/// 時間由系統自己跑：工作中從起點正計時，休息中倒數到終點，過了終點系統會改成往上數（前面補負號）。
private struct TimerText: View {
    let state: TimerActivityAttributes.ContentState
    let stale: Bool

    var body: some View {
        Group {
            switch state.kind {
            case .working:
                Text(state.workBase, style: .timer)
            case .paused:
                Text(state.pausedText)
            case .resting:
                if stale || state.breakEnd <= .now {
                    Text("-") + Text(state.breakEnd, style: .timer)
                } else {
                    Text(state.breakEnd, style: .timer)
                }
            }
        }
        .monospacedDigit()
        .multilineTextAlignment(.trailing)
    }
}

private struct ActionButtons: View {
    let state: TimerActivityAttributes.ContentState

    var body: some View {
        HStack(spacing: 10) {
            switch state.kind {
            case .working:
                button("暫停", "pause.fill", .pause, prominent: false)
                button("休息", "cup.and.saucer.fill", .rest, prominent: true)
            case .paused:
                button("繼續", "play.fill", .resume, prominent: false)
                button("休息", "cup.and.saucer.fill", .rest, prominent: true)
            case .resting:
                button("開始工作", "play.fill", .work, prominent: true)
            }
        }
    }

    @ViewBuilder
    private func button(_ title: String, _ symbol: String, _ action: TimerAction, prominent: Bool) -> some View {
        let label = Label(title, systemImage: symbol).font(.headline).frame(maxWidth: .infinity)
        if prominent {
            Button(intent: TimerActionIntent(action)) { label }
                .buttonStyle(.borderedProminent)
                .tint(StateColor.rest.color)
        } else {
            Button(intent: TimerActionIntent(action)) { label }
                .buttonStyle(.bordered)
        }
    }
}

private struct LockScreenView: View {
    let context: ActivityViewContext<TimerActivityAttributes>

    var body: some View {
        let look = Look(context.state, stale: context.isStale)
        VStack(spacing: 12) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(context.attributes.title)
                        .font(.headline)
                        .lineLimit(1)
                    Label(look.label, systemImage: look.symbol)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(look.color)
                    Text("第 \(context.state.round) 輪")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                TimerText(state: context.state, stale: context.isStale)
                    .font(.system(size: 44, weight: .light, design: .rounded))
                    .foregroundStyle(look.color)
                    .frame(maxWidth: 170, alignment: .trailing)
            }
            ActionButtons(state: context.state)
        }
        .padding(16)
    }
}
