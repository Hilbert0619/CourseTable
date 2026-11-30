import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

/// A class as a Live Activity: in the Dynamic Island and on the Lock Screen from the reminder time until
/// the class ends. Before the start it counts down to it (the compact island shows the room instead); once the
/// class has started (the content's stale date) it shows "Until 09:40" with a progress bar (the compact island
/// a ring), and no countdown to the end (the owner's call, 0.7.3). Timers update on their own: the app sends no
/// updates.
struct ClassActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ClassActivityAttributes.self) { context in
            ClassActivityLockScreenView(context: context)
        } dynamicIsland: { context in
            let info = ClassActivityInfo(context: context)
            return DynamicIsland {
                // Like the system timer: the button on the left, the time on the right, and the class
                // below at full width, so long course names fit.
                DynamicIslandExpandedRegion(.leading) {
                    CloseActivityButton(signature: info.signature, size: 40)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    // Only before the class: during it the progress bar below shows how far it is.
                    if !info.started {
                        VStack(alignment: .trailing, spacing: 0) {
                            Text("Starts in")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            info.timer
                                .font(.title2.monospacedDigit().weight(.semibold))
                                .multilineTextAlignment(.trailing)
                                .frame(maxWidth: 100, alignment: .trailing)
                        }
                        .padding(.trailing, 4)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: info.courseName)
                            .font(.headline)
                            .foregroundStyle(info.color)
                            .lineLimit(1)
                        info.whenAndWhere
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        // Right under the times: the island has room for about three lines, and with no countdown
                        // (0.7.3) the bar is what shows how far the class is (below the to-dos it was cut off).
                        if info.started {
                            info.progress
                                .padding(.vertical, 2)
                        }
                        if let todos = info.todos {
                            TodoLine(text: todos, color: info.color)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                // Users found the countdown too wide beside the camera (0.7.2): before the class a pin and the
                // room, during it the course and a ring that fills up. The expanded island keeps the timer.
                if info.started {
                    Text(verbatim: info.courseName)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(info.color)
                        .lineLimit(1)
                        .frame(maxWidth: 88, alignment: .leading)
                } else {
                    Image(systemName: "mappin.and.ellipse")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(info.color)
                }
            } compactTrailing: {
                if info.started {
                    info.ring
                        .frame(width: 20, height: 20)
                } else {
                    Text(verbatim: info.place)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(info.color)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: 72, alignment: .trailing)
                }
            } minimal: {
                info.ring
            }
            .keylineTint(info.color)
        }
    }
}

/// What the views show, worked out once from the activity's context.
private struct ClassActivityInfo {
    let attributes: ClassActivityAttributes
    let state: ClassActivityAttributes.ContentState
    /// The class has started: the stale date (its start) has passed, or the activity began after it.
    let started: Bool

    init(context: ActivityViewContext<ClassActivityAttributes>) {
        attributes = context.attributes
        state = context.state
        started = context.isStale || context.state.start <= .now
    }

    var signature: String { attributes.signature }
    /// "After class: …", if the class has to-dos.
    var todos: String? { state.todoSummary.map { String(localized: "After class: \($0)") } }
    var courseName: String { attributes.courseName }
    var color: Color { CoursePalette.color(attributes.colorIndex) }

    /// Before the start: from when it appeared to the start; then the class itself.
    private var interval: ClosedRange<Date> {
        started ? state.start...max(state.start, state.end) : min(attributes.showDate, state.start)...state.start
    }

    /// "08:00–09:40" before the start, then "Until 09:40".
    var when: String {
        started ? String(localized: "Until \(attributes.endTime)") : attributes.times
    }

    /// Where to go, for the compact island: the room, or the start time if it has none.
    var place: String { attributes.room.isEmpty ? attributes.startTime : attributes.room }

    /// Room and teacher, e.g. "A101 · Li"; may be empty.
    var details: String { attributes.details }

    /// Both on one line: "08:00–09:40 · A101 · Li", then "Until 09:40 · A101 · Li".
    var whenAndWhere: Text {
        Text(verbatim: [when, details].filter { !$0.isEmpty }.joined(separator: " · "))
    }

    /// Counts down to the start in minutes ("72:30"), shown only before the class.
    var timer: Text {
        Text(timerInterval: interval, countsDown: true, showsHours: false)
    }

    var progress: some View {
        ProgressView(timerInterval: interval, countsDown: false) {
            EmptyView()
        } currentValueLabel: {
            EmptyView()
        }
        .tint(color)
    }

    var ring: some View {
        ProgressView(timerInterval: interval, countsDown: !started) {
            EmptyView()
        } currentValueLabel: {
            EmptyView()
        }
        .progressViewStyle(.circular)
        .tint(color)
    }
}

struct ClassActivityLockScreenView: View {
    let context: ActivityViewContext<ClassActivityAttributes>

    var body: some View {
        let info = ClassActivityInfo(context: context)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                // As tall as the text beside it (the stack has a fixed height).
                RoundedRectangle(cornerRadius: 3)
                    .fill(info.color)
                    .frame(width: 6)
                    .frame(maxHeight: .infinity)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: info.courseName)
                        .font(.headline)
                        .lineLimit(2)
                    Group {
                        Text(verbatim: info.when)
                        if !info.details.isEmpty {
                            Text(verbatim: info.details)
                        }
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    if let todos = info.todos {
                        TodoLine(text: todos, color: info.color)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                // The countdown only before the class; during it the progress bar below is enough.
                if !info.started {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text("Starts in")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        info.timer
                            .font(.title2.monospacedDigit().weight(.semibold))
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 84, alignment: .trailing)
                    }
                }
                CloseActivityButton(signature: info.signature, size: 28)
            }
            .fixedSize(horizontal: false, vertical: true)
            if info.started {
                info.progress
            }
        }
        .padding(16)
        .activitySystemActionForegroundColor(info.color)
    }
}

/// The to-dos due after the class, with a checklist icon in the course colour.
private struct TodoLine: View {
    let text: String
    let color: Color

    var body: some View {
        Label {
            Text(verbatim: text)
                .lineLimit(1)
        } icon: {
            Image(systemName: "checklist")
                .foregroundStyle(color)
        }
        .font(.subheadline)
    }
}

/// Ends the activity: Live Activities can't remove themselves at a set time without a server.
private struct CloseActivityButton: View {
    let signature: String
    let size: CGFloat

    var body: some View {
        Button(intent: EndClassActivityIntent(signature: signature)) {
            Image(systemName: "xmark")
                .font(size > 32 ? .body.weight(.bold) : .caption.weight(.bold))
                .frame(width: size, height: size)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.circle)
        .tint(Color.secondary)
        .accessibilityLabel(Text("Close"))
    }
}
