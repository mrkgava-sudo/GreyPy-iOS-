import ActivityKit
import SwiftUI
import WidgetKit

@main
struct GreyPyWidgetBundle: WidgetBundle {
    var body: some Widget {
        GreyPyLiveActivity()
    }
}

struct GreyPyLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: GreyPyRunAttributes.self) { context in
            HStack(spacing: 12) {
                Image(systemName: "chevron.left.forwardslash.chevron.right")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                VStack(alignment: .leading, spacing: 3) {
                    Text("GreyPy")
                        .font(.system(size: 13, weight: .semibold))
                    Text(context.state.fileName)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 3) {
                    Text(context.state.status)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text(timerInterval: context.state.startedAt...Date.distantFuture, countsDown: false, showsHours: false)
                            .monospacedDigit()
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.85))
                }
            }
            .padding()
            .activityBackgroundTint(Color(white: 0.12))
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "chevron.left.forwardslash.chevron.right")
                        .foregroundStyle(.white)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(timerInterval: context.state.startedAt...Date.distantFuture, countsDown: false, showsHours: false)
                            .monospacedDigit()
                        .font(.system(.caption, design: .monospaced))
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        Text(context.state.fileName)
                        Spacer()
                        Text(context.state.status)
                            .foregroundStyle(.secondary)
                    }
                    .font(.system(size: 12, weight: .medium))
                }
            } compactLeading: {
                Image(systemName: "chevron.left.forwardslash.chevron.right")
            } compactTrailing: {
                Text(timerInterval: context.state.startedAt...Date.distantFuture, countsDown: false, showsHours: false)
                            .monospacedDigit()
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
            } minimal: {
                Image(systemName: "chevron.left.forwardslash.chevron.right")
            }
            .keylineTint(.gray)
        }
    }
}
