import WidgetKit
import SwiftUI
import ActivityKit

/// The rest countdown on the Lock Screen and in the Dynamic Island.
struct RestLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RestActivityAttributes.self) { context in
            RestLockScreenView(context: context)
                .activityBackgroundTint(Color.black.opacity(0.6))
                .activitySystemActionForegroundColor(.white)
                .widgetURL(URL(string: "koach://train"))
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("Rest", systemImage: "timer").font(.headline).foregroundStyle(WidgetTheme.accent2)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    RestCountdown(state: state).font(.title2.bold())
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        ProgressView(timerInterval: state.startedAt...max(state.endsAt, state.startedAt.addingTimeInterval(1)),
                                     countsDown: true) { EmptyView() } currentValueLabel: { EmptyView() }
                            .tint(WidgetTheme.accent2)
                        Text("Next: \(state.nextUp)").font(.caption).lineLimit(1)
                    }
                }
            } compactLeading: {
                Image(systemName: "timer").foregroundStyle(WidgetTheme.accent2)
            } compactTrailing: {
                RestCountdown(state: state).frame(maxWidth: 44).font(.caption.bold())
            } minimal: {
                Image(systemName: "timer").foregroundStyle(WidgetTheme.accent2)
            }
            .widgetURL(URL(string: "koach://train"))
        }
    }
}

struct RestCountdown: View {
    let state: RestActivityAttributes.ContentState

    var body: some View {
        if state.endsAt > .now {
            Text(timerInterval: Date.now...state.endsAt, countsDown: true)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
        } else {
            Text("Go!").foregroundStyle(WidgetTheme.accent)
        }
    }
}

struct RestLockScreenView: View {
    let context: ActivityViewContext<RestActivityAttributes>

    var body: some View {
        let state = context.state
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(context.attributes.sessionTitle, systemImage: "dumbbell.fill")
                    .font(.subheadline.bold()).foregroundStyle(WidgetTheme.accent)
                Spacer()
                Text("\(state.setsDone)/\(state.setsTotal) sets").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            HStack(alignment: .firstTextBaseline) {
                Text("Rest").font(.headline)
                Spacer()
                RestCountdown(state: state).font(.system(size: 34, weight: .bold, design: .rounded))
            }
            ProgressView(timerInterval: state.startedAt...max(state.endsAt, state.startedAt.addingTimeInterval(1)),
                         countsDown: true) { EmptyView() } currentValueLabel: { EmptyView() }
                .tint(WidgetTheme.accent2)
            Text("Next: \(state.nextUp)").font(.caption).lineLimit(1)
        }
        .padding()
    }
}
