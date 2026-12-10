import ActivityKit
import SwiftUI
import WidgetKit

@main struct CircuitTimerWidgets: WidgetBundle {
    var body: some Widget { CircuitTimerLiveActivity() }
}

struct CircuitTimerLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutActivity.self) { context in
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("CIRCUIT TIMER", systemImage: "timer").font(.caption.weight(.semibold)).foregroundStyle(.green)
                    Spacer()
                    Text("Round \(context.state.round) / \(context.state.rounds)").font(.caption)
                }
                HStack {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(context.isStale ? String(localized: "Update delayed") : context.state.paused ? String(localized: "Paused") : context.state.phase)
                            .font(.caption).foregroundStyle(.secondary)
                        Text(context.state.exercise).font(.headline).lineLimit(2)
                        countdown(context.state).font(.system(size: 38, weight: .medium, design: .rounded)).monospacedDigit()
                    }
                    Spacer()
                    if !context.state.ended {
                        Button(intent: SetWorkoutPausedIntent(sessionID: context.attributes.sessionID, revision: context.state.revision, pause: !context.state.paused)) {
                            Image(systemName: context.state.paused ? "play.fill" : "pause.fill").font(.title3).padding(8)
                        }.buttonStyle(.borderedProminent).tint(.green)
                            .accessibilityLabel(context.state.paused ? String(localized: "Resume") : String(localized: "Pause"))
                    }
                }
                if !context.state.ended { Text("Next: \(context.state.next)").font(.caption).lineLimit(2) }
            }.padding(18)
                .activityBackgroundTint(Color(uiColor: .secondarySystemBackground))
                .widgetURL(URL(string: "circuitlab://workout"))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading) {
                        Text(context.state.paused ? String(localized: "Paused") : context.state.phase).font(.caption).foregroundStyle(.green)
                        Text(context.state.exercise).font(.headline).lineLimit(2)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) { countdown(context.state).font(.title2.monospacedDigit()).frame(width: 80) }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        Text(context.isStale ? String(localized: "Update delayed") : context.state.next).font(.caption).lineLimit(1)
                        Spacer()
                        if !context.state.ended {
                            Button(intent: SetWorkoutPausedIntent(sessionID: context.attributes.sessionID, revision: context.state.revision, pause: !context.state.paused)) {
                                Image(systemName: context.state.paused ? "play.fill" : "pause.fill")
                            }.buttonStyle(.bordered)
                        }
                    }
                }
            } compactLeading: {
                Image(systemName: context.state.ended ? "checkmark" : context.state.paused ? "pause.fill" : "timer").foregroundStyle(.green)
            } compactTrailing: {
                countdown(context.state).monospacedDigit().frame(width: 50)
            } minimal: {
                Image(systemName: context.isStale ? "exclamationmark" : context.state.ended ? "checkmark" : "timer")
            }.widgetURL(URL(string: "circuitlab://workout"))
        }
    }
    @ViewBuilder private func countdown(_ state: WorkoutActivity.ContentState) -> some View {
        if state.ended { Image(systemName: "checkmark") }
        else if state.paused {
            let n = max(0, Int(ceil(state.remaining)))
            Text(String(format: "%d:%02d", n / 60, n % 60))
        } else {
            Text(timerInterval: min(Date(), state.deadline)...state.deadline, countsDown: true)
        }
    }
}
