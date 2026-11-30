import SwiftUI

/// The flowing glow (0.7.3, docs/design-0.7.md §7): Siri's colours running round an outline, with a soft halo that
/// breathes, like the edge of the screen when Siri listens. It marks final exams, and courses and to-dos switched to
/// Highlight. With Reduce Motion on, the colours stand still.
enum FlowingColors {
    /// Apple Intelligence's glow: lavender, pink, periwinkle, coral, peach, violet.
    static let siri: [Color] = [
        Color(red: 0.737, green: 0.510, blue: 0.953),
        Color(red: 0.961, green: 0.725, blue: 0.918),
        Color(red: 0.553, green: 0.624, blue: 1.000),
        Color(red: 1.000, green: 0.404, blue: 0.471),
        Color(red: 1.000, green: 0.729, blue: 0.443),
        Color(red: 0.776, green: 0.525, blue: 1.000),
    ]

    /// The colours closed into a loop, for an angular gradient without a seam.
    static var loop: [Color] { siri + [siri[0]] }

    /// The gradient turned `turn` (0…1) of the way round.
    static func gradient(turn: Double) -> AngularGradient {
        AngularGradient(colors: loop, center: .center, angle: .degrees(turn * 360))
    }
}

/// Drives the flow: how far round the colours are and how bright the halo is at `date`.
private struct FlowPhase {
    let turn: Double
    let breath: Double

    init(date: Date, period: Double, still: Bool) {
        guard !still else {
            turn = 0.1
            breath = 0.8
            return
        }
        let seconds = date.timeIntervalSinceReferenceDate
        turn = seconds.truncatingRemainder(dividingBy: period) / period
        // The halo fades in and out over 4 s, as the Uiverse loader's light does.
        breath = 0.6 + 0.4 * (0.5 + 0.5 * sin(seconds * .pi / 2))
    }
}

extension View {
    /// The flowing glow round `shape`: a `lineWidth` rim of Siri's colours turning once every `period` seconds, a
    /// blurred halo of `halo` points outside it, and a faint wash of the colours inside (`wash`, 0 for none).
    func flowingGlow<S: InsettableShape>(_ shape: S, lineWidth: CGFloat = 2, halo: CGFloat = 6, wash: Double = 0.10,
                                         period: Double = 4) -> some View {
        modifier(FlowingGlow(shape: shape, lineWidth: lineWidth, halo: halo, wash: wash, period: period))
    }

    /// A list row as a small glowing card inside the row (courses and to-dos with Highlight on, exams).
    func flowingRowCard() -> some View {
        padding(.horizontal, 12)
            .padding(.vertical, 8)
            .flowingGlow(RoundedRectangle(cornerRadius: 12, style: .continuous), lineWidth: 1.5, halo: 4)
            .listRowInsets(EdgeInsets(top: 6, leading: 10, bottom: 6, trailing: 10))
    }
}

private struct FlowingGlow<S: InsettableShape>: ViewModifier {
    let shape: S
    let lineWidth: CGFloat
    let halo: CGFloat
    let wash: Double
    let period: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .background {
                if wash > 0 {
                    TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { context in
                        let phase = FlowPhase(date: context.date, period: period, still: reduceMotion)
                        shape.fill(FlowingColors.gradient(turn: phase.turn)).opacity(wash)
                    }
                    .allowsHitTesting(false)
                }
            }
            .overlay {
                TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { context in
                    let phase = FlowPhase(date: context.date, period: period, still: reduceMotion)
                    let gradient = FlowingColors.gradient(turn: phase.turn)
                    ZStack {
                        if halo > 0 {
                            shape.strokeBorder(gradient, lineWidth: lineWidth * 2.5)
                                .blur(radius: halo)
                                .opacity(phase.breath)
                        }
                        shape.strokeBorder(gradient, lineWidth: lineWidth)
                    }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
    }
}

/// A small capsule label in the flowing colours, e.g. "Final Exam": the colours run through it while its text stays
/// dark, so it reads on the pastel in light and dark mode.
struct FlowingTag: View {
    let text: Text
    var compact = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(_ text: Text, compact: Bool = false) {
        self.text = text
        self.compact = compact
    }

    var body: some View {
        text
            .font(compact ? .system(size: 9, weight: .heavy) : .caption2.weight(.heavy))
            .textCase(.uppercase)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(Color.black.opacity(0.82))
            .padding(.horizontal, compact ? 4 : 7)
            .padding(.vertical, compact ? 1 : 2)
            .background {
                TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { context in
                    let phase = FlowPhase(date: context.date, period: 3, still: reduceMotion)
                    Capsule().fill(FlowingColors.gradient(turn: phase.turn))
                }
            }
    }
}

#Preview {
    VStack(spacing: 24) {
        FlowingTag(Text("Final Exam"))
        Text(verbatim: "Calculus · 09:00–11:00")
            .padding()
            .flowingGlow(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
    .padding(40)
}

extension EnvironmentValues {
    /// The courses with Highlight on (`CourseRecord.isHighlighted`), set by `RootView`.
    @Entry var highlightedCourses: Set<UUID> = []
}
