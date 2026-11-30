import Foundation

/// A final exam (docs/design-0.7.md §7): a dated sitting with its own times, which need not match the bell
/// schedule. Listed in the timetable's Final Exams section, drawn on the grid in its week and shown on Today;
/// no notifications (the owner's call, 0.7.3).
public struct Exam: Identifiable, Hashable, Codable, Sendable {
    public var id: UUID
    /// The subject, e.g. "Calculus".
    public var name: String
    /// The course it was picked from, if any (its colour and room are copied when picked).
    public var courseID: UUID?
    /// Index into the app's colour palette.
    public var colorIndex: Int
    public var day: LocalDate
    public var start: TimeOfDay
    public var end: TimeOfDay
    public var room: String
    public var seat: String
    public var note: String

    public init(
        id: UUID = UUID(), name: String, courseID: UUID? = nil, colorIndex: Int = 0, day: LocalDate,
        start: TimeOfDay, end: TimeOfDay, room: String = "", seat: String = "", note: String = ""
    ) {
        self.id = id
        self.name = name
        self.courseID = courseID
        self.colorIndex = colorIndex
        self.day = day
        self.start = start
        self.end = end
        self.room = room
        self.seat = seat
        self.note = note
    }

    public var startMoment: Moment { Moment(day: day, time: start) }
    public var endMoment: Moment { Moment(day: day, time: end) }

    /// e.g. "09:00–11:00"
    public var timeRange: String { "\(start)–\(end)" }

    public func status(at now: Moment) -> SessionStatus {
        if now < startMoment { return .upcoming }
        if now < endMoment { return .inProgress }
        return .finished
    }

    /// Problems that keep the exam from being saved.
    public var issues: [ExamIssue] {
        var issues: [ExamIssue] = []
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            issues.append(.missingName)
        }
        if end <= start {
            issues.append(.endsBeforeStart)
        }
        return issues
    }

    /// How far off it is on `today`, for the list and the timetable's strip.
    public func distance(at now: Moment) -> ExamDistance {
        if status(at: now) == .finished { return .finished }
        if status(at: now) == .inProgress { return .now }
        let days = now.day.days(to: day)
        switch days {
        case 0: return .today
        case 1: return .tomorrow
        default: return .inDays(days)
        }
    }

    /// Where it sits on a grid with one row per period (0 is the top of period 1, `count` the bottom of the last),
    /// as `PeriodSchedule.gridPosition` places the current-time line. A time before the first period counts as its
    /// top, after the last as the bottom; the block is at least `minimumRows` tall so its name fits (moved up when
    /// it would run off the bottom). Nil without periods.
    public func gridSpan(in periods: PeriodSchedule, minimumRows: Double = 1) -> ClosedRange<Double>? {
        guard let first = periods.periods.first else { return nil }
        let count = Double(periods.count)
        func position(_ time: TimeOfDay) -> Double {
            periods.gridPosition(of: time) ?? (time < first.start ? 0 : count)
        }
        var top = position(start)
        var bottom = max(position(end), top)
        let minimum = min(minimumRows, count)
        if bottom - top < minimum {
            bottom = top + minimum
            if bottom > count {
                bottom = count
                top = count - minimum
            }
        }
        return top...bottom
    }
}

public enum ExamIssue: Hashable, Sendable {
    case missingName
    case endsBeforeStart
}

public enum ExamDistance: Hashable, Sendable {
    case inDays(Int)
    case tomorrow
    case today
    case now
    case finished
}

extension Exam {
    /// Earliest first; at the same time, by name.
    public static func ordered(_ exams: [Exam]) -> [Exam] {
        exams.sorted { ($0.startMoment, $0.name, $0.id.uuidString) < ($1.startMoment, $1.name, $1.id.uuidString) }
    }

    /// The exams not over yet at `now`, earliest first.
    public static func upcoming(_ exams: [Exam], at now: Moment) -> [Exam] {
        ordered(exams.filter { $0.status(at: now) != .finished })
    }

    /// The exams already over at `now`, latest first.
    public static func finished(_ exams: [Exam], at now: Moment) -> [Exam] {
        ordered(exams.filter { $0.status(at: now) == .finished }).reversed()
    }

    /// The exams on `day`, earliest first.
    public static func on(_ day: LocalDate, in exams: [Exam]) -> [Exam] {
        ordered(exams.filter { $0.day == day })
    }

    /// The exams in teaching week `week` of `semester`, earliest first.
    public static func inWeek(_ week: Int, of semester: Semester, in exams: [Exam]) -> [Exam] {
        ordered(exams.filter { semester.week(containing: $0.day) == week })
    }

    /// The week the timetable should open on to show `exam`, clamped into the term.
    public func displayWeek(in semester: Semester) -> Int {
        min(max(semester.week(containing: day), 1), semester.totalWeeks)
    }

    /// A new exam for `course`: its name, colour and room, on `day` from `start` for `minutes`.
    public static func draft(for course: Course?, day: LocalDate, start: TimeOfDay = TimeOfDay(hour: 9, minute: 0),
                             minutes: Int = 120) -> Exam {
        Exam(name: course?.name ?? "", courseID: course?.id, colorIndex: course?.colorIndex ?? 0, day: day,
             start: start, end: start.adding(minutes: min(minutes, 24 * 60 - 1 - start.minutes)), room: course?.room ?? "")
    }
}

extension Exam {
    private enum CodingKeys: String, CodingKey {
        case id, name, courseID, colorIndex, day, start, end, room, seat, note
    }

    /// Optional text fields may be missing in older data.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(UUID.self, forKey: .id),
            name: try container.decode(String.self, forKey: .name),
            courseID: try container.decodeIfPresent(UUID.self, forKey: .courseID),
            colorIndex: try container.decodeIfPresent(Int.self, forKey: .colorIndex) ?? 0,
            day: try container.decode(LocalDate.self, forKey: .day),
            start: try container.decode(TimeOfDay.self, forKey: .start),
            end: try container.decode(TimeOfDay.self, forKey: .end),
            room: try container.decodeIfPresent(String.self, forKey: .room) ?? "",
            seat: try container.decodeIfPresent(String.self, forKey: .seat) ?? "",
            note: try container.decodeIfPresent(String.self, forKey: .note) ?? ""
        )
    }
}
