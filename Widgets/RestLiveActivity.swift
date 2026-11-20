import ActivityKit
import SwiftUI
import WidgetKit

/// The rest timer as a Live Activity. The countdown runs on its own (`Text(timerInterval:)`), so it stays
/// right while the app is in the background; once the rest is over the activity goes stale and says so.
struct RestLiveActivity: Widget {
    private static let mint = Color(red: 0.42, green: 0.93, blue: 0.78)
    private static let amber = Color(red: 1.0, green: 0.74, blue: 0.33)

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RestActivityAttributes.self) { context in
            LockScreenRest(context: context)
                .activityBackgroundTint(Color.black.opacity(0.75))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let state = context.state
            let over = context.isStale || state.restEnd <= .now
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label {
                        over ? Text("Rest is over") : Text("Rest")
                    } icon: {
                        Image(systemName: "timer")
                    }
                    .font(.headline)
                    .foregroundStyle(over ? Self.amber : Self.mint)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Countdown(state: state, over: over)
                        .font(.title2.weight(.semibold).monospacedDigit())
                }
                DynamicIslandExpandedRegion(.bottom) {
                    NextSet(state: state, title: context.attributes.title)
                    if !over {
                        ProgressView(timerInterval: state.restStart...state.restEnd, countsDown: true) {
                            EmptyView()
                        } currentValueLabel: {
                            EmptyView()
                        }
                        .tint(Self.mint)
                    }
                }
            } compactLeading: {
                Image(systemName: "dumbbell.fill").foregroundStyle(Self.mint)
            } compactTrailing: {
                Countdown(state: state, over: over)
                    .monospacedDigit()
                    .frame(maxWidth: 52)
            } minimal: {
                if over {
                    Image(systemName: "checkmark").foregroundStyle(Self.amber)
                } else {
                    ProgressView(timerInterval: state.restStart...state.restEnd, countsDown: true) {
                        EmptyView()
                    } currentValueLabel: {
                        Image(systemName: "dumbbell.fill").font(.system(size: 8))
                    }
                    .progressViewStyle(.circular)
                    .tint(Self.mint)
                }
            }
            .keylineTint(Self.mint)
        }
    }

    /// Lock screen and the banner on iPhones without a Dynamic Island.
    private struct LockScreenRest: View {
        let context: ActivityViewContext<RestActivityAttributes>

        var body: some View {
            let state = context.state
            let over = context.isStale || state.restEnd <= .now
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label {
                        over ? Text("Rest is over") : Text("Rest")
                    } icon: {
                        Image(systemName: "timer")
                    }
                    .font(.headline)
                    .foregroundStyle(over ? RestLiveActivity.amber : RestLiveActivity.mint)
                    Spacer()
                    Countdown(state: state, over: over)
                        .font(.title.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.white)
                }
                if !over {
                    ProgressView(timerInterval: state.restStart...state.restEnd, countsDown: true) {
                        EmptyView()
                    } currentValueLabel: {
                        EmptyView()
                    }
                    .tint(RestLiveActivity.mint)
                }
                NextSet(state: state, title: context.attributes.title)
            }
            .padding(16)
        }
    }

    private struct Countdown: View {
        let state: RestActivityAttributes.ContentState
        let over: Bool

        var body: some View {
            if over {
                Text(verbatim: "0:00")
            } else {
                Text(timerInterval: state.restStart...state.restEnd, countsDown: true)
                    .multilineTextAlignment(.trailing)
            }
        }
    }

    private struct NextSet: View {
        let state: RestActivityAttributes.ContentState
        let title: String

        var body: some View {
            VStack(alignment: .leading, spacing: 2) {
                if let next = state.next {
                    Text("Next: \(next)").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    if let detail = state.detail {
                        Text(verbatim: detail).font(.caption).foregroundStyle(.white.opacity(0.7))
                    }
                } else {
                    Text("Last set done — finish the workout in Lift.")
                        .font(.subheadline).foregroundStyle(.white)
                }
                Text(verbatim: title).font(.caption2).foregroundStyle(.white.opacity(0.5))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .lineLimit(1)
        }
    }
}
